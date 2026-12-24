// SPDX-License-Identifier: MIT
import QtQuick

// A button with a sign and, below or beside it, a word: at least 56 px.
Rectangle {
  id: root
  property string glyph: ""
  property string label: ""
  property color ink: "white"
  property color press: Qt.rgba(ink.r, ink.g, ink.b, 0.15)
  signal tapped()

  implicitWidth: Math.max(56, words.implicitWidth + 32)
  implicitHeight: 56
  radius: 0
  color: touch.pressed ? press : "transparent"

  Row {
    id: words
    anchors.centerIn: parent
    spacing: 10
    Text { visible: root.glyph !== ""; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.glyph; color: root.ink; font.family: "monospace"; font.pixelSize: 24 }
    Text { visible: root.label !== ""; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.label; color: root.ink; font.family: "monospace"; font.pixelSize: 16 }
  }
  MouseArea { id: touch; anchors.fill: parent; onClicked: root.tapped() }
}
