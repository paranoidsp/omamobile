#!/bin/bash
# SPDX-License-Identifier: MIT
# libexec/arm-wake against a fake clock. The kernel's wakealarm takes an absolute time, refuses one while another is set,
# and 0 clears it; a plain file can't do that, so the program's `put` is replaced by one with these rules.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
fail() { echo "not ok - $1" >&2; cat "$t/out" >&2 2>/dev/null || true; exit 1; }
mkdir -p "$t/rtc/rtc0" "$t/bin"
printf '#!/bin/bash\necho "$*" >>%q\n' "$t/started" >"$t/bin/systemctl"; chmod +x "$t/bin/systemctl"
C=$t/rtc/rtc0
cat >"$t/put" <<P
put() {
  [[ ! -e $t/broken ]] || return 1
  if [[ \$1 == 0 ]]; then : >"\$rtc/wakealarm"; elif [[ -s \$rtc/wakealarm ]]; then return 1; else echo "\$1" >"\$rtc/wakealarm"; fi
}
P
sed -e "/^put() /{r $t/put" -e 'd}' "$here/libexec/arm-wake" >"$t/arm-wake"
[[ $(grep -c '^put() ' "$t/arm-wake") == 1 ]] && grep -c "$t/broken" "$t/arm-wake" >/dev/null || fail "the stand-in for the kernel is in place"
run() { PATH="$t/bin:$PATH" OMAMOBILE_RTC_SYSFS=$t/rtc OMAMOBILE_WAKE_FILE=$t/ours OMAMOBILE_NM_STATE=$t/nm OMAMOBILE_KEYS_WAKEUP=$t/keys bash "$t/arm-wake" "$1" >"$t/out" 2>&1; }
reset() { rm -rf "$t/broken" "$t/ours" "$t/ours.other" "$t/started" "$t/ours.beat" "$t/nm"; echo enabled >"$t/keys"; echo 1000 >"$C/since_epoch"; : >"$C/wakealarm"; }

reset; run arm || fail "arms with no alarm set"
[[ $(<"$C/wakealarm") == 5500 ]] || fail "75 min from the clock's own time ($(<"$C/wakealarm"))"
echo 3000 >"$C/since_epoch"; run arm || fail "arms again"
[[ $(<"$C/wakealarm") == 7500 ]] || fail "our own old alarm is replaced ($(<"$C/wakealarm"))"
run woke; [[ ! -s $C/wakealarm && ! -e $t/ours && ! -e $t/started ]] || fail "woken by something else: our alarm goes, nothing starts"
reset; run arm; echo 5500 >"$C/since_epoch"; : >"$C/wakealarm"; run woke
[[ $(<"$t/started") == "--no-block start omamobile-sm8150-heartbeat.service" ]] || fail "woken by the backstop: the heartbeat runs"

reset; echo 1020 >"$C/wakealarm"; run arm || fail "someone else's alarm is a wake"
[[ $(<"$C/wakealarm") == 1020 && ! -e $t/ours ]] || fail "someone else's alarm is left alone"
echo 1020 >"$C/since_epoch"; run woke; [[ ! -e $t/started && $(<"$C/wakealarm") == 1020 ]] || fail "and nothing is done after it"
reset; echo 1004 >"$C/wakealarm"; run arm && fail "an alarm about to go off: no suspend"
[[ $(<"$C/wakealarm") == 1004 ]] || fail "it stays set"
reset; echo 900 >"$C/wakealarm"; run arm || fail "an alarm in the past is no wake"
[[ $(<"$C/wakealarm") == 5500 ]] || fail "it is replaced"


# later than our 75 min: ours comes first, theirs is back afterwards
later() { reset; echo 30000 >"$C/wakealarm"; run arm || fail "an alarm hours ahead: suspends"; }
later; [[ $(<"$C/wakealarm") == 5500 ]] || fail "an alarm hours ahead doesn't replace the 75 min ($(<"$C/wakealarm"))"
echo 2000 >"$C/since_epoch"; run woke
[[ $(<"$C/wakealarm") == 30000 && ! -e $t/ours && ! -e $t/ours.other ]] || fail "it is put back after the sleep"
later; echo 5500 >"$C/since_epoch"; : >"$C/wakealarm"; run woke
[[ $(<"$C/wakealarm") == 30000 && -s $t/started ]] || fail "also after our own alarm woke the phone"
later; echo 2000 >"$C/since_epoch"; run arm || fail "again after a suspend that failed"
[[ $(<"$C/wakealarm") == 6500 ]] || fail "our 75 min start again"
run woke; [[ $(<"$C/wakealarm") == 30000 ]] || fail "and theirs isn't forgotten"
later; echo 27000 >"$C/since_epoch"; run arm; [[ $(<"$C/wakealarm") == 30000 && ! -e $t/ours ]] || fail "theirs is used once it is the nearer one"
later; echo 1500 >"$C/wakealarm"; run woke; [[ $(<"$C/wakealarm") == 1500 ]] || fail "a new alarm set meanwhile stays"
reset; echo 5500 >"$C/wakealarm"; run arm; [[ $(<"$C/wakealarm") == 5500 && ! -e $t/ours ]] || fail "exactly 75 min is near enough"

# airplane mode: no hourly heartbeat, 6 h at the latest; the timer is back after the sleep
radios() { printf '[main]\nNetworkingEnabled=true\nWirelessEnabled=%s\nWWANEnabled=%s\n' "$1" "$2" >"$t/nm"; }
beat=omamobile-sm8150-heartbeat.timer
reset; radios false false; run arm || fail "airplane mode: arms"
[[ $(<"$C/wakealarm") == 22600 ]] && grep -qx "stop $beat" "$t/started" || fail "airplane mode: 6 h, and the heartbeat rests"
run woke; [[ $(tail -n1 "$t/started") == "--no-block start $beat" && ! -e $t/ours.beat ]] || fail "the heartbeat is back after the sleep"
reset; radios false false; echo 9000 >"$C/wakealarm"; run arm; [[ $(<"$C/wakealarm") == 9000 ]] || fail "airplane mode: a nearer alarm is kept"
for r in "true false" "false true" "true true"; do
  reset; radios $r; run arm; [[ $(<"$C/wakealarm") == 5500 && ! -e $t/started ]] || fail "a radio is on ($r): hourly as before"
done
reset; radios false false; touch "$t/broken"; run arm && fail "airplane mode without a wake: no suspend"
[[ ! -e $t/started ]] || fail "and the heartbeat keeps running"
reset; radios false false; run arm; radios true true; run arm; [[ $(tail -n1 "$t/started") == "--no-block start $beat" ]] || fail "a radio on again: the heartbeat is back"
reset; run arm; [[ $(<"$t/keys") == disabled ]] || fail "the volume keys don't wake the phone"
reset; rm "$t/keys"; run arm || fail "no volume keys to set: suspends all the same"

reset; touch "$t/broken"; run arm && fail "an alarm that doesn't stay set: no suspend"
reset; echo x >"$C/since_epoch"; run arm && fail "an unreadable clock: no suspend"
reset; mv "$t/rtc" "$t/none"; run arm && fail "no clock: no suspend"
run woke || fail "no clock: nothing to clean up"
echo "ok - arm-wake: every suspend has a wake, or doesn't happen"
