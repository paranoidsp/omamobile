# Changelog: phone shell (our patches on upstream's omamobile-shell)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.

## 0.2.229-1.1 (unreleased)

- From the original project, up to 6c7d1ff9. Every lock ends a dictation. A lock closes the mobile network card and
  page. The back arrow stays a moment after a swipe. Long press works in Brave Origin. Slanted and very quick swipes on
  the home screen count. "Open With" fits the phone. The battery widget fits its card on its side. Web apps on one host
  are told apart. A wrapped row of text no longer covers the row above. A backlight that reads off counts as dark only
  when no other screen is lit.

## 0.2.217-1.5 (unreleased)

- Tidying up after the test unlock left the lock screen's patches.

## 0.2.217-1.4 (unreleased)

- The power key no longer freezes an agent in the middle of its work: with sleep on, the phone sleeps once Claude Code or
  the audio button's agent is done or asks you something, after 10 minutes at most. The lock screen says so. Settings >
  Power & Battery > Let agents finish before sleep: off, 10 min, 30 min, until done. Downloads now have the same limit;
  "Until done" waits for them as before. Under 20 % battery nothing is waited for, and "Sleep now" doesn't wait.

## 0.2.217-1.2 (unreleased)

- With everything of 0.2.189-1.63: the lock after a slow start, and the first questions.

## 0.2.217-1.1 (unreleased)

- Catches up with the original omamobile. Power with Volume Up no longer leaves the power key held. Locking ends a
  running dictation and closes the Wi-Fi and Bluetooth pages. The keyboard comes back after a crash. Clocks are right as
  soon as the phone wakes. Turning the phone keeps the home screen's tiles, and the Wi-Fi list stays where you scrolled it.
- A note you are typing in a widget isn't lost by going Home. The voice bar gives up when it heard nothing. The update
  sheet no longer calls a stopped update "Up to date".

## 0.2.189-1.63 (unreleased)

- After a start the phone locks even when the session is slow to come up: it asks for the lock until Hyprland confirms it,
  then makes sure a keyboard runs. Before, a launcher that took over 10 seconds left the phone open. Still only when
  "lock after start" is on, still once: who has unlocked isn't asked again.
- A phone installed encrypted opens its setup questions at the first login even when that login is slow: it tries again
  until they were on the unlocked screen once. Never two of them, and not again once answered or closed. Before, a start
  that took over 5 to 10 seconds was lost without a word.
- Those questions start at the bottom of the window, below the first login's notices.

## 0.2.189-1.62 (unreleased)

- After an update that was undone, the update sheet says so once, on the unlocked screen: why, and what to do. Not at
  night between 03:30 and 08:00.

## 0.2.189-1.61 (unreleased)

- All in one: the round sign's size is a slider now, from 50 to 100 %: Settings > Display > Status bar > "All in one: size".

## 0.2.189-1.60 (unreleased)

- A phone installed encrypted opens its setup by itself at the first login, once: name and email, time zone, Wi-Fi.
  Other phones see nothing new.

## 0.2.189-1.59 (unreleased)

- All in one: the round sign can be smaller, Settings > Display > Status bar > "All in one: size" (full, 90, 80 or 70 %).
- All in one: the round sign is at the far right, the percentage and the watts left of it, centred over each other.

## 0.2.189-1.57 (unreleased)

- All in one: Wi-Fi, mobile network and battery as one round sign at the top right, with the percentage and the watts beside
  it. The ring around it is the battery level, red when low; a bolt before the percentage means charging. Tap the ring for
  Wi-Fi and mobile data, tap the figures for the battery. Choose it under Settings > Display > Status bar > "Wi-Fi, mobile
  and battery": two icons (as before), one sign, or all in one. The switch "One sign for Wi-Fi and mobile" is now this
  choice; if you had it on, you still have one sign.

## 0.2.189-1.56 (unreleased)

- Stay awake ends by itself: a tap on its tile is on for 1 hour (Settings > Power & Battery > "Stay awake ends after":
  30 min, 1 hour, 4 hours, or until you turn it off). The tile and the status bar show the time left. On the cable the time
  stands still.
- The battery history can say why the phone did not sleep also while the screen is off and not yet locked.

## 0.2.189-1.54 (unreleased)

- Battery: choose 6 h, 12 h, 24 h, 3 days or 7 days; a month and a year are gone. The phone remembers your choice.
- Battery: everything below the graph is for the stretch you choose on it, the measured watts too: idle, average, by state, and
  the best and worst hour. They were always those since the last charge. Needs battery stats 0.7.2; with older ones the watts
  are left out.

## 0.2.189-1.52 (unreleased)

- Settings > Display > Status bar > "One sign for Wi-Fi and mobile" (off by default): the Wi-Fi sign with the mobile signal as
  four dots under it, in place of the two signs. A cross says there is no mobile network, also while Wi-Fi is fine; "4G" shows
  only while mobile data carries the internet. A tap opens one card with both, each with its switch.

## 0.2.189-1.50 (unreleased)

- Audio button: the pill at the edge is wider and easier to hit: 28 instead of 18, and a finger just beside it counts too.
- Audio button: the conversation lasts an hour after the last use, as meant. It ended after ten minutes, since even a new
  one counted as nearly "long". An update of the shell no longer ends it either.

## 0.2.189-1.48 (unreleased)

- With "Lock after" set later than the screen turning off, the power button or a double tap wakes the phone without a
  password until it locks.

## 0.2.189-1.46 (unreleased)

- Audio button: a long speech is sent by itself. It stayed in the agent's line, and everything said after it waited for good.
- Audio button: what is said while the agent works is shown in the panel and goes in as one message, not one by one.
- Audio button: one button to talk. The round one at the edge goes away while the panel is open.

## 0.2.189-1.44 (unreleased)

- Spoken feedback is filed to the repository the phone is set up for (`/etc/omamobile/feedback.conf`). A phone with none
  says so and sends nothing.

## 0.2.189-1.42 (unreleased)

- The picture is there about twice as fast after the power key. The display is switched on as the key goes down (with
  omamobile-device-sm8150-oneplus 0.13.24), and it fades in over 0.1 s instead of 0.24 s. Double tap to wake and the wake
  from sleep switch the display on first too.

## 0.2.189-1.40

- The audio button is off until you switch it on: Settings > System > Screen agent > Audio button. Without it a tap on
  the bubble opens the voice popup, as before.

## 0.2.189-1.39 (unreleased)

- Apps open faster: the processor runs at full speed for the two seconds of a start (with
  omamobile-device-sm8150-oneplus 0.13.16), and a first start reads ahead the parts of the app that were used last time,
  now for every app and not only for Files.
- The Battery saver tile takes effect sooner: its parts change at once instead of one after the other. The pull-down
  reads the state of all tiles at once too.

## 0.2.189-1.36 (unreleased)

- The audio button: tap it, speak, tap again, and the words go to one Claude session, shown over the lower half of the
  screen or as a full window.
- Back always ends a full screen, a browser's own too. A pull from the top edge opens quick settings over a full screen;
  the Keyboard tile stands in their first row, and a keyboard asked for there stays.
- The buttons in the voice popup and the battery pages are at least 56 px high.

## 0.2.189-1.35 (unreleased)

- The volume keys show one slim upright slider for one sound: the call's in a call, the ringtone's while a call rings,
  otherwise what plays. It keeps to that sound until it has gone, goes the way of the keys and never back. Above it a
  button for ring, vibrate and silent, below it one that opens all volumes as a list. Needs omamobile-volume 0.1.13;
  with an older one the keys have Omarchy's bar.
- The volume slider in the pull-down moves the call's own volume during a call.

## 0.2.189-1.28 (unreleased)

- A volume key shows a box beside the keys: the volume it changes, the sound mode, and a button that opens the rest (media,
  ringtone and notifications, alarms, calls, the sound mode and the way to Sound settings). In a call the call comes first.
  It goes after 3 seconds or at a touch beside it, and works on the lock screen.
- A phone without a slider for it has ring, vibrate and silent in the box at the first press.
- Silent means the same everywhere: the Sound mode tile now turns Do not disturb on with silent and off with ring and
  vibrate, as the alert slider always did.

## 0.2.189-1.25 (unreleased)

- A work session from the screen agent starts in the home folder of your computer; set "workDir" in
  ~/.config/omamobile/bubble.json for another one.

## 0.2.189-1.24 (unreleased)

- The screen agent has no built-in computer for work requests any more. Set "workHost" (the computer's ssh name) in
  ~/.config/omamobile/bubble.json; without it a work request says so, and feedback needs gh signed in on the phone.

## 0.2.189-1.22 (unreleased)

- The first press of a volume key shows the bar at once.

## 0.2.189-1.21 (unreleased)

- While a call rings, a press of a volume key silences the ringtone and the vibration. The call goes on ringing.

## 0.2.189-1.20 (unreleased)

- The pull-down's volume slider stays where you put it: on the phone's speaker it moves the volume that is playing
  (with omamobile-volume 0.1.7). With earphones it moves them as before.

## 0.2.189-1.19

- The volume keys answer at once: quick presses and a held key each count (with omamobile-volume 0.1.4).

## 0.2.189-1.18

- A swipe up on the small bar at the foot of the pull-down now closes it (it only took a tap).
- In battery saver the text cursor stays solid: in the browser and many apps it redrew the screen several times a second for as long as a box was open.

## 0.2.189-1.16

- No read-ahead for an app where it does not help: Chromium, or any app that loads more than 256 MB.
- After the keyboard's Hide key, a tap on the launcher's search, the Wi-Fi password or a reply field brings it back.

## 0.2.189-1.13 (unreleased)

- Read-ahead at app start now also covers an app closed again within ten seconds (Chromium had no list). Measured faster on a phone so far: Files only.

## 0.2.189-1.12 (unreleased)

- The OnePlus 7 and 7T no longer show a charger wattage in the pull-down: their charger's reading is not a current and was far too low. The battery's own watts stay.

## 0.2.189-1.11 (unreleased)

- Apps open sooner from cold: what an app loaded last time is read ahead as it starts. On a OnePlus 7 from cold, Files opened in 3.1 s instead of 4.0 s. The lists stay on the phone and name program files only; nothing is read ahead in battery saver.

## 0.2.189-1.10 (unreleased)

- Find my phone: a volume key no longer ends the ringing. It rings until Stop is pressed.

## 0.2.189-1.9 (unreleased)

- Each volume key press is noted in the system log.

## 0.2.189-1.8 (unreleased)

- The notices of a Wi-Fi login page are two short lines that fit the banner; a tap on one opens Network details.

## 0.2.189-1.7 (unreleased)

- Hold the Wi-Fi or the mobile data tile to see Network details (addresses, DNS, signal). The arrow on the Wi-Fi tile still opens the list of networks. The system monitor's Network part has a Details link to the same page. Needs Settings 0.2.0-74 or newer.
- With a DNS server chosen, a Wi-Fi login page can open: until you are logged in, that Wi-Fi's own name server is asked for the login page only, and a notice says so. Needs Settings 0.2.0-73 or newer.

## 0.2.189-1.6 (unreleased)

- Spinners and the recording dot move a few times a second instead of at every picture, so they use less battery while they show.

## 0.2.189-1.5 (unreleased)

- When memory runs out, the keyboard is closed last, so it is there to type with.

## 0.2.189-1.3 (unreleased)

- The program for the screen at the ear sleeps between calls (before, it woke five times a second and used battery). In a call the proximity sensor wakes it.

## 0.2.189-1.2 (unreleased)

- In a call at the ear the screen and touch go off and come back when the phone leaves it (not yet tried in a call).
- A Bluetooth button on the in-call card while a connected headset can take the call.

## 0.2.189-1.1 (unreleased)

- Rebased onto upstream `omamobile-shell` 0.2.189: update sheet shows `"Couldn't check for updates"` when `checked: false` (0.2.186); Mobile data tile reports `"Connecting"` or `"No APN"` without an active bearer (0.2.187); weather widget shows reading age from 40 min and hides readings past 3 h or for another place (0.2.188); Mobile network page distinguishes failed status reads from missing modem software and retries every 3 s (0.2.189). Keeps the ModemManager tile path and all local changes through `1bdc8f01`.
- With the voice button out, a swipe from the side over it goes Back instead of moving the button.
- Chromium is read into memory in the background when the launcher starts it, only with 1 GiB or more free.

## 0.2.185-1.87 (unreleased)

- Back goes to an open Omarchy menu, picker or password prompt (`omarchy-polkit`, `pinentry`, `askpass`, `gcr-prompter`, `walker`, etc.) before closing an underlying shell page or the app list; the on-screen keyboard still dismisses first.
- Over a fullscreen video, a first Back swipe while a foreign menu or password prompt is open sends Back to the prompt immediately instead of pausing for a second swipe.
- Opening recent apps (`omamobile.switcher`) is blocked from the home pill, dock swipe and IPC `open()` while a foreign password prompt or in-shell Wi-Fi password / Bluetooth PIN/passkey sheet is active.
- Also map Back's over-sheet edge strips above `omarchy-keyboard-panel`.

## 0.2.185-1.85 (unreleased)

- Raise the `oskWatchGrace` startup delay from 5 s to 15 s in the fingerprint and keyboard plugins so cold boots that load the launcher around 8 s after `quickshell` starts do not spawn duplicate `omamobile-osk-watch` processes.

## 0.2.185-1.84 (unreleased)

- Keep user and system Flatpak export directories in `XDG_DATA_DIRS` from session start (`environment.d/50-omamobile-flatpak.conf`) and pre-create both `exports/share/applications` folders (`tmpfiles.d`, `user-tmpfiles.d`, `omamobile-setup-user`) so Quickshell's `DesktopEntries` watches them from startup and store apps appear and disappear immediately without a new login.

## 0.2.185-1.83 (unreleased)

- Check the `omamobile-sleep` toggle file and backlight `bl_power` directly in bash in `omamobile-sleepd` instead of forking `omarchy-toggle-enabled` and a subshell on every poll, and lengthen the idle poll to 60 s (`OMAMOBILE_SLEEP_OFF_POLL`) when auto-sleep is disabled while still waking immediately on `USR1`/`USR2`.

## 0.2.185-1.82 (unreleased)

- Wait 5 s for the launcher's shared link before starting a fallback `omamobile-osk-watch` in the fingerprint and keyboard plugins (falling back immediately if the link fails to load), preventing a duplicate watcher process at shell startup.

## 0.2.185-1.81 (unreleased)

- Combined release: includes the Omarchy 4.6 fixes (`0.2.185-1.80`) and the quiet-sleep and polling fixes.
- Reduced idle polling while dark-awake (`omamobile-cell-watch` and screenrecord idle fallback timer at 60 s) and combined duplicate `nmcli` calls in `tile-state.sh`.
- Share the launcher's single `omamobile-osk-watch` process across plugins instead of spawning duplicates.
- Create the screenrecord state directory before `Bar.qml`'s `FileView` watches it (and via `user-tmpfiles.d`), so the first recording indicator appears immediately.

## 0.2.185-1.80 (unreleased)

- A new phone gets the right screen scale on Omarchy 4.6 too, whose settings file no longer has a line for it.
- Omarchy's own dock is off, as the phone has one. Omarchy 4.6 would show it on every empty screen.
- A swipe up from the bottom no longer closes the Wi-Fi or Bluetooth page while a password is typed or a device is being paired.

## 0.2.185-1.73 (unreleased)

- Stay awake's page: a tap on "30 more minutes" also counts when the page has only just opened. Before, right after the phone or its screen program had started, that first tap could be lost.
- Stay awake's page no longer says 31 minutes for a few seconds when you choose 30.

## 0.2.185-1.72 (unreleased)

- The Hotspot tile uses the name and password saved in Settings.
- After an unlock with an app open the keyboard no longer covers the strip with the pill.

## 0.2.185-1.71 (unreleased)

- The Night light tile uses the warmth and dimming chosen in Settings > Display > Night light.
- Stay awake shows in the status bar: how long it still lasts when you gave it an end (hold its tile), else only the cup. A tap there gives 30 minutes more, no end, off, or sleep now.
- Stay awake with an end also ends after a restart of the phone. Before, it stayed on for good.
- The Night light tile stays on while the screen is still darkened, as after switching off in Omarchy's menu; a tap takes that away too.
- Notification history: pull down and tap "History" to read notifications of the last 24 hours again, also the ones you swiped away or cleared, by accident too. Sign-in codes are not kept. "Clear history" deletes it for good. Settings > Sound & Haptics > Notifications: 24 hours, 3 or 7 days, or off, which deletes it.
- Settings > Display > Status bar: the battery as a circle with the level, the watts and a charging sign inside, each if you want it; 24 or 12 hours; and which signs are shown. The look stays as it was until you change it.
- Tile "Reading": a program `reading-mode` (not in this package; without it the tile says "Not installed") is switched on and off with a tap. Its offline kind, with airplane mode, is only on the page behind the chevron.
- Tile "Sleep on power": whether the power key, and 30 s dark and locked, puts the phone to sleep. "Sleep now" is still one sleep.
- The Dictation tile stays usable where voice typing is only started on demand.
- Airplane mode off no longer switches Wi-Fi and Bluetooth on when both were off before.
- The battery saver keeps its slower processor when the cable goes out and in again within three seconds.
- Recent apps: a card has the shape of its window. Beside the keyboard a window is shorter, and its picture stood small in a tall card with empty room around it; the pictures are also taken again when the keyboard goes.
- Home screen: icons and widgets stay as they are when you come home. The page was laid out for the app's screen first and then again, so icons changed size and loaded anew each time.
- Settings > System > Keyboard > "Codes from messages" can be switched off. Before, the switch was refused.
- A keyboard sign at the right end of the strip with the pill, over an app: a tap brings the on-screen keyboard back or hides it. Also in a terminal, which never asks for it again.
- Airplane mode, and reading mode without a connection, let Tailscale wait too. It comes back with the radios.

## 0.2.185-1.70 (unreleased)

- The update sheet says when some phone patches were left out, and that the lock screen is complete.

## 0.2.185-1.69 (unreleased)

- Voice typing tells the keyboard before it writes, so that a correction at that moment no longer takes a letter of what you said (needs keyboard 1.43.1-38).

## 0.2.185-1.68 (unreleased)

- Quick settings: a tile's name is no longer cut at a large font size ("Blu…"). It takes two lines, and a long word gets a little smaller. The same goes for the tiles while you arrange them and for the heading of the notifications.

## 0.2.185-1.67 (unreleased)

- The battery saver also goes on above its level when the phone finds the battery weaker than shown (OnePlus 7 and 7T). Switched off by hand after that, it stays off until the phone was on the cable; the notice still comes. That notice stays until you swipe it away or tap "Turn saver off".

## 0.2.185-1.66 (unreleased)

- Battery saver: apps no longer wait while the screen is off, unless you switch that on (Settings > Power & Battery > Battery saver). With it on, chat messages in web apps arrive late, only when the screen lights.
- Battery saver: animations go off with it whoever starts it, and come back when it ends. Before, they could stay off for good; Settings > Display > Animations switches them on again.
- Back closes the share sheet.
- Receive from your devices, a new switch in Settings (System, Sharing), off at first. Files that your own devices send with Tailscale go to Downloads, with a notification that opens them. A text comes as a notification with Copy, and is not saved. Nothing opens by itself, and the lock screen shows neither names nor text. What doesn't fit waits until there is room. Files are loaded on mobile data too.

## 0.2.185-1.64 (unreleased)

- Back closes an open folder on the home screen, and leaves edit mode and a second page. Before, the home screen took Omarchy's hidden dock and the floating voice button for something open over it and left Back alone.

## 0.2.185-1.63 (unreleased)

- App drawer: letters at the right edge. Touch one or slide along them, and the list jumps there. Only letters that have apps are shown, # is for the rest. They appear from 20 apps on, and not while you search.
- Home screen: folders. Hold an app and drop it on the middle of another, in one movement. A tap opens the folder; in it, hold an app to move it or drag it out to the page, and tap the name to change it. With one app left, the folder is that app again. Each change can be undone for five seconds. On its side the phone opens folders but doesn't change them.
- Home screen: before the first folder is saved, the layout is kept as `home.json.before-folders`. An older shell doesn't know folders and drops them from what it saves; the apps stay installed.
- Home screen: with a full disk, a layout file this version can't read in full is no longer replaced without a copy. If the file disappears while the shell runs, the home screen keeps its layout instead of starting over with the default one.
- `omamobile-home add-folder NAME APP...` adds a folder to the home screen and changes nothing else on it. `--google` makes one of the Google apps that are installed; with `--move` those standing on a page go into it, one Undo for all, and the layout is kept as `home.json.before-move` first.
- Apps open about a tenth of a second sooner.
- Status bar: under the battery's percentage stands its power. −1.9W: the phone takes that out of the battery. +7.4W: that much really goes into it.
- Status bar: the network's speed, down over up, while more than 5 kB a second pass. Not during a call, a recording or a timer, which need the room.
- Quick settings: both below the clock, on the cable also what the charger gives. Settings > Display > Status bar switches the two in the bar off.
- Battery saver does more than slow the processor: brightness up to 40 %, the dark theme, no animations; automatic updates, indexing and the weather pause.
- With it on, apps wait while the screen is off and locked, and go on when it lights: messages in web apps arrive then. Never waiting: calls, texts, alarms, the terminal and what runs in it, remote access, maps and music. While sound plays, the microphone, location or a download runs, or on the cable, no app waits.
- It goes on by itself at 20 % and says so, with "Turn off" in the notice; off again at 80 % on the cable. Switched on by hand, it stays until you switch it off. Off puts everything back as it was, but what you changed meanwhile stays. The pull-down says when it's on. Settings > Power & Battery > Battery saver has the level and the parts.

## 0.2.185-1.61 (unreleased)

- Voice agent, off by default (`{"on": true}` in `~/.config/omamobile/voice-agent.json`): ask by the voice button and read the answer in the voice bar as it comes; a tap or a new sentence cuts it off. A sentence no rule on the phone knows goes to Claude only after a tap on "Ask Claude"; with asking Claude switched off on this phone nothing is sent. Anything that reaches others or opens something waits for a tap. On a locked phone it only sets timers, alarms, volume, sound mode, brightness and night light.
- Timers by voice: set one, stop it, ask what is left. It is the one timer of quick settings, so a new one takes the place of the running one.
- "Directions to ..." opens the place in Maps, after a tap.
- Quick settings slides down without stuttering, from the second opening on.
- Turning Wi-Fi, mobile data or Bluetooth off by voice waits for a tap.
- Searches in the background by voice, off by default: each one needs a tap, reads the web and nothing else, stops after ten minutes, at most ten a day.

## 0.2.185-1.53 (unreleased)

- Notifications in the pull-down are grouped by app: the newest on top, a tap shows the others, "Clear these" takes them all. The list keeps a day.
- A message can be answered from the list after its notice has gone (Reply). If the app that sent it has ended, nothing is sent, the panel says so and keeps your text.
- Voice input: what you say is delivered once, and not at all after you cancel.
- The Do not disturb tile and card say what alarms do in the sound mode the phone is in: Do not disturb no longer changes that.
- Auto-rotate, a quick settings tile (it was Rotation lock and did nothing on our phones). On, the screen turns with the phone. Off, it stays upright; held on its side, the phone shows a small button at the edge that turns it once. The lock screen is always upright. It starts switched off. Without omamobile-autorotate the tile says "Not installed" and can't be tapped.

## 0.2.185-1.51 (unreleased)

- Batteries, a widget for the home screen: the phone's battery and that of connected Bluetooth devices.
- Bluetooth panel: AirPods, OnePlus and OPPO earphones show left, right and case (with omamobile-earphones 0.1.0). Not tried with real earphones yet.
- Sleep now: if the phone can't sleep, the reason shows with Do not disturb on too.

## 0.2.185-1.50 (unreleased)

- Battery page: below the idle number stands how long a full battery lasts, idle and at your average (with battery recorder 0.6.1).
- Battery page: each part in the list says whether its number is measured, our estimate or the maker's figure.
- If you say "feedback" and the phone is locked before the words are ready, Claude Code no longer opens behind the lock. The words are kept, and a notice says so.

## 0.2.185-1.49 (unreleased)

- Battery page: how many watts the phone takes. On top: idle, on average since the last charge, and now. Below: with the screen on, off or asleep, and for how long; a line over the days, where a tap shows that day and the release it ran; how long a full battery would last at the idle draw; the best and the worst idle hour. All of it measured at the battery, time on the cable left out; it says so when there isn't enough yet. It needs omamobile-battery-stats 0.6.
- A green sign after the clock while an app uses the microphone or a camera, also over a fullscreen app and on the lock screen. A tap in the bar says which app.
- Say "feedback" to the voice button on the home screen and Claude Code opens with your words and the feedback skill. In an app the words are typed as always, and a button offers it.
- Sleep now, a quick settings tile (add it with Edit) and in the menu of the held power key. It locks the phone and lets it sleep until you wake it; if it can't, it says why. There on the OnePlus 7; on the 7T it is off until you switch it on in Settings > Power & Battery (omamobile-settings 0.2.0-53). Where it is on, it takes the place of Suspend, which skips the phone's own checks.
- With sleep switched on, a download or an alarm within two minutes keeps the phone awake.
- An alarm lights the screen of a phone that was asleep.

## 0.2.185-1.45 (unreleased)

- History: how often each app woke the phone, by day, week and month, with a total of the apps shown.
- History: an app that is known under two names, such as Chromium, is one row. An average per day counts only the days that were recorded; before, it could be too low.

## 0.2.185-1.42 (unreleased)

- Going home and back into an app no longer holds everything up for about a third of a second.
- The app follows your finger: it shrinks as you swipe up from the pill, and slides with the next app beside it as you slide sideways. Let go early and it springs back. A quick flick changes apps at once; a slow slide does so past two fifths of the screen, as on Android.
- A slow, small pull on the pill or the search bar no longer leaves the microphone on: it counted as a hold and started voice input. Moving the finger right after takes it back.

## 0.2.185-1.37 (unreleased)

- New tab in the system monitor: History. How long the screen was on, what the battery and the data went to, over a day, a week or a month, and by app. A tap on a bar shows that hour or day, a tap on an app opens its own page. Below: sleep, temperatures, signal and storage. It needs omamobile-battery-stats 0.5; screen time by app is counted from then on.
- New tile: Timer. Add it in the quick settings, choose 1 to 60 minutes, and it rings like an alarm, also when the phone sleeps. The time left stands in the top bar while it runs. The page says when it won't ring because the phone is on silent.
- Share: send to one of your own computers is back. It works without giving Tailscale's settings to the phone's user; only one of your own machines can be chosen, and nothing is sent while the phone is locked.
- Share your Wi-Fi: tap the connected network on the Wi-Fi page and let a guest scan the code. It goes away when the phone locks, when the screen turns off, and after two minutes.
- Share: "Copy text" from a picture no longer hangs when the phone is busy.

## 0.2.185-1.34 (unreleased)

- The keyboard goes away when you swipe home from an app that keeps its text field, such as the terminal. Before, it stayed up on the home screen and pushed the icons up. Back in the app, it is there again.
- The slide along the pill counts every open app, also two that share a screen. Before, the second of them was skipped.

## 0.2.185-1.30 (unreleased)

- Slide sideways along the pill at the bottom to change apps: to the right the app you used before, again for the one before that, to the left forward again. On the home screen a slide to the right on the search bar opens the last app.
- Swipe down anywhere on the home screen for the notifications and quick settings. A widget that scrolls keeps its own swipe.
- A short vibration says when a gesture takes hold: changing apps, recent apps, and the notifications from the home screen. The back gesture already had it.

## 0.2.185-1.26 (unreleased)

- LocalSend and other Flutter apps no longer open as a black window. It counts after a restart.
- New: when a Wi-Fi needs a login (hotel, train, café), a notice says so, and a tap opens the login page. Before, the page never appeared while mobile data was on, and some networks hid it because of Tailscale. During the login, mobile data and Tailscale's name service are off; both come back by themselves, also after a failed try or a restart, unless you turned mobile data off yourself. The notice also opens the login page from the notification list; an old one, tapped when the Wi-Fi already works, changes nothing.

## 0.2.185-1.24 (unreleased)

- Quick settings: a second tap on flashlight, rotation lock, location or NFC right after the first counts. Before, it was ignored while the first was still being carried out.
- Wi-Fi and Bluetooth pages: a touch beside the box keeps the password, code or name you typed. Before, it closed the box and the text was gone. Cancel and Back still close it.
- New: Share. On the notice of a screenshot, on each entry of the clipboard page, and in "Open with" of a photo, a video, a PDF or a text file: copy the picture to paste it in a chat, send it to one of your own computers (Tailscale) if Tailscale lets your user send files, or to a device nearby (LocalSend). Nothing is sent before you tap a receiver.
- Share on a photo or a screenshot can also copy the text in it, and read a QR code. Both happen on the phone. A code is shown first, with the name of the site its link leads to; it opens only when you tap Open link.
- Location and camera details are removed from photos and videos you share, except for your own devices. The original stays as it is.
- A sign-in code that comes by SMS is offered to the keyboard for 3 minutes; it shows once the keyboard can show it. Off: Settings > System > Keyboard > Codes from messages.
- New widget for the home screen: Agent limits. It shows how much of the 5-hour and weekly limits of Claude Code and Codex is used, and when they start over, for the ones you are signed in to on the phone. It is off until you add it and turn it on. Old numbers show their age. The numbers and the look come from Omarchy's Agents panel.

## 0.2.185-1.20 (unreleased)

- Screen recording: a red chip with the time in the status bar while it records; a tap on it stops. Record the whole screen or an area you draw, with the phone's sound, your voice, both or none.
- A recording now ends by itself, and is kept, when the screen goes off, when the phone is locked, after 30 minutes, at 2 GB, or when less than 1 GB is free. Before, a forgotten one ran until the storage was full.
- The PIN you type on the lock screen is never in a recording: the lock ends it, and shows no pressed key until it has ended. A recording that ends late loses its last seconds.
- Over a full-screen app, which hides the status bar, a small red dot at the top right says that the screen is recorded.
- A tile in quick settings does what the tap says, also right after opening. Before, a tap in the first moment could be undone, and the next one did nothing.
- The Tailscale tile shows "Turning off…" and "Connecting…" long enough to read. Once it is on again, the old "Tailscale is off" notices go.
- The battery page keeps asking for data use and wake-ups per app when one try fails. Before, it said "not measured" until the page was opened again.
- Recent apps give the memory of old pictures back: about 40 MB with ten windows.

## 0.2.185-1.17 (unreleased)

- The clock in the status bar, on the home screen and in quick settings is right at once after sleep. Before, it could show the old time for up to a minute.
- A volume key snoozes a ringing alarm, also on the locked phone.
- An app from the app store opens from Settings > Apps right after its install, before the next login.
- Switching the sound mode says what alarms do then: "Vibrate, alarms ring", "Silent, no alarms". Do not disturb says it too, also on its tile.

## 0.2.185-1.15 (unreleased)

- The back gesture goes back a page in the browser and in web apps. Before, it did nothing there. In a full-screen video the first swipe shows the arrow, and a second one within 3 seconds leaves the video.
- The back gesture closes quick settings, recent apps and the app list. Before, a swipe from the edge did nothing there, or went to the home screen.
- Recent apps: the app used last comes first, so the one before is always the next card. They open sooner, and a swipe glides to a card in one move.
- Recent apps opened while the keyboard is up no longer show empty cards.
- The app list no longer jumps back half open when something else opens or closes it while a finger is still on it.
- A swipe up from the bottom edge closes the Wi-Fi, Bluetooth, mobile network, system monitor, battery and update pages. Before, it did nothing, or opened recent apps over them.
- A swipe up on the notifications in the shade closes the shade.
- Battery page, new list "Data": how much each app sent and received, over Wi-Fi and mobile, the biggest first. Tap an app for its hours (days over a month, months over a year).
- Battery page, "Wake-ups": which apps woke the processor while the screen was off, with their hours, above what woke the phone from sleep.
- Both need battery stats 0.4. What wasn't measured says so; it doesn't show as zero.
- New tile in quick settings: Tailscale. Tap it to connect or disconnect; the arrow or a long press shows this phone's name, which of your devices are online, and the exit node (none unless you choose one). It never signs you in or out. While it is off, your other devices can't reach the phone, and it says so. Add it with the pencil in quick settings.
- A Wi-Fi that is connected but has no internet shows a warning mark on its bars in the status bar, also while mobile data carries on. The Wi-Fi list says "Connected, no internet", or "Connected, asks to sign in" for a hotel or train network.
- The Wi-Fi bars don't flicker any more when the signal is right between two steps.

## 0.2.185-1.11 (unreleased)

- Battery page: time to full and time left use what the phone has learned from its own charges and use (with battery stats 0.3).
- Battery page: a tap inside a chosen stretch shows everything again.

## 0.2.185-1.8 (unreleased)

- Android apps always fill the screen, also with a second one open. Before, the app was then drawn in the top half. Tapping an Android app opens it even while Android's own home screen is open.
- Airplane mode now also turns off the mobile radio on the OnePlus 7 and 7T. Before, the tile said "on" while calls, texts and data went on. During a call it can't be turned on. Wi-Fi or Bluetooth can be turned on again while it is on.

## 0.2.185-1.6 (unreleased)

- New: a Battery page. It shows the level over the last 24 hours, 7 days, 30 days or the year, how long the battery will last (or, on the charger, when it is full or at your charge limit), and what used the power. Tap or drag on the graph to see just that stretch. Open it from the app list ("Battery"), by tapping the battery in quick settings, or in the system monitor.
- The system monitor no longer says "Discharging" on the charger.

## 0.2.185-1.5 (unreleased)

- With mobile data switched off, the status bar shows only the signal bars. "LTE" appears when mobile data is on.
- After Settings' Change password, the lock and the password prompts open on letters.
- The phone goes back to sleep sooner after a background job woke it.
- It doesn't fall asleep during an update, in the pause between two songs, or within 30 seconds of a remote (SSH) connection.
- Based on omamobile-shell 0.2.185: 1Password fits the screen, and a long press can open the context menu in Chromium browsers.
- The bubble no longer sits on the edge of rows and switches: left alone, it shrinks to a thin pill at the edge of the screen. Tap or drag it as before. Settings > System > Tuck the bubble into the edge turns this off.
- Tapping an app's icon twice while it starts no longer starts it twice.
- Less work in the background: the check that the on-screen keyboard is running no longer looks every second, which used battery with the screen off.
- Battery stats name the app: what an app started from the home screen uses is listed under its own name, not as "gtk-launch".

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
