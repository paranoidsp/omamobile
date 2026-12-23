// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// The bottom edge of a full-screen page of the shell: a swipe up closes the
// page, as it leaves an app. The page covers the dock on the home screen, and
// over an app the edge belonged to the home strip, which opened recent apps
// over the page. The Wi-Fi and Bluetooth pages have the same thing built in
// (from upstream); every other page loads this file inside its window, over
// its content:
//
//   Loader {
//     id: pageEdge
//     z: 100
//     anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
//     source: Qt.resolvedUrl("../omamobile.back/PageEdge.qml")
//   }
//   Connections {
//     target: pageEdge.item
//     function onSwiped() { root.dismiss() }
//   }
//   Binding { target: pageEdge.item; property: "active"; value: root.opened }
//
// and ends its content `band` above the screen's bottom, so the end of a
// list never lies under it. The page turns it off while a field is typed in:
// the edge is the keyboard's then.
//
// Two strips: one in the page, for where the page reaches the screen's
// bottom (whichever window is on top), and a window over the home strip, for
// where the page ends above that.
Item {
  id: edge

  property bool active: false
  signal swiped()
  // As tall as the launcher's home strip (Launcher.qml's touch).
  readonly property int band: Math.max(56, Style.space(56))
  implicitHeight: band

  Swipe { objectName: "pageEdgeInPage"; enabled: edge.active }

  component Swipe: Item {
    id: strip
    anchors.fill: parent

    DragHandler {
      enabled: strip.enabled
      target: null
      xAxis.enabled: false
      property real swipeY: 0
      onActiveTranslationChanged: swipeY = activeTranslation.y
      onActiveChanged: {
        if (active) swipeY = 0
        else if (swipeY < -24) edge.swiped()
      }
    }
  }

  PanelWindow {
    visible: edge.active
    anchors { left: true; right: true; bottom: true }
    implicitHeight: edge.band
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "omamobile-page-edge"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // An Item: pointer handlers straight on a window get no events.
    Swipe {}
  }
}
