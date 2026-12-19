<!-- SPDX-License-Identifier: MIT -->
# OnePlus 7T (hotdogb) notes

Community port (paranoidsp). Newest first.

## 2026-12-19 VoLTE: IMS registers with 81voltd

- **IMS registered on Airtel India** (mobile-os `docs/problems/2026-12-19-7t-volte.md`). The modem's IMS stack (Airtel_VoLTE MCFG already active) only lacked the AP-side IMS data service: with [`81voltd`](../../packages/81voltd) serving QRTR service 770 the modem asked for the `ims` PDN within 3 s, ModemManager opened it as a second multiplexed bearer (`qmapmux0.1`, IPv6, profile 2) beside the internet bearer, and IMSA reported registered over WWAN with voice, SMS, UT and video available. No radio cycle, no PDC/NV/EFS writes.
- **IMSA/IMS settings need a bind.** Every query answers `InvalidOperation` until the client binds to subscription 0, and over QRTR a client ID dies with its process, so `qmicli --imsa-bind` then `--imsa-get-...` cannot work. `/usr/lib/omamobile/hotdogb/ims-status` binds and queries in one process (`--check voice` for scripts).
- **Calls.** `op7t-call-audio` no longer moves an outgoing call to 2G when IMS voice is available. A live VoLTE call (signalling and audio) is still to be tested with the owner.

## 2026-12-19 Packaged for Omamobile (testing)

- **Where it comes from.** The owner's [mobile-os](https://github.com/paranoidsp/mobile-os) repository ran this phone on an Alpine-based root with Phosh, with Omarchy as a second root on the OnePlus 7. Its hardware glue is now two packages: [`omamobile-device-hotdogb`](../../packages/omamobile-device-hotdogb) and the shared [`omamobile-device-sm8150-oneplus`](../../packages/omamobile-device-sm8150-oneplus). Each "testing" cell in [DEVICES.md](../../docs/DEVICES.md) is a feature that worked by hand on that earlier root; none has run from the packages yet.
- **Kernel and boot.** The owner's SM8150 kernel and device tree (not linux-omamobile), on slot B, written by the owner's own tools; slot A stays stock. [`device.conf`](device.conf) is `BOOT_METHOD=ram-only` with empty `BOOT_IMAGES` and `UFS_RW`, so `bin/omamobile`, `tools/install-phone` and `omamobile-boot-update` refuse this phone.
- **Modem storage.** The modem's EFS is served from files (`rmtfs -r` on `/var/lib/rmtfs`, from this phone's own seed copies); `rmtfs.service` is masked and `modemst1/2`, `fsg`, `fsc` and `persist` are never written or mounted. Firmware partitions are mounted read-only.
- **USB.** `usb0` at 172.16.43.1/24.
- **Next.** Install on the phone, run `tools/phone-smoke --here`, and record the results here per subsystem.
