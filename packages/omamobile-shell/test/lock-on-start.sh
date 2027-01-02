#!/bin/bash
# SPDX-License-Identifier: MIT
# The lock after a start (omamobile-lock-on-start): it comes however late the session is, it is asked for again when it
# didn't come, never twice, and never again once the owner unlocked it. The late sessions go against the real uwsm-app
# when this computer has it, at a fifth of the time; LOCK_SCALE=1 for the real one. LOCK_OLD=1: as until 0.2.189-1.62.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
scale=${LOCK_SCALE:-5}
T=$(mktemp -d)
trap 'pkill -f "$T/" 2>/dev/null || true; rm -rf "$T"' EXIT
fail() { printf 'not ok - %s\n' "$1" >&2; tail -n 20 "$T"/*/{calls,journal,err} 2>/dev/null >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
for c in flock setsid pkill; do command -v $c >/dev/null || { echo "skip - lock on start: no $c"; exit 0; }; done
mkdir -p "$T/bin"; B=$T/bin
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$B/$1"; chmod +x "$B/$1"; }
fake omamobile-lock-on-start "exec bash '$PWD/bin/omamobile-lock-on-start' \"\$@\""
fake omarchy-toggle-enabled '[[ -e $C/toggle-$1 ]]'
# the shell: files say what its lock does. up: it answers; locked, secure: its state; dead: how many asks it swallows;
# unconfirmed: the compositor never says so
fake omarchy-shell '[[ -e $C/up ]] || exit 1
ev() { echo "omarchy lock 2027-01-02T00:00:00.000Z $1" >>"$C/journal"; }
b() { [[ -e $C/$1 ]] && echo true || echo false; }
case "$*" in
  "lock status") echo "{\"locked\":$(b locked),\"sessionLocked\":$(b locked),\"secure\":$(b secure),\"lastEvent\":\"$(cat "$C/last" 2>/dev/null)\"}" ;;
  "lock lock") echo lock >>"$C/calls"; d=$(cat "$C/dead" 2>/dev/null || echo 0)
    if ((d > 0)); then echo $((d - 1)) >"$C/dead"; exit 0; fi
    : >"$C/locked"; ev lock-requested
    [[ -e $C/unconfirmed ]] || { sleep 0.3; : >"$C/secure"; ev secure=true; [[ ! -e $C/unlocks-at-once ]] || { rm "$C/secure" "$C/locked"; ev secure=false; ev session-locked=false; }; } ;;
esac'
fake omarchy-system-lock 'omarchy-shell lock lock'
fake omarchy-hyprland-session-locked '[[ -e $C/compositor-locked ]]'
fake journalctl 'case "$*" in *--show-cursor*) [[ -e $C/no-journal ]] || echo "-- cursor: $(wc -l <"$C/journal")" ;;
  *) while [[ $1 != --after-cursor ]]; do shift; done; tail -n "+$(($2 + 1))" "$C/journal" ;; esac'
fake logger 'shift 3; echo "$*" >>"$C/messages"'
fake pgrep '[[ -e $C/keyboard ]]'
fake omamobile-osk 'echo keyboard >>"$C/calls"; : >"$C/keyboard"'
fake notify-send 'exit 1'
fake systemctl '[[ $* != *restart* ]] || sleep "$DELAY"; setsid -f bash "$T/bin/launcher" </dev/null >/dev/null 2>&1 3>&- 9>&-'
fake launcher 'exec 8>"$C/launcher"; flock -n 8 || exit 0
mkfifo "$XDG_RUNTIME_DIR"/uwsm-app-daemon-{in,out}
while :; do mapfile -d "" a <"$XDG_RUNTIME_DIR/uwsm-app-daemon-in"; while [[ ${a[0]} != -- ]]; do a=("${a[@]:1}"); done
printf "exec%s\n" "$(printf " %q" "${a[@]:1}")" >"$XDG_RUNTIME_DIR/uwsm-app-daemon-out"; done'

new() { C=$T/$1; DELAY=${2:-0}; mkdir -p "$C/run"; : >"$C/calls"; : >"$C/messages"; : >"$C/toggle-lock-on-start"; : >"$C/keyboard"
  # an older session of this boot: its lock and its unlocking are in the journal too
  printf 'omarchy lock 2027-01-01T00:00:00.000Z %s\n' secure=true unlocked >"$C/journal"; }
old='omarchy-toggle-enabled lock-on-start || exit 0; for _ in $(seq 100); do omarchy-shell lock status >/dev/null 2>&1 && break; sleep 0.2; done; omarchy-system-lock'
start() {
  local cmd=(omamobile-lock-on-start)
  [[ -z ${LOCK_OLD:-} ]] || cmd=(uwsm-app -- bash -c "$old")
  env T="$T" C="$C" DELAY="$DELAY" XDG_RUNTIME_DIR="$C/run" HYPRLAND_INSTANCE_SIGNATURE="${SIG:-one}" OMAMOBILE_LOCK_KEYBOARD_WAIT=0.3 \
    PATH="$B:/usr/bin:/bin" setsid "${cmd[@]}" </dev/null >>"$C/err" 2>&1 &
  P=$!
}
locks() { [[ $(grep -c '^lock$' "$C/calls") == "$1" ]]; }
have() { [[ -e $C/$1 ]]; }
gone() { ! kill -0 "$P" 2>/dev/null; }
within() { local n=$(($1 * 10)); shift; while ! "$@"; do ((n-- > 0)) || return 1; sleep 0.1; done; }
unlock() { rm -f "$C/secure" "$C/locked"; printf 'omarchy lock 2027-01-02T00:00:01.000Z %s\n' unlocked secure=false session-locked=false >>"$C/journal"; }

grep -c '^start("omamobile-lock-on-start")$' hypr/phone.lua >/dev/null && grep -c '^local start = o.exec_on_start or o.launch_on_start$' hypr/phone.lua >/dev/null ||
  fail "phone.lua starts the lock without uwsm-app"

if [[ -x /usr/bin/uwsm-app ]] && grep -qx 'TIMEOUT=10' /usr/bin/uwsm-app && grep -qx 'LOCK_TIMEOUT=5' /usr/bin/uwsm-app; then
  sed "s/^TIMEOUT=10/TIMEOUT=$((10 / scale))/; s/^LOCK_TIMEOUT=5/LOCK_TIMEOUT=$((5 / scale))/" /usr/bin/uwsm-app >"$B/uwsm-app"; chmod +x "$B/uwsm-app"
  for d in ${LOCK_DELAYS:-5 15 40}; do new "late$d" $((d / scale)); start; (sleep $((d / scale)); : >"$C/up") & done
  for d in ${LOCK_DELAYS:-5 15 40}; do C=$T/late$d; within $((60 / scale + 6)) have secure || fail "session ready after $d s: no lock"; done
  sleep 1
  for d in ${LOCK_DELAYS:-5 15 40}; do C=$T/late$d; locks 1 || fail "session ready after $d s: locked more than once"; done
  pass "session ready after 5, 15 and 40 s: locked, once"
  rm "$B/uwsm-app"
else
  echo "skip - lock on start: no uwsm-app with the limits this knows"
fi

new denied; : >"$C/up"; echo 30 >"$C/dead"; echo 'lock-denied: missing-pam' >"$C/last"; printf '#!/bin/bash\nexec /usr/bin/sleep 0.02\n' >"$B/sleep"; chmod +x "$B/sleep"
start; within 30 have secure || fail "refused 30 times: it goes on asking"
[[ $(grep -c 'asking again.*missing-pam' "$C/messages") == 4 ]] || fail "refused for long: a few lines in the journal, with the reason, not one for each try"
rm "$B/sleep"
pass "refused for long: it goes on, without filling the journal"

new dead; : >"$C/up"; echo 1 >"$C/dead"; start
within 8 have secure || fail "dead at the first try: no second"
within 5 gone || fail "it ends once the lock is there"
locks 2 || fail "dead at the first try: asked twice in all"
grep -c 'asking again' "$C/messages" >/dev/null || fail "the lost try is in the journal"
unlock; SIG=one start; within 5 gone; locks 2 || fail "the same session started it again: locked an owner out who had unlocked"
SIG=two start; within 5 have secure || fail "a new start of Hyprland locks again"
pass "a lock that did not come is asked for again; once a session"

new owner; : >"$C/up"; : >"$C/unconfirmed"; start
within 5 have locked || fail "asked"; sleep 1.5; ! gone || fail "asked for is not locked: it keeps looking"
locks 1 || fail "asked again while the lock was on its way"
echo 'omarchy lock 2027-01-02T00:00:01.000Z secure=true' >>"$C/journal"; unlock   # both between two looks
within 5 gone || fail "unlocked while it still looked: it ends"
locks 1 || fail "the owner unlocked, and was locked again"
pass "unlocked by the owner while it still looks: not locked again"

new quick; : >"$C/up"; : >"$C/unlocks-at-once"; start; within 6 gone || fail "unlocked at once, and it still looks"; sleep 1
locks 1 || fail "locked and unlocked before the first look: locked again"
pass "locked and unlocked between two looks: not locked again"

new refused; : >"$C/up"; : >"$C/unconfirmed"; start; within 5 have locked; sleep 0.5; rm "$C/locked" "$C/unconfirmed"
echo 'omarchy lock 2027-01-02T00:00:01.000Z session-locked=false' >>"$C/journal"
within 6 have secure || fail "refused by the compositor is not unlocked by the owner"
pass "a lock the compositor refused is asked for again"

new compositor; : >"$C/up"; : >"$C/unconfirmed"; : >"$C/compositor-locked"; start
within 9 gone || fail "Hyprland says locked: it ends"; locks 1 || fail "Hyprland says locked: asked once"
pass "Hyprland's own word counts too"

new already; : >"$C/up"; : >"$C/locked"; : >"$C/secure"; start; within 5 gone || fail "locked already: it ends"
locks 0 || fail "locked already: nothing to do"
new off; : >"$C/up"; rm "$C/toggle-lock-on-start"; start; within 5 gone || fail "off: it ends"; locks 0 || fail "the setting is off: no lock"
new turned-off; start; sleep 0.5; rm "$C/toggle-lock-on-start"; within 7 gone || fail "turned off while it waits: it ends"
: >"$C/up"; sleep 0.5; locks 0 || fail "turned off while it waited: no lock"
pass "locked already, or the setting is off: nothing happens"

new nokbd; : >"$C/up"; rm "$C/keyboard"; start; within 8 have keyboard || fail "locked and no keyboard: one is started"
within 5 gone; [[ $(grep -c keyboard "$C/calls") == 1 ]] || fail "one keyboard"
new kbd; : >"$C/up"; start; within 8 gone; [[ $(grep -c keyboard "$C/calls") == 0 ]] || fail "a keyboard runs: no second"
pass "the lock is never left without a keyboard"
