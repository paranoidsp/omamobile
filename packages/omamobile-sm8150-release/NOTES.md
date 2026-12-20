# v0.5.1

Status: released. Created 2026-12-21T02:33:29+05:30.
Reference: op7t: pacman -Q over ssh.

## What changed

- Alert slider: a Ring / Vibrate / Silent card shows on each move and from the Sound tile; key taps follow the phone's tuned tap (shell, device).
- Vibration: the ring/notification theme is rewritten when it is stale, so the slider's vibrate mode buzzes again (settings).
- Auto-brightness: on by default, and its service restarts if it dies; no bias learning at the floor/ceiling (settings).
- Settings' user services (restore, tick, auto-brightness) are enabled for every user at install (settings).
- Sleep: sleepd logs once when the Sleep switch is the only thing keeping a dark, locked phone awake. Auto-sleep itself stays off on the 7T (shell, device).
- Voice bubble v3: requests are matched to phone actions locally; Claude runs only from the Ask Claude button (shell).
- OP7 light sensor: the SLPI sensor registry is re-seeded when an earlier boot left it empty (device).
- Shutdown: modem-stop skips the NetworkManager step while the system is stopping and logs each Wi-Fi step (device).

## Changes since v0.5.0

- omamobile-device-sm8150-oneplus 0.1.0-25 -> 0.1.0-28
- omamobile-settings 0.2.0-13 -> 0.2.0-14
- omamobile-settings-app 0.2.0-13 -> 0.2.0-14
- omamobile-shell 0.2.182-1.17 -> 0.2.182-1.19

## Kernels

- op7: 7.0.0-sm8150 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r8 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
