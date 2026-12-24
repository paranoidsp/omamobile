// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import "Batteries.js" as Model

// A ring for the phone and for every Bluetooth battery near it. A device
// that went keeps its last value, faint and with its age, for a day.
Item {
  id: widget

  property var home: null
  property var entry: null
  property bool editing: false
  property bool shown: true

  readonly property var battery: UPower.displayDevice
  property var phone: battery && battery.isPresent
    ? { percent: battery.percentage * 100, charging: battery.state === UPowerDeviceState.Charging } : null
  readonly property var devices: home && home.batteries ? home.batteries.devices : []
  property real now: Date.now() / 1000
  readonly property var rings: Model.rings(phone, devices, now)
  readonly property var plan: Model.fit(rings.length, width, height, Style.space(58))
  readonly property color fg: home ? home.foreground : "white"
  readonly property color dim: home ? home.dimForeground : "white"

  // Ages move on when something changes or the page is looked at again.
  onShownChanged: now = Date.now() / 1000
  onDevicesChanged: now = Date.now() / 1000

  function open(ring) {
    Quickshell.execDetached(["omarchy-shell", "shell", "summon"].concat(ring && !ring.phone
      ? ["omamobile.quicksettings", "{\"page\":\"bluetooth\"}"] : ["omamobile.sysmon", "{\"tab\":\"battery\"}"]))
  }

  MouseArea { anchors.fill: parent; enabled: !widget.editing; onClicked: widget.open(null) }

  Text {
    anchors.centerIn: parent
    visible: widget.rings.length === 0
    textFormat: Text.PlainText
    text: "No battery found"
    color: widget.dim
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  Grid {
    anchors.centerIn: parent
    columns: widget.plan.columns

    Repeater {
      model: widget.rings.slice(0, widget.plan.shown)

      delegate: Item {
        id: cell
        required property var modelData
        readonly property color ink: modelData.low ? Commons.Color.urgent : modelData.old ? widget.dim : Commons.Color.accent
        readonly property real size: Math.min(width - Style.spacing.md, height - caption.implicitHeight - level.implicitHeight - Style.spacing.sm, Style.space(76))
        readonly property real line: Math.max(3, size * 0.1)
        width: widget.width / widget.plan.columns
        height: widget.height / widget.plan.rows

        Column {
          anchors.centerIn: parent
          opacity: cell.modelData.old ? 0.55 : 1

          Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: cell.size
            height: cell.size

            Shape {
              anchors.fill: parent
              ShapePath {
                strokeColor: Util.alpha(widget.fg, 0.2); strokeWidth: cell.line; fillColor: "transparent"
                PathAngleArc { centerX: cell.size / 2; centerY: cell.size / 2; radiusX: (cell.size - cell.line) / 2; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
              }
              ShapePath {
                strokeColor: cell.modelData.percent > 0 ? cell.ink : "transparent"; strokeWidth: cell.line; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: cell.size / 2; centerY: cell.size / 2; radiusX: (cell.size - cell.line) / 2; radiusY: radiusX; startAngle: -90; sweepAngle: 3.6 * cell.modelData.percent }
              }
            }
            Row {
              anchors.centerIn: parent
              Text {
                textFormat: Text.PlainText
                text: cell.modelData.icon
                color: widget.fg
                font.family: Style.font.family
                font.pixelSize: cell.size * (cell.modelData.mark ? 0.34 : 0.42)
              }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                textFormat: Text.PlainText
                text: cell.modelData.mark
                color: widget.fg
                font.family: Style.font.family
                font.pixelSize: cell.size * 0.2
                font.bold: true
              }
            }
          }
          Text {
            id: level
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(cell.modelData.percent) + "%" + (cell.modelData.charging ? " 󱐋" : "")
            color: cell.modelData.low ? Commons.Color.urgent : widget.fg
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Text {
            id: caption
            width: cell.width - Style.spacing.sm
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: cell.modelData.label
            color: widget.dim
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
        }
        MouseArea { anchors.fill: parent; enabled: !widget.editing; onClicked: widget.open(cell.modelData) }
      }
    }
  }
}
