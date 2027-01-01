#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/profile.sh: one answer out of omamobile-set and omamobile-profile, with stand-ins for both.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
printf '#!/bin/sh\necho "set $*" >> "%s/log"\n[ "$2" != broken ] || { echo "omamobile-set: values file is not valid TOML" >&2; exit 1; }\necho "{\\"profile\\": \\"$2\\", \\"settings\\": []}"\n' "$t" > "$t/set"
cat > "$t/tool" <<'S'
import os, sys
open(os.path.dirname(os.path.abspath(__file__)) + "/log", "a").write("tool " + " ".join(sys.argv[1:]) + "\n")
mode = os.environ.get("MODE", "")
if mode == "old":
    sys.exit("omamobile-profile: unknown command 'describe'")
if mode == "fails":
    sys.exit("Traceback")
print('{\n "test_unlock": true\n}')
S
chmod +x "$t/set"
export OMAMOBILE_SETTINGS_CLI=$t/set OMAMOBILE_PROFILE_TOOL=$t/tool
run() { bash "$here/../backends/profile.sh" "$@"; }
is() { [[ $1 == "$2" ]] || { echo "not ok - profile backend: $3: $1" >&2; exit 1; }; echo "ok - profile backend: $3"; }
is "$(run show lab)" '{"profile":"lab","settings":[],"does":{"test_unlock":true},"does_why":""}' "both tools in one answer"
is "$(<"$t/log")" $'set profile lab\ntool describe lab' "only the two read commands run"
is "$(MODE=old run show lab)" '{"profile":"lab","settings":[],"does":null,"does_why":"old"}' "a tool without describe"
is "$(MODE=fails run show lab)" '{"profile":"lab","settings":[],"does":null,"does_why":"failed"}' "a tool that fails"
is "$(OMAMOBILE_PROFILE_TOOL=$t/none run show lab)" '{"profile":"lab","settings":[],"does":null,"does_why":"missing"}' "no profile tool"
is "$(run show broken)" '{"error":"omamobile-set: values file is not valid TOML"}' "the settings tool's error is passed on"
is "$(run switch lab)" '{"error":"unknown action"}' "nothing else is taken"
