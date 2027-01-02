#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-hold: take, renew, drop, list, and what Claude Code's hooks make of it.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
export XDG_RUNTIME_DIR=$t OMAMOBILE_SLEEP_CLOCK=$t/clock
unset OMAMOBILE_SLEEP_PROCFS
d=$t/omamobile-hold; H=$here/bin/omamobile-hold
fail() { printf 'not ok - %s\n' "$1" >&2; ls "$d" >&2 || true; exit 1; }
echo 1000 >"$t/clock"

"$H" take a --pid $$ || fail "take"
read -r pid since end kind <"$d/a"
[[ $pid == $$ && $since =~ ^[0-9]+$ && $end == 4600 && $kind == agent ]] || fail "the file: process, its start, end, kind ($pid $since $end $kind)"
"$H" take b --for 60 --transfer; read -r pid _ end kind <"$d/b"
[[ $pid == $$ && $end == 1060 && $kind == transfer ]] || fail "without --pid the caller; --for; --transfer"
echo 2000 >"$t/clock"; "$H" renew b --for 90; read -r pid _ end kind <"$d/b"
[[ $pid == $$ && $end == 2090 && $kind == transfer ]] || fail "renew moves the end only"
"$H" renew nothing 2>/dev/null && fail "renewing no hold fails"
[[ $("$H" list) == "a: agent, process $$, 2600 s left"$'\n'"b: transfer, process $$, 90 s left" ]] || fail "list: $("$H" list)"
"$H" drop a; "$H" drop b; "$H" drop b; [[ -z $(ls "$d") ]] || fail "drop, also twice"
for bad in "take ../x" "take .x" "take x --for -1" "take x --pid abc" "take" "hold x"; do
  "$H" $bad 2>/dev/null && fail "refused: $bad"
done
"$H" take x --pid 999999999 2>/dev/null && fail "no such process"
echo "ok - hold: take, renew, drop and list"

# Claude Code runs a hook through a shell; the agent is the first ancestor that is none.
hook() { # JSON: as from an "agent" (a python process) through sh
  python3 -c 'import os,subprocess,sys
print(os.getpid(), flush=True)
subprocess.run(["sh", "-c", sys.argv[1] + " claude; true"], input=sys.argv[2], text=True, check=True)' "$H" "$1"
}
ev() { printf '{"hook_event_name":"%s","session_id":"s1"%s}' "$1" "${2:-}"; }
agent=$(hook "$(ev UserPromptSubmit)")
read -r pid _ <"$d/claude-s1"; [[ $pid == "$agent" ]] || fail "a sent prompt takes the hold, for the agent's process ($pid, agent $agent)"
for e in Stop PermissionRequest StopFailure SessionEnd 'Notification ,"notification_type":"permission_prompt"' \
    'Notification ,"notification_type":"elicitation_dialog"' 'Notification ,"notification_type":"idle_prompt"'; do
  hook "$(ev UserPromptSubmit)" >/dev/null
  hook "$(ev ${e%% *} "$([[ $e == *" "* ]] && echo "${e#* }")")" >/dev/null
  [[ ! -e $d/claude-s1 ]] || fail "dropped by: $e"
done
hook "$(ev PostToolUse)" >/dev/null; [[ -e $d/claude-s1 ]] || fail "after a permission, the tool's end takes it again"
hook "$(ev Notification ',"notification_type":"auth_success"')" >/dev/null; [[ -e $d/claude-s1 ]] || fail "another notice changes nothing"
job=',"background_tasks":[{"status":"running"}]'
hook "$(ev Stop "$job")" >/dev/null; [[ ! -e $d/claude-s1 && -e $d/claude-s1-jobs ]] || fail "a job in the background is held on its own"
hook "$(ev Notification ',"notification_type":"idle_prompt"')" >/dev/null; [[ -e $d/claude-s1-jobs ]] || fail "waiting at the prompt doesn't end the job"
hook "$(ev SubagentStop ',"background_tasks":[{"status":"completed"}]')" >/dev/null; [[ ! -e $d/claude-s1-jobs ]] || fail "the job done"
out=$(echo 'not json' | "$H" claude) || fail "a hook never fails"
[[ -z $out && -z $(hook "$(ev UserPromptSubmit)" | sed 1d) ]] || fail "a hook says nothing"
python3 - "$here/claude/50-omamobile-hold.json" <<'PY' || fail "the settings file: every event calls the command"
import json, sys
h = json.load(open(sys.argv[1]))["hooks"]
assert set(h) >= {"UserPromptSubmit", "Stop", "PermissionRequest", "Notification", "PostToolUse", "SessionEnd"}
assert all(x["hooks"][0]["command"] == "/usr/bin/omamobile-hold claude" for v in h.values() for x in v)
PY
echo "ok - hold: Claude Code's hooks take it while a turn or a job runs, and drop it when it waits"
