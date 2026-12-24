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
if command -v fbd-theme-validate >/dev/null; then
  fbd-theme-validate "$t/conf/feedbackd/themes/omamobile-settings.json" >/dev/null || no "fbd-theme-validate"
  ok "fbd-theme-validate accepts the theme"
fi
echo "1..$n"
