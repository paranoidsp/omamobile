# Changelog: device support shared by the OnePlus 7 and 7T

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows (without the
final `-1`). Versions up to 0.1.0-N counted builds; from here features raise the middle number, fixes the last.

## 0.2.1 (unreleased)

- New: Settings > System > Debug logging. On keeps the detailed system log (at most 2 GB); off goes back to a short log of 300 MB. It is on by default for now, because both phones are test phones.
- The phone checks the SIM once a minute instead of every 15 seconds, so it wakes up less.
- A remote (SSH) connection that has died no longer keeps the phone awake: it is dropped after about 4 minutes.
- If the modem crashes, the phone restarts once by itself to bring calls, data and Wi-Fi back. It waits for a call, for an update, and until the screen has not been touched for a minute. With a kernel older than r18 this can take up to 15 minutes. If the modem crashes again soon after, the phone tries once more an hour later, at most 4 times a day.
- The restarts that bring back Bluetooth or the modem can no longer repeat: if the phone cannot save that it already tried, it does not restart.
- They also wait while an update is being installed, and never happen while the boot partition is damaged or half written.
- When the mobile network ends the data session, the phone reconnects by itself, and keeps trying every 5 minutes until it works or you turn mobile data off. Before, mobile data could look connected and do nothing until you switched it off and on.
- When Wi-Fi drops out for a moment, or moves to another access point, apps use mobile data at once and don't hang until Wi-Fi is back.
- A Wi-Fi that is connected but has no internet is noticed within about a minute (before: over five), and mobile data takes over until it works again. The check uses a few MB of mobile data a day.
- When Wi-Fi has no internet for a while, the phone moves to another saved network in range that has it. It stays away from the bad one for 10 minutes or more, and doesn't jump back and forth. Mobile data carries on meanwhile. A network you picked yourself is only left if it had internet and lost it; pick it again and the phone stays there.
- When you turn Wi-Fi off or change networks, apps reconnect right away and don't wait on the old connection. What an app is doing over mobile data goes on when Wi-Fi comes back.
- New version numbering.

## 0.1.0-36 (2026-12-22)

- The system log no longer fills with debug lines (it had reached 3.1 GB). It now stays under 300 MB, and an oversized one is trimmed when this version is installed.

## 0.1.0-35 (2026-12-22)

- Wi-Fi keeps the same hardware address after every restart, so the router no longer hands out a new IP address each time.

## 0.1.0-34 (2026-12-22)

- If Bluetooth fails to start at boot, the phone restarts once by itself to bring it back. It never does this during a call or an update.

## 0.1.0-33 (2026-12-21)

- The modem stays connected while the phone sleeps. Needs our ModemManager 1.24.2-2.2 or newer.

## 0.1.0-32 (2026-12-21)

- Updates work when the main Arch Linux ARM download server is slow or down: three other servers are tried after it.
- Checking for updates is faster, because files the servers don't have are no longer retried.

## 0.1.0-30 (2026-12-21)

- Password hashes are kept out of the system log.

## 0.1.0-29 (2026-12-21)

- Mobile data comes back by itself after a restart, also when the modem is slow to start.
- The old battery tracker no longer starts at boot; battery stats replaced it.
