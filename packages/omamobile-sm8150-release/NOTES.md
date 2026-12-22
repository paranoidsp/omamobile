# v0.5.6

Status: released. Created 2026-12-22T12:55:53+05:30.
Reference: op7t: saved pacman -Q (op7t.pacman-q).

Cut from the **7T** with the OP7's own packages merged. Both phones passed their selftest with 0 FAIL on this set (2026-12-22).

- **Sleep and the modem (7T):**
  - ModemManager no longer crashes when the phone goes to sleep, and VoLTE stays registered across sleep.
  - The modem no longer wakes the phone every few seconds. In a short test the 7T was asleep 53-55% of the time, up from 12-17%.
  - An incoming text, an incoming call and the power key each woke the sleeping 7T in a live test with KV. Auto-sleep is still off by default.
- **Bluetooth:** if Bluetooth hangs at boot, the phone reboots once by itself.
- **Keyboard:**
  - Autocorrect no longer uses a word the app has already cleared, and leaves "ok", "lol", "btw" and similar words alone.
  - Picking a suggestion works in Chromium. Corrected words no longer run together in Qt apps.
  - The suggestion strip stays empty on the lock screen.
- **Settings:** the "Going back..." banner clears when a change is undone, the switch shows the real state, `--page` opens the right page, and mobile data is hidden without a SIM.
- **Bubble:** Ask Claude shows progress, has a Stop button and gives up after 90 s. Dictated text offers a choice of what to do with it. Dragging the bubble to the bottom dismisses it; a long press doesn't.
- **Updates:**
  - Full updates work again: aquamarine and mesa are rebuilt for the new display library.
  - An update that loses the GPU driver is rolled back.
  - Downloads stop waiting on signature files that don't exist.
- **Logs:** the journal is capped at 300 MB and systemd logs at its normal level. Debug logging comes back with one file; both phones get it by default in the next release.
- **Wi-Fi:** a MAC address that stays the same across reboots, unless the network profile sets its own.

Kernels as found on the phones: the OP7 runs r17 and the 7T runs r16, both written by hand with the phone's Bluetooth address filled in. The packaged kernel is r15, which gives the 7T its sound card on every boot (20 of 20). r16 and later fix the 7T's mic going silent after a USB-C plug.

Known in this release: with a full or read-only disk, the Bluetooth guard can reboot more than once; if an update's rollback can't restore the boot partition, it reboots anyway (both found in review, fixed next); at the start of a call the earpiece can stay silent until the loudspeaker is switched on once; the other side can hear an echo; a modem crash still needs a reboot; if the router changes its 2.4 GHz channel, the modem can crash.

## Changes since v0.5.5

- added aquamarine 0.16.0-2.1
- added libmm-glib 1.24.2-2.3
- linux-omamobile-sm8150 7.0.0.r11-1 -> 7.0.0.r15-1  (LINUX_STAGE="~/mobile-os-artifacts/kernel/omamobile-7.0.0-15/build boot-op7-om15-wdt.img(1)
- mesa 1:26.3.2-1 -> 1:26.3.2-1.2 [ours-name/other -> ours]  (tools/op7-native-build.sh --minutes 150 --jobs 6 ~/locker/src/omamobile-wt-mesa/packages/m)
- added modemmanager 1.24.2-2.3
- omamobile-device-sm8150-oneplus 0.1.0-30 -> 0.1.0-36  (tools/op7-native-build.sh --no-refresh <fork main 9f9ec6b9>/packages/omamobile-device-sm81)
- omamobile-settings 0.2.0-14 -> 0.2.0-23  (tools/op7-native-build.sh --nocheck from paranoidsp/omamobile settings-revert-ui 527d488b )
- omamobile-settings-app 0.2.0-14 -> 0.2.0-23  (same build as omamobile-settings-0.2.0-23)
- omamobile-shell 0.2.182-1.22 -> 0.2.182-1.25  (tools/op7-native-build.sh --nodeps --nocheck from paranoidsp/omamobile main 9c0a896c (bubb)
- omamobile-sm8150-update 0.3.0-1 -> 0.3.2-1  (makepkg --nodeps on daresso from omamobile-sm8150-repo 642b7fc (gate fails fast: GPU right)
- squeekboard-omamobile 1.43.1-4 -> 1.43.1-9  (fork tango/squeekboard-stale-word a9488058 (-8 + 0015 = squeekboard cad7bdd: read a Chromi)
- added vulkan-freedreno 1:26.3.2-1.2
- added vulkan-mesa-implicit-layers 1:26.3.2-1.2
- kernel op7: 7.0.0-sm8150-omamobile-r11 -> 7.0.0-sm8150-omamobile-r17
- kernel op7t: 7.0.0-sm8150-omamobile-r14 -> 7.0.0-sm8150-omamobile-r16

## Fork commits

### linux-omamobile-sm8150 7.0.0.r11-1 -> 7.0.0.r15-1

- 2dc89ab7 linux-omamobile-sm8150 test: cp -R (SC2336)
- 7c2a9d75 linux-omamobile-sm8150 test: no pipe into grep -q (tests/grep-q-pipes; main checks red since 8b1301dc)

### omamobile-device-sm8150-oneplus 0.1.0-30 -> 0.1.0-36

- 9f9ec6b9 omamobile-device-sm8150-oneplus 0.1.0-36: systemd log level info by default (the bootloader appends debug: 3.1 GB journal, ~130 lines/s); debug opt-in file; journald SystemMaxUse=300M + vacuum on install/upgrade
- 101dd011 device-sm8150-oneplus 0.1.0-35: NetworkManager default wifi.cloned-mac-address=stable (ath10k_snoc has no DT/NV MAC and makes up a random one each boot; reboot loops used up the router DHCP pool); test parses it with NetworkManager --print-config
- 7d632391 device-sm8150-oneplus 0.1.0-34: bt-guard (reboot once when the WCN3998 wedges at boot: bt-addr failed + TLV mismatch/fc00 timeout in the kernel log; never during a call or pacman/update; counter file so it never loops; opt-out file), host tests
- fa72e690 modemmanager 1.24.2-2.2 + device-sm8150-oneplus 0.1.0-33: keep the modem managed across s2idle (mm-abort-on-suspend)
- 7a5a48f3 device-sm8150-oneplus 0.1.0-32: add_mirror_fallbacks runs from post_install/post_upgrade, not inside tune_pacman_downloads (CI's check() reached the real /etc/pacman.d/mirrorlist; -31/-32 never built)
- b9506a26 device-sm8150-oneplus 0.1.0-32: -31 (mirror fallbacks) + pacman-fetch in one version (CI may have built a -31 from 7936ade5 without pacman-fetch; never reuse a version)
- d276f86f device-sm8150-oneplus 0.1.0-31: pacman-fetch XferCommand (no retry on HTTP errors: ALARM's absent .db.sig files cost ~14 s each per mirror with --retry-all-errors); replaces our old curl line
- 7936ade5 device-sm8150-oneplus 0.1.0-31: fallback ALARM mirrors after the geo-redirector (OP7 checkupdates timed out through it while direct mirrors answered)

### omamobile-settings 0.2.0-14 -> 0.2.0-23

- 527d488b omamobile-settings 0.2.0-23: drop the banner's reload-every-second after a deadline (a pile of full probes that held the banner 30-90 s); the store polls the pending list itself
- e7e6c9a6 omamobile-settings 0.2.0-22: keep banner counts from when pending was asked (it ran ~2 s behind the real revert on the OP7)
- ce7d7960 omamobile-settings 0.2.0-21: when a waiting change leaves the pending list, ask the backend for its live value (went back or kept, from anywhere) instead of assuming the old one
- 3d08de6c omamobile-settings 0.2.0-20: after a change goes back, the quick reload keeps the restored live value (m_justSet dropped it: Wi-Fi Off and missing from the summary until the next probe, OP7 0.2.0-19)
- 273a4461 omamobile-settings 0.2.0-19: a change that went back shows its old value at once (the quick reload kept the last probe's live state, taken while it waited: Wi-Fi showed Off ~20 s after it was back on)
- 204483ff omamobile-settings 0.2.0-18: keep banner clears when an unkept change goes back (poll pending after its deadline: the revert makes no commit, so the watcher never fired; OP7 Wi-Fi off: 'Going back to On...' stayed 10-90 s after Wi-Fi was on); mobile data with no SIM is 'not available' instead of an off switch that fails when tapped
- 9f710473 omamobile-settings 0.2.0-17: --page and Open() open the page in the journal view (Display/Battery category, About; Accessibility on the classic page); D-Bus Shown() reports what is drawn and single-instance.py checks it in a journal world
- 188c021d omamobile-settings 0.2.0-16: --page names match case-insensitively and an unknown page says so on stderr (was a silent exit 2)
- 4e6ee9b5 omamobile-settings 0.2.0-15: a change that waits to be kept shows its new value and keep banner at once

### omamobile-settings-app 0.2.0-14 -> 0.2.0-23

- 527d488b omamobile-settings 0.2.0-23: drop the banner's reload-every-second after a deadline (a pile of full probes that held the banner 30-90 s); the store polls the pending list itself
- e7e6c9a6 omamobile-settings 0.2.0-22: keep banner counts from when pending was asked (it ran ~2 s behind the real revert on the OP7)
- ce7d7960 omamobile-settings 0.2.0-21: when a waiting change leaves the pending list, ask the backend for its live value (went back or kept, from anywhere) instead of assuming the old one
- 3d08de6c omamobile-settings 0.2.0-20: after a change goes back, the quick reload keeps the restored live value (m_justSet dropped it: Wi-Fi Off and missing from the summary until the next probe, OP7 0.2.0-19)
- 273a4461 omamobile-settings 0.2.0-19: a change that went back shows its old value at once (the quick reload kept the last probe's live state, taken while it waited: Wi-Fi showed Off ~20 s after it was back on)
- 204483ff omamobile-settings 0.2.0-18: keep banner clears when an unkept change goes back (poll pending after its deadline: the revert makes no commit, so the watcher never fired; OP7 Wi-Fi off: 'Going back to On...' stayed 10-90 s after Wi-Fi was on); mobile data with no SIM is 'not available' instead of an off switch that fails when tapped
- 9c0a896c omamobile-shell 0.2.182-1.25: bubble-ask (Ask Claude never hangs, what-to-do chooser, answer shown) + bubble-dismiss (drag to the X) + radio-wake-count-2 (sleepd wakeup_active_count); bubble caption text through Readable.px (test/all lint)
- 14e00a88 mesa 1:26.3.2-1.2: rebuild against libdisplay-info 0.4.0 (so=4); Vulkan splits depend on libdisplay-info.so so a soname bump blocks instead of breaking Turnip at load time
- d0c4e7b9 modemmanager 1.24.2-2.3: 0009 only enable the WDS data call status event report (7T woke from s2idle every 5-11 s on WDS dormancy/bearer-tech indications)
- 9f710473 omamobile-settings 0.2.0-17: --page and Open() open the page in the journal view (Display/Battery category, About; Accessibility on the classic page); D-Bus Shown() reports what is drawn and single-instance.py checks it in a journal world
- d8524433 aquamarine 0.16.0-2.1: Arch's 0.16.0-2 recipe, rebuilt against libdisplay-info 0.4.0 (so=4); [omamobile]/[omarchy] builds need so=3 and block every pacman -Syu
- bd679779 omamobile-shell 0.2.182-1.24: sleepd detects a radio wake by the glink edge's wakeup_active_count, not wakeup_count
- 2a251c2e omamobile-shell: bubble shows Ask Claude's answer; every recording starts on Phone command
- 6fb170dd omamobile-shell: bubble popupGeometry IPC (visible buttons/chip/rows in window px) for on-phone touch tests
- 1bf1c34f omamobile-shell: bubble Ask Claude never hangs (counter, Stop, 90 s limit, process-group kill) + squeekboard-like what-to-do chooser

### omamobile-shell 0.2.182-1.22 -> 0.2.182-1.25

- 9c0a896c omamobile-shell 0.2.182-1.25: bubble-ask (Ask Claude never hangs, what-to-do chooser, answer shown) + bubble-dismiss (drag to the X) + radio-wake-count-2 (sleepd wakeup_active_count); bubble caption text through Readable.px (test/all lint)
- bd679779 omamobile-shell 0.2.182-1.24: sleepd detects a radio wake by the glink edge's wakeup_active_count, not wakeup_count
- 2a251c2e omamobile-shell: bubble shows Ask Claude's answer; every recording starts on Phone command
- 6fb170dd omamobile-shell: bubble popupGeometry IPC (visible buttons/chip/rows in window px) for on-phone touch tests
- 1bf1c34f omamobile-shell: bubble Ask Claude never hangs (counter, Stop, 90 s limit, process-group kill) + squeekboard-like what-to-do chooser
- 4da826c0 omamobile-shell: bubble drag-to-dismiss (X zone at the bottom edge while dragging); long press no longer hides it (KV 2026-12-21)
- 17c69586 omamobile-shell 0.2.182-1.23: callwake (modem wake hold 30 s, call-watch inhibitor retry)
- b1c69149 omamobile-shell: a modem wake holds 30 s; call-watch retries a refused sleep inhibitor
- 97f6eb30 omamobile-shell test: power-overlap takes the short lock-status path on a loaded host (load > CPUs/2), as under qemu; was flaky 2/3 at load 18 (test only, no pkgrel)

### squeekboard-omamobile 1.43.1-4 -> 1.43.1-9

- a9488058 squeekboard-omamobile 1.43.1-9: + 0015 read a Chromium report as one commit behind when it disagrees (a page-side clear left a stray letter: 'Ewierd'); squeekboard cad7bdd. The empty-commit nudge for Qt6's held commit was measured and left out (no cut: 234/238 ms vs 240/259 ms)
- 7989df8a squeekboard-omamobile 1.43.1-8: + 0014 a Space correction's held commit waits until the app shows every BackSpace applied (cap 250 ms, next key flushes), also used by strip picks (qt6-autocorrect-strays); squeekboard feade0e
- e5680ab5 squeekboard-omamobile 1.43.1-7: + 0013 send a strip pick's held commit once the app shows the word gone, or after 50 ms (osk-autocorrect-chromium-delete); squeekboard 9eab741
- 49a6f2e9 squeekboard-omamobile 1.43.1-7 (not built; Oscar batches): 0012 never correct common chat words (ok, lol, idk, btw, ...): 'ok' -> 'oi' (osk-autocorrect-ok-to-oi); squeekboard 5e13531, test chat_words_are_known + corpus
- 7d26f427 squeekboard-omamobile 1.43.1-6: 0011 reworked (squeekboard eb60154): adopt the app's text when it shows our last commit but not our word; the serial-count rule broke capitalise-after-stop on the 7T and missed GTK3's unreported set_text
- f06f7866 squeekboard-omamobile 1.43.1-6: 0011 autocorrect adopts the app's text when it disagrees with the tracker after our commit has arrived (osk-autocorrect-stale-word: 'hi,' -> 'Who,' after an app cleared the field; first-word 'teh'/'wnat' not corrected); squeekboard 936a71c, unit tests
- 62a34de6 squeekboard-omamobile 1.43.1-5: sha256sums for 0009/0010 were swapped (the aarch64 build's validity check failed)
- e285e416 squeekboard-omamobile 1.43.1-5: 0010 keeps a private content type across an activation (osk-lock-password-strip)

## Kernels

- op7: 7.0.0-sm8150-omamobile-r17 (boot_b unverified)
- op7t: 7.0.0-sm8150-omamobile-r16 (boot_b unverified)

Regression status per release: `tools/regressions.py list` (runs labelled with this version).
