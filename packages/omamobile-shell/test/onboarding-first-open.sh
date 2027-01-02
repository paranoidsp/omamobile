#!/bin/bash
# SPDX-License-Identifier: MIT
# The questions after an encrypted first start open by themselves, however slow the first login is: until they were seen
# once, never twice, never again after an answer or after being put away. Starts go through the real uwsm-app when this
# computer has it, against a launcher that is up after 5, 15 and 40 s (its own limits are 5 s for its lock and 10 s in all).
# At a fifth of the time, limits included; ONBOARDING_SCALE=1 for the real one (about 2 minutes). ONBOARDING_OLD=1: started
# through uwsm-app, as until 0.2.189-1.62.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
scale=${ONBOARDING_SCALE:-5}
T=$(mktemp -d)
trap 'pkill -f "$T/" 2>/dev/null || true; rm -rf "$T"' EXIT
fail() { printf 'not ok - %s\n' "$1" >&2; tail -n 30 "$T"/*/log "$T"/*/err 2>/dev/null >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
for c in flock jq setsid pkill; do command -v $c >/dev/null || { echo "skip - first open: no $c"; exit 0; }; done

mkdir -p "$T/bin"; B=$T/bin
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$B/$1"; chmod +x "$B/$1"; }
fake omamobile-onboarding "exec bash '$PWD/bin/omamobile-onboarding' \"\$@\""
fake git 'echo set'
fake unix_chkpwd 'exit 1'
fake omamobile-set-pin 'echo PIN'
fake omamobile-mobile-network 'true'
fake omarchy-menu-timezone 'true'
fake nmcli 'echo wifi:connected'
fake tput 'echo 3'
fake logger 'true'
fake omarchy-notification-send 'echo notice >>"$C/log"'
# each question waits for the file "answer"
fake gum 'echo asked >>"$C/asked"; until [[ -e $C/answer ]]; do sleep 0.1; done; echo x'
fake omarchy-shell 'if [[ -e $C/locked ]]; then echo "{\"locked\":true}"; else echo "{\"locked\":false}"; fi'
# windows: a file per terminal, named by its process, there once it is on the screen
fake hyprctl 'echo "["; s=; for w in "$C"/win/*; do [[ -e $w ]] || continue; printf "%s{\"mapped\":true,\"pid\":%s}" "$s" "${w##*/}"; s=,; done; echo "]"'
fake xdg-terminal-exec 'while [[ $1 != -e ]]; do shift; done; shift
echo window >>"$C/log"; echo $$ >>"$C/terms"; n=$(wc -l <"$C/terms")
( sleep 0.5; [[ -e $C/first-dies && $n == 1 ]] || : >"$C/win/$$" ) &
trap "kill -HUP 0" HUP; trap "rm -f \"$C/win/$$\"" EXIT
if [[ -e $C/first-dies && $n == 1 ]]; then sleep 1; exit 1; fi
"$@" & wait $!'
fake omarchy-launch-floating-terminal-with-presentation 'exec setsid uwsm-app -p OOMPolicy=continue -- xdg-terminal-exec --app-id=org.omarchy.terminal -e bash -c "$*"'
fake notify-send 'exit 1'   # no notices yet at the first login
fake systemctl 'setsid -f bash "$T/bin/launcher" </dev/null >/dev/null 2>&1 3>&- 7>&- 8>&-'
# the session's launcher: its pipes at once, its first answer after $DELAY s
fake launcher 'exec 9>"$C/launcher"; flock -n 9 || exit 0
mkfifo "$XDG_RUNTIME_DIR"/uwsm-app-daemon-{in,out}; sleep "$DELAY"
while :; do mapfile -d "" a <"$XDG_RUNTIME_DIR/uwsm-app-daemon-in"; while [[ ${a[0]} != -- ]]; do a=("${a[@]:1}"); done
echo "request: ${a[*]:1}" >>"$C/log"; printf "exec%s\n" "$(printf " %q" "${a[@]:1}")" >"$XDG_RUNTIME_DIR/uwsm-app-daemon-out"; done'

case_start() { # NAME DELAY
  C=$T/$1; mkdir -p "$C/home" "$C/run" "$C/win"; echo header_copy=yes >"$C/first-start"; : >"$C/asked"; : >"$C/log"; DELAY=$2
}
login() {
  local cmd=(omamobile-onboarding --nudge)
  [[ -z ${ONBOARDING_OLD:-} ]] || cmd=(uwsm-app -- "${cmd[@]}")
  env -u XDG_STATE_HOME -u XDG_CONFIG_HOME T="$T" C="$C" DELAY="$DELAY" HOME="$C/home" XDG_RUNTIME_DIR="$C/run" USER=owner \
    OMARCHY_PATH="$T/none" OMAMOBILE_FP_RUNNER="$T/none" OMAMOBILE_FIRST_START="$C/first-start" OMAMOBILE_FIRST_PAUSE=1 \
    PATH="$B:/usr/bin:/bin" setsid "${cmd[@]}" </dev/null >>"$C/err" 2>&1 &
}
mark() { [[ -e $C/home/.local/state/omamobile/first-start-opened ]]; }
asked() { [[ $(wc -l <"$C/asked") == "$1" ]]; }
within() { local n=$(($1 * 10)); shift; while ! "$@"; do ((n-- > 0)) || return 1; sleep 0.1; done; }
both() { asked 1 && mark; }

grep -c '^;(o.exec_on_start or o.launch_on_start)("omamobile-onboarding --nudge")$' hypr/phone.lua >/dev/null ||
  fail "phone.lua starts the nudge without uwsm-app"

if [[ -x /usr/bin/uwsm-app ]] && grep -qx 'TIMEOUT=10' /usr/bin/uwsm-app && grep -qx 'LOCK_TIMEOUT=5' /usr/bin/uwsm-app; then
  sed "s/^TIMEOUT=10/TIMEOUT=$((10 / scale))/; s/^LOCK_TIMEOUT=5/LOCK_TIMEOUT=$((5 / scale))/" /usr/bin/uwsm-app >"$B/uwsm-app"; chmod +x "$B/uwsm-app"
  for d in 5 15 40; do case_start "slow$d" $((d / scale)); login; done
  for d in 5 15 40; do
    C=$T/slow$d; DELAY=$((d / scale))
    within $((90 / scale + 12)) both || fail "launcher up after $d s: the questions never came"
  done
  sleep 3
  for d in 5 15 40; do
    C=$T/slow$d; DELAY=$((d / scale)); asked 1 || fail "launcher up after $d s: asked twice"
    : >"$C/answer"; within 5 asked 2 || fail "the second question"   # name, then email
    login
  done
  sleep 3
  for d in 5 15 40; do C=$T/slow$d; asked 2 || fail "launcher up after $d s: back after the answers"; done
  pass "launcher up after 5, 15 and 40 s: the questions come once, and not again after the answers"
else
  echo "skip - first open: no uwsm-app with the limits this knows"
fi

# from here on without uwsm-app's limits
fake uwsm-app 'while [[ $1 != -- ]]; do shift; done; shift; exec "$@"'

case_start closed 0; login; within 8 both || fail "it opens"
kill -HUP "$(tail -n 1 "$C/terms")"; sleep 1; login; sleep 3
asked 1 || fail "put away without an answer: it came back"
pass "put away: it doesn't come back at the next login"

case_start died 0; : >"$C/first-dies"; login
within 15 both || fail "a window that died before it was seen: no second try"
pass "a window that died before it was seen is opened again"

case_start locked 0; : >"$C/locked"; login; within 8 asked 1 || fail "it opens under the lock"
sleep 2; ! mark || fail "under the lock it counted as seen"
rm "$C/locked"; within 5 mark || fail "unlocked: seen"
asked 1 || fail "under the lock: opened twice"
pass "under the lock it isn't seen yet; unlocked it is"

# the start says it is done, and its window comes long after the next try
fake uwsm-app 'while [[ $1 != -- ]]; do shift; done; shift; n=$(ls "$C" | grep -c "^try"); : >"$C/try$n"
((n)) || { ( sleep 13; exec "$@" ) 7>&- & exit 0; }; exec "$@"'
case_start late 0; login; within 25 both || fail "late: it opens"
sleep 5; asked 1 || fail "a late window asked a second time"
[[ $(grep -c window "$C/log") == 2 ]] || fail "the late window was part of this test ($(cat "$C/log"))"
pass "a window that comes late finds the questions open and leaves"
