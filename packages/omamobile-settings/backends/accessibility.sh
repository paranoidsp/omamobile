#!/bin/bash
# SPDX-License-Identifier: MIT
# Accessibility settings for the Settings app. Prints one line of JSON. Font size and animations drive Omarchy's own
# commands; the terminal's own size, which Omarchy has no command for, is written here:
#   accessibility.sh get                 {"text":{"available":true,"size":12,"min":9,"max":20},
#                                         "terminal":{"available":true,"size":"same","note":"9 pt now"},
#                                         "animations":{"available":true,"on":true},
#                                         "longpress":{"available":true,"on":false}}
#   accessibility.sh set text N          The font size, a whole number from 9 to 20 (the range Omarchy's command takes; 12
#                                        is the default). omarchy-display-text-size N, or `reset` for 12: the Omarchy shell's font base-size (~/.config/omarchy/shell.toml
#                                        [font]), GNOME/GTK's text-scaling-factor and the terminals' font size, together.
#                                        The answer is read back from shell.toml. A terminal (foot) with its own size
#                                        keeps it: its foot.ini is put back as it was.
#   accessibility.sh set terminal same|N The terminal's (foot's) font size: `same` follows the font size as Omarchy's
#                                        command does (size x 9/12, rounded), N is an own size of 7 to 20 pt. Changes only
#                                        the number after :size= in the font lines of ~/.config/foot/foot.ini. foot reads
#                                        the file when it starts, so windows that are open keep their size.
#                                        A size that isn't what the font size gives counts as an own one, whoever wrote it
#                                        there. An own size that happens to be the same number is remembered in
#                                        $XDG_STATE_HOME/omamobile-settings/terminal-size.
#   accessibility.sh has terminal        Ends with 0 when the terminal's size can be set here, else 1. Prints nothing.
#   accessibility.sh set animations on|off
#                                        Omarchy's no-animations Hyprland flag (omarchy-hyprland-toggle, the same file
#                                        `omarchy toggle animations` writes; on = animations, so the flag is the
#                                        opposite). It also turns off blur and shadows, and Hyprland reloads its config.
#                                        The answer is read back from the running Hyprland (animations:enabled), else
#                                        from the flag file when no Hyprland answers; then the flag is kept for the next
#                                        start and the answer carries "no running Hyprland answered" as its error.
#   accessibility.sh set longpress on|off
#                                        Long press for the context menu in Chromium-family browsers (omamobile-shell's
#                                        omamobile-longpress-menu): creates or removes its toggle file
#                                        (~/.local/state/omarchy/toggles/omamobile-longpress-menu) and starts or stops
#                                        its user unit, which runs only while the file exists. Available when the unit
#                                        is installed and wlrctl, which sends the click, is on PATH. The answer is read
#                                        back from the file.
# A control whose Omarchy command is missing reads {"available":false}. A set that does not read back as asked
# answers with the value read and an "error". Only what is named above is read back: the GTK factor is
# Omarchy's command's own business and is not checked here. Every command runs under `timeout`.
# The environment may hold stand-ins for hyprctl, omarchy-hyprland-toggle and omarchy-display-text-size first on PATH
# (tests); HOME is where the files are read.
set -euo pipefail
set +x
verb=${1:-}; key=${2:-}; value=${3:-}
fail() { printf '{"error":"%s"}\n' "$1"; exit 2; }
usage="usage: get | set text N | set terminal same|N | set animations on|off | set longpress on|off"
case $verb in
  has) [[ $# -eq 2 && $key == terminal ]] || fail "$usage" ;;
  get) [[ $# -eq 1 ]] || fail "$usage" ;;
  set)
    [[ $# -eq 3 ]] || fail "$usage"
    case $key in
      text) [[ $value =~ ^(9|1[0-9]|20)$ ]] || fail "font size must be a whole number from 9 to 20" ;;
      terminal)
        [[ $value == same || $value =~ ^[0-9]{1,2}(\.[0-9]{1,2})?$ ]] && { [[ $value == same ]] ||
          awk -v v="$value" 'BEGIN { exit !(v >= 7 && v <= 20) }'; } || fail "terminal size must be same, or 7 to 20" ;;
      animations) [[ $value == on || $value == off ]] || fail "animations must be on or off" ;;
      longpress) [[ $value == on || $value == off ]] || fail "longpress must be on or off" ;;
      *) fail "$usage" ;;
    esac ;;
  *) fail "$usage" ;;
esac
export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}

# Settings started outside the graphical session (for example over SSH) has no HYPRLAND_INSTANCE_SIGNATURE: take the
# newest $XDG_RUNTIME_DIR/hypr/<sig>/.socket.sock, as display.sh does.
find_hypr() {
  [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && return 0
  local d best='' sig
  for d in "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/hypr/*/; do
    [[ -S $d.socket.sock ]] || continue
    if [[ -z $best || $d.socket.sock -nt $best.socket.sock ]]; then best=$d; fi
  done
  [[ -n $best ]] || return 0
  sig=${best%/}; sig=${sig##*/}
  export HYPRLAND_INSTANCE_SIGNATURE=$sig
}
find_hypr

have() { command -v "$1" >/dev/null 2>&1; }
flagfile=$HOME/.local/state/omarchy/toggles/hypr/no-animations.lua
lpfile=$HOME/.local/state/omarchy/toggles/omamobile-longpress-menu
lpunit=omamobile-longpress-menu.service
lp_available() { have wlrctl && have systemctl && timeout 3 systemctl --user cat "$lpunit" >/dev/null 2>&1; }

# The shell's base-size under [font] in ~/.config/omarchy/shell.toml, read the way omarchy-display-text-size reads it;
# 12 (Omarchy's default) when it is not set. A value that is not a whole number reads as -1 (set elsewhere by hand).
text_size() {
  local f=$HOME/.config/omarchy/shell.toml v=''
  if [[ -f $f ]]; then
    v=$(awk '
      /^[[:space:]]*\[/ { in_font = ($0 ~ /^[[:space:]]*\[font\]([[:space:]]|$)/); next }
      in_font && /^[[:space:]]*base-size[[:space:]]*=/ {
        v = $0; sub(/^[^=]*=[[:space:]]*/, "", v); sub(/[[:space:]]*(#.*)?$/, "", v); print v; exit
      }' "$f" 2>/dev/null || true)
  fi
  [[ -z $v ]] && { echo 12; return; }
  [[ $v =~ ^[0-9]{1,3}$ ]] && { echo $((10#$v)); return; }
  echo -1
}

footini=$HOME/.config/foot/foot.ini
termfile=${XDG_STATE_HOME:-$HOME/.local/state}/omamobile-settings/terminal-size
num() { awk -v v="$1" 'BEGIN { v = sprintf("%.2f", v); sub(/\.?0+$/, "", v); print v }'; }   # 12.50 -> 12.5, 9.0 -> 9
# what foot starts with: the first :size= of its font= line (foot reads the last such line); nothing if there is none
foot_size() {
  local v
  [[ -f $footini ]] || return 0
  v=$(awk '
    /^[[:space:]]*\[/ { other = ($0 !~ /^[[:space:]]*\[main\]/); next }
    !other && /^[[:space:]]*font[[:space:]]*=/ {
      v = ""; if (match($0, /:size=[0-9]+(\.[0-9]+)?/)) v = substr($0, RSTART + 6, RLENGTH - 6)
    }
    END { print v }' "$footini" 2>/dev/null || true)
  [[ -n $v ]] && num "$v"
  return 0
}
# the terminal size Omarchy's command gives the font size that is set now
same_size() { local t; t=$(text_size); ((t > 0)) || t=12; echo $(((t * 9 * 2 + 12) / 24)); }
# the own size, or `same`
term_size() {
  local now mark=''
  now=$(foot_size)
  [[ -f $termfile ]] && read -r mark < "$termfile" || true
  if [[ $now == "$(same_size)" && $mark != "$now" ]]; then echo same; else echo "$now"; fi
}
# put a new text in foot.ini in one step (through a symlink, to the file itself), so no terminal starts on half of it
foot_put() {
  local f t
  f=$(readlink -f -- "$footini") && t=$(mktemp "$f.XXXXXX") || return 1
  if cat > "$t" && [[ -s $t ]] && chmod --reference="$f" "$t" && mv -f -- "$t" "$f"; then return 0; fi
  rm -f -- "$t"; return 1
}
foot_write() {
  local new
  new=$(sed -E "/^[[:space:]]*font(-bold|-italic|-bold-italic)?[[:space:]]*=/s/(:size=)[0-9]+(\.[0-9]+)?/\1$1/g" "$footini" && echo .) || return 1
  printf '%s' "${new%.}" | foot_put
}

# true or false: the running Hyprland's animations:enabled, else the flag file (the config Hyprland loads next).
# With `live` it reads only Hyprland and prints nothing when Hyprland does not answer.
animations_on() {
  local out
  if have hyprctl && out=$(timeout 2 hyprctl getoption animations:enabled 2>/dev/null) && [[ $out =~ (int|bool):\ *(1|0|true|false) ]]; then
    case ${BASH_REMATCH[2]} in 1|true) echo true ;; *) echo false ;; esac
    return
  fi
  [[ ${1:-} == live ]] && return 0
  [[ -f $flagfile ]] && echo false || echo true
}

text_json() {
  if have omarchy-display-text-size; then printf '{"available":true,"size":%s,"min":9,"max":20}' "$(text_size)"
  else printf '{"available":false}'; fi
}
term_json() {
  local now size
  now=$(foot_size)
  if [[ -z $now ]] || ! have omarchy-display-text-size; then printf '{"available":false}'; return; fi
  size=$(term_size)
  printf '{"available":true,"size":"%s","note":"%s"}' "$size" "$([[ $size == same ]] && echo "$now pt now")"
}

if [[ $verb == has ]]; then have omarchy-display-text-size && [[ -n $(foot_size) ]]; exit; fi
err=''; anim=''
if [[ $verb == set && $key == text ]]; then
  have omarchy-display-text-size || fail "Omarchy's text size command is not installed"
  if [[ $value == 12 ]]; then arg=reset; else arg=$value; fi
  # a terminal with its own size keeps its file; Omarchy's "restart foot" notice would be wrong then, so it finds a
  # stand-in for the notice's command
  own=''; path=$PATH; quiet=''
  if [[ -n $(foot_size) && $(term_size) != same ]]; then
    own=$(cat -- "$footini" && echo .)
    quiet=$(mktemp -d) && printf '#!/bin/sh\n' > "$quiet/omarchy-notification-send" && chmod +x "$quiet/omarchy-notification-send" && path=$quiet:$PATH
  fi
  # the read-back decides: the command can end non-zero after doing its work (its last step nudges open terminals)
  rc=0; PATH=$path timeout 12 omarchy-display-text-size "$arg" >/dev/null 2>&1 || rc=$?
  [[ -z $quiet ]] || rm -rf -- "$quiet"
  if [[ -n $own ]]; then
    printf '%s' "${own%.}" | foot_put || err="the terminal's own size could not be put back"
    # its number may be the very one the new font size gives: remember that it is an own one
    { mkdir -p "${termfile%/*}" && foot_size > "$termfile"; } || true
  fi
  if [[ $(text_size) != "$value" ]]; then
    if ((rc != 0)); then err="the font size command failed"; else err="the font size did not change"; fi
  fi
elif [[ $verb == set && $key == terminal ]]; then
  [[ -n $(foot_size) ]] || fail "foot.ini has no font size to change"
  if [[ $value == same ]]; then
    foot_write "$(same_size)" && rm -f -- "$termfile" || err="the terminal size could not be saved"
  else
    value=$(num "$value")
    { mkdir -p "${termfile%/*}" && foot_write "$value" && echo "$value" > "$termfile"; } || err="the terminal size could not be saved"
  fi
  [[ -n $err || $(term_size) == "$value" ]] || err="the terminal size did not change"
elif [[ $verb == set && $key == longpress ]]; then
  lp_available || fail "the long-press menu or wlrctl is not installed"
  if [[ $value == on ]]; then
    mkdir -p "${lpfile%/*}" && : > "$lpfile" || err="the long-press setting could not be saved"
    if [[ -z $err ]] && ! timeout 5 systemctl --user start "$lpunit" >/dev/null 2>&1; then
      rm -f "$lpfile"; err="the long-press menu did not start"
    fi
  else
    rm -f "$lpfile" || err="the long-press setting could not be removed"
    timeout 5 systemctl --user stop "$lpunit" >/dev/null 2>&1 || true
  fi
elif [[ $verb == set && $key == animations ]]; then
  have omarchy-hyprland-toggle || fail "Omarchy's Hyprland toggle command is not installed"
  if [[ $value == on ]]; then flag=off; want=true; else flag=on; want=false; fi
  if [[ -f $flagfile ]]; then was=on; else was=off; fi
  # A running Hyprland must show the change: with one (a socket under $XDG_RUNTIME_DIR/hypr) only its own answer
  # counts, never the flag file the toggle just wrote. Without one, the flag file is what the next start loads.
  live=''; [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && have hyprctl && live=live
  # Within the app's 20 s kill: the toggle gets 7 s, the reads stop 13 s after the start, the rollback gets 3 s and
  # the last read 2 s (at most 18 s).
  SECONDS=0
  timeout 7 omarchy-hyprland-toggle no-animations "$flag" >/dev/null 2>&1 || err="the animations toggle failed"
  if [[ -z $err ]]; then
    while :; do
      anim=$(animations_on $live)
      [[ $anim == "$want" ]] && break
      ((SECONDS < 11)) || break
      sleep 0.5
    done
    [[ $anim == "$want" ]] || err="Hyprland did not change its animations"
  fi
  # no running Hyprland to ask: the flag is saved for the next start, but nothing confirmed it took now
  nolive=''; [[ -z $err && -z $live ]] && nolive=1
  if [[ -n $err ]]; then
    # put the flag back (the toggle writes it before its reload), so the next start does not bring up what the running
    # session did not take
    if [[ -f $flagfile ]]; then now=on; else now=off; fi
    if [[ $now != "$was" ]]; then timeout 3 omarchy-hyprland-toggle no-animations "$was" >/dev/null 2>&1 || true; fi
    anim=''
  fi
fi
anim_json() {
  if have omarchy-hyprland-toggle; then printf '{"available":true,"on":%s}' "${anim:-$(animations_on)}"
  else printf '{"available":false}'; fi
}
lp_json() {
  if lp_available; then printf '{"available":true,"on":%s}' "$([[ -f $lpfile ]] && echo true || echo false)"
  else printf '{"available":false}'; fi
}
[[ -n ${nolive:-} ]] && err="no running Hyprland answered; saved for its next start"
if [[ -n $err ]]; then
  printf '{"text":%s,"terminal":%s,"animations":%s,"longpress":%s,"error":"%s"}\n' "$(text_json)" "$(term_json)" "$(anim_json)" "$(lp_json)" "$err"
else
  printf '{"text":%s,"terminal":%s,"animations":%s,"longpress":%s}\n' "$(text_json)" "$(term_json)" "$(anim_json)" "$(lp_json)"
fi
