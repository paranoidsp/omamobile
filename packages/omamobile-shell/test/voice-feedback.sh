#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-voice-feedback with fakes for Omarchy's commands: the agent's
# terminal opens on Sonnet with the words as one argument, and without
# Claude Code the words are kept, private to the user, with a notice.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/home/.claude" "$t/work"
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$t/bin/$1"; chmod +x "$t/bin/$1"; }
fake omarchy-default-agent 'echo "$AGENT"'
fake omarchy-agent-account-home 'printf %s "$ACCOUNT"'
fake omarchy-notification-send 'printf "%s\n" "$@" >"$T/notice"'
fake omarchy-launch-tui 'printf "%s\0" "$@" >"$T/launched"'
fake claude 'exit 0'
fake omarchy-shell '[[ "$*" == "lock isLocked" ]] && echo "${LOCKED:-false}"'
export T=$t AGENT=claude ACCOUNT=
said='Feedback: "$(touch pwned)" `touch pwned`; the clock is small'
run() { rm -rf "$t/launched" "$t/notice" "$t/home/.local"; (cd "$t/work" && env -u ANTHROPIC_API_KEY -u CLAUDE_CODE_OAUTH_TOKEN -u CLAUDE_CONFIG_DIR HOME="$t/home" PATH="$t/bin:/usr/bin:/bin" "$OLDPWD/bin/omamobile-voice-feedback" "$said"); }
kept() {
  [[ ! -e $t/launched ]] || fail "$1: nothing opens"
  local f=("$t/home/.local/state/omamobile/feedback/"*.md)
  [[ ${#f[@]} == 1 && $(stat -c %a "${f[0]}") == 600 ]] || fail "$1: one private file"
  grep -cF -- "$said" "${f[0]}" >/dev/null && [[ $(sed -n 2p "${f[0]}") == "labels: feedback" && $(head -c 2 "${f[0]}") == "# " ]] || fail "$1: the words are kept"
  grep -c "$2" "$t/notice" >/dev/null || fail "$1: the notice says why"
}
run; kept "not signed in" "signed in"
echo '{"claudeAiOauth":{"refreshToken":"x"}}' >"$t/home/.claude/.credentials.json"
AGENT=codex run; kept "another agent" "default agent"
AGENT= run; kept "no agent" "default agent"
LOCKED=true run; kept "behind the lock" "locked"
mkdir "$t/second"; ACCOUNT=$t/second run; kept "the active account isn't signed in" "signed in"
run
mapfile -d '' -t argv <"$t/launched"
[[ ${#argv[@]} == 7 && ${argv[*]:0:6} == "--app-id=org.omarchy.agent env ANTHROPIC_MODEL=sonnet omarchy-agent --inline --prompt" ]] || fail "the agent's terminal, on Sonnet: ${argv[*]}"
[[ ${argv[6]} == *mobile-os-feedback* && ${argv[6]} == *$'\n\n'"$said" ]] || fail "the skill and the words, one argument"
[[ ! -e $t/notice && ! -e $t/home/.local && ! -e $t/work/pwned ]] || fail "opened: no notice, no file, nothing run from the words"
printf 'ok - spoken feedback: Claude Code on Sonnet with the skill and the words, or the words kept on the phone\n'
