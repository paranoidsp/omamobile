#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-saver against stand-in commands and made-up /sys and /proc: every part on and back exactly, also after a crash halfway;
# by itself at a level; which apps are frozen, when none is, and that all run again however the service ends. Run by test/all.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd); S=$here/bin/omamobile-saver
t=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "${t:?}"' EXIT
export HOME=$t/home XDG_STATE_HOME=$t/state XDG_CONFIG_HOME=$t/config F=$t/fake OMAMOBILE_SAVER_ROOT=$t/root OMAMOBILE_SAVER_BACKENDS=$t/backends
export OMAMOBILE_SAVER_DARK=0.4 OMAMOBILE_SAVER_POLL=0.1
r=$t/root; mkdir -p "$HOME/.local/state/omarchy/current" "$XDG_STATE_HOME/omamobile" "$XDG_CONFIG_HOME/omamobile" "$F" "$t/bin" "$t/backends" \
  "$r"/sys/class/{power_supply/{bat,chg},backlight/p} "$r/proc/net"
fail() { echo "not ok - saver: $1" >&2; exit 1; }
cmd() { cat >"$t/bin/$1"; chmod +x "$t/bin/$1"; }
cmd powerprofilesctl <<'X'
#!/bin/sh
[ "$1" = get ] && cat "$F/profile"; [ "$1" = set ] && echo "$2" >"$F/profile"; exit 0
X
cmd brightnessctl <<'X'
#!/bin/sh
for a; do case $a in *%) echo "${a%\%}" >"$F/bright" ;; -m) echo "p,backlight,1,$(cat "$F/bright")%,9" ;; esac; done
X
cmd omarchy-hyprland-animations-off <<'X'
#!/bin/sh
[ -e "$F/noanim" ]
X
cmd omarchy-hyprland-toggle <<'X'
#!/bin/sh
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
cmd hyprctl <<<'#!/bin/sh'
cmd notify-send <<'X'
#!/bin/sh
echo "$*" >>"$F/notes"; cat "$F/answer" 2>/dev/null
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
case "$*" in *ListInhibitors*) cat "$F/inhibitors" ;; *InUse*) cat "$F/inuse" ;; esac
X
# units: one folder each under $F/units with slice, group, state
cmd systemctl <<'X'
#!/bin/bash
[[ $1 != --user ]] || shift; [[ $1 != --no-ask-password ]] || shift
case $1 in
  show) for u in "$F"/units/*; do [[ -d $u ]] || continue; printf 'Id=%s\nSlice=%s\nControlGroup=/%s\nFreezerState=%s\nActiveState=active\n\n' "${u##*/}" "$(cat "$u/slice")" "${u##*/}" "$(cat "$u/state")"; done ;;
  freeze) echo frozen >"$F/units/$2/state" ;;
  thaw) echo running >"$F/units/$2/state" ;;
  is-active) [[ -e $F/geoclue ]] ;;
  start | stop) echo "$1 $2" >>"$F/service" ;;
esac
X
printf '#!/bin/sh\ncat "$F/auto"\n' >"$t/backends/autobrightness.sh"; chmod +x "$t/backends/autobrightness.sh"
export PATH=$t/bin:$PATH

theme() { cat "$HOME/.local/state/omarchy/current/theme.name"; }
settheme() { echo "$1" >"$HOME/.local/state/omarchy/current/theme.name"; }
fresh() {
  echo balanced >"$F/profile"; echo 72 >"$F/bright"; echo off >"$F/auto"; settheme catppuccin-latte
  printf 'on=0\nbias=3\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
  rm -f "${F:?}/noanim" "${F:?}/die" "${F:?}/notes" "${F:?}/service" "${F:?}/answer"
  rm -f "${XDG_STATE_HOME:?}/omamobile/saver.json" "${XDG_CONFIG_HOME:?}/omamobile/saver.json"
}
now() { echo "$(cat "$F/profile") $(cat "$F/bright") $([[ -e $F/noanim ]] && echo still || echo moving) $(theme) $(xargs <"$XDG_CONFIG_HOME/omamobile/autobrightness.conf")"; }
is() { [[ $("$S" status | jq -r .on) == "$1" ]]; }

fresh; before=$(now); "$S" on; is true || fail "on"
[[ $(now) == "power-saver 40 still tokyo-night on=0 bias=3 max=40" ]] || fail "every part: $(now)"
grep -qx "start omamobile-saver.service" "$F/service" || fail "the service that freezes apps starts"
"$S" on; "$S" off; [[ $(now) == "$before" ]] || fail "off puts everything back: $(now)"; is false || fail "off"
# what the user changed meanwhile stays
"$S" on; echo 25 >"$F/bright"; echo performance >"$F/profile"; settheme nord; "$S" off
[[ $(now) == "performance 25 moving nord on=0 bias=3" ]] || fail "the user's own changes stay: $(now)"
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
echo balanced >"$F/profile"; "$S" level 19 off; [[ $(cat "$F/profile") == power-saver ]] || fail "it holds its profile"
"$S" level 79 on; is true || fail "79 % on the cable: still on"; "$S" level 80 on; is false || fail "80 % on the cable: off"
[[ $(now) == "balanced 72 moving catppuccin-latte on=0 bias=3" ]] || fail "charged: everything back: $(now)"
"$S" level 20 off; "$S" off; "$S" level 19 off; is false || fail "switched off by hand it stays off"
"$S" level 60 on; "$S" level 20 off; is true || fail "and comes again after charging"; "$S" off; "$S" level 60 on
echo off >"$F/answer"; "$S" level 15 off; for _ in {1..50}; do is true || break; sleep .1; done; is false || fail "Turn off in the notification"
"$S" level 14 off; is false || fail "and it stays off"
"$S" level 60 on; "$S" setting set auto off; "$S" level 10 off; is false || fail "auto off"
rm -f "${F:?}/answer"; "$S" setting set level 30; "$S" setting set auto on; [[ $("$S" setting get level) == 30 ]] || fail "the level"
"$S" level 30 off; is true || fail "at the chosen level"
"$S" setting set apps off; tail -1 "$F/service" | grep -c "^stop" >/dev/null || fail "without freezing the service stops"
"$S" off; ! "$S" setting set level 90 2>/dev/null && ! "$S" setting set nothing on 2>/dev/null || fail "nonsense is refused"
echo "ok - on by itself at a level, off when charged, and a no is a no"

# what the timers' services ask first
ask=$(sed -n "s/^ExecCondition=\/bin\/sh -c '\(.*\)'$/\1/p" "$here/systemd/not-in-saver.conf"); [[ -n $ask ]] || fail "the condition"
grep -qxF "ExecCondition=/bin/sh -c '$ask'" "$here/systemd/user/omamobile-weather.service" || fail "the weather asks the same"
echo balanced >"$F/profile"; sh -c "$ask" || fail "updates run without the saver"
echo power-saver >"$F/profile"; ! sh -c "$ask" || fail "updates and indexing wait with it"
mv "$t/bin/powerprofilesctl" "$t/bin/away"; PATH=$t/bin sh=1 /bin/sh -c "$ask" || fail "no answer: they run"; mv "$t/bin/away" "$t/bin/powerprofilesctl"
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
echo 0 >"$bl"; all "" "lit: they run"
hold() { echo 0 >"$bl"; all "" "lit"; eval "$2"; echo 4 >"$bl"; never "$1"; eval "$3"; all "$want" "after: $1"; }
hold "not locked" 'echo false >"$F/locked"' 'echo true >"$F/locked"'
hold "a call" 'cp "$F/call" "$F/inhibitors"' 'cp "$F/free" "$F/inhibitors"'
hold "no answer about inhibitors" 'echo >"$F/inhibitors"' 'cp "$F/free" "$F/inhibitors"'
hold "music" 'sed -i s/SUSPENDED/RUNNING/ "$F/sinks"' 'sed -i s/RUNNING/SUSPENDED/ "$F/sinks"'
hold "the microphone" 'sed -i s/SUSPENDED/RUNNING/ "$F/sources"' 'sed -i s/RUNNING/SUSPENDED/ "$F/sources"'
hold "navigation" ': >"$F/geoclue"; echo "b true" >"$F/inuse"' 'echo "b false" >"$F/inuse"'
hold "the cable" 'echo 1 >"$cable"' 'echo 0 >"$cable"'
hold "Stay awake" ': >"$awake/stay-awake"' 'mv "$awake/stay-awake" "$awake/was"'
# sound that starts while apps are frozen lets them go
sed -i s/SUSPENDED/RUNNING/ "$F/sinks"; all "" "sound while frozen"; sed -i s/RUNNING/SUSPENDED/ "$F/sinks"; all "$want" "and again"
kill $W; wait $W 2>/dev/null || true; all "" "the service is stopped"
"$S" watch >>"$t/log" 2>&1 & W=$!; all "$want" "a new start"; kill -9 $W; wait $W 2>/dev/null || true; [[ $(frozen) == "$want" ]] || fail "killed hard"
"$S" thaw; [[ -z $(frozen) ]] || fail "systemd's ExecStopPost lets them go"
grep -qx 'ExecStopPost=/usr/bin/omamobile-saver thaw' "$here/systemd/user/omamobile-saver.service" || fail "the unit thaws however it ends"
"$S" watch >>"$t/log" 2>&1 & W=$!; all "$want" "again"; kill -9 $W; wait $W 2>/dev/null || true
echo '{"on": true, "before": {}}' >"$XDG_STATE_HOME/omamobile/saver.json"
"$S" off; [[ -z $(frozen) ]] || fail "off lets them go even without the service"
echo "ok - only apps that can wait are frozen, only dark, locked and idle, and all run again however it ends"
