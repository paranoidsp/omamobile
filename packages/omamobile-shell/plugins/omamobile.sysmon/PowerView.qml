// SPDX-License-Identifier: MIT
pragma ComponentBehavior: Bound
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "PowerModel.js" as Model
import "BatteryModel.js" as Battery
import "Readable.js" as Readable

// How many watts the phone took in the chosen stretch: idle and on average, then by state, day by day where there are several, and
// the best and worst hour. All of it measured by the battery's gauge. Only draws: Sysmon.qml runs the commands.
Column {
  id: view

  property var power: null                // PowerModel.over: the stretch
  property var names: null                // PowerModel.parse: which release ran on a day
  property real now: 0                    // when the timeline was read
  property color tintIdle
  property color tintAverage
  property int day: -1                    // the chosen day in the line; -1 is the newest
  readonly property color ink: Commons.Color.popups.text
  readonly property color faint: Util.alpha(ink, 0.62)
  readonly property var line: Model.line(power)

  onPowerChanged: if (day >= line.days.length) day = -1
  spacing: Style.spacing.lg

  Row {
    id: big
    objectName: "powerTop"
    width: parent.width
    spacing: Style.spacing.md
    readonly property var cells: Model.top(view.power)
    Repeater {
      model: 3
      delegate: Cell {
        required property int index
        cell: big.cells[index] || ["", "", ""]
        width: (big.width - Style.spacing.md * 2) / 3
        size: Math.round(Style.font.title * 1.5)
      }
    }
  }

  Row {
    id: small
    objectName: "powerStates"
    width: parent.width
    visible: cells.length > 0
    spacing: Style.spacing.md
    readonly property var cells: Model.states(view.power, Battery.span)
    Repeater {
      model: 3
      delegate: Cell {
        required property int index
        cell: small.cells[index] || ["", "", ""]
        width: (small.width - Style.spacing.md * 2) / 3
        size: Style.font.heading
      }
    }
  }

  // ---------- Day by day
  Item {
    id: chart
    objectName: "powerDays"
    width: parent.width
    height: Style.space(84)
    visible: view.line.days.length > 0
    readonly property real dot: Style.space(3)
    function px(x) { return dot * 2 + x * (width - dot * 4) }
    function py(y) { return height - 1 - y * (height - dot * 2) }

    Canvas {
      id: canvas
      anchors.fill: parent
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      Connections {
        target: view
        function onLineChanged() { canvas.requestPaint() }
        function onDayChanged() { canvas.requestPaint() }
        function onInkChanged() { canvas.requestPaint() }
        function onTintIdleChanged() { canvas.requestPaint() }
        function onTintAverageChanged() { canvas.requestPaint() }
      }
      onPaint: {
        var c = getContext("2d"), l = view.line
        c.reset()
        if (!l.days.length) return
        c.lineWidth = 1
        c.strokeStyle = Util.alpha(view.ink, 0.12)
        for (let y of [0, 0.5, 1]) { c.beginPath(); c.moveTo(0, chart.py(y)); c.lineTo(width, chart.py(y)); c.stroke() }
        if (view.day >= 0) {
          let x = chart.px((l.days[view.day].t0 - l.from) / (l.to - l.from))
          c.strokeStyle = Util.alpha(view.ink, 0.4)
          c.beginPath(); c.moveTo(x, 0); c.lineTo(x, height); c.stroke()
        }
        for (let [points, tint] of [[l.avg, view.tintAverage], [l.idle, view.tintIdle]]) {
          c.strokeStyle = tint
          c.fillStyle = tint
          c.lineWidth = 2
          c.beginPath()
          points.forEach(function(p, i) { if (i) c.lineTo(chart.px(p.x), chart.py(p.y)); else c.moveTo(chart.px(p.x), chart.py(p.y)) })
          c.stroke()
          points.forEach(function(p) { c.beginPath(); c.arc(chart.px(p.x), chart.py(p.y), chart.dot, 0, 2 * Math.PI); c.fill() })
        }
      }
    }
    Label { x: 2; y: 2; text: Model.watts(view.line.max, 1); color: view.faint; font.pixelSize: Readable.px(Style.font.caption) }
    MouseArea { anchors.fill: parent; onClicked: function(mouse) { view.day = Model.dayAt(view.line, mouse.x / width) } }
  }
  Item {
    width: parent.width
    height: dayLabel.implicitHeight
    visible: chart.visible
    Label {
      id: dayLabel
      objectName: "powerDay"
      width: parent.width - keys.width - Style.spacing.lg
      text: chart.visible ? Model.dayText(view.line, view.day, view.now, Battery.dayWord, view.names) : ""
      wrapMode: Text.Wrap
      font.pixelSize: Readable.px(Style.font.caption)
    }
    Row {
      id: keys
      anchors.right: parent.right
      spacing: Style.spacing.lg
      Repeater {
        model: [["Idle", view.tintIdle], ["Average", view.tintAverage]]
        delegate: Row {
          id: key
          required property var modelData
          spacing: Style.spacing.xs
          Rectangle { width: Style.space(9); height: width; anchors.verticalCenter: parent.verticalCenter; color: key.modelData[1] }
          Label { text: key.modelData[0]; font.pixelSize: Readable.px(Style.font.caption); opacity: 0.8 }
        }
      }
    }
  }

  Column {
    width: parent.width
    visible: facts.count > 0
    Repeater {
      id: facts
      model: Model.facts(view.power, view.now, Battery.dayWord, Battery.clock)
      delegate: Item {
        id: fact
        required property var modelData
        width: view.width
        height: Style.space(24)
        Label { anchors.left: parent.left; anchors.right: value.left; anchors.rightMargin: Style.spacing.lg; text: fact.modelData[0]; opacity: 0.75; elide: Text.ElideRight }
        Label { id: value; anchors.right: parent.right; text: fact.modelData[1] }
      }
    }
  }
  Label {
    width: parent.width
    wrapMode: Text.Wrap
    color: view.faint
    font.pixelSize: Readable.px(Style.font.caption)
    text: "Measured at the battery, not estimated. Time on the cable doesn't count."
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }
  component Cell: Column {
    id: box
    property var cell: ["", "", ""]
    property int size: Style.font.heading
    Label { width: parent.width; text: box.cell[0]; opacity: 0.8; font.pixelSize: Readable.px(Style.font.caption); elide: Text.ElideRight }
    Label { width: parent.width; text: box.cell[1]; font.pixelSize: box.size; font.bold: true; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
    Label { width: parent.width; text: box.cell[2]; color: view.faint; font.pixelSize: Readable.px(Style.font.caption); wrapMode: Text.Wrap }
  }
}
