// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "LauncherModel.js" as LauncherModel
import "Readable.js" as Readable

// The drawer's letters at its right edge, as in Android's and iOS's lists:
// a finger on it jumps to the letter's first app, and a large letter shows
// beside the finger. Only letters that have apps, in the drawer's own order.
// Drawn once: a finger moves only the bubble. It stays clear of the Back
// gesture's strip at the screen's edge (`clear`).
Item {
  id: strip
  objectName: "letterStrip"

  property var letters: []        // LauncherModel.letterIndex: [{ letter, index }]
  property int clear: 14
  // The letter under the finger, "" without one.
  readonly property string letter: at >= 0 && at < letters.length ? letters[at].letter : ""
  property int at: -1
  signal picked(int index)

  readonly property int fontPx: Readable.px(Style.font.caption)
  readonly property real step: letters.length > 0 ? Math.min(fontPx * 2, height / letters.length) : 1
  readonly property real from: (height - step * letters.length) / 2
  // Too low for every letter (on its side, over the keyboard): each second
  // or third is drawn, and all can still be reached.
  readonly property int each: Math.max(1, Math.ceil(fontPx * 1.15 / step))

  width: 30 + clear

  function choose(y) {
    var n = LauncherModel.letterAt(y - from, step, letters.length)
    if (n === at) return
    at = n
    if (n >= 0) picked(letters[n].index)
  }

  onLettersChanged: at = -1
  onVisibleChanged: if (!visible) at = -1

  Repeater {
    model: strip.letters
    Text {
      required property var modelData
      required property int index
      visible: index % strip.each === 0
      x: 0
      width: strip.width - strip.clear
      y: strip.from + index * strip.step
      height: strip.step
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: modelData.letter
      color: index === strip.at ? Commons.Color.accent : Qt.darker(Commons.Color.menu.text, 1.3)
      font.family: Style.font.family
      font.pixelSize: strip.fontPx
      font.bold: index === strip.at
    }
  }

  Rectangle {
    objectName: "letterBubble"
    visible: strip.at >= 0
    width: Math.max(64, Style.space(64))
    height: width
    x: -width - 16
    y: Math.max(0, Math.min(strip.height - height, strip.from + (strip.at + 0.5) * strip.step - height / 2))
    radius: Style.cornerRadius
    color: Commons.Color.menu.selectedBackground
    border.width: 1
    border.color: Commons.Color.accent

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: strip.letter
      color: Commons.Color.menu.selectedText
      font.family: Style.font.family
      font.pixelSize: Math.round(parent.height * 0.6)
      font.bold: true
    }
  }

  MouseArea {
    objectName: "letterTouch"
    anchors.fill: parent
    anchors.rightMargin: strip.clear
    // The touch stays here: no scrolling of the grid, no pull on the drawer.
    preventStealing: true
    onPressed: function(mouse) { strip.choose(mouse.y) }
    onPositionChanged: function(mouse) { strip.choose(mouse.y) }
    onReleased: strip.at = -1
    onCanceled: strip.at = -1
  }
}
