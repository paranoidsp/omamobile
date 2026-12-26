#!/bin/bash
# SPDX-License-Identifier: MIT
# Patch 0064 against the real omarchy-crash-watch and omarchy-agent-crash
# (OMARCHY_PKG_ROOT, an extracted omarchy package), with fakes for the
# journal, the notification, the menu and the agent: the notice isn't
# critical, one program is announced once, a tap asks, and only a yes starts
# the agent.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
package_root=${OMARCHY_PKG_ROOT:?an extracted omarchy package}
version=$(sed -n 's/^pkgver = //p' "$package_root/.PKGINFO")
case "$version" in
  4.5.0-*) series=patches ;;
  4.6.[23]-*) series=patches-4.6 ;;
  *) pass "crash notice (0064) # SKIP not Omarchy 4.5 or 4.6"; exit 0 ;;
esac
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/omarchy/bin" "$t/fake"
cp "$package_root/usr/bin/omarchy-crash-watch" "$package_root/usr/bin/omarchy-agent-crash" "$t/omarchy/bin/"
patch -d "$t/omarchy" -p1 --fuzz=0 -s <$(echo "$series"/0064-*.patch) || fail "0064 applies to the real scripts"

fake() { printf '#!/bin/bash\n%s\n' "$2" >"$t/fake/$1"; chmod +x "$t/fake/$1"; }
fake journalctl 'cat "$T/journal"'
fake omarchy-notification-wait 'exit 0'
fake omarchy-notification-send 'printf "%s|" "$@" >>"$T/sent"; echo >>"$T/sent"'
fake omarchy-i18n 'echo "$*"'
fake omarchy-default-agent 'echo claude'
fake omarchy-toggle-enabled 'exit 1'
fake coredumpctl 'exit 1'
fake omarchy-menu-select 'printf "%s|" "$@" >>"$T/asked"; [[ -n $ANSWER ]] || exit 1; printf "%s\n" "$ANSWER"'
fake omarchy-agent 'echo started >>"$T/agent"'
export T=$t OMARCHY_PATH=$t/omarchy ANSWER=
crash() { printf '{"_UID":"%s","COREDUMP_COMM":"%s","COREDUMP_PID":"%s","COREDUMP_EXE":"/usr/bin/%s","COREDUMP_SIGNAL_NAME":"SIGSEGV"}\n' "$UID" "$1" "$2" "$1"; }
{ crash foot 11; crash foot 12; crash mpv 13; crash foot 14; } >"$t/journal"
PATH="$t/fake:$PATH" "$t/omarchy/bin/omarchy-crash-watch"
[[ $(grep -c 'processCrashed foot|' "$t/sent") == 1 && $(grep -c 'processCrashed mpv|' "$t/sent") == 1 ]] || fail "each program is announced once: $(cat "$t/sent")"
! grep -q critical "$t/sent" || fail "the notice is not critical"
[[ $(head -1 "$t/sent") == *'|--exec|omarchy-agent-crash|--ask|11|foot|/usr/bin/foot|SIGSEGV|' ]] || fail "a tap asks: $(head -1 "$t/sent")"

tap() { rm -f "$t/agent" "$t/asked"; ANSWER=$1 PATH="$t/fake:$PATH" "$t/omarchy/bin/omarchy-agent-crash" "${@:2}" || fail "omarchy-agent-crash ${*:2}"; }
tap "" --ask 11 foot; [[ -e $t/asked && ! -e $t/agent ]] || fail "a closed menu starts nothing"
tap "Not now" --ask 11 foot; [[ ! -e $t/agent ]] || fail "Not now starts nothing"
tap $'Diagnose with AI\tStarts your coding agent' --ask 11 foot; [[ -e $t/agent ]] || fail "a yes starts the agent"
tap "" 11 foot; [[ ! -e $t/asked && -e $t/agent ]] || fail "run by hand it asks nothing"
pass "a crash notice leaves by itself, comes once per program, and asks before an agent starts (0064)"
