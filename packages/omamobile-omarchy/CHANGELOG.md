# Changelog: our patches on Omarchy (on top of upstream's omamobile-omarchy)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.

## Next (v0.5.7)

- A password can be changed from Settings. The new one is tried through the lock screen's own check before it counts; if that fails, the old one is put back.

## 0.1.66-1.11 (2026-12-21)

- The lock screen's keyboard also comes up after waking the OnePlus 7T.

## 0.1.66-1.10 (2026-12-21)

- The lock screen's keyboard comes up every time the password field does, not only the first time.

## 0.1.66-1.9 (2026-12-21)

- Updates started from the update sheet are checked after the restart, and undone if the phone isn't healthy.
