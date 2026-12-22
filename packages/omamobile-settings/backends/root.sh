#!/bin/bash
# SPDX-License-Identifier: MIT
# Ask the root helper for one change: starts omamobile-settings-root@ACTION:VALUE.service (polkit lets the active
# local user; over ssh, the phone user's passwordless sudo does). Exit 0 when the helper did it; else one line of
# {"error":...} and exit 2. The reason is in the journal (omamobile-settings-root).
#   root.sh ACTION VALUE
set -uo pipefail
action=${1:-}; value=${2:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
[[ $action =~ ^[a-z][a-z0-9_]{0,31}$ && -n $value ]] || fail "usage: root.sh ACTION VALUE"
unit=$(systemd-escape --template=omamobile-settings-root@.service -- "$action:$value") || fail "bad value"
systemctl start --no-ask-password "$unit" 2>/dev/null && exit 0
sudo -n systemctl start "$unit" 2>/dev/null && exit 0
why=$(journalctl -q -t omamobile-settings-root -n 1 -o cat 2>/dev/null | tail -n1)
why=${why//[\"\\]/}
fail "${why:-the root helper refused or could not run} ($action)"
