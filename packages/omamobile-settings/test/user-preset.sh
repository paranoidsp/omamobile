#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# User units that start at login are enabled through a user preset that the install script applies globally
# (autobrightness came in "disabled" on the 7T, 2026-12-20).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
no() { echo "not ok - $1" >&2; exit 1; }
p=$here/vendor/systemd/user-preset/50-omamobile-settings.preset
for u in $(ls "$here/vendor/systemd/user" | grep -E '\.(service|timer)$'); do
  if cat "$here/install" "$here/install.ours" | grep -c "graphical-session.target.wants/$u" >/dev/null; then
    grep -cx "enable $u" "$p" >/dev/null || no "the preset enables $u (it starts at login)"
  fi
done
"$here/install" "$t/root" core >/dev/null
[ -f "$t/root/usr/lib/systemd/user-preset/50-omamobile-settings.preset" ] || no "the preset is installed"
printf '#!/bin/sh\necho "$*" >> "%s/log"\n' "$t" > "$t/sctl"; chmod +x "$t/sctl"
mkdir -p "$t/root/usr/local/bin"; echo old >"$t/root/usr/local/bin/mobile-os"
OMAMOBILE_ROOT=$t/root OMAMOBILE_SYSTEMCTL=$t/sctl bash -c 'source "$1"; post_install; post_upgrade' _ "$here/omamobile-settings.install"
[ "$(grep -c -- '--global preset omamobile-settings-restore.service omamobile-settings-tick.timer omamobile-autobrightness.service' "$t/log")" = 2 ] \
  || no "post_install and post_upgrade preset the user units globally ($(cat "$t/log"))"
l=$t/root/usr/local/bin/mobile-os
{ cmp -s "$l" "$t/root/usr/bin/mobile-os" && [ ! -L "$l" ] && [ "$(cat "$l.before-package")" = old ]; } || no "the image's mobile-os becomes a copy of ours, an unknown one is kept"
rm "$l"; OMAMOBILE_ROOT=$t/root OMAMOBILE_SYSTEMCTL=$t/sctl bash -c 'source "$1"; post_upgrade' _ "$here/omamobile-settings.install"
[ ! -e "$l" ] || no "none there: none made"
echo "ok - an alarm's units find this version of mobile-os"
grep -cx '  install=omamobile-settings.install' "$here/PKGBUILD" >/dev/null || no "the core package carries the install script"
echo "ok - user units enabled at login (preset + systemctl --global preset)"
