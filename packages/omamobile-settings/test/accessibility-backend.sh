#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/accessibility.sh on a scratch HOME with stand-ins for omarchy-display-text-size, omarchy-hyprland-toggle and
# hyprctl. Nothing real is touched: PATH holds only a directory of the stubs and links to a few base tools (no real
# Omarchy command or Hyprland is reachable), and HYPRLAND_INSTANCE_SIGNATURE points at nothing.
set -euo pipefail
src=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
H=$tmp/home; mkdir -p "$H/.config/omarchy" "$tmp/bin" "$tmp/base"
for t in bash awk sed grep cat rm cp mv mkdir mktemp readlink chmod timeout sleep env id dirname; do
  p=$(command -v "$t") && ln -s "$p" "$tmp/base/$t"
done
export T=$tmp
# text size: writes base-size under [font] like the real command, `reset` drops the line; logs each call
cat > "$tmp/bin/omarchy-display-text-size" <<'EOT'
#!/bin/bash
echo "text $*" >> "$T/calls"
f=$HOME/.config/omarchy/shell.toml
[ -n "${TEXTFAIL:-}" ] && exit 1
# the terminal's size, as the real command writes it, and its notice
pt=9; [ "$1" = reset ] || pt=$((($1 * 18 + 12) / 24))
[ -f "$HOME/.config/foot/foot.ini" ] && { sed --follow-symlinks -i -E "s/(:size=)[0-9.]+/\1$pt/" "$HOME/.config/foot/foot.ini"; omarchy-notification-send restart; }
[ -n "${TEXTSTUCK:-}" ] && exit 0
[ -n "${TEXTLATE:-}" ] && { printf '[font]\nbase-size = %s\n' "$1" > "$f"; exit 1; }
if [ "$1" = reset ]; then [ -f "$f" ] && sed -i '/^base-size/d' "$f"; exit 0; fi
printf '[font]\nbase-size = %s\n' "$1" > "$f"
EOT
cat > "$tmp/bin/omarchy-hyprland-toggle" <<'EOT'
#!/bin/bash
echo "toggle $*" >> "$T/calls"
f=$HOME/.local/state/omarchy/toggles/hypr/$1.lua
[ -n "${ANIMSTUCK:-}" ] && exit 0
case $2 in on) mkdir -p "${f%/*}"; echo x > "$f" ;; off) rm -f "$f" ;; esac
[ -n "${TOGGLEFAIL:-}" ] && [ ! -e "$T/failed-once" ] && { : > "$T/failed-once"; exit 1; }
exit 0
EOT
# hyprctl: answers like Hyprland 0.57 (`bool: true`), from the flag file; DOWN = no Hyprland
cat > "$tmp/bin/hyprctl" <<'EOT'
#!/bin/bash
[ -n "${DOWN:-}" ] && exit 1
[ -n "${STALE:-}" ] && { echo "bool: true"; exit 0; }
[ "$1 $2" = "getoption animations:enabled" ] || exit 1
if [ -n "${INTFORM:-}" ]; then p=int; y=1; n=0; else p=bool; y=true; n=false; fi
if [ -f "$HOME/.local/state/omarchy/toggles/hypr/no-animations.lua" ]; then echo "$p: $n"; else echo "$p: $y"; fi
echo "set: true"
EOT
chmod +x "$tmp/bin/"*
run() { env -i HOME="$H" PATH="$tmp/bin:$tmp/base" HYPRLAND_INSTANCE_SIGNATURE="${SIG-none}" XDG_RUNTIME_DIR="$tmp" T="$tmp" \
  TEXTFAIL="${TEXTFAIL:-}" TEXTSTUCK="${TEXTSTUCK:-}" TEXTLATE="${TEXTLATE:-}" INTFORM="${INTFORM:-}" ANIMSTUCK="${ANIMSTUCK:-}" DOWN="${DOWN:-}" STALE="${STALE:-}" TOGGLEFAIL="${TOGGLEFAIL:-}" NOUNIT="${NOUNIT:-}" STARTFAIL="${STARTFAIL:-}" bash "$src/backends/accessibility.sh" "$@"; }
check() { [[ $1 == "$2" ]] || { echo "FAIL ($3): got: $1 want: $2" >&2; exit 1; }; }
ok='{"text":{"available":true,"size":%s,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":%s},"longpress":{"available":false}}'

check "$(run get)" "$(printf "$ok" 12 true)" "defaults"
check "$(run set text 16)" "$(printf "$ok" 16 true)" "set text 16"
grep -qx 'text 16' "$T/calls" || { echo "FAIL: text command not called with 16" >&2; exit 1; }
check "$(run set text 12)" "$(printf "$ok" 12 true)" "default is reset"
grep -qx 'text reset' "$T/calls" || { echo "FAIL: 12 must call reset" >&2; exit 1; }
check "$(run set animations off)" "$(printf "$ok" 12 false)" "animations off"
grep -qx 'toggle no-animations on' "$T/calls" || { echo "FAIL: off must turn the no-animations flag on" >&2; exit 1; }
check "$(DOWN=1 run get)" "$(printf "$ok" 12 false)" "no Hyprland: read the flag file"
check "$(run set animations on)" "$(printf "$ok" 12 true)" "animations on"
[[ ! -e $H/.local/state/omarchy/toggles/hypr/no-animations.lua ]] || { echo "FAIL: flag left behind" >&2; exit 1; }

check "$(INTFORM=1 run set animations off)" "$(printf "$ok" 12 false)" "int form of the answer"
# no Hyprland session: the flag is saved, and the answer says nothing confirmed it took now
check "$(SIG= DOWN=1 run set animations on)" "$(printf "$ok" 12 true | sed 's/}$/,"error":"no running Hyprland answered; saved for its next start"}/')" "no Hyprland session: set saves the flag and says it is unconfirmed"
# a running Hyprland that does not answer: never the flag file just written, and the flag is put back
check "$(DOWN=1 run set animations off)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"Hyprland did not change its animations"}' "Hyprland silent after set"
[[ ! -e $H/.local/state/omarchy/toggles/hypr/no-animations.lua ]] || { echo "FAIL: flag not put back (silent)" >&2; exit 1; }
# a reload that does not show: error, the flag is put back
check "$(STALE=1 run set animations off)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"Hyprland did not change its animations"}' "stale live value"
[[ ! -e $H/.local/state/omarchy/toggles/hypr/no-animations.lua ]] || { echo "FAIL: flag not put back (stale)" >&2; exit 1; }
# the toggle wrote the flag, then failed (its reload): error, and the flag is put back
check "$(TOGGLEFAIL=1 run set animations off)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"the animations toggle failed"}' "toggle fails"
[[ ! -e $H/.local/state/omarchy/toggles/hypr/no-animations.lua ]] || { echo "FAIL: flag not put back (toggle failed)" >&2; exit 1; }
# the command ends non-zero after doing its work: the read-back decides
check "$(TEXTLATE=1 run set text 14)" "$(printf "$ok" 14 true)" "late non-zero exit"
# Default from a hand-set size keeps the other [font] keys
printf '[font]\nfamily = X\nbase-size = 15\n' > "$H/.config/omarchy/shell.toml"
check "$(run set text 12)" "$(printf "$ok" 12 true)" "default from a hand-set size"
grep -qx 'family = X' "$H/.config/omarchy/shell.toml" || { echo "FAIL: other font keys lost" >&2; exit 1; }

# a shell.toml with other sections and a base-size set by hand
printf '[bar]\nheight = 3\n[font] # sizes\nbase-size = 15  # mine\n[other]\nbase-size = 99\n' > "$H/.config/omarchy/shell.toml"
check "$(run get)" "$(printf "$ok" 15 true)" "hand-set size under [font] only"
printf '[font]\nbase-size = big\n' > "$H/.config/omarchy/shell.toml"
check "$(run get)" "$(printf "$ok" -1 true)" "unreadable size"
rm -f "$H/.config/omarchy/shell.toml"

# errors: bad input never reaches a command
: > "$T/calls"
for args in "set text 8" "set text 21" "set text 12.5" "set text 09" "set terminal 6.5" "set terminal 20.5" "set terminal big" "set terminal 1;rm" "set terminal 12." "has x" "set text 1;rm" "set animations maybe" "set volume 1" "set text" "get x" "nope"; do
  out=$(run $args) && rc=0 || rc=$?
  check "$rc" 2 "rejects: $args"; [[ $out == '{"error":'* ]] || { echo "FAIL: $args gave $out" >&2; exit 1; }
done
[[ ! -s $T/calls ]] || { echo "FAIL: a rejected call ran a command" >&2; exit 1; }

# a set that does not take answers with the value read back and an error
check "$(TEXTSTUCK=1 run set text 18)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"the font size did not change"}' "text stuck"
check "$(TEXTFAIL=1 run set text 18)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"the font size command failed"}' "text fails"
check "$(ANIMSTUCK=1 run set animations off)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false},"error":"Hyprland did not change its animations"}' "animations stuck"

# long press: unavailable without wlrctl or the unit; with both, on/off writes the toggle file and starts/stops the unit
out=$(run set longpress on) && rc=0 || rc=$?
check "$rc" 2 "longpress without wlrctl"
check "$out" '{"error":"the long-press menu or wlrctl is not installed"}' "longpress without wlrctl says why"
printf '#!/bin/bash\nexit 0\n' > "$tmp/bin/wlrctl"
cat > "$tmp/bin/systemctl" <<'EOT'
#!/bin/bash
echo "systemctl $*" >> "$T/calls"
[ "$2" = cat ] && { [ -n "${NOUNIT:-}" ] && exit 1; exit 0; }
[ "$2" = start ] && [ -n "${STARTFAIL:-}" ] && exit 1
exit 0
EOT
chmod +x "$tmp/bin/wlrctl" "$tmp/bin/systemctl"
lpf=$H/.local/state/omarchy/toggles/omamobile-longpress-menu
lp='{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":true,"on":%s}}'
check "$(run get)" "$(printf "$lp" false)" "longpress available, off by default"
: > "$T/calls"
check "$(run set longpress on)" "$(printf "$lp" true)" "longpress on"
[[ -f $lpf ]] || { echo "FAIL: longpress on left no toggle file" >&2; exit 1; }
grep -qx 'systemctl --user start omamobile-longpress-menu.service' "$T/calls" || { echo "FAIL: longpress on did not start the unit" >&2; exit 1; }
check "$(run set longpress off)" "$(printf "$lp" false)" "longpress off"
[[ ! -e $lpf ]] || { echo "FAIL: longpress off left the toggle file" >&2; exit 1; }
grep -qx 'systemctl --user stop omamobile-longpress-menu.service' "$T/calls" || { echo "FAIL: longpress off did not stop the unit" >&2; exit 1; }
check "$(STARTFAIL=1 run set longpress on)" "$(printf "$lp" false | sed 's/}$/,"error":"the long-press menu did not start"}/')" "longpress: a unit that does not start is rolled back"
[[ ! -e $lpf ]] || { echo "FAIL: toggle file left after a failed start" >&2; exit 1; }
check "$(NOUNIT=1 run get)" '{"text":{"available":true,"size":12,"min":9,"max":20},"terminal":{"available":false},"animations":{"available":true,"on":true},"longpress":{"available":false}}' "longpress without its unit"
for args in "set longpress maybe" "set longpress"; do
  out=$(run $args) && rc=0 || rc=$?
  check "$rc" 2 "rejects: $args"
done
rm "$tmp/bin/wlrctl" "$tmp/bin/systemctl"

# the terminal's size (foot.ini)
printf '#!/bin/bash\necho notice >> "$T/calls"\n' > "$tmp/bin/omarchy-notification-send"; chmod +x "$tmp/bin/omarchy-notification-send"
ini=$H/.config/foot/foot.ini; mark=$H/.local/state/omamobile-settings/terminal-size
mkdir -p "${ini%/*}" "$H/dots"
term() { local o; o=$(run "$@"); o=${o#*'"terminal":'}; echo "${o%%,\"animations\"*}"; }
t() { check "$(term "${@:3}")" "{\"available\":true,\"size\":\"$1\",\"note\":\"$2\"}" "terminal: ${*:3} -> $1"; }
write() { printf '[main]\ninclude=~/theme.ini\n# font=Old:size=33\nfont=Iosevka Nerd Font:size=%s, Noto Sans:size=%s\nfont-bold = Iosevka:size=%s:weight=bold\npad=6x6\n\n[colors]\nx=:size=5\n' "$1" "$1" "$1"; }
write 9 > "$H/dots/foot.ini"; ln -s "$H/dots/foot.ini" "$ini"   # the file is often a link into someone's own repo
t same "9 pt now" get
t same "12 pt now" set text 16
t same "11 pt now" set text 14
grep -qx notice "$T/calls" || { echo "FAIL: Omarchy's restart notice should come while the terminal follows" >&2; exit 1; }
# an own size: only the numbers in the font lines change, and the font size leaves it alone from then on
t 12.5 "" set terminal 12.5
[[ $(cat "$H/dots/foot.ini") == "$(write 12.5 | sed 's/^x=.*/x=:size=11/; s/^# font=.*/# font=Old:size=11/')" ]] || {   # 11: Omarchy's own command, before
  echo "FAIL: other lines of foot.ini changed" >&2; exit 1; }
: > "$T/calls"
t 12.5 "" set text 20
t 12.5 "" set text 12
[[ -L $ini ]] || { echo "FAIL: the link to foot.ini is gone" >&2; exit 1; }
! grep -qx notice "$T/calls" || { echo "FAIL: a restart notice for a terminal that keeps its size" >&2; exit 1; }
# an own size that is the same number as the font size gives stays an own one
t 12 "" set terminal 12
t 12 "" set text 16
t 12 "" set text 12
# back to following
t same "9 pt now" set terminal same
[[ ! -e $mark ]] || { echo "FAIL: mark left behind" >&2; exit 1; }
t same "12 pt now" set text 16
# written by hand: recognised, kept to the byte, whatever stands around it
write 12.50 > "$H/dots/foot.ini"; printf '# mine :size=3\nlast line without an end' >> "$H/dots/foot.ini"
cp "$H/dots/foot.ini" "$tmp/before"
t 12.5 "" get
t 12.5 "" set text 14
[[ $(cat "$tmp/before"; echo .) == "$(cat "$H/dots/foot.ini"; echo .)" ]] || { echo "FAIL: a foot.ini written by hand was changed" >&2; exit 1; }
# the size changed outside Settings, which overwrote the own one: say what is true now
env -i HOME="$H" PATH="$tmp/bin:$tmp/base" T="$tmp" omarchy-display-text-size 16
t same "12 pt now" get
# nothing to set: no size, sizes in pixels
for l in "pad=6x6" "font=monospace" "font=monospace:pixelsize=14"; do
  printf '%s\n' "$l" > "$H/dots/foot.ini"
  check "$(term get)" '{"available":false}' "terminal without a point size: $l"
  run has terminal && { echo "FAIL: has terminal with $l" >&2; exit 1; }
  out=$(run set terminal 12) && rc=0 || rc=$?
  check "$rc $(cat "$H/dots/foot.ini")" "2 $l" "set refuses and leaves: $l"
done
printf 'font=monospace:size=8\n' > "$H/dots/foot.ini"   # no [main] line: foot reads it as main
run has terminal || { echo "FAIL: has terminal" >&2; exit 1; }
t 8 "" get
[[ -z $(find "$H/dots" "$tmp/home/.config" -name 'foot.ini.*' 2>/dev/null) ]] || { echo "FAIL: temporary files left" >&2; exit 1; }
rm -rf "$H/.config/foot" "$H/.config/omarchy/shell.toml" "$mark"

# without Omarchy's commands both controls read as unavailable, and a set says why
rm "$tmp/bin/omarchy-display-text-size" "$tmp/bin/omarchy-hyprland-toggle"
check "$(run get)" '{"text":{"available":false},"terminal":{"available":false},"animations":{"available":false},"longpress":{"available":false}}' "no Omarchy commands"
out=$(run set text 14) && rc=0 || rc=$?
check "$rc" 2 "set without the command"
check "$out" "{\"error\":\"Omarchy's text size command is not installed\"}" "set without the command says why"
echo "accessibility backend: ok"
