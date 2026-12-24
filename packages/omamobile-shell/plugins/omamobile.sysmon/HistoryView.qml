// SPDX-License-Identifier: MIT
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "HistoryModel.js" as Model
import "BatteryModel.js" as Battery
import "Readable.js" as Readable

// The History tab: how long the screen was on, what the battery and the data went to, over a day, a week or a month, and
// which apps. A tap on a bar is that hour or day, a tap on an app is its own page. Only draws: Sysmon.qml runs the command.
Item {
  id: view

  property var history: null              // HistoryModel.parse
  property bool loading: false
  property string range: "day"
  signal rangeAsked(string range)
  signal topAsked()                       // another page: from its top

  property string metric: "screen"
  property int slot: -1                   // the chosen bar; -1 is all of them
  property string appId: ""               // the app whose page is open

  readonly property int touchSize: Math.max(48, Style.space(48))
  readonly property color ink: Commons.Color.popups.text
  readonly property color faint: Util.alpha(ink, 0.62)
  readonly property color tint: Commons.Color.accent
  readonly property color tint2: Commons.Color.warning || Util.alpha(ink, 0.6)
  readonly property bool hasData: history !== null && history.since !== null
  readonly property int at: hasData && slot < history.slots.length ? slot : -1
  readonly property var people: hasData ? Model.people(history, name) : []
  readonly property var app: appId === "" ? null : people.find(function(p) { return p.id === view.appId }) || null
  readonly property var rows: hasData && !app ? Model.rows(people, metric, at, history) : []

  readonly property real contentHeight: page.height

  function name(id) { return Battery.appName(id, lookup) }
  function lookup(id) {
    var e = DesktopEntries.byId(id)
    if (!e && typeof DesktopEntries.heuristicLookup === "function") e = DesktopEntries.heuristicLookup(id)
    return e && e.name ? String(e.name) : ""
  }
  function fresh() { slot = -1; appId = "" }
  function openApp(id) { appId = id; topAsked() }

  Column {
    id: page
    width: parent.width
    spacing: Style.spacing.xl

    // ---------- Whose page this is
    Row {
      objectName: "historyApp"
      visible: view.app !== null
      width: parent.width
      spacing: Style.spacing.xl
      Choice { objectName: "historyBack"; width: Style.space(110); label: "\u2039 All apps"; onTapped: view.openApp("") }
      Label {
        width: parent.width - Style.space(110) - parent.spacing
        height: view.touchSize
        verticalAlignment: Text.AlignVCenter
        text: view.app ? view.app.name : ""
        font.pixelSize: Style.font.title
        font.bold: true
        elide: Text.ElideRight
      }
    }

    Row {
      width: parent.width
      spacing: Style.spacing.md
      Repeater {
        model: Model.RANGES
        delegate: Choice {
          required property var modelData
          objectName: "history-" + modelData[0]
          width: (page.width - Style.spacing.md * 2) / 3
          label: modelData[1]
          primary: view.range === modelData[0]
          onTapped: if (view.range !== modelData[0]) { view.slot = -1; view.rangeAsked(modelData[0]) }
        }
      }
    }

    Label {
      objectName: "historyEmpty"
      width: parent.width
      visible: !view.hasData
      topPadding: Style.space(60)
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      color: view.faint
      text: view.loading ? "Reading the history..." : view.history ? "Nothing recorded yet. It starts about five minutes after the phone is first used."
        : "The history isn't available. It needs the package omamobile-battery-stats 0.5 or newer."
    }

    // ---------- What is counted. On an app's page all of them stand below each other instead.
    Row {
      width: parent.width
      visible: view.hasData && !view.app
      spacing: Style.spacing.md
      Repeater {
        model: Model.METRICS
        delegate: Choice {
          required property var modelData
          objectName: "metric-" + modelData[0]
          width: (page.width - Style.spacing.md * (Model.METRICS.length - 1)) / Model.METRICS.length
          label: modelData[1]
          primary: view.metric === modelData[0]
          onTapped: view.metric = modelData[0]
        }
      }
    }

    Repeater {
      model: !view.hasData ? [] : view.app ? Model.METRICS : Model.METRICS.filter(function(m) { return m[0] === view.metric })
      delegate: Chart {
        required property var modelData
        width: page.width
        metric: modelData[0]
        title: view.app ? modelData[2] : ""
        by: view.app ? view.app.by : null
        visible: !view.app || Model.value(view.app.by, metric, -1) > 0
      }
    }

    // ---------- One app
    Column {
      width: parent.width
      visible: view.app !== null
      Repeater {
        model: view.app ? Model.facts(view.app, view.at, view.history) : []
        delegate: Fact { required property var modelData; width: page.width; name: modelData[0]; value: modelData[1] }
      }
    }
    Column {
      width: parent.width
      visible: view.app !== null && view.app.parts !== undefined
      Label { text: "Its parts, by battery"; font.bold: true; bottomPadding: Style.spacing.md }
      Repeater {
        model: parent.visible ? Model.rows(view.app.parts, "battery", view.at, view.history).slice(0, 12) : []
        delegate: Fact { required property var modelData; width: page.width; name: modelData.name; value: modelData.text }
      }
    }

    // ---------- The apps
    Column {
      width: parent.width
      visible: view.hasData && !view.app
      Repeater {
        model: view.rows.slice(0, 12)
        delegate: Item {
          id: row
          required property var modelData
          objectName: "app-" + modelData.id
          width: page.width
          height: view.touchSize
          Rectangle { anchors.fill: parent; radius: Style.cornerRadius; color: rowTouch.pressed ? Style.pressedFillFor(view.ink, view.tint) : "transparent" }
          Label {
            id: rowName
            anchors { left: parent.left; right: rowValue.left; rightMargin: Style.spacing.lg }
            y: (parent.height - height - meter.height - Style.spacing.md) / 2
            text: row.modelData.name
            elide: Text.ElideRight
          }
          Label { id: rowValue; anchors { right: arrow.left; rightMargin: Style.spacing.md; baseline: rowName.baseline } text: row.modelData.text; font.bold: true }
          Label { id: arrow; anchors { right: parent.right; baseline: rowName.baseline } text: "\u203a"; color: view.faint }
          Rectangle {
            id: meter
            anchors { top: rowName.bottom; topMargin: Style.spacing.md }
            width: parent.width
            height: Style.space(4)
            color: Util.alpha(view.ink, 0.06)
            Rectangle { height: parent.height; width: Math.max(2, parent.width * row.modelData.value / view.rows[0].value); color: row.modelData.id === "system" ? view.faint : view.tint }
          }
          MouseArea { id: rowTouch; anchors.fill: parent; onClicked: view.openApp(row.modelData.id) }
        }
      }
    }
    Label {
      objectName: "historyNote"
      width: parent.width
      visible: view.hasData && !view.app
      wrapMode: Text.Wrap
      color: view.faint
      font.pixelSize: Readable.px(Style.font.caption)
      text: visible ? Model.note(view.history, view.metric, view.rows) : ""
    }

    // ---------- The phone itself
    Column {
      objectName: "historyPhone"
      width: parent.width
      visible: view.hasData && !view.app
      Label { text: "The phone" + (view.at >= 0 ? ", " + Model.slotName(view.history, view.at) : ""); font.bold: true; bottomPadding: Style.spacing.md }
      Repeater {
        model: view.hasData ? Model.phone(view.history, view.at, Battery.wakeName) : []
        delegate: Fact { required property var modelData; width: page.width; name: modelData[0]; value: modelData[1] }
      }
    }
    Item { width: 1; height: Style.spacing.xl }
  }

  // ---------------------------------------------------------------- pieces

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Fact: Item {
    id: fact
    property string name: ""
    property string value: ""
    height: Style.space(28)
    Label { anchors { left: parent.left; right: factValue.left; rightMargin: Style.spacing.lg } text: fact.name; opacity: 0.75; elide: Text.ElideRight }
    Label { id: factValue; anchors.right: parent.right; text: fact.value }
  }

  component Key: Row {
    id: key
    property string text: ""
    property color tint
    spacing: Style.spacing.md
    Rectangle { width: Style.space(9); height: width; anchors.verticalCenter: parent.verticalCenter; color: key.tint }
    Label { text: key.text; font.pixelSize: Readable.px(Style.font.caption); opacity: 0.8 }
  }

  // The number, and a bar for every hour or day.
  component Chart: Column {
    id: chart
    property string metric: "screen"
    property string title: ""
    property var by: null
    readonly property var headline: Model.head(view.history, metric, view.at, by)
    readonly property var data_: Model.bars(view.history, metric, by)
    spacing: Style.spacing.md
    Label { visible: chart.title !== ""; text: chart.title; font.bold: true; color: view.faint }
    Row {
      width: parent.width
      spacing: Style.spacing.lg
      Label { id: big; objectName: "big-" + chart.metric; text: chart.headline.big; font.pixelSize: Math.round(Style.font.title * (chart.title === "" ? 2 : 1.4)); font.bold: true }
      Label { anchors.baseline: big.baseline; width: parent.width - big.width - parent.spacing; text: chart.headline.sub; color: view.faint; elide: Text.ElideRight }
    }
    Item {
      id: plot
      objectName: "bars-" + chart.metric
      width: parent.width
      height: Style.space(chart.title === "" ? 130 : 72)
      readonly property int n: chart.data_.list.length
      readonly property real unit: chart.data_.max > 0 ? (height - 3) / chart.data_.max : 0
      Repeater {
        model: plot.n
        delegate: Item {
          id: bar
          required property int index
          readonly property var step: chart.data_.list[index] || ({ a: 0, b: 0, seen: false })
          x: index * plot.width / plot.n
          width: plot.width / plot.n - (plot.n > 10 ? 2 : Style.space(8))
          height: plot.height
          opacity: view.at < 0 || view.at === index ? 1 : 0.35
          Rectangle { id: base; anchors.bottom: parent.bottom; width: parent.width; height: 1; visible: bar.step.seen; color: Util.alpha(view.ink, 0.3) }
          Rectangle { id: low; anchors { bottom: base.top; bottomMargin: 1 } width: parent.width; height: bar.step.a > 0 ? Math.max(1, bar.step.a * plot.unit) : 0; color: view.tint }
          Rectangle { anchors.bottom: low.top; width: parent.width; height: bar.step.b > 0 ? Math.max(1, bar.step.b * plot.unit) : 0; color: view.tint2 }
        }
      }
      MouseArea {
        anchors.fill: parent
        onClicked: function(mouse) {
          var i = Math.max(0, Math.min(plot.n - 1, Math.floor(mouse.x * plot.n / plot.width)))
          view.slot = view.slot === i || !chart.data_.list[i].seen ? -1 : i
        }
      }
    }
    Item {
      width: parent.width
      height: Style.space(16)
      Repeater {
        model: plot.n
        delegate: Label {
          required property int index
          readonly property real mid: (index + 0.5) * plot.width / plot.n
          text: Model.tick(view.history, index)
          visible: text !== ""
          x: Math.max(0, Math.min(plot.width - width, mid - width / 2))
          color: view.at === index ? view.ink : view.faint
          font.pixelSize: Readable.px(Style.font.caption)
        }
      }
    }
    Row {
      visible: chart.metric === "data"
      spacing: Style.spacing.xl
      Key { text: "Wi-Fi"; tint: view.tint }
      Key { text: "Mobile data"; tint: view.tint2 }
    }
  }

  component Choice: Rectangle {
    id: choice
    property string label: ""
    property bool primary: false
    signal tapped()
    height: Math.max(48, Style.space(48))
    radius: Style.cornerRadius
    color: choiceTouch.pressed ? Style.pressedFillFor(Commons.Color.popups.text, Commons.Color.accent)
      : choice.primary ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha) : Style.normalFillFor(Commons.Color.popups.text, Commons.Color.accent)
    Label {
      anchors.centerIn: parent
      width: parent.width - Style.spacing.md * 2
      horizontalAlignment: Text.AlignHCenter
      text: choice.label
      color: choice.primary ? Commons.Color.accent : Commons.Color.popups.text
      font.pixelSize: Style.font.subtitle
      font.bold: true
      elide: Text.ElideRight
    }
    MouseArea { id: choiceTouch; anchors.fill: parent; onClicked: choice.tapped() }
  }
}
