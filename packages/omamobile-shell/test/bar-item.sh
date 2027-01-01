#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-bar-item: on and off in shell.json, nothing else touched, a linked file stays a link. Run by test/all.
set -euo pipefail
b=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../bin" && pwd)/omamobile-bar-item
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export HOME=$t XDG_CONFIG_HOME=$t/config; mkdir -p "$t/config/omarchy" "$t/bin" "$t/dots"
printf '#!/bin/sh\necho "$*" >>"%s/calls"\n' "$t" >"$t/bin/omarchy-shell"; chmod +x "$t/bin/omarchy-shell"; export PATH=$t/bin:$PATH
fail() { echo "not ok - bar-item: $1" >&2; exit 1; }
! "$b" get power 2>/dev/null || fail "no settings file: it says so"
echo '{"bar":{"id":"omamobile.bar","statusIcons":{"wifi":false}},"plugins":[{"id":"x"}]}' >"$t/dots/shell.json"; ln -s "$t/dots/shell.json" "$t/config/omarchy/shell.json"
[[ $("$b" get power) == on && $("$b" get wifi) == off ]] || fail "shown unless switched off"
"$b" set power off; [[ $("$b" get power) == off && $("$b" get wifi) == off && -L $t/config/omarchy/shell.json ]] || fail "off, the rest as it was"
"$b" set power on; [[ $("$b" get power) == on ]] || fail "on again"
[[ $(jq -c '[.bar.id, .plugins]' "$t/dots/shell.json") == '["omamobile.bar",[{"id":"x"}]]' ]] || fail "the other settings stay"
[[ $(sort -u "$t/calls") == "shell reloadConfig" ]] || fail "the running shell hears of it"
[[ $("$b" get battery) == icon-percent && $("$b" get clock) == 24 && $("$b" get ring-bolt) == on && $("$b" get ring-direction) == empties ]] || fail "today's look without a choice"
for c in "battery ring" "battery icon" "ring-number off" "ring-bolt off" "ring-direction fills" "clock 12" "wifi on"; do "$b" set $c; [[ $("$b" get ${c% *}) == "${c#* }" ]] || fail "$c"; done
[[ $(jq -c '[.bar.batteryStyle, .bar.ring, .bar.clockFormat, .bar.statusIcons.power]' "$t/dots/shell.json") == '["icon",{"number":false,"bolt":false,"direction":"fills"},"h:mm AP",true]' ]] || fail "what the bar reads"
[[ $("$b" get signs) == two ]] || fail "two icons by default"
jq '.bar.connectionSign = true' "$t/dots/shell.json" > "$t/old" && cat "$t/old" > "$t/dots/shell.json"
[[ $("$b" get signs) == one ]] || fail "the older switch, on, is one sign"
"$b" set signs all; [[ $("$b" get signs) == all && $(jq -r .bar.signs "$t/dots/shell.json") == all && $(jq -r .bar.connectionSign "$t/dots/shell.json") == true ]] || fail "all in one"
[[ $("$b" get signs-size) == 100 ]] && "$b" set signs-size 80 && [[ $("$b" get signs-size) == 80 && $(jq -c .bar.signsSize "$t/dots/shell.json") == 80 ]] && "$b" set signs-size 55 && [[ $("$b" get signs-size) == 55 ]] && ! "$b" set signs-size 45 2>/dev/null || fail "the size of all in one"
"$b" set signs two; [[ $("$b" get signs) == two && $(jq -r .bar.connectionSign "$t/dots/shell.json") == false ]] || fail "back to two icons"
jq '.bar.clockFormat = "ddd HH:mm"' "$t/dots/shell.json" >"$t/j"; cat "$t/j" >"$t/dots/shell.json"; "$b" set clock 24; [[ $(jq -r .bar.clockFormat "$t/dots/shell.json") == "ddd HH:mm" ]] || fail "an own format with the same hours stays"
! "$b" set battery round 2>/dev/null && ! "$b" set clock on 2>/dev/null || fail "only the choices"
! "$b" set nonsense on 2>/dev/null && ! "$b" set power maybe 2>/dev/null || fail "unknown words are refused"
echo "ok - the status bar's items are switched one by one"
