#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Report a problem: planted private things reach none of the three ways out (the clipboard, the file, the address the
browser is given), and where something fails nothing goes out. Every value here is made up; the phone is faked with
scripts, and the real omamobile-report cleans."""
import json
import os
import subprocess
import sys
import tempfile
import urllib.parse

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
BACKEND = os.path.join(HERE, "..", "backends", "report.sh")
TOOL = os.path.join(HERE, "..", "bin", "omamobile-report")
failures = []


def check(ok, what):
    print(("ok - " if ok else "not ok - ") + what)
    if not ok:
        failures.append(what)


# kind: (as written, what must be nowhere)
PLANTED = {
    "phone number": ("+44 20 7946 0958", "7946"),
    "serial number": ("FAKE7Q2X9B41", "7Q2X9"),
    "IMEI": ("35-333333-333333-3", "333333"),
    "network name": ("Blue Teapot", "Teapot"),
    "mail address": ("vera.q@example.org", "example.org"),
    "home position": ("51.507222, -0.127500", "507222"),
    "IP address": ("192.168.47.11", "168.47"),
    "hardware address": ("02:84:6a:11:22:33", "84:6a"),
}
WORDS = ("Calls drop at home since the update. My number is +44 20 7946 0958, serial number FAKE7Q2X9B41,\n"
         "IMEI 35-333333-333333-3, Wi-Fi Blue Teapot, mail vera.q@example.org, I live at 51.507222, -0.127500,\n"
         "the router gives me 192.168.47.11 and its address is 02:84:6a:11:22:33.")
LOG = ("2027-01-01T04:49:21+0530 unit[9]: SSID='Blue Teapot' bss 02:84:6a:11:22:33 ip 192.168.47.11 call +44 20 7946 0958 "
       "imei 35-333333-333333-3 mail vera.q@example.org fix 51.507222,-0.127500 device FAKE7Q2X9B41")

FAKES = {
    "nmcli": """case "$*" in
  "networking connectivity") cat "$FAKE/connectivity" 2>/dev/null || echo full ;;
  *"UUID,TYPE,NAME"*) echo 'u1:802-11-wireless:Blue Teapot' ;;
  *"802-11-wireless.ssid"*) echo 'Blue Teapot' ;;
esac""",
    "bluetoothctl": "true",
    "tailscale": "echo '{}'",
    "systemctl": """[ "$1" = --system ] && echo 'x.service loaded failed failed x'; true""",
    "journalctl": """n=0; while [ $n -lt ${LINES_:-3} ]; do cat "$FAKE/log"; n=$((n+1)); done""",
    "omamobile-version": """echo '{"model":"OnePlus 7","shell":"0.2.189-1.56","settings":"0.2.0-89","kernel":"7.3.11-r13"}'""",
    "wl-copy": """[ -e "$FAKE/no-clipboard" ] && exit 1; cat >"$FAKE/clipboard\"""",
    "omarchy-launch-browser": """[ -e "$FAKE/no-start" ] && exit 1; printf '%s' "$1" >"$FAKE/url\"""",
    "xdg-settings": """cat "$FAKE/browser" 2>/dev/null || echo chromium.desktop""",
}


def run(env, verb, stdin=""):
    p = subprocess.run(["bash", BACKEND, verb], input=stdin, capture_output=True, text=True, env=env, timeout=90)
    try:
        return json.loads(p.stdout)
    except ValueError:
        sys.exit("not ok - %s answered no JSON (exit %d): %s %s" % (verb, p.returncode, p.stdout, p.stderr))


def came_through(text):
    return [kind for kind, (_, gone) in PLANTED.items() if gone.casefold() in text.casefold()]


with tempfile.TemporaryDirectory() as root:
    fake, home = os.path.join(root, "bin"), os.path.join(root, "home")
    os.makedirs(fake)
    os.makedirs(home)
    os.makedirs(os.path.join(root, "proc"))
    for name, body in FAKES.items():
        with open(os.path.join(fake, name), "w") as f:
            f.write("#!/bin/sh\n" + body + "\n")
        os.chmod(os.path.join(fake, name), 0o755)
    with open(os.path.join(fake, "log"), "w") as f:
        f.write(LOG + "\n")
    with open(os.path.join(root, "proc/cmdline"), "w") as f:
        f.write("quiet androidboot.serialno=FAKE7Q2X9B41\n")
    # report.sh runs python with -I: PYTHONPATH and the like don't reach it, its own variables do
    env = dict(os.environ, PATH=fake + ":" + os.environ["PATH"], HOME=home, FAKE=fake, OMR_ROOT=root, OMR_TOOL=TOOL,
               OMR_PASSWD="vquill:Vera Quillfeather", OMR_VERSION=os.path.join(fake, "omamobile-version"))
    env.pop("XDG_STATE_HOME", None)

    def read(name):
        try:
            with open(os.path.join(fake, name)) as f:
                return f.read()
        except OSError:
            return None

    def drop(*names):
        for name in names:
            try:
                os.unlink(os.path.join(fake, name))
            except OSError:
                pass

    def put(name, text=""):
        with open(os.path.join(fake, name), "w") as f:
            f.write(text + "\n")

    def files():
        folder = os.path.join(home, "Documents")
        return sorted(os.listdir(folder)) if os.path.isdir(folder) else []

    made = run(env, "make", WORDS)
    check("error" not in made, "the report is made: %s" % made.get("error", ""))
    check(not came_through(made["words"]), "the words: %s" % (came_through(made["words"]) or "all eight planted values out"))
    check(not came_through(made["report"]), "the report: %s" % (came_through(made["report"]) or "all eight planted values out"))
    check(made["report"].startswith("What went wrong:\nCalls drop at home") and "x.service" in made["report"]
          and "OnePlus 7" in made["report"], "words, version and failed services are in it")
    shown = " | ".join(made["removed"])
    check(all(gone in shown for _, gone in PLANTED.values()), "the owner sees what was taken out of their words")

    check("serial number [removed]," in made["report"] and not any(x.endswith((",", ";")) for x in made["removed"]), "commas stay where they were")
    again = run(env, "make", made["words"])
    check(again["removed"] == [] and again["report"].count("[removed]]") == 0, "a text cleaned before: nothing more is named")

    r = run(env, "copy", made["report"])
    check(r == {"done": "copy"} and read("clipboard") == made["report"], "copy puts the report in the clipboard")
    check(not came_through(read("clipboard")), "way 1, clipboard: nothing planted")
    r = run(env, "save", made["report"])
    saved = open(os.path.join(home, r["path"][2:])).read()
    check(saved == made["report"] + "\n" and not came_through(saved), "way 2, the file: nothing planted")
    first = r["path"]
    check(run(env, "save", made["report"])["path"] != first and len(files()) == 2, "a second save takes a new name")
    drop("clipboard")
    r = run(env, "open", made["report"])
    url = read("url")
    query = urllib.parse.parse_qs(urllib.parse.urlsplit(url).query)
    check(r == {"done": "open", "pasted": False} and url.startswith("https://github.com/paranoidsp/omamobile-sm8150-repo/issues/new?"),
          "open gives the browser the new-issue page")
    check(query["title"][0].startswith("Calls drop at home") and len(query["title"][0]) <= 73 and "x.service" in query["body"][0],
          "with a short title and the report")
    check(not came_through(url) and not came_through(urllib.parse.unquote_plus(url)), "way 3, the browser's address: nothing planted")

    # the owner types something private into the report: nothing goes out, they read it first
    edited = made["report"] + "\nring me on +44 20 7946 0958 or at 192.168.47.11"
    for verb in ("copy", "save", "open"):
        drop("clipboard", "url")
        before = files()
        r = run(env, verb, edited)
        check(r.get("changed") is True and not came_through(r["report"]) and read("clipboard") is None and read("url") is None
              and files() == before, "%s of a report with something typed in: held back, shown cleaned" % verb)
        again = run(env, verb, r["report"])
        check("done" in again, "%s after reading it: goes, no loop (%s)" % (verb, again.get("error", "ok")))

    long = run(dict(env, LINES_="200"), "make", WORDS)["report"]
    drop("clipboard", "url")
    r = run(env, "open", long)
    url, clip = read("url"), read("clipboard")
    check(r == {"done": "open", "pasted": True} and len(url) <= 4000 and clip and "x.service" in clip, "a long report: %d letters are copied, the address has %d" % (len(long), len(url or "")))
    check("paste it here" in urllib.parse.unquote_plus(url) and "Calls+drop" in url and not came_through(urllib.parse.unquote_plus(url) + clip),
          "the page says paste it here, and neither it nor the copy has anything planted")
    drop("url")
    put("no-clipboard")
    r = run(env, "open", long)
    check("save it as a file" in r.get("error", "").lower() and read("url") is None, "long and no clipboard: said, nothing opened")
    check("error" in run(env, "copy", made["report"]), "no clipboard: copy says so")
    drop("no-clipboard")

    for name, value, word in (("connectivity", "none", "no network"), ("browser", "", "no web browser"), ("no-start", "", "didn't start")):
        put(name, value)
        drop("url")
        r = run(env, "open", made["report"])
        check(word in r.get("error", "") and read("url") is None, "%s: %s" % (word, r))
        drop(name)

    for text in ("", "   \n "):
        check("error" in run(env, "make", text) and "error" in run(env, "open", text), "empty text: refused")
    check("too long" in run(env, "make", "a " * 4000)["error"], "words too long: said")
    check("too long" in run(env, "save", "word " * 30000)["error"], "report too long: said")

    broken = os.path.join(root, "broken-report")
    with open(broken, "w") as f:
        f.write("def known_names():\n    return set(), []\ndef clean(text, names=None):\n    raise ValueError(text)\n")
    secret = "my number is +44 20 7946 0958"
    for tool in (broken, os.path.join(root, "not-there")):
        for verb in ("make", "copy", "save", "open"):
            drop("clipboard", "url")
            before = files()
            r = run(dict(env, OMR_TOOL=tool), verb, secret)
            check(set(r) == {"error"} and "7946" not in r["error"] and read("clipboard") is None and read("url") is None
                  and files() == before, "cleaning fails, %s: nothing goes out or is shown" % verb)

    check(run(env, "load") == {"words": "", "report": ""}, "nothing kept at first")
    run(env, "keep", json.dumps({"words": WORDS, "report": made["report"]}))
    draft = os.path.join(home, ".local/state/omamobile/report-draft.json")
    check(run(env, "load") == {"words": WORDS, "report": made["report"]} and os.stat(draft).st_mode & 0o777 == 0o600,
          "what was typed is kept, for the owner only")
    run(env, "clear")
    check(run(env, "load") == {"words": "", "report": ""} and not os.path.exists(draft), "clear forgets it")

if failures:
    sys.exit("not ok - report a problem: %d failed" % len(failures))
print("ok - report a problem: the backend")
