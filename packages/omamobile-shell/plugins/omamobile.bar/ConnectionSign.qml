// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Shapes

// Wi-Fi and the mobile network as one sign: the Wi-Fi fan, and under it the
// mobile signal on a slight curve. A pure view of StatusModel.connectionSign,
// so the render test can draw every state.
//
// The fan's and the dots' proportions follow the iPhone Duo drawing at
// github.com/ovoowovo1/iPhone-Duo-New-Status-Icon (commit 686afa4, Unlicense),
// without its battery ring, so both are larger here.
Item {
  id: root

  property var sign: ({ top: "", lit: 0, off: false, warn: false, tech: "", beside: "", bottom: "", dots: 0, roaming: false })
  // "dots" (small ones), "large" (larger dots) or "bars" (short bars)
  property string look: "large"
  property color foreground: "white"
  property color urgent: "red"
  property string fontFamily: ""
  // The fan's outer radius, in logical px; everything else follows it.
  property real reach: 17

  readonly property real u: reach / 17
  readonly property real dot: (look === "dots" ? 3.4 : 4.4) * u
  readonly property real gap: (look === "dots" ? 2.6 : 2.2) * u
  readonly property real fanWidth: 24 * u
  readonly property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, foreground.a * 0.28)
  readonly property bool hasTop: sign.top !== ""
  readonly property bool hasBottom: sign.bottom !== ""
  readonly property string side: sign.beside !== "" ? sign.beside : (sign.roaming ? "R" : "")

  visible: hasTop || hasBottom
  implicitWidth: (side !== "" ? Math.ceil(sideText.implicitWidth + 2 * u) : 0) + Math.ceil(Math.max(box.fan, box.low, topText.visible ? topText.implicitWidth : 0))
  implicitHeight: Math.round(27 * u)

  // Beside the sign: "R" while roaming, and "4G" when mobile data stands in
  // for a Wi-Fi that has no internet (then an "R" goes into it).
  Text {
    id: sideText
    objectName: "connectionSide"
    visible: root.side !== ""
    anchors.left: parent.left
    y: root.sign.beside !== "" ? 2 * root.u : parent.height - height + 2 * root.u
    textFormat: Text.PlainText
    text: root.side + (root.sign.beside !== "" && root.sign.roaming ? " R" : "")
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Math.round(12 * root.u)
    font.bold: true
  }

  Item {
    id: box
    readonly property real fan: root.sign.top === "wifi" && root.sign.warn ? root.fanWidth + 4 * root.u : root.fanWidth
    readonly property real low: 4 * root.dot + 3 * root.gap
    anchors.right: parent.right
    width: root.implicitWidth - (root.side !== "" ? sideText.implicitWidth + 2 * root.u : 0)
    height: parent.height

    // ---- the top: what carries the internet
    Item {
      id: upper
      width: parent.width
      // Alone (no modem) it sits in the middle of the bar.
      y: root.hasBottom ? 0 : Math.round((box.height - height) / 2)
      height: Math.round(18 * root.u)
      readonly property real cx: width / 2
      readonly property real apex: 17.4 * root.u

      component Arc: Shape {
        id: arc
        property real radius: 10
        property bool lit: false
        readonly property real line: 3.2 * root.u
        // The round caps end on the 45 degree edges of the fan.
        readonly property real half: 45 - Math.asin(line / 2 / radius) * 180 / Math.PI
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: arc.lit ? root.foreground : root.faint
          strokeWidth: arc.line
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          PathAngleArc {
            centerX: upper.cx; centerY: upper.apex
            radiusX: arc.radius; radiusY: arc.radius
            startAngle: -90 - arc.half
            sweepAngle: 2 * arc.half
          }
        }
      }

      Item {
        objectName: "connectionFan"
        anchors.fill: parent
        visible: root.sign.top === "wifi"
        Arc { radius: 15.4 * root.u; lit: root.sign.lit >= 3 }
        Arc { radius: 9.1 * root.u; lit: root.sign.lit >= 2 }
        Shape {
          anchors.fill: parent
          preferredRendererType: Shape.CurveRenderer
          ShapePath {
            strokeColor: "transparent"
            fillColor: root.sign.lit >= 1 ? root.foreground : root.faint
            startX: upper.cx; startY: upper.apex
            PathAngleArc {
              centerX: upper.cx; centerY: upper.apex
              radiusX: 5.6 * root.u; radiusY: radiusX
              startAngle: -135; sweepAngle: 90
              moveToStart: false
            }
            PathLine { x: upper.cx; y: upper.apex }
          }
        }
        // Switched off or not connected: struck through, as today's icons are.
        Rectangle {
          objectName: "connectionOff"
          visible: root.sign.off
          x: upper.cx - width / 2
          y: 9.4 * root.u - height / 2
          width: 19 * root.u; height: 2.2 * root.u
          radius: height / 2
          rotation: 45
          color: root.foreground
          antialiasing: true
        }
        // No internet on this Wi-Fi.
        Item {
          objectName: "connectionWarn"
          visible: root.sign.warn
          x: upper.cx + 10 * root.u
          y: 7 * root.u
          Rectangle { width: 3 * root.u; height: 7 * root.u; radius: width / 2; color: root.urgent; antialiasing: true }
          Rectangle { y: 8.4 * root.u; width: 3 * root.u; height: width; radius: width / 2; color: root.urgent; antialiasing: true }
        }
      }

      Text {
        id: topText
        objectName: "connectionTop"
        visible: root.sign.top === "data" || root.sign.top === "ethernet" || root.sign.top === "plane"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.sign.top === "data" ? root.sign.tech : (root.sign.top === "plane" ? String.fromCodePoint(0xF001D) : "\u{F0200}")
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Math.round((root.sign.top === "data" ? 14 : 18) * root.u)
        font.bold: true
      }
    }

    // ---- the bottom: the mobile network
    Item {
      id: low
      objectName: "connectionLow"
      visible: root.hasBottom
      width: parent.width
      y: Math.round(19 * root.u)
      height: parent.height - y

      Repeater {
        model: root.sign.bottom === "dots" ? 4 : 0
        Rectangle {
          required property int index
          readonly property bool bar: root.look === "bars"
          objectName: "connectionDot"
          width: root.dot
          height: bar ? (3.4 + index * 1.5) * root.u : root.dot
          x: (low.width - box.low) / 2 + index * (root.dot + root.gap)
          // Bars stand on one line; dots lie on a slight curve, the middle ones lower.
          y: bar ? low.height - height : (index === 1 || index === 2 ? 2.4 : 0.8) * root.u
          radius: bar ? root.u : width / 2
          color: index < root.sign.dots ? root.foreground : root.faint
          antialiasing: true
        }
      }

      // No mobile network: no calls.
      Item {
        objectName: "connectionCross"
        visible: root.sign.bottom === "cross"
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: 8 * root.u; height: 8 * root.u
        Repeater {
          model: [45, -45]
          Rectangle {
            required property int modelData
            anchors.centerIn: parent
            width: 10.4 * root.u; height: 2.4 * root.u
            radius: height / 2
            rotation: modelData
            color: root.urgent
            antialiasing: true
          }
        }
      }

      // No SIM: the word, in the warning colour. A card's outline this small
      // reads as a box or a "D".
      Text {
        objectName: "connectionSim"
        visible: root.sign.bottom === "sim"
        anchors.horizontalCenter: parent.horizontalCenter
        y: -3 * root.u
        textFormat: Text.PlainText
        text: "SIM"
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Math.round(12 * root.u)
        font.bold: true
      }

      // SIM locked: a padlock.
      Item {
        objectName: "connectionLock"
        visible: root.sign.bottom === "lock"
        anchors.horizontalCenter: parent.horizontalCenter
        width: 8 * root.u; height: 9 * root.u
        Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 6 * root.u; height: 7 * root.u; radius: 3 * root.u; color: "transparent"; border.width: 1.5 * root.u; border.color: root.foreground; antialiasing: true }
        Rectangle { y: 3.6 * root.u; width: 8 * root.u; height: 5.4 * root.u; radius: root.u; color: root.foreground }
      }

      Text {
        objectName: "connectionPlane"
        visible: root.sign.bottom === "plane"
        anchors.horizontalCenter: parent.horizontalCenter
        y: -2 * root.u
        textFormat: Text.PlainText
        text: String.fromCodePoint(0xF001D)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Math.round(12 * root.u)
      }
    }
  }
}
