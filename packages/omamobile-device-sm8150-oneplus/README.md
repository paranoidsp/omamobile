<!-- SPDX-License-Identifier: MIT -->
# omamobile-device-sm8150-oneplus

What the OnePlus 7 ([`omamobile-device-guacamoleb`](../omamobile-device-guacamoleb)) and OnePlus 7T ([`omamobile-device-hotdogb`](../omamobile-device-hotdogb)) share: Snapdragon 855 (SM8150) glue for the modem, Wi-Fi, cellular, GNSS, the SLPI sensors and a few board quirks. Each device package depends on this one and adds its own `device.env` (`/usr/share/omamobile/sm8150-oneplus/device.env`), which the scripts here read; `/etc/omamobile/sm8150-oneplus.conf` overrides it on a phone.

**Status: testing, community port (paranoidsp).** Everything here ran on both phones on an Alpine-based root, and most of it on the OnePlus 7 under Omarchy as a second root. It has run as a package on both phones since 2026-12-19. Written with an AI assistant; a human `Signed-off-by` from the owner is pending.

## What it installs

| Piece | Files | On by default |
| --- | --- | --- |
| Firmware partitions | `omamobile-sm8150-firmware.service`, `firmware-loader`: mounts the booted slot's `modem`, `bluetooth`, `dsp` and `vendor` (and `odm`, when the speaker file `tfa98xx.cnt` is not on `vendor`) read-only (`ro,nodev,nosuid,noexec`), links their files into `/run/msm-firmware-loader/target` and sets `firmware_class.path`. No file of the maker is copied or packaged. What is missing is named in the journal, in `/run/omamobile-maker-files-missing` and on the desktop. Never `persist`, `modemst1/2`, `fsg` or `fsc` | yes (sysinit) |
| Modem and Wi-Fi | `omamobile-sm8150-modem.service`, `modem-start`/`modem-stop`: guards (rmtfs.service masked, `qcom_scm.download_mode` off unless a crash-dump override file with a future `expires=` exists, `recovery=disabled`, the TCSR dload node on the 7T), the Wi-Fi board data, an optional replacement `wlanmdsp.mbn` (7T), the EFS files, IPA, `rmtfs` and `tqftpserv`, then `start` on the modem remoteproc | yes; gated on `/usr/bin/rmtfs` and `/usr/bin/tqftpserv` |
| Modem crash | `omamobile-sm8150-modem-guard.service` (`modem-guard`), started by `83-…-modem-guard.rules` on the kernel's crash uevent (linux-omamobile-sm8150 r18+; on older kernels the 15-minute timer notices the crash): recovers from it. First it restarts only the modem (the default since 3 of 3 deliberate crashes came back on 2026-12-29; `MG_RESTART=0` in the settings file reboots at once instead): it restarts the modem once, then cellular-prep, ModemManager, mobile data and Wi-Fi; if that fails, or the modem crashes again within 10 minutes, one guarded reboot (never during a call, touch input or an update: `guard-busy`). At most 3 restarts per boot, and if the modem crashes again before it has run for an hour, the next reboot comes when the phone has been up for an hour (`…-modem-guard-ok.timer`, every 15 minutes), never more than 4 in 24 hours (`MG_DAILY`). `modem-guard status`/`reset`; opt out `/etc/omamobile/modem-guard-off`; settings `/etc/omamobile/modem-guard.conf` | yes |
| Modem file system | `omamobile-sm8150-rmtfs.service`: `rmtfs -r -v -o /var/lib/rmtfs` (files, RAM shadow; no `-P`, no `-s`); refuses unless `rmtfs.service` is masked. The pacman install script masks `rmtfs.service`, a drop-in keeps it from ever starting, and `/etc/udev/rules.d/{65-,}rmtfs.rules` are masked | started by the modem unit |
| Cellular | `omamobile-sm8150-cellular on [APN]\|off\|status`; `-cellular-prep` (UIM provisioning session, LTE-only, a veth stand-in net port without IPA), `-mobile-data` (connects the NetworkManager profile after registration, gives up at once without a SIM), `-sim-watch` (SIM hot insert); `78-…-mm-qcom-soc.rules`, the ModemManager ordering drop-in, IPA kept runtime-active (`90-…-ipa.rules`) and blacklisted from autoload | **no**: `on` needs the phone's own EFS seed in `/var/lib/mobile-os/efs-seed` |
| GNSS | `/usr/share/omamobile/gnss/qmi-loc.conf` opts in to omamobile-gnss's Qualcomm path: it builds NMEA from the modem's position reports (QMI LOC over QRTR), only while an app asks. `ENGINE_UNLOCK=0`: a lock Android left in the modem is reported, never cleared. `/etc/geoclue/conf.d/92-omamobile-sm8150-oneplus.conf` turns GeoClue's modem source off | **no**: needs omamobile-gnss and its Location switch |
| Sensors | `omamobile-sm8150-slpi.service` (starts the SLPI with the stock slot's firmware from `modem_a`, read-only), `omamobile-sm8150-sensors.service` (hexagonrpcd, started by udev on `/dev/fastrpc-sdsp`, serving `/var/lib/fastrpc/hexagonrpc`: socinfo, the OnePlus `oppoVersion` board ids, the vendor sensor config and a copy of the persist registry read with `debugfs -c`), `-sensors-ready` (holds iio-sensor-proxy up to 45 s), `81-…-libssc.rules` (all four SLPI sensors, accelerometer mount matrix) | yes; gated on `/usr/bin/hexagonrpcd` |
| Screen off at the ear | omamobile-shell's `omamobile-call-proximity`; this package turns it on with `/usr/share/omamobile/call-proximity` | not yet tried in a call |
| Auto-brightness | the omamobile-settings daemon (iio-sensor-proxy light to brightnessctl); this package ships the default `on=1` in `/usr/share/omamobile/autobrightness.default` | yes (the daemon exits without a light sensor) |
| USB networking | `omamobile-sm8150-usb-gadget.service` (`usb-gadget`): builds the configfs NCM gadget (`USB_PRODUCT`, `USB_SERIAL`, `USB_HOST_ADDR` from device.env) when the initramfs skipped it because the UDC registered late; no-op when a gadget is already bound | yes |
| USB connection | `omamobile-sm8150-usb-mode get\|set\|way` and Settings > Connectivity (`connectivity.usb_mode`): network, network and a serial console with a password login, or charging only. Never saved: every restart is network. Charging only is refused, or ends after 3 minutes, when the phone can't be reached another way | network |
| Bluetooth | `omamobile-sm8150-bt-addr.service` (a stable locally administered address from `/etc/machine-id`; WCN3998 has no fused one; set with one extra firmware load and no power-off of a working controller, since its supplies are shared with the Wi-Fi and a re-load can wedge it until reboot), `60-…-bt-no-wake.rules` (the BT UART's wake IRQ ended s2idle in 1-4 s), `omamobile-sm8150-bt-guard.service` (when bt-addr fails and the kernel log shows the WCN3998 wedge, reboot once; never during a call or pacman/update, never twice in a row via `/var/lib/omamobile/bt-guard`; opt out `/etc/omamobile/bt-guard-off`). With linux-omamobile-sm8150 7.0.0-17+ the boot image carries the same address in the DTB (`local-bd-address`, filled by omamobile-sm8150-boot-update), so the extra firmware load is skipped | yes |
| Clock, watchdog, battery | `omamobile-sm8150-rtc-offset.service` (PM8150 RTC refuses writes: RTC plus a saved offset), `system.conf.d/10-…-watchdog.conf` (30 s runtime, 10 min reboot), systemd at info with the journal capped at 300 MB; `omamobile-sm8150-debug-log set on` (Settings > Debug logging) makes it debug and 2 GB with two `/etc` drop-ins, see `system.conf.d/20-…-log-level.conf`, `omamobile-sm8150-battery` (the CLI; its 5-min sampling service is no longer started at boot since 0.1.0-29: omamobile-battery-stats replaced it) | yes |
| GPU, audio, network | `LIBCAMERA_SOFTISP_MODE=gpu` with these phones' camera tuning (`share/camera/simple`) (no `FD_MESA_DEBUG=sysmem` since 0.1.0-4: it caused Chromium's CCU write faults), the internal mic's capture at S16LE 48 kHz (WirePlumber), a Bluetooth headset stays in music mode while something records (WirePlumber), Wi-Fi scan MAC randomization off, a Wi-Fi MAC stable across boots (`91-…-wifi-mac.conf`: `wifi.cloned-mac-address=stable` by default, since 0.1.0-35: ath10k makes up a random MAC every boot, and reboot loops used up the router DHCP pool), ADSP before SLIMbus and the in-kernel PD mapper before the remoteprocs (modprobe softdeps), an `iio-sensor-proxy` restart drop-in (libssc can crash it) | yes |
| Mesa guard | pacman hook `omamobile-sm8150-mesa-adreno.hook` (PreTransaction, AbortOnFail): refuses a `mesa` package without `usr/lib/dri/msm_dri.so`, because `[omamobile]`, first in `pacman.conf`, ships a Mali-only mesa and would replace the Adreno driver once it is newer. Checks content, not a version; `OMAMOBILE_MESA_GUARD=off` overrides | yes |
| Boot slot | depends on `qbootctl` (its unit marks the booted A/B slot successful and is enabled by that package) | yes |
| Storage guard | `61-…-storage.rules`: every partition of the phone's flash is read-only except `userdata` and `boot_b`; the LUNs with xbl, ddr/cdt and the modem calibration also as whole disks. `sda` and `sde` stay writable as disks (`qbootctl` marks the slot in their GPT), so writing to those still destroys. Not against root on purpose, not in the initramfs, fastboot or Android. `omamobile-sm8150-storage-guard status\|open NAME --why TEXT\|close` | yes, from the next start |
| Display scale | `omamobile-sm8150-display-scale.service`: `DISPLAY_SCALE` into the user's `monitors.lua` once, after firstboot | yes |

## What the phone needs beyond packages

These are per-phone files the package can't ship; the installer carries them over from the phone's previous root:

- `/var/lib/mobile-os/efs-seed/modem_fs{1,2,g,c}`: copies of this phone's own EFS (for cellular). Never commit or share them.
- `/var/lib/rtc-offset` (optional: the clock is right after the first network time sync).
- On the 7T, the Wi-Fi firmware named in its `device.env` (see that package).
- Optionally `/usr/share/hexagonrpcd-oneplus/sensors/{config,sns_reg_config}`; otherwise the vendor partition's copy is used.

## Kernel expectations

The owner's SM8150 kernels: `firmware-name = "slpi-manual.mbn"` on the SLPI (so the kernel doesn't autostart it), the modem remoteproc named `modem`, IPA, `qcom_pd_mapper` (else the `pd-mapper` daemon is started), `snd-soc-tfa98xx`.

## Tests

`test/all` runs offline: the scripts parse, the staged layout, wants links and gates, the modem safety invariants (rmtfs flags and mask, read-only mounts, no persist mount), the modem guard refusing without the mask, the GNSS parser self-test, the battery tool, and the display scale.

## Credits

The SLPI start with the OOS10-era firmware, the mount matrix and the sensors-ready gate follow Sr-0w/hotdog-linux-bringup; the persist read with `debugfs -c` follows `omamobile-device-hotdog` (OnePlus 7T Pro, [#931](https://github.com/omamobile/omamobile/pull/931), johannSo). The qcom-soc ModemManager rule follows the Surface Duo's (Linux-duo, GPL-2.0+).

## Reading mode and voice typing on demand

- `reading-mode on|off|status` (quick settings, Reading): battery saver, lower processor limits, no blur, voice typing stopped; `on --offline` adds airplane mode. A restart puts everything back.
- `voice.on_demand` (Settings, Sound & Haptics, off by default): the voice daemon starts at the first press and stops after two minutes without use. `/usr/local/bin/voxtype` sits in front of `/usr/bin/voxtype`; it needs `voxtype-bin`.

