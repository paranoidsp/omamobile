#!/bin/bash
# SPDX-License-Identifier: MIT
# The Backup page, over omamobile-backup (its own package). One line of JSON. What was typed comes on stdin, never as an
# argument. Long work runs as a unit of its own, so that it goes on when Settings is closed.
#   get | list | setup (place) | connect (place, code) | confirm | code | now | find (text) | one ID (path)
#   bring settings|all ID | cancel | restart | apps | install | secrets on|off | mobile on|off | battery on|off
#   test | share (place) | off
# A share is //computer/share/folder as the place, and then its name and password, a line each, before a code.
set -uo pipefail
set +x
tool=/usr/bin/omamobile-backup
[[ -x $tool ]] || { echo '{"available":false}'; exit 0; }
unit() { systemctl --user start --no-block "omamobile-backup@$1.service" && echo '{"started":true}' || echo '{"error":"It did not start."}'; }
case ${1:-} in
  get) "$tool" --json status | sed 's/^{/{"available":true, /' ;;
  list|confirm|cancel|apps|off|test) "$tool" --json "$1" ;;
  code) "$tool" --json new-code ;;
  setup) IFS= read -r place; "$tool" --json setup "$place" ;;
  connect) IFS= read -r place; "$tool" --json connect "$place" ;;   # the code is the next line
  find) IFS= read -r text; "$tool" --json find "$text" ;;
  one) IFS= read -r path; "$tool" --json get "$2" "$path" ;;
  secrets) "$tool" --json secrets "$2" ;;
  mobile) "$tool" --json set mobile-data "$2" ;;
  battery) "$tool" --json set on-battery "$2" ;;
  share) IFS= read -r place; "$tool" --json share "$place" ;;   # name and password are the next lines
  now) unit now ;;
  bring) unit "restore-$2:$3" ;;
  install) setsid -f omarchy-launch-floating-terminal-with-presentation "omamobile-backup apps --install" >/dev/null 2>&1; echo '{"started":true}' ;;
  restart) systemctl reboot; echo '{"started":true}' ;;
  *) echo '{"error":"unknown action"}' ;;
esac
exit 0
