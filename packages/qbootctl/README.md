<!-- SPDX-License-Identifier: 0BSD -->

# qbootctl: mark the booted A/B slot successful

Upstream [linux-msm/qbootctl](https://github.com/linux-msm/qbootctl) 0.2.2.
Qualcomm's A/B bootloader counts down a slot's retries until something marks
the boot successful (Android's `boot_control` HAL does it there); without
that it falls back to the other slot. `qbootctl.service` runs `qbootctl -m`
once the `boot_a`/`boot_b` partition labels exist, and the package enables it.

Built only when named (`tools/build-packages qbootctl`). The OnePlus 7 and 7T
packages (`omamobile-device-sm8150-oneplus`) depend on it.

`qbootctl` alone prints the slot state; `qbootctl -s b` sets the active
slot. Don't use `-s` on a running phone (it also switches the boot LUN); use
`fastboot --set-active`.
