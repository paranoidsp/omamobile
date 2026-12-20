#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/input.sh with stand-ins for omamobile-keyboard-languages and gsettings.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/f" "$t/s"; export INPUT_FAKE=$t/f S=$t/s
cat >"$t/f/omamobile-keyboard-languages" <<'F'
#!/bin/sh
c=$(cat $S/layout 2>/dev/null || echo us)
case $1 in
  list) echo "{\"current\": \"$c\", \"configured\": 1, \"sources\": [{\"kind\": \"xkb\", \"name\": \"$c\", \"label\": \"x\"}], \"available\": [{\"name\": \"de\", \"label\": \"German\"}, {\"name\": \"us\", \"label\": \"English\"}]}" ;;
  set) echo "$2" > $S/layout ;;
esac
F
printf '#!/bin/sh\nf=$S/$(echo "$2.$3" | tr / _)\ncase $1 in get) cat "$f" 2>/dev/null || echo true ;; set) echo "$4" > "$f" ;; esac\n' >"$t/f/gsettings"
cat >"$t/f/root.sh" <<'F'
#!/bin/sh
c=$INPUT_FAKE/etc/geoclue/conf.d/99-omamobile-settings-location.conf
[ "$1" = location ] || exit 2
if [ "$2" = off ]; then mkdir -p "${c%/*}"; : > "$c"; else rm -f "$c"; fi
F
chmod 755 "$t/f"/*
b=$here/backends/input.sh
n=0; ok() { n=$((n + 1)); echo "ok $n - $1"; }; no() { echo "not ok - $1" >&2; exit 1; }
"$b" set layout de; [[ $("$b" get layout) == de ]] || no layout; ok "keyboard layout"
"$b" set layout xx >/dev/null && no "unknown layout"; ok "an unknown layout is refused"
[[ $("$b" choices layout | sort -u | tr '\n' ' ') == "de us " ]] || no choices; ok "layout choices"
"$b" set location off; [[ $("$b" get location) == off ]] || no loc; "$b" set location on; [[ $("$b" get location) == on ]] || no loc2
ok "location"
for k in autocorrect suggestions; do "$b" set $k off; [[ $("$b" get $k) == off ]] || no $k; "$b" set $k on; [[ $("$b" get $k) == on ]] || no $k; done
ok "squeekboard autocorrect and suggestions"
export XDG_STATE_HOME=$t/state
"$b" set rotation off; [[ -e $t/state/omamobile/rotation-lock && $("$b" get rotation) == off ]] || no rot
"$b" set rotation on; [[ ! -e $t/state/omamobile/rotation-lock && $("$b" get rotation) == on ]] || no rot2
ok "auto-rotate uses the rotation-lock file"
echo "1..$n"
