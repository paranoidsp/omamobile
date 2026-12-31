// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "AgentModel.js" as Agent
import "PopupModel.js" as Voice

// The agent behind the audio button. A press listens at once and shows the agent's session over the lower half of
// the app; the end of the recording sends the words. No choice, no preview: the agent decides what they are.
//
// One session, one window (foot showing omamobile-agent's tmux), three sizes:
//   none      only the button; the session works on
//   overlay   floating and pinned over the app, with this strip on top: status and live words, microphone,
//             full window, close. The app stays usable beside it and keeps the keyboard
//   full      an ordinary maximized window on a workspace of its own; the strip stands at the bottom and takes the
//             button's place. In any other window the button is back, and a press brings the session there
// Closing the overlay after it came out of a full window puts the full window back in its place.
//
// The microphone is open only in "starting" and "listening", when button and strip are red. Every other way out
// (the cross, a lock, the shell ending) cancels the recording and throws the words away.
Item {
  id: panel
  property real areaWidth: 0
  property real areaHeight: 0
  property string phase: "idle"      // idle | starting | listening | transcribing
  property string partial: ""
  property string message: ""
  property bool finishSoon: false
  property double pressed: 0
  property int listenMs: -1
  property int shownMs: -1
  property int elapsed: 0
  property string view: "none"
  property bool wasFull: false
  readonly property var desk: link.desk
  readonly property bool recording: Agent.recording(phase)
  readonly property bool working: Agent.ring(desk)
  readonly property bool calls: Agent.dot(desk)
  readonly property var agentWindow: Agent.find(ToplevelManager.toplevels.values)
  readonly property bool inFull: view === "full" && agentWindow !== null && ToplevelManager.activeToplevel === agentWindow
  readonly property bool overlay: view === "overlay"
  readonly property string transcriptPath: Voice.transcriptPath(Quickshell.env("XDG_RUNTIME_DIR") || "/tmp")
  readonly property int rowHeight: Math.max(48, Style.space(52))
  // What the button takes of the strip at either side: it stays where the finger found it.
  property bool holding: false       // a finger holds the round button at the edge, which then is the one button
  property int leftRoom: Style.space(12)
  property int rightRoom: Style.space(4)
  readonly property real stripTop: areaHeight - termHeight - overlayStrip.implicitHeight
  signal haptic()

  // ------------------------------------------------------------------ talking

  function press() {
    if (recording) return finish()
    if (phase === "transcribing") return "busy"
    return begin()
  }

  function begin() {
    pressed = Date.now()
    listenMs = shownMs = -1
    partial = message = ""
    finishSoon = false
    phase = "starting"
    haptic()
    startProc.running = false
    startProc.command = Voice.startArgv(transcriptPath)
    startProc.running = true
    startGuard.restart()
    lockProc.running = true
    if (inFull) link.ready()
    else show()
    return "ok"
  }

  // The end of the recording sends.
  function finish() {
    if (phase === "starting") { finishSoon = true; return "ok" }
    if (phase !== "listening") return "idle"
    phase = "transcribing"
    haptic()
    transcribeGuard.restart()
    Quickshell.execDetached(Voice.STOP_ARGV)
    transcriptProc.running = false
    transcriptProc.command = Voice.transcriptArgv(transcriptPath)
    transcriptProc.running = true
    return "ok"
  }

  // The cross: the words are thrown away.
  function discard(why) {
    if (phase === "idle") return "idle"
    Quickshell.execDetached(Voice.CANCEL_ARGV)
    startGuard.stop()
    transcribeGuard.stop()
    phase = "idle"
    transcriptProc.running = false
    partial = ""
    say(why || "")
    return "ok"
  }

  function say(text) { message = text; if (text) messageTimer.restart() }
  Timer { id: messageTimer; interval: 4000; onTriggered: panel.message = "" }

  function deliver(text) {
    transcribeGuard.stop()
    phase = "idle"
    partial = ""
    if (text === "") say(Agent.NOTHING_HEARD)
    else link.say(text)
  }

  Component.onDestruction: if (phase !== "idle") Quickshell.execDetached(Voice.CANCEL_ARGV)

  Process {
    id: startProc
    onExited: function(code) {
      if (panel.phase !== "starting") return
      startGuard.stop()
      if (code !== 0) { panel.phase = "idle"; panel.say("Voice isn't available right now. You can type below."); return }
      panel.listenMs = Date.now() - panel.pressed
      panel.elapsed = 0
      panel.phase = "listening"
      if (panel.finishSoon) panel.finish()
    }
  }
  Timer { id: startGuard; interval: 5000; onTriggered: if (panel.phase === "starting") panel.discard("The microphone didn't start.") }
  Timer {
    interval: 1000
    repeat: true
    running: panel.phase === "listening"
    onTriggered: {
      if (++panel.elapsed * 1000 >= Voice.MAX_LISTEN_MS) panel.finish()
      else if (panel.elapsed % 2 === 0) lockProc.running = true
    }
  }
  // Locked: nothing is recorded, nothing is sent.
  Process {
    id: lockProc
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: SplitParser { onRead: function(line) { if (String(line).trim() === "true") { panel.discard(""); panel.close() } } }
  }
  Process {
    command: Voice.PREVIEW_ARGV
    running: panel.phase === "listening"
    stdout: SplitParser {
      onRead: function(line) {
        var p = Voice.parsePartial(line)
        if (p && !p.status && (panel.phase === "listening" || panel.phase === "transcribing")) panel.partial = p.text
      }
    }
  }
  Process {
    id: transcriptProc
    stdout: StdioCollector { id: transcriptOut; waitForEnd: true }
    onExited: if (panel.phase === "transcribing") panel.deliver(Voice.reviewText(transcriptOut.text, panel.partial))
  }
  Timer {
    id: transcribeGuard
    interval: Voice.TRANSCRIBE_GUARD_MS
    onTriggered: if (panel.phase === "transcribing") {
      Quickshell.execDetached(Voice.CANCEL_ARGV)
      panel.deliver(Voice.clean(panel.partial))
    }
  }

  AgentLink {
    id: link
    shown: panel.agentWindow !== null && (panel.overlay || panel.inFull)
    onFailed: panel.say("The agent didn't start. Your words are kept for the next try.")
  }

  // ------------------------------------------------------------------ the window

  property string address: ""
  readonly property var hyprTop: {
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++) if (panel.agentWindow && list[i].wayland === panel.agentWindow) return list[i]
    return null
  }
  onHyprTopChanged: if (hyprTop) { address = "0x" + String(hyprTop.address).replace(/^0x/, ""); placeSoon.restart() }
  onAgentWindowChanged: {
    if (agentWindow) { if (shownMs < 0 && pressed > 0) shownMs = Date.now() - pressed; opening.stop() }
    else { address = ""; pinned = floating = true; wasFull = false; if (!opening.running) view = "none" }
  }
  // As phone.lua's rule opens it.
  property bool floating: true
  property bool pinned: true

  function request(list) { for (var i = 0; i < list.length; i++) Hyprland.dispatch(list[i]) }

  function show() {
    if (view === "overlay") return "ok"
    if (view === "full") wasFull = true
    link.ready()
    view = "overlay"
    Hyprland.refreshMonitors()
    if (agentWindow) placeNow()
    else { opening.restart(); Quickshell.execDetached(Agent.WINDOW_ARGV) }
    return "ok"
  }
  // The window has this long to appear before the overlay gives up on it.
  Timer { id: opening; interval: 8000; onTriggered: if (!panel.agentWindow) panel.view = "none" }

  // What the bar keeps free at the top. Quickshell knows it only from the last time it asked, and that may have
  // been before there was a bar: show() asks again.
  readonly property int barRoom: {
    var m = Hyprland.focusedMonitor, ipc = m ? m.lastIpcObject || {} : {}
    return ipc.reserved ? Number(ipc.reserved[1]) || 0 : 0
  }
  onBarRoomChanged: if (overlay) placeSoon.restart()

  function placeNow() {
    if (!address || view !== "overlay" || areaHeight <= 0) return
    request(Agent.overlayRequests(address, Agent.place(barRoom,areaWidth, areaHeight, rowHeight), floating, pinned))
    floating = pinned = true
  }
  Timer { id: placeSoon; interval: 40; onTriggered: panel.placeNow() }
  onAreaHeightChanged: if (overlay) placeSoon.restart()
  onAreaWidthChanged: if (overlay) placeSoon.restart()

  function full() {
    if (!address) return "no window"
    view = "full"
    request(Agent.fullRequests(address, pinned))
    floating = pinned = false
    return "ok"
  }

  // Only the window goes; the session works on.
  function close() {
    if (view === "none") return "ok"
    if (view === "overlay" && wasFull && address) {
      wasFull = false
      full()
      Hyprland.dispatch('hl.dsp.focus({ workspace = "previous" })')
      return "ok"
    }
    view = "none"
    if (agentWindow) agentWindow.close()
    return "ok"
  }

  // From the full window back over the app that was there before.
  function shrink() {
    if (view !== "full" || !address) return "no"
    Hyprland.dispatch('hl.dsp.focus({ workspace = "previous" })')
    view = "overlay"
    wasFull = false
    placeSoon.restart()
    return "ok"
  }

  function snapshot() {
    return JSON.stringify({ phase: phase, view: view, inFull: inFull, partial: partial, message: message, desk: desk,
      kept: link.words.length, address: address, listenMs: listenMs, shownMs: shownMs })
  }

  // Back (Bubble.qml registers it): words being spoken are thrown away, the overlay goes.
  function back() { if (phase !== "idle") discard(""); close(); return true }

  // ------------------------------------------------------------------ the strip

  component RoundButton: Rectangle {
    id: button
    property string glyph: ""
    property string label: ""
    property bool strong: false
    signal tapped()
    width: panel.rowHeight - Style.space(4)
    height: width
    radius: width / 2
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    color: strong ? (panel.recording ? Commons.Color.urgent : Commons.Color.accent) : area.pressed ? Qt.darker(Commons.Color.popups.background, 1.3) : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: label
    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.glyph
      color: button.strong ? Commons.Color.background : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Math.round(button.height * 0.5)
    }
    MouseArea { id: area; anchors.fill: parent; onClicked: button.tapped() }
  }

  component Strip: Rectangle {
    id: strip
    property bool inWindow: false
    color: Commons.Color.popups.background
    implicitHeight: panel.rowHeight + Style.space(8) + (words.visible ? words.height + Style.space(8) : 0)
    Rectangle { width: parent.width; height: Math.max(2, Style.space(2)); color: panel.recording ? Commons.Color.urgent : Commons.Color.popups.border }

    DragHandler {
      target: null
      property string way: ""
      onActiveTranslationChanged: if (active) way = Agent.swipe(activeTranslation.x, activeTranslation.y)
      onActiveChanged: {
        if (active) { way = ""; return }
        if (way === "up" && !strip.inWindow) panel.full()
        else if (way === "down") { if (strip.inWindow) panel.shrink(); else { if (panel.recording) panel.discard(""); panel.close() } }
        way = ""
      }
    }
    Rectangle {
      visible: !strip.inWindow
      anchors { top: parent.top; topMargin: Style.space(5); horizontalCenter: parent.horizontalCenter }
      width: Style.space(36); height: Style.space(4); radius: height / 2
      color: Commons.Color.popups.text
      opacity: 0.35
    }
    Row {
      id: row
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: panel.leftRoom; rightMargin: panel.rightRoom; bottomMargin: Style.space(2) }
      height: panel.rowHeight
      spacing: Style.space(4)
      Text {
        width: parent.width - buttons.width - parent.spacing
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: strip.inWindow && panel.partial !== "" && panel.phase !== "idle" ? Agent.tail(panel.partial, 70)
              : Agent.status(panel.desk, panel.phase, panel.message) + (panel.phase === "listening" ? "  " + Math.floor(panel.elapsed / 60) + ":" + ("0" + panel.elapsed % 60).slice(-2) : "")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      Row {
        id: buttons
        height: parent.height
        spacing: Style.space(4)
        // Three places that never move, so the tap that sends lands where the tap to talk did.
        RoundButton {
          label: panel.recording ? "Send" : "Talk"
          strong: true
          glyph: String.fromCodePoint(panel.recording ? 0xF048A : 0xF036C)   // send, microphone
          enabled: strip.inWindow || !panel.holding
          opacity: !enabled ? 0 : panel.phase === "transcribing" ? 0.4 : 1
          onTapped: panel.press()
        }
        RoundButton {
          label: "Full window"
          visible: !strip.inWindow
          enabled: panel.phase === "idle"
          opacity: enabled ? 1 : 0
          glyph: String.fromCodePoint(0xF0143)
          onTapped: panel.full()
        }
        RoundButton {
          readonly property bool down: strip.inWindow && panel.phase === "idle"
          label: panel.phase !== "idle" ? "Throw the words away" : down ? "Back over the app" : "Close"
          glyph: String.fromCodePoint(down ? 0xF0140 : 0xF0156)
          onTapped: panel.phase !== "idle" ? panel.discard("") : down ? panel.shrink() : panel.close()
        }
      }
    }
    Text {
      id: words
      visible: !strip.inWindow && text !== ""
      opacity: panel.phase === "idle" ? 0.7 : 1
      anchors { left: parent.left; right: parent.right; bottom: row.top; leftMargin: panel.leftRoom; rightMargin: panel.rightRoom }
      height: Math.min(implicitHeight, font.pixelSize * 4.5)
      verticalAlignment: Text.AlignBottom
      clip: true
      textFormat: Text.PlainText
      text: Agent.above(panel.desk, panel.phase, panel.partial)
      color: Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      wrapMode: Text.Wrap
    }
  }

  readonly property int termHeight: Agent.termHeight(areaHeight, rowHeight)

  // As large as what the bar, the keyboard and the home strip leave free, so it is also the measure for the window;
  // only the strip is drawn and takes touches.
  PanelWindow {
    id: stripWindow
    visible: panel.overlay
    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    mask: Region { item: overlayStrip }
    WlrLayershell.namespace: "omamobile-agent"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    onWidthChanged: panel.areaWidth = width
    onHeightChanged: panel.areaHeight = height
    IdleInhibitor { window: stripWindow; enabled: panel.phase !== "idle" }
    // Until the window is there, a plain ground of its size: nothing jumps.
    Rectangle {
      visible: panel.agentWindow === null
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
      height: panel.termHeight
      color: Commons.Color.background
    }
    Strip {
      id: overlayStrip
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: panel.termHeight }
      height: implicitHeight
    }
  }

  // In the full window: at its bottom, with room of its own, so it covers no line of the session.
  PanelWindow {
    id: fullWindow
    visible: panel.inFull
    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    anchors { bottom: true; left: true; right: true }
    implicitHeight: fullStrip.implicitHeight
    exclusiveZone: implicitHeight
    color: "transparent"
    WlrLayershell.namespace: "omamobile-agent-full"
    // Above the keyboard's layer: then it gets its room after the keyboard, and stands on top of it.
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    IdleInhibitor { window: fullWindow; enabled: panel.phase !== "idle" }
    Strip { id: fullStrip; inWindow: true; anchors.fill: parent }
  }
}
