// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Shapes
import "MeterModel.js" as MeterModel
import "StatusModel.js" as StatusModel

// The battery in the status bar, in the style shell.json's bar.batteryStyle
// picks (StatusModel.batteryStyle):
//   icon               the upright glyph (Omarchy's power panel set)
//   percent            the number only
//   icon-percent       the glyph and the number (the default)
//   horizontal         a drawn battery lying on its side
//   horizontal-percent the same, a little wider, with the number inside
//   ring               a circle as full as the charge, with the number, the bolt and the watts inside
// While charging the bolt is always shown, whatever the style: the charging
// glyphs carry it, and the styles without one get a bolt beside them.
// A pure view: the bar hands it the reading and the colours, so the render
// test can draw every style without a battery.
Row {
  id: root

  property string style: "icon-percent"
  property int percent: -1
  // The battery's power ("−1.9W" out of it, "+7.4W" into it), under the number: it takes hardly any width there. Empty: not shown.
  property string watts: ""
  property bool charging: false
  property bool full: false
  property color foreground: "white"
  property color background: "black"
  property color urgent: "red"
  property string fontFamily: ""
  property int iconPx: 22
  // The ring's number and bolt (its watts: `watts`), and whether the gap grows clockwise from the top (or the charge does)
  property bool ringNumber: true
  property bool ringBolt: true
  property bool ringEmptiesClockwise: true
  // The ring's size and line, 0: its own (bar.signs "all" asks for a larger, thinner one)
  property int ringSize: 0
  property real ringStroke: 0
  property int textPx: 14
  // Height of the strip the indicator sits in (the bar's 44 px).
  property int barSize: 44

  readonly property bool low: StatusModel.batteryLow(percent, charging)
  readonly property color tint: low ? urgent : foreground
  readonly property bool horizontal: style === "horizontal" || style === "horizontal-percent"
  readonly property bool ring: style === "ring"
  readonly property bool withGlyph: style === "icon" || style === "icon-percent"
  readonly property bool withText: style === "percent" || style === "icon-percent"
  readonly property bool boltBeside: charging && !withGlyph && !ring
  readonly property real level: Math.max(0, Math.min(1, percent / 100))

  spacing: Math.max(2, Math.round(textPx * 0.25))

  Text {
    objectName: "batteryBolt"
    visible: root.boltBeside
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: StatusModel.boltGlyph()
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: root.horizontal ? root.textPx + 2 : root.textPx
  }

  Text {
    objectName: "batteryGlyph"
    visible: root.withGlyph
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: StatusModel.batteryIcon(root.percent, root.charging, root.full)
    color: root.tint
    font.family: root.fontFamily
    font.pixelSize: root.iconPx
  }

  // The battery lying down: an outline, a fill as long as the charge, and
  // the terminal nub on the right. With the number inside it is drawn
  // twice, clipped at the fill's edge: the background colour over the fill,
  // the foreground over the empty part, so it reads at any charge.
  Item {
    id: body
    objectName: "batteryHorizontal"
    visible: root.horizontal
    anchors.verticalCenter: parent.verticalCenter
    readonly property bool withNumber: root.style === "horizontal-percent"
    readonly property int bodyH: withNumber ? Math.round(root.barSize * 0.40) : Math.round(root.barSize * 0.30)
    readonly property int bodyW: withNumber ? Math.round(bodyH * 2.1) : Math.round(bodyH * 2.0)
    readonly property int stroke: Math.max(1, Math.round(bodyH / 9))
    readonly property int nubW: Math.max(2, Math.round(bodyH * 0.16))
    width: bodyW + nubW
    height: bodyH

    Rectangle {
      id: outline
      width: body.bodyW
      height: body.bodyH
      radius: Math.round(body.bodyH * 0.25)
      color: "transparent"
      border.width: body.stroke
      border.color: root.tint
    }

    Rectangle {
      id: fill
      objectName: "batteryFill"
      readonly property int inset: body.stroke + Math.max(1, Math.round(body.stroke * 0.8))
      readonly property int room: body.bodyW - inset * 2
      x: inset
      y: inset
      height: body.bodyH - inset * 2
      // A sliver stays visible at 1-4 % so an almost flat battery still
      // shows a red mark, and nothing at all for no reading.
      width: root.percent < 0 ? 0 : Math.max(Math.round(body.stroke), Math.round(room * root.level))
      radius: Math.max(0, outline.radius - inset)
      color: root.tint
    }

    Rectangle {
      x: body.bodyW
      anchors.verticalCenter: parent.verticalCenter
      width: body.nubW
      height: Math.round(body.bodyH * 0.42)
      radius: Math.round(width / 2)
      color: root.tint
    }

    // The number inside: in the foreground colour over the whole body, then
    // again in the background colour clipped to the fill's rectangle, so the
    // part of a digit over the fill reads dark-on-light (or the reverse) and
    // the part over the empty body or the outline keeps the foreground.
    Text {
      id: number
      visible: body.withNumber && root.percent >= 0
      width: body.bodyW
      height: body.bodyH
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: String(root.percent)
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.round(body.bodyH * 0.68)
      font.bold: true
    }
    Item {
      visible: number.visible
      x: fill.x
      y: fill.y
      width: fill.width
      height: fill.height
      clip: true
      Text {
        x: -parent.x
        y: -parent.y
        width: number.width
        height: number.height
        horizontalAlignment: number.horizontalAlignment
        verticalAlignment: number.verticalAlignment
        textFormat: Text.PlainText
        text: number.text
        color: root.background
        font: number.font
      }
    }
  }

  // The ring: a faint circle, and over it the charge. The empty gap grows clockwise from the top. Inside, each if wanted: the number, the watts under it
  // without their W, and while charging a bolt in a gap at the top. Always as wide as the ring. Drawn again only when a reading changes.
  Item {
    id: ringBox
    objectName: "batteryRing"
    visible: root.ring
    anchors.verticalCenter: parent.verticalCenter
    width: root.ringSize > 0 ? root.ringSize : Math.round(root.barSize * 0.82)
    height: width
    readonly property real stroke: root.ringStroke > 0 ? root.ringStroke : width / 14
    readonly property bool bolt: root.ringBolt && root.charging
    readonly property bool power: root.watts !== ""
    readonly property real gap: bolt ? 42 : 0
    readonly property real turn: 360 - gap
    readonly property real begin: -90 + gap / 2

    Shape {
      anchors.fill: parent
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: Qt.rgba(root.tint.r, root.tint.g, root.tint.b, root.tint.a * 0.25)
        strokeWidth: ringBox.stroke
        fillColor: "transparent"
        capStyle: ShapePath.FlatCap
        PathAngleArc {
          centerX: ringBox.width / 2; centerY: centerX
          radiusX: (ringBox.width - ringBox.stroke) / 2; radiusY: radiusX
          startAngle: ringBox.begin
          sweepAngle: ringBox.turn
        }
      }
    }
    Shape {
      anchors.fill: parent
      visible: root.percent > 0
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: root.tint
        strokeWidth: ringBox.stroke
        fillColor: "transparent"
        capStyle: ShapePath.FlatCap
        PathAngleArc {
          centerX: ringBox.width / 2; centerY: centerX
          radiusX: (ringBox.width - ringBox.stroke) / 2; radiusY: radiusX
          startAngle: ringBox.begin + (root.ringEmptiesClockwise ? ringBox.turn * (1 - root.level) : 0)
          sweepAngle: ringBox.turn * root.level
        }
      }
    }
    Text {
      objectName: "batteryRingBolt"
      visible: ringBox.bolt
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.verticalCenter: parent.top
      anchors.verticalCenterOffset: ringBox.stroke * 0.8
      textFormat: Text.PlainText
      text: StatusModel.boltGlyph()
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.round(ringBox.width * 0.26)
    }
    Text {
      objectName: "batteryRingNumber"
      visible: root.ringNumber
      anchors.centerIn: parent
      anchors.verticalCenterOffset: ringBox.power ? -ringBox.width * 0.125 : 0
      textFormat: Text.PlainText
      text: root.percent < 0 ? "\u2013" : String(root.percent)
      color: root.tint
      font.family: root.fontFamily
      font.pixelSize: Math.round(ringBox.width * (ringBox.power ? (root.percent >= 100 ? 0.28 : 0.31) : 0.38))
      font.bold: true
    }
    Text {
      objectName: "batteryRingWatts"
      visible: ringBox.power
      anchors.centerIn: parent
      anchors.verticalCenterOffset: root.ringNumber ? ringBox.width * 0.145 : 0
      textFormat: Text.PlainText
      text: root.watts.replace(/W$/, "")
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Math.round(ringBox.width * (root.ringNumber ? 0.28 : 0.30))
    }
  }

  Column {
    visible: !root.ring && (root.withText || root.watts !== "")
    anchors.verticalCenter: parent.verticalCenter
    // As wide as the widest reading, so that the icons beside it stay where they are
    width: root.watts !== "" ? Math.max(widest.width, percentText.visible ? percentText.implicitWidth : 0) : percentText.implicitWidth
    TextMetrics { id: widest; font.family: root.fontFamily; font.pixelSize: root.textPx; text: MeterModel.WATT_WIDEST }

    Text {
      id: percentText
      objectName: "batteryPercent"
      visible: root.withText
      textFormat: Text.PlainText
      text: root.percent + "%"
      color: root.style === "percent" ? root.tint : root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.textPx
      font.bold: root.style === "percent"
    }
    Text {
      objectName: "batteryWatts"
      visible: root.watts !== ""
      textFormat: Text.PlainText
      text: root.watts
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: root.textPx
    }
  }
}
