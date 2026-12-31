// SPDX-License-Identifier: MIT
import QtQuick
import qs.Ui
import qs.Commons
import "Readable.js" as Readable

// What the card of the one sign shows (ConnectionPanel.qml): Wi-Fi with its
// switch and the way to the list of networks, then the mobile network with
// mobile data's switch. A pure view of StatusModel.connectionCard.
Column {
  id: root

  property var card: ({ wifiTitle: "Wi-Fi", wifiStatus: "", wifiOn: false, mobile: false, mobileStatus: "", mobileSwitch: false, dataOn: false })
  property string wifiGlyph: ""
  property string mobileGlyph: ""
  property color foreground: "white"
  property string fontFamily: ""
  property bool dataBusy: false
  signal toggleWifi()
  signal toggleData()
  signal networks()

  spacing: Style.space(14)

  component Line: Item {
    id: line
    property string glyph: ""
    property string title: ""
    property string status: ""
    property bool switchShown: true
    property bool switchOn: false
    property bool busy: false
    signal switched()

    width: root.width
    implicitHeight: Math.max(44, labels.implicitHeight)

    Text {
      id: icon
      width: Style.space(34)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: line.glyph
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.display
    }
    Column {
      id: labels
      anchors.left: icon.right
      anchors.leftMargin: Style.space(10)
      anchors.right: toggle.left
      anchors.rightMargin: Style.space(12)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: line.title
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
      }
      Text {
        objectName: "connectionStatus"
        width: parent.width
        textFormat: Text.PlainText
        text: line.status
        color: root.foreground
        opacity: 0.7
        font.family: root.fontFamily
        font.pixelSize: Readable.px(Style.font.caption)
        wrapMode: Text.WordWrap
      }
    }
    ToggleSwitch {
      id: toggle
      objectName: "connectionSwitch"
      visible: line.switchShown
      checked: line.switchOn
      busy: line.busy
      foreground: root.foreground
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      onToggled: line.switched()
    }
  }

  Line {
    glyph: root.wifiGlyph
    title: root.card.wifiTitle
    status: root.card.wifiStatus
    switchOn: root.card.wifiOn
    onSwitched: root.toggleWifi()
  }

  Item {
    width: root.width
    implicitHeight: 44
    Text {
      anchors.left: parent.left
      anchors.leftMargin: Style.space(44)
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "Choose a network  \u203a"
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.title
    }
    MouseArea { objectName: "connectionNetworks"; anchors.fill: parent; onClicked: root.networks() }
  }

  Rectangle {
    visible: root.card.mobile
    width: root.width
    height: 1
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.15)
  }

  Line {
    visible: root.card.mobile
    glyph: root.mobileGlyph
    title: "Mobile network"
    status: root.card.mobileStatus
    switchShown: root.card.mobileSwitch
    switchOn: root.card.dataOn
    busy: root.dataBusy
    onSwitched: root.toggleData()
  }
}
