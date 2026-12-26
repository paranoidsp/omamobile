// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "quicksettings" as QS
import "omamobile.bar/TimerModel.js" as Model

// For test/reading-page.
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
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) {
    var dir = Quickshell.env("SHOTS")
    if (dir) screen.grabToImage(function(r) { r.saveToFile(dir + "/" + name + ".png") })
  }

  // Each step waits for its state, at most 25 s (a busy computer), then acts.
  readonly property var steps: [
    ["the page opens", () => ready("readingOn"), () => { check("off at first", qs.backends["reading"].status === "Off"); shot("reading-off"); tap("readingOn") }],
    ["Stay connected", () => is("on") && ready("readingOffline"), () => { shot("reading-on"); tap("readingOffline") }],
    ["Offline", () => is("offline") && ready("readingOff") && !named(screen, "readingOffline").visible, () => { shot("reading-offline"); tap("readingOff") }],
    ["Switch off", () => is("off"), () => qs.toggleTile("reading")],
    ["a tap on the tile stays connected", () => is("on"), () => qs.toggleTile("reading")],
    ["and a second one ends it", () => is("off"), () => { console.log("DONE"); end.start() }]
  ]
  function is(mode) { var r = qs.backends["reading"]; return r.mode === mode && !r.switching }
  property int step: 0
  property double since: 0
  property real lastY: -1
  function ready(name) { var b = named(screen, name); return !!b && b.visible && b.enabled && still() }
  function still() {   // the page has slid in and its rows have settled
    var y = named(screen, "readingState").mapToItem(screen, 0, 0).y, same = y === lastY
    lastY = y
    return same
  }
  Timer { id: end; interval: 500; onTriggered: Qt.quit() }
  Timer { interval: 1000; running: true; onTriggered: { qs.openPage("reading"); shell.since = Date.now(); poll.start() } }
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
