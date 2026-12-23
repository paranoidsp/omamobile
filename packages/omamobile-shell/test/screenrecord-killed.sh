#!/bin/bash
# SPDX-License-Identifier: MIT
# A recording whose supervisor is gone must end by itself: nothing else watches the lock, the dark screen or the time, so the
# microphone would go on in the pocket. And when both get SIGTERM (the shell's service restarts), the sound modules and the red
# chip must go too: their loopback holds the microphone open.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
rc=0; bad() { printf 'not ok - %s\n' "$1" >&2; rc=1; }
t=$(mktemp -d); export T=$t
# the stand-ins of screenrecord.sh, without its tests
sed -n '/^rec=/,/^reset() /p' test/screenrecord.sh >"$t/stand-ins"
fail() { bad "$1"; exit 1; }
trap 'pkill -INT -f "$t/bin/wf-recorder" || true; sleep 1; rm -rf "$t"' EXIT
. "$t/stand-ins"
gone() { local i; for i in $(seq 1 80); do pgrep -f "$t/bin/wf-recorder" >/dev/null || return 0; sleep 0.1; done; return 1; }

begin --audio both
pkill -KILL -f "$rec supervise"
if gone; then echo "ok - a killed supervisor ends the recording"; else bad "the supervisor was killed 8 s ago and the recording goes on, with the microphone"; fi
reset

begin --audio both
pkill -TERM -f "$rec supervise"; pkill -TERM -f "$t/bin/wf-recorder"
gone || bad "the recorder ignored SIGTERM"
sleep 3
[[ ! -s $t/mods ]] || bad "after SIGTERM to both, the microphone's loopback is still loaded: $(wc -l <"$t/mods") modules"
[[ ! -e $t/run/omamobile-screenrecord/started ]] || bad "after SIGTERM to both, the red chip stays"
exit $rc
