// SPDX-License-Identifier: MIT
// The Battery tab's pure parts: `omamobile-battery timeline` in, what the page
// shows out. No QML here, so test/battery-model.js runs it under Node.
//
// Honest numbers: how much the battery lost is measured, what used it is a
// model that explains about half. The rest is its own row, "Not explained", so
// the parts' shares add up to everything the battery lost in the stretch.

var SCHEMA = "omamobile-battery-timeline/1"
var HOUR = 3600
var DAY = 86400

function rangeArgv(range) {
  return range === "week"
    ? ["omamobile-battery", "timeline", "-H", "168", "--bucket", "3600", "--before", "168", "--json"]
    : ["omamobile-battery", "timeline", "-H", "24", "--before", "24", "--json"]
}

function parse(text) {
  try {
    var t = JSON.parse(String(text || ""))
    return t && t.schema === SCHEMA && t.buckets ? t : null
  } catch (e) {
    return null
  }
}

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

// ---------------------------------------------------------------- words

var PART = {
  screen: ["Screen", "screen"], cpu: ["Processor", "cpu"], gpu: ["Graphics", "gpu"],
  cell: ["Mobile network", "radio"], wifi: ["Wi-Fi", "radio"], bt: ["Bluetooth", "radio"],
  gps: ["Location", "radio"], audio: ["Sound", "other"], flashlight: ["Flashlight", "other"], idle: ["Idle", "other"]
}
// Awake but idle and asleep are one thing to a reader.
var MERGE = { cpu_awake: "idle", suspend: "idle" }

var APP = {
  "wayland-wm@hyprland.desktop": "Window drawing (Hyprland)", "omarchy-shell": "Phone interface",
  "kernel": "Linux kernel", "kernel (irq, exited)": "Kernel and very short tasks",
  "gpu (unattributed)": "Graphics nobody claimed", "(other)": "Everything smaller", "gtk-launch": "Apps from the home screen",
  "com.anthropic.Claude": "Claude", "org.chromium.Chromium": "Chromium", "ModemManager": "Mobile network service",
  "NetworkManager": "Network service", "tailscaled": "Tailscale", "systemd-journald": "System log",
  "omamobile-sleepd": "Sleep service", "omatel-agent": "Phone service", "pipewire": "Sound service",
  "omamobile-battery-stats": "These battery stats"
}

function appName(id, lookup) {
  if (APP[id]) return APP[id]
  if (id.indexOf("web:") === 0) return id.slice(4).replace(/^www\./, "")
  var n = lookup ? lookup(id) : ""
  return n || id
}

var WAKE = [
  [/rtc|alarm/i, "Timers and alarms"], [/remoteproc|glink|modem|rmnet|qmi|ipa/i, "Modem (calls, texts, data)"],
  [/wifi|wlan|ath/i, "Wi-Fi"], [/usb|tcpm|typec|charger/i, "USB and charging"], [/battery|fg|gauge/i, "Battery gauge"],
  [/pwrkey|gpio.?keys|resin/i, "Buttons"], [/touch|fts|synaptics/i, "Touchscreen"], [/bluetooth|hci/i, "Bluetooth"]
]

function wakeName(id) {
  for (var i = 0; i < WAKE.length; i++) if (WAKE[i][0].test(id)) return WAKE[i][1]
  return id
}

function span(secs) {
  var m = Math.round(Number(secs) / 60)
  if (!(m >= 0)) return "-"
  if (m < 1) return "0 min"
  if (m < 60) return m + " min"
  var h = Math.floor(m / 60)
  if (h >= 48) return Math.round(h / 24) + " days"
  return h + " h" + (m % 60 ? " " + m % 60 + " min" : "")
}

// "about 5 h": time left is a guess, so it is rounded like one.
function roughly(secs) {
  var m = secs / 60
  if (m < 60) return Math.max(5, Math.round(m / 5) * 5) + " min"
  if (m < 180) { var q = Math.round(m / 15) * 15; return span(q * 60) }
  if (m < 2880) return Math.round(m / 60) + " h"
  return Math.round(m / 1440) + " days"
}

function pct(v) {
  if (typeof v !== "number" || !isFinite(v)) return "-"
  if (v <= 0) return "0%"
  return v < 1 ? "<1%" : Math.round(v) + "%"
}

// How much the battery lost: per cent, or full batteries once that stops making sense.
function lost(v) { return v > 120 ? (v / 100).toFixed(1) + " full" : pct(v) }

function bytes(n) {
  if (!(n > 0)) return "0"
  if (n < 1e6) return Math.max(1, Math.round(n / 1e3)) + " kB"
  if (n < 1e9) return (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + " MB"
  return (n / 1e9).toFixed(1) + " GB"
}

function two(n) { return n < 10 ? "0" + n : String(n) }
function clock(t) { var d = new Date(t * 1000); return two(d.getHours()) + ":" + two(d.getMinutes()) }
var WD = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

function dayWord(t, now) {
  var a = new Date(t * 1000), b = new Date(now * 1000)
  a.setHours(12, 0, 0, 0); b.setHours(12, 0, 0, 0)
  var d = Math.round((b - a) / 864e5)
  return d === 0 ? "Today" : d === 1 ? "Yesterday" : WD[a.getDay()]
}

function rangeText(a, b, now) {
  var da = dayWord(a, now), db = dayWord(b, now)
  return da + " " + clock(a) + " - " + (da === db ? "" : db + " ") + clock(b)
}

// ---------------------------------------------------------------- geometry

// Time <-> x within a plot `w` wide.
function xOf(t, time, w) { return clamp((time - t.from) / Math.max(1, t.to - t.from), 0, 1) * w }
function timeAt(t, x, w) { return t.from + clamp(x / Math.max(1, w), 0, 1) * (t.to - t.from) }

// Axis labels at round local times: every 6 h over a day, each midnight over a week.
function ticks(t) {
  var out = [], d = new Date(t.from * 1000), week = t.to - t.from > 2 * DAY
  d.setMinutes(0, 0, 0)
  for (var i = 0; i < 400; i++) {
    d.setHours(d.getHours() + 1)
    var s = d.getTime() / 1000
    if (s >= t.to) break
    if (week ? d.getHours() === 0 : d.getHours() % 6 === 0)
      out.push({ t: s, text: week ? WD[d.getDay()] : two(d.getHours()) + ":00" })
  }
  return out
}

// The level as runs of points: a hole in the record (the phone was off) splits them.
function levelRuns(t) {
  var holes = [], b = t.buckets, i
  for (i = 1; i < b.length; i++) if (b[i].t0 - b[i - 1].t1 > 1200) holes.push([b[i - 1].t1, b[i].t0])
  var runs = [], cur = [], h = 0
  for (i = 0; i < t.level.length; i++) {
    var p = t.level[i]
    while (h < holes.length && p[0] >= holes[h][1] - 1) {
      if (cur.length) runs.push(cur)
      cur = []
      h++
    }
    cur.push(p)
  }
  if (cur.length) runs.push(cur)
  return runs
}

function levelAt(t, time) {
  var l = t.level, v = null
  for (var i = 0; i < l.length; i++) {
    if (l[i][0] > time) {
      if (v === null) return l[i][1]
      var f = (time - l[i - 1][0]) / Math.max(1, l[i][0] - l[i - 1][0])
      return v + (l[i][1] - v) * clamp(f, 0, 1)
    }
    v = l[i][1]
  }
  return v
}

// Per cent of a full battery a bucket took: the fall in the level where it is
// big enough to mean something, else the current over time.
function bucketUse(t, b) {
  if (!(b.bat >= 0.5)) return 0
  var i = t.capacity_mAh > 0 ? b.mAh * 100 / t.capacity_mAh : 0
  return b.drop >= 3 || !i ? b.drop : i
}

// The bars under the level: how fast each step drained, and how much of that is explained.
function bars(t) {
  var out = [], max = 0
  for (var i = 0; i < t.buckets.length; i++) {
    var b = t.buckets[i], h = (b.t1 - b.t0) / HOUR
    if (!(b.bat >= 0.5) || h < 0.03) continue
    var use = bucketUse(t, b), known = 0
    for (var k = 0; b.p && k < b.p.length; k++) known += b.p[k][1]
    known = t.capacity_mAh > 0 ? known * 100 / t.capacity_mAh : 0
    var r = use / h
    max = Math.max(max, r)
    out.push({ t0: b.t0, t1: b.t1, rate: r, known: Math.min(use, known) / h })
  }
  return { list: out, max: Math.max(5, max) }
}

// ---------------------------------------------------------------- choosing a stretch

// The nearest whole buckets to [a, b]: there is nothing finer to report on.
function snap(t, a, b) {
  if (a > b) { var x = a; a = b; b = x }
  var lo = null, hi = null, l = t.buckets
  for (var i = 0; i < l.length; i++) {
    var mid = (l[i].t0 + l[i].t1) / 2
    if ((mid >= a && mid <= b) || (l[i].t0 <= a && l[i].t1 >= b)) {
      if (lo === null) lo = l[i].t0
      hi = l[i].t1
    }
  }
  if (lo === null) return null
  return { from: Math.max(lo, t.from), to: Math.min(hi, t.to) }
}

// A tap picks the natural stretch: from one plug or unplug to the next.
// A dip of a few minutes on a weak cable doesn't end it.
function stretchAt(t, time) {
  var runs = [], l = t.buckets, i
  for (i = 0; i < l.length; i++) {
    var kind = l[i].bat >= 0.5, r = runs[runs.length - 1]
    if (r && r.kind === kind && l[i].t0 - r.to < 3 * HOUR) r.to = l[i].t1
    else runs.push({ kind: kind, from: l[i].t0, to: l[i].t1 })
  }
  var out = []
  for (i = 0; i < runs.length; i++) {
    var p = out[out.length - 1]
    if (p && (runs[i].to - runs[i].from < 600 || p.kind === runs[i].kind)) p.to = runs[i].to
    else out.push(runs[i])
  }
  for (i = 0; i < out.length; i++)
    if (time >= out[i].from && time <= out[i].to)
      return { from: Math.max(out[i].from, t.from), to: Math.min(out[i].to, t.to) }
  return null
}

// ---------------------------------------------------------------- what happened in a stretch

function summary(t, from, to, lookup) {
  var s = { from: from, to: to, used: 0, gained: 0, onS: 0, sleepS: 0, awakeOffS: 0, batS: 0, chargeS: 0, inMah: 0,
            parts: [], apps: [], system: null, wakes: [], sleeps: 0, sleepFails: 0, unexplained: 0, explained: 0,
            scaled: false, buckets: 0, coverS: 0, batOnS: 0 }
  if (!t) return s
  var cap = t.capacity_mAh > 0 ? t.capacity_mAh : 0, drop = 0, mah = 0
  var parts = {}, apps = {}, wakes = {}, i, k, x, id
  for (i = 0; i < t.buckets.length; i++) {
    var b = t.buckets[i], mid = (b.t0 + b.t1) / 2
    if (mid < from || mid > to) continue
    var dt = b.t1 - b.t0
    s.buckets++
    s.coverS += dt
    s.onS += b.on
    s.sleepS += b.susp
    s.awakeOffS += Math.max(0, b.awake - b.on)
    s.sleeps += b.sok || 0
    s.sleepFails += b.sfail || 0
    s.inMah += b["in"] || 0
    if (b.bat >= 0.5) { s.batS += dt; s.batOnS += b.on; drop += b.drop; mah += b.mAh } else s.chargeS += dt
    for (k = 0; b.p && k < b.p.length; k++) {
      x = b.p[k]
      id = MERGE[t.parts[x[0]]] || t.parts[x[0]]
      if (!parts[id]) parts[id] = { id: id, mAh: 0, secs: 0 }
      parts[id].mAh += x[1]
      parts[id].secs += x[2]
    }
    for (k = 0; b.a && k < b.a.length; k++) {
      x = b.a[k]
      if (!apps[x[0]]) apps[x[0]] = { mAh: 0, cpuS: 0, gpuS: 0, offS: 0, wifi: 0, cell: 0, net: false }
      var a = apps[x[0]]
      a.mAh += x[1]; a.cpuS += x[2]; a.gpuS += x[3]; a.offS += x[4]
    }
    for (k = 0; b.n && k < b.n.length; k++) {
      x = b.n[k]
      if (!apps[x[0]]) apps[x[0]] = { mAh: 0, cpuS: 0, gpuS: 0, offS: 0, wifi: 0, cell: 0, net: false }
      apps[x[0]].net = true
      apps[x[0]].wifi += x[1] + x[2]
      apps[x[0]].cell += x[3] + x[4]
    }
    for (k = 0; b.w && k < b.w.length; k++) {
      x = b.w[k]
      id = wakeName(t.wakes[x[0]])
      if (!wakes[id]) wakes[id] = { name: id, count: 0, secs: 0, ids: [] }
      wakes[id].count += x[1]
      wakes[id].secs += x[3] / 1000
      if (wakes[id].ids.indexOf(t.wakes[x[0]]) < 0) wakes[id].ids.push(t.wakes[x[0]])
    }
  }
  s.used = drop >= 3 || !cap ? drop : Math.max(mah * 100 / cap, 0)
  var l0 = levelAt(t, from), l1 = levelAt(t, to)
  s.levelFrom = l0; s.levelTo = l1
  if (l0 !== null && l1 !== null) s.gained = Math.max(0, l1 - l0 + s.used)

  // The model against the measurement: what it can't explain is a row; where it claims too much, it is cut to fit.
  var sum = 0
  for (id in parts) sum += parts[id].mAh
  var est = cap ? sum * 100 / cap : 0, f = 1
  if (est > s.used && est > 0) { f = s.used / est; s.scaled = est > s.used * 1.1 && s.used >= 1 }
  s.explained = est * f
  s.unexplained = Math.max(0, s.used - est)
  var share = function(m) { return cap ? m * 100 / cap * f : 0 }
  for (id in parts) {
    var d = PART[id] || [id, "other"]
    s.parts.push({ id: id, name: d[0], tone: d[1], use: share(parts[id].mAh), secs: parts[id].secs, mAh: parts[id].mAh * f })
  }
  s.parts.sort(function(p, q) { return q.use - p.use })
  if (s.unexplained > 0.5)
    s.parts.push({ id: "unexplained", name: "Not explained", tone: "none", use: s.unexplained, secs: 0,
                   mAh: s.unexplained * cap / 100 })

  // Apps on their own rows; services and the system behind one row that opens.
  var sys = { id: "system", name: "System", kind: "group", use: 0, mAh: 0, cpuS: 0, gpuS: 0, offS: 0, wifi: 0, cell: 0,
              net: false, items: [] }
  for (k in apps) {
    var info = t.apps[k], v = apps[k]
    var row = { id: info[0], name: appName(info[0], lookup), kind: info[1], use: share(v.mAh), mAh: v.mAh * f, cpuS: v.cpuS,
                gpuS: v.gpuS, offS: v.offS, wifi: v.wifi, cell: v.cell, net: v.net }
    if (info[1] === "app") { s.apps.push(row); continue }
    sys.items.push(row)
    sys.use += row.use; sys.mAh += row.mAh; sys.cpuS += row.cpuS; sys.gpuS += row.gpuS; sys.offS += row.offS
    sys.wifi += row.wifi; sys.cell += row.cell; sys.net = sys.net || row.net
  }
  var byUse = function(p, q) { return (q.use - p.use) || (q.cpuS - p.cpuS) }
  sys.items.sort(byUse)
  if (sys.items.length) { s.apps.push(sys); s.system = sys }
  s.apps.sort(byUse)
  // Every share is of what the battery lost in this stretch.
  var of = function(row) { row.share = s.used > 0 ? row.use * 100 / s.used : 0 }
  s.parts.forEach(of); s.apps.forEach(of); sys.items.forEach(of)
  s.appUse = 0
  for (i = 0; i < s.apps.length; i++) s.appUse += s.apps[i].use
  for (id in wakes) if (wakes[id].count > 0 || wakes[id].secs >= 1) s.wakes.push(wakes[id])
  s.wakes.sort(function(p, q) { return (q.count - p.count) || (q.secs - p.secs) })
  s.rate = s.batS >= 600 ? s.used * HOUR / s.batS : null
  return s
}

// The same hours one day (or one week) earlier, or null without enough of a record.
function compare(t, s) {
  if (!t || !s || s.batS < 1800) return null
  var back = t.to - t.from > 2 * DAY ? 7 * DAY : DAY
  var a = s.from - back, b = s.to - back, cover = 0, drop = 0, mah = 0, i, r, mid
  for (i = 0; i < (t.before || []).length; i++) {
    r = t.before[i]; mid = (r[0] + r[1]) / 2
    if (mid < a || mid > b) continue
    cover += r[1] - r[0]; mah += r[2]; drop += r[3]
  }
  for (i = 0; i < t.buckets.length; i++) {
    r = t.buckets[i]; mid = (r.t0 + r.t1) / 2
    if (mid < a || mid > b || !(r.bat >= 0.5)) continue
    cover += r.t1 - r.t0; mah += r.mAh; drop += r.drop
  }
  // Rates compare; totals don't when the phone sat on the charger for part of one of them.
  if (cover < 1800 || s.rate === null) return null
  var used = drop >= 3 || !t.capacity_mAh ? drop : mah * 100 / t.capacity_mAh
  var rate = used * HOUR / cover
  if (rate <= 0) return null
  var d = (s.rate - rate) / rate
  var what = back === DAY ? "the day before" : "the week before"
  return { rate: rate, change: d,
           text: Math.abs(d) < 0.1 ? "About the same as at these times " + what
             : Math.round(Math.abs(d) * 100) + "% " + (d > 0 ? "faster" : "slower") + " than at these times " + what }
}

// ---------------------------------------------------------------- right now

// `live` is the monitor's two-second sample of the battery (or null).
function nowView(t, live) {
  var n = (t && t.now) || {}
  var level = live && typeof live.capacity === "number" ? live.capacity : typeof n.capacity === "number" ? n.capacity : null
  var ma = live && typeof live.flow_ma === "number" ? live.flow_ma : typeof n.flow_mA === "number" ? n.flow_mA : null
  var plugged = live && typeof live.plugged === "boolean" ? live.plugged : n.plugged === true
  var volt = live && typeof live.volt_v === "number" ? live.volt_v : n.voltage_V
  var temp = live && typeof live.temp_c === "number" ? live.temp_c : n.temp_C
  var full = level !== null && level >= 100 && plugged
  var charging = plugged && !full && ma !== null && ma > 5
  var out = { level: level, charging: charging, plugged: plugged, full: full, big: "", sub: "", facts: [] }
  var cap = t && t.capacity_mAh > 0 ? t.capacity_mAh : 0, i, b
  var limit = typeof n.limit === "number" && n.limit > 0 && n.limit < 100 ? n.limit : 100
  if (full) {
    out.big = "Full"; out.sub = "Plugged in"
  } else if (charging) {
    if (level >= limit) {
      out.big = "At the charge limit"; out.sub = "Charging stops at " + limit + "%"
    } else if (cap && level !== null) {
      // The last fifth goes in at about half the speed.
      var fast = Math.max(0, Math.min(80, limit) - level), slow = limit - Math.max(80, level)
      if (limit <= 80) slow = 0
      var secs = (fast + slow * 2) / 100 * cap / ma * HOUR
      out.big = "about " + roughly(secs)
      out.sub = (limit < 100 ? "to " + limit + "%" : "to full") + " at this speed"
    }
  } else if (plugged) {
    out.big = "Plugged in"; out.sub = ma !== null && ma < -5 ? "but still draining: the cable gives too little" : "not charging"
  } else if (level !== null) {
    // The last hour on battery, not this second's reading: that jumps with every tap.
    var use = 0, time = 0
    for (i = t ? t.buckets.length - 1 : -1; i >= 0 && time < HOUR; i--) {
      b = t.buckets[i]
      if (!(b.bat >= 0.5) || t.to - b.t1 > 2 * HOUR) break
      use += bucketUse(t, b); time += b.t1 - b.t0
    }
    if (time >= 900 && use >= 0.5) {
      out.rate = use * HOUR / time
      out.big = "about " + roughly(level / out.rate * HOUR) + " left"
      out.sub = "if it goes on like the last " + (time >= 2700 ? "hour" : roughly(time))
    } else {
      out.big = "On battery"; out.sub = "Time left shows after 15 minutes"
    }
  }
  if (ma !== null) {
    out.facts.push(Math.round(Math.abs(ma)) + " mA " + (ma > 5 ? "in" : ma < -5 ? "out" : ""))
    if (typeof volt === "number") out.facts.push((Math.abs(ma) * volt / 1000).toFixed(1) + " W")
  }
  if (typeof temp === "number") out.facts.push(Math.round(temp) + "\u00b0C")
  return out
}

// ---------------------------------------------------------------- an opened row

function ofBattery(row) {
  return row.use < 1 ? "under 1% of a full battery" : "about " + Math.round(row.use) + "% of a full battery"
}

function partDetail(p, s) {
  switch (p.id) {
  case "screen": return "On for " + span(p.secs) + ". A brighter screen uses more."
  case "cpu": return "Work done by apps and the system. The Apps list shows whose."
  case "gpu": return "Drawing, busy for " + span(p.secs) + "."
  case "cell": return "Signal and mobile data. Weak signal costs more than is counted here."
  case "wifi": return "Being connected, plus traffic."
  case "idle": return "Awake with nothing to do, and asleep for " + span(s.sleepS) + "."
  case "unexplained": return "The battery lost this much more than the model can place. The model uses the maker's figures for each part; our kernel and drivers can use more."
  }
  return p.secs > 0 ? "On for " + span(p.secs) + "." : ""
}

function appFacts(a, s) {
  var out = [["Processor time", span(a.cpuS)]]
  if (a.offS >= 30) out.push(["of that, screen off", span(a.offS)])
  if (a.gpuS >= 30) out.push(["Graphics time", span(a.gpuS)])
  if (a.net) {
    if (a.wifi > 0) out.push(["Wi-Fi data", bytes(a.wifi)])
    if (a.cell > 0) out.push(["Mobile data", bytes(a.cell)])
    if (!(a.wifi > 0) && !(a.cell > 0)) out.push(["Network", "none"])
  }
  out.push(["Energy, estimated", ofBattery(a)])
  return out
}

if (typeof module !== "undefined") {
  module.exports = { SCHEMA: SCHEMA, rangeArgv: rangeArgv, parse: parse, appName: appName, wakeName: wakeName, span: span,
                     roughly: roughly, pct: pct, bytes: bytes, lost: lost, ofBattery: ofBattery, dayWord: dayWord, rangeText: rangeText, clock: clock, xOf: xOf,
                     timeAt: timeAt, ticks: ticks, levelRuns: levelRuns, levelAt: levelAt, bucketUse: bucketUse, bars: bars,
                     snap: snap, stretchAt: stretchAt, summary: summary, compare: compare, nowView: nowView,
                     partDetail: partDetail, appFacts: appFacts }
}
