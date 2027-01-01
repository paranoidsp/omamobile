#!/bin/bash
# SPDX-License-Identifier: MIT
# The phone's log check (#286): a good update says nothing about the initramfs,
# a real failure still does. Made-up logs in pacman's form.
set -uo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
failures=0
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
check() { # name, expected (line|quiet), log text, [start byte]
  printf '%b' "$3" >"$t/log"
  out=$(OMAMOBILE_OMARCHY_LOG=$t/log bash lib/update-bin/omarchy-update-analyze-logs "${4:-0}")
  got=quiet; [[ $out != *"Initramfs generation may have failed"* ]] || got=line
  if [[ $got == "$2" ]]; then echo "ok - $1"; else echo "not ok - $1"; failures=$((failures + 1)); fi
}
h=':: Running post-transaction hooks...\n(10/15) Updating linux initcpios...\n'
b='(11/15) Staging the kernel boot image (omamobile-sm8150-boot-update)...\n'
good="$h${b}omamobile-sm8150-boot-update: staged /boot/omamobile/boot.img\nomamobile-sm8150-boot-update: AUTO_WRITE is not on: boot_b left alone.\n(12/15) Compiling GSettings XML schema files...\n"
check "a good update with our kernel's start image" quiet "$good"
check "a good update, no kernel" quiet "$h(11/15) Arming ConditionNeedsUpdate...\n"
check "mkinitcpio's own error" line "$h==> ERROR: module not found: made-up\n"
check "an image that may be incomplete" line "$h==> WARNING: errors were encountered during the build. The image may not be complete.\n"
check "pacman says the initcpio hook failed" line "${h}error: command failed to execute correctly\n"
check "the boot image is refused" line "$h${b}omamobile-sm8150-boot-update: refused: made up\nerror: command failed to execute correctly\n"
check "another hook's failure is not the initramfs" quiet "$h(11/15) Updating icon theme caches...\nerror: command failed to execute correctly\n"
check "in colour and with CR" line "\e[1m$h\e[31m==> ERROR: made up\e[0m\r\n"
old="$h==> ERROR: of an earlier run\n"
printf '%b' "$old" >"$t/old"
check "what was logged before this update doesn't count" quiet "$old$good" "$(stat -c %s "$t/old")"
exit $((failures > 0))
