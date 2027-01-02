#!/bin/bash
# SPDX-License-Identifier: MIT
# bin/omamobile-screenrecord against stand-ins for wf-recorder, pactl,
# hyprctl, slurp, systemd-inhibit and the thermal zones: the arguments per
# audio mode and area, the null sink's modules and their cleanup, the heat
# gate and the heat stop (file kept), the screen-off stop, the stop at the
# lock and the cut there, killed supervisors, a cancelled
# pick, the start lock, and the older positional form.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
t=$(mktemp -d)
cleanup() { pkill -INT -f "$t/bin/wf-recorder" 2>/dev/null || true; rm -rf "$t"; }
trap cleanup EXIT
rec=$PWD/bin/omamobile-screenrecord

mkdir -p "$t/bin" "$t/run" "$t/videos" "$t/thermal"/{z0,z1,z2} "$t/home"
export T=$t HOME=$t/home XDG_RUNTIME_DIR=$t/run XDG_VIDEOS_DIR=$t/videos XDG_CONFIG_HOME=$t/home/.config
export OMAMOBILE_RECORD_THERMAL_GLOB="$t/thermal/z*" OMAMOBILE_RECORD_TICK=0.2
export OMAMOBILE_RECORD_PICK_DELAY=0
export PATH="$t/bin:$PATH"
# The recorder by path, never by name, so a real wf-recorder later on PATH is never started.
export OMAMOBILE_RECORD_WF=$t/bin/wf-recorder
unset OMAMOBILE_RECORD_HEAT_START OMAMOBILE_RECORD_HEAT_STOP
echo big-thermal >"$t/thermal/z0/type"; echo gpu-thermal >"$t/thermal/z1/type"; echo battery >"$t/thermal/z2/type"
temps() { echo "$1" >"$t/thermal/z0/temp"; echo "$2" >"$t/thermal/z1/temp"; echo 90000 >"$t/thermal/z2/temp"; }
temps 50000 48000

# Python, because a shell can't trap SIGINT that a background start ignored
# (wf-recorder, in C, installs its own handler the same way).
cat >"$t/bin/wf-recorder" <<'EOF'
#!/usr/bin/env python3
import os, signal, sys, time
a = sys.argv[1:]
f = a[a.index("-f") + 1]
T = os.environ["T"]
def done(*_):
    # $T/late: seconds it goes on after it was told to stop. $T/real: the video it leaves.
    if os.path.exists(T + "/late"): time.sleep(float(open(T + "/late").read()))
    real = T + "/real"
    open(f, "wb").write(open(real, "rb").read() if os.path.exists(real) else b"video"); sys.exit(0)
signal.signal(signal.SIGINT, done); signal.signal(signal.SIGTERM, done)
# Last, and in one step: `begin` waits for it.
w = T + "/wf-args"
open(w + ".new", "w").write("\n".join(a) + "\n"); os.rename(w + ".new", w)
while True: time.sleep(0.05)
EOF
cat >"$t/bin/pactl" <<'EOF'
#!/bin/bash
echo "$*" >>"$T/pactl"
case $1 in
  get-default-sink) echo speaker ;;
  get-default-source) echo mic0 ;;
  load-module) n=$(( $(cat "$T/modn" 2>/dev/null || echo 40) + 1 )); echo $n >"$T/modn"; echo "$n $*" >>"$T/mods"; echo $n ;;
  unload-module) sed -i "/^$2 /d" "$T/mods" 2>/dev/null; true ;;
  list) [[ -f $T/mods ]] && awk '{print $1"\t"$4"\t"$5}' "$T/mods"; true ;;
esac
EOF
cat >"$t/bin/hyprctl" <<'EOF'
#!/bin/bash
d=true; [[ -f $T/dpms-off ]] && d=false
echo "[{\"name\":\"DSI-1\",\"focused\":true,\"dpmsStatus\":$d}]"
EOF
cat >"$t/bin/slurp" <<'EOF'
#!/bin/bash
cat "$T/pick" 2>/dev/null
EOF
cat >"$t/bin/systemd-inhibit" <<'EOF'
#!/bin/bash
while [[ $1 == --* ]]; do shift; done
echo inhibit >>"$T/inhibit"; exec "$@"
EOF
printf '#!/bin/sh\necho "$@" >>"$T/notes"\n' >"$t/bin/notify-send"
cp "$t/bin/notify-send" "$t/bin/omarchy-notification-send"
printf '#!/bin/sh\n[ "$1 $2" = "lock isLocked" ] || exit 0\n[ -e "$T/hung" ] && exec sleep 20\n[ -e "$T/locked" ] && echo true || echo false\n' >"$t/bin/omarchy-shell"
cat >"$t/bin/df" <<'EOF'
#!/bin/bash
printf 'Filesystem 1M-blocks Used Available Use%% Mounted\nx 9 9 %s 9%% /\n' "$(cat "$T/free" 2>/dev/null || echo 50000)"
EOF
# Stand-ins first on PATH, so a run never reaches a real picker or notifier.
cat >"$t/bin/omarchy-capture-region" <<'EOF'
#!/bin/bash
[[ -f $T/pick-wait ]] && { touch "$T/picking"; sleep 20; exit 1; }
cat "$T/pick" 2>/dev/null
EOF
chmod +x "$t/bin"/*

# Starts, and waits until the stand-in is up (Python can take longer than the program's own 1 s on a busy machine).
begin() { "$rec" start "$@" || return; local i; for i in $(seq 1 100); do [[ -e $t/wf-args ]] && return 0; sleep 0.1; done; fail "the recorder never ran: $*"; }
arg() { grep -qxF -- "$1" "$t/wf-args"; }
# A zombie is dead too: in a container whose first process collects nobody, an orphan stays one, and kill -0 says yes.
lives() { local s; s=$(cat "/proc/$1/stat" 2>/dev/null) || return 1; s=${s##*) }; [[ ${s%% *} != Z ]]; }
wait_stopped() { local i; for i in $(seq 1 100); do [[ ! -e $t/run/omamobile-screenrecord/supervisor ]] && return 0; sleep 0.1; done; return 1; }
# The supervisor removes its file before it notifies, so wait for the line itself.
wait_note() { local i; for i in $(seq 1 100); do grep -q -- "$1" "$t/notes" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
# Let the last supervisor exit (its note sent) before clearing, so a late
# note never leaks into the next section.
drain() { local i; for i in $(seq 1 50); do pgrep -f -- "$rec (guard|supervise)" >/dev/null || return 0; sleep 0.1; done; return 1; }
reset() { "$rec" stop >/dev/null 2>&1 || true; wait_stopped || true; drain || echo "# drain: supervisor still running after 5 s" >&2; rm -f "$t"/{wf-args,pactl,mods,notes,inhibit,dpms-off,pick,pick-wait,picking,locked,hung,late,real,free} "$t/videos"/*; }

# --- full screen, no sound
begin --audio none --area full
[[ $("$rec" status) == on ]] || fail "status is on while recording"
[[ -s $t/run/omamobile-screenrecord/started ]] || fail "started file for the bar"
arg DSI-1 || fail "focused output"
grep -q 'threads=2' "$t/wf-args" || fail "threads cap passed"
grep -q -- "--audio" "$t/wf-args" && fail "no audio for none"
grep -q -- '-R' "$t/wf-args" && fail "no -R without audio"
grep -q "trunc(min(720,iw)/2)\*2" "$t/wf-args" || fail "720 px, even, never upscaled"
[[ -s $t/inhibit ]] || fail "the supervisor runs under systemd-inhibit"
"$rec" stop
wait_stopped || fail "supervisor ended after stop"
[[ $("$rec" status) == off ]] || fail "status off after stop"
ls "$t/videos"/*.mp4 >/dev/null 2>&1 || fail "file kept after stop"
[[ -e $t/run/omamobile-screenrecord/started ]] && fail "started file removed"
wait_note "saved" || fail "saved notification"
pass "full screen, no sound: start, status, stop, file and notification"
reset

# --- each audio mode
begin --audio mic; arg "--audio=mic0" && arg "-R" || fail "mic: default source"; reset
begin --audio system; arg "--audio=speaker.monitor" || fail "system: default sink monitor"; reset
begin mic; arg "--audio=mic0" || fail "older positional form"; reset
begin --audio both
arg "--audio=omamobile_screenrec.monitor" || fail "both: null sink monitor"
[[ $(wc -l <"$t/mods") == 3 ]] || fail "both: null sink + two loopbacks loaded"
grep -q "source=speaker.monitor sink=omamobile_screenrec" "$t/mods" && grep -q "source=mic0 sink=omamobile_screenrec" "$t/mods" \
  || fail "both: loopbacks from the sink monitor and the mic"
"$rec" stop; wait_stopped
[[ -s $t/mods ]] && fail "both: modules unloaded after stop"
pass "audio modes none/both/system/mic and the older form"
reset

# --- crash in both mode: the supervisor unloads at once
begin --audio both
kill -KILL "$(cat "$t/run/omamobile-screenrecord/pid")"
wait_stopped || fail "supervisor notices a crashed recorder"
[[ -s $t/mods ]] && fail "modules unloaded after a crash"
pass "a crashed recorder: modules unloaded, state cleared"
reset

# --- stale modules from an earlier crash are swept at start
echo "77 load-module module-loopback source=x sink=omamobile_screenrec" >"$t/mods"
begin --audio none
grep -q "^77 " "$t/mods" && fail "stale module swept at start"
pass "stale omamobile_screenrec modules swept at start"
reset

# --- area pick
echo "10,20 301x201" >"$t/pick"
begin --audio none --area pick
grep -qx -- "-g" "$t/wf-args" && arg "10,20 300x200" || fail "area: even geometry passed"
pass "area pick: geometry evened"
reset
: >"$t/pick"
if "$rec" start --audio none --area pick 2>/dev/null; then fail "cancelled pick returns non-zero"; fi
[[ $("$rec" status) == off ]] || fail "nothing records after a cancelled pick"
pass "cancelled pick: nothing starts"
reset
begin --audio none --area pick --geometry "0,0 100x100"; arg "0,0 100x100" || fail "--geometry"; reset

# --- stop during a pick closes the picker and starts nothing
touch "$t/pick-wait"
"$rec" start --audio none --area pick 2>/dev/null & sp=$!
for i in $(seq 1 100); do [[ -e $t/picking ]] && break; sleep 0.1; done
s0=$SECONDS; "$rec" stop
wait $sp 2>/dev/null || true
(( SECONDS - s0 < 15 )) || fail "stop during a pick returns quickly"
[[ -e $t/wf-args ]] && fail "nothing launched after a stop during the pick"
pass "stop during a pick cancels it"
reset

# --- native width stays even
OMAMOBILE_RECORD_WIDTH=native begin --audio none
grep -q "trunc(iw/2)\*2:trunc(ih/2)\*2" "$t/wf-args" || fail "native: even size"
pass "native width"
reset

# --- a killed supervisor takes the recorder with it, and the guard cleans up
begin --audio both
wfpid=$(cat "$t/run/omamobile-screenrecord/pid")
pkill -KILL -f "$rec supervise"
wait_stopped || fail "killed supervisor: the recording ends"
lives "$wfpid" && fail "killed supervisor: the recorder is gone"
[[ -s $t/mods ]] && fail "killed supervisor: modules unloaded"
[[ -e $t/run/omamobile-screenrecord/started || -e $t/run/omamobile-screenrecord/filming ]] && fail "killed supervisor: state cleared"
wait_note "saved" || fail "killed supervisor: the file is kept"
reset
begin --audio both
pkill -TERM -f "$rec (guard|supervise)"; pkill -TERM -f "$t/bin/wf-recorder" || true
wait_stopped || fail "TERM to all: the recording ends"
[[ -s $t/mods ]] && fail "TERM to all: modules unloaded"
[[ -e $t/run/omamobile-screenrecord/started ]] && fail "TERM to all: chip cleared"
reset
# Signals that come while the guard cleans up: a slow pactl holds it there.
begin --audio both
cp "$t/bin/pactl" "$t/pactl.real"
printf '#!/bin/bash\ntouch "$T/cleaning"; sleep 0.3; exec "$T/pactl.real" "$@"\n' >"$t/bin/pactl"
guardpid=$(cat "$t/run/omamobile-screenrecord/supervisor")
rm -f "$t/cleaning"; pkill -TERM -f "$rec supervise"
for i in $(seq 1 100); do [[ -e $t/cleaning ]] && break; sleep 0.05; done
[[ -e $t/cleaning ]] || fail "second TERM: the clean-up began"
for i in $(seq 1 6); do kill -TERM -- "-$(ps -o pgid= -p "$guardpid" | tr -d ' ')" 2>/dev/null || true; sleep 0.1; done
wait_stopped || fail "second TERM: the guard finishes"
mv "$t/pactl.real" "$t/bin/pactl"; rm -f "$t/cleaning"
[[ -s $t/mods ]] && fail "second TERM: modules unloaded"
[[ -e $t/run/omamobile-screenrecord/started ]] && fail "second TERM: chip cleared"
wait_note "saved" || fail "second TERM: the file is kept, with its notice"
reset
# Guard and supervisor both killed: the recorder still ends, stop clears the rest.
for clean in stop tidy; do
begin --audio both
[[ $clean == tidy ]] && { "$rec" tidy; [[ $("$rec" status) == on && -s $t/mods ]] || fail "tidy leaves a running recording alone"; }
wfpid=$(cat "$t/run/omamobile-screenrecord/pid")
pkill -KILL -f "$rec (guard|supervise)"
for i in $(seq 1 100); do lives "$wfpid" || break; sleep 0.1; done
lives "$wfpid" && fail "both killed: the recorder ends"
"$rec" "$clean"
[[ -s $t/mods ]] && fail "both killed: $clean unloads the modules"
for f in started filming pid supervisor; do [[ -e $t/run/omamobile-screenrecord/$f ]] && fail "both killed: $clean clears $f"; done
reset
done
pass "a killed supervisor, TERM to all, and stale state"
reset

# --- pactl failing does not kill start or stop
mv "$t/bin/pactl" "$t/bin/.pactl"; printf '#!/bin/sh\nexit 1\n' >"$t/bin/pactl"; chmod +x "$t/bin/pactl"
begin --audio system 2>/dev/null
[[ $("$rec" status) == on ]] || fail "pactl failing: records without sound"
grep -q -- "--audio" "$t/wf-args" && fail "pactl failing: no audio device"
"$rec" stop; wait_stopped || fail "pactl failing: supervisor finished"
mv "$t/bin/.pactl" "$t/bin/pactl"
pass "pactl failing"
reset

# --- stop is prompt with a long tick, and an immediate restart is not hurt by the old supervisor
OMAMOBILE_RECORD_TICK=30 begin --audio both
s0=$SECONDS; "$rec" stop
(( SECONDS - s0 < 20 )) || fail "stop wakes the supervisor"
[[ -e $t/run/omamobile-screenrecord/started ]] && fail "chip cleared at stop"
OMAMOBILE_RECORD_TICK=30 begin --audio both
sleep 1
[[ $("$rec" status) == on ]] || fail "second recording runs"
[[ -s $t/run/omamobile-screenrecord/started ]] || fail "second recording keeps its state"
[[ $(wc -l <"$t/mods") == 3 ]] || fail "second recording keeps its modules"
pass "prompt stop and an immediate restart"
reset

# --- unknown heat prints -
mkdir -p "$t/thermal-none"; OMAMOBILE_RECORD_THERMAL_GLOB="$t/thermal-none/z*" "$rec" heat | grep -cx -- "- off" >/dev/null || fail "unknown heat prints -"
pass "unknown heat"

# --- heat limits are off by default: starts and keeps running when hot
temps 75000 40000
begin --audio none; [[ $("$rec" status) == on ]] || fail "starts hot with no HEAT_START"
sleep 1; [[ $("$rec" status) == on ]] || fail "no heat stop without HEAT_STOP"
[[ $("$rec" heat) == "75 off" ]] || fail "heat prints off without a limit"
pass "heat: no start refusal and no heat stop by default"
reset

# --- heat gate (HEAT_START=59) and heat stop (HEAT_STOP=60, file kept), opted in
export OMAMOBILE_RECORD_HEAT_START=59 OMAMOBILE_RECORD_HEAT_STOP=60
temps 60000 40000
rc=0; "$rec" start --audio none || rc=$?
[[ $rc == 3 ]] || fail "refuses at 60 C (rc $rc)"
wait_note "warm" || fail "warm notification"
[[ $("$rec" status) == off ]] || fail "nothing started when warm"
temps 59000 40000
begin --audio none; [[ $("$rec" status) == on ]] || fail "starts at 59 C"
temps 61000 40000
wait_stopped || fail "stops at 60 C"
ls "$t/videos"/*.mp4 >/dev/null 2>&1 || fail "file kept on the heat stop"
wait_note "reached 61 C" || fail "heat stop notification"
grep -q "stopped: heat:61" "$t/run/omamobile-screenrecord/log" || fail "heat stop reason in the log"
[[ $("$rec" heat) == "61 59" ]] || fail "heat ignores the battery zone, prints the limit"
unset OMAMOBILE_RECORD_HEAT_START OMAMOBILE_RECORD_HEAT_STOP
pass "heat opted in: starts at 59 C, refuses above, stops at 60 C with the file kept"
temps 50000 48000
reset
mkdir -p "$t/home/.config/omamobile"; echo "HEAT_START=45" >"$t/home/.config/omamobile/screenrecord.conf"
rc=0; "$rec" start --audio none || rc=$?; [[ $rc == 3 ]] || fail "HEAT_START from the config file"
rm -f "$t/home/.config/omamobile/screenrecord.conf"
pass "heat limits from screenrecord.conf"
reset

# --- screen off stops and keeps
begin --audio none
touch "$t/dpms-off"
wait_stopped || fail "stops when the screen goes off"
wait_note "screen went off" || fail "screen-off notification"
pass "screen off: stops, file kept"
reset

# --- the lock begins: it calls `locked`, and "filming" stays until the recorder has ended
film=$t/run/omamobile-screenrecord/filming
OMAMOBILE_RECORD_TICK=30 begin --audio none
[[ -s $film ]] || fail "filming: there while it records"
echo 2 >"$t/late"
"$rec" locked "$(date +%s%3N)" & lp=$!
sleep 1
[[ -e $film ]] || fail "filming: there until the recorder has ended"
wait $lp || true
wait_stopped || fail "stops when the lock begins"
[[ -e $film ]] && fail "filming: gone after it"
wait_note "was locked" || fail "lock notification"
pass "the lock stops it, not the check every few seconds"
reset
# A lock that doesn't call (an older one): the check finds it. That file's end
# is unknown to be free of keys, and the stand-in's can't be cut: not kept.
begin --audio none
touch "$t/locked"
wait_stopped || fail "stops when the phone is locked"
wait_note "not kept" || fail "a file that can't be cut is not kept"
ls "$t/videos"/*.mp4 >/dev/null 2>&1 && fail "the file that can't be cut is removed"
rc=0; rm -f "$t/wf-args"; "$rec" start --audio none 2>/dev/null || rc=$?
[[ $rc == 1 && ! -e $t/wf-args && ! -e $film ]] || fail "doesn't start while locked"
reset
begin --audio none
touch "$t/hung"
wait_stopped || fail "stops when the shell doesn't answer twice"
wait_note "answer" || fail "says that the shell doesn't answer"
pass "locked without a call, start while locked, a shell that hangs"
reset

# --- a recorder that ends late: everything from a second before the lock is cut off
if command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null \
  && ffmpeg -nostdin -v error -f lavfi -i testsrc=s=64x64:r=10:d=20 -f lavfi -i sine=d=20 -c:v libx264 -preset ultrafast -c:a aac -f mp4 "$t/clip" 2>/dev/null; then
  secs() { ffprobe -v error -show_entries format=duration -of csv=p=0 "$1" | cut -d. -f1; }
  begin --audio none
  cp "$t/clip" "$t/real"; echo 4 >"$t/late"
  "$rec" locked "$(date +%s%3N)"
  wait_note "cut off" || fail "says that the end is cut off"
  d=$(secs "$t/videos"/*.mp4)
  (( d >= 5 && d <= 15 )) || fail "20 s, 4 s late: at most 15 s are kept (kept $d)"
  [[ $(find "$t/videos" -type f | wc -l) == 1 ]] || fail "only the cut file is left"
  reset
  # no room for the cut one beside it
  begin --audio none
  cp "$t/clip" "$t/real"; echo 4 >"$t/late"
  "$rec" locked "$(date +%s%3N)" & lp=$!
  sleep 1; echo 0 >"$t/free"
  wait_note "no space" || fail "says that there was no space to cut it"
  wait $lp || true
  ls "$t/videos"/*.mp4 >/dev/null 2>&1 && fail "no space: the file is not kept"
  reset
  # In time: nothing is cut.
  begin --audio none
  cp "$t/clip" "$t/real"
  "$rec" locked "$(date +%s%3N)"
  wait_note "was locked" || fail "lock notification with a real file"
  if grep -q "cut off" "$t/notes"; then echo "# the recorder took over 3 s to end here"; else
    (( $(secs "$t/videos"/*.mp4) >= 19 )) || fail "nothing cut when it ended in time"; fi
  # Locked before it had filmed a second: nothing is left to keep.
  reset
  begin --audio none
  cp "$t/clip" "$t/real"; echo 4 >"$t/late"
  "$rec" locked "$(( $(date +%s%3N) - 25000 ))"
  wait_note "not kept" || fail "nothing before the lock: not kept"
  pass "a late end is cut off at the lock"
  reset
else echo "# skip: no ffmpeg with x264, the cut at the lock isn't tested"; fi

# --- size, time and space
begin --audio none
truncate -s 1990M "$(cat "$t/run/omamobile-screenrecord/file")"; sleep 1
[[ $("$rec" status) == on ]] || fail "goes on below the size limit"
truncate -s 2000M "$(cat "$t/run/omamobile-screenrecord/file")"
wait_stopped || fail "stops at 2000 MB"
wait_note "at 2000 MB" || fail "size notification"
reset
begin --audio none
echo $(( $(date +%s) - 1799 )) >"$t/run/omamobile-screenrecord/started"
wait_stopped || fail "stops after 30 min"
wait_note "after 30 minutes" || fail "time notification"
reset
begin --audio none
echo 900 >"$t/free"
wait_stopped || fail "stops below 1000 MB free"
wait_note "storage is almost full" || fail "space notification"
ls "$t/videos"/*.mp4 >/dev/null 2>&1 || fail "file kept when storage is low"
reset
echo 1400 >"$t/free"
rc=0; "$rec" start --audio none || rc=$?
[[ $rc == 1 && ! -e $t/wf-args ]] || fail "doesn't start below 1500 MB free"
wait_note "Less than 1500 MB" || fail "says why it doesn't start"
pass "limits: size, space, no start with little space"
reset

# --- a Qualcomm phone's zones
echo cpu7-top-thermal >"$t/thermal/z0/type"; echo gpu-bottom-thermal >"$t/thermal/z1/type"; temps 61000 72000
[[ $("$rec" heat) == "72 off" ]] || fail "Qualcomm zones are read"
echo big-thermal >"$t/thermal/z0/type"; echo gpu-thermal >"$t/thermal/z1/type"; temps 50000 48000
pass "Qualcomm temperature zones"

# --- start lock: a second start while one holds the lock does nothing
mkdir -p "$t/run/omamobile-screenrecord"
exec 7>"$t/run/omamobile-screenrecord/lock"; flock 7
"$rec" start --audio none 2>/dev/null
[[ -e $t/wf-args ]] && fail "no second recorder while a start holds the lock"
exec 7>&-
pass "start lock"
reset

# --- Share on the notice, only where omamobile-share is
once() { "$rec" start --audio none >/dev/null 2>&1; sleep 1.5; "$rec" stop >/dev/null 2>&1; wait_note "saved" || fail "saved notification"; wait_stopped; }
once; ! grep -q -- "--action Share" "$t/notes" || fail "no Share without omamobile-share"
reset; rm -f "$t/notes"
printf '#!/bin/sh\n' >"$t/bin/omamobile-share"; chmod +x "$t/bin/omamobile-share"
once; grep -q -- '--action Open xdg-open --action Share omamobile-share --with /.*\.mp4$' "$t/notes" || fail "Share on the notice: $(tail -1 "$t/notes")"
rm -f "$t/bin/omamobile-share"; pass "Share on the notice"
reset

# --- no recorder: a path that doesn't exist, never a lookup on PATH
rc=0; OMAMOBILE_RECORD_WF=$t/no-such/wf-recorder "$rec" start --audio none >/dev/null 2>&1 || rc=$?
[[ $rc == 1 ]] || fail "needs wf-recorder"
[[ -e $t/wf-args ]] && fail "no recorder started when it is missing"
pass "missing wf-recorder"

# --- the tile passes the page's choices through
grep -q 'exec omamobile-screenrecord start "\$@"' plugins/omamobile.quicksettings/tile-action.sh || fail "tile-action passes all arguments"
pass "tile-action passes the page's choices"

# --- Bar.qml watch dir exists before FileView starts watching (first recording fires immediately)
grep -qx 'd %t/omamobile-screenrecord 0700 - - -' user-tmpfiles.d/omamobile-screenrecord.conf || fail "user-tmpfiles rule for screenrecord dir"
grep -q 'user-tmpfiles.d/omamobile-screenrecord.conf' install install.ours || fail "install stages user-tmpfiles rule"
grep -q 'command: \["mkdir", "-p", "-m", "0700", root.recStateDir\]' plugins/omamobile.bar/Bar.qml || fail "Bar.qml creates recStateDir before watching"
grep -q 'path: root.recDirReady ? (root.recStateDir + "/started") : ""' plugins/omamobile.bar/Bar.qml || fail "recFile waits for recDirReady"
grep -q 'every 60 s idle' plugins/omamobile.bar/Bar.qml || fail "Bar.qml comment matches 60 s idle timer"
pass "screenrecord watch dir ready before FileView"
