// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Readable.js" as Readable

// The volume keys' box, as Android's: beside the keys, one upright slider for one sound. Above it the sound mode, below it
// a button that opens every volume as a list. Android's rules, from SystemUI's volume dialog and AudioService: the sound is
// the one that plays, in a call always the call's; the box goes 3 s after the last press or touch; a finger on the slider
// has the last word over what the system says meanwhile.
//
// One owner: `omamobile-volume serve`, run by this box. The keys tell it their presses (omamobile-keys, straight to its
// fifo), the box tells it a finger's (its stdin); it chooses the sound, sets the level, opens and closes the box, and says
// all that as a line of JSON. This file draws the last line and decides nothing. Before (29 Dec 2026) the keys, the box, the
// call card and omamobile-volume each had an opinion, and in a call the box drew them in turn.
//
// The window is only as large as the box, takes no keyboard focus, and closed it takes no touch. hypr/phone.lua lets it
// above the lock (above_lock 2): there it has volumes and the mode, and no way into Settings.
Item {
  id: root

  readonly property var names: ({ media: "Media", ring: "Ringtone & notifications", alarm: "Alarms", call: "Calls" })
  readonly property var shortNames: ({ media: "Media", ring: "Ring", alarm: "Alarms", call: "Calls" })
  readonly property var glyphs: ({ media: "󰎈", ring: "󰂚", alarm: "󰀠", call: "󰏲" })

  // ---------------------------------------------------------------- what omamobile-volume says

  property var said: ({ serving: false, open: false, expanded: false, role: "media", now: "media", levels: {}, floors: {}, muted: [], ack: 0 })
  // False (no such program, no role volumes): the keys then have Omarchy's bar.
  readonly property bool available: said.serving === true
  // The camera takes the keys as its shutter.
  readonly property bool cameraInFront: !!ToplevelManager.activeToplevel && ToplevelManager.activeToplevel.appId === "omacam"
  readonly property bool opened: available && said.open === true && !cameraInFront
  readonly property bool expanded: opened && said.expanded === true
  readonly property string role: said.role
  readonly property var roles: ["media", "ring", "alarm", "call"]

  Process {
    id: server
    command: ["omamobile-volume", "serve"]
    running: true
    stdinEnabled: true
    stdout: SplitParser { onRead: function(line) { root.hear(line) } }
    onExited: function(code) {
      root.said = Object.assign({}, root.said, { serving: false, open: false, expanded: false, ack: 0 })
      root.asked = 0
      root.finger = null
      again.interval = code === 2 ? 60000 : 1000      // 2: an omamobile-volume without `serve`
      again.start()
    }
  }
  Timer { id: again; onTriggered: server.running = true }
  function hear(line) {
    var s
    try { s = JSON.parse(line) } catch (e) { return }
    if (!s || !s.levels) return
    said = s
    if (finger && !held && s.ack >= finger.n) finger = null
  }
  function tell(line) { if (server.running) server.write(line + "\n") }

  // A finger's level stands until omamobile-volume has answered that very one.
  property var finger: null
  property int asked: 0
  function percentOf(role) { return finger && finger.role === role ? finger.percent : said.levels[role] || 0 }
  function mutedOf(role) { return said.muted.indexOf(role) >= 0 }

  // What to say where a level would change nothing.
  function silenced(role) {
    if (mutedOf(role)) return "Muted"
    if (role === "ring" && mode === "vibrate") return "Vibrate"
    if (role === "ring" && mode === "silent") return "Silent"
    if (role === "alarm" && alarms === "off") return "No alarms in this mode"
    if (role === "alarm" && alarms === "vibrate") return "Vibrate"
    return ""
  }

  function drag(role, value) {
    var percent = Math.max(said.floors[role] || 0, Math.min(100, Math.round(value * 100)))
    if (percentOf(role) === percent) return
    finger = { role: role, percent: percent, n: ++asked }
    tell("set " + role + " " + percent + " " + asked)
  }
  function toggleMute(role) { if (role !== "alarm") tell("mute " + role) }

  // Until the lock has answered, it counts as locked.
  property bool locked: true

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

  function expand() {
    tell("expand")
    alarmsRead.running = true
  }
  function close() { tell("close") }

  // Never gone under a finger.
  property bool held: false
  onHeldChanged: {
    touchedAt = Date.now()
    tell(held ? "hold" : "release")
    if (!held && finger && said.ack >= finger.n) finger = null
  }

  // A touch beside the box closes it and still reaches what is there, so this window can't be the one that hears it:
  // `omamobile-doubletap touches` says when a finger goes down anywhere, and one the box did not get was beside it.
  // Started a moment later, when the key's own work is done.
  property double touchedAt: 0
  Timer { id: touchesLater; interval: 400; running: root.opened; onTriggered: touches.running = true }
  onOpenedChanged: {
    if (opened) {
      openedAt = Date.now()
      drawnAt = 0
      locked = true
      lockCheck.running = true
      if (role === "alarm") alarmsRead.running = true
    } else {
      touches.running = false
      held = false
    }
  }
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

  // For tests and measurements: when the box last opened and when its first picture was done (ms), and what it has drawn
  // since the shell started, the newest 200: [ms, volume, percent], or [ms] where the box went.
  property double openedAt: 0
  property double drawnAt: 0
  property var drawn: []
  readonly property string picture: opened ? role + " " + percentOf(role) : ""
  onPictureChanged: {
    var p = picture.split(" ")
    drawn = drawn.slice(-199).concat([picture === "" ? [Date.now()] : [Date.now(), p[0], parseInt(p[1], 10)]])
  }
  function state() {
    var levels = {}
    for (var i = 0; i < roles.length; i++) levels[roles[i]] = silenced(roles[i]) || percentOf(roles[i])
    return JSON.stringify({ available: available, opened: opened, expanded: expanded, role: role, now: said.now, levels: levels, mode: mode,
                            slider: hasSlider, locked: locked, held: held, inCall: said.inCall === true, openedAt: openedAt, drawnAt: drawnAt, drawn: drawn,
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
  readonly property int trackHeight: Math.min(Style.space(224), screenHeight - Style.gapsOut * 2 - Style.spacing.md * 2 - touchSize * 2 - gap * 3 - Style.space(44))
  readonly property real columnWidth: Math.min(Style.space(300), screenWidth - Style.gapsOut * 2 - Style.spacing.lg * 2)

  // At the keys' height on an upright phone; always whole on the screen.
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
        color: row.role === root.role ? Commons.Color.accent : root.foreground     // the one the keys change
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
      iconEnabled: row.role !== "alarm"
      icon: row.instead ? "󰖁" : root.glyphs[row.role]
      available: !row.instead
      unavailableText: row.instead
      foreground: root.foreground
      value: root.percentOf(row.role) / 100
      onMoved: function(value) { root.drag(row.role, value) }
      onReleased: function(value) { root.drag(row.role, value) }
      onHeldChanged: root.held = held
      onIconClicked: root.toggleMute(row.role)
    }
  }

  // The one volume of a key press: upright, filled from below, its sign at the foot. A finger anywhere on it sets it.
  component UprightSlider: Item {
    id: upright
    readonly property string instead: root.silenced(root.role)
    readonly property real level: root.percentOf(root.role) / 100
    width: root.touchSize
    height: root.trackHeight
    Rectangle {
      id: track
      anchors.fill: parent
      radius: Math.min(width / 2, Style.cornerRadius)
      color: Style.selectedFillFor(root.foreground, Commons.Color.accent)
      clip: true
      Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Math.round(parent.height * upright.level)
        radius: parent.radius
        color: Commons.Color.accent
        opacity: upright.instead ? 0.35 : 1
        // The new level, not the way to it: only while the box stands and no finger is on it.
        Behavior on height { enabled: root.opened && root.drawnAt > 0 && !root.held; NumberAnimation { duration: 80; easing.type: Easing.OutQuad } }
      }
      Text {
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Style.spacing.lg }
        textFormat: Text.PlainText
        text: upright.instead ? "󰖁" : root.glyphs[root.role]
        // on the filled part or, near the bottom, on the empty one
        color: upright.level * upright.height > Style.spacing.lg + height / 2 && !upright.instead ? Commons.Color.popups.background : root.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.display
      }
    }
    MouseArea {
      anchors.fill: parent
      preventStealing: true
      function to(y) { root.drag(root.role, 1 - Math.max(0, Math.min(height, y)) / height) }
      onPressed: function(mouse) { root.held = true; to(mouse.y) }
      onPositionChanged: function(mouse) { to(mouse.y) }
      onReleased: root.held = false
      onCanceled: root.held = false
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
      padding: root.expanded ? Style.spacing.lg : Style.spacing.md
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
        width: root.expanded ? root.columnWidth * root.columns + root.gap * 2 * (root.columns - 1) : root.touchSize
        spacing: root.gap

        BoxButton {
          objectName: "modeButton"
          visible: !root.expanded && root.mode !== ""
          glyph: root.modeNow.glyph
          label: root.modeNow.label
          onTapped: root.nextMode()
        }
        UprightSlider {
          objectName: "upright"
          visible: !root.expanded
        }
        Column {
          objectName: "caption"
          visible: !root.expanded
          width: parent.width
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: root.shortNames[root.role] || ""
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Readable.px(Style.font.caption)
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.silenced(root.role) || root.percentOf(root.role) + "%"
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Readable.px(Style.font.caption)
            font.bold: true
          }
        }
        BoxButton {
          objectName: "moreButton"
          visible: !root.expanded
          glyph: "󰇘"
          onTapped: root.expand()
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
          visible: root.expanded && (root.mode !== "" || !root.locked)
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
