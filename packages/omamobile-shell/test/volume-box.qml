// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "box" as Box

// test/volume-box: the real VolumeBox.qml on a screen of the test's size.
ShellRoot {
  id: shell

  // omamobile-volume's line, as it stands
  property var now: ({ serving: true, open: false, expanded: false, role: "media", now: "media", levels: { media: 50, ring: 40, alarm: 70, call: 60 },
                       floors: { media: 0, ring: 0, alarm: 10, call: 0 }, muted: [], ringing: false, inCall: false, ack: 0 })
  function says(changes) { now = Object.assign({}, now, changes); box.hear(JSON.stringify(now)) }
  function level(role, percent) { var l = Object.assign({}, now.levels); l[role] = percent; return { levels: l } }

  FloatingWindow {
    implicitWidth: 1040; implicitHeight: 1040; color: "black"
    Item {
      id: screen
      width: 480; height: 1040
      Rectangle { anchors.fill: parent; color: "#303030" }
      Box.VolumeBox { id: box; anchors.fill: parent }
    }
  }

  Process { id: helper }
  function sh(text) { helper.running = false; helper.command = ["sh", "-c", text]; helper.running = true }
  FileView { id: calls; path: Quickshell.env("CALLS"); blockLoading: true }
  function called() { calls.reload(); calls.waitForJob(); return String(calls.text()) }

  function find(item, name) {
    if (!item || !item.visible) return null
    if (item.objectName === name) return item
    for (var i = 0; i < item.children.length; i++) { var f = find(item.children[i], name); if (f) return f }
    return null
  }
  function check(what, good, why) { console.log((good ? "ok - " : "not ok - ") + what + (good || why === undefined ? "" : ": " + why)) }
  function at(item) { var p = item.mapToItem(screen, 0, 0); return { x: p.x, y: p.y, w: item.width, h: item.height } }
  function whole(what) {
    var b = find(screen, "volumeBox"), r = b ? at(b) : null
    check(what + ": all of it on the screen", !!r && r.x >= 0 && r.y >= 0 && r.x + r.w <= screen.width && r.y + r.h <= screen.height, JSON.stringify(r))
    var small = []
    ;["modeButton", "moreButton", "mode-ring", "mode-vibrate", "mode-silent", "settingsButton", "upright", "slider-media", "slider-ring", "slider-alarm", "slider-call"].forEach(function(n) {
      var i = find(screen, n); if (i && (i.height < 56 || i.width < 56)) small.push(n)
      if (i && r && (at(i).x < r.x || at(i).x + i.width > r.x + r.w + 0.5 || at(i).y + i.height > r.y + r.h + 0.5)) small.push(n + " sticks out")
    })
    check(what + ": every target is 56 px or more, inside the box", small.length === 0, small.join(", "))
  }
  function shot(name) {
    var out = Quickshell.env("OUT")
    if (!out) return
    var done = false
    screen.grabToImage(function(r) { r.saveToFile(out + "/" + name + ".png"); done = true })
    for (var i = 0; i < 40 && !done; i++) t.wait(50)
  }

  TestCase {
    id: t
    when: false
    function tap(name) { var i = shell.find(screen, name); if (!i) { shell.check("there is a " + name, false); return } mouseClick(i, i.width / 2, i.height / 2) }
    function upright(share) { var i = shell.find(screen, "upright"); return i.height * (1 - share) }
    function go() {
      box.modeLine("slider yes"); box.modeLine("mode ring"); wait(200)
      check("closed at first", !shell.find(screen, "volumeBox"))
      shell.says({}); check("and while nobody presses", box.available && !shell.find(screen, "volumeBox"))
      shell.says({ open: true }); wait(100)
      check("a press: one upright slider, the mode above, the rest below", ["upright", "modeButton", "moreButton"].every(function(n) { return !!shell.find(screen, n) }) && !shell.find(screen, "slider-media"))
      var m = shell.at(shell.find(screen, "modeButton")), u = shell.at(shell.find(screen, "upright")), r = shell.at(shell.find(screen, "moreButton"))
      check("in that order, upright", m.y < u.y && u.y < r.y && u.h > 2 * u.w, JSON.stringify([m, u, r]))
      wait(300); shell.whole("first press"); shell.shot("first-press")
      check("slim", shell.find(screen, "volumeBox").width < 90, shell.find(screen, "volumeBox").width)
      shell.says(shell.level("media", 65)); check("it draws what it is told", box.percentOf("media") === 65)
      box.hear("not json"); box.hear("{}"); check("and nothing else", box.percentOf("media") === 65 && box.opened)

      // a finger
      var s = shell.find(screen, "upright"), x = s.width / 2
      mousePress(s, x, upright(0.5)); for (var i = 1; i <= 10; i++) mouseMove(s, x, upright(0.5 + i * 0.02))
      check("a drag: the slider is under the finger", Math.abs(box.percentOf("media") - 70) <= 1, box.percentOf("media"))
      shell.says(Object.assign(shell.level("media", 55), { ack: 1 }))
      check("an old answer doesn't move it", Math.abs(box.percentOf("media") - 70) <= 1, box.percentOf("media"))
      mouseRelease(s, x, upright(0.7)); check("nor after the finger has gone", Math.abs(box.percentOf("media") - 70) <= 1)
      shell.says(Object.assign(shell.level("media", 71), { ack: box.asked })); check("the answer to the last one does", box.percentOf("media") === 71 && !box.finger)
      wait(300); var told = shell.called()
      check("hold, the levels, release", /tell hold\n(.*\n)*tell set media \d+ \d+\n(.*\n)*tell release/.test(told) && (told.match(/tell set media/g) || []).length >= 10, told)

      tap("modeButton"); wait(200)
      check("the mode button: vibrate", box.mode === "vibrate" && shell.called().indexOf("omamobile-ring-mode set vibrate --quiet") > 0, shell.called())
      box.modeLine("mode ring"); check("the slider moved: the box says so", box.mode === "ring")

      tap("moreButton"); wait(200); check("the rest is asked for", shell.called().indexOf("tell expand") > 0)
      shell.says({ expanded: true }); wait(300)
      check("open: four volumes, no upright one", ["media", "ring", "alarm", "call"].every(function(r) { return !!shell.find(screen, "slider-" + r) }) && !shell.find(screen, "upright"))
      check("open: the three modes and Sound settings", !!shell.find(screen, "mode-silent") && !!shell.find(screen, "settingsButton"))
      shell.whole("open"); shell.shot("open")
      ;["ring", "alarm", "call"].forEach(function(r) { var i = shell.find(screen, "slider-" + r); t.mouseClick(i, i.width * 0.7, 28) })
      wait(300)
      check("each can be tapped", ["ring", "alarm", "call"].every(function(r) { return shell.called().indexOf("tell set " + r) > 0 }), shell.called())
      var a = shell.find(screen, "slider-alarm"); mousePress(a, a.width * 0.6, 28); mouseMove(a, 70, 28); mouseMove(a, 60, 28); mouseRelease(a, 60, 28)
      check("alarms never under their floor", box.percentOf("alarm") === 10, box.percentOf("alarm"))
      tap("mode-silent"); wait(400)
      check("silent: the ringtone's slider says so", box.mode === "silent" && box.silenced("ring") === "Silent"); shell.shot("silent")
      tap("mode-ring"); shell.says({ ack: box.asked })

      wait(500); shell.sh("echo touch >>$HOME/touches"); wait(700)
      check("a touch beside it closes it", shell.called().indexOf("tell close") > 0)
      shell.says({ open: false, expanded: false }); check("gone", !shell.find(screen, "volumeBox"))

      shell.says({ open: true, muted: ["media"] }); wait(200); check("muted: it says so", box.silenced("media") === "Muted"); shell.shot("muted")
      shell.says({ open: false, muted: [] })
      shell.says(Object.assign(shell.level("call", 20), { open: true, role: "call", now: "call", inCall: true })); wait(200)
      check("a call: Calls", box.role === "call" && box.percentOf("call") === 20); shell.shot("call"); shell.says({ open: false, inCall: false, now: "media" })
      var d = JSON.parse(box.state()).drawn, l = d.length
      check("what was drawn is on record", d[l - 1].length === 1 && d[l - 2][1] === "call" && d[l - 2][2] === 20, JSON.stringify(d.slice(-3)))

      // the lock
      shell.sh("echo true >$HOME/locked"); wait(300); shell.says({ open: true, role: "media" }); wait(400); shell.says({ expanded: true }); wait(200)
      check("over the lock: volumes and mode, no way into Settings", box.locked && !!shell.find(screen, "slider-ring") && !!shell.find(screen, "mode-ring") && !shell.find(screen, "settingsButton"))
      box.openSettings(); wait(200); check("not even when asked", shell.called().indexOf("omamobile-settings") < 0); shell.shot("lock"); shell.says({ open: false, expanded: false })
      shell.sh("echo false >$HOME/locked"); wait(300)

      // on its side
      screen.width = 1040; screen.height = 480
      shell.says({ open: true }); wait(200); shell.whole("on its side"); shell.shot("side")
      shell.says({ expanded: true }); wait(300); shell.whole("on its side, open"); shell.shot("side-open")
      check("on its side: Sound settings too", !!shell.find(screen, "settingsButton"))
      tap("settingsButton"); wait(300)
      check("it opens the Sound page", shell.called().indexOf("omamobile-settings --page sound") > 0)
      shell.says({ serving: false }); check("no role volumes: no box", !box.opened && !shell.find(screen, "volumeBox"))
      check("all done", true)
    }
  }
  Timer { interval: 1500; running: true; onTriggered: { try { t.go() } catch (e) { shell.check("the test ran to its end", false, e + " " + e.stack) } Qt.quit() } }
}
