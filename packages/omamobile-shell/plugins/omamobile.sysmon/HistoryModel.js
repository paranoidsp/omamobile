// SPDX-License-Identifier: MIT
// The History tab's pure parts: `omamobile-battery history day|week|month` in, what the page shows out. No QML here, so
// test/history-model.js runs it under Node. null in a list means nothing was recorded then, which isn't 0.

var SCHEMA = "omamobile-history/1"
var RANGES = [["day", "Day"], ["week", "Week"], ["month", "Month"]]
// name, on its button, above its bars on an app's page
var METRICS = [["screen", "Screen", "Screen time"], ["battery", "Battery", "Battery"], ["data", "Data", "Data"], ["wakes", "Wake-ups", "Wake-ups, screen off"]]
var FIELDS = { screen: ["screen"], battery: ["mAh"], data: ["wifi", "mobile"], wakes: ["wakes"] }
var WD = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
var MO = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

// The recorder's small program for this page, much quicker than the whole recorder. Through a shell: a program that isn't there then
// still ends, and the page can say what is missing.
function argv(range) { return ["sh", "-c", 'exec /usr/lib/omamobile-battery-stats/history.py "$1"', "sh", range] }

function parse(text) {
  try {
    var h = JSON.parse(String(text || ""))
    if (!h || h.schema !== SCHEMA || !h.slots || !h.apps || !h.by) return null
    // the recorder counts wake-ups by app only: all of them are the phone's
    if (!h.by.wakes) {
      var all = {}
      h.apps.forEach(function(a) { if (a.by.wakes) plus(all, { wakes: a.by.wakes }) })
      if (all.wakes) h.by.wakes = all.wakes
    }
    return h
  } catch (e) {
    return null
  }
}

function sum(list) {
  var n = null
  for (var i = 0; list && i < list.length; i++) if (list[i] !== null) n = (n || 0) + list[i]
  return n
}
// One slot of a list, or all of it added up.
function at(list, slot) { return !list ? null : slot >= 0 ? list[slot] : sum(list) }

function value(by, metric, slot) {
  var out = null, f = FIELDS[metric]
  for (var i = 0; i < f.length; i++) {
    var v = at(by[f[i]], slot)
    if (v !== null && v !== undefined) out = (out || 0) + v
  }
  return out
}

function span(secs) {
  var m = Math.round(secs / 60)
  if (m < 1) return secs > 0 ? "<1 min" : "0 min"
  return m < 60 ? m + " min" : Math.floor(m / 60) + " h" + (m % 60 ? " " + m % 60 + " min" : "")
}

function bytes(kb) {
  if (!(kb >= 0.5)) return "0 MB"
  if (kb < 1000) return Math.round(kb) + " kB"
  if (kb < 1e6) return (kb / 1e3).toFixed(kb < 1e4 ? 1 : 0) + " MB"
  return (kb / 1e6).toFixed(1) + " GB"
}

function count(n) {
  n = Math.round(n)
  return n < 10000 ? String(n) : n < 999500 ? Math.round(n / 1e3) + " thousand" : (n / 1e6).toFixed(1) + " million"
}
function times(n) { return Math.round(n) === 1 ? "once" : count(n) + " times" }

function percent(mah, h) {
  var p = h.capacity_mAh > 0 ? mah * 100 / h.capacity_mAh : 0
  return p <= 0 ? "0%" : p < 0.1 ? "<0.1%" : p < 10 ? p.toFixed(1) + "%" : Math.round(p) + "%"
}

function text(v, metric, h) {
  if (v === null || v === undefined) return "-"
  return metric === "screen" ? span(v) : metric === "battery" ? percent(v, h) : metric === "wakes" ? count(v) : bytes(v)
}

function two(n) { return n < 10 ? "0" + n : String(n) }
function slotName(h, i) {
  if (!h || !h.slots[i]) return ""
  var d = new Date(h.slots[i][0] * 1000)
  if (h.range === "day") return two(d.getHours()) + ":00 to " + two(new Date(h.slots[i][1] * 1000).getHours()) + ":00"
  if (i === h.slots.length - 1) return "Today"
  return WD[d.getDay()] + " " + d.getDate() + " " + MO[d.getMonth()]
}
function tick(h, i) {
  if (!h || !h.slots[i]) return ""
  var d = new Date(h.slots[i][0] * 1000)
  if (h.range === "day") return d.getHours() % 6 === 0 ? two(d.getHours()) + ":00" : ""
  if (h.range === "week") return WD[d.getDay()]
  return (h.slots.length - 1 - i) % 7 === 0 ? d.getDate() + " " + MO[d.getMonth()] : ""
}

// How many days this was recorded on: wake-ups, data and each app's screen time are counted since a later version than the rest.
function daysOf(h, metric, ofApp) {
  var n = 0, began = false
  for (var i = 0; i < h.slots.length; i++) {
    if (!((h.by.rec || [])[i] > 0)) continue
    if (!ofApp || metric !== "screen") { if (value(h.by, metric, i) !== null) n++; continue }
    // the phone's own screen time is older than the apps'; once theirs has begun, a day without any is a day
    began = began || h.apps.some(function(a) { return value(a.by, metric, i) !== null })
    if (began) n++
  }
  return n
}

// The number on top and the line under it.
function head(h, metric, slot, by) {
  if (!h) return { big: "", sub: "" }
  var b = by || h.by, v = value(b, metric, slot)
  if (slot >= 0) return { big: text(v, metric, h), sub: slotName(h, slot) }
  if (h.range === "day") return { big: text(v, metric, h), sub: "in the last 24 hours" }
  var days = daysOf(h, metric, !!by)
  // today has only begun, but it counts as a day; one day alone has no average
  return days > 1 && v !== null ? { big: text(v / days, metric, h), sub: (metric === "wakes" ? "a day, " : "a day on average, ") + text(v, metric, h) + " in " + days + " days" }
    : { big: text(v, metric, h), sub: days === 1 ? "in one day" : "" }
}

// Bars: a is the main part, b lies on top (mobile data).
function bars(h, metric, by) {
  if (!h) return { list: [], max: 0 }
  var b = by || h.by, f = FIELDS[metric], list = [], max = 0
  for (var i = 0; i < h.slots.length; i++) {
    var x = at(b[f[0]], i), y = f[1] ? at(b[f[1]], i) : null, seen = (h.by.rec || [])[i] > 0
    if (x === undefined) x = null
    list.push({ a: x || 0, b: y || 0, seen: seen })
    max = Math.max(max, (x || 0) + (y || 0))
  }
  return { list: list, max: max }
}

// Everything that isn't an app counts as one row, "System", with its parts on its own page.
function plus(to, by) {
  for (var k in by) {
    if (!to[k]) { to[k] = by[k].slice(); continue }
    for (var i = 0; i < by[k].length; i++) if (by[k][i] !== null) to[k][i] = (to[k][i] || 0) + by[k][i]
  }
}
function people(h, nameOf) {
  var out = [], sys = { id: "system", name: "System", by: {}, sum: {}, parts: [] }, seen = {}, named = {}
  h.apps.forEach(function(a) {
    var row = { id: a.name, name: nameOf(a.name), by: a.by, sum: a.sum }
    if (a.kind === "app" || a.kind === "other") {
      if (seen[a.name]) return
      seen[a.name] = 1
      // one app can be recorded under two names, its window's and its program's (org.chromium.Chromium, chromium)
      var one = named[row.name]
      if (!one) { named[row.name] = row; out.push(row); return }
      var by = {}, all = {}
      plus(by, one.by); plus(by, a.by)
      for (var s in one.sum) all[s] = one.sum[s]
      for (s in a.sum) all[s] = s === "mem_max" ? Math.max(all[s] || 0, a.sum[s]) : (all[s] || 0) + a.sum[s]
      one.by = by; one.sum = all
      return
    }
    plus(sys.by, a.by)
    for (var k in a.sum) sys.sum[k] = (sys.sum[k] || 0) + a.sum[k]
    sys.parts.push(row)
  })
  if (sys.parts.length) out.push(sys)
  return out
}
function rows(list, metric, slot, h) {
  var out = []
  list.forEach(function(p) {
    var v = value(p.by, metric, slot)
    if (v !== null && v > (metric === "screen" ? 20 : metric === "battery" ? (h.capacity_mAh || 4000) / 2000 : 20)) out.push({ id: p.id, name: p.name, value: v, text: text(v, metric, h), who: p })
  })
  return out.sort(function(a, b) { return b.value - a.value })
}

function note(h, metric, list) {
  if (!list.length && metric === "screen") return "No app's time was recorded in this stretch. It is counted since this version of the battery stats."
  if (!list.length) return "Nothing recorded in this stretch."
  return metric === "battery" ? "The total is measured. An app's part is estimated from the processor, graphics and data it used; the screen is in no app's part."
    : metric === "wakes" ? "How often an app started the processor while the screen was off. Many wake-ups keep the phone from resting."
    : metric === "data" ? "Only amounts are counted, never what or with whom. The browser counts as one app." : "Only the app's name is kept, never what it showed."
}

function facts(p, slot, h) {
  var out = [], w = at(p.by.wifi, slot), m = at(p.by.mobile, slot), v = at(p.by.vpn, slot), c = at(p.by.cpu, slot)
  if (w || m) out.push(["Wi-Fi", bytes(w || 0)], ["Mobile data", bytes(m || 0)])
  if (v) out.push(["of that, through a VPN", bytes(v)])
  if (c) out.push(["Processor time", span(c)])
  var mem = slot >= 0 ? at(p.by.mem, slot) : p.sum.mem
  if (mem) out.push(["Memory, usually", bytes(mem * 1000)])
  if (slot < 0 && p.sum.mem_max && p.id !== "system") out.push(["Memory, at most", bytes(p.sum.mem_max * 1000)])
  return out
}

// What isn't about an app. wakeName: BatteryModel's.
function phone(h, slot, wakeName) {
  var out = [], top = function(list) {
    var m = null
    for (var i = 0; i < list.length; i++) if (list[i] !== null && (slot < 0 || slot === i)) m = m === null ? list[i] : Math.max(m, list[i])
    return m
  }
  var asleep = at(h.by.asleep, slot), rec = at(h.by.rec, slot)
  if (rec) out.push(["Asleep", Math.round((asleep || 0) * 100 / rec) + "% of the time"])
  if (slot < 0 && h.woke && h.woke.length) {
    var by = {}, first = ""
    h.woke.forEach(function(w) { var n = wakeName(w[0]); by[n] = (by[n] || 0) + w[1]; if (!first || by[n] > by[first]) first = n })
    out.push(["Woken most by", first + ", " + times(by[first])])
  }
  Object.keys(h.temp || {}).sort(function(a, b) { return (b === "Battery") - (a === "Battery") || (top(h.temp[b]) || 0) - (top(h.temp[a]) || 0) }).slice(0, 3).forEach(function(k) {
    var t = top(h.temp[k])
    if (t !== null) out.push([k + ", hottest", Math.round(t) + " \u00b0C"])
  })
  var sig = (h.by.signal || []).filter(function(x, i) { return x !== null && (slot < 0 || slot === i) })
  if (sig.length) out.push(["Mobile signal, average", Math.round(sum(sig) / sig.length) + "%"])
  var written = at(h.by.written, slot)
  if (written) out.push(["Written to storage", bytes(written * 1000)])
  if (slot < 0 && h.free_MB) out.push(["Free storage", bytes(h.free_MB * 1000)])
  return out
}

if (typeof module !== "undefined") {
  module.exports = { RANGES: RANGES, METRICS: METRICS, argv: argv, parse: parse, value: value, span: span, bytes: bytes, percent: percent, text: text, count: count, slotName: slotName,
                     tick: tick, head: head, bars: bars, people: people, rows: rows, note: note, facts: facts, phone: phone }
}
