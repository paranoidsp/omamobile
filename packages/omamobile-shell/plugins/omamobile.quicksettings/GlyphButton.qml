// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A thumb-sized glyph button for the Wi-Fi and Bluetooth panels' headers
// and fields; spins its glyph while `spinning`.
Item {
  id: glyphButton

  property string glyph: ""
  property bool spinning: false
  property color foreground: Commons.Color.popups.text
  readonly property int touchSize: Math.max(56, Style.space(56))
  signal tapped()

  width: glyphButton.touchSize
  height: glyphButton.touchSize
  opacity: enabled ? 1 : 0.45

  Rectangle {
    anchors.fill: parent
    radius: Style.cornerRadius
    color: glyphTouch.pressed ? Style.pressedFillFor(glyphButton.foreground, Commons.Color.accent) : "transparent"
  }

  Text {
    id: glyphText
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: glyphButton.glyph
    color: glyphButton.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.iconLarge

  }

  // Turns in steps, not at every picture the screen can show: a spinner that redrew 60 times a second kept the graphics
  // chip awake for as long as it spun.
  Timer {
    interval: 150
    repeat: true
    running: glyphButton.spinning && glyphButton.visible
    onTriggered: glyphText.rotation = (glyphText.rotation + 45) % 360
    onRunningChanged: if (!running) glyphText.rotation = 0
  }

  MouseArea {
    id: glyphTouch
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: glyphButton.tapped()
  }
}
