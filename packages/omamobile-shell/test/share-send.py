# SPDX-License-Identifier: MIT
"""libexec/omamobile-share-send, the root side of "send to an own computer": what it refuses."""
import importlib.machinery
import importlib.util
import json
import os
import socket
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("send", os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "libexec", "omamobile-share-send"))
mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("send", loader))
loader.exec_module(mod)
failed = 0


def ok(cond, what):
    global failed
    failed += not cond
    print(("ok - " if cond else "not ok - ") + what)


t = tempfile.mkdtemp()
with open(t + "/f", "w") as f:
    f.write("hello")
peer = lambda name, **k: dict({"DNSName": name + ".x.ts.net.", "UserID": 7, "Online": True, "TaildropTarget": 1, "TailscaleIPs": ["100.64.0.9"]}, **k)
STATUS = {"Self": {"UserID": 7, "CapMap": {mod.SHARING: None}}, "Peer": dict(enumerate([
    peer("desk"), peer("friend", UserID=8), peer("server", Tags=["tag:x"]), peer("asleep", Online=False), peer("phone", TaildropTarget=6)]))}
ran, state = [], {"locked": "false"}


def fake(argv, **k):
    ran.append((argv, k))
    if argv[1] == "file":
        k["stdin"].read()
    out = {"/usr/bin/omarchy-shell": state["locked"], "/usr/bin/tailscale": json.dumps(STATUS)}[argv[0]]
    return subprocess.CompletedProcess(argv, 0, out, "")


made = []
Popen, mod.subprocess.Popen = subprocess.Popen, lambda argv, **k: made.append(k)
mod.read_as(os.getuid(), 0)
mod.subprocess.Popen = Popen
ok(made[0]["user"] == os.getuid() and made[0]["extra_groups"] == [], "the file is read as the caller: in /proc and /sys the kernel asks who reads, not who opened")
mod.subprocess.run = fake
read = {"with": "cat"}
mod.read_as = lambda uid, fd: subprocess.Popen([read["with"]], stdin=fd, stdout=subprocess.PIPE)      # only root can become someone


def ask(to="desk.x.ts.net", name="a b.txt", flags=os.O_RDONLY, path=t + "/f", raw=None):
    """(the answer, the arguments of the sending, or None)"""
    ran.clear()
    a, b = socket.socketpair()
    fds = [os.open(path, flags)] if path else []
    socket.send_fds(a, [json.dumps({"to": to, "name": name}).encode() if raw is None else raw], fds)
    mod.main(b)
    b.close()
    return a.recv(1000).decode(), next((x[0] for x in ran if x[0][1:3] == ["file", "cp"]), None)


ok(ask() == ("ok", ["/usr/bin/tailscale", "file", "cp", "--update-interval=0", "--name=a b.txt", "-", "100.64.0.9:"]), "an own computer gets the opened file, by its address")
read["with"] = "false"
ok(ask()[0] == "The file could not be read to its end.", "half a file isn't called sent")
read["with"] = "cat"
ask()
ok(ran[0][1]["user"] == os.getuid() and ran[0][1]["extra_groups"] == [], "the lock is asked as the caller")
for who in "friend", "server", "asleep", "phone", "nobody", "", "desk", "--targets":
    ok(ask(to=who and who + ".x.ts.net" if who not in ("desk", "--targets") else who)[1] is None, "nothing goes to %r" % who)
for name in "../x", "a/b", "", ".", "..", "a\nb", "x" * 256, 5, None:
    ok(ask(name=name)[1] is None, "refused as a name: %.20r" % (name,))
ok(ask(flags=os.O_PATH)[1] is None and ask(flags=os.O_WRONLY)[1] is None, "a descriptor that can't read proves nothing")
ok(ask(path=t)[1] is None and ask(path="/dev/null")[1] is None and ask(path=None)[1] is None, "files only")
ok(all(ask(raw=x)[1] is None for x in (b"{", b"[]", b"5", b"{}", b"\xff")), "a request that isn't one")
for word in "true", "", "Function not found.":
    state["locked"] = word
    ok(ask() == ("The phone is locked.", None), "locked (%r): nothing is sent" % word)
sys.exit(failed > 0)
