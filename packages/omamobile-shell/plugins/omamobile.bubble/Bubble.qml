// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "BubbleModel.js" as Model

// The screen agent bubble (3.0 alpha): a round button that floats over every
// app. Drag it anywhere; it rests against the nearer side edge, keeps its
// place (~/.local/state/omamobile/bubble.json), and stays between the status
// bar and the on-screen keyboard (normal exclusion, as the back gesture's
// strips). It is not drawn over the lock screen (no above_lock rule) or a
// fullscreen window. Dragging it onto the X near the bottom edge hides it
// until the next login (a long press does nothing); Settings >
// Screen agent turns it off (~/.config/omamobile/bubble.json).
//
// Left alone for a moment it tucks into its edge, as a pill in the margin
// apps keep there, so it doesn't sit on a row's icon or switch (Settings,
// 2026-12-22). A tap on the pill is a tap on the bubble; a drag brings the
// whole bubble out. {"tuck": false} in bubble.json keeps it out.
//
// With the audio button on ({"tap": "session"} in bubble.json, off by default):
// a press listens at once and shows the agent's session over the lower half of
// the app (AgentPanel.qml); a second tap, or letting go after a hold, ends the
// recording and sends the words to that session (bin/omamobile-agent), which
// decides with its skill what they are. No list of targets, no preview. The
// button is red while the microphone is open, has a ring while the agent works
// and a dot when it has answered or asks something, and goes away while the
// agent's full window is in front: the microphone is in that window then.
//
// Without it, without Claude Code or with {"allowCloud": false}, a tap opens the
// voice popup (VoicePopup.qml): local commands, offline. {"tap": "agent"} asks
// for the screen agent's window.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null
  readonly property string pluginId: (manifest && manifest.id) || "omamobile.bubble"

  // `shell summon omamobile.bubble`: the same as a tap.
  function open(payloadJson) {
    Qt.callLater(function() {
      if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
      root.tapBubble()
    })
    return "ok"
  }
  function close() {}

  // `shell call omamobile.bubble tap|show|hide|state ''`
  function tap() { tapBubble(); return "ok" }
  // The popup, for scripts and tests: voice (open listening), review TEXT
  // (open with typed words, no mic), act (Do it / confirm), cancel, popup.
  function voice() { return voicePopup.phase === "idle" ? voicePopup.toggle() : "busy" }
  function review(text) { return voicePopup.review(String(text || "")) }
  function act() { return voicePopup.act() }
  function ask() { return voicePopup.askClaude() }
  // The chooser: choose command|ask|type|copy, then go (the primary button); stopAsk.
  function choose(d) { return voicePopup.choose(String(d || "")) }
  function go() { return voicePopup.primary() }
  function stopAsk() { return voicePopup.stopAsk() }
  function popupGeometry() { return voicePopup.geometry() }
  function typeIn() { return voicePopup.typeIntoApp() }
  function done() { return voicePopup.done() }
  function cancel() { return voicePopup.close() }
  function popup() { return voicePopup.snapshot() }
  // The agent panel: overlay, full window, away; its state. No way in for words: only the microphone.
  function overlay() { return agentPanel.show() }
  function full() { return agentPanel.full() }
  function shrink() { return agentPanel.shrink() }
  function away() { return agentPanel.close() }
  function discard() { return agentPanel.discard("") }
  function panel() { return agentPanel.snapshot() }
  function show() { sessionHidden = false; return "ok" }
  function hide() { sessionHidden = true; return "ok" }
  // The helper hides the bubble for the length of a screenshot.
  function hideForShot() { shooting = true; shotGuard.restart(); return "ok" }
  function showAfterShot() { shooting = false; return "ok" }
  function state() {
    return JSON.stringify({ enabled: enabled, sessionHidden: sessionHidden, shown: shown && !inPanel, tucked: tucked, agent: agentOpen, session: sessionMode,
                            busy: toggleProc.running, place: place, x: bubbleX, y: bubbleY,
                            area: [areaWidth, areaHeight], fullscreen: fullscreenOnScreen })
  }

  property bool enabled: true
  property string tapMode: "voice"
  property bool able: false
  readonly property bool sessionMode: tapMode === "session" && able
  property bool tuck: true
  // Out in full: for a moment after it was moved or came back.
  property bool out: true
  readonly property bool tucked: tuck && !out && !agentPanel.recording
  function comeOut() { out = true; tuckTimer.restart() }
  Timer { id: tuckTimer; interval: 2500; running: true; onTriggered: root.out = false }
  onShownChanged: if (shown) comeOut()
  property bool sessionHidden: false
  property bool shooting: false
  // Back-gesture edge strips (omamobile.back/Back.qml).
  readonly property int backEdge: Model.BACK_EDGE
  readonly property int backThreshold: Model.BACK_THRESHOLD
  property bool backSwipeActive: false
  function triggerBack() { Quickshell.execDetached(Model.BACK_ARGV) }

  // The dragged bubble is over the dismiss zone.
  property bool dragOverDismiss: false
  function updateOver(b, w) {
    if (!b.dragging) return
    dragOverDismiss = Model.overDismiss(b.x, b.y, b.width, w.width, w.height, margin)
  }
  property var place: ({ edge: "right", y: 0.62 })
  readonly property bool agentOpen: Model.agentOpen(ToplevelManager.toplevels.values)
  // One button to talk, never two: while the agent's panel is open the panel has it, unless a finger holds this one.
  property bool holding: false
  readonly property bool inPanel: agentPanel.overlay && !holding
  readonly property bool shown: enabled && !sessionHidden && !fullscreenOnScreen && !shooting && !agentPanel.inFull

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omamobile/bubble.json"
  readonly property string placeDir: Quickshell.env("HOME") + "/.local/state/omamobile"
  readonly property string placePath: placeDir + "/bubble.json"

  readonly property int size: Math.max(52, Style.space(56))
  readonly property int margin: Style.space(6)

  // A little over the 20 px side margin of the phone's apps (Settings' pageMargin): 18 was too narrow to hit. A finger
  // may also land beside it, tuckReach further in.
  readonly property int tuckWidth: Model.tuckedWidth(28, size)
  readonly property int tuckReach: 12

  property real areaWidth: 0
  property real areaHeight: 0
  // While it listens it stands at the very edge, all of it touchable: the tap
  // that sends may land where the pill was.
  readonly property real bubbleX: Model.restX(place.edge, tucked, size, tuckWidth, areaWidth, agentPanel.recording ? 0 : margin)
  readonly property real bubbleY: Model.yFor(place.y, size, areaHeight, margin)

  // A screenshot that never says it is done doesn't hide the bubble for long.
  Timer { id: shotGuard; interval: 3000; onTriggered: root.shooting = false }

  FileView {
    path: root.configPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyConfig(text())
    onLoadFailed: root.applyConfig("")
  }

  function applyConfig(text) {
    var c = Model.readConfig(text)
    // Turning it on in Settings also undoes a drag-to-dismiss.
    if (c.enabled) sessionHidden = false
    enabled = c.enabled
    tapMode = c.tap
    tuck = c.tuck
    ableProc.running = true
  }
  Process {
    id: ableProc
    command: ["omamobile-agent", "able"]
    onExited: function(code) { root.able = code === 0 }
  }

  FileView {
    id: placeFile
    path: root.placePath
    atomicWrites: true
    printErrors: false
    onLoaded: root.place = Model.readPlace(text())
  }

  Process { id: mkdirProc; command: ["mkdir", "-p", root.placeDir]; running: true }

  function savePlace(p) {
    place = p
    mkdirProc.running = true
    placeFile.setText(JSON.stringify(p) + "\n")
  }

  // A real fullscreen window on the focused workspace (as omamobile.back).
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

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      switch (event.name) {
      case "fullscreen": case "openwindow": case "closewindow": case "workspacev2": case "focusedmonv2":
        hyprRefresh.restart()
      }
    }
  }
  Timer { id: hyprRefresh; interval: 100; onTriggered: { Hyprland.refreshToplevels(); hyprSettle.restart() } }
  Timer { id: hyprSettle; interval: 250; onTriggered: root.hyprRevision++ }

  function haptic() {
    Quickshell.execDetached(["sh", "-c", "command -v fbcli >/dev/null 2>&1 && exec fbcli -E button-pressed"])
  }

  function tapBubble() {
    if (!enabled) return
    if (sessionMode) { comeOut(); agentPanel.press(); return }
    if (tapMode !== "agent") {
      voicePopup.toggle()
      return
    }
    swapAgent()
  }

  // The alpha's tap: start the agent, or swap to it and back.
  function swapAgent() {
    if (toggleProc.running) return
    haptic()
    toggleProc.running = true
  }

  VoicePopup {
    id: voicePopup
    agentOpen: root.agentOpen
    onHaptic: root.haptic()
    onOpenAgent: { voicePopup.close(); root.swapAgent() }
  }

  AgentPanel {
    id: agentPanel
    readonly property int room: Model.stripRoom(root.shown && !root.inPanel, root.bubbleY, root.size, stripTop, areaHeight - termHeight,
                                                root.tucked ? root.tuckWidth : root.size + root.margin)
    leftRoom: Math.max(Style.space(12), root.place.edge === "left" ? room : 0)
    rightRoom: Math.max(Style.space(4), root.place.edge === "right" ? room : 0)
    holding: root.holding
    onHaptic: root.haptic()
  }

  // Back closes the agent's overlay before it reaches the app under it.
  readonly property bool agentOverlay: agentPanel.overlay
  function agentBack() { return agentPanel.back() }
  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "agent"
      item.handler = function() { return root.agentBack() }
      item.active = Qt.binding(function() { return root.agentOverlay })
    }
  }

  Process {
    id: toggleProc
    command: Model.TOGGLE_ARGV
    stdout: StdioCollector { id: toggleOut; waitForEnd: true }
    onExited: function(code) { console.log("omamobile-bubble: toggle", code, toggleOut.text.trim()) }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: bubbleWindow
      required property var modelData
      screen: modelData
      visible: root.shown
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Normal
      color: "transparent"
      WlrLayershell.namespace: "omamobile-bubble"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      // Only the bubble takes touches; everything else passes through, and
      // when out in full its hit rect stays clear of the back-gesture strips.
      mask: Region { item: hitArea }

      onWidthChanged: root.areaWidth = width
      onHeightChanged: root.areaHeight = height
      Component.onCompleted: { root.areaWidth = width; root.areaHeight = height }

      Item {
        id: hitArea
        objectName: "bubbleHitArea"
        readonly property var bounds: Model.hitBounds(bubble.x, bubble.width, bubbleWindow.width, root.tucked || agentPanel.recording, bubble.dragging, root.backEdge, root.tucked ? root.tuckReach : 0)
        x: bounds.x
        y: bubble.y
        width: root.inPanel ? 0 : bounds.width
        height: root.inPanel ? 0 : bubble.height
      }

      // The dismiss zone: an X near the bottom edge, only while dragging.
      Rectangle {
        id: dismissZone
        objectName: "dismissZone"
        readonly property var geo: Model.dismissZone(bubbleWindow.width, bubbleWindow.height, root.size, root.margin)
        visible: bubble.dragging
        width: geo.r * 2
        height: width
        radius: width / 2
        x: geo.cx - geo.r
        y: geo.cy - geo.r
        scale: root.dragOverDismiss ? 1.15 : 1
        Behavior on scale { NumberAnimation { duration: Style.duration(120) } }
        color: root.dragOverDismiss ? Commons.Color.urgent : Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.8)
        border.width: Math.max(1, Style.space(2))
        border.color: Commons.Color.urgent
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String.fromCodePoint(0xF0156) // nf-md-close
          color: root.dragOverDismiss ? Commons.Color.background : Commons.Color.urgent
          font.family: Style.font.family
          font.pixelSize: Math.round(root.size * 0.6)
        }
      }

      Rectangle {
        id: bubble
        objectName: "bubble"
        visible: !root.inPanel
        readonly property bool dragging: drag.active && !drag.backMode
        onXChanged: root.updateOver(bubble, bubbleWindow)
        onYChanged: root.updateOver(bubble, bubbleWindow)
        width: root.tucked && !bubble.dragging ? root.tuckWidth : root.size
        height: root.size
        radius: width / 2
        Behavior on width { enabled: !bubble.dragging; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        x: root.bubbleX
        y: root.bubbleY
        Behavior on x { enabled: !bubble.dragging; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        readonly property color ground: agentPanel.recording ? Commons.Color.urgent : Commons.Color.accent
        color: tapper.pressed ? Qt.darker(ground, 1.2) : ground
        opacity: bubble.dragging ? 0.95 : 0.85
        border.width: Math.max(1, Style.space(2))
        border.color: Qt.rgba(Commons.Color.background.r, Commons.Color.background.g, Commons.Color.background.b, 0.6)

        // The agent works: a still ring, no animation (it can stand there for minutes).
        Rectangle {
          objectName: "workRing"
          visible: agentPanel.working
          anchors.fill: parent
          anchors.margins: Math.max(2, Style.space(3))
          radius: width / 2
          color: "transparent"
          border.width: Math.max(2, Style.space(3))
          border.color: Commons.Color.background
        }

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          // nf-md-robot_outline when the agent is open, else nf-md-microphone
          text: String.fromCodePoint(agentPanel.recording ? 0xF048A : root.agentOpen ? 0xF167A : 0xF036C)
          color: Commons.Color.background
          font.family: Style.font.family
          font.pixelSize: Math.round(Math.min(root.size * 0.48, bubble.width * 0.8))
        }

        // It has answered or asks something, and nobody has looked (or the screen agent's window is open).
        Rectangle {
          objectName: "dot"
          visible: root.agentOpen || agentPanel.calls
          width: Math.round(root.size * 0.28)
          height: width
          radius: width / 2
          // Tucked, the dot stays inside the pill's width.
          x: root.tucked && !bubble.dragging ? (parent.width - width) / 2 : parent.width - width * 0.9
          y: -width * 0.1
          color: Commons.Color.urgent
          border.width: Math.max(1, Style.space(2))
          border.color: Commons.Color.background
        }

        DragHandler {
          id: drag
          target: null
          margin: root.tucked ? root.tuckReach : 0
          property bool backMode: false
          property string backEdgeSide: ""
          property bool backArmed: false
          property bool backHapticSent: false
          property real startBubbleX: 0
          property real startBubbleY: 0
          onActiveTranslationChanged: {
            if (!active) return
            if (backMode) {
              var armed = Model.isBackSwipe(backEdgeSide, activeTranslation.x, activeTranslation.y, root.backThreshold)
              if (armed && !backHapticSent) {
                backHapticSent = true
                root.haptic()
              }
              backArmed = armed
              if (!backArmed && !backHapticSent && Model.isVerticalEdgeDrag(activeTranslation.x, activeTranslation.y, 16)) {
                backMode = false
                root.backSwipeActive = false
                tuckTimer.stop()
                root.out = true
                root.haptic()
              } else {
                return
              }
            }
            var maxX = Math.max(0, bubbleWindow.width - bubble.width)
            var maxY = Math.max(root.margin, bubbleWindow.height - bubble.height - root.margin)
            bubble.x = Model.clamp(startBubbleX + activeTranslation.x, 0, maxX)
            bubble.y = Model.clamp(startBubbleY + activeTranslation.y, root.margin, maxY)
          }
          onActiveChanged: {
            if (active) {
              startBubbleX = bubble.x
              startBubbleY = bubble.y
              var startWinX = bubble.x + centroid.pressPosition.x
              backEdgeSide = Model.backEdgeAt(startWinX, bubbleWindow.width, root.backEdge)
              backArmed = false
              backHapticSent = false
              if (backEdgeSide !== "") {
                backMode = true
                root.backSwipeActive = true
                return
              }
              backMode = false
              root.backSwipeActive = false
              tuckTimer.stop()
              root.out = true
              root.haptic()
              return
            }
            if (backMode) {
              var fire = backArmed
              backMode = false
              backArmed = false
              backEdgeSide = ""
              backHapticSent = false
              root.backSwipeActive = false
              if (fire) root.triggerBack()
              return
            }
            root.comeOut()
            if (root.dragOverDismiss) {
              root.dragOverDismiss = false
              root.haptic()
              root.sessionHidden = true
              bubble.x = Qt.binding(function() { return root.bubbleX })
              bubble.y = Qt.binding(function() { return root.bubbleY })
              Quickshell.execDetached(["notify-send", "-a", "Screen agent", "Bubble hidden",
                                       "It comes back at the next login, or from Settings > Screen agent."])
              return
            }
            var p = { edge: Model.edgeOf(bubble.x, bubble.width, bubbleWindow.width),
                      y: Model.yFrac(bubble.y, bubble.height, bubbleWindow.height, root.margin) }
            root.savePlace(p)
            // Back to the bindings (a drag broke them by moving the item).
            bubble.x = Qt.binding(function() { return root.bubbleX })
            bubble.y = Qt.binding(function() { return root.bubbleY })
          }
        }

        TapHandler {
          id: tapper
          margin: root.tucked ? root.tuckReach : 0
          gesturePolicy: TapHandler.DragThreshold
          // A tap starts, the next one sends. A hold talks until the finger lifts. Neither hides the button.
          property bool held: false
          longPressThreshold: 0.3
          onTapped: if (!held) root.tapBubble()
          onLongPressed: if (root.enabled && root.sessionMode && !agentPanel.recording) { held = root.holding = true; root.tapBubble() }
          onPressedChanged: if (!pressed && held) { agentPanel.finish(); Qt.callLater(function() { tapper.held = root.holding = false }) }
        }
      }
    }
  }
}
