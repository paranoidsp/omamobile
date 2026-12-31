// SPDX-License-Identifier: MIT
// The quick-settings tile layout: which tiles the sheet shows, in what order,
// and the tiles the edit mode offers to add. Pure functions over arrays of
// The Mobile data tile's line while data is off: "Off", unless the modem
// says why it couldn't be on (no SIM, a locked SIM, the modem off or failed,
// no signal), which is what someone tapping it needs to know.
var DATA_PROBLEMS = ["No SIM", "SIM locked", "Modem off", "Modem failed", "No signal"]
function dataOffStatus(status) {
  status = String(status || "")
  return DATA_PROBLEMS.indexOf(status) >= 0 ? status : "Off"
}

// tile ids, so QuickSettings.qml can rebuild its views from a plain list and
// Node can test the rules in test/tiles-model.js through module.exports.
//
// The layout is per user, in ~/.config/omamobile/quicksettings.json:
//   { "version": 2, "tiles": ["wifi", "bluetooth", ...] }
// Unknown ids (a tile a later version dropped) and duplicates are skipped;
// a missing or unreadable file means the default layout.

// Version 2: the Keyboard tile stands in the first row, since a full screen
// has no other way to the keyboard. A layout from before gets it there once,
// as it is read; the next save writes version 2, and from then on the tile is
// where the owner put it, or gone if removed.
var VERSION = 2

// Every tile the sheet knows, in the order the "available" list shows them.
var CATALOG = [
  { id: "wifi", label: "Wi-Fi" },
  { id: "bluetooth", label: "Bluetooth" },
  { id: "mobile-data", label: "Mobile data" },
  { id: "airplane", label: "Airplane mode" },
  { id: "hotspot", label: "Hotspot" },
  { id: "tailscale", label: "Tailscale" },
  { id: "dnd", label: "Do not disturb" },
  { id: "sound", label: "Sound mode" },
  { id: "torch", label: "Torch" },
  { id: "rotation-lock", label: "Auto-rotate" },
  { id: "location", label: "Location" },
  { id: "nfc", label: "NFC" },
  { id: "battery-saver", label: "Battery saver" },
  { id: "reading", label: "Reading" },
  { id: "dark-theme", label: "Dark theme" },
  { id: "night-light", label: "Night light" },
  { id: "stay-awake", label: "Stay awake" },
  { id: "mic", label: "Microphone" },
  { id: "screenshot", label: "Screenshot" },
  { id: "screen-record", label: "Screen record" },
  { id: "fingerprint", label: "Fingerprint" },
  { id: "keyboard", label: "Keyboard" },
  { id: "clipboard", label: "Clipboard" },
  { id: "dictation", label: "Dictation" },
  { id: "sysmon", label: "System monitor" },
  { id: "timer", label: "Timer" },
  { id: "sleep-now", label: "Sleep now" },
  { id: "sleep-power", label: "Sleep on power" }
]

// The first four are the collapsed sheet's row, as on Android: the toggles
// reached for most. Clipboard and Dictation close the second page: Omarchy
// reaches them only by keyboard shortcut, so a tile is their touch path
// (TOUCH-PLAN 1.12), and appending them leaves the first page as it was.
var DEFAULT_LAYOUT = [
  "wifi", "bluetooth", "dnd", "keyboard",
  "torch", "mobile-data", "rotation-lock", "airplane",
  "location", "battery-saver", "dark-theme", "night-light",
  "nfc", "fingerprint", "clipboard", "dictation"
]

var QUICK_COUNT = 4
var PAGE_SIZE = 8

function known(id) {
  for (var i = 0; i < CATALOG.length; i++)
    if (CATALOG[i].id === id) return true
  return false
}

function label(id) {
  for (var i = 0; i < CATALOG.length; i++)
    if (CATALOG[i].id === id) return CATALOG[i].label
  return String(id)
}

function defaults() {
  return DEFAULT_LAYOUT.slice()
}

// Known ids only, each once, in the given order. Anything that isn't an
// array falls back to the default; an empty array stays empty (the user
// removed every tile, which edit mode allows).
function sanitize(layout) {
  if (!Array.isArray(layout)) return defaults()
  var seen = {}
  var out = []
  for (var i = 0; i < layout.length; i++) {
    var id = layout[i]
    if (typeof id !== "string" || !known(id) || seen[id]) continue
    seen[id] = true
    out.push(id)
  }
  return out
}

function parseConfig(text) {
  var data = null
  try { data = JSON.parse(String(text || "")) } catch (error) { return defaults() }
  if (!data || typeof data !== "object" || !Array.isArray(data.tiles)) return defaults()
  var list = sanitize(data.tiles)
  return Number(data.version) >= 2 ? list : withKeyboardUpFront(list)
}

// The Keyboard tile into the first row (its last place), if it isn't there.
// A layout with no tiles at all stays so.
function withKeyboardUpFront(list) {
  var at = indexOf(list, "keyboard")
  if (list.length === 0 || (at >= 0 && at < QUICK_COUNT)) return list
  var rest = list.filter(function(id) { return id !== "keyboard" })
  rest.splice(Math.min(QUICK_COUNT - 1, rest.length), 0, "keyboard")
  return rest
}

// A layout from the command line: a JSON array, or ids separated by spaces
// or commas. Null for anything else.
function parseList(text) {
  var value = String(text === undefined || text === null ? "" : text).trim()
  if (value.charAt(0) === "[") {
    var list = null
    try { list = JSON.parse(value) } catch (error) { return null }
    return Array.isArray(list) ? sanitize(list) : null
  }
  if (value === "" || !/^[a-z, -]*$/.test(value)) return null
  return sanitize(value.split(/[\s,]+/).filter(function(id) { return id.length > 0 }))
}

function serialize(layout) {
  return JSON.stringify({ version: VERSION, tiles: sanitize(layout) }, null, 2) + "\n"
}

// Catalog order, minus what the layout already shows.
function available(layout) {
  var shown = {}
  var list = sanitize(layout)
  for (var i = 0; i < list.length; i++) shown[list[i]] = true
  var out = []
  for (var j = 0; j < CATALOG.length; j++)
    if (!shown[CATALOG[j].id]) out.push(CATALOG[j].id)
  return out
}

function indexOf(layout, id) {
  for (var i = 0; i < layout.length; i++)
    if (layout[i] === id) return i
  return -1
}

// Move the tile at `from` so it ends up at `to`; out-of-range indices clamp.
function move(layout, from, to) {
  var list = sanitize(layout)
  if (from < 0 || from >= list.length) return list
  var target = Math.max(0, Math.min(list.length - 1, to))
  var item = list.splice(from, 1)[0]
  list.splice(target, 0, item)
  return list
}

// Append (or insert at `at`) a known tile that isn't shown yet.
function add(layout, id, at) {
  var list = sanitize(layout)
  if (!known(id) || indexOf(list, id) >= 0) return list
  var index = (typeof at === "number" && at >= 0 && at <= list.length) ? at : list.length
  list.splice(index, 0, id)
  return list
}

function remove(layout, id) {
  return sanitize(layout).filter(function(item) { return item !== id })
}

function sameLayout(a, b) {
  if (!Array.isArray(a) || !Array.isArray(b) || a.length !== b.length) return false
  for (var i = 0; i < a.length; i++)
    if (a[i] !== b[i]) return false
  return true
}

function isDefault(layout) {
  return sameLayout(sanitize(layout), DEFAULT_LAYOUT)
}

function quickRow(layout, count) {
  return sanitize(layout).slice(0, typeof count === "number" ? count : QUICK_COUNT)
}

// The expanded grid's pages; always at least one, so an empty layout still
// has a page to show the "no tiles" hint on.
function pages(layout, size) {
  var per = Math.max(1, size || PAGE_SIZE)
  var list = sanitize(layout)
  var out = []
  for (var i = 0; i < list.length; i += per) out.push(list.slice(i, i + per))
  if (out.length === 0) out.push([])
  return out
}

// The state probe (tile-state.sh) prints key=value lines; later lines win.
function parseProbe(text) {
  var out = {}
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i]
    var eq = line.indexOf("=")
    if (eq <= 0) continue
    var key = line.slice(0, eq).trim()
    if (!/^[a-z_]+$/.test(key)) continue
    out[key] = line.slice(eq + 1).trim()
  }
  return out
}

// Do not disturb: what alarms do then, on the tile, so nobody is surprised.
function dndStatus(enabled, alarms) {
  if (!enabled) return "Off"
  return alarms === "off" ? "On, no alarms" : alarms === "loud" ? "On, alarms ring" : alarms === "vibrate" ? "On, alarms vibrate" : "On"
}

// Status lines for the probed tiles, from parseProbe's object.
// The Sound mode tile's status from tile-state.sh's sound_mode key.
function soundStatus(mode) {
  if (mode === "ring") return "Ring"
  if (mode === "vibrate") return "Vibrate"
  if (mode === "silent") return "Silent"
  return "No sound profile"
}

function powerStatus(profile) {
  if (profile === "power-saver") return "On"
  if (profile === "performance") return "Off · performance"
  if (profile === "balanced") return "Off"
  return "No power profiles"
}

// The Reading tile: tile-state.sh's reading key, or the choice just tapped.
function readingStatus(mode) {
  if (mode === "offline") return "On · airplane"
  if (mode === "on") return "On"
  if (mode === "unfinished") return "Tap to finish"
  if (mode === "off") return "Off"
  return "Not installed"
}

// The Dictation tile's status from tile-state.sh's dictation key: voxtype
// missing, installed but its daemon not running, idle, recording, or
// transcribing what was recorded.
function dictationStatus(state) {
  if (state === "on") return "Listening"
  if (state === "busy") return "Transcribing…"
  if (state === "off") return "Off"
  if (state === "down") return "Not running"
  return "Not installed"
}

function themeName(name) {
  return String(name || "").split("-").filter(function(part) { return part.length > 0 })
    .map(function(part) { return part.charAt(0).toUpperCase() + part.slice(1) }).join(" ")
}

// The Mobile data tile's icon: signal bars from tile-state.sh's data_signal
// (0-100 while registered, -1 or missing with no network), the same glyphs
// as the bar's StatusModel.cellularIcon, where 0 is the empty bars
// (registered, no reading yet). Crossed out only with no modem, mobile data
// off, or no network.
function dataSignal(value) {
  var text = String(value === undefined || value === null ? "" : value).trim()
  if (!/^-?[0-9]+$/.test(text)) return -1
  var n = parseInt(text, 10)
  return n < 0 ? -1 : Math.min(100, n)
}

function dataIcon(available, enabled, signal) {
  var strength = dataSignal(signal)
  if (!available || !enabled || strength < 0) return String.fromCodePoint(0xF0783)
  var bars = [0xF08BF, 0xF08BC, 0xF08BD, 0xF08BE]
  return String.fromCodePoint(bars[Math.max(0, Math.min(3, Math.floor(strength / 25.01)))])
}

// The torch: the LEDs that brightnessctl lists (--class=leds --list
// --machine-readable, "name,leds,current,percent%,max" per line) that make
// up the rear flash. white:torch (leds-lm3644) alone when it exists; else
// every LED named for a torch; else every flash LED (a Qualcomm PMIC's
// flash LEDs, e.g. a white and an amber one, lit together as the stock
// torch does). Returns { devices: [names], on: any lit }.
function pickTorch(text) {
  var leds = []
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var parts = lines[i].trim().split(",")
    if (parts.length < 5 || parts[1] !== "leds") continue
    var current = parseInt(parts[2], 10)
    if (!isFinite(current)) continue
    leds.push({ name: parts[0], current: current })
  }
  function pick(test) { return leds.filter(function(l) { return test(l.name) }) }
  var chosen = pick(function(n) { return n === "white:torch" })
  if (chosen.length === 0) chosen = pick(function(n) { return /torch/i.test(n) })
  if (chosen.length === 0) chosen = pick(function(n) { return /flash/i.test(n) })
  return {
    devices: chosen.map(function(l) { return l.name }),
    on: chosen.some(function(l) { return l.current > 0 })
  }
}

// The Stay awake tile's status: with an end (seconds since the epoch,
// tile-state.sh's stayawake_until) the time left, "On · 42m left", else
// "Screen stays on" or "Off". now is a Date, for the tests.
function stayAwakeStatus(enabled, until, now) {
  if (!enabled) return "Off"
  var t = Number(until) || 0
  var n = now instanceof Date ? now.getTime() : Date.now()
  if (t * 1000 <= n) return "Screen stays on"
  var m = Math.ceil((t * 1000 - n) / 60000)
  return "On · " + (m < 60 ? m + "m" : Math.floor(m / 60) + "h " + (m % 60 < 10 ? "0" : "") + m % 60 + "m") + " left"
}

if (typeof module !== "undefined") {
  module.exports = {
    VERSION: VERSION,
    CATALOG: CATALOG,
    DEFAULT_LAYOUT: DEFAULT_LAYOUT,
    QUICK_COUNT: QUICK_COUNT,
    PAGE_SIZE: PAGE_SIZE,
    known: known,
    label: label,
    defaults: defaults,
    sanitize: sanitize,
    parseConfig: parseConfig,
    withKeyboardUpFront: withKeyboardUpFront,
    parseList: parseList,
    serialize: serialize,
    available: available,
    indexOf: indexOf,
    move: move,
    add: add,
    remove: remove,
    sameLayout: sameLayout,
    isDefault: isDefault,
    quickRow: quickRow,
    pages: pages,
    parseProbe: parseProbe,
    powerStatus: powerStatus,
    soundStatus: soundStatus,
    readingStatus: readingStatus,
    dndStatus: dndStatus,
    dictationStatus: dictationStatus,
    themeName: themeName,
    dataSignal: dataSignal,
    dataIcon: dataIcon,
    pickTorch: pickTorch,
    stayAwakeStatus: stayAwakeStatus,
    dataOffStatus: dataOffStatus
  }
}

