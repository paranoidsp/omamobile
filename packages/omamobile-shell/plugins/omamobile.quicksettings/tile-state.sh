#!/bin/sh
# SPDX-License-Identifier: MIT
# tile-state.sh: one read-only pass over the backends of the quick-settings
# tiles that have no Quickshell service, printed as key=value lines for
# TilesModel.parseProbe. "none" means the tile has no backend on this device.
# Nothing here writes; each probe is bounded by timeout so a hung daemon
# cannot hold the sheet's refresh.
# The groups run at once, so the lines come in any order (each is written whole): one after the other they took
# 0.85 s on the OnePlus 7.
#
#   airplane      with ModemManager's modem: on when the modem's radio is off
#                 (Wi-Fi and Bluetooth may be on again, as on Android); else
#                 on when every Wi-Fi, Bluetooth and WWAN rfkill switch is
#                 soft-blocked (none without such a switch)
#   hotspot       on while NetworkManager's "Hotspot" connection is up
#   powerprofile  power-profiles-daemon's active profile
#   saver         on while the battery saver (omamobile-saver) is on; absent
#                 without it
#   reading       reading-mode's state: on, offline (with airplane mode), off,
#                 or unfinished when a part could not be put back yet;
#                 none without the program
#   theme_mode    light or dark, as Omarchy resolves the current theme
#   theme_name    the current theme's directory name
#   nightlight    on while hyprsunset runs warmer than identity
#   stayawake     on while Omarchy's stay-awake indicator exists
#   stayawake_until  with it on for a while (the tile's long press), when
#                 it ends, in seconds since the epoch
#   sound         off while ringing, on when vibrate or silent (feedbackd's
#                 profile); sound_mode ring|vibrate|silent; none without it
#   record        on while omamobile-screenrecord (wf-recorder) records
#   data          on while omamobile-sit-data.service is active or being
#                 started again, or, with no omamobile-sitd, while
#                 NetworkManager's mobile (gsm) connection to ModemManager's
#                 modem is up; none without either
#   data_backend  mm when data comes from ModemManager
#   data_status   the operator's name (never a bare network code) and the
#                 technology when registered, else "No signal"; with data
#                 on, "No APN" or "Connecting" while no connection is up;
#                 "Roaming, paused" when roaming with data roaming off (sitd)
#                 with no modem, the one line omamobile-modem-start left in
#                 /run/omamobile/modem-refused when it refused to start
#                 the modem this boot (a stale marker from a hang, a phone
#                 not yet provisioned), so the tile can say why
#   data_signal   the signal, 0-100, while registered; -1 otherwise
#   data_switch   off when the modem's switch (omamobile-modem-switch, the
#                 Mobile network page) has the modem off for this boot: the
#                 tile stays dimmed but keeps its chevron, so the page that
#                 turns it back on can be reached; absent otherwise
#   sleep_now     yes where the phone offers it (omamobile-sleepd once)
#   sleep_power   on while the power key (and 30 s dark and locked) puts the
#                 phone to sleep; none without omamobile-sleepd
#   timer         yes where mobile-os can ring it
#   dictation     voxtype: on while recording, busy while transcribing, off
#                 when idle; down when its user service isn't running, none
#                 without voxtype (in the root image; Remove > Dictation
#                 takes it out)

t() { timeout 3 "$@" 2>/dev/null; }
have() { command -v "$1" >/dev/null 2>&1; }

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

network() {
# airplane. The modem has no rfkill switch on Qualcomm phones, so blocked
# switches alone would say "on" while it transmits.
mm=
have mmcli && mm=$(t mmcli -J -m any)
power=
if [ -n "$mm" ] && ! have omamobile-sit; then
  power=$(printf '%s' "$mm" | tr -d ' \n' | sed -n 's/.*"power-state":"\([a-z]*\)".*/\1/p')
fi
if [ "$power" = low ] || [ "$power" = off ]; then
  echo "airplane=on"
elif [ -n "$power" ] || { [ -z "$mm" ] && modem_silent; }; then
  # transmitting, or not known: never say on
  echo "airplane=off"
elif have rfkill; then
  t rfkill -rn -o TYPE,SOFT | awk '
    $1 == "wlan" || $1 == "bluetooth" || $1 == "wwan" { n++; if ($2 == "blocked") b++ }
    END { print "airplane=" (n == 0 ? "none" : (b == n ? "on" : "off")) }'
else
  echo "airplane=none"
fi

# hotspot (cache active connections once so hotspot and mobile data share one nmcli call)
active_conns=
if have nmcli; then
  active_conns=$(t nmcli -t -f NAME,TYPE,STATE connection show --active)
  if printf '%s\n' "$active_conns" | grep -q '^Hotspot:'; then
    echo "hotspot=on"
  else
    echo "hotspot=off"
  fi
else
  echo "hotspot=none"
fi

# data: the daemon's public state is world-readable; the bearer service's
# state is what "data on|off" switches.
# The status names the operator only by name: sitd's "operator" falls back
# to the numeric network code, which reads as noise, so a bare code is left
# out and the technology stands alone.
state=${OMAMOBILE_SIT_STATE:-/run/omamobile-sit/state.json}
sit_config=${OMAMOBILE_SIT_CONFIG:-/etc/omamobile/modem-sit.conf}
if have omamobile-sit && [ -r "$state" ] && have python3; then
  # With no bearer the service ends and systemd starts it again 10 s later
  # ("activating"): mobile data is still switched on then.
  unit=$(t systemctl is-active omamobile-sit-data.service)
  case $unit in
    active | activating) data=on ;;
    *) data=off ;;
  esac
  echo "data=$data"
  # The service keeps running while it waits for the bearer to answer, and
  # says so in its status line (an older one leaves that empty).
  [ "$unit" = active ] &&
    [ "$(t systemctl show -P StatusText omamobile-sit-data.service)" = connecting ] && unit=waiting
  python3 -I -c '
import json, sys
try:
    m = json.load(open(sys.argv[1])).get("modem") or {}
except (OSError, ValueError):
    sys.exit(0)
if not isinstance(m, dict):
    sys.exit(0)
if m.get("state") != "registered":
    print("data_signal=-1")
    print("data_status=No signal")
    sys.exit(0)
try:
    signal = max(0, min(100, int(m.get("signal") or 0)))
except (TypeError, ValueError):
    signal = 0
print("data_signal=%d" % signal)
def roaming_allowed(path):
    # As omamobile-sit-data reads it: on unless the file says no.
    import configparser
    parser = configparser.ConfigParser(interpolation=None)
    try:
        parser.read(path)
        return parser.getboolean("data", "roaming", fallback=True)
    except (OSError, ValueError, configparser.Error):
        return True
# Switched on is not connected: sitd says whether it holds an internet
# bearer, and a service that is being started again or still waits for an
# answer has no link, whatever sitd says.
unit = sys.argv[2]
if unit in ("active", "activating", "waiting"):
    if m.get("data_available", True) is False:
        print("data_status=No APN")
        sys.exit(0)
    # The bearer can be up here: the service only leaves out its route.
    if m.get("registration") == "roaming" and not roaming_allowed(sys.argv[3]):
        print("data_status=Roaming, paused")
        sys.exit(0)
    if unit != "active" or m.get("data", True) is False:
        print("data_status=Connecting")
        sys.exit(0)
name = str(m.get("operator_name", m.get("operator")) or "").strip()
if name.replace(" ", "").isdigit():
    name = ""
words = [w for w in (name, str(m.get("tech") or "").strip()) if w]
print("data_status=" + " ".join(words))
' "$state" "$unit" "$sit_config"
elif have python3 && [ -n "$mm" ]; then
  # ModemManager (phones whose modem has no omamobile-sitd, such as the
  # Qualcomm ones): data is on while NetworkManager's mobile connection is
  # up, which is what tile-action.sh brings up and down. data_backend=mm tells the sheet the Mobile network
  # page, which reads sitd, has nothing to show for this modem.
  # Data is NetworkManager's mobile connection being up, not the modem's
  # "connected" state, which an IMS bearer (VoLTE) also holds with mobile
  # data off.
  echo "data_backend=mm"
  if printf '%s\n' "$active_conns" | grep -q ':gsm:activated$'; then
    echo "data=on"
  else
    echo "data=off"
  fi
  printf '%s' "$mm" | python3 -I -c '
import json, sys
try:
    m = json.load(sys.stdin).get("modem") or {}
except ValueError:
    m = {}
g = m.get("generic") or {}
gpp = m.get("3gpp") or {}
state = str(g.get("state") or "")
reason = str(g.get("state-failed-reason") or "")
if state == "failed":
    print("data_signal=-1")
    print("data_status=" + ("No SIM" if "sim-missing" in reason else "Modem failed"))
    sys.exit(0)
if state == "locked":
    print("data_signal=-1")
    print("data_status=SIM locked")
    sys.exit(0)
if state in ("disabled", "disabling") or g.get("power-state") == "low":
    print("data_signal=-1")
    print("data_status=Modem off")
    sys.exit(0)
if state not in ("registered", "connecting", "connected", "disconnecting"):
    print("data_signal=-1")
    print("data_status=No signal")
    sys.exit(0)
try:
    signal = max(0, min(100, int((g.get("signal-quality") or {}).get("value") or 0)))
except (TypeError, ValueError, AttributeError):
    signal = 0
print("data_signal=%d" % signal)
name = str(gpp.get("operator-name") or "").strip()
if name.replace(" ", "").isdigit() or name == "--":
    name = ""
techs = g.get("access-technologies") or []
if isinstance(techs, str):
    techs = [techs]
order = ["5gnr", "lte", "hspa-plus", "hspa", "umts", "edge", "gprs", "gsm"]
label = {"5gnr": "5G", "lte": "LTE", "hspa-plus": "H+", "hspa": "H", "umts": "3G", "edge": "E", "gprs": "G", "gsm": "2G"}
tech = next((label[t] for t in order if t in techs), "")
words = [w for w in (name, tech) if w]
print("data_status=" + " ".join(words))
'
else
  echo "data=none"
  refused=${OMAMOBILE_MODEM_REFUSED:-/run/omamobile/modem-refused}
  why=
  if [ -r "$refused" ]; then
    why=$(head -n1 "$refused" 2>/dev/null | head -c 48)
  fi
  # A modem the owner switched off is not "no modem": its page has the
  # switch that turns it back on, so the tile keeps its chevron.
  switch=${OMAMOBILE_MODEM_SWITCH:-/usr/lib/omamobile-vendor/omamobile-modem-switch}
  if [ -x "$switch" ] && have python3 &&
     "$switch" status 2>/dev/null | python3 -I -c '
import json, sys
try:
    s = json.load(sys.stdin)
except ValueError:
    sys.exit(1)
sys.exit(0 if isinstance(s, dict) and s.get("available") and not s.get("running") else 1)
'; then
    echo "data_switch=off"
    [ -n "$why" ] || why="Modem off"
  fi
  if [ -n "$why" ]; then echo "data_status=$why"; fi
fi
}

power() {
# powerprofile
# over D-Bus: powerprofilesctl is a Python program and took 0.15 s
pp=org.freedesktop.UPower.PowerProfiles
profile=$(have busctl && t busctl --system get-property $pp /org/freedesktop/UPower/PowerProfiles $pp ActiveProfile)
case $profile in 's "'*'"') profile=${profile#s \"}; profile=${profile%\"} ;; *) profile=$(have powerprofilesctl && t powerprofilesctl get) ;; esac
echo "powerprofile=${profile:-none}"

# saver: the battery saver (omamobile-saver), from its state file
if have omamobile-saver; then
  if grep '"on": true' "${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/saver.json" >/dev/null 2>&1; then echo "saver=on"; else echo "saver=off"; fi
fi
}

looks() {
# reading: from its state file. Offline only while airplane mode really is on: it can be ended with its own tile.
if have reading-mode || [ -x "$HOME/.local/bin/reading-mode" ]; then
  st="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile"
  said=$(cat "$st/reading-mode.json" 2>/dev/null)
  case $said in
    '') echo "reading=off" ;;
    *'"on": true'*'"offline": true'*) if [ -e "$st/airplane-restore" ]; then echo "reading=offline"; else echo "reading=on"; fi ;;
    *'"on": true'*) echo "reading=on" ;;
    *) echo "reading=unfinished" ;;
  esac
else
  echo "reading=none"
fi

# theme
if have omarchy-theme-color; then
  echo "theme_mode=$(t omarchy-theme-color mode)"
fi
name_file="$HOME/.local/state/omarchy/current/theme.name"
[ -r "$name_file" ] && echo "theme_name=$(head -n1 "$name_file")"
}

night() {
# nightlight
if have hyprsunset && have omarchy-toggle-nightlight; then
  case $(t omarchy-toggle-nightlight --status) in
    *'"enabled":true'*) echo "nightlight=on" ;;
    *) # Omarchy's own switch leaves the darkening of Settings' night light: still on, then, and a tap takes it off
      case $(t hyprctl hyprsunset gamma 2>/dev/null) in
        '' | *[!0-9.]* | 100 | 100.*) echo "nightlight=off" ;;
        *) echo "nightlight=on" ;;
      esac ;;
  esac
else
  echo "nightlight=none"
fi
}

sounds() {
# stayawake
if [ -e "$HOME/.local/state/omarchy/indicators/stay-awake" ]; then
  echo "stayawake=on"
  # The end the tile's long press set (tile-action.sh stay-awake more).
  until=$(cat "$HOME/.local/state/omarchy/indicators/stay-awake" 2>/dev/null)
  case $until in '' | *[!0-9]*) ;; *) echo "stayawake_until=$until" ;; esac
else
  echo "stayawake=off"
fi

# feedbackd's profile, asked once for the two below; empty without its schema
sp=
have gsettings && sp=$(t gsettings get org.sigxcpu.feedbackd profile)

# dnd_alarms: what alarms do now, for the Do not disturb tile: that changes nothing for them, only the sound mode does
# (haptics.py alarm_in has the rule). Read from Settings' file: a Python start per look is too much here.
if have omamobile-alarm-ring && have gsettings; then
  st="${XDG_STATE_HOME:-$HOME/.local/state}/omamobile"
  mode=$sp
  case $mode in *silent*) [ ! -e "$st/dnd-prev-profile" ] || mode=$(head -n1 "$st/dnd-prev-profile") ;; esac
  case $mode in
    *quiet*) row=alarms-vibrate how=loud ;;
    *silent*) row=alarms-silent how=off ;;
    *) row= how=loud ;;
  esac
  set_to=
  [ -z "$row" ] || set_to=$(sed -n "s/.*\"$row\": *\"\([a-z]*\)\".*/\1/p" "$st/alarms.json" 2>/dev/null)
  echo "dnd_alarms=${set_to:-$how}"
fi

# sound: feedbackd's profile as ring, vibrate or silent (the tile is "on"
# unless ringing); none without feedbackd's schema
if [ -n "$sp" ]; then
  case $sp in
    *full*) echo "sound=off"; echo "sound_mode=ring" ;;
    *quiet*) echo "sound=on"; echo "sound_mode=vibrate" ;;
    *silent*) echo "sound=on"; echo "sound_mode=silent" ;;
    *) echo "sound=none" ;;
  esac
else
  echo "sound=none"
fi
}

programs() {
# record
if have omamobile-screenrecord && have wf-recorder; then
  echo "record=$(t omamobile-screenrecord status || echo off)"
else
  echo "record=none"
fi

# timer: an alarm of mobile-os (omamobile-settings)
if have mobile-os; then echo "timer=yes"; else echo "timer=none"; fi

# sleep_now
if have omamobile-sleepd && t omamobile-sleepd once-offered; then echo "sleep_now=yes"; else echo "sleep_now=none"; fi

# sleep_power: the flag omamobile-sleepd goes by
if have omamobile-sleepd; then
  if [ -f "$HOME/.local/state/omarchy/toggles/omamobile-sleep" ]; then echo "sleep_power=on"; else echo "sleep_power=off"; fi
else
  echo "sleep_power=none"
fi
}

dictation() {
# dictation: the daemon writes idle, recording or transcribing to its state
# file (state_file = "auto" in Omarchy's voxtype config). A stale file
# outlives a stopped daemon, so the user service has to be active too.
if have voxtype; then
  if t systemctl --user is-active --quiet voxtype.service; then
    vstate=
    [ -n "${XDG_RUNTIME_DIR:-}" ] && vstate=$(head -n1 "$XDG_RUNTIME_DIR/voxtype/state" 2>/dev/null)
    case $vstate in
      recording) echo "dictation=on" ;;
      transcribing) echo "dictation=busy" ;;
      *) echo "dictation=off" ;;
    esac
  elif [ -x "${OMAMOBILE_VOICE_DEMAND:-/usr/local/lib/omamobile-voice-demand/voice-demand}" ] && [ "$(t systemctl --user is-enabled voxtype.service)" = disabled ]; then
    # started on demand: a tap starts it, by way of the voice bar
    echo "dictation=off"
  else
    echo "dictation=down"
  fi
else
  echo "dictation=none"
fi
}

for group in network power looks night sounds programs dictation; do $group & done
wait
