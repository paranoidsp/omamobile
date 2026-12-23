// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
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
  function near(want) { var s = seconds(); return s <= want && s > want - 8 }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) {
    var dir = Quickshell.env("SHOTS")
    if (dir) screen.grabToImage(function(r) { r.saveToFile(dir + "/" + name + ".png") })
  }

  property int step: 0
  Timer { interval: 1300; repeat: true; running: true; onTriggered: {
    switch (shell.step++) {
    case 0: qs.openPage("timer"); break
    case 1: shell.check("no timer at first", shell.seconds() === 0); shell.shot("timer-off"); shell.tap("timer5"); break
    case 2: shell.check("5 starts five minutes", shell.near(300)); shell.shot("timer-on"); shell.tap("timerMore"); break
    case 3: shell.check("+1 minute makes six", shell.near(360)); shell.tap("timerStop"); break
    case 4: shell.check("Stop ends it", shell.seconds() === 0); console.log("DONE"); break
    case 5: Qt.quit()
    }
  } }
}
