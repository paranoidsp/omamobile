// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "HomeModel.js" as HomeModel

// An open folder, over the page: its name (a tap changes it) and its apps. A
// tap starts one; a hold picks one up, to another place in the folder, or
// out of it: past the panel's edge the panel fades and the page under it
// takes the app. `home` is Home.qml's root, which owns the layout; `page` is
// the pager, whose cells an app is dropped on.
Item {
  id: view

  property var home: null
  property Item page: null

  readonly property bool open: !!home && home.sheet === "folder"
  readonly property var folder: open ? home.folderItem(home.openFolderId) : null
  readonly property var apps: folder ? home.folderApps(folder) : []
  readonly property int touch: home ? home.touch : 56
  readonly property color fg: home ? home.foreground : "white"

  visible: open

  // Gone under us (undone, or an edit of the file): close.
  onFolderChanged: if (open && !folder) Qt.callLater(function() { if (view.open && !view.folder) view.home.sheet = "" })
  onOpenChanged: { if (!home) return; carryCancel(); if (!open) home.folderNaming = false }
  // The tiles are built anew then, and with them the finger's press is gone.
  onAppsChanged: if (carried !== "") carryCancel()

  function startNaming() {
    nameField.text = folder ? folder.name : ""
    home.folderNaming = true
    nameField.forceActiveFocus()
    nameField.selectAll()
  }
  function endNaming() {
    if (!home || !home.folderNaming) return
    home.folderNaming = false
    if (folder) home.renameFolder(folder.id, nameField.text)
  }
  // The scrim and Back: the name first (it is kept), then the folder.
  function back() {
    if (home.folderNaming) endNaming()
    else home.sheet = ""
    return true
  }

  // ---------- an app picked up

  property string carried: ""
  property bool outside: false
  property point finger

  function carryStart(from, x, y) { endNaming(); carried = from.app }
  function carry(from, x, y) {
    finger = from.mapToItem(view, x, y)
    var p = panel.mapFromItem(view, finger.x, finger.y)
    outside = p.x < 0 || p.y < 0 || p.x > panel.width || p.y > panel.height
    home.folderPreview = outside ? cellAt() : null
  }
  function cellAt() {
    var p = view.mapToItem(page, finger.x, finger.y)
    return home.cellUnder(p.x, p.y, page.width, page.height)
  }
  function carryEnd() {
    var app = carried, out = outside
    var over = ""
    if (out) {
      var cell = cellAt()
      carryCancel()
      home.takeOut(folder.id, app, cell.x, cell.y)
      return
    }
    var p = view.mapToItem(tiles, finger.x, finger.y)
    var at = tiles.childAt(p.x, p.y)
    if (at && at.app) over = at.app
    carryCancel()
    if (over && over !== app) home.moveInFolder(folder.id, app, over)
  }
  function carryCancel() { carried = ""; outside = false; home.folderPreview = null }

  Rectangle {
    anchors.fill: parent
    color: Qt.rgba(0, 0, 0, 0.35)
    opacity: view.outside ? 0 : 1
    MouseArea { objectName: "folderScrim"; anchors.fill: parent; onClicked: view.back() }
  }

  BorderSurface {
    id: panel
    objectName: "folderPanel"
    readonly property real cellW: 88
    readonly property real cellH: 104
    readonly property int columns: Math.max(3, Math.min(6, Math.floor((view.width - Style.spacing.xxl * 4) / cellW), Math.max(3, view.apps.length)))
    readonly property int rows: Math.max(1, Math.ceil(view.apps.length / columns))
    anchors.centerIn: parent
    width: columns * cellW + Style.spacing.lg * 2
    height: Math.min(parent.height - Style.spacing.lg * 2, header.height + rows * cellH + Style.spacing.lg)
    radius: Style.cornerRadius
    color: Commons.Color.menu.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
    // Still there while an app is outside: the finger's press is one of its
    // tiles'.
    opacity: view.outside ? 0 : 1

    MouseArea { anchors.fill: parent; onClicked: view.endNaming() }

    Item {
      id: header
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: Style.spacing.lg
      anchors.rightMargin: Style.spacing.lg
      height: view.touch + Style.spacing.md

      Text {
        objectName: "folderName"
        visible: !nameField.visible
        anchors.fill: parent
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: view.folder ? view.folder.name : ""
        color: view.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.bold: true
        elide: Text.ElideRight
        MouseArea { anchors.fill: parent; onClicked: view.startNaming() }
      }
      TextField {
        id: nameField
        objectName: "folderNameField"
        visible: !!view.home && view.home.folderNaming
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: view.touch
        font.pixelSize: Style.font.title
        foreground: view.fg
        maximumLength: HomeModel.FOLDER_NAME_MAX
        Keys.onReturnPressed: view.endNaming()
        Keys.onEnterPressed: view.endNaming()
      }
    }

    Flickable {
      id: flick
      anchors.top: header.bottom
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: Style.spacing.lg
      anchors.topMargin: 0
      contentHeight: tiles.height
      interactive: contentHeight > height && view.carried === ""
      clip: true
      boundsBehavior: Flickable.StopAtBounds

      Grid {
        id: tiles
        objectName: "folderTiles"
        columns: panel.columns
        Repeater {
          model: view.apps
          delegate: AppTile {
            required property var modelData
            readonly property string app: modelData
            width: panel.cellW
            height: panel.cellH
            home: view.home
            entry: ({ app: modelData })
            inFolder: view.folder ? view.folder.name : ""
            carryOnHold: true
            carrier: view
            opacity: view.carried === modelData ? 0.3 : 1
          }
        }
      }

      Text {
        visible: view.apps.length === 0
        width: parent.width
        height: panel.cellH
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: "None of its apps is installed"
        color: view.fg
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
    }
  }

  // The app under the finger while it is carried.
  AppTile {
    objectName: "carriedApp"
    visible: view.carried !== ""
    enabled: false
    width: panel.cellW
    height: panel.cellH
    x: view.finger.x - width / 2
    y: view.finger.y - height / 2
    home: view.home
    entry: view.carried !== "" ? ({ app: view.carried }) : null
    inFolder: view.folder ? view.folder.name : ""
  }
}
