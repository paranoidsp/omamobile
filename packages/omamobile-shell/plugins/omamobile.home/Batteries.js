// SPDX-License-Identifier: MIT
// The batteries widget's pure parts. A device is
//   { id, name, kind, connected, parts: [{ part, percent, charging, live, at }] }
// with part left, right, case or main, `live` while the device reports it
// now and `at` the Unix second it was last heard. Earphones come from the file of the
// Bluetooth battery helper in this form ("schema": 1), other devices from
// BlueZ (Batteries.qml). Ids are Bluetooth addresses: never log them.
.pragma library

var KEEP = 24 * 3600   // a value older than this is no longer shown
var LOW = 15           // as on the Battery widget
var ICONS = { earbuds: "󱡏", headphones: "󰋋", watch: "󰖉", mouse: "󰍽", keyboard: "󰌌", phone: "󰄜", other: "󰂯" }
var PARTS = ["left", "right", "case", "main"]
var MAX_DEVICES = 32

function percent(value) {
  return typeof value === "number" && isFinite(value) && value >= 0 && value <= 100 ? Math.round(value) : -1
}

// The helper's file: anything broken in it is left out, never an error.
function parse(text) {
  var data
  try { data = JSON.parse(text) } catch (e) { return [] }
  if (!data || data.schema !== 1 || !Array.isArray(data.devices)) return []
  return data.devices.slice(0, MAX_DEVICES).filter(function(d) {
    return d && typeof d.id === "string" && d.id && Array.isArray(d.parts)
  }).map(function(d) {
    var parts = d.parts.filter(function(p) {
      return p && PARTS.indexOf(p.part) >= 0 && percent(p.percent) >= 0 && typeof p.at === "number" && isFinite(p.at)
    }).map(function(p) {
      return { part: p.part, percent: percent(p.percent), charging: p.charging === true, live: p.live === true, at: p.at }
    })
    parts.sort(function(a, b) { return PARTS.indexOf(a.part) - PARTS.indexOf(b.part) })
    return { id: d.id, name: String(d.name || "").slice(0, 60), kind: ICONS[d.kind] ? d.kind : "other", connected: d.connected === true, parts: parts }
  })
}

// BlueZ's icon name (freedesktop) to a kind.
function kindOf(icon) {
  var name = String(icon || "")
  return /headset|headphone|audio/.test(name) ? "headphones" : /watch/.test(name) ? "watch" : /mouse|tablet/.test(name) ? "mouse"
    : /keyboard/.test(name) ? "keyboard" : /phone/.test(name) ? "phone" : "other"
}

// What was known of BlueZ's devices and what it says now (id, name, kind, percent): one that went keeps its last value.
function remember(known, current, now) {
  var next = current.filter(function(d) { return d.id && percent(d.percent) >= 0 }).map(function(d) {
    return { id: d.id, name: String(d.name || "").slice(0, 60), kind: d.kind, connected: true,
             parts: [{ part: "main", percent: percent(d.percent), charging: false, live: true, at: now }] }
  })
  known.forEach(function(d) {
    if (next.some(function(n) { return n.id === d.id })) return
    var p = d.parts[0]
    if (now - p.at > KEEP) return
    // It was heard until now, if it was there until now.
    next.push(Object.assign({}, d, { connected: false, parts: [Object.assign({}, p, { live: false, at: p.live ? now : p.at })] }))
  })
  return next
}

// The file knows more (left, right, case), so it wins.
function merge(fromFile, fromBluez) {
  return fromFile.concat(fromBluez.filter(function(d) {
    return !fromFile.some(function(f) { return f.id.toUpperCase() === d.id.toUpperCase() && f.parts.length > 0 })
  }))
}

function age(seconds) {
  var s = Math.max(0, seconds)
  return s < 60 ? "just now" : s < 3600 ? Math.floor(s / 60) + " min ago" : Math.floor(s / 3600) + " h ago"
}

// One ring per battery: the phone, then what is there now, then what is gone. phone: { percent, charging } or null.
function rings(phone, devices, now) {
  var list = [], gone = []
  if (phone && percent(phone.percent) >= 0)
    list.push({ key: "phone", phone: true, icon: ICONS.phone, mark: "", label: "This phone", percent: percent(phone.percent),
                charging: phone.charging === true, old: false, low: percent(phone.percent) <= LOW && phone.charging !== true })
  devices.forEach(function(d) {
    d.parts.forEach(function(p) {
      if (!p.live && now - p.at > KEEP) return
      var name = { left: "Left", right: "Right", "case": "Case" }[p.part]
      var ring = { key: d.id + "/" + p.part, phone: false, icon: ICONS[d.kind], mark: p.part === "left" ? "L" : p.part === "right" ? "R" : p.part === "case" ? "C" : "",
                   label: p.live ? name || d.name || "Bluetooth" : age(now - p.at), percent: p.percent, charging: p.live && p.charging, old: !p.live,
                   low: p.live && !p.charging && p.percent <= LOW }
      ;(p.live ? list : gone).push(ring)
    })
  })
  return list.concat(gone)
}

// Columns and rows for n rings in a card of w by h, at least `cell` wide and high each; what doesn't fit is left out.
function fit(n, w, h, cell) {
  var columns = Math.max(1, Math.floor(w / cell)), rows = Math.max(1, Math.floor(h / cell))
  var shown = Math.min(n, columns * rows)
  if (shown <= 0) return { columns: 1, rows: 1, shown: 0 }
  // The arrangement with the largest rings; on a tie the fewer rows.
  var best = null
  for (var r = 1; r <= rows; r++) {
    var c = Math.ceil(shown / r)
    if (c > columns) continue
    var size = Math.min(w / c, h / r)
    if (!best || size > best.size + 1) best = { columns: c, rows: r, shown: shown, size: size }
  }
  return best
}
