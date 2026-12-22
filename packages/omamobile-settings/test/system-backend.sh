#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/system.sh with stand-ins for the quick settings' scripts, iw, timedatectl, omamobile-update and root.sh:
# each key reads and writes through the right one, and bad values never reach root.sh.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
f=$t/fake; mkdir -p "$f" "$t/s"
export SYSTEM_SH_FAKE=$f S=$t/s
cat >"$f/tile-state.sh" <<'F'
for k in hotspot data airplane; do echo "$k=$(cat $S/$k 2>/dev/null || echo off)"; done
if [ -f $S/data_status ]; then echo "data_status=$(cat $S/data_status)"; fi
F
cat >"$f/tile-action.sh" <<'F'
k=$1; [ "$k" = mobile-data ] && k=data; echo "$2" > $S/$k
F
printf '#!/bin/sh\necho "$@" >> $S/root; [ "$1" = wifi_powersave ] && echo "$2" > $S/ps; [ "$1" = timezone ] && echo "$2" > $S/tz; exit 0\n' >"$f/root.sh"
printf '#!/bin/sh\necho "Power save: $(cat $S/ps 2>/dev/null || echo off)"\n' >"$f/iw"
printf '#!/bin/sh\ncase "$1" in show) cat $S/tz 2>/dev/null || echo UTC ;; list-timezones) printf "Asia/Kolkata\\nEurope/Berlin\\nUTC\\n" ;; esac\n' >"$f/timedatectl"
printf '#!/bin/sh\necho "{\\"name\\": \\"stable\\", \\"server\\": \\"x\\", \\"error\\": \\"\\"}"\n' >"$f/omamobile-update"
chmod 755 "$f"/*
b=$here/backends/system.sh
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }
for k in hotspot mobile_data airplane wifi_powersave; do
  "$b" set $k on >/dev/null; [[ $("$b" get $k) == on ]] || no "$k on"
  "$b" set $k off >/dev/null; [[ $("$b" get $k) == off ]] || no "$k off"
done
ok "hotspot, mobile data, airplane and Wi-Fi power saving round-trip"
echo "No SIM" > $S/data_status
o=$("$b" get mobile_data || true); [[ $o == *'"no SIM in this phone"'* ]] || no "no SIM: mobile data not available ($o)"
rm -f $S/data_status; ok "no SIM: mobile data is not available"
# omamobile-set build --stream shares one run of the tiles' script between a page's probes; a line is used when it
# comes, and a tile the script does not print does not wait for ever
mkdir "$t/share"; cp "$f/tile-state.sh" "$t/tiles.keep"
printf 'echo run >>"$S/tile-runs"; echo airplane=on; sleep 1; echo hotspot=off; echo data=on\n' >"$f/tile-state.sh"
export OMAMOBILE_TILE_CACHE=$t/share
t0=$(date +%s%N); a=$("$b" get airplane); first=$(( ($(date +%s%N) - t0) / 1000000 ))
"$b" get hotspot >"$t/h" & "$b" get mobile_data >"$t/m" & wait
unset OMAMOBILE_TILE_CACHE
[[ $a == on && $(<"$t/h") == off && $(<"$t/m") == on && $(wc -l <"$S/tile-runs") == 1 ]] || no "shared tiles: $a $(<"$t/h") $(<"$t/m") runs $(wc -l <"$S/tile-runs")"
((first < 900)) || no "airplane waited for the whole script ($first ms)"
mv "$t/tiles.keep" "$f/tile-state.sh"; ok "a page's probes share one run of the tiles' script"
"$b" set timezone Europe/Berlin; [[ $("$b" get timezone) == Europe/Berlin ]] || no tz; ok "time zone"
[[ $("$b" choices timezone | wc -l) == 3 ]] || no "tz choices"; ok "time zone choices are timedatectl's list"
[[ $("$b" get update_channel) == stable ]] || no channel; ok "update channel reads omamobile-update's"
: >"$S/root"
for bad in "timezone Mars/Olympus" "wifi_powersave maybe" "hotspot 1"; do "$b" set $bad >/dev/null 2>&1 && no "accepted $bad"; done
[[ ! -s $S/root ]] || no "a bad value reached root.sh"; ok "bad values are refused before root.sh"
echo "1..$n"
