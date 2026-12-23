// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import "ShareModel.js" as ShareModel

// The share sheet. omamobile-share opens it with
// `omarchy-shell shell call omamobile.share show '<json>'`, only while the
// phone is unlocked. Opening it sends nothing; a tap on a row runs
// `omamobile-share do`. On the overlay layer, under the lock screen.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  property var request: null
  property bool opened: false
  property bool keepPlace: false

  function show(json) {
    var r = ShareModel.parseRequest(json)
    if (!r) return "bad request"
    keepPlace = false
    request = r
    opened = true
    return "ok"
  }
  function snapshot() { return JSON.stringify({ opened: opened, rows: ShareModel.rows(request).length, keepPlace: keepPlace }) }

  // The host's summon/hide: nothing to open without a request.
  function open(payloadJson) {}
  function close() { opened = false }

  function pick(row) {
    if (!opened) return      // a second tap while it slides away
    opened = false
    Quickshell.execDetached(ShareModel.argv(request.id, row, keepPlace))
  }

  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "share sheet"
      item.handler = function() { root.opened = false; return true }
      item.active = Qt.binding(function() { return root.opened })
    }
  }

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }

  PanelWindow {
    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "omamobile-share"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    ShareSheet {
      anchors.fill: parent
      request: root.request
      keepPlace: root.keepPlace
      reveal: root.reveal
      onPicked: function(row) { root.pick(row) }
      onPlaceTapped: root.keepPlace = !root.keepPlace
      onClosed: root.opened = false
    }
  }
}
