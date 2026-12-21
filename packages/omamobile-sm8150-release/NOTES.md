# v0.5.3

Status: released. Created 2026-12-21T07:11:18+05:30.
Reference: op7: pacman -Q over ssh (USB), saved to a file.

## What changed

First stable candidate (milestone M2.7, the stable gate). Cut from the **OP7** (the lab phone), because the 7T is
in KV's hands; the 7T installs this set before its own gate selftest.

- Every package in the release now names its source commit (`source` in the manifest), and the stable gate checks
  CI on it.
- omamobile-battery-stats 0.1.0-2 and omamobile-crash-forensics 0.1.0-3: rebuilt from their own repositories'
  CI-green commits (no code change; the package URL now points at those repositories).
- omamobile-sm8150-update 0.1.0-4 (new): updates that keep themselves only if the phone comes back healthy, with
  an unattended rollback; old roots are cleaned up after a kept update.
- On the OP7: omamobile-apps 0.2.4-2.2, omamobile-volume 0.1.0-2 and omatel-agent 0.2.4-3 (the 7T already had
  them in v0.5.2).

Recorded, not part of the set: libcamera and mesa are the reference phone's own builds (the camera work on the
OP7), shown above as changes only because the reference phone changed. 81voltd (VoLTE) is a 7T-only package and is
not in this release; per-phone packages in a release are a follow-up.

## Changes since v0.5.2

- removed 81voltd (was 1.2.0.r8.g4192511-1)
- gst-plugin-libcamera 0.7.2-4.23 -> 0.7.2-4.24 [ours-name/upstream -> ours-name/other]  (tools/build-omamobile-pkgs.sh -b pkgs -r b027e11d libcamera (--syncdeps; IMX471/IMX586 hel)
- libcamera 0.7.2-4.23 -> 0.7.2-4.24 [ours-name/upstream -> ours-name/other]  (tools/build-omamobile-pkgs.sh -b pkgs -r b027e11d libcamera (--syncdeps; IMX471/IMX586 hel)
- libcamera-ipa 0.7.2-4.23 -> 0.7.2-4.24 [ours-name/upstream -> ours-name/other]  (tools/build-omamobile-pkgs.sh -b pkgs -r b027e11d libcamera (--syncdeps; IMX471/IMX586 hel)
- added libcamera-tools 0.7.2-4.24
- mesa 1:26.3.2-1 -> 1:26.3.1-3
- omamobile-battery-stats 0.1.0-1 -> 0.1.0-2  (makepkg --nodeps on daresso of git archive paranoidsp/omamobile-battery-stats c4a2715 (CI )
- omamobile-crash-forensics 0.1.0-2 -> 0.1.0-3  (makepkg --nodeps on daresso of git archive paranoidsp/omamobile-crash-forensics bd75be1 (C)
- added omamobile-sm8150-update 0.1.0-4
- added python-libcamera 0.7.2-4.24
- kernel op7t: 7.0.0-sm8150-omamobile-r8 -> 7.0.0-sm8150-omamobile-r11

## Kernels

- op7: 7.0.0-sm8150 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r11 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
