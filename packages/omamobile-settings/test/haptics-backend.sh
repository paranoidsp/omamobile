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
assert fb["key-pressed"]["magnitudes"] == [0.6] and fb["button-pressed"]["durations"] == [11], fb["key-pressed"]
assert fb["message-new-sms"]["magnitude"] == 0 and fb["notification-new-generic"]["magnitudes"] == [0, 0, 0]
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
# (KV's 7T, 2026-12-20: silent in ring mode after settings -12; regression stale-feedback-theme)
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
"$b" set keypress 30; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["button-pressed"]["magnitudes"]==[0.6] and fb["button-pressed"]["durations"]==[18], fb["button-pressed"]' "$tf" || no "a weaker setting scales the magnitude, keeps the duration"
"$b" set keypress 100; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[1.0]' "$tf" || no "full caps at 1.0"
"$b" set keypress 0; python3 -c 'import json,sys; fb={f["event-name"]:f for f in json.load(open(sys.argv[1]))["profiles"][0]["feedbacks"]}; assert fb["key-pressed"]["magnitudes"]==[0.0] and fb["key-pressed"]["durations"]==[1]' "$tf" || no "0 is no tap"
ok "taps follow the device theme's tuned tap, scaled by the setting"
rm -f "$t/compat" "$t/sys/oneplus,hotdogb.json"; "$b" refresh >/dev/null
ok "the parent is the installed device theme, else default"
if command -v fbd-theme-validate >/dev/null; then
  fbd-theme-validate "$t/conf/feedbackd/themes/omamobile-settings.json" >/dev/null || no "fbd-theme-validate"
  ok "fbd-theme-validate accepts the theme"
fi
echo "1..$n"
