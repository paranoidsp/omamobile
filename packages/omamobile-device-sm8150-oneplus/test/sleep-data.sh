#!/bin/bash
# SPDX-License-Identifier: MIT
# Unit tests for libexec/sleep-data: quiet mobileos-cell across suspend while leaving VoLTE IMS and ModemManager untouched.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "not ok - $1" >&2; cat "$t/out" >&2 2>/dev/null || true; exit 1; }
mkdir -p "$t/bin"

cat >"$t/bin/nmcli" <<'EOF'
#!/bin/bash
echo "nmcli $*" >>"$CALLS"
if [[ $1 == -t && $2 == -f && $3 == NAME && $4 == connection && $5 == show && $6 == --active ]]; then
  cat "$ACTIVE"
  exit 0
fi
if [[ $1 == --wait && $3 == connection && $4 == down ]]; then
  grep -Fxv -- "$5" "$ACTIVE" >"$ACTIVE.new" 2>/dev/null || true
  mv -f "$ACTIVE.new" "$ACTIVE"
  exit 0
fi
if [[ $1 == --wait && $3 == connection && $4 == up ]]; then
  echo "$5" >>"$ACTIVE"
  exit 0
fi
echo "unexpected nmcli call: $*" >&2
exit 99
EOF
for forbidden in mmcli systemctl 81voltd ip; do
  printf '#!/bin/bash\necho "%s $*" >>"$CALLS"\nexit 99\n' "$forbidden" >"$t/bin/$forbidden"
done
chmod +x "$t/bin/"*

run() {
  PATH="$t/bin:$PATH" CALLS="$t/calls" ACTIVE="$t/active" \
    DATA_CONN="mobileos-cell" SLEEP_DATA_STATE="$t/state" SLEEP_DATA_OFF_FILE="$t/off" \
    bash "$here/libexec/sleep-data" "$1" >"$t/out" 2>&1
}
reset() { rm -f "$t/calls" "$t/state" "$t/off" "$t/out"; : >"$t/active"; : >"$t/calls"; }

# (a) active mobileos-cell is downed on pre-sleep and restored on post-wake
reset
printf 'mobileos-wifi\nmobileos-cell\n' >"$t/active"
run down || fail "down succeeds when mobileos-cell is active"
[[ -e $t/state ]] || fail "state file recorded when mobileos-cell was active"
! grep -Fxq mobileos-cell "$t/active" || fail "mobileos-cell was brought down"
grep -Fxq mobileos-wifi "$t/active" || fail "other connections untouched"
grep -Fxq 'nmcli --wait 10 connection down mobileos-cell' "$t/calls" || fail "nmcli down called"

run up || fail "up succeeds after down"
[[ ! -e $t/state ]] || fail "state file removed on wake"
grep -Fxq mobileos-cell "$t/active" || fail "mobileos-cell restored on wake"
grep -Fxq 'nmcli --wait 10 connection up mobileos-cell' "$t/calls" || fail "nmcli up called"

# (b) already-down mobileos-cell is left alone (no state, no down, no up)
reset
printf 'mobileos-wifi\n' >"$t/active"
: >"$t/state"  # stale marker must be cleaned up
run down || fail "down succeeds when mobileos-cell is already down"
[[ ! -e $t/state ]] || fail "stale state file removed when already down"
grep -q 'connection down' "$t/calls" && fail "must not call nmcli down when already down"
run up || fail "up succeeds when nothing was recorded"
grep -q 'connection up' "$t/calls" && fail "must not call nmcli up when already down"

# (c) qmapmux0.1, ModemManager, 81voltd, radio wwan are never touched
reset
printf 'mobileos-cell\nqmapmux0.1\n' >"$t/active"
run down && run up || fail "down/up succeed with qmapmux0.1 present"
grep -Eq '^(mmcli|systemctl|81voltd|ip) ' "$t/calls" && fail "must never invoke mmcli/systemctl/81voltd/ip"
grep -Eq 'qmapmux0\.1|radio wwan' "$t/calls" && fail "must never touch qmapmux0.1 or wwan radio"

# (d) if user switched mobile data off during sleep, leave it down on wake
reset
printf 'mobileos-cell\n' >"$t/active"
run down || fail "down succeeds"
: >"$t/off"
run up || fail "up succeeds with mobile-data-off"
[[ ! -e $t/state ]] || fail "state file cleared even when mobile-data-off"
grep -q 'connection up' "$t/calls" && fail "must not reconnect when mobile-data-off exists"

# (e) mobile-data boot script skips bringing mobileos-cell up while sleep-data state file exists
grep -q 'SLEEP_DATA_STATE' "$here/libexec/mobile-data" || fail "mobile-data checks SLEEP_DATA_STATE"

echo "ok - sleep-data: mobileos-cell quiesced cleanly across suspend, VoLTE IMS untouched"
