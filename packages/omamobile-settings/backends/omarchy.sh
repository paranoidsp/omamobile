#!/bin/bash
# SPDX-License-Identifier: MIT
# Settings backed by Omarchy's own commands, for the ones that are not already "show or set" (those are called
# directly from the fragment). Prints the plain value on get; set exits 0 when done, or prints {"error":...} with
# exit 2. Booleans are on/off, as omamobile-set passes them.
#   omarchy.sh get KEY          omarchy.sh set KEY VALUE         omarchy.sh choices KEY
# Keys: nightlight dnd bluetooth wifi wifi_band theme font power_profile
# OMARCHY_BIN and OMARCHY_THEME_DIRS (tests): fake omarchy/omarchy-shell commands and theme dirs stand in.
set -euo pipefail
[[ -z ${OMARCHY_BIN:-} ]] || PATH=$OMARCHY_BIN:$PATH
verb=${1:-}; key=${2:-}; value=${3:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
onoff() { [[ $1 == on || $1 == off ]] || fail "on or off"; }
json_field() { python3 -c 'import json,sys; v=json.load(sys.stdin).get(sys.argv[1]); print(("on" if v else "off") if isinstance(v,bool) else v)' "$1"; }
themes() {
  local d
  for d in ${OMARCHY_THEME_DIRS:-/usr/share/omarchy/themes "$HOME/.config/omarchy/themes"}; do ls -1 "$d" 2>/dev/null || true; done | sort -u
}

case "$verb $key" in
  "get nightlight") omarchy toggle nightlight --status | json_field enabled ;;
  "set nightlight")
    onoff "$value"
    now=$(omarchy toggle nightlight --status | json_field enabled)
    [[ $now == "$value" ]] || omarchy toggle nightlight >/dev/null ;;
  "get dnd") omarchy-shell notifications isDnd ;;
  "set dnd") onoff "$value"; omarchy-shell notifications setDnd "$value" >/dev/null ;;
  "get bluetooth") if omarchy bluetooth power is-on >/dev/null 2>&1; then echo on; else echo off; fi ;;
  "set bluetooth") onoff "$value"; omarchy bluetooth power "$value" >/dev/null ;;
  "get wifi") omarchy network wifi status --json | json_field radio ;;
  "set wifi") onoff "$value"; omarchy network wifi "$value" >/dev/null ;;
  "get wifi_band") omarchy network wifi band --json | json_field selected ;;
  "set wifi_band")
    [[ $value =~ ^(auto|2\.4|5|6)$ ]] || fail "auto, 2.4, 5 or 6"
    omarchy network wifi band "$value" >/dev/null ;;
  "get theme") cat "$HOME/.local/state/omarchy/current/theme.name" ;;
  "choices theme") themes ;;
  "set theme")
    themes | grep -qxF -- "$value" || fail "no theme $value"
    omarchy theme set "$value" >/dev/null ;;
  "get font") omarchy font current ;;
  "choices font") omarchy font list ;;
  "set font")
    omarchy font list | grep -qxF -- "$value" || fail "no font $value"
    omarchy font set "$value" >/dev/null ;;
  "get power_profile") omarchy powerprofiles list --active-state | awk -F'\t' '$2 == 1 { print $1 }' ;;
  "choices power_profile") omarchy powerprofiles list ;;
  "set power_profile")
    omarchy powerprofiles list | grep -qxF -- "$value" || fail "no power profile $value"
    # the phone is the same machine on the charger and off it: one profile for both
    omarchy powerprofiles set ac "$value" >/dev/null && omarchy powerprofiles set battery "$value" >/dev/null ;;
  *) fail "usage: omarchy.sh get|set|choices KEY [VALUE]" ;;
esac
