// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import "quicksettings" as QS

// For test/timer-page stay-awake.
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
  function left() { var l = named(screen, "awakeLeft"); return l && l.visible ? l.text : "" }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) {
    var dir = Quickshell.env("SHOTS")
    if (dir) screen.grabToImage(function(r) { r.saveToFile(dir + "/" + name + ".png") })
  }

  // Each step waits for its state, at most 25 s (a busy computer), then acts.
  readonly property var steps: [
    ["the page opens", () => ready("awakeMore") && left() === "Off", () => tap("awakeMore")],
    ["30 minutes", () => { var l = left(); if (/^3[1-9]m$/.test(l)) more = l; return l === "30m" }, () => { check("never more than 30 " + more, more === ""); tap("awakeMore") }],
    ["30 more", () => /^(1h 00m|60m|59m)$/.test(left()), () => { shot("awake-on"); tap("awakeAlways") }],
    ["no end", () => left() === "No end" && !ready("awakeAlways"), () => { shot("awake-always"); tap("awakeOff") }],
    ["Turn off closes the page", () => { var b = named(screen, "awakeMore"); return !b || !b.visible }, () => qs.openPage("stay-awake")],
    ["and it is off", () => ready("awakeSleep") && left() === "Off" && !ready("awakeOff"), () => tap("awakeMore")],
    ["on again", () => ready("awakeSleep") && left() === "30m", () => { tap("awakeSleep"); console.log("DONE"); end.start() }]
  ]
  property int step: 0
  property string more: ""
  property double since: 0
  property real lastY: -1
  function ready(name) { var b = named(screen, name); return !!b && b.visible && b.enabled && still() }
  function still() {   // the page has slid in and its rows have settled
    var y = named(screen, "awakeMore").mapToItem(screen, 0, 0).y, same = y === lastY
    lastY = y
    return same
  }
  Timer { id: end; interval: 2500; onTriggered: Qt.quit() }
  Timer { interval: 1000; running: true; onTriggered: { qs.openPage("stay-awake"); shell.since = Date.now(); poll.start() } }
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
