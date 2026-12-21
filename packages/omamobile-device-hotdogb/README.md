<!-- SPDX-License-Identifier: MIT -->
# omamobile-device-hotdogb

Omamobile support for the OnePlus 7T (`hotdogb`, SM8150+). The modem, Wi-Fi, cellular, GNSS, sensors, Bluetooth, clock, watchdog, GPU setting and display scale come from [`omamobile-device-sm8150-oneplus`](../omamobile-device-sm8150-oneplus), which this package depends on and configures with its `device.env`. Device notes: [device/hotdogb](../../device/hotdogb/NOTES.md).

**Status: testing, community port (paranoidsp).** The files ran on this phone on an Alpine-based root with Phosh (December 2026); as an Omamobile package nothing has run on it yet. The kernel is the owner's SM8150 build, not linux-omamobile, and its boot images are written by the owner's own tools: the descriptor is `BOOT_METHOD=ram-only`, so this repository's install and boot-update paths stay closed for this phone. Written with an AI assistant; a human `Signed-off-by` from the owner is pending.

| What | File | Notes |
| --- | --- | --- |
| Speakers and mic | `ucm2/conf.d/sm8150/OnePlus 7T.conf`, `ucm2/OnePlus/hotdogb/HiFi.conf` | TFA9894 speakers on `QUAT_MI2S_RX`/MultiMedia1; the handset mic is `AMIC4 -> ADC4 -> DEC0 -> SLIM TX0` (a tone survey found AMIC1/2/3/5 silent) |
| Calls | `ucm2/OnePlus/hotdogb/VoiceCall.conf`, `op7t-call-audio`, `omamobile-hotdogb-call-audio.service`, `op7t-call-mode`, `op7t-call-verify`, `op7t-dial` | Circuit-switched voice through q6voice: Linux holds the `VoiceMMode1` PCM open (8 kHz mono) while ModemManager has a call; the voice runs inside the ADSP from AMIC4 to the top TFA9894 (earpiece), TX topology NONE (the default needs ACDB calibration and mutes the mic). On a VoLTE-only network it switches to 2G for a call and back to LTE after it, then reconnects mobile data. Event-driven (blocks on `busctl monitor`). Settings in `/etc/default/op7t-call`. Off until cellular is on |
| Sound card on every boot | `adsp-ready`, `omamobile-hotdogb-adsp-ready.service`, `modprobe.d/omamobile-hotdogb-slimbus.conf`, `card-guard`, `omamobile-hotdogb-card-guard.service` | On about one boot in three the ADSP's GLINK link comes up half-dead (IPCRTR never acked), so slim-ngd's QMI handshake fails and there is no card. slim-ngd is kept from udev and loaded by the gate once IPCRTR is bound, after restarting the ADSP when it is not (never with the card up: that loses it for good). When the restart does not revive it, the guard (the OnePlus 7's `card-guard`, same file, with `CG_DEVICES`/`CG_WAIT_UNIT`) reboots once; never during a call, pacman, or touch input. Opt out: `/etc/omamobile/card-guard-off` |
| Drivers | `modules-load.d/omamobile-hotdogb-audio.conf` | `snd-soc-tfa98xx`, `snd-soc-sm8150` (neither autoloads reliably), `q6voice-dai` |
| Haptics | `72-omamobile-hotdogb-haptics.rules`, `feedbackd/oneplus,hotdogb.json` | The 7T's vibrator is a discrete Awinic AW8697 on i2c7, which feedbackd's rules don't list; needs a kernel with its driver |
| Volume Down | `voldown`, `omamobile-hotdogb-voldown.service` | Device trees without `gpio-keys` give no Volume Down; this reads PM8150 GPIO 7 (input only) and sends `KEY_VOLUMEDOWN` from a uinput device. It exits at once when an input device already has the key |
| Alert slider | `72-omamobile-hotdogb-alert-slider.rules` | feedbackd switches Silent, Vibrate and Ring from it |
| Backlight | `systemd-backlight@backlight:ae94000.dsi.0.service.d/10-omamobile-hotdogb-panel-off.conf` | The sofef03f panel refuses the restore while still off (EINVAL) but applies it when it turns on; without this the unit fails and never saves at shutdown |
| Notch | none | The waterdrop notch sits in the middle of the status bar, which omamobile-shell keeps empty for a camera cutout; no `bar-cutout.json` is needed |
| USB networking | `20-usb-gadget.network`, `10-omamobile-usb.conf` | `usb0` at 172.16.43.1/24, as the phone's initramfs sets it (the OnePlus 7 is .42) |
| Per-phone values | `device.env` | Board data `4bdwlan.b0c`; the OnePlus 7's `WLAN.HL.3.0.c8-00232` `wlanmdsp.mbn` (sha256 `c3c22b29…`) replaces the 7T's HL.3.2, which rejects every vdev start; the TCSR dload node required; IPA and the EFS seed at every modem start; SLPI project 18865; scale 2.25 |

## Before first boot (the installer)

- `/usr/lib/firmware/mobile-os/op7t/wlanmdsp-HL.3.0.c8-00232.mbn`: Qualcomm firmware, never packaged. It is the owner's own OnePlus 7's `modem_b:/image/wlanmdsp.mbn`; without it the modem (and Wi-Fi) stays off, by design.
- `/var/lib/mobile-os/efs-seed/` from the phone's previous root (cellular).

Then `sudo omamobile-sm8150-cellular on <APN>` and a reboot turn on cellular and call handling.

## Credits

`op7t-call-audio`'s PCM handling is adapted from Linux-duo's `duo-call-audio` (GPL-2.0-or-later, the file keeps that license); the q6voice route follows the same project's README. The first OnePlus 7T draft ([#1114](https://github.com/derekross/omamobile/pull/1114), younters) and the OnePlus 7T Pro package ([#931](https://github.com/derekross/omamobile/pull/931), johannSo) showed the layout used here.

## Tests

`test/all` (offline): the shared device-package checks (see the OnePlus 7's README), then `test/device`: the 7T's values, the call-handling layout, the Volume Down parser self-test, and the call state machine against a mocked ModemManager (`test/call-audio.py`, 9 cases).
