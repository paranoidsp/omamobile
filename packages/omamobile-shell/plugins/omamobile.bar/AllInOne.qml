// SPDX-License-Identifier: MIT
import QtQuick
import "StatusModel.js" as StatusModel
import "MeterModel.js" as MeterModel
import "Readable.js" as Readable

// The connection and the battery as one sign (bar.signs "all"): the battery's
// ring, as large as the bar or `scaling` of that, with the connection sign inside (RingSign.qml),
// and left of it the percentage over the watts, centred over each other. The ring is the charge, in the
// urgent colour when low; while charging a bolt stands before the percentage.
// Two places to tap, each at least 44 px both ways: the ring says
// connectionTapped, the figures batteryTapped, a downward pull on either
// pulled. A pure view, drawn again only when a reading changes.
Item {
  id: root

  property var sign: ({ top: "", lit: 0, off: false, warn: false, tech: "", beside: "", bottom: "", dots: 0, roaming: false })
  property int percent: -1
  property string watts: ""
  property bool charging: false
  property bool emptiesClockwise: true
  property color foreground: "white"
  property color background: "black"
  property color urgent: "red"
  property string fontFamily: ""
  property int textPx: 12
  property int barSize: 44
  property real scaling: 1      // bar.signsSize; the figures keep their size

  readonly property int minTap: 44
  // The two lines of figures have to fit the bar at the largest text sizes.
  readonly property int figurePx: Math.min(16, Readable.px(textPx))
  readonly property real stroke: Math.max(2, 2.4 * scaling)
  readonly property int ringSize: Math.round((barSize - 1) * scaling)
  readonly property alias ringItem: ring
  readonly property alias ringArea: ringTouch
  readonly property alias figuresItem: figures
  readonly property alias figuresArea: figuresTouch
  signal connectionTapped()
  signal batteryTapped()
  signal pulled()

  implicitWidth: ring.width + gap + figures.width
  implicitHeight: barSize
  readonly property int gap: 4

  BatteryIndicator {
    id: ring
    objectName: "allRing"
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    style: "ring"
    percent: root.percent
    charging: root.charging
    ringNumber: false
    ringBolt: false
    ringSize: root.ringSize
    ringStroke: root.stroke
    ringEmptiesClockwise: root.emptiesClockwise
    foreground: root.foreground
    background: root.background
    urgent: root.urgent
    fontFamily: root.fontFamily
    barSize: root.barSize
  }
  RingSign {
    anchors.centerIn: ring
    diameter: root.ringSize - 2 * root.stroke
    sign: root.sign
    foreground: root.foreground
    urgent: root.urgent
    fontFamily: root.fontFamily
  }

  Column {
    id: figures
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    // As wide as the widest reading, so that what is left of it stays where it is.
    width: Math.ceil(Math.max(widest.advanceWidth, widestLevel.advanceWidth))
    TextMetrics { id: widest; font.family: root.fontFamily; font.pixelSize: root.figurePx; text: root.watts !== "" ? MeterModel.WATT_WIDEST : "" }
    TextMetrics { id: widestLevel; font: level.font; text: (root.charging ? StatusModel.boltGlyph() : "") + "100%" }

    Text {
      id: level
      objectName: "allPercent"
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: (root.charging ? StatusModel.boltGlyph() : "") + (root.percent < 0 ? "\u2013" : root.percent + "%")
      color: ring.tint
      font.family: root.fontFamily
      font.pixelSize: root.figurePx
      font.bold: true
    }
    Text {
      objectName: "allWatts"
      anchors.horizontalCenter: parent.horizontalCenter
      visible: root.watts !== ""
      textFormat: Text.PlainText
      text: root.watts
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.figurePx
    }
  }

  component Touch: MouseArea {
    signal tapped()
    property real pressY: 0
    property bool wasPulled: false
    height: Math.max(root.minTap, root.height)
    anchors.verticalCenter: parent.verticalCenter
    onPressed: function(mouse) { pressY = mouse.y; wasPulled = false }
    onPositionChanged: function(mouse) {
      if (!wasPulled && mouse.y - pressY > 14) { wasPulled = true; root.pulled() }
    }
    onClicked: if (!wasPulled) tapped()
    function triggerPress(button) { tapped() }
  }

  Touch {
    id: ringTouch
    objectName: "allRingTouch"
    x: Math.floor(ring.x + (ring.width - width) / 2)
    width: Math.max(root.minTap, ring.width)
    onTapped: root.connectionTapped()
  }
  // Up to where the ring's place begins, further left if the figures are
  // narrower than a finger.
  Touch {
    id: figuresTouch
    objectName: "allFiguresTouch"
    x: ringTouch.x - width
    width: Math.max(root.minTap, ringTouch.x)
    onTapped: root.batteryTapped()
  }
}
