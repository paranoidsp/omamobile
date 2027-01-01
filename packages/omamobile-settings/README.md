<!-- SPDX-License-Identifier: MIT -->
# Native Settings foundation

A native Qt Quick application with mobile navigation, search, a live Omarchy
palette and a read-only About page. It shows the model, operating system, kernel,
architecture, memory, root-filesystem capacity and installed package versions.
Unknown values remain unavailable. It opens from the desktop launcher.

This package contains the read-only foundation and one settings page, Display
(brightness and, where the monitor lists more than one, the refresh rate; the
refresh rate changes the running session only: turning the phone makes
auto-rotate apply the monitor's preferred mode again, and a session restart or a
reload of Hyprland's config does too). The page runs
`backends/display.sh` through a fixed-argument runner, with no shell string.
A second page, Battery, sets the charge limit: a "Limit charging" switch turns
it on or off (off is 100 %), and a slider picks where charging stops, from 50
to 100 % in steps of 5, applied when it is let go (dragging it to 100 turns the
limit off; turning it back on starts from 80 %). It does this only
on a phone whose device package declares one in
`/usr/share/omamobile/charge-limit.conf` (a line `supply=NAME`;
omamobile-device-husky ships it for `max77759-charger`) and only while that
supply has `charge_control_end_threshold`. A phone whose own
command keeps the limit names it there instead (`command=/usr/bin/NAME`;
omamobile-device-sm8150-oneplus). Everywhere else the Battery row is
hidden (the catalog row's `"requires": "charge"`: Settings runs
`backends/charge.sh get` at start and shows the row only on
`{"available":true}`), and the backend and the helper write nothing. The row
appears only if the charger was there when Settings started: a charger that
shows up later needs Settings to be started again. The page
runs `backends/charge.sh`, which starts `omamobile-charge-limit@N.service`; the
polkit rule `50-omamobile-charge-limit.rules` lets the active local user start
those eleven instances only (50 to 100 in steps of 5). The service runs `libexec/charge-limit` as root,
which checks the declaration, writes the charger (start threshold 0, then the
end threshold) and only then saves the value to `/etc/omamobile/charge-limit`.
The device package that declares the limit also ships the udev rule and
`omamobile-charge-limit-apply.service`, which run the same helper without an
argument when the charger appears, to apply the saved value at boot. The
Pixel 9a's limit (`omamobile-device-tegu`, from `/etc/omamobile/charge-limit`
by its own script) is not declared, so Settings leaves it alone. On husky the
row stays hidden today: omamobile-device-husky blacklists `max77759_charger`
(`omamobile-max77759.conf`), so there is no `max77759-charger` power supply
until that blacklist is lifted on a kernel with
omamobile/linux-omamobile#266. omamobile-device-cheetah declares
`max77759-charger` too (0.1.63): the Pixel 7 Pro loads the charger at boot,
so its row appears on the first kernel release with #266.

A third page, Accessibility, sets the font size (9 to 18 px) and turns animations on or off, each through
Omarchy's own command: `omarchy-display-text-size` (the shell's font base-size, GTK's text-scaling-factor and the
terminals' font size) and `omarchy-hyprland-toggle no-animations` (also blur and shadows; Hyprland reloads). The page
runs `backends/accessibility.sh`, which reads the size back from `~/.config/omarchy/shell.toml` and the animations from
the running Hyprland, and puts the flag back when Hyprland didn't take it (with no running Hyprland it keeps the flag for the next start and says so). A control whose command is missing isn't shown.

The font size (`accessibility.text_size`, Display > Text) takes 9 to 20, as Omarchy's command does; the plus button stops at
18, because at 20 the names on the Wi-Fi and Bluetooth tiles no longer fit on a phone. The terminal follows it, or has its own size
(`accessibility.terminal_size`, `same` or 7 to 20 pt in half points). A size in `~/.config/foot/foot.ini` that isn't what
the font size gives counts as the terminal's own, also when it was written there by hand: changing the font size then puts the file back
as it was. foot reads its file only when it starts, so open windows keep their size.
What takes the font size: the shell (home, bar, quick settings, lock), Settings, GTK apps and, at once, Chromium and its web
apps with their pages. Not when a `--force-device-scale-factor` is in their flags file, which `omamobile-browser-setup`
writes on phones.

In a settings fragment `keywords` holds more words the search finds a setting by, `step_max` where the plus button stops
before `max`, and `preview = "text"` or `"terminal"` adds a line at the chosen size.
A Services page shows what runs behind Wi-Fi, Bluetooth, sound and cellular: one line that sums it up, then
each service with its state. One that crashed, or is enabled and not running, gets a "Start again" button; for the
modem's software, which starts once per boot, the page says to restart the phone. A service that isn't installed isn't
listed, and one that is switched off reads "Off". The page runs `backends/services.sh`, which only ever starts a service
that is down (after `reset-failed`, so one that crashed too often isn't refused), waits a second and reads it again. The
polkit rule `50-omamobile-settings-services.rules` lets the active local user in `wheel` start and reset-failed four
system units and nothing else: no stop, no restart. Sound is the user's own systemd and needs no rule.

Omarchy's existing tools continue to provide the other settings changes. Network, wallpaper, app management and
recording controls are separate future contributions with their own runtime
contracts and tests; this catalog does not offer those routes.

Back (Escape, which the phone shell's edge swipe sends, and the Back button)
goes up one page, and at the search results leaves the search. A setting's own page shows its path (page, section),
each part a way there with the setting marked; found by searching, one Back goes to that page and the next to the
results. A page of its own under a category sets `trail` in `JournalView.qml` to show one too. At the top level Escape shows the home
screen through the shell's `omamobile-home` and Settings stays open; it used to
close the app. Without that command nothing happens.

The About page shows the device facts in two columns (the kernel version on a
line of its own), a Credits row, a Disclaimer row and a one-line note. The
Disclaimer page (`app/DisclaimerPage.qml`) states the project's status, that
support differs per phone (docs/DEVICES.md), what installing erases, and the MIT
licence's no-warranty line; each part restates LICENSE, README.md,
docs/INSTALL.md or docs/DEVICES.md, so change it there first. Credits opens a
page listing the people who work on Omamobile by GitHub login only (no names,
no emails), read from `app/credits.json`, which `tools/gen-credits.py` writes
from GitHub's contributor lists of omamobile/omamobile and the family's other
repositories (`FAMILY_REPOS` in the script) and the authors of merged pull
requests to omamobile/linux-omamobile. To refresh it, run `tools/gen-credits.py`
(needs an authenticated `gh`) and commit the file;
`test/credits.py` checks its format. Credits and Disclaimer are also found by search.

Build with `bin/build`, test with `test/all`, and stage with `install DESTDIR`.
Checked-in application sources live in `app/`; `src/` remains makepkg’s
extracted-source directory.
The build and test directories can be selected using
`OMAMOBILE_SETTINGS_BUILD_DIR` and `OMAMOBILE_SETTINGS_TEST_BUILD_DIR`.
`omamobile-settings --check` validates the catalog without opening a window.
`--version` prints the version from the package build.
`--preview` displays neutral fictional device information; `--page about` opens
the implemented detail page directly.

The application reads the current theme's colors.toml and observes atomic theme
replacements. Rounded corners follow Hyprland's read-only decoration:rounding
option. Apart from the Display page's live refresh rate and the Accessibility page's animations switch (Omarchy's own toggle, which reloads Hyprland) it does not change compositor settings. A session D-Bus service handles
repeat launches.

Copyright 2026 Marsel Nenaj, MIT; see LICENSE. Extracted from my own native
Settings worktree, with Codex assistance; the application code is my MIT-licensed
work. Omarchy's theme and desktop APIs
remain the work of their upstream authors, including David Heinemeier Hansson;
this package does not claim authorship of those interfaces.

Tests run the D-Bus entrypoint in a separately compiled fixture which supplies
neutral data through DeviceInfoController's preview constructor. The D-Bus
registration and repeat-launch paths stay unchanged. Tests do not read real
hardware/model paths or run the host's package query.

## Apps

`app/AppsPage.qml` runs `backends/apps.py` (through `apps.sh`): every Flatpak app with its size, publisher, whether Flathub
verified them, and what it may use; open and remove; then the apps of the phone's own packages, for the list only.

- Publisher and mark come from Flathub's signed catalogue on the phone (`appstream.xml.gz`), never from the app's files, and
  only for an app that came from `dl.flathub.org`. No catalogue yet: the page says it isn't known. What an app may use is
  `flatpak info --show-permissions` in words; level 2 (red) means as good as no box at all.
- The store is Bazaar, unchanged. `90_omamobile-store.gschema.override` makes "verified results only" its default and the
  page has the switch. Not fixable without a build of our own: a search result's Install button skips the app's page.
- Stop (`backends/appmgr.sh`, from omamobile PR 1015 by Somnius) shows on an app that runs. It stops only the app's own
  units in `app*.slice`, never by process name; what doesn't close in 10 s is ended. Stop on a browser also ends the web
  apps that run inside it. An app that started another way (by D-Bus, or a wrapper that exits) has no unit of its own name:
  no Stop then.
- Tests: `test/appmgr-backend.sh` (Stop, stand-in systemctl), `test/apps-backend.py` (stand-in flatpak, pacman, gsettings), `test/apps-page [PICTURES_DIR]` (by touch, offscreen).

## What's new

`app/WhatsNewPage.qml` runs `backends/whatsnew.py`: what is new in the installed release, Good or Not good on each point,
and a note.

Nobody writes a file for it. With the release package installed, the points are the bullets under "What you notice"
(a `**What you notice:**` line or heading) in `/usr/share/omamobile-sm8150/release/NOTES.md`, and the version is the one
in `release.toml` beside it. A bold start ending in `:` or `.` is the point's title. Under the points stand the notes'
"What you do" and "The kernel" paragraphs, and a button to the releases page for those who skipped some (only the button
needs a network). Notes without that list: the page says so, with the version, and never shows an older list in its place.
A point's id is made from the version and the title, so an answer stays with its point; answers not sent yet are still
listed, and can be sent, after the next update.

Other packages (and phones without our release package) may bring `/usr/share/omamobile/whats-new/VERSION.toml`; the
newest of those is listed in full, older ones while they have no sent answer:

```toml
version = "1.2.3"
[[feature]]
id = "alarms"                         # a-z, 0-9, dash; never used again for something else
text = "Set and change alarms by touch."   # one line: what a person can do now
try = "page:alarms"                   # optional: page:PAGE of the catalogue, category:NAME, or app:DESKTOP_ID
how = "..."                           # optional: one line, when no button can open it
```

- Answers stay in `~/.local/state/omamobile/whats-new.json`, readable by the person only. No log has them.
- Send shows only when `~/.config/omamobile/feedback.toml` or `/etc/omamobile/feedback.toml` has `repo = "OWNER/NAME"`, and it
  refuses a public repository. The text is shown first, then becomes one issue. Without internet or a sign-in it waits as a
  file in `~/.local/state/omamobile/feedback/`, where the feedback skill keeps its own; whoever files that file moves it away.
- Tests: `test/whatsnew-backend.py` (stand-in gh, made-up notes), `test/whatsnew-page` (by touch, and the back sign).

## Alarms

`app/AlarmsPage.qml` runs `backends/alarms.sh`, which only calls `mobile-os alarm --json ...`: there is no second store, so
the page, the assistant and the command show the same alarms (`~/.config/mobile-os/alarms`). `next` in the list is
systemd's own answer; a row whose timer doesn't run says that it won't ring.

- `mobile-os alarm on|off ID`: off keeps the alarm (`enabled=no` in its file) without a timer, also after a restart.
  `edit ID [--when] [--repeat] [--label]` changes only what is given. `rm ID` deletes, `undo` brings the last one back.
- One that is turned off or deleted while it rings stops. A damaged file, a snooze or a schedule written by hand has Delete, no form.
- The drawer's "Alarms" (`omamobile-alarms`, `omamobile-settings --alarms`) is the same page in a window of its own.
- Tests: `test/alarms-list.py` (the command, stand-in systemctl), `test/alarms-page [PICTURES_DIR]` (by touch, offscreen).

## About phone and `omamobile-version`

`omamobile-version` (in the core package, no root, no network) answers "what am I running?": a headline such as
`omamobile on OnePlus 7T (hotdogb): device 0.1.0-22 · shell 0.2.182-1.15 · kernel r8`, then the kernel, the update
channel (the first active `Server` line of `omamobile-sm8150-mirrorlist` / `omamobile-mirrorlist`: testing or stable),
the last completed transaction in `/var/log/pacman.log`, the pending updates from the local sync db (`pacman -Qu`, never
`-Sy`; "unknown" if pacman fails) and every `omamobile-*`, `squeekboard-omamobile` and `linux-omamobile` package.
`--json` prints the same plus a `text` field. The Settings app's "About phone" page runs `--json` and shows it, with a
"Copy for bug report" button. Tests: `test/version.sh` (fake pacman, log, mirrorlists) and the page-model test in
`tests/deviceinfo_lifetime_tests.cpp`.

## Journaled settings: `omamobile-set` (0.2.0)

`omamobile-set` is the single writer for settings. It validates a change against a TOML schema, applies it through a
fixed backend (one of this package's `backends/*.sh`, an Omarchy "show or set" command, an Omarchy toggle flag, or
none), and then records it as one git commit. The commit goes to branch `phone/<id>` in the user's config repo clone
(`~/.local/share/omamobile-user/repo`, the omamobile-user mirror). It is built with git plumbing, so the mirror's
checked-out `main` is never touched, and nothing is ever pushed. A host pulls the branch.

- Schema: `settings.d/*.toml`, installed in `/usr/share/omamobile/settings.d`. Each table with a `type` is one
  setting, and its dotted name is the id. Only packaged (root-owned) fragments may declare backends. Fragments in
  the user repo (`settings/schema/*.toml`) and in `~/.config/omamobile/settings.d` may only restyle a packaged id
  (title, page, order, ...) or add a journal-only id.
- Values: `settings/common.toml` < `settings/profiles/<active>.toml` < `settings/phones/<id>.toml`, merged by key.
  `settings/profiles/<p>.locks` pins ids to the profile. The active profile comes from
  `/var/lib/omamobile/profile/current.json`. `omamobile-set profile NAME` prints, as JSON and changing nothing, what
  a profile holds and pins and what switching to it would change; the app's page of a profile shows that.
- A change lands in `--scope common|profile|phone` if given, else in the topmost layer that already holds the
  key, else in the phone's layer. `per_device` settings stay in the phone's layer.
- Rollback is always a new commit: `undo [ID]`, `revert COMMIT`, `rollback --to TIME|TAG|COMMIT [--scope ...]`.
- `risk = "lockout"` settings ask to be kept (`omamobile-set confirm ID`). If they are not confirmed, they revert
  after `confirm_seconds` (15) and leave no commit. With `confirm = "remote"` only a change from elsewhere (ssh, an
  agent, the command line) is asked about, not a tap in Settings: airplane mode. `undo` from elsewhere asks too; `rollback` from
  elsewhere leaves it as it is. A newer change of the same setting answers an open question.
- Last known good: `omamobile-settings-tick.timer` tags `good/<phone>/<time>` after ten healthy minutes.
  `omamobile-settings-restore.service` applies every value at session start. After three session starts in a row
  without a healthy tick, or with `~/.local/state/omamobile-settings/safe-mode` present, it rolls back to the last
  good tag. A start is one run of the compositor in one boot: an update that restarts the unit in between adds none.
- `omamobile-set build` merges the schema and the overlays into one generated JSON cache
  (`~/.local/state/omamobile-settings/build/<id>.json`) that a schema-driven page can render. `build --check
  --rev main` is the hub's validation run.
- Each committed change runs `omarchy hook setting-set ID VALUE ACTOR`. `omarchy setting ...` is the same
  command (`/usr/bin/omarchy-setting`).

### Adding a setting

For behaviour someone could reasonably want different. Timeouts, counters and size limits are not settings. The
package that owns the behaviour ships the entry, in its own `settings.d/NN-name.toml`; the app needs no change.

```toml
["system.debug_log"]                       # the id: dotted, lower case, for good (it is in people's history)
title = "Debug logging"                    # plain words, no file or service names
summary = "Keep detailed system logs."     # one line: what changes for the person
page = "System"                            # Display, Keyboard, Sound & Haptics, Power & Battery, Connectivity, Calls,
section = "Housekeeping"                   # Lock & Security, Desktop mode or System
type = "bool"                              # bool, int, float, enum (with choices) or string
default = true
get = ["/usr/bin/my-tool", "get"]          # prints on/off, a number or the word; quick, read-only, no root
set = ["/usr/bin/my-tool", "set", "{value}"]
requires = ["/usr/bin/test", "-x", "/usr/bin/my-tool"]   # exits non-zero: the row is not shown
apply = "live"                             # live, session (next login) or reboot
```

- A GSettings key needs no code: `backends/gsettings.sh get|set SCHEMA KEY {value}` (`requires`: `gsettings range`).
- Root: `set = [".../backends/root.sh", "my_action", "{value}"]` and one line in the package's
  `settings-root.d/*.conf`: `my_action (on|off) /usr/bin/my-tool set {value}`. Never a second way to root.
- Omarchy's own menu or command changes it too (theme, font, power profile, window layout): `enforce = "once"`. A value
  from Settings or a profile is applied once; after that a session start leaves what the phone has, until the recorded
  value itself changes. Only for something the phone keeps over a restart by itself.
- Something else changes it too (a tile, a slider): `enforce = false`. No session start touches it, the fallback to the
  last good tag included; `undo` and `rollback` do. It could lock someone out: `risk = "lockout"`.
- Its "off" deletes something the person made (a lock pattern): `user_data = true`. Then only a `set` that names it
  changes it; a restart, reset, undo or rollback never does.
- It does nothing while another switch is off: `needs = "that.id"`. The row is greyed out and keeps its value.
- `get` is a promise: the app shows its answer as the phone's state, and shows "can't read it" when it fails.
- `test/settings-backends.py` checks every package's entries: the commands exist and the root action is declared.

`omamobile-set build --stream --all` shows what each `get` answers on a phone and how long it took (`ms`).

Offline tests: `test/settings-cli.py` (71 checks: fake backends, a scratch repo, no hardware).

The alarm sound is ours (`sounds/alarm.oga`, `sounds/alarm-rise.oga`, written by `sounds/make-alarm.py`, MIT).
`test/alarm-sound.py` keeps its levels within what the freedesktop ringtone gives the speaker.
