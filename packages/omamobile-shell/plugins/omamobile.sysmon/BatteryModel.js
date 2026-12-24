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

// How much to ask for: the day as recorded with the day before for comparison, a week by the hour, a month in
// steps of 4 hours, a year (or as much of it as there is) by the day.
var RANGES = {
  day: { title: "All 24 hours", argv: ["-H", "24", "--before", "24"] },
  week: { title: "All 7 days", argv: ["-H", "168", "--bucket", "3600"] },
  month: { title: "All 30 days", argv: ["-H", "720", "--bucket", "14400"] },
  year: { title: "The whole year", argv: ["-H", "8760", "--bucket", "86400"] }
}

// perApp: with data use and wake-ups per app. Battery stats before 0.4 don't know --use and print their help instead.
function rangeArgv(range, perApp) {
  return ["omamobile-battery", "timeline"].concat((RANGES[range] || RANGES.day).argv, perApp ? ["--use"] : [], ["--json"])
}

// What a call brought. asked: it was with --use. again: ask once more now, without it. perApp: how to ask from now on; an answer
// that names per_app comes from battery stats that know --use, so the call before only failed once.
function answered(text, asked) {
  var t = parse(text), knows = !!(t && t.per_app)
  if (knows && !asked) t.withoutUse = true
  return { timeline: t, again: !t && asked, perApp: t ? asked || knows : !asked }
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

// Where the number behind a part comes from: the recorder's "basis"; a part it doesn't name goes by the maker's table.
var BASIS = { measured: "measured", published: "published figure", estimate: "our estimate" }
function basisOf(t, id) { return !t.basis ? "" : BASIS[t.basis[id]] || "maker's figure" }

var APP = {
  "wayland-wm@hyprland.desktop": "Window drawing (Hyprland)", "omarchy-shell": "Phone interface",
  "kernel": "Linux kernel", "kernel (irq, exited)": "Kernel and very short tasks",
  "gpu (unattributed)": "Graphics nobody claimed", "(other)": "Everything smaller", "gtk-launch": "Apps from the home screen",
  "com.anthropic.Claude": "Claude", "org.chromium.Chromium": "Chromium", "ModemManager": "Mobile network service",
  "NetworkManager": "Network service", "tailscaled": "Tailscale", "systemd-journald": "System log",
  "omamobile-sleepd": "Sleep service", "omatel-agent": "Phone service", "pipewire": "Sound service",
  "omamobile-battery-stats": "These battery stats", "init/kernel": "Linux kernel", "(ended)": "Programs that ran only briefly",
  "Android": "Android itself", "sshd": "Remote login (SSH)", "systemd-resolved": "Name lookup service", "systemd-timesyncd": "Clock service"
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
function lost(v) {
  if (v < 95) return pct(v)
  return v <= 105 ? "1 charge" : (v / 100).toFixed(1) + " charges"
}

function bytes(n) {
  if (!(n > 0)) return "0"
  if (n < 1e6) return Math.max(1, Math.round(n / 1e3)) + " kB"
  if (n < 1e9) return (n / 1e6).toFixed(n < 1e7 ? 1 : 0) + " MB"
  return (n / 1e9).toFixed(1) + " GB"
}

function two(n) { return n < 10 ? "0" + n : String(n) }
function clock(t) { var d = new Date(t * 1000); return two(d.getHours()) + ":" + two(d.getMinutes()) }
var MO = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
var WD = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

function dayWord(t, now) {
  var a = new Date(t * 1000), b = new Date(now * 1000)
  a.setHours(12, 0, 0, 0); b.setHours(12, 0, 0, 0)
  var d = Math.round((b - a) / 864e5)
  return d === 0 ? "Today" : d === 1 ? "Yesterday" : d < 7 ? WD[a.getDay()] : a.getDate() + " " + MO[a.getMonth()]
}

function rangeText(a, b, now) {
  var da = dayWord(a, now), db = dayWord(b, now)
  return da + " " + clock(a) + " - " + (da === db ? "" : db + " ") + clock(b)
}

// ---------------------------------------------------------------- geometry

// Time <-> x within a plot `w` wide.
function xOf(t, time, w) { return clamp((time - t.from) / Math.max(1, t.to - t.from), 0, 1) * w }
function timeAt(t, x, w) { return t.from + clamp(x / Math.max(1, w), 0, 1) * (t.to - t.from) }

// Axis labels at round local times: every 6 h over a day, each midnight over a week, Mondays over a month,
// the first of each month over a year.
function ticks(t) {
  var out = [], d = new Date(t.from * 1000), days = (t.to - t.from) / DAY
  d.setMinutes(0, 0, 0)
  for (var i = 0; i < 1000; i++) {
    d.setHours(days > 60 ? 24 : d.getHours() + 1)          // 24: the next midnight
    var s = d.getTime() / 1000, h = d.getHours()
    if (s >= t.to) break
    if (days <= 2 ? h % 6 === 0 : h === 0 && (days <= 10 || (days <= 60 ? d.getDay() === 1 : d.getDate() === 1)))
      out.push({ t: s, text: days <= 2 ? two(h) + ":00" : days <= 10 ? WD[d.getDay()] : (days <= 60 ? d.getDate() + " " : "") + MO[d.getMonth()] })
  }
  return out
}

// The level as runs of points: a hole in the record (the phone was off) splits them.
function levelRuns(t) {
  var holes = [], b = t.buckets, i
  for (i = 1; i < b.length; i++) if (b[i].t0 - b[i - 1].t1 > 1200) holes.push([b[i - 1].t1, b[i].t0])
  var runs = [], cur = [], h = 0, last = null
  for (i = 0; i < t.level.length; i++) {
    var p = t.level[i]
    // what lies before the range only gives the level at its left edge
    if (p[0] < t.from) { last = p; continue }
    if (last && p[0] > t.from && b.length && b[0].t0 <= t.from)
      cur.push([t.from, last[1] + (p[1] - last[1]) * (t.from - last[0]) / Math.max(1, p[0] - last[0]), p[2]])
    last = null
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

// The points between two times, with one more on each side.
function pointsIn(run, from, to) {
  var a = 0, b = run.length
  while (a + 1 < run.length && run[a + 1][0] <= from) a++
  while (b - 2 >= 0 && run[b - 2][0] >= to) b--
  return run.slice(a, b)
}

// At most two points per `step` seconds (a pixel), its lowest and highest; the first and the last one always.
function thinned(run, step) {
  var out = [], i = 0, put = function(p) { if (out[out.length - 1] !== p) out.push(p) }
  while (i < run.length) {
    // the lowest and the highest of a step: a year has a full charge in every other pixel
    var end = run[i][0] + step, lo = run[i], hi = run[i]
    if (i === 0) put(run[0])
    for (; i < run.length && run[i][0] < end; i++) {
      if (run[i][1] < lo[1]) lo = run[i]
      if (run[i][1] > hi[1]) hi = run[i]
    }
    put(lo[0] <= hi[0] ? lo : hi)
    put(lo[0] <= hi[0] ? hi : lo)
  }
  if (run.length) put(run[run.length - 1])
  return out
}

// Over months the line itself would fill the graph. Per day instead: [noon, lowest, highest, mean over about a week].
function longRange(t) { return t.to - t.from > 60 * DAY }

function dayRanges(t) {
  var days = [], l = t.level, i, j
  for (i = 0; i < l.length; i++) {
    if (l[i][0] < t.from) continue
    var n = Math.floor((l[i][0] - t.from) / DAY), d = days[days.length - 1]
    if (!d || d.n !== n) { d = { n: n, lo: l[i][1], hi: l[i][1], sum: 0, secs: 0 }; days.push(d) }
    d.lo = Math.min(d.lo, l[i][1]); d.hi = Math.max(d.hi, l[i][1])
    if (i > 0 && l[i][0] - l[i - 1][0] <= DAY) {
      var s = l[i][0] - l[i - 1][0]
      d.sum += (l[i][1] + l[i - 1][1]) / 2 * s; d.secs += s
    }
  }
  return days.map(function(d, k) {
    var sum = 0, secs = 0
    for (j = Math.max(0, k - 3); j <= Math.min(days.length - 1, k + 3); j++)
      if (Math.abs(days[j].n - d.n) <= 3) { sum += days[j].sum; secs += days[j].secs }
    return [Math.min(t.to, t.from + (d.n + 0.5) * DAY), d.lo, d.hi, secs > 0 ? sum / secs : (d.lo + d.hi) / 2, d.n]
  })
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
      if (!parts[id]) parts[id] = { id: id, mAh: 0, secs: 0, of: {} }
      parts[id].of[t.parts[x[0]]] = (parts[id].of[t.parts[x[0]]] || 0) + x[1]
      parts[id].mAh += x[1]
      parts[id].secs += x[2]
    }
    for (k = 0; b.a && k < b.a.length; k++) {
      x = b.a[k]
      if (!apps[x[0]]) apps[x[0]] = { mAh: 0, cpuS: 0, gpuS: 0, offS: 0 }
      var a = apps[x[0]]
      a.mAh += x[1]; a.cpuS += x[2]; a.gpuS += x[3]; a.offS += x[4]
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
    var d = PART[id] || [id, "other"], mostly = Object.keys(parts[id].of).sort(function(p, q) { return parts[id].of[q] - parts[id].of[p] })
    s.parts.push({ basis: basisOf(t, mostly[0]), id: id, name: d[0], tone: d[1], use: share(parts[id].mAh), secs: parts[id].secs, mAh: parts[id].mAh * f })
  }
  s.parts.sort(function(p, q) { return q.use - p.use })
  if (s.unexplained > 0.5)
    s.parts.push({ id: "unexplained", name: "Not explained", tone: "none", use: s.unexplained, secs: 0,
                   mAh: s.unexplained * cap / 100 })

  // Apps on their own rows; services and the system behind one row that opens.
  var sys = { id: "system", name: "System", kind: "group", use: 0, mAh: 0, cpuS: 0, gpuS: 0, offS: 0, items: [] }
  for (k in apps) {
    var info = t.apps[k], v = apps[k]
    var row = { id: info[0], name: appName(info[0], lookup), kind: info[1], use: share(v.mAh), mAh: v.mAh * f, cpuS: v.cpuS,
                gpuS: v.gpuS, offS: v.offS }
    if (info[1] === "app") { s.apps.push(row); continue }
    sys.items.push(row)
    sys.use += row.use; sys.mAh += row.mAh; sys.cpuS += row.cpuS; sys.gpuS += row.gpuS; sys.offS += row.offS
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

// ---------------------------------------------------------------- data use and wake-ups per app

// Data use is in kB, by the way it left the phone. "vpn" is what an app sent through a VPN or a cable: it leaves
// the phone again under the VPN's own name, so only Wi-Fi and mobile add up to a total.
// Wake-ups: how often an app took the processor out of idle while the screen was off, which is when it costs.
function perApp(t, from, to, lookup) {
  var data = { rows: [], seen: 0, cover: 0, wifi: 0, cell: 0, note: "" }, wake = { rows: [], seen: 0, cover: 0, count: 0, note: "" }
  if (!t) return { data: data, wake: wake }
  var d = {}, w = {}, i, k, x
  for (i = 0; i < t.buckets.length; i++) {
    var b = t.buckets[i], mid = (b.t0 + b.t1) / 2
    if (mid < from || mid > to) continue
    data.cover += b.t1 - b.t0; wake.cover += b.t1 - b.t0
    if (b.seen) { data.seen += b.seen[0]; wake.seen += b.seen[1] }
    for (k = 0; b.n && k < b.n.length; k++) {
      x = b.n[k]
      if (!d[x[0]]) d[x[0]] = { user: x[0], wifi: 0, cell: 0, vpn: 0 }
      d[x[0]].wifi += x[1]; d[x[0]].cell += x[2]; d[x[0]].vpn += x[3]
    }
    for (k = 0; b.c && k < b.c.length; k++) {
      x = b.c[k]
      if (!w[x[0]]) w[x[0]] = { user: x[0], all: 0, count: 0 }
      w[x[0]].all += x[1]; w[x[0]].count += x[2]
    }
  }
  var named = function(r) { r.id = t.users[r.user][0]; r.name = appName(r.id, lookup); return r }
  for (k in d) {
    x = named(d[k]); x.size = x.wifi + x.cell + x.vpn
    data.wifi += x.wifi; data.cell += x.cell
    if (x.size > 0) data.rows.push(x)
  }
  for (k in w) { x = named(w[k]); x.size = x.count; wake.count += x.count; if (x.count > 0) wake.rows.push(x) }
  // the biggest first; "Everything smaller" is a sum, so it comes last
  var bySize = function(p, q) { return (p.id === "(other)") - (q.id === "(other)") || q.size - p.size }
  data.rows.sort(bySize); wake.rows.sort(bySize)
  data.note = measuredNote(t, 0, data, "Data use per app", "No app used data here.")
  wake.note = measuredNote(t, 1, wake, "Wake-ups per app", "No app woke the processor here with the screen off.")
  return { data: data, wake: wake }
}

// Nothing used and nothing measured look the same in a list, so this says which it is. "" = all of it was measured.
function measuredNote(t, i, part, setting, none) {
  if (part.seen > 0) {
    var gap = part.seen < part.cover * 0.9 ? "Measured for " + roughly(part.seen) + " of these " + roughly(part.cover) + "." : ""
    return part.rows.length ? gap : none + (gap ? " " + gap : "")
  }
  if (t.withoutUse) return "Couldn't be read just now. It's tried again within a minute."
  var state = t.per_app ? t.per_app[i] : null
  if (state === null) return "Not measured yet. It needs newer battery stats (0.4)."
  if (state === "on") return "Not measured yet in these hours."
  if (state === "off") return "Not measured: \"" + setting + "\" is off in Settings > Power & Battery."
  return state ? "Not measured: this phone's system can't count it." : "Not measured yet: the battery stats aren't running."
}

// One app over the chosen time: by the hour up to two days, by the day up to two months, then by the month. Never finer
// than the data: a month comes in steps of 4 hours and a year in days, so a day chosen there has 6 bars or one.
// key: "n" or "c". a = Wi-Fi and VPN in kB, or wake-ups; b = mobile data. seen: whether anything was measured in that step.
function series(t, from, to, key, user) {
  // the usual length of a step in the data: the middle one, since one night asleep can be a single long step
  var lens = t.buckets.map(function(b) { return b.t1 - b.t0 }).sort(function(p, q) { return p - q })
  var own = lens.length ? lens[lens.length >> 1] : 0, len = own > 1.5 * HOUR ? 4 * HOUR : HOUR
  var days = (to - from) / DAY, unit = days <= 2 && own <= 6 * HOUR ? "hour" : days <= 62 ? "day" : "month"
  var d = new Date(from * 1000), steps = [], i, k, j = 0, max = 0, most = null
  if (unit === "hour" && len > HOUR) d.setTime(Math.floor(from / len) * len * 1000)      // where the recorder cuts them
  else d.setMinutes(0, 0, 0)
  if (unit !== "hour") d.setHours(0)
  if (unit === "month") d.setDate(1)
  for (i = 0; i < 100 && d.getTime() / 1000 < to; i++) {
    var s = { t0: d.getTime() / 1000, a: 0, b: 0, seen: false }
    // adding hours to the time itself: a local hour comes twice when the clocks go back
    if (unit === "hour") d.setTime(d.getTime() + len * 1000)
    else if (unit === "day") d.setDate(d.getDate() + 1)
    else d.setMonth(d.getMonth() + 1)
    s.t1 = d.getTime() / 1000
    steps.push(s)
  }
  for (i = 0; i < t.buckets.length; i++) {
    var b = t.buckets[i], mid = (b.t0 + b.t1) / 2, list = b[key]
    if (mid < from || mid > to) continue
    while (j < steps.length - 1 && mid >= steps[j].t1) j++
    if (!steps.length) break
    if (b.seen && b.seen[key === "n" ? 0 : 1] > 0)
      steps.forEach(function(s) { if (s.t0 < b.t1 - 60 && s.t1 > b.t0 + 60) s.seen = true })
    for (k = 0; list && k < list.length; k++) {
      if (list[k][0] !== user) continue
      steps[j].a += key === "n" ? list[k][1] + list[k][3] : list[k][2]
      steps[j].b += key === "n" ? list[k][2] : 0
    }
  }
  steps.forEach(function(s) { if (s.a + s.b > max) { max = s.a + s.b; most = s } })
  var amount = function(v) { return key === "n" ? bytes(v * 1000) : times(v) }
  return { unit: unit, steps: steps, max: max, mobile: steps.some(function(s) { return s.b > 0 }), gaps: steps.some(function(s) { return !s.seen }),
           most: !most ? "" : "Most " + (unit === "hour" ? dayWord(most.t0, t.to).replace(/^(Today|Yesterday)/, function(c) { return c.toLowerCase() }) + " " + clock(most.t0) + " - " + clock(most.t1)
             : unit === "day" ? "on " + new Date(most.t0 * 1000).getDate() + " " + MO[new Date(most.t0 * 1000).getMonth()] : "in " + MO[new Date(most.t0 * 1000).getMonth()]) + ": " + amount(max) }
}

// The label under the first and the last bar.
function stepText(what, i) {
  var s = what.steps[i], d = new Date(s.t0 * 1000)
  return what.unit === "hour" ? clock(i ? s.t1 : s.t0) : (what.unit === "day" ? d.getDate() + " " : "") + MO[d.getMonth()]
}

function times(n) {
  if (n === 1) return "once"
  return (n < 10000 ? String(n) : n < 1e6 ? Math.round(n / 1000) + " 000" : (n / 1e6).toFixed(1) + " million") + " times"
}

function useFacts(r, list) {
  if (list === "wakes") return r.all > r.count ? [["With the screen on as well", times(r.all)]] : []
  var out = []
  if (r.wifi > 0) out.push(["Wi-Fi", bytes(r.wifi * 1000)])
  if (r.cell > 0) out.push(["Mobile data", bytes(r.cell * 1000)])
  if (r.vpn > 0) out.push(["Through a VPN or cable", bytes(r.vpn * 1000)])
  return out
}

// The same hours one day earlier, or null without enough of a record, or over a longer range.
function compare(t, s) {
  if (!t || !s || s.batS < 1800 || t.to - t.from > 2 * DAY) return null
  var a = s.from - DAY, b = s.to - DAY, cover = 0, drop = 0, mah = 0, i, r, mid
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
  var what = "the day before"
  return { rate: rate, change: d,
           text: Math.abs(d) < 0.1 ? "About the same as at these times " + what
             : Math.round(Math.abs(d) * 100) + "% " + (d > 0 ? "faster" : "slower") + " than at these times " + what }
}

// ---------------------------------------------------------------- right now

// The pace on battery: the last three hours of it, the newest counting most, so
// neither one busy minute nor a long sleep decides alone. null when there is too
// little to go on. Time on the charger in between is skipped.
// The recorder works it out the same way from its own finer steps, and keeps a note of what it said.
function drain(t) {
  if (!t) return null
  var e = t.now && t.now.est
  if (e && e.k === "left" && e.rate > 0) return { rate: e.rate, secs: e.secs, usual: e.usual || 0 }
  var use = 0, weight = 0, secs = 0
  for (var i = t.buckets.length - 1; i >= 0 && secs < 3 * HOUR; i--) {
    var b = t.buckets[i], dt = b.t1 - b.t0
    if (t.to - b.t1 > 12 * HOUR) break
    if (!(b.bat >= 0.5)) continue
    var w = Math.exp(-secs / (1.5 * HOUR))
    // the current over time: the level's whole per cents are too coarse for one step
    var u = t.capacity_mAh > 0 && b.mAh > 0 ? b.mAh * 100 / t.capacity_mAh : b.drop
    use += u * w; weight += dt * w; secs += dt
  }
  if (secs < 1200 || use <= 0) return null
  return { rate: use * HOUR / weight, secs: secs }
}

// The mean charging current of the last quarter of an hour on the cable, or this second's.
function chargeMa(t, ma) {
  var mah = 0, secs = 0
  for (var i = t ? t.buckets.length - 1 : -1; i >= 0 && secs < 900; i--) {
    var b = t.buckets[i]
    if (b.bat >= 0.5 || t.to - b.t1 > 600 || !(b["in"] > 0)) break
    mah += b["in"]; secs += b.t1 - b.t0
  }
  return secs >= 300 ? (mah * HOUR / secs + ma) / 2 : ma
}

// Seconds from `level` to `goal`. A lithium cell takes a steady current to
// about 80%, then less and less, to a tenth of it at the end. A current
// measured above 80% is already a reduced one, so it is scaled back first.
// taper: what the recorder has learned instead, [[from %, the most it takes in mA]].
function chargeSecs(level, goal, cap, ma, taper) {
  var share = function(l) { return l <= 80 ? 1 : Math.max(0.1, 1 - (l - 80) / 20 * 0.9) }
  if (!(ma > 0) || !(goal > level)) return null
  var top = ma / share(level), secs = 0
  if (taper && taper.length) {
    for (var x = level; x < goal; x += 1) {
      var most = ma
      for (var i = 0; i < taper.length; i++) if (x >= taper[i][0]) most = Math.min(most, taper[i][1])
      secs += Math.min(1, goal - x) / 100 * cap / Math.max(20, most) * HOUR
    }
    return secs
  }
  for (var l = level; l < goal; l += 1) secs += Math.min(1, goal - l) / 100 * cap / (top * share(l + 0.5)) * HOUR
  return secs
}

// `live` is the monitor's two-second sample of the battery (or null).
function nowView(t, live) {
  var n = (t && t.now) || {}
  var level = live && typeof live.capacity === "number" ? live.capacity : typeof n.capacity === "number" ? n.capacity : null
  var ma = live && typeof live.flow_ma === "number" ? live.flow_ma : typeof n.flow_mA === "number" ? n.flow_mA : null
  // Keeping the charge limit switches the charger's input off: that looks like no cable, but it's in.
  var held = n.held === true
  var plugged = held || (live && typeof live.plugged === "boolean" ? live.plugged : n.plugged === true)
  var volt = live && typeof live.volt_v === "number" ? live.volt_v : n.voltage_V
  var temp = live && live.temp_c !== undefined ? live.temp_c : null     // the monitor knows which readings are real
  var full = level !== null && level >= 100 && plugged
  var charging = plugged && !full && ma !== null && ma > 5
  var cap = t && t.capacity_mAh > 0 ? t.capacity_mAh : 0
  var limit = typeof n.limit === "number" && n.limit > 0 && n.limit < 100 ? n.limit : 0
  // big: the one line to read at a glance; sub: what it assumes.
  var out = { level: level, charging: charging, plugged: plugged, full: full, limit: limit, canLimit: n.can_limit === true,
              big: "", sub: "", facts: [] }
  if (level === null) return out
  if (full) {
    out.big = "Full"; out.sub = "Plugged in"
  } else if (held || (plugged && limit && level >= limit)) {
    out.big = "Held at " + limit + "%"; out.sub = "Your charge limit"
  } else if (charging) {
    var mean = chargeMa(t, ma), goal = limit || 100, secs = cap ? chargeSecs(level, goal, n.full_mAh > 0 ? n.full_mAh : cap, mean, n.taper) : null
    if (secs === null || mean < 100) {
      out.big = "Charging"
      out.sub = secs === null ? "Time to full isn't known yet" : "Too slowly to say when it is full"
    } else {
      out.big = (limit ? limit + "%" : "Full") + " in about " + roughly(secs)
      out.sub = goal > 80 ? "The last part goes in slower" : "Charging stops there"
    }
  } else if (plugged) {
    var weak = ma !== null && ma < -5
    out.big = weak ? "Draining on the cable" : "Not charging"
    out.sub = weak ? "The phone uses more than the cable gives" : "Plugged in"
  } else {
    var d = drain(t)
    if (d) {
      out.rate = d.rate
      out.big = "About " + roughly(level / d.rate * HOUR) + " left"
      out.sub = "At the pace of the last " + (d.secs >= 5400 ? Math.round(d.secs / HOUR) + " hours" : d.secs >= 2700 ? "hour" : roughly(d.secs)) + " on battery"
      if (d.usual >= 0.9) out.sub = "At your usual pace on battery"
      else if (d.usual > 0) out.sub += ", and your usual use"
    } else {
      out.big = "Time left: not known yet"; out.sub = "It takes about 20 minutes on battery to tell"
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
    + (p.basis === "measured" ? " Time recorded before the measurement still counts with the maker's figure." : "")
  case "unexplained": return "The battery lost this much more than the model can place. Most parts go by the maker's figures; our kernel and drivers can use more."
  }
  return p.secs > 0 ? "On for " + span(p.secs) + "." : ""
}

function appFacts(a, s) {
  var out = [["Processor time", span(a.cpuS)]]
  if (a.offS >= 30) out.push(["of that, screen off", span(a.offS)])
  if (a.gpuS >= 30) out.push(["Graphics time", span(a.gpuS)])
  out.push(["Energy, estimated", ofBattery(a)])
  return out
}

if (typeof module !== "undefined") {
  module.exports = { SCHEMA: SCHEMA, RANGES: RANGES, rangeArgv: rangeArgv, parse: parse, answered: answered, appName: appName, wakeName: wakeName, span: span,
                     roughly: roughly, pct: pct, bytes: bytes, lost: lost, ofBattery: ofBattery, dayWord: dayWord, rangeText: rangeText, clock: clock, xOf: xOf,
                     timeAt: timeAt, ticks: ticks, levelRuns: levelRuns, pointsIn: pointsIn, thinned: thinned, longRange: longRange, dayRanges: dayRanges, levelAt: levelAt, bucketUse: bucketUse, bars: bars,
                     snap: snap, stretchAt: stretchAt, summary: summary, compare: compare, nowView: nowView, drain: drain, chargeSecs: chargeSecs, chargeMa: chargeMa,
                     partDetail: partDetail, appFacts: appFacts, perApp: perApp, series: series, times: times, stepText: stepText, useFacts: useFacts }
}
