// SPDX-License-Identifier: MIT
// Touches on the home pill and its keyboard strip (test/pill-touch runs
// this). A finger, not a mouse: TapHandler and DragHandler share a touch
// differently from a mouse press.
import QtQuick
import QtTest
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import "launcher"

Item {
  id: top
  width: 412
  height: 300

  PillHarness { id: harness }

  TestCase {
    id: test
    name: "PillTouch"
    when: windowShown

    function find(item, name) {
      if (item.objectName === name) return item
      for (var i = 0; i < item.children.length; i++) {
        var hit = find(item.children[i], name)
        if (hit) return hit
      }
      return null
    }

    function init() {
      // Longer than the double-tap interval, so no test's taps count
      // towards the next one's.
      wait(600)
      Quickshell.executed = []
    }

    function calls(fragment) {
      return Quickshell.executed.filter(function(argv) { return argv.join(" ").indexOf(fragment) >= 0 }).length
    }

    function keyboardCalls(method) {
      return Quickshell.executed.filter(function(argv) {
        return argv.indexOf("omamobile.keyboard") >= 0 && argv.indexOf(method) >= 0
      }).length
    }

    function tap(item, x, y) {
      var t = touchEvent(item)
      t.press(0, item, x, y).commit()
      t.release(0, item, x, y).commit()
      wait(30)
    }

    function swipeUp(item, x, y) {
      var t = touchEvent(item)
      t.press(0, item, x, y).commit()
      for (var dy = 6; dy <= 72; dy += 6) {
        t.move(0, item, x, y - dy).commit()
        wait(5)
      }
      t.release(0, item, x, y - 72).commit()
      wait(30)
    }

    // Each case's bottom windows: what each reserves, in all what the app
    // above them loses (squeekboard reserves its own height on top), and
    // how many reserve at once.
    function zones(state) {
      harness.appOnScreen = !!state.app
      harness.opened = !!state.drawer
      harness.oskOpen = !!state.osk
      harness.fullscreenOnScreen = !!state.fullscreen
      harness.sessionLocked = !!state.locked
      return { dock: harness.dockZone, strip: harness.stripZone,
               total: harness.dockZone + harness.stripZone,
               reserving: (harness.dockZone > 0 ? 1 : 0) + (harness.stripZone > 0 ? 1 : 0) }
    }

    function voiceCalls(method) {
      return Quickshell.executed.filter(function(argv) {
        return argv.indexOf("omamobile.voice") >= 0 && argv.join(" ").indexOf(method) >= 0
      }).length
    }

    // A finger that stays still for ms, then lets go.
    function hold(item, x, y, ms) {
      var t = touchEvent(item)
      t.press(0, item, x, y).commit()
      wait(ms)
      t.release(0, item, x, y).commit()
      wait(30)
    }

    // The pill, as on Android: a tap does nothing, a double tap toggles the
    // keyboard, a hold opens the voice bar (with a tick), a swipe goes home.
    function ticks() {
      return Quickshell.executed.filter(function(argv) { return argv.join(" ").indexOf("fbcli -E button-pressed") >= 0 }).length
    }

    function test_holding_the_pill_opens_the_voice_bar_with_a_tick() {
      var strips = ["pillStrip", "keyboardStrip"]
      for (var i = 0; i < strips.length; i++) {
        Quickshell.executed = []
        var strip = find(harness, strips[i])
        var t = touchEvent(strip)
        t.press(0, strip, strip.width / 2, strip.height / 2).commit()
        wait(300)
        compare(voiceCalls("start"), 0, strips[i] + ": not before the hold takes")
        wait(400)
        compare(voiceCalls("start"), 1, strips[i] + ": " + JSON.stringify(Quickshell.executed))
        compare(ticks(), 1, strips[i] + ": a tick as it takes")
        t.release(0, strip, strip.width / 2, strip.height / 2).commit()
        wait(30)
        compare(keyboardCalls("Keyboard"), 0, strips[i] + ": a hold is no tap")
        compare(calls("hl.dsp.focus"), 0, strips[i] + ": nor a swipe")
        wait(600)
      }
    }

    function test_the_voice_call_goes_through_the_plugins_ipc() {
      var strip = find(harness, "pillStrip")
      hold(strip, strip.width / 2, strip.height / 2, 700)
      var call = Quickshell.executed.filter(function(argv) { return argv.indexOf("omamobile.voice") >= 0 })[0]
      compare(JSON.stringify(call), JSON.stringify(["qs", "ipc", "-p", "/stub/shell", "call", "shell", "call", "omamobile.voice", "start", ""]))
    }

    function test_a_swipe_after_the_hold_is_still_a_swipe() {
      var strip = find(harness, "pillStrip")
      var x = strip.width / 2, y = strip.height / 2
      var t = touchEvent(strip)
      t.press(0, strip, x, y).commit()
      wait(700)
      for (var dy = 6; dy <= 72; dy += 6) {
        t.move(0, strip, x, y - dy).commit()
        wait(5)
      }
      t.release(0, strip, x, y - 72).commit()
      wait(30)
      compare(voiceCalls("start"), 1, "the hold took: " + JSON.stringify(Quickshell.executed))
      compare(voiceCalls("cancel"), 1, "the swipe takes the voice bar back")
      compare(calls("hl.dsp.focus"), 1, "and the swipe still goes home")
    }

    // Down, then up by `px` in even steps over `ms`, then off.
    function pull(item, px, ms) {
      var x = item.width / 2, y = item.height / 2, t = touchEvent(item)
      t.press(0, item, x, y).commit()
      for (var i = 1; i <= 14; i++) { wait(ms / 14); t.move(0, item, x, y - px * i / 14).commit() }
      t.release(0, item, x, y - px).commit()
      wait(30)
    }
    // Still within the slop when the hold takes, past it soon after.
    function test_a_slow_small_pull_leaves_no_microphone_on() {
      var places = ["pillStrip", "keyboardStrip", "dock"]
      for (var i = 0; i < places.length; i++) {
        Quickshell.executed = []
        pull(find(harness, places[i]), 14, 800)
        compare(voiceCalls("start"), voiceCalls("cancel"), places[i] + ": " + JSON.stringify(Quickshell.executed))
        wait(600)
      }
    }
    function test_a_thumb_that_drifts_while_talking_keeps_the_voice_bar() {
      var strip = find(harness, "pillStrip"), x = strip.width / 2, y = strip.height / 2
      var t = touchEvent(strip)
      t.press(0, strip, x, y).commit()
      wait(1800)
      for (var d = 4; d <= 16; d += 4) { t.move(0, strip, x, y - d).commit(); wait(20) }
      t.release(0, strip, x, y - 16).commit()
      wait(30)
      compare(voiceCalls("start"), 1); compare(voiceCalls("cancel"), 0)
    }
    function test_a_swipe_after_letting_go_of_a_hold_keeps_the_voice_bar() {
      var strip = find(harness, "pillStrip")
      hold(strip, strip.width / 2, strip.height / 2, 600)
      pull(strip, 72, 60)
      compare(voiceCalls("start"), 1); compare(voiceCalls("cancel"), 0)
    }

    function test_a_swipe_cancels_the_hold() {
      var strip = find(harness, "pillStrip")
      var x = strip.width / 2, y = strip.height / 2
      var t = touchEvent(strip)
      t.press(0, strip, x, y).commit()
      wait(100)
      for (var dy = 6; dy <= 72; dy += 6) {
        t.move(0, strip, x, y - dy).commit()
        wait(5)
      }
      wait(600)
      t.release(0, strip, x, y - 72).commit()
      wait(30)
      compare(voiceCalls("start"), 0, "moved past the threshold first: no voice, " + JSON.stringify(Quickshell.executed))
      compare(ticks(), 1, "the one of recent apps, which opened at rest")
    }

    function test_a_tap_and_a_double_tap_never_open_voice() {
      var strip = find(harness, "pillStrip")
      tap(strip, strip.width / 2, strip.height / 2)
      tap(strip, strip.width / 2, strip.height / 2)
      wait(700)
      compare(voiceCalls("start"), 0, JSON.stringify(Quickshell.executed))
      compare(keyboardCalls("toggleKeyboard"), 1, "the double tap is the keyboard's")
    }

    function test_the_strip_is_just_the_pill() {
      var strips = ["pillStrip", "keyboardStrip"]
      for (var i = 0; i < strips.length; i++) {
        var strip = find(harness, strips[i])
        verify(!find(strip, "voiceKey") && !find(strip, "keyboardKey") && !find(strip, "hideKeyboard"), strips[i] + ": no buttons")
      }
    }

    // The dock's search pill on the home screen: a tap opens the drawer
    // (with the keyboard), a hold opens the voice bar, a swipe recent apps.
    function test_a_tap_on_the_search_pill_opens_the_drawer() {
      var dock = find(harness, "dock")
      tap(dock, dock.width / 2, dock.height / 2)
      wait(600)
      compare(calls("expand"), 1, JSON.stringify(Quickshell.executed))
      compare(voiceCalls("start"), 0, "a tap is no voice")
    }

    function test_holding_the_search_pill_opens_the_voice_bar() {
      var dock = find(harness, "dock")
      hold(dock, dock.width / 2, dock.height / 2, 700)
      compare(voiceCalls("start"), 1, JSON.stringify(Quickshell.executed))
      compare(ticks(), 1)
      compare(calls("expand"), 0, "a hold doesn't open the drawer")
    }

    function test_a_swipe_on_the_dock_opens_recent_apps() {
      var dock = find(harness, "dock")
      swipeUp(dock, dock.width / 2, dock.height / 2)
      compare(calls("omamobile.switcher"), 1, JSON.stringify(Quickshell.executed))
      compare(calls("expand"), 0, "a swipe is no tap")
      compare(voiceCalls("start"), 0)
    }

    function test_over_an_app_the_strip_reserves_its_height() {
      var z = zones({ app: true })
      compare(z.strip, harness.touch, JSON.stringify(z))
      verify(z.strip >= 44, "a whole touch target")
      compare(z.total, z.strip, "nothing else reserves: " + JSON.stringify(z))
    }

    function test_the_keyboard_never_changes_what_the_strip_reserves() {
      var before = zones({ app: true })
      var typing = zones({ app: true, osk: true })
      var after = zones({ app: true })
      compare(typing.total, before.total, "keyboard up: " + JSON.stringify(typing))
      compare(after.total, before.total, "keyboard down: " + JSON.stringify(after))
      verify(harness.keyboardStripShown === false)
      zones({ app: true, osk: true })
      verify(harness.keyboardStripShown, "the strip is the keyboard's while it is up")
    }

    function test_never_two_reserving_bottom_windows_at_once() {
      var keys = ["app", "drawer", "osk", "fullscreen", "locked"]
      for (var bits = 0; bits < 32; bits++) {
        var state = {}
        for (var k = 0; k < keys.length; k++) state[keys[k]] = (bits >> k) & 1
        var z = zones(state)
        verify(z.reserving <= 1, JSON.stringify(state) + " " + JSON.stringify(z))
      }
    }

    function test_home_reserves_nothing() {
      // The dock shows on home but reserves nothing (the home screen keeps
      // its height free), so the drawer opening over it resizes no window.
      var z = zones({})
      compare(z.total, 0, JSON.stringify(z))
      compare(zones({ drawer: true }).total, 0, "nor with the drawer open")
    }

    function test_the_keyboard_on_home_brings_the_strip() {
      // The keyboard covers the dock (and its swipe) on the home screen and
      // over the drawer's search, so the strip comes back above it there.
      compare(zones({ osk: true }).strip, harness.touch, "the keyboard on home")
      compare(zones({ drawer: true, osk: true }).strip, harness.touch, "the keyboard over the drawer")
      compare(zones({ osk: true }).reserving, 1, "the strip alone")
    }

    function test_a_fullscreen_window_keeps_the_whole_screen() {
      compare(zones({ app: true, fullscreen: true }).total, 0)
      compare(zones({ app: true, fullscreen: true, osk: true }).total, 0)
    }

    function test_nothing_reserves_under_the_drawer_or_the_locks_keyboard() {
      compare(zones({ app: true, drawer: true }).total, 0, "the drawer")
      compare(zones({ drawer: true }).total, 0)
      compare(zones({ app: true, osk: true, locked: true }).total, 0, "the lock's keyboard")
    }

    function test_two_taps_at_the_strips_end_are_a_double_tap() {
      var strip = find(harness, "keyboardStrip")
      tap(strip, 20, strip.height / 2)
      tap(strip, 20, strip.height / 2)
      compare(keyboardCalls("toggleKeyboard"), 1, JSON.stringify(Quickshell.executed))
      compare(voiceCalls("o"), 0)
    }

    function test_single_tap_on_the_pill_does_nothing() {
      var strip = find(harness, "pillStrip")
      tap(strip, strip.width / 2, strip.height / 2)
      wait(500)
      compare(Quickshell.executed.length, 0, JSON.stringify(Quickshell.executed))
    }

    function test_double_tap_on_the_pill_toggles_the_keyboard() {
      var strip = find(harness, "pillStrip")
      tap(strip, strip.width / 2, strip.height / 2)
      tap(strip, strip.width / 2, strip.height / 2)
      compare(keyboardCalls("toggleKeyboard"), 1, JSON.stringify(Quickshell.executed))
      compare(calls("hl.dsp.focus"), 0, "a double tap doesn't go home")
      compare(calls("omamobile.switcher"), 0, "nor to recent apps")
    }

    function test_the_keyboard_call_goes_through_the_plugins_ipc() {
      var strip = find(harness, "pillStrip")
      tap(strip, strip.width / 2, strip.height / 2)
      tap(strip, strip.width / 2, strip.height / 2)
      compare(JSON.stringify(Quickshell.executed[0]),
              JSON.stringify(["qs", "ipc", "-p", "/stub/shell", "call", "shell", "call", "omamobile.keyboard", "toggleKeyboard", ""]))
    }

    function test_swipe_on_the_pill_still_goes_home() {
      var strip = find(harness, "pillStrip")
      swipeUp(strip, strip.width / 2, strip.height / 2)
      compare(calls("hl.dsp.focus"), 1, JSON.stringify(Quickshell.executed))
      compare(keyboardCalls("Keyboard"), 0, "a swipe is no tap")
    }

    function test_double_tap_in_the_keyboard_strip_toggles_the_keyboard() {
      var strip = find(harness, "keyboardStrip")
      tap(strip, strip.width / 2, strip.height / 2)
      tap(strip, strip.width / 2, strip.height / 2)
      compare(keyboardCalls("toggleKeyboard"), 1, JSON.stringify(Quickshell.executed))
      compare(calls("hl.dsp.focus"), 0)
    }

    function test_swipe_in_the_keyboard_strip_on_home_opens_the_drawer() {
      zones({ osk: true })
      var strip = find(harness, "keyboardStrip")
      swipeUp(strip, 60, strip.height / 2)
      compare(calls("expand"), 1, JSON.stringify(Quickshell.executed))
      compare(keyboardCalls("hideKeyboard"), 1, "the keyboard goes")
      compare(calls("hl.dsp.focus"), 0, "not home: already there")
      zones({ app: true, osk: true })
    }

    function test_swipe_in_the_keyboard_strip_over_the_drawer_closes_it() {
      zones({ drawer: true, osk: true })
      var strip = find(harness, "keyboardStrip")
      swipeUp(strip, 60, strip.height / 2)
      compare(calls("dismiss"), 1, JSON.stringify(Quickshell.executed))
      compare(keyboardCalls("hideKeyboard"), 1, "the keyboard goes")
      compare(calls("omamobile.switcher"), 0, "no recent apps over the drawer")
      zones({ app: true, osk: true })
    }

    function test_swipe_in_the_keyboard_strip_goes_home() {
      var strip = find(harness, "keyboardStrip")
      swipeUp(strip, 60, strip.height / 2)
      compare(calls("hl.dsp.focus"), 1, JSON.stringify(Quickshell.executed))
    }

    // `ms` between moves, then `rest` ms with the finger down, shaking a little.
    function up(dy, ms, rest, moves) {
      var item = find(harness, "pillStrip"), x = 200, y = item.height / 2
      var t = touchEvent(item)
      t.press(0, item, x, y).commit()
      moves = moves || 12
      for (var i = 1; i <= moves; i++) { t.move(0, item, x, y - dy * i / moves).commit(); wait(ms) }
      for (var r = 0; r < rest; r += 40) { t.move(0, item, x, y - dy + (r / 40 % 2) * 3).commit(); wait(40) }
      t.release(0, item, x, y - dy).commit()
      wait(30)
    }
    function test_a_long_swipe_and_a_rest_open_recents() {
      zones({ app: true })
      up(280, 10, 0)
      compare(calls("omamobile.switcher"), 1, "long: recent apps"); compare(calls("hl.dsp.focus"), 0)
      Quickshell.executed = []
      up(100, 10, 600)
      compare(calls("omamobile.switcher"), 1, "at rest: recent apps, once"); compare(calls("hl.dsp.focus"), 0)
    }

    function test_password_prompt_blocks_recents_and_home_from_pill_and_dock() {
      zones({ app: true })
      harness.passwordPromptOpen = true
      up(280, 10, 0)
      compare(calls("omamobile.switcher"), 0, "long swipe blocked over password prompt")
      compare(calls("hl.dsp.focus"), 0, "nor falls through to home")
      up(100, 10, 600)
      compare(calls("omamobile.switcher"), 0, "hold blocked over password prompt")
      zones({})
      swipeUp(find(harness, "dock"), 80, 48)
      compare(calls("omamobile.switcher"), 0, "dock swipe blocked over password prompt")
      harness.passwordPromptOpen = false
      zones({ app: true })
      up(280, 10, 0)
      compare(calls("omamobile.switcher"), 1, "normal once password prompt closes")
    }

    function test_letting_go_early_stays_and_a_flick_goes_home() {
      zones({ app: true })
      up(36, 12, 160); compare(calls("hl.dsp.focus"), 0, "short and at rest: stays")
      up(44, 5, 0, 3); compare(calls("hl.dsp.focus"), 1, "a flick, short too: home")
      up(120, 8, 0); compare(calls("hl.dsp.focus"), 2)
    }

    // Open windows for the slides: a, then b, then c came to the front.
    function openApps(names) {
      ToplevelManager.activeToplevel = null
      var list = names.map(function(n, i) {
        var w = { appId: n }
        w.activate = function() { ToplevelManager.activeToplevel = w; harness.appOnScreen = true }
        return w
      })
      ToplevelManager.toplevels.values = list
      Hyprland.toplevels.values = list.map(function(w, i) { return { wayland: w, workspace: { id: w.appId === "beside" ? 1 : i + 1 } } })
      list.forEach(function(w) { ToplevelManager.activeToplevel = w })
      return list
    }
    function front() { return ToplevelManager.activeToplevel ? ToplevelManager.activeToplevel.appId : "" }
    function slide(name, dx, dy) {
      var item = find(harness, name)
      var x = item.width / 2 - dx / 2, y = item.height / 2
      var t = touchEvent(item)
      t.press(0, item, x, y).commit()
      for (var i = 1; i <= 12; i++) { t.move(0, item, x + dx * i / 12, y + (dy || 0) * i / 12).commit(); wait(5) }
      t.release(0, item, x + dx, y + (dy || 0)).commit()
      wait(30)
    }

    function test_a_slide_goes_back_through_the_apps_and_forward_again() {
      zones({ app: true })
      openApps(["a", "b", "c"])
      slide("pillStrip", 200); compare(front(), "b"); compare(ticks(), 1, "a tick")
      slide("pillStrip", 200); compare(front(), "a", "the second slide goes further back")
      slide("pillStrip", 200); compare(front(), "a", "there is no more"); compare(ticks(), 2, "and no tick for it")
      slide("pillStrip", -200); compare(front(), "b")
      slide("keyboardStrip", -200); compare(front(), "c", "under the keyboard too")
      compare(calls("hl.dsp.focus"), 0, "never home"); compare(calls("omamobile.switcher"), 0)
    }
    // The still under the finger: `at` runs with the finger still down.
    function drag(dx, dy, at) {
      var item = find(harness, "pillStrip"), x = 200, y = item.height / 2, t = touchEvent(item)
      t.press(0, item, x, y).commit()
      for (var i = 1; i <= 12; i++) {
        t.move(0, item, x + dx * i / 12, y + dy * i / 12).commit()
        if (i === 6) find(harness, "followStill").hasContent = !!find(harness, "followStill").captureSource
        wait(5)
      }
      at(find(harness, "appFollow"), find(harness, "followStill"))
      t.release(0, item, x + dx, y + dy).commit()
    }
    function test_the_app_follows_the_finger() {
      zones({ app: true })
      var w = openApps(["n", "o"])
      Hyprland.focusedWorkspace = { toplevels: { values: [w[1]] } }
      drag(0, -110, function(f, s) { verify(f.visible); verify(s.scale < 0.9, s.scale); compare(s.captureSource.appId, "o") })
      compare(calls("hl.dsp.focus"), 0, "not before it is gone"); tryCompare(find(harness, "appFollow"), "visible", false); compare(calls("hl.dsp.focus"), 1)
      drag(30, 0, function(f, s) { verify(f.visible); verify(s.x > 5, s.x); wait(200) })
      compare(front(), "o", "too short"); tryCompare(find(harness, "appFollow"), "visible", false)
      drag(120, 0, function(f, s) { verify(s.x > 60, s.x); compare(f.before.appId, "n") })
      compare(front(), "o", "not before it is there"); tryCompare(find(harness, "appFollow"), "visible", false); compare(front(), "n")
      compare(find(harness, "followStill").captureSource, null, "no still kept")
      // Two apps on the screen: nothing to draw, and the swipe still works.
      Quickshell.executed = []
      Hyprland.focusedWorkspace = { toplevels: { values: w } }
      drag(0, -110, function(f) { verify(!f.visible) })
      compare(calls("hl.dsp.focus"), 1)
      Hyprland.focusedWorkspace = { toplevels: { values: [] } }
    }
    function test_after_another_way_to_an_app_the_order_starts_over() {
      zones({ app: true })
      var w = openApps(["d", "e", "f"])
      slide("pillStrip", 200); compare(front(), "e")
      w[0].activate()
      slide("pillStrip", 200); compare(front(), "e", "the app before d")
    }
    function test_short_or_slanted_is_no_slide() {
      zones({ app: true })
      openApps(["g", "h"])
      slide("pillStrip", 20); compare(front(), "h")
      slide("pillStrip", 60, -80); compare(front(), "h"); compare(calls("hl.dsp.focus"), 1, "a slanted swipe up goes home")
    }
    function test_a_slow_slide_needs_two_fifths_of_the_way() {
      zones({ app: true })
      openApps(["p", "q"])
      drag(120, 0, function() { wait(200) }); compare(front(), "q", "slow and short: stays")
      drag(200, 0, function() { wait(200) }); compare(front(), "p", "slow and far")
    }
    function test_apps_that_share_a_screen_count_each() {
      zones({ app: true })
      openApps(["i", "j", "beside", "k"])
      var w = ToplevelManager.toplevels.values
      w[0].activate()
      slide("pillStrip", 200); compare(front(), "k")
      slide("pillStrip", 200); compare(front(), "beside", "it shares i's screen")
      slide("pillStrip", 200); compare(front(), "j")
    }
    function test_from_the_dock_to_the_last_app() {
      openApps(["l", "m"])
      zones({})
      slide("dock", -120); compare(front(), "m"); compare(harness.appOnScreen, false, "left does nothing")
      ToplevelManager.activeToplevel = null
      slide("dock", 120); compare(front(), "m"); compare(calls("expand"), 0, "no tap")
      zones({ app: true })
    }
  }
}
