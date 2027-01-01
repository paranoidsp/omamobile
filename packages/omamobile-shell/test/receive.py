# SPDX-License-Identifier: MIT
"""Receiving from own devices: both halves together over a real socket, with a stand-in for tailscale and for the notifications."""
import importlib.machinery
import importlib.util
import http.server
import json
import os
import socket
import socketserver
import stat
import subprocess
import sys
import tempfile
import threading
import types
import time
import urllib.parse

sys.dont_write_bytecode = True
if not os.environ.get("RECEIVE_NS") and subprocess.run(["unshare", "-rm", "true"], capture_output=True).returncode == 0:
    os.environ["RECEIVE_NS"] = "1"        # its own mounts, for a small disk
    os.execvp("unshare", ["unshare", "-rm", sys.executable, "-B", os.path.abspath(__file__)])
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
t = tempfile.mkdtemp()
os.environ.update(HOME=t + "/home", XDG_RUNTIME_DIR=t + "/run", PATH=t + "/bin:" + os.environ["PATH"])
for d in "home", "run", "bin", "box":
    os.mkdir(os.path.join(t, d))


def load(path):
    loader = importlib.machinery.SourceFileLoader(os.path.basename(path).replace("-", "_"), os.path.join(here, path))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(mod)
    return mod


get, rec = load("libexec/omamobile-receive-get"), load("bin/omamobile-receive")
failed = 0


def ok(cond, what):
    global failed
    failed += not cond
    print(("ok - " if cond else "not ok - ") + what, flush=True)


def script(name, body):
    with open(t + "/bin/" + name, "w") as f:
        f.write(body)
    os.chmod(t + "/bin/" + name, 0o755)


script("tailscale", """#!/usr/bin/python3
import json
print(json.dumps({"Self": {"UserID": 7}, "Peer": {"1": {"UserID": 7, "DNSName": "desk.x.ts.net.", "TailscaleIPs": ["100.64.0.9"]},
                                                  "3": {"UserID": 7, "DNSName": "tablet.x.ts.net.", "TailscaleIPs": ["100.64.0.7"]},
                                                  "2": {"UserID": 8, "DNSName": "stranger.x.ts.net.", "TailscaleIPs": ["100.64.0.8"]}}}))
""")
calls, server = set(), {"down": False, "bad": "", "stuck": False, "cut": 0, "slow": 0}


class Inbox(http.server.BaseHTTPRequestHandler):
    """tailscaled's part: the inbox is the folder box, and a file goes only when it is told to."""
    def log_message(self, *_):
        pass

    def address_string(self):
        return "unix"

    def answer(self, code, data=b"", size=None):
        self.send_response(code)
        self.send_header("Content-Length", str(len(data) if size is None else size))
        self.end_headers()
        for at in range(0, len(data), 1 << 16):
            self.wfile.write(data[at:at + (1 << 16)])
            time.sleep(server["slow"])

    def go(self):
        url = urllib.parse.urlsplit(self.path)
        name = urllib.parse.unquote(url.path[len(get.FILES):])
        calls.add((self.command, "one" if name else "list"))
        try:
            if server["down"]:
                return self.answer(500)
            assert url.path.startswith(get.FILES) and "/" not in name
            if not name:
                end = time.time() + min(5, int(url.query.split("=")[1]))
                while time.time() < end and not os.listdir(t + "/box"):
                    time.sleep(0.02)
                return self.answer(200, json.dumps([{"Name": n, "Size": os.path.getsize(t + "/box/" + n)} for n in sorted(os.listdir(t + "/box"))] or None).encode())
            if name == server["bad"]:
                return self.answer(500)
            if self.command == "DELETE" and server["stuck"]:
                server["stuck"] = False
                os.unlink(t + "/box/" + name)
                return self.answer(500)
            if self.command == "DELETE":
                os.unlink(t + "/box/" + name)
                return self.answer(204)
            with open(t + "/box/" + name, "rb") as f:
                data = f.read()
            if server["cut"]:
                server["cut"] -= 1
                return self.answer(200, data[:3], len(data))
            self.answer(200, data)
        except (BrokenPipeError, ConnectionResetError):
            pass
    do_GET = do_DELETE = do_POST = do_PUT = do_PATCH = go


class Daemon(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True


daemon = Daemon(t + "/tailscaled", Inbox)
threading.Thread(target=daemon.serve_forever, daemon=True).start()
script("omarchy-notification-send", "#!/usr/bin/python3\nimport json, sys\nopen(%r, 'a').write(json.dumps(sys.argv[1:]) + '\\n')\nprint(41)\n" % (t + "/notes"))
script("xdg-open", "#!/bin/sh\necho \"$1\" >> %s/opened\n" % t)
script("wl-copy", "#!/bin/sh\ncat > %s/copied\nsleep 8 &\n" % t)       # as the real one: something stays behind
script("omamobile-share", "#!/bin/sh\necho \"$*\" >> %s/shared\ncat >> %s/shared\n" % (t, t))
script("systemctl", "#!/bin/sh\necho \"$*\" >> %s/systemctl\n" % t)
script("xdg-user-dir", "#!/bin/sh\necho $HOME\n")
get.TAILSCALED, get.RETRY, get.AGAIN = t + "/tailscaled", (0.05,), (0.1,)
log = {"text": "peerapi: got put of <=1KB in 0s from 100.64.0.9/0xabc\n"}
real_run = subprocess.run
get.subprocess.run = lambda argv, **k: subprocess.CompletedProcess(argv, 0, log["text"], "") if argv[0] == "/usr/bin/journalctl" else \
    real_run([t + "/bin/tailscale" if argv[0] == "/usr/bin/tailscale" else argv[0], *argv[1:]], **k)

DOWN = t + "/home/Downloads"


def lines(name):
    try:
        with open(os.path.join(t, name)) as f:
            return f.read().splitlines()
    except OSError:
        return []


def put(name, data=b"hello"):
    with open(t + "/.put", "wb") as f:
        f.write(data)
    until(lambda: not os.path.exists(os.path.join(t, "box", name)))      # tailscaled gives a second one another name
    os.rename(t + "/.put", os.path.join(t, "box", name))


def until(cond):
    end = time.time() + 10
    while time.time() < end:
        if cond():
            return True
        time.sleep(0.02)
    return False


def content(name):
    try:
        with open(os.path.join(DOWN, name), "rb") as f:
            return f.read()
    except OSError:
        return None


class Pair:
    """The helper and the user's side, connected as systemd's socket does it."""
    def __enter__(self):
        self.listen = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        rec.SOCKET = tempfile.mktemp(dir=t)
        self.listen.bind(rec.SOCKET)
        self.listen.listen()
        self.ends = []
        self.user = threading.Thread(target=self.side, daemon=True)
        self.user.start()
        self.root = self.listen.accept()[0]
        self.helper = threading.Thread(target=lambda: (get.main(self.root), self.root.close()), daemon=True)
        self.helper.start()
        return self

    def side(self):
        self.ends.append(rec.run())

    def __exit__(self, *_):
        self.root.shutdown(socket.SHUT_RDWR)
        self.helper.join(10)
        self.user.join(10)
        self.over = not self.helper.is_alive() and not self.user.is_alive()
        self.listen.close()


# ---- waiting before it was switched on, then one by one
put("early.pdf")
with Pair() as p:
    ok(until(lambda: content("early.pdf") == b"hello"), "what came before it was switched on is delivered")
    ok(until(lambda: len(lines("notes")) == 1) and "A file has come" in lines("notes")[0], "its sender isn't guessed")
    put("a b.png", b"x" * 2500000)
    ok(until(lambda: len(lines("notes")) == 2) and content("a b.png") == b"x" * 2500000, "a file goes to the downloads folder, whole")
    note = json.loads(lines("notes")[1])
    ok("A file from desk" in note and "Picture, 2.5 MB, in Downloads" in note, "the notification names the own device")
    ok(all("a b" not in w for w in note[:note.index("--action")]), "and not the file: the lock screen shows it")
    ok(note[note.index("--action"):] == ["--action", "Open", "omamobile-receive", "open", "--with", DOWN + "/a b.png"], "its button opens it")
    ok(not os.path.exists(t + "/opened"), "nothing was opened by itself")
    ok(stat.S_IMODE(os.stat(DOWN + "/a b.png").st_mode) & 0o111 == 0, "never a program")
    put("a b.png", b"second")
    ok(until(lambda: content("a b (1).png") == b"second") and len(content("a b.png")) == 2500000, "a taken name isn't replaced")
    ok(until(lambda: len(lines("notes")) == 3) and "2 files from desk" in json.loads(lines("notes")[2]) and "-r" in json.loads(lines("notes")[2]), "files that come together share one notification")
    os.symlink(t + "/victim", DOWN + "/link.txt")
    put("link.txt")
    ok(until(lambda: content("link (1).txt") == b"hello") and not os.path.exists(t + "/victim"), "a link with that name isn't followed")
    put(" .bashrc")
    ok(until(lambda: content("bashrc") == b"hello") and not [n for n in os.listdir(DOWN) if n[0] in ". "], "no hidden files")
    ok(until(lambda: not os.listdir(t + "/box")), "what is saved is removed from Tailscale")

    # ---- texts
    before = sorted(os.listdir(DOWN))
    put("shared.txt", "made up, zwei Wörter\nand a line".encode())
    n = len(lines("notes"))
    ok(until(lambda: any("A text from desk" in x for x in lines("notes"))), "a text says so")
    note = next(json.loads(x) for x in lines("notes") if "A text from desk" in x)
    ok(not any("made up" in x for x in lines("notes")) and sorted(os.listdir(DOWN)) == before, "none of its words, and no file in Downloads")
    tid = note[-1]
    kept = os.path.join(t, "run/omamobile-receive", tid)
    ok(stat.S_IMODE(os.stat(kept).st_mode) == 0o600 and stat.S_IMODE(os.stat(os.path.dirname(kept)).st_mode) == 0o700, "it is kept for its owner only")
    ok(rec.main(["copy", tid]) == 0 and open(t + "/copied", "rb").read() == "made up, zwei Wörter\nand a line".encode(), "Copy copies it as it was")
    put("shared (2).txt", b"https://example.com/a?b=c\n")
    ok(until(lambda: "Show link" in lines("notes")[-1]) and not os.path.exists(t + "/opened"), "a link has its own button and isn't opened")
    rec.main(["link", json.loads(lines("notes")[-1])[-1]])
    ok(lines("shared") == ["--link -", "https://example.com/a?b=c"] and not os.path.exists(t + "/opened"), "its button shows it whole, and opens nothing")
    put("shared.txt", b"\xff\xfe\0binary")
    ok(until(lambda: content("shared.txt") == b"\xff\xfe\0binary"), "what isn't a text is saved as a file")
    time.sleep(0.3)
    rec.TOGETHER = 0
    put("notes.txt", b"small")
    ok(until(lambda: "copy-file" in lines("notes")[-1]) and content("notes.txt") == b"small", "a small text file is saved and can be copied")
    began = time.time()
    subprocess.run([sys.executable, "-B", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../bin/omamobile-receive"), "copy-file", DOWN + "/notes.txt"], capture_output=True)
    ok(time.time() - began < 4, "whoever waits for Copy's output isn't held up by wl-copy")

    # ---- half a file
    server["cut"] = 2
    put("half.bin", b"0123456789")
    ok(until(lambda: content("half.bin") == b"0123456789") and content("half (1).bin") is None, "a cut-off file is loaded again, and the half isn't delivered")

    # ---- a text whose notification can't be shown
    until(lambda: not os.listdir(t + "/box"))
    os.rename(t + "/bin/omarchy-notification-send", t + "/bin/away")
    n = len(lines("notes"))
    script("omarchy-notification-send", "#!/bin/sh\nexit 1\n")
    put("shared.txt", b"not lost")
    time.sleep(0.8)
    def holds(x):   # it tries again and again: a file may come or go between the list and the look
        try: return open(os.path.join(t, "run/omamobile-receive", x), "rb").read() == b"not lost"
        except FileNotFoundError: return False
    ok(until(lambda: os.listdir(t + "/box") == ["shared.txt"] and not any(map(holds, os.listdir(t + "/run/omamobile-receive")))),
       "a text without a notification isn't taken")
    os.rename(t + "/bin/away", t + "/bin/omarchy-notification-send")
    ok(until(lambda: len(lines("notes")) == n + 1 and "A text from desk" in lines("notes")[-1]) and until(lambda: not os.listdir(t + "/box")), "it is shown once that works again")

    # ---- tailscaled fails at one file, or says that a removal failed
    server["bad"] = "a-bad.bin"
    put("a-bad.bin")
    put("b-good.bin", b"good")
    ok(until(lambda: content("b-good.bin") == b"good") and content("a-bad.bin") is None, "a file that Tailscale can't give doesn't hold up the next")
    server["bad"] = ""
    ok(until(lambda: content("a-bad.bin") == b"hello") and until(lambda: not os.listdir(t + "/box")), "it comes when that works again")
    server["stuck"] = True
    put("twin.bin", b"one")
    ok(until(lambda: content("twin.bin") == b"one") and until(lambda: not server["stuck"]), "a removal with an error that happened after all")
    time.sleep(0.4)
    put("twin.bin", b"two")
    ok(until(lambda: content("twin (1).bin") == b"two"), "a later file of that name and size is saved, not thrown away")

    # ---- the folder can't be written
    until(lambda: not os.listdir(t + "/box"))
    real, n = rec.save, len(lines("notes"))

    def broken(*_):
        raise PermissionError(13, "Permission denied")
    rec.save = broken
    put("noway.bin")
    ok(until(lambda: len(lines("notes")) > n) and "A file from desk could not be saved" in lines("notes")[-1], "another fault is said too")
    time.sleep(0.5)
    ok(len(lines("notes")) == n + 1 and os.listdir(t + "/box") == ["noway.bin"], "once, and the file waits")
    rec.save = real
    ok(until(lambda: content("noway.bin") == b"hello") and until(lambda: len(lines("notes")) > n + 1), "it is saved when that works again")

    # ---- no room
    real = os.statvfs
    free = lambda n: lambda p: types.SimpleNamespace(f_bavail=n, f_frsize=1, f_blocks=100 * 10**9)
    rec.os = types.SimpleNamespace(**{k: getattr(os, k) for k in dir(os)})
    rec.os.statvfs = free(rec.RESERVE + 2)
    n = len(lines("notes"))
    put("big.bin", b"big")
    ok(until(lambda: len(lines("notes")) > n) and "No room for a file from desk" in lines("notes")[-1], "a file that would take the reserve waits, and that is said")
    put("ok.bin", b"ok")
    ok(until(lambda: content("ok.bin") == b"ok"), "a smaller one behind it comes")
    time.sleep(0.5)
    ok(sum("No room" in x for x in lines("notes")) == 1 and content("big.bin") is None and os.listdir(t + "/box") == ["big.bin"], "said once, and it stays with Tailscale")
    rec.os.statvfs = real
    ok(until(lambda: content("big.bin") == b"big"), "it comes when there is room")
    rec.os = os

    # ---- senders
    time.sleep(0.5)
    line = "peerapi: got put of <=1KB in 0s from %s/0x1\n"
    for ips, want in ([], "has come"), (["100.64.0.9", "100.64.0.7"], "from one of your devices"), (["100.64.0.8"], "from another device"), (["100.64.0.9", "100.64.0.8"], "from another device"):
        log["text"], n = "".join(line % ip for ip in ips), len(lines("notes"))
        put("s.bin")
        until(lambda: len(lines("notes")) > n)
        ok(want in lines("notes")[-1] and "stranger" not in lines("notes")[-1], "sent by %s: %s" % (ips or "nobody known", want))
        until(lambda: not os.listdir(t + "/box"))
    time.sleep(0.2)
ok(p.over and not os.listdir(t + "/box"), "both sides end when one goes")

# ---- switched off while a file is on its way: it stays with Tailscale
put("later.bin")
time.sleep(0.2)
ok(content("later.bin") is None and os.listdir(t + "/box") == ["later.bin"], "switched off, nothing is fetched")
server["down"] = True
with Pair() as p:
    time.sleep(0.5)
    ok(content("later.bin") is None, "Tailscale doesn't answer: it waits")
    server["down"] = False
    ok(until(lambda: content("later.bin") == b"hello"), "and goes on when it is back")
    until(lambda: not os.listdir(t + "/box"))
    listen = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    ok(get.main(listen[0]) == 0, "a second one ends at once")
ok(p.over, "ends again")
ok(calls == {("GET", "list"), ("GET", "one"), ("DELETE", "one")}, "tailscaled is only asked for the list, a file and its removal")

# ---- the real program stopped in the middle of a file, on a small disk if this machine lets us have one
os.unlink(DOWN + "/later.bin")
small = subprocess.run(["mount", "-t", "tmpfs", "-o", "size=20m", "none", DOWN], capture_output=True).returncode == 0 if os.environ.get("RECEIVE_NS") else False
free_before = os.statvfs(DOWN).f_bavail
here_before = sorted(os.listdir(DOWN))


def real_pair():
    listen = socket.socket(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    path = tempfile.mktemp(dir=t)
    listen.bind(path)
    listen.listen()
    user = subprocess.Popen([sys.executable, "-B", os.path.join(here, "bin/omamobile-receive"), "run"], env=dict(os.environ, OMAMOBILE_RECEIVE_SOCKET=path))
    s = listen.accept()[0]
    helper = threading.Thread(target=lambda: (get.main(s), s.close()), daemon=True)
    helper.start()
    return user, helper


if small:
    n = sum("No room" in x for x in lines("notes"))
    put("a-big.bin", b"x" * 30000000)
    user, helper = real_pair()
    ok(until(lambda: sum("No room" in x for x in lines("notes")) == n + 1), "20 MB disk, 30 MB file: said")
    put("b-small.bin", b"small")
    ok(until(lambda: content("b-small.bin") == b"small"), "  a small file after it arrives")
    time.sleep(1)
    ok(sorted(os.listdir(DOWN)) == ["b-small.bin"] and os.statvfs(DOWN).f_bavail * 4096 > 19000000 and sum("No room" in x for x in lines("notes")) == n + 1, "  the disk stays free, nothing is left, said once")
    user.terminate()
    user.wait(10)
    helper.join(10)
    os.unlink(t + "/box/a-big.bin")
    os.unlink(DOWN + "/b-small.bin")
    here_before = []
else:
    print("ok - # SKIP 20 MB disk: no mount here")
server["slow"] = 0.02
put("mid.bin", b"m" * 12000000)
user, helper = real_pair()
time.sleep(1.5)
ok(user.poll() is None and content("mid.bin") is None, "in the middle of a file")
user.terminate()
user.wait(10)
helper.join(10)
ok(sorted(os.listdir(DOWN)) == here_before and os.listdir(t + "/box") == ["mid.bin"] and not helper.is_alive(), "switched off while saving: nothing hidden is left, and Tailscale keeps the file")
server["slow"] = 0
user, helper = real_pair()
ok(until(lambda: content("mid.bin") == b"m" * 12000000), "switched on again it comes whole")
user.terminate()
user.wait(10)

# ---- taps, names, the switch
if small:
    subprocess.run(["umount", DOWN])
rec.main(["open", DOWN + "/nothing"])
open(DOWN + "/x.desktop", "w").close()
rec.main(["open", DOWN + "/x.desktop"])
ok(lines("opened")[-1] == DOWN, "a program isn't run, its folder is shown")
ok(rec.main(["copy", "../../home"]) == 1 and rec.main(["link", "0" * 16]) == 1, "no other file is read as a text")
os.utime(kept, (1, 1))
ok(rec.main(["copy", tid]) == 1 and not os.path.exists(kept), "a text goes after a day")
for bad, good in (("../../x", "_.._x"), ("a\nb\x1b[2J", "a_b_[2J"), ("...", "file"), (" .bashrc", "bashrc"), (". .x ", "x"), ("ü" * 200 + ".jpg", "ü" * 98 + ".jpg")):
    ok(rec.clean_name(bad) == good, "name %.12r" % bad)
rec.main(["setting", "set", "true"])
ok(os.path.exists(t + "/home/.local/state/omarchy/toggles/receive-files") and lines("systemctl")[-1] == "--user restart omamobile-receive.service", "switched on")
rec.main(["setting", "set", "false"])
ok(not os.path.exists(t + "/home/.local/state/omarchy/toggles/receive-files") and lines("systemctl")[-1] == "--user stop omamobile-receive.service", "switched off")
sys.exit(failed > 0)
