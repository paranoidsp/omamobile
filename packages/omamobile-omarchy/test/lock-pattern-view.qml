// SPDX-License-Identifier: MIT
// The lock's swipe pattern (patch 0153) under qmltestrunner;
// test/lock-pattern-view runs this against the patched Omarchy shell. A
// LockView as the lock Service makes it on a phone (keypad on), with the
// pattern's state set here as the Service sets it from the verifier, and
// what the view sends recorded. The patterns are throwaway test values.
import QtQuick
import QtTest
import Quickshell
import "plugins/lock"
import "plugins/lock/PatternModel.js" as PatternModel
import "TestEnv.js" as TestEnv

Item {
  id: harness
  width: 480
  height: 1040

  property string password: ""
  property var submitted: []
  property var patterns: []
  property var switches: []
  property int tooShort: 0
  property var view: null

  readonly property string home: TestEnv.HOME

  Component {
    id: lockComponent
    LockView {
      anchors.fill: parent
      keypad: true
      fingerprintConfigured: false
      inputEnabled: true
      loadBackground: false
      passwordText: harness.password
      patternOffered: true
      patternState: "ready"
      onPasswordTextEdited: function(value) { harness.password = value }
      onSubmitPassword: function(value) { harness.submitted = harness.submitted.concat([value]) }
      onSubmitPattern: function(digits) { harness.patterns = harness.patterns.concat([digits]) }
      onPatternTooShort: harness.tooShort += 1
      onPatternUsePasswordRequested: function(use) { harness.switches = harness.switches.concat([use]); patternUsePassword = use }
      onWakeRequested: displayDark = false
    }
  }

  function writeFile(rel, text) {
    var files = Quickshell.files
    files[home + "/" + rel] = text
    Quickshell.files = files
    Quickshell.diskChanged()
  }

  TestCase {
    id: test
    name: "LockPattern"
    when: windowShown

    function findAll(item, pred, out) {
      out = out || []
      if (!item) return out
      if (pred(item)) out.push(item)
      var kids = item.children || []
      for (var i = 0; i < kids.length; i++) findAll(kids[i], pred, out)
      return out
    }
    function byName(name) { return findAll(harness.view, function(i) { return i.objectName === name }) }
    function one(name) { var l = byName(name); verify(l.length > 0, "found " + name); return l[0] }
    function settle() { wait(400) }
    function texts() {
      return findAll(harness.view, function(i) { return i.visible && i.opacity > 0 && i.text !== undefined })
        .map(function(i) { return String(i.text) })
    }

    function swipeUp(item, x, y) {
      mousePress(item, x, y)
      for (var d = 10; d <= 200; d += 10) mouseMove(item, x, y - d, -1, Qt.LeftButton)
      mouseRelease(item, x, y - 200)
    }
    function toPin() { swipeUp(harness.view, 240, 700); settle() }

    // A stroke through dots (by number) on the grid, in small steps.
    function draw(dots) {
      var pad = one("lockPattern")
      var c = function(d) { return Qt.point(((d - 1) % 3 + 0.5) * pad.width / 3, (Math.floor((d - 1) / 3) + 0.5) * pad.height / 3) }
      var p = c(dots[0])
      mousePress(pad, p.x, p.y)
      for (var k = 1; k < dots.length; k++) {
        var a = c(dots[k - 1]), b = c(dots[k])
        for (var s = 1; s <= 8; s++) mouseMove(pad, a.x + (b.x - a.x) * s / 8, a.y + (b.y - a.y) * s / 8, -1, Qt.LeftButton)
      }
      var e = c(dots[dots.length - 1])
      mouseRelease(pad, e.x, e.y)
      settle()
    }

    function init() {
      harness.password = ""
      harness.submitted = []
      harness.patterns = []
      harness.switches = []
      harness.tooShort = 0
      Quickshell.vars = { HOME: harness.home, OMARCHY_PATH: harness.home + "/omarchy" }
      Quickshell.started = []
      Quickshell.executed = []
      Quickshell.responder = function(argv) { return null }
      writeFile(".local/state/omarchy/toggles/lock-hide-notification-text", "")
      writeFile(".local/state/omamobile/weather.json", "")
      writeFile(".config/omarchy/shell.json", "")
      writeFile(".local/state/omarchy/toggles/credential-password", "")
      harness.view = createTemporaryObject(lockComponent, harness)
      verify(harness.view)
      settle()
      toPin()
    }

    // A "Wrong pattern" line belongs to its attempt (seen on the OP7,
    // 2026-12-20: an old one showed on the next wake's grid). The rule is
    // PatternModel.keepFailure; Service.qml applies it when the screen goes
    // dark and when the verifier's state changes.
    function test_failure_belongs_to_attempt() {
      verify(PatternModel.keepFailure("ready", false), "kept while the grid stays up")
      verify(!PatternModel.keepFailure("ready", true), "a dark screen ends the attempt")
      verify(!PatternModel.keepFailure("wait", false), "a wait shows its countdown, then a clean grid")
      verify(!PatternModel.keepFailure("password", false))
      verify(!PatternModel.keepFailure("unset", false))
      var xhr = new XMLHttpRequest()
      xhr.open("GET", Qt.resolvedUrl("plugins/lock/Service.qml"), false)
      xhr.send()
      var src = xhr.responseText
      var body = function(name) {
        var at = src.indexOf("function " + name + "(")
        verify(at >= 0, name + " is in Service.qml")
        return src.slice(at, src.indexOf("\n  }\n", at))
      }
      verify(/keepFailure\(patternState, true\)\) patternFailure = ""/.test(body("markDark")),
             "markDark clears the line")
      verify(/keepFailure\(s\.state, false\)\) patternFailure = ""/.test(body("applyPatternState")),
             "a state change clears the line")
    }

    function test_model() {
      compare(PatternModel.between(1, 3), 2)
      compare(PatternModel.between(1, 9), 5)
      compare(PatternModel.between(7, 3), 5)
      compare(PatternModel.between(1, 6), 0, "a knight's move has no dot between")
      compare(PatternModel.between(2, 3), 0)
      var s = []
      ;[1, 3, 9].forEach(function(d) { s = PatternModel.extend(s, d) })
      compare(PatternModel.digits(s), "12369", "dots passed straight over are taken")
      s = PatternModel.extend(PatternModel.extend([5], 1), 9)
      compare(PatternModel.digits(s), "519", "a taken dot is not taken again")
      compare(PatternModel.extend([1, 2], 2).length, 2)
      compare(PatternModel.dotAt(50, 50, 300), 1)
      compare(PatternModel.dotAt(150, 150, 300), 5)
      compare(PatternModel.dotAt(100, 100, 300), 0, "the corner between dots takes none")
      compare(PatternModel.parseState("wait 30").wait, 30)
      compare(PatternModel.parseState("password boot").reason, "boot")
      compare(PatternModel.parseState("ready").state, "ready")
      compare(PatternModel.parseState("").state, "unset", "no answer: the password")
      compare(PatternModel.parseState("READY").state, "unset", "an unexpected answer: the password")
      compare(PatternModel.parseState("wait 0").state, "ready")
      verify(PatternModel.validDigits("14789"))
      verify(!PatternModel.validDigits("1478 9"))
      verify(!PatternModel.validDigits("1123"))
      verify(!PatternModel.validDigits("147"))
      verify(!PatternModel.validDigits("1;rm"))
    }

    function test_grid_replaces_the_pad() {
      verify(one("lockPattern").visible, "the grid shows")
      compare(one("lockKeypad").visible, false, "the PIN pad does not")
      compare(one("inputSwitch").visible, false, "no ABC/123 switch over the grid")
      verify(texts().indexOf("Draw your pattern") >= 0, "the field asks for the pattern")
      verify(one("lockPatternSwitch").visible)
      verify(texts().indexOf("Use password") >= 0)
      verify(one("lockEmergencyCall").visible, "the emergency call stays")
      var pad = one("lockPattern"), field = one("lockPinField")
      verify(field.y + field.height <= pad.y, "the field sits above the grid")
      verify(pad.y + pad.height <= harness.height, "the grid is on the screen")
    }

    function test_an_L_is_drawn_as_its_digits() {
      draw([1, 4, 7, 8, 9])
      compare(harness.patterns, ["14789"])
      compare(harness.submitted, [], "nothing goes to the password")
    }

    function test_passing_over_a_dot_takes_it() {
      draw([1, 3, 9, 7])
      compare(harness.patterns, ["1236987"])
    }

    function test_a_tick_per_dot() {
      draw([1, 2, 3, 6])
      var ticks = Quickshell.executed.filter(function(a) { return a.join(" ").indexOf("fbcli -E button-pressed") >= 0 })
      compare(ticks.length, 4)
    }

    function test_too_short_is_not_sent() {
      draw([1, 2, 3])
      compare(harness.patterns, [])
      compare(harness.tooShort, 1)
    }

    function test_wrong_pattern_shakes_and_clears() {
      draw([1, 5, 9, 6])
      harness.view.patternFailure = PatternModel.failureText(false)
      harness.view.patternSerial += 1
      settle()
      verify(texts().indexOf("Wrong pattern") >= 0)
      verify(one("lockPattern").error, "the stroke turns red")
      wait(1000)
      compare(one("lockPattern").sequence.length, 0, "and clears")
    }

    function test_wait_counts_down_and_disables_the_grid() {
      harness.view.patternState = "wait"
      harness.view.patternWait = 25
      settle()
      verify(texts().indexOf("Try again in 25 s") >= 0)
      compare(one("lockPattern").enabled, false)
      draw([1, 4, 7, 8])
      compare(harness.patterns, [], "no stroke while waiting")
      harness.view.patternWait = 300
      settle()
      verify(texts().indexOf("Try again in 5 min") >= 0)
      verify(one("lockPatternSwitch").visible, "the password is one tap away while waiting")
    }

    function test_use_password_and_back() {
      mouseClick(one("lockPatternSwitch"))
      settle()
      compare(harness.switches, [true])
      compare(one("lockPattern").visible, false)
      verify(one("lockKeypad").visible, "the PIN pad is back")
      verify(texts().indexOf("Use pattern") >= 0)
      verify(texts().indexOf("Enter PIN") >= 0)
      mouseClick(one("lockPatternSwitch"))
      settle()
      verify(one("lockPattern").visible, "and the grid again")
    }

    function test_password_due_says_why() {
      harness.view.patternOffered = false
      harness.view.patternState = "password"
      harness.view.patternReason = "boot"
      settle()
      compare(one("lockPattern").visible, false)
      verify(one("lockKeypad").visible)
      compare(one("lockPatternSwitch").visible, false, "no way to the pattern while the password is due")
      verify(one("lockPatternReason").visible)
      compare(one("lockPatternReason").text, "Enter your password once after a restart, then the pattern unlocks")
      harness.view.patternReason = "lockout"
      compare(one("lockPatternReason").text, "Too many wrong patterns. Enter your password")
      var note = one("lockPatternReason"), field = one("lockPinField")
      verify(note.y + note.height <= field.y, "the reason sits above the field")
    }

    // Every line over the field, and the small clock over them all (0156): on
    // the OP7 the reason lay across the clock's digits (2026-12-22).
    function test_the_clock_is_above_every_line_data() {
      var rows = []
      var sizes = [{ n: "7", w: 432, h: 936 }, { n: "10a", w: 360, h: 808 }, { n: "small", w: 360, h: 720 }]
      for (var i = 0; i < sizes.length; i++)
        for (var pad = 0; pad < 2; pad++)
          for (var finger = 0; finger < 3; finger++)
            for (var why = 0; why < 2; why++)
              rows.push({ tag: sizes[i].n + (pad ? " pad" : " letters") + ["", " finger", " no reader"][finger] + (why ? " reason" : ""),
                          w: sizes[i].w, h: sizes[i].h, pad: !!pad, finger: finger, why: !!why })
      return rows
    }
    function test_the_clock_is_above_every_line(data) {
      harness.width = data.w
      harness.height = data.h
      var v = harness.view
      v.fingerprintConfigured = data.finger > 0
      v.fingerprintUnavailable = data.finger === 2
      v.patternOffered = false
      v.patternState = data.why ? "password" : "off"
      v.patternReason = data.why ? "boot" : ""
      settle()
      if (v.padShown !== data.pad) { mouseClick(one("inputSwitch")); settle() }
      compare(v.padShown, data.pad)
      var y = function(name) { var i = one(name); return i.mapToItem(v, 0, 0).y }
      var lines = ["lockPatternReason", "keypadFingerprintHint", "fingerprintUnavailableNotice"].filter(function(n) { return one(n).visible })
      compare(lines.length, (data.why ? 1 : 0) + (data.finger > 0 ? 1 : 0))
      var clock = one("lockPinClock"), below = y("lockPinClock") + clock.height
      verify(clock.visible)
      verify(y("lockPinClock") >= v.pinClockTop, "below the status line")
      lines.push("lockPinField")
      for (var i = 0; i < lines.length; i++) {
        verify(below <= y(lines[i]), lines[i] + " at " + y(lines[i]) + ", what is above it ends at " + below)
        below = y(lines[i]) + one(lines[i]).height
      }
      if (data.pad) verify(below <= y("lockKeypad"), "the pad is under the field")
    }

    // While the screen is recorded (0159) no touch shows, and everything works.
    function keyColors() {
      return findAll(one("lockKeypad"), function(i) { return i.modelData !== undefined }).map(function(i) { return String(i.color) })
    }
    function test_a_recording_shows_no_pressed_key() {
      harness.view.patternOffered = false
      harness.view.patternState = "unset"
      settle()
      var pad = one("lockKeypad"), rest = keyColors()
      compare(rest.length, 12)
      mousePress(pad, pad.key / 2, pad.key / 2)
      verify(keyColors()[0] !== rest[0], "without a recording the key lights up")
      mouseRelease(pad, pad.key / 2, pad.key / 2)
      harness.view.filmed = true
      settle()
      for (var i = 0; i < 12; i++) {
        var x = (i % 3) * (pad.key + pad.gap) + pad.key / 2, y = Math.floor(i / 3) * (pad.key + pad.gap) + pad.key / 2
        mousePress(pad, x, y)
        compare(keyColors(), rest, "key " + i + " looks as before")
        mouseRelease(pad, x, y)
      }
      compare(harness.submitted, ["1123456780"], "the keys still type, and Backspace takes one back")
      harness.view.filmed = false
      mousePress(pad, pad.key / 2, pad.key / 2)
      verify(keyColors()[0] !== rest[0], "and light up again after it")
      mouseRelease(pad, pad.key / 2, pad.key / 2)
    }

    function test_a_recording_shows_no_stroke() {
      harness.view.filmed = true
      settle()
      var pad = one("lockPattern")
      mousePress(pad, pad.width / 6, pad.height / 6)
      for (var s = 1; s <= 8; s++) mouseMove(pad, pad.width / 6, pad.height / 6 + pad.height / 3 * s / 8, -1, Qt.LeftButton)
      compare(pad.sequence.length, 2, "the dots are taken")
      for (var d = 1; d <= 9; d++) compare(one("patternDot" + d).taken, false, "dot " + d + " doesn't show it")
      compare(findAll(pad, function(i) { return i.getContext !== undefined })[0].visible, false, "no line")
      mouseRelease(pad, pad.width / 6, pad.height / 2)
      settle()
      harness.view.filmed = false
      draw([1, 4, 7, 8])
      compare(harness.patterns, ["1478"])
    }

    function test_a_recording_holds_the_keyboard_back() {
      var shown = function(v) {
        return Quickshell.executed.filter(function(a) { return a.indexOf("SetVisible") >= 0 && a[a.length - 1] === v }).length
      }
      harness.view.patternOffered = false
      harness.view.patternState = "unset"
      harness.view.filmed = true
      settle()
      mouseClick(one("inputSwitch"))
      wait(600)
      compare(shown("true"), 0, "no on-screen keyboard while it records")
      verify(shown("false") > 0, "an open one is folded")
      harness.view.filmed = false
      wait(600)
      verify(shown("true") > 0, "it comes when the recorder has ended")
      harness.view.filmed = true
      settle()
      var before = shown("true")
      harness.view.filmedLong = true
      wait(600)
      verify(shown("true") > before, "and after the longest wait, so nobody is locked out")
    }

    function test_the_lock_looks_for_a_recording_when_it_begins() {
      var xhr = new XMLHttpRequest()
      xhr.open("GET", Qt.resolvedUrl("plugins/lock/Service.qml"), false)
      xhr.send()
      var src = xhr.responseText, at = src.indexOf("function beginLock(")
      var body = src.slice(at, src.indexOf("\n  }\n", at))
      verify(body.indexOf("lockRequested = true") > 0)
      verify(body.indexOf("filmingFile.reload()") > body.indexOf("lockRequested = true"), "locked first, then the file is read")
      verify(/onFilmedChanged: if \(filmed\) .*"omamobile-screenrecord", "locked", String\(Date.now\(\)\)/.test(src), "it stops the recording itself")
    }

    // Patch 0165. The keyboard says when it is open; whoever asked for it, it
    // goes while the pattern, the pad or the glance is up, and never while
    // the password field is.
    function keyboardSays(open) {
      var r = harness.view.resources
      for (var i = 0; i < r.length; i++) {
        if (r[i].objectName !== "lockKeyboardWatch") continue
        verify(r[i].running, "the lock follows the keyboard")
        compare(r[i].command, ["omamobile-osk-watch"])
        r[i].stdout.read("visible " + open)
        return
      }
      fail("no lockKeyboardWatch")
    }
    function keyboardAsks() {
      var l = Quickshell.executed.filter(function(a) { return a.indexOf("SetVisible") >= 0 }).map(function(a) { return a[a.length - 1] })
      Quickshell.executed = []
      return l
    }
    function test_no_keyboard_over_the_pattern() {
      settle()
      keyboardAsks()
      for (var i = 0; i < 3; i++) {
        keyboardSays(true)
        wait(50)
        compare(keyboardAsks(), ["false"], "folded at once, each time it comes")
        keyboardSays(false)
        wait(600)
        compare(keyboardAsks(), [], "and left alone when it is gone")
      }
      keyboardSays(true)
      wait(1000)
      verify(keyboardAsks().length >= 2, "asked again while it stays")
      keyboardSays(false)
      harness.view.wakeSerial += 1
      settle()
      keyboardAsks()
      keyboardSays(true)
      wait(50)
      compare(keyboardAsks(), ["false"], "nor over the glance")
      harness.view.inputEnabled = false
      keyboardAsks()
      wait(600)
      compare(keyboardAsks(), [], "unlocked: the keyboard is none of its business")
    }
    function test_stuck_keyboard_backs_off_and_gives_up() {
      settle()
      // a Timer is a resource of the view, not one of its child items
      var timer = [].filter.call(harness.view.resources, function(r) { return r.objectName === "lockKeyboardAway" })[0]
      verify(timer !== undefined, "found lockKeyboardAway")
      compare(timer.repeat, false, "backoff timer is single-shot, not infinite 400 ms polling")
      compare(harness.view.keyboardFoldDelays, [400, 800, 1600, 3200])
      keyboardAsks()
      keyboardSays(true)
      wait(50)
      compare(keyboardAsks(), ["false"], "attempt 1 folds immediately")
      compare(harness.view.keyboardFoldAttempts, 1)
      compare(timer.interval, 400)
      compare(timer.running, true)
      // Wait for remaining 4 backoff retries (400+800+1600+3200 = 6000 ms).
      tryCompare(harness.view, "keyboardFoldAttempts", 4, 5000)
      tryCompare(timer, "running", false, 4500)
      compare(timer.interval, 3200)
      compare(keyboardAsks().length, 4, "total 5 folds (1 immediate + 4 retries)")
      // Confirm zero further polling after giving up.
      wait(1200)
      compare(keyboardAsks(), [], "no more SetVisible calls once capped")
      compare(timer.running, false)
      // Waking the screen resets the backoff budget for one fresh cycle.
      harness.view.wakeSerial += 1
      wait(50)
      // the glance's own fold on wake may ask too
      var asked = keyboardAsks()
      verify(asked.length > 0 && asked.every(function(a) { return a === "false" }), "wake folds at once")
      compare(harness.view.keyboardFoldAttempts, 1)
      compare(timer.interval, 400)
      // Closing the keyboard stops the timer and resets cleanly.
      keyboardSays(false)
      wait(50)
      compare(timer.running, false)
      compare(harness.view.keyboardFoldAttempts, 0)
    }
    // The cap of the folds is for the pattern and the pad only: after it has
    // given up on a stuck keyboard the password still gets one, on a tap in the
    // field and after the screen went off and on.
    function test_after_giving_up_the_password_still_gets_its_keyboard() {
      writeFile(".local/state/omarchy/toggles/credential-password", "1\n")
      settle()
      keyboardAsks()
      keyboardSays(true)                                   // and it never closes
      tryCompare(harness.view, "keyboardFoldAttempts", 4, 6000)
      wait(3600)
      keyboardAsks()
      wait(1200)
      compare(keyboardAsks(), [], "given up")
      harness.view.patternUsePassword = true
      wait(700)
      var asked = keyboardAsks()
      verify(asked.length > 0 && asked.every(function(x) { return x === "true" }), "the field asks for it: " + asked)
      // a fold of before obeyed very late closes it: a tap in the field
      wait(2100)
      keyboardSays(false)
      wait(100)
      keyboardAsks()
      mouseClick(one("lockPinField"))
      wait(100)
      verify(keyboardAsks().indexOf("true") >= 0, "a tap in the field asks for it")
      // screen off and on
      keyboardSays(true)
      harness.view.wakeSerial += 1
      settle()
      var glance = one("lockGlanceView").parent
      if (glance.showing) {                                // the screen came on: the glance, then a swipe up
        swipeUp(harness.view, harness.view.width / 2, harness.view.height - 100)
        tryCompare(glance, "showing", false, 2000)
      }
      wait(700)
      asked = keyboardAsks()
      verify(asked.indexOf("true") >= 0, "the field comes back with its keyboard: " + asked)
      mouseClick(one("lockPinField"))
      wait(100)
      asked = keyboardAsks()
      verify(asked.indexOf("true") >= 0, "and a tap asks again: " + asked)
      writeFile(".local/state/omarchy/toggles/credential-password", "")
    }

    function test_the_password_always_has_its_keyboard() {
      writeFile(".local/state/omarchy/toggles/credential-password", "1\n")
      var ways = [function() { harness.view.patternUsePassword = true },
                  function() { harness.view.patternState = "password"; harness.view.patternOffered = false }]
      for (var i = 0; i < ways.length; i++) {
        harness.view.patternUsePassword = false
        harness.view.patternOffered = true
        settle()
        keyboardSays(true)
        wait(50)
        ways[i]()
        keyboardAsks()
        wait(600)
        compare(keyboardAsks(), ["true"], "it is asked for, and no fold comes after")
        keyboardSays(false)                                // the fold from before arrived late
        wait(600)
        compare(keyboardAsks(), ["true"], "asked for again")
        keyboardSays(true)
        wait(2100)
        compare(keyboardAsks(), [], "an open one stays")
        keyboardSays(false)
        wait(600)
        compare(keyboardAsks(), [], "put away by hand it stays away, until a tap")
      }
      writeFile(".local/state/omarchy/toggles/credential-password", "")
    }

    function test_no_pattern_is_the_old_lock() {
      harness.view.patternOffered = false
      harness.view.patternState = "unset"
      settle()
      compare(one("lockPattern").visible, false)
      compare(one("lockPatternSwitch").visible, false)
      compare(one("lockPatternReason").visible, false)
      verify(one("lockKeypad").visible)
      verify(one("inputSwitch").visible)
    }

    function test_a_computer_lock_never_shows_the_grid() {
      harness.view.keypad = false
      settle()
      compare(one("lockPattern").visible, false)
      compare(one("lockPatternSwitch").visible, false)
    }
  }
}
