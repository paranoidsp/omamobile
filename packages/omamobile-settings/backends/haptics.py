#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
"""Haptics and the feedback profile, through feedbackd (S5).

  haptics.py get KEY            prints the value
  haptics.py set KEY VALUE      exit 0, or {"error": ...} and exit 2

  keypress      0-100  key and button taps (key-pressed, button-pressed); 0 = no tap
  notification  0-100  the buzz for notifications and messages; 0 = none
  max           0-100  feedbackd's max-haptic-strength, a cap over every vibration
  profile       ring | vibrate | silent   feedbackd's profile (full, quiet, silent): what the alert slider moves

keypress and notification are a custom feedbackd theme, "omamobile-settings", in
$XDG_CONFIG_HOME/feedbackd/themes, with the default theme as its parent: only the events named here are changed, and
the two strengths are kept in $XDG_STATE_HOME/omamobile/haptics.json to write it from. The theme is selected through
the gsettings key org.sigxcpu.feedbackd theme, and feedbackd is told to reload (SIGHUP) after a change.
HAPTICS_FAKE (tests): a directory whose gsettings stand-in is used and in which nothing is signalled.
"""
import json
import os
import subprocess
import sys

SCHEMA = "org.sigxcpu.feedbackd"
THEME = "omamobile-settings"
DEFAULTS = {"keypress": 40, "notification": 70}
PROFILES = {"ring": "full", "vibrate": "quiet", "silent": "silent"}
KEY_EVENTS = ("key-pressed", "button-pressed")
# The default theme's full (ring) profile only has sounds for incoming calls and message-new-instant, so a plain
# notification, an SMS or an email made none (found 2026-12-20): ring them with the freedesktop sound theme.
RING_EVENTS = {"notification-new-generic": "message", "message-new-sms": "message-new-instant", "message-new-email": "message"}
# event -> how the default theme buzzes it (feedbackd 0.8.9's default.json, quiet profile), at full strength
NOTE_EVENTS = {
    "notification-new-generic": {"type": "VibraPattern", "magnitudes": [1.0, 0.0, 1.0], "durations": [50, 250, 50]},
    "message-new-instant": {"type": "VibraRumble", "duration": 150},
    "message-new-sms": {"type": "VibraRumble", "duration": 500, "count": 2, "pause": 100},
    "message-new-email": {"type": "VibraRumble", "duration": 750, "count": 3, "pause": 100},
}

FAKE = os.environ.get("HAPTICS_FAKE", "")
HOME = os.path.expanduser("~")
CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
STATE = os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state")
THEME_FILE = os.path.join(CONF, "feedbackd", "themes", THEME + ".json")
STATE_FILE = os.path.join(STATE, "omamobile", "haptics.json")


class Fail(Exception):
    pass


def gsettings(*args):
    exe = os.path.join(FAKE, "gsettings") if FAKE else "/usr/bin/gsettings"
    r = subprocess.run([exe] + list(args), capture_output=True, text=True, timeout=10)
    if r.returncode != 0:
        raise Fail("gsettings: " + (r.stderr.strip().splitlines() or ["failed"])[-1])
    return r.stdout.strip()


def strengths():
    try:
        with open(STATE_FILE) as f:
            d = json.load(f)
        return {k: int(d.get(k, v)) for k, v in DEFAULTS.items()}
    except (OSError, ValueError):
        return dict(DEFAULTS)


def theme(s):
    feedbacks = []
    k = s["keypress"] / 100
    for e in KEY_EVENTS:
        # a short tap; stronger is also a little longer, since small motors barely move in 7 ms
        feedbacks.append({"event-name": e, "type": "VibraPattern", "magnitudes": [round(k, 2)],
                          "durations": [max(1, round(5 + 10 * k)) if k else 1]})
    n = s["notification"] / 100
    for e, fb in NOTE_EVENTS.items():
        fb = dict(fb, **{"event-name": e})
        if fb["type"] == "VibraPattern":
            fb["magnitudes"] = [round(m * n, 2) for m in fb["magnitudes"]]
        else:
            fb["magnitude"] = round(n, 2)
            if not n:
                fb["duration"] = 1
        feedbacks.append(fb)
    ring = [{"event-name": e, "type": "Sound", "effect": eff} for e, eff in RING_EVENTS.items()]
    return {"name": THEME, "parent-name": "default",
            "profiles": [{"name": "quiet", "feedbacks": feedbacks}, {"name": "full", "feedbacks": ring}]}


def write_atomic(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".new"
    with open(tmp, "w") as f:
        f.write(text)
    os.replace(tmp, path)


def reload_feedbackd():
    if FAKE:
        return
    subprocess.run(["/usr/bin/pkill", "-HUP", "-u", str(os.getuid()), "-x", "feedbackd"], capture_output=True)


def pct(value):
    try:
        v = int(value)
    except ValueError:
        raise Fail("a whole number from 0 to 100")
    if not 0 <= v <= 100:
        raise Fail("a whole number from 0 to 100")
    return v


def get(key):
    if key in DEFAULTS:
        if gsettings("get", SCHEMA, "theme").strip("'") != THEME:
            # feedbackd's own theme: taps at 0.2, buzzes at full strength
            return {"keypress": 20, "notification": 100}[key]
        return strengths()[key]
    if key == "max":
        return round(float(gsettings("get", SCHEMA, "max-haptic-strength")) * 100)
    if key == "profile":
        p = gsettings("get", SCHEMA, "profile").strip("'")
        return next((k for k, v in PROFILES.items() if v == p), p)
    raise Fail("no setting " + key)


def set_(key, value):
    if key in DEFAULTS:
        s = strengths()
        s[key] = pct(value)
        write_atomic(THEME_FILE, json.dumps(theme(s), indent=2) + "\n")
        write_atomic(STATE_FILE, json.dumps(s) + "\n")
        if gsettings("get", SCHEMA, "theme").strip("'") != THEME:
            gsettings("set", SCHEMA, "theme", THEME)
        reload_feedbackd()
    elif key == "max":
        gsettings("set", SCHEMA, "max-haptic-strength", "%.2f" % (pct(value) / 100))
    elif key == "profile":
        if value not in PROFILES:
            raise Fail("ring, vibrate or silent")
        gsettings("set", SCHEMA, "profile", PROFILES[value])
    else:
        raise Fail("no setting " + key)


def main(argv):
    try:
        if len(argv) == 2 and argv[0] == "get":
            print(get(argv[1]))
        elif len(argv) == 3 and argv[0] == "set":
            set_(argv[1], argv[2])
        else:
            raise Fail("usage: haptics.py get KEY | set KEY VALUE")
    except (Fail, OSError, subprocess.TimeoutExpired) as e:
        print(json.dumps({"error": str(e)}))
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
