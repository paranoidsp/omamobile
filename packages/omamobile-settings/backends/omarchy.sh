#!/bin/bash
# SPDX-License-Identifier: MIT
# Settings backed by Omarchy's own commands, for the ones that are not already "show or set" (those are called
# directly from the fragment). Prints the plain value on get; set exits 0 when done, or prints {"error":...} with
# exit 2. Booleans are on/off, as omamobile-set passes them.
#   omarchy.sh get KEY          omarchy.sh set KEY VALUE         omarchy.sh choices KEY
# Keys: nightlight dnd bluetooth wifi wifi_band theme font power_profile; choices scale
# OMARCHY_BIN, OMARCHY_THEME_DIRS and OMAMOBILE_TILE_ACTION (tests): fake omarchy/omarchy-shell commands and theme dirs stand in.
set -euo pipefail
[[ -z ${OMARCHY_BIN:-} ]] || PATH=$OMARCHY_BIN:$PATH
export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}   # the session sets it; over ssh omarchy-shell needs it
# Omarchy's toggles start helpers in the background (night light: setsid uwsm-app -- hyprsunset &), which would keep
# omamobile-set's pipe open until its timeout: every change runs with its stdio on /dev/null.
q() { "$@" >/dev/null 2>&1 </dev/null; }
wifi_nm() { ! command -v omarchy-network-wifi >/dev/null && command -v nmcli >/dev/null; }  # older Omarchy (4.5)
verb=${1:-}; key=${2:-}; value=${3:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
onoff() { [[ $1 == on || $1 == off ]] || fail "on or off"; }
json_field() { python3 -c 'import json,sys; v=json.load(sys.stdin).get(sys.argv[1]); print(("on" if v else "off") if isinstance(v,bool) else v)' "$1"; }
themes() {
  local d
  for d in ${OMARCHY_THEME_DIRS:-/usr/share/omarchy/themes "$HOME/.config/omarchy/themes"}; do ls -1 "$d" 2>/dev/null || true; done | sort -u
}

case "$verb $key" in
  "get nightlight")   # still darkened after Omarchy's own switch counts as on
    "${BASH_SOURCE[0]%/*}/nightlight.py" status ;;
  "set nightlight")
    onoff "$value"
    q "${BASH_SOURCE[0]%/*}/nightlight.py" switch "$value" || fail "the night light did not change" ;;
  "get dnd") omarchy-shell notifications isDnd ;;
  "set dnd")   # and the ringer, by the quick settings tile's own script
    onoff "$value"; q omarchy-shell notifications setDnd "$value"
    tile=${OMAMOBILE_TILE_ACTION:-/usr/share/omamobile/shell/plugins/omamobile.quicksettings/tile-action.sh}
    [[ ! -e $tile ]] || q sh "$tile" dnd "$value" || fail "the sound mode did not change" ;;
  "get bluetooth") if omarchy bluetooth power is-on >/dev/null 2>&1; then echo on; else echo off; fi ;;
  "set bluetooth") onoff "$value"; q omarchy bluetooth power "$value" ;;
  "get wifi") if wifi_nm; then [[ $(nmcli radio wifi) == enabled ]] && echo on || echo off; else omarchy network wifi status --json | json_field radio; fi ;;
  "set wifi") onoff "$value"; if wifi_nm; then q nmcli radio wifi "$value"; else q omarchy network wifi "$value"; fi ;;
  "get wifi_band") omarchy network wifi band --json | json_field selected ;;
  "set wifi_band")
    [[ $value =~ ^(auto|2\.4|5|6)$ ]] || fail "auto, 2.4, 5 or 6"
    q omarchy network wifi band "$value" ;;
  "get theme") cat "$HOME/.local/state/omarchy/current/theme.name" ;;
  "choices theme") themes ;;
  "set theme")
    themes | grep -xF -- "$value" >/dev/null || fail "no theme $value"
    q omarchy theme set "$value" ;;
  "get font") omarchy font current ;;
  "choices font") omarchy font list ;;
  "set font")
    omarchy font list | grep -xF -- "$value" >/dev/null || fail "no font $value"
    q omarchy font set "$value"
    # Omarchy's command covers the terminals, the shell and fontconfig's "monospace" (Qt, web pages); GTK's own apps
    # ask GNOME's key instead, "NAME SIZE": the name changes, the size stays
    gnome=(org.gnome.desktop.interface monospace-font-name)
    if old=$(gsettings get "${gnome[@]}" 2>/dev/null); then
      size=11; [[ $old =~ \ ([0-9]+(\.[0-9]+)?)\'$ ]] && size=${BASH_REMATCH[1]}
      gsettings set "${gnome[@]}" "$value $size" || true
    fi ;;
  "get power_profile")
    # the daemon's own answer (10-30 ms); powerprofilesctl, behind Omarchy's command, loads Python and GObject for it (0.6 s)
    if [[ -z ${OMARCHY_BIN:-} ]] && p=$(busctl --system --timeout=3 get-property net.hadess.PowerProfiles /net/hadess/PowerProfiles net.hadess.PowerProfiles ActiveProfile 2>/dev/null) \
      && [[ $p =~ ^s\ \"([a-z-]+)\"$ ]]; then echo "${BASH_REMATCH[1]}"; exit 0; fi
    omarchy powerprofiles list --active-state | awk -F'\t' '$2 == 1 { print $1 }' ;;
  "choices power_profile") omarchy powerprofiles list ;;
  "set power_profile")
    omarchy powerprofiles list | grep -xF -- "$value" >/dev/null || fail "no power profile $value"
    # the phone is the same machine on the charger and off it: one profile for both
    q omarchy powerprofiles set ac "$value" && q omarchy powerprofiles set battery "$value" ;;
  "choices scale")
    # the scales Hyprland can show exactly on the built-in panel (as omarchy-hyprland-monitor-scaling cleans them:
    # 120*scale must divide gcd(width, height)*120), from 1.25 to 4, with at most two decimals: a few clean steps
    # instead of a slider whose in-between values would be snapped to something else
    hyprctl monitors -j | python3 -c '
import json, math, sys
ms = json.load(sys.stdin)
m = next((x for x in ms if x["name"].startswith(("DSI", "eDP"))), None) or next((x for x in ms if x.get("focused")), ms[0])
g = math.gcd(m["width"], m["height"]) * 120
for k in range(150, 481):
    s = k / 120
    if g % k == 0 and round(s, 2) == s:
        print("%g" % s)' ;;
  *) fail "usage: omarchy.sh get|set|choices KEY [VALUE]" ;;
esac
