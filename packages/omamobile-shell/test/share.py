# SPDX-License-Identifier: MIT
"""omamobile-share with stand-ins for everything that leaves the phone."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import stat
import struct
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "bin", "omamobile-share")
loader = importlib.machinery.SourceFileLoader("share", TOOL)
mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("share", loader))
sys.dont_write_bytecode = True
loader.exec_module(mod)
failed = 0


def ok(cond, what):
    global failed
    failed += not cond
    print(("ok - " if cond else "not ok - ") + what)


t = tempfile.mkdtemp()
b = t + "/bin"
os.makedirs(b)
os.makedirs(t + "/run", 0o700)
# Each stand-in writes its name and arguments, one JSON line, and its input.
STUB = """#!/usr/bin/env python3
import json, os, sys
n, T = os.path.basename(sys.argv[0]), %r
if n == "omarchy-shell" and sys.argv[1:] == ["lock", "isLocked"]:
    print(open(T + "/locked").read()); sys.exit()
if n == "tailscale":
    print(open(T + "/status").read()); sys.exit()
if n == "wl-paste":
    if "--list-types" in sys.argv: print(open(T + "/types").read())
    else: sys.stdout.buffer.write(open(T + "/clip", "rb").read())
    sys.exit()
if n == "wl-copy": open(T + "/copied", "wb").write(sys.stdin.buffer.read())
open(T + "/calls", "a").write(json.dumps([n] + sys.argv[1:]) + "\\n")
sys.exit(1 if n == "omarchy-tailscale-send" and os.path.exists(T + "/refuse") else 0)
""" % t
for n in ("omarchy-shell", "omarchy-notification-send", "omarchy-tailscale-send", "tailscale", "wl-copy", "wl-paste", "xdg-open", "systemd-run", "localsend"):
    with open(b + "/" + n, "w") as f:
        f.write(STUB)
    os.chmod(b + "/" + n, 0o755)
env = dict(os.environ, PATH=b + ":" + os.environ["PATH"], HOME=t, XDG_RUNTIME_DIR=t + "/run", XDG_CACHE_HOME=t + "/cache", XDG_STATE_HOME=t + "/state")


def put(name, value):
    with open(t + "/" + name, "wb" if isinstance(value, bytes) else "w") as f:
        f.write(value)


def run(*args):
    """The exit code, and what was called."""
    if os.path.exists(t + "/calls"):
        os.unlink(t + "/calls")
    r = subprocess.run([sys.executable, "-B", TOOL, *args], env=env, capture_output=True, text=True)
    calls = [json.loads(line) for line in open(t + "/calls")] if os.path.exists(t + "/calls") else []
    return r.returncode, calls


def shown(calls):
    return next(json.loads(c[5]) for c in calls if c[:5] == ["omarchy-shell", "shell", "call", "omamobile.share", "show"])


CAP = {"https://tailscale.com/cap/file-sharing": None}
peer = lambda name, **k: dict({"DNSName": name + ".example.ts.net.", "UserID": 7, "Online": True, "TaildropTarget": 1}, **k)
STATUS = {"Self": {"UserID": 7, "CapMap": CAP}, "Peer": {
    "a": peer("desk"), "b": peer("laptop"), "c": peer("asleep", Online=False), "d": peer("friend", UserID=8),
    "e": peer("server", Tags=["tag:x"]), "f": peer("phone", TaildropTarget=6)}}
put("locked", "false")
put("status", json.dumps(STATUS))

# ---------------------------------------------------------------- the place
photo = t + "/my photo #1.jpg"
subprocess.run(["magick", "-size", "160x90", "gradient:red-blue", "-quality", "90", photo], check=True)
plain = open(photo, "rb").read()
part = lambda marker, body: b"\xff" + bytes([marker]) + struct.pack(">H", len(body) + 2) + body
ifd = lambda order, entries: struct.pack(order + "H", len(entries)) + b"".join(entries) + struct.pack(order + "I", 0)
way = struct.pack("<HHIHH", 0x112, 3, 1, 6, 0)                 # turned a quarter
gps = struct.pack("<HHII", 0x8825, 4, 1, 38)
tiff = b"II*\0" + struct.pack("<I", 8) + ifd("<", [way, gps]) + ifd("<", [struct.pack("<HHI4s", 1, 2, 2, b"N\0")]) + b"PLACE-GPS"
second = plain[:2] + part(0xE1, b"Exif\0\0PLACE-SECOND") + plain[2:]
dirty = plain[:2] + part(0xE1, b"Exif\0\0" + tiff) + part(0xE1, b"http://ns.adobe.com/xap/1.0/\0PLACE-XMP") + part(0xED, b"Photoshop 3.0\0PLACE-IPTC") \
    + part(0xE2, b"MPF\0PLACE-MPF") + part(0xFE, b"PLACE-COMMENT") + plain[2:] + second
put("my photo #1.jpg", dirty)
same = lambda x, y: subprocess.run(["magick", "compare", "-metric", "AE", x, y, "null:"], capture_output=True, text=True).stderr.split()[0] == "0"
turned = lambda p: subprocess.run(["magick", "identify", "-format", "%[orientation]", p + "[0]"], capture_output=True, text=True).stdout
os.makedirs(t + "/out")
out = mod.clean(photo, t + "/out")
data = open(out, "rb").read()
put("plain.jpg", plain)
ok(b"PLACE" not in data and data.endswith(b"\xff\xd9"), "a photo: no place, not in the second picture after it either")
ok(same(out, t + "/plain.jpg"), "and the same picture, not encoded again")
ok(turned(out) == turned(photo) == "RightTop", "still the right way up")
ok(open(photo, "rb").read() == dirty, "the original stays as it is")
subprocess.run(["magick", "-size", "160x90", "gradient:red-blue", "-interlace", "JPEG", t + "/prog.jpg"], check=True)
ok(same(mod.clean(t + "/prog.jpg", t + "/out"), t + "/prog.jpg"), "a progressive one")
subprocess.run(["magick", "-size", "50x50", "gradient:red-blue", "-set", "comment", "PLACE-PNG", t + "/s.png"], check=True)
png = mod.clean(t + "/s.png", t + "/out")
ok(b"PLACE" in open(t + "/s.png", "rb").read() and b"PLACE" not in open(png, "rb").read() and same(png, t + "/s.png"), "a PNG")
r = subprocess.run(["magick", "-size", "50x50", "gradient:red-blue", "-set", "comment", "PLACE-WEBP", t + "/w.webp"])
if r.returncode == 0:
    webp = mod.clean(t + "/w.webp", t + "/out")
    ok(webp.endswith(".jpg") and b"PLACE" not in open(webp, "rb").read(), "another kind of picture becomes a JPEG")
subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc=s=64x64:r=5:d=1", "-c:v", "mpeg4", "-movflags", "use_metadata_tags", "-metadata", "com.apple.quicktime.location.ISO6709=+12.3456+077.1234/", "-metadata:s:v", "title=PLACE-TRACK", "-metadata", "comment=PLACE-VIDEO", t + "/v.mp4"], check=True)
raw = open(t + "/v.mp4", "rb").read()
ok(b"12.3456" in raw, "(the test video has a place)")
v = open(mod.clean(t + "/v.mp4", t + "/out"), "rb").read()
ok(b"12.3456" not in v and b"PLACE" not in v, "a video")
put("broken.jpg", dirty[:300])
for bad in ("broken.jpg",):
    try:
        mod.clean(t + "/" + bad, t + "/out")
        ok(False, "a broken picture isn't shared")
    except mod.Problem:
        ok(not os.path.exists(t + "/out/" + bad), "a broken picture isn't shared")

# ---------------------------------------------------------------- opening the sheet
rc, calls = run(photo)
s = shown(calls)
ok(rc == 0 and len(calls) == 1, "opening the sheet sends nothing and calls nothing else")
ok([c["name"] for c in s["computers"]] == ["desk", "laptop"], "own computers that are on, and no one else's")
ok(s["title"] == "my photo #1.jpg" and s["copy"] == "picture" and s["place"] and s["nearby"] and not s["message"], "a photo: its name, copy, nearby, the place line")
ok(stat.S_IMODE(os.stat(t + "/run/omamobile-share/job.json").st_mode) == 0o600, "only the owner can read the job")
ID = s["id"]
rc, calls = run("do", ID, "send", "--to", "desk.example.ts.net")
ok(rc == 0 and calls == [["omarchy-tailscale-send", "desk.example.ts.net", photo]], "send: the original, to that machine only")
ok(shown(run(photo)[1])["computers"][0]["name"] == "desk", "the last used first")
ID = shown(run(photo)[1])["id"]
rc, calls = run("do", ID, "send", "--to", "friend.example.ts.net")
ok(rc == 1 and not any(c[0] == "omarchy-tailscale-send" for c in calls), "never to someone else's machine")
put("status", json.dumps(dict(STATUS, Peer={"a": peer("desk", Online=False)})))
rc, calls = run("do", ID, "send", "--to", "desk.example.ts.net")
ok(rc == 1 and calls[0][-2:] == ["Not shared", "desk can't be reached now."], "a machine that went away is said by name")
put("status", json.dumps(STATUS))
put("refuse", "")
ok(run("do", ID, "send", "--to", "laptop.example.ts.net")[0] == 1 and "desk" in open(t + "/state/omamobile/share-last").read(), "a refused one isn't remembered as the last")
os.unlink(t + "/refuse")

rc, calls = run("do", ID, "nearby")
sent = calls[0][-1]
ok(rc == 0 and calls[0][:-1] == ["systemd-run", "--user", "--quiet", "--collect", "localsend"], "nearby: LocalSend's window, which picks the device")
ok(b"PLACE" not in open(sent, "rb").read() and os.path.basename(sent) == "my photo #1.jpg", "with a clean copy, under its own name")
ok(run("do", ID, "nearby", "--keep-place")[1][0][-1] == photo, "or the original, when asked")
rc, calls = run("do", ID, "copy")
copied = open(t + "/copied", "rb").read()
ok(rc == 0 and calls[0] == ["wl-copy", "--type", "image/png"] and copied[:8] == b"\x89PNG\r\n\x1a\n" and b"PLACE" not in copied, "copy: the picture itself, clean")
ok(struct.unpack(">II", copied[16:24]) == (90, 160), "and the right way up")
ok(run("do", ID, "message")[0] == 1, "a picture isn't offered as a message")
ok(run("do", "00" * 8, "send", "--to", "desk.example.ts.net")[0] == 1, "an old sheet does nothing")
bad = shown(run(t + "/broken.jpg")[1])["id"]
rc, calls = run("do", bad, "nearby")
ok(rc == 1 and not any(c[0] == "systemd-run" for c in calls) and "can't be removed" in calls[0][-1], "a photo that can't be cleaned stays here, and it says why")

# ---------------------------------------------------------------- a text, the clipboard
link = "https://example.com/a?b=1&c=\"x\" $(id)"
s = shown(run("--text", link)[1])
ok(s["copy"] == "text" and s["message"] and not s["place"] and s["picture"] == "", "a link: copy and message")
ok(run("do", s["id"], "message")[1] == [["xdg-open", "sms:?body=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1%26c%3D%22x%22%20%24%28id%29"]], "a new message with it, for no one yet")
run("do", s["id"], "copy")
ok(open(t + "/copied").read() == link, "copied as it is")
calls = run("do", s["id"], "send", "--to", "desk.example.ts.net")[1]
ok(open(calls[0][2]).read() == link, "to a computer as a text file")
put("types", "text/plain\nimage/png")
put("clip", open(t + "/s.png", "rb").read())
ok(shown(run("--clipboard")[1])["copy"] == "picture", "a picture on the clipboard")
put("types", "text/plain;charset=utf-8")
put("clip", "hello")
ok(shown(run("--clipboard")[1])["title"] == "hello", "a text on the clipboard")
put("clip", " \n")
ok(run("--clipboard")[0] == 1, "an empty one")

# An entry of the clipboard page, by its number
page = t + "/.local/state/omarchy/clipboard-history.json"
os.makedirs(os.path.dirname(page), exist_ok=True)
with open(page, "w") as f:
    json.dump([{"type": "text", "text": "first"}, {"type": "image", "path": t + "/s.png", "mime": "image/png"},
               {"type": "text", "text": "file://" + t + "/s.png\n"}, {"type": "image", "path": t + "/none"}, "x"], f)
ok(shown(run("--history", "0")[1])["title"] == "first", "a text from the clipboard page")
ok(shown(run("--history", "1")[1])["copy"] == "picture", "a picture from the clipboard page")
ok(shown(run("--history", "2")[1])["copy"] == "picture", "a copied file from the clipboard page")
ok(all(run("--history", n)[0] == 1 for n in ("3", "4", "5")), "an entry whose picture is gone, a broken one, none")
ok(run("--history", "-1")[0] == 2 and run("--history")[0] == 2, "only a number")

# ---------------------------------------------------------------- not at all
two = shown(run(photo, "file://" + t + "/s.png")[1])
ok(two["title"] == "2 files" and two["copy"] == "", "two files, one as a link")
ok(run(t)[0] == 1 and run(t + "/none")[0] == 1, "not a folder, not a file that is gone")
for word in ("true", "", "null"):
    put("locked", word)
    ok(run(photo) == (1, []), "locked (%r): no sheet" % word)
    ok(run("do", two["id"], "send", "--to", "desk.example.ts.net") == (1, []), "locked (%r): a tap sends nothing" % word)
put("locked", "false")
old = tempfile.mkdtemp(dir=t + "/cache/omamobile-share")
os.utime(old, (1, 1))
run(photo)
ok(not os.path.exists(old), "clean copies go after a day")
put("status", "{}")
ok(shown(run(photo)[1])["computers"] == [], "without Tailscale: no computer")
ok(run()[0] == 2 and run("--help")[0] == 2 and run("do", ID)[0] == 2, "usage")
shutil.rmtree(t)
print("%d failed" % failed)
sys.exit(1 if failed else 0)
