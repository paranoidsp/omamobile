// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "quicksettings" as QS

// For test/tile-taps: opens the real sheet, taps a tile a while later as a
// finger does (a spot on the screen, held 80 ms), and compares what the tile
// shows afterwards with what is really set ($ST/<tile>).
ShellRoot {
  id: shell
  readonly property var tiles: String(Quickshell.env("TILES")).split(",")
  readonly property int taps: Number(Quickshell.env("TAPS") || 1)
  readonly property var waits: String(Quickshell.env("WAITS")).split(",").map(Number)
  property int n: -1
  property int tapped: 0
  property string tile: ""
  property bool before: false
  property var spot: ({})   // where each tile rests on the screen
  property var said: ({})   // each status the tile showed, and for how many ms

  FloatingWindow {
    implicitWidth: 480
    implicitHeight: 1040
    Item { id: screen; width: 480; height: 1040; QS.QuickSettings { id: qs; anchors.fill: parent } }
  }
  TestEvent { id: finger }
  FileView { id: truth; blockLoading: true; path: shell.tile ? Quickshell.env("ST") + "/" + shell.tile : "" }

  function find(item, name) {
    if (item.objectName === name && item.visible) return item
    for (var i = 0; i < item.children.length; i++) { var r = find(item.children[i], name); if (r) return r }
    return null
  }
  function next() {
    n++
    if (n >= tiles.length * waits.length) { console.log("DONE"); Qt.quit(); return }
    tile = tiles[Math.floor(n / waits.length)]
    qs.open("{}")
    tapped = 0
    press.interval = waits[n % waits.length]
    press.start()
  }

  // The first opening: where the tiles rest, and every read has ended once.
  Timer { interval: 1500; running: true; onTriggered: { qs.open("{}"); learn.start() } }
  Timer { id: learn; interval: 3000; onTriggered: {
    for (var i = 0; i < shell.tiles.length; i++) { var t = shell.find(qs, "tile-" + shell.tiles[i]); shell.spot[shell.tiles[i]] = t.mapToItem(screen, t.width / 3, t.height / 2) }
    qs.close(); closed.start() } }
  Timer { id: press; onTriggered: {
    if (shell.tapped === 0) { shell.before = qs.backends[shell.tile].enabled; shell.said = {} }
    finger.mousePress(screen, shell.spot[shell.tile].x, shell.spot[shell.tile].y, Qt.LeftButton, 0, -1)
    lift.start() } }
  Timer { id: lift; interval: 80; onTriggered: { finger.mouseRelease(screen, shell.spot[shell.tile].x, shell.spot[shell.tile].y, Qt.LeftButton, 0, -1)
    if (++shell.tapped < shell.taps) { press.interval = 170; press.start() } else look.start() } }
  Timer { interval: 50; repeat: true; running: look.running; onTriggered: { var s = qs.backends[shell.tile].status; shell.said[s] = (shell.said[s] || 0) + 50 } }
  Timer { id: look; interval: 2600; onTriggered: {
    truth.reload(); truth.waitForJob()
    var shown = qs.backends[shell.tile].enabled
    console.log(((shown !== shell.before) === (shell.taps % 2 === 1) && (truth.text().trim() === "on") === shown ? "GOOD " : "BAD ") + shell.tile + (shell.taps > 1 ? ", " + shell.taps + " quick taps" : "") + " after " + shell.waits[shell.n % shell.waits.length] + " ms: was "
                + (shell.before ? "on" : "off") + ", shows " + (shown ? "on" : "off") + ", is " + truth.text().trim() + " " + JSON.stringify(shell.said))
    qs.close(); closed.start() } }
  Timer { id: closed; interval: 400; onTriggered: shell.next() }
}
