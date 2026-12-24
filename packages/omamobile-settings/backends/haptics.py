#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
"""Haptics and the feedback profile, through feedbackd (S5).

  haptics.py get KEY            prints the value
  haptics.py set KEY VALUE      exit 0, or {"error": ...} and exit 2
  haptics.py refresh            rewrite our theme if it differs from what this version writes (run at session start)

  keys          on | off   the on-screen keyboard's keys (key-pressed; the keyboard sends that from 1.43.1-36 on)
  keypress      0-100  how strong they are; kept while they are off. Setting 0 switches them off, as before there was `keys`
  touch         on | off   Back, a held icon, the lock pattern (button-pressed). Until it has a value of its own it is as
                `keys` is, which was for both before; the first change of either writes both down
  touch-strength  0-100  as keypress, for these
  notification  0-100  the buzz for notifications and messages; 0 = none
  max           0-100  feedbackd's max-haptic-strength, a cap over every vibration
  profile       ring | vibrate | silent   feedbackd's profile (full, quiet, silent): what the alert slider moves
  alarms-vibrate, alarms-silent   loud | vibrate | off   what alarms do in those two modes; get answers in JSON with a note
                for "off". In ring mode they always ring. Do not disturb never counts. omamobile-alarm-ring asks
                `haptics.py alarm`, which prints the one that counts now

keypress, touch-strength and notification are a custom feedbackd theme, "omamobile-settings", in
$XDG_CONFIG_HOME/feedbackd/themes, with the device's own theme (the DT's first compatible, e.g. oneplus,hotdogb) as its
parent when one is installed, else the default theme: only the events named here are changed, and
the strengths are kept in $XDG_STATE_HOME/omamobile/haptics.json to write it from. The theme is selected through
the gsettings key org.sigxcpu.feedbackd theme, and feedbackd is told to reload (SIGHUP) after a change.
HAPTICS_FAKE (tests): a directory whose gsettings stand-in is used and in which nothing is signalled.
"""
import json
import os
import subprocess
import sys

SCHEMA = "org.sigxcpu.feedbackd"
THEME = "omamobile-settings"
DEFAULTS = {"keypress": 40, "touch-strength": 40, "notification": 70}
SWITCHES = {"keys": "keypress", "touch": "touch-strength"}      # a switch and the strength it keeps while it is off
ALARMS = {"alarms-vibrate": "loud", "alarms-silent": "off"}
ALARM_CHOICES = ("loud", "vibrate", "off")
PROFILES = {"ring": "full", "vibrate": "quiet", "silent": "silent"}
TAP_EVENTS = {"key-pressed": "keys", "button-pressed": "touch"}
# The default theme's full (ring) profile only has sounds for incoming calls and message-new-instant, so a plain
# notification, an SMS or an email made none (found 2026-12-20): ring them with the freedesktop sound theme.
RING_EVENTS = {"notification-new-generic": "message", "message-new-sms": "message-new-instant", "message-new-email": "message"}
# event -> how the default theme buzzes it (feedbackd 0.8.9's default.json, quiet profile), at full strength.
# The exception is the plain notification, there a pattern of 50, 250 and 50 ms: when feedbackd is held up for more than
# 50 ms, the last step starts after the pattern's end and the motor counts as busy for good. From then on it drops
# every vibration, calls too, until it restarts (OP7, 2026-12-23). Two rumbles (50 ms, 125 ms apart) can't do that.
NOTE_EVENTS = {
    "notification-new-generic": {"type": "VibraRumble", "duration": 350, "count": 2, "pause": 125},
    "message-new-instant": {"type": "VibraRumble", "duration": 150},
    "message-new-sms": {"type": "VibraRumble", "duration": 500, "count": 2, "pause": 100},
    "message-new-email": {"type": "VibraRumble", "duration": 750, "count": 3, "pause": 100},
}

FAKE = os.environ.get("HAPTICS_FAKE", "")
HOME = os.path.expanduser("~")
CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
STATE = os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state")
THEME_FILE = os.path.join(CONF, "feedbackd", "themes", THEME + ".json")
COMPAT_FILE = os.environ.get("HAPTICS_DT_COMPAT", "/proc/device-tree/compatible")
SYSTEM_THEMES = os.environ.get("HAPTICS_SYSTEM_THEMES", "/usr/share/feedbackd/themes")
STATE_FILE = os.path.join(STATE, "omamobile", "haptics.json")
DND_TILE = os.path.join(STATE, "omamobile", "dnd-prev-profile")        # omamobile-shell's tile-action.sh
ALARMS_FILE = os.path.join(STATE, "omamobile", "alarms.json")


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
        s = {k: int(d.get(k, v)) for k, v in DEFAULTS.items()}
        # before there was a switch, "off" was a strength of 0
        s["keys"] = d["keys"] is True if "keys" in d else s["keypress"] > 0
        # before touches had a switch of their own, they went by the keys'
        s["touch"] = d["touch"] is True if "touch" in d else s["keys"]
        if "touch-strength" not in d:
            s["touch-strength"] = s["keypress"]
        return s
    except (OSError, ValueError, AttributeError, TypeError):
        return dict(DEFAULTS, **{k: True for k in SWITCHES})


def alarms():
    try:
        with open(ALARMS_FILE) as f:
            d = json.load(f)
        return {k: d[k] if d.get(k) in ALARM_CHOICES else v for k, v in ALARMS.items()}
    except (OSError, ValueError, AttributeError):
        return dict(ALARMS)


def alarm_mode():
    """The sound mode alarms go by: ring, vibrate or silent, as the alert slider, Settings or the Sound tile set it.
    Do not disturb in the shade silences feedbackd too, but remembers the mode it found: that one counts then."""
    mode = get("profile")
    if mode == "silent":
        try:
            with open(DND_TILE) as f:
                was = f.readline().strip()
        except OSError:
            return get("profile")       # Do not disturb may have ended just now: it sets the mode back, then forgets it
        return next((k for k, v in PROFILES.items() if v == was), "ring")
    return mode


def alarm_in(mode=None):
    """What an alarm does in this mode, or as the phone is now ("dnd" from an older shell means the same); loud in doubt."""
    if mode in (None, "dnd"):
        try:
            mode = alarm_mode()
        except (Fail, OSError, subprocess.TimeoutExpired):
            return "loud"
    return alarms().get("alarms-" + mode, "loud")


def parent_theme():
    """The device theme feedbackd itself would pick (the DT's first compatible), when installed; else "default"."""
    try:
        with open(COMPAT_FILE, "rb") as f:
            first = f.read().split(b"\0")[0].decode().strip()
    except (OSError, UnicodeDecodeError):
        return "default"
    if first and "/" not in first and os.path.isfile(os.path.join(SYSTEM_THEMES, first + ".json")):
        return first
    return "default"


def device_tap(parent):
    """(magnitude, duration ms) of the device theme's own key-pressed tap, or None. The AW8697 (7T) is driven in its
    continuous mode, which needs ~15 ms to ring up the actuator: the 8 ms / 0.3 taps the generic formula gave were
    rough ticks, where the hotdogb theme's 0.8 / 18 ms is the tuned one."""
    if parent == "default":
        return None
    try:
        with open(os.path.join(SYSTEM_THEMES, parent + ".json")) as f:
            for prof in json.load(f).get("profiles", []):
                for fb in prof.get("feedbacks", []):
                    if fb.get("event-name") == "key-pressed" and fb.get("type") == "VibraPattern":
                        return float(fb["magnitudes"][0]), int(fb["durations"][0])
    except (OSError, ValueError, KeyError, IndexError, TypeError):
        pass
    return None


def theme_text(s):
    return json.dumps(theme(s), indent=2) + "\n"


def theme(s):
    feedbacks = []
    parent = parent_theme()
    tap = device_tap(parent)
    for e, switch in TAP_EVENTS.items():
        k = s[SWITCHES[switch]] / 100 if s[switch] else 0
        if tap and k:
            # The device's tuned tap at the default of 40, scaled by the setting. Its length too: the AW8697 starts every
            # buzz with the same overdrive, which is most of an 18 ms tap, and the magnitude is at its top from 50 on.
            f = k / (DEFAULTS["keypress"] / 100)
            mag = [round(min(1.0, tap[0] * f), 2)]
            dur = [round(tap[1] * (1 + f) / 2)]
        else:
            # a short tap; stronger is also a little longer, since small motors barely move in 7 ms
            mag = [round(k, 2)]
            dur = [max(1, round(5 + 10 * k)) if k else 1]
        feedbacks.append({"event-name": e, "type": "VibraPattern", "magnitudes": mag, "durations": dur})
    n = s["notification"] / 100
    for e, fb in NOTE_EVENTS.items():
        fb = dict(fb, **{"event-name": e, "magnitude": round(n, 2)})
        if not n:
            fb["duration"] = 1
        feedbacks.append(fb)
    ring = [{"event-name": e, "type": "Sound", "effect": eff} for e, eff in RING_EVENTS.items()]
    return {"name": THEME, "parent-name": parent,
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
    if key in SWITCHES:
        return "off" if gsettings("get", SCHEMA, "theme").strip("'") == THEME and not strengths()[key] else "on"
    if key in DEFAULTS:
        if gsettings("get", SCHEMA, "theme").strip("'") != THEME:
            # feedbackd's own theme: taps at 0.2, buzzes at full strength
            return {"keypress": 20, "touch-strength": 20, "notification": 100}[key]
        return strengths()[key]
    if key == "max":
        return round(float(gsettings("get", SCHEMA, "max-haptic-strength")) * 100)
    if key == "profile":
        p = gsettings("get", SCHEMA, "profile").strip("'")
        return next((k for k, v in PROFILES.items() if v == p), p)
    if key in ALARMS:
        v = alarms()[key]
        return json.dumps({"value": v, "note": "Alarms won't wake you in this mode." if v == "off" else ""})
    raise Fail("no setting " + key)


def set_(key, value):
    if key in DEFAULTS or key in SWITCHES:
        s = strengths()
        if gsettings("get", SCHEMA, "theme").strip("'") != THEME:
            for k, strength in SWITCHES.items():    # what `get` says while feedbackd's own theme plays, whatever an old file of ours has
                s[k], s[strength] = True, s[strength] or DEFAULTS[strength]
        if key in SWITCHES:
            if value not in ("on", "off"):
                raise Fail("on or off")
            s[key] = value == "on"
            if s[key]:
                s[SWITCHES[key]] = s[SWITCHES[key]] or DEFAULTS[SWITCHES[key]]
        else:
            s[key] = pct(value)
            for k, strength in SWITCHES.items():
                if key == strength and not s[key]:
                    s[k] = False
        write_atomic(THEME_FILE, theme_text(s))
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
        if value == "silent" and os.path.exists(DND_TILE):          # chosen by hand while Do not disturb is on
            write_atomic(DND_TILE, "silent\n")
    elif key in ALARMS:
        if value not in ALARM_CHOICES:
            raise Fail("loud, vibrate or off")
        write_atomic(ALARMS_FILE, json.dumps(dict(alarms(), **{key: value})) + "\n")
    else:
        raise Fail("no setting " + key)


def refresh():
    """A theme written by an older version (no ring sounds, other parent) overrides the new one for good, since it is
    only rewritten when a strength changes: a OnePlus 7T was silent in ring mode after an update (2026-12-20).
    Rewrite it when it differs; leave feedbackd's own theme alone if ours is unused."""
    try:
        with open(THEME_FILE) as f:
            current = f.read()
    except OSError:
        return False
    want = theme_text(strengths())
    if current == want:
        return False
    write_atomic(THEME_FILE, want)
    reload_feedbackd()
    return True


def main(argv):
    try:
        if len(argv) == 2 and argv[0] == "get":
            print(get(argv[1]))
        elif argv[:1] == ["alarm"] and len(argv) < 3:
            print(alarm_in(*argv[1:]))
        elif argv == ["refresh"]:
            print("refreshed" if refresh() else "current")
        elif len(argv) == 3 and argv[0] == "set":
            set_(argv[1], argv[2])
        else:
            raise Fail("usage: haptics.py get KEY | set KEY VALUE | alarm [MODE] | refresh")
    except (Fail, OSError, subprocess.TimeoutExpired) as e:
        print(json.dumps({"error": str(e)}))
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
