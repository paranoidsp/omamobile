// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Readable.js" as Readable

// The volume keys' box, as Android's: at the edge beside the keys, the slider of the volume the keys are changing, the
// sound mode, and a button for the rest (every volume, the mode, Sound settings). omamobile-keys asks for it through
// QuickSettings.qml (volumeBar, volumeShow); omamobile-volume does the steps and stays the only one who knows a call's.
//
// The sliders move the role sinks in this process (PipeWire), so a drag starts nothing; on letting go
// `omamobile-volume set` runs once (the alarms' floor, a call's own gain).
//
// The window is only as large as the box, takes no keyboard focus, and closed it takes no touch. hypr/phone.lua lets it
// above the lock (above_lock 2): there it has volumes and the mode, and no way into Settings.
Item {
  id: root

  // QuickSettings.qml's `audio`: node(name), playing(role)
  property var pipes: null
  property bool opened: false
  property bool expanded: false
  // A call on the modem has no stream here; omamobile.call says when one runs (volumeCall).
  property bool inCall: false
  // One rings: the next key silences it and does nothing else.
  property bool ringing: false
  // Until the lock has answered, it counts as locked.
  property bool locked: true

  readonly property var names: ({ media: "Media", ring: "Ringtone & notifications", alarm: "Alarms", call: "Calls" })
  readonly property int alarmFloor: 10

  // ---------------------------------------------------------------- volumes

  function sink(role) { return pipes ? pipes.node("omamobile.role." + role) : null }
  readonly property var sinks: ({ media: sink("media"), ring: sink("ring"), alarm: sink("alarm"), call: sink("call") })
  readonly property bool available: !!sinks.media
  PwObjectTracker { objects: [root.sinks.media, root.sinks.ring, root.sinks.alarm, root.sinks.call].filter(function(s) { return !!s }) }

  // As omamobile-volume's `active`: what a key changes right now.
  function activeRole() {
    if (inCall || (pipes && pipes.playing("call"))) return "call"
    return pipes && pipes.playing("alarm") ? "alarm" : pipes && pipes.playing("ring") ? "ring" : "media"
  }
  // The volume the box is about: the keys' at the last press.
  property string role: "media"
  readonly property var roles: {
    var all = ["media", "ring", "alarm", "call"].filter(function(r) { return !!root.sinks[r] && r !== root.role })
    return root.sinks[root.role] ? [root.role].concat(all) : all
  }

  // A level said before the sink has it (a key's step, the end of a drag, a call's step): shown until then.
  property var said: ({})
  function say(role, percent) {
    var next = {}
    for (var r in said) next[r] = said[r]
    if (percent < 0) delete next[role]
    else next[role] = percent
    said = next
    if (percent >= 0) saidTimer.restart()
  }
  // omamobile-volume writes a call's level to its sink 1.5 s after the last press
  Timer { id: saidTimer; interval: root.role === "call" ? 4000 : 1500; onTriggered: root.said = ({}) }

  function percentOf(role) {
    if (said[role] !== undefined) return said[role]
    var s = sinks[role]
    return s && s.audio ? Math.round(Math.min(1, s.audio.volume) * 100) : 0
  }
  function mutedOf(role) { var s = sinks[role]; return !!(s && s.audio && s.audio.muted) }

  // What to say in place of a slider that would change nothing.
  function silenced(role) {
    if (mutedOf(role)) return "Muted"
    if (role === "ring" && mode === "vibrate") return "Vibrate only"
    if (role === "ring" && mode === "silent") return "Silent"
    if (role === "alarm" && alarms === "off") return "No alarms in this mode"
    if (role === "alarm" && alarms === "vibrate") return "Vibrate only"
    return ""
  }

  function drag(role, value) {
    var s = sinks[role]
    if (!s || !s.audio) return
    var percent = Math.max(role === "alarm" ? alarmFloor : 0, Math.round(value * 100))
    say(role, percent)
    s.audio.volume = percent / 100
  }
  function drop(role, value) {
    drag(role, value)
    Quickshell.execDetached(["omamobile-volume", "set", role, String(percentOf(role))])
  }
  function toggleMute(role) {
    var s = sinks[role]
    if (s && s.audio && role !== "alarm") s.audio.muted = !s.audio.muted
  }

  // ---------------------------------------------------------------- sound mode

  // omamobile-ring-mode watch: whether this phone has a slider for it, the mode, and each change of it.
  property bool hasSlider: true
  property string mode: ""
  property string alarms: ""
  readonly property var modes: [
    { id: "ring", label: "Ring", glyph: "󰕾" }, { id: "vibrate", label: "Vibrate", glyph: "󰕦" }, { id: "silent", label: "Silent", glyph: "󰖁" }]
  readonly property var modeNow: modes.filter(function(m) { return m.id === root.mode })[0] || modes[0]

  function modeLine(line) {
    var words = String(line).trim().split(" ")
    if (words[0] === "slider") hasSlider = words[1] === "yes"
    else if (words[0] === "mode") mode = words[1] || ""
  }
  function setMode(id) {
    if (!id || id === mode) return
    mode = id
    Quickshell.execDetached(["omamobile-ring-mode", "set", id, "--quiet"])
  }
  function nextMode() {
    setMode(mode === "ring" ? "vibrate" : mode === "vibrate" ? "silent" : "ring")
  }
  Process {
    id: modeWatch
    command: ["omamobile-ring-mode", "watch"]
    running: true
    stdout: SplitParser { onRead: function(line) { root.modeLine(line) } }
    onExited: function(code) { if (code === 0) modeAgain.start() }
  }
  Timer { id: modeAgain; interval: 5000; onTriggered: modeWatch.running = true }
  // What alarms do in this mode (Settings, Sound): only the open box says it.
  Process {
    id: alarmsRead
    command: ["omamobile-alarm-ring", "--how"]
    stdout: SplitParser { onRead: function(line) { root.alarms = String(line).trim() } }
  }
  onModeChanged: if (opened && expanded) alarmsLater.restart()
  Timer { id: alarmsLater; interval: 300; onTriggered: alarmsRead.running = true }

  // ---------------------------------------------------------------- open and close

  // A key: "up" and "down" with the level it leads to where that is known; "peek" is the box as soon as a key goes down,
  // before omamobile-keys knows what the press does, so not where it does something else. "no" where there are no role volumes: omamobile-keys then has Omarchy's bar.
  function key(direction) {
    if (!available) return "no"
    if (direction === "hide") { close(); return "ok" }
    if (direction === "peek" && (ringing || ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.appId === "omacam")) return "not now"
    var r = activeRole()
    role = r
    if (direction === "up" && mutedOf(r)) sinks[r].audio.muted = false
    if (direction !== "peek" && !inCall)
      say(r, Math.max(r === "alarm" ? alarmFloor : 0, Math.min(100, percentOf(r) + (direction === "down" ? -5 : 5))))
    show()
    return "ok"
  }
  // omamobile-volume's own answer: "media 45"
  function level(text) {
    var words = String(text).trim().split(/\s+/)
    var percent = parseInt(words[1], 10)
    if (!available || !names[words[0]] || !(percent >= 0 && percent <= 100)) return "no"
    role = words[0]
    say(role, percent)
    show()
    return "ok"
  }
  function show() {
    if (!opened) {
      askedAt = Date.now()
      drawnAt = 0
      expanded = false
      locked = true
      lockCheck.running = true
      opened = true
    }
    stay()
  }
  function expand() {
    expanded = true
    alarmsRead.running = true
    stay()
  }
  function close() {
    opened = false
    expanded = false
    held = false
  }

  // Gone 3 s after the last key or touch; never under a finger.
  property bool held: false
  function stay() { if (opened && !held) closeTimer.restart(); else closeTimer.stop() }
  onHeldChanged: { touchedAt = Date.now(); stay() }
  Timer { id: closeTimer; interval: 3000; onTriggered: root.close() }

  // A touch beside the box closes it and still reaches what is there, so this window can't be the one that hears it:
  // `omamobile-doubletap touches` says when a finger goes down anywhere, and one the box did not get was beside it.
  // Started a moment later, when the key's own work is done.
  property double touchedAt: 0
  Timer { id: touchesLater; interval: 400; running: root.opened; onTriggered: touches.running = true }
  onOpenedChanged: if (!opened) touches.running = false
  Process {
    id: touches
    command: ["omamobile-doubletap", "touches"]
    stdout: SplitParser { onRead: function(line) { outside.restart() } }
  }
  Timer { id: outside; interval: 120; onTriggered: if (!root.held && Date.now() - root.touchedAt > 400) root.close() }

  Process {
    id: lockCheck
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: SplitParser { onRead: function(line) { root.locked = String(line).trim() !== "false" } }
  }
  function openSettings() {
    if (locked) return
    close()
    // a Settings from before the page had a name opens at its start
    Quickshell.execDetached(["sh", "-c", "omamobile-settings --page sound || omamobile-settings"])
  }

  // For tests and measurements: when the last box was asked for and when its first picture was done (ms).
  property double askedAt: 0
  property double drawnAt: 0
  function state() {
    var levels = {}
    for (var i = 0; i < roles.length; i++) levels[roles[i]] = silenced(roles[i]) || percentOf(roles[i])
    return JSON.stringify({ opened: opened, expanded: expanded, role: role, levels: levels, mode: mode, slider: hasSlider,
                            locked: locked, held: held, inCall: inCall, ringing: ringing, askedAt: askedAt, drawnAt: drawnAt,
                            box: [leftSide ? Style.gapsOut : screenWidth - card.width - Style.gapsOut, boxTop, card.width, card.height] })
  }

  // ---------------------------------------------------------------- the box

  // The side the keys are on: the device package says it (/usr/share/omamobile/volume-keys-side), else right.
  FileView { id: sideFile; path: "/usr/share/omamobile/volume-keys-side"; blockLoading: true; printErrors: false }
  readonly property bool leftSide: String(sideFile.text() || "").trim() === "left"

  readonly property color foreground: Commons.Color.popups.text
  readonly property int touchSize: Math.max(56, Style.space(56))
  readonly property int gap: Style.spacing.md
  readonly property real screenWidth: window.screen ? window.screen.width : 480
  readonly property real screenHeight: window.screen ? window.screen.height : 1040
  // On its side the open box has two columns: four rows don't fit under each other.
  readonly property bool wide: screenWidth > screenHeight
  readonly property int columns: expanded && wide ? 2 : 1
  readonly property real columnWidth: Math.min(Style.space(300), screenWidth - Style.gapsOut * 2 - Style.spacing.lg * 2)

  // The keys' height on an upright phone; always whole on the screen.
  readonly property real boxTop: Math.round(Math.max(Style.gapsOut, Math.min(screenHeight * (wide ? 0.12 : 0.2), screenHeight - card.height - Style.gapsOut)))

  // One button of the box: a glyph, a word under it, chosen or not.
  component BoxButton: BorderSurface {
    id: button
    property string glyph: ""
    property string label: ""
    property bool chosen: false
    signal tapped()
    width: root.touchSize
    height: root.touchSize
    radius: Style.cornerRadius
    color: buttonTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
      : chosen ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha) : Style.normalFillFor(root.foreground, Commons.Color.accent)
    borderSpec: Border.controlSpec(chosen ? "selected" : "normal", root.foreground, Commons.Color.accent)
    Column {
      anchors.centerIn: parent
      Text {
        visible: button.glyph !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: button.glyph
        color: button.chosen ? Commons.Color.accent : root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.title
      }
      Text {
        visible: button.label !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: button.label
        color: button.chosen ? Commons.Color.accent : root.foreground
        font.family: Style.font.family
        font.pixelSize: Readable.px(Style.font.caption)
      }
    }
    MouseArea {
      id: buttonTouch
      anchors.fill: parent
      onPressedChanged: root.held = pressed
      onClicked: button.tapped()
    }
  }

  // A volume: its name and level above, its slider below.
  component VolumeRow: Column {
    id: row
    property string role: "media"
    readonly property string instead: root.silenced(role)
    property bool muteButton: true
    Item {
      width: parent.width
      height: nameText.implicitHeight
      Text {
        id: nameText
        anchors.left: parent.left
        anchors.right: percentText.left
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: root.names[row.role] || ""
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Text {
        id: percentText
        anchors.right: parent.right
        textFormat: Text.PlainText
        text: row.instead ? "" : root.percentOf(row.role) + "%"
        color: root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
    }
    SliderRow {
      objectName: "slider-" + row.role
      opacity: 1   // what stands in for a slider is there to be read
      width: parent.width
      showValue: false
      showIcon: row.muteButton
      iconEnabled: row.role !== "alarm"
      icon: row.instead ? "󰖁" : row.role === "alarm" ? "󰀠" : row.role === "ring" ? "󰂚" : row.role === "call" ? "󰏲" : "󰎈"
      available: !row.instead
      unavailableText: row.instead
      foreground: root.foreground
      value: root.percentOf(row.role) / 100
      onMoved: function(value) { root.drag(row.role, value) }
      onReleased: function(value) { root.drop(row.role, value) }
      onHeldChanged: root.held = held
      onIconClicked: root.toggleMute(row.role)
    }
  }

  component ModeRow: Row {
    id: modeRow
    spacing: root.gap
    Repeater {
      model: root.modes
      BoxButton {
        required property var modelData
        objectName: "mode-" + modelData.id
        width: Math.floor((modeRow.width - root.gap * 2) / 3)
        glyph: modelData.glyph
        label: modelData.label
        chosen: root.mode === modelData.id
        onTapped: root.setMode(modelData.id)
      }
    }
  }

  // Closed, the window stays mapped, empty and without touch, once the shell is up: mapping it afresh costs the first
  // 0.1 s of every press. Not for a software renderer (QuickSettings.qml, keepMapped).
  property bool keepMapped: false
  Timer { interval: 8000; running: Quickshell.env("QT_QUICK_BACKEND") !== "software"; onTriggered: root.keepMapped = true }

  PanelWindow {
    id: window

    visible: root.keepMapped || root.opened
    anchors { top: true; left: root.leftSide; right: !root.leftSide }
    margins { left: Style.gapsOut; right: Style.gapsOut; top: root.boxTop }
    implicitWidth: card.width
    implicitHeight: card.height
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    mask: Region { item: root.opened ? card : null }
    WlrLayershell.namespace: "omamobile-volume"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    BorderSurface {
      id: card
      objectName: "volumeBox"
      visible: root.opened
      width: content.width + contentLeftInset + contentRightInset
      height: content.height + contentTopInset + contentBottomInset
      padding: Style.spacing.lg
      radius: Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))

      // the first picture after opening
      Connections {
        target: card.Window.window
        enabled: root.opened && root.drawnAt === 0
        function onFrameSwapped() { if (card.visible) root.drawnAt = Date.now() }
      }

      // Between the controls: a touch there belongs to the box too.
      MouseArea { anchors.fill: parent; onPressedChanged: root.held = pressed }

      Column {
        id: content
        x: card.contentLeftInset
        y: card.contentTopInset
        width: root.columnWidth * root.columns + root.gap * 2 * (root.columns - 1)
        spacing: root.gap

        // At a key press: this volume, the mode (or, without a slider for it, its three buttons below), the rest.
        Row {
          visible: !root.expanded
          width: parent.width
          spacing: root.gap
          BoxButton {
            id: modeButton
            objectName: "modeButton"
            visible: root.hasSlider && root.mode !== ""
            anchors.bottom: parent.bottom
            glyph: root.modeNow.glyph
            label: root.modeNow.label
            onTapped: root.nextMode()
          }
          VolumeRow {
            objectName: "volumeRow"
            role: root.role
            // the glyph makes room for the mode, but a muted volume needs it to be switched on again
            muteButton: !modeButton.visible || root.mutedOf(root.role)
            width: parent.width - moreButton.width - root.gap - (modeButton.visible ? modeButton.width + root.gap : 0)
          }
          BoxButton {
            id: moreButton
            objectName: "moreButton"
            anchors.bottom: parent.bottom
            glyph: "󰇘"
            onTapped: root.expand()
          }
        }

        Grid {
          visible: root.expanded
          width: parent.width
          columns: root.columns
          columnSpacing: root.gap * 2
          rowSpacing: root.gap
          Repeater {
            model: root.expanded ? root.roles : []
            VolumeRow {
              required property string modelData
              role: modelData
              width: root.columnWidth
            }
          }
        }

        Row {
          visible: root.mode !== "" && (root.expanded || !root.hasSlider) || root.expanded && !root.locked
          width: parent.width
          spacing: root.gap * 2
          ModeRow {
            visible: root.mode !== ""
            width: root.columnWidth
          }
          BoxButton {
            objectName: "settingsButton"
            visible: root.columns === 2 && !root.locked
            width: root.columnWidth
            label: "Sound settings"
            onTapped: root.openSettings()
          }
        }
        BoxButton {
          objectName: "settingsButton"
          visible: root.expanded && root.columns === 1 && !root.locked
          width: parent.width
          label: "Sound settings"
          onTapped: root.openSettings()
        }
      }
    }
  }
}
