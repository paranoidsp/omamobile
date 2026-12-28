// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import "quicksettings" as QS

// For test/tile-hold: presses three tiles for longer than a long-press and notes what each asks for.
ShellRoot {
  id: shell
  property var said: []
  property int n: 0
  readonly property var all: [own, chevron, plain]
  FloatingWindow {
    implicitWidth: 400
    implicitHeight: 400
    Column {
      id: screen
      width: 400
      QS.Tile { id: own; width: 300; details: true; hold: true
        onHoldRequested: shell.said.push("own:hold"); onDetailsRequested: shell.said.push("own:details"); onClicked: shell.said.push("own:tap") }
      QS.Tile { id: chevron; width: 300; details: true
        onHoldRequested: shell.said.push("chevron:hold"); onDetailsRequested: shell.said.push("chevron:details"); onClicked: shell.said.push("chevron:tap") }
      QS.Tile { id: plain; width: 300
        onHoldRequested: shell.said.push("plain:hold"); onDetailsRequested: shell.said.push("plain:details"); onClicked: shell.said.push("plain:tap") }
    }
  }
  TestEvent { id: finger }
  function spot() { return all[n].mapToItem(screen, all[n].width / 3, all[n].height / 2) }
  function next() {
    if (n >= all.length) {
      console.log((shell.said.join(" ") === "own:hold chevron:details" ? "GOOD " : "BAD ") + shell.said.join(" "))
      console.log("DONE"); Qt.quit(); return
    }
    finger.mousePress(screen, spot().x, spot().y, Qt.LeftButton, 0, -1)
    lift.start()
  }
  Timer { interval: 800; running: true; onTriggered: shell.next() }
  Timer { id: lift; interval: 900; onTriggered: { finger.mouseRelease(screen, shell.spot().x, shell.spot().y, Qt.LeftButton, 0, -1); shell.n++; after.start() } }
  Timer { id: after; interval: 200; onTriggered: shell.next() }
}
