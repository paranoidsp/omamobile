// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "box" as Box

// test/volume-box: the real VolumeBox.qml on a screen of the test's size.
ShellRoot {
  id: shell

  component Sink: QtObject {
    property string name
    property QtObject audio: QtObject { property real volume: 0.5; property bool muted: false }
  }
  Sink { id: media; name: "omamobile.role.media" }
  Sink { id: ring; name: "omamobile.role.ring" }
  Sink { id: alarm; name: "omamobile.role.alarm" }
  Sink { id: call; name: "omamobile.role.call" }
  QtObject {
    id: pipes
    property var nodes: [media, ring, alarm, call]
    property string busy: ""
    function node(name) { return nodes.filter(function(n) { return n.name === name })[0] || null }
    function playing(role) { return role === busy }
  }

  FloatingWindow {
    implicitWidth: 1040; implicitHeight: 1040; color: "black"
    Item {
      id: screen
      width: 480; height: 1040
      Rectangle { anchors.fill: parent; color: "#303030" }
      Box.VolumeBox { id: box; anchors.fill: parent; pipes: pipes }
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
    ;["modeButton", "moreButton", "mode-ring", "mode-vibrate", "mode-silent", "settingsButton", "slider-media", "slider-ring", "slider-alarm", "slider-call"].forEach(function(n) {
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
    function go() {
      box.modeLine("slider yes"); box.modeLine("mode ring")
      check("closed at first", !shell.find(screen, "volumeBox"))
      check("a key opens it", box.key("up") === "ok" && !!shell.find(screen, "volumeBox"))
      check("with the level the key leads to", box.percentOf("media") === 55, box.percentOf("media"))
      check("with a slider: the mode, no three buttons", !!shell.find(screen, "modeButton") && !shell.find(screen, "mode-ring"))
      wait(300); shell.whole("first press"); shell.shot("first-press")
      box.level("media 65"); check("the next level", box.percentOf("media") === 65)
      check("a level of nothing known is refused", box.level("bass 20") === "no" && box.level("media x") === "no")

      // a drag: the sink follows, one command at the end
      var s = shell.find(screen, "slider-media")
      mousePress(s, s.width * 0.5, 28)
      for (var i = 0; i < 12; i++) mouseMove(s, s.width * (0.5 + i * 0.02), 28)
      check("a drag moves the sink", media.audio.volume > 0.6 && media.audio.volume < 0.85, media.audio.volume)
      wait(200); check("and starts nothing", shell.called().indexOf("omamobile-volume") < 0, shell.called())
      wait(3300); check("it stays under a finger", box.opened)
      mouseRelease(s, s.width * 0.72, 28); wait(300)
      check("one save at the end", shell.called().split("omamobile-volume set media ").length === 2, shell.called())
      check("in whole percent", Math.abs(media.audio.volume * 100 - Math.round(media.audio.volume * 100)) < 1e-6)

      // the mode button steps, as the tile
      tap("modeButton"); wait(200)
      check("the mode button: vibrate", box.mode === "vibrate" && shell.called().indexOf("omamobile-ring-mode set vibrate --quiet") > 0, shell.called())
      box.modeLine("mode ring"); check("the slider moved: the box says so", box.mode === "ring")

      tap("moreButton"); wait(300)
      check("open: four volumes", ["media", "ring", "alarm", "call"].every(function(r) { return !!shell.find(screen, "slider-" + r) }))
      check("open: the three modes and Sound settings", !!shell.find(screen, "mode-silent") && !!shell.find(screen, "settingsButton"))
      shell.whole("open"); shell.shot("open")
      ;["ring", "alarm", "call"].forEach(function(r) { var i = shell.find(screen, "slider-" + r); t.mouseClick(i, i.width * 0.7, 28) })
      wait(300)
      check("each can be tapped", [ring, alarm, call].every(function(n) { return n.audio.volume !== 0.5 }))
      check("each is saved", ["ring", "alarm", "call"].every(function(r) { return shell.called().indexOf("omamobile-volume set " + r) > 0 }))
      var a = shell.find(screen, "slider-alarm"); mousePress(a, a.width * 0.6, 28); mouseMove(a, 70, 28); mouseMove(a, 60, 28); mouseRelease(a, 60, 28)
      check("alarms never under their floor", box.percentOf("alarm") === 10, box.percentOf("alarm"))
      check("a key while open keeps it open", box.key("down") === "ok" && box.expanded)
      tap("mode-silent"); wait(400)
      check("silent: the ringtone's slider says so", box.mode === "silent" && box.silenced("ring") === "Silent"); shell.shot("silent")
      tap("mode-ring")

      wait(500); shell.sh("echo touch >>$HOME/touches"); wait(700)
      check("a touch beside it closes it", !box.opened)
      box.key("up"); wait(2000); check("still there after 2 s", box.opened); wait(1500); check("gone after 3 s", !box.opened && !shell.find(screen, "volumeBox"))
      box.key("peek"); box.key("hide"); check("the screenshot's keys take it away", !box.opened)

      // no physical slider
      box.modeLine("slider no"); var before = box.percentOf("media"); box.key("peek")
      check("a peek changes no level", box.percentOf("media") === before)
      wait(200)
      check("no slider on the phone: three buttons at the first press", !!shell.find(screen, "mode-ring") && !!shell.find(screen, "mode-vibrate") && !!shell.find(screen, "mode-silent") && !shell.find(screen, "modeButton"))
      shell.whole("no slider"); shell.shot("no-slider")
      tap("mode-vibrate"); wait(200); check("and they set the mode", box.mode === "vibrate" && !box.expanded)
      box.close(); box.modeLine("mode ring"); box.modeLine("slider yes")

      // muted
      media.audio.muted = true; box.key("down"); wait(200)
      check("muted: it says so", box.silenced("media") === "Muted"); shell.shot("muted")
      box.key("up"); check("volume up ends that", !media.audio.muted); box.close()

      // a call
      box.inCall = true; var c = box.percentOf("call"); box.key("up")
      check("in a call the call's volume, its level not guessed", box.role === "call" && box.percentOf("call") === c)
      box.level("call 80"); box.expand(); wait(200)
      check("and first in the open box", box.roles[0] === "call" && box.percentOf("call") === 80); shell.shot("call")
      box.close(); box.inCall = false; box.say("call", -1)
      pipes.busy = "alarm"; box.key("up"); check("an alarm plays: its volume", box.role === "alarm"); box.close(); pipes.busy = ""

      box.ringing = true; check("a call rings: no box for the key that silences it", box.key("peek") === "not now" && !box.opened); box.ringing = false

      // the lock
      shell.sh("echo true >$HOME/locked"); wait(300); box.key("up"); wait(400); box.expand(); wait(200)
      check("over the lock: volumes and mode, no way into Settings", box.locked && !!shell.find(screen, "slider-ring") && !!shell.find(screen, "mode-ring") && !shell.find(screen, "settingsButton"))
      box.openSettings(); wait(200); check("not even when asked", shell.called().indexOf("omamobile-settings") < 0); shell.shot("lock"); box.close()
      shell.sh("echo false >$HOME/locked"); wait(300)

      // on its side
      screen.width = 1040; screen.height = 480
      box.key("up"); wait(200); shell.whole("on its side"); shell.shot("side")
      box.expand(); wait(300); shell.whole("on its side, open"); shell.shot("side-open")
      check("on its side: Sound settings too", !!shell.find(screen, "settingsButton"))
      tap("settingsButton"); wait(300)
      check("it opens the Sound page and the box goes", shell.called().indexOf("omamobile-settings --page sound") > 0 && !box.opened)
      box.modeLine("slider no"); box.key("up"); wait(200); shell.whole("on its side, no slider"); box.close()

      pipes.nodes = []; check("no role volumes: Omarchy's bar", box.key("up") === "no" && box.level("media 40") === "no")
      check("all done", true)
    }
  }
  Timer { interval: 1500; running: true; onTriggered: { try { t.go() } catch (e) { shell.check("the test ran to its end", false, e + " " + e.stack) } Qt.quit() } }
}
