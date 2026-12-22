# Changelog: separate volumes

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows (without the
final `-1`). Versions up to 0.1.0-N counted builds; from here features raise the middle number, fixes the last.
mobile-os `tools/release/cut` copies the entries between two releases into the release notes.

## 0.1.1 (unreleased)

- New version numbering; nothing else changes from 0.1.0-2.

## 0.1.0-2 (2026-12-20)

- If changing the call volume fails, the previous volume is put back.
- The volume keys no longer change the overall output level when one volume can't be set.

## 0.1.0-1 (2026-12-20)

- Media, calls, ringtone and notifications, and alarms each have their own volume. The volume keys change the one that is playing.
