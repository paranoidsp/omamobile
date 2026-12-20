#!/bin/bash
# SPDX-License-Identifier: MIT
# Keyboard and location settings, through the tools the phone already uses for them.
#   input.sh get|set|choices KEY [VALUE]
#   layout     the on-screen keyboard's language: omamobile-keyboard-languages (what the globe key's sheet runs)
#   osk        the on-screen keyboard itself (org.gnome.desktop.a11y.applications screen-keyboard-enabled)
#   location   location for apps: omamobile-gnss on|off where it is installed (the Location tile's command), else
#              every geoclue source off through root.sh (the S4 helper)
#   autocorrect, suggestions   squeekboard's own keys (sm.puri.Squeekboard), where its schema has them
#   rotation   auto-rotate: the rotation-lock file omamobile-autorotate and the Rotation lock tile use
# INPUT_FAKE (tests): a directory of stand-ins put first on PATH.
set -euo pipefail
[[ -z ${INPUT_FAKE:-} ]] || PATH=$INPUT_FAKE:$PATH
verb=${1:-}; key=${2:-}; value=${3:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
onoff() { [[ $1 == on || $1 == off ]] || fail "on or off"; }
bool() { [[ $1 == true ]] && echo on || echo off; }
tf() { [[ $1 == on ]] && echo true || echo false; }
langs() { omamobile-keyboard-languages list; }

case "$verb $key" in
  "get layout") langs | python3 -c 'import json,sys; print(json.load(sys.stdin)["current"])' ;;
  "choices layout") langs | python3 -c 'import json,sys; d=json.load(sys.stdin); [print(r["name"]) for r in d["sources"] + d["available"]]' ;;
  "set layout")
    langs | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(sys.argv[1] not in [r["name"] for r in d["sources"] + d["available"]])' "$value" \
      || fail "the keyboard has no layout $value"
    omamobile-keyboard-languages set "$value" >/dev/null ;;
  "get osk") bool "$(gsettings get org.gnome.desktop.a11y.applications screen-keyboard-enabled)" ;;
  "set osk") onoff "$value"; gsettings set org.gnome.desktop.a11y.applications screen-keyboard-enabled "$(tf "$value")" ;;
  "get location")
    if command -v omamobile-gnss >/dev/null; then
      omamobile-gnss status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["location"])'
    else [[ -e ${INPUT_FAKE:-}/etc/geoclue/conf.d/99-omamobile-settings-location.conf ]] && echo off || echo on; fi ;;
  "set location")
    onoff "$value"
    if command -v omamobile-gnss >/dev/null; then omamobile-gnss "$value" >/dev/null   # what the Location tile runs
    else "${INPUT_FAKE:-$(dirname -- "${BASH_SOURCE[0]}")}/root.sh" location "$value"; fi ;;
  "get rotation") [[ -e ${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/rotation-lock ]] && echo off || echo on ;;
  "set rotation")
    onoff "$value"; f=${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/rotation-lock
    # as the quick settings' Rotation lock tile does it
    if [[ $value == on ]]; then rm -f "$f"; [[ -n ${INPUT_FAKE:-} ]] || systemctl --user enable --now omamobile-autorotate.service >/dev/null 2>&1 || true
    else mkdir -p "${f%/*}" && : >"$f"; fi ;;
  "get autocorrect"|"get suggestions") bool "$(gsettings get sm.puri.Squeekboard "$key")" ;;
  "set autocorrect"|"set suggestions") onoff "$value"; gsettings set sm.puri.Squeekboard "$key" "$(tf "$value")" ;;
  *) fail "usage: input.sh get|set|choices KEY [VALUE]" ;;
esac
