#!/bin/bash
# SPDX-License-Identifier: MIT
# Settings > Alarms: the `mobile-os alarm` command, nothing of its own. Every answer is the whole list, or {"error": ...}.
#   alarms.sh list | undo | on ID | off ID | rm ID
#   alarms.sh add TIME DAYS NAME       DAYS: once, or mon,wed,...
#   alarms.sh edit ID TIME DAYS NAME   an empty TIME or DAYS stays as it is
set -u
m=(mobile-os alarm --json)
case "${1:-}:$#" in
  list:1 | undo:1) exec "${m[@]}" "$1" ;;
  on:2 | off:2 | rm:2) exec "${m[@]}" "$1" -- "$2" ;;
  add:4) exec "${m[@]}" add --repeat="$3" -- "$2" "$4" ;;
  edit:5) exec "${m[@]}" edit ${3:+--when="$3"} ${4:+--repeat="$4"} --label="$5" -- "$2" ;;
esac
echo '{"error":"unknown request"}'; exit 2
