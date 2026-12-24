#!/bin/bash
# SPDX-License-Identifier: MIT
# What Omarchy 4.6 changes for a computer and a phone keeps: the system log's
# size (its 100 MB file must not be read last) and SDDM without an X server.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { echo "not ok - $*" >&2; exit 1; }
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
./install "$t/r"
mkdir -p "$t/r/etc/systemd/journald.conf.d"
printf '[Journal]\nSystemMaxUse=100M\nRuntimeMaxUse=32M\n' >"$t/r/etc/systemd/journald.conf.d/10-omarchy.conf"
cap() { systemd-analyze --root="$t/r" cat-config systemd/journald.conf | sed -n 's/^SystemMaxUse=//p' | tail -1; }
[[ $(cap) == 1G ]] || fail "the log keeps 1 GB over Omarchy's 100 MB ($(cap))"
for f in ../omamobile-device-*/vendor/systemd/journald.conf.d/*.conf; do
  install -Dm644 "$f" "$t/r/usr/lib/systemd/journald.conf.d/${f##*/}"
  [[ $(cap) == "$(sed -n 's/^SystemMaxUse=//p' "$f")" ]] || fail "$f sets its own size ($(cap))"
  rm "$t/r/usr/lib/systemd/journald.conf.d/${f##*/}"
done
echo "ok - journald: 1 GB over Omarchy's 100 MB, a device's own size over both"
mkdir -p "$t/r/etc/sysctl.d"
echo '-kernel.nmi_watchdog = 0' >"$t/r/etc/sysctl.d/99-omarchy-nmi-watchdog.conf"
nmi=$(systemd-analyze --root="$t/r" cat-config sysctl.d | sed -n 's/^-kernel.nmi_watchdog = //p' | tail -1)
[[ $nmi == 1 ]] || fail "the hard lockup detector stays on ($nmi)"
echo "ok - sysctl: the hard lockup detector stays on"
conf=$t/r/usr/lib/sddm/sddm.conf.d/omamobile-wayland.conf
grep -x 'DisplayServer=wayland' "$conf" >/dev/null || fail "SDDM needs no X server"
last=$(printf '%s\n' default.conf "${conf##*/}" | LC_ALL=C sort | tail -1)
[[ $last == "${conf##*/}" ]] || fail "SDDM reads our settings after its own default.conf, which says x11"
lua=$(sed -n 's/^CompositorCommand=.*--config //p' "$conf")
[[ -s $t/r$lua ]] || fail "SDDM's compositor configuration is installed ($lua)"
grep "zram-generator sddm " PKGBUILD >/dev/null || fail "the package brings sddm, which Omarchy 4.6 doesn't"
echo "ok - SDDM works without Omarchy's files for it"
