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
import "Readable.js" as Readable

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
// What to do with the words (KV 2026-12-21 ~19:20, "more like squeekboard"):
// the keyboard's dictation bar has a destination chip whose chevron drops
// down the choices; the bubble has the same chip and list (Phone command,
// Ask Claude, Type here, Copy to clipboard), from the moment it listens.
// Choosing only selects; the primary button (its verb follows the choice)
// acts. Ask Claude shows a seconds counter and a Stop button, and has a
// hard limit, because `claude -p` takes tens of seconds to start on a
// phone and a static "Asking…" line looked like a hang.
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
  // Where the words go (PopupModel.DESTS); the chip's list is open.
  property string dest: "command"
  property bool chooserOpen: false
  property double askStart: 0
  property real askElapsed: 0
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
    chooserOpen = false
    // Every recording starts on Phone command (local), as the voice bar starts on its context's destination.
    dest = "command"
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
    transcribeGuard.restart()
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

  // The chip's list: pick where the words go (selects only; the primary button acts).
  function choose(d) {
    if (Model.DESTS.indexOf(d) < 0) return "unknown"
    if (phase === "unmatched" && d === "command") return "nothing"
    dest = d
    chooserOpen = false
    return "ok"
  }

  // The words to act on: the editor on the review page, the plan's after "no match".
  function words() {
    return phase === "unmatched" && plan && plan.text ? Model.clean(plan.text) : Model.clean(editor.text)
  }

  // The primary button: what the chip says.
  function primary() {
    if (phase === "confirm") return confirmPlan()
    if (phase !== "review" && phase !== "unmatched") return "nothing"
    chooserOpen = false
    if (dest === "ask") return askClaude()
    if (dest === "type") return typeIntoApp()
    if (dest === "copy") return copyText()
    if (phase === "unmatched") { chooserOpen = true; return "choose" }
    return act()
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
    var text = words()
    if ((phase !== "unmatched" && phase !== "review") || text === "") return "nothing"
    editor.focus = false
    dest = "ask"
    askStart = Date.now()
    askElapsed = 0
    phase = "asking"
    message = Model.askNote(0)
    planProc.running = false
    planProc.command = Model.askArgv(text)
    planProc.running = true
    askGuard.restart()
    return "ok"
  }

  // Stop: ends the router, which ends claude (its own process group); the words come back.
  function stopAsk() {
    if (phase !== "asking") return "nothing"
    askGuard.stop()
    planProc.running = false
    phase = "review"
    message = "Stopped. Nothing was done."
    return "ok"
  }

  function typeIntoApp() {
    var text = words()
    if ((phase !== "unmatched" && phase !== "review") || text === "") return "nothing"
    editor.focus = false
    plan = Model.typePlan(text)
    phase = "running"
    message = ""
    runProc.running = false
    runProc.command = Model.runArgv(plan, false)
    runProc.running = true
    return "ok"
  }

  function copyText() {
    var text = words()
    if ((phase !== "unmatched" && phase !== "review") || text === "") return "nothing"
    editor.focus = false
    plan = { ok: true, category: "copy", text: text }
    phase = "running"
    message = ""
    runProc.running = false
    runProc.command = Model.copyArgv(text)
    runProc.running = true
    return "ok"
  }

  // From Claude's answer: copy it, or hand the words to the on-phone agent (the confirm is this tap).
  function copyAnswer() {
    if (phase !== "answer" || !plan || !plan.answer) return "nothing"
    var text = String(plan.answer)
    plan = { ok: true, category: "copy", text: text }
    phase = "running"
    message = ""
    runProc.running = false
    runProc.command = Model.copyArgv(text)
    runProc.running = true
    return "ok"
  }
  function askAgent() {
    if (phase !== "answer" || !plan) return "nothing"
    phase = "confirm"
    return confirmPlan()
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
    if (plan && plan.text && Model.clean(editor.text) === "") editor.text = plan.text
    phase = "review"
    message = ""
    return "ok"
  }

  function releaseMic() {
    if (Model.recordingPhase(phase) || phase === "transcribing")
      Quickshell.execDetached(Model.CANCEL_ARGV)
    startTimeout.stop()
    transcribeGuard.stop()
    transcriptProc.running = false
  }

  function close() {
    releaseMic()
    askGuard.stop()
    planProc.running = false
    editor.focus = false
    chooserOpen = false
    phase = "idle"
    return "ok"
  }

  function snapshot() {
    return JSON.stringify({ phase: phase, partial: partial, text: editor.text, message: message, plan: plan,
                            url: url, elapsed: elapsed, dest: dest, chooser: chooserOpen,
                            choices: Model.destChoices(phase), askElapsed: askElapsed })
  }

  // For on-phone touch tests (tools/bubble-test.sh): the visible buttons, chip and list rows in the popup
  // window's logical px; add the layer's position (hyprctl layers, namespace omamobile-bubble-popup).
  function geometry() {
    var out = { parts: {}, buttons: [] }
    function walk(item) {
      if (!item || !item.visible || item.opacity === 0) return
      var p = item.mapToItem(null, 0, 0)
      var r = { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(item.width), h: Math.round(item.height) }
      if (item.objectName) out.parts[item.objectName] = r
      if (item.label !== undefined && item.primary !== undefined) out.buttons.push(Object.assign({ label: String(item.label) }, r))
      for (var i = 0; i < item.children.length; i++) walk(item.children[i])
    }
    walk(card)
    out.window = { w: Math.round(card.width + Style.gapsOut * 2), h: Math.round(win.implicitHeight) }
    return JSON.stringify(out)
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
      transcribeGuard.stop()
      var text = Model.reviewText(transcriptOut.text, popup.partial)
      popup.phase = "review"
      editor.text = text
      popup.message = text === "" ? Model.NOTHING_HEARD : ""
      // As the voice bar: Type here and Copy chosen before Done deliver the moment it is text.
      if (text !== "" && (popup.dest === "type" || popup.dest === "copy")) popup.primary()
    }
  }

  // Transcribing never sits forever (a recording whose capture died can leave Voxtype's state stuck).
  Timer {
    id: transcribeGuard
    interval: Model.TRANSCRIBE_GUARD_MS
    onTriggered: if (popup.phase === "transcribing") {
      popup.releaseMic()
      popup.phase = "review"
      editor.text = Model.clean(popup.partial)
      popup.message = editor.text === "" ? Model.NOTHING_HEARD : "Transcribing took too long; these are the live words."
    }
  }

  // Ask Claude: the counter, and a guard past the router's own limit.
  Timer {
    interval: 500
    repeat: true
    running: popup.phase === "asking"
    onTriggered: {
      popup.askElapsed = (Date.now() - popup.askStart) / 1000
      popup.message = Model.askNote(popup.askElapsed)
    }
  }
  Timer {
    id: askGuard
    interval: Model.ASK_GUARD_MS
    onTriggered: if (popup.phase === "asking") {
      planProc.running = false
      popup.phase = "error"
      popup.message = "Claude didn't answer in " + Model.ASK_LIMIT_S + " s. Nothing was done."
    }
  }

  Process {
    id: planProc
    stdout: StdioCollector { id: planOut; waitForEnd: true }
    onExited: {
      if (popup.phase !== "routing" && popup.phase !== "asking") return
      askGuard.stop()
      var r = Model.afterPlan(planOut.text)
      popup.plan = r.plan || null
      popup.message = r.message || ""
      popup.candidates = r.candidates || []
      if (r.phase === "running") popup.runPlan(false)
      else popup.phase = r.phase
      if (r.phase === "unmatched") { popup.dest = ""; popup.chooserOpen = true }
    }
  }

  Process {
    id: runProc
    stdout: StdioCollector { id: runOut; waitForEnd: true }
    onExited: function(code) {
      if (popup.phase !== "running") return
      var r = Model.afterRun(runOut.text, code)
      if (code === 0 && popup.plan && popup.plan.category === "copy") r.message = "Copied. Paste it anywhere."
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
            text: popup.phase === "asking" ? Model.askStatus(popup.askElapsed)
                  : Model.statusText(popup.phase)
                  + (popup.plan && popup.plan.category && popup.phase !== "review" && popup.phase !== "unmatched"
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

        // Where the words go: the voice bar's chip and drop-down list.
        readonly property bool choosing: popup.phase === "starting" || popup.phase === "listening"
                                         || popup.phase === "transcribing" || popup.phase === "review"
                                         || popup.phase === "unmatched"
        DestChip {
          id: destChip
          objectName: "destChip"
          visible: column.choosing
          maxWidth: column.width
          label: Model.destLabel(popup.dest)
          glyph: Model.destGlyph(popup.dest)
          tone: popup.dest === "" ? Commons.Color.accent : popup.foreground
          open: popup.chooserOpen
          Accessible.name: "What to do with the words: " + label + ". Change"
          onTapped: popup.chooserOpen = !popup.chooserOpen
        }
        Column {
          id: chooser
          objectName: "destChooser"
          width: parent.width
          visible: column.choosing && popup.chooserOpen
          spacing: 0
          Repeater {
            model: Model.destChoices(popup.phase)
            delegate: OptionRow {
              required property var modelData
              width: chooser.width
              objectName: "dest-" + modelData
              title: Model.destLabel(modelData)
              note: Model.destNote(modelData)
              chosen: modelData === popup.dest
              onTapped: popup.choose(modelData)
            }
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
            label: popup.phase === "transcribing" ? "Transcribing…" : "Done · " + Model.destVerb(popup.dest)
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
            label: Model.destVerb(popup.dest)
            primary: true
            enabled: Model.clean(editor.text) !== ""
            onTapped: popup.primary()
          }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Again"; onTapped: popup.listen() }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "unmatched"
          PopupAction {
            objectName: "unmatchedGo"
            width: (parent.width - parent.spacing * 2) / 3
            label: Model.destVerb(popup.dest)
            primary: true
            enabled: popup.dest !== "" && popup.dest !== "command"
            onTapped: popup.primary()
          }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Edit"; onTapped: popup.edit() }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Cancel"; onTapped: popup.close() }
        }

        Row {
          width: parent.width; height: popup.touchSize; spacing: Style.spacing.lg
          layoutDirection: Qt.RightToLeft
          visible: popup.phase === "answer"
          PopupAction {
            objectName: "copyAnswer"
            width: (parent.width - parent.spacing * 2) / 3
            label: "Copy"
            primary: true
            onTapped: popup.copyAnswer()
          }
          PopupAction { objectName: "askAgent"; width: (parent.width - parent.spacing * 2) / 3; label: "Ask agent"; onTapped: popup.askAgent() }
          PopupAction { width: (parent.width - parent.spacing * 2) / 3; label: "Close"; onTapped: popup.close() }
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
          visible: popup.phase === "error" || popup.phase === "done" || popup.phase === "routing"
                   || popup.phase === "running" || popup.phase === "asking"
          PopupAction {
            objectName: "stopAsk"
            width: parent.width
            label: "Stop"
            visible: popup.phase === "asking"
            onTapped: popup.stopAsk()
          }
          PopupAction {
            width: (parent.width - parent.spacing) / 2
            label: "Edit"
            visible: popup.phase === "error"
            onTapped: popup.edit()
          }
          PopupAction {
            width: (parent.width - parent.spacing) / 2
            visible: popup.phase !== "asking"
            label: popup.phase === "routing" || popup.phase === "running" ? "Hide" : "Close"
            onTapped: popup.close()
          }
        }
      }
    }
  }

  // The voice bar's chip and option row (plugins/omamobile.voice/Voice.qml), so the two read the same.
  component DestChip: BorderSurface {
    id: chip
    property string label: ""
    property string glyph: ""
    property color tone: Commons.Color.popups.text
    property bool open: false
    // The widest it may be (the caller's room); the label elides past it.
    property real maxWidth: 1000
    signal tapped()
    readonly property int touchSize: Math.max(56, Style.space(56))
    height: chip.touchSize
    width: chipRow.implicitWidth + Style.spacing.controlPaddingX * 2
    radius: Style.cornerRadius
    color: chipTouch.pressed ? Style.pressedFillFor(chip.tone, Commons.Color.accent)
      : Style.normalFillFor(chip.tone, Commons.Color.accent)
    borderSpec: Border.flat(Util.alpha(chip.tone, 0.5), Math.max(1, Style.normalBorderWidth))
    Accessible.role: Accessible.Button

    Row {
      id: chipRow
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      spacing: Style.spacing.md

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: chip.glyph
        color: chip.tone
        font.family: Style.font.family
        font.pixelSize: Style.font.iconLarge
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, Math.min(implicitWidth, chip.maxWidth - Style.spacing.controlPaddingX * 2 - Style.font.iconLarge * 2 - Style.spacing.md * 3))
        textFormat: Text.PlainText
        text: chip.label
        color: chip.tone
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: chip.enabled
        textFormat: Text.PlainText
        // nf-md-chevron_down / up
        text: chip.open ? "󰅃" : "󰅀"
        color: chip.tone
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }

    MouseArea {
      id: chipTouch
      anchors.fill: parent
      enabled: chip.enabled
      onClicked: chip.tapped()
    }
  }

  // One destination in the chip's list: its name, and what it does.
  component OptionRow: Rectangle {
    id: optionItem
    property string title: ""
    property string note: ""
    property bool chosen: false
    signal tapped()
    height: Math.max(44, Style.space(44))
    radius: Style.cornerRadius
    color: optionTouch.pressed ? Style.pressedFillFor(Commons.Color.popups.text, Commons.Color.accent)
      : optionItem.chosen ? Commons.Color.menu.selectedBackground : "transparent"
    Accessible.role: Accessible.RadioButton
    Accessible.name: optionItem.title
    Accessible.checked: optionItem.chosen

    Text {
      anchors.left: parent.left
      anchors.leftMargin: Style.spacing.controlPaddingX
      anchors.right: optionNote.left
      anchors.rightMargin: Style.spacing.md
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: optionItem.title
      color: optionItem.chosen ? Commons.Color.menu.selectedText : Commons.Color.popups.text
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }

    Text {
      id: optionNote
      anchors.right: parent.right
      anchors.rightMargin: Style.spacing.controlPaddingX
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: optionItem.note
      color: Commons.Color.popups.text
      opacity: 0.7
      font.family: Style.font.family
      font.pixelSize: Readable.px(Style.font.caption)
    }

    MouseArea {
      id: optionTouch
      anchors.fill: parent
      onClicked: optionItem.tapped()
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
