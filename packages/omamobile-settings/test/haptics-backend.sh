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
export HAPTICS_FAKE=$t/fake XDG_CONFIG_HOME=$t/conf XDG_STATE_HOME=$t/state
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
if command -v fbd-theme-validate >/dev/null; then
  fbd-theme-validate "$t/conf/feedbackd/themes/omamobile-settings.json" >/dev/null || no "fbd-theme-validate"
  ok "fbd-theme-validate accepts the theme"
fi
echo "1..$n"
