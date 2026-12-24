#!/bin/bash
# SPDX-License-Identifier: MIT
# The generic gsettings backend against a stand-in gsettings.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
no() { echo "not ok - $1" >&2; exit 1; }
ok() { echo "ok - $1"; }
cat >"$t/gsettings" <<'F'
#!/bin/bash
d=$(dirname "$0")
case $1 in
  range) case $3 in flag) echo "type b";; name) echo "type s";; size) echo "type i";; odd) echo "type as";; choice) printf "enum\n'short'\n'tall'\n";; *) exit 1;; esac ;;
  get) cat "$d/v-$3" ;;
  set) echo "$4" >"$d/v-$3" ;;
esac
F
chmod +x "$t/gsettings"
echo true >"$t/v-flag"; echo "'abc'" >"$t/v-name"; echo 12 >"$t/v-size"; echo "['x']" >"$t/v-odd"; echo "'short'" >"$t/v-choice"
b="env GSETTINGS_FAKE=$t backends/gsettings.sh"
[[ $($b get s.x flag) == on ]] || no "bool on"
$b set s.x flag off; [[ $(cat "$t/v-flag") == false && $($b get s.x flag) == off ]] || no "bool set off"
[[ $($b get s.x name) == abc ]] || no "string get"
$b set s.x name hello; [[ $(cat "$t/v-name") == hello ]] || no "string set"
$b set s.x choice tall; [[ $(cat "$t/v-choice") == tall && $($b get s.x choice) == tall ]] || no "fixed choices"
$b set s.x size 20; [[ $($b get s.x size) == 20 ]] || no "int"
$b set s.x size abc >/dev/null && no "a non-number is refused"
$b get s.x odd >/dev/null && no "unsupported type refused"
$b get s.x missing >/dev/null && no "missing key refused"
$b set s.x flag maybe >/dev/null && no "bool value checked"
ok "generic gsettings backend: bool, string, fixed choices, int, refusals"
