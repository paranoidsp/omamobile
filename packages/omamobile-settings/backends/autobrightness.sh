#!/bin/bash
# SPDX-License-Identifier: MIT
# display.autobrightness and display.autobrightness_bias.
#   autobrightness.sh get on|bias        set on on|off        set bias N (-30..30)
# Both live in $XDG_CONFIG_HOME/omamobile/autobrightness.conf ("on=1|0", "bias=N"), which the daemon
# (omamobile-autobrightness.service, always wanted by the graphical session; it idles while off and exits 3 without a
# light sensor) rereads every second. Without "on=" the device default
# /usr/share/omamobile/autobrightness.default applies, else off. The daemon also writes bias itself when the
# brightness slider moves the backlight (Android-style).
set -euo pipefail
verb=${1:-}; key=${2:-}; value=${3:-}
conf=${XDG_CONFIG_HOME:-$HOME/.config}/omamobile/autobrightness.conf
dflt=${AUTOBRIGHTNESS_DEFAULT:-/usr/share/omamobile/autobrightness.default}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
val() { [[ -r $2 ]] && sed -n "s/^$1=//p" "$2" | head -n1 || true; }
put() {  # put KEY VALUE: replace or add one line
  mkdir -p "${conf%/*}"
  { grep -v "^$1=" "$conf" 2>/dev/null || true; printf '%s=%s\n' "$1" "$2"; } >"$conf.new"; mv -f "$conf.new" "$conf"
}
case "$verb $key" in
  "get on") v=$(val on "$conf"); [[ -n $v ]] || v=$(val on "$dflt"); [[ $v == 1 ]] && echo on || echo off ;;
  "set on")
    case $value in
      on) put on 1 ;;
      off) put on 0 ;;
      *) fail "on or off" ;;
    esac ;;
  "get bias") v=$(val bias "$conf"); echo "${v:-0}" ;;
  "set bias")
    [[ $value =~ ^-?[0-9]+$ ]] && (( value >= -30 && value <= 30 )) || fail "a whole number from -30 to 30"
    put bias "$value" ;;
  *) fail "usage: autobrightness.sh get on|bias | set on|bias VALUE" ;;
esac
