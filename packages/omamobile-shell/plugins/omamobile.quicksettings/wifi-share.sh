#!/bin/sh
# SPDX-License-Identifier: MIT
# wifi-share.sh INTERFACE: the connected Wi-Fi as a QR code, on Omarchy's own
# card (omarchy.wifiqr). Only while the phone is unlocked; the card goes away
# when it locks, when the screen turns off, and after two minutes. The name and
# password stay in Omarchy's card: nothing of them passes through here.
unlocked() { [ "$(timeout 3 omarchy-shell lock isLocked 2>/dev/null)" = false ]; }
lit() {
  for f in "${OMAMOBILE_DRM:-/sys/class/drm}"/*-DSI-*/dpms; do
    [ -r "$f" ] && [ "$(cat "$f")" != On ] && return 1
  done
  return 0
}
me=${XDG_RUNTIME_DIR:?}/omamobile-wifi-share
iface=$1
case $iface in '' | *[!A-Za-z0-9_.-]*) exit 2 ;; esac
unlocked && lit || exit 1
echo $$ >"$me"
# Whatever ends this (a stop, an error) takes the card along, unless a newer one runs.
trap '[ "$(cat "$me" 2>/dev/null)" = $$ ] && { omarchy-shell shell hide omarchy.wifiqr >/dev/null 2>&1; rm -f "$me"; }' EXIT
trap 'exit 1' HUP INT TERM
omarchy-shell shell summon omarchy.wifiqr "{\"iface\":\"$iface\"}" >/dev/null 2>&1 || exit 1
n=0
while [ $n -lt "${OMAMOBILE_WIFI_SHARE_S:-120}" ]; do
  sleep 1
  n=$((n + 1))
  [ "$(cat "$me" 2>/dev/null)" = $$ ] || exit 0
  lit && unlocked || exit 0
done
