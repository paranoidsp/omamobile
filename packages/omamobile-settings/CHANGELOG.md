# Changelog: Settings (our version of upstream's omamobile-settings)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.

## 0.2.0-105 (unreleased)

- A profile shows the title and the words it brings itself; without them, its name.

## 0.2.0-104 (unreleased)

- Power & Battery > Let agents finish before sleep: off, 10 min, 30 min, until done.

## 0.2.0-103 (unreleased)

- Holds what 0.2.0-100 and -101 brought (backup to a network share, auto-brightness) together with the Services page.

## 0.2.0-101 (unreleased)

- Backup: a network share (Samba) as the place, without mounting it: computer, share, folder, name and password, or as a
  guest. "Check connection", and the password can be changed without starting a new backup.
- Backup has its own settings: also on mobile data and counted Wi-Fi, and also without the charger. Both are off.

## 0.2.0-100 (unreleased)

- Auto-brightness starts also when the light sensor is ready late after a start, and goes on when the sensor service
  restarts. Before, it could stay off until the next restart.

## 0.2.0-99 (unreleased)

- A Services page: what runs behind Wi-Fi, Bluetooth, sound and cellular, and a button that starts a crashed service
  again.

## 0.2.0-98 (unreleased)

- What's new shows the points of the release that is installed, taken from its own notes, with what to do after the
  update and a button to the notes of earlier releases. A release without such a list says so; before, the page stayed
  at an old release.
- Back: the sign and the word stand on one line.

## 0.2.0-97 (unreleased)

- Searching in Settings: a setting with your words as you typed them now comes first, above those that only have
  each word somewhere.

## 0.2.0-96 (unreleased)

- A setting's own page says at the top where it belongs, for example "Keyboard > Typing". A tap on either part opens
  that page at this setting, which is marked for a moment.
- Found a setting by searching? One step back now shows the page it is on, with the settings beside it. The next step
  back returns to your search, with its words and results still there.
- Vibration, Hotspot name and password, the keyboard's words and version, Change password and Delete history show
  where they belong as well.

## 0.2.0-95 (unreleased)

- Keyboard: "Hold a key for its symbol after" lets you choose how long a key is held before its number or symbol shows,
  from 0.2 to 0.42 seconds (0.42 as before, unless you change it). A box under it is there to try it. Needs
  squeekboard-omamobile 1.43.1-44.108 or newer.

## 0.2.0-94 (unreleased)

- Profiles: a tap on a profile opens a page and switches nothing. It shows every setting the profile holds, grouped as in
  Settings, with a lock sign on those it pins, and where this phone's own value wins. For a profile that isn't active it
  starts with what would change, old value and new. Below: what it does besides settings (test unlock, SSH rules, its own
  files, whether it asks for your password). "Switch to ..." at the bottom of the page is what switches. A tap on a
  setting opens that setting. The part besides settings needs omamobile-fleet-agent 0.4.15 or newer.

## 0.2.0-92 (unreleased)

- Backup (on the first page of Settings, where omamobile-backup is installed): choose a place, get a backup code once, see
  when the last backup was, back up now, bring back one file, the settings or everything, also onto a new phone.

## 0.2.0-91 (unreleased)

- Report a problem (on the first page of Settings): write what went wrong and get a report to read and change, with the
  versions, the failed services and the end of their logs. Numbers, addresses, network names and your serial number are
  taken out, also from what you wrote; names of people in running text can remain. Copy it, save it as a file, or open
  the project's issue page with it filled in. Nothing is sent by itself.

## 0.2.0-88 (unreleased)

- Sound & Haptics has a page Vibration: for the alarm, a call, a notification and a key press you set how strong and how
  long it buzzes, the pause, and whether it starts softly. "Try" plays that one alone, "Back to our values" undoes your
  changes to it.
- The alarm and calls no longer buzz with a slow swell, which could grate: each buzz starts at once.
- Messages, email and notifications all buzz the same way: twice, 0.1 s each.
- Four alarm sounds to choose from (Sound & Haptics > Alarm sound), a tap plays each: the beeps, a warmer one, a bell and a
  soft one. The beeps stay until you choose another.

## 0.2.0-86 (unreleased)

- A power cut right after a change no longer damages the history of changes, and a history damaged earlier repairs
  itself at the next start.

## 0.2.0-85 (unreleased)

- Each change takes about a tenth of a second less. Comes together with the alarm sound of 0.2.0-83.

## 0.2.0-84 (unreleased)

- Changing settings is quick: a switch moves and works at once, and you can go on to the next one while it is set. Changes
  made within five seconds are saved together. A ring at the top shows the seconds, a tick that they are saved.
- Recent changes: of changes saved together, each can be undone alone.

## 0.2.0-83 (unreleased)

- The alarm has a louder sound of its own: short high beeps, soft at first and at full level after 10 seconds.
  If it can't be played, the old alarm sound plays.

## 0.2.0-82 (unreleased)

- Two new times: Display > "Turn the screen off after" (15 s to 10 min) and Lock & Security > "Lock after" (when the
  screen turns off, or 30 s to 15 min later). Search for timeout, screen or lock.

## 0.2.0-81 (unreleased)

- New command `omamobile-report`: `collect` shows what a fault report would say, `clean` takes private things out of
  any text. It only prints: nothing is saved or sent. It can miss a name it has never heard of, so read it before you share it.

## 0.2.0-80 (unreleased)

- Night light switches at once, from the tile and from Settings.

## 0.2.0-79 (unreleased)

- Settings can be opened at Sound & Haptics (`omamobile-settings --page sound`), for the volume box.

## 0.2.0-77 (unreleased)

- Sliders follow the finger in single steps and the phone changes while you drag. The value is saved once, a second
  after you let go, and a slider is no longer locked while it saves.

## 0.2.0-75 (unreleased)

- Airplane mode no longer says "asks to keep" on its row in Settings; its detail page notes that a tap stays while remote callers ask.
- An open page notices every subsequent journal change in `refs/heads/phone/` (inotify is non-recursive), and the Hotspot page refreshes live status when returning to the app without overwriting unsaved edits.
- A pending change whose background timer died reverts when `omamobile-set pending` or `tick` runs instead of staying at "reverts in 0 s".
- Hotspot rename checks whether the hotspot was turned off by hand (before start, user disconnect, Wi-Fi off, or another connection on the device) before restarting with the old name and password.
- Night light and Do not disturb schedules keep "off by hand" when the clock jumps backwards (wrong boot clock or timezone shift back) and clear it when the window ends or schedule times are edited.

## 0.2.0-74 (unreleased)

- Network details shows the data each link carried today, where the battery statistics are installed (else since the phone started).

## 0.2.0-73 (unreleased)

- With a DNS server chosen, a Wi-Fi login page (hotel, airport) can open: until you are logged in, that Wi-Fi's own name server is asked for the login page only, and the phone says so. Everything else keeps your choice. Needs the phone shell of the same round.
- A server chosen in Omarchy's own DNS menu is asked alone on mobile data too.
- Applying this to an earlier choice leaves every connection as it is (0.2.0-72 restarted the name service).

## 0.2.0-72 (unreleased)

- With a DNS server chosen, names on mobile data now go only there. Before, the mobile network's own servers were asked too, often unencrypted. A choice made earlier is fixed by the update itself.

## 0.2.0-71 (unreleased)

- Settings > Network details: what is in use now, which DNS servers are really asked and whether that is encrypted, and for Wi-Fi and mobile data the addresses, signal and more. Tap a value to copy it. A test of the connection and the phone's IMEI and numbers are behind their own buttons. Read only while the page is open.

## 0.2.0-69 (unreleased)

- The `omamobile-settings` agent skill moved into the low-risk `omamobile-skills` package so all default skills update from one package. `omamobile-settings` keeps `omamobile-skills-link` to link packaged skills into agent directories without overwriting a user's own skills.

## 0.2.0-68 (unreleased)

- Connectivity > Hotspot name and password: change what others see and type. The present ones stay until you save new ones. The password shows only when you tap Show, and is never copied or logged. If the hotspot is on, it says who gets cut off first; if it doesn't start with the new ones, the old ones come back.
- Version and changes marks what the last update brought, and says when that was.
- Automatic brightness on the OnePlus 7 and 7T follows the maker's own curve. Indoors the screen is about half as bright as before and takes less power; in the sun it is as bright as before. If you had taught it a brightness by hand, everything stays as it is. What you set with the slider now stays also in the dark and in the sun, until the light changes. Automatic brightness that is off isn't touched.

## 0.2.0-67 (unreleased)

- Night light, now with settings of its own in Display: how warm, and how much darker, also below the lowest brightness of the screen. "Every evening" switches it on and off at the times you choose; switched off by hand, it stays off until the next evening.
- System information > Version and changes: which version of the shell, the lock screen, Settings and the keyboard is on the phone, and what each version changed.

## 0.2.0-66 (unreleased)

- "Reset to default" does what it says also when the phone has another value than Settings recorded, as Touch vibration after the update. The button is there then too. Before, nothing happened.

## 0.2.0-65 (unreleased)

- Keyboard > Vibrate on key press is about the keyboard only. Back, holding an icon and the lock pattern have a switch and a strength of their own: Sound & Haptics > Touch vibration. It starts as the key press switch was, so nothing begins to buzz that was quiet. Needs keyboard 1.43.1-38.

## 0.2.0-63 (unreleased)

- Several updates in a row no longer take every setting back to an older state.
- A change made right before Settings is closed is kept. Before, it was lost when the app was closed within half a second, or while it was still being saved. The same goes for alarms, apps, words and notes.

## 0.2.0-62 (unreleased)

- While you tap minus or plus the page stands still; Settings takes the new size a moment after the last tap. The line below shows it at once.

## 0.2.0-61 (unreleased)

- Settings itself follows the font size, at once. Its text said so before, but only the size in the theme counted.
- At a large font size nothing hangs over the edge any more: buttons go under each other, and a long value takes two lines.
- Coming back to Settings from another app costs a tenth of the processor time it did, and less memory. The values shown stay as they were until the new ones are read; one that takes over a second is marked.

## 0.2.0-60 (unreleased)

- Keyboard is an entry of its own on the first page of Settings, with everything about it: vibration, height, one-handed, language, swiping, corrections, words and version. It was at the bottom of System.
- New switch: Keyboard > Vibrate on key press. The strength keeps its value while it is off; a strength of 0 from before counts as off.
- The strength of a key press can be felt over the whole range: a weaker one is also shorter, a stronger one longer. Between 50 and 100 % nothing changed before.
- Font size is at the top of Display now, with minus and plus in single steps from 9 to 18 and a line that shows the size. Before, it was "Text size" further down, with four sizes. It changes the home screen, the bar, quick settings, the lock screen, Settings and most apps at once. Chromium and web apps keep their own size for now.
- Terminal font size, below it: the same as the font size, as before, or a size of its own in half steps. A size you wrote in foot.ini yourself is shown there and stays when you change the font size. A terminal that is open keeps its size; the next one you open has the new one.
- Choosing the default in Settings also works when something else had been set outside Settings. Before, nothing happened. `omamobile-set list` shows what the phone has now.
- Search in Settings finds both by "font", "text", "size", "letters", "zoom" or "terminal", and takes several words in any order.

## 0.2.0-59 (unreleased)

- System > Keyboard > Version and changes: which keyboard is on the phone, and what each version changed (with keyboard 1.43.1-34).

## 0.2.0-58 (unreleased)

- Auto-brightness keeps to the battery saver's limit. Move the brightness by hand meanwhile and that is the limit until the saver ends; what auto-brightness has learned from you stays as it was.

## 0.2.0-56 (unreleased)

- Alarms follow only the sound mode: on ring and vibrate they ring out loud, on silent they stay off. Do not disturb never keeps them quiet; its row on the Alarms page is gone.
- Do not disturb at night: it switches itself on and off at the times you choose, every night or only some. Off until you switch it on, under Sound & Haptics.
- Do not disturb in Settings silences sound and vibration too, like the tile, and brings them back at once when you switch it off.
- Auto-rotate in Display does the same as the tile in quick settings, and shows it is off when nothing turns the screen. If it can't start, it says so. Before, it could say on and do nothing.
- What's new has the things to try in v1.3.4.

## 0.2.0-55 (unreleased)

- What's new has the thing to try in v1.3.2.

## 0.2.0-54 (unreleased)

- What's new has the thing to try in v1.3.1.

## 0.2.0-53 (unreleased)

- New: Settings > Power & Battery > Sleep now button. It shows or hides the tile and the power menu entry. Off on the OnePlus 7T, where a sleep can still end in a restart.
- What's new has the things to try in v1.2.9 and v1.3.0.
- Sleep when the screen is off says in plain words what wakes the phone and what keeps it awake.

## 0.2.0-50 (unreleased)

- Short forms: what a short form stands for no longer gets a capital by itself (with keyboard 1.43.1-25).

## 0.2.0-49 (unreleased)

- Settings > System > Keyboard > Short forms and hidden words: add, change and delete your own short forms, and let a word you hid be suggested again. The row needs keyboard 1.43.1-24.

## 0.2.0-48 (unreleased)

- After Dismiss or Snooze on the lock screen, the alarm's notice no longer stays on top.

## 0.2.0-47 (unreleased)

- Settings > Power & Battery > Battery history: Delete history. It asks first and says what goes, what stays, and that a copy on another computer isn't touched. The row needs omamobile-battery-stats 0.5.

## 0.2.0-44 (unreleased)

- A note on What's new can't be read by other programs while it is saved.

## 0.2.0-42 (unreleased)

- `omamobile-settings --page keyboard` opens the keyboard's settings and nothing else. The menu of a held comma key uses it.
- What's new has a sparkle as its icon, not a lock.

## 0.2.0-40 (unreleased)

- Settings > System > Keyboard: the height of the keys and the one-handed keyboard can be chosen. Before, they were refused.

## 0.2.0-39 (unreleased)

- New: Settings > What's new. Each feature of the release has one line, with a way to try it. You can mark it good or not good and add a note.
- New: Alarms, in Settings and as an app of its own. See when each alarm rings, add, change or turn one off, delete it with Undo.
- New: Settings > Connectivity > DNS server. Automatic as before, or Cloudflare or Google (encrypted where the network allows it) or your own server. Works on mobile data too, and your own devices stay reachable by name over Tailscale.
- Settings > Apps can stop an app that is running.

## 0.2.0-35 (unreleased)

- An alarm whose file got damaged still rings, as a plain alarm. Before, its timer was removed and it stayed silent. `mobile-os alarm list` shows it as damaged, with the command that deletes it.
- Small text in Settings can be read in every theme.

## 0.2.0-32 (unreleased)

- New: Settings > Apps. Every app from the store with its size, who published it, whether Flathub verified them ("Not verified" in plain words) and what it may use. Open and remove from there.
- The app store shows only apps with a verified publisher. A switch on the Apps page turns that off.
- Do not disturb has its own row under Alarms: while it is on alarms stay off, unless you choose otherwise. The alert slider's silent follows the row for silent.
- An alarm nobody answers for 5 minutes leaves "Missed alarm" instead of a card whose buttons do nothing.
- A row says "Stay off" where it said "Off".

## 0.2.0-30 (2026-12-23)

- Snooze also works on an alarm that has rung for more than a minute and a half. Before, that snooze could be lost, and the alarm didn't ring again.

## 0.2.0-29 (2026-12-23)

- An alarm no longer goes quiet after a few seconds while Do not disturb is on or an app is in full screen. Only Dismiss or Snooze ends it: swiped away, or after a restart of the shell, it keeps ringing and comes back, for up to 5 minutes.

## 0.2.0-28 (2026-12-23)

- Vibration no longer stops for good after a notification that came while the phone was busy. It then stayed off for calls and messages too, until the next restart. A notification is now two short buzzes closer together.
- Alarms: on vibrate they ring out loud, on silent they stay off. Both can be changed under Sound & Haptics, Alarms. They have the Alarms volume, whatever the ringer's is.
- Alarms ring until you dismiss them and light the screen. One set for a time probably showed only its banner before, without a sound. Snooze works a second time, and for daily alarms. The alarm command `mobile-os` now comes with this package.

## 0.2.0-27 (unreleased)

- Airplane mode switched in Settings stays: it no longer goes back by itself after 15 seconds without a tap on Keep.
- When the phone goes back to its last good settings after three bad starts, airplane mode, Wi-Fi, mobile data, location and the like stay as they are.
- A theme or font chosen in Omarchy's own menu, or with the dark theme tile, stays after a restart, and Settings shows it.
- The same for the power profile (battery saver tile, power card) and the window layout.
- Choosing in Settings what a tile had switched away from works at the first tap.
- After the keyboard's Hide key, tapping the same text field brings the keyboard back.

## 0.2.0-25 (unreleased)

- Based on omamobile-settings 0.1.8: a switch for the long press that opens the context menu in Chromium browsers.
- Settings > Lock & Security > Change password: asks for the current password and the new one twice, on the full keyboard, with Show and Hide. The lock screen then opens on letters instead of the number pad. A swipe pattern keeps working.
- Fonts are picked from a preview, and a new font also reaches GTK apps.
- A row that can't be read says so instead of showing the default.
- Power & Battery has one charge limit instead of two: "Stop charging at". While the phone holds the charge on purpose, the row says so.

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
