// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Readable.js" as Readable

// A folder on the page: the first four of its apps, small, on one card the
// size of an app's icon, over its name. A tap opens it (FolderView.qml).
Item {
  id: tile

  property var home: null
  property var entry: null
  property bool editing: false
  property var carrier: null

  readonly property var apps: home && entry && entry.apps ? home.folderApps(entry) : []

  Rectangle {
    id: icon
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.verticalCenter
    anchors.bottomMargin: -Math.round(width * 0.18)
    // AppTile's icon size, so names and icons line up on the page.
    width: tile.width > 128
           ? Math.max(Math.min(64, Math.max(40, Math.min(tile.width, tile.height) * 0.62)),
                      Math.min(tile.width * 0.62, tile.height * 0.6))
           : Math.min(64, Math.max(40, Math.min(tile.width, tile.height) * 0.62))
    height: width
    radius: Style.cornerRadius
    color: touch.pressed ? Qt.tint(tile.home ? tile.home.cardColor : "black", Qt.rgba(1, 1, 1, 0.2)) : (tile.home ? tile.home.cardColor : "black")
    border.width: 1
    border.color: Util.alpha(tile.home ? tile.home.foreground : "white", 0.25)

    Grid {
      anchors.centerIn: parent
      columns: 2
      spacing: Math.round(icon.width * 0.08)
      Repeater {
        model: tile.apps.slice(0, 4)
        delegate: Image {
          required property var modelData
          readonly property var desktopEntry: tile.home.entryFor(modelData)
          width: Math.round(icon.width * 0.36)
          height: width
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          sourceSize.width: width * Screen.devicePixelRatio
          sourceSize.height: height * Screen.devicePixelRatio
          source: tile.home.appLibrary ? tile.home.appLibrary.iconSource(desktopEntry ? desktopEntry.icon : "") : ""
        }
      }
    }
  }

  Text {
    anchors.top: icon.bottom
    anchors.topMargin: Style.spacing.md
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: Style.spacing.xs
    anchors.rightMargin: Style.spacing.xs
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: tile.entry && tile.entry.name ? tile.entry.name : ""
    color: tile.home ? tile.home.foreground : "white"
    style: Text.Outline
    styleColor: Util.alpha(Commons.Color.menu.background, 0.85)
    font.family: Style.font.family
    font.pixelSize: Readable.px(Style.font.caption + 3)
    font.weight: Font.DemiBold
    elide: Text.ElideRight
    maximumLineCount: 1
  }

  TileTouch {
    id: touch
    anchors.fill: parent
    editing: tile.editing
    carrier: tile.carrier
    onTapped: if (tile.home) tile.home.openFolder(tile.entry.id)
  }
}
