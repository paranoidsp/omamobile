#!/bin/bash
# SPDX-License-Identifier: MIT
# Patch 0073 against the real omarchy-system (OMARCHY_PKG_ROOT), with fakes: restart and shut down say a person asked,
# log out doesn't, a failed one takes it back, and a note that can't be written stops nothing.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }
package_root=${OMARCHY_PKG_ROOT:?an extracted omarchy package}
version=$(sed -n 's/^pkgver = //p' "$package_root/.PKGINFO")
case "$version" in
  4.6.[23]-*) ;;
  *) pass "restart asked for (0073) # SKIP not Omarchy 4.6"; exit 0 ;;
esac
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/omarchy/bin" "$t/fake" "$t/asked"
cp "$package_root/usr/bin/omarchy-system" "$t/omarchy/bin/"
patch -d "$t/omarchy" -p1 --fuzz=0 -s <patches-4.6/0073-system-note-that-a-person-asked-for-the-restart.patch || fail "0073 applies to the real omarchy-system"
fake() { printf '#!/bin/bash\n%s\n' "$2" >"$t/fake/$1"; chmod +x "$t/fake/$1"; }
fake systemctl 'echo "$*" >>"$T/calls"; [[ $1 != reboot || ! -e $T/refused ]]'
for f in omarchy-state omarchy-shell omarchy-osd omarchy-i18n omarchy-hyprland-window-close-all omarchy-notification-send uwsm sleep busctl; do fake "$f" 'exit 0'; done
run() { rm -f "$t/calls" "$t/asked/person"; T=$t PATH=$t/fake:$PATH OMAMOBILE_ASKED=${asked:-$t/asked} bash "$t/omarchy/bin/omarchy-system" "$1" --inhibited >/dev/null 2>&1; }
run reboot && [[ $(cat "$t/asked/person") == reboot ]] && grep -q '^reboot' "$t/calls" || fail "restart: noted and done"
run shutdown && [[ $(cat "$t/asked/person") == shutdown ]] && grep -q '^poweroff' "$t/calls" || fail "shut down: noted and done"
run logout; [[ ! -e $t/asked/person ]] || fail "log out is no restart"
: >"$t/refused"; run reboot && fail "a refused restart is an error"; [[ ! -e $t/asked/person ]] || fail "a refused restart leaves no note"; rm "$t/refused"
asked=/proc/nowhere run reboot && grep -q '^reboot' "$t/calls" || fail "a note that can't be written doesn't stop the restart"
pass "restart and shut down from the menu say a person asked (0073)"
