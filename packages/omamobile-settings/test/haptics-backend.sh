#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/haptics.py with a gsettings stand-in: strengths write a feedbackd theme with the default theme as parent
# and select it; the cap and the sound mode go to feedbackd's gsettings keys; bad values are refused.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/fake" "$t/g"
cat >"$t/fake/gsettings" <<F
#!/bin/sh
f="$t/g/\$3"
case \$1 in get) if [ -f "\$f" ]; then cat "\$f"; else case \$3 in theme) echo "'default'";; profile) echo "'full'";; max-haptic-strength) echo 1.0;; esac; fi ;;
set) echo "\$4" > "\$f" ;; esac
F
chmod 755 "$t/fake/gsettings"
export HAPTICS_FAKE=$t/fake XDG_CONFIG_HOME=$t/conf XDG_STATE_HOME=$t/state HAPTICS_DT_COMPAT=$t/compat HAPTICS_SYSTEM_THEMES=$t/sys
b=$here/backends/haptics.py
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }
[[ $("$b" get keypress) == 20 ]] || no "feedbackd's own theme reads as 20"; ok "before any change, the default theme's strength"
"$b" set keypress 60; [[ $("$b" get keypress) == 60 ]] || no keypress
[[ $(cat "$t/g/theme") == omamobile-settings ]] || no "theme selected"
"$b" set notification 0; [[ $("$b" get notification) == 0 && $("$b" get keypress) == 60 ]] || no notification
python3 - "$t/conf/feedbackd/themes/omamobile-settings.json" <<'P'
import json, sys
t = json.load(open(sys.argv[1]))
assert t["name"] == "omamobile-settings" and t["parent-name"] == "default"
fb = {f["event-name"]: f for f in t["profiles"][0]["feedbacks"]}
assert fb["key-pressed"]["magnitudes"] == [0.6] and fb["key-pressed"]["durations"] == [11], fb["key-pressed"]
assert fb["message-new-sms"]["magnitude"] == 0 and fb["notification-new-generic"]["magnitude"] == 0
P
ok "the theme carries both strengths, parented on the default theme"
python3 - "$t/conf/feedbackd/themes/omamobile-settings.json" <<'P'
import json, sys
t = json.load(open(sys.argv[1]))
full = {f["event-name"]: f for p in t["profiles"] if p["name"] == "full" for f in p["feedbacks"]}
assert all(full[e]["type"] == "Sound" and full[e]["effect"] for e in ("notification-new-generic", "message-new-sms", "message-new-email")), full
P
ok "the ring (full) profile sounds notifications, SMS and email, which the default theme leaves silent"
"$b" set max 35; [[ $("$b" get max) == 35 ]] || no max; ok "vibration limit"
for m in vibrate silent ring; do "$b" set profile $m; [[ $("$b" get profile) == $m ]] || no "profile $m"; done
[[ $(cat "$t/g/profile") == full ]] || no "ring is full"; ok "sound mode maps to feedbackd's profiles"
for bad in "keypress 101" "keypress x" "max -1" "profile loud" "nope 1"; do
  out=$("$b" set $bad) && no "accepted $bad"; [[ $out == *error* ]] || no "no error for $bad"
done
ok "bad values are refused"
# A theme from an older version (no full-profile sounds) is rewritten at session start, a current one is left alone
# (a OnePlus 7T, 2026-12-20: silent in ring mode after settings -12)
tf=$t/conf/feedbackd/themes/omamobile-settings.json
python3 - "$tf" <<'P'
import json, sys
t = json.load(open(sys.argv[1])); t["profiles"] = [p for p in t["profiles"] if p["name"] != "full"]
json.dump(t, open(sys.argv[1], "w"))
P
[[ $("$b" refresh) == refreshed ]] || no "a stale theme is rewritten"
grep -c '"Sound"' "$tf" >/dev/null || no "the rewritten theme has the ring sounds"
[[ $("$b" refresh) == current ]] || no "a current theme is left alone"
rm "$tf"; [[ $("$b" refresh) == current && ! -e $tf ]] || no "no theme of ours: nothing written"
"$b" set notification 0
grep -cx "ExecStartPre=-/usr/lib/omamobile-settings/backends/haptics.py refresh" "$here/vendor/systemd/user/omamobile-settings-restore.service" >/dev/null || no "the restore unit refreshes the theme at session start"
ok "refresh rewrites a stale theme only, at every session start"
# Parent: the device theme feedbackd would pick (DT first compatible), when installed
mkdir -p "$t/sys"; printf 'oneplus,hotdogb\0qcom,sm8150\0' > "$t/compat"
"$b" refresh >/dev/null; python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["parent-name"] == "default"' "$tf" || no "no device theme: default parent"
echo '{}' > "$t/sys/oneplus,hotdogb.json"
[[ $("$b" refresh) == refreshed ]] || no "a parent change refreshes"
python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["parent-name"] == "oneplus,hotdogb"' "$tf" || no "the device theme is the parent"
# The device theme's tuned tap (hotdogb: 0.8 for 18 ms, the AW8697 needs ~15 ms to ring up) replaces the generic 8 ms one
cp ../omamobile-device-hotdogb/feedbackd/oneplus,hotdogb.json "$t/sys/" 2>/dev/null || cp "$here/../omamobile-device-hotdogb/feedbackd/oneplus,hotdogb.json" "$t/sys/"
"$b" set keypress 40; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[0.8] and fb["key-pressed"]["durations"]==[18], fb["key-pressed"]' "$tf" || no "the default tap is the device theme's"
"$b" set keypress 30; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[0.6] and fb["key-pressed"]["durations"]==[16], fb["key-pressed"]' "$tf" || no "a weaker setting is weaker and shorter"
"$b" set keypress 100; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[1.0] and fb["key-pressed"]["durations"]==[32]' "$tf" || no "full caps at 1.0"
"$b" set keypress 0; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[0.0] and fb["key-pressed"]["durations"]==[1]' "$tf" || no "0 is no tap"
ok "taps follow the device theme's tuned tap, scaled by the setting"
# The switch: the strength stays while it is off, and a strength of 0 from before there was a switch is "off"
state=$(find "$t" -name haptics.json)
"$b" set keypress 60; "$b" set keys off; [[ $("$b" get keys) == off && $("$b" get keypress) == 60 ]] || no "off keeps the strength"
grep -q '"keys": false' "$state" || no "the switch is stored"
"$b" set keypress 50; [[ $("$b" get keys) == off ]] || no "a new strength doesn't switch it on"
"$b" set keys on; [[ $("$b" get keys) == on && $("$b" get keypress) == 50 ]] || no "on again with the strength"
echo '{"keypress": 0, "notification": 70}' >"$state"; [[ $("$b" get keys) == off && $("$b" get keypress) == 0 ]] || no "an old 0 is off"
"$b" refresh >/dev/null; "$b" set notification 60; [[ $("$b" get keys) == off ]] || no "an old 0 stays off"
python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["button-pressed"]["magnitudes"]==[0.0]==fb["key-pressed"]["magnitudes"]' "$tf" || no "off is no tap"
"$b" set keys maybe 2>/dev/null && no "on or off only"
"$b" set keys on; [[ $("$b" get keys) == on && $("$b" get keypress) == 40 ]] || no "on again after an old 0: the default strength"
"$b" set keypress 0; [[ $("$b" get keys) == off && $("$b" get keypress) == 0 ]] || no "0 is off"; "$b" set keys on
echo '{"keypress": 0, "notification": 70}' >"$state"; rm "$t/g/theme"; [[ $("$b" get keys) == on ]] || no "feedbackd's own theme taps"
"$b" set keypress 30; [[ $("$b" get keys) == on && $("$b" get keypress) == 30 ]] || no "and goes on doing so with a strength of ours"
ok "vibrate on key press: off keeps the strength, an old strength of 0 is off"
# Touches (button-pressed) have a switch and a strength of their own. Before they went by the keys' (key-pressed): the update
# takes that over once, whichever of the two is changed first, and rewrites nothing until then.
mag() { python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; print(float(fb[sys.argv[2]]["magnitudes"][0]))' "$tf" "$1"; }
four() { echo "$("$b" get keys) $("$b" get keypress) $("$b" get touch) $("$b" get touch-strength)"; }
echo "'omamobile-settings'" >"$t/g/theme"
for first in "keys on" "keypress 50" "touch off" "notification 60"; do
  echo '{"keypress": 30, "notification": 70, "keys": false}' >"$state"; [[ $(four) == "off 30 off 30" ]] || no "touches start as the keys were: $(four)"
  "$b" refresh >/dev/null; [[ $("$b" refresh) == current && $(mag button-pressed) == 0.0 && $(mag key-pressed) == 0.0 ]] || no "off stays off over the update"
  "$b" set $first; "$b" set keys on; "$b" set keypress 80
  [[ $(four) == "on 80 off 30" && $(mag button-pressed) == 0.0 && $(mag key-pressed) == 1.0 ]] || no "after '$first' the keys' switch still moves the touches: $(four)"
done
"$b" set touch on; "$b" set keys off; [[ $(four) == "off 80 on 30" && $(mag button-pressed) == 0.6 && $(mag key-pressed) == 0.0 ]] || no "touches alone: $(four)"
"$b" set touch-strength 0; [[ $(four) == "off 80 off 0" ]] || no "0 is off: $(four)"
"$b" set touch on; [[ $(four) == "off 80 on 40" ]] || no "on again after a 0: $(four)"
echo '{"keypress": 60, "notification": 70, "keys": true}' >"$state"; "$b" set keys off; [[ $(four) == "off 60 on 60" ]] || no "on stays on: $(four)"
echo '{"keypress": 0, "notification": 70}' >"$state"; "$b" set keys on; [[ $(four) == "on 40 off 0" ]] || no "an old strength of 0 is off for touches too: $(four)"
"$b" set touch maybe 2>/dev/null && no "on or off only"
ok "touch vibration goes by itself, and starts as the key press switch was"
rm -f "$t/compat" "$t/sys/oneplus,hotdogb.json"; "$b" refresh >/dev/null
ok "the parent is the installed device theme, else default"
# Every sound mode has what it should for a call, a message, a notification and an alarm, through all three themes as
# feedbackd merges them: ring has a sound and a buzz, vibrate a buzz, silent neither (alarms included). And no buzz is a
# pattern whose last step buzzes: a late one leaves feedbackd's motor busy for good (OP7, 2026-12-23).
for c in guacamoleb hotdogb; do
  cp "$here/../omamobile-device-$c/feedbackd/oneplus,$c.json" "$t/sys/"; printf 'oneplus,%s\0qcom,sm8150\0' $c >"$t/compat"
  "$b" set notification 70; "$b" set keypress 40
  python3 - "$here/test/fixtures/feedbackd-default.json" "$t/sys/oneplus,$c.json" "$tf" <<'P' || no "every sound mode has its feedback ($c)"
import json, sys
def merged(files):
    m = {}
    for f in files:
        for p in json.load(open(f))["profiles"]:
            m.setdefault(p["name"], {}).update({x["event-name"]: x for x in p["feedbacks"]})
    return m
def level(m, event, mode):      # fbd_feedback_theme_lookup_feedback: this mode's own and all below it
    return {x["type"][:5] for p in {"full": ("full", "quiet", "silent"), "quiet": ("quiet", "silent"), "silent": ("silent",)}[mode]
            for x in [m[p].get(event)] if x and x["type"] in ("Sound", "VibraPattern", "VibraRumble", "VibraPeriodic")}
want = {"full": {"Sound", "Vibra"}, "quiet": {"Vibra"}, "silent": set()}
for files in (sys.argv[1:], sys.argv[1:3]):      # with our theme, and before a strength was ever set
    m = merged(files)
    for mode in want:
        for e in ("phone-incoming-call", "message-new-instant", "message-new-sms", "message-new-email", "notification-new-generic", "alarm-clock-elapsed"):
            assert level(m, e, mode) == want[mode], (mode, e, level(m, e, mode))
    for p in m.values():
        for e, x in p.items():
            assert x["type"] != "VibraPattern" or len(x["magnitudes"]) == 1 or x["magnitudes"][-1] == 0, (e, x)
P
done
ok "ring, vibrate and silent have their feedback for calls, messages, notifications and alarms; none can block the motor"
# The Vibration page: strength, length, pause and start of an alarm, a call and a notification
fb() { python3 -c 'import json,sys; f={x["event-name"]:x for x in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}[sys.argv[2]]; f.pop("event-name"); print(json.dumps(f, sort_keys=True))' "$tf" "$1"; }
is() { [[ $(fb "$1") == "$2" ]] || no "$1 is $(fb "$1"), not $2"; }
rm -f "$t/compat" "$state"; "$b" set notification 70
is alarm-clock-elapsed '{"count": 1, "duration": 1000, "magnitude": 0.6, "pause": 500, "type": "VibraRumble"}'
is phone-incoming-call '{"count": 1, "duration": 1500, "magnitude": 0.6, "pause": 700, "type": "VibraRumble"}'
for e in notification-new-generic message-new-instant message-new-sms message-new-email; do
  is $e '{"count": 2, "duration": 440, "magnitude": 0.7, "pause": 120, "type": "VibraRumble"}'
done
python3 - "$here/settings.d/10-omamobile-settings.toml" "$b" <<'P' || no "Settings and the backend start from the same values"
import json, subprocess, sys, tomllib
n = 0
for k, v in tomllib.load(open(sys.argv[1], "rb")).items():
    if not k.startswith(("haptics.alarm.", "haptics.call.", "haptics.notification.", "haptics.keypress.length")): continue
    got = subprocess.run([sys.argv[2], *v["get"][1:]], capture_output=True, text=True).stdout.strip()
    want = v["default"]
    if v["type"] == "bool": got, want = json.loads(got)["value"], "on" if want else "off"
    assert got == str(want), (k, got, want)
    for x in ("min", "max") if v["type"] == "int" and not k.endswith("n.strength") else ():
        assert "error" not in subprocess.run([sys.argv[2], "set", v["set"][2], str(v[x])], capture_output=True, text=True).stdout, (k, x)
        assert "error" in subprocess.run([sys.argv[2], "set", v["set"][2], str(v[x] + (1 if x == "max" else -1))], capture_output=True, text=True).stdout, (k, x)
    if v["type"] == "int": subprocess.run([sys.argv[2], "set", v["set"][2], str(v["default"])], check=True)
    n += 1
assert n == 13, n
P
"$b" set alarm 80; "$b" set alarm-length 300; "$b" set alarm-pause 900
is alarm-clock-elapsed '{"count": 1, "duration": 1200, "magnitude": 0.8, "pause": 900, "type": "VibraRumble"}'
is phone-incoming-call '{"count": 1, "duration": 1500, "magnitude": 0.6, "pause": 700, "type": "VibraRumble"}'
"$b" set alarm-soft on; [[ $("$b" get alarm-soft) == '{"value": "on", "note": ""}' ]] || no "soft"
is alarm-clock-elapsed '{"durations": [60, 60, 60, 120, 900], "magnitudes": [0.2, 0.4, 0.6, 0.8, 0.0], "type": "VibraPattern"}'
"$b" set notification-soft on; is message-new-sms '{"durations": [50, 50, 120, 50, 50, 400], "magnitudes": [0.35, 0.7, 0.0, 0.35, 0.7, 0.0], "type": "VibraPattern"}'
"$b" set notification-pause 0; is message-new-sms '{"durations": [50, 50, 400], "magnitudes": [0.35, 0.7, 0.0], "type": "VibraPattern"}'
"$b" set notification-soft off; is message-new-sms '{"count": 1, "duration": 100, "magnitude": 0.7, "pause": 0, "type": "VibraRumble"}'
"$b" set keypress 40; is key-pressed "$(fb button-pressed)"; "$b" set keypress-length 30
[[ $(fb key-pressed) == *'"durations": [30]'* && $(fb button-pressed) != *30* ]] || no "the length is the keys' alone: $(fb key-pressed)"
printf 'oneplus,hotdogb\0qcom,sm8150\0' >"$t/compat"; "$b" refresh >/dev/null
[[ $("$b" get alarm-soft) == *"two starts"* ]] || no "a note where a soft start is two"
is alarm-clock-elapsed '{"durations": [80, 220, 900], "magnitudes": [0.4, 0.8, 0.0], "type": "VibraPattern"}'
ok "alarm, call, notification and key press each have their own strength, length, pause and start"
# Try plays one alone: past the sound mode, with its input left open (else fbcli ends at once), also a key press that is off
cat >"$t/fake/fbcli" <<F
#!/usr/bin/python3
import select, sys
print(*sys.argv[1:], file=open("$t/tried", "a"), flush=True)
print("ended by its input" if select.select([0], [], [], .3)[0] else "ran", file=open("$t/tried", "a"), flush=True)
F
cat >"$t/fake/pw-play" <<F
#!/bin/sh
echo "\$1 \$2 \${3##*/}" >>"$t/tried"; exec sleep 5
F
chmod 755 "$t"/fake/*; mkdir "$t/run"; export XDG_RUNTIME_DIR=$t/run
rm "$t/g/theme"; "$b" set keys off
tries() { : >"$t/tried"; [[ $("$b" try $1) == '{"ok": true}' ]] || no "try $1"; [[ $(paste -sd'|' "$t/tried") == "-A org.omamobile.alarm -I -P quiet -E $2|ran" ]] || no "try $1: $(cat "$t/tried")"; }
"$b" set alarm-length 500; "$b" set alarm-pause 500
tries alarm "alarm-clock-elapsed -t 3 -w 5"; tries call "phone-incoming-call -t 4 -w 6"; tries notification "notification-new-generic -w 3"; tries keypress "omamobile-try-key -w 3"
[[ $(fb key-pressed) == *'"magnitudes": [0]'* && $(fb omamobile-try-key) == *'"durations": [30]'* && $(fb omamobile-try-key) == *'[0.8]'* ]] || no "Try buzzes with the key press off: $(fb omamobile-try-key)"
sed -i 's/"duration": 1000/"duration": 1234/' "$tf"; "$b" try alarm >/dev/null; grep -c 1234 "$tf" >/dev/null && no "Try plays an older version's theme"
"$b" try nothing >/dev/null && no "only what there is to try"
: >"$t/tried"; s=$SECONDS; ALARM_SOUNDS=$here/sounds "$b" hear bell >/dev/null & p=$!; sleep 1; "$b" quiet >/dev/null; wait $p && no "quiet stops it"
((SECONDS - s < 4)) && [[ $(<"$t/tried") == "--media-role Alarm bell.oga" ]] || no "hear and quiet: $(cat "$t/tried")"
ALARM_SOUNDS=$t "$b" hear bell >/dev/null && no "a sound that isn't there"
ok "Try plays one vibration alone, an alarm sound plays until it is stopped"
if command -v fbd-theme-validate >/dev/null; then
  fbd-theme-validate "$t/conf/feedbackd/themes/omamobile-settings.json" >/dev/null || no "fbd-theme-validate"
  ok "fbd-theme-validate accepts the theme"
fi
echo "1..$n"
