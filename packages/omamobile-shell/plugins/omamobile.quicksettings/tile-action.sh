#!/bin/sh
# SPDX-License-Identifier: MIT
# tile-action.sh TILE on|off: switch one of the quick-settings tiles that
# tile-state.sh reads. Run as the session user; nothing here needs root
# except what polkit already guards (systemctl for mobile data).
set -u

# the processor at full speed for a moment, on phones that have it (omamobile-sm8150-launch-boost)
{ [ ! -w /run/omamobile/launch-boost ] || echo 1 >/run/omamobile/launch-boost; } 2>/dev/null

state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile"
tile=${1:-}
want=${2:-}

# A modem that ModemManager drives (the Qualcomm phones). Phones with
# omamobile-sit switch their modem another way: left alone here.
mm_modem() { ! command -v omamobile-sit >/dev/null 2>&1 && command -v mmcli >/dev/null 2>&1 && timeout 5 mmcli -m any -K 2>/dev/null; }
mm_value() { sed -n "s/^modem\\.generic\\.$1 *: *//p" | head -n1; }
# modem_silent: no answer about a modem, and it can't be ruled out that there
# is one (ModemManager restarting or crashed). Not silent: ModemManager is not
# in use, or it answers "none" on a device with nothing set up for one.
modem_silent() {
  command -v mmcli >/dev/null 2>&1 && ! command -v omamobile-sit >/dev/null 2>&1 || return 1
  case $(timeout 3 systemctl is-enabled ModemManager.service 2>/dev/null) in disabled | masked | not-found) return 1 ;; esac
  timeout 3 mmcli -L >/dev/null 2>&1 || return 0
  for m in ${OMAMOBILE_CELLULAR_MARKS:-/etc/omamobile/*-cellular}; do [ -e "$m" ] && return 0; done
  timeout 3 nmcli -t -f TYPE connection show 2>/dev/null | grep -qx gsm
}
# owner_action NAME on|off: a root action the phone's own package offers
# through the settings' root helper; nothing where it offers none.
owner_action() {
  grep -qs "^$1[[:space:]]" "${OMAMOBILE_ROOT_ACTIONS:-/usr/share/omamobile/settings-root.d}"/*.conf || return 0
  "${OMAMOBILE_ROOT_SH:-/usr/lib/omamobile-settings/backends/root.sh}" "$1" "$2" >/dev/null 2>&1 ||
    echo "tile-action.sh: $1 $2 failed" >&2
}
case $want in on | off) ;;
  none | 100.*) [ "$tile" = tailscale-exit ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  always | more | due | watch) [ "$tile" = stay-awake ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  offline) [ "$tile" = reading ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  cycle) [ "$tile" = sound ] || { echo "usage: tile-action.sh TILE on|off" >&2; exit 2; } ;;
  *) echo "usage: tile-action.sh TILE on|off (stay-awake: also more, always; sound: cycle)" >&2; exit 2 ;; esac

case $tile in
  airplane)
    # Wi-Fi, Bluetooth and WWAN switches only: NFC keeps its own tile, as on
    # Android. Turning airplane mode off unblocks what was on before it, so a
    # radio the user had switched off stays off.
    # The modem has no rfkill switch on Qualcomm phones. NetworkManager's
    # mobile switch only disables it (the transmitter stays on) but survives a
    # restart; ModemManager's low power stops the transmitter. It goes first,
    # and if it fails nothing else is switched: the tile must not say "on".
    restore="$state_dir/airplane-restore"
    modem=$(mm_modem)
    if [ "$want" = on ]; then
      was=$(nmcli radio wwan 2>/dev/null)
      # refused: the mobile switch as it was, never on when it was off
      wwan_back() { [ "$was" = disabled ] || nmcli radio wwan on; }
      if [ -z "$modem" ] && modem_silent; then
        # keep it off from here on, and give ModemManager time to come back
        nmcli radio wwan off
        waited=0
        while [ -z "$modem" ] && [ "$waited" -lt "${AIRPLANE_WAIT:-30}" ]; do
          sleep 2; waited=$((waited + 2))
          modem=$(mm_modem) || [ $? -ne 124 ] || waited=$((waited + 5))
        done
        if [ -z "$modem" ]; then
          wwan_back
          echo "tile-action.sh: the modem does not answer, try again" >&2; exit 1
        fi
      fi
      if [ -n "$modem" ]; then
        # a finished call can stay listed for a moment (the state is coloured)
        if timeout 5 mmcli -m any --voice-list-calls 2>/dev/null | grep '/Call/' | grep -qv terminated; then
          [ -z "${waited:-}" ] || wwan_back
          echo "tile-action.sh: not during a call" >&2; exit 1
        fi
        nmcli radio wwan off
        timeout 14 mmcli -m any --timeout=12 --set-power-state-low >/dev/null 2>&1
        case $(mm_modem | mm_value power-state) in low | off) ;; *)
          wwan_back
          echo "tile-action.sh: the modem's radio did not go off" >&2; exit 1 ;;
        esac
      fi
      mkdir -p "$state_dir"
      # on while already on keeps the first one's memory
      [ -e "$restore" ] || rfkill -rn -o TYPE,SOFT | awk '($1 == "wlan" || $1 == "bluetooth" || $1 == "wwan") && $2 == "unblocked" { print $1 }' \
        | sort -u >"$restore"
      for type in wlan bluetooth wwan; do rfkill block "$type" 2>/dev/null; done
      # Tailscale would go on looking for its servers. Its service waits, still signed in; a restart of the phone starts it too.
      if [ "$(systemctl is-active tailscaled.service 2>/dev/null)" = active ]; then
        : >"$state_dir/airplane-tailscale"
        owner_action tailscale_service stop
      fi
    else
      # an empty list: both were off before, so both stay off. No list: airplane mode came from somewhere else
      types="wlan bluetooth"
      [ ! -e "$restore" ] || types=$(cat "$restore")
      for type in $types; do rfkill unblock "$type" 2>/dev/null; done
      rm -f "$restore"
      # Also with no answer from ModemManager (it may be restarting): the
      # switch must never stay off, or calls would not come back.
      if ! command -v omamobile-sit >/dev/null 2>&1 && command -v mmcli >/dev/null 2>&1; then
        nmcli radio wwan on
      fi
      if [ -n "$modem" ]; then
        # NetworkManager enables the modem too; asking again does no harm. A
        # failed modem (no SIM) can't be enabled, only powered.
        case $(printf '%s\n' "$modem" | mm_value state) in
          failed) timeout 14 mmcli -m any --timeout=12 --set-power-state-on >/dev/null 2>&1 ;;
          *) timeout 14 mmcli -m any --timeout=12 --enable >/dev/null 2>&1 ;;
        esac
        owner_action cellular_back on
      fi
      if [ -e "$state_dir/airplane-tailscale" ]; then
        owner_action tailscale_service start
        rm -f "$state_dir/airplane-tailscale"
      fi
    fi
    exit 0
    ;;
  hotspot)
    # The hotspot with the name and password from Settings: the connection
    # "Hotspot" in access point mode, by its uuid, as a network one has joined
    # can be called Hotspot too. The first time NetworkManager makes one with a
    # generated password. The Wi-Fi client link drops while it is up.
    ap=
    for u in $(nmcli -t -f UUID,NAME connection show 2>/dev/null | sed -n 's/:Hotspot$//p'); do
      case $(nmcli -g 802-11-wireless.mode connection show "$u" 2>/dev/null) in ap) ap=$u; break ;; esac
    done
    if [ "$want" = on ]; then
      nmcli radio wifi on
      # switched on just now, the device needs a moment
      i=0
      while [ "$i" -lt 20 ] && LC_ALL=C nmcli -t -f TYPE,STATE device 2>/dev/null | grep -qx 'wifi:unavailable'; do i=$((i + 1)); sleep 0.5; done
      if [ -n "$ap" ]; then exec nmcli connection up "$ap"; fi
      exec nmcli device wifi hotspot con-name Hotspot
    else
      exec nmcli connection down "${ap:-Hotspot}"
    fi
    ;;
  tailscale | tailscale-exit)
    # The two root actions of settings-root.d/60-tailscale.conf.
    action=tailscale; [ "$tile" = tailscale ] || action=tailscale_exit
    "${OMAMOBILE_ROOT_SH:-/usr/lib/omamobile-settings/backends/root.sh}" "$action" "$want" >/dev/null 2>&1 || exit 1
    if [ "$tile$want" = tailscaleoff ]; then
      notify-send -a Tailscale -i network-vpn "Tailscale is off" "Your home computer can't reach this phone until you turn it on again." 2>/dev/null || true
    fi
    exit 0
    ;;
  battery-saver)
    command -v omamobile-saver >/dev/null 2>&1 && exec omamobile-saver "$want"
    # Through Omarchy's setter, which remembers the choice for AC or battery.
    if [ "$want" = on ]; then
      exec omarchy-powerprofiles-set autodetect power-saver
    else
      exec omarchy-powerprofiles-set autodetect balanced
    fi
    ;;
  reading)
    # reading-mode, a program of its own: saver and pauses for reading; offline: airplane mode as well. It remembers and
    # puts back what was there. It says why when it refuses.
    tool=$(command -v reading-mode || echo "$HOME/.local/bin/reading-mode")
    case $want in on) set -- on ;; offline) set -- on --offline ;; off) set -- off ;; esac
    said=$("$tool" "$@" 2>&1) && exit 0
    notify-send -a "Reading mode" "Reading mode: not everything worked" "${said#reading-mode: }" 2>/dev/null || true
    exit 1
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
    # Settings' own way knows the warmth, the dimming and the evening times.
    ours=${OMAMOBILE_NIGHTLIGHT:-/usr/lib/omamobile-settings/backends/nightlight.py}
    [ ! -x "$ours" ] || exec "$ours" switch "$want"
    # Omarchy's toggle flips between its on and off temperatures.
    on=$(omarchy-toggle-nightlight --status 2>/dev/null | grep -c '"enabled":true')
    if { [ "$want" = on ] && [ "$on" = 0 ]; } || { [ "$want" = off ] && [ "$on" != 0 ]; }; then
      exec omarchy-toggle-nightlight
    fi
    exit 0
    ;;
  stay-awake)
    # "on" (a tap) ends by itself, after what Settings says
    # (omamobile-stay-awake length; 1 hour). "more" (the tile's long press)
    # adds 30 minutes, from now or from the end already set, up to 4 hours
    # ahead. "always" is on until switched off. The end, in seconds since the
    # epoch, is written into Omarchy's own "on" file, so whatever switches it
    # off takes the end along, and the file's time is set to the same: a later
    # touch by another program (omarchy-toggle-idle stay-awake, a test, a long
    # job) shows, and then it is on without an end. On the cable the clock
    # stands still. "watch" does that and switches it off at the end, as a
    # transient user service (omamobile-stay-awake-end). It is gone after a
    # restart of the phone: "due", which the status bar runs at its start and
    # when it sees an end go by, starts it again.
    on_file="$HOME/.local/state/omarchy/indicators/stay-awake"
    # a name of its own for each watcher: systemd may still hold a stopped one's for a moment
    unit=omamobile-stay-awake-end
    now=$(date +%s)
    read_end() {
      end=$(cat "$on_file" 2>/dev/null)
      case $end in '' | *[!0-9]*) end=0 ;; esac
      # switched on anew by someone else since the end was written: no end
      # (looked at twice: set_end writes, then sets the time)
      if [ "$end" -gt 0 ] && [ "$(stat -c %Y "$on_file")" != "$end" ]; then
        sleep 1
        if [ "$(cat "$on_file" 2>/dev/null)" = "$end" ] && [ "$(stat -c %Y "$on_file")" != "$end" ]; then : >"$on_file"; end=0; fi
      fi
    }
    set_end() { echo "$1" >"$on_file"; touch -d "@$1" "$on_file"; }
    # as omamobile-sleepd: a supply that gives power, unless a test says to ignore it
    on_cable() {
      [ ! -e "${XDG_RUNTIME_DIR:-/nonexistent}/omamobile-sleep-on-cable" ] || return 1
      for d in "${OMAMOBILE_SLEEP_SYSFS:-/sys}"/class/power_supply/*; do
        [ "$(cat "$d/type" 2>/dev/null)" != Battery ] && [ "$(cat "$d/online" 2>/dev/null)" = 1 ] && return 0
      done
      return 1
    }
    watch_end() {
      systemd-run --user --quiet --collect --unit="$unit-$$" \
        sh "$(CDPATH= cd -- "${0%/*}" && pwd)/tile-action.sh" stay-awake watch
    }
    if [ "$want" = watch ]; then
      last=$now
      read_end
      mine=$end
      while :; do
        read_end
        [ "$end" -gt 0 ] || exit 0
        # moved by somebody else (a second watcher) since the last look: that time is counted already
        if [ "$end" = "$mine" ] && on_cable; then end=$((end + now - last)); set_end "$end"; fi
        mine=$end
        [ "$end" -gt "$now" ] || exec omarchy-toggle-idle allow-idle
        last=$now
        left=$((end - now)); [ "$left" -le 60 ] || left=60
        sleep "$left"
        now=$(date +%s)
      done
    fi
    if [ "$want" = due ]; then
      read_end
      [ "$end" -gt 0 ] || exit 0
      systemctl --user is-active --quiet "$unit*.service" && exit 0
      [ "$end" -gt "$now" ] || exec omarchy-toggle-idle allow-idle
      watch_end
      exit
    fi
    systemctl --user stop "$unit*.timer" "$unit*.service" >/dev/null 2>&1   # .timer: before 0.2.189-1.55
    rm -f "$state_dir/stay-awake-until"    # where the end was before 0.2.185-1.71
    case $want in
      off) exec omarchy-toggle-idle allow-idle ;;
      always) omarchy-toggle-idle stay-awake; : >"$on_file"; exit ;;
      more)
        read_end
        [ "$end" -gt "$now" ] || end=$now
        end=$((end + ${OMAMOBILE_STAY_AWAKE_STEP:-1800}))
        [ "$end" -le $((now + 14400)) ] || end=$((now + 14400))
        ;;
      on)
        minutes=$(cat "$state_dir/stay-awake-minutes" 2>/dev/null)
        case $minutes in '' | *[!0-9]*) minutes=60 ;; esac
        if [ "$minutes" -eq 0 ]; then omarchy-toggle-idle stay-awake; : >"$on_file"; exit; fi
        end=$((now + minutes * 60))
        ;;
    esac
    [ -e "$on_file" ] || omarchy-toggle-idle stay-awake
    set_end "$end"
    watch_end
    exit
    ;;
  sleep-power)
    # An off by hand is written down, for whatever switches it on at login
    mkdir -p "$state_dir"
    if [ "$want" = off ]; then : >"$state_dir/sleep-on-power-off"; else rm -f "$state_dir/sleep-on-power-off"; fi
    exec omarchy-toggle omamobile-sleep "$want"
    ;;
  screen-record)
    # omamobile-screenrecord: Omarchy's gpu-screen-recorder can't drive the
    # phone's Mali (Mesa) GPU; this records with wf-recorder instead.
    # The page passes its choices after "on": --audio A --area full|pick.
    if [ "$want" = on ]; then
      shift 2
      exec omamobile-screenrecord start "$@"
    else
      exec omamobile-screenrecord stop
    fi
    ;;
  mobile-data)
    if command -v omamobile-sit >/dev/null 2>&1; then exec omamobile-sit data "$want"; fi
    # ModemManager: NetworkManager's first mobile (gsm) connection, by
    # UUID so a name with a colon can't split the line. Bringing it down
    # by hand also stops NetworkManager reconnecting it until it is
    # brought up again, but only until a restart: the phone's package keeps
    # the choice.
    uuid=$(nmcli -t -f UUID,TYPE connection show 2>/dev/null | awk -F: '$2 == "gsm" { print $1; exit }')
    [ -n "$uuid" ] || { echo "tile-action.sh: no mobile connection" >&2; exit 1; }
    owner_action mobile_data "$want"
    # a Wi-Fi login may still want to bring it back (omamobile-wifi-login)
    if [ "$want" = off ] && command -v omamobile-wifi-login >/dev/null 2>&1; then omamobile-wifi-login data-off || true; fi
    if [ "$want" = on ]; then exec nmcli connection up uuid "$uuid"; fi
    # not connected (no signal, airplane mode): the choice is all there is
    nmcli -t -f UUID connection show --active 2>/dev/null | grep -qxF "$uuid" || exit 0
    exec nmcli connection down uuid "$uuid"
    ;;
  sound)
    # Ring, vibrate, silent: omamobile-ring-mode has the rule, Do not disturb included.
    # "cycle" steps ring, vibrate, silent, ring; on = silent, off = ring.
    case $want in
      on) exec omamobile-ring-mode set silent ;;
      off) exec omamobile-ring-mode set ring ;;
      *) exec omamobile-ring-mode cycle ;;
    esac
    ;;
  dnd)
    # Do not disturb also silences the phone, sound and vibration:
    # on remembers the ringer and goes silent, off puts it
    # back unless something else (the alert slider, Settings) moved it since.
    # The banners themselves are Omarchy's setDnd, called by the sheet.
    prev="$state_dir/dnd-prev-profile"
    cur=$(gsettings get org.sigxcpu.feedbackd profile 2>/dev/null | tr -d "'")
    if [ "$want" = on ]; then
      mkdir -p "$state_dir"
      # a second "on" while already silent keeps the first one's memory
      if [ "$cur" != silent ] || [ ! -e "$prev" ]; then printf '%s\n' "${cur:-full}" >"$prev"; fi
      [ "$cur" = silent ] || gsettings set org.sigxcpu.feedbackd profile silent
      omamobile-sound-osd dnd >/dev/null 2>&1 || true
    else
      [ "$cur" = silent ] || { rm -f "$prev"; exit 0; }
      # no memory: this silence is the alert slider's, not ours to end
      [ -e "$prev" ] || exit 0
      back=$(head -n1 "$prev" 2>/dev/null)
      case $back in full | quiet | silent) ;; *) back=full ;; esac
      # the memory goes last: an alarm due right now reads the profile, then the memory
      [ "$back" = silent ] || gsettings set org.sigxcpu.feedbackd profile "$back" || exit $?
      rm -f "$prev"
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
