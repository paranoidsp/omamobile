#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The lock pattern's verifier, PAM helper, CLI and password-stack setup,
offline in a scratch prefix. The tester plays root there
(OMAMOBILE_PATTERN_ROOT_UID); unix_chkpwd is a fake that knows one password.
The test patterns below are throwaway values for this test only."""
import json
import os
import pwd
import shutil
import socket
import subprocess
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
PKG = os.path.dirname(HERE)
VERIFY = os.path.join(PKG, "lib", "lock-pattern-verify")
HELPER = os.path.join(PKG, "lib", "lock-pattern-pam")
CLI = os.path.join(PKG, "bin", "omamobile-pattern")
SETUP = os.path.join(PKG, "lib", "lock-pattern-setup")
ME = pwd.getpwuid(os.getuid()).pw_name
TEST_PATTERN = "14789"       # an L, throwaway
OTHER = "3578"
failures = 0


def ok(cond, what):
    global failures
    print(("ok - " if cond else "not ok - ") + what)
    if not cond:
        failures += 1


t = tempfile.mkdtemp()
prefix = os.path.join(t, "root")
os.makedirs(prefix + "/etc/pam.d")
chk = os.path.join(t, "unix_chkpwd")
with open(chk, "w") as f:
    # exit 0 only for the right user and the right password, NUL-terminated
    f.write("#!/bin/sh\n[ \"$1\" = \"%s\" ] && [ \"$2\" = nonull ] || exit 7\n"
            "[ \"$(head -c 64 | tr '\\0' '\\n')\" = \"right-pw\" ] && exit 0\nexit 7\n" % ME)
os.chmod(chk, 0o755)
clock = [1_800_000_000.0]


def env(root_uid=None):
    e = dict(os.environ)
    e.update(OMAMOBILE_PATTERN_ROOT=prefix, OMAMOBILE_PATTERN_CHKPWD=chk,
             OMAMOBILE_PATTERN_NOW=str(clock[0]),
             OMAMOBILE_PATTERN_ROOT_UID=str(os.getuid() if root_uid is None else root_uid))
    return e


def v(line, secret=b"", as_root=True):
    p = subprocess.run([sys.executable, "-I", VERIFY], input=line.encode() + b"\n" + secret,
                       capture_output=True, env=env(None if as_root else 99999), timeout=60)
    return p.stdout.decode().strip()


def reboot():
    shutil.rmtree(prefix + "/run", ignore_errors=True)


def logged():
    return True


# -- unset
ok(v("STATE") == "UNSET", "no pattern: UNSET")
ok(v("CHECK " + TEST_PATTERN) == "UNSET", "no pattern: a check says UNSET")
ok(v("PASSWORD", b"anything") == "OK", "no pattern: the password report is a no-op")

# -- enrolment
ok(v("ENROL " + ME, b"1123").startswith("NO"), "a repeated dot is refused")
ok(v("ENROL " + ME, b"123").startswith("NO"), "three dots are refused")
ok(v("ENROL " + ME, b"12a4").startswith("NO"), "a non-digit is refused")
ok(v("ENROL nosuchuser-xyz", TEST_PATTERN.encode()).startswith("NO"), "an unknown user is refused")
ok(v("ENROL " + ME, TEST_PATTERN.encode(), as_root=False) == "NO", "only root enrols")
ok(v("ENROL " + ME, TEST_PATTERN.encode() + b"\n") == "OK", "root enrols a pattern")
h = prefix + "/etc/omamobile/lock-pattern"
st = os.stat(h)
rec = json.load(open(h))
ok(st.st_mode & 0o777 == 0o600, "the hash file is 0600")
ok(rec["kdf"] == "scrypt" and rec["n"] >= 16384 and len(bytes.fromhex(rec["salt"])) == 16, "scrypt, 16-byte salt")
ok(TEST_PATTERN not in open(h).read(), "the pattern itself is not in the file")

# -- password first after boot
ok(v("STATE", as_root=False) == "PASSWORD boot", "after a restart the password comes first")
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "PASSWORD boot", "the right pattern does not unlock before the password")
ok(v("PASSWORD", b"wrong-pw\0", as_root=False) == "NO", "a wrong password proof is refused")
ok(v("STATE", as_root=False) == "PASSWORD boot", "and changes nothing")
ok(v("PASSWORD", b"right-pw\0", as_root=False) == "OK", "the password, used at the lock, is recorded")
ok(v("STATE", as_root=False) == "READY", "then the pattern is ready")

# -- right and wrong
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "OK", "the right pattern unlocks")
ok(v("CHECK " + OTHER, as_root=False) == "NO 4", "a wrong pattern: NO, 4 before a wait")
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "OK", "the right one clears the count")
ok(v("CHECK 12x4", as_root=False).startswith("NO"), "a malformed pattern is refused")

# -- backoff: 5 wrong -> 30 s, doubling; 10 -> password
replies = [v("CHECK " + OTHER, as_root=False) for _ in range(5)]
ok(replies[:4] == ["NO 4", "NO 3", "NO 2", "NO 1"] and replies[4] == "WAIT 30", "the 5th wrong pattern starts a 30 s wait (%s)" % replies)
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "WAIT 30", "during the wait even the right pattern is not tried")
ok(v("STATE", as_root=False) == "WAIT 30", "the lock reads the countdown")
clock[0] += 12
ok(v("STATE", as_root=False) == "WAIT 18", "the countdown runs")
clock[0] += 19
ok(v("CHECK " + OTHER, as_root=False) == "WAIT 60", "the 6th wrong one waits 60 s")
clock[0] += 61
ok(v("CHECK " + OTHER, as_root=False) == "WAIT 120", "the 7th 120 s")
clock[0] += 121
ok(v("CHECK " + OTHER, as_root=False) == "WAIT 240", "the 8th 240 s")
clock[0] += 241
ok(v("CHECK " + OTHER, as_root=False) == "WAIT 480", "the 9th 480 s")
clock[0] += 481
ok(v("CHECK " + OTHER, as_root=False) == "PASSWORD lockout", "the 10th turns the pattern off")
clock[0] += 86400
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "PASSWORD lockout", "a lockout does not time out")
ok(v("PASSWORD", b"right-pw\0", as_root=False) == "OK", "the password ends the lockout")
ok(v("CHECK " + TEST_PATTERN, as_root=False) == "OK", "and the pattern works again")

# -- 72 h, clock going back, restart, remote lock
clock[0] += 72 * 3600 + 1
ok(v("STATE", as_root=False) == "PASSWORD timeout", "72 h after the password, it is asked again")
ok(v("PASSWORD", b"right-pw\0", as_root=False) == "OK" and v("STATE", as_root=False) == "READY", "and then the pattern is back")
clock[0] -= 3600
ok(v("STATE", as_root=False) == "PASSWORD timeout", "a clock that went back an hour asks for the password")
clock[0] += 3600
reboot()
ok(v("STATE", as_root=False) == "PASSWORD boot", "a restart asks for the password")
v("PASSWORD", b"right-pw\0", as_root=False)
ok(v("REQUIRE remote", as_root=False) == "NO", "only root can demand the password")
ok(v("REQUIRE remote") == "OK" and v("STATE", as_root=False) == "PASSWORD remote", "root (a remote lock) demands the password")
v("PASSWORD", b"right-pw\0", as_root=False)
ok(v("STATE", as_root=False) == "READY", "the password clears it")

# -- the test devices' attestation (dev flag, as 0050)
reboot()
ok(v("ATTEST") == "NO", "attest: refused without the dev flag")
open(prefix + "/etc/omamobile/dev-unlock", "w").close()
ok(v("ATTEST", as_root=False) == "NO", "attest: root only")
os.chmod(prefix + "/etc/omamobile", 0o777)
ok(v("ATTEST") == "NO", "attest: refused when the flag's directory is writable by others")
os.chmod(prefix + "/etc/omamobile", 0o755)
ok(v("ATTEST") == "OK" and v("STATE", as_root=False) == "READY", "attest on a test device: as if the password was used")
os.unlink(prefix + "/etc/omamobile/dev-unlock")

# -- the password interval from the policy file (the lock.password_after_hours setting)
pol = prefix + "/etc/omamobile/lock-pattern-policy.json"
v("PASSWORD", b"right-pw\0", as_root=False)
open(pol, "w").write('{"password_after_hours": 24}\n')
os.chmod(pol, 0o644)
clock[0] += 25 * 3600
ok(v("STATE", as_root=False) == "PASSWORD timeout", "policy 24 h: the password is due after 25 h")
v("PASSWORD", b"right-pw\0", as_root=False)
open(pol, "w").write('{"password_after_hours": 1}\n')
clock[0] += 23 * 3600
ok(v("STATE", as_root=False) == "READY", "policy below 24 h is clamped to 24 h")
open(pol, "w").write('{"password_after_hours": 168}\n')
clock[0] += 100 * 3600
ok(v("STATE", as_root=False) == "READY", "policy 168 h: still ready after 123 h")
os.chmod(pol, 0o666)
ok(v("STATE", as_root=False) == "PASSWORD timeout", "a policy file others can write is ignored (72 h)")
os.unlink(pol)
v("PASSWORD", b"right-pw\0", as_root=False)
ok(json.loads(v("INFO"))["password_after_hours"] == 72, "INFO reports the interval")

# -- the file must be root's alone
os.chmod(h, 0o644)
ok(v("STATE", as_root=False) == "UNSET", "a hash file others can read is not used (the password unlocks)")
os.chmod(h, 0o600)
with open(prefix + "/var/lib/omamobile/lock-pattern/state.json", "w") as f:
    f.write("{garbage")
ok(v("STATE", as_root=False) == "PASSWORD timeout", "a damaged count file asks for the password (and is no lockout)")
v("PASSWORD", b"right-pw\0", as_root=False)
ok(v("STATE", as_root=False) == "READY", "the password rewrites it")
ok(v("INFO", as_root=False) == "NO", "INFO is root's")
info = json.loads(v("INFO"))
ok(info["set"] and info["user"] == ME and "hash" not in info and "salt" not in info, "INFO has no secrets")

# -- the PAM helper and the CLI through a real socket
sock = os.path.join(t, "lp.sock")
srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
srv.bind(sock)
srv.listen(8)
stop = [False]


def serve():
    while not stop[0]:
        try:
            c, _ = srv.accept()
        except OSError:
            return
        subprocess.run([sys.executable, "-I", VERIFY], stdin=c, stdout=c, stderr=subprocess.DEVNULL,
                       env=env(99999), timeout=60)
        c.close()


th = threading.Thread(target=serve, daemon=True)
th.start()
he = dict(os.environ, OMAMOBILE_PATTERN_SOCK=sock)


def helper(mode, secret):
    return subprocess.run([sys.executable, "-I", HELPER, mode], input=secret, env=he, capture_output=True).returncode


ok(helper("check", TEST_PATTERN.encode() + b"\0") == 0, "pam helper: the right pattern -> exit 0 (over the socket, SO_PEERCRED)")
ok(helper("check", OTHER.encode() + b"\0") == 1, "pam helper: a wrong one -> 1")
ok(helper("check", b"right-pw\0") == 1, "pam helper: a password is never sent as a pattern")
ok(helper("password", b"right-pw\0") == 0, "pam helper: the password report")
ok(helper("password", b"bad\0") == 1, "pam helper: a wrong password report fails")
he2 = dict(he, OMAMOBILE_PATTERN_SOCK=os.path.join(t, "absent.sock"))
ok(subprocess.run([sys.executable, "-I", HELPER, "check"], input=TEST_PATTERN.encode(), env=he2).returncode == 1,
   "pam helper: verifier down -> 1 (the lock shows the password)")
ce = dict(he, OMAMOBILE_PATTERN_VERIFY=VERIFY, OMAMOBILE_PATTERN_ROOT=prefix)
out = subprocess.run([sys.executable, "-I", CLI, "state"], env=ce, capture_output=True, text=True).stdout.strip()
ok(out == "ready", "cli state: ready (%s)" % out)
out = subprocess.run([sys.executable, "-I", CLI, "state"], env=dict(ce, OMAMOBILE_PATTERN_SOCK=os.path.join(t, "absent.sock")),
                     capture_output=True, text=True).stdout.strip()
ok(out == "unset", "cli state: verifier down reads as unset (password view)")
out = subprocess.run([sys.executable, "-I", CLI, "settings", "get"], env=ce, capture_output=True, text=True).stdout.strip()
ok(json.loads(out or "{}") == {"pattern": True, "password_after_hours": 72}, "cli settings get (%s)" % out)
p = subprocess.run([sys.executable, "-I", CLI, "set"], env=ce, input=TEST_PATTERN, capture_output=True, text=True)
ok(p.returncode != 0 and "sudo" in p.stderr, "cli set needs root")
stop[0] = True
srv.close()

# -- the password stack: the line goes last in auth; v2 is replaced
omarchy = """#%PAM-1.0
auth       required                    pam_faillock.so preauth silent deny=10 unlock_time=120
-auth      [success=2 default=ignore]  pam_systemd_home.so
auth       [success=1 default=bad]     pam_unix.so try_first_pass nullok
auth       [default=die]               pam_faillock.so authfail deny=10 unlock_time=120
auth       optional                    pam_permit.so
auth       required                    pam_env.so
auth       required                    pam_faillock.so authsucc
account    include                     system-local-login
"""
f = prefix + "/etc/pam.d/omarchy-lock-password"
open(f, "w").write(omarchy)
r = subprocess.run(["bash", SETUP, "--root", prefix], capture_output=True, text=True)
lines = open(f).read().splitlines()
ok(r.returncode == 0 and "lock-pattern-pam password" in lines[8] and lines[7].endswith("authsucc") and lines[9].startswith("account"),
   "setup: the password-used line follows the last auth line")
subprocess.run(["bash", SETUP, "--root", prefix], capture_output=True)
ok(open(f).read().count("lock-pattern-pam password") == 1, "setup: run twice, one line")
subprocess.run(["bash", SETUP, "--root", prefix, "--remove"], capture_output=True)
ok(open(f).read() == omarchy, "setup --remove gives Omarchy's file back")
v2 = omarchy.replace("auth       [default=die]", "auth       [success=1 default=bad]     pam_exec.so quiet expose_authtok /usr/libexec/mobile-os-pattern-auth check\nauth       [default=die]")
open(f, "w").write("# Omarchy lock screen + mobile-os pattern v2\n" + v2)
r = subprocess.run(["bash", SETUP, "--root", prefix], capture_output=True, text=True)
s = open(f).read()
ok("mobile-os-pattern-auth" not in s and "pam_unix.so" in s and "lock-pattern-pam password" in s
   and os.path.exists(f + ".mobile-os-pattern.bak"), "setup: mobile-os's earlier pattern stack is replaced by Omarchy's (%s)" % r.stdout.strip())

# -- a restart: omamobile-set applies the settings again and must leave a drawn pattern alone. The real CLI (as root of a
#    user namespace), verifier and omamobile-set, with an /etc, home and journal of their own.
SET = os.path.join(PKG, "..", "omamobile-settings", "bin", "omamobile-set")
if not os.path.exists(SET) or subprocess.run(["unshare", "-r", "true"], capture_output=True).returncode != 0:
    print("ok - a restart leaves a drawn pattern alone # SKIP needs omamobile-settings beside this package and user namespaces")
else:
    d = os.path.join(t, "restart"); prefix = d + "/root"
    os.makedirs(prefix + "/etc/pam.d"); os.makedirs(d + "/schema"); os.makedirs(d + "/home")
    clock[0] = 1_900_000_000.0
    se = {"PATH": "/usr/bin", "HOME": d + "/home", "USER": ME, "OMAMOBILE_SETTINGS_SCHEMA_DIRS": d + "/schema", "OMAMOBILE_SETTINGS_TEST": "1",
          "OMAMOBILE_SETTINGS_TRUST_DIRS": d + "/schema", "OMAMOBILE_SETTINGS_REPO": d + "/repo", "OMAMOBILE_SETTINGS_STATE": d + "/state"}
    pat, rec = d + "/omamobile-pattern", d + "/record"
    pe = "OMAMOBILE_PATTERN_ROOT=%s OMAMOBILE_PATTERN_CHKPWD=%s OMAMOBILE_PATTERN_NOW=%s OMAMOBILE_PATTERN_ROOT_UID=0 OMAMOBILE_PATTERN_VERIFY=%s OMAMOBILE_PATTERN_RECORD=%s" % (prefix, chk, clock[0], VERIFY, rec)
    open(pat, "w").write("#!/bin/sh\necho \"$*\" >> %s/calls\n[ \"$(id -u)\" = 0 ] || exec unshare -r \"$0\" \"$@\"\nexec env %s %s -I %s \"$@\"\n" % (d, pe, sys.executable, CLI))
    open(rec, "w").write("#!/bin/sh\nexec env -i %s %s -B %s \"$@\"\n" % (" ".join("%s=%s" % kv for kv in se.items()), sys.executable, SET))
    os.chmod(pat, 0o755); os.chmod(rec, 0o755)
    toml = open(os.path.join(PKG, "settings.d", "50-lock.toml")).read()
    open(d + "/schema/50-lock.toml", "w").write(toml.replace("/usr/bin/omamobile-pattern", pat))

    def oset(*a):
        return subprocess.run([sys.executable, "-B", SET] + list(a), capture_output=True, text=True, env=se, timeout=60)

    def there():
        return os.path.exists(prefix + "/etc/omamobile/lock-pattern") and json.loads(subprocess.run([pat, "settings", "get"], capture_output=True, text=True).stdout or "{}").get("pattern") is True

    def works():
        return v("PASSWORD", b"right-pw") == "OK" and v("CHECK " + TEST_PATTERN) == "OK"

    def tag_phone():
        ref = subprocess.run(["git", "-C", d + "/repo", "for-each-ref", "--format=%(refname:short)", "refs/heads"], capture_output=True, text=True).stdout.split()
        return next(x for x in ref if x.startswith("phone/"))[6:] + "/20260101-000000"

    def draw():
        return subprocess.run([pat, "set", "--user", ME], input=TEST_PATTERN + "\n", capture_output=True, text=True)

    r = oset("set", "lock.password_after_hours", "48")
    before = json.loads(r.stdout or "{}").get("commit") or ""
    ok(r.returncode == 0 and before, "restart: a setting from before the pattern (%s)" % (r.stdout + r.stderr).strip()[-200:])
    r = draw()
    ok(r.returncode == 0 and there() and "note:" not in r.stderr, "restart: a pattern is drawn (%s)" % (r.stdout + r.stderr).strip()[-300:])
    ok(json.loads(oset("get", "lock.pattern", "--json").stdout or "{}").get("value") is True or "true" in oset("get", "lock.pattern").stdout, "restart: and the settings journal knows it")
    v("PASSWORD", b"right-pw")
    for i in (1, 2):
        reboot()
        r = oset("restore")
        ok(r.returncode == 0 and there(), "restart %d: the pattern is still there (%s)" % (i, (r.stdout + r.stderr).strip()[-200:]))
        ok(v("CHECK " + TEST_PATTERN).startswith("PASSWORD"), "restart %d: the password is asked first" % i)
        ok(works(), "restart %d: then the pattern works" % i)
    ok(json.loads(subprocess.run([pat, "settings", "get"], capture_output=True, text=True).stdout)["password_after_hours"] == 48, "restart: how often the password is asked stays as set")
    oset("set", "lock.password_after_hours", "96")
    for a in (["undo", "lock.pattern"], ["reset", "lock.pattern"], ["rollback", "--to", before]):
        r = oset(*a)
        if a[0] == "rollback":
            ok(r.returncode == 0 and oset("get", "lock.password_after_hours").stdout.strip() == "48", "a rollback to before the pattern is made (%s)" % (r.stdout + r.stderr).strip()[-200:])
        ok(there() and works(), "%s doesn't delete it (%s)" % (" ".join(a), (r.stdout + r.stderr).strip()[-160:]))
    oset("set", "lock.password_after_hours", "96")
    subprocess.run(["git", "-C", d + "/repo", "tag", "good/" + tag_phone(), before], check=True)
    said = "".join(oset("restore").stderr for _ in range(3))
    ok("rolling back" in said and oset("get", "lock.password_after_hours").stdout.strip() == "48", "three bad starts: back to the last good settings (%s)" % said.strip()[-200:])
    ok(there() and works(), "and the pattern is still there and works")
    r = oset("set", "lock.pattern", "false")
    ok(r.returncode == 0 and not there() and v("STATE") == "UNSET", "an explicit off does (%s)" % (r.stdout + r.stderr).strip()[-160:])
    ok(draw().returncode == 0 and oset("restore").returncode == 0 and there(), "drawn again after an off: a restart keeps it")
    ok(TEST_PATTERN not in subprocess.run(["git", "-C", d + "/repo", "log", "--all", "-p"], capture_output=True, text=True).stdout + open(d + "/calls").read(), "the pattern itself is in no journal")

shutil.rmtree(t)
print("lock-pattern: %d failure(s)" % failures)
sys.exit(1 if failures else 0)
