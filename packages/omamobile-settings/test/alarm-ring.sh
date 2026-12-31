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
echo "sound \$2 \${3##*/}" >>"$t/log"
[ ! -e "$t/noplay" ] || exit 1
case \$3 in "$t"/*|*/sounds/alarm*) [ ! -e "$t/badsound" ] || exit 1 ;; esac
exec sleep .1
F
cat >"$t/fake/omamobile-volume" <<F
#!/bin/sh
case \$1 in get) cat "$t/volume" ;; set) echo "volume \$2 \$3" >>"$t/log" ;; esac
F
chmod 755 "$t"/fake/*
cat >"$t/fake/omarchy-shell" <<F
#!/bin/sh
[ "\$1" != notifications ] || { cat "$t/dnd"; exit; }
echo "light \$*" >>"$t/log"; echo ok
F
chmod 755 "$t/fake/omarchy-shell"
echo '{"level": 60, "muted": false}' >"$t/volume"
echo off >"$t/dnd"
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

# The defaults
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
# Do not disturb never counts (the shell stand-in says it is on), only the slider's mode does
echo on >"$t/dnd"; "$b" set alarms-vibrate loud; "$b" set alarms-silent off
for m in ring:loud vibrate:loud silent:off; do
  "$b" set profile ${m%:*}; rings; [[ $(does) == ${m#*:} ]] || no "switched on in Settings, on ${m%:*}: $(does)"
done
tile=$t/state/omamobile/dnd-prev-profile
for m in full:loud quiet:loud silent:off; do                            # the shade's tile silences the phone as well
  "$b" set profile silent; echo ${m%:*} >"$tile"; rings; [[ $(does) == ${m#*:} ]] || no "the shade's tile, slider on ${m%:*}: $(does)"
done
echo full >"$tile"; "$b" set profile silent; rings; [[ $(does) == off && $(cat "$tile") == silent ]] || no "silent chosen by hand: $(does)"
rm "$tile"; [[ $("$ring" --how dnd) == off ]] || no "an older shell's question"
"$b" set profile ring; [[ $("$ring" --how dnd) == loud ]] || no "an older shell's question, on ring"
echo off >"$t/dnd"; ok "Do not disturb changes nothing: on ring and vibrate the alarm rings out loud, on silent it stays off"
ok "every pair of choices: each mode does what its own row says, ring always rings"
"$b" set alarms-silent off; "$b" set alarms-vibrate vibrate
python3 - "$("$b" get alarms-silent)" "$("$b" get alarms-vibrate)" <<'P' || no "the rows"
import json, sys
a, b = map(json.loads, sys.argv[1:])
assert a == {"value": "off", "note": "Alarms won't wake you in this mode."} and b == {"value": "vibrate", "note": ""}, (a, b)
P
ok "Stay off says that alarms won't wake you"
for bad in "alarms-dnd off" "alarms-vibrate ring" "alarms-silent on" "alarms-ring off"; do "$b" set $bad >/dev/null && no "accepted $bad"; done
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
grep -qx "light lock wake" "$t/log" || no "the screen"
"$b" set profile silent; rings; [[ ! -s $t/log ]] || no "an alarm that stays off leaves the screen dark"
"$b" set profile vibrate; ok "it lights the screen as a call does, and not when it stays off"
sounds() { grep "^sound" "$t/log" | cut -d' ' -f3 | paste -sd' '; }
rings 2; [[ $(sounds) == "alarm-rise.oga alarm.oga"* && $(grep -c alarm-rise "$t/log") == 1 ]] || no "soft once, then full: $(sounds)"
ok "our own sound: the rising one first, once, then the full one"
for c in full bell soft; do
  "$b" set alarm-sound $c; rings 2; [[ $(sounds) == "$c-rise.oga $c.oga"* && $(sounds) != *alarm* ]] || no "the chosen sound $c: $(sounds)"
done
mkdir "$t/some"; cp "$here"/sounds/alarm*.oga "$t/some/"; ALARM_SOUNDS=$t/some rings; [[ $(sounds) == "alarm-rise.oga"* ]] || no "the chosen sound is gone: $(sounds)"
"$b" set alarm-sound nonsense 2>/dev/null && no "only sounds there are"
"$b" set alarm-sound beeps; rings; [[ $(sounds) == "alarm-rise.oga"* ]] || no "back to the beeps: $(sounds)"
ok "the alarm sound chosen in Settings plays; one that is gone gives way to the beeps"
mkdir "$t/nosound"; ALARM_SOUNDS=$t/nosound rings; [[ $(sounds) == "alarm-clock-elapsed.oga"* && $(sounds) != *alarm.oga* ]] || no "no file of ours: $(sounds)"
: >"$t/nosound/alarm-rise.oga"; : >"$t/nosound/alarm.oga"; ALARM_SOUNDS=$t/nosound rings; [[ $(sounds) == "alarm-clock-elapsed.oga"* ]] || no "empty files of ours: $(sounds)"
ok "without our files the freedesktop alarm sound plays"
touch "$t/badsound"; : >"$t/log"; "$ring" 7 </dev/null; rm "$t/badsound"
[[ $(sounds) == "alarm-rise.oga alarm-clock-elapsed.oga alarm-rise.oga alarm-clock-elapsed.oga alarm-clock-elapsed.oga"* ]] || no "our files can't be played: $(sounds)"
ok "a file of ours that can't be played: the freedesktop one plays, and stays after the second failure"
touch "$t/noplay"; rings; grep -q "^buzz full important" "$t/log" || no "no sound from the player: feedbackd plays it"
: >"$t/log"; "$ring" 9 & p=$!; sleep 2; rm "$t/noplay"; wait $p; tail -4 "$t/log" | grep -c "^sound Alarm" >/dev/null || no "the player is tried again"
tail -n +2 "$t/log" | grep "^buzz" | tail -1 | grep -c "^buzz quiet" >/dev/null || no "feedbackd's sound goes when ours plays"
ok "without a working player feedbackd's own alarm sound plays, until ours works"
mv "$t/fake/fbcli" "$t/fbcli"; : >"$t/log"; "$ring" 5 & p=$!; sleep 1.5; mv "$t/fbcli" "$t/fake/fbcli"; wait $p
grep -q "^buzz quiet" "$t/log" || no "the vibration is tried again"; ok "due while the phone starts: it vibrates as soon as feedbackd is there"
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

# The command around it, as its timer runs it: input /dev/null, the notification service up only at the third try
export MOBILE_OS_CONF=$t/mo MOBILE_OS_STATE=$t/mos HOME=$t/home PATH=$t/cmd:$PATH
mkdir -p "$t/cmd" "$t/mo/alarms" "$t/home"
cat >"$t/cmd/notify-send" <<F
#!/bin/sh
echo x >>"$t/tries"; [ \$(wc -l <"$t/tries") -ge 3 ] || exit 1
sleep 1; cat "$t/answer"
F
for c in systemctl busctl systemd-inhibit; do printf '#!/bin/sh\nexit 0\n' >"$t/cmd/$c"; done
printf '#!/bin/sh\n[ "$1" != --how ] || { echo loud; exit; }\necho start >>"%s/log"; trap "echo stop >>%s/log; exit 0" TERM; while :; do sleep .1; done\n' "$t" "$t" >"$t/cmd/omamobile-alarm-ring"
chmod 755 "$t"/cmd/*
fire() { : >"$t/log"; : >"$t/tries"; echo "$2" >"$t/answer"; "$here/bin/mobile-os" _fire alarm "$1" </dev/null; }
def() { printf 'id=%s\nlabel=Up\nrepeat=%s\ncalendar=%s\n' "$1" "$2" "$3" >"$t/mo/alarms/$1.alarm"; }
def a once "$(date '+%F %T')"; fire a dismiss
[[ $(paste -sd' ' "$t/log") == "start stop" && $(wc -l <"$t/tries") == 3 && ! -e $t/mo/alarms/a.alarm ]] || no "a one-time alarm: rings until Dismiss, then gone"
ok "the alarm rings until Dismiss, also when the notification service comes up late"
# The lock screen and a volume key answer with a command of their own; the notification then goes too
export XDG_RUNTIME_DIR=$t/rt; mkdir -p "$t/rt"
cat >"$t/cmd/notify-send" <<F
#!/usr/bin/python3
import signal, sys, time
def off(*_): print("card closed", file=open("$t/log", "a")); sys.exit(0)
signal.signal(signal.SIGINT, off); time.sleep(60)
F
printf '#!/bin/sh\n[ "$1" != --how ] || { cat "%s/way"; exit; }\necho start >>"%s/log"; trap "echo stop >>%s/log; exit 0" TERM; while :; do sleep .1; done\n' "$t" "$t" "$t" >"$t/cmd/omamobile-alarm-ring"
now=$t/rt/omamobile-alarm.json; m=$here/bin/mobile-os
for a in snooze dismiss; do
  echo loud >"$t/way"; def a once "$(date '+%F %T')"; fire a "" & p=$!; sleep 1.5
  python3 -c 'import json, sys, time; d = json.load(open(sys.argv[1])); assert d["label"] == "Up" and len(d["at"]) == 5 and 0 < d["until"] - time.time() <= 12, d' "$now" || no "it says that it rings"
  "$m" alarm answer $a || no "$a from the lock screen"
  s=$SECONDS; wait $p; ((SECONDS - s <= 2)) || no "$a takes too long"
  [[ $(paste -sd' ' "$t/log") == "start card closed stop" && ! -e $now && -z $(ls "$t/rt") ]] || no "$a from the lock screen ends it, notification and all"
  [[ -e $t/mo/alarms/a-snz.alarm ]] && s=snooze || s=dismiss; [[ $s == $a ]] || no "$a, not $s"; rm -f "$t/mo/alarms/a-snz.alarm"
done
"$m" alarm answer snooze 2>/dev/null && no "nothing rings, nothing to answer"
echo '{"pid": 999999999, "until": 99999999999}' >"$now"; "$m" alarm answer snooze 2>/dev/null && no "a file left behind is no alarm"; rm "$now"
echo off >"$t/way"; def a once "$(date '+%F %T')"; fire a "" & p=$!; sleep 1.5; [[ ! -e $now ]] || no "an alarm that stays off leaves the lock screen alone"
kill $(pgrep -P $p -f _fire) $p 2>/dev/null; wait $p || true
echo loud >"$t/way"; def a once "$(date '+%F %T')"; "$m" _fire alarm a </dev/null & p=$!; sleep 1.5; [[ -e $now ]] || no "it says that it rings"
kill $p; wait $p || no "stopped from outside is no failure"; [[ ! -e $now ]] || no "stopped from outside, it no longer says that it rings"
pkill -f "$t/cmd/" || true; sleep .5
def a once "$(date '+%F %T')"; fire a "" & p=$!; sleep 1.5; chmod a-w "$t/mo/alarms"; "$m" alarm answer snooze; sleep 1.5
[[ $(paste -sd' ' "$t/log") == "start card closed" ]] || { chmod u+w "$t/mo/alarms"; no "a snooze that can't be saved: it rings on"; }
chmod u+w "$t/mo/alarms"; sleep 6
python3 -c 'import json, sys, time; assert 5 < json.load(open(sys.argv[1]))["until"] - time.time() <= 12' "$now" || no "while it rings it goes on saying so, a few seconds at a time"
"$m" alarm answer snooze; wait $p; [[ $(paste -sd' ' "$t/log") == "start card closed card closed stop" && -e $t/mo/alarms/a-snz.alarm ]] || no "answered again, it is snoozed"
rm "$t/mo/alarms/a-snz.alarm"
pkill -f "$t/cmd/" || true; sleep .5
ok "Dismiss and Snooze from the lock screen or a volume key, only while an alarm really rings"
# While its notification can't be shown at all, it can still be answered
printf '#!/bin/sh\nexit 1\n' >"$t/cmd/notify-send"
def a once "$(date '+%F %T')"; fire a "" & p=$!; sleep 18
"$m" alarm answer dismiss || { kill $(pgrep -P $p -f _fire) $p; no "no notification for 18 s: a volume key still answers"; }
wait $p; pkill -f "$t/cmd/" || true
ok "without a notification it can be answered too"
# What a full disk leaves of one alarm doesn't cost the others theirs
def b daily "*-*-* 07:00:00"; : >"$t/mo/alarms/a-snz.alarm"; "$m" sync >/dev/null 2>&1
[[ -e $t/home/.config/systemd/user/mobile-os-alarm-b.timer ]] || no "an empty alarm file: the other alarms are still set"
rm "$t/mo/alarms/"*; "$m" sync >/dev/null; ok "a broken alarm file doesn't stop the others"
# Its own timer stays too, until the file is really gone: a daily alarm must not go silent because its file was damaged
tm() { local x; for x; do [[ -e $t/home/.config/systemd/user/mobile-os-alarm-$x.timer ]] || return 1; done; }
def a daily "*-*-* 06:00:00"; def b daily "*-*-* 07:00:00"; "$m" sync >/dev/null; tm a b || no "two alarms, two timers"
for bad in "" 'id=a\n' '\xff\xfe\x00'; do
  printf "$bad" >"$t/mo/alarms/a.alarm"; "$m" sync >/dev/null 2>&1 || no "sync ends well with a file of '$bad'"
  tm a b || no "a file of '$bad': both timers stay"
  "$m" alarm list 2>/dev/null | grep -c 07:00 >/dev/null || no "a file of '$bad': the list still shows the other alarm"
  [[ $("$m" alarm list 2>/dev/null | grep "^a ") == *"Damaged alarm"*"mobile-os alarm rm a" ]] || no "a file of '$bad': listed as damaged"
done
"$m" alarm rm a >/dev/null || no "a damaged alarm can be deleted"
[[ $("$m" alarm list) != *Damaged* && ! -e $t/mo/alarms/a.alarm ]] || no "deleted, it is off the list"
tm b && ! tm a || no "the file is gone: so is its timer, and only that"
rm "$t/mo/alarms/"*; "$m" sync >/dev/null; ok "a damaged alarm keeps its timer, is listed as damaged, and can be deleted"
# However it goes away without a button (put away at once, swiped or cleared later, an error): it rings on and is shown again
cat >"$t/cmd/notify-send" <<F
#!/bin/sh
echo x >>"$t/tries"
case \$(wc -l <"$t/tries") in 1) exit 0 ;; 2) sleep 4; exit 0 ;; 3) sleep 1; exit 1 ;; 4) echo closed; exit 0 ;; esac
echo "stops so far: \$(grep -c stop "$t/log")" >>"$t/log"; cat "$t/answer"
F
def a once "$(date '+%F %T')"; fire a dismiss
[[ $(paste -sd' ' "$t/log") == "start stops so far: 0 stop" && $(wc -l <"$t/tries") == 5 ]] || no "only Dismiss or Snooze ends it"
ok "only Dismiss or Snooze ends an alarm, however else its notification goes away"
cat >"$t/cmd/notify-send" <<F
#!/bin/sh
sleep 1; cat "$t/answer"
F
# systemd ends a service that has run over 90 s when it reloads after the service's file is gone: the snooze's timer has to
# run before that, and no reload may follow
units=$t/home/.config/systemd/user
cat >"$t/cmd/systemctl" <<F
#!/bin/sh
echo "\$2 \$3 \$4 \$([ -e "$units/mobile-os-alarm-a.service" ] && echo there || echo gone)" >>"$t/sctl"
F
def a once "$(date '+%F %T')"; "$here/bin/mobile-os" sync >/dev/null; : >"$t/sctl"
fire a snooze; [[ -e $t/mo/alarms/a-snz.alarm && ! -e $t/mo/alarms/a.alarm && ! -e $units/mobile-os-alarm-a.service ]] || no snooze
[[ $(grep -c "^enable --now mobile-os-alarm-a-snz.timer there" "$t/sctl") == 1 && $(grep -c "gone$" "$t/sctl") == 0 ]] ||
  { cat "$t/sctl" >&2; no "the snooze's timer starts before the alarm's own files go, and nothing reloads after that"; }
grep -c "^TimeoutStartSec=infinity" "$units/mobile-os-alarm-a-snz.service" >/dev/null || no "no time limit for a ringing alarm"
ok "a snooze is set before anything of the old alarm is removed"
sed -i "s/^calendar=.*/calendar=$(date '+%F %T')/" "$t/mo/alarms/a-snz.alarm"; fire a-snz snooze
[[ -e $t/mo/alarms/a-snz.alarm ]] || no "snoozed a second time, it is lost"
def d daily "*-*-* 07:00:00"; fire d snooze
[[ -e $t/mo/alarms/d.alarm && -e $t/home/.config/systemd/user/mobile-os-alarm-d-snz.timer ]] || no "a daily alarm's snooze gets its timer"
grep -q "^WakeSystem=true" "$t/home/.config/systemd/user/mobile-os-alarm-d-snz.timer" || no "it wakes the phone"
ok "Snooze works again and again, and for a daily alarm"
rm "$t/mo/alarms/"*
for bad in "" 'id=a\nlabel=Up\ncalendar=*-*-* 0' '\xff\xfe\x00'; do
  printf "$bad" >"$t/mo/alarms/a.alarm"; fire a dismiss 2>/dev/null
  [[ $(paste -sd' ' "$t/log") == "start stop" && -e $t/mo/alarms/a.alarm ]] || no "a file of '$bad': it rings, and stays"
  printf "$bad" >"$t/mo/alarms/a-snz.alarm"; fire a-snz dismiss 2>/dev/null
  [[ $(paste -sd' ' "$t/log") == "start stop" && ! -e $t/mo/alarms/a-snz.alarm ]] || no "a snooze of '$bad': it rings once"
done
ok "a damaged alarm still rings"
echo "1..$n"
