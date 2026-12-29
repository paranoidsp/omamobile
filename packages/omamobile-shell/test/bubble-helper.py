#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Tests for bin/omamobile-bubble against a fake hyprctl (clients/activewindow
# from files, every dispatch recorded) and fake wtype/grim/sudo. Run by
# test/all; needs nothing but python3.
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(os.path.dirname(HERE), "bin/omamobile-bubble")
failed = 0

t = tempfile.mkdtemp()
bin_ = os.path.join(t, "bin"); os.makedirs(bin_)
state = os.path.join(t, "state"); os.makedirs(state)
log = os.path.join(t, "log")


def fake(name, body):
    p = os.path.join(bin_, name)
    with open(p, "w") as f:
        f.write("#!/bin/sh\n" + body)
    os.chmod(p, 0o755)


fake("hyprctl", r'''
echo "hyprctl $*" >> "%(log)s"
case "$1 $2" in
  "-j clients") cat "%(st)s/clients" ;;
  "-j activewindow") cat "%(st)s/active" ;;
  "-j monitors") echo '[{"focused":true,"width":1080,"height":2400,"scale":2.4,"transform":0}]' ;;
  dispatch*|eval*) echo ok ;;
esac
''' % {"log": log, "st": state})
fake("wtype", 'echo "wtype $*" >> "%s"\n' % log)
fake("sudo", 'echo "sudo $1 $2 ... $5 $6" >> "%s"\n' % log)
fake("omarchy-shell", 'echo "omarchy-shell $*" >> "%s"\n' % log)
fake("grim", 'printf "\\211PNG\\r\\n\\032\\n\\000\\000\\000\\rIHDR\\000\\000\\002\\243\\000\\000\\005\\334" > "$3"\necho "grim $*" >> "%s"\n' % log)

APP = {"address": "0xaaa", "class": "org.gnome.Nautilus", "title": "Files"}
AGENT = {"address": "0xbbb", "class": "org.omamobile.bubble-agent", "title": "Screen agent"}


def world(clients, active):
    json.dump(clients, open(os.path.join(state, "clients"), "w"))
    json.dump(active or {}, open(os.path.join(state, "active"), "w"))
    open(log, "w").close()


def bubble(*args):
    open(log, "w").close()
    env = dict(os.environ, PATH=bin_ + ":" + os.environ["PATH"], XDG_RUNTIME_DIR=t,
               XDG_CONFIG_HOME=os.path.join(t, "config"), XDG_DATA_DIRS=os.path.join(t, "share"),
               XDG_DATA_HOME=os.path.join(t, "data"))
    p = subprocess.run([sys.executable, "-B", TOOL, *args], capture_output=True, text=True, env=env)
    return p.returncode, p.stdout, p.stderr, open(log).read()


def check(name, cond, detail=""):
    global failed
    if cond:
        print("ok - " + name)
    else:
        failed += 1
        print("not ok - " + name + ("\n  " + detail if detail else ""))


# A tap with no agent: one silent exec on a new workspace, no focus change, the app remembered.
world([APP], APP)
rc, so, se, lg = bubble("toggle")
check("toggle starts the agent silently (hyprctl eval, exec_cmd is no dispatcher)", rc == 0 and "hyprctl eval hl.exec_cmd(" in lg and 'workspace = "empty silent"' in lg and "foot" in lg
      and "--app-id=org.omamobile.bubble-agent" in lg, lg + se)
check("toggle never focuses anything when it starts the agent", "hl.dsp.focus" not in lg, lg)
check("toggle captures nothing", "grim" not in lg, lg)
check("the app in front is the target", json.load(open(os.path.join(t, "omamobile-bubble/target.json")))["address"] == "0xaaa")

# A tap with the agent behind: swap to it.
world([APP, AGENT], APP)
rc, so, se, lg = bubble("toggle")
check("toggle swaps to the agent", 'address:0xbbb' in lg and "exec_cmd" not in lg, lg)

# A tap in the agent: back to the app.
world([APP, AGENT], AGENT)
rc, so, se, lg = bubble("toggle")
check("toggle swaps back to the app", 'address:0xaaa' in lg, lg)

# Screenshot: the app in front first, the bubble hidden around it.
world([APP, AGENT], AGENT)
rc, so, se, lg = bubble("screenshot")
check("screenshot puts the target in front, hides the bubble, uses grim at 1.5", rc == 0 and 'address:0xaaa' in lg
      and "hideForShot" in lg and "showAfterShot" in lg and "grim -s 1.5" in lg, lg + se)
check("screenshot reports the image size", "675x1500" in so, so)

# Steps.
world([APP], APP)
rc, so, se, lg = bubble("act", "type", "hello there")
check("act type types with wtype", rc == 0 and "wtype -- hello there" in lg, lg + se)
rc, so, se, lg = bubble("act", "key", "Return")
check("Enter needs confirm (exit 3, nothing pressed)", rc == 3 and "wtype" not in lg and "confirm" in se, lg + se)
rc, so, se, lg = bubble("confirm", "key", "Return")
check("confirm key Return presses it", rc == 0 and "wtype -k Return" in lg, lg + se)
rc, so, se, lg = bubble("act", "tap", "300", "600", "--target", "Send")
check("a tap on Send needs confirm", rc == 3 and "sudo" not in lg, lg + se)
rc, so, se, lg = bubble("act", "tap", "300", "600", "--target", "Search")
check("a tap maps screenshot pixels to panel pixels (300/1.5*2.4=480)", rc == 0 and "480 960" in lg, lg + se)
rc, so, se, lg = bubble("act", "tap", "9000", "600")
check("a tap off the screenshot is refused", rc == 2, se)
rc, so, se, lg = bubble("act", "key", "F12")
check("keys outside the list are refused", rc == 2 and "wtype" not in lg, se)

# Settings.
bubble("setting", "set", "tuck", "off")
rc, so, se, lg = bubble("setting", "get", "tuck")
rc2, so2, se2, lg2 = bubble("setting", "get", "enabled")
check("the tuck setting is its own", so.strip() == "off" and so2.strip() == "on", so + so2)
bubble("setting", "set", "tuck", "on")
rc, so, se, lg = bubble("setting", "get", "enabled")
check("enabled by default", so.strip() == "on", so)
bubble("setting", "set", "enabled", "off")
rc, so, se, lg = bubble("setting", "get", "enabled")
check("setting set enabled off sticks", so.strip() == "off" and
      json.load(open(os.path.join(t, "config/omamobile/bubble.json")))["enabled"] is False, so)

# The audio button: off on a phone that never asked for it, also where the bubble was switched on before.
rc, so, se, lg = bubble("setting", "get", "session")
check("the audio button is off by default", so.strip() == "off", so)
bubble("setting", "set", "enabled", "on")
rc, so, se, lg = bubble("setting", "get", "session")
check("a bubble switched on earlier doesn't switch it on", so.strip() == "off", so)
bubble("setting", "set", "enabled", "off")
bubble("setting", "set", "session", "on")
rc, so, se, lg = bubble("setting", "get", "session")
rc2, so2, se2, lg2 = bubble("setting", "get", "enabled")
check("switched on, it shows the button too", so.strip() == "on" and so2.strip() == "on", so + so2)
bubble("setting", "set", "session", "off")
rc, so, se, lg = bubble("setting", "get", "session")
rc2, so2, se2, lg2 = bubble("setting", "get", "enabled")
check("switched off, the bubble stays as it was before", so.strip() == "off" and so2.strip() == "on", so + so2)

sys.exit(1 if failed else 0)
