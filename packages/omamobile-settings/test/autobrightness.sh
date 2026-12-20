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
echo 50 >"$d/out"; echo 1000 >"$d/lux"; echo 1 >"$d/lit"
"$a" --fake "$d" & pid=$!
sleep 1.5; v=$(cat "$d/out"); (( v >= 74 && v <= 77 )) || no "bright room: rose to about 77 (got $v)"
ok "it ramps up in steps to the bright-room level"
[[ $(cat "$d/claimed") == 1 ]] || no claimed; ok "the sensor is claimed while the screen is lit"
echo 0 >"$d/lit"; sleep 0.4; [[ $(cat "$d/claimed") == 0 ]] || no released; ok "and released while it is off"
echo 1 >"$d/lit"; mkdir -p "$XDG_CONFIG_HOME/omamobile"; echo bias=20 >"$XDG_CONFIG_HOME/omamobile/autobrightness.conf"
sleep 1.5; v=$(cat "$d/out"); (( v >= 94 )) || no "bias +20 (got $v)"; ok "the bias applies at once"
touch "$d/stop"; wait $pid; ok "it stops cleanly"
printf '#!/bin/sh\ncase "$2" in is-enabled) [ -f %s/en ] ;; enable) touch %s/en ;; disable) rm -f %s/en ;; esac\n' "$t" "$t" "$t" >"$t/f/systemctl"; chmod 755 "$t/f/systemctl"
b=$here/backends/autobrightness.sh; export AUTOBRIGHTNESS_FAKE=$t/f
"$b" set on on; [[ $("$b" get on) == on ]] || no on; "$b" set on off; [[ $("$b" get on) == off ]] || no off
"$b" set bias -15; [[ $("$b" get bias) == -15 ]] || no bias; "$b" set bias 40 >/dev/null && no "bias 40"
ok "the setting backend: unit on/off, bias -30..30"
echo "1..$n"
