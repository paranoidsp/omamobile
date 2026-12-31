<!-- SPDX-License-Identifier: MIT -->
# omamobile-device-guacamoleb

Omamobile support for the OnePlus 7 (`guacamoleb`, SM8150). The modem, Wi-Fi, cellular, GNSS, sensors, Bluetooth, clock, watchdog, GPU setting and display scale come from [`omamobile-device-sm8150-oneplus`](../omamobile-device-sm8150-oneplus), which this package depends on and configures with its `device.env`. Device notes: [device/guacamoleb](../../device/guacamoleb/NOTES.md).

**Status: testing, community port (paranoidsp).** The files ran on this phone (an Alpine-based root, and Omarchy as a second root on the same phone, December 2026); the package has run on it since 2026-12-19. The kernel is the owner's SM8150 build, not linux-omamobile, and its boot images are written by the owner's own tools: the descriptor is `BOOT_METHOD=ram-only`, so this repository's install and boot-update paths stay closed for this phone. Written with an AI assistant; a human `Signed-off-by` from the owner is pending.

| What | File | Notes |
| --- | --- | --- |
| Speakers and mic | `ucm2/conf.d/sm8150/OnePlus 7.conf`, `ucm2/OnePlus/guacamoleb/HiFi.conf` | Two TFA9894 speakers on `QUAT_MI2S_RX`/MultiMedia1, the WCD9340 bottom mic `ADC4 -> DEC7 -> SLIM TX7` (ADC1 is silent; sweep 2026-12-19) on MultiMedia2. Both paths are set in the verb, so PipeWire's first probe at boot finds working routes. The mic is captured at S16LE (the shared package's WirePlumber rule) |
| Amplifier driver | `modules-load.d/omamobile-guacamoleb-audio.conf` | `snd-soc-tfa98xx` has no OF modalias, so udev never loads it |
| Sound nodes | `90-omamobile-guacamoleb-audio.rules` | `0666`, as on the phone's previous root |
| Haptics | `feedbackd/oneplus,guacamoleb.json` | The PM8150B `spmi_haptics` is covered by feedbackd's own rules; this theme makes key and button presses 18 ms at 0.8 (stock 7 ms at 0.2) and the releases silent |
| Vibration frequency | `modprobe.d/omamobile-guacamoleb-haptics.conf`, `tmpfiles.d/omamobile-guacamoleb-haptics.conf` | The motor resonates at 235 Hz (measured with the accelerometer), the device tree says 150 Hz: there it is ten times weaker and rattles |
| Alert slider | `72-omamobile-guacamoleb-alert-slider.rules` | feedbackd switches Silent, Vibrate and Ring from it |
| USB networking | `20-usb-gadget.network`, `10-omamobile-usb.conf` | `usb0` at 172.16.42.1/24, as the phone's initramfs sets it; NetworkManager leaves it to systemd-networkd |
| Power key | `logind.conf.d/10-omamobile-power-key.conf` | As every Omamobile phone: Omarchy's menu, not a power-off |
| Per-phone values | `device.env` | Board data `bdwlan.bin`; IPA and the EFS seed only with cellular on; SLPI `oppoVersion` 18857, PCB 14, modem 3; scale 2.25 (480x1040 logical) |

Not here: a Hyprland or Mesa pin (none), the 7T's call audio (q6voice on the OnePlus 7 is not verified).

## After install

```sh
sudo omamobile-sm8150-cellular on <APN>   # needs this phone's /var/lib/mobile-os/efs-seed; reboot after
```

## Tests

`test/all` (offline): scripts parse; the install script, mirrorlist and power key match cheetah's; one device package, no pins; `device.env` is plain data with the keys the shared scripts read; the feedbackd theme; UCM files resolve; the staged layout; the OnePlus 7's own values (`test/device`).

## Sound card guard (OnePlus 7 only)

About 1 boot in 4 to 12 the ADSP comes up half-dead and there is no sound card. `omamobile-guacamoleb-card-guard.service`
(enabled by a vendor wants link) waits for the ADSP, allows 45 s, and if `/proc/asound/cards` is empty it reboots once
(`camera-teardown`: sensors and `qcom_camss` only, never the camera clock driver; then `systemctl reboot`; it never stops or restarts the ADSP). `/var/lib/omamobile/card-guard` counts the attempt and a boot with
a card resets it, so there is at most one retry in a row. It waits instead of rebooting during a call, while there was touch or key input in the last 60 s,
or while pacman or an update runs (giving up after 10 minutes; `guard-busy` and `guard-lib` in omamobile-device-sm8150-oneplus). It does not reboot if the counter cannot be written and read back. Opt out with
`sudo touch /etc/omamobile/card-guard-off`. Logs: `journalctl -t omamobile-card-guard` and the kernel log. Tests: `test/card-guard`.
