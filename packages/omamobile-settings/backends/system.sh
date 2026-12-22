#!/bin/bash
# SPDX-License-Identifier: MIT
# System settings: reads run as the user; changes that need root go through root.sh (the S4 helper), and the
# radios go through the quick settings' own scripts, so a tile and the Settings app always agree.
#   system.sh get KEY     system.sh set KEY VALUE     system.sh choices KEY
# Keys: wifi_powersave timezone update_channel hotspot mobile_data airplane
# SYSTEM_SH_FAKE (tests): a directory of stand-ins put first on PATH, and the tiles' scripts and root.sh are run
# from it too.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
tiles=/usr/share/omamobile/shell/plugins/omamobile.quicksettings
root_sh=$here/root.sh
if [[ -n ${SYSTEM_SH_FAKE:-} ]]; then PATH=$SYSTEM_SH_FAKE:$PATH; tiles=$SYSTEM_SH_FAKE; root_sh=$SYSTEM_SH_FAKE/root.sh; fi
verb=${1:-}; key=${2:-}; value=${3:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
onoff() { [[ $1 == on || $1 == off ]] || fail "on or off"; }
wlan() { local d; for d in /sys/class/net/*/wireless; do [[ -e $d ]] && { d=${d%/wireless}; echo "${d##*/}"; return; }; done; [[ -z ${SYSTEM_SH_FAKE:-} ]] || echo wlan0; }
tile() {  # tile KEY: the quick settings' value for it (on/off/none)
  if [[ -d ${OMAMOBILE_TILE_CACHE:-} ]]; then shared_tile "$1"; return; fi
  sh "$tiles/tile-state.sh" 2>/dev/null | sed -n "s/^$1=//p" | head -n1
}
# One page asks for several tiles at once, and every tile-state.sh run reads all of them (the Connectivity page ran it
# 7 times). omamobile-set build --stream gives its probes a scratch directory: the first one here runs the script
# once, the others read the same output, each as soon as its own line is there.
shared_tile() {
  local d=$OMAMOBILE_TILE_CACHE v
  if mkdir "$d/lock" 2>/dev/null; then
    { setsid timeout 20 sh "$tiles/tile-state.sh" >"$d/out"; : >"$d/done"; } </dev/null >/dev/null 2>&1 &
  fi
  while [[ -d $d ]]; do
    local ended=''; [[ -e $d/done ]] && ended=1   # looked at before the read: nothing is written after it
    v=$(sed -n "s/^$1=//p;T;q" "$d/out" 2>/dev/null || true)
    if [[ -n $v ]]; then echo "$v"; return; fi
    [[ -z $ended ]] || return 0
    sleep 0.03
  done
}

case "$verb $key" in
  "get wifi_powersave")
    d=$(wlan); [[ -n $d ]] || fail "no Wi-Fi"
    iw dev "$d" get power_save | awk '{ print $NF }' ;;
  "set wifi_powersave") onoff "$value"; "$root_sh" wifi_powersave "$value" ;;
  "get timezone") timedatectl show -p Timezone --value ;;
  "choices timezone") timedatectl list-timezones ;;
  "set timezone") timedatectl list-timezones | grep -xF -- "$value" >/dev/null || fail "no time zone $value"; "$root_sh" timezone "$value" ;;
  "get update_channel") omamobile-update channel --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["name"])' ;;
  "set update_channel") "$root_sh" update_channel "$value" ;;
  "get hotspot") v=$(tile hotspot); [[ $v == on || $v == off ]] || fail "no hotspot here"; echo "$v" ;;
  "set hotspot") onoff "$value"; sh "$tiles/tile-action.sh" hotspot "$value" >/dev/null 2>&1 || fail "the hotspot did not switch $value" ;;
  # no SIM (the tile's data_status "No SIM"): not available, rather than an off switch that fails when tapped
  # (OP7 2026-12-22: "the backend refused on: mobile data did not switch on")
  "get mobile_data") [[ $(tile data_status) == "No SIM" ]] && fail "no SIM in this phone"
    v=$(tile data); [[ $v == on || $v == off ]] || fail "no mobile data here"; echo "$v" ;;
  "set mobile_data") onoff "$value"; sh "$tiles/tile-action.sh" mobile-data "$value" >/dev/null 2>&1 || { st=$(tile data_status); fail "mobile data did not switch $value${st:+ ($st)}"; } ;;
  "get airplane") v=$(tile airplane); [[ $v == on || $v == off ]] || fail "no radios here"; echo "$v" ;;
  "set airplane") onoff "$value"; why=$(AIRPLANE_WAIT=6 sh "$tiles/tile-action.sh" airplane "$value" 2>&1 >/dev/null) || { why=${why##*tile-action.sh: }; fail "airplane mode did not switch $value${why:+ (${why//[\"\\]/})}"; } ;;
  *) fail "usage: system.sh get|set|choices KEY [VALUE]" ;;
esac
