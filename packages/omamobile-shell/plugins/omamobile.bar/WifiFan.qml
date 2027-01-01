// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Shapes

// The Wi-Fi fan of the connection sign: a point and two arcs, centred across
// the item, its point at `apex`. 17 * u is its outer radius. Struck through
// without Wi-Fi, a "!" beside it on a network without internet.
Item {
  id: root

  property real u: 1
  property real apex: 17.4 * u
  property int lit: 0
  property bool off: false
  property bool warn: false
  property color foreground: "white"
  property color urgent: "red"
  property color faint: "gray"
  readonly property real cx: width / 2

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
        centerX: root.cx; centerY: root.apex
        radiusX: arc.radius; radiusY: arc.radius
        startAngle: -90 - arc.half
        sweepAngle: 2 * arc.half
      }
    }
  }

  Arc { radius: 15.4 * root.u; lit: root.lit >= 3 }
  Arc { radius: 9.1 * root.u; lit: root.lit >= 2 }
  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeColor: "transparent"
      fillColor: root.lit >= 1 ? root.foreground : root.faint
      startX: root.cx; startY: root.apex
      PathAngleArc {
        centerX: root.cx; centerY: root.apex
        radiusX: 5.6 * root.u; radiusY: radiusX
        startAngle: -135; sweepAngle: 90
        moveToStart: false
      }
      PathLine { x: root.cx; y: root.apex }
    }
  }
  // Switched off or not connected: struck through, as today's icons are.
  Rectangle {
    objectName: "connectionOff"
    visible: root.off
    x: root.cx - width / 2
    y: root.apex - 8 * root.u - height / 2
    width: 19 * root.u; height: 2.2 * root.u
    radius: height / 2
    rotation: 45
    color: root.foreground
    antialiasing: true
  }
  // No internet on this Wi-Fi.
  Item {
    objectName: "connectionWarn"
    visible: root.warn
    x: root.cx + 10 * root.u
    y: root.apex - 10.4 * root.u
    Rectangle { width: 3 * root.u; height: 7 * root.u; radius: width / 2; color: root.urgent; antialiasing: true }
    Rectangle { y: 8.4 * root.u; width: 3 * root.u; height: width; radius: width / 2; color: root.urgent; antialiasing: true }
  }
}
