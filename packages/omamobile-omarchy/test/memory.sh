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
