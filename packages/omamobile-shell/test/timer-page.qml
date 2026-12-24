// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "quicksettings" as QS
import "omamobile.bar/TimerModel.js" as Model

// For test/timer-page.
ShellRoot {
  id: shell
  FloatingWindow {
    implicitWidth: 412
    implicitHeight: 915
    Item {
      id: screen; width: 412; height: 915
      QS.QuickSettings { id: qs; anchors.fill: parent }
    }
  }
  TestEvent { id: finger }

  function named(item, name) {
    if (item.objectName === name) return item
    for (var i = 0; i < item.children.length; i++) { var r = named(item.children[i], name); if (r) return r }
    return null
  }
  function tap(name) {
    var b = named(screen, name)
    if (!b || !b.visible) { check(name + " is there", false); return }
    var p = b.mapToItem(screen, b.width / 2, b.height / 2)
    check(name + " is big enough and on the screen", b.width >= 44 && b.height >= 44 && p.y > 0 && p.y < screen.height)
    finger.mousePress(screen, p.x, p.y, Qt.LeftButton, 0, -1)
    finger.mouseRelease(screen, p.x, p.y, Qt.LeftButton, 0, -1)
  }
  function seconds() {
    var l = named(screen, "timerLeft")
    if (!l || !l.visible) return 0
    return l.text.split(":").reduce(function(a, b) { return a * 60 + Number(b) }, 0)
  }
  function near(want) { var s = seconds(); return s <= want && s > want - 55 }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) {
    var dir = Quickshell.env("SHOTS")
    if (dir) screen.grabToImage(function(r) { r.saveToFile(dir + "/" + name + ".png") })
  }

  // Each step waits for its state, at most 25 s (a busy computer), then acts.
  readonly property var steps: [
    ["the page opens", () => { var b = named(screen, "timer5"); return !!b && b.visible && b.enabled && still() },
      () => { check("no timer at first", seconds() === 0 && !unheard()); shot("timer-off"); tap("timer5") }],
    ["5 starts five minutes", () => ready("timerMore") && near(300), () => { shot("timer-on"); tap("timerMore") }],
    ["+1 minute makes six", () => ready("timerStop") && near(360), () => tap("timerStop")],
    ["Stop ends it", () => seconds() === 0, () => silent.running = true],
    ["on silent the page says it won't ring", () => unheard(), () => { shot("timer-silent"); console.log("DONE"); end.start() }]
  ]
  property int step: 0
  property double since: 0
  property real lastY: -1
  function unheard() { var u = named(screen, "timerUnheard"); return !!u && u.visible }
  function ready(name) { var b = named(screen, name); return !!b && b.visible && b.enabled && still() }
  function still() {   // the page has slid in and its rows have settled
    var y = named(screen, "timer5").mapToItem(screen, 0, 0).y, same = y === lastY
    lastY = y
    return same
  }
  Process { id: silent; command: ["sh", "-c", "echo off > \"$HOME/../how\""] }
  Timer { id: end; interval: 500; onTriggered: Qt.quit() }
  Timer { interval: 1000; running: true; onTriggered: { qs.openPage("timer"); shell.since = Date.now(); poll.start() } }
  Timer { id: poll; interval: 150; repeat: true; onTriggered: {
    var s = shell.steps[shell.step], ok = s[1]()
    if (!ok && Date.now() - shell.since < 25000) return
    shell.check(s[0], ok)
    if (!ok) { stop(); Qt.quit(); return }
    s[2]()
    shell.since = Date.now()
    if (++shell.step === shell.steps.length) stop()
  } }
}
