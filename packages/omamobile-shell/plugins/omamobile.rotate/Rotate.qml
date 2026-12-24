// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "RotateModel.js" as RotateModel

// The turn button, as on Android: auto-rotate is off, the phone is held on its
// side, and a small button at the edge turns the screen this once.
// omamobile-autorotate watches the sensor and calls `offer` and `withdraw`.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  property var offered: null
  // What was last on offer, so the button keeps its place while it fades.
  property var last: ({ from: 0, to: 1 })
  readonly property var place: RotateModel.place(last)

  // ---------------------------------------------------------------- host API

  function offer(json) {
    var o = RotateModel.parse(json)
    if (!o) return "bad offer"
    last = o
    offered = o
    timeout.restart()
    return "ok"
  }
  function withdraw() { offered = null; return "ok" }
  // `shell call omamobile.rotate state ''`, for tests and debugging.
  function state() { return JSON.stringify({ offered: offered }) }
  function open(payloadJson) {}
  function close() {}

  function take() {
    if (!offered) return
    Quickshell.execDetached(RotateModel.argv(offered))
    offered = null
  }

  Timer { id: timeout; interval: RotateModel.SHOWN_MS; onTriggered: root.offered = null }

  PanelWindow {
    id: win
    // The phone's own panel, also with a monitor plugged in.
    screen: Quickshell.screens.find(function(s) { return /^(DSI|eDP)-/.test(s.name) }) || Quickshell.screens[0] || null
    visible: root.offered !== null || button.opacity > 0
    anchors { right: root.place.right; left: !root.place.right; bottom: root.place.bottom; top: !root.place.bottom }
    // Clear of the back gesture's strip (14 px).
    margins { left: 20; right: 20; top: 12; bottom: 12 }
    implicitWidth: button.width
    implicitHeight: button.height
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-rotate"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    TurnButton {
      id: button
      angle: root.place.angle
      opacity: root.offered !== null ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 150 } }
      onTapped: root.take()
    }
  }
}
