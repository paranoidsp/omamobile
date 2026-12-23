# SPDX-License-Identifier: MIT
"""omamobile-share with stand-ins for everything that leaves the phone."""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import stat
import struct
import socket
import subprocess
import sys
import tempfile
import threading
import time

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
if n == "omarchy-shell" and os.path.exists(T + "/deaf"): print("bad request"); sys.exit()
if n in ("xdg-open", "wl-copy", "localsend") and os.path.exists(T + "/run/omamobile-share/job.json"): open(T + "/job-during-tap", "w")
if n == "wl-copy": open(T + "/copied", "wb").write(sys.stdin.buffer.read())
open(T + "/calls", "a").write(json.dumps([n] + sys.argv[1:]) + "\\n")
""" % t
for n in ("omarchy-shell", "omarchy-notification-send", "tailscale", "wl-copy", "wl-paste", "xdg-open", "systemd-run", "localsend"):
    with open(b + "/" + n, "w") as f:
        f.write(STUB)
    os.chmod(b + "/" + n, 0o755)
env = dict(os.environ, PATH=b + ":" + os.environ["PATH"], HOME=t, XDG_RUNTIME_DIR=t + "/run", XDG_CACHE_HOME=t + "/cache", XDG_STATE_HOME=t + "/state",
           OMAMOBILE_SHARE_SENDER=t + "/sender")
SEND = "send-helper"


def sender():
    """The root helper's stand-in: writes down who gets what, and the opened file's text."""
    s = socket.socket(socket.AF_UNIX)
    s.bind(t + "/sender")
    s.listen()
    while True:
        c = s.accept()[0]
        data, fds, _, _ = socket.recv_fds(c, 4096, 1)
        if os.path.exists(t + "/run/omamobile-share/job.json"):
            open(t + "/job-during-tap", "w").close()
        with os.fdopen(fds[0], "rb") as f, open(t + "/sent", "wb") as out:
            out.write(f.read())
        with open(t + "/calls", "a") as f:
            f.write(json.dumps([SEND, *json.loads(data).values()]) + "\n")
        c.sendall(b"no way" if os.path.exists(t + "/refuse") else b"ok")
        c.close()


threading.Thread(target=sender, daemon=True).start()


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


JOB = t + "/run/omamobile-share/job.json"


def shown(calls):
    ID = next(c[5] for c in calls if c[:5] == ["omarchy-shell", "shell", "call", "omamobile.share", "show"])
    with open(JOB) as f:
        sheet = json.load(f)["sheet"]
    assert sheet["id"] == ID and len(ID) == 16, "the shell is told the job's number only"
    return sheet


def tap(what, *action):
    """Opens the sheet anew, as a tap ends it, then taps."""
    what = what if isinstance(what, tuple) else (what,)
    return run("do", shown(run(*what)[1])["id"], *action)


def left(word):
    """Where `word` is in a file of ours, in memory or on the disk."""
    return [p for d in (t + "/run", t + "/cache") for top, _, names in os.walk(d) for p in (os.path.join(top, n) for n in names)
            if word.encode() in open(p, "rb").read()]


SWEEP = ["systemd-run", "--user", "--quiet", "--collect", "--on-active=900", "omamobile-share", "sweep"]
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
env["OMAMOBILE_SHARE_SENDER"] = t + "/none"
ok(shown(run(photo)[1])["computers"] == [], "no computers when nothing here can send")
env["OMAMOBILE_SHARE_SENDER"] = t + "/sender"
ID = shown(run(photo)[1])["id"]
rc, calls = run("do", ID, "send", "--to", "desk.example.ts.net")
ok(rc == 0 and calls[0] == [SEND, "desk.example.ts.net", os.path.basename(photo)] and [c[0] for c in calls[1:]] == ["omarchy-notification-send"] and open(t + "/sent", "rb").read() == open(photo, "rb").read(),
   "send: the original, to that machine only, and it is said")
ok(shown(run(photo)[1])["computers"][0]["name"] == "desk", "the last used first")
rc, calls = tap(photo, "send", "--to", "friend.example.ts.net")
ok(rc == 1 and not any(c[0] == SEND for c in calls), "never to someone else's machine")
put("status", json.dumps(dict(STATUS, Peer={"a": peer("desk", Online=False)})))
rc, calls = tap(photo, "send", "--to", "desk.example.ts.net")
ok(rc == 1 and calls[0][-2:] == ["Not shared", "desk can't be reached now."], "a machine that went away is said by name")
put("status", json.dumps(STATUS))
put("refuse", "")
ok(tap(photo, "send", "--to", "laptop.example.ts.net")[0] == 1 and "desk" in open(t + "/state/omamobile/share-last").read(), "a refused one isn't remembered as the last")
os.unlink(t + "/refuse")

rc, calls = tap(photo, "nearby")
sent = calls[0][-1]
ok(rc == 0 and calls[0][:-1] == ["systemd-run", "--user", "--quiet", "--collect", "--setenv=FLUTTER_LINUX_RENDERER=software", "localsend"], "nearby: LocalSend's window, which picks the device")
ok(b"PLACE" not in open(sent, "rb").read() and os.path.basename(sent) == "my photo #1.jpg", "with a clean copy, under its own name")
ok(tap(photo, "nearby", "--keep-place")[1][0][-1] == photo, "or the original, when asked")
rc, calls = tap(photo, "copy")
copied = open(t + "/copied", "rb").read()
ok(rc == 0 and calls[0] == ["wl-copy", "--type", "image/png"] and copied[:8] == b"\x89PNG\r\n\x1a\n" and b"PLACE" not in copied, "copy: the picture itself, clean")
ok(struct.unpack(">II", copied[16:24]) == (90, 160), "and the right way up")
ok(tap(photo, "message")[0] == 1, "a picture isn't offered as a message")
ok(run("do", "00" * 8, "send", "--to", "desk.example.ts.net")[0] == 1, "an old sheet does nothing")
bad = shown(run(t + "/broken.jpg")[1])["id"]
rc, calls = run("do", bad, "nearby")
ok(rc == 1 and not any(c[0] == "systemd-run" for c in calls) and "can't be removed" in calls[0][-1], "a photo that can't be cleaned stays here, and it says why")

# ---------------------------------------------------------------- a text, the clipboard
link = "https://example.com/a?b=1&c=\"x\" $(id)"
s = shown(run("--text", link)[1])
ok(s["copy"] == "text" and s["message"] and not s["place"] and s["picture"] == "", "a link: copy and message")
ok(not any(link in part for c in run("--text", link)[1] for part in c), "the text is on no command line when the sheet opens")
ok(tap(("--text", link), "message")[1][:1] == [["xdg-open", "sms:?body=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1%26c%3D%22x%22%20%24%28id%29"]], "a new message with it, for no one yet")
tap(("--text", link), "copy")
ok(open(t + "/copied").read() == link, "copied as it is")
calls = tap(("--text", link), "send", "--to", "desk.example.ts.net")[1]
ok(calls[0] == SWEEP and calls[1][0] == SEND and open(t + "/sent").read() == link, "to a computer as a text file, its end set before it is written")

# A text can be a password: where it is left behind
word = "made-up-Pa55word"
opened = lambda: shown(run("--text", word)[1])["id"]
ok(run("--text", word)[1][0] == SWEEP and left(word) == [JOB], "while the sheet is open: in the job file only, with a timer set before")
for action in (["copy"], ["message"], ["send", "--to", "desk.example.ts.net"], ["send", "--to", "gone.example.ts.net"], ["nonsense"]):
    tap(("--text", word), *action)
    ok(left(word) == [], "%s: nothing is left" % " ".join(action))
put("refuse", "")
tap(("--text", word), "send", "--to", "desk.example.ts.net")
ok(left(word) == [], "a refused send: nothing is left")
os.unlink(t + "/refuse")
run("close", "00" * 8)
ID = opened()
run("close", "00" * 8)
ok(left(word) == [JOB], "closing an older sheet leaves the newer one")
run("close", ID)
ok(left(word) == [], "closed without a tap: nothing is left")
ID = opened()
put("locked", "true")
run("do", ID, "copy")
put("locked", "false")
ok(left(word) == [], "a tap while locked: nothing is left")
put("deaf", "")
ok(run("--text", word)[0] == 1 and left(word) == [], "a sheet that didn't open: nothing is left")
os.unlink(t + "/deaf")
calls = tap(("--text", word), "nearby")[1]
kept = calls[-1][-1]
ok(calls[0] == SWEEP and left(word) == [kept] and kept.startswith(t + "/run/") and stat.S_IMODE(os.stat(kept).st_mode) == 0o600, "nearby: one private file, in memory, for LocalSend")
opened()        # and this program or the shell dies here
run("sweep")
ok(len(left(word)) == 2, "the timer of an older one doesn't take them")
for p in (JOB, os.path.dirname(kept)):
    os.utime(p, (time.time() - 890,) * 2)
run("sweep")
ok(left(word) == [], "the timer removes both")
real = os.listdir
os.environ.update({k: env[k] for k in ("XDG_RUNTIME_DIR", "XDG_CACHE_HOME")})
mod.os.listdir = lambda d: real(d) + ["gone-meanwhile"]
try:
    mod.tidy()
    ok(True, "two clean-ups at once")
except FileNotFoundError:
    ok(False, "two clean-ups at once")
mod.os.listdir = real
ok(not os.path.exists(t + "/job-during-tap"), "the job was always gone before the action")
put("types", "text/plain\nimage/png")
put("clip", open(t + "/s.png", "rb").read())
s = shown(run("--clipboard")[1])
ok(s["copy"] == "picture" and s["picture"].startswith(t + "/run/"), "a picture on the clipboard, kept in memory")
run("close", s["id"])
ok(not os.path.exists(s["picture"]), "and gone with the sheet")
s = shown(run("--clipboard")[1])
run("do", s["id"], "copy")
ok(not os.path.exists(s["picture"]), "and after a tap")
put("types", "text/plain;charset=utf-8")
put("clip", "hello")
ok(shown(run("--clipboard")[1])["title"] == "hello", "a text on the clipboard")
r = subprocess.run([sys.executable, "-B", TOOL, "--text", "-"], env=env, input="from a pipe", text=True)
ok(json.load(open(JOB))["text"] == "from a pipe", "a text from standard input")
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

# ---------------------------------------------------------------- what a picture says
for text, host in (("https://example.com/a?b=1", "example.com"), ("HTTP://Example.COM", "example.com"), ("https://bank.example@evil.test/", "evil.test"),
                   ("https://b\u00fccher.example/", "xn--bcher-kva.example"), ("https://[::1]:8080/", "::1"), ("javascript:alert(1)", ""), ("file:///etc/passwd", ""),
                   ("https://", ""), ("https://a.example/ b", ""), ("https://a.example/\u202egpj", ""), ("https://a.example\\@evil.test/", ""), ("intent://a", ""),
                   ("https://a.example:x/", ""), ("https://fa\u00df.example/", ""), ("https://\u03b2\u03cc\u03bb\u03bf\u03c2.example/", ""), ("https://a\u200db.example/", ""), ("WIFI:T:WPA;S:x;P:y;;", ""), ("https://a.example/" + "x" * 2000, "")):
    ok(mod.web_link(text)[0] == host, "a link leads to %r: %.40r" % (host, text))
ok(mod.web_link("https://me@b\u00fccher.example:8080/\u00fc?q#f") == ("xn--bcher-kva.example", "https://xn--bcher-kva.example:8080/\u00fc?q#f"), "the address that opens has the host that was shown")
if shutil.which("qrencode") and shutil.which("zbarimg"):
    def qr(name, *texts):
        parts = []
        for i, text in enumerate(texts):
            parts.append("%s/part%d.png" % (t, i))
            subprocess.run(["qrencode", "-s", "8", "-m", "6", "-o", parts[-1]], input=text.encode(), check=True)
        subprocess.run(["magick", *parts, "+append", t + "/" + name], check=True)
        return t + "/" + name

    url = "https://example.com/menu?table=7"
    code = qr("code.png", url)
    s = shown(run(code)[1])
    ok(s["qr"] and "code" not in s, "a picture offers to read its QR code")
    rc, calls = run("do", s["id"], "qr")
    s = shown(calls)
    ok(rc == 0 and s == {"id": s["id"], "title": url, "code": True, "link": "example.com"} and not any(c[0] == "xdg-open" for c in calls), "a QR code is shown, not opened")
    ok(not any(url in part for c in calls for part in c), "and is on no command line")
    rc, calls = run("do", s["id"], "open")
    ok(rc == 0 and calls == [["xdg-open", url]] and left(url) == [], "a tap on Open link opens it, and nothing is left")
    s = shown(run("do", shown(run(code)[1])["id"], "qr")[1])
    rc, calls = run("do", s["id"], "copy")
    ok(calls[0][:2] == ["wl-copy", "--sensitive"] and open(t + "/copied").read() == url and url not in str(calls), "Copy: marked, so that the clipboard page doesn't keep it")
    for action in ("send", "message", "nearby", "qr"):
        s = shown(run("do", shown(run(code)[1])["id"], "qr")[1])
        ok(run("do", s["id"], action, "--to", "desk.example.ts.net")[0] == 1 and left(url) == [], "a QR code's text isn't for %s" % action)
    s = shown(run("do", shown(run(qr("otp.png", "otpauth://totp/x?secret=MADEUP"))[1])["id"], "qr")[1])
    ok("MADEUP" not in json.dumps(s) and s["link"] == "", "a two-factor secret isn't put on the screen")
    s = shown(run("do", shown(run(qr("wifi.png", "WIFI:T:WPA;S:made up;P:b\u00e4r\n<&>;;"))[1])["id"], "qr")[1])
    ok(s["title"] == "WIFI:T:WPA;S:made up;P:b\u00e4r <&>;;" and s["link"] == "", "any other code is shown as it is, on one line")
    rc, calls = tap(qr("two.png", url, "https://evil.test/"), "qr")
    ok(rc == 1 and "2 QR codes" in calls[-1][-1], "two codes: neither is picked")
    ok(tap(photo, "qr")[1][-1][-1].startswith("There is no QR code"), "no code: it says so")
    ok(tap(code, "open")[0] == 1, "a picture has no link to open")
if shutil.which("tesseract") and shutil.which("fc-match"):
    font = subprocess.run(["fc-match", "-f", "%{file}", "sans"], capture_output=True, text=True).stdout
    subprocess.run(["magick", "-size", "1080x600", "xc:#101418", "-fill", "#e0e0e0", "-font", font, "-pointsize", "44", "-gravity", "center", "-annotate", "0",
                    "The quick brown fox\njumps over 13 lazy dogs", t + "/words.png"], check=True)
    rc, calls = tap(t + "/words.png", "read")
    words = open(t + "/copied").read()
    if "quick brown" in words:
        ok(rc == 0 and "13 lazy dogs" in words and "--sensitive" not in calls[0], "Copy text: light text on dark, two lines")
        ok(not any("quick" in part for c in calls for part in c) and calls[-1][-2:] == ["Text copied", "9 words"] and left("quick") == [], "the notice has only the number of words")
    else:
        ok(False, "Copy text: %r" % words[:80])
    subprocess.run(["magick", "-size", "300x300", "xc:white", t + "/blank.png"], check=True)
    ok("no text" in tap(t + "/blank.png", "read")[1][-1][-1], "no text: it says so")
with open(t + "/plain.txt", "w") as f:
    f.write("x")
s = shown(run(t + "/plain.txt")[1])
ok(not s["read"] and not s["qr"] and run("do", s["id"], "read")[0] == 1, "only pictures are read")

# ---------------------------------------------------------------- not at all
two = shown(run(photo, "file://" + t + "/s.png")[1])
ok(two["title"] == "2 files" and two["copy"] == "", "two files, one as a link")
ok(run(t)[0] == 1 and run(t + "/none")[0] == 1, "not a folder, not a file that is gone")
for word in ("true", "", "null"):
    put("locked", word)
    ok(run(photo) == (1, []), "locked (%r): no sheet" % word)
    put("locked", "false")
    ID = shown(run(photo)[1])["id"]
    put("locked", word)
    ok(run("do", ID, "send", "--to", "desk.example.ts.net") == (1, []), "locked (%r): a tap sends nothing" % word)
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
