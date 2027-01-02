#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-sleepd against stand-ins: a fake clock that only "sleep" moves,
# a fake /sys and /proc, and stubs for systemctl, hyprctl, omarchy-shell,
# ss, busctl and pactl (plus a tripwire stub proving omarchy-toggle-enabled
# is never invoked). "systemctl suspend" counts
# a successful suspend in the fake suspend_stats and moves the clock ten
# minutes on, as a real sleep would.
set -euo pipefail
unset XDG_STATE_HOME
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
F=$t/bin; mkdir -p "$F" "$t/run" "$t/sys/power/suspend_stats" "$t/sys/class/backlight/panel" "$t/proc" "$t/home"
fail() { printf 'not ok - %s\n' "$1" >&2; sed 's/^/# /' "$t/log" "$t/out" >&2 2>/dev/null; exit 1; }
fake() { printf '#!/bin/bash\nT=%q\n%s\n' "$t" "$2" >"$F/$1"; chmod +x "$F/$1"; }

fake sleep 'echo "${1%%.*}" >>"$T/sleeps"; echo $(( $(cat "$T/clock") + ${1%%.*} )) >"$T/clock"
# "the user presses power" at a given time: the watcher gets its signal.
if [[ -f $T/now_at ]] && (( $(cat "$T/clock") >= $(cat "$T/now_at") )); then rm -f "$T/now_at"; kill -USR1 $PPID; fi
# A one-shot real hang that moves no clock: the frozen sleep of a phone that
# is asleep. The "logind" signal arrives 0.3 s later (events in $T/evts).
if [[ -f $T/hang ]]; then
  rm -f "$T/hang"
  ( /usr/bin/sleep 0.3; for e in $(cat "$T/evts"); do printf "{\"type\":\"b\",\"data\":[%s]}\n" "$e" >"$T/evt"; /usr/bin/sleep 0.1; done ) >/dev/null 2>&1 &
  exec /usr/bin/sleep 20
fi
# "a download": this many bytes a second, until a given time.
if [[ -f $T/net_rate ]]; then n=$T/sys/class/net/$(cat "$T/net_if")/statistics/rx_bytes
  echo $(( $(cat "$n") + ${1%%.*} * $(cat "$T/net_rate") )) >"$n"; (( $(cat "$T/clock") < $(cat "$T/net_end") )) || rm "$T/net_rate"; fi
# "the panel finishes powering off" at a given time.
if [[ -f $T/off_at ]] && (( $(cat "$T/clock") >= $(cat "$T/off_at") )); then rm -f "$T/off_at"; echo 4 >"$T/sys/class/backlight/panel/bl_power"; fi
# "the screen lights up" at a given time; "the inhibitor is released" at a given time.
if [[ -f $T/lit_at ]] && (( $(cat "$T/clock") >= $(cat "$T/lit_at") )); then rm -f "$T/lit_at"; echo 0 >"$T/sys/class/backlight/panel/bl_power"; echo true >"$T/dpms"; fi
if [[ -f $T/release_at ]] && (( $(cat "$T/clock") >= $(cat "$T/release_at") )); then rm -f "$T/release_at" "$T"/inh/*; : >"$T/inhibitors"; fi
# "the agent is done" at a given time.
if [[ -f $T/done_at ]] && (( $(cat "$T/clock") >= $(cat "$T/done_at") )); then rm -f "$T/done_at" "$T"/run/omamobile-hold/*; fi
# "the last SSH connection closes" at a given time.
if [[ -f $T/ssh_end ]] && (( $(cat "$T/clock") >= $(cat "$T/ssh_end") )); then rm -f "$T/ssh_end" "$T/proc/net/tcp"; : >"$T/ssh"; fi
# "a sleep logind never announced ends" at a given time (a raw freeze, as a sleep series does it): the
# count of completed suspends goes up and the wake reason is set, with no signal to the watcher.
if [[ -f $T/woke_at ]] && (( $(cat "$T/clock") >= $(cat "$T/woke_at") )); then rm -f "$T/woke_at"
  echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"; cat "$T/wake_irq" >"$T/sys/power/pm_wakeup_irq"; fi'
# Tripwire: enabled() must check the toggle file directly in bash without forking.
fake omarchy-toggle-enabled 'echo x >>"$T/togglecalls"; exit 99'
TOGGLE=$t/home/.local/state/omarchy/toggles/omamobile-sleep
fake omarchy-hw-display 'echo panel'
fake hyprctl '[[ $1 == monitors ]] && printf "[{\"dpmsStatus\": %s}]\n" "$(cat "$T/dpms")"'
fake omarchy-shell '[[ "$*" == "lock status" ]] && echo x >>"$T/lockcalls" && printf "{\"locked\":true,\"secure\":%s}\n" "$(cat "$T/secure")"
[[ "$*" == "lock dark" ]] && echo "omarchy-shell lock dark at $(cat "$T/clock")" >>"$T/log"
true'
fake ss 'cat "$T/ssh"'
fake busctl '# the resume listener (busctl wait): a FIFO stands in for the logind signals; none: it fails and the poll carries on
if [[ " $* " == *" wait "* ]]; then echo "$*" >"$T/wait-args"; [[ -p $T/evt ]] || exit 1; exec cat "$T/evt"; fi
printf "{\"type\":\"a(ssssuu)\",\"data\":[[%s]]}\n" "$(cat "$T/inhibitors")"'
fake pactl 'cat "$T/sinks"
# "the music stops" (or pauses between two tracks) as seen by successive checks: one line of $T/sinkseq each
if [[ -s $T/sinkseq ]]; then printf "50\ta\tPipeWire\ts16le\t%s\n" "$(sed -n 1p "$T/sinkseq")" >"$T/sinks"; sed -i 1d "$T/sinkseq"; fi'
# As the real one: -x never matches a name longer than 15 characters (the kernel cuts them); -P is the real one.
fake pgrep 'case $1 in
  -x) ((${#2} <= 15)) && grep -qx -- "$2" "$T/comms" ;;
  -f) grep -qE -- "$2" "$T/cmdlines" ;;
  *) exec /usr/bin/pgrep "$@" ;;
esac'
fake omamobile-keys 'echo "omamobile-keys $* at $(cat "$T/clock")" >>"$T/log"'
fake systemctl '[[ $* == *timers* || $* == *WakeSystem* ]] || echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
case "$*" in
  suspend)
    echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"
    cat "$T/wake_irq" 2>/dev/null >"$T/sys/power/pm_wakeup_irq" || echo 145 >"$T/sys/power/pm_wakeup_irq"
    echo $(( $(cat "$T/clock") + 600 )) >"$T/clock"
    [[ -f $T/on_resume ]] && bash "$T/on_resume"
    exit 0 ;;
  "--user --quiet is-active omamobile-sleepd.service") [[ -f $T/active ]] ;;
  "--user list-timers"*) cat "$T/timers" 2>/dev/null ;;
  "--user show -p WakeSystem --value -- wakes.timer") echo yes ;;
  "--user show -p WakeSystem"*) echo no ;;
esac'

# A screen-off, locked phone with nothing holding it awake.
reset() {
  : >"$t/log"; echo 1000 >"$t/clock"; mkdir -p "${TOGGLE%/*}"; touch "$TOGGLE"
  echo 4 >"$t/sys/class/backlight/panel/bl_power"; echo false >"$t/dpms"; echo true >"$t/secure"
  : >"$t/ssh"; : >"$t/inhibitors"
  printf '50\talsa_output.aoc\tPipeWire\ts16le 2ch 48000Hz\tSUSPENDED\n' >"$t/sinks"
  echo 0 >"$t/sys/power/suspend_stats/success"; echo 0 >"$t/sys/power/suspend_stats/fail"
  printf ' 145:          3          0  s2mpg12-pmic   0 Edge      rtc-alarm0\n' >"$t/proc/interrupts"
  printf ' 111:         76          1  gpa10   0 Edge      KEY_POWER\n' >>"$t/proc/interrupts"
  printf ' 59:         12          0  gpa4   0 Edge      Power\n' >>"$t/proc/interrupts"
  printf ' 112:          4          0  spmi-arb-irq 0x800 Edge      pm8941_pwrkey\n' >>"$t/proc/interrupts"
  rm -f "$t/wake_irq" "$t/sys/power/pm_wakeup_irq" "$t/on_resume" "$t/now_at" "$t/off_at" "$t/lit_at" "$t/release_at" "$t/woke_at" "$t/active" "$t/home/.local/state/omarchy/indicators/stay-awake"
  : >"$t/lockcalls"; : >"$t/togglecalls"; : >"$t/sleeps"; : >"$t/comms"; : >"$t/cmdlines"; rm -f "$t/sinkseq" "$t/ssh_end"; rm -rf "$t/proc/net" "$t/inh"; mkdir "$t/inh"
}
tcp() { mkdir -p "$t/proc/net"; printf '  sl  local_address rem_address   st tx_queue\n   0: 0100007F:%s 0200A8C0:C822 %s 00000000:00000000\n' "$1" "$2" >"$t/proc/net/tcp"; }
# Watch until the fake clock reaches 1000 + $1.
watch() {
  env HOME="$t/home" PATH="$F:$PATH" XDG_RUNTIME_DIR="$t/run" OMAMOBILE_SLEEP_SYSFS="$t/sys" OMAMOBILE_SLEEP_PROCFS="$t/proc" \
    OMAMOBILE_SLEEP_CLOCK="$t/clock" OMAMOBILE_SLEEP_INHIBIT_DIR="$t/inh" OMAMOBILE_SLEEPD_STOP_AT=$((1000 + $1)) "${@:2}" \
    bash "$here/bin/omamobile-sleepd" >"$t/out" 2>&1
}
sleepd() {
  env HOME="$t/home" PATH="$F:$PATH" XDG_RUNTIME_DIR="$t/run" OMAMOBILE_SLEEP_SYSFS="$t/sys" OMAMOBILE_SLEEP_PROCFS="$t/proc" \
    OMAMOBILE_SLEEP_CLOCK="$t/clock" bash "$here/bin/omamobile-sleepd" "$@"
}
suspends() { grep -c '^systemctl suspend' "$t/log" || true; }
first_at() { sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 1p; }

reset; watch 100
[[ $(suspends) -ge 1 ]] || fail "screen off and locked: it sleeps"
at=$(first_at); ((at >= 1030 && at <= 1034)) || fail "the first sleep comes 30 s after the screen went off (at $at)"
grep -c 'sleeping (screen off and locked for 30 s)' "$t/out" >/dev/null || fail "the sleep is logged with its cause"
[[ $(sed -n 1p "$t/log") == "omarchy-shell lock dark at $at" && $(sed -n 2p "$t/log") == "systemctl suspend at $at" ]] \
  || fail "the lock hears the screen is dark (back to its glance) just before the suspend"
reset; watch 100 OMAMOBILE_SLEEP_AFTER_OFF=12
at=$(first_at); ((at >= 1012 && at <= 1016)) || fail "OMAMOBILE_SLEEP_AFTER_OFF sets the wait (at $at)"
reset; watch 100 OMAMOBILE_SLEEP_AFTER_OFF=0
at=$(first_at); ((at >= 1005 && at <= 1009)) || fail "the wait is never under 5 s (at $at)"
echo "ok - sleepd: sleeps once the screen has been off behind a secure lock for OMAMOBILE_SLEEP_AFTER_OFF"

# Each refusal on its own: no "systemctl suspend" in 200 s, and one log line.
refused() { # NAME SETUP...
  reset; eval "$2"; watch 200
  [[ $(suspends) == 0 ]] || fail "$1: no sleep"
}
refused "the toggle is off" 'rm -f "$TOGGLE"'
[[ $(grep -c 'not sleeping: the omamobile-sleep toggle is off' "$t/out") == 1 ]] || fail "toggle off behind a dark secure lock: logged once (7t-sleeps-when-locked)"
[[ ! -s $t/togglecalls ]] || fail "toggle off: omarchy-toggle-enabled must never be forked"
[[ $(grep -c '^60$' "$t/sleeps") -ge 3 && $(wc -l <"$t/sleeps") -le 5 ]] || fail "toggle off: expected 60 s idle polls (got: $(tr '\n' ' ' <"$t/sleeps"))"
# Custom OMAMOBILE_SLEEP_OFF_POLL and OMAMOBILE_SLEEP_TOGGLE work cleanly; a dark screen asks hyprctl once at most
# (another screen may be lit), not on every poll.
reset; rm -f "$TOGGLE"; : >"$t/hcalls"
fake hyprctl 'echo x >>"$T/hcalls"; [[ $1 == monitors ]] && printf "[{\"dpmsStatus\": %s}]\n" "$(cat "$T/dpms")"'
watch 100 OMAMOBILE_SLEEP_OFF_POLL=25 OMAMOBILE_SLEEP_TOGGLE="$t/custom-toggle"
[[ $(suspends) == 0 && ! -s $t/togglecalls && $(wc -l <"$t/hcalls") -le 1 ]] || fail "toggle off dark: no suspend, no toggle fork, hyprctl once at most"
[[ $(grep -c '^25$' "$t/sleeps") == 4 ]] || fail "OMAMOBILE_SLEEP_OFF_POLL=25 not honored (got: $(tr '\n' ' ' <"$t/sleeps"))"
# When custom toggle exists, it sleeps as normal without forking omarchy-toggle-enabled.
reset; rm -f "$TOGGLE"; touch "$t/custom-toggle"
watch 100 OMAMOBILE_SLEEP_TOGGLE="$t/custom-toggle"
[[ $(suspends) -ge 1 && ! -s $t/togglecalls ]] || fail "OMAMOBILE_SLEEP_TOGGLE enabled: sleeps without forking omarchy-toggle-enabled"
rm -f "$t/custom-toggle"
fake hyprctl '[[ $1 == monitors ]] && printf "[{\"dpmsStatus\": %s}]\n" "$(cat "$T/dpms")"'
refused "the screen is on" 'echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo true >"$t/dpms"'
refused "the lock isn't secure" 'echo false >"$t/secure"'
[[ $(grep -c "not sleeping: the lock isn't secure" "$t/out") == 1 ]] || fail "dark but not locked: logged once"
refused "an SSH session is open" 'echo "0 0 172.16.42.1:22 172.16.42.2:51234" >"$t/ssh"'
[[ $(grep -c 'not sleeping: an SSH session is open' "$t/out") == 1 ]] || fail "a refusal is logged once, not at every poll"
refused "ss can't answer" 'fake ss "exit 1"'
fake ss 'cat "$T/ssh"'
refused "a block sleep inhibitor" 'echo "[\"sleep\",\"Omamobile GNSS\",\"A location session is running\",\"block\",0,77]" >"$t/inhibitors"'
grep -c 'not sleeping: a sleep inhibitor is held (Omamobile GNSS)' "$t/out" >/dev/null || fail "the inhibitor's holder is named"
refused "a block shutdown:sleep inhibitor" 'echo "[\"shutdown:sleep\",\"x\",\"y\",\"block\",0,77]" >"$t/inhibitors"'
refused "a RUNNING sink" 'printf "50\talsa_output.aoc\tPipeWire\ts16le 2ch 48000Hz\tRUNNING\n" >"$t/sinks"'
grep -c 'not sleeping: audio is playing (alsa_output.aoc)' "$t/out" >/dev/null || fail "the playing sink is named"
refused "pacman runs" 'echo pacman >"$t/comms"'
grep -c 'not sleeping: an update is running (pacman)' "$t/out" >/dev/null || fail "the package transaction is named"
refused "an omamobile update runs" 'echo "/usr/bin/python3 /usr/bin/omamobile-update -y" >"$t/cmdlines"'
refused "the SM8150 updater checks the new boot" 'echo "/bin/bash /usr/bin/omamobile-sm8150-update verify" >"$t/cmdlines"'
reset; echo 'bash -c grep omamobile-update /var/log/pacman.log' >"$t/cmdlines"; echo omamobile-updat >"$t/comms"; watch 60
[[ $(suspends) -ge 1 ]] || fail "a shell that only mentions the updater doesn't stop sleep"
refused "Stay awake" 'mkdir -p "$t/home/.local/state/omarchy/indicators"; touch "$t/home/.local/state/omarchy/indicators/stay-awake"'
# The cable, only where the phone's package asks for it; at a charge limit the input is off and reads offline.
psy() { mkdir -p "$t/sys/class/power_supply/$1"; echo "$2" >"$t/sys/class/power_supply/$1/type"; echo "$3" >"$t/sys/class/power_supply/$1/online"; }
mkdir -p "$t/run"
reset; psy charger USB 1; psy gauge Battery 1; watch 200 OMAMOBILE_SLEEP_CABLE=awake XDG_RUNTIME_DIR="$t/run"
[[ $(suspends) == 0 ]] || fail "the cable is in: no sleep"
[[ $(grep -c 'not sleeping: the cable is in' "$t/out") == 1 ]] || fail "the cable is named, once"
reset; watch 60 OMAMOBILE_SLEEP_CABLE= XDG_RUNTIME_DIR="$t/run"; [[ $(suspends) -ge 1 ]] || fail "other phones sleep with the cable in"
reset; touch "$t/run/omamobile-sleep-on-cable"; watch 60 OMAMOBILE_SLEEP_CABLE=awake XDG_RUNTIME_DIR="$t/run"
[[ $(suspends) -ge 1 ]] || fail "a test can ask for sleep with the cable in"
rm "$t/run/omamobile-sleep-on-cable"
reset; psy charger USB 0; watch 60 OMAMOBILE_SLEEP_CABLE=awake XDG_RUNTIME_DIR="$t/run"
[[ $(suspends) -ge 1 ]] || fail "no cable, or the input off at a charge limit: it sleeps"
rm -rf "$t/sys/class/power_supply"
# An alarm within 2 minutes; a later one, or a timer that wouldn't wake the phone, doesn't hold it.
timer() { printf '[{"next":0,"unit":"never.timer"},{"next":%s000000,"unit":"%s"}]\n' "$1" "$2" >"$t/timers"; }
reset; timer 1140 wakes.timer; watch 138; [[ $(suspends) == 0 ]] || fail "an alarm due in 110 s: no sleep"
[[ $(grep -c 'not sleeping: an alarm is due soon (wakes.timer)' "$t/out") == 1 ]] || fail "the alarm is named, once"
for w in "1900 wakes.timer" "1100 other.timer" "900 wakes.timer"; do
  reset; timer $w; watch 60; [[ $(suspends) -ge 1 ]] || fail "timer $w doesn't hold it"
done
rm "$t/timers"
# A download over Wi-Fi holds it until it ends; background traffic, the USB link and a virtual interface don't.
net() { mkdir -p "$t/sys/class/net/$1/statistics"; [[ $1 == ts0 ]] || mkdir -p "$t/sys/class/net/$1/device"
  echo 5000000000 >"$t/sys/class/net/$1/statistics/rx_bytes"; echo 7 >"$t/sys/class/net/$1/statistics/tx_bytes"; echo "$1" >"$t/net_if"; echo "$2" >"$t/net_rate"; echo "$3" >"$t/net_end"; }
reset; net wlan0 400000 1200; watch 300
at=$(first_at); [[ -n $at ]] && ((at >= 1200 && at <= 1266)) || fail "a download holds it, its end lets it sleep (at ${at:-never})"
[[ $(grep -c 'not sleeping: a download or upload is running' "$t/out") == 1 ]] || fail "the download is named, once"
for w in "wlan0 20000" "usb0 400000" "ts0 400000"; do
  reset; net $w 1200; watch 60; [[ $(suspends) -ge 1 ]] || fail "traffic $w doesn't hold it"
done
rm -rf "$t/sys/class/net" "$t"/net_*
echo "ok - sleepd: never with the toggle off, the screen on, an insecure lock, SSH, an inhibitor, media, Stay awake, the cable, an alarm soon or a download"

# A refusal that holds (the 9a's modem keeps its inhibitor for the whole boot): checked again every
# OMAMOBILE_SLEEP_RECHECK seconds (30), with only the backlight and suspend_stats read by the 2 s polls between. The
# shell is asked for the lock's state at each full check, so those asks are counted.
inh='["sleep","Omamobile modem","The modem is up","block",0,77]'
reset; echo "$inh" >"$t/inhibitors"; watch 330
[[ $(suspends) == 0 ]] || fail "held: no sleep while the inhibitor is held"
n=$(grep -c . "$t/lockcalls" || true)
((n <= 40)) || fail "held: the shell was asked about the lock $n times in 330 s (at most 40 with a check every 30 s)"
[[ $(grep -c 'not sleeping: a sleep inhibitor is held' "$t/out") == 1 ]] || fail "held: the refusal is logged once"
# Released between checks: it sleeps at the next one
reset; echo "$inh" >"$t/inhibitors"; echo 1200 >"$t/release_at"; watch 300
at=$(first_at); [[ -n $at ]] && ((at >= 1200 && at <= 1234)) || fail "held: a released inhibitor lets it sleep within 30 s (at ${at:-never})"
# With logind's directory to watch, a release is seen at the next poll: a wake whose job took 20 s goes back to sleep
# right after it, not at the full check 35 s after the resume (heartbeat-resleep).
reset; echo "$inh" >"$t/inhibitors"; : >"$t/inh/7"; echo 1052 >"$t/release_at"; watch 100
at=$(first_at); [[ -n $at ]] && ((at >= 1052 && at <= 1056)) || fail "held: a released inhibitor is seen within a poll (at ${at:-never})"
# SSH: the phone stays up for 30 s after the last connection closed, and no longer; closed and reopened is one stay.
reset; echo "0 0 a:22 b:5" >"$t/ssh"; tcp 0016 01; echo 1080 >"$t/ssh_end"; watch 150
at=$(first_at); [[ -n $at ]] && ((at >= 1108 && at <= 1114)) || fail "ssh: sleeps 30 s after the last connection closed (at ${at:-never})"
reset; tcp 0016 01; echo 1028 >"$t/ssh_end"; watch 100
at=$(first_at); [[ -n $at ]] && ((at >= 1056 && at <= 1062)) || fail "ssh: a command that ended just before the deadline holds it 30 s (at ${at:-never})"
reset; tcp 0016 06; watch 60; at=$(first_at); [[ -n $at ]] && ((at <= 1034)) || fail "ssh: a closing connection (TIME_WAIT) doesn't hold it"
reset; tcp C822 01; watch 60; at=$(first_at); [[ -n $at ]] && ((at <= 1034)) || fail "ssh: an outgoing connection doesn't hold it"
echo "ok - sleepd: a released inhibitor and the end of SSH are seen at the next poll; SSH lingers 30 s"
# Audio: a gap between two tracks isn't the end; 15 s of quiet is.
reset; printf '50\ta\tPipeWire\ts16le\tRUNNING\n' >"$t/sinks"; printf '%s\n' IDLE RUNNING RUNNING SUSPENDED >"$t/sinkseq"; watch 300
at=$(first_at); [[ -n $at ]] || fail "audio: sleeps once it has stopped"
[[ $(suspends) -ge 1 ]] && ((at >= 1100)) || fail "audio: no sleep in the gap between two tracks (at $at)"
reset; printf '50\ta\tPipeWire\ts16le\tRUNNING\n' >"$t/sinks"; echo SUSPENDED >"$t/sinkseq"; watch 200
at=$(first_at); [[ -n $at ]] && ((at >= 1075 && at <= 1082)) || fail "audio: sleeps 15 s after the check that found it quiet (at ${at:-never})"
echo "ok - sleepd: a gap between two tracks isn't the end of the music"
# The screen lit and dark again between checks: seen at the next poll, and the wait after the screen goes off starts again
reset; echo "$inh" >"$t/inhibitors"; echo 1100 >"$t/lit_at"; echo 1110 >"$t/off_at"; watch 200
[[ $(grep -c 'not sleeping: a sleep inhibitor is held' "$t/out") == 2 ]] || fail "held: a lit screen between checks is seen ($(grep -c 'not sleeping' "$t/out") refusals logged)"
# A power-key wake between checks from a sleep logind didn't announce (no signal, only suspend_stats):
# the PIN pad is lit at the next poll, not at the next full check
reset; echo "$inh" >"$t/inhibitors"; echo 111 >"$t/wake_irq"; echo 1040 >"$t/woke_at"; watch 100
at=$(sed -n 's/^omamobile-keys wake at //p' "$t/log" | sed -n 1p)
[[ -n $at ]] && ((at >= 1040 && at <= 1044)) || fail "held: a power-key wake after an unannounced sleep lights the PIN pad at the next poll (at ${at:-never})"
grep -c 'resumed, woken by IRQ 111' "$t/out" >/dev/null || fail "held: the unannounced resume is logged"
# No panel to read the backlight from: every poll is a full one, as before
reset; echo "$inh" >"$t/inhibitors"; fake omarchy-hw-display 'true'; watch 120
n=$(grep -c . "$t/lockcalls" || true); ((n >= 60)) || fail "held: with no panel known every poll checks in full ($n asks in 120 s)"
fake omarchy-hw-display 'echo panel'
echo "ok - sleepd: a refusal that holds is checked again every 30 s, the polls between only sleep; a release, a lit screen or an unannounced resume is still seen"

# Delay-mode inhibitors (NetworkManager, the lock) and idle sinks don't count.
reset
echo '["sleep","NetworkManager","NetworkManager needs to turn off networks","delay",0,1014],["sleep","Omarchy","Lock screen before suspend","delay",1000,1184]' >"$t/inhibitors"
printf '50\ta\tPipeWire\ts16le 2ch 48000Hz\tIDLE\n51\tb\tPipeWire\ts16le 2ch 48000Hz\tSUSPENDED\n' >"$t/sinks"
watch 100
[[ $(suspends) -ge 1 ]] || fail "delay inhibitors and idle sinks don't stop sleep"
# The screen read from Hyprland alone (bl_power 0, DPMS off), as on tegu.
reset; echo 0 >"$t/sys/class/backlight/panel/bl_power"; watch 100
[[ $(suspends) -ge 1 ]] || fail "DPMS off counts as screen off"
# An unanswered Hyprland reads as a lit screen.
reset; echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo garbage >"$t/dpms"; watch 100
[[ $(suspends) == 0 ]] || fail "an unreadable screen state never sleeps"
echo "ok - sleepd: delay inhibitors, idle sinks and DPMS-only screens; an unknown screen state stays awake"

# A dark resume (the RTC): back to sleep after the grace, not after 30 s.
reset; watch 700
[[ $(suspends) -ge 2 ]] || fail "a dark resume sleeps again"
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p)
first=$(first_at)
((second - (first + 600) >= 5 && second - (first + 600) <= 8)) || fail "the second sleep comes 5 s after the resume (resumed at $((first + 600)), slept at $second)"
grep -c 'resumed, woken by IRQ 145: 3 0 s2mpg12-pmic 0 Edge rtc-alarm0' "$t/out" >/dev/null || fail "the wake IRQ is logged by name"
grep -c 'sleeping (dark resume, 5 s grace)' "$t/out" >/dev/null || fail "the second sleep is logged as a dark resume"
# A wake by the Wi-Fi (the Saga's PCIe PME): back to sleep after the network grace (30 s), not 5 s.
reset; printf ' 216:          1          0  GICv3 181 Level     PCIe PME, aerdrv, PCIe bwctrl\n' >>"$t/proc/interrupts"
echo 216 >"$t/wake_irq"; watch 700
[[ $(suspends) -ge 2 ]] || fail "a network wake sleeps again"
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p)
first=$(first_at)
((second - (first + 600) >= 30 && second - (first + 600) <= 33)) || fail "the sleep after a network wake comes 30 s after the resume (resumed at $((first + 600)), slept at $second)"
grep -c 'sleeping (network wake, 30 s grace)' "$t/out" >/dev/null || fail "the sleep after a network wake is logged with its grace"
grep -c '^omamobile-keys' "$t/log" >/dev/null && fail "a network wake doesn't light the screen"
reset; printf ' 216:          1          0  GICv3 181 Level     PCIe PME, aerdrv, PCIe bwctrl\n' >>"$t/proc/interrupts"
echo 216 >"$t/wake_irq"; watch 700 OMAMOBILE_SLEEP_NET_GRACE=12
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p)
first=$(first_at)
((second - (first + 600) >= 12 && second - (first + 600) <= 15)) || fail "OMAMOBILE_SLEEP_NET_GRACE sets the network grace (slept at $second)"
# Bluetooth's wake line on the Pixels is called host_wake (hci_bcm): not Wi-Fi, the short grace.
reset; printf ' 217:          1          0  gpa6   6 Edge      host_wake\n' >>"$t/proc/interrupts"
echo 217 >"$t/wake_irq"; watch 700
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p)
first=$(first_at)
((second - (first + 600) >= 5 && second - (first + 600) <= 8)) || fail "a Bluetooth wake keeps the 5 s grace (resumed at $((first + 600)), slept at $second)"
# A power-key wake lights the screen: no sleep after it.
reset; printf 'echo 0 >"%s"; echo true >"%s"\n' "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"; watch 700
[[ $(suspends) == 1 ]] || fail "a wake that lit the screen stays awake"
grep -c '^omamobile-keys' "$t/log" >/dev/null && fail "an RTC wake doesn't light the screen"
# Power woke it: Hyprland never sees that press, so sleepd lights the PIN pad.
reset; echo 111 >"$t/wake_irq"; printf 'echo 0 >"%s"; echo true >"%s"\n' "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"; watch 700
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "a power-key wake asks omamobile-keys to light the PIN pad"
grep -c 'a power-key wake: lighting the lock screen' "$t/out" >/dev/null || fail "the power-key wake is logged"
# A folded Pixel Fold: the inner panel's backlight reads off and its monitor
# is disabled (keeping dpmsStatus true); the cover, on simpledrm, has no
# backlight. The cover's DPMS decides.
fold() {
  mkdir -p "$t/sys/class/drm/card0-Unknown-1" "$t/sys/class/drm/card1-DSI-1"
  echo connected >"$t/sys/class/drm/card0-Unknown-1/status"; echo connected >"$t/sys/class/drm/card1-DSI-1/status"
  fake hyprctl '[[ $1 == monitors ]] && printf "[{\"name\":\"DSI-1\",\"dpmsStatus\":true,\"disabled\":true},{\"name\":\"Unknown-1\",\"dpmsStatus\":%s,\"disabled\":false}]\n" "$(cat "$T/dpms")"'
}
unfold() {
  rm -rf "$t/sys/class/drm"
  fake hyprctl '[[ $1 == monitors ]] && printf "[{\"dpmsStatus\": %s}]\n" "$(cat "$T/dpms")"'
}
reset; fold; echo true >"$t/dpms"; watch 200
[[ $(suspends) == 0 ]] || fail "folded, the lit cover keeps it awake although the inner backlight reads off"
reset; fold; watch 100
[[ $(suspends) -ge 1 ]] || fail "folded, the cover off: it sleeps"
reset; fold; echo 111 >"$t/wake_irq"; printf 'echo true >"%s"\n' "$t/dpms" >"$t/on_resume"; watch 700
[[ $(suspends) == 1 ]] || fail "folded, a Power wake that lit the cover stays awake"
unfold
echo "ok - sleepd: on a folded Fold the cover's DPMS decides, not the inner panel's backlight"
# The Pixel 9a's device tree labels the key "Power", not KEY_POWER.
reset; echo 59 >"$t/wake_irq"; printf 'echo 0 >"%s"; echo true >"%s"\n' "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"; watch 700
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "a power-key wake labelled Power (the 9a) lights the PIN pad"
# Qualcomm PON (OnePlus 7/7T, SM8150): the key's IRQ is pm8941_pwrkey.
reset; echo 112 >"$t/wake_irq"; printf 'echo 0 >"%s"; echo true >"%s"\n' "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"; watch 700
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "a Qualcomm pm8941_pwrkey wake lights the PIN pad"
# A MediaTek PMIC (mt6358-irq) chains mtk-pmic-keys and mt6397-rtc under one
# parent wake IRQ: a wake that incremented mtk-pmic-keys lights the PIN pad,
# while an RTC wake on the same parent IRQ stays dark.
mtk_irqs() {
  printf ' 160:         80          0  mt-eint     144 Level     mt6358-irq\n' >"$t/proc/interrupts"
  printf ' 186:          0          0  mt6358-irq   64 Edge      mt6397-rtc\n' >>"$t/proc/interrupts"
  printf ' 187:         %d          0  mt6358-irq   48 Edge      mtk-pmic-keys\n' "$1" >>"$t/proc/interrupts"
}
reset; mtk_irqs 8; echo 160 >"$t/wake_irq"
printf 'sed -i "s/ 187: *8 / 187:          9 /" "%s"; echo 0 >"%s"; echo true >"%s"\n' "$t/proc/interrupts" "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"
watch 700
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "a chained mt6358-irq wake with mtk-pmic-keys incremented lights the PIN pad"
reset; mtk_irqs 8; echo 160 >"$t/wake_irq"; watch 700
grep -c '^omamobile-keys' "$t/log" >/dev/null && fail "a chained mt6358-irq wake without mtk-pmic-keys (e.g. RTC) stays dark"
[[ $(suspends) -ge 2 ]] || fail "a dark mt6358-irq wake sleeps again after the grace"
# If mtk-pmic-keys rises right before request() suspends (e.g. a power press
# during the refusal checks), request() refreshes the baseline so a later
# unchanged mt6358-irq (RTC) wake still stays dark.
reset; mtk_irqs 8; echo 160 >"$t/wake_irq"
fake ss 'sed -i "s/ 187: *8 / 187:          9 /" "$T/proc/interrupts"; cat "$T/ssh"'
watch 700
fake ss 'cat "$T/ssh"'
grep -c '^omamobile-keys' "$t/log" >/dev/null && fail "an mtk-pmic-keys rise before request() does not make a later RTC mt6358-irq wake light the PIN pad"
[[ $(suspends) -ge 2 ]] || fail "an RTC mt6358-irq wake after an awake power press still sleeps again"
# A failed suspend is logged and retried no sooner than 30 s later.
reset
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
[[ $1 == suspend ]] && { echo $(( $(cat "$T/sys/power/suspend_stats/fail") + 1 )) >"$T/sys/power/suspend_stats/fail"; echo 0000:01:00.0 >"$T/sys/power/suspend_stats/last_failed_dev"; }
exit 0'
watch 100
grep -c 'the suspend failed (last failed device: 0000:01:00.0)' "$t/out" >/dev/null || fail "a failed suspend is logged with its device"
mapfile -t ats < <(sed -n 's/^systemctl suspend at //p' "$t/log")
((${#ats[@]} >= 2 && ats[1] - ats[0] >= 30)) || fail "a failed request is retried after 30 s, not at every poll (${ats[*]})"
echo "ok - sleepd: dark resumes sleep again after the grace (longer after a network wake), power-key wakes stay awake, failures are retried slowly"

# (the failure test above left a failing systemctl: put the real stand-in back)
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
case "$*" in
  suspend)
    echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"
    cat "$T/wake_irq" 2>/dev/null >"$T/sys/power/pm_wakeup_irq" || echo 145 >"$T/sys/power/pm_wakeup_irq"
    echo $(( $(cat "$T/clock") + 600 )) >"$T/clock"
    [[ -f $T/on_resume ]] && bash "$T/on_resume"
    exit 0 ;;
  "--user --quiet is-active omamobile-sleepd.service") [[ -f $T/active ]] ;;
esac'
# A radio wake (the SM8150 modem's GLINK edge, an incoming call or SMS): no wake IRQ is recorded, the edge's
# wakeup_active_count rises, and the phone holds OMAMOBILE_SLEEP_RADIO_HOLD (30 s) before sleeping again, not the 5 s grace.
E=$t/sys/class/remoteproc/remoteproc1/4080000.remoteproc:glink-edge/power
radio_edge() { mkdir -p "$E"; echo "$1" >"$E/wakeup"; echo 3 >"$E/wakeup_active_count"; }
reset; radio_edge enabled; printf 'rm -f "%s"; echo $(( $(cat "%s") + 1 )) >"%s"\n' "$t/sys/power/pm_wakeup_irq" "$E/wakeup_active_count" "$E/wakeup_active_count" >"$t/on_resume"
watch 700
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p); first=$(first_at)
[[ -n $second ]] || fail "a radio wake sleeps again after its hold"
((second - (first + 600) >= 30 && second - (first + 600) <= 34)) || fail "a radio wake holds 30 s (resumed at $((first + 600)), slept at $second)"
grep -c 'a radio wake (modem): holding 30 s' "$t/out" >/dev/null || fail "the radio wake is logged"
grep -c 'sleeping (radio wake, 30 s hold)' "$t/out" >/dev/null || fail "the sleep after it names the radio hold"
# Same edge, count unchanged (an RTC wake): the 5 s grace as before.
reset; radio_edge enabled; watch 700
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p); first=$(first_at)
((second - (first + 600) <= 8)) || fail "an RTC wake with a quiet radio edge keeps the 5 s grace (slept at $second)"
# An edge that is not a wakeup source (the ADSP's, disabled) doesn't count, even if its count moves.
reset; radio_edge disabled; printf 'echo $(( $(cat "%s") + 1 )) >"%s"\n' "$E/wakeup_active_count" "$E/wakeup_active_count" >"$t/on_resume"; watch 700
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p); first=$(first_at)
((second - (first + 600) <= 8)) || fail "a disabled edge's count is ignored (slept at $second)"
# The hold is configurable.
reset; radio_edge enabled; printf 'rm -f "%s"; echo $(( $(cat "%s") + 1 )) >"%s"\n' "$t/sys/power/pm_wakeup_irq" "$E/wakeup_active_count" "$E/wakeup_active_count" >"$t/on_resume"
watch 700 OMAMOBILE_SLEEP_RADIO_HOLD=60
second=$(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p); first=$(first_at)
((second - (first + 600) >= 60 && second - (first + 600) <= 64)) || fail "OMAMOBILE_SLEEP_RADIO_HOLD sets the hold (slept at $second)"
rm -rf "$t/sys/class/remoteproc"
echo "ok - sleepd: a radio (modem) wake holds 30 s for a call or SMS; RTC wakes and disabled edges keep the grace"

# The power key: "now" ends the 30 s wait: asleep about 5 s after the screen went off, the time it takes to see a download.
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
case "$*" in
  suspend) echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"; echo $(( $(cat "$T/clock") + 600 )) >"$T/clock" ;;
  "--user --quiet is-active omamobile-sleepd.service") [[ -f $T/active ]] ;;
esac'
reset; echo 1004 >"$t/now_at"; watch 20
at=$(first_at); [[ -n $at ]] && ((at >= 1004 && at <= 1008)) || fail "a power-key request sleeps within about 2 s (at ${at:-never})"
grep -c 'sleeping (power key)' "$t/out" >/dev/null || fail "the power-key sleep is logged as such"
# A request that comes while the panel still reads lit is kept a few seconds.
reset; echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo true >"$t/dpms"; echo 1004 >"$t/now_at"; echo 1008 >"$t/off_at"; watch 25
at=$(first_at); [[ -n $at ]] && ((at >= 1013 && at <= 1017)) || fail "a power-key request survives a panel still powering off (at ${at:-never})"
# A power-key request still waits for the inhibitors.
reset; echo "0 0 172.16.42.1:22 172.16.42.2:51234" >"$t/ssh"; echo 1004 >"$t/now_at"; watch 60
[[ $(suspends) == 0 ]] || fail "a power-key request with SSH open: no sleep"

# The power key during a download (400 kB/s until 1200): it stays awake until the download ends.
reset; echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo true >"$t/dpms"; echo 1004 >"$t/now_at"; echo 1004 >"$t/off_at"
net wlan0 400000 1200; watch 300; at=$(first_at)
[[ -n $at ]] && ((at >= 1200)) || fail "the power key doesn't cut a download off (slept at ${at:-never})"
rm -rf "$t/sys/class/net" "$t"/net_*

# "now" from the key handler: nothing with the toggle off; a signal to the
# watcher when it runs; one checked attempt of its own when it doesn't.
reset; rm -f "$TOGGLE"; sleepd now
[[ ! -s $t/log ]] || fail "now with the toggle off does nothing"
reset; touch "$t/active"; sleepd now
grep -c 'systemctl --user kill --signal=USR1 --kill-whom=main omamobile-sleepd.service' "$t/log" >/dev/null || fail "now signals the running watcher"
[[ $(suspends) == 0 ]] || fail "now leaves the sleep to the running watcher"
reset; sleepd now >"$t/out"
[[ $(suspends) == 1 ]] || fail "now with no watcher sleeps itself"
reset; echo false >"$t/secure"; sleepd now >"$t/out"
[[ $(suspends) == 0 ]] || fail "now with no watcher still checks the lock"

# "Sleep now": the toggle is off all along. It says why it can't, locks as the power key does, and holds until woken by hand.
mkdir -p "$t/run" "$t/sys/class/rtc/rtc0"; : >"$t/sys/class/rtc/rtc0/wakealarm"; : >"$t/offered"; : >"$t/wake.conf"
export XDG_RUNTIME_DIR=$t/run OMAMOBILE_SLEEP_OFFERED=$t/offered OMAMOBILE_WAKE_CLOCK=$t/wake.conf
fake systemctl '[[ $* == *timers* || $* == *WakeSystem* ]] || echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
case "$*" in
  suspend) echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"
    cat "$T/wake_irq" >"$T/sys/power/pm_wakeup_irq"; echo $(( $(cat "$T/clock") + 600 )) >"$T/clock" ;;
  "--user --quiet is-active omamobile-sleepd.service") [[ -f $T/active ]] ;;
  "--user list-timers"*) cat "$T/timers" 2>/dev/null ;;
  "--user show -p WakeSystem --value -- wakes.timer") echo yes ;;
esac'
fake notify-send 'echo "notify $*" >>"$T/log"'
fake omamobile-keys 'echo "omamobile-keys $* at $(cat "$T/clock")" >>"$T/log"
case $1 in power-up) echo 4 >"$T/sys/class/backlight/panel/bl_power"; echo false >"$T/dpms"; cp "$T/lock_ok" "$T/secure" ;; wake) rm -f "$T/run/omamobile-sleep-now" ;; esac'
lit() { reset; rm -f "$TOGGLE" "$t/run/omamobile-sleep-now"; touch "$t/active"; echo true >"$t/lock_ok"; echo false >"$t/secure"
  echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo true >"$t/dpms"; }
says() { # NAME WORDS SETUP
  lit; eval "$3"; sleepd once >"$t/out" 2>&1 && fail "sleep now, $1: it refuses"
  grep -c "notify .*-a omarchy-action .*The phone stays awake $2" "$t/log" >/dev/null || fail "sleep now, $1: says why, with Do not disturb on too"
  [[ ! -e $t/run/omamobile-sleep-now ]] || fail "sleep now, $1: not asked for"
  [[ $1 == "no lock" ]] || ! grep -c omamobile-keys "$t/log" >/dev/null || fail "sleep now, $1: the screen stays on"
}
says "a call" "A call is running" 'echo "[\"sleep\",\"Omamobile calls\",\"x\",\"block\",0,77]" >"$t/inhibitors"'
says "music" "Sound is playing" 'printf "50\ta\tPipeWire\ts16le\tRUNNING\n" >"$t/sinks"'
says "an update" "An update is running" 'echo pacman >"$t/comms"'
says "an alarm" "An alarm rings" 'timer 1100 wakes.timer'
rm "$t/timers"
says "SSH" "Someone is connected" 'echo "0 0 a:22 b:5" >"$t/ssh"'
says "no service" "The sleep service" 'rm "$t/active"'
says "not offered" "This phone has no clock" 'rm "$t/offered"'; : >"$t/offered"
rm "$t/offered"
choice() { XDG_STATE_HOME=$t/state sleepd offer "$@"; }
[[ $(choice) == off ]] || fail "offer: off without the package's file"
choice on; [[ $(choice) == on ]] || fail "offer: the user's choice counts"
rm "$t/wake.conf"; [[ $(choice) == off ]] || fail "offer: never without a wake clock"; : >"$t/wake.conf"
: >"$t/offered"; choice off; [[ $(choice) == off ]] || fail "offer: off wins over the package"
says "no clock" "This phone has no clock" 'rm "$t/sys/class/rtc/rtc0/wakealarm"'; : >"$t/sys/class/rtc/rtc0/wakealarm"
says "nothing sets the clock" "This phone has no clock" 'rm "$t/wake.conf"'; : >"$t/wake.conf"
says "no lock" "The screen didn.t lock" 'echo false >"$t/lock_ok"'
lit; echo '["sleep","omamobile-heartbeat","x","block",0,77]' >"$t/inhibitors"; mkdir -p "$t/home/.local/state/omarchy/indicators"
touch "$t/home/.local/state/omarchy/indicators/stay-awake"
sleepd once >"$t/out" 2>&1 || fail "sleep now: neither the heartbeat nor Stay awake refuses it"
[[ -e $t/run/omamobile-sleep-now && $(suspends) == 0 ]] || fail "sleep now: the watcher sleeps, not the tile"
: >"$t/inhibitors"; echo 1000 >"$t/clock"; echo 145 >"$t/wake_irq"; watch 2000
(($(suspends) >= 3)) || fail "sleep now: back to sleep after each clock wake, toggle off, Stay awake on ($(suspends))"
grep -c 'omamobile-keys wake' "$t/log" >/dev/null && fail "sleep now: a clock wake leaves the screen dark"
: >"$t/log"; echo 0 >"$t/sys/power/suspend_stats/success"; echo 1000 >"$t/clock"; echo 111 >"$t/wake_irq"; watch 2000
[[ $(suspends) == 1 && ! -e $t/run/omamobile-sleep-now ]] || fail "sleep now: over once the power key woke it ($(suspends))"
# Unlocked some other way (a finger, after an alarm): over as well.
reset; rm -f "$TOGGLE"; : >"$t/run/omamobile-sleep-now"
fake omarchy-shell '[[ "$*" == "lock status" ]] && echo "{\"locked\":false,\"secure\":false}"; true'
watch 100; [[ $(suspends) == 0 && ! -e $t/run/omamobile-sleep-now ]] || fail "sleep now: over once unlocked"
fake omarchy-shell '[[ "$*" == "lock status" ]] && echo "{\"locked\":true,\"secure\":true}"; true'
# No wake clock could be set, so systemd doesn't suspend: it gives up after three tries and says so.
reset; rm -f "$TOGGLE"; : >"$t/run/omamobile-sleep-now"
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"'
watch 400; [[ $(suspends) == 3 && ! -e $t/run/omamobile-sleep-now ]] || fail "sleep now: gives up after three failed tries ($(suspends))"
grep -c "notify -a Sleep now .*It couldn.t go to sleep" "$t/log" >/dev/null || fail "sleep now: says that it gave up, in the list for later"
unset XDG_RUNTIME_DIR OMAMOBILE_SLEEP_OFFERED OMAMOBILE_WAKE_CLOCK
fake omarchy-shell '[[ "$*" == "lock status" ]] && echo x >>"$T/lockcalls" && printf "{\"locked\":true,\"secure\":%s}\n" "$(cat "$T/secure")"
[[ "$*" == "lock dark" ]] && echo "omarchy-shell lock dark at $(cat "$T/clock")" >>"$T/log"
true'
fake omamobile-keys 'echo "omamobile-keys $* at $(cat "$T/clock")" >>"$T/log"'
echo "ok - sleepd: sleep now says why it can't, sleeps again after a clock wake, and is over once woken by hand"
echo "ok - sleepd: now (the power key) sleeps within seconds through the watcher, lets a download end, and does nothing with the toggle off"

fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"
case "$*" in
  suspend)
    echo $(( $(cat "$T/sys/power/suspend_stats/success") + 1 )) >"$T/sys/power/suspend_stats/success"
    cat "$T/wake_irq" 2>/dev/null >"$T/sys/power/pm_wakeup_irq" || echo 145 >"$T/sys/power/pm_wakeup_irq"
    echo $(( $(cat "$T/clock") + 600 )) >"$T/clock"
    [[ -f $T/on_resume ]] && bash "$T/on_resume"
    exit 0 ;;
  "--user --quiet is-active omamobile-sleepd.service") [[ -f $T/active ]] ;;
esac'
# The resume event: a power-key wake while the watcher sits in a long sleep
# (the real one is frozen inside it, so the rest of it runs after the resume).
# Without the event the 20 s real hang below would outlast the 10 s limit.
watchto() {
  timeout 10 env HOME="$t/home" PATH="$F:$PATH" XDG_RUNTIME_DIR="$t/run" OMAMOBILE_SLEEP_SYSFS="$t/sys" OMAMOBILE_SLEEP_PROCFS="$t/proc" \
    OMAMOBILE_SLEEP_CLOCK="$t/clock" OMAMOBILE_SLEEP_INHIBIT_DIR="$t/inh" OMAMOBILE_SLEEPD_STOP_AT=$((1000 + $1)) bash "$here/bin/omamobile-sleepd" >"$t/out" 2>&1
}
lit='echo 0 >"%s"; echo true >"%s"; touch "%s"\n'
pkey() { reset; mkfifo "$t/evt"; echo 111 >"$t/wake_irq"; printf "$lit" "$t/sys/class/backlight/panel/bl_power" "$t/dpms" "$t/hang" >"$t/on_resume"; echo "$1" >"$t/evts"; }
# PrepareForSleep(false) ends the wait at once.
pkey false; watchto 700 || fail "event: PrepareForSleep(false) ends the sleeping watcher's wait (timed out)"
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "event: the power-key wake lights the PIN pad"
[[ $(<"$t/wait-args") == *"wait org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager PrepareForSleep"* ]] || fail "event: the listener names logind as the sender ($(<"$t/wait-args"))"
rm -f "$t/evt"
# A true ahead of the false (the signal before a sleep) is read and ignored: the false after it still arrives.
pkey "true false"; watchto 700 || fail "event: only the false signal ends the wait (timed out)"
[[ $(suspends) == 1 ]] || fail "event: PrepareForSleep(true) does not start a sleep"
grep -c "no more resume events from logind" "$t/out" >/dev/null && fail "event: a true then a false keeps the listener going"
rm -f "$t/evt"
# No signal source at all (busctl wait fails): the poll carries on as before.
reset; echo 111 >"$t/wake_irq"; printf 'echo 0 >"%s"; echo true >"%s"\n' "$t/sys/class/backlight/panel/bl_power" "$t/dpms" >"$t/on_resume"; watch 700
grep -c '^omamobile-keys wake' "$t/log" >/dev/null || fail "event: with no listener the poll still lights the PIN pad"
grep -c "no more resume events from logind: back to polling" "$t/out" >/dev/null || fail "event: a listener that gives up says so"
# Nothing of the listener is left behind.
sleep 0.5; pgrep -f "cat $t/evt" >/dev/null && fail "event: the listener's busctl is killed with the watcher"
rm -f "$t/evt" "$t/evts"
echo "ok - sleepd: logind's PrepareForSleep(false) ends the wait at once, true is ignored, the poll is the fallback, nothing is left running"

reset; out=$(sleepd check) || fail "check: exit 0 when nothing stops sleep"
[[ $out == "nothing stops sleep" ]] || fail "check: says so ($out)"
[[ ! -s $t/togglecalls ]] || fail "check: omarchy-toggle-enabled must never be forked"
echo true >"$t/dpms"; echo 0 >"$t/sys/class/backlight/panel/bl_power"
out=$(sleepd check) && fail "check: exit 1 with the screen on"
[[ $out == "not sleeping: the screen is on" ]] || fail "check names the reason ($out)"
# A lit monitor's full Hyprland JSON has later false fields (vrr, disabled,
# activelyTearing); screen_off must still reject it without invoking jq.
: >"$t/jqcalls"
real_jq=$(command -v jq)
fake jq "echo x >>\"\$T/jqcalls\"; exec $(printf '%q' "$real_jq") \"\$@\""
fake hyprctl '[[ $1 == monitors ]] && printf "[{\"name\":\"DSI-1\",\"dpmsStatus\": %s,\"vrr\": false,\"activelyTearing\": false,\"disabled\": false}]\n" "$(cat "$T/dpms")"'
echo true >"$t/dpms"; echo 0 >"$t/sys/class/backlight/panel/bl_power"
out=$(sleepd check) && fail "check: lit monitor with false vrr/disabled fields still refuses sleep"
[[ $out == "not sleeping: the screen is on" ]] || fail "check: lit monitor reason ($out)"
[[ ! -s $t/jqcalls ]] || fail "screen_off invoked jq on a lit monitor ($(wc -l <"$t/jqcalls") times)"
echo false >"$t/dpms"
out=$(sleepd check) || fail "check: DPMS-off monitor with full JSON allows sleep"
[[ -s $t/jqcalls ]] || fail "screen_off still verifies DPMS-off JSON with jq"
rm -f "$F/jq"
fake hyprctl '[[ $1 == monitors ]] && printf "[{\"dpmsStatus\": %s}]\n" "$(cat "$T/dpms")"'
echo "ok - sleepd: check names what stops sleep and skips jq on a lit monitor"

# Holds (omamobile-hold): an agent in the middle of its work finishes first. A fake /proc has the agent, process
# 123, started at tick 5555.
holding() { # NAME [PID START END KIND]
  mkdir -p "$t/run/omamobile-hold" "$t/proc/123"
  echo "123 (claude) S 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 5555 0" >"$t/proc/123/stat"
  echo "${2:-123} ${3:-5555} ${4:-99999} ${5:-agent}" >"$t/run/omamobile-hold/$1"
}
fresh() {
  reset; rm -rf "$t/run" "$t/proc/123" "$t/done_at" "$t/home/.local/state/omamobile" "$t/sys/class/power_supply"/*; mkdir -p "$t/run"
}
waits() { cat "$t/run/omamobile-sleep-waits" 2>/dev/null; }
finish() { sleepd finish "$1"; }
between() { local at; at=$(first_at); [[ -n $at ]] && ((at >= $1 && at <= $2)) || fail "$3 (first sleep at ${at:-never})"; }

fresh; holding claude-a; watch 400
[[ $(suspends) == 0 ]] || fail "hold: no sleep while an agent works"
grep -c 'not sleeping: work is finishing first (claude-a)' "$t/out" >/dev/null || fail "hold: says why"
(($(wc -l <"$t/lockcalls") <= 45)) || fail "hold: checked again only every 30 s ($(wc -l <"$t/lockcalls") full checks)"
fresh; holding claude-a; watch 900; between 1600 1608 "hold: 10 minutes from the dark screen, then sleep"
[[ -e $t/run/omamobile-hold/claude-a ]] || fail "hold: one that ran out of the setting's time stays, it is still true"
fresh; holding claude-a; echo 1100 >"$t/done_at"; watch 400; between 1105 1108 "hold: the last one gone, sleep follows after the grace"
grep -c 'sleeping (the work is done, 5 s grace)' "$t/out" >/dev/null || fail "hold: the sleep is logged with its cause"
fresh; holding claude-a; echo 1012 >"$t/done_at"; watch 100; between 1030 1034 "hold: done before the first check, the usual 30 s"
# After a sleep (a dark resume) the time doesn't start again.
fresh; holding claude-a; watch 2000
[[ $(sed -n 's/^systemctl suspend at //p' "$t/log" | sed -n 2p) -le $(($(first_at) + 615)) ]] || fail "hold: a dark resume gives no new 10 minutes"
echo "ok - sleepd: a hold keeps the phone awake for 10 minutes from the dark screen, and its end is followed by the grace"

# Never a hold that a crash left: the process gone, its number reused, the time over.
for bad in "999 5555 99999" "123 4444 99999" "123 5555 900"; do
  fresh; holding claude-a $bad; watch 100; between 1030 1034 "hold: '$bad' doesn't count"
  [[ ! -e $t/run/omamobile-hold/claude-a ]] || fail "hold: '$bad' is removed"
done
fresh; holding claude-a; echo "123 (claude) Z 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 5555 0" >"$t/proc/123/stat"
watch 100; between 1030 1034 "hold: a zombie's doesn't count"
echo "ok - sleepd: a hold whose process is gone or reused, or whose time is over, doesn't count and is removed"

fresh; holding claude-a; finish off; watch 100; between 1030 1034 "setting off: holds don't count"
fresh; holding claude-a; finish 30; watch 2500; between 2800 2808 "setting 30 minutes"
fresh; holding claude-a; finish done; watch 5000; [[ $(suspends) == 0 ]] || fail "setting until done: no limit of ours"
[[ $(sleepd finish) == done ]] || fail "finish prints the choice"
fresh; [[ $(sleepd finish) == 10 ]] || fail "finish: 10 as shipped"
echo "ok - sleepd: the setting: off, 10 minutes, 30 minutes, until done"

battery() { psy gauge Battery "" ; echo "$1" >"$t/sys/class/power_supply/gauge/capacity"; echo Discharging >"$t/sys/class/power_supply/gauge/status"; }
fresh; holding claude-a; battery 19; watch 100; between 1030 1034 "under 20 %: holds don't count"
fresh; holding claude-a; battery 20; watch 100; [[ $(suspends) == 0 ]] || fail "at 20 % they do"
fresh; holding claude-a; battery 5; psy charger USB 1; watch 100; [[ $(suspends) == 0 ]] || fail "on the charger they do"
fresh; holding claude-a; : >"$t/run/omamobile-sleep-now"; rm -f "$TOGGLE"
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"; [[ $1 != suspend ]] || echo 1 >"$T/sys/power/suspend_stats/success"'
watch 60; (($(suspends) >= 1)) || fail "Sleep now ignores an agent's hold"
[[ -z $(waits) ]] || fail "Sleep now: the glance says nothing"
echo "ok - sleepd: under 20 % off the charger and after Sleep now, holds don't count"

# What the lock screen is told.
fresh; holding claude-a; watch 100; [[ $(waits) == "" ]] || fail "the file is emptied when the watcher ends"
fresh; holding claude-a
fake omamobile-keys 'true'
fake systemctl 'echo "systemctl $* at $(cat "$T/clock")" >>"$T/log"'
: >"$t/seen"
cp "$F/sleep" "$t/sleep.usual"
fake sleep 'echo $(( $(cat "$T/clock") + ${1%%.*} )) >"$T/clock"; cat "$T/run/omamobile-sleep-waits" >>"$T/seen"
if [[ -f $T/done_at ]] && (( $(cat "$T/clock") >= $(cat "$T/done_at") )); then rm -f "$T/done_at" "$T"/run/omamobile-hold/*; echo done >>"$T/seen"; fi'
echo 1100 >"$t/done_at"; watch 200
[[ $(sed -n 1p "$t/seen") == agent ]] || fail "glance: told while an agent's hold counts"
[[ $(sed -n '/^done/,$p' "$t/seen" | grep -c agent) == 0 ]] || fail "glance: no longer once the agent is done"
: >"$t/seen"; fresh; holding claude-a; echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo true >"$t/dpms"; watch 30
grep -c agent "$t/seen" >/dev/null || fail "glance: a woken screen still says it"
: >"$t/seen"; fresh; holding backup 123 5555 99999 transfer; watch 60
[[ $(suspends) == 0 ]] || fail "a transfer's hold keeps the phone awake"
grep -c agent "$t/seen" >/dev/null && fail "glance: a backup is no agent"
: >"$t/seen"; fresh; holding claude-a; mkdir -p "$t/home/.local/state/omarchy/indicators"; touch "$t/home/.local/state/omarchy/indicators/stay-awake"; watch 60
grep -c agent "$t/seen" >/dev/null && fail "glance: nothing with Stay awake on"
echo "ok - sleepd: the lock screen is told while an agent's hold is what keeps the phone awake"

# A download has the same limit and the same setting.
cp "$t/sleep.usual" "$F/sleep"
fresh; net wlan0 400000 99999; watch 900; between 1600 1635 "a download: 10 minutes, then sleep"
fresh; net wlan0 400000 99999; finish done; watch 3000; [[ $(suspends) == 0 ]] || fail "a download, until done: waited for"
fresh; net wlan0 400000 99999; battery 10; watch 100; [[ $(suspends) -ge 1 ]] || fail "a download under 20 %: paused"
fresh; net wlan0 400000 99999; : >"$t/run/omamobile-sleep-now"; rm -f "$TOGGLE"; watch 100; (($(suspends) >= 1)) || fail "Sleep now doesn't wait for a download"
rm -rf "$t/sys/class/net" "$t"/net_*
echo "ok - sleepd: a download waits 10 minutes at most, by the same setting, and not under 20 % or after Sleep now"
