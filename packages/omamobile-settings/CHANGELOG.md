# Changelog: Settings (our version of upstream's omamobile-settings)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.

## 0.2.0-25 (unreleased)

- Power & Battery > Battery history: how much history is kept, how much goes when it is full, and how often the battery is measured with the screen on and off.
- Based on omamobile-settings 0.1.8: a switch for the long press that opens the context menu in Chromium browsers.
- Settings > Lock & Security > Change password: asks for the current password and the new one twice, on the full keyboard, with Show and Hide. The lock screen then opens on letters instead of the number pad. A swipe pattern keeps working.
- Fonts are picked from a preview, and a new font also reaches GTK apps.
- A row that can't be read says so instead of showing the default.

## 0.2.0-24 (test build)

- Settings opens much faster: the last known values show at once and the live ones follow page by page. Before, it took about 10 seconds.
- If the settings tool doesn't work, the app shows its classic pages instead of a spinner.

## 0.2.0-23 (2026-12-22)

- The "keep this change?" banner closes at once when its time runs out.

## 0.2.0-22 (2026-12-22)

- The banner's countdown matches the moment the change really goes back.

## 0.2.0-21 (2026-12-22)

- When a change goes back or is kept from somewhere else, Settings shows the real current value.

## 0.2.0-20 (2026-12-22)

- After a change goes back, Wi-Fi is no longer shown as off while it is on.

## 0.2.0-19 (2026-12-22)

- A change that went back shows its old value at once.

## 0.2.0-18 (2026-12-22)

- Mobile data says "not available" when there is no SIM, instead of offering a switch that fails.

## 0.2.0-17 (2026-12-21)

- Links to a Settings page open that page.

## 0.2.0-15 (2026-12-21)

- A change that waits to be kept shows its new value and the banner at once.
