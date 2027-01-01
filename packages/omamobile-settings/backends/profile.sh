#!/bin/bash
# SPDX-License-Identifier: MIT
# A profile's page: what it holds and what a switch would change (omamobile-set), and what it does besides settings
# (omamobile-profile, from omamobile-fleet-agent 0.4.15). Reads only. One line of JSON.
#   show NAME
# does_why, when "does" is null: missing (no profile tool), old (one without `describe`), failed
set -uo pipefail
set +x
set_cli=${OMAMOBILE_SETTINGS_CLI:-/usr/bin/omamobile-set}
tool=${OMAMOBILE_PROFILE_TOOL:-}
if [[ -z $tool ]]; then
  for f in /usr/bin/omamobile-profile /var/lib/omamobile/profile/bin/omamobile-profile; do [[ -f $f ]] && { tool=$f; break; }; done
fi
[[ ${1:-} == show && -n ${2:-} ]] || { echo '{"error":"unknown action"}'; exit 0; }
err=$(mktemp) || { echo '{"error":"no temporary file"}'; exit 0; }
trap 'rm -f "$err"' EXIT
if ! held=$("$set_cli" profile "$2" 2>"$err") || [[ -z $held ]]; then
  jq -cn --arg e "$(tail -n 1 "$err")" '{error: (if $e == "" then "The settings could not be read." else $e end)}'
  exit 0
fi
does=null why=missing
if [[ -f $tool ]]; then
  if out=$(/usr/bin/python3 "$tool" describe "$2" 2>"$err") && jq -e . <<<"$out" >/dev/null 2>&1; then
    does=$out why=
  elif [[ $(<"$err") == *"unknown command"* ]]; then why=old
  else why=failed
  fi
fi
jq -c --argjson does "$does" --arg why "$why" '. + {does: $does, does_why: $why}' <<<"$held"
