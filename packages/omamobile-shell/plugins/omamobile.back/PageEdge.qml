// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons

// The bottom edge of a full-screen page of the shell: a swipe up closes the
// page, as it leaves an app. The page covers the dock on the home screen, and
// over an app the edge belonged to the home strip, which opened recent apps
// over the page. The Wi-Fi and Bluetooth pages have the same thing built in
// (from upstream); every other page loads this file:
//
//   Loader {
//     id: pageEdge
//     source: Qt.resolvedUrl("../omamobile.back/PageEdge.qml")
//     onLoaded: {
//       item.close = function() { root.dismiss() }
//       item.active = Qt.binding(function() { return root.opened })
//     }
//   }
//
// and ends its content `band` above the screen's bottom, so the end of a
// list never lies under it. It is off while the keyboard is wanted: the edge
// is the keyboard's then.
Item {
  id: edge

  property bool active: false
  property var close: null
  // As tall as the launcher's home strip (Launcher.qml's touch).
  readonly property int band: Math.max(56, Style.space(56))

  PanelWindow {
    visible: edge.active
    anchors { left: true; right: true; bottom: true }
    implicitHeight: edge.band
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.namespace: "omamobile-page-edge"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // On an Item: pointer handlers straight on a window get no events.
    Item {
      anchors.fill: parent

      DragHandler {
        objectName: "pageEdgeSwipe"
        target: null
        xAxis.enabled: false
        property real swipeY: 0
        onActiveTranslationChanged: swipeY = activeTranslation.y
        onActiveChanged: {
          if (active) swipeY = 0
          else if (swipeY < -24 && typeof edge.close === "function") edge.close()
        }
      }
    }
  }
}
