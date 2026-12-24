// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "PhotosModel.js" as Model

// All pictures by month. A tap opens one, a long press selects. Share is the
// phone's own share sheet (omamobile-share), which takes the place out of a
// picture; Delete moves to the trash and can be undone.
FocusScope {
  id: root
  focus: true

  property var pictures: []
  property bool loaded: false
  property var chosen: []          // paths, while selecting
  property int viewing: -1         // index into pictures, or -1 for the grid
  property var thumbs: ({})        // path -> small picture, "" when there is none
  property int thumbRevision: 0
  property string notice: ""
  property var undoNames: []
  property real now: Date.now() / 1000

  readonly property int columns: Math.max(3, Math.round(width / 160))
  readonly property var rows: Model.rows(pictures, columns, now)
  readonly property bool selecting: chosen.length > 0

  FileView { id: theme; path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme/colors.toml"; blockLoading: true; printErrors: false }
  readonly property string toml: theme.text()
  readonly property color background: Model.color(toml, "background", "#101010")
  readonly property color raised: Model.color(toml, "lighter_background", "#242424")
  readonly property color foreground: Model.color(toml, "foreground", "#e0e0e0")
  readonly property color accent: Model.color(toml, "accent", "#7aa2f7")

  Component.onCompleted: refresh()

  function refresh() {
    now = Date.now() / 1000
    if (!listProc.running) listProc.running = true
  }

  function thumb(path) {
    var r = thumbRevision
    return thumbs[path]
  }
  function wantThumb(path) { if (thumbs[path] === undefined) thumbProc.write(path + "\n") }

  function toggle(path) {
    var at = chosen.indexOf(path), next = chosen.slice()
    if (at < 0) next.push(path); else next.splice(at, 1)
    chosen = next
  }

  function open(index) {
    var p = pictures[index]
    if (!p) return
    viewing = index
  }

  function share(paths) { if (paths.length) Quickshell.execDetached(["omamobile-share"].concat(paths)) }
  function play(path) { Quickshell.execDetached(["xdg-open", path]) }

  function remove(paths) {
    if (!paths.length || trashProc.running) return
    trashProc.command = ["omamobile-photos", "trash"].concat(paths)
    trashProc.running = true
  }
  function trashed(json) {
    var o = null
    try { o = JSON.parse(json) } catch (e) {}
    var gone = o ? o.trashed : [], failed = o ? o.failed.length : 1
    var at = viewing
    pictures = Model.without(pictures, gone.map(function(g) { return g.path }))
    chosen = []
    // the next picture comes up, as in any gallery
    if (at >= 0) viewing = pictures.length ? Math.min(at, pictures.length - 1) : -1
    undoNames = gone.map(function(g) { return g.name })
    notice = Model.trashedText(gone.length, failed)
    noticeTimer.restart()
  }
  function undo() {
    if (!undoNames.length || restoreProc.running) return
    restoreProc.command = ["omamobile-photos", "restore"].concat(undoNames)
    restoreProc.running = true
  }

  // Back sends Escape: one level at a time, and home from the grid.
  function back() {
    if (viewing >= 0) viewing = -1
    else if (selecting) chosen = []
    else Quickshell.execDetached(["omamobile-home"])
  }
  Keys.onEscapePressed: back()

  Process {
    id: listProc
    command: ["omamobile-photos", "list"]
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    onExited: {
      var path = root.viewing >= 0 && root.pictures[root.viewing] ? root.pictures[root.viewing].path : ""
      root.pictures = Model.parse(listOut.text)
      root.loaded = true
      if (path) root.viewing = root.pictures.findIndex(function(p) { return p.path === path })
      root.chosen = root.chosen.filter(function(c) { return root.pictures.some(function(p) { return p.path === c }) })
    }
  }
  Process {
    id: thumbProc
    running: true
    stdinEnabled: true
    command: ["omamobile-photos", "thumbs"]
    stdout: SplitParser {
      onRead: function(line) {
        var o = null
        try { o = JSON.parse(line) } catch (e) { return }
        root.thumbs[o.path] = o.thumb
        root.thumbRevision++
      }
    }
  }
  Process { id: trashProc; stdout: StdioCollector { id: trashOut; waitForEnd: true } onExited: root.trashed(trashOut.text) }
  Process { id: restoreProc; onExited: { root.undoNames = []; root.notice = ""; root.refresh() } }
  // Small pictures of what was deleted go a while after the start.
  Timer { interval: 20000; running: true; onTriggered: Quickshell.execDetached(["omamobile-photos", "sweep"]) }
  Timer { id: noticeTimer; interval: 7000; onTriggered: { root.notice = ""; root.undoNames = [] } }

  Rectangle { anchors.fill: parent; color: root.background }

  // ---------------------------------------------------------------- the grid

  Item {
    id: head
    width: parent.width
    height: 64
    Text {
      anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
      textFormat: Text.PlainText
      text: root.selecting ? Model.countText(root.chosen.length) : "Photos"
      color: root.foreground
      font.family: "monospace"
      font.pixelSize: 22
    }
    Tap {
      objectName: "unselect"
      visible: root.selecting
      anchors { right: parent.right; verticalCenter: parent.verticalCenter }
      glyph: "󰅖"
      ink: root.foreground
      onTapped: root.chosen = []
    }
  }

  ListView {
    id: grid
    objectName: "grid"
    anchors { top: head.bottom; left: parent.left; right: parent.right; bottom: actions.visible ? actions.top : parent.bottom }
    clip: true
    model: root.rows
    cacheBuffer: 600
    boundsBehavior: Flickable.StopAtBounds
    readonly property real gap: 3
    readonly property real cell: (width - gap * (root.columns - 1)) / root.columns
    // The rows are made anew after every change: stay where the finger left it.
    property real keep: 0
    onMovementEnded: keep = contentY
    onModelChanged: contentY = Math.max(0, Math.min(keep, contentHeight - height))

    delegate: Item {
      id: line
      required property var modelData
      width: grid.width
      height: modelData.title ? 48 : grid.cell + grid.gap

      Text {
        visible: line.modelData.title !== ""
        anchors { left: parent.left; leftMargin: 16; bottom: parent.bottom; bottomMargin: 10 }
        textFormat: Text.PlainText
        text: line.modelData.title
        color: root.foreground
        font.family: "monospace"
        font.pixelSize: 16
      }
      Row {
        spacing: grid.gap
        Repeater {
          model: line.modelData.items
          delegate: Rectangle {
            id: cell
            required property int modelData
            readonly property var picture: root.pictures[modelData] || ({ path: "", film: false })
            readonly property bool chosen: root.chosen.indexOf(picture.path) >= 0
            readonly property var small: root.thumb(picture.path)
            objectName: "cell"
            width: grid.cell
            height: grid.cell
            color: root.raised
            Component.onCompleted: if (picture.path) root.wantThumb(picture.path)

            Image {
              anchors.fill: parent
              anchors.margins: cell.chosen ? 12 : 0
              asynchronous: true
              fillMode: Image.PreserveAspectCrop
              source: Model.url(cell.small || "")
            }
            Text {
              visible: cell.picture.film || cell.small === ""
              anchors { right: parent.right; bottom: parent.bottom; margins: 6 }
              textFormat: Text.PlainText
              text: cell.picture.film ? "󰐊" : "󰋩"
              color: "white"
              style: Text.Outline
              styleColor: "black"
              font.family: "monospace"
              font.pixelSize: 24
            }
            Rectangle {
              visible: root.selecting
              anchors { left: parent.left; top: parent.top; margins: 6 }
              width: 26; height: 26; radius: 13
              color: cell.chosen ? root.accent : Qt.rgba(0, 0, 0, 0.4)
              border { width: 2; color: "white" }
              Text { visible: cell.chosen; anchors.centerIn: parent; text: "󰄬"; color: root.background; font.family: "monospace"; font.pixelSize: 16 }
            }
            MouseArea {
              anchors.fill: parent
              onClicked: root.selecting ? root.toggle(cell.picture.path) : root.open(cell.modelData)
              onPressAndHold: root.toggle(cell.picture.path)
            }
          }
        }
      }
    }
  }

  Text {
    visible: root.loaded && root.pictures.length === 0
    anchors.centerIn: parent
    text: "No photos yet"
    color: root.foreground
    font.family: "monospace"
    font.pixelSize: 18
  }

  Rectangle {
    id: actions
    visible: root.selecting && root.viewing < 0
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    height: 64
    color: root.raised
    Row {
      anchors.fill: parent
      Tap { objectName: "share"; width: parent.width / 2; height: parent.height; glyph: "󰒖"; label: "Share"; ink: root.foreground; onTapped: root.share(root.chosen) }
      Tap { objectName: "delete"; width: parent.width / 2; height: parent.height; glyph: "󰆴"; label: "Delete"; ink: root.foreground; onTapped: root.remove(root.chosen) }
    }
  }

  // ---------------------------------------------------------------- one picture

  Loader {
    anchors.fill: parent
    active: root.viewing >= 0
    sourceComponent: Viewer { photos: root }
  }

  Rectangle {
    id: toast
    visible: root.notice !== ""
    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 80 }
    width: Math.min(parent.width - 24, said.implicitWidth + (undoTap.visible ? undoTap.width : 16) + 16)
    height: 56
    color: root.raised
    border { width: 1; color: root.accent }
    Text { id: said; anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter } text: root.notice; textFormat: Text.PlainText; color: root.foreground; font.family: "monospace"; font.pixelSize: 15 }
    Tap { id: undoTap; objectName: "undo"; visible: root.undoNames.length > 0; anchors.right: parent.right; label: "Undo"; ink: root.accent; onTapped: root.undo() }
  }
}
