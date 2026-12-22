#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-osk-guard against fake gsettings and pgrep: it turns the keyboard
# back on only when no screensaver runs, waits out one that does, and leaves
# an enabled keyboard alone.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
F=$t/fakes; mkdir -p "$F"
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$F/$1"; chmod +x "$F/$1"; }
fake gsettings 'case $1 in
  get) cat "$T/osk" ;;
  set) echo "$4" >"$T/osk"; echo set >>"$T/log" ;;
  monitor) echo false >"$T/osk"; printf "screen-keyboard-enabled: false\n" ;;
esac'
# A screensaver "runs" for as many pgrep calls as $T/screensaver says
fake pgrep 'n=$(cat "$T/screensaver" 2>/dev/null || echo 0); ((n > 0)) || exit 1; echo $((n - 1)) >"$T/screensaver"'
fake sleep ':'
guard() { env T="$t" OMAMOBILE_OSK_GUARD_GRACE=0 PATH="$F:/usr/bin:/bin" bash bin/omamobile-osk-guard "$@" >/dev/null; }
state() { : >"$t/log"; echo "$1" >"$t/osk"; echo "$2" >"$t/screensaver"; }

state false 0; guard --once
[[ $(cat "$t/osk") == true ]] || fail "off with no screensaver: turned back on"
state true 0; guard --once
[[ ! -s $t/log ]] || fail "on: left alone"
state false 3; guard --once
[[ $(cat "$t/osk") == true && $(cat "$t/screensaver") == 0 ]] || fail "a running screensaver is waited out"
pass "the keyboard comes back on only once no screensaver runs"

# Watching: the fake monitor turns the keyboard off and reports it; the
# guard turns it back on, and exits non-zero when the monitor ends, so
# systemd restarts it
state true 0
guard && fail "the guard exits non-zero when its monitor ends"
[[ $(cat "$t/osk") == true && $(grep -c set "$t/log") == 1 ]] || fail "a change the monitor reports is checked"
pass "the watch loop restores the keyboard and exits for a restart when the monitor ends"

# Reviving: no squeekboard or tactus process for two looks in a row starts
# omamobile-osk (through hyprctl, as the autostart does); a running keyboard
# or a change under way (omamobile-osk use) is left alone
R=$t/rfakes; mkdir -p "$R" "$t/run"
printf '#!/bin/bash\n[[ -e "$T/kbd" ]]\n' >"$R/pgrep"
printf '#!/bin/bash\necho "$*" >>"$T/hypr"\n' >"$R/hyprctl"
printf '#!/bin/bash\n:\n' >"$R/sleep"
printf '#!/bin/bash\necho true\n' >"$R/gsettings"   # never the host's own a11y setting
chmod +x "$R"/*
revive() { : >"$t/hypr"; env T="$t" XDG_RUNTIME_DIR="$t/run" HYPRLAND_INSTANCE_SIGNATURE=x OMAMOBILE_OSK_POLL=0 \
  PATH="$R:/usr/bin:/bin" bash bin/omamobile-osk-guard --revive-once >/dev/null || true; }
rm -f "$t/kbd" "$t/run/omamobile-osk-switching"; revive
grep -q 'omamobile-osk' "$t/hypr" || fail "a dead keyboard is started again"
touch "$t/kbd"; revive
[[ ! -s $t/hypr ]] || fail "a running keyboard is left alone"
rm -f "$t/kbd"; touch "$t/run/omamobile-osk-switching"; revive
[[ ! -s $t/hypr ]] || fail "a keyboard change under way is left alone"
pass "a keyboard that died is started again, a running or switching one is not"

# The watch loop: while a keyboard runs nothing is started, however long; when
# its process ends a new one is started. A stand-in keyboard, real waitpid.
if command -v waitpid >/dev/null; then
  W=$t/wfakes; mkdir -p "$W"
  # execs: one line per process the guard starts
  printf '#!/bin/bash\necho pgrep >>"$T/execs"\n[[ $* == *squeekboard* ]] && kill -0 "$(cat "$T/kbdpid")" 2>/dev/null && cat "$T/kbdpid"\n' >"$W/pgrep"
  printf '#!/bin/bash\necho sleep >>"$T/execs"\nexec /usr/bin/sleep 0.05\n' >"$W/sleep"
  printf '#!/bin/bash\necho "$*" >>"$T/hypr"\n/usr/bin/sleep 60 </dev/null >/dev/null 2>&1 & echo $! >"$T/kbdpid"\n' >"$W/hyprctl"
  printf '#!/bin/bash\n[[ $1 == monitor ]] && exec /usr/bin/sleep 60\necho true\n' >"$W/gsettings"
  chmod +x "$W"/*
  rm -f "$t/run/omamobile-osk-switching"; : >"$t/hypr"; : >"$t/execs"
  /usr/bin/sleep 60 & kbd=$!; echo "$kbd" >"$t/kbdpid"
  env T="$t" XDG_RUNTIME_DIR="$t/run" HYPRLAND_INSTANCE_SIGNATURE=x PATH="$W:/usr/bin:/bin" \
    setsid bash bin/omamobile-osk-guard >/dev/null 2>&1 & guardpid=$!
  /usr/bin/sleep 1.5
  n=$(wc -l <"$t/execs"); [[ ! -s $t/hypr ]] || fail "a running keyboard is left alone by the loop"
  ((n <= 3)) || fail "the guard starts processes while a keyboard runs ($n in 1.5 s)"
  kill "$kbd"; wait "$kbd" 2>/dev/null || true
  for _ in $(seq 60); do [[ -s $t/hypr ]] && break; /usr/bin/sleep 0.1; done
  /usr/bin/sleep 0.6
  new=$(cat "$t/kbdpid"); kill -- -"$guardpid" 2>/dev/null || true; kill "$new" 2>/dev/null || true
  [[ $(grep -c omamobile-osk "$t/hypr") == 1 ]] || fail "a keyboard that ends is started again, once ($(cat "$t/hypr"))"
  pass "the guard sleeps while a keyboard runs and starts one when it ends"
fi
