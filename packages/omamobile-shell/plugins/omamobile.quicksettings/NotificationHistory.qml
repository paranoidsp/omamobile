// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "HistoryModel.js" as HistoryModel
import "Readable.js" as Readable

// Notification history: every notification of the last day (or 3 or 7) from its arrival on, also when it was swiped away or cleared from the list. Behind
// "History" in the shade; HistoryModel.js has the rules.
//
// It only watches Omarchy's notification service (the shade's ShadeLink handle) and never changes it: its rows come without one-time
// codes and without transient ones. Work happens when a notification comes or goes, never by the clock: the file is written at most
// every 30 s, and one timer, hours long, drops what got too old. No text goes into a log or on a command line. The file is in a
// directory of mode 700, itself 600. Switching it off (Settings, omamobile-notification-history) deletes it.
// Its window has no above_lock rule (hypr/phone.lua), so the lock covers it, as `lock.hide_text` asks.
Item {
  id: root

  property var service: null
  property color foreground: Commons.Color.popups.text
  property bool twelveHour: false

  readonly property bool keeping: configRead && config.enabled
  property bool opened: false
  signal backRequested()

  // ---------------------------------------------------------------- what is kept

  readonly property string configPath: Quickshell.env("HOME") + "/.config/omamobile/notification-history.json"
  readonly property string dir: Quickshell.env("HOME") + "/.local/state/omamobile/notification-history"
  property var config: ({ enabled: false, days: 1, since: 0 })
  property bool configRead: false
  property bool storeRead: false
  property var rows: []
  property double cleared: 0
  property bool unsaved: false
  readonly property double since: Math.max(cleared, config.since)

  function now() { return Date.now() / 1000 }

  function applyConfig(text) {
    var next = HistoryModel.config(text), was = keeping
    config = next
    configRead = true
    if (!next.enabled) forgetAll()
    else if (!was) { if (prepared) store.path = dir + "/history.json"; else prepare.running = true }
    else { prune(); look() }
  }

  // Switched off: nothing stays, here or in the file.
  function forgetAll() {
    close()
    saveTimer.stop()
    expiry.stop()
    unsaved = false
    rows = []
    cleared = 0
    lines = []
    store.waitForJob()
    storeRead = false
    store.path = ""
    prepared = false
    remove.running = true
  }

  function setRows(next) {
    rows = next
    unsaved = true
    if (!saveTimer.running) saveTimer.start()
    armExpiry()
    if (opened && list.atYBeginning) showLines()
  }

  function look() {
    if (!keeping || !storeRead || !service) return
    var next = HistoryModel.merge(rows, (service.liveEntries || []).concat(service.historyEntries || []), now(), config.days, since)
    if (next) setRows(next)
  }

  function prune() {
    if (!storeRead) return
    var kept = HistoryModel.retain(rows, now(), config.days)
    if (kept.length !== rows.length) setRows(kept)
    else armExpiry()
  }

  function armExpiry() {
    expiry.stop()
    if (!rows.length) return
    expiry.interval = HistoryModel.nextExpiry(rows, now(), config.days)
    expiry.start()
  }

  function save() {
    if (!unsaved || !keeping || !storeRead) return
    unsaved = false
    saveTimer.stop()
    store.setText(HistoryModel.serialise(rows, since))
  }

  function clearAll() {
    cleared = now()
    setRows([])
    save()
  }

  onServiceChanged: Qt.callLater(root.look)
  Connections {
    target: root.service
    ignoreUnknownSignals: true
    // Later: never inside the service's own work. A burst is looked at once.
    function onLiveEntriesChanged() { Qt.callLater(root.look) }
    function onHistoryEntriesChanged() { Qt.callLater(root.look) }
  }

  // Started, never restarted: a flood still writes every 30 s.
  Timer { id: saveTimer; interval: 30000; onTriggered: root.save() }
  Timer { id: expiry; onTriggered: root.prune() }
  Component.onDestruction: { store.blockWrites = true; root.save() }

  FileView {
    id: settings
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.applyConfig(text())
    onLoadFailed: root.applyConfig("")
  }

  // At the start, and when it is switched on again. The file is there at 600 before anything is written: an atomic write keeps the mode
  // of what it replaces. The settings are read after it: a file in a directory that isn't there yet can't be watched.
  property bool prepared: false
  Process {
    id: prepare
    running: true
    command: ["sh", "-c", "mkdir -p -- \"${2%/*}\"; umask 077; mkdir -p -- \"$1\" && chmod 700 -- \"$1\" || exit 1; f=$1/history.json; [ ! -L \"$f\" ] || rm -f -- \"$f\"; "
              + "[ -e \"$f\" ] || : >\"$f\"; chmod 600 -- \"$f\"", "sh", root.dir, root.configPath]
    onExited: function(code) {
      root.prepared = code === 0
      if (!root.configRead) settings.path = root.configPath
      else if (root.prepared && root.keeping) store.path = root.dir + "/history.json"
    }
  }
  Process {
    id: remove
    command: ["rm", "-f", "--", root.dir + "/history.json"]
    // switched on again meanwhile
    onExited: if (root.keeping) prepare.running = true
  }

  FileView {
    id: store
    atomicWrites: true
    printErrors: false
    onLoaded: root.readStore(text())
    onLoadFailed: root.readStore("")
  }

  function readStore(text) {
    if (storeRead || !keeping || !String(store.path)) return
    var read = HistoryModel.parse(text)
    cleared = read.since
    // What came before it was last switched on was not to be kept.
    rows = read.rows.filter(function(r) { return r.ts > root.since })
    storeRead = true
    unsaved = rows.length !== read.rows.length
    prune()
    look()
  }

  // ---------------------------------------------------------------- the page

  property var lines: []
  property var unfolded: ({})
  property bool confirming: false

  function showLines() { lines = HistoryModel.lines(rows, now(), twelveHour) }

  function open() {
    if (!keeping) return
    prune()
    unfolded = ({})
    confirming = false
    showLines()
    list.positionViewAtBeginning()
    opened = true
  }

  function close() { opened = false }

  function toggle(key) {
    var next = Object.assign({}, unfolded)
    if (next[key]) delete next[key]
    else next[key] = true
    unfolded = next
  }

  // The app a notification came from, when it is installed under that name.
  function appOf(entry) {
    if (!entry || !entry.app || typeof DesktopEntries.heuristicLookup !== "function") return null
    var known = DesktopEntries.applications.values.length   // read at its first use; the button follows
    return DesktopEntries.heuristicLookup(entry.app)
  }

  // The conversation itself while its sender still waits for that, else the app. Never a command from the notification: it may be old.
  function openApp(entry) {
    var app = appOf(entry)
    if (!app) return
    close()
    var launch = function() { Quickshell.execDetached(["omamobile-launch", "app", app.id]) }
    if (service && typeof service.openFromList === "function" && service.openFromList(entry.key, launch)) return
    launch()
  }

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
  onRevealChanged: if (reveal === 0 && !opened) lines = []

  PanelWindow {
    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-notification-history"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    ScrimTap {
      anchors.fill: parent
      onTapped: root.close()
    }

    BorderSurface {
      id: panel
      objectName: "historyPanel"
      x: Style.gapsOut
      width: parent.width - Style.gapsOut * 2
      height: parent.height - Style.gapsOut * 2
      y: Style.gapsOut + Math.round((1 - root.reveal) * Style.space(60))
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: Style.spacing.panelPadding
      focus: root.opened
      Keys.onEscapePressed: root.backRequested()

      // Swallow taps so they don't reach the scrim.
      MouseArea { anchors.fill: parent }

      Item {
        anchors.fill: parent
        anchors.topMargin: panel.contentTopInset
        anchors.rightMargin: panel.contentRightInset
        anchors.bottomMargin: panel.contentBottomInset
        anchors.leftMargin: panel.contentLeftInset

        Item {
          id: header
          width: parent.width
          height: back.height

          GlyphButton {
            id: back
            objectName: "historyBack"
            glyph: "󰁍"
            onTapped: root.backRequested()
          }

          FitText {
            anchors.left: back.right
            anchors.leftMargin: Style.spacing.lg
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Notification history"
            size: Style.font.title
            maximumLineCount: 1
            color: root.foreground
            font.bold: true
          }
        }

        Text {
          objectName: "historyEmpty"
          visible: root.lines.length === 0
          anchors.top: header.bottom
          anchors.topMargin: Style.spacing.md
          width: parent.width
          textFormat: Text.PlainText
          wrapMode: Text.Wrap
          text: "Nothing here. New notifications are kept for " + HistoryModel.keptFor(root.config.days) + ", on this phone only."
          color: Qt.darker(root.foreground, 1.4)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        ListView {
          id: list
          objectName: "historyList"
          anchors.top: header.bottom
          anchors.topMargin: Style.spacing.md
          anchors.bottom: footer.top
          anchors.bottomMargin: Style.spacing.md
          width: parent.width
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.lines
          delegate: Line {
            required property var modelData
            line: modelData
            page: root
            width: ListView.view.width
          }
        }

        Column {
          id: footer
          anchors.bottom: parent.bottom
          width: parent.width
          spacing: Style.spacing.md

          Text {
            objectName: "historyConfirm"
            visible: root.confirming
            width: parent.width
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: "Clear the whole history? Notifications still in the list stay there."
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Item {
            width: parent.width
            height: ask.touchSize

            SheetButton {
              objectName: "historyKeep"
              visible: root.confirming
              width: (parent.width - Style.spacing.md) / 2
              label: "Keep"
              foreground: root.foreground
              onTapped: root.confirming = false
            }

            SheetButton {
              id: ask
              objectName: "historyClear"
              anchors.right: parent.right
              width: root.confirming ? (parent.width - Style.spacing.md) / 2 : parent.width
              label: root.confirming ? "Clear" : "Clear history"
              danger: root.confirming
              foreground: root.foreground
              enabled: root.rows.length > 0
              onTapped: {
                if (!root.confirming) { root.confirming = true; return }
                root.confirming = false
                root.clearAll()
                root.showLines()
              }
            }
          }
        }
      }
    }
  }

  // A day's name, or a notification: two lines of its text, all of it after a tap.
  component Line: Item {
    id: notice
    property var line: ({ day: "", entry: null, time: "" })
    property var page: null
    readonly property var entry: line.entry
    readonly property bool whole: !!entry && !!page && page.unfolded[entry.key] === true
    readonly property color foreground: page ? page.foreground : Commons.Color.popups.text
    objectName: entry ? "history-" + entry.key : "historyDay"
    height: entry ? Math.max(56, words.implicitHeight + Style.spacing.md * 2) : day.implicitHeight + Style.spacing.md * 2

    Text {
      id: day
      visible: !notice.entry
      anchors.bottom: parent.bottom
      anchors.bottomMargin: Style.spacing.xs
      width: parent.width
      textFormat: Text.PlainText
      text: notice.line.day
      color: Commons.Color.accent
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
      elide: Text.ElideRight
    }

    Rectangle {
      visible: touch.pressed
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Style.pressedFillFor(notice.foreground, Commons.Color.accent)
    }

    MouseArea {
      id: touch
      anchors.fill: parent
      enabled: !!notice.entry
      onClicked: notice.page.toggle(notice.entry.key)
    }

    Text {
      id: glyph
      visible: !!notice.entry
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.topMargin: Style.spacing.md
      width: Style.font.iconLarge
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: notice.entry && notice.entry.glyph || "󰂚"
      color: notice.entry && notice.entry.urgent ? Commons.Color.urgent : notice.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    Column {
      id: words
      visible: !!notice.entry
      anchors.left: glyph.right
      anchors.leftMargin: Style.spacing.lg
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.topMargin: Style.spacing.md
      spacing: Style.spacing.xxs

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: notice.entry ? [notice.line.time, notice.entry.app, notice.entry.source].filter(function(p) { return !!p }).join(" · ") : ""
        color: Qt.darker(notice.foreground, 1.4)
        font.family: Style.font.family
        font.pixelSize: Readable.px(Style.font.caption)
        elide: Text.ElideRight
      }

      Text {
        visible: text !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: notice.entry ? notice.entry.title : ""
        color: notice.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        wrapMode: Text.Wrap
        maximumLineCount: notice.whole ? 100 : 1
        elide: Text.ElideRight
      }

      Text {
        objectName: "historyBody"
        visible: text !== ""
        width: parent.width
        textFormat: Text.PlainText
        text: notice.entry ? notice.entry.body : ""
        color: notice.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
        maximumLineCount: notice.whole ? 1000 : 2
        elide: Text.ElideRight
      }

      Loader {
        active: notice.whole
        visible: active
        sourceComponent: SheetButton {
          readonly property var app: notice.page.appOf(notice.entry)
          objectName: "historyOpen"
          visible: !!app
          width: words.width
          label: app ? "Open " + app.name : ""
          foreground: notice.foreground
          onTapped: notice.page.openApp(notice.entry)
        }
      }
    }
  }
}
