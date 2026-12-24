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
export XDG_STATE_HOME=$t/state; s=$t/state/omamobile
out=$("$b" set rotation on) && no "switched on without the package"; [[ $out == *"not installed"* && ! -e $s ]] || no "$out"
"$b" get rotation >/dev/null && no "an answer without the package"
ok "auto-rotate without its package: an error, nothing written"
printf '#!/bin/sh\n' >"$t/f/omamobile-autorotate"
printf '#!/bin/sh\ncase "$*" in *is-active*) [ -e $S/up ] ;; *"enable --now omamobile-autorotate.service") [ ! -e $S/broken ] && : >$S/up ;; esac\n' >"$t/f/systemctl"
chmod 755 "$t/f"/*
[[ $("$b" get rotation) == off ]] || no "on, but its service does not run"
"$b" set rotation off; [[ -e $s/rotation-lock && $("$b" get rotation) == off ]] || no rot
: >"$S/broken"; out=$("$b" set rotation on) && no "a failed start hidden"
[[ $out == *"did not start"* && -e $s/rotation-lock && $("$b" get rotation) == off ]] || no "failed start: $out"
ok "auto-rotate: a start that fails is said, and it stays off"
rm "$S/broken"; "$b" set rotation on; [[ ! -e $s/rotation-lock && -e $s/autorotate-chosen && $("$b" get rotation) == on ]] || no rot2
ok "auto-rotate uses the rotation-lock file and its service, as the tile does"
echo "1..$n"
