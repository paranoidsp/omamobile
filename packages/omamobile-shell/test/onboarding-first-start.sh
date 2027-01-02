#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-onboarding after the first start of a phone installed encrypted:
# time zone through Omarchy's menu, Wi-Fi through Omarchy's command with the
# password on standard input; nothing of it elsewhere.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; [[ -f ${t:-}/out ]] && cat "$t/out" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
F=$t/fakes; mkdir -p "$F" "$t/home"; log=$t/calls
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$F/$1"; chmod +x "$F/$1"; }
fake git 'echo set'
fake unix_chkpwd 'exit 1'
fake gum 'case $1 in input) [[ $* == *--password* ]] && echo "made up secret" ;; choose) sed -n 1p ;; confirm) exit 1 ;; esac'
fake omamobile-set-pin 'case $1 in --type) echo PIN ;; esac'
fake timeout 'shift; "$@"'
fake omamobile-mobile-network 'true'
fake omarchy-menu-timezone 'echo timezone >>"$LOG"'
fake nmcli 'case $* in *"TYPE,STATE"*) cat "$T/state" ;; *"SSID"*) printf "Home: net\n\nHome: net\nOther\n" ;; esac'
fake omarchy-network-wifi 'printf "wifi" >>"$LOG"; printf " [%s]" "$@" >>"$LOG"; printf " stdin=%s\n" "$(cat)" >>"$LOG"'
fake omarchy-launch-floating-terminal-with-presentation 'echo "terminal $*" >>"$LOG"'
fake omarchy-notification-send 'echo notification >>"$LOG"'
ob() {
  env -u XDG_STATE_HOME T="$t" LOG="$log" HOME="$t/home" USER=owner OMARCHY_PATH="$t/none" OMAMOBILE_FP_RUNNER="$t/none" \
    OMAMOBILE_FIRST_START="$t/first-start" PATH="$F:/usr/bin:/bin" bash bin/omamobile-onboarding "$@" >"$t/out" 2>&1
}
echo wifi:disconnected >"$t/state"

: >"$log"; ob --inner
[[ ! -s $log ]] || fail "not after a first start: no time zone or Wi-Fi question ($(cat "$log"))"
pass "other phones are asked nothing new"

echo header_copy=yes >"$t/first-start"; : >"$log"; ob --inner
[[ $(cat "$log") == "timezone
wifi [connect] [Home: net] [--password-stdin] stdin=made up secret" ]] || fail "time zone, then Wi-Fi ($(cat "$log"))"
grep -c 'made up secret' "$t/out" >/dev/null && fail "the password is shown"
pass "after a first start: time zone, then Wi-Fi with the password on standard input"

echo wifi:connected >"$t/state"; echo header_copy=no >"$t/first-start"; : >"$log"; ob --inner
[[ $(cat "$log") == timezone ]] || fail "already on Wi-Fi: not asked ($(cat "$log"))"
grep -c 'key header' "$t/out" >/dev/null || fail "no header copy: said"
pass "on a network already: not asked; a missing header copy is said"

# that it opens by itself, and only once: test/onboarding-first-open.sh
mkdir -p "$t/home/.local/state/omamobile"; : >"$t/home/.local/state/omamobile/first-start-opened"
: >"$log"; ob --nudge
grep -c '^terminal' "$log" >/dev/null && fail "it was seen, and opened again"
pass "once seen, the login doesn't open it"
