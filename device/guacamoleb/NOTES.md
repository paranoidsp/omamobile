<!-- SPDX-License-Identifier: MIT -->
# OnePlus 7 (guacamoleb) notes

Community port (paranoidsp). Newest first.

## 2026-12-19 Packaged for Omamobile (testing)

- **Where it comes from.** The owner's [mobile-os](https://github.com/paranoidsp/mobile-os) repository ran this phone on an Alpine-based root with Phosh, with Omarchy as a second root on the OnePlus 7. Its hardware glue is now two packages: [`omamobile-device-guacamoleb`](../../packages/omamobile-device-guacamoleb) and the shared [`omamobile-device-sm8150-oneplus`](../../packages/omamobile-device-sm8150-oneplus). Each "testing" cell in [DEVICES.md](../../docs/DEVICES.md) is a feature that worked by hand on that earlier root; none has run from the packages yet.
- **Kernel and boot.** The owner's SM8150 kernel and device tree (not linux-omamobile), on slot B, written by the owner's own tools; slot A stays stock. [`device.conf`](device.conf) is `BOOT_METHOD=ram-only` with empty `BOOT_IMAGES` and `UFS_RW`, so `bin/omamobile`, `tools/install-phone` and `omamobile-boot-update` refuse this phone.
- **Modem storage.** The modem's EFS is served from files (`rmtfs -r` on `/var/lib/rmtfs`, from this phone's own seed copies); `rmtfs.service` is masked and `modemst1/2`, `fsg`, `fsc` and `persist` are never written or mounted. Firmware partitions are mounted read-only.
- **USB.** `usb0` at 172.16.42.1/24.
- **Next.** Install on the phone, run `tools/phone-smoke --here`, and record the results here per subsystem.
