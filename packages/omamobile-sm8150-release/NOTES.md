# v0.5.5

Status: released. Created 2026-12-21T13:41:25+05:30.
Reference: op7t: saved pacman -Q (op7t.pacman-q).

## What changed

Cut from the **7T** with the OP7's own packages merged (per-phone sets, as in v0.5.4).

- **Mobile data comes back by itself (7T, M2.8 #7):**
  - device-sm8150-oneplus 0.1.0-29 turns NetworkManager autoconnect on for the mobile-data connection after the boot connect.
  - A modem that is briefly "failed" no longer leaves the phone without data for the whole boot. mobile-data gives up only when there is no SIM; otherwise it hands over to autoconnect after 20 s.
- **Telephony outcome log (7T, M2.8 #4):**
  - omamobile-device-hotdogb 0.1.0-14 adds omamobile-tel-log. It records call, SMS, IMS and data outcomes in `/var/lib/omamobile/telephony/events.jsonl` and runs while cellular is on.
  - omamobile-fleet-agent 0.4.5 summarises the log in `omamobile-health`.
- **No password hashes in the journal (M3.0 carry):**
  - The bootloader puts systemd at debug log level, so userdbd, logind and user-runtime-dir logged whole user records, hashes included.
  - device-sm8150-oneplus 0.1.0-30 filters those lines per unit (LogFilterPatterns). Debug logging is otherwise kept.
- **Boot the previous snapshot from the phone (M2.7, R13a):**
  - omamobile-sm8150-update 0.3.0 adds `previous` and `boot-previous`.
  - The power menu gets System > "Previous snapshot" (omamobile-shell 0.2.182-1.22). It asks for the password through polkit, goes back to the snapshot taken before the last change, and restarts.
- **Updates from the update sheet are guarded (M2.7):**
  - omamobile-omarchy 0.1.66-1.9+ runs the sheet's update inside omamobile-sm8150-update's `begin`/`commit` (0.2.0+).
  - So a sheet update is checked after its reboot and rolled back if the phone isn't healthy, the same as `omamobile-sm8150-update run`.
- **Rollback fix:** omamobile-sm8150-snapshot 0.1.0-2 removes the stale pacman lock left in a snapshot taken mid-transaction. Before, pacman refused everything after a rollback.
- **Lock screen keyboard:** omamobile-omarchy 0.1.66-1.11 (patch 0055) shows the on-screen keyboard every time the password field comes up, not only the first time (lock-no-keyboard). 1.11 also fixes the 7T, where the keyboard came up only 1 time in 3 after wake on 1.10.
  - Known: the keyboard's suggestion strip still shows typed characters on the lock (osk-lock-password-strip, open).
- **Old battery tracker retired (M2.6 #2):** omamobile-sm8150-battery.service no longer starts at boot. omamobile-battery-stats replaces it, and the `omamobile-sm8150-battery` CLI stays.
- **Kernels as found on the phones:** the OP7 runs r11, the unified kernel with the rmem DTB. The 7T runs r14. Both are recorded here but not shipped as packages.

Known in this release: the OP7's Wi-Fi firmware can assert, which takes the modem remoteproc down and leaves Wi-Fi dead until a reboot (op7-wlan-fw-assert-modem-crash, open). The fallback ALARM mirrors come in device -31, in the next release.

## Changes since v0.5.4

- omamobile-device-hotdogb 0.1.0-13 -> 0.1.0-14  (fork CI sm8150-packages (ci-sm8150) of paranoidsp/omamobile 58865394 (omamobile-tel-log, M)
- omamobile-device-sm8150-oneplus 0.1.0-28 -> 0.1.0-30  (fork CI sm8150-packages (ci-sm8150) of paranoidsp/omamobile 25cbebee (LogFilterPatterns: n)
- omamobile-fleet-agent 0.4.4-1 -> 0.4.5-1  (makepkg --nodeps on daresso from omamobile-fleet-agent 9e1fd48 (omamobile-health telephony)
- omamobile-omarchy 0.1.66-1.8 -> 0.1.66-1.11  (makepkg --nodeps on daresso from paranoidsp/omamobile c471f8ae (0055 without the !displayD)
- omamobile-shell 0.2.182-1.20 -> 0.2.182-1.22  (makepkg --nodeps --nocheck on daresso from paranoidsp/omamobile f24520d2 (System > Previou)
- omamobile-sm8150-snapshot 0.1.0-1 -> 0.1.0-2  (makepkg --nodeps on daresso from omamobile-sm8150-repo b0e4b49 (rollback drops stale pacma)
- omamobile-sm8150-update 0.1.0-4 -> 0.3.0-1  (makepkg --nodeps on daresso from omamobile-sm8150-repo b70b1e0 (R13a boot-previous/previou)
- kernel op7: 7.0.0-sm8150 -> 7.0.0-sm8150-omamobile-r11
- kernel op7t: 7.0.0-sm8150-omamobile-r11 -> 7.0.0-sm8150-omamobile-r14

## Fork commits

### omamobile-device-hotdogb 0.1.0-13 -> 0.1.0-14

- 58865394 device-sm8150-oneplus 0.1.0-29 (tel-log mobile-data autoconnect + transient handover; the old battery tracker no longer starts at boot: vendor wants link dropped, M2.6 #2), hotdogb 0.1.0-14 (omamobile-tel-log)
- b5968a7c hotdogb: omamobile-tel-log, the call/SMS/IMS/data outcome log (M2.8 #4)

### omamobile-device-sm8150-oneplus 0.1.0-28 -> 0.1.0-30

- 25cbebee device-sm8150-oneplus 0.1.0-30: no password hashes in the journal (LogFilterPatterns drop-ins)
- 57cb34a1 device-sm8150-oneplus: drop password-hash lines from the debug journal per unit (userdbd, logind, user-runtime-dir@, homed, user@) with LogFilterPatterns; debug logging otherwise kept
- 58865394 device-sm8150-oneplus 0.1.0-29 (tel-log mobile-data autoconnect + transient handover; the old battery tracker no longer starts at boot: vendor wants link dropped, M2.6 #2), hotdogb 0.1.0-14 (omamobile-tel-log)
- 87735ded device-sm8150-oneplus: mobile-data gives up only without a SIM; a transient modem failure hands over to NM autoconnect after 20 s
- 9d7fe2b0 device-sm8150-oneplus: mobile data reconnects by itself after boot (M2.8 #7)

### omamobile-omarchy 0.1.66-1.8 -> 0.1.66-1.11

- d86ce5b3 omamobile-omarchy 1.11: lock keyboard comes up after wake on the 7T too
- f24520d2 omamobile-omarchy 0.1.66-1.10 (0055 lock OSK), omamobile-shell 0.2.182-1.22 (menu label)
- c070b8e8 omamobile-omarchy 0055: lock password field shows the OSK each time and hides its text from the IM; shell menu label 'Previous snapshot'
- da4193c6 omamobile-omarchy 0.1.66-1.9: the update sheet's update runs inside the device's update guard
- f36be94c omamobile-omarchy test: no pipe into grep -q under pipefail (tests/grep-q-pipes failed checks since the pattern-lock merge); test only, package unchanged

### omamobile-shell 0.2.182-1.20 -> 0.2.182-1.22

- f24520d2 omamobile-omarchy 0.1.66-1.10 (0055 lock OSK), omamobile-shell 0.2.182-1.22 (menu label)
- c070b8e8 omamobile-omarchy 0055: lock password field shows the OSK each time and hides its text from the IM; shell menu label 'Previous snapshot'
- 23032ad3 omamobile-shell 0.2.182-1.21: Boot previous snapshot row (R13a)
- f43d97f5 omamobile-shell: System > Boot previous snapshot (R13a) menu row

## Kernels

- op7: 7.0.0-sm8150-omamobile-r11 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r14 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
