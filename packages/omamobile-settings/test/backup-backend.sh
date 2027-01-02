#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/backup.sh: what reaches omamobile-backup, with a stand-in for it.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
cat > "$t/tool" <<'S'
#!/bin/bash
printf '<%s>' "$@" >> "$LOG"; [[ $2 != @(connect|share) ]] || while IFS= read -r c; do printf ' stdin<%s>' "$c" >> "$LOG"; done; echo >> "$LOG"; echo '{"text": ""}'
S
printf '#!/bin/bash\nprintf "systemctl %%s\\n" "$*" >> "$LOG"\n' > "$t/systemctl"
chmod +x "$t/tool" "$t/systemctl"
sed "s#^tool=.*#tool=$t/tool#" "$here/../backends/backup.sh" > "$t/backup.sh"
export LOG=$t/log PATH=$t:$PATH
is() { [[ $1 == "$2" ]] || { echo "FAIL - $3: $1" >&2; exit 1; }; echo "ok - $3"; }
run() { : > "$LOG"; bash "$t/backup.sh" "$@"; }
is "$(run get)" '{"available":true, "text": ""}' "get says that the tool is there"
printf '/media/my stick; $(x)\nABCDE-1\n' | run connect >/dev/null
is "$(cat "$LOG")" '<--json><connect></media/my stick; $(x)> stdin<ABCDE-1>' "the place is one argument, the code only on stdin"
printf 'Documents/a b.txt\n' | run one abcd1234 >/dev/null
is "$(cat "$LOG")" '<--json><get><abcd1234><Documents/a b.txt>' "one file, with its name whole"
printf '//computer/share/a folder\nname\n two  spaces \n' | run share >/dev/null
is "$(cat "$LOG")" '<--json><share><//computer/share/a folder> stdin<name> stdin< two  spaces >' "a share: its password only on stdin, as typed"
run mobile on >/dev/null
is "$(cat "$LOG")" '<--json><set><mobile-data><on>' "the switch for mobile data"
run battery off >/dev/null
is "$(cat "$LOG")" '<--json><set><on-battery><off>' "the switch for the charger"
run test >/dev/null
is "$(cat "$LOG")" '<--json><test>' "check connection"
run bring settings abcd1234 >/dev/null
is "$(cat "$LOG")" 'systemctl --user start --no-block omamobile-backup@restore-settings:abcd1234.service' "bringing back runs as a unit of its own"
rm "$t/tool"
is "$(run get)" '{"available":false}' "without the package: not available"
