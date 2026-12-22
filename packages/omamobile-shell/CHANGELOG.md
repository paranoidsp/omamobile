# Changelog: phone shell (our patches on upstream's omamobile-shell)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.
mobile-os `tools/release/cut` copies the entries between two releases into the release notes.

## 0.2.185-1.1 (unreleased)

- Based on omamobile-shell 0.2.185: 1Password fits the screen, and a long press can open the context menu in Chromium browsers.

## 0.2.182-1.25 (2026-12-21)

- Ask Claude in the bubble no longer hangs: it shows a timer, has a Stop button and gives up after 90 seconds. The answer is shown in the bubble.
- The bubble asks what to do with a recording.
- Drag the bubble to the X at the bottom of the screen to dismiss it. A long press no longer hides it.

## 0.2.182-1.24 (2026-12-21)

- The phone recognises more reliably that a call or text woke it.

## 0.2.182-1.23 (2026-12-21)

- After the modem wakes the phone, it stays awake for 30 seconds, so an incoming call has time to ring.

## 0.2.182-1.22 (2026-12-21)

- The power menu's entry for going back to an earlier system is called "Previous snapshot".

## 0.2.182-1.21 (2026-12-21)

- The power menu can start the system as it was before the last change.
