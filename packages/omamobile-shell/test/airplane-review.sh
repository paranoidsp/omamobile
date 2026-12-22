#!/bin/bash
# SPDX-License-Identifier: MIT
# galadriel, 2026-12-23: airplane mode tapped while ModemManager doesn't answer (it is restarting: sim-watch,
# ims-check and modem-guard all do that), and the VoLTE check after a start in airplane mode.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; export T=$t; bad=0
ok() { echo "ok - $1"; }; no() { echo "not ok - $1"; bad=1; }
stub() { printf '#!/bin/bash\n%s\n' "$2" >"$t/bin/$1"; chmod +x "$t/bin/$1"; }
mkdir -p "$t/bin" "$t/basic" "$t/home"
for c in bash sh awk sort cat head grep mkdir rm timeout tr sed; do ln -s "$(command -v $c)" "$t/basic/$c"; done
printf 'wlan unblocked\nbluetooth unblocked\n' >"$t/rf"; echo on >"$t/wwan"; echo on >"$t/power"
stub rfkill 'case $1 in -rn) cat "$T/rf" ;; block|unblock) sed -i "s/^$2 .*/$2 $1ed/" "$T/rf" ;; esac'
stub nmcli '[[ $* == "radio wwan "* ]] && echo "$3" >"$T/wwan"; exit 0'
stub mmcli '[[ -e $T/mm-restarting ]] && exit 1
case "$*" in *power-state-low*) echo low >"$T/power" ;; *--enable*) echo on >"$T/power" ;;
*-J*) printf "{\"power-state\":\"%s\"}\n" "$(cat "$T/power")" ;; *-K*) printf "modem.generic.state : registered\nmodem.generic.power-state : %s\n" "$(cat "$T/power")" ;; esac'
q=omamobile-shell/plugins/omamobile.quicksettings
run() { env -i T="$t" HOME="$t/home" OMAMOBILE_ROOT_ACTIONS="$t/none" PATH="$t/bin:$t/basic" sh "$q/$1" "${@:2}" 2>/dev/null; }
air() { run tile-state.sh | sed -n 's/^airplane=//p'; }
: >"$t/mm-restarting"; run tile-action.sh airplane on; rc=$?
if [[ $rc == 0 && $(air) == on && $(<"$t/power") == on ]]; then no "tapped on while ModemManager restarts: the tile says on, the modem transmits"; else ok "tile while ModemManager restarts"; fi
rm "$t/mm-restarting"
if [[ $rc == 0 && $(<"$t/wwan") == on ]]; then no "and nothing keeps it for later: the mobile switch was never turned off (after: tile $(air), modem $(<"$t/power"))"; else ok "the wish is kept, or refused"; fi

# started in airplane mode, then off: ModemManager's modem is still 'failed' (no SIM session) until sim-watch has been
rm -f "$t/n"; stub sleep 'exit 0'; stub systemctl 'echo "$*" >>"$T/calls"'
stub mmcli '[[ $* == *-K* ]] || exit 0; n=$(cat "$T/n" 2>/dev/null || echo 0); echo $((n+1)) >"$T/n"
echo "modem.generic.sim : /SIM/0"; echo "modem.generic.state : $( ((n<2)) && echo failed || echo registered)"'
stub ims 'exit 1'
PATH="$t/bin:$PATH" IMS_STATUS="$t/bin/ims" OP7T_CALL_AUDIO_STATE=$t/none IMS_SETTLE=10 omamobile-device-hotdogb/libexec/ims-check 2>&1 | sed 's/^/#   /'
grep -qs "restart 81voltd" "$t/calls" && ok "VoLTE is repaired after a start in airplane mode" || no "VoLTE check gives up at once after a start in airplane mode, and nothing starts it again"
exit $bad
