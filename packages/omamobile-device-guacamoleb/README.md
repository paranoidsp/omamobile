<!-- SPDX-License-Identifier: MIT -->
# omamobile-device-guacamoleb

Omamobile support for the OnePlus 7 (`guacamoleb`, SM8150). The modem, Wi-Fi, cellular, GNSS, sensors, Bluetooth, clock, watchdog, GPU setting and display scale come from [`omamobile-device-sm8150-oneplus`](../omamobile-device-sm8150-oneplus), which this package depends on and configures with its `device.env`. Device notes: [device/guacamoleb](../../device/guacamoleb/NOTES.md).

**Status: testing, community port (paranoidsp).** The files ran on this phone (Phosh on an Alpine-based root, and Omarchy as a second root on the same phone, December 2026); the package as a whole has not yet run on it. The kernel is the owner's SM8150 build, not linux-omamobile, and its boot images are written by the owner's own tools: the descriptor is `BOOT_METHOD=ram-only`, so this repository's install and boot-update paths stay closed for this phone. Written with an AI assistant; a human `Signed-off-by` from the owner is pending.

| What | File | Notes |
| --- | --- | --- |
| Speakers and mic | `ucm2/conf.d/sm8150/OnePlus 7.conf`, `ucm2/OnePlus/guacamoleb/HiFi.conf` | Two TFA9894 speakers on `QUAT_MI2S_RX`/MultiMedia1, the WCD9340 mic `ADC1 -> DEC7 -> SLIM TX7` on MultiMedia2. Both paths are set in the verb, so PipeWire's first probe at boot finds working routes. The mic is captured at S16LE (the shared package's WirePlumber rule) |
| Amplifier driver | `modules-load.d/omamobile-guacamoleb-audio.conf` | `snd-soc-tfa98xx` has no OF modalias, so udev never loads it |
| Sound nodes | `90-omamobile-guacamoleb-audio.rules` | `0666`, as on the phone's previous root |
| Haptics | `feedbackd/oneplus,guacamoleb.json` | The PM8150B `spmi_haptics` is covered by feedbackd's own rules; this theme makes key and button presses 18 ms at 0.8 (stock 7 ms at 0.2) and the releases silent |
| Alert slider | `72-omamobile-guacamoleb-alert-slider.rules` | feedbackd switches Silent, Vibrate and Ring from it |
| USB networking | `20-usb-gadget.network`, `10-omamobile-usb.conf` | `usb0` at 172.16.42.1/24, as the phone's initramfs sets it; NetworkManager leaves it to systemd-networkd |
| Power key | `logind.conf.d/10-omamobile-power-key.conf` | As every Omamobile phone: Omarchy's menu, not a power-off |
| Per-phone values | `device.env` | Board data `bdwlan.bin`; IPA and the EFS seed only with cellular on; SLPI `oppoVersion` 18857, PCB 14, modem 3; scale 2.25 (480x1040 logical) |

Not here: a Hyprland or Mesa pin (none: the shared package sets `FD_MESA_DEBUG=sysmem` instead), the 7T's call audio (q6voice on the OnePlus 7 is not verified).

## After install

```sh
sudo omamobile-sm8150-cellular on <APN>   # needs this phone's /var/lib/mobile-os/efs-seed; reboot after
```

## Tests

`test/all` (offline): scripts parse; the install script, mirrorlist and power key match cheetah's; one device package, no pins; `device.env` is plain data with the keys the shared scripts read; the feedbackd theme; UCM files resolve; the staged layout; the OnePlus 7's own values (`test/device`).
