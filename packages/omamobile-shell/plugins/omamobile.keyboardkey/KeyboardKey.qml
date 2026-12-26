// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons

// A key for the on-screen keyboard, at the right end of the strip that holds
// the home pill (omamobile.launcher), where Android has its own.
//
// Once hidden by hand, the keyboard stays away until the app gives its text
// field up or tells of a tap in it. A terminal does neither, so there the
// pill's double tap was the only way back, and nothing on the screen says so.
//
// The strip reserves its height for an app and for the keyboard, so the key
// covers nothing of either. It is shown over an app and goes with the strip:
// not on the home screen, in fullscreen, over the drawer or on the lock.
Item {
  id: root

  property var shell: null
  property var manifest: null

  function open(payloadJson) {
    Qt.callLater(function() {
      if (root.shell && typeof root.shell.hide === "function") root.shell.hide((root.manifest && root.manifest.id) || "omamobile.keyboardkey")
    })
  }
  function close() {}

  // `shell call omamobile.keyboardkey state ''`
  function state() {
    return JSON.stringify({ shown: shown, keyboard: oskOpen, strip: stripUp, stripHeight: stripHeight, drawer: drawerOpen, app: appOnScreen, taps: taps })
  }

  property int taps: 0
  property bool oskOpen: false
  readonly property bool appOnScreen: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.toplevels.values.length > 0

  // The launcher says whether its strip is up (DrawerLink.js, as the home
  // screen and the voice bar ask it). Without it: over an app.
  Loader {
    id: drawerLink
    source: Qt.resolvedUrl("../omamobile.launcher/DrawerLinkClient.qml")
  }
  readonly property var launcher: drawerLink.item ? drawerLink.item.drawer : null
  readonly property bool stripUp: launcher && launcher.stripShown !== undefined ? launcher.stripShown === true : appOnScreen
  readonly property bool drawerOpen: !!launcher && launcher.opened === true
  readonly property int stripHeight: launcher && launcher.stripHeight > 0 ? launcher.stripHeight : 56
  readonly property bool shown: stripUp && appOnScreen && !drawerOpen

  Process {
    id: oskWatch
    command: ["omamobile-osk-watch"]
    running: true
    stdout: SplitParser {
      onRead: function(line) {
        var words = String(line).trim().split(" ")
        if (words[0] === "visible") root.oskOpen = words[1] === "true"
      }
    }
    onExited: { root.oskOpen = false; again.restart() }
  }
  Timer { id: again; interval: 3000; onTriggered: oskWatch.running = true }

  // As the pill's double tap: omamobile.keyboard keeps what was asked for
  function toggle() {
    taps++
    Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "omamobile.keyboard", "toggleKeyboard", ""])
    return "ok"
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.shown
      anchors { bottom: true; right: true }
      implicitWidth: 80
      implicitHeight: root.stripHeight
      // It lies in the strip's own reserved height and reserves none
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "omamobile-keyboard-key"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      Rectangle {
        anchors.centerIn: parent
        width: 56
        height: Math.min(40, parent.height - 8)
        radius: height / 2
        color: Commons.Color.bar.text
        opacity: touch.pressed ? 0.28 : 0.1
      }
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.oskOpen ? "󰌐" : "󰌌"
        color: Commons.Color.bar.text
        font.family: Commons.Style.font.family
        font.pixelSize: 24
      }
      TapHandler {
        id: touch
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: root.toggle()
      }
    }
  }
}
