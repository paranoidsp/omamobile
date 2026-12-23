#!/bin/bash
# SPDX-License-Identifier: MIT
# What an alarm does in every sound mode with every choice in Settings > Sound > Alarms: which programs
# omamobile-alarm-ring starts, with stand-ins for feedbackd's settings, fbcli, pw-play and omamobile-volume.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/fake" "$t/g"
cat >"$t/fake/gsettings" <<F
#!/bin/sh
f="$t/g/\$3"
[ ! -e "$t/broken" ] || exit 1
case \$1 in get) if [ -f "\$f" ]; then cat "\$f"; else echo "'full'"; fi ;; set) echo "\$4" >"\$f" ;; esac
F
# fbcli as it is: it ends as soon as its input can be read (/dev/null always can)
cat >"$t/fake/fbcli" <<F
#!/usr/bin/python3
import select, sys, time
a = sys.argv
print("buzz", a[a.index("-P") + 1], "important" if "-I" in a else "", a[a.index("-A") + 1], a[a.index("-t") + 1], a[a.index("-w") + 1], file=open("$t/log", "a"))
if select.select([0], [], [], 60)[0]: print("ENDED by its input", file=open("$t/log", "a"))
F
cat >"$t/fake/pw-play" <<F
#!/bin/sh
echo "sound \$2" >>"$t/log"
[ ! -e "$t/noplay" ] || exit 1
exec sleep .1
F
cat >"$t/fake/omamobile-volume" <<F
#!/bin/sh
case \$1 in get) cat "$t/volume" ;; set) echo "volume \$2 \$3" >>"$t/log" ;; esac
F
chmod 755 "$t"/fake/*
echo '{"level": 60, "muted": false}' >"$t/volume"
export HAPTICS_FAKE=$t/fake ALARM_FAKE=$t/fake XDG_CONFIG_HOME=$t/conf XDG_STATE_HOME=$t/state
b=$here/backends/haptics.py; ring=$here/bin/omamobile-alarm-ring
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; cat "$t/log" >&2; exit 1; }
rings() { : >"$t/log"; "$ring" "${1:-1}" </dev/null; }                      # as from a timer: input is /dev/null
does() {                                                                    # what was heard and felt
  local s=
  if grep -q "^sound Alarm" "$t/log"; then s=loud; fi
  if grep -q "^buzz quiet important org.omamobile.alarm" "$t/log"; then s=${s:-vibrate}; elif [[ $s ]]; then s=sound-without-buzz; fi
  echo "${s:-off}"
}

# KV's defaults, 2026-12-23
for m in ring:loud vibrate:loud silent:off; do
  "$b" set profile ${m%:*}; rings; [[ $(does) == ${m#*:} && $("$ring" --how) == ${m#*:} ]] || no "default on ${m%:*}: $(does)"
done
ok "by default an alarm rings out loud and vibrates on ring and on vibrate, and stays off on silent"
for v in loud vibrate off; do for s in loud vibrate off; do
  "$b" set alarms-vibrate $v; "$b" set alarms-silent $s
  "$b" set profile ring; rings; [[ $(does) == loud ]] || no "ring with $v/$s: $(does)"
  "$b" set profile vibrate; rings; [[ $(does) == "$v" ]] || no "vibrate with $v/$s: $(does)"
  "$b" set profile silent; rings; [[ $(does) == "$s" ]] || no "silent with $v/$s: $(does)"
done; done
"$b" set alarms-vibrate vibrate
[[ $("$ring" --how ring) == loud && $("$ring" --how vibrate) == vibrate && $("$ring" --how silent) == off ]] || no "--how MODE"
ok "every pair of choices: each mode does what its own row says, ring always rings"
"$b" set alarms-silent off; "$b" set alarms-vibrate vibrate
python3 - "$("$b" get alarms-silent)" "$("$b" get alarms-vibrate)" <<'P' || no "the rows"
import json, sys
a, b = map(json.loads, sys.argv[1:])
assert a == {"value": "off", "note": "Alarms won't wake you in this mode."} and b == {"value": "vibrate", "note": ""}, (a, b)
P
ok "Stay off says that alarms won't wake you"
for bad in "alarms-vibrate ring" "alarms-silent on" "alarms-ring off"; do "$b" set $bad >/dev/null && no "accepted $bad"; done
ok "bad values are refused"

"$b" set profile vibrate; "$b" set alarms-vibrate loud; rings 2
grep -q "ENDED" "$t/log" && no "the vibration ended at once"
grep -qx "buzz quiet important org.omamobile.alarm 2 7" "$t/log" || no "fbcli must watch longer than the alarm rings"
(($(grep -c "^sound" "$t/log") >= 3)) || no "the sound starts again until the alarm ends"
ok "from a timer (input /dev/null) it rings and vibrates to the end"
for v in '{"level": 0, "muted": false}:10' '{"level": 40, "muted": true}:40'; do
  echo "${v%:*}" >"$t/volume"; rings; grep -qx "volume alarm ${v##*:}" "$t/log" || no "volume $v"
done
echo '{"level": 60, "muted": false}' >"$t/volume"; rings; grep -q "^volume" "$t/log" && no "a good volume is left alone"
ok "an Alarms volume that is muted or at nothing is lifted, any other left alone"
touch "$t/noplay"; rings; grep -q "^buzz full important" "$t/log" || no "no sound from the player: feedbackd plays it"
rm "$t/noplay"; ok "without a working player feedbackd's own alarm sound plays"
touch "$t/broken"; "$b" set alarms-vibrate off; rings; [[ $(does) == loud ]] || no "unknown mode"; rm "$t/broken"
echo '{"alarms-vibrate": "nonsense"}' >"$t/state/omamobile/alarms.json"; "$b" set profile vibrate; rings; [[ $(does) == loud ]] || no "a damaged choice"
echo '[' >"$t/state/omamobile/alarms.json"; rings; [[ $(does) == loud ]] || no "a damaged file"
ok "a sound mode or a choice that can't be read: it rings"
: >"$t/log"; "$ring" 60 & p=$!; sleep 1.5; kill $p; wait $p || no "stopping"
sleep .3; pgrep -f "$t/fake/" >/dev/null && no "something still rings after Dismiss"
ok "stopped by Dismiss, sound and vibration end with it"
grep -q "'org.omamobile.alarm'" "$here/vendor/glib-2.0/90_omamobile-alarm.gschema.override" || no "feedbackd lets our alarm past the mode"
if [[ -f $here/test/fixtures/org.sigxcpu.feedbackd.gschema.xml ]] && command -v glib-compile-schemas >/dev/null; then
  mkdir "$t/s"; cp "$here/test/fixtures/org.sigxcpu.feedbackd.gschema.xml" "$here/vendor/glib-2.0/90_omamobile-alarm.gschema.override" "$t/s/"
  glib-compile-schemas --strict "$t/s" || no "the override compiles"
fi
ok "feedbackd's list lets our alarm past the sound mode"
echo "1..$n"
