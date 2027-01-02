# Changelog: device support shared by the OnePlus 7 and 7T

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows (without the
final `-1`). Versions up to 0.1.0-N counted builds; from here features raise the middle number, fixes the last.

## 0.13.36 (unreleased)

- What only our test phones use is no longer in this package: the record of restarts and the timer that ends the test
  unlock.

## 0.13.35

- The OnePlus 7T no longer warns after a start that its graphics chip is missing. The chip always worked; the check looked in the
  wrong place.

## 0.13.32

- While the phone restarts or powers off, the screen shows Omarchy's picture. Before, the program that draws it crashed.

## 0.13.31

- The phone's own backup comes with the update (omamobile-backup with restic, and rclone for clouds: about 160 MB installed). It is
  off until you set it up in Settings.

## 0.13.30

- OnePlus 7: the speakers' settings file is read from the phone itself, so a fresh install has sound without copying it
  there first.
- If a file of the phone's maker is missing, the phone starts anyway and says on the screen what will not work.

## 0.13.29

- Detailed system logs are off unless you switch them on: Settings > System > Debug logging. The journal keeps up to 300 MB
  instead of 2 GB. A phone whose logs were detailed needs the switch once after this update, before its next restart.

## 0.13.28

- The notice about an install that was cut off no longer comes back once that install has run through. It begins with the
  command to run.

## 0.13.26

- After a power cut just after an install, later updates no longer fail with "unable to lock database" (from the next
  start on).
- An install that was cut off in the middle is reported after the start, with the command to run again.

## 0.13.24

- With omamobile-shell 0.2.189-1.42 a dark screen lights as soon as you press the power key, no longer when you let it go
  (from the next start on).

## 0.13.23

- A modem crash (it also takes Wi-Fi with it) now restarts only the modem. The phone restarts only if that does not help.

## 0.13.22

- Wi-Fi is back about 3 seconds sooner after switching it on or waking the phone. The first question for an address often got
  lost and was repeated only 2 seconds later; now it is repeated at once.
- On a weak 5 GHz link the phone still asks the router for 2.4 GHz, but 15 seconds after joining, no longer while the first page loads.
- An update starts these Wi-Fi changes at once, without a restart of the phone.

## 0.13.20

- Apps open faster: for the two seconds of a start the processor, the storage and the graphics chip run at full speed
  (with omamobile-shell 0.2.189-1.39). Not with a battery at 43 °C or more, and never faster than the heat guard allows.

## 0.13.19

- The switch that lets tests open the lock screen turns itself off an hour after its last use.

## 0.13.17

- Voice typing no longer types words it made up when the recording holds no speech.

## 0.13.15

- A background program of the system that leaks memory is now stopped on its own, at 1 GB, before it can take the rest
  of the phone with it.

## 0.13.14

- Notifications can be heard: two new short sounds, higher and much louder than before, still quieter than the ringtone.

## 0.13.11

- The volume box opens at the left edge, beside the keys (with omamobile-shell 0.2.189-1.28).

## 0.13.9

- The alert slider is the right way round: top rings, middle vibrates, bottom is silent. Settings > Sound & Haptics can
  turn the ends round.

## 0.13.8

- A restart you ask for is now really noted: the note was written after the place it belongs in had been closed.

## 0.13.7

- A restart or power off you ask for from the menu is noted in the phone's record of restarts.

## 0.13.5

- The phone keeps its own record of restarts it ordered itself, and the system log keeps by size, so that a day with many restarts no longer pushes out older history.

## 0.13.4

- Ready for kernel 7.3: the graphics chip goes to sleep as early there as on kernel 7.0. Nothing changes on 7.0.

## 0.13.3

- The file indexer is off: it used battery and storage for a search that Files does without it, and a damaged index left a failed service behind.

## 0.13.2

- Some Wi-Fi routers turn a phone away from 2.4 GHz at first. On a weak 5 GHz link the phone now asks again after a few seconds, instead of staying there for up to half an hour.

## 0.13.1

- With the screen off and no screen plugged in, the desktop dock's watcher sleeps instead of waking twice a second.

## 0.13.0 (unreleased)

- Reading mode and the setting for voice typing that starts only when needed now come with this package. Before, they were copied to a phone by hand, so an update left the old copy behind and the other phone had none.

## 0.12.9 (unreleased)

- With the screen dark the phone looks less often for a new SIM and for a Wi-Fi without internet (every 3 minutes, not every minute). Uses less power.

## 0.12.8 (unreleased)

- With Bluetooth earphones on, a recording or voice typing uses the phone's own microphone, and the music keeps playing in full quality. Before, the music dropped to call quality and the recording was silent.
- In a call at the ear the screen and touch go off, and come back when the phone leaves it (not yet tried in a call).

## 0.12.7 (unreleased)

- The graphics chip sleeps 20 ms after it falls idle, on kernels that have the fix for it.
- The phone no longer waits for mobile data before it counts as started, and the modem is ready sooner.

## 0.12.6 (unreleased)

- `handover gone` (before removing or downgrading the device package) still takes out the handover rules, settings, and service even if another switch holds the lock past the wait timeout.
- When handover was switched off and a downgrade fails partway before a restart, `handover-was-off` now keeps `handover get`, the dispatcher script, and `wifi-rejoin.service` off until `handover on` or `handover off` runs.

## 0.12.4 (unreleased)

- Lower `mobileos-cell` `gsm.mtu` and `ipv6.mtu` from `1496` to `1492` to match the 8-byte QMAP + MAP_CKSUMV4 header overhead on `qmapmux0.0@rmnet_ipa0` (kernel rejects `1493+` with `EINVAL`), eliminating the NetworkManager MTU warning every 30 seconds.

## 0.12.3 (unreleased)

- Mobile data profiles (`mobileos-cell`) set `gsm.mtu 1496` and `ipv6.mtu 1496` to match the 4-byte QMAP header overhead over `rmnet_ipa0`, and existing profiles are updated on boot, stopping the NetworkManager MTU `EINVAL` warning logged every 30 seconds.

## 0.12.2 (unreleased)

- Leaving "Network and console" USB mode stops the serial console cleanly without stalling systemd for ~15 s or printing a false stop error (`TTYReset=no` on `omamobile-sm8150-usb-console.service`).

## 0.12.1 (unreleased)

- Combined release: includes the Omarchy 4.6 settings (`0.12.0`) and mobile data quiescing across suspend (`0.11.2`).

## 0.12.0 (unreleased)

- The phone's own settings for the login screen and the screen scale also work with Omarchy 4.6.

## 0.11.2 (unreleased)

- Mobile data (`mobileos-cell`) is stopped across suspend and restored after wake so the modem data link does not keep waking the phone while it sleeps; VoLTE IMS and ModemManager stay up. NetworkManager device autoconnect is temporarily disabled while asleep so it does not reconnect before wake.

## 0.11.1 (unreleased)

- Reminders come on time while the phone sleeps, in airplane mode too: they wake it, as alarms do. Before, a reminder was late by as long as the phone had slept. Reminders set before the update keep the old way.

## 0.11.0 (unreleased)

- Automatic brightness gets the maker's own curve for this screen, about half as bright indoors. It is used from Settings 0.2.0-68 on.

## 0.10.0 (unreleased)

- With Wi-Fi and mobile data both off, as in airplane mode, the phone no longer wakes every hour while it sleeps. Alarms and timers wake it as always, and it wakes at least every 6 hours. With either of them on it stays hourly.
- The volume keys no longer wake the phone from sleep. The power key and alarms do. While it is awake (music, a call) they work as before.

## 0.9.0 (unreleased)

- A notice when the battery is weaker than its level says: "Battery is weaker than shown, charge soon". The phone can go dark at a shown 20 or 30 % when a short load pulls the voltage of an old battery down. It comes when that was seen twice within ten minutes, also on a cable that gives less than the phone uses, at most once an hour. The battery saver goes on with it, unless you switched that off.
- OnePlus 7T: the quick change to mobile data is off until you switch it on ("Quick change to mobile data" under Connectivity). An update leaves your choice alone.

## 0.8.1 (unreleased)

- If the program behind Wi-Fi power saving is killed, the saving goes off at once and the program starts again after 2 seconds (before: 30). If it keeps failing, it gives up and the saving stays off.

## 0.8.0 (unreleased)

- OnePlus 7, a trial: Wi-Fi also saves power while the screen is on, when nothing has used the network for about three seconds; about 59 of 297 mA in our measurement. It stops with the first traffic. A single message after a pause can arrive about 0.1 s later. Only on 5 GHz.
- New switch for it: "Save Wi-Fi power with the screen on" under Connectivity (advanced). On on the OnePlus 7, off on the 7T. It leaves the saving with a dark screen alone.
- Wi-Fi power saving goes off as soon as a phone call begins, also over Wi-Fi calling, and while the phone is a hotspot. It stays off if the modem service restarts during the call.
- Fixed: when the program behind it was stopped, Wi-Fi power saving could stay on.

## 0.7.0 (unreleased)

- The quick change to mobile data can be switched off: "Quick change to mobile data" under Connectivity, or `omamobile-set set connectivity.handover false` in a terminal. It works at once, without internet and without a restart, and stays off after one. What is running over mobile data at that moment is ended.
- It works right after the update, without connecting to Wi-Fi again or a restart, and it goes completely when the package is removed or replaced by an older one. Switched off, it stays off when a newer version comes back.

## 0.6.0 (unreleased)

- When Wi-Fi drops out for a moment or changes the access point, new connections use mobile data within about a second, and stay there until Wi-Fi really passes data again. Before, apps hung for some seconds. What is already running stays on the link it began on. With a VPN on, nothing changes: new connections wait for Wi-Fi inside it.
- A transfer that began on mobile data during such a drop doesn't stay there: once Wi-Fi has answered steadily for a minute, it is ended. So an app may lose a connection once; most begin again by themselves, now over Wi-Fi, but a download without a way to continue may have to be started again. What you or an app put on mobile data on purpose stays, and so do calls, messages and ssh sessions.
- When Wi-Fi is turned off or left for good, open connections end at once, over IPv6 too, so apps reconnect right away instead of waiting.

## 0.5.0 (unreleased)

- After a restart the lock screen comes sooner: 32 s in our measurement on a OnePlus 7, before about 60 s. The firmware is linked in one go, and signing in no longer waits for the sensors.
- `omamobile-sm8150-debug-log set on` and `set off` also reach the system services that are already running. Before, those kept their old log level until the next restart.

## 0.4.4 (unreleased)

- OnePlus 7: Wi-Fi saves power while the screen is dark, about 40 mA less in our measurement. Answers from the phone can take up to 60 ms longer then. If you set "Wi-Fi power saving" in Settings yourself, that counts, dark or not.
- Brings omamobile-autorotate along, the program behind the Auto-rotate tile.

## 0.4.3 (unreleased)

- Photos have less noise and colour noise, sharper edges and lighter corners, and the camera preview is about twice as smooth. The pictures are now processed on the graphics chip.

## 0.4.2 (unreleased)

- New: Location can get a position from the phone's own GPS, once omamobile-gnss is installed and Location is on. It is off until you turn it on. The first position needs open sky. The old GPS service, which could never give a position, is gone.
- Location uses satellites only. No list of nearby Wi-Fi networks, no mobile cell and no address lookup goes to a location service.

## 0.4.1 (unreleased)

- The phone never goes to sleep without a wake clock of 75 minutes at most. If that can't be set, it stays awake.
- While it charges through the cable, the phone stays awake.

## 0.4.0 (unreleased)

- A Wi-Fi that is connected but has no internet is noticed within about a minute (before: over five). Mobile data carries on until the Wi-Fi works again. While Wi-Fi works, this uses no mobile data.
- When Wi-Fi has no internet for a while, the phone moves to another saved network in range that has it. It stays away from the bad one for 10 minutes or more, and does not jump back and forth. A network you picked yourself is only left if it had internet and lost it; pick it again and the phone stays there.
- New: Settings > Connectivity > Leave Wi-Fi without internet, on by default. Off, the phone stays on such a Wi-Fi and does not use mobile data instead, which can cost money. Away from Wi-Fi mobile data works as always.
- On a Wi-Fi with several access points, the phone no longer wastes seconds on ones that never let it in. It still moves to a better one.

## 0.3.0 (unreleased)

- New: Settings > Connectivity > USB connection. Network is how the phone always starts. Network and console adds a text login over the cable that asks for your password. Charging only shows the computer nothing.
- After every restart it is Network again. Charging only is refused when the cable is the only way to reach the phone, and ends by itself when Wi-Fi and Tailscale are both gone for 3 minutes.

## 0.2.2 (unreleased)

- The parts of the flash that hold the modem's calibration (IMEI), the bootloaders and Android are read-only while the phone runs, so a wrong command can't erase them. Active after the next restart.
- Airplane mode lasts over a restart: the phone starts without sending anything on the mobile network. Calls and texts work again up to a minute after you turn it off.
- Mobile data that you switched off stays off after a restart. Before, it came back.

## 0.2.1 (unreleased)

- New: Settings > System > Debug logging. On keeps the detailed system log (at most 2 GB); off goes back to a short log of 300 MB. It is on by default for now, because both phones are test phones.
- New: Settings > Power & Battery > Stop charging at. At 80 %, for example, the phone stops charging, runs on its battery down to 75 % and charges again. It is off (100 %) until you set it. If anything about it fails, the phone simply charges. While it charges to the limit it doesn't go to sleep; the screen can be off.
- New: Charge to 100 % once, for before a trip. The limit is back 10 minutes after you unplug.
- The phone checks the SIM once a minute instead of every 15 seconds, so it wakes up less.
- A remote (SSH) connection that has died no longer keeps the phone awake: it is dropped after about 4 minutes.
- If the modem crashes, the phone restarts once by itself to bring calls, data and Wi-Fi back. It waits for a call, for an update, and until the screen has not been touched for a minute. With a kernel older than r18 this can take up to 15 minutes. If the modem crashes again soon after, the phone tries once more an hour later, at most 4 times a day.
- The restarts that bring back Bluetooth or the modem can no longer repeat: if the phone cannot save that it already tried, it does not restart.
- They also wait while an update is being installed, and never happen while the boot partition is damaged or half written.
- When the mobile network ends the data session, the phone reconnects by itself, and keeps trying every 5 minutes until it works or you turn mobile data off. Before, mobile data could look connected and do nothing until you switched it off and on.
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
