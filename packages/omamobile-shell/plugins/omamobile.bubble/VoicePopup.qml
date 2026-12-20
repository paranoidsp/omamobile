// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "PopupModel.js" as Model

// The bubble's voice popup (bubble v2, KV 2026-12-20 ~17:55). A tap on the
// bubble opens it listening: Voxtype records (the same daemon and model as
// the keyboard's dictation, `voxtype record start --no-osd --file`), and
// omamobile-voice-preview shows the words live, chunked with tiny.en, as
// the voice bar does. Done stops the recording and the words come back
// editable; Cancel throws them away. "Do it" hands them to
// omamobile-bubble-route: local rules (no model, offline) turn phone-control
// phrases into an action; a call, a text, the hotspot and a feedback issue
// wait for a confirm step that shows exactly what will happen. A phrase no
// rule matches shows the words with Ask Claude (the one button that sends
// them to a cloud model), Type into app, and Cancel.
//
// The microphone: the preview's capture runs only while listening (its
// Process stops with SIGTERM the moment the phase leaves "listening"), and
// every way out of a recording phase (Cancel, closing, the time cap, the
// popup going away) cancels Voxtype's recording. Nothing here touches the
// codec's mixer controls (the mic-no-stream bug was a shared control).
Item {
  id: popup

  property string phase: "idle"
  property string partial: ""
  property string message: ""
  property var plan: null
  property var candidates: []
  property string url: ""
  property bool previewUnavailable: false
  // The agent window is open: the status row links to it.
  property bool agentOpen: false
  signal openAgent()
  readonly property bool shown: phase !== "idle"
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
  readonly property string transcriptPath: Model.transcriptPath(runtimeDir)
  readonly property int touchSize: Math.max(44, Style.space(48))
  readonly property color foreground: Commons.Color.popups.text
  property double listenStart: 0
  property real elapsed: 0

  signal haptic()

  // ------------------------------------------------------------------ actions

  // A tap on the bubble: open listening, or (open already) close it.
  function toggle() {
    if (phase === "idle") listen()
    else close()
    return "ok"
  }

  function listen() {
    plan = null
    message = ""
    partial = ""
    url = ""
    candidates = []
    previewUnavailable = false
    editor.text = ""
    phase = "starting"
    haptic()
    startProc.running = false
    startProc.command = Model.startArgv(transcriptPath)
    startProc.running = true
    startTimeout.restart()
  }

  // Done: stop the recording; the words come back to review.
  function done() {
    if (!Model.recordingPhase(phase)) return "idle"
    startTimeout.stop()
    phase = "transcribing"
    Quickshell.execDetached(Model.STOP_ARGV)
    transcriptProc.running = false
    transcriptProc.command = Model.transcriptArgv(transcriptPath)
    transcriptProc.running = true
    return "ok"
  }

  // Open the review page with text (typing instead of speaking; tests).
  function review(text) {
    releaseMic()
    phase = "review"
    editor.text = Model.clean(text)
    return "ok"
  }

  function act() {
    if (phase === "confirm") return confirmPlan()
    var text = Model.clean(editor.text)
    if (phase !== "review" || text === "") return "nothing"
    editor.focus = false
    phase = "routing"
    message = ""
    planProc.running = false
    planProc.command = Model.planArgv(text)
    planProc.running = true
    return "ok"
  }

  // The explicit cloud step: only the Ask Claude button calls this.
  function askClaude() {
    var text = plan && plan.text ? plan.text : Model.clean(editor.text)
    if (phase !== "unmatched" || text === "") return "nothing"
    phase = "routing"
    message = "Asking Claude (uses your Claude plan)…"
    planProc.running = false
    planProc.command = Model.askArgv(text)
    planProc.running = true
    return "ok"
  }

  function typeIntoApp() {
    if (phase !== "unmatched" || !plan || !plan.text) return "nothing"
    plan = Model.typePlan(plan.text)
    phase = "running"
    message = ""
    runProc.running = false
    runProc.command = Model.runArgv(plan, false)
    runProc.running = true
    return "ok"
  }

  function confirmPlan() {
    if (phase !== "confirm" || !plan) return "nothing"
    runPlan(true)
    return "ok"
  }

  function runPlan(confirmed) {
    phase = "running"
    runProc.running = false
    runProc.command = Model.runArgv(plan, confirmed)
    runProc.running = true
  }

  function edit() {
    phase = "review"
    message = ""
    return "ok"
  }

  function releaseMic() {
    if (Model.recordingPhase(phase) || phase === "transcribing")
      Quickshell.execDetached(Model.CANCEL_ARGV)
    startTimeout.stop()
    transcriptProc.running = false
  }

  function close() {
    releaseMic()
    planProc.running = false
    editor.focus = false
    phase = "idle"
    return "ok"
  }

  function snapshot() {
    return JSON.stringify({ phase: phase, partial: partial, text: editor.text, message: message, plan: plan,
                            url: url, elapsed: elapsed })
  }

  Component.onDestruction: releaseMic()

  // ------------------------------------------------------------------ processes

  Process {
    id: startProc
    onExited: function(code) {
      if (popup.phase !== "starting") return
      if (code !== 0) {
        // No mic (or Voxtype isn't running): type instead.
        popup.phase = "review"
        popup.message = "Voice isn't available right now. Type what you want instead."
        return
      }
      startTimeout.stop()
      popup.listenStart = Date.now()
      popup.elapsed = 0
      popup.phase = "listening"
    }
  }

  Timer {
    id: startTimeout
    interval: 5000
    onTriggered: if (popup.phase === "starting") {
      popup.releaseMic()
      popup.phase = "review"
      popup.message = "The mic didn't start. Type what you want instead."
    }
  }

  // The time cap: Done by itself, so the mic is never left open.
  Timer {
    interval: 250
    repeat: true
    running: popup.phase === "listening"
    onTriggered: {
      popup.elapsed = (Date.now() - popup.listenStart) / 1000
      if (popup.elapsed * 1000 >= Model.MAX_LISTEN_MS) popup.done()
    }
  }

  Process {
    id: previewProc
    command: Model.PREVIEW_ARGV
    running: Model.previewRuns(popup.phase)
    stdout: SplitParser {
      onRead: function(line) {
        var p = Model.parsePartial(line)
        if (!p) return
        if (p.status) popup.previewUnavailable = true
        else if (popup.phase === "listening" || popup.phase === "transcribing") popup.partial = p.text
      }
    }
  }

  Process {
    id: transcriptProc
    stdout: StdioCollector { id: transcriptOut; waitForEnd: true }
    onExited: {
      if (popup.phase !== "transcribing") return
      var text = Model.reviewText(transcriptOut.text, popup.partial)
      popup.phase = "review"
      editor.text = text
      if (text === "") popup.message = "Didn't catch that. Say it again, or type it."
    }
  }

  Process {
    id: planProc
    stdout: StdioCollector { id: planOut; waitForEnd: true }
    onExited: {
      if (popup.phase !== "routing") return
      var r = Model.afterPlan(planOut.text)
      popup.plan = r.plan || null
      popup.message = r.message || ""
      popup.candidates = r.candidates || []
      if (r.phase === "running") popup.runPlan(false)
      else popup.phase = r.phase
    }
  }

  Process {
    id: runProc
    stdout: StdioCollector { id: runOut; waitForEnd: true }
    onExited: function(code) {
      if (popup.phase !== "running") return
      var r = Model.afterRun(runOut.text, code)
      popup.message = r.message
      popup.url = r.url || ""
      popup.phase = r.phase
      if (r.phase === "done") doneTimer.restart()
    }
  }

  Timer {
    id: doneTimer
    interval: Model.DONE_CLOSE_MS
    onTriggered: if (popup.phase === "done" && popup.url === "") popup.close()
  }

  // ------------------------------------------------------------------ the card

  PanelWindow {
    id: win
    screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    visible: popup.shown
    anchors { bottom: true; left: true; right: true }
    implicitHeight: card.implicitHeight + Style.gapsOut * 2
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-bubble-popup"
    WlrLayershell.layer: WlrLayer.Overlay
    // The app keeps the keyboard while listening; only the review page edits text.
    WlrLayershell.keyboardFocus: Model.wantsKeyboard(popup.phase) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    IdleInhibitor { window: win; enabled: popup.shown }

    BorderSurface {
      id: card
      objectName: "bubblePopup"
      anchors.fill: parent
      anchors.margins: Style.gapsOut
      implicitHeight: column.implicitHeight + Style.spacing.xl * 2
      color: Commons.Color.popups.background
      borderSpec: Border.flat(popup.phase === "listening" ? Commons.Color.urgent
                              : popup.phase === "error" ? Commons.Color.urgent
                              : popup.phase === "confirm" ? Commons.Color.accent
                              : Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius

      Column {
        id: column
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.spacing.xl }
        spacing: Style.spacing.lg

        // The status line: what is happening, the route chosen, the time.
        Row {
          width: parent.width
          spacing: Style.spacing.lg
          Rectangle {
            width: Style.space(10); height: width; radius: width / 2
            anchors.verticalCenter: parent.verticalCenter
            color: popup.phase === "listening" ? Commons.Color.urgent : Commons.Color.accent
            SequentialAnimation on opacity {
              running: popup.phase === "listening"
              loops: Animation.Infinite
              NumberAnimation { to: 0.3; duration: 600 }
              NumberAnimation { to: 1; duration: 600 }
            }
          }
          Text {
            objectName: "status"
            width: parent.width - Style.space(10) - Style.spacing.lg * 3 - timeText.width - (agentLink.visible ? agentLink.width : 0)
            textFormat: Text.PlainText
            text: Model.statusText(popup.phase)
                  + (popup.plan && popup.plan.category && popup.phase !== "review"
                     ? " · " + Model.CATEGORY_LABELS[popup.plan.category] : "")
            color: popup.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
          }
          Text {
            id: agentLink
            objectName: "agentLink"
            visible: popup.agentOpen && (popup.phase === "review" || popup.phase === "listening")
            textFormat: Text.PlainText
            text: "Agent ›"
            color: Commons.Color.accent
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
            MouseArea { anchors.fill: parent; anchors.margins: -Style.spacing.lg; onClicked: popup.openAgent() }
          }
          Text {
            id: timeText
            textFormat: Text.PlainText
            visible: popup.phase === "listening"
            text: Math.floor(popup.elapsed / 60) + ":" + ("0" + Math.floor(popup.elapsed % 60)).slice(-2)
            color: popup.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }

        // Live words while listening and transcribing.
        Text {
          objectName: "partial"
          width: parent.width
          visible: popup.phase === "listening" || popup.phase === "transcribing" || popup.phase === "starting"
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          maximumLineCount: 4
          elide: Text.ElideLeft
          text: popup.partial !== "" ? popup.partial
                : popup.previewUnavailable ? "Speak now; the words appear when you tap Done."
                : popup.phase === "listening" ? "Speak now…" : ""
          color: popup.partial !== "" ? popup.foreground : Qt.darker(popup.foreground, 1.6)
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
        }

        // Review: the words, editable.
        Flickable {
          width: parent.width
          height: visible ? Math.min(Style.space(150), Math.max(Style.space(88), editor.implicitHeight)) : 0
          visible: popup.phase === "review"
          contentHeight: editor.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          Controls.TextArea.flickable: Controls.TextArea {
            id: editor
            objectName: "editor"
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText
            color: popup.foreground
            placeholderText: "Say or type what you want"
            placeholderTextColor: Qt.darker(popup.foreground, 1.6)
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            leftPadding: Style.spacing.lg; rightPadding: Style.spacing.lg
            topPadding: Style.spacing.lg; bottomPadding: Style.spacing.lg
            background: BorderSurface {
              color: Style.controlFill(editor.activeFocus, false, popup.foreground, Commons.Color.accent)
              borderSpec: Border.controlSpec(editor.activeFocus ? "focus" : "normal", popup.foreground, Commons.Color.accent)
              radius: Style.cornerRadius
            }
          }
        }

        // What will happen (confirm), the outcome (done) or the problem (error).
        Text {
          objectName: "message"
          width: parent.width
          visible: popup.message !== ""
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: popup.message
          color: popup.phase === "error" ? Commons.Color.urgent : popup.foreground
          font.family: Style.font.family
          font.pixelSize: popup.phase === "confirm" ? Style.font.subtitle : Style.font.body
          font.bold: popup.phase === "confirm"
        }

        // The feedback issue as it will be filed.
        Flickable {
          width: parent.width
          height: visible ? Math.min(Style.space(260), draftText.implicitHeight) : 0
          visible: popup.phase === "confirm" && popup.plan && popup.plan.category === "feedback"
          contentHeight: draftText.implicitHeight
          clip: true
          Text {
            id: draftText
            objectName: "draft"
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: Model.draftPreview(popup.plan, 1200)
            color: popup.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }
        }

        // ---------- buttons
        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "starting" || popup.phase === "listening" || popup.phase === "transcribing"
          PopupAction {
            objectName: "done"
            width: (parent.width - parent.spacing) * 2 / 3
            label: popup.phase === "transcribing" ? "Transcribing…" : "Done"
            primary: true
            enabled: popup.phase === "listening"
            onTapped: popup.done()
          }
          PopupAction { width: (parent.width - parent.spacing) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "review"
          PopupAction {
            objectName: "act"
            width: (parent.width - parent.spacing * 2) / 3
            label: "Do it"
            primary: true
            enabled: Model.clean(editor.text) !== ""
            onTapped: popup.act()
          }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Again"; onTapped: popup.listen() }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "unmatched"
          PopupAction {
            objectName: "askClaude"
            width: (parent.width - parent.spacing * 2) / 3
            label: "Ask Claude"
            primary: true
            onTapped: popup.askClaude()
          }
          PopupAction {
            objectName: "typeIntoApp"
            width: (parent.width - parent.spacing * 2) / 3
            label: "Type into app"
            onTapped: popup.typeIntoApp()
          }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "confirm"
          PopupAction {
            objectName: "confirm"
            width: (parent.width - parent.spacing * 2) / 3
            label: Model.confirmVerb(popup.plan)
            primary: true
            onTapped: popup.confirmPlan()
          }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Edit"; onTapped: popup.edit() }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "error" || popup.phase === "done" || popup.phase === "routing" || popup.phase === "running"
          PopupAction {
            width: (parent.width - parent.spacing) / 2
            label: "Edit"
            visible: popup.phase === "error"
            onTapped: popup.edit()
          }
          PopupAction {
            width: (parent.width - parent.spacing) / 2
            label: popup.phase === "routing" || popup.phase === "running" ? "Hide" : "Close"
            onTapped: popup.close()
          }
        }
      }
    }
  }

  component PopupAction: BorderSurface {
    id: actionItem
    property string label: ""
    property bool primary: false
    property color tone: Commons.Color.accent
    property color foreground: Commons.Color.popups.text
    signal tapped()
    height: visible ? Math.max(44, Style.space(48)) : 0
    radius: Style.cornerRadius
    opacity: enabled ? 1 : 0.45
    color: actionTouch.pressed ? Style.pressedFillFor(actionItem.foreground, actionItem.tone)
      : actionItem.primary ? Util.alpha(actionItem.tone, Style.selectedFillAlpha)
      : Style.normalFillFor(actionItem.foreground, Commons.Color.accent)
    borderSpec: actionItem.primary ? Border.flat(actionItem.tone, Math.max(1, Style.normalBorderWidth))
      : Border.controlSpec("normal", actionItem.foreground, Commons.Color.accent)
    Text {
      anchors.centerIn: parent
      width: parent.width - Style.spacing.lg * 2
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: actionItem.label
      color: actionItem.primary ? actionItem.tone : actionItem.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
      elide: Text.ElideRight
    }
    MouseArea {
      id: actionTouch
      anchors.fill: parent
      enabled: actionItem.enabled
      onClicked: actionItem.tapped()
    }
  }
}
