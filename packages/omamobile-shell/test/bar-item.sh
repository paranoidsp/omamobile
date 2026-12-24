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
! "$b" set nonsense on 2>/dev/null && ! "$b" set power maybe 2>/dev/null || fail "unknown words are refused"
echo "ok - the status bar's items are switched one by one"
