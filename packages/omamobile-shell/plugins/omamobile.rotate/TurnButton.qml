// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons

Rectangle {
  id: root
  property real angle: 0
  signal tapped()

  width: Math.max(56, Style.space(56))
  height: width
  radius: width / 2
  color: touch.pressed ? Commons.Color.accent : Commons.Color.bar.background
  border.width: 1
  border.color: Qt.rgba(Commons.Color.bar.text.r, Commons.Color.bar.text.g, Commons.Color.bar.text.b, 0.3)

  Text {
    anchors.centerIn: parent
    rotation: root.angle
    textFormat: Text.PlainText
    // nf-md-screen_rotation
    text: String.fromCodePoint(0xF0475)
    color: touch.pressed ? Commons.Color.background : Commons.Color.bar.text
    font.family: Style.font.family
    font.pixelSize: Math.round(root.width * 0.5)
  }

  TapHandler { id: touch; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.tapped() }
}
