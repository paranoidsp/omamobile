# Changelog: OnePlus 7 device support

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows (without the
final `-1`). Versions up to 0.1.0-N counted builds; from here features raise the middle number, fixes the last.

## 0.3.5 (unreleased)

- Nothing sounds different. The phone's sound setting no longer asks for the loud mode of the speaker at your ear. That
  mode needs a protection program we don't have, so it should never be asked for.

## 0.3.4 (unreleased)

- Vibration is smooth and much stronger: the motor ran at 150 Hz and now runs at 235 Hz, where it swings best. If it is too
  strong for you now, set it lower in Settings (Sound & Haptics > Vibration).
- The alarm and calls buzz evenly from the start, without a slow swell.

## 0.3.3 (unreleased)

- Ringtone, alarms and media play about 24 dB louder: they came out 48 dB too quietly. Half of that is held back as a
  fixed ceiling no volume setting can pass, because no speaker protection runs on this phone. Media is set to 50 % at
  most, once; ringtone and alarms stay as you set them. Earphones and Bluetooth are unchanged.
- The "Pro Audio" sound profile is gone: it went past the speaker's ceiling.

## 0.3.2

- A restart because of a missing sound card is noted in the phone's record of restarts.

## 0.3.1 (2026-12-27)

- Automatic sleep when the screen is off behind the lock is on by default on the OnePlus 7 (the user setup enables it once; turning it off in Settings keeps it off). The OnePlus 7T keeps it off.

## 0.3.0 (unreleased)

- Sleep now, in quick settings and the menu of the held power key (with omamobile-shell 0.2.185-1.47 or newer).
- Sleep when the screen is off is no longer switched on by itself on a new installation. A phone that has it on keeps it.

## 0.2.2 (2026-12-23)

- A notification that comes while the phone is busy no longer switches vibration off for good (feedbackd's timer fault); it is two short buzzes closer together.

## 0.2.1 (unreleased)

- The restart that brings sound back can no longer repeat if the phone cannot save that it already tried. It also waits while an update is being installed, and never happens while the boot partition is damaged or half written.
- That restart no longer unloads the camera's clock driver first, which could crash the phone.
- New version numbering.

## 0.1.0-7 (2026-12-21)

- If the phone starts without sound, it restarts once by itself to bring sound back.
- The phone goes to sleep when it is locked.
