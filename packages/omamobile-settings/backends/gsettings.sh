#!/bin/bash
# SPDX-License-Identifier: MIT
# Generic GSettings backend: any package's settings.d entry can map a setting to a
# key of its own schema without shipping code (docs/decisions/2026-12-20-third-party-settings.md).
#   gsettings.sh get SCHEMA KEY
#   gsettings.sh set SCHEMA KEY VALUE
# Booleans read and write as on/off (the settings core's bool type); integers, doubles and
# strings pass through (strings without their quotes; a key with fixed choices is one). Other GVariant types are refused.
# GSETTINGS_FAKE (tests): a directory with a gsettings stand-in, put first on PATH.
set -euo pipefail
[[ -z ${GSETTINGS_FAKE:-} ]] || PATH=$GSETTINGS_FAKE:$PATH
verb=${1:-}; schema=${2:-}; key=${3:-}; value=${4:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
[[ -n $schema && -n $key ]] || fail "usage: gsettings.sh get|set SCHEMA KEY [VALUE]"
[[ $schema =~ ^[A-Za-z0-9._-]+$ && $key =~ ^[A-Za-z0-9._-]+$ ]] || fail "bad schema or key"
type=$(gsettings range "$schema" "$key" 2>/dev/null | sed -n '1{s/^type //p;s/^enum$/s/p}') || true
[[ -n $type ]] || fail "$schema has no key $key"
case "$verb $type" in
  "get b") [[ $(gsettings get "$schema" "$key") == true ]] && echo on || echo off ;;
  "set b") [[ $value == on || $value == off ]] || fail "on or off"
           gsettings set "$schema" "$key" "$([[ $value == on ]] && echo true || echo false)" ;;
  "get s") v=$(gsettings get "$schema" "$key"); v=${v#\'}; echo "${v%\'}" ;;
  "set s") gsettings set "$schema" "$key" "$value" ;;
  "get i"|"get u"|"get x"|"get t"|"get d") gsettings get "$schema" "$key" | sed 's/^uint[0-9]* //' ;;
  "set i"|"set u"|"set x"|"set t"|"set d")
    [[ $value =~ ^-?[0-9]+(\.[0-9]+)?$ ]] || fail "a number"
    gsettings set "$schema" "$key" "$value" ;;
  *) fail "unsupported GVariant type '$type' or verb '$verb'" ;;
esac
