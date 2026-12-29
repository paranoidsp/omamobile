#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-saver against stand-in commands and made-up /sys and /proc: every part on and back exactly, also after a crash halfway;
# by itself at a level; which apps are frozen, when none is, and that all run again however the service ends. Run by test/all.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd); S=$here/bin/omamobile-saver
t=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "${t:?}"' EXIT
export HOME=$t/home XDG_RUNTIME_DIR=$t/run XDG_STATE_HOME=$t/state XDG_CONFIG_HOME=$t/config F=$t/fake OMAMOBILE_SAVER_ROOT=$t/root OMAMOBILE_SAVER_BACKENDS=$t/backends
export OMAMOBILE_SAVER_DARK=0.4 OMAMOBILE_SAVER_POLL=0.1
r=$t/root; mkdir -p "$HOME/.local/state/omarchy/current" "$XDG_STATE_HOME/omamobile" "$XDG_CONFIG_HOME/omamobile" "$F" "$t/bin" "$t/backends" \
  "$r"/sys/class/{power_supply/{bat,chg},backlight/p} "$r/proc/net" "$t/run"
fail() { echo "not ok - saver: $1" >&2; exit 1; }
cmd() { cat >"$t/bin/$1"; chmod +x "$t/bin/$1"; }
cmd powerprofilesctl <<'X'
#!/bin/sh
echo "$1" >>"$F/slowprofile"
[ ! -e "$F/silent" ] || exit 1
[ "$1" = get ] && cat "$F/profile"; [ "$1" = set ] && echo "$2" >"$F/profile"; exit 0
X
cmd gsettings <<'X'
#!/bin/sh
if [ "$1" = set ]; then echo "$4" >"$F/blink"; else cat "$F/blink"; fi
X
cmd brightnessctl <<'X'
#!/bin/sh
for a; do case $a in *%) echo "${a%\%}" >"$F/bright" ;; -m) echo "p,backlight,1,$(cat "$F/bright")%,9" ;; esac; done
X
cmd omarchy-hyprland-toggle-enabled <<'X'
#!/bin/sh
[ "$1" = no-animations ] && [ -e "$F/noanim" ]
X
# newer than the phones' Omarchy: there it is missing, and the saver must not need it
cmd omarchy-hyprland-animations-off <<'X'
#!/bin/sh
exit 127
X
cmd omarchy-hyprland-toggle <<'X'
#!/bin/sh
[ -n "$OMARCHY_PATH" ] || exit 1        # as Omarchy's: it copies a file from there
if [ "$2" = on ]; then : >"$F/noanim"; else rm -f "${F:?}/noanim"; fi
X
cmd omarchy-theme-color <<'X'
#!/bin/sh
case $(cat "$HOME/.local/state/omarchy/current/theme.name") in *latte*|*white*) echo light ;; *) echo dark ;; esac
X
cmd omarchy-theme-set <<'X'
#!/bin/sh
[ ! -e "$F/die" ] || kill -9 "$PPID"
echo "$1" >"$HOME/.local/state/omarchy/current/theme.name"
X
cmd hyprctl <<'X'
#!/bin/sh
case "$*" in *getoption*) echo "{\"bool\": $(cat "$F/anr")}" ;; eval*true*) echo true >"$F/anr"; echo ok ;; eval*false*) echo false >"$F/anr"; echo ok ;; esac
X
echo true >"$F/anr"
cmd notify-send <<'X'
#!/bin/sh
echo "$*" >>"$F/notes"
if [ -e "$F/wait" ]; then echo $$ >>"$F/waiting"; while [ -e "$F/wait" ]; do sleep .05; done; fi
cat "$F/answer" 2>/dev/null
X
cmd omarchy-notification-dismiss <<'X'
#!/bin/sh
echo "$1" >>"$F/dismissed"
X
cmd omarchy-shell <<'X'
#!/bin/sh
cat "$F/locked"
X
cmd pactl <<'X'
#!/bin/sh
cat "$F/$3"
X
cmd busctl <<'X'
#!/bin/sh
case "$*" in
  *ActiveProfile*) [ ! -e "$F/silent" ] || exit 1
    if [ "$2" = set-property ]; then for p; do :; done; echo "$p" >"$F/profile"; else printf 's "%s"\n' "$(cat "$F/profile")"; fi ;;
esac
case "$*" in *ListInhibitors*) cat "$F/inhibitors" ;; *InUse*) cat "$F/inuse" ;; esac
X
cmd systemd-inhibit <<'X'
#!/bin/sh
[ ! -e "$F/deaf" ] || exit 1
echo "Monitoring signals"; exec timeout 90 tail -n 0 -f "$F/logind"
X
: >"$F/logind"
# units: one folder each under $F/units with slice, group, state
cmd systemctl <<'X'
#!/bin/bash
[[ $1 != --user ]] || shift; [[ $1 != --no-ask-password ]] || shift
case $1 in
  show) [[ ! -e $F/noshow ]] || exit 1; for u in "$F"/units/*; do [[ -d $u ]] || continue; printf 'Id=%s\nSlice=%s\nControlGroup=/%s\nFreezerState=%s\nActiveState=active\n\n' "${u##*/}" "$(cat "$u/slice")" "${u##*/}" "$(cat "$u/state")"; done ;;
  freeze) echo frozen >"$F/units/$2/state" ;;
  thaw) echo running >"$F/units/$2/state" ;;
  is-active) [[ -e $F/geoclue ]] ;;
  start | stop) echo "$1 $2" >>"$F/service" ;;
esac
X
printf '#!/bin/sh\ncat "$F/auto"\n' >"$t/backends/autobrightness.sh"; chmod +x "$t/backends/autobrightness.sh"
export PATH=$t/bin:$PATH; unset OMARCHY_PATH

theme() { cat "$HOME/.local/state/omarchy/current/theme.name"; }
settheme() { echo "$1" >"$HOME/.local/state/omarchy/current/theme.name"; }
fresh() {
  echo balanced >"$F/profile"; echo 72 >"$F/bright"; echo off >"$F/auto"; settheme catppuccin-latte
  printf 'on=0\nbias=3\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
  echo true >"$F/blink"
  rm -f "${F:?}/noanim" "${F:?}/die" "${F:?}/notes" "${F:?}/service" "${F:?}/answer"
  rm -f "${XDG_STATE_HOME:?}/omamobile/saver.json" "${XDG_CONFIG_HOME:?}/omamobile/saver.json"
}
now() { echo "$(cat "$F/profile") $(cat "$F/bright") $([[ -e $F/noanim ]] && echo still || echo moving) $(theme) $(xargs <"$XDG_CONFIG_HOME/omamobile/autobrightness.conf")"; }
is() { [[ $("$S" status | jq -r .on) == "$1" ]]; }

fresh; before=$(now); "$S" on; is true || fail "on"
[[ $(now) == "power-saver 40 still tokyo-night on=0 bias=3 max=40" ]] || fail "every part: $(now)"
[[ $("$S" setting get apps) == off ]] && ! grep -q "^start" "$F/service" || fail "no app waits unless that is switched on"
"$S" setting set apps on; grep -qx "start omamobile-saver.service" "$F/service" || fail "switched on, the service that freezes apps starts"
"$S" off; "$S" on; tail -1 "$F/service" | grep "^start" >/dev/null || fail "and with the saver from then on"
"$S" on; "$S" off; [[ $(now) == "$before" ]] || fail "off puts everything back: $(now)"; is false || fail "off"
[[ ! -e $F/slowprofile ]] || fail "the profile goes over D-Bus, not through a Python program each time"
# without busctl's answer the slow way still works
cp "$t/bin/busctl" "$t/busctl"; printf '#!/bin/sh\nexit 1\n' >"$t/bin/busctl"; "$S" on; [[ $(cat "$F/profile") == power-saver ]] || fail "powerprofilesctl as the second way"
"$S" off; [[ $(now) == "$before" ]] || fail "and back: $(now)"; cp "$t/busctl" "$t/bin/busctl"
# each part waits 0.3 s here: one after the other, on would take over 2 s (it took 1.5 s on the OnePlus 7)
mkdir "$t/slow"; for c in busctl gsettings brightnessctl omarchy-hyprland-toggle omarchy-hyprland-toggle-enabled omarchy-theme-color; do
  printf '#!/bin/sh\nsleep .3; exec %s "$@"\n' "$t/bin/$c" >"$t/slow/$c"; chmod +x "$t/slow/$c"; done
a=$(date +%s%3N); PATH=$t/slow:$PATH "$S" on; b=$(date +%s%3N); "$S" off; [[ $(now) == "$before" ]] || fail "off after the slow on: $(now)"
((b - a < 1500)) || fail "the parts go on at once ($((b - a)) ms)"
# what the user changed meanwhile stays
"$S" on; echo 25 >"$F/bright"; echo performance >"$F/profile"; settheme nord; "$S" off
[[ $(now) == "performance 25 moving nord on=0 bias=3" ]] || fail "the user's own changes stay: $(now)"
# the cursor stops blinking with the animations and blinks again after; one the user had solid stays so
fresh; "$S" on; [[ $(cat "$F/blink") == false ]] || fail "solid cursor while saving"; "$S" off; [[ $(cat "$F/blink") == true ]] || fail "it blinks again"
fresh; echo false >"$F/blink"; "$S" on; "$S" off; [[ $(cat "$F/blink") == false ]] || fail "a solid cursor of the user's stays solid"
fresh; "$S" setting set animations off; "$S" on; [[ $(cat "$F/blink") == true ]] || fail "animations kept: the cursor too"; "$S" off
# the update comes while shell 1.64's saver is on: its note says animations were on, so the end brings them back
old='{"on": true, "by": "level", "since": 1766602140, "before": {"profile": "balanced", "cap": true, "animations": true}, "seen": [true, "x"]}'
fresh; settheme nord; before=$(now); mkdir -p "$XDG_STATE_HOME/omamobile"; echo "$old" >"$XDG_STATE_HOME/omamobile/saver.json"
echo power-saver >"$F/profile"; : >"$F/noanim"; echo "max=40" >>"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
"$S" off; [[ $(now) == "$before" ]] || fail "1.64's animations come back: $(now)"
# without that note nobody knows who switched them off: they stay as they are
fresh; : >"$F/noanim"; mkdir -p "$XDG_STATE_HOME/omamobile"; echo '{"on": false, "before": {}}' >"$XDG_STATE_HOME/omamobile/saver.json"
"$S" level 90 off; "$S" off; [[ -e $F/noanim ]] || fail "animations the saver has no note of stay off"
# already dark, already still, already dim: nothing of the user's is touched when it ends
fresh; settheme nord; : >"$F/noanim"; echo 20 >"$F/bright"; before=$(now); "$S" on; "$S" off
[[ $(now) == "$before" ]] || fail "what was already so stays so: $(now)"
# killed in the middle of the theme change
fresh; before=$(now); : >"$F/die"; "$S" on 2>/dev/null || true; rm -f "${F:?}/die"; is true || fail "a crash leaves the note that it is on"
"$S" off; [[ $(now) == "$before" ]] || fail "after a crash off still puts everything back: $(now)"
echo "ok - the battery saver sets each part and puts it back, also after a crash"

fresh; "$S" level 21 off; is false || fail "21 %: not yet"
"$S" level 20 on; is false || fail "20 % on the cable: no"
"$S" level 20 off; is true || fail "20 %: on by itself"
for _ in {1..50}; do [[ -s $F/notes ]] && break; sleep .1; done; grep -q "Turn off" "$F/notes" || fail "it says so, with a way out"
! grep -qi "chat" "$F/notes" || fail "no word of waiting apps when none waits"; ! grep -q "^start" "$F/service" || fail "by itself: no app waits"
"$S" level 19 off; echo performance >"$F/profile"; "$S" level 18 off; [[ $(cat "$F/profile") == power-saver ]] && fail "a profile picked meanwhile stays"
"$S" level 18 on; [[ $(cat "$F/profile") == power-saver ]] || fail "the cable came, Omarchy set its own: taken back"
"$S" level 19 off
echo balanced >"$F/profile"; "$S" level 19 off; [[ $(cat "$F/profile") == balanced ]] || fail "a profile picked meanwhile stays, the cable didn't move"
"$S" level 19 off moved; [[ $(cat "$F/profile") == power-saver ]] || fail "the cable was in for a moment, Omarchy set its own: taken back"
"$S" level 79 on; is true || fail "79 % on the cable: still on"; "$S" level 80 on; is false || fail "80 % on the cable: off"
[[ $(now) == "balanced 72 moving catppuccin-latte on=0 bias=3" ]] || fail "charged: everything back: $(now)"
"$S" on; "$S" level 85 on; "$S" level 95 on; is true || fail "switched on by hand it stays on"; "$S" off; "$S" level 95 on
"$S" on; : >"$F/silent"; "$S" off 2>/dev/null; rm -f "${F:?}/silent"; is false && [[ $(cat "$F/profile") == power-saver ]] || fail "the profile service was silent"
"$S" level 94 on; [[ $(now) == "balanced 72 moving catppuccin-latte on=0 bias=3" ]] || fail "what failed is put back later: $(now)"
"$S" level 20 off; "$S" off; "$S" level 19 off; is false || fail "switched off by hand it stays off"
"$S" level 60 on; "$S" level 20 off; is true || fail "and comes again after charging"; "$S" off; "$S" level 60 on
echo off >"$F/answer"; "$S" level 15 off; for _ in {1..50}; do is true || break; sleep .1; done; is false || fail "Turn off in the notification"
"$S" level 14 off; is false || fail "and it stays off"
"$S" level 60 on; "$S" setting set auto off; "$S" level 10 off; is false || fail "auto off"
rm -f "${F:?}/answer"; "$S" setting set auto on; "$S" level 60 on
# a battery that gives out before its level does, also on a cable that gives too little
note() { for _ in {1..50}; do grep -q "$1" "$F/notes" 2>/dev/null && return; sleep .1; done; return 1; }
: >"$F/notes"; "$S" level 29 on; "$S" weak 29; is true || fail "weak at 29 %: on"; note "weaker than shown, charge soon.*29 %.*saver is on" || fail "and it says why"; grep -q -- "^-u critical" "$F/notes" || fail "a name of its own would hide it under Do not disturb"
"$S" level 28 off; "$S" level 27 on; is true || fail "it stays on above the level"; : >"$F/notes"; "$S" weak 27; note "weaker than shown" && ! grep -q "Turn" "$F/notes" || fail "already on: only the warning"
"$S" off; "$S" level 26 off; : >"$F/notes"; "$S" weak 26; note "weaker than shown" && is false || fail "after a no only the warning, also above the level"
"$S" level 40 on; "$S" level 39 off; "$S" weak 39; is true || fail "and after charging it goes on again"; "$S" off; "$S" level 60 on
"$S" setting set auto off; : >"$F/notes"; "$S" weak 25; note "weaker than shown" && is false || fail "auto off: only the warning"
echo off >"$F/answer"; "$S" setting set auto on; "$S" weak 25; for _ in {1..50}; do is true || break; sleep .1; done; is false || fail "off from the warning"
# its button works as long as the notice is there, also after a passing notice's limit; a new one ends the wait of the last
# still running (a zombie answers kill -0 too, where nothing reaps it, as in the build container)
waiters() { local p n=0; for p in $(cat "$F/waiting"); do [[ ! -e /proc/$p/stat || $(cut -d" " -f3 "/proc/$p/stat" 2>/dev/null) == [ZX]* ]] || n=$((n + 1)); done; echo $n; }
"$S" level 60 on; rm -f "${F:?}/waiting"; : >"$F/wait"; : >"$F/dismissed"; OMAMOBILE_SAVER_ANSWER=.2 "$S" weak 25
for _ in {1..50}; do [[ -s $F/waiting ]] && break; sleep .1; done; sleep .6; is true && [[ $(waiters) == 1 ]] || fail "the warning's button after the limit"
"$S" off; "$S" level 60 on; "$S" weak 24; for _ in {1..50}; do [[ $(wc -l <"$F/waiting") == 2 && $(waiters) == 1 ]] && break; sleep .1; done
[[ $(wc -l <"$F/waiting") == 2 && $(waiters) == 1 ]] && grep -q "weaker than shown" "$F/dismissed" || fail "one warning at a time"; is true || fail "on by the second warning"
rm "$F/wait"; for _ in {1..50}; do is true || break; sleep .1; done; is false && [[ $(waiters) == 0 ]] || fail "a late tap on the warning's button"
"$S" level 60 on; rm -f "${F:?}/answer"; "$S" setting set level 30; "$S" setting set auto on; [[ $("$S" setting get level) == 30 ]] || fail "the level"
"$S" level 30 off; is true || fail "at the chosen level"
"$S" setting set apps off; tail -1 "$F/service" | grep -c "^stop" >/dev/null || fail "without freezing the service stops"
"$S" off; ! "$S" setting set level 90 2>/dev/null && ! "$S" setting set nothing on 2>/dev/null || fail "nonsense is refused"
echo "ok - on by itself at a level, off when charged, and a no is a no"

# what the timers' services ask first; the state file, not the profile
for f in systemd/not-in-saver.conf systemd/user/omamobile-weather.service; do
  ask=$(sed -nE "s/^ExecCondition=\+?\/bin\/sh -c '(.*)'$/\1/p" "$here/$f"); [[ -n $ask ]] || fail "the condition in $f"
  ask=${ask//"/home/*/.local/state"/$XDG_STATE_HOME}; ask=${ask//%S/$XDG_STATE_HOME}
  "$S" on; ! sh -c "$ask" || fail "$f waits with the saver on"
  "$S" off; echo power-saver >"$F/profile"; sh -c "$ask" || fail "$f runs without the saver, whatever the profile"
done
echo "ok - indexing, updates and the weather wait while the saver is on"

pid=100
unit() { # NAME SLICE COMM...
  local u=$1 c; mkdir -p "$F/units/$u" "$r/sys/fs/cgroup/$u"; echo "$2" >"$F/units/$u/slice"; echo running >"$F/units/$u/state"; : >"$r/sys/fs/cgroup/$u/cgroup.procs"
  shift 2; for c; do pid=$((pid + 1)); mkdir -p "$r/proc/$pid"; echo "$c" >"$r/proc/$pid/comm"; : >"$r/proc/$pid/environ"; echo $pid >>"$r/sys/fs/cgroup/$u/cgroup.procs"; done
}
unit app-Hyprland-chromium-1.scope app-graphical.slice chromium chromium
unit app-Hyprland-books-2.scope app.slice books
unit app-Hyprland-omaphone-3.scope app.slice omaphone
unit app-Hyprland-foot-4.scope app.slice foot bash claude
unit app-Hyprland-editor-5.scope app.slice editor claude
unit app-org.gnome.clocks-6.scope app.slice gnome-clocks
unit app-nm@autostart.service app.slice nm-applet
unit app-shell-7.scope session.slice hyprland
unit app-Hyprland-launch-8.scope app.slice java; printf 'A=1\0GIO_LAUNCHED_DESKTOP_FILE=/usr/share/applications/org.app.Maps.desktop\0' >"$r/proc/$pid/environ"
unit app-Hyprland-ghost-9.scope app.slice
unit app-Hyprland-gone-10.scope app.slice gone; echo 99999 >"$r/sys/fs/cgroup/app-Hyprland-gone-10.scope/cgroup.procs"
frozen() { grep -lx frozen "$F"/units/*/state 2>/dev/null | sed 's,.*units/,,; s,/state,,' | xargs; }
echo Battery >"$r/sys/class/power_supply/bat/type"; echo USB >"$r/sys/class/power_supply/chg/type"
cable=$r/sys/class/power_supply/chg/online; echo 0 >"$cable"; awake=$HOME/.local/state/omarchy/indicators; mkdir -p "$awake"
bl=$r/sys/class/backlight/p/bl_power; echo 0 >"$bl"; echo true >"$F/locked"
echo '{"data":[[["handle-power-key","keys","x","block",1,2],["sleep","nm","x","delay",1,2]]]}' >"$F/free"; cp "$F/free" "$F/inhibitors"
echo '{"data":[[["sleep:idle","Omamobile calls","x","block",1,2]]]}' >"$F/call"
printf '1\tspeaker\tx\ts16\tSUSPENDED\n' | tee "$F/sinks" >"$F/sources"; printf 'a\nb\n wlan0: 5 0 0 0 0 0 0 0 5 0\n' >"$r/proc/net/dev"
want="app-Hyprland-books-2.scope app-Hyprland-chromium-1.scope"
"$S" watch >"$t/log" 2>&1 & W=$!
all() { for _ in {1..150}; do [[ $(frozen) != "$1" ]] || return 0; sleep .1; done; fail "$2: frozen are: $(frozen) $(tail -3 "$t/log")"; }
never() { for _ in {1..25}; do [[ -z $(frozen) ]] || fail "$1: $(frozen)"; sleep .1; done; }
never "the screen is on"
echo 4 >"$bl"; all "$want" "dark and locked: these two and no others"
[[ $(cat "$F/anr") == false ]] || fail "Hyprland doesn't ask about a frozen app"
# systemd doesn't answer just when the screen lights
: >"$F/noshow"; echo 0 >"$bl"; sleep 1; [[ $(frozen) == "$want" ]] || fail "the case itself"; rm -f "${F:?}/noshow"; all "" "lit, one failed answer: they run"
for _ in {1..30}; do [[ $(cat "$F/anr") != true ]] || break; sleep .1; done; [[ $(cat "$F/anr") == true ]] || fail "Hyprland asks again"
hold() { echo 0 >"$bl"; all "" "lit"; eval "$2"; echo 4 >"$bl"; never "$1"; eval "$3"; all "$want" "after: $1"; }
hold "not locked" 'echo false >"$F/locked"' 'echo true >"$F/locked"'
hold "a call" 'cp "$F/call" "$F/inhibitors"' 'cp "$F/free" "$F/inhibitors"'
hold "no answer about inhibitors" 'echo >"$F/inhibitors"' 'cp "$F/free" "$F/inhibitors"'
hold "music" 'sed -i s/SUSPENDED/RUNNING/ "$F/sinks"' 'sed -i s/RUNNING/SUSPENDED/ "$F/sinks"'
hold "the microphone" 'sed -i s/SUSPENDED/RUNNING/ "$F/sources"' 'sed -i s/RUNNING/SUSPENDED/ "$F/sources"'
hold "navigation" ': >"$F/geoclue"; echo "b true" >"$F/inuse"' 'echo "b false" >"$F/inuse"'
hold "the cable" 'echo 1 >"$cable"' 'echo 0 >"$cable"'
hold "Stay awake" ': >"$awake/stay-awake"' 'mv "$awake/stay-awake" "$awake/was"'
# without the warning nothing is frozen; with it apps run before the phone ends
hold "nothing would warn of the end" ': >"$F/deaf"' 'rm -f "${F:?}/deaf"'
echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)" >>"$F/logind"; sleep .5; [[ $(frozen) == "$want" ]] || fail "sleep is not the end"
echo "/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForShutdown (true,)" >>"$F/logind"
for _ in {1..10}; do [[ -n $(frozen) ]] || break; sleep .1; done; [[ -z $(frozen) ]] || fail "the phone ends: apps run first"; all "$want" "a restart that was called off"
# sound that starts while apps are frozen lets them go
sed -i s/SUSPENDED/RUNNING/ "$F/sinks"; all "" "sound while frozen"; sed -i s/RUNNING/SUSPENDED/ "$F/sinks"; all "$want" "and again"
kill $W; wait $W 2>/dev/null || true; all "" "the service is stopped"
"$S" watch >>"$t/log" 2>&1 & W=$!; all "$want" "a new start"; kill -9 $W; wait $W 2>/dev/null || true; [[ $(frozen) == "$want" ]] || fail "killed hard"
[[ $(cat "$F/anr") == false ]] || fail "still off after a kill"; : >"$F/noshow"; ! "$S" thaw || fail "thaw without an answer is a failure"
(sleep .2; rm -f "${F:?}/noshow") & "$S" thaw || fail "thaw tries again"; [[ $(cat "$F/anr") == true ]] || fail "thaw brings Hyprland's question back"
[[ -z $(frozen) ]] || fail "systemd's ExecStopPost lets them go"
grep -qx 'ExecStopPost=/usr/bin/omamobile-saver thaw' "$here/systemd/user/omamobile-saver.service" || fail "the unit thaws however it ends"
"$S" watch >>"$t/log" 2>&1 & W=$!; all "$want" "again"; kill -9 $W; wait $W 2>/dev/null || true
echo '{"on": true, "before": {}}' >"$XDG_STATE_HOME/omamobile/saver.json"
"$S" off; [[ -z $(frozen) ]] || fail "off lets them go even without the service"
echo "ok - only apps that can wait are frozen, only dark, locked and idle, and all run again however it ends"
