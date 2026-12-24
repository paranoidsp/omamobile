// SPDX-License-Identifier: MIT
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "BatteryModel.js" as Model
import "Readable.js" as Readable

// The Battery tab: the level over a day or a week with charging, screen and
// sleep under it, how fast it drained, and what used the power in whatever
// stretch is chosen on the graph. A tap chooses from one plug or unplug to the
// next, a sideways drag chooses freely, and the two handles adjust it; up and
// down still scrolls the page. Only draws: Sysmon.qml runs the commands.
//
// The graph is one Canvas, painted when the data or its size changes. Choosing
// a stretch only moves rectangles over it, so it follows the finger.
Item {
  id: view

  // The timeline (BatteryModel.parse), the live battery sample, and whether the first answer is still out.
  property var timeline: null
  property var live: null
  property var power: null                // PowerModel.parse; null: battery stats before 0.6
  property bool loading: false
  property string range: "day"
  signal rangeAsked(string range)
  signal limitAsked()

  property string list: "parts"
  property string openRow: ""
  // The chosen stretch; 0 0 is everything shown.
  property real selFrom: 0
  property real selTo: 0
  readonly property bool chosen: selTo > selFrom

  // Rows and switches are a little lower here than elsewhere (56), so the graph and the first sources share one screen.
  readonly property int touchSize: Math.max(48, Style.space(48))
  readonly property color ink: Commons.Color.popups.text
  readonly property color faint: Util.alpha(ink, 0.62)
  readonly property var now: Model.nowView(timeline, live)
  readonly property var stretch: timeline ? Model.summary(timeline, chosen ? selFrom : timeline.from, chosen ? selTo : timeline.to, view.lookup) : null
  // Data use and wake-ups per app, worked out only while one of the two is shown.
  readonly property var use: timeline && (list === "data" || list === "wakes")
    ? Model.perApp(timeline, chosen ? selFrom : timeline.from, chosen ? selTo : timeline.to, view.lookup) : null
  readonly property var versus: Model.compare(timeline, stretch)
  readonly property bool hasData: timeline !== null && timeline.buckets.length > 0
  readonly property alias contentHeight: page.height

  onTimelineChanged: {
    // The window moved on: keep the choice while it is still on the graph.
    if (chosen && timeline && (selTo <= timeline.from || selFrom < timeline.from)) clearChoice()
  }

  function clearChoice() { selFrom = 0; selTo = 0; openRow = "" }
  function choose(s) {
    if (!s || !(s.to > s.from)) return
    if (s.from !== selFrom) selFrom = s.from
    if (s.to !== selTo) selTo = s.to
  }
  function lookup(id) {
    var e = DesktopEntries.byId(id)
    if (!e && typeof DesktopEntries.heuristicLookup === "function") e = DesktopEntries.heuristicLookup(id)
    return e && e.name ? String(e.name) : ""
  }

  // ---------------------------------------------------------------- colours
  // The theme's own hues, which the shell's palette only has a few of. Each
  // part keeps its colour whatever its rank; its name is always beside it.
  property var hues: ({})
  readonly property color cScreen: hue("yellow", Commons.Color.warning || Commons.Color.accent)   // older shells have no warning
  readonly property color cCpu: hue("accent", Commons.Color.accent)
  readonly property color cGpu: hue("magenta", Commons.Color.accent)
  readonly property color cRadio: hue("cyan", Commons.Color.accent)
  readonly property color cOther: Util.alpha(ink, 0.5)
  readonly property color cCharge: hue("green", Commons.Color.accent)
  readonly property color cSleep: Util.alpha(ink, 0.35)

  function hue(name, fallback) { return hues[name] ? hues[name] : fallback }
  function toneColor(tone) {
    return tone === "screen" ? cScreen : tone === "cpu" ? cCpu : tone === "gpu" ? cGpu : tone === "radio" ? cRadio
      : tone === "none" ? Util.alpha(ink, 0.16) : cOther
  }

  function readTheme() { themeFile.reload() }

  FileView {
    id: themeFile
    path: Commons.Color.currentThemePath + "/colors.toml"
    printErrors: false
    onLoaded: {
      var out = {}, m, re = /^\s*([a-z_]+)\s*=\s*"(#[0-9a-fA-F]{6})"/gm, text = themeFile.text()
      while ((m = re.exec(text)) !== null) out[m[1]] = m[2]
      view.hues = out
      graph.requestPaint()
    }
  }

  // ---------------------------------------------------------------- page

  Column {
    id: page
    width: parent.width
    spacing: Style.spacing.xl

    // ---------- Now
    Item {
      objectName: "batteryNow"
      width: parent.width
      height: Math.max(levelText.implicitHeight, nowText.implicitHeight)
      visible: view.now.level !== null

      Label {
        id: levelText
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: view.now.level === null ? "" : Math.round(view.now.level) + "%"
        font.pixelSize: Math.round(Style.font.title * 3.2)
        font.bold: true
        color: view.now.charging ? view.cCharge : view.now.level <= 15 ? Commons.Color.urgent : view.ink
      }
      Column {
        id: nowText
        anchors.left: levelText.right
        anchors.leftMargin: Style.spacing.huge
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xxs
        Label { width: parent.width; text: view.now.big; font.pixelSize: Math.round(Style.font.heading * 1.25); fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.font.body; font.bold: true; elide: Text.ElideRight }
        Label { width: parent.width; text: view.now.sub; color: view.faint; wrapMode: Text.Wrap }
        Label { width: parent.width; text: view.now.facts.join("  \u00b7  "); color: view.faint; elide: Text.ElideRight }
      }
    }

    // ---------- Watts
    PowerView {
      objectName: "power"
      width: parent.width
      visible: view.power !== null
      power: view.power
      live: view.live
      tintIdle: view.cCpu
      tintAverage: view.cScreen
    }

    // ---------- A day, a week, a month or a year
    Row {
      width: parent.width
      spacing: Style.spacing.md
      Repeater {
        model: [["day", "24 hours"], ["week", "7 days"], ["month", "30 days"], ["year", "1 year"]]
        delegate: Choice {
          required property var modelData
          objectName: "range-" + modelData[0]
          width: (page.width - Style.spacing.md * 3) / 4
          label: modelData[1]
          primary: view.range === modelData[0]
          onTapped: if (view.range !== modelData[0]) { view.clearChoice(); view.rangeAsked(modelData[0]) }
        }
      }
    }

    // ---------- Nothing to draw yet
    Label {
      objectName: "batteryEmpty"
      width: parent.width
      visible: !view.hasData
      topPadding: Style.space(60)
      bottomPadding: Style.space(60)
      verticalAlignment: Text.AlignVCenter
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      color: view.faint
      text: view.loading ? "Reading the history..."
        : view.timeline ? "Nothing recorded yet. The graph starts about five minutes after the phone is first used."
        : "The battery history isn't available. It needs the package omamobile-battery-stats 0.2 or newer."
    }

    // ---------- The graph
    Item {
      id: plot
      objectName: "batteryGraph"
      width: parent.width
      visible: view.hasData
      height: visible ? levelH + gap + bandsH + gap + drainH + axisH : 0

      readonly property real gap: Style.space(8)
      readonly property real levelH: Style.space(150)
      readonly property real bandH: Style.space(7)
      readonly property real bandsH: bandH * 3 + Style.space(3) * 2
      readonly property real drainH: Style.space(48)
      readonly property real axisH: Style.space(18)
      readonly property real floorY: levelH + gap + bandsH + gap + drainH

      Canvas {
        id: graph
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()
        Connections {
          target: view
          function onTimelineChanged() { graph.requestPaint() }
          function onInkChanged() { graph.requestPaint() }
        }

        onPaint: {
          var c = getContext("2d"), t = view.timeline, w = width, i, k
          c.reset()
          if (!t || !view.hasData) return
          var x = function(time) { return Model.xOf(t, time, w) }
          var y = function(v) { return 1 + (plot.levelH - 2) * (1 - v / 100) }

          // grid: three quiet lines and the hours
          c.lineWidth = 1
          c.strokeStyle = Util.alpha(view.ink, 0.12)
          for (i = 0; i <= 100; i += 50) { c.beginPath(); c.moveTo(0, y(i)); c.lineTo(w, y(i)); c.stroke() }
          var tk = Model.ticks(t)
          c.strokeStyle = Util.alpha(view.ink, 0.08)
          for (i = 0; i < tk.length; i++) { c.beginPath(); c.moveTo(x(tk[i].t), 0); c.lineTo(x(tk[i].t), plot.floorY); c.stroke() }

          // the level: a filled area, green where it charged
          var runs = Model.levelRuns(t).map(function(p) { return Model.thinned(p, (t.to - t.from) / Math.max(1, w)) })
          var area = function(tint, from, to) {
            var fill = c.createLinearGradient(0, 0, 0, plot.levelH)
            fill.addColorStop(0, Util.alpha(tint, 0.42))
            fill.addColorStop(1, Util.alpha(tint, 0.06))
            for (let r = 0; r < runs.length; r++) {
              // only the points in reach: a month has thousands, and dozens of charges
              let p = from === undefined ? runs[r] : Model.pointsIn(runs[r], from, to)
              if (p.length < 2) continue
              c.beginPath()
              c.moveTo(x(p[0][0]), plot.levelH)
              for (k = 0; k < p.length; k++) c.lineTo(x(p[k][0]), y(p[k][1]))
              c.lineTo(x(p[p.length - 1][0]), plot.levelH)
              c.closePath()
              c.fillStyle = fill
              c.fill()
              c.beginPath()
              for (k = 0; k < p.length; k++) { if (k) c.lineTo(x(p[k][0]), y(p[k][1])); else c.moveTo(x(p[k][0]), y(p[k][1])) }
              c.strokeStyle = tint
              c.lineWidth = 2
              c.lineJoin = "round"
              c.stroke()
            }
          }
          var months = Model.longRange(t), ch = months ? [] : t.bands.charge
          if (months) {
            // each day from its lowest to its highest, and the average as the line; a day without a record leaves a gap
            let dr = Model.dayRanges(t), wide = Math.max(1, x(t.from + 86400) - x(t.from))
            c.fillStyle = Util.alpha(view.cCpu, 0.3)
            for (i = 0; i < dr.length; i++) c.fillRect(x(dr[i][0]) - wide / 2, y(dr[i][2]), wide, Math.max(1, y(dr[i][1]) - y(dr[i][2])))
            c.beginPath()
            for (i = 0; i < dr.length; i++) {
              if (i && dr[i][4] - dr[i - 1][4] === 1) c.lineTo(x(dr[i][0]), y(dr[i][3])); else c.moveTo(x(dr[i][0]), y(dr[i][3]))
            }
            c.strokeStyle = view.cCpu
            c.lineWidth = 2
            c.stroke()
          } else {
            area(view.cCpu)
          }
          for (i = 0; i < ch.length; i++) {
            let a = x(ch[i][0]), b = x(ch[i][1])
            if (b - a < 0.5) continue
            c.save()
            c.beginPath(); c.rect(a, 0, b - a, plot.levelH); c.clip()
            c.clearRect(a, 0, b - a, plot.levelH)
            area(view.cCharge, ch[i][0], ch[i][1])
            c.restore()
          }

          // where charging stops
          if (view.now.limit) {
            c.strokeStyle = view.cCharge
            c.lineWidth = 1
            for (i = 0; i < w; i += 9) { c.beginPath(); c.moveTo(i, y(view.now.limit)); c.lineTo(Math.min(w, i + 5), y(view.now.limit)); c.stroke() }
          }

          // the three bands
          var top = plot.levelH + plot.gap, step = plot.bandH + Style.space(3)
          var band = function(row, list, tint) {
            c.fillStyle = Util.alpha(view.ink, 0.06)
            c.fillRect(0, top + row * step, w, plot.bandH)
            c.fillStyle = tint
            for (let n = 0; n < list.length; n++) {
              let p0 = x(list[n][0]), p1 = x(list[n][1])
              if (p1 > 0 && p1 > p0) c.fillRect(p0, top + row * step, Math.max(1, p1 - p0), plot.bandH)
            }
          }
          band(0, t.bands.screen, view.cScreen)
          band(1, t.bands.sleep, view.cSleep)
          band(2, t.bands.charge, view.cCharge)

          // how fast it drained: the explained part solid, the rest pale
          var bars = Model.bars(t), base = plot.floorY
          for (i = 0; i < bars.list.length; i++) {
            let q = bars.list[i], x0 = x(q.t0), bw = Math.max(1, x(q.t1) - x0 - (x(q.t1) - x0 > 4 ? 1 : 0))
            let h = plot.drainH * q.rate / bars.max, e = plot.drainH * q.known / bars.max
            c.fillStyle = Util.alpha(view.ink, 0.22)
            c.fillRect(x0, base - h, bw, h)
            c.fillStyle = view.cCpu
            c.fillRect(x0, base - e, bw, e)
          }
          c.strokeStyle = Util.alpha(view.ink, 0.25)
          c.lineWidth = 1
          c.beginPath(); c.moveTo(0, base); c.lineTo(w, base); c.stroke()
        }
      }

      // Scale and hours, as text items so they stay crisp and themed.
      Label { x: 2; y: 2; text: "100%"; color: view.faint; font.pixelSize: Readable.px(Style.font.caption) }
      Label {
        objectName: "limitLabel"
        visible: view.now.limit > 0
        anchors.right: parent.right
        y: plot.levelH * (1 - view.now.limit / 100) + 2
        text: "Charge limit " + view.now.limit + "%"
        color: view.faint
        font.pixelSize: Readable.px(Style.font.caption)
        // it lies over the line and the level
        Rectangle { anchors.fill: parent; z: -1; color: Util.alpha(Commons.Color.popups.background, 0.75) }
      }
      Label { x: 2; y: plot.levelH / 2 + 2; text: "50%"; color: view.faint; font.pixelSize: Readable.px(Style.font.caption) }
      Label {
        x: 2; y: plot.floorY - plot.drainH
        text: view.hasData ? Math.round(Model.bars(view.timeline).max) + "% an hour" : ""
        color: view.faint; font.pixelSize: Readable.px(Style.font.caption)
      }
      Repeater {
        model: view.hasData ? Model.ticks(view.timeline) : []
        delegate: Label {
          required property var modelData
          x: Math.max(0, Math.min(plot.width - width, Model.xOf(view.timeline, modelData.t, plot.width) - (view.range === "day" ? width / 2 : -4)))
          y: plot.floorY + Style.space(4)
          text: modelData.text
          color: view.faint
          font.pixelSize: Readable.px(Style.font.caption)
        }
      }

      // What isn't chosen goes dim; the choice keeps its colours.
      readonly property real x0: view.chosen && view.timeline ? Model.xOf(view.timeline, view.selFrom, width) : 0
      readonly property real x1: view.chosen && view.timeline ? Model.xOf(view.timeline, view.selTo, width) : width
      Rectangle { visible: view.chosen; width: plot.x0; height: plot.floorY; color: Util.alpha(Commons.Color.popups.background, 0.72) }
      Rectangle { visible: view.chosen; x: plot.x1; width: plot.width - plot.x1; height: plot.floorY; color: Util.alpha(Commons.Color.popups.background, 0.72) }
      Handle { objectName: "handleFrom"; visible: view.chosen; x: plot.x0 - width / 2; height: plot.floorY; knobY: plot.levelH / 2; tint: view.ink }
      Handle { objectName: "handleTo"; visible: view.chosen; x: plot.x1 - width / 2; height: plot.floorY; knobY: plot.levelH / 2; tint: view.ink }

      MouseArea {
        id: touch
        objectName: "graphTouch"
        anchors.fill: parent
        anchors.bottomMargin: plot.axisH
        property real pressX: 0
        property real pressY: 0
        property string mode: ""         // "" (not decided) | "new" | "from" | "to" | "scroll"
        readonly property real grip: Style.space(26)
        readonly property real slack: Style.space(8)

        // The first few pixels decide: sideways is the graph's, and stays so; up or down is the page's scroll,
        // wherever it started, the handles included.
        onPressed: function(mouse) { pressX = mouse.x; pressY = mouse.y; mode = ""; preventStealing = false }
        onPositionChanged: function(mouse) {
          if (mode === "scroll") return
          if (mode === "") {
            let dx = Math.abs(mouse.x - pressX), dy = Math.abs(mouse.y - pressY)
            if (Math.max(dx, dy) < slack) return
            if (dx <= dy) { mode = "scroll"; return }
            let d0 = Math.abs(pressX - plot.x0), d1 = Math.abs(pressX - plot.x1)
            mode = view.chosen && Math.min(d0, d1) <= grip ? (d0 < d1 ? "from" : "to") : "new"
            preventStealing = true
          }
          var at = Model.timeAt(view.timeline, mouse.x, plot.width)
          if (mode === "new") view.choose(Model.snap(view.timeline, Model.timeAt(view.timeline, pressX, plot.width), at))
          else if (mode === "from") view.choose(Model.snap(view.timeline, Math.min(at, view.selTo - 60), view.selTo - 1))
          else view.choose(Model.snap(view.timeline, view.selFrom + 1, Math.max(at, view.selFrom + 60)))
        }
        onReleased: preventStealing = false
        onCanceled: { preventStealing = false; mode = "scroll" }
        onClicked: function(mouse) {
          if (mode !== "") return
          var at = Model.timeAt(view.timeline, mouse.x, plot.width), s = Model.stretchAt(view.timeline, at)
          // a tap on what is chosen goes back to everything, and so does one that would choose everything
          if (view.chosen && at >= view.selFrom && at <= view.selTo) view.clearChoice()
          else if (s && s.from <= view.timeline.from && s.to >= view.timeline.to) view.clearChoice()
          else view.choose(s)
        }
      }
    }

    // ---------- What the colours are
    Flow {
      width: parent.width
      visible: view.hasData
      spacing: Style.spacing.huge
      Key { text: "Screen on"; tint: view.cScreen }
      Key { text: "Asleep"; tint: view.cSleep }
      Key { text: "Charging"; tint: view.cCharge }
      Key { text: "Drain"; tint: view.cCpu }
      Key { text: "Not explained"; tint: Util.alpha(view.ink, 0.22) }
    }

    // ---------- The stretch
    Column {
      width: parent.width
      visible: view.hasData
      spacing: Style.spacing.lg

      Item {
        width: parent.width
        height: view.touchSize
        Column {
          anchors.left: parent.left
          anchors.right: clearButton.visible ? clearButton.left : parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xxs
          Label {
            objectName: "stretchTitle"
            width: parent.width
            text: !view.timeline ? "" : view.chosen ? Model.rangeText(view.selFrom, view.selTo, view.timeline.to)
              : Model.RANGES[view.range].title
            font.pixelSize: Style.font.heading
            font.bold: true
            elide: Text.ElideRight
          }
          Label {
            width: parent.width
            color: view.faint
            text: view.chosen ? (view.stretch && view.stretch.levelFrom !== null
              ? "From " + Math.round(view.stretch.levelFrom) + "% to " + Math.round(view.stretch.levelTo) + "%" : "")
              : "Tap or drag on the graph to choose a stretch"
            elide: Text.ElideRight
          }
        }
        Choice {
          id: clearButton
          objectName: "clearChoice"
          visible: view.chosen
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(92)
          label: "Show all"
          onTapped: view.clearChoice()
        }
      }

      Row {
        id: tiles
        width: parent.width
        spacing: Style.spacing.md
        readonly property var cells: !view.stretch ? [] : [
          view.stretch.batS >= view.stretch.chargeS || view.stretch.used >= 1 ? ["Used", Model.lost(view.stretch.used)]
            : ["Charged", "+" + Math.round(view.stretch.gained) + "%"],
          ["An hour", view.stretch.rate === null ? "-" : view.stretch.rate.toFixed(view.stretch.rate < 9.5 ? 1 : 0) + "%"],
          ["Screen on", Model.span(view.stretch.onS)],
          ["Asleep", Model.span(view.stretch.sleepS)]
        ]
        Repeater {
          model: 4
          delegate: Column {
            id: tile
            required property int index
            readonly property var cell: tiles.cells[index] || ["", ""]
            width: (tiles.width - Style.spacing.md * 3) / 4
            spacing: Style.spacing.xxs
            Label { width: parent.width; text: tile.cell[1]; font.pixelSize: Style.font.heading; font.bold: true; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
            Label { width: parent.width; text: tile.cell[0]; color: view.faint; font.pixelSize: Readable.px(Style.font.caption); elide: Text.ElideRight }
          }
        }
      }

      Label {
        objectName: "versus"
        width: parent.width
        visible: text !== ""
        text: view.versus ? view.versus.text : ""
        color: view.faint
        wrapMode: Text.Wrap
      }

      // One bar: everything the battery lost, by part.
      Row {
        id: stack
        objectName: "stack"
        width: parent.width
        height: Style.space(16)
        visible: view.stretch !== null && view.stretch.used >= 0.5
        spacing: 2
        readonly property var shown: view.stretch ? view.stretch.parts.filter(function(p) { return p.share >= 1.5 }) : []
        readonly property real total: shown.reduce(function(n, p) { return n + p.share }, 0)
        Repeater {
          model: stack.shown.length
          delegate: Rectangle {
            required property int index
            readonly property var part: stack.shown[index] || ({ share: 0, tone: "none" })
            height: stack.height
            width: stack.total > 0 ? (stack.width - 2 * (stack.shown.length - 1)) * part.share / stack.total : 0
            color: view.toneColor(part.tone)
          }
        }
      }
    }

    // ---------- What used it
    Row {
      id: lists
      width: parent.width
      visible: view.hasData
      spacing: Style.spacing.md
      Repeater {
        model: [["parts", "Parts"], ["apps", "Apps"], ["data", "Data"], ["wakes", "Wake-ups"]]
        delegate: Choice {
          required property var modelData
          objectName: "list-" + modelData[0]
          width: (page.width - Style.spacing.md * 3) / 4
          label: modelData[1]
          primary: view.list === modelData[0]
          onTapped: { view.list = modelData[0]; view.openRow = "" }
        }
      }
    }

    // Data: what left the phone in all. Then, for both, what there is to know about the measuring.
    Label {
      objectName: "useTotal"
      width: parent.width
      visible: view.hasData && text !== ""
      wrapMode: Text.Wrap
      font.bold: true
      text: !view.use ? "" : view.list === "wakes" ? (view.use.wake.rows.length ? "Woke the processor with the screen off" : "")
        : view.use.data.rows.length ? "Wi-Fi " + Model.bytes(view.use.data.wifi * 1000) + "  \u00b7  Mobile " + Model.bytes(view.use.data.cell * 1000) : ""
    }
    Label {
      objectName: "useNote"
      width: parent.width
      visible: view.hasData && text !== ""
      wrapMode: Text.Wrap
      color: view.faint
      text: !view.use ? "" : view.list === "data" ? view.use.data.note : view.use.wake.note
    }

    Column {
      width: parent.width
      visible: view.hasData && rowsColumn.rows.length > 0
      spacing: 0
      id: rowsColumn

      readonly property var rows: !view.stretch ? [] : view.list === "parts" ? view.stretch.parts
        : view.list === "apps" ? view.stretch.apps.filter(function(a) { return a.share >= 0.05 || a.cpuS >= 60 }).slice(0, 14)
        : !view.use ? [] : (view.list === "data" ? view.use.data : view.use.wake).rows.slice(0, 14)

      // Rows are kept and refilled, not rebuilt: a drag on the graph changes them many times a second.
      Repeater {
        model: rowsColumn.rows.length
        delegate: Column {
          id: row
          required property int index
          readonly property var item: rowsColumn.rows[index] || ({})
          readonly property string key: view.list + ":" + (item.id || item.name || "")
          readonly property bool open: view.openRow === key
          width: rowsColumn.width
          objectName: "row-" + (item.id || item.name || "")

          Item {
            width: parent.width
            height: view.touchSize
            Rectangle {
              anchors.fill: parent
              radius: Style.cornerRadius
              color: rowTouch.pressed ? Style.pressedFillFor(view.ink, Commons.Color.accent) : "transparent"
            }
            Label {
              id: nameText
              anchors.left: parent.left
              width: Math.min(implicitWidth, valueText.x - Style.spacing.lg)
              y: (parent.height - height - meter.height - Style.spacing.md) / 2
              text: row.item.name || ""
              elide: Text.ElideRight
            }
            Label {
              objectName: "basis"
              anchors.left: nameText.right
              anchors.leftMargin: Style.spacing.lg
              anchors.right: valueText.left
              anchors.rightMargin: Style.spacing.lg
              anchors.baseline: nameText.baseline
              visible: view.list === "parts" && text !== ""
              text: row.item.basis || ""
              color: view.faint
              font.pixelSize: Readable.px(Style.font.caption)
              elide: Text.ElideRight
            }
            Label {
              id: valueText
              anchors.right: chevron.left
              anchors.rightMargin: Style.spacing.md
              anchors.baseline: nameText.baseline
              font.bold: true
              text: view.list === "wakes" ? Model.times(row.item.size || 0) : view.list === "data" ? Model.bytes(row.item.size * 1000) : Model.pct(row.item.share)
            }
            Label {
              id: chevron
              anchors.right: parent.right
              anchors.baseline: nameText.baseline
              width: Style.space(16)
              horizontalAlignment: Text.AlignRight
              text: row.open ? "\u2212" : "+"
              color: view.faint
            }
            Rectangle {
              id: meter
              anchors.top: nameText.bottom
              anchors.topMargin: Style.spacing.md
              width: parent.width
              height: Style.space(4)
              color: Util.alpha(view.ink, 0.06)
              Rectangle {
                height: parent.height
                width: {
                  var top = rowsColumn.rows.reduce(function(m, r) { return Math.max(m, r.size || r.share || 0) }, 0)
                  var v = row.item.size || row.item.share || 0
                  return top > 0 && v > 0 ? Math.max(2, parent.width * v / top) : 0
                }
                color: view.list === "parts" ? (row.item.tone === "none" ? Util.alpha(view.ink, 0.3) : view.toneColor(row.item.tone))
                  : view.list === "data" ? view.cRadio : row.item.id === "system" ? view.cOther : view.cCpu
              }
            }
            MouseArea { id: rowTouch; anchors.fill: parent; onClicked: view.openRow = row.open ? "" : row.key }
          }

          // The opened row.
          Loader {
            active: row.open
            visible: active
            width: parent.width
            sourceComponent: Column {
              width: row.width
              spacing: Style.spacing.md
              bottomPadding: Style.spacing.huge
              Label {
                width: parent.width
                visible: text !== ""
                wrapMode: Text.Wrap
                color: view.faint
                text: view.list === "parts" && view.stretch ? Model.partDetail(row.item, view.stretch) + " That is " + Model.ofBattery(row.item) + "." : ""
              }
              // The hours (or days, or months) of one app.
              Hours {
                objectName: "hours"
                width: row.width
                visible: view.list === "data" || view.list === "wakes"
                what: visible && view.timeline && row.item.user !== undefined
                  ? Model.series(view.timeline, view.stretch.from, view.stretch.to, view.list === "data" ? "n" : "c", row.item.user) : null
                tint: view.list === "data" ? view.cRadio : view.cCpu
                tint2: view.cGpu
              }
              Repeater {
                model: view.list === "data" || view.list === "wakes" ? Model.useFacts(row.item, view.list) : []
                delegate: Fact { required property var modelData; width: row.width; name: modelData[0]; value: modelData[1] }
              }
              Repeater {
                model: view.list === "apps" ? Model.appFacts(row.item, view.stretch) : []
                delegate: Fact { required property var modelData; width: row.width; name: modelData[0]; value: modelData[1] }
              }
              Repeater {
                model: view.list === "apps" && row.item.items ? row.item.items.slice(0, 10) : []
                delegate: Fact {
                  required property var modelData
                  width: row.width
                  name: modelData.name
                  value: Model.span(modelData.cpuS) + "   " + Model.pct(modelData.share)
                }
              }
            }
          }
        }
      }
    }

    // ---------- What woke the whole phone
    Column {
      objectName: "wokePhone"
      width: parent.width
      visible: view.hasData && view.list === "wakes" && view.stretch !== null && view.stretch.wakes.length > 0
      spacing: Style.spacing.md
      Label { width: parent.width; text: "Woke the phone from sleep"; font.bold: true }
      Repeater {
        model: parent.visible ? view.stretch.wakes.slice(0, 8) : []
        delegate: Fact { required property var modelData; width: page.width; name: modelData.name; value: Model.times(modelData.count) }
      }
    }

    // ---------- The charge limit
    Choice {
      objectName: "limitButton"
      visible: view.now.canLimit
      width: parent.width
      label: view.now.limit ? "Charge limit: " + view.now.limit + "%" : "Set a charge limit"
      onTapped: view.limitAsked()
    }

    // ---------- How far to trust it
    Label {
      width: parent.width
      visible: view.hasData
      wrapMode: Text.Wrap
      color: view.faint
      font.pixelSize: Readable.px(Style.font.caption)
      text: !view.stretch ? ""
        : view.list === "data" ? (view.use && view.use.data.rows.length ? "Only amounts are counted, never what or with whom. What goes through a VPN is listed at the app and once more at the VPN; the total has it once." : "")
        : view.stretch.used < 0.5 && view.list !== "wakes" ? "The battery lost almost nothing in this stretch, so there is nothing to divide up."
        : view.list === "parts" ? "How much the battery lost is measured. Who used it is estimated from how long each part ran."
          + (view.stretch.scaled ? " Here the estimate came out above the measurement and was scaled down to fit." : "")
        : view.list === "apps" ? "Apps are charged for processor and graphics time" + (view.timeline.per_app ? " and their share of the data traffic, " : " only, ") + Model.pct(view.stretch.appUse * 100 / view.stretch.used)
          + " of the use here. " + (view.timeline.per_app ? "Screen" : "Screen, network") + " and the unexplained part can't be split by app."
        : view.stretch.wakes.length ? "The phone went to sleep " + view.stretch.sleeps + " times"
          + (view.stretch.sleepFails > 0 ? " and couldn't " + view.stretch.sleepFails + " times" : "")
          + ". With the screen off it was awake for " + Model.span(view.stretch.awakeOffS) + "."
        : "Nothing woke the phone in this stretch. With the screen off it was awake for " + Model.span(view.stretch.awakeOffS) + "."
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

  component Key: Row {
    id: key
    property string text: ""
    property color tint
    spacing: Style.spacing.md
    Rectangle { width: Style.space(9); height: width; anchors.verticalCenter: parent.verticalCenter; color: key.tint }
    Label { text: key.text; font.pixelSize: Readable.px(Style.font.caption); opacity: 0.8 }
  }

  component Fact: Item {
    id: fact
    property string name: ""
    property string value: ""
    height: Style.space(24)
    Label { anchors.left: parent.left; anchors.leftMargin: Style.spacing.xl; anchors.right: factValue.left; anchors.rightMargin: Style.spacing.lg; text: fact.name; opacity: 0.75; elide: Text.ElideRight }
    Label { id: factValue; anchors.right: parent.right; text: fact.value }
  }

  // Bars for one app: tint is Wi-Fi (or wake-ups), tint2 on top of it mobile data. A step without a line under it wasn't measured.
  component Hours: Column {
    id: hours
    property var what: null
    property color tint
    property color tint2
    readonly property int steps: what ? what.steps.length : 0
    spacing: Style.spacing.xs
    Label {
      width: parent.width
      wrapMode: Text.Wrap
      color: Util.alpha(Commons.Color.popups.text, 0.62)
      text: hours.what ? hours.what.most + "." + (hours.what.gaps ? " No line under a bar: not measured then." : "") : ""
    }
    Item {
      id: chart
      width: parent.width
      height: Style.space(56)
      Repeater {
        model: hours.steps
        delegate: Item {
          id: bar
          required property int index
          readonly property var step: hours.what && hours.what.steps[index] || ({ a: 0, b: 0, seen: false })
          readonly property real unit: hours.what && hours.what.max > 0 ? (height - 3) / hours.what.max : 0
          x: index * chart.width / hours.steps
          width: Math.max(1, chart.width / hours.steps - (hours.steps > 40 ? 1 : 2))
          height: chart.height
          Rectangle { id: base; anchors.bottom: parent.bottom; width: parent.width; height: 1; visible: bar.step.seen; color: Util.alpha(Commons.Color.popups.text, 0.3) }
          Rectangle { id: low; anchors.bottom: base.top; anchors.bottomMargin: 1; width: parent.width; height: bar.step.a > 0 ? Math.max(1, bar.step.a * bar.unit) : 0; color: hours.tint }
          Rectangle { anchors.bottom: low.top; width: parent.width; height: bar.step.b > 0 ? Math.max(1, bar.step.b * bar.unit) : 0; color: hours.tint2 }
        }
      }
    }
    Item {
      width: parent.width
      height: first.implicitHeight
      Label { id: first; font.pixelSize: Readable.px(Style.font.caption); opacity: 0.8; text: hours.steps ? Model.stepText(hours.what, 0) : "" }
      Label { anchors.right: parent.right; font.pixelSize: first.font.pixelSize; opacity: 0.8; text: hours.steps ? Model.stepText(hours.what, hours.steps - 1) : "" }
      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: hours.what !== null && hours.what.mobile
        spacing: Style.spacing.xl
        Key { text: "Wi-Fi"; tint: hours.tint }
        Key { text: "Mobile"; tint: hours.tint2 }
      }
    }
  }

  component Handle: Item {
    id: handle
    property real knobY: 0
    property color tint
    width: Style.space(14)
    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: 2; height: parent.height; color: handle.tint }
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      y: handle.knobY - height / 2
      width: Style.space(10)
      height: Style.space(34)
      radius: Math.min(Style.cornerRadius, width / 2)
      color: handle.tint
    }
  }

  component Choice: Rectangle {
    id: choice
    property string label: ""
    property bool primary: false
    readonly property int touchSize: Math.max(48, Style.space(48))
    signal tapped()
    height: choice.touchSize
    radius: Style.cornerRadius
    color: choiceTouch.pressed ? Style.pressedFillFor(Commons.Color.popups.text, Commons.Color.accent)
      : choice.primary ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha)
      : Style.normalFillFor(Commons.Color.popups.text, Commons.Color.accent)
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
