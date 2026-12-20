# v0.5.0

Status: released. Created 2026-12-20T23:15:08+05:30.
Reference: op7t: ssh karvi@100.66.145.44 pacman -Q.

Baseline: the system as the 7T ran it on 2026-12-20. Known issues: 7T selftest 5 FAIL (bt-addr unit, SMMU context fault, pacman.conf drift, reg_bt_addr, stale kernel_build expectation); OP7 3 FAIL and not yet on this set.

Baseline release: no previous release to compare with.

## Packages (ours)

- 81voltd 1.2.0.r8.g4192511-1
- hexagonrpc 0.5.0-3
- mobile-os-prefs-karvi 0.1.0-4
- omamobile-apps 0.2.4-2.2
- omamobile-battery-stats 0.1.0-1
- omamobile-crash-forensics 0.1.0-2
- omamobile-device-hotdogb 0.1.0-13
- omamobile-device-sm8150-oneplus 0.1.0-25
- omamobile-fleet-agent 0.4.3-1
- omamobile-omarchy 0.1.66-1.8
- omamobile-settings 0.2.0-13
- omamobile-settings-app 0.2.0-13
- omamobile-shell 0.2.182-1.17
- omamobile-sm8150-keyring 20261219-1
- omamobile-sm8150-snapshot 0.1.0-1
- omamobile-volume 0.1.0-2
- omatel-agent 0.2.4-3
- pd-mapper 1.1-2
- qbootctl 0.2.2-2
- qrtr 1.2-1
- rmtfs 1.3-1
- squeekboard-omamobile 1.43.1-3
- tqftpserv 1.3-2
- omamobile-device-guacamoleb 0.1.0-5

## Kernels

- op7: 7.0.0-sm8150 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r8 (boot_b unverified; host image boot-op7t-om8-wdh e50f6899 (verify at the next 7T slot))

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
