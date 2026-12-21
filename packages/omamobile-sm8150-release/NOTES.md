# v0.5.4

Status: released. Created 2026-12-21T11:25:14+05:30.
Reference: op7t: saved pacman -Q (op7t.pacman-q).

## What changed

Proposed in place of v0.5.3 as the first stable candidate. Cut from the **7T** with the OP7's own packages merged.

- **Per-phone package sets:** a release now records the packages both phones share, plus each phone's own.
  - The 7T's own: 81voltd (VoLTE) and omamobile-device-hotdogb.
  - The OP7's own: omamobile-device-guacamoleb.
  - Each phone's `omamobile-sm8150-release check` compares only its own set. With the release package 0.5.4-1
    (which also fixes the channel showing "unknown"), both phones report MATCH for v0.5.4.
- **Camera:**
  - libcamera 0.7.2-4.26 clamps the white-balance gains, so a near-black frame no longer turns the photo red.
  - omacam 0.3.3-1.1 fixes the front camera's dim-room exposure, which was capped at 8.4 ms on the first start.
  - Verified on the OP7. The 7T gets them in this release.
- **7T catches up with the OP7:**
  - omamobile-battery-stats 0.1.0-2 and omamobile-crash-forensics 0.1.0-3.
  - omamobile-sm8150-update 0.1.0-4 (updates that roll themselves back if the phone doesn't come back healthy).
  - libcamera-tools and python-libcamera.
- **T3 Code no longer starts at login:** the launcher starts it on demand. This is a change to the user layer, not
  to a package in this release. The selftest now checks for it (`t3_not_at_login`).

Recorded, not part of either phone's set: mesa. Each phone keeps its own build; the 7T has 1:26.3.2-1 and the OP7
has 1:26.3.1-3. The "mesa" line under Changes compares the reference phones, not an upgrade.

## Changes since v0.5.3

- added 81voltd 1.2.0.r8.g4192511-1
- gst-plugin-libcamera 0.7.2-4.24 -> 0.7.2-4.26 [ours-name/other -> ours]  (tools/build-omamobile-pkgs.sh -b pkgs2 -r cb04a50e libcamera (camera-sm8150; 0060 AWB clam)
- libcamera 0.7.2-4.24 -> 0.7.2-4.26 [ours-name/other -> ours]  (tools/build-omamobile-pkgs.sh -b pkgs2 -r cb04a50e libcamera (camera-sm8150; 0060 AWB clam)
- libcamera-ipa 0.7.2-4.24 -> 0.7.2-4.26 [ours-name/other -> ours]  (tools/build-omamobile-pkgs.sh -b pkgs2 -r cb04a50e libcamera (camera-sm8150; 0060 AWB clam)
- libcamera-tools 0.7.2-4.24 -> 0.7.2-4.26 [ours-name/other -> ours]  (tools/build-omamobile-pkgs.sh -b pkgs2 -r cb04a50e libcamera (camera-sm8150; 0060 AWB clam)
- mesa 1:26.3.1-3 -> 1:26.3.2-1
- added omacam 0.3.3-1.1
- python-libcamera 0.7.2-4.24 -> 0.7.2-4.26 [ours-name/other -> ours]  (tools/build-omamobile-pkgs.sh -b pkgs2 -r cb04a50e libcamera (camera-sm8150; 0060 AWB clam)

## Fork commits

### gst-plugin-libcamera 0.7.2-4.24 -> 0.7.2-4.26

- cb04a50e libcamera 0.7.2-4.26: pkgrel for 0060 (AWB gain clamp)
- 10916eea libcamera: 0060 AWB gains clamped from below (near-black rear frame drove red to 1.5e-5); pkgrel for claude-distro
- de7f367c libcamera 0.7.2-4.25: 0059 IMX471/IMX586 stand-in tuning files
- c7ca1a46 libcamera: stand-in IMX471/IMX586 tuning files (0059: AWB curve + CCM from imx386.yaml's IMX519 stand-in, contrast, NR; no Look/Af); pkgrel for claude-distro

### libcamera 0.7.2-4.24 -> 0.7.2-4.26

- cb04a50e libcamera 0.7.2-4.26: pkgrel for 0060 (AWB gain clamp)
- 10916eea libcamera: 0060 AWB gains clamped from below (near-black rear frame drove red to 1.5e-5); pkgrel for claude-distro
- de7f367c libcamera 0.7.2-4.25: 0059 IMX471/IMX586 stand-in tuning files
- c7ca1a46 libcamera: stand-in IMX471/IMX586 tuning files (0059: AWB curve + CCM from imx386.yaml's IMX519 stand-in, contrast, NR; no Look/Af); pkgrel for claude-distro

### libcamera-ipa 0.7.2-4.24 -> 0.7.2-4.26

- cb04a50e libcamera 0.7.2-4.26: pkgrel for 0060 (AWB gain clamp)
- 10916eea libcamera: 0060 AWB gains clamped from below (near-black rear frame drove red to 1.5e-5); pkgrel for claude-distro
- de7f367c libcamera 0.7.2-4.25: 0059 IMX471/IMX586 stand-in tuning files
- c7ca1a46 libcamera: stand-in IMX471/IMX586 tuning files (0059: AWB curve + CCM from imx386.yaml's IMX519 stand-in, contrast, NR; no Look/Af); pkgrel for claude-distro

### libcamera-tools 0.7.2-4.24 -> 0.7.2-4.26

- cb04a50e libcamera 0.7.2-4.26: pkgrel for 0060 (AWB gain clamp)
- 10916eea libcamera: 0060 AWB gains clamped from below (near-black rear frame drove red to 1.5e-5); pkgrel for claude-distro
- de7f367c libcamera 0.7.2-4.25: 0059 IMX471/IMX586 stand-in tuning files
- c7ca1a46 libcamera: stand-in IMX471/IMX586 tuning files (0059: AWB curve + CCM from imx386.yaml's IMX519 stand-in, contrast, NR; no Look/Af); pkgrel for claude-distro

### python-libcamera 0.7.2-4.24 -> 0.7.2-4.26

- cb04a50e libcamera 0.7.2-4.26: pkgrel for 0060 (AWB gain clamp)
- 10916eea libcamera: 0060 AWB gains clamped from below (near-black rear frame drove red to 1.5e-5); pkgrel for claude-distro
- de7f367c libcamera 0.7.2-4.25: 0059 IMX471/IMX586 stand-in tuning files
- c7ca1a46 libcamera: stand-in IMX471/IMX586 tuning files (0059: AWB curve + CCM from imx386.yaml's IMX519 stand-in, contrast, NR; no Look/Af); pkgrel for claude-distro

## Kernels

- op7: 7.0.0-sm8150 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r11 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
