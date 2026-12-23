// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ShareModel.js" as ShareModel

// The share sheet itself: the scrim, and a card at the bottom with what is
// shared, one row per way to share it, and the line about the place in
// photos. Share.qml puts it in its window; test/share-render draws it.
Item {
  id: sheet

  property var request: null
  property bool keepPlace: false
  property real reveal: 1
  signal picked(var row)
  signal placeTapped()
  signal closed()

  readonly property color foreground: Commons.Color.popups.text

  Rectangle { anchors.fill: parent; color: Commons.Color.menu.scrim; opacity: sheet.reveal }
  MouseArea { anchors.fill: parent; onClicked: sheet.closed() }

  BorderSurface {
    id: card
    width: Math.min(parent.width - Style.gapsOut * 2, 600)
    x: Math.round((parent.width - width) / 2)
    height: Math.min(content.implicitHeight + card.contentTopInset + card.contentBottomInset, parent.height - Style.gapsOut * 2)
    y: parent.height - height - Style.gapsOut + Math.round((1 - sheet.reveal) * (height + Style.gapsOut))
    color: Commons.Color.popups.background
    borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
    radius: Style.cornerRadius
    padding: Style.spacing.panelPadding

    MouseArea { anchors.fill: parent }

    Flickable {
      x: card.contentLeftInset
      y: card.contentTopInset
      width: card.width - card.contentLeftInset - card.contentRightInset
      height: card.height - card.contentTopInset - card.contentBottomInset
      contentHeight: content.implicitHeight
      interactive: contentHeight > height
      clip: interactive

      Column {
        id: content
        width: parent.width
        spacing: Style.spacing.lg

        Row {
          width: parent.width
          spacing: Style.spacing.xl

          Image {
            id: preview
            visible: status === Image.Ready
            width: visible ? 72 : 0
            height: 72
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            autoTransform: true
            cache: false
            sourceSize.width: 216
            source: sheet.request && sheet.request.picture ? "file://" + sheet.request.picture.split("/").map(encodeURIComponent).join("/") : ""
          }

          Text {
            width: parent.width - (preview.visible ? preview.width + parent.spacing : 0)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: sheet.request ? sheet.request.title : ""
            color: sheet.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
            // A link has no spaces, and all of it should be seen.
            wrapMode: sheet.request && sheet.request.code ? Text.WrapAnywhere : Text.Wrap
            maximumLineCount: sheet.request && sheet.request.code ? 7 : 2
            elide: Text.ElideRight
          }
        }

        Repeater {
          model: ShareModel.rows(sheet.request)

          BorderSurface {
            id: row
            required property var modelData
            readonly property string label: modelData.label
            readonly property bool shareRow: true
            width: content.width
            height: Math.max(64, Style.space(64), lines.implicitHeight + Style.spacing.lg * 2)
            radius: Style.cornerRadius
            color: touch.pressed ? Style.pressedFillFor(sheet.foreground, Commons.Color.accent) : Style.normalFillFor(sheet.foreground, Commons.Color.accent)
            borderSpec: Border.controlSpec("normal", sheet.foreground, Commons.Color.accent)

            Text {
              id: glyph
              x: Style.spacing.xl
              width: 32
              anchors.verticalCenter: parent.verticalCenter
              horizontalAlignment: Text.AlignHCenter
              text: row.modelData.glyph
              color: Commons.Color.accent
              font.family: Style.font.family
              font.pixelSize: Style.font.display
            }
            Column {
              id: lines
              anchors.left: glyph.right
              anchors.leftMargin: Style.spacing.xl
              anchors.right: parent.right
              anchors.rightMargin: Style.spacing.lg
              anchors.verticalCenter: parent.verticalCenter
              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: row.modelData.label
                color: sheet.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.heading
                font.bold: true
                elide: Text.ElideRight
              }
              Text {
                width: parent.width
                visible: text !== ""
                textFormat: Text.PlainText
                text: row.modelData.detail
                color: sheet.foreground
                opacity: 0.7
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                // Where a link leads is at the end of a long name: never cut.
                wrapMode: row.modelData.action === "open" ? Text.WrapAnywhere : Text.NoWrap
                elide: row.modelData.action === "open" ? Text.ElideNone : Text.ElideRight
              }
            }
            MouseArea { id: touch; anchors.fill: parent; onClicked: sheet.picked(row.modelData) }
          }
        }

        Text {
          visible: ShareModel.rows(sheet.request).length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: "There is no way to share this now. Your own computers appear here while they are on."
          color: sheet.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }

        Item {
          visible: place.text !== ""
          width: parent.width
          height: Math.max(48, place.implicitHeight)
          Text {
            id: place
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            textFormat: Text.PlainText
            text: ShareModel.placeText(sheet.request, sheet.keepPlace)
            color: sheet.keepPlace ? Commons.Color.urgent : sheet.foreground
            opacity: sheet.keepPlace ? 1 : 0.8
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
          }
          MouseArea { anchors.fill: parent; enabled: sheet.request !== null && sheet.request.nearby; onClicked: sheet.placeTapped() }
        }
      }
    }
  }
}
