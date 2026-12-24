# SPDX-License-Identifier: MIT
"""Receiving from own devices: both halves together over a real socket, with a stand-in for tailscale and for the notifications."""
import importlib.machinery
import importlib.util
import json
import os
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True
here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
t = tempfile.mkdtemp()
os.environ.update(HOME=t + "/home", XDG_RUNTIME_DIR=t + "/run", PATH=t + "/bin:" + os.environ["PATH"])
for d in "home", "run", "bin", "box", "state":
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


# tailscale's inbox is the folder box: a file goes only once it was copied whole. "cut": half of one, then it dies.
script("tailscale", """#!/usr/bin/python3
import json, os, shutil, sys, time
box, args = %r, sys.argv[1:]
if args[0] == "status":
    print(json.dumps({"Self": {"UserID": 7}, "Peer": {"1": {"UserID": 7, "DNSName": "desk.x.ts.net.", "TailscaleIPs": ["100.64.0.9"]},
                                                      "2": {"UserID": 8, "DNSName": "stranger.x.ts.net.", "TailscaleIPs": ["100.64.0.8"]}}}))
    sys.exit()
open(box + "/../calls", "a").write(" ".join(args[:-1]) + "\\n")
if os.path.exists(box + "/../down"):
    sys.exit(1)
while "--wait" in args and not os.listdir(box):
    time.sleep(0.02)
for n in sorted(os.listdir(box)):
    if os.path.exists(box + "/../cut"):
        os.unlink(box + "/../cut")
        open(args[-1] + "/" + n, "wb").write(open(box + "/" + n, "rb").read()[:3])
        sys.exit(1)
    shutil.copyfile(box + "/" + n, args[-1] + "/" + n)
    os.unlink(box + "/" + n)
""" % (t + "/box"))
script("omarchy-notification-send", "#!/usr/bin/python3\nimport json, sys\nopen(%r, 'a').write(json.dumps(sys.argv[1:]) + '\\n')\nprint(41)\n" % (t + "/notes"))
script("xdg-open", "#!/bin/sh\necho \"$1\" >> %s/opened\n" % t)
script("wl-copy", "#!/bin/sh\ncat > %s/copied\n" % t)
script("systemctl", "#!/bin/sh\necho \"$*\" >> %s/systemctl\n" % t)
script("xdg-user-dir", "#!/bin/sh\necho $HOME\n")
get.STATE, get.TAILSCALE, get.RETRY = t + "/state", t + "/bin/tailscale", (0.05,)
log = {"text": "peerapi: got put of <=1KB in 0s from 100.64.0.9/0xabc\n"}
real_run = subprocess.run
get.subprocess.run = lambda argv, **k: subprocess.CompletedProcess(argv, 0, log["text"], "") if argv[0] == "/usr/bin/journalctl" else real_run(argv, **k)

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
    ok(until(lambda: len(lines("notes")) == 1) and "A file from one of your devices" in lines("notes")[0], "its sender isn't guessed")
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
    put(".bashrc")
    ok(until(lambda: content("bashrc") == b"hello"), "no hidden files")
    ok(until(lambda: not [f for _, _, files in os.walk(t + "/state") for f in files if f != "lock"]), "nothing is left at the helper")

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
    ok(until(lambda: "Open link" in lines("notes")[-1]) and not os.path.exists(t + "/opened"), "a link has its own button and isn't opened")
    rec.main(["link", json.loads(lines("notes")[-1])[-1]])
    ok(lines("opened") == ["https://example.com/a?b=c"], "its button opens it")
    put("shared.txt", b"\xff\xfe\0binary")
    ok(until(lambda: content("shared.txt") == b"\xff\xfe\0binary"), "what isn't a text is saved as a file")
    time.sleep(0.3)
    rec.TOGETHER = 0
    put("notes.txt", b"small")
    ok(until(lambda: "copy-file" in lines("notes")[-1]) and content("notes.txt") == b"small", "a small text file is saved and can be copied")

    # ---- half a file
    open(t + "/cut", "w").close()
    put("half.bin", b"0123456789")
    ok(until(lambda: content("half.bin") == b"0123456789") and content("half (1).bin") is None, "a cut-off fetch is done again, and the half isn't delivered")

    # ---- no room
    real, full = rec.save, [2]

    def no_room(*a):
        if full[0]:
            full[0] -= 1
            raise OSError(28, "No space left on device")
        return real(*a)
    rec.save = no_room
    put("big.bin", b"big")
    ok(until(lambda: content("big.bin") == b"big"), "without room it stays at the helper and is tried again")
    ok(sum("could not be saved" in x for x in lines("notes")) == 1, "and that is said once")
    rec.save = real

    # ---- senders
    time.sleep(0.5)
    for text, want in (("", "one of your devices"), (log["text"] + "peerapi: got put of <=1KB in 0s from 100.64.0.7/0x1\n", "one of your devices"),
                       ("peerapi: got put of <=1KB in 0s from 100.64.0.8/0x1\n", "one of your devices")):
        log["text"], n = text, len(lines("notes"))
        put("s.bin")
        until(lambda: len(lines("notes")) > n)
        ok(want in lines("notes")[-1] and "stranger" not in lines("notes")[-1], "unclear who sent it: no name")
    time.sleep(0.2)
ok(p.over and not os.listdir(t + "/box"), "both sides end when one goes")

# ---- switched off while a file is on its way: it stays with Tailscale
put("later.bin")
time.sleep(0.2)
ok(content("later.bin") is None and os.listdir(t + "/box") == ["later.bin"], "switched off, nothing is fetched")
open(t + "/down", "w").close()
with Pair() as p:
    time.sleep(0.5)
    ok(content("later.bin") is None, "Tailscale doesn't answer: it waits")
    os.unlink(t + "/down")
    ok(until(lambda: content("later.bin") == b"hello"), "and goes on when it is back")
    listen = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
    ok(get.main(listen[0]) == 0, "a second one ends at once")
ok(p.over, "ends again")
ok(set(lines("calls")) == {"file get --conflict=rename", "file get --wait --conflict=rename"}, "tailscale is only asked for files")

# ---- taps, names, the switch
rec.main(["open", DOWN + "/nothing"])
open(DOWN + "/x.desktop", "w").close()
rec.main(["open", DOWN + "/x.desktop"])
ok(lines("opened")[-1] == DOWN, "a program isn't run, its folder is shown")
ok(rec.main(["copy", "../../home"]) == 1 and rec.main(["link", "0" * 16]) == 1, "no other file is read as a text")
os.utime(kept, (1, 1))
ok(rec.main(["copy", tid]) == 1 and not os.path.exists(kept), "a text goes after a day")
for bad, good in (("../../x", "_.._x"), ("a\nb\x1b[2J", "a_b_[2J"), ("...", "file"), ("ü" * 200 + ".jpg", "ü" * 98 + ".jpg")):
    ok(rec.clean_name(bad) == good, "name %.12r" % bad)
rec.main(["setting", "set", "true"])
ok(os.path.exists(t + "/home/.local/state/omarchy/toggles/receive-files") and lines("systemctl")[-1] == "--user restart omamobile-receive.service", "switched on")
rec.main(["setting", "set", "false"])
ok(not os.path.exists(t + "/home/.local/state/omarchy/toggles/receive-files") and lines("systemctl")[-1] == "--user stop omamobile-receive.service", "switched off")
sys.exit(failed > 0)
