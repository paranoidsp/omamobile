// SPDX-License-Identifier: MIT
import QtQuick

// The connection sign drawn to fill the inside of the battery's ring (bar.signs
// "all", AllInOne.qml): the same states as ConnectionSign, from the same
// StatusModel.connectionSign, placed for a circle and larger. The parts carry
// the same names. Designed on a circle 38 across; `diameter` scales it.
Item {
  id: root

  property var sign: ({ top: "", lit: 0, off: false, warn: false, tech: "", beside: "", bottom: "", dots: 0, roaming: false })
  property real diameter: 38
  property color foreground: "white"
  property color urgent: "red"
  property string fontFamily: ""

  readonly property real k: diameter / 38
  readonly property real c: diameter / 2
  readonly property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, foreground.a * 0.28)
  readonly property bool low: sign.bottom !== ""
  // Mobile data standing in for a Wi-Fi without internet: "4G!" in the fan's
  // place. Both together don't fit the circle at a size that can be read.
  readonly property bool standIn: sign.beside !== ""
  readonly property bool fan: sign.top === "wifi" && !standIn
  readonly property string word: standIn ? sign.beside : (sign.top === "data" ? sign.tech : "")
  readonly property string glyph: sign.top === "plane" ? String.fromCodePoint(0xF001D) : (sign.top === "ethernet" ? "\u{F0200}" : "")
  // Where the middle of what carries the internet is: higher with the mobile
  // network under it, in the middle when it is alone.
  readonly property real topY: low ? c - 7.5 * k : c

  implicitWidth: diameter
  implicitHeight: diameter

  // A glyph or a word with its middle at (x, y) from the circle's middle.
  component Mark: Text {
    property real dx: 0
    property real cy: root.c
    property real size: 14
    x: Math.round(root.c + dx * root.k - width / 2)
    y: Math.round(cy - height / 2)
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Math.round(size * root.k)
    font.bold: true
  }

  WifiFan {
    objectName: "connectionFan"
    anchors.fill: parent
    visible: root.fan
    u: 19 / 17 * root.k
    apex: root.c + (root.low ? 2 : 9) * root.k
    lit: root.sign.lit; off: root.sign.off; warn: root.sign.warn
    foreground: root.foreground; urgent: root.urgent; faint: root.faint
  }

  Mark {
    objectName: root.standIn ? "connectionSide" : "connectionTop"
    visible: root.word !== ""
    text: root.word
    size: root.standIn ? 17 : 18
    dx: root.standIn ? -2.5 : 0
    cy: root.topY - (root.low ? 0.5 * root.k : 0)
  }
  Item {
    objectName: "connectionWarn"
    visible: root.standIn && root.sign.warn
    x: root.c + 10.3 * root.k
    y: root.topY - 5 * root.k
    Rectangle { width: 3.4 * root.k; height: 8 * root.k; radius: width / 2; color: root.urgent; antialiasing: true }
    Rectangle { y: 9.6 * root.k; width: 3.4 * root.k; height: width; radius: width / 2; color: root.urgent; antialiasing: true }
  }

  Mark {
    objectName: "connectionTop"
    visible: root.glyph !== ""
    text: root.glyph
    size: root.low ? 20 : 26
    cy: root.topY
    font.bold: false
  }

  // Roaming: inside the circle, in the room left of the sign's point.
  Mark {
    objectName: "connectionRoaming"
    visible: root.sign.roaming
    text: "R"
    size: 12
    dx: -14
    cy: root.c + 1.5 * root.k
  }

  Repeater {
    model: root.sign.bottom === "dots" ? 4 : 0
    Rectangle {
      required property int index
      objectName: "connectionDot"
      width: 5.4 * root.k
      height: width
      radius: width / 2
      x: root.c + (index - 1.5) * 7.4 * root.k - width / 2
      // On a slight curve, as the circle's bottom runs.
      y: root.c + (index === 1 || index === 2 ? 11.8 : 9.4) * root.k - height / 2
      color: index < root.sign.dots ? root.foreground : root.faint
      antialiasing: true
    }
  }

  // No mobile network: no calls.
  Item {
    objectName: "connectionCross"
    visible: root.sign.bottom === "cross"
    x: root.c
    y: root.c + 10 * root.k
    Repeater {
      model: [45, -45]
      Rectangle {
        required property int modelData
        x: -width / 2
        y: -height / 2
        width: 16 * root.k; height: 3.8 * root.k
        radius: height / 2
        rotation: modelData
        color: root.urgent
        antialiasing: true
      }
    }
  }

  Mark {
    objectName: "connectionSim"
    visible: root.sign.bottom === "sim"
    text: "SIM"
    size: 14
    color: root.urgent
    cy: root.c + 9.5 * root.k
  }

  // SIM locked: a padlock.
  Item {
    objectName: "connectionLock"
    visible: root.sign.bottom === "lock"
    x: root.c - width / 2
    y: root.c + 3 * root.k
    width: 12 * root.k; height: 14 * root.k
    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 9 * root.k; height: 11 * root.k; radius: width / 2; color: "transparent"; border.width: 2.2 * root.k; border.color: root.foreground; antialiasing: true }
    Rectangle { y: 5.5 * root.k; width: parent.width; height: 8.5 * root.k; radius: 1.5 * root.k; color: root.foreground }
  }

  Mark {
    objectName: "connectionPlane"
    visible: root.sign.bottom === "plane"
    text: String.fromCodePoint(0xF001D)
    size: 18
    cy: root.c + 10 * root.k
    font.bold: false
  }
}
