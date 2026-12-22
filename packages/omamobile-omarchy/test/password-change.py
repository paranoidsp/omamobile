#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""lib/password-change and bin/omamobile-password. Nothing here touches this machine's accounts:

1. with stand-ins for PAM, chpasswd and the shadow file: every way a change can fail, and that the old one is back;
2. the real thing (real libpam, pam_unix, pam_faillock, chpasswd, a socket, the peer's uid) in a user and mount
   namespace with an /etc of its own and a made-up account. Skipped where namespaces aren't allowed.

The passwords are throwaway values of this test."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
SERVER, CLIENT = os.path.join(PKG, "lib/password-change"), os.path.join(PKG, "bin/omamobile-password")
OLD, NEW = b"13579", "Throw:away 1 \u00e9'\"$x".encode()
failures = 0


def ok(cond, what):
    global failures
    print(("ok - " if cond else "not ok - ") + what, flush=True)
    failures += not cond


def load():
    loader = importlib.machinery.SourceFileLoader("pwchange", SERVER)
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("pwchange", loader))
    loader.exec_module(mod)
    return mod


# ---------------------------------------------------------------- 1. stand-ins

class World:
    """An account in memory. `refuse`: passwords PAM turns down although they are set."""
    def __init__(self, password=OLD, refuse=(), set_fails=False, half=False, back_fails=0, pam_raises=False, hash_=None, synced=True):
        self.m = load()
        self.hash = "h:" + password.decode() if hash_ is None else hash_
        self.refuse, self.set_fails, self.half = refuse, set_fails, half
        self.back_fails, self.pam_raises, self.lines = back_fails, pam_raises, []
        self.m.shadow_hash = lambda user: self.hash
        self.m.accepts, self.m.chpasswd = self.accepts, self.chpasswd
        self.stored = []                                  # the hash at each write to disk
        self.m.on_disk = lambda: self.stored.append(self.hash) or synced
        self.m.log = self.lines.append
        self.m.time = type("T", (), {"sleep": staticmethod(lambda s: None), "monotonic": staticmethod(lambda: 0)})

    def accepts(self, user, password):
        if self.pam_raises and password != OLD:
            raise OSError("pam")
        return self.hash == "h:" + password.decode() and password not in self.refuse

    def chpasswd(self, user, secret, hashed=False):
        if hashed:
            if self.back_fails > 0:
                self.back_fails -= 1
                return False
            self.hash = secret.decode()
            return True
        if self.set_fails:
            return False
        self.hash = "h:" + secret.decode()
        return not self.half

    def change(self, old=OLD, new=NEW):
        return self.m.change("someone", old, new)


def is_old(w):
    return w.hash == "h:" + OLD.decode()


w = World()
ok(w.change() == "OK" and w.hash == "h:" + NEW.decode(), "a right change is made")
w = World()
ok(w.change(old=b"wrong") == "NO current" and is_old(w), "a wrong current password changes nothing")
w = World(refuse=(NEW,))
ok(w.change() == "NO restored" and is_old(w), "a new password PAM refuses: the old one is back")
w = World(refuse=(NEW,), back_fails=2)
ok(w.change() == "NO restored" and is_old(w), "putting it back is tried again")
w = World(refuse=(NEW,), back_fails=9)
ok(w.change() == "NO broken", "and says so when it can't be put back")
w = World(pam_raises=True)
ok(w.change() == "NO restored" and is_old(w), "an error in the check also puts the old one back")
w = World(set_fails=True)
ok(w.change() == "NO set" and is_old(w), "a refusal to set it changes nothing")
w = World(half=True)
ok(w.change() == "OK", "chpasswd complained but the password is set and passes: done")
w = World(half=True, refuse=(NEW,))
ok(w.change() == "NO restored" and is_old(w), "chpasswd complained and it doesn't pass: back")
w = World()
ok(w.change() == "OK" and w.stored == ["h:" + NEW.decode()], "the new password is on disk before it says so")
w = World(refuse=(NEW,))
ok(w.change() == "NO restored" and w.stored == ["h:" + OLD.decode()], "so is an old one that was put back")
ok(World(synced=False).change() == "OK unsynced" and World(synced=False, refuse=(NEW,)).change() == "NO restored unsynced",
   "and it says when the disk didn't confirm it")
m = load()
m.SHADOW, m.SYNC_WAIT, m.log = os.path.abspath(__file__), 5, lambda s: None
m.os.sync, real_sync = (lambda: None), os.sync
ok(m.on_disk() is True, "the write to disk works on a real file")
m.SHADOW = "/nonexistent/shadow"
ok(m.on_disk() is False, "a write that fails is noticed")
m.SHADOW, m.SYNC_WAIT, m.write_out = os.path.abspath(__file__), .3, lambda: m.time.sleep(30)
t0 = m.time.monotonic()
ok(m.on_disk() is False and m.time.monotonic() - t0 < 5, "a write that hangs is given up on")
os.sync = real_sync
for bad, word in ((b"", "empty"), (b"abc", "short"), (b"x" * 513, "long"), (b"two\nlines", "characters"), (b"tab\there", "characters"),
                  (b"\xff\xfebytes", "characters"), (OLD, "same")):
    w = World()
    ok(w.change(new=bad) == "NO " + word and is_old(w), "refused: " + word)
for h in ("!", "*", "!locked"):
    ok(World(hash_=h).change() == "NO account", "an account without a password login (%s) is left alone" % h)
w = World(refuse=(NEW,), back_fails=1)
w.change(); w.change(old=b"wrong-secret")
ok(not any(s in line for line in w.lines for s in (NEW.decode(), OLD.decode(), "wrong-secret")), "no password in what it logs")

# ---------------------------------------------------------------- 2. the real thing, in a namespace

INNER = r'''
import json, os, socket, subprocess, sys, threading
sys.argv = ["x"]
server, client, setpin, new = os.environ["SERVER"], os.environ["CLIENT"], os.environ["SETPIN"], bytes.fromhex(os.environ["NEW"])
old, sock_path = b"13579", "/run/omamobile/password.sock"
os.makedirs("/run/omamobile", exist_ok=True); os.makedirs("/run/faillock", exist_ok=True)
subprocess.run(["chpasswd"], input=b"tester:" + old + b"\n", check=True)
srv = socket.socket(socket.AF_UNIX); srv.bind(sock_path); os.chmod(sock_path, 0o666); srv.listen(4)
log = open("/run/log", "ab", 0)
def serve():
    while True:
        c, _ = srv.accept()
        subprocess.Popen([sys.executable, "-I", server], stdin=c, stdout=c, stderr=log); c.close()
threading.Thread(target=serve, daemon=True).start()
def shadow(): return [l for l in open("/etc/shadow") if l.startswith("tester:")][0].split(":")[1]
def ask(a, b, uid=1000):
    p = subprocess.run([sys.executable, "-I", client, "change"], input=a + b"\0" + b + b"\0", capture_output=True, user=uid, group=uid, extra_groups=[],
                       env={"HOME": "/home/tester", "USER": "tester", "PATH": "/usr/bin", "OMAMOBILE_SET_PIN": setpin})
    return json.loads(p.stdout or b"{}"), p.stderr.decode()
out = {}
h0 = shadow()
out["wrong"] = ask(b"nope-nope", new)[0]; out["wrong_kept"] = shadow() == h0
out["root"] = ask(old, new, uid=0)[0]
out["good"], out["err"] = ask(old, new); h1 = shadow(); out["changed"] = h1 != h0
out["letters"] = os.path.exists("/home/tester/.local/state/omarchy/toggles/credential-password")
try: out["record"] = open("/home/tester/.config/omamobile/credential").read().strip()
except OSError as e: out["record"] = str(e)
out["old_refused"] = ask(old, b"another-one")[0]
# the lock's PAM service turns the new one down: pam_exec lets only the password it knows through
stack = open("/etc/pam.d/omarchy-lock-password").read()
open("/usr-test-gate", "w").write("#!/bin/sh\nread -r p\n[ \"$p\" = \"back again 1\" ] && exit 1\nexit 0\n"); os.chmod("/usr-test-gate", 0o755)
open("/etc/pam.d/omarchy-lock-password", "w").write(stack.replace("auth       required                    pam_env.so", "auth requisite pam_exec.so quiet expose_authtok /usr-test-gate"))
out["gate"] = ask(new, b"back again 1")[0]; out["gate_restored"] = shadow() == h1
open("/etc/pam.d/omarchy-lock-password", "w").write(stack)
out["still_works"] = ask(new, b"last one 22")[0]
out["mode"] = oct(os.stat("/etc/shadow").st_mode & 0o777)
for i in range(11): os.path.exists("/x")
out["log"] = open("/run/log").read()
print(json.dumps(out))
'''


def namespace():
    t = tempfile.mkdtemp()
    try:
        etc = t + "/etc"
        os.makedirs(etc + "/pam.d")
        for name in ("nsswitch.conf", "login.defs", "ld.so.cache", "ld.so.conf", "environment", "localtime", "shells"):
            if os.path.exists("/etc/" + name):
                shutil.copy("/etc/" + name, etc)
        shutil.copytree("/etc/security", etc + "/security", ignore=lambda d, n: [x for x in n if not os.access(os.path.join(d, x), os.R_OK)])
        open(etc + "/passwd", "w").write("root:x:0:0::/root:/bin/sh\ntester:x:1000:1000::/home/tester:/bin/sh\n")
        open(etc + "/group", "w").write("root:x:0:\ntester:x:1000:\n")
        open(etc + "/shadow", "w").write("root:*:20000::::::\ntester:!:20000:0:99999:7:::\n")
        os.chmod(etc + "/shadow", 0o600)
        unix = "auth required pam_unix.so\naccount required pam_unix.so\npassword required pam_unix.so nullok shadow\n"
        open(etc + "/pam.d/system-local-login", "w").write(unix)
        open(etc + "/pam.d/other", "w").write("auth required pam_deny.so\n")
        open(etc + "/pam.d/chpasswd", "w").write("auth sufficient pam_rootok.so\naccount required pam_permit.so\npassword required pam_unix.so nullok shadow\n")
        subprocess.run(["bash", PKG + "/lib/lock-pam", "--root", t], check=True, stdout=subprocess.DEVNULL)   # the lock's own stack
        for f in (SERVER, CLIENT, os.path.join(PKG, "../omamobile-shell/bin/omamobile-set-pin")):
            shutil.copy(f, t)
            os.chmod(os.path.join(t, os.path.basename(f)), 0o755)
        open(t + "/inner.py", "w").write(INNER)
        os.chmod(t, 0o755)
        script = ("set -e; mount --make-rprivate /; mkdir -p {t}/root; mount -t tmpfs none {t}/root; cd {t}/root; mkdir usr etc proc dev run home tmp t oldroot; "
                  "mount --rbind /usr usr; mount --bind {t}/etc etc; mount --rbind /proc proc; mount --rbind /dev dev; mount --bind {t} t; "
                  "ln -s usr/bin bin; ln -s usr/lib lib; ln -s usr/lib lib64; ln -s usr/bin sbin; chmod 755 .; mkdir -p home/tester; chown 1000:1000 home/tester; "
                  "pivot_root . oldroot; cd /; exec python3 -B /t/inner.py").format(t=t)
        env = dict(PATH="/usr/bin", SERVER="/t/password-change", CLIENT="/t/omamobile-password", SETPIN="/t/omamobile-set-pin", NEW=NEW.hex())
        p = subprocess.run(["unshare", "--user", "--map-root-user", "--map-auto", "--mount", "sh", "-c", script], capture_output=True, text=True, env=env, timeout=240)
        return p
    finally:
        shutil.rmtree(t, ignore_errors=True)


probe = subprocess.run(["unshare", "--user", "--map-root-user", "--map-auto", "--mount", "true"], capture_output=True) if shutil.which("unshare") else None
if probe is None or probe.returncode != 0:
    print("ok - the real PAM and chpasswd # SKIP no user namespaces here")
else:
    p = namespace()
    try:
        r = json.loads(p.stdout)
    except ValueError:
        r = {}
        print(p.stdout[-1500:], p.stderr[-3000:])
    if os.environ.get("VERBOSE"):
        print(json.dumps(r, indent=1), p.stderr[-2000:])
    g = lambda k: r.get(k) if isinstance(r.get(k), dict) else {}
    ok(g("wrong").get("why") == "current" and r.get("wrong_kept"), "real PAM: a wrong current password changes nothing %s" % r.get("wrong"))
    ok(g("root").get("why") == "account", "root's own password can't be changed through it")
    ok(g("good").get("synced") is True, "real files: written to disk before the answer")
    ok(g("good").get("ok") is True and r.get("changed"), "real PAM: the change works %s %s" % (r.get("good"), r.get("err")))
    ok(g("good").get("letters") and r.get("letters") and r.get("record") == "password", "the lock and the prompts open on letters")
    ok(g("old_refused").get("why") == "current", "the old password no longer works")
    ok(g("gate").get("why") == "restored" and r.get("gate_restored"), "real PAM refuses the new one: the old hash is back %s" % r.get("gate"))
    ok(g("still_works").get("ok") is True, "and the password from before still works")
    ok(r.get("mode") == "0o600", "the shadow file keeps its mode")
    logged = (r.get("log") or "") + p.stderr
    ok(r and "changed and checked" in logged and not any(s in logged for s in (NEW.decode(), "13579", "nope-nope", "back again", "last one")),
       "nothing it logs has a password in it")

# the client without a service
c = subprocess.run([sys.executable, "-I", CLIENT, "change"], input=OLD + b"\0" + NEW + b"\0", capture_output=True,
                   env={"PATH": "/usr/bin", "HOME": "/nonexistent", "OMAMOBILE_PASSWORD_SOCK": "/nonexistent/s"})
r = json.loads(c.stdout)
ok(c.returncode == 1 and r["changed"] is False, "no service: says nothing was changed")
sys.exit(1 if failures else 0)
