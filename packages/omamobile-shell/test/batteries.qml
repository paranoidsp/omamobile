// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import qs.Commons as Commons
import "home" as Home

// Driven by test/batteries: the real widget and its source over a made-up
// helper's file and made-up BlueZ devices.
ShellRoot {
  id: test
  Item {
    id: fakeHome
    readonly property color foreground: Commons.Color.menu.text
    readonly property color dimForeground: Qt.alpha(Commons.Color.menu.text, 0.68)
    property var batteries: Home.Batteries { bluez: [] }
  }
  FloatingWindow {
    implicitWidth: 460; implicitHeight: 200
    Rectangle {
      id: card
      anchors.fill: parent
      color: Commons.Color.menu.background
      Home.BatteriesWidget {
        id: widget
        anchors.fill: parent
        anchors.margins: 6
        home: fakeHome
        phone: ({ percent: 64, charging: true })
        entry: ({ id: "w1", type: "batteries", config: {} })
      }
    }
  }
  function say(name) { console.log("MARK " + name + " " + widget.rings.map(function(r) { return r.label + ":" + r.percent + (r.old ? "o" : "") + (r.low ? "!" : "") }).join("|")) }
  property int step: 0
  property var steps: [
    function() { say("alone"); shot("alone"); console.log("WRITE 1") },
    function() { },
    function() { say("buds"); shot("buds"); console.log("WRITE 2") },
    function() { },
    function() { say("gone"); fakeHome.batteries.bluez = [{ id: "02:00:00:00:00:02", name: "Sample mouse", kind: "mouse", percent: 70 }] },
    function() { say("mouse"); shot("mouse"); fakeHome.batteries.bluez = [] },
    function() { say("left"); widget.phone = { percent: 8, charging: false }; widget.anchors.rightMargin = 240 },
    function() { shot("small") },
    function() { Qt.quit() }
  ]
  function shot(name) {
    if (!Quickshell.env("SHOTS")) return
    Qt.callLater(function() { card.grabToImage(function(r) { r.saveToFile(Quickshell.env("SHOTS") + "/" + name + ".png") }) })
  }
  Timer { interval: 700; repeat: true; running: true; onTriggered: test.steps[test.step++]() }
}
