// SPDX-License-Identifier: MIT
import QtQuick
import qs.Commons
import "Readable.js" as Readable

// A name that is never cut at a large font size: it wraps between words, up
// to maximumLineCount lines, and when its longest word (the whole of it, for
// one line) is wider than the place, the letters get smaller, down to the
// smallest size that is read (Readable.js). Give it a width and a size.
Text {
  id: root

  property int size: Style.font.body

  // The width it takes at `size`.
  readonly property real wants: longest.advanceWidth

  textFormat: Text.PlainText
  font.family: Style.font.family
  font.pixelSize: wants <= width ? size : Math.max(Math.min(Readable.MIN_PX, size), Math.floor(size * width / wants))
  maximumLineCount: 2
  wrapMode: maximumLineCount > 1 ? Text.WordWrap : Text.NoWrap
  elide: Text.ElideRight

  TextMetrics {
    id: longest
    font.family: root.font.family
    font.bold: root.font.bold
    font.pixelSize: root.size
    text: root.maximumLineCount > 1 ? root.text.split(" ").reduce((a, b) => b.length > a.length ? b : a, "") : root.text
  }
}
