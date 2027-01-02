#!/bin/bash
# SPDX-License-Identifier: MIT
# omamobile-keys' volume keys: a photo while the Camera app (omacam) is in
# front of an unlocked phone, once per press; the volume otherwise. Stand-ins
# for hyprctl, omacam, omarchy-shell and omarchy-audio-output-volume record
# what was called.
set -euo pipefail
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/run"
log=$t/calls
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
cat >"$t/bin/omacam" <<STUB
#!/bin/bash
echo "omacam \$*" >>"$log"
STUB
cat >"$t/bin/omarchy-audio-output-volume" <<STUB
#!/bin/bash
echo "volume \$*" >>"$log"
STUB
cat >"$t/bin/omarchy-shell" <<STUB
#!/bin/bash
cat "$t/locked"
STUB
chmod +x "$t"/bin/*
# The panel's own state (backlight bl_power, the DRM connector's dpms) is read
# from this fake sysfs, never from the machine the test runs on.
mkdir -p "$t/sys/class/backlight/panel" "$t/sys/class/drm/card0-DSI-1"
echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo On >"$t/sys/class/drm/card0-DSI-1/dpms"; echo connected >"$t/sys/class/drm/card0-DSI-1/status"
export PATH="$t/bin:$PATH" XDG_RUNTIME_DIR="$t/run" OMAMOBILE_KEYS_SYSFS="$t/sys"
keys() { bash "$here/bin/omamobile-keys" "$@"; }
fail() { printf 'not ok - %s\n' "$1" >&2; cat "$log" >&2 2>/dev/null; exit 1; }
reset() { : >"$log"; rm -rf "$t/run/omamobile-keys"; }
# (the last part of this file covers omamobile-volume; a machine that has it installed must not be asked)
printf '#!/bin/sh\nexit 2\n' >"$t/bin/omamobile-volume"; chmod +x "$t/bin/omamobile-volume"
# Under qemu-user (arm64 builds on x86, where this shell's cmdline starts with
# qemu-aarch64) every run of the key script is slow, so a few checks below look
# at what happened instead of how long it took. Native runs keep the timings.
qemu=
[[ $(tr '\0' ' ' 2>/dev/null </proc/$$/cmdline) =~ ^/[^\ ]*/qemu-aarch64(-static)?\  ]] && qemu=1

echo foot >"$t/class"; echo false >"$t/locked"
reset; keys volume-up; [[ $(cat "$log") == "volume raise" ]] || fail "volume up raises the volume"
reset; keys volume-down; sleep 0.4; [[ $(cat "$log") == "volume lower" ]] || fail "volume down lowers the volume"

echo omacam >"$t/class"
reset; keys volume-up; [[ $(cat "$log") == "omacam --remote shutter" ]] || fail "volume up takes a photo in the camera"
reset; keys volume-down; sleep 0.4; [[ $(cat "$log") == "omacam --remote shutter" ]] || fail "volume down takes a photo in the camera"
# Key repeat comes every few tens of ms. Under qemu-user one run of the key script
# alone takes 0.7-1.6 s (measured), so the repeats land past the 700 ms window and
# each reads as a fresh press: there a stand-in date steps 100 ms per call instead.
if [[ $qemu ]]; then
  mkdir -p "$t/clock"; echo 0 >"$t/clock/n"
  cat >"$t/clock/date" <<STUB
#!/bin/bash
n=\$(<"$t/clock/n"); echo \$((n + 1)) >"$t/clock/n"
echo \$(( (1700000000000 + n * 100) * 1000000 ))
STUB
  chmod +x "$t/clock/date"; PATH="$t/clock:$PATH"
fi
reset; keys volume-up; keys volume-up; keys volume-up
[[ $qemu ]] && PATH=${PATH#"$t/clock:"}
[[ $(grep -c shutter "$log") == 1 ]] || fail "a held key takes one photo"

echo true >"$t/locked"
reset; keys volume-up; [[ $(cat "$log") == "volume raise" ]] || fail "a locked phone changes the volume, never takes a photo"
# Fast path for non-camera windows: neither python3 nor jq is spawned.
mkdir -p "$t/no-parser"
for p in python3 jq; do
  printf '#!/bin/bash\necho "unexpected %s" >>"%s"\nexit 1\n' "$p" "$log" >"$t/no-parser/$p"
done
chmod +x "$t/no-parser"/*
echo foot >"$t/class"; echo false >"$t/locked"
reset; PATH="$t/no-parser:$PATH" keys volume-up
[[ $(cat "$log") == "volume raise" ]] || fail "non-camera window skips python3 and jq"
# A match in another JSON field ("title": "omacam") is still rejected by jq,
# and empty/non-object/invalid JSON falls back to volume.
cp "$t/bin/hyprctl" "$t/hyprctl.class"
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
cat "$t/payload"
STUB
chmod +x "$t/bin/hyprctl"
for payload in '{"class":"foot","title":"omacam"}' '{}' '[]' 'null' 'not-json' ''; do
  printf '%s\n' "$payload" >"$t/payload"
  reset; keys volume-up; [[ $(cat "$log") == "volume raise" ]] || fail "non-omacam payload ($payload) raises volume"
done
mv "$t/hyprctl.class" "$t/bin/hyprctl"
echo "ok - volume keys: camera shutter in front, volume otherwise"

# A ringing call: a volume key silences it and moves no volume; with nothing ringing the key is a volume key.
cat >"$t/bin/busctl" <<STUB
#!/bin/bash
if [[ -e "$t/run/ringing" ]]; then rm "$t/run/ringing"; echo "silenced" >>"$log"; echo "b true"; else echo "b false"; fi
STUB
printf '#!/bin/bash\nshift\nexec "$@"\n' >"$t/bin/timeout"; chmod +x "$t/bin/busctl" "$t/bin/timeout"
echo foot >"$t/class"; echo false >"$t/locked"
for k in volume-up volume-down; do
  reset; : >"$t/run/ringing"; keys $k; [[ $qemu ]] || keys $k; sleep 0.4
  [[ $(cat "$log") == silenced ]] || fail "$k silences a ringing call, once, and changes no volume"
done
reset; keys volume-up; [[ $(tail -1 "$log") == "volume raise" ]] || fail "nothing ringing: the volume key is a volume key"
rm "$t/bin/busctl" "$t/bin/timeout"

# An alarm that rings: either volume key snoozes it, once, whatever is in front, and the volume stays
cat >"$t/bin/mobile-os" <<STUB
#!/bin/bash
echo "mobile-os \$*" >>"$log"
[[ -s "$t/run/omamobile-alarm.json" ]] || exit 1
rm "$t/run/omamobile-alarm.json"
STUB
printf '#!/bin/bash\n' >"$t/bin/omarchy-osd"; chmod +x "$t/bin/mobile-os" "$t/bin/omarchy-osd"
for c in foot omacam; do for l in true false; do for k in volume-up volume-down; do
  echo $c >"$t/class"; echo $l >"$t/locked"; reset; echo '{}' >"$t/run/omamobile-alarm.json"
  keys $k; [[ $qemu ]] || keys $k; sleep 0.3
  [[ $(cat "$log") == "mobile-os alarm answer snooze" ]] || fail "$k snoozes a ringing alarm, and only that ($c, locked $l)"
done; done; done
[[ $qemu ]] || { sleep 0.8; echo foot >"$t/class"; : >"$log"; keys volume-up; [[ $(cat "$log") == "volume raise" ]] || fail "the next press changes the volume again"; }
reset; : >"$t/run/omamobile-alarm.json"; keys volume-up
[[ $(tail -1 "$log") == "volume raise" ]] || fail "a file left by an alarm that is over doesn't take the volume keys"
rm -f "$t/run/omamobile-alarm.json"; echo true >"$t/locked"
echo "ok - volume keys: a ringing alarm is snoozed, and nothing else"

# Find my phone rings until Stop: a volume key neither ends it nor changes the volume; a file left by a killed ring takes no key
echo false >"$t/locked"
for k in volume-up volume-down; do
  reset; echo "{\"id\":\"find-my-phone\",\"until\":$(($(date +%s) + 12))}" >"$t/run/omamobile-alarm.json"
  keys $k
  ! grep -qE "^(mobile-os|volume )" "$log" || fail "$k leaves a ringing Find my phone alone"
done
reset; echo "{\"id\":\"find-my-phone\",\"until\":$(($(date +%s) - 60))}" >"$t/run/omamobile-alarm.json"; keys volume-up
grep -q "^mobile-os alarm answer snooze" "$log" || fail "an old Find my phone file is treated as any other"
rm -f "$t/run/omamobile-alarm.json"; echo true >"$t/locked"
echo "ok - volume keys don't end Find my phone"

# The power key's short press, by lock state and screen state. hyprctl answers
# both the window class and the monitors' dpmsStatus; the backlight tools are
# stubs, and with no backlight device name (omarchy-hw-display answers nothing)
# bl_power is not consulted; the flash block below gives the panel a fake one.
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"dpmsStatus": %s}]\n' "\$(cat "$t/dpms")"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
cat >"$t/bin/omarchy-hw-display" <<STUB
#!/bin/bash
echo ""
STUB
# No screensaver on this machine, whatever Omarchy runs here.
cat >"$t/bin/pgrep" <<STUB
#!/bin/bash
exit 1
STUB
for tool in omarchy-brightness-display omarchy-system-lock omarchy-shell brightnessctl; do
  cat >"$t/bin/$tool" <<STUB
#!/bin/bash
[[ "$tool \$*" == "omarchy-shell lock isLocked" ]] && { cat "$t/locked"; exit 0; }
[[ "$tool \$*" == "omarchy-shell lock status" ]] && { printf '{"locked":true,"secure":%s}\n' "\$(cat "$t/secure")"; exit 0; }
echo "$tool \$*" >>"$log"
STUB
done
chmod +x "$t"/bin/*
# omamobile-sleepd decides itself (toggle, inhibitors); the key only asks.
cat >"$t/bin/omamobile-sleepd" <<STUB
#!/bin/bash
echo "omamobile-sleepd \$*" >>"$log"
STUB
chmod +x "$t"/bin/*
echo true >"$t/secure"
echo foot >"$t/class"
press() { reset; keys power-down; keys power-up; sleep 0.5; }

# The lock hears that its screen goes dark before the panel goes off, so it
# is back on its glance view for the next wake (patches/omarchy/0023).
before() { awk -v a="$1" -v b="$2" '{ sub(/ +$/, "") } $0 == a && !x { x = NR } $0 == b && !y { y = NR } END { exit !(x && y && x < y) }' "$log"; }
echo false >"$t/locked"; echo true >"$t/dpms"
press; grep -q "omarchy-system-lock" "$log" || fail "unlocked and lit: a press locks"
grep -q "omarchy-shell shell call omamobile.voice lock" "$log" || fail "a press that locks ends a dictation"
# OMAMOBILE_POWER_KEY_ANDROID=1 (device-panther): Android's fade to black
# first, the shell's screenOff, then the panel off before the lock. Off, as
# before: no fade, the lock first.
if [[ ${OMAMOBILE_POWER_KEY_ANDROID:-} == 1 ]]; then
  before "omarchy-shell shell call omamobile.home screenOff" "omarchy-system-lock" \
    || fail "unlocked and lit, as Android's: the fade to black first, then the lock"
else
  grep -q "screenOff" "$log" && fail "unlocked and lit, shared default: no fade, as before"
fi
before "omarchy-system-lock" "omarchy-shell lock dark" && before "omarchy-shell lock dark" "omarchy-brightness-display off" \
  || fail "unlocked and lit: the new lock hears it goes dark, before the panel goes off"

# The flash: Hyprland reports the display off at once (dpmsStatus) but the panel
# goes off only when the compositor commits it, 0.3 s later on the Pixel 8 Pro
# (measured), so the saved brightness must not go back before the panel itself
# reads as off (bl_power 4 or the connector's dpms Off), or the lock screen shows
# at full brightness for an instant. Here the stand-in flips hyprctl's dpmsStatus
# when "omarchy-brightness-display off" is called and the panel 0.4 s later,
# writing "panel-off" to the log just before it does (before, not after: the
# key handler polls the panel files every 50 ms, and with the log line written
# last it could see the panel off and log its own lines first on a loaded
# machine, which failed CI on 2026-11-18); with a real device name, a saved
# level of 2083, and a second case where the panel never goes off.
# logged LINE: wait up to 10 s for LINE in the log, so a slow machine is
# waited for and a fast one loses no time.
logged() { local _; for _ in $(seq 100); do grep -qxF -- "$1" "$log" && return 0; sleep 0.1; done; return 1; }
mkdir -p "$t/orig"; cp "$t"/bin/omarchy-hw-display "$t"/bin/brightnessctl "$t"/bin/omarchy-brightness-display "$t/orig/"
cat >"$t/bin/omarchy-hw-display" <<STUB
#!/bin/bash
echo panel
STUB
cat >"$t/bin/brightnessctl" <<STUB
#!/bin/bash
[[ "\$*" == *" get" ]] && { echo 2083; exit 0; }
echo "brightnessctl \$*" >>"$log"
STUB
cat >"$t/bin/omarchy-brightness-display" <<STUB
#!/bin/bash
echo "omarchy-brightness-display \$*" >>"$log"
if [[ \$1 == off && -f "$t/async-off" ]]; then
  echo false >"$t/dpms"
  ( sleep 0.4; echo "panel-off" >>"$log"; echo 4 >"$t/sys/class/backlight/panel/bl_power"; echo Off >"$t/sys/class/drm/card0-DSI-1/dpms" ) >/dev/null 2>&1 &
fi
STUB
chmod +x "$t"/bin/*
panel_on() { echo true >"$t/dpms"; mkdir -p "$t/sys/class/backlight/panel" "$t/sys/class/drm/card0-DSI-1"; echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo On >"$t/sys/class/drm/card0-DSI-1/dpms"; echo connected >"$t/sys/class/drm/card0-DSI-1/status"; }
echo false >"$t/locked"; panel_on; : >"$t/async-off"
reset; keys power-down; keys power-up; logged "omamobile-sleepd now" || fail "flash: the press ends by asking for sleep"
before "brightnessctl -q -d panel set 0" "omarchy-system-lock" || fail "flash: the panel goes dark by the backlight before the lock is built"
before "panel-off" "brightnessctl -q -d panel set 2083" || fail "flash: the saved brightness goes back only after the panel is off"
before "panel-off" "omamobile-sleepd now" || fail "flash: sleep is asked for after the panel is off"
# The panel never goes off: the key handler still puts the brightness back and
# asks for sleep, after at most about 1 s.
rm -f "$t/async-off"; panel_on
reset; start=$(date +%s%N); keys power-down; keys power-up
for _ in $(seq 60); do grep -q "brightnessctl -q -d panel set 2083" "$log" && break; sleep 0.1; done
# The limit is read from `date`, never from EPOCHREALTIME (a comma locale writes it with a comma).
grep -q EPOCHREALTIME "$here/bin/omamobile-keys" && fail "flash: the wait's clock doesn't depend on the locale"
# ... and never from date's %3N: uutils' date (0.10.0) drops the nanoseconds'
# leading zeros before it takes three digits, so one reading in ten was wrong
# and this wait ended up to 400 ms early on the build machine (2026-11-11).
grep -q '%[0-9]N' "$here/bin/omamobile-keys" && fail "flash: the wait's clock doesn't use date's %3N"
took=$(( ($(date +%s%N) - start) / 1000000 ))
grep -q "brightnessctl -q -d panel set 2083" "$log" || fail "flash: with a panel that never goes off the brightness still goes back"
# The bound covers two runs of the key script too: under qemu-user this case
# took 2.7 s in all, measured, so only there the ceiling is wider. The 900 ms floor stays.
max=2500
[[ $qemu ]] && max=5000
(( took >= 900 && took < max )) || fail "flash: with a panel that never goes off the wait lasts about 1 s ($took ms)"
# No panel files at all (another machine): Hyprland's answer is all there is.
rm -rf "$t/sys/class/drm/card0-DSI-1" "$t/sys/class/backlight/panel"; : >"$t/async-off"
# Under qemu-user the two runs of the key script alone take about 2 s, so there a
# stand-in sleep counts the wait's 50 ms polls instead: none means the first look
# found the screen off, i.e. Hyprland's word ended the wait at once.
if [[ $qemu ]]; then
  mkdir -p "$t/polls"; : >"$t/polls/n"
  printf '#!/bin/bash\n[[ $1 == 0.05 ]] && echo poll >>"%s"\nexec %s "$@"\n' "$t/polls/n" "$(type -P sleep)" >"$t/polls/sleep"
  chmod +x "$t/polls/sleep"; PATH="$t/polls:$PATH"
fi
reset; start=$(date +%s%N); keys power-down; keys power-up
took=$(( ($(date +%s%N) - start) / 1000000 ))
[[ $qemu ]] && PATH=${PATH#"$t/polls:"}
# The stand-in's delayed half still runs here (its writes fail, the files are
# gone): give it its 0.4 s before the next case puts the panel files back, or
# it turns that new panel off behind the test's back.
sleep 1
logged "brightnessctl -q -d panel set 2083" || fail "flash: with no panel files the brightness goes back by Hyprland's word"
if [[ $qemu ]]; then
  [[ ! -s $t/polls/n ]] || fail "flash: with no panel files Hyprland's word ends the wait at once, not at the bound ($(wc -l <"$t/polls/n") polls, $took ms)"
else
  (( took < 1500 )) || fail "flash: with no panel files Hyprland's word ends the wait at once, not at the bound ($took ms)"
fi
# A connector that is not connected (a second, unused one) says Off and must not end the wait.
panel_on; mkdir -p "$t/sys/class/drm/card0-DSI-2"; echo Off >"$t/sys/class/drm/card0-DSI-2/dpms"; echo disconnected >"$t/sys/class/drm/card0-DSI-2/status"; : >"$t/async-off"
reset; keys power-down; keys power-up; logged "brightnessctl -q -d panel set 2083" || fail "flash: with an unconnected connector the brightness still goes back"
before "panel-off" "brightnessctl -q -d panel set 2083" || fail "flash: an unconnected connector's Off does not end the wait"
rm -rf "$t/sys/class/drm/card0-DSI-2"; panel_on
cp "$t"/orig/omarchy-hw-display "$t"/orig/brightnessctl "$t"/orig/omarchy-brightness-display "$t/bin/"
echo "ok - power press unlocked and lit: the brightness comes back only after the panel is off (and still after 1 s if it never is)"
echo false >"$t/locked"; echo false >"$t/dpms"
press; grep -q "omarchy-brightness-display on" "$log" || fail "unlocked and dark: a press lights the screen"
grep -q "omarchy-system-lock" "$log" && fail "unlocked and dark: a press does not lock"
echo true >"$t/locked"; echo true >"$t/dpms"
press; grep -q "omarchy-brightness-display off" "$log" || fail "locked and lit: a press turns the screen off"
before "omarchy-shell lock dark" "omarchy-brightness-display off" || fail "locked and lit: the lock hears it goes dark, before the panel goes off"
grep -q "omarchy-system-lock" "$log" && fail "locked and lit: a press does not lock again"
grep -q "omamobile.voice lock" "$log" && fail "locked already: the voice bar is not called"
echo true >"$t/locked"; echo false >"$t/dpms"
press; grep -q "omarchy-shell lock wake" "$log" || fail "locked and dark: a press wakes the lock screen"
grep -q "omarchy-brightness-display on" "$log" || fail "locked and dark: a press lights the screen"
grep -q "lock dark" "$log" && fail "locked and dark: a wake doesn't tell the lock it went dark"
grep -q "omarchy-system-lock" "$log" && fail "locked and dark: a press does not lock again"
# A folded Pixel Fold: the inner panel's backlight reads off and its monitor is
# disabled (keeping dpmsStatus true); the lit cover, on simpledrm, has none.
cp "$t/bin/hyprctl" "$t/orig/hyprctl"; cp "$t/bin/omarchy-hw-display" "$t/orig/hw-display"
printf '#!/bin/bash\necho panel\n' >"$t/bin/omarchy-hw-display"
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"name":"DSI-1","dpmsStatus":true,"disabled":true},{"name":"Unknown-1","dpmsStatus":%s,"disabled":false}]\n' "\$(cat "$t/dpms")"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
chmod +x "$t/bin/hyprctl" "$t/bin/omarchy-hw-display"
mkdir -p "$t/sys/class/backlight/panel"; echo 4 >"$t/sys/class/backlight/panel/bl_power"
echo true >"$t/locked"; echo true >"$t/dpms"
press; grep -q "omarchy-brightness-display off" "$log" || fail "folded, locked and the cover lit: a press turns the screen off"
grep -q "omarchy-shell lock wake" "$log" && fail "folded, locked and the cover lit: a press doesn't wake"
echo false >"$t/dpms"
press; grep -q "omarchy-shell lock wake" "$log" || fail "folded, locked and the cover off: a press wakes the lock screen"
cp "$t/orig/hyprctl" "$t/bin/hyprctl"; cp "$t/orig/hw-display" "$t/bin/omarchy-hw-display"
echo 0 >"$t/sys/class/backlight/panel/bl_power"
# hyprctl failing must read as "screen on": the press locks, never wakes blind.
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
exit 1
STUB
echo false >"$t/locked"
press; grep -q "omarchy-system-lock" "$log" || fail "an unanswered screen state reads as lit: the press locks"
echo "ok - power key: lock, screen off, and wake by lock and screen state, and on a folded Fold by the cover"

# OMAMOBILE_POWER_KEY_WAKE=press (OnePlus 7 and 7T): a dark screen lights as the key goes down, the display before any
# question; the release then has nothing left to do. Everything else is the shared default. The connector says dark here.
# (OMAMOBILE_POWER_KEY_ANDROID=1 has its own wake on the press and wins.)
if [[ ${OMAMOBILE_POWER_KEY_ANDROID:-} != 1 ]]; then
cp "$t/bin/hyprctl" "$t/bin/hyprctl.kept"; cp "$t/bin/omarchy-shell" "$t/bin/omarchy-shell.kept"; cp "$t/bin/pgrep" "$t/bin/pgrep.kept"
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"dpmsStatus": %s}]\n' "\$(cat "$t/dpms")"; exit 0; fi
if [[ "\$*" == *dpms*enable* ]]; then echo "display on" >>"$log"; echo true >"$t/dpms"; echo On >"$t/sys/class/drm/card0-DSI-1/dpms"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
cat >"$t/bin/omarchy-shell" <<STUB
#!/bin/bash
[[ "\$*" == "lock isLocked" ]] && { echo "asked isLocked" >>"$log"; cat "$t/locked"; exit 0; }
[[ "\$*" == "lock status" ]] && { printf '{"locked":true,"secure":%s}\n' "\$(cat "$t/secure")"; exit 0; }
echo "omarchy-shell \$*" >>"$log"
[[ "\$*" == "lock wake" ]] && { [[ \$(cat "$t/locked") == true ]] && echo ok || echo unlocked; }
exit 0
STUB
chmod +x "$t"/bin/*
pkeys() { OMAMOBILE_POWER_KEY_WAKE=press keys "$@"; }
goes_dark() { echo false >"$t/dpms"; echo Off >"$t/sys/class/drm/card0-DSI-1/dpms"; }
is_lit() { echo true >"$t/dpms"; echo On >"$t/sys/class/drm/card0-DSI-1/dpms"; }
echo true >"$t/secure"
for locked in true false; do
  echo $locked >"$t/locked"; goes_dark; reset; pkeys power-down; sleep 0.2
  grep -q "^display on" "$log" || fail "press wakes: dark (locked $locked), the display goes on before the key is let go"
  grep -q "asked isLocked" "$log" && fail "press wakes: no question comes before the display (locked $locked)"
  pkeys power-up; sleep 0.6
  [[ $(grep -c "^display on" "$log") == 1 ]] || fail "press wakes: once per press (locked $locked)"
  grep -qE "brightness-display off|omarchy-system-lock|lock dark|sleepd now" "$log" && fail "press wakes: the release turns nothing off (locked $locked)"
  [[ ! -e $t/run/omamobile-keys/woke-on-press ]] || fail "press wakes: the release takes the mark away (locked $locked)"
done
# a lit screen: the press alone does nothing, the release turns it off, as before
echo true >"$t/locked"; is_lit; reset; pkeys power-down; sleep 0.2
grep -qE "display on|brightness-display|lock wake" "$log" && fail "press wakes: a lit screen waits for the release"
pkeys power-up; sleep 0.3; grep -q "omarchy-brightness-display off" "$log" || fail "press wakes: lit and locked, the release turns the screen off"
echo false >"$t/locked"; is_lit; reset; pkeys power-down; pkeys power-up; sleep 0.3
grep -q "omarchy-system-lock" "$log" || fail "press wakes: lit and unlocked, a press still locks"
# a mark whose release never came (Hyprland drops it after a second key) doesn't eat the next press
echo true >"$t/locked"; is_lit; reset; mkdir -p "$t/run/omamobile-keys"; echo 1 >"$t/run/omamobile-keys/woke-on-press"
pkeys power-down; pkeys power-up; sleep 0.3; grep -q "omarchy-brightness-display off" "$log" || fail "press wakes: a mark left over doesn't eat a press"
# the press before is still at work: this one decides on its release, behind it
goes_dark; reset; mkdir -p "$t/run/omamobile-keys"
flock "$t/run/omamobile-keys/short.lock" sleep 0.8 & sleep 0.1
pkeys power-down; sleep 0.1; grep -q "display on" "$log" && fail "press wakes: not while the press before is still at work"
pkeys power-up; wait; sleep 0.6; grep -q "display on" "$log" || fail "press wakes: behind the press before, the release wakes"
# held: locked, one wake and no menu; the screenshot chord from a dark screen takes none, as before
goes_dark; reset; pkeys power-down; sleep 1; pkeys power-up; sleep 0.2
[[ $(grep -c "^display on" "$log") == 1 ]] || fail "press wakes: held, it wakes once"
grep -qE "omarchy-menu|brightness-display off" "$log" && fail "press wakes: held on the lock, no menu and it stays lit"
goes_dark; reset; pkeys power-down; pkeys volume-down; sleep 0.9
grep -q "screenshot" "$log" && fail "press wakes: no screenshot from a dark screen"
# dark with the screensaver up and no lock: the press locks
printf '#!/bin/bash\nexit 0\n' >"$t/bin/pgrep"
echo false >"$t/locked"; goes_dark; reset; pkeys power-down; pkeys power-up; sleep 0.5
grep -q "omarchy-system-lock" "$log" || fail "press wakes: over the screensaver it locks"
# without the switch nothing happens before the release
echo true >"$t/locked"; goes_dark; reset; keys power-down; sleep 0.2
grep -qE "display on|brightness-display on" "$log" && fail "without the switch the press alone wakes nothing"
is_lit; for f in hyprctl omarchy-shell pgrep; do mv "$t/bin/$f.kept" "$t/bin/$f"; done
echo "ok - power key, wake on the press: display first, once, and the release leaves it lit"
fi

# A double tap on the touchscreen (omamobile-doubletap): a dark screen wakes
# as a short press wakes it, locked or not; a lit one is left alone.
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"dpmsStatus": %s}]\n' "\$(cat "$t/dpms")"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
tap2() { reset; keys double-tap; }
echo true >"$t/locked"; echo false >"$t/dpms"
tap2; grep -q "omarchy-shell lock wake" "$log" && grep -q "omarchy-brightness-display on" "$log" \
  || fail "double tap, locked and dark: wakes the lock screen and lights it"
echo false >"$t/locked"; echo false >"$t/dpms"
tap2; grep -q "omarchy-brightness-display on" "$log" || fail "double tap, unlocked and dark: lights the screen"
grep -q "omarchy-shell lock wake" "$log" && fail "double tap, unlocked and dark: no lock wake"
for locked in true false; do
  echo $locked >"$t/locked"; echo true >"$t/dpms"
  tap2; [[ ! -s $log ]] || fail "double tap on a lit screen (locked $locked) does nothing"
done
grep -qE "omarchy-system-lock|lock dark|omamobile-sleepd" "$log" && fail "a double tap never locks or sleeps"
[[ ! -e $t/run/omamobile-keys/power-wake ]] || fail "a double tap doesn't swallow the next power press"
echo "ok - double tap: wakes a dark screen, locked or not, and leaves a lit one alone"

# The screen gone dark while unlocked (omamobile-doubletap tells): it locks,
# and the new lock hears it is dark, so a touch on the dark screen reaches
# the lock, never the app under it. Lit, or already locked: nothing.
darku() { reset; keys dark-unlocked; }
echo false >"$t/locked"; echo false >"$t/dpms"
darku; before "omarchy-system-lock" "omarchy-shell lock dark" || fail "dark and unlocked: locks, then the lock hears it is dark"
logged "omarchy-shell shell call omamobile.voice lock " || fail "dark and unlocked: the lock ends a dictation"
grep -qE "brightness-display|omamobile-sleepd" "$log" && fail "dark and unlocked: the panel is left as it is"
echo false >"$t/locked"; echo true >"$t/dpms"
darku; [[ ! -s $log ]] || fail "lit and unlocked: dark-unlocked does nothing"
echo true >"$t/locked"; echo false >"$t/dpms"
darku; [[ ! -s $log ]] || fail "dark and locked: dark-unlocked does nothing"
# omamobile-call-proximity's marker counts only while a live process holds
# the lock on it: a stand-in holder here, then killed as a SIGKILL would.
marker=$t/run/omamobile-call-proximity
echo false >"$t/locked"; echo false >"$t/dpms"; mkdir -p "$t/run"
flock -o "$marker" sleep 30 & holder=$!   # -o: the lock is the flock process's alone
for _ in $(seq 50); do flock -n "$marker" true 2>/dev/null || break; sleep 0.05; done
darku; [[ ! -s $log ]] || fail "dark for the ear in a call (the marker held): dark-unlocked leaves it unlocked"
child=$(pgrep -P "$holder" || true)
kill -KILL "$holder"; wait "$holder" 2>/dev/null || true; [[ -z $child ]] || kill "$child" 2>/dev/null || true
for _ in $(seq 50); do flock -n "$marker" true 2>/dev/null && break; sleep 0.05; done
[[ -e $marker ]] || fail "the killed holder's marker is still there for this check"
darku; before "omarchy-system-lock" "omarchy-shell lock dark" || fail "a marker whose holder was killed is not believed: it locks"
rm -f "$marker"; echo 4242 >"$marker"
darku; before "omarchy-system-lock" "omarchy-shell lock dark" || fail "a stale marker no one holds is not believed: it locks"
rm -f "$marker"
darku; before "omarchy-system-lock" "omarchy-shell lock dark" || fail "no marker: it locks"
[[ ! -e $marker ]] || fail "dark-unlocked never creates the marker"
echo "ok - a screen gone dark while unlocked locks, as on Android, except at the ear in a call (a held marker only)"

# Off by the idle time with the lock due later (omamobile-omarchy patch 0075):
# the idle service's marker and its own word together. Neither going dark nor a
# press then locks; a marker the shell doesn't confirm counts for nothing.
cp "$t/bin/omarchy-shell" "$t/bin/omarchy-shell.kept"
cat >"$t/bin/omarchy-shell" <<STUB
#!/bin/bash
[[ \$1 == idle ]] && { cat "$t/idle"; exit 0; }
echo "omarchy-shell \$*" >>"$log"
cat "$t/locked"
STUB
echo '{"screenOff":true}' >"$t/idle"; : >"$t/run/omamobile-idle-dark"
echo false >"$t/locked"; echo false >"$t/dpms"
darku; grep -q "omarchy-system-lock" "$log" && fail "screen off before the lock is due: dark-unlocked leaves it unlocked"
echo false >"$t/dpms"; reset; keys power-down; keys power-up; sleep 0.5
grep -q "brightness-display on" "$log" || fail "screen off before the lock is due: a press wakes it"
grep -q "omarchy-system-lock" "$log" && fail "screen off before the lock is due: a press doesn't lock"
# the press itself lit it already
echo true >"$t/dpms"; reset; keys power-down; keys power-up; sleep 0.5
grep -q "omarchy-system-lock" "$log" && fail "just woken from the idle dark: the same press doesn't lock"
echo '{"screenOff":false}' >"$t/idle"; reset; sleep 0.4; keys power-down; keys power-up; sleep 0.5
grep -q "omarchy-system-lock" "$log" || fail "a marker the shell doesn't confirm: a press locks as before"
rm -f "$t/run/omamobile-idle-dark"; echo '{"screenOff":true}' >"$t/idle"; echo false >"$t/dpms"
darku; grep -q "omarchy-system-lock" "$log" || fail "no marker: dark-unlocked locks as before"
mv "$t/bin/omarchy-shell.kept" "$t/bin/omarchy-shell"
echo "ok - a screen off before the lock is due: neither the dark nor a press locks"

# A lock slower than the long-press timer (it takes about a second on the
# phone) must not turn the short press into a long one that wakes the lock.
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"dpmsStatus": %s}]\n' "\$(cat "$t/dpms")"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
mv "$t/bin/omarchy-system-lock" "$t/bin/omarchy-system-lock.fast"
cat >"$t/bin/omarchy-system-lock" <<STUB
#!/bin/bash
echo "omarchy-system-lock" >>"$log"
echo true >"$t/locked"
sleep 1
STUB
chmod +x "$t/bin/omarchy-system-lock"
echo false >"$t/locked"; echo true >"$t/dpms"
press; sleep 0.6
grep -q "omarchy-system-lock" "$log" || fail "slow lock: the press locks"
grep -q "lock wake\|brightness-display on\|omarchy-menu" "$log" && fail "slow lock: the long-press timer doesn't wake the lock it just took"
mv "$t/bin/omarchy-system-lock.fast" "$t/bin/omarchy-system-lock"
# After a power-key wake from sleep, sleepd lights the PIN pad; the waking
# press, if Hyprland delivers it late, must not turn the screen back off.
echo true >"$t/locked"; echo false >"$t/dpms"
reset; keys wake
grep -q "omarchy-shell lock wake" "$log" || fail "wake: a dark locked phone lights the PIN pad"
echo true >"$t/dpms"; : >"$log"
# Under qemu-user the wake's own tail and the power-down run put the press about
# 1.1 s past the wake mark (measured) against the 1500 ms window, so a little
# jitter failed it: there the mark is taken again right before the press.
[[ -s $t/run/omamobile-keys/power-wake ]] || fail "wake: the wake leaves its mark"
[[ $qemu ]] && echo $(( $(date +%s%N) / 1000000 )) >"$t/run/omamobile-keys/power-wake"
keys power-down; keys power-up; sleep 0.5
grep -q "omarchy-brightness-display off" "$log" && fail "the press that woke the phone doesn't turn the screen off again"
echo true >"$t/locked"; echo true >"$t/dpms"
reset; keys wake
grep -q "lock wake" "$log" && fail "wake: a lit screen is left alone"
echo "ok - power key: a slow lock stays a short press, and the press that woke the phone is the wake"

# Sleep now (SUSPEND-PLAN 6.1): only after a press that turned the screen
# off behind a secure lock; never after a wake or with the lock not secure.
cat >"$t/bin/hyprctl" <<STUB
#!/bin/bash
if [[ \$1 == monitors ]]; then printf '[{"dpmsStatus": %s}]\n' "\$(cat "$t/dpms")"; exit 0; fi
printf '{"class": "%s"}\n' "\$(cat "$t/class")"
STUB
echo true >"$t/secure"
echo false >"$t/locked"; echo true >"$t/dpms"
press; grep -c "omamobile-sleepd now" "$log" >/dev/null || fail "unlocked and lit: the press that locks asks for sleep"
echo true >"$t/locked"; echo true >"$t/dpms"
press; grep -c "omamobile-sleepd now" "$log" >/dev/null || fail "locked and lit: the press that turns the screen off asks for sleep"
echo true >"$t/locked"; echo false >"$t/dpms"
press; grep -c "omamobile-sleepd" "$log" >/dev/null && fail "locked and dark: a wake never asks for sleep"
echo false >"$t/locked"; echo false >"$t/dpms"
press; grep -c "omamobile-sleepd" "$log" >/dev/null && fail "unlocked and dark: lighting the screen never asks for sleep"
echo false >"$t/secure"
echo true >"$t/locked"; echo true >"$t/dpms"
press; grep -c "omamobile-sleepd" "$log" >/dev/null && fail "a lock that isn't secure never asks for sleep"
echo "ok - power key: screen off behind a secure lock asks omamobile-sleepd to sleep now"

# Power + Volume Up push-to-talk (voice input): off unless the voice
# settings turn it on, never on the lock screen; on, power held then volume
# up starts it (no volume change, no power gesture) and volume up's release
# stops it. Every other release does nothing.
export XDG_CONFIG_HOME=$t/config
mkdir -p "$t/config/omamobile"
echo false >"$t/locked"; echo true >"$t/dpms"
echo foot >"$t/class"
voice() { grep -c "omamobile.voice $1" "$log" 2>/dev/null || true; }
ptt() { reset; keys power-down; keys volume-up; keys volume-up; sleep 0.3; }
release() { keys volume-up-release; keys power-up; sleep 0.5; }

rm -f "$t/config/omamobile/voice.json"
ptt; release
[[ $(voice keyPress) == 0 ]] || fail "push-to-talk is off without the setting"
grep -c "volume raise" "$log" >/dev/null || fail "with it off, power + volume up still raises the volume"
echo '{"powerVolumeUp": false}' >"$t/config/omamobile/voice.json"
ptt; release; [[ $(voice keyPress) == 0 ]] || fail "push-to-talk is off when the setting says so"

echo '{"powerVolumeUp": true}' >"$t/config/omamobile/voice.json"
ptt
[[ $(voice keyPress) == 1 ]] || fail "power + volume up starts push-to-talk once (key repeat starts nothing)"
grep -c "volume raise" "$log" >/dev/null && fail "push-to-talk doesn't change the volume"
[[ $(voice keyRelease) == 0 ]] || fail "still talking while volume up is held"
release
[[ $(voice keyRelease) == 1 ]] || fail "volume up's release stops push-to-talk"
grep -cE "omarchy-system-lock|omarchy-brightness-display" "$log" >/dev/null && fail "the chord's power release locks nothing"

# Volume up first, then power: the same chord. The Camera app isn't installed
# for this one: hyprctl answers foot, so it changes nothing, and skipping the
# extra hyprctl fork keeps the pair inside the 500 ms window under qemu-user.
mv "$t/bin/omacam" "$t/omacam"
reset; keys volume-up; keys power-down; sleep 0.3
mv "$t/omacam" "$t/bin/omacam"
[[ $(voice keyPress) == 1 ]] || fail "volume up held, then power, starts push-to-talk"
# Hyprland drops volume up's release here (power went down after it): power's ends it.
keys power-up; sleep 0.3
[[ $(voice keyRelease) == 1 ]] || fail "power's release ends push-to-talk when volume up's never comes"
keys volume-up-release; sleep 0.3
[[ $(voice keyRelease) == 1 ]] || fail "push-to-talk ends once"

# A plain volume-up release does nothing; locked, no push-to-talk.
reset; keys volume-up; keys volume-up-release; sleep 0.3
[[ $(voice key) == 0 ]] || fail "a plain volume-up release calls nothing"
echo true >"$t/locked"
ptt; release
[[ $(voice keyPress) == 0 ]] || fail "no push-to-talk on the lock screen"
echo false >"$t/locked"
echo "ok - power + volume up: push-to-talk only when turned on, never locked, stops on release, volume untouched"

# Power + Volume Down screenshot chord (#1238): only runs when the panel is on
# and not mid-power-off; a capture while the panel is off (bl_power != 0,
# dpmsStatus == false, or within the going-off window) aborts scanout allocation.
cat >"$t/bin/omarchy-hw-display" <<STUB
#!/bin/bash
echo panel
STUB
cat >"$t/bin/omarchy-capture-screenshot" <<STUB
#!/bin/bash
echo "screenshot \$*" >>"$log"
STUB
chmod +x "$t"/bin/*
echo false >"$t/locked"
echo 0 >"$t/sys/class/backlight/panel/bl_power"
echo true >"$t/dpms"
# Each chord's capture runs in the background 0.4 s later. Under qemu-user one
# of those can still be reading the panel when the next case changes it, and
# log its shot into the next case: there each case waits for its own to end.
shot_wait=0.7; [[ $qemu ]] && shot_wait=3
shot_chord() { reset; keys power-down; keys volume-down; sleep "$shot_wait"; }

reset; keys power-down; keys volume-down
logged "screenshot fullscreen" || fail "screenshot chord fires when panel is lit"

echo false >"$t/dpms"
shot_chord
grep -q "screenshot" "$log" && fail "screenshot chord skips when dpmsStatus is false"

echo true >"$t/dpms"
echo 4 >"$t/sys/class/backlight/panel/bl_power"
shot_chord
grep -q "screenshot" "$log" && fail "screenshot chord skips when bl_power is off"

echo 0 >"$t/sys/class/backlight/panel/bl_power"
reset
mkdir -p "$t/run/omamobile-keys"
echo "$(($(date +%s%N) / 1000000))" >"$t/run/omamobile-keys/going-off"
keys power-down; keys volume-down; sleep 0.7
grep -q "screenshot" "$log" && fail "screenshot chord skips while panel is going off"

echo "ok - screenshot chord: captures when lit, skips when dpms off, bl_power off, or going-off"

# Power + Volume Up with push-to-talk off: Hyprland drops power's release
# after the second key, so power-up never comes. No system menu, and the next
# volume down is a plain one.
cat >"$t/bin/omarchy-menu" <<STUB
#!/bin/bash
echo "omarchy-menu \$*" >>"$log"
STUB
chmod +x "$t/bin/omarchy-menu"
rm -f "$t/config/omamobile/voice.json"
echo true >"$t/dpms"
echo foot >"$t/class"
reset; keys power-down; keys volume-up; keys volume-up-release; sleep 0.8
grep -c "volume raise" "$log" >/dev/null || fail "power + volume up raises the volume"
grep -q "omarchy-menu" "$log" && fail "power + volume up, let go: no system menu"
keys volume-down; sleep "$shot_wait"
grep -q "screenshot" "$log" && fail "the next volume down takes no screenshot"
grep -c "volume lower" "$log" >/dev/null || fail "the next volume down lowers the volume"

echo "ok - power + volume up without push-to-talk leaves no power press behind"
# separate volumes: with omamobile-volume's role sinks the keys change the playing role and the OSD names it
cat >"$t/bin/omamobile-volume" <<STUB
#!/bin/bash
case \$1 in
  key) exit 2 ;;   # as 0.1.2: no such command, the old way is taken
  active) cat "$t/role" ;;
  up|down) echo "omamobile-volume \$1" >>"$log"
    if [[ \$(cat "$t/role") == media ]]; then printf '{"role": "media", "label": "Media", "level": 45, "muted": false}\n'
    else printf '{"role": "call", "label": "Calls", "level": 60, "muted": false}\n'; fi ;;
esac
STUB
cat >"$t/bin/omarchy-osd" <<STUB
#!/bin/bash
echo "osd \$*" >>"$log"
STUB
chmod +x "$t/bin/omamobile-volume" "$t/bin/omarchy-osd"
echo 0 >"$t/sys/class/backlight/panel/bl_power"; echo On >"$t/sys/class/drm/card0-DSI-1/dpms"
echo call >"$t/role"; echo foot >"$t/class"; echo false >"$t/locked"
reset; keys volume-up
grep -qx "omamobile-volume up" "$log" && grep -qx "osd -i volume-high -m Calls · 60%" "$log" && ! grep -q "^volume " "$log" ||
  fail "with role sinks, volume up changes the active role and the OSD names it with its level"
echo media >"$t/role"
reset; keys volume-up
grep -qx "osd -i volume-high -p 45" "$log" || fail "media keeps Omarchy's level bar (a message would replace it)"
# review F2: a failed role step must not fall through to Omarchy's (hardware sink) volume
cat >"$t/bin/omamobile-volume" <<STUB
#!/bin/bash
case \$1 in key) exit 2 ;; active) cat "$t/role" ;; up|down) echo "omamobile-volume \$1" >>"$log"; exit 4 ;; esac
STUB
echo call >"$t/role"
reset; keys volume-up
grep -qx "omamobile-volume up" "$log" && ! grep -q "^volume " "$log" && grep -qx "osd -i volume-muted -m Volume not changed" "$log" ||
  fail "a failed role volume step does not change the hardware sink (shows an OSD instead)"
echo default >"$t/role"
reset; keys volume-up; sleep 0.3; [[ $(cat "$log") == "volume raise" ]] || fail "without role sinks, Omarchy's volume as before"
echo "ok - separate volumes: keys follow the active role, OSD names it; fallback unchanged"

# a volume tool with `key`: a press beside the one at work only writes its step down
cat >"$t/bin/omamobile-volume" <<STUB
#!/bin/bash
echo "omamobile-volume \$*" >>"$log"
printf '{"role": "media", "label": "Media", "level": 35, "muted": false}\n{"role": "media", "label": "Media", "level": 50, "muted": false}\n'
STUB
queue=$t/run/omamobile-volume.keys
reset; rm -f "$queue" "$queue.lock"; keys volume-up; sleep 0.3
[[ $(cat "$log") == $'omamobile-volume key drain\nosd -i volume-high -p 50' ]] || fail "one worker, and no box: the bar, with the newest level only"
[[ $(cat "$queue") == +1 ]] || fail "the step is written down for it"
rm -f "$queue"; : >"$queue.lock"
flock "$queue.lock" sleep 4 & busy=$!; sleep 0.3
reset; start=$(date +%s%N); for i in 1 2 3 4 5 6 7 8 9 10; do keys volume-up; done; ms=$((($(date +%s%N) - start) / 1000000))
sleep 0.3; [[ $(grep -c . "$queue") == 10 ]] && [[ ! -s $log ]] || fail "ten presses while one is at work: ten steps written down, nothing else run"
[[ $qemu ]] || ((ms < 2000)) || fail "and none waits for it (ten took ${ms} ms)"
kill $busy 2>/dev/null; wait $busy 2>/dev/null || true
echo "ok - volume keys: a press beside the worker only writes its step down"

# `omamobile-volume serve` runs (the shell's box): a press is a word to it and nothing else is started
mkfifo "$t/run/omamobile-volume.fifo"; : >"$t/run/omamobile-volume.serving"; : >"$t/says"
( flock 9; exec sleep 60 ) 9>"$t/run/omamobile-volume.serving" & busy=$!
cat <>"$t/run/omamobile-volume.fifo" >>"$t/says" & reader=$!; sleep 0.3
says() { sleep 0.5; sed -E 's/ [0-9]+//' "$t/says" | tr '\n' ','; : >"$t/says"; }
rm -f "$queue" "$queue.lock"; reset; keys volume-up; got=$(says); [[ $got == "peek,up," && ! -s $log && ! -e $queue ]] || fail "volume up: the box, then the step, by the box's program only (got $got, $(cat "$log"))"
reset; keys volume-down; got=$(says); [[ $got == "peek,down," ]] || fail "volume down: the box at once, the level after the wait for power (got $got)"
reset; keys volume-down; sleep 0.4; [[ $(grep -oE '[0-9]+' "$t/says" | sort -u | grep -c .) == 1 ]] || fail "both words of a press carry its number"; : >"$t/says"
reset; keys volume-down; keys power-down; got=$(says); [[ $got == peek,*hide, && $got != *down* ]] || fail "with power it is a screenshot: the box goes and no volume changes (got $got)"
keys power-up; sleep 0.3; says >/dev/null
echo Off >"$t/sys/class/drm/card0-DSI-1/dpms"; reset; keys volume-up; got=$(says); [[ $got == "peek quiet,up quiet," ]] || fail "a dark screen: the volume changes, no box to be touched in a pocket (got $got)"
echo On >"$t/sys/class/drm/card0-DSI-1/dpms"
echo omacam >"$t/class"; reset; keys volume-up; got=$(says); [[ $got == "peek,no," ]] || fail "the Camera app in front: no step (got $got)"; echo foot >"$t/class"
kill $busy $reader 2>/dev/null; wait $busy $reader 2>/dev/null || true
reset; rm -f "$queue" "$queue.lock"; timeout 5 bash "$here/bin/omamobile-keys" volume-up; grep -q "omamobile-volume key drain" "$log" || fail "a fifo nobody reads: the key does its own work and doesn't hang"
rm -f "$queue" "$queue.lock" "$t/bin/omamobile-volume" "$t/bin/omarchy-osd" "$t/run/omamobile-volume."{fifo,serving}
echo "ok - volume keys: a word to the box's program where it runs, no box on a dark screen"
