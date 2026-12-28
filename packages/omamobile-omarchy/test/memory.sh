#!/bin/bash
# SPDX-License-Identifier: MIT
# The memory drop-ins: staged where systemd reads them, after Omarchy's own, and with the floor on every level (one missing level
# makes it 0).
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { echo "not ok - $*" >&2; exit 1; }; pass() { echo "ok - $*"; }
t=$(mktemp -d); trap 'rm -rf -- "${t:?}"' EXIT
bash ./install "$t/stage" >/dev/null; s=$t/stage/usr/lib/systemd
body() { grep -vE '^(#|$)' "$1"; }
for x in system/user.slice system/user-.slice user/session.slice; do
  [[ $(body "$s/$x.d/20-omamobile-memory.conf") == $'[Slice]\nMemoryMin=12.5%' ]] || fail "the floor on $x"
done
[[ $(body "$s/system/user@.service.d/20-omamobile-memory.conf") == $'[Service]\nMemoryMin=12.5%' ]] || fail "the floor on user@.service"
pass "the screen's share of memory stands on all four levels"
f=$s/user/app.slice.d/20-omamobile-oomd.conf
[[ $(body "$f") == $'[Slice]\nManagedOOMSwap=auto' && ${f##*/} > 10-oomd.conf ]] || fail "the most-swap rule is off, after Omarchy's file"
pass "the watchdog no longer goes by swap"
n=0
for x in omatel-agent mobile-os-msgstore mobile-os-alarm- mobile-os-inhibitd omamobile-call-proximity omamobile-sm8150-notify-feedback omamobile-osk-guard mobi.phosh.OSK; do
  [[ $(body "$s/user/$x.service.d/20-omamobile-memory.conf") == $'[Service]\nManagedOOMPreference=avoid' ]] || fail "$x is spared"; n=$((n + 1))
done
for x in 'omamobile\x2dosk' squeekboard; do
  [[ $(body "$s/user/app-Hyprland-$x-.scope.d/20-omamobile-memory.conf") == $'[Scope]\nManagedOOMPreference=avoid' ]] || fail "the keyboard ($x) is spared"; n=$((n + 1))
done
# the names they go by, where they are made
grep -q '"mobile-os-%s-%s.service" % (kind, ident)' ../omamobile-settings/bin/mobile-os || fail "an alarm's service has another name now"
grep -q 'cmd="uwsm-app -- omamobile-osk"' ../omamobile-shell/bin/omamobile-osk-guard || fail "the keyboard is started another way now"
grep -q 'cmd = "uwsm-app -- squeekboard"' ../omamobile-shell/bin/omamobile-keyboard-theme || fail "a change of theme starts the keyboard another way now"
grep -q 'set-property --runtime "$unit" ManagedOOMPreference=avoid' ../omamobile-shell/bin/omamobile-osk || fail "the autostart's keyboard no longer spares its own scope"
pass "calls, messages, alarms and the keyboard are spared ($n names)"
