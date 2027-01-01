// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TilesModel.js" as TilesModel
import "TailscaleModel.js" as TailscaleModel
import "TimerModel.js" as TimerModel
import "NotificationsModel.js" as NotificationsModel
import "Readable.js" as Readable
import "MediaModel.js" as MediaModel
import "WifiModel.js" as WifiModel
import "../omamobile.bar" as Bar

// Pull-down quick settings for the phone. The sheet drops from the top edge
// over the status bar, collapsed as on Android: a clock header, the first
// four tiles and brightness. A pull down on the sheet (or a tap on its
// handle) expands it to every tile, a page of eight at a time with a
// sideways swipe between pages, and volume. Tap outside it, swipe it up, or
// press Escape to put it away. The Wi-Fi and Bluetooth tiles' chevrons (or a
// long-press) open the panels in WifiPanel.qml and BluetoothPanel.qml.
//
// Under the sheet, a second card is the notification shade: Omarchy's
// notification history, newest first, with Clear all (NotificationsModel.js);
// a row swipes sideways to take that one notification away (NotificationRow).
// At its top, while a player plays or is paused, the media card (MPRIS:
// MediaSource.qml picks the player, MediaCard.qml draws it).
// The gear in the header opens Omarchy's menu at its root (Settings).
//
// The pencil under the expanded grid enters edit mode: tap a tile to remove
// it, hold and drag one to move it, tap one under "Add tiles" to add it.
// The layout is per user, in ~/.config/omamobile/quicksettings.json
// (TilesModel.js has the format and the default).
//
// On its side (TOUCH-PLAN 2.4: 1040x480) the sheet keeps to the left 58%
// of the width with the shade beside it, the tile grids take as many
// columns as fit 180 px each, and a sheet taller than the screen scrolls.
//
// Backends are the same ones Omarchy's desktop panels drive: Quickshell's
// NetworkManager and BlueZ services, omarchy-bluetooth-power, PipeWire, the
// notification service's do-not-disturb, and brightnessctl for the panel
// backlight. Tiles with no backend on this device render dimmed and do
// nothing; see the STUB notes below.
Item {
  id: root

  // Injected by the host.
  property var shell: null
  property var manifest: null

  property bool opened: false
  readonly property string pluginId: (manifest && manifest.id) || "omamobile.quicksettings"

  // ---------------------------------------------------------------- lifecycle

  // A payload of {"page": "wifi"} or {"page": "bluetooth"} opens that panel
  // instead of the sheet.
  function open(payloadJson) {
    var payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (error) {}
    if (["wifi", "bluetooth", "tailscale", "history", "timer", "reading", "stay-awake"].indexOf(payload.page) >= 0) {
      openPage(payload.page)
      // Let the host finish delivering this open before it hears a hide.
      Qt.callLater(root.dismiss)
      return
    }
    wifiPicker.close()
    bluetoothPanelItem.close()
    tailscalePage.close()
    timerPage.close()
    awakePage.close()
    if (editing) finishEditing()
    expanded = payload.expanded === true
    if (payload.page === "edit") startEditing()
    opened = true
    scheduleOpenRefresh()
  }

  // Open-time reads wait for presentation to settle. Action confirmation
  // reads remain immediate; closing cancels only work not started yet.
  property int openRefreshIndex: -1
  readonly property bool openRefreshMoving: revealAnimation.running || drag.pressed
    || sheetFlick.moving || pager.moving || editFlick.moving || shadeList.moving

  function scheduleOpenRefresh() {
    if (openRefreshIndex < 0) openRefreshIndex = 0
    resumeOpenRefresh()
  }

  function resumeOpenRefresh() {
    openRefreshTimer.stop()
    if (opened && !openRefreshMoving && openRefreshIndex >= 0)
      openRefreshTimer.start()
  }

  function cancelOpenRefresh() {
    openRefreshTimer.stop()
    openRefreshIndex = -1
  }

  function runOpenRefresh() {
    if (!opened || openRefreshMoving || openRefreshIndex < 0) return
    var index = openRefreshIndex++
    switch (index) {
      // Prioritize what is visible immediately on the first screen.
      case 0: refreshNotifications(); break
      case 1: refreshDnd(); break
      case 2: brightness.refresh(); break
      case 3: refreshProbe(); break
      case 4: torch.refresh(); break
      case 5: rotationLock.refresh(); break
      case 6: location.refresh(); break
      case 7: nfc.refresh(); break
      case 8: fingerprint.refresh(); break
      case 9: keyboard.refresh(); break
      case 10: if (!clockFormatRead.running) clockFormatRead.running = true; break
      case 11: if (tailscale.shown) tailscale.refresh(); break
    }
    if (openRefreshIndex >= 12) openRefreshIndex = -1
    else resumeOpenRefresh()
  }

  onOpenRefreshMovingChanged: resumeOpenRefresh()
  onOpenedChanged: { connectingReads = 0; if (!opened) cancelOpenRefresh() }
  Timer {
    id: openRefreshTimer
    interval: 48
    onTriggered: root.runOpenRefresh()
  }

  // "Connecting" on the Mobile data tile ends by itself, so read again while
  // it shows. The sheet stays open when the screen goes off: give up after
  // 20 reads, about a minute, until it is opened again.
  readonly property bool dataConnecting: probed.data === "on" && probed.data_status === "Connecting"
  property int connectingReads: 0
  onDataConnectingChanged: connectingReads = 0
  Timer {
    interval: 3000
    repeat: true
    running: root.opened && !root.openRefreshMoving && root.dataConnecting && root.connectingReads < 20
    onTriggered: { root.connectingReads++; if (!probeProc.running) root.refreshProbe() }
  }

  // Host-initiated close (`shell hide`).
  function close() {
    if (editing) finishEditing()
    confirmClear = false
    openGroups = ({})
    opened = false
  }

  // User-initiated close routes through the host so its open state stays in step.
  function dismiss() {
    if (shell && typeof shell.hide === "function") shell.hide(pluginId)
    else close()
  }

  // One level: out of tile editing first.
  function back() {
    if (!opened) return false
    if (editing) finishEditing()
    else dismiss()
    return true
  }

  // Back closes it directly (BackLink.js): Escape needs the keyboard focus.
  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "quick settings"
      item.handler = function() { return root.back() }
      item.sheet = "omamobile-quicksettings"
      item.sheetOpen = Qt.binding(function() { return root.settled })
      item.active = Qt.binding(function() { return root.opened })
      item.promptName = "shell-password"
      item.promptActive = Qt.binding(function() {
        return (wifiPicker.opened && wifiPicker.sheet === "password")
            || (bluetoothPanelItem.opened && !!bluetoothPanelItem.agentSheet && bluetoothPanelItem.agentSheet.input !== "")
      })
    }
  }

  // `shell call omamobile.quicksettings state` for scripts and tests.
  function state() {
    return JSON.stringify({
      opened: opened,
      expanded: expanded,
      editing: editing,
      tiles: layout,
      wifi: wifi.enabled,
      bluetooth: bluetooth.enabled,
      doNotDisturb: dnd.enabled,
      torch: torch.available ? torch.enabled : null,
      brightness: brightness.available ? brightness.percent : null,
      volume: audio.available ? Math.round(audio.volume * 100) : null,
      wifiPanel: wifiPicker.opened,
      bluetoothPanel: bluetoothPanelItem.opened,
      notifications: notifications.length,
      media: media.player ? { app: MediaModel.appName(media.player), title: String(media.player.trackTitle || ""),
                              playing: MediaModel.playing(media.player) } : null
    })
  }

  // `shell call omamobile.quicksettings notificationRows ''`: the shade's rows
  // as JSON (as last read; the sheet re-reads them when it opens).
  // `clearNotifications ''` is Clear all without its confirming second tap.
  function notificationRows() {
    return JSON.stringify(notifications)
  }

  function clearNotifications() {
    clearAllNotifications()
    return "ok"
  }

  // `dismissNotification <key>`: a swipe away without the finger, for one
  // row by its key (notificationRows lists them).
  function dismissNotification(key) {
    for (var i = 0; i < notifications.length; i++)
      if (notifications[i].key === String(key)) return forgetNotification(notifications[i]) ? "ok" : "none"
    return "none"
  }

  // `shell call omamobile.quicksettings openSettings ''`: the header's gear.
  function openSettings() {
    root.dismiss()
    Quickshell.execDetached(["omarchy-menu", "summon", "root"])
    return "ok"
  }

  // `shell call omamobile.quicksettings openBluetooth ''`: the same as the
  // Bluetooth tile's chevron. `bluetoothPanel ''` returns its state as JSON.
  function openBluetooth() {
    if (!bluetooth.available) return "unavailable"
    openBluetoothPanel()
    return bluetoothPanelItem.snapshot()
  }

  function bluetoothPanel() {
    return bluetoothPanelItem.snapshot()
  }

  // `shell call omamobile.quicksettings openWifi ''`: the same as the tile's
  // chevron. `wifiPanel ''` returns the picker's state as JSON.
  function openWifi() {
    if (!wifi.available) return "unavailable"
    openWifiPanel()
    return wifiPicker.snapshot()
  }

  function wifiPanel() {
    return wifiPicker.snapshot()
  }

  // `shell call omamobile.quicksettings toggleTile <name>`: the same
  // action as tapping a tile (any TilesModel id, shown or not). Returns the
  // new state() or "unknown".
  function toggleTile(name) {
    var target = backends[String(name || "")]
    if (!target) return "unknown"
    if (!target.available) return "unavailable"
    target.toggle()
    return state()
  }

  // `shell call omamobile.quicksettings tiles ''` lists every tile with its
  // state; `setTiles 'wifi torch dnd'` saves a layout (space-separated ids,
  // since qs ipc splits its arguments on commas; unknown ids are dropped),
  // `resetTiles ''` the default.
  function tiles() {
    // What the last probe saw; a new pass starts for the next call.
    if (!opened) { refreshProbe(); torch.refresh() }
    var out = []
    for (var i = 0; i < TilesModel.CATALOG.length; i++) {
      var id = TilesModel.CATALOG[i].id
      var b = backends[id]
      out.push({ id: id, shown: TilesModel.indexOf(layout, id) >= 0, available: !!b && b.available,
                 enabled: !!b && b.enabled, status: b ? b.status : "" })
    }
    return JSON.stringify(out)
  }

  function setTiles(ids) {
    var list = TilesModel.parseList(ids)
    if (!list) return "invalid"
    saveLayout(list)
    return JSON.stringify(layout)
  }

  // `showPage <n>`: the expanded grid's page n (from 0), for scripts and
  // screenshots.
  function showPage(n) {
    expanded = true
    pager.currentIndex = Math.max(0, Math.min(tilePages.length - 1, parseInt(n, 10) || 0))
    return String(pager.currentIndex)
  }

  function resetTiles() {
    saveLayout(TilesModel.defaults())
    return JSON.stringify(layout)
  }

  // Every tile's backend by TilesModel id. Each has available, enabled,
  // status, icon and toggle(); details (a chevron and a page) or longPress
  // (related settings) come with openDetails().
  readonly property var backends: ({
    "wifi": wifi, "bluetooth": bluetooth, "mobile-data": mobileData, "airplane": airplane,
    "hotspot": hotspot, "tailscale": tailscale, "dnd": dnd, "sound": sound, "torch": torch, "rotation-lock": rotationLock,
    "location": location, "nfc": nfc, "battery-saver": batterySaver, "reading": reading, "dark-theme": darkTheme,
    "night-light": nightLight, "stay-awake": stayAwake, "mic": mic, "screenshot": screenshot,
    "screen-record": screenRecord, "fingerprint": fingerprint, "keyboard": keyboard,
    "clipboard": clipboard, "dictation": dictation, "sysmon": sysmon,
    "timer": timer, "sleep-now": sleepNow, "sleep-power": sleepPower
  })

  // ---------------------------------------------------------------- layout

  property bool expanded: false
  property bool editing: false
  property var layout: TilesModel.defaults()
  // Collapsed: the first tiles, in whole rows (four upright at two
  // columns, six on the side at three).
  readonly property var quickTiles: TilesModel.quickRow(layout, Math.ceil(TilesModel.QUICK_COUNT / tileColumns) * tileColumns)
  readonly property var tilePages: TilesModel.pages(layout)
  readonly property var spareTiles: TilesModel.available(layout)

  // HOME, not XDG_CONFIG_HOME: the same place omamobile-set-pin keeps its
  // record, and Omarchy's shell finds shell.json the same way.
  readonly property string configDir: Quickshell.env("HOME") + "/.config/omamobile"
  property string pendingLayoutText: ""

  FileView {
    id: layoutFile
    path: root.configDir + "/quicksettings.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.layout = TilesModel.parseConfig(text())
    onLoadFailed: function(error) { root.layout = TilesModel.defaults() }
    onFileChanged: reload()
  }

  // The directory may not exist yet on a fresh account; write once it does.
  Process {
    id: configDirMake
    command: ["mkdir", "-p", root.configDir]
    onExited: {
      if (root.pendingLayoutText === "") return
      layoutFile.setText(root.pendingLayoutText)
      root.pendingLayoutText = ""
    }
  }

  function saveLayout(next) {
    var clean = TilesModel.sanitize(next)
    if (!TilesModel.sameLayout(clean, layout)) layout = clean
    pendingLayoutText = TilesModel.serialize(clean)
    if (!configDirMake.running) configDirMake.running = true
  }

  function startEditing() {
    editModel.clear()
    for (var i = 0; i < layout.length; i++) editModel.append({ tileId: layout[i] })
    expanded = true
    editing = true
  }

  function editModelLayout() {
    var out = []
    for (var i = 0; i < editModel.count; i++) out.push(editModel.get(i).tileId)
    return out
  }

  function finishEditing() {
    saveLayout(editModelLayout())
    editing = false
  }

  function removeTileAt(index) {
    if (index < 0 || index >= editModel.count) return
    editModel.remove(index, 1)
    saveLayout(editModelLayout())
  }

  function addTile(id) {
    if (TilesModel.indexOf(editModelLayout(), id) >= 0) return
    editModel.append({ tileId: id })
    saveLayout(editModelLayout())
  }

  // Reset throws away the user's arrangement and sits beside Done, so it
  // takes two taps: the first turns it into "Reset?" for a few seconds.
  property bool confirmReset: false
  onEditingChanged: confirmReset = false

  Timer {
    id: disarmReset
    interval: 4000
    onTriggered: root.confirmReset = false
  }

  function requestReset() {
    if (!confirmReset) {
      confirmReset = true
      disarmReset.restart()
      return
    }
    confirmReset = false
    resetLayout()
  }

  function resetLayout() {
    var list = TilesModel.defaults()
    editModel.clear()
    for (var i = 0; i < list.length; i++) editModel.append({ tileId: list[i] })
    saveLayout(list)
  }

  ListModel { id: editModel }

  // Probe once at load so the first open doesn't show every probed tile
  // dimmed while the pass runs, and again a minute later: at a boot the
  // shell starts before ModemManager has found the modem, and the sheet
  // probes again only when it opens, which it can't over the lock, so
  // the tiles' state (and `tiles` below) said "No modem" and "No flash
  // LED" until the first open (a OnePlus 7, 2026-12-19).
  Component.onCompleted: { refreshProbe(); torch.refresh() }
  Timer {
    interval: 60000
    running: true
    onTriggered: { root.refreshProbe(); torch.refresh() }
  }

  // ---------------------------------------------------------------- probed tiles

  // Tiles with no Quickshell service read their state through one shell
  // pass (tile-state.sh) and switch through tile-action.sh, both beside this
  // file. A tap shows its result at once; the next probe confirms it.
  property var probed: ({})
  // When probed was read: what time-relative statuses (Stay awake's
  // "until") are measured from.
  property var probeClock: new Date()
  property var optimistic: ({})

  function scriptPath(name) {
    return decodeURIComponent(String(Qt.resolvedUrl(name)).replace(/^file:\/\//, ""))
  }

  // A read of a tile's state. A tap can come while one is under way (each
  // opening starts them all, and on a phone they take up to a second or two):
  // what it found is then from before the tap. After switching, readAgain()
  // drops that answer (stale) and reads once more; without it the tile went
  // back to its old state, and the next tap switched to what was set already.
  component StateRead: Process {
    property bool stale: false
    function read() { if (!running) { stale = false; running = true } }
    function readAgain() { if (running) stale = true; else read() }
    onExited: if (stale) Qt.callLater(readAgain)
  }

  // A tile's switch. The tile shows a tap at once; one that comes while the
  // last is still being carried out is carried out after it, so the last tap
  // wins, and then the state is read again.
  component SwitchWrite: Process {
    property QtObject tile
    property StateRead reader
    property var switchCommand   // function(on): the command that sets it
    property bool wrote: false
    function toggle() { tile.enabled = !tile.enabled; if (!running) write() }
    function write() {
      wrote = tile.enabled
      command = switchCommand(wrote)
      running = true
    }
    onExited: if (wrote !== tile.enabled) write(); else reader.readAgain()
  }

  function refreshProbe() { probeProc.read() }

  function probedOn(id, key) {
    if (optimistic[id] !== undefined) return optimistic[id]
    return probed[key] === "on"
  }

  function probedHas(key) {
    return probed[key] !== undefined && probed[key] !== "none" && probed[key] !== ""
  }

  function setOptimistic(id, on) {
    var next = {}
    for (var key in optimistic) next[key] = optimistic[key]
    if (on === undefined) delete next[id]
    else next[id] = on
    optimistic = next
  }

  // One action at a time, in order; the probe runs after the last.
  property var actionQueue: []

  function runTileAction(id, on) {
    setOptimistic(id, on)
    actionQueue = actionQueue.concat([[id, on ? "on" : "off"]])
    if (!actionProc.running) nextTileAction()
  }

  function nextTileAction() {
    // (the sound mode sets Do not disturb too)
    if (actionQueue.length === 0) { probeProc.readAgain(); refreshDnd(); return }
    var job = actionQueue[0]
    actionQueue = actionQueue.slice(1)
    actionProc.command = ["sh", scriptPath("tile-action.sh"), job[0], job[1]]
    actionProc.running = true
  }

  StateRead {
    id: probeProc
    command: ["sh", root.scriptPath("tile-state.sh")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (probeProc.stale) return
        root.probeClock = new Date()
        root.probed = TilesModel.parseProbe(text)
        if (!probeLater.running && root.actionQueue.length === 0 && !actionProc.running) root.optimistic = ({})
      }
    }
  }

  Process {
    id: actionProc
    onExited: root.nextTileAction()
  }

  // Detached actions (a recorder that outlives its launcher) check back later.
  Timer {
    id: probeLater
    interval: 1500
    onTriggered: { root.optimistic = ({}); probeProc.readAgain() }
  }

  // Airplane mode: Wi-Fi, Bluetooth and WWAN rfkill switches together, and
  // the radio of a modem that ModemManager drives. The radio behind
  // omamobile-sit is not touched: turning it back on needs a reboot today.
  QtObject {
    id: airplane
    readonly property bool available: root.probedHas("airplane")
    readonly property bool enabled: available && root.probedOn("airplane", "airplane")
    readonly property string icon: enabled ? "󰀝" : "󰀞"
    readonly property string status: !available ? "No radios" : enabled ? "On" : "Off"
    function toggle() { if (available) root.runTileAction("airplane", !enabled) }
  }

  // A Wi-Fi hotspot through NetworkManager. Long-press opens the Wi-Fi panel.
  QtObject {
    id: hotspot
    readonly property bool available: wifi.backendAvailable && !!wifi.device && root.probedHas("hotspot")
    readonly property bool enabled: available && root.probedOn("hotspot", "hotspot")
    readonly property string icon: "󰀂"
    readonly property string status: !available ? "No Wi-Fi radio" : enabled ? "On" : "Off"
    readonly property bool longPress: true
    function toggle() { if (available) root.runTileAction("hotspot", !enabled) }
    function openDetails() { root.openWifiPanel() }
  }

  // Tailscale, through omamobile-tailscale: read every 3 s while the sheet
  // (with this tile in it) or the page is open, never otherwise. Switching
  // and the exit node go through the settings' root helper; a tap never
  // signs in or out.
  QtObject {
    id: tailscale
    property var info: TailscaleModel.parse("")
    property string pending: ""
    property string pendingExit: ""
    // When the switching began: "Turning off…" stays long enough to be read.
    property double since: 0
    // "on" or "off" after a switch, until its old notices are cleared away.
    property string tidy: ""
    property string failure: ""
    function settled() { pending = ""; pendingExit = "" }
    readonly property bool shown: TilesModel.indexOf(root.layout, "tailscale") >= 0
    readonly property bool watched: (root.opened && shown) || tailscalePage.opened
    readonly property bool available: TailscaleModel.usable(info)
    readonly property bool enabled: pending !== "" ? pending === "on" : TailscaleModel.switchedOn(info)
    readonly property bool busy: pending !== "" || info.state === "connecting"
    readonly property string icon: "󰖂"
    readonly property string status: TailscaleModel.status(info, pending)
    readonly property bool details: true
    function openDetails() { root.openPage("tailscale"); root.dismiss() }
    function refresh() { tailscaleRead.read() }
    function toggle() {
      if (!available || tailscaleAct.running) return
      if (info.state === "login" || info.state === "approval") { openDetails(); return }
      pending = enabled ? "off" : "on"
      act(["sh", root.scriptPath("tile-action.sh"), "tailscale", pending])
    }
    function chooseExit(choice) {
      if (tailscaleAct.running) return
      pendingExit = choice
      act(["sh", root.scriptPath("tile-action.sh"), "tailscale-exit", choice])
    }
    function act(command) {
      failure = ""
      tailscaleSaid.stop()
      since = Date.now()
      tailscaleAct.command = command
      tailscaleAct.running = true
    }
  }

  StateRead {
    id: tailscaleRead
    command: ["omamobile-tailscale", "state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (tailscaleAct.running || tailscaleRead.stale) return
        tailscale.info = TailscaleModel.parse(text)
        var left = 1200 - (Date.now() - tailscale.since)
        if (tailscale.pending === "" || left <= 0) tailscale.settled()
        else if (!tailscaleSaid.running) { tailscaleSaid.interval = left; tailscaleSaid.start() }
      }
    }
  }

  Timer { id: tailscaleSaid; onTriggered: tailscale.settled() }

  Process {
    id: tailscaleAct
    onExited: function(exitCode) {
      tailscale.failure = exitCode === 0 ? "" : "That didn't work. What you see here is how it is now."
      tailscaleRead.readAgain()
      if (exitCode === 0 && tailscale.pending !== "") { tailscale.tidy = tailscale.pending; notificationsLater.restart() }
    }
  }

  Timer {
    interval: 3000
    repeat: true
    running: tailscale.watched
    onTriggered: tailscale.refresh()
  }

  TailscalePanel {
    id: tailscalePage
    info: tailscale.info
    pending: tailscale.pending
    pendingExit: tailscale.pendingExit
    failure: tailscale.failure
    onBackRequested: root.backToSheet(tailscalePage)
    onSwitchRequested: tailscale.toggle()
    onExitRequested: function(choice) { tailscale.chooseExit(choice) }
  }

  // Battery saver: omamobile-saver; without it, power-profiles-daemon's power-saver profile.
  QtObject {
    id: batterySaver
    readonly property bool ours: root.probedHas("saver")
    readonly property bool available: ours || root.probedHas("powerprofile")
    readonly property bool enabled: available && (root.optimistic["battery-saver"] !== undefined
      ? root.optimistic["battery-saver"] : ours ? root.probed.saver === "on" : root.probed.powerprofile === "power-saver")
    readonly property string icon: enabled ? "󰂃" : "󰁹"
    readonly property string status: !available ? "No power profiles"
      : ours || root.optimistic["battery-saver"] !== undefined ? (enabled ? "On" : "Off")
      : TilesModel.powerStatus(root.probed.powerprofile)
    function toggle() { if (available) root.runTileAction("battery-saver", !enabled) }
  }

  // Reading mode, for the least power with the screen lit (tile-action.sh reading). A tap switches the kind that stays connected, or
  // whatever is on off. Offline, which is airplane mode too, is only ever chosen on the page behind the chevron.
  QtObject {
    id: reading
    readonly property bool available: root.probedHas("reading")
    readonly property bool switching: root.optimistic["reading"] !== undefined
    readonly property string mode: !available ? "" : switching ? root.optimistic["reading"] : root.probed.reading
    readonly property bool enabled: available && mode !== "off"
    readonly property bool busy: switching
    readonly property string icon: String.fromCodePoint(0xF00BD)
    readonly property string status: TilesModel.readingStatus(mode)
    readonly property bool details: available
    function choose(want) {
      if (!available || (want !== "on" && want !== "offline" && want !== "off")) return
      root.setOptimistic("reading", want)
      root.actionQueue = root.actionQueue.concat([["reading", want]])
      if (!actionProc.running) root.nextTileAction()
    }
    function toggle() { choose(enabled ? "off" : "on") }
    function openDetails() { root.openPage("reading"); root.dismiss() }
  }

  ReadingPanel {
    id: readingPage
    mode: reading.mode
    busy: reading.switching
    foreground: root.foreground
    onChosen: function(want) { reading.choose(want) }
    onBackRequested: { close(); if (root.shell && typeof root.shell.summon === "function") root.shell.summon(root.pluginId, "{}") }
  }

  // Dark theme: swaps between the last light and last dark Omarchy theme.
  // Long-press opens Omarchy's theme picker.
  QtObject {
    id: darkTheme
    readonly property bool available: root.probedHas("theme_mode")
    readonly property bool enabled: available && (root.optimistic["dark-theme"] !== undefined
      ? root.optimistic["dark-theme"] : root.probed.theme_mode !== "light")
    readonly property string icon: enabled ? "󰖔" : "󰖙"
    readonly property string status: !available ? "No theme" : TilesModel.themeName(root.probed.theme_name) || (enabled ? "On" : "Off")
    readonly property bool longPress: true
    function toggle() { if (available) root.runTileAction("dark-theme", !enabled) }
    function openDetails() {
      root.dismiss()
      Quickshell.execDetached(["omarchy-theme-switcher"])
    }
  }

  // Night light through Omarchy's hyprsunset toggle.
  QtObject {
    id: nightLight
    readonly property bool available: root.probedHas("nightlight")
    readonly property bool enabled: available && root.probedOn("night-light", "nightlight")
    readonly property string icon: "󰌵"
    readonly property string status: !available ? "No hyprsunset" : enabled ? "On" : "Off"
    function toggle() { if (available) root.runTileAction("night-light", !enabled) }
  }

  // Stay awake: Omarchy's idle indicator, which keeps the screen on and
  // the phone out of sleep (omamobile-sleepd refuses while it is on).
  QtObject {
    id: stayAwake
    readonly property bool available: root.probedHas("stayawake")
    readonly property bool enabled: available && root.probedOn("stay-awake", "stayawake")
    readonly property string icon: "󰅶"
    // A tap is on for as long as Settings says (1 hour; the clock stands
    // still on the cable), a long press for 30 more minutes (from the end
    // already set, up to 4 hours). Then the phone may sleep.
    readonly property real until: enabled ? Number(root.probed.stayawake_until || 0) : 0
    readonly property string status: TilesModel.stayAwakeStatus(enabled, until, root.probeClock)
    readonly property bool longPress: available
    function toggle() { if (available) root.runTileAction("stay-awake", !enabled) }
    property double now: Date.now()
    onUntilChanged: now = Date.now()   // an older clock would say 31 minutes
    function always() {
      root.setOptimistic("stay-awake", true)
      root.actionQueue = root.actionQueue.concat([["stay-awake", "always"]])
      if (!actionProc.running) root.nextTileAction()
    }
    // Also before the first read of the state: its page is a tap away then.
    function openDetails() {
      root.setOptimistic("stay-awake", true)
      root.actionQueue = root.actionQueue.concat([["stay-awake", "more"]])
      if (!actionProc.running) root.nextTileAction()
    }
  }

  // Its page, behind the time left in the status bar.
  StayAwakePanel {
    id: awakePage
    awake: stayAwake.enabled
    remaining: stayAwake.enabled ? TimerModel.minutesLeft(stayAwake.until * 1000, stayAwake.now) : ""
    canSleep: sleepNow.available
    onBackRequested: root.backToSheet(awakePage)
    onMoreRequested: stayAwake.openDetails()
    onAlwaysRequested: stayAwake.always()
    onOffRequested: { root.runTileAction("stay-awake", false); awakePage.close() }
    onSleepRequested: { root.runTileAction("stay-awake", false); awakePage.close(); sleepNow.toggle() }
  }
  Timer {
    interval: 5000
    repeat: true
    running: awakePage.opened
    onTriggered: stayAwake.now = Date.now()
  }

  // The default microphone's mute, through PipeWire.
  QtObject {
    id: mic
    readonly property var source: Pipewire.defaultAudioSource
    readonly property bool available: !!source && !!source.audio
    readonly property bool enabled: available && !source.audio.muted
    readonly property string icon: enabled ? "󰍬" : "󰍭"
    readonly property string status: !available ? "No microphone" : enabled ? "On" : "Muted"
    function toggle() { if (available) source.audio.muted = !source.audio.muted }
  }

  PwObjectTracker { objects: mic.source ? [mic.source] : [] }

  // Screenshot: the sheet slides away first so it isn't in the picture.
  QtObject {
    id: screenshot
    readonly property bool available: true
    readonly property bool enabled: false
    readonly property string icon: "󰹑"
    readonly property string status: "Capture"
    function toggle() {
      root.dismiss()
      screenshotLater.restart()
    }
  }

  // System monitor (omamobile.sysmon): the sheet slides away, the monitor
  // opens; it samples only while it is open.
  QtObject {
    id: sysmon
    readonly property bool available: true
    readonly property bool enabled: false
    readonly property string icon: "󰓅"
    readonly property string status: "CPU, memory, battery"
    function toggle() {
      root.dismiss()
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.sysmon", "{}"])
    }
  }

  // The timer: an alarm of mobile-os, so it rings and wakes the phone as one.
  // The tile always opens its page; the seconds count only while the sheet or
  // the page shows them.
  QtObject {
    id: timer
    property double end: 0
    property bool unheard: false
    property double now: Date.now()
    property string failure: ""
    readonly property string remaining: TimerModel.left(end, now)
    readonly property bool available: root.probedHas("timer")
    readonly property bool enabled: remaining !== ""
    readonly property string icon: "󰔛"
    readonly property string status: !available ? "Not installed" : enabled ? remaining : "Off"
    function toggle() { if (available) { root.openPage("timer"); root.dismiss() } }
    function act(command) {
      if (timerAct.running) return
      failure = ""
      timerAct.command = command
      timerAct.running = true
    }
  }

  FileView {
    id: timerFile
    path: Quickshell.env("HOME") + TimerModel.FILE
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { timer.now = Date.now(); timer.end = TimerModel.endOf(text()) }
    onLoadFailed: timer.end = 0
  }

  // Whether an alarm rings in this sound mode; asked while the page is open.
  Process {
    id: timerHow
    command: ["omamobile-alarm-ring", "--how"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: timer.unheard = String(text).trim() === "off"
    }
  }
  Timer {
    interval: 3000
    repeat: true
    running: timerPage.opened
    onTriggered: timerHow.running = true
  }

  Process {
    id: timerAct
    onExited: function(exitCode) {
      if (exitCode !== 0) timer.failure = "That didn't work. What you see here is how it is now."
      timerFile.reload()
    }
  }

  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: timer.end > 0 && (root.opened || timerPage.opened)
    onTriggered: timer.now = Date.now()
  }

  TimerPanel {
    id: timerPage
    remaining: timer.remaining
    busy: timerAct.running
    failure: timer.failure
    unheard: timer.unheard
    onBackRequested: root.backToSheet(timerPage)
    onStartRequested: function(minutes) { timer.act(TimerModel.start(minutes)) }
    onMoreRequested: timer.act(TimerModel.more(timer.end, Date.now()))
    onStopRequested: timer.act(TimerModel.stop())
  }

  Timer {
    id: screenshotLater
    interval: 450
    onTriggered: Quickshell.execDetached(["sh", root.scriptPath("screenshot.sh")])
  }

  // Locks, turns the screen off and sleeps until the phone is woken by hand
  // (omamobile-sleepd once). The sheet goes first; a notice says why when
  // the phone has to stay awake.
  QtObject {
    id: sleepNow
    readonly property bool available: root.probedHas("sleep_now")
    readonly property bool enabled: false
    readonly property string icon: "󰒲"
    readonly property string status: available ? "Until you wake it" : "Off in Settings"
    function toggle() {
      if (!available) return
      root.dismiss()
      sleepNowLater.restart()
    }
  }
  // Whether the power key puts the phone to sleep, and 30 s dark and locked does (omamobile-sleepd reads the flag each time).
  // Sleep now beside it is one sleep; Stay awake holds both off.
  QtObject {
    id: sleepPower
    readonly property bool available: root.probedHas("sleep_power")
    readonly property bool enabled: available && root.probedOn("sleep-power", "sleep_power")
    readonly property string icon: String.fromCodePoint(0xF0904)
    readonly property string status: !available ? "Not installed" : enabled ? "On · also when idle" : "Off"
    function toggle() { if (available) root.runTileAction("sleep-power", !enabled) }
  }
  Timer {
    id: sleepNowLater
    interval: 450
    onTriggered: Quickshell.execDetached(["omamobile-sleepd", "once"])
  }

  // Screen recording through omamobile-screenrecord (wf-recorder; Omarchy's
  // gpu-screen-recorder can't drive the phone's GPU). A tap while off opens
  // the Screen record page to choose the area and sound; a tap while
  // recording stops.
  QtObject {
    id: screenRecord
    readonly property bool available: root.probedHas("record")
    readonly property bool enabled: available && root.probedOn("screen-record", "record")
    readonly property string icon: enabled ? "󰻃" : "󰕧"
    readonly property string status: !available ? "No recorder" : enabled ? "Recording" : "Off"
    function toggle() {
      if (!available) return
      if (!enabled) { root.openPage("record"); root.dismiss(); return }
      root.setOptimistic("screen-record", false)
      Quickshell.execDetached(["sh", root.scriptPath("tile-action.sh"), "screen-record", "off"])
      probeLater.restart()
    }
    function start(audio, area) {
      recordPanelItem.close()
      root.setOptimistic("screen-record", true)
      root.dismiss()
      Quickshell.execDetached(["sh", root.scriptPath("tile-action.sh"), "screen-record", "on",
        "--audio", audio, "--area", area === "pick" ? "pick" : "full"])
      probeLater.restart()
    }
  }

  // Clipboard history: Omarchy's own clipboard overlay (omarchy.clipboard),
  // which the desktop opens with Super+Ctrl+V. The sheet goes away first so
  // a pick pastes into the app underneath. Summon, not the binding's
  // toggle: from here it is never already open.
  QtObject {
    id: clipboard
    readonly property bool available: true
    readonly property bool enabled: false
    readonly property string icon: "󰅌"
    readonly property string status: "History"
    function toggle() {
      root.dismiss()
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.clipboard", "{}"])
    }
  }

  // Dictation through voxtype (an optional Omarchy install; Super+Ctrl+X on
  // the desktop). A tap starts recording and puts the sheet away, so what
  // voxtype types lands in the app underneath; a tap while listening stops
  // it and voxtype transcribes. Dimmed with the reason when voxtype isn't
  // installed or its user service isn't running.
  QtObject {
    id: dictation
    readonly property string probe: root.probed.dictation || "none"
    readonly property bool available: probe === "on" || probe === "off" || probe === "busy"
    readonly property bool busy: root.optimistic["dictation"] === undefined && probe === "busy"
    readonly property bool enabled: available && (root.optimistic["dictation"] !== undefined
      ? root.optimistic["dictation"] : probe !== "off")
    readonly property string icon: enabled ? "󰍬" : "󰍭"
    readonly property string status: root.optimistic["dictation"] !== undefined
      ? (enabled ? "Listening" : "Off") : TilesModel.dictationStatus(probe)
    // The chevron (and a long press, as on Wi-Fi and Bluetooth): the voice
    // settings (omamobile.voice), through the CLI, since a plugin only
    // summons its own panels. A tap on the body opens or finishes the bar.
    readonly property bool details: true
    function openDetails() {
      root.dismiss()
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.voice", "{\"page\":\"settings\"}"])
    }
    function toggle() {
      if (!available || busy) return
      var start = !enabled
      root.runTileAction("dictation", start)
      if (start) root.dismiss()
    }
  }

  // ---------------------------------------------------------------- clock

  // The header follows the bar clock's 12/24-hour choice (Omarchy's clock
  // 12-hour formats all carry "AP"), read from shell.json on open.
  property bool twelveHour: false

  Process {
    id: clockFormatRead
    command: ["sh", "-c", "grep -o '\"clockFormat\": *\"[^\"]*\"' \"${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/shell.json\" | head -1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var format = String(text || "").replace(/^"clockFormat": *"/, "").replace(/"\s*$/, "")
        root.twelveHour = /AP/i.test(format)
      }
    }
  }


  Loader {
    id: wakeLink
    source: Qt.resolvedUrl("../omamobile.bar/WakeLinkClient.qml")
  }

  SystemClock {
    id: clock
    objectName: "quickSettingsClock"
    enabled: root.opened && !(wakeLink.item && wakeLink.item.waking)
    precision: SystemClock.Minutes
  }

  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!battery && battery.isPresent === true

  // ---------------------------------------------------------------- Wi-Fi

  // The header's second line: battery power, what the charger gives, the network's speed. Read only while the sheet is open.
  Bar.Meter { id: meter; active: root.opened }

  Bar.WifiInternet {
    id: wifiInternet
    connected: !!wifi.network
    networkName: wifi.network ? String(wifi.network.name || "") : ""
  }

  QtObject {
    id: wifi

    readonly property bool backendAvailable: Networking.backend === NetworkBackendType.NetworkManager
    readonly property var devices: Networking.devices ? Networking.devices.values : []
    readonly property var device: WifiModel.findDevice(devices, DeviceType.Wifi)
    readonly property var network: {
      var networks = device && device.networks ? device.networks.values : []
      for (var i = 0; i < networks.length; i++)
        if (networks[i] && networks[i].connected) return networks[i]
      return null
    }
    readonly property bool available: backendAvailable && !!device && Networking.wifiHardwareEnabled !== false
    readonly property bool enabled: available && Networking.wifiEnabled
    readonly property string icon: !enabled ? "󰤭" : WifiModel.wifiIcon(100, network ? wifiInternet.trouble : "")
    readonly property bool details: true
    function openDetails() { root.openWifiPanel() }
    // Held: addresses, DNS and signal. The chevron is still the list of networks.
    function held() { root.openNetworkDetails() }
    readonly property string status: {
      if (!backendAvailable) return "NetworkManager not running"
      if (!device) return "No Wi-Fi radio"
      if (!Networking.wifiEnabled) return "Off"
      return network ? network.name : "Not connected"
    }

    function toggle() {
      if (available) Networking.wifiEnabled = !Networking.wifiEnabled
    }
  }

  // Settings > Network details, a page of the Settings app.
  function openNetworkDetails() {
    root.dismiss()
    Quickshell.execDetached(["omamobile-settings", "--page", "network"])
  }

  // The picker behind the tile's chevron. It is its own
  // window, so the sheet goes away and the picker stays up on its own; its
  // back glyph brings the sheet back.
  function openWifiPanel() {
    openPage("wifi")
    root.dismiss()
  }

  function openBluetoothPanel() {
    openPage("bluetooth")
    root.dismiss()
  }

  // One page at a time.
  function openPage(page) {
    if (page !== "wifi") wifiPicker.close()
    if (page !== "bluetooth") bluetoothPanelItem.close()
    if (page !== "record") recordPanelItem.close()
    if (page !== "tailscale") tailscalePage.close()
    if (page !== "timer") timerPage.close()
    if (page !== "stay-awake") awakePage.close()
    if (page !== "history") historyPage.close()
    if (page !== "reading") readingPage.close()
    if (page === "wifi") wifiPicker.open()
    else if (page === "history") historyPage.open()
    else if (page === "bluetooth") bluetoothPanelItem.open()
    else if (page === "record") recordPanelItem.open()
    else if (page === "tailscale") { tailscale.refresh(); tailscalePage.open() }
    else if (page === "reading") { refreshProbe(); readingPage.open() }
    else if (page === "timer") { timer.failure = ""; timerFile.reload(); timerHow.running = true; timerPage.open() }
    else if (page === "stay-awake") { stayAwake.now = Date.now(); probeProc.readAgain(); awakePage.open() }
  }

  RecordPanel {
    id: recordPanelItem
    onBackRequested: root.backToSheet(recordPanelItem)
    onStartRequested: function(audio, area) { screenRecord.start(audio, area) }
  }

  // The Wi-Fi and Bluetooth pages scan while they are open, and a lock (the
  // power key, idle) doesn't close them. The lock service isn't one a
  // third-party plugin can bind to, so its state is asked while one is open.
  Process {
    id: pageLockCheck
    command: ["omarchy-shell", "lock", "isLocked"]
    stdout: SplitParser {
      onRead: function(line) {
        if (String(line).trim() !== "true") return
        wifiPicker.close()
        bluetoothPanelItem.close()
      }
    }
  }
  Timer {
    id: pageLockTimer
    interval: 5000
    repeat: true
    running: wifiPicker.opened || bluetoothPanelItem.opened
    onTriggered: if (!pageLockCheck.running) pageLockCheck.running = true
  }

  // A page's back glyph: close it and bring the sheet back.
  function backToSheet(page) {
    page.close()
    var summoned = root.shell && typeof root.shell.summon === "function" && root.shell.summon(root.pluginId, "{}")
    if (!summoned) root.open("{}")
  }

  WifiPanel {
    id: wifiPicker
    device: wifi.device
    trouble: wifiInternet.trouble
    onBackRequested: root.backToSheet(wifiPicker)
  }

  // ---------------------------------------------------------------- Bluetooth

  QtObject {
    id: bluetooth

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool available: !!adapter
    readonly property bool enabled: available && adapter.enabled
    property bool pending: false
    readonly property bool busy: pending
    readonly property string icon: enabled ? (connected ? "󰂱" : "󰂯") : "󰂲"
    readonly property bool details: true
    function openDetails() { root.openBluetoothPanel() }
    readonly property var connected: {
      var devices = Bluetooth.devices ? Bluetooth.devices.values : []
      for (var i = 0; i < devices.length; i++)
        if (devices[i] && devices[i].connected) return devices[i]
      return null
    }
    readonly property string status: {
      if (!available) return "No adapter"
      if (pending) return enabled ? "Turning off…" : "Turning on…"
      if (!enabled) return "Off"
      return connected ? (connected.name || "Connected") : "On"
    }

    onEnabledChanged: pending = false

    // Same path as Omarchy's Bluetooth panel: the rfkill block persists across
    // reboots, BlueZ's Powered does not. Ask for a direction, not a toggle, so
    // a second tap while BlueZ catches up cannot undo the first.
    function toggle() {
      if (!available || pending) return
      pending = true
      bluetoothPendingTimeout.restart()
      Quickshell.execDetached(["omarchy-bluetooth-power", enabled ? "off" : "on"])
    }
  }

  // The panel behind the Bluetooth tile's chevron or a long-press; its own
  // window, like the Wi-Fi picker.
  BluetoothPanel {
    id: bluetoothPanelItem
    adapter: bluetooth.adapter
    powerPending: bluetooth.pending
    onBackRequested: root.backToSheet(bluetoothPanelItem)
    onPowerToggleRequested: bluetooth.toggle()
  }

  Timer {
    id: bluetoothPendingTimeout
    interval: 6000
    onTriggered: bluetooth.pending = false
  }

  // ---------------------------------------------------------------- do not disturb

  // A panel plugin gets no handle on omarchy.notifications (the host only
  // proxies it to full bars), so read and set DND through the notification
  // service's own IPC target on this shell instance. Quickshell.shellDir and
  // the inherited WAYLAND_DISPLAY pin the call to this shell, never the desktop's.
  QtObject {
    id: dnd

    property bool enabled: false
    readonly property bool available: true
    readonly property string icon: enabled ? "󰂛" : "󰂚"
    readonly property string status: TilesModel.dndStatus(enabled, root.probed.dnd_alarms)

    function toggle() {
      dndWrite.toggle()
      // DND also mutes the phone, and off puts the ringer back (tile-action.sh dnd)
      root.actionQueue = root.actionQueue.concat([["dnd", enabled ? "on" : "off"]])
      if (!actionProc.running) root.nextTileAction()
    }
  }

  // The ringer: ring, vibrate, silent, one tap each (feedbackd's profile, which
  // the alert slider and Settings > Sound move too).
  QtObject {
    id: sound
    readonly property bool available: root.probedHas("sound")
    readonly property string mode: String(root.probed.sound_mode || "")
    readonly property bool enabled: available && mode !== "ring"
    readonly property string icon: mode === "silent" ? "󰖁" : mode === "vibrate" ? "󰕦" : "󰕾"
    readonly property string status: TilesModel.soundStatus(mode)
    function toggle() {
      if (!available) return
      root.actionQueue = root.actionQueue.concat([["sound", "cycle"]])
      if (!actionProc.running) root.nextTileAction()
    }
  }

  function refreshDnd() {
    if (dndProc.running || dndWrite.running) return
    dndProc.read()
  }

  SwitchWrite {
    id: dndWrite
    tile: dnd
    reader: dndProc
    switchCommand: function(on) { return ["qs", "ipc", "-p", Quickshell.shellDir, "call", "notifications", "setDnd", on ? "on" : "off"] }
  }

  StateRead {
    id: dndProc
    // Omarchy 4.5 calls the read isDnd; 4.0 called it dndState, and each
    // answers "Function not found" to the other's name. Ask 4.5's first.
    command: ["sh", "-c", "for m in isDnd dndState; do v=$(qs ipc -p \"$1\" call notifications $m 2>/dev/null); case $v in on|off) echo $v; exit 0;; esac; done", "sh", Quickshell.shellDir]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (dndProc.stale || dndWrite.running) return
        var value = String(text || "").trim()
        if (value === "on" || value === "off") dnd.enabled = value === "on"
      }
    }
  }

  // ---------------------------------------------------------------- notifications

  // Omarchy's notification service keeps its history as files, one per
  // notification (NotificationsModel.js has the format); its IPC can replay
  // them as toasts but returns none of them, so the shade reads the files:
  // the toasts on screen in the directory itself, the rest in history/.
  // Clear all goes through the service's own IPC, on this shell instance like
  // the DND tile: dismissAll moves the toasts on screen into history, then
  // clear empties history (both run in order on the service's file queue).
  // Omarchy 4.5 keeps them in live.json and history.json in the same
  // directory instead, and has no clear: where history.json exists, the
  // shade reads those two files, and Clear all forgets every notification
  // it read once dismissAll has closed the toasts (they keep their keys).
  readonly property string notificationsDir: Quickshell.env("HOME") + "/.local/state/omarchy/notifications"
  // Where the bar's unread count starts from: the newest notification the
  // shade has shown (omamobile.bar reads it at start and hears it by IPC).
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/omamobile"
  property var notifications: []
  // Folded by app; unfolded groups by their id, until the sheet closes.
  property var openGroups: ({})
  readonly property var notificationView: NotificationsModel.rows(notifications, openGroups)
  // The forget name of every notification the last read found.
  property var notificationFiles: []
  property double nowMs: Date.now()
  property double seenStamp: 0
  property double seenWritten: 0

  function refreshNotifications() {
    nowMs = Date.now()
    if (!notificationsRead.running) notificationsRead.running = true
  }

  // Swiping a row away forgets that one notification through the service's
  // forget call (omamobile-omarchy patch 0019): a toast still on screen
  // closes without moving into history, and the history entry is deleted,
  // on the service's file queue. Deleting the file from here could race an
  // archive the service still has queued and come back. The row leaves the
  // list at once; its key stays in hiddenNotifications until a read no
  // longer finds the file (NotificationsModel.shown). The bar's unread count
  // follows on its own: it counts the history files newer than the mark,
  // and a forget only takes one away.
  property var hiddenNotifications: ({})
  property var forgetQueue: []

  function forgetNotification(entry) {
    if (!entry || !entry.key || !entry.file) return false
    var marks = Object.assign({}, hiddenNotifications)
    marks[entry.key] = Date.now()
    hiddenNotifications = marks
    forgetQueue = forgetQueue.concat([entry.file])
    // Later, not now: the row asking is a delegate of this list.
    Qt.callLater(function() {
      root.notifications = NotificationsModel.without(root.notifications, entry.key)
      root.runForget()
    })
    return true
  }

  function toggleGroup(id) {
    var next = Object.assign({}, openGroups)
    if (next[id]) delete next[id]
    else next[id] = true
    Qt.callLater(function() { root.openGroups = next })   // the row asking is a delegate of this list
  }

  function forgetGroup(id) {
    var found = NotificationsModel.groups(notifications).filter(function(g) { return g.id === id })
    if (found.length) found[0].entries.forEach(function(e) { root.forgetNotification(e) })
  }

  // Omarchy's service itself (its ShadeLink.js, omamobile-omarchy patch
  // 0065), for what must not go over the IPC: the text of a reply. Null on an
  // Omarchy without it; the rows then have no Reply.
  Loader {
    id: noticeLink
    source: "file://" + Quickshell.shellDir + "/plugins/notifications/ShadeLinkClient.qml"
  }
  readonly property var noticeService: noticeLink.item ? noticeLink.item.service : null

  function answerable(entry) {
    if (!noticeService || !entry) return false
    // read so the row follows them
    var waiting = noticeService.parked, revision = noticeService.refsRevision, known = noticeService.senders
    return noticeService.canReply(entry.key)
  }

  function replyTo(entry) {
    replyPanel.open(entry)
    root.dismiss()
  }

  ReplyPanel {
    id: replyPanel
    foreground: root.foreground
    send: function(key, text, done) {
      if (root.noticeService) root.noticeService.replyFromList(key, text, done)
      else done(false)
    }
  }

  // Its place in Back's list is taken here: a file used by name, as the panel
  // is, would get a list of its own that Back never reads (test/one-list.py).
  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "reply"
      item.handler = function() { if (!replyPanel.opened) return false; replyPanel.close(); return true }
      item.active = Qt.binding(function() { return replyPanel.opened })
    }
  }

  // Notifications that are no longer in the list (NotificationHistory.qml); it watches the service from the start.
  NotificationHistory {
    id: historyPage
    service: root.noticeService
    foreground: root.foreground
    twelveHour: root.twelveHour
    onBackRequested: root.backToSheet(historyPage)
  }

  Loader {
    source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
    onLoaded: {
      item.name = "notification history"
      item.handler = function() { if (!historyPage.opened) return false; root.backToSheet(historyPage); return true }
      item.active = Qt.binding(function() { return historyPage.opened })
    }
  }

  function runForget() {
    if (forgetProc.running || forgetQueue.length === 0) return
    forgetProc.command = ["sh", "-c",
      "dir=$1; shift; for name; do qs ipc -p \"$dir\" call notifications forget \"$name\"; done; exit 0",
      "sh", Quickshell.shellDir].concat(forgetQueue)
    forgetQueue = []
    forgetProc.running = true
  }

  Process {
    id: forgetProc
    onExited: {
      root.runForget()
      notificationsLater.restart()
    }
  }

  Process {
    id: notificationsRead
    command: ["sh", "-c",
              "if [ -e \"$1/history.json\" ]; then for f in \"$1/live.json\" \"$1/history.json\"; do [ -f \"$f\" ] && awk 1 \"$f\"; done; "
              + "else for f in \"$1\"/*.json \"$1\"/history/*.json; do [ -f \"$f\" ] && awk 1 \"$f\"; done; fi; exit 0",
              "sh", root.notificationsDir]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var view = NotificationsModel.shown(text, root.hiddenNotifications, Date.now())
        root.hiddenNotifications = view.hidden
        root.notificationFiles = view.files
        // Not on a read from before the switch's own notice was there.
        if (tailscale.tidy !== "" && !notificationsLater.running) {
          var old = TailscaleModel.oldNotices(view.entries, tailscale.tidy)
          tailscale.tidy = ""
          for (var i = 0; i < old.length; i++) root.forgetNotification(old[i])
        }
        // Only a change replaces the rows: a new list rebuilds every row, and
        // one being swiped would be dropped from under the finger.
        if (JSON.stringify(view.entries) !== JSON.stringify(root.notifications))
          root.notifications = view.entries
        var newest = NotificationsModel.newest(root.notifications)
        if (root.opened && newest > root.seenStamp) {
          root.seenStamp = newest
          root.writeSeen()
        }
      }
    }
  }

  // Keep the shade current while it is on screen (and its "5 min" true).
  Timer {
    interval: 3000
    repeat: true
    running: root.opened
    onTriggered: root.refreshNotifications()
  }

  function writeSeen() {
    if (seenWrite.running || seenWritten === seenStamp) return
    seenWritten = seenStamp
    seenWrite.command = ["sh", "-c",
      "mkdir -p \"$1\" && printf '%s\\n' \"$2\" >\"$1/notifications-seen.new\" && mv -f \"$1/notifications-seen.new\" \"$1/notifications-seen\"; "
      + "qs ipc -p \"$3\" call omamobile.bar notificationsSeen \"$2\" >/dev/null 2>&1; exit 0",
      "sh", root.stateDir, String(seenStamp), Quickshell.shellDir]
    seenWrite.running = true
  }

  Process {
    id: seenWrite
    onExited: root.writeSeen()
  }

  // Clear all takes two taps, like the other destructive actions here: the
  // first turns it into "Clear all?" for a few seconds.
  property bool confirmClear: false

  Timer {
    id: disarmClear
    interval: 4000
    onTriggered: root.confirmClear = false
  }

  function requestClearNotifications() {
    if (!confirmClear) {
      confirmClear = true
      disarmClear.restart()
      return
    }
    confirmClear = false
    clearAllNotifications()
  }

  function clearAllNotifications() {
    notifications = []
    if (clearProc.running) return
    clearProc.command = ["sh", "-c",
      "if [ -e \"$2/history.json\" ]; then shell=$1; shift 2; qs ipc -p \"$shell\" call notifications dismissAll; "
      + "for name; do qs ipc -p \"$shell\" call notifications forget \"$name\"; done; "
      + "else qs ipc -p \"$1\" call notifications dismissAll; qs ipc -p \"$1\" call notifications clear; fi; exit 0",
      "sh", Quickshell.shellDir, root.notificationsDir].concat(notificationFiles)
    clearProc.running = true
  }

  Process {
    id: clearProc
    // The service's file queue runs after the IPC answers; read once it has.
    onExited: notificationsLater.restart()
  }

  Timer {
    id: notificationsLater
    interval: 600
    onTriggered: root.refreshNotifications()
  }

  // A row's tap: the toast's own action, or Omarchy's focus helper for the
  // app that sent it, with the sheet out of the way.
  function openNotification(entry) {
    var argv = NotificationsModel.tapArgv(entry)
    if (!argv) return
    root.dismiss()
    // A message still open with its sender opens its conversation.
    if (noticeService && noticeService.openFromList(entry.key, function() { Quickshell.execDetached(argv) })) return
    Quickshell.execDetached(argv)
  }

  // ---------------------------------------------------------------- media

  // The player the shade's media card shows; its position kept fresh while
  // the sheet is open. `media.players` is every MPRIS player on the bus.
  readonly property alias media: mediaSource
  MediaSource {
    id: mediaSource
    ticking: root.opened && !root.editing
  }

  // A tap on the media card: the sheet goes, and the player's app comes up
  // on its screen through Omarchy's focus helper (by its desktop entry, then
  // its identity), as a tap on a notification row does. Only when no window
  // matches is the player asked to raise itself (MPRIS Raise), which many
  // can't do on Wayland. Nothing is started.
  function openMediaApp(player) {
    if (!player) return
    root.dismiss()
    var names = MediaModel.focusNames(player)
    if (names.length === 0) {
      if (player.canRaise) player.raise()
      return
    }
    if (mediaFocusProc.running) return
    mediaFocusProc.player = player
    mediaFocusProc.command = ["sh", "-c", "for name; do omarchy-hyprland-focus-app \"$name\" && exit 0; done; exit 1", "sh"].concat(names)
    mediaFocusProc.running = true
  }

  Process {
    id: mediaFocusProc
    property var player: null
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 && player && player.canRaise) player.raise()
      player = null
    }
  }

  // ---------------------------------------------------------------- stubs

  // Mobile data over omamobile-modem-sit: the tile is the cellular bearer
  // (omamobile-sit data on|off, which starts or stops
  // omamobile-sit-data.service through polkit), or, without sitd, the
  // ModemManager modem's NetworkManager connection. "No modem" until
  // omamobile-sitd publishes its state, unless the modem's start script
  // refused this boot and left its reason (tile-state.sh's data_status
  // with data=none): then the tile says why.
  QtObject {
    id: mobileData
    readonly property bool available: root.probedHas("data")
    readonly property bool enabled: available && root.probedOn("mobile-data", "data")
    // Bars from the signal sitd reports; crossed out with no modem, data
    // off, or no network (TilesModel.dataIcon).
    readonly property string icon: TilesModel.dataIcon(available, enabled, root.probed.data_signal)
    readonly property string status: !available ? (root.probed.data_status || "No modem")
      : !enabled ? TilesModel.dataOffStatus(root.probed.data_status) : (root.probed.data_status || "On")
    function toggle() { if (available) root.runTileAction("mobile-data", !enabled) }
    function held() { root.openNetworkDetails() }
    // The chevron (and a long press): the Mobile network page
    // (omamobile.mobilenetwork), through the CLI, since a plugin only
    // summons its own panels. Shown with a modem, and with one the owner
    // switched off on that page, which is where it is switched back on.
    // ModemManager's modem has no such page (it reads omamobile-sitd).
    readonly property bool details: (available && root.probed.data_backend !== "mm") || detailsUnavailable
    readonly property bool detailsUnavailable: !available && root.probed.data_switch === "off"
    function openDetails() {
      root.dismiss()
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.mobilenetwork", "{}"])
    }
  }

  // Auto-rotate over omamobile-autorotate: on, the screen turns with the
  // phone; off, it stays upright and a small button at the edge offers the
  // turn (omamobile.rotate). Off is the file
  // ~/.local/state/omamobile/rotation-lock; the tile's id is from the time
  // it was called Rotation lock, and stays for saved layouts.
  QtObject {
    id: rotationLock

    property bool installed: true
    property bool available: false
    property bool enabled: false
    readonly property string icon: enabled ? String.fromCodePoint(0xF0475) : String.fromCodePoint(0xF0478)
    readonly property string status: !installed ? "Not installed" : !available ? "No sensor" : enabled ? "On" : "Upright"

    function refresh() {
      rotationRead.read()
    }

    function toggle() { if (available) rotationWrite.toggle() }
  }

  StateRead {
    id: rotationRead
    // missing: nothing here can turn the screen; none: no accelerometer; locked: the lock file, or the service is off
    command: ["sh", "-c",
      "command -v omamobile-autorotate >/dev/null || { echo missing; exit 0; }; busctl get-property net.hadess.SensorProxy /net/hadess/SensorProxy net.hadess.SensorProxy HasAccelerometer 2>/dev/null | grep -q true || { echo none; exit 0; }; "
      + "[ -e \"${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/rotation-lock\" ] && { echo locked; exit 0; }; "
      + "systemctl --user is-active --quiet omamobile-autorotate.service && echo auto || echo locked"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (rotationRead.stale || rotationWrite.running) return
        var value = String(text || "").trim()
        rotationLock.installed = value !== "missing"
        rotationLock.available = value === "auto" || value === "locked"
        rotationLock.enabled = value === "auto"
      }
    }
  }

  SwitchWrite {
    id: rotationWrite
    tile: rotationLock
    reader: rotationRead
    switchCommand: function(on) {
      return ["sh", "-c", !on
        ? "mkdir -p \"${XDG_STATE_HOME:-$HOME/.local/state}/omamobile\" && touch \"${XDG_STATE_HOME:-$HOME/.local/state}/omamobile/rotation-lock\""
        // Settings' input.sh does the same. autorotate-chosen: a first start must not switch it off again
        : "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/omamobile\"; mkdir -p \"$d\" && touch \"$d/autorotate-chosen\" && systemctl --user enable --now omamobile-autorotate.service && rm -f \"$d/rotation-lock\""]
    }
  }

  // Location over omamobile-gnss (package omamobile-gnss): on lets apps ask
  // GeoClue for positions and runs the receiver only while one does; off
  // stops it and lets nothing start it. As the user, on/off go through
  // polkit. "No GNSS" when the command or the vendor files are missing.
  QtObject {
    id: location

    property bool available: false
    property bool enabled: false
    property bool running: false
    readonly property string icon: enabled ? "󰍎" : "󰍐"
    readonly property string status: !available ? "No GNSS" : !enabled ? "Off" : running ? "In use" : "On"

    function refresh() {
      locationRead.read()
    }

    function toggle() { if (available) locationWrite.toggle() }
  }

  StateRead {
    id: locationRead
    // Look on PATH first: without omamobile-gnss, starting it would log a
    // missing-binary warning at every opening of the shade.
    command: ["sh", "-c", "command -v omamobile-gnss >/dev/null 2>&1 || exit 127; exec omamobile-gnss status --json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (locationRead.stale || locationWrite.running) return
        var info = null
        try { info = JSON.parse(String(text || "").trim()) } catch (error) {}
        location.available = !!info && info.installed === true
        location.enabled = !!info && info.location === "on"
        location.running = !!info && info.running === "yes"
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) location.available = false }
  }

  SwitchWrite {
    id: locationWrite
    tile: location
    reader: locationRead
    switchCommand: function(on) {
      return ["omamobile-gnss", on ? "on" : "off"]
    }
  }

  // NFC through its rfkill switch, which the kernel's NFC core registers for
  // each controller (type "nfc"); the session may write /dev/rfkill. "No NFC"
  // until a controller has probed.
  QtObject {
    id: nfc

    property bool available: false
    property bool enabled: false
    readonly property string icon: "󰎖"
    readonly property string status: !available ? "No NFC" : enabled ? "On" : "Off"

    function refresh() {
      nfcRead.read()
    }

    function toggle() { if (available) nfcWrite.toggle() }
  }

  StateRead {
    id: nfcRead
    command: ["rfkill", "-rn", "-o", "TYPE,SOFT"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (nfcRead.stale || nfcWrite.running) return
        var lines = String(text || "").trim().split("\n").filter(function(line) { return /^nfc\s/.test(line) })
        nfc.available = lines.length > 0
        nfc.enabled = lines.length > 0 && lines.every(function(line) { return /\sunblocked$/.test(line) })
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) nfc.available = false }
  }

  SwitchWrite {
    id: nfcWrite
    tile: nfc
    reader: nfcRead
    switchCommand: function(on) {
      return ["rfkill", on ? "unblock" : "block", "nfc"]
    }
  }

  // Fingerprint unlock (omamobile-fingerprint + fprintd): the tile opens the
  // enrollment screen of omamobile.fingerprint; its status counts this
  // user's fingerprints through fprintd (omamobile-fp-enroll list).
  QtObject {
    id: fingerprint

    property bool available: false
    property int count: 0
    readonly property bool enabled: available && count > 0
    readonly property string icon: "󰈷"
    readonly property string status: !available ? "No sensor"
      : count === 0 ? "Set up" : count === 1 ? "1 added" : count + " added"

    function refresh() {
      if (!fingerprintRead.running) fingerprintRead.running = true
    }

    function toggle() {
      if (!available) return
      root.dismiss()
      // Through the CLI, like the launcher's switcher: a plugin may only
      // summon panels it owns.
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.fingerprint", "{\"page\":\"enroll\"}"])
    }
  }

  Process {
    id: fingerprintRead
    command: ["omamobile-fp-enroll", "list"]
    stdout: SplitParser {
      onRead: function(line) {
        try {
          var ev = JSON.parse(line)
          if (ev && ev.event === "fingers") {
            fingerprint.available = true
            fingerprint.count = Array.isArray(ev.fingers) ? ev.fingers.length : 0
          }
        } catch (error) {}
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) fingerprint.available = false }
  }

  // The on-screen keyboard: show it on demand, or fold it. Showing closes the
  // sheet so the keys can be used. Through omamobile.keyboard, which keeps a
  // keyboard asked for by hand up, in a full screen and without a text field
  // too. Whether it is up comes from the launcher's watch where there is one:
  // the read below is as old as the sheet's opening.
  QtObject {
    id: keyboard

    property bool available: true
    property bool seen: false
    readonly property bool enabled: root.launcher ? root.launcher.oskOpen === true : seen
    readonly property string icon: "󰌌"
    readonly property string status: !available ? "No keyboard" : enabled ? "Shown" : "Hidden"

    function refresh() {
      if (!keyboardRead.running) keyboardRead.running = true
    }

    function toggle() {
      if (!available) return
      var show = !enabled
      Quickshell.execDetached(["qs", "ipc", "-p", Quickshell.shellDir, "call", "shell", "call", "omamobile.keyboard",
                               show ? "showKeyboard" : "hideKeyboard", ""])
      seen = show
      if (show) root.dismiss()
    }
  }

  Process {
    id: keyboardRead
    command: ["busctl", "--user", "get-property", "sm.puri.OSK0", "/sm/puri/OSK0", "sm.puri.OSK0", "Visible"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var t = String(text || "").trim()
        keyboard.available = t.indexOf("b ") === 0
        keyboard.seen = t === "b true"
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) keyboard.available = false }
  }

  // The rear flash LED(s) in torch mode: white:torch (leds-lm3644) on the
  // Pixels, a PMIC's flash LEDs elsewhere (TilesModel.pickTorch). "100%" is
  // the device tree's torch cap, not the chip's maximum. brightnessctl goes
  // through logind's SetBrightness when it can't write sysfs itself, which
  // the active session may do for leds devices.
  QtObject {
    id: torch

    property var devices: []
    readonly property bool available: devices.length > 0
    property bool enabled: false
    readonly property string icon: "󰉄"
    readonly property string status: !available ? "No flash LED" : enabled ? "On" : "Off"

    function refresh() {
      torchRead.read()
    }

    function toggle() { if (available) torchWrite.toggle() }
  }

  StateRead {
    id: torchRead
    command: ["brightnessctl", "--class=leds", "--list", "--machine-readable"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (torchRead.stale || torchWrite.running) return
        var t = TilesModel.pickTorch(text)
        torch.devices = t.devices
        torch.enabled = t.on
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) torch.devices = [] }
  }

  SwitchWrite {
    id: torchWrite
    tile: torch
    reader: torchRead
    switchCommand: function(on) {
      return ["sh", "-c", 'v=$1; shift; for d; do brightnessctl --device="$d" --quiet set "$v"; done',
        "torch", on ? "100%" : "0"].concat(torch.devices)
    }
  }

  // ---------------------------------------------------------------- brightness

  // The panel backlight through omarchy-hw-display (the device the shell names
  // for this phone), the same resolution omamobile-settings' display.sh uses,
  // falling back to brightnessctl's backlight class. On the Mi 8 the class
  // alone can pick the WLED, which drives nothing, instead of the DCS panel
  // backlight; the named device dims the panel. No backlight (a desktop with
  // only external monitors) leaves the row dimmed.
  QtObject {
    id: brightness

    property bool available: false
    property int percent: 0
    property int pendingPercent: -1

    function refresh() {
      if (!brightnessRead.running) brightnessRead.running = true
    }

    function set(fraction) {
      percent = Math.max(1, Math.round(fraction * 100))
      pendingPercent = percent
      if (!brightnessWrite.running) flush()
    }

    function flush() {
      if (pendingPercent < 0) return
      brightnessWrite.command = ["sh", "-c", "dev=$(omarchy-hw-display 2>/dev/null || true); if [ -n \"$dev\" ]; then exec brightnessctl -d \"$dev\" --quiet set \"$1%\"; else exec brightnessctl --class=backlight --quiet set \"$1%\"; fi", "sh", pendingPercent + ""]
      pendingPercent = -1
      brightnessWrite.running = true
    }
  }

  Process {
    id: brightnessRead
    command: ["sh", "-c", "dev=$(omarchy-hw-display 2>/dev/null || true); if [ -n \"$dev\" ]; then exec brightnessctl -d \"$dev\" --machine-readable info; else exec brightnessctl --class=backlight --machine-readable info; fi"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // device,class,current,percent%,max
        var parts = String(text || "").trim().split(",")
        var value = parts.length >= 4 ? parseInt(parts[3], 10) : NaN
        brightness.available = isFinite(value)
        if (isFinite(value)) brightness.percent = value
      }
    }
    onExited: function(exitCode) { if (exitCode !== 0) brightness.available = false }
  }

  Process {
    id: brightnessWrite
    onExited: brightness.flush()
  }

  // ---------------------------------------------------------------- volume

  QtObject {
    id: audio

    // PipeWire names no default sink until something uses one (a volume key
    // through wpctl did), which left the row "No audio output" after boot.
    // Fall back to the first audio sink until it does.
    readonly property var output: Pipewire.defaultAudioSink || firstSink()
    // omamobile-volume holds the phone's own speaker at a fixed level (0.1.6): moving it would only snap back. What
    // the slider moves there is the volume of what is playing, its role's sink; earphones keep their own level.
    readonly property var sink: controlled()

    function node(name) {
      var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
      for (var i = 0; i < nodes.length; i++) if (nodes[i] && nodes[i].name === name && nodes[i].audio) return nodes[i]
      return null
    }
    function playing(role) {
      var links = Pipewire.linkGroups ? Pipewire.linkGroups.values : []
      for (var i = 0; i < links.length; i++) {
        var l = links[i]
        if (l && l.target && l.source && l.source.isStream && l.target.name === "omamobile.role." + role) return true
      }
      return false
    }
    function controlled() {
      var out = output
      if (!out || out.name !== "alsa_output.platform-sound.HiFi__Speaker__sink") return out
      // the volume keys' choice where omamobile-volume serves it (a call on the modem has no stream to see here)
      var role = volumeBox.available ? volumeBox.said.now : playing("call") ? "call" : playing("alarm") ? "alarm" : playing("ring") ? "ring" : "media"
      return node("omamobile.role." + role) || out   // no role sinks: the speaker is the volume, as before
    }

    function firstSink() {
      var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
      for (var i = 0; i < nodes.length; i++) {
        var node = nodes[i]
        if (node && node.isSink && !node.isStream && node.audio) return node
      }
      return null
    }
    readonly property bool available: !!sink && !!sink.audio
    // A call's level is the modem's, not its sink's: omamobile-volume knows and sets it.
    readonly property bool inCall: available && volumeBox.available && volumeBox.said.inCall === true && sink.name === "omamobile.role.call"
    readonly property real volume: inCall ? volumeBox.percentOf("call") / 100 : available ? Math.min(1, sink.audio.volume) : 0
    readonly property bool muted: available ? sink.audio.muted : false
    readonly property string icon: {
      if (!available) return "󰖁"
      if (muted) return "󰖁"
      if (volume >= 0.67) return "󰕾"
      if (volume >= 0.34) return "󰖀"
      return "󰕿"
    }

    function setVolume(value) {
      if (!available) return
      if (inCall) { volumeBox.drag("call", value); return }
      sink.audio.volume = Math.max(0, Math.min(1, value))
      if (sink.audio.muted && value > 0) sink.audio.muted = false
    }

    function toggleMute() {
      if (available) sink.audio.muted = !sink.audio.muted
    }
  }

  PwObjectTracker { objects: audio.sink ? [audio.sink] : [] }

  // The box for the volume keys (VolumeBox.qml); omamobile-volume, which it runs, has the levels and the choice of the volume.
  VolumeBox { id: volumeBox }
  // Its state as JSON, for tests: `volumeState ''`
  function volumeState() { return volumeBox.state() }

  // ---------------------------------------------------------------- surface

  // 0 = tucked above the screen, 1 = fully down. Where the window unmaps on
  // closing, this lets the sheet finish sliding up first.
  property real reveal: opened ? 1 : 0
  Behavior on reveal { NumberAnimation { id: revealAnimation; duration: Style.duration(220); easing.type: Easing.OutCubic } }

  readonly property color foreground: Commons.Color.popups.text
  readonly property int pad: Style.spacing.panelPadding
  readonly property int gap: Style.spacing.lg
  readonly property int tileHeight: Math.max(64, Style.space(68))
  readonly property int editTileHeight: Math.max(56, Style.space(60))
  readonly property int editColumns: 3
  // Wider than tall: the phone on its side.
  readonly property bool wide: window.width > window.height
  // Tile columns from the sheet's width: two upright, three on its side.
  readonly property int tileColumns: Math.max(2, Math.min(4, Math.floor(content.width / 180)))
  readonly property int pageRows: {
    var most = 0
    for (var i = 0; i < tilePages.length; i++) most = Math.max(most, tilePages[i].length)
    return Math.max(1, Math.ceil(most / tileColumns))
  }
  // Edit mode scrolls past this, so the sheet stays on screen.
  readonly property real editMaxHeight: Math.max(200, window.height - Style.gapsOut * 2 - root.pad * 4 - Math.max(44, Style.space(48)) - Style.space(40))

  // Closed, the window stays mapped and empty, as the drawer's does
  // (omamobile.launcher): Quickshell drops an unmapped layer window with all
  // it had drawn, so every opening built the shaders, the glyphs and the
  // buffers again and lost the first 100 ms of a 220 ms slide. Not while the
  // shell is starting (it has enough to do), and not for a software renderer,
  // which pays for each layer on every repaint.
  readonly property bool softwareRender: Quickshell.env("QT_QUICK_BACKEND") === "software"
  property bool keepMapped: false
  Timer {
    id: keepTimer
    interval: 5000
    // Never while the sheet is out: it has to go once, to be mapped again on top.
    running: !root.softwareRender && !root.keepMapped && !root.opened && root.reveal <= 0
    onTriggered: root.keepMapped = true
  }

  // Small windows of the same layer that can be there when the sheet is pulled
  // down. Hyprland puts the one mapped last on top, so after one of them the
  // closed sheet is mapped again.
  readonly property var besides: ["omamobile-call-top", "omamobile-call", "omamobile-rotate", "omamobile-recording", "omamobile-in-use"]
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "openlayer" || !root.keepMapped || root.besides.indexOf(event.data) < 0) return
      keepTimer.interval = 1000
      root.keepMapped = false
    }
  }

  // Down and at rest: only now Back lays its strips over the sheet. Making
  // their two windows takes 50 ms, which the slide would lose, and they have
  // to be mapped after this window. They go when the sheet is up again.
  property bool settled: false
  onRevealChanged: if (reveal <= 0) settled = false
  Timer { interval: 60; running: root.opened && root.reveal >= 1 && !root.settled; onTriggered: root.settled = true }

  // Over a full-screen window (a video, a game, a browser's F11) the bar is
  // covered, and the pull down with it. There a thin strip at the top edge
  // takes the pull instead, so quick settings, and with it the keyboard, can
  // be reached on any screen. Nothing is drawn, a tap on it does nothing. Not
  // over the screensaver, which any touch ends, nor on the lock (hypr/phone.lua
  // gives it no above_lock rule).
  Loader {
    id: drawerLink
    source: Qt.resolvedUrl("../omamobile.launcher/DrawerLinkClient.qml")
  }
  readonly property var launcher: drawerLink.item ? drawerLink.item.drawer : null
  readonly property bool pullStripShown: !!launcher && launcher.fullscreenOnScreen === true && launcher.saverOnScreen !== true
  PanelWindow {
    id: pullWindow
    visible: root.pullStripShown && (!root.opened || pull.pressed)
    anchors { top: true; left: true; right: true }
    implicitHeight: 16
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omamobile-pull"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    MouseArea {
      id: pull
      objectName: "pull"
      anchors.fill: parent
      property real fromY: 0
      property bool pulled: false
      onPressed: function(mouse) { fromY = mouse.y; pulled = false }
      onPositionChanged: function(mouse) {
        if (pulled || mouse.y - fromY <= Style.space(24)) return
        pulled = true
        if (root.shell && typeof root.shell.summon === "function") root.shell.summon(root.pluginId, "{}")
        else root.open("{}")
      }
    }
  }

  PanelWindow {
    id: window

    visible: root.keepMapped || root.opened || root.reveal > 0
    // Closed (or on its way up) it takes no touch.
    mask: Region { item: root.opened ? touchArea : null }
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omamobile-quicksettings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: root.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
      opacity: root.reveal
    }

    MouseArea {
      id: touchArea
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: sheet
      objectName: "sheet"

      x: Style.gapsOut
      width: root.wide ? Math.round((parent.width - Style.gapsOut * 2 - Style.spacing.lg) * 0.58) : parent.width - Style.gapsOut * 2
      // No taller than the screen: past that the content scrolls, above
      // the handle.
      readonly property real handleRoom: handleRow.visible ? handleRow.height + root.pad : 0
      height: Math.min(content.implicitHeight + handleRoom + sheet.contentTopInset + sheet.contentBottomInset, window.height - Style.gapsOut * 2)
      y: Style.gapsOut - (height + Style.gapsOut * 2) * (1 - root.reveal) + drag.offset
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: root.pad

      focus: root.opened
      Keys.onEscapePressed: root.back()

      // Swallow taps inside the sheet so they don't reach the scrim, and turn
      // an upward swipe anywhere on it into a dismiss. Tiles take their taps
      // with a passive TapHandler (Tile.qml), so a swipe that starts on a
      // tile lands here too. A DragHandler above the content would steal the
      // edit list's scrolling and the sliders, so this stays underneath.
      MouseArea {
        id: drag
        anchors.fill: parent
        property real startY: 0
        property real offset: 0
        onPressed: function(mouse) { startY = mouse.y; offset = 0 }
        onPositionChanged: function(mouse) {
          offset = Math.min(0, mouse.y - startY)
          if (mouse.y - startY > Style.space(40) && !root.expanded) root.expanded = true
        }
        onReleased: {
          if (offset < -Style.space(60)) root.dismiss()
          offset = 0
        }
        onCanceled: offset = 0
      }

      Flickable {
        id: sheetFlick
        anchors.fill: parent
        anchors.topMargin: sheet.contentTopInset
        anchors.rightMargin: sheet.contentRightInset
        anchors.bottomMargin: sheet.contentBottomInset + sheet.handleRoom
        anchors.leftMargin: sheet.contentLeftInset
        contentWidth: width
        contentHeight: content.implicitHeight
        // Only once the sheet is cut to the screen: a Flickable with nothing
        // to scroll would still take the swipe that closes the sheet.
        interactive: contentHeight > height + 1
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
          id: content
          width: sheetFlick.width
          spacing: root.pad

          // ---------- Edit mode's header
          Item {
            visible: root.editing
            width: parent.width
            height: visible ? doneButton.height : 0

            FitText {
              anchors.left: parent.left
              anchors.right: editButtons.left
              anchors.rightMargin: Style.spacing.sm
              anchors.verticalCenter: parent.verticalCenter
              text: "Edit tiles"
              size: Style.font.title
              color: root.foreground
              font.bold: true
            }

            Row {
              id: editButtons
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.lg

              SheetButton {
                width: Math.max(80, Style.space(88))
                label: root.confirmReset ? "Reset?" : "Reset"
                danger: root.confirmReset
                foreground: root.foreground
                enabled: !TilesModel.sameLayout(root.layout, TilesModel.DEFAULT_LAYOUT)
                onTapped: root.requestReset()
              }

              SheetButton {
                id: doneButton
                width: Math.max(80, Style.space(88))
                label: "Done"
                primary: true
                foreground: root.foreground
                onTapped: root.finishEditing()
              }
            }
          }

          // ---------- Header: time and date, battery on the right
          Item {
            visible: !root.editing
            width: parent.width
            implicitHeight: visible ? Math.max(headerClock.implicitHeight, headerBattery.implicitHeight, settingsButton.height) : 0

            Column {
              id: headerClock
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.spacing.xxs

              Text {
                textFormat: Text.PlainText
                text: Qt.formatDateTime(clock.date, root.twelveHour ? "h:mm AP" : "HH:mm")
                color: root.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.displayLarge
                font.bold: true
              }

              Text {
                textFormat: Text.PlainText
                text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
                color: Qt.darker(root.foreground, 1.4)
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }

            Text {
              id: headerBattery
              visible: root.hasBattery
              anchors.right: settingsButton.left
              anchors.rightMargin: Style.spacing.md
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: root.hasBattery
                ? (root.battery.state === UPowerDeviceState.Charging ? "󰂄 " : "󰁹 ") + Math.round(root.battery.percentage * 100) + "%"
                : ""
              color: root.foreground
              font.family: Style.font.family
              font.pixelSize: Style.font.title

              // What used it, how long it lasts: the system monitor's Battery tab.
              MouseArea {
                objectName: "batteryTap"
                anchors.centerIn: parent
                width: parent.width + Style.spacing.md * 2
                height: Math.max(56, Style.space(56))
                onClicked: {
                  root.dismiss()
                  Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omamobile.sysmon", "battery"])
                }
              }
            }

            // Omarchy's menu at its root: Setup, Style, Install and the rest
            // (TOUCH-PLAN 1.3). Summon, not toggle: it opens even if the menu
            // was left open under the sheet.
            GlyphButton {
              id: settingsButton
              objectName: "settingsButton"
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              glyph: "󰒓"
              foreground: root.foreground
              onTapped: root.openSettings()
            }
          }

          // ---------- Battery power on the left, network speed on the right. The line keeps its height while the numbers come.
          Item {
            objectName: "meterLine"
            visible: !root.editing && meter.files.battery !== ""
            width: parent.width
            implicitHeight: visible ? powerText.implicitHeight : 0
            Text {
              id: powerText
              anchors.left: parent.left
              anchors.right: speedText.left
              anchors.rightMargin: Style.spacing.md
              textFormat: Text.PlainText
              text: (batterySaver.enabled ? "Saver on  \u00b7  " : "") + (meter.powerLine || " ")
              elide: Text.ElideRight
              color: Qt.darker(root.foreground, 1.4)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            Text {
              id: speedText
              anchors.right: parent.right
              textFormat: Text.PlainText
              text: meter.speedLine
              color: Qt.darker(root.foreground, 1.4)
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
          }

          PanelSeparator { foreground: root.foreground }

          // ---------- Collapsed: the first row of tiles
          Grid {
            id: quickGrid
            objectName: "quickGrid"
            visible: !root.expanded && !root.editing && root.quickTiles.length > 0
            width: parent.width
            columns: root.tileColumns
            columnSpacing: root.gap
            rowSpacing: root.gap
            readonly property real tileWidth: (width - columnSpacing * (columns - 1)) / columns

            Repeater {
              model: root.quickTiles
              delegate: BoundTile {
                host: root
                tileId: modelData
                width: quickGrid.tileWidth
              }
            }
          }

          // ---------- Expanded: every tile, eight to a page
          ListView {
            id: pager
            objectName: "tilePager"
            visible: root.expanded && !root.editing
            width: parent.width
            height: visible ? root.pageRows * root.tileHeight + (root.pageRows - 1) * root.gap : 0
            orientation: ListView.Horizontal
            snapMode: ListView.SnapOneItem
            highlightRangeMode: ListView.StrictlyEnforceRange
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            model: root.tilePages

            delegate: Item {
              width: pager.width
              height: pager.height

              Grid {
                id: pageGrid
                width: parent.width
                columns: root.tileColumns
                columnSpacing: root.gap
                rowSpacing: root.gap
                readonly property real tileWidth: (width - columnSpacing * (columns - 1)) / columns

                Repeater {
                  model: modelData
                  delegate: BoundTile {
                    host: root
                    tileId: modelData
                    width: pageGrid.tileWidth
                  }
                }
              }

              Text {
                visible: modelData.length === 0
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "No tiles. Tap 󰏫 to add some."
                color: Qt.darker(root.foreground, 1.4)
                font.family: Style.font.family
                font.pixelSize: Style.font.body
              }
            }
          }

          // ---------- Page dots and the pencil
          Item {
            visible: root.expanded && !root.editing
            width: parent.width
            height: visible ? editButton.height : 0

            Row {
              anchors.centerIn: parent
              spacing: Style.spacing.md
              visible: root.tilePages.length > 1

              Repeater {
                model: root.tilePages.length
                delegate: Rectangle {
                  width: Math.max(6, Style.space(7))
                  height: width
                  radius: width / 2
                  color: index === pager.currentIndex ? Commons.Color.accent : Util.alpha(root.foreground, 0.3)
                }
              }
            }

            GlyphButton {
              id: editButton
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              glyph: "󰏫"
              foreground: root.foreground
              onTapped: root.startEditing()
            }
          }

          // ---------- Edit mode: the shown tiles, then the ones to add
          Flickable {
            id: editFlick
            visible: root.editing
            width: parent.width
            height: visible ? Math.min(contentHeight, root.editMaxHeight) : 0
            contentWidth: width
            contentHeight: editColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            Column {
              id: editColumn
              width: editFlick.width
              spacing: Style.spacing.lg

              Text {
                width: parent.width
                textFormat: Text.PlainText
                text: "Tap a tile to remove it. Hold and drag to move it."
                color: Qt.darker(root.foreground, 1.4)
                font.family: Style.font.family
                font.pixelSize: Readable.px(Style.font.caption)
                wrapMode: Text.WordWrap
              }

              // The grids reach half a gap past the sheet's padding on each
              // side, so the tiles' outer edges line up with the separators.
              Item {
                x: -root.gap / 2
                width: parent.width + root.gap
                height: editGrid.height

                GridView {
                  id: editGrid
                  width: parent.width
                  height: Math.max(1, Math.ceil(count / root.editColumns)) * cellHeight
                  interactive: false
                  cellWidth: width / root.editColumns
                  cellHeight: root.editTileHeight + root.gap
                  model: editModel
                  property int dragIndex: -1

                  move: Transition { NumberAnimation { properties: "x,y"; duration: Style.duration(140); easing.type: Easing.OutCubic } }
                  moveDisplaced: Transition { NumberAnimation { properties: "x,y"; duration: Style.duration(140); easing.type: Easing.OutCubic } }
                  removeDisplaced: Transition { NumberAnimation { properties: "x,y"; duration: Style.duration(140) } }

                  delegate: Item {
                    width: editGrid.cellWidth
                    height: editGrid.cellHeight

                    EditTile {
                      x: root.gap / 2
                      width: parent.width - root.gap
                      height: root.editTileHeight
                      icon: root.backends[model.tileId] ? root.backends[model.tileId].icon : ""
                      label: TilesModel.label(model.tileId)
                      lifted: editGrid.dragIndex === index
                    }
                  }
                }

                Text {
                  visible: editModel.count === 0
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "No tiles on the sheet"
                  color: Qt.darker(root.foreground, 1.4)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }

                // One touch handler over the whole grid: a tap removes, a hold
                // lifts the tile and moving the finger walks it through the grid.
                MouseArea {
                  id: editTouch
                  anchors.fill: parent
                  pressAndHoldInterval: 350
                  property bool dragging: false

                  onPressAndHold: function(mouse) {
                    var index = editGrid.indexAt(mouse.x, mouse.y)
                    if (index < 0) return
                    editGrid.dragIndex = index
                    dragging = true
                    editFlick.interactive = false
                  }
                  onPositionChanged: function(mouse) {
                    if (!dragging) return
                    var index = editGrid.indexAt(Math.max(0, Math.min(editGrid.width - 1, mouse.x)),
                                                 Math.max(0, Math.min(editGrid.height - 1, mouse.y)))
                    if (index >= 0 && index !== editGrid.dragIndex) {
                      editModel.move(editGrid.dragIndex, index, 1)
                      editGrid.dragIndex = index
                    }
                  }
                  onReleased: editTouch.drop()
                  onCanceled: editTouch.drop()
                  onClicked: function(mouse) {
                    if (dragging) return
                    root.removeTileAt(editGrid.indexAt(mouse.x, mouse.y))
                  }

                  function drop() {
                    if (dragging) root.saveLayout(root.editModelLayout())
                    dragging = false
                    editGrid.dragIndex = -1
                    editFlick.interactive = true
                  }
                }
              }

              PanelSeparator { foreground: root.foreground }

              Text {
                textFormat: Text.PlainText
                text: "Add tiles"
                color: root.foreground
                font.family: Style.font.family
                font.pixelSize: Style.font.subtitle
                font.bold: true
              }

              Text {
                visible: root.spareTiles.length === 0
                textFormat: Text.PlainText
                text: "Every tile is on the sheet"
                color: Qt.darker(root.foreground, 1.4)
                font.family: Style.font.family
                font.pixelSize: Readable.px(Style.font.caption)
              }

              Grid {
                id: spareGrid
                x: -root.gap / 2
                width: parent.width + root.gap
                columns: root.editColumns

                Repeater {
                  model: root.spareTiles
                  delegate: Item {
                    width: spareGrid.width / root.editColumns
                    height: root.editTileHeight + root.gap

                    EditTile {
                      x: root.gap / 2
                      width: parent.width - root.gap
                      height: root.editTileHeight
                      icon: root.backends[modelData] ? root.backends[modelData].icon : ""
                      label: TilesModel.label(modelData)
                      adding: true
                      opacity: spareTouch.pressed ? 0.7 : 1
                    }

                    MouseArea {
                      id: spareTouch
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.addTile(modelData)
                    }
                  }
                }
              }
            }
          }

          PanelSeparator { foreground: root.foreground; visible: !root.editing }

          // ---------- Sliders: brightness always, volume when expanded
          Column {
            visible: !root.editing
            width: parent.width
            spacing: Style.spacing.sm

            SliderRow {
              width: parent.width
              icon: "󰃠"
              value: brightness.percent / 100
              available: brightness.available
              unavailableText: "No backlight"
              onMoved: function(value) { brightness.set(value) }
            }

            SliderRow {
              visible: root.expanded
              width: parent.width
              icon: audio.icon
              value: audio.volume
              available: audio.available
              unavailableText: "No audio output"
              onMoved: function(value) { audio.setVolume(value) }
              onIconClicked: audio.toggleMute()
            }
          }

        }
      }

      // ---------- Handle: a visible cue that the sheet swipes back up
      // Collapsed, a tap on it (or a pull down anywhere) expands the sheet.
      // Under the scrolling part, so it stays in reach when the sheet is
      // taller than the screen.
      Item {
        id: handleRow
        visible: !root.editing
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.bottomMargin: sheet.contentBottomInset
        anchors.leftMargin: sheet.contentLeftInset
        anchors.rightMargin: sheet.contentRightInset
        height: visible ? Math.max(28, Style.space(28)) : 0

        Rectangle {
          anchors.centerIn: parent
          width: Style.space(48)
          height: Math.max(4, Style.space(4))
          radius: height / 2
          color: Util.alpha(root.foreground, 0.35)
        }

        // A thumb-high target (44 px) over the 28 px row: it reaches into
        // the padding above and below, so the layout doesn't move.
        MouseArea {
          objectName: "handle"
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.verticalCenter: parent.verticalCenter
          width: Math.max(96, Style.space(120))
          height: Math.max(44, parent.height)
          cursorShape: Qt.PointingHandCursor
          // This target lies over the sheet's own swipe area, so it swipes too:
          // up puts the pull-down away, down expands it, a tap does either.
          // Measured in the window: the sheet moves with the finger.
          property real startY: 0
          property bool moved: false
          onPressed: function(mouse) { startY = mapToItem(null, mouse.x, mouse.y).y; moved = false; drag.offset = 0 }
          onPositionChanged: function(mouse) {
            var dy = mapToItem(null, mouse.x, mouse.y).y - startY
            if (Math.abs(dy) > Style.space(8)) moved = true
            drag.offset = Math.min(0, dy)
            if (dy > Style.space(40) && !root.expanded) root.expanded = true
          }
          onReleased: {
            if (drag.offset < -Style.space(60)) root.dismiss()
            drag.offset = 0
          }
          onCanceled: drag.offset = 0
          onClicked: if (!moved) root.expanded = !root.expanded
        }
      }
    }

    // ---------- The notification shade: a card under the sheet that slides
    // with it and takes the room left below it, scrolling past that. On
    // its side, beside the sheet, the height of the screen.
    BorderSurface {
      id: shade
      objectName: "shade"

      // Not "top": every Item already has a FINAL top anchor line, and
      // Qt 6.12 refuses to load a file that redeclares it.
      readonly property real shadeTop: root.wide ? sheet.y : sheet.y + sheet.height + Style.spacing.lg
      // Sliding changes position, not the settled notification viewport.
      // Expansion still updates the available room through sheet.height.
      readonly property real restingTop: root.wide ? Style.gapsOut : Style.gapsOut + sheet.height + Style.spacing.lg
      readonly property real room: window.height - restingTop - Style.gapsOut
      readonly property real insets: shade.contentTopInset + shade.contentBottomInset
      readonly property real listHeight: root.notifications.length > 0 ? shadeList.contentHeight : shadeEmpty.implicitHeight
      // The media card and the gap under it, when a player is up.
      readonly property real mediaRoom: mediaCard.visible ? mediaCard.height + shadeColumn.spacing : 0
      readonly property real natural: insets + mediaRoom + shadeHeader.height + shadeColumn.spacing + listHeight

      visible: !root.editing && root.reveal > 0 && room >= insets + mediaRoom + shadeHeader.height
      x: root.wide ? sheet.x + sheet.width + Style.spacing.lg : sheet.x
      y: shadeTop
      width: root.wide ? window.width - Style.gapsOut - x : sheet.width
      height: Math.min(natural, room)
      opacity: root.reveal
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: root.pad

      // Taps on the card stay off the scrim, which would close the sheet.
      // A swipe up on the card moves both cards with the finger and puts
      // them away, as the sheet's own swipe does: drag.offset moves the
      // sheet, and this card hangs under it.
      MouseArea {
        anchors.fill: parent
        property real startY: 0
        onPressed: function(mouse) { startY = mouse.y; drag.offset = 0 }
        onPositionChanged: function(mouse) { drag.offset = Math.min(0, mouse.y - startY) }
        onReleased: {
          if (drag.offset < -Style.space(60)) root.dismiss()
          drag.offset = 0
        }
        onCanceled: drag.offset = 0
      }

      Column {
        id: shadeColumn
        anchors.fill: parent
        anchors.topMargin: shade.contentTopInset
        anchors.rightMargin: shade.contentRightInset
        anchors.bottomMargin: shade.contentBottomInset
        anchors.leftMargin: shade.contentLeftInset
        spacing: Style.spacing.md

        // ---------- What is playing, above the notifications
        MediaCard {
          id: mediaCard
          objectName: "mediaCard"
          width: parent.width
          height: implicitHeight
          player: mediaSource.player
          foreground: root.foreground
          onOpened: root.openMediaApp(mediaSource.player)
        }

        Item {
          id: shadeHeader
          width: parent.width
          height: clearButton.touchSize

          FitText {
            anchors.left: parent.left
            anchors.right: historyButton.visible ? historyButton.left : clearButton.left
            anchors.rightMargin: Style.spacing.lg
            anchors.verticalCenter: parent.verticalCenter
            text: NotificationsModel.title(root.notifications.length)
            size: Style.font.subtitle
            maximumLineCount: 1
            color: root.foreground
            font.bold: true
          }

          SheetButton {
            id: historyButton
            objectName: "openHistory"
            visible: historyPage.keeping
            anchors.right: clearButton.left
            anchors.rightMargin: Style.spacing.md
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(88, Style.space(92))
            label: "History"
            foreground: root.foreground
            onTapped: { root.openPage("history"); root.dismiss() }
          }

          SheetButton {
            id: clearButton
            objectName: "clearNotifications"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(104, Style.space(112))
            label: root.confirmClear ? "Clear all?" : "Clear all"
            danger: root.confirmClear
            foreground: root.foreground
            enabled: root.notifications.length > 0
            onTapped: root.requestClearNotifications()
          }
        }

        Text {
          id: shadeEmpty
          visible: root.notifications.length === 0
          width: parent.width
          textFormat: Text.PlainText
          text: "No notifications"
          color: Qt.darker(root.foreground, 1.4)
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Flickable {
          id: shadeList
          visible: root.notifications.length > 0
          width: parent.width
          height: Math.max(0, shade.height - shade.insets - shade.mediaRoom - shadeHeader.height - shadeColumn.spacing)
          contentWidth: width
          contentHeight: shadeRows.implicitHeight
          // Only when the list is longer than the card: a short list leaves
          // the swipe up to the card, which closes the shade.
          interactive: contentHeight > height + 1
          boundsBehavior: Flickable.StopAtBounds
          clip: true

          Column {
            id: shadeRows
            width: shadeList.width
            spacing: Style.spacing.xs

            Repeater {
              model: root.notificationView
              delegate: NotificationRow {
                host: root
                entry: modelData.entry
                more: modelData.more
                last: modelData.last
                group: modelData.group
                width: shadeRows.width
                swipeEnabled: !shadeList.moving
              }
            }
          }
        }
      }
    }
  }

  // A tile bound to its backend by TilesModel id. `host` is this sheet:
  // inline components don't see the document's ids.
  component BoundTile: Tile {
    property var host: null
    property string tileId: ""
    objectName: "tile-" + tileId
    readonly property var backend: host && host.backends[tileId] ? host.backends[tileId] : null

    icon: backend ? backend.icon : ""
    label: TilesModel.label(tileId)
    status: backend ? backend.status : ""
    active: !!backend && backend.enabled
    available: !!backend && backend.available
    busy: !!backend && backend.busy === true
    details: !!backend && backend.details === true
    detailsUnavailable: !!backend && backend.detailsUnavailable === true
    longPress: !!backend && backend.longPress === true
    hold: !!backend && typeof backend.held === "function"
    onHoldRequested: backend.held()
    onClicked: if (backend) backend.toggle()
    onDetailsRequested: if (backend && typeof backend.openDetails === "function") backend.openDetails()
  }
}
