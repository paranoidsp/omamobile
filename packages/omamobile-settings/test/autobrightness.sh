#!/bin/bash
# SPDX-License-Identifier: MIT
# The auto-brightness daemon against a fake sensor and screen (--fake), its curve, and its setting backend.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'touch "$t/d/stop" 2>/dev/null; rm -rf "$t"' EXIT
d=$t/d; mkdir -p "$d" "$t/f"
export XDG_CONFIG_HOME=$t/conf
n=0; ok() { n=$((n + 1)); echo "ok $n - $1"; }; no() { echo "not ok - $1" >&2; exit 1; }
a=$here/libexec/autobrightness
[[ $("$a" --curve 0) == 8 && $("$a" --curve 100) == 54 && $("$a" --curve 100000) == 100 && $("$a" --curve 0 -30) == 5 ]] || no curve
ok "the curve: 8 % in the dark, 54 % at 100 lux, full in sunlight, never below 5 %"
wait_out() { for _ in $(seq 100); do [[ $(cat "$d/out" 2>/dev/null) == "$1" ]] && return 0; sleep 0.05; done; no "brightness $1 (got $(cat "$d/out" 2>/dev/null))"; }
export AUTOBRIGHTNESS_DEFAULT=$t/none
# no sample yet (the proxy's LightLevel 0 before the first reading is not darkness): the screen is left alone
echo 60 >"$d/out"; echo 1 >"$d/lit"; mkdir -p "$XDG_CONFIG_HOME/omamobile"
printf 'on=1\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
"$a" --fake "$d" & pid=$!
sleep 0.8; [[ $(cat "$d/out") == 60 ]] || no "no sample: brightness untouched (got $(cat "$d/out"))"
ok "no sample yet: the screen is left alone"
echo 1000 >"$d/lux"
sleep 3; v=$(cat "$d/out"); (( v >= 74 && v <= 77 )) || no "bright room: rose to about 77 (got $v)"
ok "it ramps up in steps to the bright-room level"
[[ $(cat "$d/claimed") == 1 ]] || no claimed; ok "the sensor is claimed while on and lit"
echo 0 >"$d/lit"; sleep 0.4; [[ $(cat "$d/claimed") == 0 ]] || no released; ok "and released while the screen is off"
echo 1 >"$d/lit"; printf 'on=1\nbias=20\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
sleep 2; v=$(cat "$d/out"); (( v >= 94 )) || no "bias +20 (got $v)"; ok "the bias applies at once"
# the user drags the slider to 60 %: the daemon keeps it and learns the offset (60 - 77 = -17)
sleep 0.3; echo 60 >"$d/out"; sleep 0.5
v=$(cat "$d/out"); b=$(sed -n 's/^bias=//p' "$XDG_CONFIG_HOME/omamobile/autobrightness.conf")
(( v >= 59 && v <= 63 )) || no "slider value kept (got $v)"; (( b >= -19 && b <= -15 )) || no "bias learned (got $b)"
ok "a manual brightness change becomes the new bias (Android-style)"
# the battery saver's limit: held in a bright room; the user's hand moves the limit, not what is learned
c=$XDG_CONFIG_HOME/omamobile/autobrightness.conf; near() { v=$(cat "$d/out"); (( v >= $1 - 2 && v <= $1 + 2 )) || no "$2 (got $v, $(xargs <"$c"))"; }
printf 'on=1\nbias=3\nmax=40\n' >"$c"; sleep 2.5; near 40 "the saver's limit"
echo 60 >"$d/out"; sleep 1.2; near 60 "by hand above the limit"; grep -qx max=60 "$c" && grep -qx bias=3 "$c" || no "above: $(xargs <"$c")"
echo 35 >"$d/out"; sleep 1.2; near 35 "by hand below the limit"; grep -qx max=35 "$c" && grep -qx bias=3 "$c" || no "below: $(xargs <"$c")"
printf 'on=1\nbias=3\n' >"$c"; sleep 2.5; near 80 "without the saver as before it"
ok "the battery saver's limit: moved by hand, and nothing is learned from it"
printf 'on=1\nbias=0\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"; echo 0 >"$d/lux"; sleep 1; echo 6 >"$d/out"; sleep 0.6
[[ $(sed -n 's/^bias=//p' "$XDG_CONFIG_HOME/omamobile/autobrightness.conf") == 0 ]] || no "a change down at the floor taught a bias"
ok "no bias is learned at the floor"
# up to 10 s, not a fixed 0.3 s: at load 20 the file is late, or caught half written (2026-12-22)
echo 0 >"$d/lit"; for _ in $(seq 100); do grep -q '"enabled": true' "$d/state.json" && grep -q '"screen_off": true' "$d/state.json" && break; sleep 0.1; done
grep -q '"enabled": true' "$d/state.json" && grep -q '"screen_off": true' "$d/state.json" || no "state: enabled but screen off"
echo 1 >"$d/lit"; ok "the state file tells screen-off from disabled"
printf 'on=0\nbias=0\n' >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"; echo 30 >"$d/out"; sleep 0.5
[[ $(cat "$d/out") == 30 && $(cat "$d/claimed") == 0 ]] || no "off: idle and released"; ok "off: the daemon idles and releases the sensor"
touch "$d/stop"; wait $pid; ok "it stops cleanly"
b=$here/backends/autobrightness.sh; rm -f "$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
[[ $("$b" get on) == off ]] || no "default off"; echo on=1 >"$AUTOBRIGHTNESS_DEFAULT"; [[ $("$b" get on) == on ]] || no "device default on"
# No schema default, so nothing writes "off" over the device's choice: no on= line + device on=1 reads on (the 7T
# state read on:false against the sm8150 on=1, 2026-12-20)
python3 -c 'import sys, tomllib; e = tomllib.load(open(sys.argv[1], "rb"))["display.autobrightness"]; sys.exit("default" in e)' \
  "$here/settings.d/40-input.toml" || no "display.autobrightness has no schema default (the device default rules)"
sed -i "/^on=/d" "$XDG_CONFIG_HOME/omamobile/autobrightness.conf" 2>/dev/null || true; [[ $("$b" get on) == on ]] || no "no on= line and device on=1 reads on"
"$b" set on off; [[ $("$b" get on) == off ]] || no off; "$b" set on on; [[ $("$b" get on) == on ]] || no on
"$b" set bias -15; [[ $("$b" get bias) == -15 && $("$b" get on) == on ]] || no bias; "$b" set bias 40 >/dev/null && no "bias 40"
ok "the setting backend: on/off with a device default, bias -30..30, one file"
echo "1..$n"
