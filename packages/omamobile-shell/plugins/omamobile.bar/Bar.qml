// SPDX-License-Identifier: MIT
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "Readable.js" as Readable
import "StatusModel.js" as StatusModel
import "TimerModel.js" as TimerModel
import "WakeLink.js" as WakeLink

// Phone status bar, a full `bar` option that replaces omarchy.bar.
//
// The phone has no window list, tray or workspaces to show, so this bar only
// reports state: the clock and the unread notifications on the left,
// connectivity, do-not-disturb and battery on the right. The middle stays empty for the camera cutout. The
// whole strip is one touch target: a tap or a downward pull opens the quick
// settings sheet.
Item {
  id: root

  // Injected by the host (see shell.qml configureBar).
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property var barWidgetRegistry: null
  property var pluginRegistry: null
  property var barConfig: ({})

  // setup-user runs before the compositor. Retry its once-only browser fit
  // here, where live monitor geometry also resolves computed/auto Lua scales.
  Process {
    command: ["omamobile-browser-setup"]
    running: true
  }

  // Scalar bar state the host mirrors to other plugins (notifications and the
  // OSD place themselves clear of the bar with these).
  readonly property bool barHidden: false
  readonly property string position: "top"
  readonly property bool vertical: false
  readonly property string fontFamily: Style.font.family
  // A phone status bar is a touch target, and the Pixel's camera cutout sits
  // in it, so it is never thinner than 44 logical px.
  readonly property int barSize: Math.max(44, Style.bar.sizeHorizontal)

  readonly property color foreground: Commons.Color.bar.text
  readonly property color background: Commons.Color.bar.background
  readonly property color urgent: Commons.Color.bar.active

  function setting(name, fallback) {
    var value = barConfig ? barConfig[name] : undefined
    return value === undefined || value === null || value === "" ? fallback : value
  }

  readonly property string clockFormat: String(setting("clockFormat", "HH:mm"))
  // shell.json bar.batteryStyle and bar.statusIcons (StatusModel.batteryStyle
  // and iconShown). The shell hands a new barConfig on
  // `omarchy-shell shell reloadConfig`.
  readonly property string batteryStyle: StatusModel.batteryStyle(barConfig)
  readonly property var ringLook: StatusModel.ringLook(barConfig)
  readonly property bool showBluetooth: StatusModel.iconShown(barConfig, "bluetooth")
  readonly property bool showWifi: StatusModel.iconShown(barConfig, "wifi")
  readonly property bool showCell: StatusModel.iconShown(barConfig, "cell")
  // bar.signs (StatusModel.signLayout): "two" (the default), Wi-Fi and the
  // mobile network as two icons; "one", one sign (ConnectionSign.qml) whose tap
  // opens one card with both (ConnectionPanel.qml), a pull quick settings;
  // "all", that sign inside the battery's ring with the figures beside it
  // (AllInOne.qml), in place of the battery too. Without a battery "all" is "one".
  readonly property string signs: StatusModel.signLayout(barConfig)
  readonly property bool oneSign: signs !== "two"
  readonly property bool allInOne: signs === "all" && hasBattery
  // bar.cardsOnTap (off by default): a tap on an item opens its card, as a
  // click does in Omarchy's bar, and only a pull opens quick settings. Off,
  // the whole strip toggles quick settings on a tap, as before.
  readonly property bool cardsOnTap: setting("cardsOnTap", false) === true
  readonly property bool showDnd: StatusModel.iconShown(barConfig, "dnd")
  readonly property bool showUnread: StatusModel.iconShown(barConfig, "unread")
  readonly property bool showPower: StatusModel.iconShown(barConfig, "power")
  readonly property bool showSpeed: StatusModel.iconShown(barConfig, "speed")
  // The battery's watts and the network's speed. A fullscreen app covers the bar: nothing is read then.
  Meter {
    id: meter
    active: (root.showPower || root.showSpeed) && !root.fullscreenOnScreen
    power: root.showPower
    speed: root.showSpeed
  }
  readonly property string quickSettingsId: String(setting("quickSettings", "omamobile.quicksettings"))

  // A camera hole in a corner of the panel (OnePlus 8T: top left) sits where
  // the clock or the battery would. bar.cutoutLeft and bar.cutoutRight keep
  // that many logical px clear at each end of the strip; a device package
  // sets its phone's in /usr/share/omamobile/shell/bar-cutout.json
  // ({"left": n, "right": n}) and shell.json wins over it. Never less than
  // the stock inset.
  property var deviceCutout: ({})
  FileView {
    path: (Quickshell.env("OMAMOBILE_SHELL_SHARE") || "/usr/share/omamobile/shell") + "/bar-cutout.json"
    printErrors: false
    onLoaded: root.deviceCutout = StatusModel.parseCutout(text())
  }
  function cutout(name, side) {
    var value = Number(setting(name, deviceCutout[side]))
    return Math.max(Style.spacing.huge, isFinite(value) ? value : 0)
  }
  readonly property real insetLeft: cutout("cutoutLeft", "left")
  readonly property real insetRight: cutout("cutoutRight", "right")

  // A full bar may read the notification service's do-not-disturb state
  // through the host's narrow proxy.
  readonly property var notifications: shell && typeof shell.firstPartyServiceFor === "function"
    ? shell.firstPartyServiceFor("omarchy.notifications") : null
  readonly property bool doNotDisturb: notifications ? notifications.doNotDisturb === true : false

  // ---------------------------------------------------------------- state

  // The bar hears logind itself, so it wakes its own clock directly. Not
  // through the list: a client used by name, as here, gets its own copy of
  // WakeLink.js, which nobody notifies (test/one-list.py says why).
  WakeLinkClient { id: wakeClient; listed: false }
  function woke() {
    wakeClient.trigger()
    WakeLink.notify()
  }

  property bool sleepWatchStopped: false
  property int sleepWatchFailures: 0

  function parsePrepareForSleep(line) {
    try {
      var msg = JSON.parse(String(line || "").trim())
      return !!(msg && Array.isArray(msg.data) && msg.data[0] === false)
    } catch (e) {
      return false
    }
  }

  // Wait for logind PrepareForSleep(false) with zero polling during sleep
  // and wake every registered SystemClock immediately on resume.
  // One subscription for good: a wait that ends at each signal has to start
  // again between "going to sleep" and the freeze, and can miss the wake.
  // stdbuf, because busctl holds back what it writes to a pipe. Left behind
  // by a crashed shell, it ends at the next signal (its pipe is closed).
  Process {
    id: sleepWatch
    command: ["stdbuf", "-oL", "busctl", "--system", "--json=short", "--limit-messages=infinity", "wait",
              "org.freedesktop.login1", "/org/freedesktop/login1",
              "org.freedesktop.login1.Manager", "PrepareForSleep"]
    running: !root.sleepWatchStopped
    stdout: SplitParser {
      onRead: function(line) {
        if (root.parsePrepareForSleep(line)) root.woke()
      }
    }
    onExited: function(code) {
      if (root.sleepWatchStopped) return
      if (code === 0) {
        root.sleepWatchFailures = 0
        sleepWatchRestart.restart()
        return
      }
      root.sleepWatchFailures += 1
      if (root.sleepWatchFailures < 5) sleepWatchRetry.restart()
    }
  }
  Timer { id: sleepWatchRestart; interval: 10; onTriggered: if (!root.sleepWatchStopped) sleepWatch.running = true }
  Timer { id: sleepWatchRetry; interval: 30000; onTriggered: if (!root.sleepWatchStopped) sleepWatch.running = true }
  Component.onDestruction: { sleepWatchStopped = true; sleepWatch.running = false }

  SystemClock {
    id: clock
    objectName: "barClock"
    enabled: !wakeClient.waking
    precision: SystemClock.Minutes
  }

  readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
  readonly property var wifiDevice: StatusModel.findDevice(networkDevices, DeviceType.Wifi)
  readonly property var wiredDevice: StatusModel.findDevice(networkDevices, DeviceType.Wired)
  readonly property var wifiNetwork: StatusModel.connectedNetwork(wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : [])
  readonly property string networkKind: {
    if (wiredDevice && wiredDevice.connected) return "ethernet"
    if (wifiNetwork) return "wifi"
    return wifiDevice && !Networking.wifiEnabled ? "off" : "disconnected"
  }
  readonly property int wifiSignal: wifiNetwork ? Math.round((wifiNetwork.signalStrength || 0) * 100) : -1
  property int wifiLevel: -1
  onWifiSignalChanged: wifiLevel = wifiSignal < 0 ? -1 : StatusModel.wifiLevel(wifiSignal, wifiLevel)
  readonly property string networkIcon: StatusModel.networkIcon(networkKind, wifiSignal, wifiInternet.trouble, wifiLevel)
  WifiInternet {
    id: wifiInternet
    connected: root.networkKind === "wifi"
    networkName: root.wifiNetwork ? String(root.wifiNetwork.name || "") : ""
  }

  readonly property var connection: StatusModel.connectionSign({ kind: networkKind, level: wifiLevel, trouble: wifiInternet.trouble,
                                                             cell: cell, showWifi: showWifi, showCell: showCell, searching: searching })
  // A search that has just begun (StatusModel.freshSearch) gets 30 s before
  // the sign's cross and the card's "no calls" say that there is no network.
  property bool searching: false
  property string cellState: ""
  onCellChanged: {
    var now = cell ? String(cell.state) : ""
    if (now === cellState) return
    searching = StatusModel.freshSearch(cellState, now)
    cellState = now
    if (searching) searchEnd.restart()
    else searchEnd.stop()
  }
  Timer { id: searchEnd; interval: 30000; onTriggered: root.searching = false }

  // The mobile network, from ModemManager's API through
  // bin/omamobile-cell-watch (omamobile-mmd serves it on the Pixel 7 Pro).
  // No modem, no icon. With the icon hidden (bar.statusIcons.cell false)
  // the watcher is not run.
  property var cell: null
  readonly property string cellGlyph: StatusModel.cellGlyph(cell)
  readonly property string cellText: StatusModel.cellText(cell)

  Process {
    id: cellWatch
    command: ["omamobile-cell-watch"]
    // Driven from showCell below, not bound: the restart timer sets
    // running, which would break a binding.
    stdout: SplitParser {
      onRead: function(line) {
        var c = StatusModel.parseCell(line)
        if (c) root.cell = c
      }
    }
    onExited: { root.cell = null; if (root.showCell) cellRestart.restart() }
  }
  Timer { id: cellRestart; interval: 5000; onTriggered: if (root.showCell) cellWatch.running = true }
  onShowCellChanged: { if (!showCell) cellRestart.stop(); cellWatch.running = showCell }
  Component.onCompleted: cellWatch.running = showCell

  // A call in progress: a chip with its time beside the clock. omatel's
  // agent through bin/omamobile-call-watch --observe (the call card runs
  // the waking, name-holding copy).
  property string callLine: ""
  property double nowMs: Date.now()
  readonly property string callChip: StatusModel.callChip(callLine, nowMs) || ""

  Process {
    id: callWatch
    command: ["omamobile-call-watch", "--observe"]
    running: true
    stdout: SplitParser { onRead: function(line) { root.callLine = String(line) } }
    onExited: { root.callLine = ""; callRestart.restart() }
  }
  Timer { id: callRestart; interval: 5000; onTriggered: callWatch.running = true }
  Timer {
    interval: 1000
    repeat: true
    running: root.callChip !== "" || root.recStarted > 0 || root.timerChip !== ""
    onTriggered: root.nowMs = Date.now()
  }

  // Screen recording (omamobile-screenrecord): its state directory holds
  // "started" (epoch seconds) while a recording runs. A red chip with the
  // time shows beside the clock; a tap stops and saves. Read through a
  // watched file, re-read every 2 s while recording and every 60 s idle
  // (a file read, no process), in case a watch misses the create/delete.
  // Ensure the state directory exists before FileView starts watching:
  // Quickshell's watch never fires if the directory is missing at startup.
  readonly property string recStateDir: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omamobile-screenrecord"
  property bool recDirReady: false
  Process {
    id: recDirInit
    command: ["mkdir", "-p", "-m", "0700", root.recStateDir]
    running: true
    onExited: { root.recDirReady = true; recFile.reload() }
  }
  property double recStarted: 0
  readonly property string recChip: recStarted > 0 ? StatusModel.recChip(recStarted, nowMs) : ""
  FileView {
    id: recFile
    path: root.recDirReady ? (root.recStateDir + "/started") : ""
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { var n = parseInt(String(text()).trim(), 10); root.recStarted = isNaN(n) ? 0 : n }
    onLoadFailed: root.recStarted = 0
  }
  Timer {
    interval: root.recStarted > 0 ? 2000 : 60000
    repeat: true
    running: true
    onTriggered: recFile.reload()
  }

  // A running timer (quick settings' Timer tile): its time left in a chip
  // beside the clock; a tap opens the timer's page. The file is watched, and
  // read again as the clock's minute changes, in case its directory is new.
  property double timerEnd: 0
  readonly property string timerChip: TimerModel.left(timerEnd, nowMs)
  FileView {
    id: timerFile
    path: Quickshell.env("HOME") + TimerModel.FILE
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.nowMs = Date.now(); root.timerEnd = TimerModel.endOf(text()) }
    onLoadFailed: root.timerEnd = 0
  }
  Connections {
    target: clock
    function onDateChanged() { root.nowMs = Date.now(); timerFile.reload(); awakeFile.reload() }
  }

  // Stay awake, in a chip: the minutes left when it has an end (a long press on
  // its tile), else only the cup; a tap opens its page. Counted with the clock's
  // minute, not by the second. Its timer doesn't outlive a restart of the phone,
  // so at the bar's start and when the end has passed "due" sees to it.
  property double awakeEnd: 0
  property bool awakeOn: false
  property bool awakeSeen: false
  readonly property string awakeChip: awakeOn ? TimerModel.minutesLeft(awakeEnd, nowMs) : ""
  FileView {
    id: awakeFile
    path: Quickshell.env("HOME") + TimerModel.AWAKE_ON
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.nowMs = Date.now()
      root.awakeEnd = TimerModel.awakeEnd(text())
      root.awakeOn = true
      if (root.awakeEnd > 0 && (!root.awakeSeen || root.awakeEnd <= root.nowMs))
        Quickshell.execDetached(["sh", decodeURIComponent(String(Qt.resolvedUrl("../omamobile.quicksettings/tile-action.sh")).replace(/^file:\/\//, "")), "stay-awake", "due"])
      root.awakeSeen = true
    }
    onLoadFailed: { root.awakeOn = false; root.awakeEnd = 0; root.awakeSeen = true }
  }

  // A recording whose watchers were killed leaves its chip and sound link.
  Timer { interval: 3000; running: true; onTriggered: Quickshell.execDetached(["omamobile-screenrecord", "tidy"]) }

  // A fullscreen window (a video, a game) covers the bar and its red chip.
  // While one is up a red dot in the top right corner says that a recording
  // runs. It takes no touch. As omamobile.back finds a fullscreen window, but
  // only while recording.
  property int hyprRevision: 0
  readonly property bool fullscreenOnScreen: {
    var revision = hyprRevision
    var workspace = Hyprland.focusedWorkspace
    var windows = workspace && workspace.toplevels ? workspace.toplevels.values : []
    for (var i = 0; i < windows.length; i++)
      if ((Number((windows[i].lastIpcObject || {}).fullscreen) & 2) !== 0) return true
    return false
  }
  onRecStartedChanged: if (recStarted > 0) hyprRefresh.restart()
  Connections {
    target: Hyprland
    enabled: root.recStarted > 0
    function onRawEvent(event) {
      switch (event.name) {
      case "fullscreen": case "openwindow": case "closewindow": case "movewindowv2":
      case "activewindowv2": case "workspacev2": case "focusedmonv2":
        hyprRefresh.restart()
      }
    }
  }
  Timer {
    id: hyprRefresh
    interval: 100
    onTriggered: { Hyprland.refreshToplevels(); hyprSettle.restart() }
  }
  Timer {
    id: hyprSettle
    interval: 250
    onTriggered: root.hyprRevision++
  }
  LazyLoader {
    active: root.recStarted > 0 && root.fullscreenOnScreen
    PanelWindow {
      objectName: "recDot"
      anchors { top: true; right: true }
      margins { top: Style.space(18); right: Style.space(18) }
      implicitWidth: Style.space(12)
      implicitHeight: Style.space(12)
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "omamobile-recording"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region {}
      Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "#d32f2f"
        border.width: 1
        border.color: "white"
      }
    }
  }

  // A program uses the microphone or a camera (InUse.qml): a green sign after
  // the clock, over everything: a fullscreen app and the lock screen too
  // (hypr/phone.lua, above_lock 1). It takes no touch; in the bar a tap at its
  // place opens a card with the programs' names, which the lock never shows.
  InUse { id: inUse; callLine: root.callLine }
  property real useX: 0
  readonly property bool useBoth: inUse.microphone && inUse.camera
  readonly property real useWidth: Style.space(useBoth ? 44 : 28)
  property var useLines: []
  Timer { id: useCardEnd; interval: 5000; onTriggered: root.useLines = [] }
  Variants {
    model: inUse.active ? Quickshell.screens : []
    PanelWindow {
      required property var modelData
      objectName: "useWindow"
      screen: modelData
      anchors { top: true; left: true }
      margins { top: Math.round((root.barSize - implicitHeight) / 2); left: Math.round(root.useX) }
      implicitWidth: root.useWidth
      implicitHeight: Math.round(root.barSize * 0.5)
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "omamobile-in-use"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      mask: Region {}
      Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "#1e9e53"
        Row {
          anchors.centerIn: parent
          spacing: Style.spacing.xs
          Text { visible: inUse.microphone; textFormat: Text.PlainText; text: String.fromCodePoint(0xF036C); color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body }
          Text { visible: inUse.camera; textFormat: Text.PlainText; text: String.fromCodePoint(0xF0100); color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body }
        }
      }
    }
  }
  LazyLoader {
    active: root.useLines.length > 0
    PanelWindow {
      objectName: "useCard"
      anchors { top: true; left: true }
      margins { top: root.barSize + Style.space(6); left: Style.space(8) }
      implicitWidth: useText.implicitWidth + Style.spacing.xl * 2
      implicitHeight: useText.implicitHeight + Style.spacing.xl * 2
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.namespace: "omamobile-in-use-card"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      Rectangle {
        anchors.fill: parent
        radius: Style.cornerRadius
        color: root.background
        border.width: 1
        border.color: "#1e9e53"
        Text {
          id: useText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "In use now\n" + root.useLines.join("\n")
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
        }
        MouseArea { anchors.fill: parent; onClicked: root.useLines = [] }
      }
    }
  }

  // Unread notifications: the files in Omarchy's notification history newer
  // than the newest one the quick-settings shade has shown. The history is
  // a directory of <timestamp>-<id>.json files (the notification service
  // has no count to read through the host's proxy), watched through
  // FolderListModel's file system watcher rather than polled. The shade
  // writes its mark to notifications-seen and tells this bar by IPC.
  readonly property string notificationsHistory: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/history"
  // Omarchy 4.5 keeps the history in one file in the directory above,
  // history.json (StatusModel.unreadStored); while it exists, it is what
  // the count reads. The service replaces it with rename(2), which a watch
  // can miss, so it is also re-read now and then.
  readonly property string notificationsStore: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/history.json"
  property bool storeLayout: false
  property double seenStamp: 0
  property int unread: 0

  FolderListModel {
    id: historyFiles
    folder: "file://" + root.notificationsHistory
    nameFilters: ["*.json"]
    showDirs: false
    showDotAndDotDot: false
    showHidden: false
    sortField: FolderListModel.Unsorted
    onCountChanged: Qt.callLater(root.countUnread)
    onStatusChanged: Qt.callLater(root.countUnread)
  }

  // A file replaced by another (history trimmed to ten) keeps the count.
  Connections {
    target: historyFiles
    function onRowsInserted() { Qt.callLater(root.countUnread) }
    function onRowsRemoved() { Qt.callLater(root.countUnread) }
    function onModelReset() { Qt.callLater(root.countUnread) }
    function onDataChanged() { Qt.callLater(root.countUnread) }
  }

  FileView {
    id: historyStore
    path: root.notificationsStore
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: { root.storeLayout = true; Qt.callLater(root.countUnread) }
    onLoadFailed: { root.storeLayout = false; Qt.callLater(root.countUnread) }
  }

  Timer { interval: 30000; repeat: true; running: root.storeLayout; onTriggered: historyStore.reload() }

  function countUnread() {
    if (storeLayout) {
      unread = StatusModel.unreadStored(historyStore.text(), seenStamp)
      return
    }
    var names = []
    for (var i = 0; i < historyFiles.count; i++) names.push(historyFiles.get(i, "fileName"))
    unread = StatusModel.unreadCount(names, seenStamp)
  }

  // The notification service makes the directory when it starts; if the
  // bar got there first, watch it again once it can exist.
  function rewatchHistory() {
    historyStore.reload()
    if (historyFiles.count > 0) return
    historyFiles.folder = ""
    historyFiles.folder = "file://" + root.notificationsHistory
  }

  Timer { interval: 15000; running: true; onTriggered: root.rewatchHistory() }

  function markSeen(value) {
    var stamp = StatusModel.parseStamp(value)
    if (stamp > seenStamp) seenStamp = stamp
    rewatchHistory()
    countUnread()
  }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omamobile/notifications-seen"
    printErrors: false
    watchChanges: true
    onLoaded: root.markSeen(text())
    onFileChanged: reload()
  }

  readonly property var btAdapter: Bluetooth.defaultAdapter
  readonly property bool bluetoothConnected: {
    var devices = Bluetooth.devices ? Bluetooth.devices.values : []
    for (var i = 0; i < devices.length; i++)
      if (devices[i] && devices[i].connected) return true
    return false
  }

  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!battery && battery.isPresent === true
  readonly property int batteryPercent: hasBattery ? Math.round(battery.percentage * 100) : -1
  readonly property bool charging: hasBattery && battery.state === UPowerDeviceState.Charging

  // The battery saver hears of each new percentage and of the cable: it goes on and off by itself at the levels set.
  readonly property string saverNews: hasBattery ? batteryPercent + " " + (UPower.onBattery ? "off" : "on") : ""
  onSaverNewsChanged: if (saverNews !== "") saverTell.restart()
  Timer {
    id: saverTell
    interval: 3000
    onTriggered: {
      if (root.saverNews === "") return
      var news = root.saverNews.split(" ")
      // The cable came or went and is back as it was: the news read the same, but Omarchy has set its own profile meanwhile
      if (root.cableMoved && root.cableTold === news[1]) news.push("moved")
      root.cableMoved = false
      root.cableTold = news[1]
      Quickshell.execDetached(["omamobile-saver", "level"].concat(news))
    }
  }
  property bool cableMoved: false
  property string cableTold: ""
  Connections {
    target: UPower
    function onOnBatteryChanged() { root.cableMoved = true; saverTell.restart() }
  }

  // ------------------------------------------------- Omarchy's power panel
  // A tap on the battery opens Omarchy's own power panel (plugins/panels/power,
  // the popup omarchy.bar opens on a click on its battery icon), loaded from
  // Omarchy's shell, with the few bar calls its popup makes answered here.
  readonly property color barForeground: foreground
  property var activePopout: null
  property var clickTargets: []
  function barSizeFor(screenName) { return barSize }
  function requestPopout(owner) {
    if (activePopout === owner) return
    if (activePopout && "close" in activePopout) activePopout.close()
    activePopout = owner
  }
  function releasePopout(owner) { if (activePopout === owner) activePopout = null }
  function notePopoutCard(card) {}
  function popoutCardFor(owner) { return null }
  function targetBelongsToWindow(target, window) {
    return !!target && !!window && !!target.QsWindow && target.QsWindow.window === window
  }
  function switchPanelFrom(owner, direction) { return false }
  // Omarchy's widget buttons ask the bar for a tooltip; a touch bar shows none.
  readonly property bool foregroundAnimationEnabled: false
  function showTooltip() {}
  function hideTooltip() {}
  function run(command) { Quickshell.execDetached(["sh", "-c", String(command)]) }

  // ---------------------------------------------------------------- host API

  // The host calls these on whatever bar is active. A phone bar hosts no
  // widget panels, so every per-widget route answers "not here".
  function summonBarWidget(id) { return false }
  function hideBarWidget(id) { return false }
  function isBarWidgetOpen(id) { return false }
  function panelWidgetIdAt(section, index) { return "" }
  function debugBarGeometry() { return [{ position: position, size: barSize }] }

  function openQuickSettings() {
    if (shell && typeof shell.summon === "function")
      shell.summon(quickSettingsId, JSON.stringify({ source: "bar" }))
  }

  function toggleQuickSettings() {
    if (shell && typeof shell.toggle === "function")
      shell.toggle(quickSettingsId, JSON.stringify({ source: "bar" }))
  }

  // IPC for scripts and tests: `omarchy-shell omamobile.bar pullDown`. No
  // gesture or key binds it yet (docs/TOUCH-PLAN.md 1.2 and 3.7).
  IpcHandler {
    target: "omamobile.bar"

    function pullDown(): string {
      root.openQuickSettings()
      return "ok"
    }

    function toggleQuickSettings(): string {
      root.toggleQuickSettings()
      return "ok"
    }

    // Quick settings' shade calls this with the newest notification it has
    // shown; returns how many are still unread.
    function notificationsSeen(stamp: string): string {
      root.markSeen(stamp)
      return String(root.unread)
    }

    function unread(): string {
      return String(root.unread)
    }
  }

  // The connection sign's card, loaded where the sign is.
  Component {
    id: connectionPanel
    ConnectionPanel {
      bar: root
      opacity: 0
      card: StatusModel.connectionCard({ kind: root.networkKind, trouble: wifiInternet.trouble, wifiEnabled: Networking.wifiEnabled,
                                         name: root.wifiNetwork ? root.wifiNetwork.name : "", cell: root.cell, searching: root.searching })
      wifiGlyph: root.networkIcon
      mobileGlyph: root.cellGlyph
    }
  }

  // ---------------------------------------------------------------- surface

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: barWindow

      required property var modelData
      screen: modelData

      anchors { top: true; left: true; right: true }
      implicitHeight: root.barSize
      exclusionMode: ExclusionMode.Auto
      color: root.background
      WlrLayershell.namespace: "omarchy-bar"
      WlrLayershell.layer: WlrLayer.Top

      // Above the strip's touch area (below), so the call chip takes its
      // own taps; nothing else in here handles touches, so the rest still
      // reaches the pull-down.
      Item {
        z: 1
        anchors.fill: parent
        anchors.leftMargin: root.insetLeft
        anchors.rightMargin: root.insetRight

        Text {
          id: clockText
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: Qt.formatDateTime(clock.date, root.clockFormat)
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        // The time card (TimePanel.qml), unseen but for its popup, opened by a
        // tap on the clock; a pull still opens quick settings.
        Loader {
          id: timeCard
          anchors.fill: clockText
          active: root.cardsOnTap
          sourceComponent: TimePanel { bar: root; opacity: 0 }
        }

        MouseArea {
          x: clockText.x - Style.space(8)
          // Nothing past the clock's right edge: the unread count and the
          // call chip sit there and take their own taps.
          width: clockText.width + Style.space(8)
          height: parent.height
          enabled: root.cardsOnTap
          property real pressY: 0
          property bool pulled: false
          onPressed: function(mouse) { pressY = mouse.y; pulled = false }
          onPositionChanged: function(mouse) {
            if (!pulled && mouse.y - pressY > Style.space(14)) { pulled = true; root.openQuickSettings() }
          }
          onClicked: if (!pulled && timeCard.item) timeCard.item.toggle()
          function triggerPress(button) { if (timeCard.item) timeCard.item.toggle() }
          Component.onCompleted: root.clickTargets = root.clickTargets.concat([this])
          Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== this }, this)
        }

        // Room for the microphone and camera sign, right after the clock so
        // that no chip moves it; the sign itself is drawn by useWindow above,
        // which takes no touch. A tap here says who it is.
        Item {
          id: useSign
          objectName: "useSign"
          anchors.left: clockText.right
          anchors.leftMargin: inUse.active ? Style.spacing.lg : 0
          anchors.verticalCenter: parent.verticalCenter
          width: inUse.active ? root.useWidth : 0
          height: parent.height
          z: 2
          Binding { target: root; property: "useX"; value: root.insetLeft + clockText.width + Style.spacing.lg }
          MouseArea {
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            enabled: inUse.active
            onClicked: { root.useLines = inUse.lines; useCardEnd.restart() }
          }
        }

        // The call in progress, beside the clock; a tap opens the Phone
        // app's in-call screen (the bar is never shown over the lock).
        Rectangle {
          id: callChipPill
          objectName: "callChip"
          visible: root.callChip !== ""
          z: 2
          anchors.left: useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          height: Math.round(root.barSize * 0.66)
          width: chipRow.implicitWidth + Style.spacing.lg * 2
          radius: height / 2
          color: chipTap.pressed ? Qt.darker("#1e9e53", 1.2) : "#1e9e53"

          Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: Style.spacing.xs
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: String.fromCodePoint(0xF03F2); color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.callChip; color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
          }

          // The bar's full height (44 px), not the 29 px pill, so a tap
          // just above or below the chip opens the call, not quick settings.
          MouseArea {
            id: chipTap
            anchors.centerIn: parent
            width: parent.width
            height: Math.max(parent.height, root.barSize)
            onClicked: Quickshell.execDetached(["omaphone", "--in-call"])
          }
        }

        // Notifications not yet seen in the quick-settings shade: a count in
        // an accent pill, beside the clock (after the call chip). Not in the
        // right-hand row: that row grows leftwards with every glyph, and on a
        // phone with Bluetooth, a modem, Wi-Fi and the battery's percentage
        // its first item ended under the camera cutout. The strip's tap
        // opens the shade.
        Rectangle {
          id: unreadPill
          objectName: "unreadNotifications"
          visible: root.showUnread && root.unread > 0
          anchors.left: callChipPill.visible ? callChipPill.right : useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          height: Math.max(18, Math.round(root.barSize * 0.45))
          width: Math.max(height, unreadText.implicitWidth + Style.spacing.md * 2)
          radius: height / 2
          color: Commons.Color.accent

          Text {
            id: unreadText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: String(root.unread)
            color: root.background
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
          }
        }

        // A screen recording in progress: a red chip with its time, after the
        // unread count when that shows (else they would draw on one spot); a tap
        // stops it (the file is saved and a notification offers Open).
        Rectangle {
          id: recChipPill
          objectName: "recChip"
          visible: root.recChip !== ""
          z: 2
          anchors.left: unreadPill.visible ? unreadPill.right : callChipPill.visible ? callChipPill.right : useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          height: Math.round(root.barSize * 0.66)
          width: recRow.implicitWidth + Style.spacing.lg * 2
          radius: height / 2
          color: recTap.pressed ? Qt.darker("#d32f2f", 1.2) : "#d32f2f"

          Row {
            id: recRow
            anchors.centerIn: parent
            spacing: Style.spacing.xs
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: String.fromCodePoint(0xF044A); color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.recChip; color: "white"; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
          }

          MouseArea {
            id: recTap
            anchors.centerIn: parent
            width: parent.width
            height: Math.max(parent.height, root.barSize)
            onClicked: Quickshell.execDetached(["omamobile-screenrecord", "stop"])
          }
        }

        Rectangle {
          id: timerChipPill
          objectName: "timerChip"
          visible: root.timerChip !== ""
          z: 2
          anchors.left: recChipPill.visible ? recChipPill.right : unreadPill.visible ? unreadPill.right : callChipPill.visible ? callChipPill.right : useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          height: Math.round(root.barSize * 0.66)
          width: timerRow.implicitWidth + Style.spacing.lg * 2
          radius: height / 2
          color: timerTap.pressed ? Qt.darker(Commons.Color.accent, 1.2) : Commons.Color.accent

          Row {
            id: timerRow
            anchors.centerIn: parent
            spacing: Style.spacing.xs
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: String.fromCodePoint(0xF051B); color: root.background; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.timerChip; color: root.background; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
          }

          MouseArea {
            id: timerTap
            anchors.centerIn: parent
            width: parent.width
            height: Math.max(parent.height, root.barSize)
            onClicked: Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.quicksettings", "{\"page\":\"timer\"}"])
          }
        }

        // Stay awake, with the minutes left if it ends. The other chips come first: no room for two before the camera.
        Rectangle {
          id: awakeChipPill
          objectName: "awakeChip"
          visible: root.awakeOn && !callChipPill.visible && !recChipPill.visible && !timerChipPill.visible
          z: 2
          anchors.left: unreadPill.visible ? unreadPill.right : useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          height: Math.round(root.barSize * 0.66)
          width: awakeRow.implicitWidth + Style.spacing.lg * 2
          radius: height / 2
          color: awakeTap.pressed ? Qt.darker(Commons.Color.accent, 1.2) : Commons.Color.accent

          Row {
            id: awakeRow
            anchors.centerIn: parent
            spacing: Style.spacing.xs
            Text { anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: String.fromCodePoint(0xF0176); color: root.background; font.family: root.fontFamily; font.pixelSize: Style.font.body }
            Text { visible: root.awakeChip !== ""; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: root.awakeChip; color: root.background; font.family: root.fontFamily; font.pixelSize: Style.font.body; font.bold: true }
          }

          MouseArea {
            id: awakeTap
            anchors.centerIn: parent
            width: parent.width
            height: Math.max(parent.height, root.barSize)
            onClicked: Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.quicksettings", "{\"page\":\"stay-awake\"}"])
          }
        }

        // The network's speed, down over up, last in the row so that its coming and going moves nothing. A call's,
        // recording's or timer's chip needs the room before the camera, and so do Stay awake's minutes: no speed then.
        Column {
          id: speedText
          objectName: "speed"
          visible: meter.speedShown && !callChipPill.visible && !recChipPill.visible && !timerChipPill.visible && root.awakeChip === ""
          anchors.left: awakeChipPill.visible ? awakeChipPill.right : unreadPill.visible ? unreadPill.right : useSign.right
          anchors.leftMargin: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          Text { textFormat: Text.PlainText; text: meter.down; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Readable.px(Style.font.caption) }
          Text { textFormat: Text.PlainText; text: meter.up; color: root.foreground; font.family: root.fontFamily; font.pixelSize: Readable.px(Style.font.caption) }
        }

        Row {
          id: status
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xl

          StatusGlyph {
            visible: root.showDnd && root.doNotDisturb
            text: "󰂛"
          }

          Item {
            visible: root.showBluetooth && !!root.btAdapter && root.btAdapter.enabled
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: bluetoothGlyph.implicitWidth
            implicitHeight: barWindow.height

            StatusGlyph {
              id: bluetoothGlyph
              text: root.bluetoothConnected ? "󰂱" : "󰂯"
            }

            // Omarchy's bluetooth panel, unseen but for its popup.
            Loader {
              id: bluetoothPanel
              anchors.fill: parent
              active: root.cardsOnTap
              source: "file://" + root.omarchyPath + "/shell/plugins/panels/bluetooth/Panel.qml"
              onLoaded: { item.bar = root; item.opacity = 0 }
            }

            // With bar.cardsOnTap, a tap opens the card; a pull opens quick settings.
            MouseArea {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(8)
              anchors.rightMargin: -Style.space(8)
              enabled: root.cardsOnTap
              property real pressY: 0
              property bool pulled: false
              onPressed: function(mouse) { pressY = mouse.y; pulled = false }
              onPositionChanged: function(mouse) {
                if (!pulled && mouse.y - pressY > Style.space(14)) { pulled = true; root.openQuickSettings() }
              }
              onClicked: if (!pulled && bluetoothPanel.item) bluetoothPanel.item.toggle()
              function triggerPress(button) { if (bluetoothPanel.item) bluetoothPanel.item.toggle() }
              Component.onCompleted: root.clickTargets = root.clickTargets.concat([this])
              Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== this }, this)
            }
          }

          Item {
            visible: root.showCell && !root.oneSign && root.cellGlyph !== ""
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: cellRow.implicitWidth
            implicitHeight: barWindow.height

            Row {
              id: cellRow
              spacing: Style.spacing.xs
              anchors.verticalCenter: parent.verticalCenter
              opacity: root.cell && root.cell.state === "searching" ? 0.55 : 1

              StatusGlyph { text: root.cellGlyph }
              Text {
                visible: text !== ""
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: root.cellText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.bold: true
              }
            }

            // The mobile network card (CellularPanel.qml), unseen but for its popup.
            Loader {
              id: cellCard
              anchors.fill: parent
              active: root.cardsOnTap && !root.oneSign
              sourceComponent: CellularPanel { bar: root; glyph: root.cellGlyph; opacity: 0 }
            }

            // With bar.cardsOnTap, a tap opens the card; a pull opens quick settings.
            MouseArea {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(8)
              anchors.rightMargin: -Style.space(8)
              enabled: root.cardsOnTap
              property real pressY: 0
              property bool pulled: false
              onPressed: function(mouse) { pressY = mouse.y; pulled = false }
              onPositionChanged: function(mouse) {
                if (!pulled && mouse.y - pressY > Style.space(14)) { pulled = true; root.openQuickSettings() }
              }
              onClicked: if (!pulled && cellCard.item) cellCard.item.toggle()
              function triggerPress(button) { if (cellCard.item) cellCard.item.toggle() }
              Component.onCompleted: root.clickTargets = root.clickTargets.concat([this])
              Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== this }, this)
            }
          }

          Item {
            visible: root.showWifi && !root.oneSign && root.networkIcon !== ""
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: networkGlyph.implicitWidth
            implicitHeight: barWindow.height

            StatusGlyph {
              id: networkGlyph
              text: root.networkIcon
              opacity: root.networkKind === "off" || root.networkKind === "disconnected" ? 0.55 : 1
            }

            // Omarchy's network panel, unseen but for its popup.
            Loader {
              id: networkPanel
              anchors.fill: parent
              active: root.cardsOnTap && !root.oneSign
              source: "file://" + root.omarchyPath + "/shell/plugins/panels/network/Panel.qml"
              onLoaded: { item.bar = root; item.opacity = 0 }
            }

            // With bar.cardsOnTap, a tap opens the card; a pull opens quick settings.
            MouseArea {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(8)
              anchors.rightMargin: -Style.space(8)
              enabled: root.cardsOnTap
              property real pressY: 0
              property bool pulled: false
              onPressed: function(mouse) { pressY = mouse.y; pulled = false }
              onPositionChanged: function(mouse) {
                if (!pulled && mouse.y - pressY > Style.space(14)) { pulled = true; root.openQuickSettings() }
              }
              onClicked: if (!pulled && networkPanel.item) networkPanel.item.toggle()
              function triggerPress(button) { if (networkPanel.item) networkPanel.item.toggle() }
              Component.onCompleted: root.clickTargets = root.clickTargets.concat([this])
              Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== this }, this)
            }
          }

          // Wi-Fi and the mobile network in one (bar.connectionSign). Above its
          // neighbours, so that its tap area keeps its 44 px beside the battery's.
          ConnectionItem {
            id: connectionItem
            objectName: "connectionItem"
            visible: root.oneSign && !root.allInOne && (root.connection.top !== "" || root.connection.bottom !== "")
            z: 1
            anchors.verticalCenter: parent.verticalCenter
            height: barWindow.height
            sign: root.connection
            foreground: root.foreground
            urgent: root.urgent
            fontFamily: root.fontFamily
            onPulled: root.openQuickSettings()
            onTapped: if (connectionCard.item) connectionCard.item.toggle()
            Component.onCompleted: root.clickTargets = root.clickTargets.concat([connectionItem.area])
            Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== connectionItem.area })

            Loader {
              id: connectionCard
              anchors.fill: parent
              active: root.oneSign && !root.allInOne
              sourceComponent: connectionPanel
            }
          }

          Item {
            visible: root.hasBattery && !root.allInOne
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: batteryItem.implicitWidth
            implicitHeight: barWindow.height

            // The charging bolt shows in every style (BatteryIndicator).
            BatteryIndicator {
              id: batteryItem
              objectName: "battery"
              anchors.verticalCenter: parent.verticalCenter
              style: root.batteryStyle
              percent: root.batteryPercent
              watts: meter.wattText
              ringNumber: root.ringLook.number
              ringBolt: root.ringLook.bolt
              ringEmptiesClockwise: root.ringLook.emptiesClockwise
              charging: root.charging
              full: root.hasBattery && root.battery.state === UPowerDeviceState.FullyCharged
              foreground: root.foreground
              background: root.background
              urgent: root.urgent
              fontFamily: root.fontFamily
              iconPx: Style.font.iconLarge
              textPx: Style.font.body
              barSize: root.barSize
            }

            // Omarchy's power panel, unseen but for its popup.
            Loader {
              id: powerPanel
              anchors.fill: parent
              active: root.cardsOnTap && !root.allInOne
              source: "file://" + root.omarchyPath + "/shell/plugins/panels/power/Panel.qml"
              onLoaded: { item.bar = root; item.opacity = 0 }
            }

            // With bar.cardsOnTap, a tap opens the card; a pull opens quick settings.
            MouseArea {
              anchors.fill: parent
              anchors.leftMargin: -Style.space(8)
              anchors.rightMargin: -Style.space(8)
              enabled: root.cardsOnTap
              property real pressY: 0
              property bool pulled: false
              onPressed: function(mouse) { pressY = mouse.y; pulled = false }
              onPositionChanged: function(mouse) {
                if (!pulled && mouse.y - pressY > Style.space(14)) { pulled = true; root.openQuickSettings() }
              }
              onClicked: if (!pulled && powerPanel.item) powerPanel.item.toggle()
              function triggerPress(button) { if (powerPanel.item) powerPanel.item.toggle() }
              Component.onCompleted: root.clickTargets = root.clickTargets.concat([this])
              Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== this }, this)
            }
          }

          // The connection and the battery in one (bar.signs "all"). Both taps
          // open their cards, whatever bar.cardsOnTap says.
          AllInOne {
            id: allSign
            objectName: "allInOne"
            visible: root.allInOne
            z: 1
            anchors.verticalCenter: parent.verticalCenter
            height: barWindow.height
            sign: root.connection
            percent: root.batteryPercent
            charging: root.charging
            watts: meter.wattText
            emptiesClockwise: root.ringLook.emptiesClockwise
            foreground: root.foreground
            background: root.background
            urgent: root.urgent
            fontFamily: root.fontFamily
            textPx: Style.font.body
            barSize: root.barSize
            scaling: StatusModel.signScale(root.barConfig)
            onPulled: root.openQuickSettings()
            onConnectionTapped: if (allConnectionCard.item) allConnectionCard.item.toggle()
            onBatteryTapped: if (allPowerPanel.item) allPowerPanel.item.toggle()
            Component.onCompleted: root.clickTargets = root.clickTargets.concat([allSign.ringArea, allSign.figuresArea])
            Component.onDestruction: root.clickTargets = root.clickTargets.filter(function(t) { return t !== allSign.ringArea && t !== allSign.figuresArea })

            Loader {
              id: allConnectionCard
              x: allSign.ringItem.x
              width: allSign.ringItem.width
              height: parent.height
              active: root.allInOne
              sourceComponent: connectionPanel
            }
            Loader {
              id: allPowerPanel
              x: allSign.figuresItem.x
              width: allSign.figuresItem.width
              height: parent.height
              active: root.allInOne
              source: "file://" + root.omarchyPath + "/shell/plugins/panels/power/Panel.qml"
              onLoaded: { item.bar = root; item.opacity = 0 }
            }
          }
        }
      }

      // The whole strip is the touch target. A downward pull past a small
      // threshold opens the sheet; a tap toggles it.
      MouseArea {
        id: touch
        anchors.fill: parent
        property real pressY: 0
        property bool pulled: false
        readonly property real pullThreshold: Style.space(14)

        onPressed: function(mouse) { pressY = mouse.y; pulled = false }
        onPositionChanged: function(mouse) {
          if (!pulled && mouse.y - pressY > pullThreshold) {
            pulled = true
            root.openQuickSettings()
          }
        }
        // With bar.cardsOnTap a tap on an empty part does nothing (the items
        // take their own taps); without it the whole strip toggles quick settings.
        onClicked: if (!pulled && !root.cardsOnTap) root.toggleQuickSettings()
      }
    }
  }

  component StatusGlyph: Text {
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.iconLarge
  }
}
