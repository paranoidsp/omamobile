// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "BackModel.js" as BackModel
import "BackLink.js" as BackLink

// The back gesture, as on Android (TOUCH-PLAN 1.2): swipe in from the left
// or right edge of the screen and let go to go back. "Back" is Escape, sent
// to whatever has the keyboard focus (BackModel.js has how): it closes app
// dialogs, menus and popovers that have no other way out on a touch screen,
// and the shell's own sheets and drawer, which all close on Escape. An app
// goes back one level on it, and at its top level asks for the home screen
// (omamobile-home), as Back at an app's first screen does on Android.
//
// Each edge is a thin strip on the Overlay layer, like the home pill: its
// window is wide enough to draw the arrow that follows the finger, but its
// input mask leaves only the outer few pixels to the gesture, and everything
// else passes through to what is below. Normal exclusion keeps the strips
// between the status bar and the on-screen keyboard (or the dock), so they
// never take the keyboard's edge keys. They are not drawn over the lock
// screen (hypr/phone.lua gives them no above_lock rule).
//
// Over a real fullscreen window (video) the first swipe only shows the arrow,
// which stays for 3 s; a second swipe in that time goes back. So a stray touch
// doesn't end a video, and there is a way out without its own button. They
// hide for the screensaver.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  // Nothing to summon: the strips are always there.
  function open(payloadJson) {
    Qt.callLater(function() {
      if (root.shell && typeof root.shell.hide === "function") root.shell.hide((root.manifest && root.manifest.id) || "omamobile.back")
    })
  }
  function close() {}

  // `shell call omamobile.back back ''`: the same as the gesture. One Back
  // does one thing (BackLink.js): the on-screen keyboard is put away, or
  // else the topmost shell surface that registered closes, or else Escape
  // goes to the focused window. Returns what used it.
  function back() {
    var used = BackLink.back()
    if (used !== "") {
      console.log("omamobile-back:", used)
      return used
    }
    Quickshell.execDetached(BackModel.ESCAPE_ARGV)
    return "ok"
  }

  // `shell call omamobile.back home ''`: the home screen, as an app at its
  // top level asks for it (bin/omamobile-home).
  function home() {
    Quickshell.execDetached(BackModel.HOME_ARGV)
    return "ok"
  }

  // Optional feedback uses the same event as the launcher's voice hold.
  function haptic() {
    Quickshell.execDetached(["sh", "-c", "command -v fbcli >/dev/null 2>&1 && exec fbcli -E button-pressed"])
  }

  // `shell call omamobile.back state ''`
  function state() {
    return JSON.stringify({ fullscreen: fullscreenOnScreen, strips: !saverOnScreen, sheets: sheets,
                            foreign: foreignSheets, promptOpen: BackLink.isPromptOpen(),
                            edge: edge, threshold: BackModel.THRESHOLD,
                            asks: BackLink.names() })
  }

  // The touchable strip at each edge, and the width its window draws in.
  readonly property int edge: 14
  readonly property int arrowSize: Math.max(40, Style.space(40))
  readonly property int reach: arrowSize + 24

  // A real fullscreen window (mode bit 2; a maximized one reports 1) on the
  // focused workspace, debounced as the home pill does it
  // (omamobile.launcher): Hyprland's events arrive before its IPC answer.
  property int hyprRevision: 0
  readonly property bool fullscreenOnScreen: {
    var revision = hyprRevision
    var workspace = Hyprland.focusedWorkspace
    if (!workspace) return false
    var windows = workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++) {
      var ipc = windows[i].lastIpcObject || {}
      if ((Number(ipc.fullscreen) & 2) !== 0) return true
    }
    return false
  }

  readonly property bool saverOnScreen: {
    var revision = hyprRevision
    var workspace = Hyprland.focusedWorkspace
    var windows = workspace && workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++)
      if ((windows[i].lastIpcObject || {}).class === "org.omarchy.screensaver") return true
    return false
  }

  // The full-screen sheets that are open over the strips: those Hyprland tells
  // of (BackModel.SHEETS), and those that say so themselves (BackLink.js).
  property var mappedSheets: []
  property var saidSheets: []
  // Foreign menus, pickers and password prompts currently open over shell
  // surfaces: Back goes to them (or the keyboard above them) first, and
  // password prompts also block opening recent apps.
  property var foreignSheets: []
  readonly property var sheets: mappedSheets.concat(saidSheets)
  Component.onCompleted: BackLink.watchSheets(function(list) { root.saidSheets = list })
  Component.onDestruction: {
    BackLink.watchSheets(null)
    BackLink.setForeignSheets([])
    BackLink.setPromptSource("foreign", false)
  }

  // A swipe that was far enough. Returns what it did.
  function swiped(rightEdge) {
    if (fullscreenOnScreen && sheets.length === 0 && foreignSheets.length === 0 && !again.running) {
      again.rightEdge = rightEdge
      again.restart()
      return "again"
    }
    again.stop()
    return back()
  }

  Timer {
    id: again
    property bool rightEdge: false
    interval: BackModel.AGAIN
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      root.mappedSheets = BackModel.sheetsAfter(root.mappedSheets, event.name, event.data)
      var nextForeign = BackModel.foreignAfter(root.foreignSheets, event.name, event.data)
      if (nextForeign !== root.foreignSheets) {
        root.foreignSheets = nextForeign
        BackLink.setForeignSheets(nextForeign)
        BackLink.setPromptSource("foreign", BackModel.hasPasswordPrompt(nextForeign))
      }
      switch (event.name) {
      case "fullscreen": case "openwindow": case "closewindow": case "movewindowv2":
      case "activewindowv2": case "workspacev2": case "focusedmonv2": case "changefloatingmode":
        hyprRefresh.restart()
      }
    }
  }

  Timer {
    id: hyprRefresh
    interval: 100
    onTriggered: { Hyprland.refreshToplevels(); hyprSettle.restart() }
  }

  Timer {
    id: hyprSettle
    interval: 250
    onTriggered: root.hyprRevision++
  }

  Variants {
    model: Quickshell.screens
    EdgeWindow {
      required property var modelData
      screen: modelData
      rightEdge: false
    }
  }

  Variants {
    model: Quickshell.screens
    EdgeWindow {
      required property var modelData
      screen: modelData
      rightEdge: true
    }
  }

  // The same over an open sheet.
  Variants {
    model: Quickshell.screens
    EdgeWindow {
      required property var modelData
      screen: modelData
      rightEdge: false
      overSheet: true
    }
  }

  Variants {
    model: Quickshell.screens
    EdgeWindow {
      required property var modelData
      screen: modelData
      rightEdge: true
      overSheet: true
    }
  }

  component EdgeWindow: PanelWindow {
    id: win

    property bool rightEdge: false
    property bool overSheet: false

    // The second pair is mapped anew over each sheet: Hyprland puts the layer
    // mapped last on top, so a pair that stayed would lie under the sheet.
    visible: overSheet ? root.sheets.length > 0 : !root.saverOnScreen
    anchors { top: true; bottom: true; left: !win.rightEdge; right: win.rightEdge }
    implicitWidth: root.reach
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: win.overSheet ? "omamobile-back-over" : "omamobile-back"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Only the strip at the very edge takes touches.
    mask: Region { item: strip }

    Item {
      anchors.fill: parent

      Item {
        id: strip
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: win.rightEdge ? parent.width - width : 0
        width: root.edge

        // The touch stays with this surface once it lands on the strip,
        // so the drag keeps arriving after the finger leaves it.
        DragHandler {
          id: swipe
          target: null
          readonly property real inward: active ? BackModel.inwardFor(win.rightEdge, activeTranslation.x) : 0
          readonly property real across: active ? activeTranslation.y : 0
          readonly property real progress: BackModel.progress(inward, BackModel.THRESHOLD)
          readonly property bool armed: BackModel.fires(inward, across, BackModel.THRESHOLD)
          property real atY: 0
          property bool wasArmed: false
          onCentroidChanged: if (active) atY = centroid.position.y
          // One threshold tick per gesture, even if the finger crosses back.
          property bool feedbackSent: false
          onArmedChanged: {
            if (!active) return
            wasArmed = armed
            if (armed && !feedbackSent) {
              feedbackSent = true
              root.haptic()
            }
          }
          onActiveChanged: {
            if (active) { went.stop(); atY = centroid.position.y; wasArmed = false; feedbackSent = false; return }
            console.log("omamobile-back: swipe", win.rightEdge ? "right" : "left", wasArmed ? "back" : "")
            if (wasArmed && root.swiped(win.rightEdge) !== "again") went.restart()
          }
        }
      }

      // The arrow: comes in with the finger and fills in once letting go
      // would go back. It stays a moment after that: a quick swipe is over
      // before anyone sees it, and the thumb covers it until then.
      Rectangle {
        id: arrow
        // Waiting for the second swipe over a video: it stays, half in.
        readonly property bool waiting: !win.overSheet && again.running && again.rightEdge === win.rightEdge
        readonly property real shown: went.running ? 1 : swipe.active ? swipe.progress : waiting ? 0.6 : 0
        readonly property bool filled: went.running || swipe.armed
        property real leaving: 0
        visible: went.running || shown > 0
        width: root.arrowSize
        height: root.arrowSize
        radius: width / 2
        x: win.rightEdge ? parent.width - shown * (width + 12) : -width + shown * (width + 12)
        y: Math.max(0, Math.min(parent.height - height, swipe.atY - height / 2))
        opacity: (0.6 + 0.4 * shown) * (1 - leaving)
        color: filled ? Commons.Color.accent : Commons.Color.bar.background
        border.width: 1
        border.color: Commons.Color.accent

        SequentialAnimation {
          id: went
          onStarted: arrow.leaving = 0
          onStopped: arrow.leaving = 0
          PauseAnimation { duration: 180 }
          NumberAnimation { target: arrow; property: "leaving"; from: 0; to: 1; duration: 220 }
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          // nf-md-chevron_left / chevron_right: pointing back at the edge
          text: String.fromCodePoint(win.rightEdge ? 0xF0142 : 0xF0141)
          color: arrow.filled ? Commons.Color.background : Commons.Color.bar.text
          font.family: Style.font.family
          font.pixelSize: Math.round(root.arrowSize * 0.6)
        }
      }
    }
  }
}
