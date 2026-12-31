#!/usr/bin/python3 -I
# SPDX-License-Identifier: MIT
"""Haptics and the feedback profile, through feedbackd (S5).

  haptics.py get KEY            prints the value
  haptics.py set KEY VALUE      exit 0, or {"error": ...} and exit 2
  haptics.py refresh            rewrite our theme if it differs from what this version writes (run at session start)

  keys          on | off   the on-screen keyboard's keys (key-pressed; the keyboard sends that from 1.43.1-38 on)
  keypress      0-100  how strong they are; kept while they are off. Setting 0 switches them off, as before there was `keys`
  touch         on | off   Back, a held icon, the lock pattern (button-pressed). Until it has a value of its own it is as
                `keys` is, which was for both before; the first change of either writes both down
  touch-strength  0-100  as keypress, for these
  notification  0-100  the buzz for notifications and messages; 0 = none
  alarm, call   10-100 the same for a ringing alarm and an incoming call
  alarm-length, call-length, notification-length   how long one buzz is, in ms
  alarm-pause, call-pause, notification-pause      the pause after it; 0 for a notification: one buzz instead of two
  alarm-soft, call-soft, notification-soft         on: the buzz starts weak. get answers in JSON, with a note where the
                motor doesn't do that well
  keypress-length  ms; 0 = by the strength (a weaker one is also shorter)
  max           0-100  feedbackd's max-haptic-strength, a cap over every vibration
  profile       ring | vibrate | silent   feedbackd's profile (full, quiet, silent): what the alert slider moves
  alarms-vibrate, alarms-silent   loud | vibrate | off   what alarms do in those two modes; get answers in JSON with a note
                for "off". In ring mode they always ring. Do not disturb never counts. omamobile-alarm-ring asks
                `haptics.py alarm`, which prints the one that counts now
  alarm-sound   beeps | full | bell | soft   what an alarm plays

  haptics.py try alarm|call|notification|keypress   plays that vibration as it is set, in every sound mode, also when
                key presses are off. Another try, or `haptics.py quiet`, ends it.
  haptics.py hear SOUND   plays an alarm sound for a few seconds, at the Alarms volume

keypress, touch-strength and notification are a custom feedbackd theme, "omamobile-settings", in
$XDG_CONFIG_HOME/feedbackd/themes, with the device's own theme (the DT's first compatible, e.g. oneplus,hotdogb) as its
parent when one is installed, else the default theme: only the events named here are changed, and
the strengths are kept in $XDG_STATE_HOME/omamobile/haptics.json to write it from. The theme is selected through
the gsettings key org.sigxcpu.feedbackd theme, and feedbackd is told to reload (SIGHUP) after a change.
HAPTICS_FAKE (tests): a directory whose gsettings stand-in is used and in which nothing is signalled.
"""
import fcntl
import json
import os
import signal
import subprocess
import sys

SCHEMA = "org.sigxcpu.feedbackd"
THEME = "omamobile-settings"
DEFAULTS = {"keypress": 40, "touch-strength": 40, "notification": 70}
SWITCHES = {"keys": "keypress", "touch": "touch-strength"}      # a switch and the strength it keeps while it is off
# What a buzz is made of: (from, to, as shipped). Measured on the OnePlus 7 with its accelerometer (mobile-os
# tools/haptics-measure.py): the motor needs 0.1 s to its full strength and 0.1 s to come to rest, so a shorter buzz stays
# weaker than it is set and buzzes less than 0.1 s apart run together; it moves most evenly from 60 to 80 %.
BUZZ = {"alarm": (10, 100, 60), "alarm-length": (100, 2000, 500), "alarm-pause": (100, 2000, 500),
        "call": (10, 100, 60), "call-length": (100, 2000, 800), "call-pause": (100, 2000, 700),
        "notification-length": (20, 500, 100), "notification-pause": (0, 500, 120), "keypress-length": (0, 60, 0)}
SOFT = {"alarm-soft": False, "call-soft": False, "notification-soft": False}
TAIL = 400      # ms of nothing at the end of a pattern: a late last step must not come after the pattern's end (see NOTE_EVENTS)
ALARMS = {"alarms-vibrate": "loud", "alarms-silent": "off"}
SOUNDS = ("beeps", "full", "bell", "soft")
ALARM_CHOICES = ("loud", "vibrate", "off")
PROFILES = {"ring": "full", "vibrate": "quiet", "silent": "silent"}
TAP_EVENTS = {"key-pressed": "keys", "button-pressed": "touch"}
# The default theme's full (ring) profile only has sounds for incoming calls and message-new-instant, so a plain
# notification, an SMS or an email made none (found 2026-12-20): ring them with the freedesktop sound theme.
RING_EVENTS = {"notification-new-generic": "message", "message-new-sms": "message-new-instant", "message-new-email": "message"}
# All of these buzz the same way, as `notification` is set. A plain notification was a pattern of 50, 250 and 50 ms in the
# default theme (feedbackd 0.8.9): when feedbackd is held up for more than 50 ms, the last step starts after the pattern's
# end and the motor counts as busy for good. From then on it drops every vibration, calls too, until it restarts (OP7,
# 2026-12-23). Rumbles can't do that; a pattern of ours ends with a long step of nothing.
NOTE_EVENTS = ("notification-new-generic", "message-new-instant", "message-new-sms", "message-new-email")
LOOP_EVENTS = {"alarm-clock-elapsed": "alarm", "phone-incoming-call": "call"}      # feedbackd repeats these
TRY_EVENTS = {"alarm": "alarm-clock-elapsed", "call": "phone-incoming-call", "notification": "notification-new-generic",
              "keypress": "omamobile-try-key"}      # the last one is in our theme only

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
RUN = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"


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
        for k, (low, high, shipped) in BUZZ.items():
            s[k] = min(high, max(low, int(d.get(k, shipped))))
        for k, shipped in SOFT.items():
            s[k] = d[k] is True if k in d else shipped
        return s
    except (OSError, ValueError, AttributeError, TypeError):
        return dict(DEFAULTS, **{k: True for k in SWITCHES}, **{k: v[2] for k, v in BUZZ.items()}, **SOFT)


def alarms():
    try:
        with open(ALARMS_FILE) as f:
            d = json.load(f)
        return dict({k: d[k] if d.get(k) in ALARM_CHOICES else v for k, v in ALARMS.items()},
                    **{"alarm-sound": d["alarm-sound"] if d.get("alarm-sound") in SOUNDS else SOUNDS[0]})
    except (OSError, ValueError, AttributeError, TypeError):
        return dict(ALARMS, **{"alarm-sound": SOUNDS[0]})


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


def restarts():
    """The OnePlus 7T's driver stops the motor and starts it again, with a kick, for every change of strength while it
    runs. feedbackd's own alarm and call fade in, ten changes in the first half second of every buzz: that grates."""
    try:
        with open(COMPAT_FILE, "rb") as f:
            return f.read().split(b"\0")[0] == b"oneplus,hotdogb"
    except OSError:
        return False


def climb(strength, length):
    """The steps of one buzz that starts softly: [(magnitude, ms), ...]"""
    if restarts():
        n, step = 2, min(80, length // 2)
    else:
        n = max(2, min(4, length // 40))
        step = min(60, length // n)
    return [(round(strength * i / n, 2), step) for i in range(1, n)] + [(round(strength, 2), length - step * (n - 1))]


def buzz(event, strength, length, pause, soft, count=1):
    """One feedback: `count` buzzes with a pause after each. feedbackd starts it anew as long as an alarm or a call rings."""
    if not strength:
        return {"event-name": event, "type": "VibraRumble", "duration": 1, "magnitude": 0.0}
    if not soft:
        return {"event-name": event, "type": "VibraRumble", "duration": count * (length + pause), "count": count, "pause": pause,
                "magnitude": round(strength, 2)}
    steps = (climb(strength, length) + [(0.0, pause)]) * count
    if event not in LOOP_EVENTS:
        steps[-1] = (0.0, TAIL)
    return {"event-name": event, "type": "VibraPattern", "magnitudes": [m for m, _ in steps], "durations": [d for _, d in steps]}


def theme_text(s):
    return json.dumps(theme(s), indent=2) + "\n"


def theme(s):
    feedbacks = []
    parent = parent_theme()
    tap = device_tap(parent)
    for e, switch in dict(TAP_EVENTS, **{TRY_EVENTS["keypress"]: "keys"}).items():
        k = s[SWITCHES[switch]] / 100 if s[switch] or e not in TAP_EVENTS else 0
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
        if switch == "keys" and k and s["keypress-length"]:
            dur = [s["keypress-length"]]
        feedbacks.append({"event-name": e, "type": "VibraPattern", "magnitudes": mag, "durations": dur})
    pause = s["notification-pause"]
    for e in NOTE_EVENTS:
        feedbacks.append(buzz(e, s["notification"] / 100, s["notification-length"], pause, s["notification-soft"], 2 if pause else 1))
    for e, k in LOOP_EVENTS.items():
        feedbacks.append(buzz(e, s[k] / 100, s[k + "-length"], s[k + "-pause"], s[k + "-soft"]))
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


def pct(value, low=0, high=100):
    try:
        v = int(value)
    except ValueError:
        v = None
    if v is None or not low <= v <= high:
        raise Fail("a whole number from %d to %d" % (low, high))
    return v


def tool(name):
    return os.path.join(FAKE or "/usr/bin", name)


def quiet():
    """Ends what `try` or `hear` plays. Its own process group, and only while it is still that program."""
    try:
        with open(os.path.join(RUN, "omamobile-try.pid")) as f:
            pid = int(f.read())
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            if b"haptics.py" in f.read():
                os.killpg(pid, signal.SIGTERM)
    except (OSError, ValueError):
        pass


def play(argv, seconds):
    """Runs it for that long at most, in place of what an earlier one still plays."""
    quiet()
    if os.getpid() != os.getpgrp():
        os.setpgid(0, 0)
    write_atomic(os.path.join(RUN, "omamobile-try.pid"), "%d\n" % os.getpid())
    try:
        # its input stays open: fbcli ends the feedback as soon as its input can be read
        p = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError:
        raise Fail("can't play it: %s is missing" % os.path.basename(argv[0]))
    try:
        if p.wait(seconds):
            raise Fail("it could not be played")
    except subprocess.TimeoutExpired:
        p.terminate()
        p.wait()


def try_(what):
    if what not in TRY_EVENTS:
        raise Fail("alarm, call, notification or keypress")
    with locked():
        s = strengths()
        if not ours():
            taps_on(s)
            use_ours(s)
        else:
            refresh()       # one from before an update plays what that version had
    argv = [tool("fbcli"), "-A", "org.omamobile.alarm", "-I", "-P", "quiet", "-E", TRY_EVENTS[what]]
    if what in LOOP_EVENTS.values():      # three times, or 3 s
        t = min(8, max(3, round(3 * (s[what + "-length"] + s[what + "-pause"]) / 1000)))
        play(argv + ["-t", str(t), "-w", str(t + 2)], t + 3)
    else:
        play(argv + ["-w", "3"], 4)
    return json.dumps({"ok": True})


def hear(sound):
    if sound not in SOUNDS:
        raise Fail("one of " + ", ".join(SOUNDS))
    where = os.environ.get("ALARM_SOUNDS") if FAKE else None
    path = os.path.join(where or "/usr/share/omamobile-settings/sounds", sound_file(sound))
    if not os.path.isfile(path):
        raise Fail("this sound isn't there")
    play([tool("pw-play"), "--media-role", "Alarm", path], 6)
    return json.dumps({"ok": True})


def sound_file(sound):
    return ("alarm" if sound == SOUNDS[0] else sound) + ".oga"


class locked:
    """One change at a time: the app sets a slider's value while the finger moves and saves it afterwards."""
    def __enter__(self):
        os.makedirs(os.path.dirname(STATE_FILE), exist_ok=True)
        self.f = open(STATE_FILE + ".lock", "w")
        fcntl.flock(self.f, fcntl.LOCK_EX)

    def __exit__(self, *_):
        self.f.close()


def ours():
    return gsettings("get", SCHEMA, "theme").strip("'") == THEME


def taps_on(s):     # what `get` says while feedbackd's own theme plays, whatever an old file of ours has
    for k, strength in SWITCHES.items():
        s[k], s[strength] = True, s[strength] or DEFAULTS[strength]


def use_ours(s):
    write_atomic(THEME_FILE, theme_text(s))
    write_atomic(STATE_FILE, json.dumps(s) + "\n")
    if not ours():
        gsettings("set", SCHEMA, "theme", THEME)
    reload_feedbackd()


def get(key):
    if key in SWITCHES:
        return "off" if ours() and not strengths()[key] else "on"
    if key in DEFAULTS:
        if not ours():
            # feedbackd's own theme: taps at 0.2, buzzes at full strength
            return {"keypress": 20, "touch-strength": 20, "notification": 100}[key]
        return strengths()[key]
    if key in BUZZ:
        return strengths()[key]
    if key in SOFT:
        on = strengths()[key]
        note = "On this phone a soft start is two starts of the motor. At once feels smoother." if on and restarts() else ""
        return json.dumps({"value": "on" if on else "off", "note": note})
    if key == "alarm-sound":
        return alarms()[key]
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
    if key in DEFAULTS or key in SWITCHES or key in BUZZ or key in SOFT:
        s = strengths()
        if not ours():
            taps_on(s)
        if key in BUZZ:
            s[key] = pct(value, *BUZZ[key][:2])
        elif key in SWITCHES or key in SOFT:
            if value not in ("on", "off"):
                raise Fail("on or off")
            s[key] = value == "on"
            if s[key] and key in SWITCHES:
                s[SWITCHES[key]] = s[SWITCHES[key]] or DEFAULTS[SWITCHES[key]]
        else:
            s[key] = pct(value)
            for k, strength in SWITCHES.items():
                if key == strength and not s[key]:
                    s[k] = False
        use_ours(s)
    elif key == "max":
        gsettings("set", SCHEMA, "max-haptic-strength", "%.2f" % (pct(value) / 100))
    elif key == "profile":
        if value not in PROFILES:
            raise Fail("ring, vibrate or silent")
        gsettings("set", SCHEMA, "profile", PROFILES[value])
        if value == "silent" and os.path.exists(DND_TILE):          # chosen by hand while Do not disturb is on
            write_atomic(DND_TILE, "silent\n")
    elif key in ALARMS or key == "alarm-sound":
        choices = ALARM_CHOICES if key in ALARMS else SOUNDS
        if value not in choices:
            raise Fail("one of " + ", ".join(choices))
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
            with locked():
                set_(argv[1], argv[2])
        elif len(argv) == 2 and argv[0] in ("try", "hear"):
            print({"try": try_, "hear": hear}[argv[0]](argv[1]))
        elif argv == ["quiet"]:
            quiet()
            print(json.dumps({"ok": True}))
        else:
            raise Fail("usage: haptics.py get KEY | set KEY VALUE | alarm [MODE] | refresh | try WHAT | hear SOUND | quiet")
    except (Fail, OSError, subprocess.TimeoutExpired) as e:
        print(json.dumps({"error": str(e)}))
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
