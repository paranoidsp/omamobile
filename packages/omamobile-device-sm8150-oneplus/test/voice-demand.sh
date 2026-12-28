#!/bin/bash
# Tests with a made-up voxtype and systemctl: no microphone, nothing on the phone is touched.   test/voice-demand.sh
set -u
here=$(cd "$(dirname "$0")/../voice" && pwd); T=$(mktemp -d); trap 'touch $T/run/die; sleep 0.3; rm -rf "$T"' EXIT
export XDG_RUNTIME_DIR=$T/run XDG_STATE_HOME=$T/state HOME=$T FAKE=$T VOICE_DEMAND=$here/voice-demand VOXTYPE_REAL=$T/bin/voxtype
export PATH=$T/bin:$PATH LOAD=0.3
mkdir -p "$T"/{bin,run/voxtype,state/omamobile}
cat >"$T/bin/voxtype" <<'X'
#!/bin/bash
R=$XDG_RUNTIME_DIR/voxtype
case "$1 ${2-}" in
  "daemon ") sleep "$LOAD"; echo $$ >$R/pid; echo -n idle >$R/state
    trap 'rm -f $R/pid $R/state; exit' TERM
    while [[ ! -e $XDG_RUNTIME_DIR/die ]]; do sleep 0.05; done ;;
  "record start") echo "start ${*:3}" >>$FAKE/log; (sleep 0.1; echo -n recording >$R/state) & ;;
  "record toggle") echo toggle >>$FAKE/log; (sleep 0.1; echo -n recording >$R/state) & ;;
  "record stop"|"record cancel") echo "$2" >>$FAKE/log; echo -n idle >$R/state ;;
  "meeting status") [[ -e $FAKE/meeting ]] && echo "Meeting in progress" || echo "No meeting currently in progress." ;;
  *) echo "passed: $*" ;;
esac
X
cat >"$T/bin/systemctl" <<'X'
#!/bin/bash
R=$XDG_RUNTIME_DIR/voxtype; a=" $* "
# A stopped daemon that nothing reaps (a container whose first process doesn't) is a zombie: kill -0 still finds it
up() { local s; [[ -e $FAKE/daemon ]] && { s=$(<"/proc/$(<$FAKE/daemon)/stat"); } 2>/dev/null && [[ ${s##*) } != Z* ]]; }
case $a in
  *" is-enabled "*) [[ -e $FAKE/enabled ]] && echo enabled || echo disabled ;;
  *" is-active "*) up ;;
  *" disable "*) rm -f $FAKE/enabled ;;
  *" enable "*) touch $FAKE/enabled ;;
  *" restart voxtype-idle"*) echo idle-armed >>$FAKE/log ;;
  *" start voxtype.service "*) up || { echo up >>$FAKE/log; setsid voxtype daemon 7>&- 8>&- >/dev/null 2>&1 & echo $! >$FAKE/daemon; } ;;
  *" stop voxtype.service "*) up && { echo down >>$FAKE/log; kill "$(<$FAKE/daemon)"; while up; do sleep 0.02; done; } ;;
esac
X
printf '#!/bin/sh\necho "note $3" >>$FAKE/log\n' >"$T/bin/notify-send"
chmod +x "$T"/bin/*
vox=$here/voxtype; bad=0
fresh() { systemctl --user stop voxtype.service; rm -f "$T/enabled" "$T/meeting" "$T/state/omamobile/reading-mode.json"; : >"$T/log"; }
is() { local got; got=$(tr '\n' '|' <"$T/log"); if [[ $got == "$2" ]]; then echo "ok   $1"; else echo "FAIL $1: $got, not $2"; bad=1; fi; }
eq() { if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: '$2', not '$3'"; bad=1; fi; }

fresh; $vox record start --no-osd "--file=/a b"; is "a press starts the daemon, then records" "up|start --no-osd --file=/a b|"
$vox record stop; $vox record start x; is "with the daemon up it records at once" "up|start --no-osd --file=/a b|stop|start x|"
fresh; $vox record start & sleep 0.1; $vox record start; wait $!; is "the same press twice while starting records once" "up|start |"
fresh; $vox record start & sleep 0.1; $vox record cancel; wait; is "cancelled while starting: no recording" "up|"
$vox record start; is "and the next press works" "up|start |"
fresh; $vox record toggle & sleep 0.1; $vox record toggle; wait; is "toggle twice while starting: no recording" "up|"
fresh; $vox record start & while ! grep -q start "$T/log"; do sleep 0.01; done; $vox record stop; wait; is "stop right after the start finds the recording" "up|start |stop|"
fresh; echo '{"on": true}' >"$T/state/omamobile/reading-mode.json"; $vox record start; eq "reading mode: refused" $? 1; is "reading mode says so, nothing starts" "note Voice typing is off in reading mode|"
fresh; LOAD=1.5 VOICE_START_MS=300 $vox record start; eq "too slow: an error" $? 1; sleep 1.5; is "too slow: no late recording, a notice when ready" "up|note Voice typing is ready|"
fresh; eq "other commands are passed on" "$($vox -q transcribe f)" "passed: -q transcribe f"

VD=$here/voice-demand; export VOICE_IDLE_S=2
fresh; systemctl --user start voxtype.service; timeout 8 $VD idle >/dev/null; eq "idle: ends" $? 0; is "idle: stops after the time" "up|down|"
fresh; $vox record start; timeout 5 $VD idle; eq "never while recording" $? 124; is "still up" "up|start |"
fresh; touch "$T/meeting"; systemctl --user start voxtype.service; timeout 6 $VD idle; eq "never in a meeting" $? 124; is "still up" "up|"
fresh; systemctl --user start voxtype.service; $VD idle >/dev/null & sleep 1.5; $vox record start; sleep 2; is "used meanwhile: stays up" "up|start |"; $vox record stop; wait $!; is "2 s after the last use it stops" "up|start |stop|down|"
fresh; touch "$T/enabled"; systemctl --user start voxtype.service; timeout 5 $VD idle; eq "setting off: never stopped" $? 0; is "still up" "up|"
fresh; touch "$T/enabled"; systemctl --user start voxtype.service
$VD set on; eq "set on" "$($VD get)" on; is "a running daemon gets its end" "up|idle-armed|"
fresh; $VD set off; eq "set off" "$($VD get)" off; is "set off starts it" "up|"
fresh; echo '{"on": true}' >"$T/state/omamobile/reading-mode.json"; $VD set off; is "set off in reading mode doesn't start it" ""
exit $bad
