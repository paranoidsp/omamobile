#!/bin/bash
# SPDX-License-Identifier: MIT
# Tests for the quick-settings tile scripts (tile-state.sh, tile-action.sh)
# against fake commands. PATH holds only the fakes and a few basic tools, so
# no real rfkill, nmcli or theme switch can run on the build machine.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
dir=plugins/omamobile.quicksettings
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
fake=$tmp/bin; basic=$tmp/basic; log=$tmp/log
mkdir -p "$fake" "$basic" "$tmp/home/.local/state/omarchy/current" "$tmp/state"
for tool in sh awk sort cat head grep mkdir mv rm stat touch date timeout printf tr cut sed sleep; do
  ln -s "$(command -v "$tool")" "$basic/$tool"
done
: >"$log"

stub() { # name body
  printf '#!/bin/sh\n%s\n' "$2" >"$fake/$1"; chmod +x "$fake/$1"
}
# rfkill: TYPE SOFT lines from a file; block/unblock rewrite it.
stub rfkill '
f='"$tmp"'/state/rfkill
case $1 in
  -rn) cat "$f" ;;
  block|unblock) echo "rfkill $*" >>'"$log"'
    new=$([ "$1" = block ] && echo blocked || echo unblocked)
    awk -v t="$2" -v s="$new" '"'"'$1 == t { $2 = s } { print }'"'"' "$f" >"$f.new" && cat "$f.new" >"$f" ;;
esac'
stub nmcli 'echo "nmcli $*" >>'"$log"'; case "$*" in "-t -f UUID connection show --active") cut -d: -f1 '"$tmp"'/state/active 2>/dev/null ;; -t*) cat '"$tmp"'/state/active 2>/dev/null ;; esac; exit 0'
stub powerprofilesctl 'echo balanced'
stub omarchy-theme-color 'cat '"$tmp"'/state/mode'
stub omarchy-theme-set 'echo "theme-set $*" >>'"$log"
stub omarchy-toggle-nightlight '[ "$1" = --status ] && { cat '"$tmp"'/state/night; exit 0; }; echo nightlight-toggle >>'"$log"
stub hyprsunset 'exit 0'
stub omarchy-toggle-idle 'echo "idle $*" >>'"$log"
stub omarchy-powerprofiles-set 'echo "powerprofiles $*" >>'"$log"
stub omamobile-sit 'echo "sit $*" >>'"$log"
stub pgrep 'exit 1'

run() { env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" PATH="$fake:$basic" OMAMOBILE_NIGHTLIGHT="${NL:-/none}" sh "$@"; }

printf 'wlan unblocked\nbluetooth blocked\nnfc unblocked\n' >"$tmp/state/rfkill"
echo dark >"$tmp/state/mode"
echo tokyo-night >"$tmp/home/.local/state/omarchy/current/theme.name"
echo '{"enabled":false,"temperature":6500}' >"$tmp/state/night"

out=$(run "$dir/tile-state.sh")
for line in airplane=off hotspot=off powerprofile=balanced theme_mode=dark theme_name=tokyo-night \
            nightlight=off stayawake=off record=none data=none dictation=none; do
  grep -cx "$line" <<<"$out" >/dev/null || fail "tile-state.sh prints $line (got: $(tr '\n' ' ' <<<"$out"))"
done
pass "tile-state.sh reads every probed tile"

# Airplane on blocks the radios, remembers which were on, leaves NFC alone;
# off unblocks only those.
run "$dir/tile-action.sh" airplane on
grep -cx "wlan blocked" "$tmp/state/rfkill" >/dev/null || fail "airplane on blocks Wi-Fi"
grep -cx "nfc unblocked" "$tmp/state/rfkill" >/dev/null || fail "airplane mode leaves NFC alone"
grep -cx "airplane=on" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "tile-state.sh sees airplane mode on"
run "$dir/tile-action.sh" airplane off
grep -cx "wlan unblocked" "$tmp/state/rfkill" >/dev/null || fail "airplane off unblocks Wi-Fi"
grep -cx "bluetooth blocked" "$tmp/state/rfkill" >/dev/null || fail "airplane off keeps Bluetooth off when it was off before"
printf 'wlan blocked\nbluetooth blocked\n' >"$tmp/state/rfkill.both"; cp "$tmp/state/rfkill" "$tmp/state/rfkill.was"; cp "$tmp/state/rfkill.both" "$tmp/state/rfkill"
run "$dir/tile-action.sh" airplane on; run "$dir/tile-action.sh" airplane on; run "$dir/tile-action.sh" airplane off
grep -q unblocked "$tmp/state/rfkill" && fail "airplane off keeps Wi-Fi and Bluetooth off when both were off before"
cp "$tmp/state/rfkill.was" "$tmp/state/rfkill"; rm "$tmp"/state/rfkill.*
pass "airplane mode restores the radios it found on"

# Tailscale's service waits during airplane mode, only when it ran, and comes back once
(
  a=$tmp/airts; mkdir -p "$a/bin" "$a/home" "$a/root.d"; echo 'tailscale_service (start|stop) x' >"$a/root.d/60.conf"; echo active >"$a/is"
  printf '#!/bin/sh\n[ "$*" = "is-active tailscaled.service" ] && cat "%s/is"\n' "$a" >"$a/bin/systemctl"
  printf '#!/bin/sh\necho "$*" >>"%s/asked"\n' "$a" >"$a/root.sh"
  for c in rfkill nmcli; do printf '#!/bin/sh\nexit 0\n' >"$a/bin/$c"; done
  printf '#!/bin/sh\nexit 0\n' >"$a/bin/omamobile-sit"; chmod +x "$a"/bin/* "$a/root.sh"
  go() { env -i HOME="$a/home" PATH="$a/bin:/usr/bin" OMAMOBILE_ROOT_ACTIONS="$a/root.d" OMAMOBILE_ROOT_SH="$a/root.sh" sh "$dir/tile-action.sh" airplane "$1"; }
  go on; echo inactive >"$a/is"; go on; go off; go off
  [[ $(cat "$a/asked") == $'tailscale_service stop\ntailscale_service start' ]] || exit 1
  : >"$a/asked"; go on; go off; [[ ! -s $a/asked ]]
) || fail "Tailscale waits during airplane mode"
pass "Tailscale waits during airplane mode and comes back, and stays off when it was off"

# reading: the tile's state is reading-mode's own file, and offline only while airplane mode is on
rd() { run "$dir/tile-state.sh" | sed -n 's/^reading=//p'; }
[[ $(rd) == none ]] || fail "reading: no program, no tile"
mkdir -p "$tmp/home/.local/bin" "$tmp/home/.local/state/omamobile"; rs=$tmp/home/.local/state/omamobile
printf '#!/bin/sh\necho "$*" >>"%s/reading-calls"\n' "$tmp" >"$tmp/home/.local/bin/reading-mode"; chmod +x "$tmp/home/.local/bin/reading-mode"
[[ $(rd) == off ]] || fail "reading off"
echo '{"on": true, "offline": false, "before": {}}' >"$rs/reading-mode.json"; [[ $(rd) == on ]] || fail "reading on"
echo '{"on": true, "offline": true, "before": {}}' >"$rs/reading-mode.json"; : >"$rs/airplane-restore"; [[ $(rd) == offline ]] || fail "reading offline"
rm "$rs/airplane-restore"; [[ $(rd) == on ]] || fail "airplane mode ended with its own tile"
echo '{"on": false, "before": {"blur": true}}' >"$rs/reading-mode.json"; [[ $(rd) == unfinished ]] || fail "reading unfinished"
rm "$rs/reading-mode.json"; for w in on offline off; do run "$dir/tile-action.sh" reading $w; done
[[ $(cat "$tmp/reading-calls") == $'on\non --offline\noff' ]] || fail "reading: only offline asks for airplane mode"
if run "$dir/tile-action.sh" airplane offline 2>/dev/null; then fail "offline is reading's only"; fi
rm "$tmp/home/.local/bin/reading-mode"
pass "reading mode: state and switch"

stub omamobile-sleepd 'exit 1'
stub omarchy-toggle 'f=$HOME/.local/state/omarchy/toggles/$1; mkdir -p "${f%/*}"; if [ "$2" = on ]; then : >"$f"; else rm -f "$f"; fi'
sp() { run "$dir/tile-state.sh" | sed -n 's/^sleep_power=//p'; }
[[ $(sp) == off ]] || fail "sleep on power: off"
run "$dir/tile-action.sh" sleep-power on; [[ $(sp) == on && ! -e $rs/sleep-on-power-off ]] || fail "sleep on power: on"
run "$dir/tile-action.sh" sleep-power off; [[ $(sp) == off && -e $rs/sleep-on-power-off ]] || fail "sleep on power: an off is written down"
run "$dir/tile-action.sh" sleep-power on; [[ ! -e $rs/sleep-on-power-off ]] || fail "sleep on power: and forgotten by an on"
rm "$fake/omamobile-sleepd" "$fake/omarchy-toggle"
pass "sleep on power: state, switch, and a remembered off"

# Dark theme: the theme being left is remembered for its mode.
run "$dir/tile-action.sh" dark-theme off
grep -cx "theme-set catppuccin-latte" "$log" >/dev/null || fail "light theme defaults to catppuccin-latte"
[[ $(cat "$tmp/home/.local/state/omamobile/theme-dark") == tokyo-night ]] || fail "the dark theme is remembered"
echo light >"$tmp/state/mode"; echo flexoki-light >"$tmp/home/.local/state/omarchy/current/theme.name"
run "$dir/tile-action.sh" dark-theme on
grep -cx "theme-set tokyo-night" "$log" >/dev/null || fail "dark theme returns to the remembered theme"
[[ $(cat "$tmp/home/.local/state/omamobile/theme-light") == flexoki-light ]] || fail "the light theme is remembered"
pass "dark theme swaps between the remembered themes"

# Night light toggles only when the state differs.
run "$dir/tile-action.sh" night-light off
[[ $(grep -c nightlight-toggle "$log") == 0 ]] || fail "night light off when already off does nothing"
run "$dir/tile-action.sh" night-light on
[[ $(grep -c nightlight-toggle "$log") == 1 ]] || fail "night light on toggles once"
stub nightlight.py 'echo "ours $*" >>'"$log"
NL=$fake/nightlight.py run "$dir/tile-action.sh" night-light on
[[ $(grep -c nightlight-toggle "$log") == 1 ]] && grep -qx "ours switch on" "$log" || fail "with Settings installed, night light goes through its script"
# Omarchy's own switch leaves the darkening: the tile is on as long as that lasts
for g in "70 on" "100 off" "100.000000 off" "Couldn't connect to /run/user/1000/hypr (3) off"; do
  stub hyprctl "[ \"\$*\" = 'hyprsunset gamma' ] && echo \"${g% *}\""
  stub omarchy-toggle-nightlight 'echo "{\"enabled\":false}"'
  grep -cx "nightlight=${g##* }" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "night light at gamma ${g% *} is ${g##* }"
done
pass "night light follows the asked direction"

run "$dir/tile-action.sh" battery-saver on
run "$dir/tile-action.sh" stay-awake off
run "$dir/tile-action.sh" mobile-data on
run "$dir/tile-action.sh" hotspot on
for line in "powerprofiles autodetect power-saver" "idle allow-idle" "sit data on" \
            "nmcli device wifi hotspot con-name Hotspot"; do
  grep -cxF "$line" "$log" >/dev/null || fail "tile-action.sh runs: $line"
done
pass "tile-action.sh drives battery saver, stay awake, mobile data and hotspot"
cp "$fake/nmcli" "$tmp/nmcli.was"; : >"$log"; echo 2 >"$tmp/state/wait"
# u-1 is a network one has joined; the device is not ready the first two times
stub sleep 'echo "sleep $*" >>'"$log"
stub nmcli 'echo "nmcli $*" >>'"$log"'
case "$*" in
  *UUID,NAME*) printf "%s\n" u-1:Hotspot u-2:Hotspot "u-3:My Hotspot" ;;
  *wireless.mode*u-1) echo infrastructure ;;
  *wireless.mode*) echo ap ;;
  *TYPE,STATE*) n=$(cat '"$tmp"'/state/wait); if [ "$n" -gt 0 ]; then echo $((n - 1)) >'"$tmp"'/state/wait; echo wifi:unavailable; else echo wifi:disconnected; fi ;;
esac'
run "$dir/tile-action.sh" hotspot on; run "$dir/tile-action.sh" hotspot off
[[ $(grep -E 'sleep|connection (up|down)|hotspot con-name' "$log" | cut -d' ' -f1-) == "$(printf '%s\n' 'sleep 0.5' 'sleep 0.5' 'nmcli connection up u-2' 'nmcli connection down u-2')" ]] || fail "the saved hotspot goes on and off, once the Wi-Fi is ready"
pass "the hotspot tile takes the saved hotspot, not a network of that name"
rm "$fake/sleep"
mv "$tmp/nmcli.was" "$fake/nmcli"

# Stay awake ends by itself: a tap ("on") after the time Settings has (1 hour),
# "more" 30 minutes on (from the end already set, capped at 4 hours), "always"
# none. A transient user service watches the end; on the cable it moves on.
stub date '[ "$1" = +%s ] && cat '"$tmp"'/state/now'
echo 1000000 >"$tmp/state/now"
stub systemctl 'echo "systemctl $*" >>'"$log"
stub systemd-run 'echo "systemd-run $*" >>'"$log"
# as Omarchy's: "on" when already on only touches the file
stub omarchy-toggle-idle 'echo "idle $*" >>'"$log"'; case $1 in stay-awake) mkdir -p '"$tmp"'/home/.local/state/omarchy/indicators; touch '"$tmp"'/home/.local/state/omarchy/indicators/stay-awake ;; allow-idle) rm -f '"$tmp"'/home/.local/state/omarchy/indicators/stay-awake ;; esac'
until_file=$tmp/home/.local/state/omarchy/indicators/stay-awake   # Omarchy's "on", with the end in it
awake() { env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" PATH="$fake:$basic" OMAMOBILE_SLEEP_SYSFS="$tmp/sys" sh "$dir/tile-action.sh" stay-awake "$@"; }
mkdir -p "$tmp/sys/class/power_supply/usb" "$tmp/sys/class/power_supply/battery" "$tmp/run"
echo USB >"$tmp/sys/class/power_supply/usb/type"; echo 0 >"$tmp/sys/class/power_supply/usb/online"
echo Battery >"$tmp/sys/class/power_supply/battery/type"; echo 1 >"$tmp/sys/class/power_supply/battery/online"
rm -f "$until_file"; : >"$log"
awake on
[[ $(cat "$until_file") == 1003600 ]] || fail "a tap: an hour from now"
grep -cx "idle stay-awake" "$log" >/dev/null || fail "a tap turns Stay awake on"
grep -c -- "systemd-run --user --quiet --collect --unit=omamobile-stay-awake-end-[0-9]* sh .*tile-action.sh stay-awake watch" "$log" >/dev/null || fail "a tap starts the watcher (got: $(tr '\n' ' ' <"$log"))"
out=$(run "$dir/tile-state.sh"); grep -cx "stayawake_until=1003600" <<<"$out" >/dev/null || fail "tile-state.sh reports the end while on (got: $(tr '\n' ' ' <<<"$out"))"
awake off; [[ ! -e $until_file ]] || fail "off"
grep -cF "systemctl --user stop omamobile-stay-awake-end*.timer omamobile-stay-awake-end*.service" "$log" >/dev/null || fail "off stops the watcher"
: >"$log"; awake more
[[ $(cat "$until_file") == 1001800 ]] || fail "more from off: 30 minutes from now"
awake more
[[ $(cat "$until_file") == 1003600 ]] || fail "more again: 30 more minutes from the end"
[[ $(grep -c "^idle stay-awake" "$log") == 1 ]] || fail "more while on doesn't toggle again"
for i in 1 2 3 4 5 6 7 8 9; do awake more; done
[[ $(cat "$until_file") == 1014400 ]] || fail "the end is capped at 4 hours ahead"
awake always
[[ -e $until_file && ! -s $until_file ]] || fail "always: until switched off"
[[ $(grep -c "^stayawake_until" <<<"$(run "$dir/tile-state.sh")") == 0 ]] || fail "no end, no stayawake_until"
# what Settings says
len() { env -i HOME="$tmp/home" PATH="$basic" sh bin/omamobile-stay-awake length "$@"; }
[[ $(len) == 60 ]] || fail "1 hour unless chosen"
len 30; rm -f "$until_file"; awake on; [[ $(cat "$until_file") == 1001800 ]] || fail "a tap after 'Settings: 30 min'"
len 0; awake off; awake on; [[ -e $until_file && ! -s $until_file ]] || fail "a tap after 'until I turn it off'"
if len 1h 2>/dev/null; then fail "a length that isn't minutes"; fi
len 60
# the watcher: a sleep moves the clock on
stub sleep 'echo "slept $1" >>'"$log"'; echo $(($(cat '"$tmp"'/state/now) + $1)) >'"$tmp"'/state/now'
awake off; awake on; : >"$log"; awake watch
[[ ! -e $until_file && $(cat "$tmp/state/now") == 1003600 ]] || fail "off after an hour (now $(cat "$tmp/state/now"))"
grep -cx "idle allow-idle" "$log" >/dev/null || fail "the watcher switches it off through Omarchy"
# on the cable the clock stands still: ten minutes plugged in, the end is ten minutes later
echo 1000000 >"$tmp/state/now"; awake on; echo 1 >"$tmp/sys/class/power_supply/usb/online"; : >"$log"
stub sleep 'n=$(($(cat '"$tmp"'/state/now) + $1)); echo $n >'"$tmp"'/state/now; [ $n -le 1000600 ] || echo 0 >'"$tmp"'/sys/class/power_supply/usb/online'
awake watch
[[ ! -e $until_file && $(cat "$tmp/state/now") == 1004200 ]] || fail "the cable's ten minutes don't count (now $(cat "$tmp/state/now"))"
# switched on anew by another program (a touch): no end any more, and it stays on
echo 1000000 >"$tmp/state/now"; awake on
stub sleep 'echo $(($(cat '"$tmp"'/state/now) + $1)) >'"$tmp"'/state/now; touch '"$until_file"
awake watch
[[ -e $until_file && ! -s $until_file ]] || fail "a later 'on' from elsewhere takes the end away"
rm -f "$fake/sleep"; ln -sf "$(command -v sleep)" "$basic/sleep"
# the end after a restart of the phone (no watcher), and once it has passed
echo 1000000 >"$tmp/state/now"
stub systemctl 'echo "systemctl $*" >>'"$log"'; case "$*" in *is-active*) exit 3 ;; esac'
: >"$until_file"; : >"$log"; awake due; [[ -e $until_file && ! -s $log ]] || fail "due leaves one without an end alone"
echo 1000600 >"$until_file"; touch -d @1000600 "$until_file"; awake due
grep -c -- "systemd-run .*tile-action.sh stay-awake watch" "$log" >/dev/null && [[ $(cat "$until_file") == 1000600 ]] || fail "due starts the watcher again (got: $(tr '\n' ' ' <"$log"))"
stub systemctl 'echo "systemctl $*" >>'"$log"
: >"$log"; awake due; ! grep -c systemd-run "$log" >/dev/null || fail "due leaves a running watcher alone"
stub systemctl 'echo "systemctl $*" >>'"$log"'; case "$*" in *is-active*) exit 3 ;; esac'
echo 999999 >"$until_file"; touch -d @999999 "$until_file"; awake due; [[ ! -e $until_file ]] || fail "due switches off once the end has passed"
if run "$dir/tile-action.sh" dnd more 2>/dev/null; then fail "more is only for stay-awake"; fi
rm -f "$fake/date" "$fake/systemctl" "$fake/systemd-run" "$tmp/home/.local/state/omarchy/indicators/stay-awake"
stub omarchy-toggle-idle 'echo "idle $*" >>'"$log"
pass "Stay awake ends by itself: a tap's time from Settings, 30 more, a cap, the cable, another program's on"

if run "$dir/tile-action.sh" wifi on 2>/dev/null; then fail "unknown tiles are refused"; fi
if run "$dir/tile-action.sh" airplane maybe 2>/dev/null; then fail "only on and off are accepted"; fi
pass "tile-action.sh refuses unknown tiles and states"

# Mobile data: the signal and the status from sitd's public state. A bare
# network code never reaches the status; an operator name does.
ln -sf "$(command -v python3)" "$basic/python3"
sit_state() { printf '%s\n' "$1" >"$tmp/state/sit.json"; env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
  OMAMOBILE_SIT_STATE="$tmp/state/sit.json" OMAMOBILE_SIT_CONFIG="$tmp/state/sit.conf" PATH="$fake:$basic" sh "$dir/tile-state.sh"; }
expect() { # output line description
  grep -cxF "$2" <<<"$1" >/dev/null || fail "$3 (got: $(tr '\n' ' ' <<<"$1"))"
}
out=$(sit_state '{"modem":{"state":"registered","tech":"LTE","operator":"00101","plmn":"00101","operator_name":"","signal":0}}')
expect "$out" "data=off" "mobile data is off while the bearer unit isn't active"
expect "$out" "data_status=LTE" "a numeric network code stays out of the status"
expect "$out" "data_signal=0" "registered with no reading is signal 0"
out=$(sit_state '{"modem":{"state":"registered","tech":"LTE","operator":"Example","plmn":"00101","operator_name":"Example","signal":72}}')
expect "$out" "data_status=Example LTE" "an operator name leads the status"
expect "$out" "data_signal=72" "the signal comes from sitd's state"
out=$(sit_state '{"modem":{"state":"registered","tech":"LTE","operator":"00101","signal":140}}')
expect "$out" "data_status=LTE" "an older sitd's code-only operator stays out too"
expect "$out" "data_signal=100" "the signal is capped at 100"
out=$(sit_state '{"modem":{"state":"searching","tech":"","operator":"","signal":0}}')
expect "$out" "data_signal=-1" "no network is signal -1"
expect "$out" "data_status=No signal" "no network says so"
out=$(sit_state 'not json')
grep -c '^data' <<<"$out" | grep -cx 1 >/dev/null || fail "an unreadable state prints only data= (got: $(tr '\n' ' ' <<<"$out"))"
pass "tile-state.sh reports mobile data's signal and a status without network codes"

# Mobile data switched on isn't yet a connection: the status says what sitd
# reports about the bearer, also while systemd starts the service again.
stub systemctl '[ "$*" = "show -P StatusText omamobile-sit-data.service" ] && exec cat '"$tmp"'/state/data-text
[ "$*" = "is-active omamobile-sit-data.service" ] || exit 4
cat '"$tmp"'/state/data-unit; grep -cx active '"$tmp"'/state/data-unit >/dev/null || exit 3'
reg='"state":"registered","tech":"LTE","operator_name":"Example","signal":72'
echo active >"$tmp/state/data-unit"
out=$(sit_state '{"modem":{'"$reg"',"data":true,"data_available":true}}')
expect "$out" "data=on" "mobile data is on while the bearer unit is active"
expect "$out" "data_status=Example LTE" "a connected bearer shows the operator"
out=$(sit_state '{"modem":{'"$reg"',"data":false,"data_available":true}}')
expect "$out" "data_status=Connecting" "no bearer yet says so"
expect "$out" "data_signal=72" "the signal stays while connecting"
out=$(sit_state '{"modem":{'"$reg"',"data":false,"data_available":false}}')
expect "$out" "data_status=No APN" "a SIM with no known APN says so"
out=$(sit_state '{"modem":{'"$reg"'}}')
expect "$out" "data_status=Example LTE" "a sitd that doesn't report the bearer keeps the operator"
echo activating >"$tmp/state/data-unit"
out=$(sit_state '{"modem":{'"$reg"',"data":false}}')
expect "$out" "data=on" "mobile data stays on while the bearer unit is started again"
expect "$out" "data_status=Connecting" "and says it is connecting"
out=$(sit_state '{"modem":{'"$reg"',"data":true}}')
expect "$out" "data_status=Connecting" "also when sitd still holds a bearer from a setup that timed out"
echo active >"$tmp/state/data-unit"; echo connecting >"$tmp/state/data-text"
out=$(sit_state '{"modem":{'"$reg"',"data":true,"data_available":true}}')
expect "$out" "data=on" "mobile data is on while the service waits for the bearer to answer"
expect "$out" "data_status=Connecting" "and says it is connecting, though sitd holds a bearer"
echo connected >"$tmp/state/data-text"
out=$(sit_state '{"modem":{'"$reg"',"data":true,"data_available":true}}')
expect "$out" "data_status=Example LTE" "the operator shows once the bearer answers"
echo connecting >"$tmp/state/data-text"
for unit in inactive failed; do
  echo "$unit" >"$tmp/state/data-unit"
  out=$(sit_state '{"modem":{'"$reg"',"data":false,"data_available":false}}')
  expect "$out" "data=off" "mobile data is off while the bearer unit is $unit"
  expect "$out" "data_status=Example LTE" "data off ($unit) keeps the operator"
done
pass "tile-state.sh says Connecting or No APN while mobile data is on without a connection"

# Roaming with data roaming off: the bearer may be up, but it has no default
# route. The Mobile network page says paused too.
roam="$reg"',"registration":"roaming"'
home="$reg"',"registration":"home"'
roaming() { # unit, [data] roaming line, expected status, description
  echo "$1" >"$tmp/state/data-unit"; printf '[network]\napn = auto\n[data]\n%s\n' "$2" >"$tmp/state/sit.conf"
  out=$(sit_state '{"modem":{'"${5:-$roam}"',"data":'"${6:-true}"'}}'); expect "$out" "data_status=$3" "$4"
}
roaming active "roaming = no" "Roaming, paused" "roaming with data roaming off says paused"
roaming active "roaming = no" "Roaming, paused" "also before the bearer is up" "$roam" false
roaming activating "roaming = off" "Roaming, paused" "also while the unit is started again"
roaming active "roaming = no" "Roaming, paused" "also while the service waits for an answer"
echo connected >"$tmp/state/data-text"
roaming active "roaming = yes" "Example LTE" "data roaming on keeps the operator"
roaming active "" "Example LTE" "data roaming is on when the file doesn't say"
roaming active "roaming = maybe" "Example LTE" "a value the service can't read counts as on"
roaming active "roaming = no" "Example LTE" "at home the setting changes nothing" "$home"
roaming inactive "roaming = no" "Example LTE" "with data off there is nothing to pause"
rm "$tmp/state/sit.conf"
echo active >"$tmp/state/data-unit"
out=$(sit_state '{"modem":{'"$roam"',"data":true}}')
expect "$out" "data_status=Example LTE" "no settings file counts as on"
printf '[data\nroaming = no\n' >"$tmp/state/sit.conf"
out=$(sit_state '{"modem":{'"$roam"',"data":true}}')
expect "$out" "data_status=Example LTE" "a broken settings file doesn't lose the status"
rm "$tmp/state/sit.conf" "$fake/systemctl"
pass "tile-state.sh says Roaming, paused when roaming with data roaming off"

# No modem: with no state file the tile has no backend (data=none), and the
# one line omamobile-modem-start leaves when it refuses to start the modem
# (/run/omamobile/modem-refused) becomes the status, cut to a tile's width;
# nothing else is printed without that file.
no_modem() { env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" OMAMOBILE_SIT_STATE="$tmp/state/missing.json" \
  OMAMOBILE_MODEM_REFUSED="$tmp/state/refused" PATH="$fake:$basic" sh "$dir/tile-state.sh"; }
rm -f "$tmp/state/refused"
out=$(no_modem)
expect "$out" "data=none" "no sitd state is no modem"
[[ $(grep -c '^data_' <<<"$out") -eq 0 ]] || fail "no reason file: no data_status (got: $(tr '\n' ' ' <<<"$out"))"
printf 'Off after a hang or reset\nsecond line ignored\n' > "$tmp/state/refused"
out=$(no_modem)
expect "$out" "data=none" "a refused start is still no modem (the tile stays dimmed)"
expect "$out" "data_status=Off after a hang or reset" "the start script's reason is the status"
printf '%s\n' "$(printf 'x%.0s' $(seq 60))" > "$tmp/state/refused"
out=$(no_modem)
expect "$out" "data_status=$(printf 'x%.0s' $(seq 48))" "the reason is cut to 48 characters"
# The modem switched off for this boot on the Mobile network page: still
# no modem for the tile, but data_switch=off keeps the chevron to the page
# that turns it back on, and the status says so. A switch that reports the
# modem running, not available, or nothing readable adds nothing.
rm -f "$tmp/state/refused"
mkdir -p "$tmp/switch"
switch_says() { printf '#!/bin/sh\necho %s\n' "'$1'" > "$tmp/switch/omamobile-modem-switch"; chmod +x "$tmp/switch/omamobile-modem-switch"; }
switched() { env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" OMAMOBILE_SIT_STATE="$tmp/state/missing.json" \
  OMAMOBILE_MODEM_REFUSED="$tmp/state/refused" OMAMOBILE_MODEM_SWITCH="$tmp/switch/omamobile-modem-switch" \
  PATH="$fake:$basic" sh "$dir/tile-state.sh"; }
switch_says '{"available": true, "enabled": false, "running": false, "started": false}'
out=$(switched)
expect "$out" "data=none" "a modem switched off is still no modem for the tile"
expect "$out" "data_switch=off" "a modem switched off keeps the page's chevron"
expect "$out" "data_status=Modem off" "a modem switched off says so"
printf 'Off after a hang or reset\n' > "$tmp/state/refused"
out=$(switched)
expect "$out" "data_status=Off after a hang or reset" "a refused start's reason wins over the switch's"
rm -f "$tmp/state/refused"
for says in '{"available": true, "running": true}' '{"available": false, "running": false}' 'not json'; do
  switch_says "$says"
  out=$(switched)
  [[ $(grep -c '^data_' <<<"$out") -eq 0 ]] || fail "the switch saying $says adds nothing (got: $(tr '\n' ' ' <<<"$out"))"
done
: > "$tmp/state/refused"
out=$(no_modem)
[[ $(grep -c '^data_' <<<"$out") -eq 0 ]] || fail "an empty reason file prints no status (got: $(tr '\n' ' ' <<<"$out"))"
rm -f "$tmp/state/refused"
pass "tile-state.sh shows why the modem didn't start when there is no modem"

# ModemManager, for a modem without omamobile-sitd (the Qualcomm phones):
# no sitd state, an mmcli that answers. Data follows the bearer (connected),
# the status is the operator and the fastest technology, the signal is MM's
# quality, and the page's chevron is left out (data_backend=mm).
mkdir -p "$tmp/mm"
printf '#!/bin/sh\ncat %s/mm/modem.json\n' "$tmp" > "$tmp/mm/mmcli"; chmod +x "$tmp/mm/mmcli"
mm_state() { printf '%s\n' "$1" > "$tmp/mm/modem.json"; env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" \
  OMAMOBILE_SIT_STATE="$tmp/state/missing.json" OMAMOBILE_MODEM_REFUSED="$tmp/state/refused" \
  PATH="$fake:$tmp/mm:$basic" sh "$dir/tile-state.sh"; }
printf 'mobileos-cell:gsm:activated\nHome:802-11-wireless:activated\n' > "$tmp/state/active"
out=$(mm_state '{"modem":{"generic":{"state":"connected","power-state":"on","access-technologies":["umts","lte"],"signal-quality":{"value":"70","recent":"yes"}},"3gpp":{"operator-name":"Example"}}}')
expect "$out" "data_backend=mm" "ModemManager is named as the backend"
expect "$out" "data=on" "an active mobile connection is data on"
expect "$out" "data_status=Example LTE" "the operator and the fastest technology"
expect "$out" "data_signal=70" "the signal is ModemManager's quality"
printf 'Home:802-11-wireless:activated\n' > "$tmp/state/active"
out=$(mm_state '{"modem":{"generic":{"state":"connected","access-technologies":["lte"]}}}')
expect "$out" "data=off" "a modem connected only for IMS (VoLTE), with no mobile connection, is data off"
out=$(mm_state '{"modem":{"generic":{"state":"registered","access-technologies":[],"signal-quality":{"value":"30"}},"3gpp":{"operator-name":"40445"}}}')
expect "$out" "data=off" "registered without a mobile connection is data off"
expect "$out" "data_signal=30" "registered keeps its signal"
grep -cx "data_status=" <<<"$out" >/dev/null || fail "a numeric operator and no technology leave an empty status (got: $(tr '\n' ' ' <<<"$out"))"
out=$(mm_state '{"modem":{"generic":{"state":"failed","state-failed-reason":"sim-missing"}}}')
expect "$out" "data_status=No SIM" "a modem without a SIM says so"
expect "$out" "data_signal=-1" "no SIM is no signal"
out=$(mm_state '{"modem":{"generic":{"state":"disabled","power-state":"low"}}}')
expect "$out" "data_status=Modem off" "a disabled modem says it is off"
out=$(mm_state '{"modem":{"generic":{"state":"searching"}}}')
expect "$out" "data_status=No signal" "searching is no signal"
out=$(mm_state '')
expect "$out" "data=none" "an mmcli with no modem is still no modem"
# The action: NetworkManager's first gsm connection, up or down by UUID;
# without one the tile refuses.
mkdir -p "$tmp/mmonly"
for tool in "$fake"/*; do [ "$(basename "$tool")" = omamobile-sit ] || ln -sf "$tool" "$tmp/mmonly/"; done
mm_act() { env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" PATH="$tmp/mmonly:$basic" sh "$dir/tile-action.sh" mobile-data "$1"; }
printf '1111-wifi:802-11-wireless\n2222-cell:gsm\n3333-cell2:gsm\n' > "$tmp/state/active"
mm_act on; mm_act off
for line in "nmcli connection up uuid 2222-cell" "nmcli connection down uuid 2222-cell"; do
  grep -cxF "$line" "$log" >/dev/null || fail "tile-action.sh runs: $line"
done
printf '1111-wifi:802-11-wireless\n' > "$tmp/state/active"
if mm_act on 2>/dev/null; then fail "mobile data without a mobile connection is refused"; fi
rm -f "$tmp/state/active"
pass "tile-state.sh and tile-action.sh drive mobile data through ModemManager without sitd"

# Dictation: voxtype is an optional install, so no voxtype is "none", a
# stopped user service "down" (whatever its stale state file says), and the
# daemon's own state file otherwise.
stub voxtype 'echo "voxtype $*" >>'"$log"
stub omamobile-voice 'echo "omamobile-voice $*" >>'"$log"
stub systemctl '[ -e '"$tmp"'/state/voxtype-up ] || exit 3; echo "systemctl $*" >>'"$log"
mkdir -p "$tmp/run/voxtype"; echo recording >"$tmp/run/voxtype/state"
grep -cx "dictation=down" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "dictation is down while voxtype.service isn't active"
cp "$fake/systemctl" "$tmp/systemctl.was"; stub systemctl 'case "$*" in *is-enabled*) echo disabled ;; esac; exit 3'
[[ $(env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" OMAMOBILE_VOICE_DEMAND=/bin/true PATH="$fake:$basic" sh "$dir/tile-state.sh" | grep ^dictation=) == dictation=off ]] || fail "started on demand, a stopped voxtype is only off"
[[ $(env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" OMAMOBILE_VOICE_DEMAND=/none PATH="$fake:$basic" sh "$dir/tile-state.sh" | grep ^dictation=) == dictation=down ]] || fail "disabled, and nothing starts it: down"
cp "$tmp/systemctl.was" "$fake/systemctl"
touch "$tmp/state/voxtype-up"
grep -cx "dictation=on" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "dictation is on while voxtype records"
grep -cxF "systemctl --user is-active --quiet voxtype.service" "$log" >/dev/null || fail "the probe asks the user manager about voxtype.service"
echo transcribing >"$tmp/run/voxtype/state"
grep -cx "dictation=busy" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "dictation is busy while voxtype transcribes"
echo idle >"$tmp/run/voxtype/state"
grep -cx "dictation=off" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "dictation is off while voxtype idles"
rm -f "$tmp/run/voxtype/state"
grep -cx "dictation=off" <<<"$(run "$dir/tile-state.sh")" >/dev/null || fail "dictation is off before voxtype writes its state"
run "$dir/tile-action.sh" dictation on
run "$dir/tile-action.sh" dictation off
for line in "omamobile-voice start" "omamobile-voice done"; do
  grep -cxF "$line" "$log" >/dev/null || fail "tile-action.sh runs: $line"
done
pass "dictation follows voxtype's service and state, opens and finishes the voice bar by direction"

# Sound-mode OSD: a label and the tile's icon through omarchy-osd; always exits 0
stub omarchy-osd 'echo "osd $*" >>'"$log"
: >"$log"
for m in ring:Ring:󰕾 full:Ring:󰕾 vibrate:Vibrate:󰕦 quiet:Vibrate:󰕦 silent:Silent:󰖁; do
  IFS=: read -r arg label glyph <<<"$m"
  PATH=$fake:$basic sh bin/omamobile-sound-osd "$arg"
  grep -qxF "osd -i $glyph -m $label" "$log" || fail "omamobile-sound-osd $arg shows $label (got: $(cat "$log"))"
done
# with Settings' alarm choices the card says what alarms do
stub omamobile-alarm-ring 'echo "${HOW:-loud}"'
PATH=$fake:$basic sh bin/omamobile-sound-osd quiet; HOW=off PATH=$fake:$basic sh bin/omamobile-sound-osd silent; PATH=$fake:$basic sh bin/omamobile-sound-osd full
[[ $(tail -3 "$log" | sed 's/.*-m //' | paste -sd'|') == "Vibrate, alarms ring|Silent, no alarms|Ring" ]] || fail "the card says what alarms do (got: $(tail -3 "$log"))"
PATH=$fake:$basic sh bin/omamobile-sound-osd dnd; tail -1 "$log" | grep -c "Do not disturb, alarms ring" >/dev/null || fail "Do not disturb's card (got: $(tail -1 "$log"))"
rm -f "$fake/omamobile-alarm-ring" "$fake/omarchy-osd"
PATH=$fake:$basic sh bin/omamobile-sound-osd ring || fail "omamobile-sound-osd survives a missing shell"
if PATH=$fake:$basic sh bin/omamobile-sound-osd bogus 2>/dev/null; then fail "omamobile-sound-osd rejects an unknown mode"; fi
: >"$log"
pass "omamobile-sound-osd: Ring/Vibrate/Silent card through omarchy-osd, never fails"

# Sound mode: feedbackd's profile (full, quiet, silent) as ring, vibrate, silent.
# Do not disturb silences the phone, and off restores the ringer it found.
prof=$tmp/state/profile
stub gsettings 'echo "gsettings $*" >>'"$log"'; case $1 in get) echo "'"'"'$(cat '"$prof"')'"'"'" ;; set) echo "$4" >'"$prof"' ;; esac'
# the real omamobile-ring-mode, over the stand-in gsettings and shell
ln -s "$PWD/bin/omamobile-ring-mode" "$fake/omamobile-ring-mode"
stub qs 'for l; do :; done; echo "$l" >'"$tmp"'/state/dnd'
sound_state() { run "$dir/tile-state.sh" | grep -E '^sound' | tr '\n' ' '; }
echo full >"$prof"
[[ $(sound_state) == "sound=off sound_mode=ring " ]] || fail "ring reads as sound=off ring (got: $(sound_state))"
stub omamobile-sound-osd 'echo "sound-osd $*" >>'"$log"
: >"$log"
run "$dir/tile-action.sh" sound cycle; [[ $(cat "$prof") == quiet ]] || fail "cycle: ring -> vibrate"
grep -qxF "sound-osd vibrate" "$log" || fail "the Sound tile shows the sound-mode OSD (got: $(cat "$log"))"
[[ $(sound_state) == "sound=on sound_mode=vibrate " ]] || fail "vibrate reads as sound=on vibrate"
run "$dir/tile-action.sh" sound cycle; [[ $(cat "$prof") == silent ]] || fail "cycle: vibrate -> silent"
[[ $(sound_state) == "sound=on sound_mode=silent " ]] || fail "silent reads as sound=on silent"
[[ $(cat "$tmp/state/dnd") == on ]] || fail "silent means the same as on the alert slider: Do not disturb on"
run "$dir/tile-action.sh" sound cycle; [[ $(cat "$prof") == full && $(cat "$tmp/state/dnd") == off ]] || fail "cycle: silent -> ring, Do not disturb off"
run "$dir/tile-action.sh" sound on; [[ $(cat "$prof") == silent ]] || fail "sound on is silent"
run "$dir/tile-action.sh" sound off; [[ $(cat "$prof") == full ]] || fail "sound off is ring"
pass "the Sound mode tile reads and cycles feedbackd's profile"

# omamobile-ring-mode, the one place that sets it: the tile above, the alert slider and the volume box call it
rm=bin/omamobile-ring-mode; dndprev=$tmp/home/.local/state/omamobile/dnd-prev-profile
mkdir -p "${dndprev%/*}"
for m in ring:full:off vibrate:quiet:off silent:silent:on; do
  IFS=: read -r mode want dnd <<<"$m"
  echo quiet >"$dndprev"; : >"$log"
  run $rm set $mode
  [[ $(cat "$prof") == "$want" && $(cat "$tmp/state/dnd") == "$dnd" && ! -e $dndprev && $(run $rm get) == "$mode" ]] || fail "ring-mode set $mode"
  grep -qxF "sound-osd $mode" "$log" || fail "ring-mode set $mode shows its card"
  : >"$log"; run $rm set $mode --quiet; ! grep -q sound-osd "$log" || fail "ring-mode --quiet shows none"
done
if run $rm set loud 2>/dev/null || run $rm 2>/dev/null; then fail "ring-mode refuses what it doesn't know"; fi
mkdir -p "$tmp/sys/class/input/event0/device" "$tmp/sys/class/input/event3/device"; echo gpio-keys >"$tmp/sys/class/input/event0/device/name"
has_slider() { env -i HOME="$tmp/home" PATH="$fake:$basic" OMAMOBILE_RING_MODE_SYSFS="$tmp/sys" sh $rm slider; }
[[ $(has_slider) == no ]] || fail "no Alert slider among the input devices: no slider"
echo "Alert slider" >"$tmp/sys/class/input/event3/device/name"; [[ $(has_slider) == yes ]] || fail "an input device named Alert slider: a slider"
echo full >"$prof"
stub gsettings 'echo "gsettings $*" >>'"$log"'; case $1 in get) echo "'"'"'$(cat '"$prof"')'"'"'" ;; set) echo "$4" >'"$prof"' ;; monitor) printf "profile: '"'"'quiet'"'"'\nprofile: '"'"'silent'"'"'\n" ;; esac'
[[ $(env -i HOME="$tmp/home" PATH="$fake:$basic" OMAMOBILE_RING_MODE_SYSFS="$tmp/sys" sh $rm watch | tr '\n' ',') == "slider yes,mode ring,mode vibrate,mode silent," ]] || fail "ring-mode watch"
pass "omamobile-ring-mode: each mode with its Do not disturb, the slider found among the input devices"

echo quiet >"$prof"; rm -f "$tmp/home/.local/state/omamobile/dnd-prev-profile"
run "$dir/tile-action.sh" dnd on; [[ $(cat "$prof") == silent ]] || fail "dnd on silences the phone"
stub omamobile-alarm-ring :
alarms=$tmp/home/.local/state/omamobile/alarms.json
echo '{"alarms-vibrate": "vibrate", "alarms-silent": "loud"}' >"$alarms"
dnd_says() { run "$dir/tile-state.sh" | sed -n 's/^dnd_alarms=//p'; }
[[ $(dnd_says) == vibrate ]] || fail "the tile over vibrate: the row for vibrate (got: $(dnd_says))"
run "$dir/tile-action.sh" dnd off; [[ $(cat "$prof") == quiet ]] || fail "dnd off restores vibrate"
[[ $(dnd_says) == vibrate ]] || fail "switched on elsewhere, on vibrate: the row for vibrate"
echo silent >"$prof"; [[ $(dnd_says) == loud ]] || fail "the alert slider's silent: the row for silent"
rm "$alarms"; [[ $(dnd_says) == off ]] || fail "silent, no choice made: no alarms"
echo quiet >"$prof"; [[ $(dnd_says) == loud ]] || fail "vibrate, no choice made: alarms ring"
echo full >"$prof"; run "$dir/tile-action.sh" dnd on; [[ $(dnd_says) == loud ]] || fail "the tile over ring: alarms ring"
run "$dir/tile-action.sh" sound on; [[ $(dnd_says) == off ]] || fail "silent by hand while Do not disturb is on: no alarms"
run "$dir/tile-action.sh" dnd off; [[ $(cat "$prof") == silent ]] || fail "silent by hand stays when Do not disturb ends"
rm "$fake/omamobile-alarm-ring"; [[ -z $(dnd_says) ]] || fail "without Settings' alarms nothing is claimed"
echo full >"$prof"; run "$dir/tile-action.sh" dnd on; run "$dir/tile-action.sh" dnd on
run "$dir/tile-action.sh" dnd off; [[ $(cat "$prof") == full ]] || fail "dnd on twice still restores ring"
echo full >"$prof"; run "$dir/tile-action.sh" dnd on; echo quiet >"$prof"
run "$dir/tile-action.sh" dnd off; [[ $(cat "$prof") == quiet ]] || fail "dnd off leaves a ringer the slider moved meanwhile"
echo silent >"$prof"; rm -f "$tmp/home/.local/state/omamobile/dnd-prev-profile"
run "$dir/tile-action.sh" dnd on; run "$dir/tile-action.sh" dnd off; [[ $(cat "$prof") == silent ]] || fail "dnd from silent: off leaves it silent"
pass "Do not disturb mutes the phone and puts the ringer back"

# Airplane mode with ModemManager's modem and no cellular rfkill switch (the
# Qualcomm phones): blocked switches alone once said "on" while the modem
# transmitted. The modem keeps its power and state in files here.
cat > "$tmp/mm/mmcli" <<EOF
#!/bin/sh
s=$tmp/mm; echo "mmcli \$*" >>$log
case "\$*" in
  *--voice-list-calls*) cat \$s/calls 2>/dev/null ;;
  *--set-power-state-low*) [ -e \$s/stuck ] || { echo low >\$s/power; echo disabled >\$s/st; } ;;
  *--set-power-state-on*) echo on >\$s/power ;;
  *--enable*) echo on >\$s/power; echo registered >\$s/st ;;
  *-J*) printf '{"modem":{"generic":{"state":"%s","power-state":"%s"}}}\n' "\$(cat \$s/st)" "\$(cat \$s/power)" ;;
  *-K*) printf 'modem.generic.state       : %s\nmodem.generic.power-state : %s\n' "\$(cat \$s/st)" "\$(cat \$s/power)" ;;
esac
EOF
mkdir -p "$tmp/root.d"; printf 'mobile_data (on|off) /x\ncellular_back (on) /x\n' >"$tmp/root.d/a.conf"
printf '#!/bin/sh\necho "root $*" >>%s\n' "$log" >"$tmp/root.sh"; chmod +x "$tmp/root.sh"
radio() { # SCRIPT ARGS: without omamobile-sit
  env -i HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" OMAMOBILE_ROOT_ACTIONS="$tmp/root.d" OMAMOBILE_ROOT_SH="$tmp/root.sh" \
    OMAMOBILE_SIT_STATE="$tmp/state/missing.json" PATH="$tmp/mm:$tmp/mmonly:$basic" sh "$dir/$1" "${@:2}"; }
air() { radio tile-state.sh | sed -n 's/^airplane=//p'; }
echo on >"$tmp/mm/power"; echo registered >"$tmp/mm/st"
printf 'wlan blocked\nbluetooth blocked\n' >"$tmp/state/rfkill"
[[ $(air) == off ]] || fail "airplane mode is not on while the modem transmits"
printf 'wlan unblocked\nbluetooth blocked\n' >"$tmp/state/rfkill"; : >"$log"
radio tile-action.sh airplane on || fail "airplane on"
[[ $(cat "$tmp/mm/power") == low && $(air) == on ]] || fail "airplane on turns the modem's radio off, and the tile says so"
grep -cx "nmcli radio wwan off" "$log" >/dev/null || fail "NetworkManager's switch keeps it off over a restart"
grep -cx "wlan blocked" "$tmp/state/rfkill" >/dev/null || fail "airplane on blocks Wi-Fi too"
printf 'wlan unblocked\nbluetooth blocked\n' >"$tmp/state/rfkill"
[[ $(air) == on ]] || fail "Wi-Fi on again leaves airplane mode on while the modem is off"
printf 'wlan blocked\nbluetooth blocked\n' >"$tmp/state/rfkill"
radio tile-action.sh airplane on || fail "airplane on twice"
: >"$log"; radio tile-action.sh airplane off || fail "airplane off"
[[ $(cat "$tmp/mm/power") == on && $(air) == off ]] || fail "airplane off turns the modem's radio on"
[[ $(cat "$tmp/state/rfkill") == $'wlan unblocked\nbluetooth blocked' ]] || fail "airplane off restores what was on, also after a second on"
grep -cx "nmcli radio wwan on" "$log" >/dev/null || fail "NetworkManager's switch is on again"
grep -cx "root cellular_back on" "$log" >/dev/null || fail "the phone's package is told"
# a call, a modem that doesn't obey, a modem without a SIM
echo "    /org/freedesktop/ModemManager1/Call/0 outgoing (active)" >"$tmp/mm/calls"; : >"$log"
if radio tile-action.sh airplane on 2>/dev/null; then fail "airplane mode is refused during a call"; fi
[[ $(cat "$tmp/mm/power") == on ]] && ! grep -q "radio wwan o\|^rfkill" "$log" || fail "refused: nothing is switched"
echo "    /org/freedesktop/ModemManager1/Call/0 outgoing ($(printf "\033")[33mterminated$(printf "\033")[0m)" >"$tmp/mm/calls"; : >"$tmp/mm/stuck"; : >"$log"
if radio tile-action.sh airplane on 2>/dev/null; then fail "a radio that stays on is a failure"; fi
[[ $(air) == off ]] && ! grep -q "^rfkill" "$log" || fail "the tile stays off, Wi-Fi too is left alone"
[[ $(grep "radio wwan" "$log" | tail -n1) == "nmcli radio wwan on" ]] || fail "and the mobile switch is put back"
rm -f "$tmp/mm/stuck" "$tmp/mm/calls"
# ModemManager is restarting just then: the mobile switch is on again anyway
mkdir -p "$tmp/dead"; printf '#!/bin/sh\nexit 1\n' >"$tmp/dead/mmcli"; chmod +x "$tmp/dead/mmcli"; : >"$log"
env -i HOME="$tmp/home" PATH="$tmp/dead:$tmp/mmonly:$basic" sh "$dir/tile-action.sh" airplane off
grep -cx "nmcli radio wwan on" "$log" >/dev/null || fail "airplane off without an answer from ModemManager still puts the mobile switch on"
echo failed >"$tmp/mm/st"; echo low >"$tmp/mm/power"; : >"$log"
radio tile-action.sh airplane off || fail "airplane off without a SIM"
[[ $(cat "$tmp/mm/power") == on ]] || fail "a modem without a SIM is powered, not enabled"
# tapped on while ModemManager doesn't answer: refused, nothing left switched
printf '#!/bin/sh\nexit 0\n' >"$tmp/dead/sleep"; chmod +x "$tmp/dead/sleep"
silent() { env -i HOME="$tmp/home" OMAMOBILE_CELLULAR_MARKS="$tmp/dead/mark" PATH="$tmp/dead:$tmp/mmonly:$basic" sh "$dir/$1" "${@:2}"; }
printf 'wlan unblocked\nbluetooth unblocked\n' >"$tmp/state/rfkill"; : >"$log"
if silent tile-action.sh airplane on 2>/dev/null; then fail "a modem that doesn't answer is a failure"; fi
! grep -q "^rfkill" "$log" && [[ $(grep "radio wwan" "$log" | tail -n1) == "nmcli radio wwan on" ]] || fail "no answer: everything is put back"
printf 'wlan blocked\nbluetooth blocked\n' >"$tmp/state/rfkill"
[[ $(silent tile-state.sh | sed -n 's/^airplane=//p') == off ]] || fail "no answer: Wi-Fi and Bluetooth alone don't make it on"
printf '#!/bin/sh\necho "nmcli $*" >>%s\n[ "$*" = "radio wwan" ] && echo disabled\nexit 0\n' "$log" >"$tmp/dead/nmcli"; chmod +x "$tmp/dead/nmcli"; : >"$log"
if silent tile-action.sh airplane on 2>/dev/null; then fail "still no answer"; fi
! grep -qx "nmcli radio wwan on" "$log" || fail "a mobile switch that was off is not turned on by a refusal"
rm "$tmp/dead/nmcli"
# it comes back meanwhile: then airplane mode goes on
printf '#!/bin/sh\nrm -f %s\n' "$tmp/dead/gone" >"$tmp/dead/sleep"; : >"$tmp/dead/gone"
printf '#!/bin/sh\n[ -e %s ] && exit 1\nexec %s "$@"\n' "$tmp/dead/gone" "$tmp/mm/mmcli" >"$tmp/dead/mmcli"
echo registered >"$tmp/mm/st"; echo on >"$tmp/mm/power"
silent tile-action.sh airplane on || fail "ModemManager is back in time: airplane on"
[[ $(cat "$tmp/mm/power") == low ]] || fail "back in time: the modem is off"
silent tile-action.sh airplane off
# ModemManager answers that there is no modem: a tablet's switches count alone, a phone set up for one waits
printf '#!/bin/sh\n[ "$1" = -L ]\n' >"$tmp/dead/mmcli"
grep -q unblocked "$tmp/state/rfkill" && fail "both were off before: they stay off"
printf 'wlan unblocked\nbluetooth unblocked\n' >"$tmp/state/rfkill"
[[ $(silent tile-state.sh | sed -n 's/^airplane=//p') == off ]] || fail "switches on: off"
silent tile-action.sh airplane on || fail "no modem at all: airplane mode works"
[[ $(silent tile-state.sh | sed -n 's/^airplane=//p') == on ]] || fail "no modem at all: the switches count"
: >"$tmp/dead/mark"; [[ $(silent tile-state.sh | sed -n 's/^airplane=//p') == off ]] || fail "a phone set up for a modem: not known, not on"
pass "airplane mode switches a ModemManager modem's radio and never says on while it transmits"

# Mobile data: the choice is handed to the phone's package, also with nothing connected
echo registered >"$tmp/mm/st"
stub nmcli 'echo "nmcli $*" >>'"$log"'; case "$*" in *--active*) cat '"$tmp"'/state/up 2>/dev/null ;; "-t -f UUID,TYPE"*) echo u-1:gsm ;; esac; exit 0'
echo u-1 >"$tmp/state/up"; : >"$log"; radio tile-action.sh mobile-data off || fail "data off"
[[ $(grep -n "root mobile_data off\|connection down uuid u-1" "$log" | wc -l) == 2 ]] || fail "data off: kept and brought down"
stub omamobile-wifi-login 'echo "wifi-login $*" >>'"$log"
ln -sf "$fake/omamobile-wifi-login" "$tmp/mmonly/"
: >"$log"; radio tile-action.sh mobile-data off; radio tile-action.sh mobile-data on
[[ $(grep "wifi-login" "$log") == "wifi-login data-off" ]] || fail "data off: a Wi-Fi login must not bring it back"
: >"$tmp/state/up"; : >"$log"; radio tile-action.sh mobile-data off || fail "data off without a connection is not a failure"
grep -cx "root mobile_data off" "$log" >/dev/null && ! grep -q "connection down" "$log" || fail "data off without a connection keeps the choice"
: >"$log"; radio tile-action.sh mobile-data on || fail "data on"
grep -cx "root mobile_data on" "$log" >/dev/null && grep -cx "nmcli connection up uuid u-1" "$log" >/dev/null || fail "data on: kept and brought up"
rm -f "$tmp/root.d/a.conf"; : >"$log"; radio tile-action.sh mobile-data on; ! grep -q "^root" "$log" || fail "no package action: none is asked for"
pass "mobile data's choice is kept by the phone's package"

# Tailscale: only the root helper's two actions, and a word when it goes off
stub notify-send 'echo "notify $*" >>'"$log"
stub ts-root 'echo "tsroot $*" >>'"$log"'; [ ! -e '"$tmp"'/state/ts-fail ]'
ts() { env -i HOME="$tmp/home" OMAMOBILE_ROOT_SH="$fake/ts-root" PATH="$fake:$basic" sh "$dir/tile-action.sh" "$@"; }
: >"$log"; ts tailscale on && ts tailscale-exit 100.64.0.2 && ts tailscale-exit none || fail "tailscale on and exit node"
[[ $(cat "$log") == $'tsroot tailscale on\ntsroot tailscale_exit 100.64.0.2\ntsroot tailscale_exit none' ]] || fail "tailscale: what root is asked for"
: >"$log"; ts tailscale off || fail "tailscale off"
grep -q "^tsroot tailscale off$" "$log" && grep -q "^notify .*can't reach this phone" "$log" || fail "tailscale off says what stops working"
: >"$log"; : >"$tmp/state/ts-fail"
if ts tailscale off; then fail "a refused switch is a failure"; fi
! grep -q "^notify" "$log" || fail "refused: nothing is said to be off"
if ts tailscale none 2>/dev/null || ts wifi 100.64.0.2 2>/dev/null; then fail "an exit node is no value for another tile"; fi
pass "the Tailscale tile connects, disconnects and picks an exit node through the root helper"
