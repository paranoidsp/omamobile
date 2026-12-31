// SPDX-License-Identifier: MIT
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SysmonModel.js" as Model
import "BatteryModel.js" as BatteryModel
import "HistoryModel.js" as HistoryModel
import "PowerModel.js" as PowerModel
import "Readable.js" as Readable

// The system monitor: Omarchy's btop, for a thumb. CPU load and frequency per
// cluster, memory, swap and zram, the GPU, thermals, the battery, network
// rates and the busiest processes, with a confirmed tap to end one. Opened
// from the app drawer's System monitor entry, the quick-settings tile, or
// `omarchy-shell shell summon omamobile.sysmon '{}'`.
//
// Nothing runs while the page is closed: `omamobile-sysmon watch` (bin/) is
// started on open and stopped on close, and prints one JSON line every two
// seconds. Rows the hardware lacks (a GPU, a battery, a mobile link, zram)
// are hidden.
//
// The Battery tab (BatteryView.qml) shows the history omamobile-battery-stats
// keeps: read when the tab opens and once a minute while it is up. Open it
// directly with `omarchy-shell shell summon omamobile.sysmon '{"tab":"battery"}'`.
//
// The History tab (HistoryView.qml) is the same record by app: screen time, battery and data over a day, a week or a
// month. Read when the tab opens or another range is chosen; '{"tab":"history"}' opens it.
//
// Portrait stacks the sections; landscape (or any width past 560 logical px)
// puts them in two columns.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  property bool opened: false
  property var sample: null
  property string tab: "system"
  // The battery history, one per range. Kept after closing, so the next open shows it at once.
  property var timelines: ({})
  property string batteryRange: "day"
  // Which release ran on which day, for the watts on that tab; kept as well.
  property var power: null
  // Whether to ask for data use and wake-ups per app; older battery stats don't have them.
  property bool batteryPerApp: true
  readonly property alias batteryView: batteryLoader.item
  // The History tab's answers, one per range, kept like the timelines.
  property var histories: ({})
  property string historyRange: "day"
  readonly property alias historyView: historyLoader.item
  property string sortBy: "cpu"
  // The process the confirm row is for (0: none).
  property int confirmPid: 0
  property string killMessage: ""

  readonly property int touchSize: Math.max(56, Style.space(56))
  readonly property int pad: Style.spacing.panelPadding
  readonly property color foreground: Commons.Color.popups.text
  readonly property string pluginId: (manifest && manifest.id) || "omamobile.sysmon"

  readonly property var cpu: Model.cpuRows(sample)
  readonly property var mem: Model.memRows(sample)
  readonly property var gpu: Model.gpuView(sample)
  readonly property var thermal: Model.thermalRows(sample)
  readonly property var battery: Model.batteryView(sample)
  readonly property var net: Model.netRows(sample)
  readonly property var procs: Model.procRows(sample, sortBy, 6)

  function levelColor(level) {
    return level === "crit" ? Commons.Color.urgent : level === "warn" ? (Commons.Color.warning || Commons.Color.urgent) : Commons.Color.accent
  }

  // ---------------------------------------------------------------- host API

  function open(payloadJson) {
    // "battery" on its own too: a desktop entry can't quote JSON the same way for every launcher.
    var ask = Model.parseJson(payloadJson), wanted = ask && ask.tab ? ask.tab : String(payloadJson || "")
    sample = null
    confirmPid = 0
    killMessage = ""
    tab = wanted === "battery" || wanted === "history" ? wanted : "system"
    batteryLoader.fresh()
    historyLoader.fresh()
    batteryPerApp = true
    opened = true
    if (tab === "battery") refreshBattery()
    if (tab === "history") refreshHistory()
  }

  function close() {
    if (!opened) return
    opened = false
    confirmPid = 0
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
    else root.close()
  }

  // `shell call omamobile.sysmon snapshot ''`: what the page shows, with no
  // process names in it.
  function snapshot() {
    return Model.snapshot(opened, sample)
  }

  function showTab(name) {
    if (tab === name) return
    tab = name
    confirmPid = 0
    if (name === "battery") refreshBattery()
    if (name === "history") refreshHistory()
  }

  function refreshHistory() {
    if (historyProc.running) return
    historyProc.range = historyRange
    historyProc.command = HistoryModel.argv(historyRange)
    historyProc.running = true
  }

  function setHistory(range, value) {
    var next = {}
    for (let k in histories) next[k] = histories[k]
    next[range] = value
    histories = next
  }

  function refreshBattery() {
    powerProc.running = true
    if (batteryProc.running) return
    batteryProc.range = batteryRange
    batteryProc.command = BatteryModel.rangeArgv(batteryRange, batteryPerApp)
    batteryProc.running = true
  }

  // The range chosen last, also after a restart.
  FileView {
    id: rangeFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omamobile/battery-range"
    printErrors: false
    onLoaded: {
      var was = rangeFile.text().trim()
      if (BatteryModel.rangeOf(was)[0] === was) root.batteryRange = was
    }
  }

  function setTimeline(range, value) {
    var next = {}
    for (let k in timelines) next[k] = timelines[k]
    next[range] = value
    timelines = next
  }

  function askKill(pid) { confirmPid = confirmPid === pid ? 0 : pid; killMessage = "" }

  function kill(pid, force) {
    var argv = Model.killArgv(pid, force)
    if (!argv || killProc.running) return
    killProc.pid = pid
    killProc.command = argv
    killProc.running = true
  }

  // ---------------------------------------------------------------- processes

  // Sampling runs only while the page is open.
  Process {
    id: watchProc
    command: Model.WATCH_ARGV
    running: root.opened
    stdout: SplitParser {
      onRead: function(line) {
        var s = Model.parseJson(line)
        if (s) root.sample = s
      }
    }
  }

  Process {
    id: batteryProc
    property string range: "day"
    stdout: StdioCollector { id: batteryOut; waitForEnd: true }
    onExited: {
      var got = BatteryModel.answered(batteryOut.text, batteryProc.command.indexOf("--use") >= 0)
      root.batteryPerApp = got.perApp
      if (got.again) {
        Qt.callLater(root.refreshBattery)
        return
      }
      root.setTimeline(batteryProc.range, got.timeline)
      // the other range was asked for meanwhile
      if (root.opened && root.tab === "battery" && root.batteryRange !== batteryProc.range) root.refreshBattery()
    }
  }

  Process {
    id: powerProc
    command: PowerModel.ARGV
    stdout: StdioCollector { id: powerOut; waitForEnd: true }
    onExited: root.power = PowerModel.parse(powerOut.text)
  }

  Process {
    id: historyProc
    property string range: "day"
    stdout: StdioCollector { id: historyOut; waitForEnd: true }
    onExited: {
      root.setHistory(historyProc.range, HistoryModel.parse(historyOut.text))
      // the other range was asked for meanwhile
      if (root.opened && root.tab === "history" && root.historyRange !== historyProc.range) root.refreshHistory()
    }
  }

  Process {
    id: killProc
    property int pid: 0
    onExited: function(exitCode) {
      root.killMessage = exitCode === 0 ? "Sent." : "Couldn't end it (not yours, or already gone)."
      root.confirmPid = 0
    }
  }

  Timer {
    interval: 60000
    running: root.opened && root.tab === "battery"
    repeat: true
    onTriggered: root.refreshBattery()
  }

  // ---------------------------------------------------------------- surface

  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }

  PanelWindow {
    id: sheetWindow

    visible: root.opened || root.reveal > 0
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Normal
    color: "transparent"
    WlrLayershell.namespace: "omamobile-sysmon"
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    // A swipe up from the bottom edge closes the page.
    Loader {
      id: pageEdge
      z: 100
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
      source: Qt.resolvedUrl("../omamobile.back/PageEdge.qml")
    }
    Connections {
      target: pageEdge.item
      function onSwiped() { root.dismiss() }
    }
    Binding { target: pageEdge.item; property: "active"; value: root.opened }

    BorderSurface {
      id: card
      objectName: "sysmonCard"

      x: Style.gapsOut
      width: parent.width - Style.gapsOut * 2
      height: parent.height - Style.gapsOut * 2
      y: Style.gapsOut + Math.round((1 - root.reveal) * Style.space(60))
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: root.pad

      focus: root.opened
      // Back from an app's page goes to all apps first.
      Keys.onEscapePressed: if (root.tab === "history" && root.historyView && root.historyView.appId !== "") root.historyView.openApp("")
        else root.dismiss()

      MouseArea { anchors.fill: parent }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: Math.max(card.contentBottomInset, (pageEdge.item ? pageEdge.item.band : 0) - Style.gapsOut)
        anchors.leftMargin: card.contentLeftInset

        Item {
          id: headerRow
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: root.touchSize

          Row {
            anchors.left: parent.left
            height: parent.height
            spacing: Style.spacing.huge
            TabTap { objectName: "tab-system"; height: parent.height; label: "System"; current: root.tab === "system"; onTapped: root.showTab("system") }
            TabTap { objectName: "tab-battery"; height: parent.height; label: "Battery"; current: root.tab === "battery"; onTapped: root.showTab("battery") }
            TabTap { objectName: "tab-history"; height: parent.height; label: "History"; current: root.tab === "history"; onTapped: root.showTab("history") }
          }

          GlyphTap {
            id: closeButton
            objectName: "sysmonClose"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            glyph: "󰅖"
            onTapped: root.dismiss()
          }
        }

        Flickable {
          id: batteryFlick
          objectName: "batteryPage"
          visible: root.tab === "battery"
          anchors.fill: flick
          contentHeight: batteryLoader.height
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          // Built the first time the tab is shown; nothing of it exists before.
          Loader {
            id: batteryLoader
            width: batteryFlick.width
            height: item ? item.contentHeight : 0
            active: false
            Binding on active { when: root.tab === "battery"; value: true; restoreMode: Binding.RestoreNone }
            function fresh() {
              batteryFlick.contentY = 0
              if (item) { item.clearChoice(); item.readTheme() }
            }
            sourceComponent: BatteryView {
              width: batteryFlick.width
              timeline: root.timelines[root.batteryRange] || null
              power: root.power
              live: root.sample ? root.sample.battery : null
              range: root.batteryRange
              loading: batteryProc.running || root.timelines[root.batteryRange] === undefined
              onRangeAsked: function(range) { root.batteryRange = range; rangeFile.setText(range + "\n"); root.refreshBattery() }
              onLimitAsked: { root.dismiss(); Quickshell.execDetached(["omamobile-settings", "--page", "battery"]) }
            }
          }
        }

        Flickable {
          id: historyFlick
          objectName: "historyPage"
          visible: root.tab === "history"
          anchors.fill: flick
          contentHeight: historyLoader.height
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          Loader {
            id: historyLoader
            width: historyFlick.width
            height: item ? item.contentHeight : 0
            active: false
            Binding on active { when: root.tab === "history"; value: true; restoreMode: Binding.RestoreNone }
            function fresh() {
              historyFlick.contentY = 0
              if (item) item.fresh()
            }
            sourceComponent: HistoryView {
              width: historyFlick.width
              history: root.histories[root.historyRange] || null
              range: root.historyRange
              loading: historyProc.running || root.histories[root.historyRange] === undefined
              onRangeAsked: function(range) { root.historyRange = range; root.refreshHistory() }
              onTopAsked: historyFlick.contentY = 0
            }
          }
        }

        Flickable {
          id: flick
          visible: root.tab === "system"
          anchors.top: headerRow.bottom
          anchors.topMargin: Style.spacing.lg
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          contentHeight: body.height
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          readonly property bool wide: width > Style.space(560)
          readonly property real gap: Style.spacing.xl
          readonly property real colWidth: wide ? (width - gap) / 2 : width

          Item {
            id: body
            width: flick.width
            height: flick.wide ? Math.max(leftCol.height, rightCol.height) : leftCol.height + flick.gap + rightCol.height

            Column {
              id: leftCol
              width: flick.colWidth
              spacing: flick.gap

              // ---------- CPU
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.cpu.length > 0
                SectionLabel { text: "CPU  " + Model.pctText(Model.cpuTotal(root.sample)) + "  " + Model.loadText(root.sample) }
                Repeater {
                  model: root.cpu
                  delegate: MeterRow {
                    required property var modelData
                    width: parent.width
                    objectName: "cpu-" + modelData.name
                    title: modelData.name + (modelData.cores > 1 ? " x" + modelData.cores : "")
                    value: modelData.pctText
                    detail: modelData.freqText
                    fill: modelData.fill
                    tint: root.levelColor(modelData.level)
                    subFill: modelData.freqFill
                  }
                }
              }

              // ---------- Memory
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.mem.length > 0
                SectionLabel { text: "Memory" }
                Repeater {
                  model: root.mem
                  delegate: MeterRow {
                    required property var modelData
                    width: parent.width
                    objectName: "mem-" + modelData.name
                    title: modelData.name
                    value: modelData.pct === null ? "" : Model.pctText(modelData.pct)
                    detail: modelData.text
                    fill: modelData.fill
                    tint: root.levelColor(modelData.level)
                  }
                }
              }

              // ---------- GPU
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.gpu !== null
                SectionLabel { text: "GPU" }
                MeterRow {
                  width: parent.width
                  objectName: "gpu"
                  title: "Active"
                  value: root.gpu ? root.gpu.busyText : ""
                  detail: root.gpu ? root.gpu.freqText : ""
                  fill: root.gpu ? root.gpu.fill : 0
                  tint: root.levelColor(root.gpu ? root.gpu.level : "ok")
                  subFill: root.gpu ? root.gpu.freqFill : 0
                }
              }

              // ---------- Thermals
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.thermal.length > 0
                SectionLabel { text: "Temperatures" }
                Flow {
                  width: parent.width
                  spacing: Style.spacing.md
                  Repeater {
                    model: root.thermal
                    delegate: Rectangle {
                      id: dlg1
                      required property var modelData
                      objectName: "temp-" + dlg1.modelData.name
                      width: Math.max(Style.space(96), chipLabel.implicitWidth + Style.spacing.lg * 2)
                      height: root.touchSize
                      radius: Style.cornerRadius
                      color: Style.normalFillFor(root.foreground, Commons.Color.accent)
                      border.width: 1
                      border.color: root.levelColor(dlg1.modelData.level)
                      Column {
                        id: chipLabel
                        anchors.centerIn: parent
                        Text {
                          anchors.horizontalCenter: parent.horizontalCenter
                          textFormat: Text.PlainText
                          text: dlg1.modelData.text
                          color: root.levelColor(dlg1.modelData.level)
                          font.family: Style.font.family
                          font.pixelSize: Style.font.body
                          font.bold: true
                        }
                        Text {
                          anchors.horizontalCenter: parent.horizontalCenter
                          textFormat: Text.PlainText
                          text: dlg1.modelData.name
                          color: root.foreground
                          opacity: 0.7
                          font.family: Style.font.family
                          font.pixelSize: Readable.px(Style.font.caption)
                        }
                      }
                    }
                  }
                }
              }
            }

            Column {
              id: rightCol
              x: flick.wide ? flick.colWidth + flick.gap : 0
              y: flick.wide ? 0 : leftCol.height + flick.gap
              width: flick.colWidth
              spacing: flick.gap

              // ---------- Battery
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.battery !== null
                SectionLabel { text: "Battery" }
                MeterRow {
                  width: parent.width
                  objectName: "battery"
                  MouseArea { anchors.fill: parent; anchors.margins: -Style.spacing.lg; onClicked: root.showTab("battery") }
                  title: root.battery ? root.battery.status : ""
                  value: root.battery ? root.battery.capacityText : ""
                  detail: root.battery ? root.battery.flowText : ""
                  fill: root.battery ? root.battery.fill : 0
                  tint: root.levelColor(root.battery ? root.battery.level : "ok")
                }
                Text {
                  width: parent.width
                  visible: text !== ""
                  textFormat: Text.PlainText
                  text: root.battery ? [root.battery.tempText, root.battery.voltText].filter(function(x) { return x !== "" }).concat(["See the Battery tab for what uses it"]).join("   ") : ""
                  color: root.foreground
                  opacity: 0.7
                  font.family: Style.font.family
                  font.pixelSize: Readable.px(Style.font.caption)
                }
              }

              // ---------- Network
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.net.length > 0
                Item {
                  width: parent.width
                  height: root.touchSize
                  SectionLabel { anchors.verticalCenter: parent.verticalCenter; text: "Network" }
                  // addresses, DNS and signal are Settings' page: one tap, not a second copy here
                  Text {
                    objectName: "network-details"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: "Details \u203a"
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    MouseArea {
                      anchors.fill: parent
                      anchors.margins: -Style.spacing.lg
                      onClicked: { root.dismiss(); Quickshell.execDetached(["omamobile-settings", "--page", "network"]) }
                    }
                  }
                }
                Repeater {
                  model: root.net
                  delegate: Item {
                    id: dlg3
                    required property var modelData
                    objectName: "net-" + dlg3.modelData.iface
                    width: parent.width
                    height: Math.max(Style.space(36), 28)
                    Text {
                      anchors.left: parent.left
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: dlg3.modelData.label
                      color: root.foreground
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                    }
                    Text {
                      anchors.right: parent.right
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.PlainText
                      text: "\u2193 " + dlg3.modelData.down + "   \u2191 " + dlg3.modelData.up
                      color: root.foreground
                      font.family: Style.font.family
                      font.pixelSize: Style.font.body
                    }
                  }
                }
              }

              // ---------- Processes
              Column {
                width: parent.width
                spacing: Style.spacing.md
                visible: root.procs.length > 0

                Item {
                  width: parent.width
                  height: root.touchSize
                  SectionLabel { anchors.verticalCenter: parent.verticalCenter; text: "Processes" }
                  Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Style.spacing.md
                    SheetAction {
                      objectName: "sort-cpu"
                      width: Style.space(72)
                      label: "CPU"
                      primary: root.sortBy === "cpu"
                      onTapped: root.sortBy = "cpu"
                    }
                    SheetAction {
                      objectName: "sort-mem"
                      width: Style.space(72)
                      label: "Mem"
                      primary: root.sortBy === "mem"
                      onTapped: root.sortBy = "mem"
                    }
                  }
                }

                Repeater {
                  model: root.procs
                  delegate: Column {
                    id: procItem
                    required property var modelData
                    objectName: "proc-" + procItem.modelData.pid
                    width: parent.width
                    readonly property bool confirming: root.confirmPid === procItem.modelData.pid

                    Item {
                      width: parent.width
                      height: root.touchSize
                      opacity: procItem.modelData.killable ? 1 : 0.6

                      Rectangle {
                        anchors.fill: parent
                        radius: Style.cornerRadius
                        color: rowTouch.pressed ? Style.pressedFillFor(root.foreground, Commons.Color.accent)
                          : procItem.confirming ? Util.alpha(Commons.Color.urgent, Style.selectedFillAlpha) : "transparent"
                      }
                      Text {
                        anchors.left: parent.left
                        anchors.leftMargin: Style.spacing.md
                        anchors.right: cpuCol.left
                        anchors.rightMargin: Style.spacing.lg
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: procItem.modelData.name
                        color: root.foreground
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                      }
                      Text {
                        id: cpuCol
                        anchors.right: memCol.left
                        anchors.rightMargin: Style.spacing.lg
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(56)
                        horizontalAlignment: Text.AlignRight
                        textFormat: Text.PlainText
                        text: procItem.modelData.cpuText
                        color: root.sortBy === "cpu" ? Commons.Color.accent : root.foreground
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                      }
                      Text {
                        id: memCol
                        anchors.right: parent.right
                        anchors.rightMargin: Style.spacing.md
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(72)
                        horizontalAlignment: Text.AlignRight
                        textFormat: Text.PlainText
                        text: procItem.modelData.memText
                        color: root.sortBy === "mem" ? Commons.Color.accent : root.foreground
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                      }
                      MouseArea {
                        id: rowTouch
                        anchors.fill: parent
                        enabled: procItem.modelData.killable
                        onClicked: root.askKill(procItem.modelData.pid)
                      }
                    }

                    // The confirm row: nothing is ended by one tap.
                    Item {
                      width: parent.width
                      height: procItem.confirming ? root.touchSize + Style.spacing.md : 0
                      visible: procItem.confirming
                      clip: true
                      Text {
                        anchors.left: parent.left
                        anchors.leftMargin: Style.spacing.md
                        anchors.right: confirmRow.left
                        anchors.rightMargin: Style.spacing.md
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: Model.killPrompt(procItem.modelData)
                        color: Commons.Color.urgent
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        wrapMode: Text.Wrap
                      }
                      Row {
                        id: confirmRow
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.spacing.md
                        SheetAction {
                          objectName: "kill-cancel"
                          width: Style.space(76)
                          label: "Keep"
                          onTapped: root.confirmPid = 0
                        }
                        SheetAction {
                          objectName: "kill-end"
                          width: Style.space(64)
                          label: "End"
                          primary: true
                          onTapped: root.kill(procItem.modelData.pid, false)
                        }
                        SheetAction {
                          objectName: "kill-force"
                          width: Style.space(76)
                          label: "Force"
                          onTapped: root.kill(procItem.modelData.pid, true)
                        }
                      }
                    }
                  }
                }

                Text {
                  width: parent.width
                  visible: text !== ""
                  textFormat: Text.PlainText
                  text: root.killMessage
                  color: root.foreground
                  opacity: 0.8
                  font.family: Style.font.family
                  font.pixelSize: Readable.px(Style.font.caption)
                  wrapMode: Text.Wrap
                }
              }
            }
          }

          // Before the first sample.
          Text {
            visible: root.sample === null
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "Reading the system..."
            color: root.foreground
            opacity: 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }
    }
  }

  // ---------------------------------------------------------------- pieces

  // Inline components have their own scope: no `root` in here.
  component SectionLabel: Text {
    width: parent ? parent.width : 0
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    opacity: 0.7
    font.family: Style.font.family
    font.pixelSize: Readable.px(Style.font.caption)
    font.bold: true
    elide: Text.ElideRight
  }

  // A labelled bar: title and value on one line, a detail on the right, the
  // bar under them; subFill draws a thin second bar (the frequency).
  component MeterRow: Item {
    id: meter
    property string title: ""
    property string value: ""
    property string detail: ""
    property real fill: 0
    property real subFill: 0
    property color tint: Commons.Color.accent
    height: topLine.implicitHeight + Style.spacing.md + barTrack.height + (subFill > 0 ? subTrack.height + 2 : 0)

    Row {
      id: topLine
      width: parent.width
      spacing: Style.spacing.lg
      Text {
        width: parent.width - valueText.implicitWidth - detailText.implicitWidth - parent.spacing * 2
        textFormat: Text.PlainText
        text: meter.title
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }
      Text {
        id: valueText
        textFormat: Text.PlainText
        text: meter.value
        color: meter.tint
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
      Text {
        id: detailText
        textFormat: Text.PlainText
        text: meter.detail
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Readable.px(Style.font.caption)
      }
    }

    Rectangle {
      id: barTrack
      anchors.top: topLine.bottom
      anchors.topMargin: Style.spacing.md
      width: parent.width
      height: Math.max(6, Style.space(8))
      radius: Math.min(Style.cornerRadius, height / 2)
      color: Style.normalFillFor(Commons.Color.popups.text, Commons.Color.accent)
      Rectangle {
        width: parent.width * meter.fill
        height: parent.height
        radius: parent.radius
        color: meter.tint
        Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      }
    }

    Rectangle {
      id: subTrack
      visible: meter.subFill > 0
      anchors.top: barTrack.bottom
      anchors.topMargin: 2
      width: parent.width
      height: Math.max(3, Style.space(3))
      color: "transparent"
      Rectangle {
        width: parent.width * meter.subFill
        height: parent.height
        color: Commons.Color.popups.text
        opacity: 0.45
        Behavior on width { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
      }
    }
  }

  component TabTap: Item {
    id: tabItem
    property string label: ""
    property bool current: false
    signal tapped()
    width: tabText.implicitWidth
    Text {
      id: tabText
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: tabItem.label
      color: Commons.Color.popups.text
      opacity: tabItem.current ? 1 : 0.6
      font.family: Style.font.family
      font.pixelSize: Style.font.title
      font.bold: true
    }
    Rectangle {
      visible: tabItem.current
      anchors.top: tabText.bottom
      anchors.topMargin: Style.spacing.sm
      width: parent.width
      height: 2
      color: Commons.Color.accent
    }
    MouseArea {
      anchors.fill: parent
      anchors.leftMargin: -Style.spacing.lg
      anchors.rightMargin: -Style.spacing.lg
      onClicked: tabItem.tapped()
    }
  }

  component GlyphTap: Item {
    id: glyphItem
    property string glyph: ""
    property color foreground: Commons.Color.popups.text
    readonly property int touchSize: Math.max(56, Style.space(56))
    signal tapped()
    width: glyphItem.touchSize
    height: glyphItem.touchSize

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: glyphTouch.pressed ? Style.pressedFillFor(glyphItem.foreground, Commons.Color.accent) : "transparent"
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: glyphItem.glyph
      color: glyphItem.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.iconLarge
    }

    MouseArea {
      id: glyphTouch
      anchors.fill: parent
      onClicked: glyphItem.tapped()
    }
  }

  component SheetAction: BorderSurface {
    id: actionItem
    property string label: ""
    property bool primary: false
    property color foreground: Commons.Color.popups.text
    readonly property int touchSize: Math.max(56, Style.space(56))
    signal tapped()
    height: actionItem.touchSize
    radius: Style.cornerRadius
    opacity: enabled ? 1 : 0.45
    color: actionTouch.pressed ? Style.pressedFillFor(actionItem.foreground, Commons.Color.accent)
      : actionItem.primary ? Util.alpha(Commons.Color.accent, Style.selectedFillAlpha)
      : Style.normalFillFor(actionItem.foreground, Commons.Color.accent)
    borderSpec: Border.controlSpec(actionItem.primary ? "selected" : "normal", actionItem.foreground, Commons.Color.accent)

    Text {
      anchors.centerIn: parent
      width: parent.width - Style.spacing.md * 2
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: actionItem.label
      color: actionItem.primary ? Commons.Color.accent : actionItem.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.subtitle
      font.bold: true
      elide: Text.ElideRight
    }

    MouseArea {
      id: actionTouch
      anchors.fill: parent
      enabled: actionItem.enabled
      onClicked: actionItem.tapped()
    }
  }
}
