#!/bin/sh
# SPDX-License-Identifier: MIT
# tile-action.sh TILE on|off: switch one of the quick-settings tiles that
# tile-state.sh reads. Run as the session user; nothing here needs root
# except what polkit already guards (systemctl for mobile data).
set -u

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile"
tile=${1:-}
want=${2:-}
case $want in on | off) ;;
  more) [ "$tile" = stay-awake ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  cycle) [ "$tile" = sound ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  *) echo "usage: tile-action.sh TILE on|off (stay-awake: also more; sound: cycle)" >&2; exit 2 ;; esac

case $tile in
  airplane)
    # Wi-Fi, Bluetooth and WWAN switches only: NFC keeps its own tile, as on
    # Android. Turning airplane mode off unblocks what was on before it, so a
    # radio the user had switched off stays off.
    restore="$state_dir/airplane-restore"
    if [ "$want" = on ]; then
      mkdir -p "$state_dir"
      rfkill -rn -o TYPE,SOFT | awk '($1 == "wlan" || $1 == "bluetooth" || $1 == "wwan") && $2 == "unblocked" { print $1 }' \
        | sort -u >"$restore"
      for type in wlan bluetooth wwan; do rfkill block "$type" 2>/dev/null; done
    else
      types=$(cat "$restore" 2>/dev/null)
      [ -n "$types" ] || types="wlan bluetooth"
      for type in $types; do rfkill unblock "$type" 2>/dev/null; done
      rm -f "$restore"
    fi
    exit 0
    ;;
  hotspot)
    # NetworkManager makes (or reuses) a connection named "Hotspot" with a
    # generated password; the Wi-Fi client link drops while it is up.
    if [ "$want" = on ]; then
      nmcli radio wifi on
      exec nmcli device wifi hotspot con-name Hotspot
    else
      exec nmcli connection down Hotspot
    fi
    ;;
  battery-saver)
    # Through Omarchy's setter, which remembers the choice for AC or battery.
    if [ "$want" = on ]; then
      exec omarchy-powerprofiles-set autodetect power-saver
    else
      exec omarchy-powerprofiles-set autodetect balanced
    fi
    ;;
  dark-theme)
    # Swap between the user's last light and last dark Omarchy theme. The
    # theme being left is remembered as that mode's choice, so picking a
    # theme in Omarchy's own menu also becomes the tile's next swap target.
    mkdir -p "$state_dir"
    current=$(head -n1 "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null)
    mode=$(omarchy-theme-color mode 2>/dev/null)
    [ -n "$current" ] && [ -n "$mode" ] && printf '%s\n' "$current" >"$state_dir/theme-$mode"
    if [ "$want" = on ]; then
      target=$(head -n1 "$state_dir/theme-dark" 2>/dev/null)
      [ -n "$target" ] || target=tokyo-night
    else
      target=$(head -n1 "$state_dir/theme-light" 2>/dev/null)
      [ -n "$target" ] || target=catppuccin-latte
    fi
    [ "$target" = "$current" ] && exit 0
    exec omarchy-theme-set "$target"
    ;;
  night-light)
    # Omarchy's toggle flips between its on and off temperatures.
    on=$(omarchy-toggle-nightlight --status 2>/dev/null | grep -c '"enabled":true')
    if { [ "$want" = on ] && [ "$on" = 0 ]; } || { [ "$want" = off ] && [ "$on" != 0 ]; }; then
      exec omarchy-toggle-nightlight
    fi
    exit 0
    ;;
  stay-awake)
    # on and off as Omarchy's idle toggle; "more" (the tile's long press)
    # keeps the screen on for 30 more minutes, then lets it sleep: from now,
    # or from the end already set, up to 4 hours ahead. The end is a
    # transient user timer (omamobile-stay-awake-end) and its time, in
    # seconds since the epoch, is in $state_dir/stay-awake-until for the
    # tile's status. A plain on or off clears both, so a tap means "until I
    # say".
    until_file="$state_dir/stay-awake-until"
    unit=omamobile-stay-awake-end
    systemctl --user stop "$unit.timer" "$unit.service" >/dev/null 2>&1
    if [ "$want" = more ]; then
      now=$(date +%s)
      prev=$(cat "$until_file" 2>/dev/null)
      case $prev in '' | *[!0-9]*) prev=0 ;; esac
      [ "$prev" -gt "$now" ] && [ -e "$HOME/.local/state/omarchy/indicators/stay-awake" ] || prev=$now
      end=$((prev + ${OMAMOBILE_STAY_AWAKE_STEP:-1800}))
      [ "$end" -le $((now + 14400)) ] || end=$((now + 14400))
      mkdir -p "$state_dir"
      echo "$end" >"$until_file"
      [ -e "$HOME/.local/state/omarchy/indicators/stay-awake" ] || omarchy-toggle-idle stay-awake
      exec systemd-run --user --quiet --collect --unit="$unit" --on-active=$((end - now)) \
        --timer-property=AccuracySec=5s sh -c 'rm -f "$1"; exec omarchy-toggle-idle allow-idle' sh "$until_file"
    fi
    rm -f "$until_file"
    if [ "$want" = on ]; then exec omarchy-toggle-idle stay-awake; else exec omarchy-toggle-idle allow-idle; fi
    ;;
  screen-record)
    # omamobile-screenrecord: Omarchy's gpu-screen-recorder can't drive the
    # phone's Mali (Mesa) GPU; this records with wf-recorder instead.
    if [ "$want" = on ]; then
      exec omamobile-screenrecord start ${3:-}
    else
      exec omamobile-screenrecord stop
    fi
    ;;
  mobile-data)
    if command -v omamobile-sit >/dev/null 2>&1; then exec omamobile-sit data "$want"; fi
    # ModemManager: NetworkManager's first mobile (gsm) connection, by
    # UUID so a name with a colon can't split the line. Bringing it down
    # by hand also stops NetworkManager reconnecting it until it is
    # brought up again.
    uuid=$(nmcli -t -f UUID,TYPE connection show 2>/dev/null | awk -F: '$2 == "gsm" { print $1; exit }')
    [ -n "$uuid" ] || { echo "tile-action.sh: no mobile connection" >&2; exit 1; }
    if [ "$want" = on ]; then exec nmcli connection up uuid "$uuid"; else exec nmcli connection down uuid "$uuid"; fi
    ;;
  sound)
    # The ringer, as feedbackd's profile (the alert slider and Settings > Sound
    # move the same one): full = ring, quiet = vibrate, silent = silent.
    # "cycle" steps ring, vibrate, silent, ring; on = silent, off = ring.
    cur=$(gsettings get org.sigxcpu.feedbackd profile 2>/dev/null | tr -d "'")
    case $want in
      on) next=silent ;;
      off) next=full ;;
      *) case $cur in full) next=quiet ;; quiet) next=silent ;; *) next=full ;; esac ;;
    esac
    gsettings set org.sigxcpu.feedbackd profile "$next" || exit $?
    omamobile-sound-osd "$next" >/dev/null 2>&1 || true
    exit 0
    ;;
  dnd)
    # Do not disturb also silences the phone (KV: "dnd just needs to mute the
    # speakers/vibrate"): on remembers the ringer and goes silent, off puts it
    # back unless something else (the alert slider, Settings) moved it since.
    # The banners themselves are Omarchy's setDnd, called by the sheet.
    prev="$state_dir/dnd-prev-profile"
    cur=$(gsettings get org.sigxcpu.feedbackd profile 2>/dev/null | tr -d "'")
    if [ "$want" = on ]; then
      mkdir -p "$state_dir"
      # a second "on" while already silent keeps the first one's memory
      if [ "$cur" != silent ] || [ ! -e "$prev" ]; then printf '%s\n' "${cur:-full}" >"$prev"; fi
      [ "$cur" = silent ] || gsettings set org.sigxcpu.feedbackd profile silent
    else
      [ "$cur" = silent ] || { rm -f "$prev"; exit 0; }
      back=$(head -n1 "$prev" 2>/dev/null)
      case $back in full | quiet | silent) ;; *) back=full ;; esac
      rm -f "$prev"
      [ "$back" = silent ] || gsettings set org.sigxcpu.feedbackd profile "$back"
    fi
    exit 0
    ;;
  dictation)
    # The voice bar (omamobile.voice), the same bar as the bottom bar's mic:
    # it types into the app in front, sends to an agent, or asks it from
    # the home screen. A direction, not toggle, so a second tap while the
    # probe catches up can't undo the first.
    if [ "$want" = on ]; then exec omamobile-voice start; else exec omamobile-voice done; fi
    ;;
  *)
    echo "tile-action.sh: unknown tile $tile" >&2
    exit 2
    ;;
esac
