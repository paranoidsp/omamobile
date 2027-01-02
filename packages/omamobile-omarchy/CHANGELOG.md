# Changelog: lock screen and Omarchy (our patches on Omarchy, on top of upstream's omamobile-omarchy)

What changes for someone using the phone, newest first. A version is what `pacman -Q` shows.

## 0.1.81-1.1 (unreleased)

- From the original project, up to 6c7d1ff9. A notification card at the edge of the lock screen no longer flickers
  without end. Keys typed while the PIN pad is still coming up are kept. An update that died is no longer reported as
  the result of the next one.

## 0.1.78-1.8 (unreleased)

- Nothing to see. The phone's own patches on Omarchy are numbered from 0100 up, so they no longer collide with the
  original project's.

## 0.1.78-1.6 (unreleased)

- What only our test phones use is no longer in this package: unlocking the screen for automatic tests, and the note of
  who asked for a restart. An add-on can bring patches of its own, which only root can put there.

## 0.1.78-1.5 (unreleased)

- The lock screen says "Sleeps when the agent is done" while the phone waits for an agent before it sleeps.

## 0.1.78-1.4 (unreleased)

- Holds what 0.1.68-1.17 brought (the repository's current signing key is fetched first) together with the catch-up below.

## 0.1.78-1.1 (unreleased)

- Catches up with the original omamobile. The clock sets itself on Wi-Fi without a cable. An update that stopped, died
  or was started twice no longer looks fine. Migrations the phone must not run are held also outside an update.

## 0.1.68-1.17 (unreleased)

- A phone that was switched off for months still updates: the update first fetches its repository's current signing key.

## 0.1.68-1.16 (unreleased)

- The "New kernel at the next restart" notice goes away once the phone has restarted.
- Looking for updates right after a restart tries once more while Wi-Fi is still joining. If it still fails, the message
  says whether the phone has no network or a server didn't answer.

## 0.1.68-1.15 (unreleased)

- After a restart, however it was done, the update sheet says "Updated" and no longer offers to restart again.
- The "Setup Wi-Fi" card goes away once the phone is on a network, and "Update available" once that version is installed.
  Before, both stayed on the lock screen until swiped away.
- The log of a good update no longer says that the initramfs may have failed. The line still comes when something did.

## 0.1.68-1.13 (unreleased)

- After an update that was undone, the phone can say so: that it went back to the version before, why, and what to do.

## 0.1.68-1.12 (unreleased)

- The update sheet's update ends well when a release brings new phone patches for the same Omarchy. Before, it stopped
  after installing everything else, and the next restart took the phone back.
- When the update servers can't be reached or are slow, the message says to try again in a few minutes.

## 0.1.68-1.11 (unreleased)

- A restart no longer records the power profile service as failed.

## 0.1.68-1.10 (unreleased)

- The screen turns off after the time you set, and the phone can lock later. A tap wakes it until then and reaches no
  app. Before, the lock screen stayed lit for 10 seconds after the phone locked itself.

## 0.1.68-1.9 (unreleased)

- The audio panel's volume slider on the phone's speaker moves the Media volume, so it stays where you put it.

## 0.1.68-1.8 (unreleased)

- A restart or power off from the phone's menu or a Restart button is noted as asked for by you, so that only restarts nobody asked for count as faults.

## 0.1.68-1.7 (unreleased)

- While Find my phone rings, the lock screen shows one button, Stop. Before, it looked like an alarm, with Dismiss and "Snooze 5 min".

## 0.1.68-1.6 (unreleased)

- On a phone still on Omarchy 4.5, the update no longer says that some phone patches were not applied. The one in question, keeping a reply typed into a popup, is for Omarchy 4.6 only.

## 0.1.68-1.5 (unreleased)

- When memory runs out, the phone closes the app that uses it up, not the browser you left open, and the screen keeps answering. Calls, messages, alarms and the keyboard are left alone.

## 0.1.68-1.4 (unreleased)

- The phone shell no longer writes a detailed log of everything it hears, hundreds of lines a minute. Less processor with the screen off, and less memory on a phone that runs for days.

## 0.1.68-1.3 (unreleased)

- The phone shell no longer crashes now and then right after a start: on Omarchy 4.6 it took its icons through a part of KDE that has that fault. It takes them as it did before; apps are not changed.

## 0.1.68-1.2 (unreleased)

- The update to Omarchy 4.6 keeps the tools that were installed (Claude Code, Codex, gh, Node) working, adds no launchers for agents the phone does not have, and leaves the icons as they were.

## 0.1.68-1.1 (unreleased)

- Rebased onto upstream `omamobile-omarchy` 0.1.68: adds the `20-usb-gadget.network.d/10-omamobile.conf` drop-in (`RequiredForOnline=no`) so an unplugged `usb0` does not block `systemd-timesyncd` over Wi-Fi (0.1.67), and reports a failed update check as `"updates not checked"` / `checked: false` instead of `"0 package(s) to update"` (0.1.68). Keeps the Omarchy 4.6 port and all local patches through `89a9ba87`.
- The lock screen waits longer between tries, five at most, when the on-screen keyboard closes by itself.

## 0.1.66-1.54 (unreleased)

- The lock screen reports its locked state to `logind` (`SetLockedHint`) on lock, unlock, and after the startup stranded-lock check finishes (deferring the initial sync so a shell crash on a locked phone never reports unlocked). Messages (`omatel-agent`) already reads `LockedHint` and hides sender names, message text, and inline replies while locked unless lock-screen details are enabled.

## 0.1.66-1.53 (unreleased)

- `omamobile-update` pins `omarchy`, `omarchy-dev`, and `omamobile-omarchy` to the exact versions tested by the patch trial (`--ignore` during `pacman -Syu`, then `-U` of the cached tried package files; refuses `guard ours` if the device repository changed version after the trial).

## 0.1.66-1.51 (unreleased)

- The lock screen reuses the launcher's single `omamobile-osk-watch` process through `DrawerLinkClient.qml` (falling back after a 15 s grace timer or immediately if the launcher link is unavailable), avoiding a second watcher process while locked or on cold boot.

## 0.1.66-1.50 (unreleased)

- An update whose Omarchy comes from the phone's own repository tries that one, not the older one of another repository.
- The phone can move to Omarchy 4.6.2 or 4.6.3: every change of ours is ported to it, and the version that is installed decides which set is used.
- Swap stays at half the memory. Omarchy 4.6 sets it to all of it on machines up to 16 GB.
- The system log keeps up to 1 GB. Omarchy 4.6 keeps 100 MB, a few days on a phone.
- A phone that hangs still restarts by itself. Omarchy 4.6 switches off what notices the hang.
- No hidden browser runs all day. Omarchy 4.6 starts one at login so that it opens faster.
- The phone keeps its login (SDDM), and what it needs for that now comes with this package. Omarchy 4.6 logs in with greetd.
- Omarchy's changes for a computer are held during an update: its new file manager, extra apps, AI tools and a microphone panel in the bar.

## 0.1.66-1.46 (unreleased)

- Lock screen while charging: the watts too, as "Charging · 1,234 mA · 5.1 W".

## 0.1.66-1.45 (unreleased)

- Settings shows these changes: System information > Version and changes.

## 0.1.66-1.44 (unreleased)

- When one of our changes doesn't fit an Omarchy, only that one is left out, and a notice says which. The lock screen keeps its pattern and number pad. Before, a new series was left out as a whole.
- An update that brings another Omarchy is tried first, before anything is installed. If the lock screen's parts wouldn't fit, the update waits and says so. The same for the updater's own parts and the graphics settings.
- An update that was cut off while the phone's changes were made says so and makes them once more, instead of "Updated".

## 0.1.66-1.43 (unreleased)

- Pasting from the clipboard page tells the keyboard, so that it doesn't correct a word at that moment and take a pasted letter with it (needs keyboard 1.43.1-38).

## 0.1.66-1.41 (unreleased)

- Lock screen on its side: "No new notifications" no longer lies over the line about the fingerprint sensor. It shows only where it fits.

## 0.1.66-1.40 (unreleased)

- After a restart the lock screen comes about 15 seconds sooner: it no longer waits for the modem.

## 0.1.66-1.30 (unreleased)

- Lock screen: the keyboard never lies over the pattern or the number pad, and never folds away while you type the password.

## 0.1.66-1.29 (unreleased)

- Notifications can be answered after their notice has left the screen (used by omamobile-shell 0.2.185-1.53).
- Lock screen: the clock never stands still. It did when the screen was lit without the lock noticing.

## 0.1.66-1.28 (unreleased)

- The "Process crashed" notice goes away by itself, comes once a day per program, and asks before it starts an agent.

## 0.1.66-1.27 (unreleased)

- Lock screen: a tap in the password box, or beside it, always brings the keyboard up.

## 0.1.66-1.25 (unreleased)

- The clipboard page uses the whole width on an upright phone, so more of each entry can be read. The preview beside the list is only there when the phone is held sideways.

## 0.1.66-1.24 (unreleased)

- The lock screen ends a screen recording at once, and shows no pressed key, pattern line or keyboard until it has ended, so that no PIN is in a video.

## 0.1.66-1.23 (unreleased)

- A ringing alarm has two big buttons on the lock screen, Snooze and Dismiss: no need to unlock. The screen stays lit while it rings. With "Hide notification text" on, the alarm's name isn't shown.

## 0.1.66-1.22 (unreleased)

- Settings > Lock & Security > Hide notification text: the lock screen then shows which app has a message, but not the message, and no music titles. Off by default.
- While the phone charges, the lock screen shows how fast, under the date: "Charging · 1,234 mA". A slow cable or charger is seen at once.

## 0.1.66-1.20 (unreleased)

- On the lock screen, "Enter your password once after a restart" no longer runs across the clock.

## 0.1.66-1.17 (unreleased)

- The phone no longer looks for updates by itself while on mobile data or a metered Wi-Fi. After each restart that loaded about 12 MB. Looking for updates by hand still works anywhere.

## 0.1.66-1.15 (unreleased)

- A swipe pattern is still there after a restart. The settings used to turn it off again at every start.
- A password can be changed from Settings. The new one is tried through the lock screen's own check before it counts; if that fails, the old one is put back.
- The update sheet no longer says "Updated", or asks for a restart, when the new kernel could not be checked. It doesn't start an update when it can't take a snapshot first.
- An update from the sheet also brings our newer shell, lock screen and app fixes.

## 0.1.66-1.11 (2026-12-21)

- The lock screen's keyboard also comes up after waking the OnePlus 7T.

## 0.1.66-1.10 (2026-12-21)

- The lock screen's keyboard comes up every time the password field does, not only the first time.

## 0.1.66-1.9 (2026-12-21)

- Updates started from the update sheet are checked after the restart, and undone if the phone isn't healthy.
