# v0.5.2

Status: released. Created 2026-12-21T05:15:24+05:30.
Reference: op7t: pacman -Q over ssh.

## What changed

- Keyboard: autocorrect in Qt6 apps deletes before it inserts (CER 42.3% -> 37.0% on the OP7 bench, 7 fixed / 0 broken) (squeekboard).
- Keyboard: `omamobile-osk use` works over ssh and checks that a keyboard came up (shell).
- OP7: a boot that comes up without a sound card reboots once by itself (card guard, proven 3/3 from the package); opt out with /etc/omamobile/card-guard-off. Auto-sleep on by default on the OP7 only (guacamoleb).
- Kernel: the first kernel package (r11). It stages each phone's boot image under /boot/omamobile/ and never writes boot_b unless /etc/omamobile/boot-update.conf says AUTO_WRITE=yes.
- Fleet health: an offline update check no longer shows as a failed service (fleet agent).

Selftests at cut: 7T 78 PASS / 0 FAIL, OP7 84 PASS / 0 FAIL.

## Changes since v0.5.1

- added linux-omamobile-sm8150 7.0.0.r11-1
- omamobile-device-guacamoleb 0.1.0-5 -> 0.1.0-7  (tools/build-omamobile-pkgs.sh -b pkgs3 -r c7d4b88e omamobile-device-guacamoleb)
- omamobile-fleet-agent 0.4.3-1 -> 0.4.4-1  (makepkg --nodeps on daresso of paranoidsp/omamobile-fleet-agent e80f112 (git archive; arch)
- omamobile-shell 0.2.182-1.19 -> 0.2.182-1.20  (tools/build-omamobile-pkgs.sh -b pkgs3 -r c7d4b88e omamobile-shell)
- squeekboard-omamobile 1.43.1-3 -> 1.43.1-4  (tools/build-omamobile-pkgs.sh -b pkgs -r 3ca58015 squeekboard-omamobile (osk3; 0009 Qt6 co)

## Fork commits

### squeekboard-omamobile 1.43.1-3 -> 1.43.1-4

- 3ca58015 squeekboard-omamobile 1.43.1-4: 0009 hold the BackSpace-fallback commit until the key's release (Qt6 autocorrect order; squeekboard 9bfbe2e, claude-kbdharness)

### omamobile-device-guacamoleb 0.1.0-5 -> 0.1.0-7

- c7d4b88e omamobile-device-guacamoleb -7: card-guard (reboot once on a card-less boot) + auto-sleep-default (-6 was built, never published)
- f2dc336b card-guard: test-only one-shot force-nocard trigger to exercise the reboot path
- 6b868219 card-guard: input-idle check instead of session age, camera/audio teardown before the reboot
- 3996d69a guacamoleb: card-guard, reboot once when a boot has no sound card (half-dead ADSP), host tests
- dae1c0f9 auto-sleep-default moves to omamobile-device-guacamoleb -6 (OP7 only); device-sm8150-oneplus -28 no longer ships it, so the 7T's omamobile-sleep toggle stays off (KV 2026-12-20: not yet on the 7T); test both ways

## Kernels

- op7: 7.0.0-sm8150 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r8 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
