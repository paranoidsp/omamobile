#!/bin/bash
# SPDX-License-Identifier: MIT
# Flatpak/store desktop entry discovery:
# 1. environment.d/50-omamobile-flatpak.conf adds user and system Flatpak
#    export dirs to XDG_DATA_DIRS even before flatpak is installed.
# 2. tmpfiles.d and user-tmpfiles.d (plus omamobile-setup-user) pre-create
#    both exports/share/applications directories so Quickshell's DesktopEntries
#    watches them from startup.
# 3. When quickshell is available, verify offscreen that adding and removing a
#    Flatpak-style relative .desktop symlink updates DesktopEntries immediately.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }
pass() { printf 'ok - %s\n' "$1"; }

env_d=environment.d/50-omamobile-flatpak.conf
[[ -f $env_d ]] || fail "missing $env_d"
if grep -nE '^[A-Za-z_][A-Za-z0-9_]*=$' "$env_d"; then fail "$env_d sets no empty values"; fi
grep -q '^XDG_DATA_DIRS=' "$env_d" || fail "$env_d sets XDG_DATA_DIRS"
grep -q '/flatpak/exports/share' "$env_d" || fail "$env_d includes user flatpak exports"
grep -q '/var/lib/flatpak/exports/share' "$env_d" || fail "$env_d includes system flatpak exports"

grep -qx 'd /var/lib/flatpak/exports/share/applications 0755 root root -' tmpfiles.d/omamobile-flatpak.conf \
  || fail "system tmpfiles rule for /var/lib/flatpak/exports/share/applications"
grep -qx 'd %h/.local/share/flatpak/exports/share/applications 0755 - - -' user-tmpfiles.d/omamobile-flatpak.conf \
  || fail "user tmpfiles rule for ~/.local/share/flatpak/exports/share/applications"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Verify staging via ./install.
./install "$tmp/root"
for p in \
  usr/lib/environment.d/50-omamobile-flatpak.conf \
  usr/lib/tmpfiles.d/omamobile-flatpak.conf \
  usr/share/user-tmpfiles.d/omamobile-flatpak.conf; do
  [[ -f $tmp/root/$p ]] || fail "install stages $p"
done

# Verify systemd environment.d generator expands default and custom paths.
gen=/usr/lib/systemd/user-environment-generators/30-systemd-environment-d-generator
if [[ -x $gen ]]; then
  mkdir -p "$tmp/cfg/environment.d"
  cp "$env_d" "$tmp/cfg/environment.d/"
  out=$(env -i HOME=/home/test XDG_CONFIG_HOME="$tmp/cfg" "$gen" | grep '^XDG_DATA_DIRS=' || true)
  [[ $out == "XDG_DATA_DIRS=/home/test/.local/share/flatpak/exports/share:/var/lib/flatpak/exports/share:/usr/local/share:/usr/share" ]] \
    || fail "unexpected default expansion: $out"
  out2=$(env -i HOME=/home/test XDG_CONFIG_HOME="$tmp/cfg" XDG_DATA_HOME=/opt/data XDG_DATA_DIRS=/custom/share "$gen" | grep '^XDG_DATA_DIRS=' || true)
  [[ $out2 == "XDG_DATA_DIRS=/opt/data/flatpak/exports/share:/var/lib/flatpak/exports/share:/custom/share" ]] \
    || fail "unexpected custom expansion: $out2"
  pass "environment.d expansion (default and custom XDG_DATA_HOME/XDG_DATA_DIRS)"
else
  pass "environment.d expansion # SKIP no 30-systemd-environment-d-generator"
fi

# Verify omamobile-setup-user pre-creates the user Flatpak exports directory.
grep -q 'flatpak/exports/share/applications' bin/omamobile-setup-user \
  || fail "omamobile-setup-user pre-creates flatpak exports/share/applications"

# Verify live DesktopEntries add/remove with Flatpak-style relative symlinks.
if command -v quickshell >/dev/null 2>&1; then
  mkdir -p \
    "$tmp/user/flatpak/exports/share/applications" \
    "$tmp/sys/flatpak/exports/share/applications" \
    "$tmp/user/flatpak/app/org.test.UserApp/current/active/export/share/applications" \
    "$tmp/sys/flatpak/app/org.test.SysApp/current/active/export/share/applications" \
    "$tmp/xdg"
  cat >"$tmp/test.qml" <<'QML'
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
  id: root
  property int step: 0
  property bool ok: true
  property string err: ""

  function has(id) {
    var vals = DesktopEntries.applications.values || []
    for (var i = 0; i < vals.length; i++)
      if (String(vals[i].id) === id) return true
    return false
  }

  function check(cond, msg) {
    if (!cond) {
      root.ok = false
      root.err = msg
      console.log("FAIL: " + msg)
      Qt.exit(1)
    }
  }

  Timer {
    interval: 400
    running: true
    repeat: true
    onTriggered: {
      root.step++
      var d = Quickshell.env("TEST_DIR")
      if (root.step === 1) {
        root.check(!root.has("org.test.UserApp") && !root.has("org.test.SysApp"), "initial empty")
        proc.exec(["bash", "-c", "printf '[Desktop Entry]\\nType=Application\\nName=UserApp\\nExec=/bin/true\\n' > \"$1/user/flatpak/app/org.test.UserApp/current/active/export/share/applications/org.test.UserApp.desktop\" && ln -s ../../../app/org.test.UserApp/current/active/export/share/applications/org.test.UserApp.desktop \"$1/user/flatpak/exports/share/applications/org.test.UserApp.desktop\"", "bash", d])
      } else if (root.step === 3) {
        root.check(root.has("org.test.UserApp"), "user flatpak symlink added immediately")
        proc.exec(["bash", "-c", "printf '[Desktop Entry]\\nType=Application\\nName=SysApp\\nExec=/bin/true\\n' > \"$1/sys/flatpak/app/org.test.SysApp/current/active/export/share/applications/org.test.SysApp.desktop\" && ln -s ../../../app/org.test.SysApp/current/active/export/share/applications/org.test.SysApp.desktop \"$1/sys/flatpak/exports/share/applications/org.test.SysApp.desktop\"", "bash", d])
      } else if (root.step === 5) {
        root.check(root.has("org.test.SysApp"), "system flatpak symlink added immediately")
        proc.exec(["rm", "-f", d + "/user/flatpak/exports/share/applications/org.test.UserApp.desktop"])
      } else if (root.step === 7) {
        root.check(!root.has("org.test.UserApp") && root.has("org.test.SysApp"), "user flatpak symlink removed immediately")
        proc.exec(["rm", "-f", d + "/sys/flatpak/exports/share/applications/org.test.SysApp.desktop"])
      } else if (root.step === 9) {
        root.check(!root.has("org.test.SysApp"), "system flatpak symlink removed immediately")
        console.log("PASS_ALL")
        Qt.exit(0)
      }
    }
  }

  Process { id: proc }
}
QML
  qs_out=$(timeout 20 env \
    TEST_DIR="$tmp" \
    XDG_RUNTIME_DIR="$tmp/xdg" \
    XDG_DATA_HOME="$tmp/xdg" \
    XDG_DATA_DIRS="$tmp/user/flatpak/exports/share:$tmp/sys/flatpak/exports/share" \
    QT_QPA_PLATFORM=offscreen \
    quickshell -n -p "$tmp/test.qml" 2>&1) || { printf '%s\n' "$qs_out" >&2; fail "quickshell DesktopEntries live test"; }
  printf '%s\n' "$qs_out" | grep -c 'PASS_ALL' >/dev/null || { printf '%s\n' "$qs_out" >&2; fail "quickshell DesktopEntries live test did not pass"; }
  pass "DesktopEntries detects user and system Flatpak symlink add/remove immediately"
else
  pass "DesktopEntries live test # SKIP no quickshell"
fi
