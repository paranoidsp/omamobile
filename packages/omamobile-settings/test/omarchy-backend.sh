#!/bin/bash
# SPDX-License-Identifier: MIT
# backends/omarchy.sh against fake omarchy and omarchy-shell commands that keep their state in files: every key's
# get/set round trip, refusals for bad values, and the idempotent night-light toggle.
set -euo pipefail
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/state" "$t/home/.local/state/omarchy/current" "$t/themes/tokyo-night" "$t/themes/catppuccin-latte"
cat >"$t/bin/omarchy" <<'F'
#!/bin/bash
s=$FAKE_STATE
case "$*" in
  "toggle nightlight --status") n=$(cat $s/nl 2>/dev/null || echo off); [[ $n == on ]] && echo '{"enabled":true,"temperature":4000}' || echo '{"enabled":false,"temperature":6500}' ;;
  "toggle nightlight") n=$(cat $s/nl 2>/dev/null || echo off); [[ $n == on ]] && echo off >$s/nl || echo on >$s/nl; echo toggled >>$s/nl-count ;;
  "bluetooth power is-on") [[ $(cat $s/bt 2>/dev/null) == on ]] ;;
  "bluetooth power on"|"bluetooth power off") echo "${3}" >$s/bt ;;
  "network wifi status --json") echo "{\"radio\": \"$(cat $s/wifi 2>/dev/null || echo on)\"}" ;;
  "network wifi on"|"network wifi off") echo "$3" >$s/wifi ;;
  "network wifi band --json") echo "{\"current\": \"5\", \"selected\": \"$(cat $s/band 2>/dev/null || echo auto)\"}" ;;
  "network wifi band "*) echo "$4" >$s/band ;;
  "theme set "*) echo "$3" >"$HOME/.local/state/omarchy/current/theme.name" ;;
  "font current") cat $s/font 2>/dev/null || echo "JetBrainsMono Nerd Font" ;;
  "font list") printf 'CaskaydiaMono Nerd Font\nJetBrainsMono Nerd Font\n' ;;
  "font set "*) shift 2; echo "$*" >$s/font ;;
  "powerprofiles list --active-state") p=$(cat $s/pp 2>/dev/null || echo balanced); for x in power-saver balanced performance; do printf '%s\t%s\n' $x $([[ $x == $p ]] && echo 1 || echo 0); done ;;
  "powerprofiles list") printf 'power-saver\nbalanced\nperformance\n' ;;
  "powerprofiles set ac "*|"powerprofiles set battery "*) echo "$4" >$s/pp; echo "$3" >>$s/pp-modes ;;
  *) echo "fake omarchy: $*" >&2; exit 9 ;;
esac
F
cat >"$t/bin/omarchy-shell" <<'F'
#!/bin/bash
case "$1 $2" in
  "notifications isDnd") cat $FAKE_STATE/dnd 2>/dev/null || echo off ;;
  "notifications setDnd") echo "$3" >$FAKE_STATE/dnd; echo "$3" ;;
esac
F
printf "#!/bin/sh\necho ok\n" >"$t/bin/hyprctl"
printf "#!/bin/sh\nexit 0\n" >"$t/bin/omarchy-network-wifi"   # present: the omarchy path, never the real nmcli
cat >"$t/bin/gsettings" <<'F'
#!/bin/bash
[[ "$2 $3" == "org.gnome.desktop.interface monospace-font-name" ]] || exit 1   # never the real one: it is this user's desktop
case $1 in get) cat $FAKE_STATE/gfont 2>/dev/null || echo "'Adwaita Mono 13'" ;; set) echo "'$4'" >$FAKE_STATE/gfont ;; esac
F
chmod +x "$t/bin/"*
export OMAMOBILE_TILE_ACTION=/none OMARCHY_BIN=$t/bin FAKE_STATE=$t/state HOME=$t/home OMARCHY_THEME_DIRS=$t/themes
echo tokyo-night >"$HOME/.local/state/omarchy/current/theme.name"
b=$here/backends/omarchy.sh
n=0
ok() { n=$((n + 1)); echo "ok $n - $1"; }
no() { echo "not ok - $1" >&2; exit 1; }
rt() {  # rt KEY VALUE: set, then get reads it back
  "$b" set "$1" "$2" || no "set $1 $2"
  [[ $("$b" get "$1") == "$2" ]] || no "$1 reads back $2 (got $("$b" get "$1"))"
}
for k in nightlight dnd bluetooth wifi; do rt $k on; rt $k off; rt $k on; ok "$k on/off round trip"; done
"$b" set nightlight on; "$b" set nightlight on
[[ $(wc -l <"$t/state/nl-count") == 3 ]] || no "night light set on twice toggles once"
ok "night light set is idempotent (toggles only on a change)"
rt wifi_band 5; rt wifi_band auto; ok "wifi band"
rt theme catppuccin-latte; ok "theme set from the installed list"
[[ $("$b" choices theme) == $'catppuccin-latte\ntokyo-night' ]] || no "theme choices"; ok "theme choices list the theme dirs"
rt font "CaskaydiaMono Nerd Font"; ok "font with spaces"
[[ $(<"$t/state/gfont") == "'CaskaydiaMono Nerd Font 13'" ]] || no "GNOME's monospace font: $(<"$t/state/gfont")"; ok "the font reaches GTK apps too, at the size they had"
rt power_profile performance; [[ $(sort -u "$t/state/pp-modes" | tr '\n' ' ') == "ac battery " ]] || no "profile set for ac and battery"; ok "power profile for both power sources"
for bad in "nightlight maybe" "wifi_band 7" "theme no-such" "font Comic" "power_profile turbo" "dnd 1"; do
  out=$("$b" set $bad 2>&1) && no "accepted $bad"; [[ $out == *error* ]] || no "no error JSON for $bad"
done
ok "bad values are refused with an error"
printf '#!/bin/sh\necho '"'"'[{"name":"HDMI-A-1","width":1920,"height":1080,"focused":true},{"name":"DSI-1","width":1080,"height":2340,"focused":false}]'"'"'\n' >"$t/bin/hyprctl"; chmod +x "$t/bin/hyprctl"
[[ $("$b" choices scale | tr '\n' ' ') == "1.25 1.5 1.8 2 2.25 2.4 2.5 3 3.6 3.75 4 " ]] || no "scale choices: $("$b" choices scale | tr '\n' ' ')"
ok "display scale choices: the exact scales of the built-in panel (OP7 1080x2340)"
echo "1..$n"
