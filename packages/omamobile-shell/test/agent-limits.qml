// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import qs.Commons as Commons
import "home" as Home

// Driven by test/agent-limits: the real widget and AgentUsage over made-up
// collectors, counting how often they are asked.
ShellRoot {
  id: test
  Item {
    id: fakeHome
    readonly property color foreground: Commons.Color.menu.text
    readonly property color dimForeground: Qt.alpha(Commons.Color.menu.text, 0.68)
    property var agentUsage: Home.AgentUsage { }
  }
  FloatingWindow {
    implicitWidth: 460; implicitHeight: 290
    Rectangle {
      id: card
      anchors.fill: parent
      color: Commons.Color.menu.background
      Home.AgentLimitsWidget {
        id: widget
        anchors.fill: parent
        anchors.margins: 6
        home: fakeHome
        shown: false
        entry: ({ id: "w1", type: "agentLimits", config: { enabled: false } })
      }
    }
  }
  property int step: 0
  property var steps: [
    function() { widget.shown = true },                                                  // off: nothing
    function() { widget.shown = false; widget.entry = { id: "w1", config: { enabled: true } } },   // on, not seen: nothing
    function() { console.log("MARK unseen") },
    function() { widget.shown = true },                      // asks
    function() { console.log("MARK asked") },
    function() { widget.shown = false; widget.shown = true; widget.look() },  // too soon: nothing
    function() { console.log("MARK soon"); shot("both") },
    function() { fakeHome.agentUsage.askedAt -= 300000; widget.look() },                 // five minutes on: asks
    function() { console.log("MARK later"); shot("old") },
    function() { widget.anchors.bottomMargin = 150; shot("short") },
    function() { widget.anchors.bottomMargin = 6; Quickshell.execDetached(["cp", Quickshell.env("OTHER"), Quickshell.env("HOME") + "/.local/state/omamobile/agent-limits.json"]) },
    function() { widget.look() },
    function() { console.log("MARK from:" + widget.agents.map(function(a) { return a.from || "phone" }).join("+")); shot("other") },
    function() { Qt.quit() }
  ]
  function shot(name) {
    if (!Quickshell.env("SHOTS")) return
    Qt.callLater(function() { card.grabToImage(function(r) { r.saveToFile(Quickshell.env("SHOTS") + "/" + name + ".png") }) })
  }
  Timer { interval: 700; repeat: true; running: true; onTriggered: test.steps[test.step++]() }
}
