// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A full-width slider row for the quick settings sheet: a 44px tappable glyph
// (mute for volume), Omarchy's PanelSlider stretched to a thumb-sized hit area,
// and the value as a percentage.
Item {
  id: root

  property string icon: ""
  property real value: 0
  property bool available: true
  property string unavailableText: ""
  property color foreground: Commons.Color.popups.text

  // The volume box says the value beside the name, and can go without the glyph.
  property bool showValue: true
  property bool showIcon: true
  // The glyph still works while there is no slider (a muted volume is switched on again with it).
  property bool iconEnabled: available
  // A finger is on it.
  readonly property bool held: slider.dragging || iconTouch.pressed

  signal moved(real value)
  signal released(real value)
  signal iconClicked()

  readonly property int touchSize: Math.max(56, Style.space(56))

  implicitHeight: touchSize
  opacity: available ? 1 : 0.45

  Item {
    id: iconButton
    visible: root.showIcon
    width: root.showIcon ? root.touchSize : 0
    height: root.touchSize
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: iconTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent) : "transparent"
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.icon
      color: root.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.display
    }

    MouseArea {
      id: iconTouch
      anchors.fill: parent
      enabled: root.iconEnabled
      onClicked: root.iconClicked()
    }
  }

  PanelSlider {
    id: slider
    visible: root.available
    anchors.left: iconButton.right
    anchors.leftMargin: root.showIcon ? Style.spacing.lg : 0
    anchors.right: valueText.left
    anchors.rightMargin: root.showValue ? Style.spacing.lg : 0
    anchors.verticalCenter: parent.verticalCenter
    height: root.touchSize
    value: root.value
    minimum: 0
    maximum: 1
    step: 0.05
    trackHeight: Math.max(6, Style.space(6))
    knobSize: Math.max(22, Style.space(22))
    trackColor: Style.selectedFillFor(root.foreground, Commons.Color.accent)
    fillColor: Commons.Color.accent
    knobColor: root.foreground
    tickColor: Commons.Color.popups.background
    onMoved: function(value) { root.moved(value) }
    onReleased: function(value) { root.released(value) }
  }

  Text {
    visible: !root.available
    anchors.left: iconButton.right
    anchors.leftMargin: root.showIcon ? Style.spacing.lg : 0
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.unavailableText
    color: Qt.darker(root.foreground, 1.4)
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  Text {
    id: valueText
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    visible: root.showValue
    width: root.available && root.showValue ? Style.space(40) : 0
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    text: root.available ? Math.round(slider.liveValue * 100) + "%" : ""
    color: root.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
}
