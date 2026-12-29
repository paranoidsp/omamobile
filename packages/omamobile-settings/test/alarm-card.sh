#!/bin/bash
# SPDX-License-Identifier: MIT
# The sound mode card may not promise an alarm that stays off. The alert slider's lowest position sets silent AND Do not disturb
# (omamobile-device-sm8150-oneplus, set by omamobile-ring-mode), and Do not disturb can be on in ring mode (switched on in Settings).
# So what the card says, and what the row for silent says, has to be what an alarm then does.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd); shell=$here/../omamobile-shell
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir "$t/fake" "$t/conf" "$t/state"; echo "'full'" >"$t/profile"; echo off >"$t/dnd"
cat >"$t/fake/gsettings" <<F
#!/bin/sh
case "\$1 \$3" in "get profile") cat "$t/profile" ;; "set profile") echo "'\$4'" >"$t/profile" ;; "get "*) echo "''" ;; esac
F
printf '#!/bin/sh\n[ "$1 $2" = "notifications isDnd" ] && cat "%s/dnd"\nexit 0\n' "$t" >"$t/fake/omarchy-shell"
printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -m ] && echo "$2" >"%s/card"; shift; done\n' "$t" >"$t/fake/omarchy-osd"
printf '#!/bin/sh\nexec "%s/bin/omamobile-alarm-ring" "$@"\n' "$here" >"$t/fake/omamobile-alarm-ring"
chmod 755 "$t"/fake/*
export HAPTICS_FAKE=$t/fake ALARM_FAKE=$t/fake XDG_CONFIG_HOME=$t/conf XDG_STATE_HOME=$t/state PATH=$t/fake:$PATH
b=$here/backends/haptics.py; bad=0
check() {   # what happened, the slider's word, feedbackd's profile, Do not disturb
  echo "'$3'" >"$t/profile"; echo "$4" >"$t/dnd"; rm -f "$t/card"
  sh "$shell/bin/omamobile-sound-osd" "$2"
  local does card; does=$("$here/bin/omamobile-alarm-ring" --how); card=$(cat "$t/card")
  if [[ $does == off && $card != *"no alarms"* ]]; then echo "not ok - $1: the card says '$card', but the alarm stays off"; bad=1
  else echo "ok - $1: '$card', the alarm: $does"; fi
}
"$b" set alarms-silent loud
check "slider down, with 'on silent: ring out loud' chosen" silent silent on
check "slider in the middle" vibrate quiet off
check "on vibrate while Do not disturb is on" vibrate quiet on
check "on ring while Do not disturb is on" ring full on
exit $bad
