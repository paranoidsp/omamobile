// SPDX-License-Identifier: MIT
// Pure helpers for the phone status bar. The glyph sets match Omarchy's own
// network (panels/network/Model.js) and power (panels/power/Model.js) panels,
// so the phone reads the same as the desktop bar.

function isAuxiliaryDevice(device) {
  var name = String((device && device.name) || "")
  return /^(?:aware_|p2p-)/.test(name)
}

function findDevice(devices, type) {
  var list = devices || []
  var managedPrimary = null
  var managedFallback = null
  var fallback = null
  for (var i = 0; i < list.length; i++) {
    var device = list[i]
    if (!device || device.type !== type) continue
    if (device.connected) return device
    var managed = device.nmManaged !== false
    if (managed && !isAuxiliaryDevice(device)) {
      if (!managedPrimary) managedPrimary = device
    } else if (managed) {
      if (!managedFallback) managedFallback = device
    } else if (!fallback) {
      fallback = device
    }
  }
  return managedPrimary || managedFallback || fallback
}

function connectedNetwork(networks) {
  var list = networks || []
  for (var i = 0; i < list.length; i++)
    if (list[i] && list[i].connected) return list[i]
  return null
}

// 0..4 bars. With the bars shown before, they change only 5 points past a
// step, so a signal at the edge doesn't flicker (after upstream's PR 1435).
function wifiLevel(strength, before) {
  var s = Math.max(0, Math.min(100, Number(strength) || 0))
  var level = Math.max(0, Math.ceil(s / 20) - 1)
  if (!(before >= 0 && before <= 4)) return level
  while (level > before && s <= level * 20 + 5) level--
  while (level < before && s >= (level + 1) * 20 - 5) level++
  return level
}

// trouble: "none" or "portal" puts the font's warning mark beside the bars.
function wifiIcon(strength, trouble, before) {
  var level = wifiLevel(strength, before)
  if (trouble) return String.fromCodePoint([0xF092B, 0xF0920, 0xF0923, 0xF0926, 0xF0929][level])
  return ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"][level]
}

// The service's word for Wi-Fi alone, or without one NetworkManager's
// overall connectivity (`states`: its enum).
function wifiTrouble(word, connectivity, states) {
  if (word === "none" || word === "portal") return word
  if (word === "ok") return ""
  if (connectivity === states.Portal) return "portal"
  return connectivity === states.Limited || connectivity === states.None ? "none" : ""
}

// kind: "wifi" | "ethernet" | "off" | "disconnected"
function networkIcon(kind, strength, trouble, before) {
  if (kind === "wifi") return wifiIcon(strength, trouble, before)
  if (kind === "ethernet") return "󰈀"
  if (kind === "off") return "󰤭"
  return "󰤮"
}

function cellularIcon(strength) {
  if (strength < 0) return "󰞃"
  var icons = ["󰢿", "󰢼", "󰢽", "󰢾"]
  return icons[Math.max(0, Math.min(3, Math.floor(strength / 25.01)))]
}

// The mobile network, from bin/omamobile-cell-watch's line: "" hides it.
// Strength -1 (registered, no reading yet) is the empty bars, not "off".
function cellGlyph(cell) {
  if (!cell || !cell.modem || cell.state === "none") return ""
  switch (cell.state) {
  case "off": return String.fromCodePoint(0xF001D)
  case "no-sim": case "locked": case "failed": return String.fromCodePoint(0xF0783)
  case "searching": return String.fromCodePoint(0xF08BF)
  }
  // Mobile data off: the bars alone, as Android shows them (cellText leaves
  // the network type out). Calls and texts still use this signal.
  if (cell.strength < 0) return String.fromCodePoint(0xF08BF)
  return cellularIcon(cell.strength)
}

// The words beside it: the SIM's trouble, or the network type (and "R"
// when roaming) once registered.
function cellText(cell) {
  if (!cell || !cell.modem) return ""
  if (cell.state === "no-sim") return "No SIM"
  if (cell.state === "locked") return "SIM locked"
  if (cell.state === "registered" || cell.state === "connected")
    return cell.data === false ? "" : (cell.tech || "") + (cell.roaming ? (cell.tech ? " R" : "R") : "")
  return ""
}

function parseCell(line) {
  var v
  try { v = JSON.parse(String(line || "")) } catch (e) { return null }
  if (!v || typeof v !== "object") return null
  return { modem: v.modem === true, state: String(v.state || "none"), strength: Number(v.strength),
           tech: String(v.tech || ""), roaming: v.roaming === true,
           data: v.data === true ? true : (v.data === false ? false : null) }
}

// "4G" for what the modem calls LTE; the older ones keep their letters.
function techShort(tech) { return tech === "LTE" ? "4G" : (tech || "data") }

// bar.signs: "two" icons (the default), "one" connection sign, or "all" in the
// battery's ring. A config from before has the switch bar.connectionSign
// instead: on is "one".
var SIGN_LAYOUTS = ["two", "one", "all"]
function signLayout(config) {
  var c = config && typeof config === "object" ? config : {}
  if (SIGN_LAYOUTS.indexOf(c.signs) >= 0) return c.signs
  return c.connectionSign === true ? "one" : "two"
}

// bar.signsSize: how large the all-in-one sign is, in percent of the bar's height.
function signScale(config) {
  var n = config && typeof config === "object" ? Number(config.signsSize) : NaN
  return n >= 70 && n <= 100 ? n / 100 : 1
}

// One sign for the connection (ConnectionSign.qml; bar.signs "one" and "all"): the
// Wi-Fi fan on top, the mobile network under it. `s`: kind and level and
// trouble as the two icons have them, cell as parseCell, and the two switches.
//   top     what carries, or could: "wifi" (lit 0..3 of point and two arcs;
//           off: not connected or switched off, struck through), "data" (tech in its place), "ethernet",
//           "plane", "" (hidden)
//   warn    Wi-Fi without internet (or asking to sign in)
//   beside  "4G" beside the fan: mobile data carries because that Wi-Fi can't
//   bottom  "dots" (lit 0..4), "cross" (no mobile network), "sim" (no SIM),
//           "lock" (SIM locked), "plane" (airplane mode), "" (no modem)
// While a search is fresh (`s.searching`, see freshSearch) the dots stay faint
// and no cross is drawn: the cross is for a network that is really missing.
function connectionSign(s) {
  var cell = s.showCell !== false && s.cell && s.cell.modem && s.cell.state !== "none" ? s.cell : null
  var showWifi = s.showWifi !== false
  var registered = !!cell && (cell.state === "registered" || cell.state === "connected")
  var carries = registered && cell.data === true && s.kind !== "ethernet" && (s.kind !== "wifi" || !!s.trouble)
  var airplane = !!cell && cell.state === "off"
  var sign = { top: "", lit: 0, off: false, warn: false, tech: "", beside: "", bottom: "", dots: 0, roaming: false }
  if (showWifi && s.kind === "ethernet") sign.top = "ethernet"
  else if (showWifi && s.kind === "wifi") {
    sign.top = "wifi"
    sign.lit = s.level >= 3 ? 3 : (s.level === 2 ? 2 : 1)
    sign.warn = !!s.trouble
    if (carries) sign.beside = techShort(cell.tech)
  } else if (carries) { sign.top = "data"; sign.tech = techShort(cell.tech) }
  else if (airplane) sign.top = "plane"
  else if (showWifi) { sign.top = "wifi"; sign.off = true }
  if (!cell) return sign
  if (airplane) sign.bottom = sign.top === "plane" ? "" : "plane"
  else if (cell.state === "no-sim") sign.bottom = "sim"
  else if (cell.state === "locked") sign.bottom = "lock"
  else if (registered) {
    sign.bottom = "dots"
    sign.dots = cell.strength < 0 ? 0 : Math.max(1, Math.min(4, Math.floor(cell.strength / 25.01) + 1))
    sign.roaming = cell.roaming === true
  } else sign.bottom = cell.state === "searching" && s.searching ? "dots" : "cross"
  return sign
}

// Whether a change of the modem's state starts a fresh search, one that the
// sign and the card give some time: after a start or airplane mode, not when a
// network that was there is lost.
function freshSearch(before, now) {
  return now === "searching" && before !== "registered" && before !== "connected" && before !== "searching"
}

// The words of the sign's card (ConnectionCard.qml): Wi-Fi first, then the
// mobile network. `s`: kind, trouble, wifiEnabled, name, cell, and the sign.
function connectionCard(s) {
  var wifi = "Not connected"
  if (s.kind === "ethernet") wifi = "Network cable in use"
  else if (!s.wifiEnabled) wifi = "Off"
  else if (s.kind === "wifi") wifi = s.trouble === "portal" ? "Sign in needed" : (s.trouble ? "No internet" : "Connected")
  var cell = s.cell && s.cell.modem && s.cell.state !== "none" ? s.cell : null
  var card = { wifiTitle: s.kind === "wifi" && s.name ? String(s.name) : "Wi-Fi", wifiStatus: wifi, wifiOn: s.wifiEnabled === true,
               mobile: !!cell, mobileStatus: "", mobileSwitch: false, dataOn: false }
  if (!cell) return card
  var registered = cell.state === "registered" || cell.state === "connected"
  card.dataOn = cell.data === true
  card.mobileSwitch = registered || cell.state === "searching"
  if (cell.state === "off") card.mobileStatus = "Airplane mode"
  else if (cell.state === "no-sim") card.mobileStatus = "No SIM"
  else if (cell.state === "locked") card.mobileStatus = "SIM locked"
  else if (!registered) card.mobileStatus = cell.state === "searching" && s.searching ? "Searching\u2026" : "No network: no calls"
  else card.mobileStatus = (cell.roaming ? "Roaming · " : "") + (cell.tech ? techShort(cell.tech) + " · " : "")
    + (cell.strength < 0 ? "" : "signal " + Math.max(1, Math.min(4, Math.floor(cell.strength / 25.01) + 1)) + " of 4 · ")
    + (card.dataOn ? "data on" : "data off")
  return card
}

// The call chip: the elapsed time of the call in progress, "" for none.
// Calls as bin/omamobile-call-watch reports them.
function callChip(line, nowMs) {
  var v
  try { v = JSON.parse(String(line || "")) } catch (e) { return null }
  if (!v || !v.agent || !Array.isArray(v.calls)) return ""
  var order = ["active", "held", "dialing", "ringing-out"]
  for (var o = 0; o < order.length; o++)
    for (var i = 0; i < v.calls.length; i++) {
      var c = v.calls[i]
      if (!c || c.state !== order[o]) continue
      if (c.state === "active" && Number(c.answeredMs) > 0) return elapsed(nowMs - Number(c.answeredMs))
      return c.state === "held" ? "On hold" : "Calling"
    }
  return ""
}

// The screen recording chip: the time since `startedSec` (epoch seconds).
function recChip(startedSec, nowMs) {
  var s = Number(startedSec)
  if (!(s > 0)) return ""
  return elapsed(Math.max(0, Number(nowMs) - s * 1000))
}

function elapsed(ms) {
  var t = Math.max(0, Math.floor((Number(ms) || 0) / 1000))
  var h = Math.floor(t / 3600), m = Math.floor((t % 3600) / 60), s = t % 60
  var ss = (s < 10 ? "0" : "") + s
  return h > 0 ? h + ":" + (m < 10 ? "0" : "") + m + ":" + ss : m + ":" + ss
}

// Unread notifications: Omarchy's history files are named
// <timestamp>-<id>.json (milliseconds since the epoch), and quick settings
// records the newest one its shade has shown. 0 for a name without one.
function stampOf(name) {
  var match = /^(\d+)-/.exec(String(name || ""))
  return match ? Number(match[1]) : 0
}

function parseStamp(text) {
  var value = Number(String(text === undefined || text === null ? "" : text).trim())
  return isFinite(value) && value > 0 ? value : 0
}

function unreadCount(names, seen) {
  var list = names || []
  var since = parseStamp(seen)
  var count = 0
  for (var i = 0; i < list.length; i++)
    if (/\.json$/.test(String(list[i])) && stampOf(list[i]) > since) count++
  return count
}

// Omarchy 4.5 keeps its history in one file, history.json: a JSON array of
// rows, each with `ts`, when it arrived, in seconds. The shade's mark is in
// milliseconds, rounded as its NotificationsModel.storeEntry rounds them.
function unreadStored(text, seen) {
  var rows = null
  try { rows = JSON.parse(String(text === undefined || text === null ? "" : text)) } catch (error) { return 0 }
  if (!Array.isArray(rows)) return 0
  var since = parseStamp(seen)
  var count = 0
  for (var i = 0; i < rows.length; i++) {
    var ts = rows[i] && typeof rows[i] === "object" ? Number(rows[i].ts) : 0
    if (isFinite(ts) && ts > 0 && Math.round(ts * 1000) > since) count++
  }
  return count
}

function batteryIcon(percent, charging, full) {
  if (percent < 0) return ""
  if (full) return "󰁹"
  var chargingIcons = ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
  var defaultIcons = ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
  var index = Math.max(0, Math.min(9, Math.floor(percent / 10)))
  return charging ? chargingIcons[index] : defaultIcons[index]
}

// The bar's own keys in shell.json's bar object (batteryStyle, statusIcons).
var BATTERY_STYLES = ["icon", "percent", "icon-percent", "horizontal", "horizontal-percent", "ring"]
var STATUS_ICONS = ["bluetooth", "wifi", "cell", "dnd", "unread", "power", "speed"]

// bar.batteryStyle, one of BATTERY_STYLES. Without one (or an unknown one)
// the older bar.showBatteryPercent decides, as it did before: false is the
// icon alone, anything else the icon and the number.
function batteryStyle(config) {
  var c = config && typeof config === "object" ? config : {}
  var s = c.batteryStyle
  if (typeof s === "string" && BATTERY_STYLES.indexOf(s) >= 0) return s
  return c.showBatteryPercent === false ? "icon" : "icon-percent"
}

// bar.ring {number, bolt, direction}: only an explicit false hides one. What is used up grows clockwise from the top;
// with direction "fills" the charge does.
function ringLook(config) {
  var r = config && typeof config === "object" && config.ring && typeof config.ring === "object" ? config.ring : {}
  return { number: r.number !== false, bolt: r.bolt !== false, emptiesClockwise: r.direction !== "fills" }
}

// bar.statusIcons.<name>: only an explicit false hides an icon.
function iconShown(config, name) {
  var c = config && typeof config === "object" ? config : {}
  var icons = c.statusIcons && typeof c.statusIcons === "object" ? c.statusIcons : {}
  return icons[name] !== false
}

// The bolt shown beside the styles whose glyph has none (BatteryIndicator:
// the icon styles use the charging glyphs, which carry one).
function boltGlyph() { return String.fromCodePoint(0xF140B) }

function batteryLow(percent, charging) {
  return percent >= 0 && percent <= 10 && charging !== true
}

// A device's camera-hole insets from bar-cutout.json ({"left": n,
// "right": n}, logical px). Anything unreadable or not a positive number is
// left out, so the bar keeps its stock inset on that side.
function parseCutout(text) {
  var v
  try { v = JSON.parse(String(text || "")) } catch (e) { return {} }
  var out = {}
  if (!v || typeof v !== "object") return out
  ;["left", "right"].forEach(function(side) {
    var n = Number(v[side])
    if (typeof v[side] === "number" && isFinite(n) && n > 0) out[side] = n
  })
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    findDevice: findDevice, connectedNetwork: connectedNetwork, wifiIcon: wifiIcon, wifiLevel: wifiLevel, wifiTrouble: wifiTrouble, networkIcon: networkIcon,
    cellularIcon: cellularIcon, cellGlyph: cellGlyph, cellText: cellText, parseCell: parseCell,
    signLayout: signLayout, signScale: signScale, SIGN_LAYOUTS: SIGN_LAYOUTS, connectionSign: connectionSign, connectionCard: connectionCard, freshSearch: freshSearch, techShort: techShort, callChip: callChip, recChip: recChip, elapsed: elapsed, batteryIcon: batteryIcon,
    batteryStyle: batteryStyle, ringLook: ringLook, iconShown: iconShown, boltGlyph: boltGlyph, batteryLow: batteryLow,
    BATTERY_STYLES: BATTERY_STYLES, STATUS_ICONS: STATUS_ICONS,
    stampOf: stampOf, parseStamp: parseStamp, unreadCount: unreadCount, unreadStored: unreadStored,
    parseCutout: parseCutout
  }
}
