#!/bin/bash
# SPDX-License-Identifier: MIT
# display.autobrightness and display.autobrightness_bias.
#   autobrightness.sh get on|bias        set on on|off        set bias N (-30..30)
# on: the user unit omamobile-autobrightness.service, enabled and running; bias: "bias=N" in
# $XDG_CONFIG_HOME/omamobile/autobrightness.conf, which the daemon rereads every second.
# AUTOBRIGHTNESS_FAKE (tests): a directory whose systemctl stand-in is used.
set -euo pipefail
[[ -z ${AUTOBRIGHTNESS_FAKE:-} ]] || PATH=$AUTOBRIGHTNESS_FAKE:$PATH
verb=${1:-}; key=${2:-}; value=${3:-}
unit=omamobile-autobrightness.service
conf=${XDG_CONFIG_HOME:-$HOME/.config}/omamobile/autobrightness.conf
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
case "$verb $key" in
  "get on") systemctl --user is-enabled --quiet "$unit" 2>/dev/null && echo on || echo off ;;
  "set on")
    case $value in
      on) systemctl --user enable --now "$unit" >/dev/null 2>&1 || fail "could not start auto-brightness" ;;
      off) systemctl --user disable --now "$unit" >/dev/null 2>&1 || fail "could not stop auto-brightness" ;;
      *) fail "on or off" ;;
    esac ;;
  "get bias") v=$(sed -n 's/^bias=//p' "$conf" 2>/dev/null | head -n1); echo "${v:-0}" ;;
  "set bias")
    [[ $value =~ ^-?[0-9]+$ ]] && (( value >= -30 && value <= 30 )) || fail "a whole number from -30 to 30"
    mkdir -p "${conf%/*}"; printf 'bias=%d\n' "$value" >"$conf.new"; mv -f "$conf.new" "$conf" ;;
  *) fail "usage: autobrightness.sh get on|bias | set on|bias VALUE" ;;
esac
