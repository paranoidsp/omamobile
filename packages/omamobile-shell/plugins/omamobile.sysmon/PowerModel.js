// SPDX-License-Identifier: MIT
// The watts on the Battery tab: the steps of the timeline in, what the page shows for the chosen stretch out. No QML here, so
// test/power-model.js runs it under Node. `omamobile-battery power` only adds which release ran on a day. Only what the battery's gauge measured: a number that isn't there stays a dash, with the reason.

var ARGV = ["omamobile-battery", "power"]
var SCHEMA = "omamobile-battery-power/1"
var NONE = "not enough data yet"

function parse(text) {
  try {
    var p = JSON.parse(String(text || ""))
    return p && p.schema === SCHEMA && p.days ? p : null
  } catch (e) {
    return null
  }
}

function known(w) { return typeof w === "number" && isFinite(w) }
// 0.85 W, 1.8 W: idle is small, and the second digit is what gets better there
function watts(w, digits) { return known(w) ? w.toFixed(digits === undefined ? (w < 1 ? 2 : 1) : digits) + " W" : "-" }

// The gauge's numbers for a stretch of the timeline: each step has [seconds, mWh, seconds measured, percents that went] by state, so they
// add up to any stretch. The rules are those of the recorder's lib/power.py: ten minutes for a number, half an hour for an idle one.
// null: battery stats before 0.7.1 don't have them.
var STATES = ["on", "off", "sleep", "mix"], IDLE = ["off", "sleep"], LEAST = 600, LEAST_IDLE = 1800, LEAST_DROP = 3

function sum() { return { on: [0, 0, 0, 0], off: [0, 0, 0, 0], sleep: [0, 0, 0, 0], mix: [0, 0, 0, 0], v: [0, 0] } }
function add(into, pw) {
  for (var k in into) for (var i = 0; pw[k] && i < into[k].length; i++) into[k][i] += pw[k][i]
}
function secs(x, states) { return states.reduce(function(n, k) { return n + x[k][0] }, 0) }
function mean(x, full, states, least) {
  var s = secs(x, states), of = function(i) { return states.reduce(function(n, k) { return n + x[k][i] }, 0) }
  if (s < least) return null
  if (of(2) >= 0.9 * s) return Math.max(0, of(1) / of(2) * 3.6)
  // asleep nothing can be read: by the percents that went, once there are enough
  if (!full || !x.v[1] || of(3) < LEAST_DROP) return null
  return of(3) / 100 * full * x.v[0] / x.v[1] / s * 3.6
}
// hours that a full battery lasts at w watts
function hoursAt(x, full, w) { return full && w && x.v[1] ? full * x.v[0] / x.v[1] / 1000 / w : null }

function dayStart(t) { var d = new Date(t * 1000); d.setHours(0, 0, 0, 0); return d.getTime() / 1000 }

// The hour by the clock here: India is half an hour off the world's. Steps of an hour already are what they are.
function hourStart(b, mid) {
  if (b.t1 - b.t0 > 3000) return b.t0
  var d = new Date(mid * 1000)
  d.setMinutes(0, 0, 0)
  return d.getTime() / 1000
}

function over(t, from, to) {
  if (!t || !t.full_mAh) return null         // a phone always on the cable has the numbers too: none of them
  var all = sum(), days = {}, byHour = {}, full = t.full_mAh || t.capacity_mAh || 0, k
  t.buckets.forEach(function(b) {
    var mid = (b.t0 + b.t1) / 2
    if (!b.pw || mid < from || mid > to) return
    var day = dayStart(mid), hour = hourStart(b, mid)
    add(all, b.pw)
    add(days[day] = days[day] || sum(), b.pw)
    add(byHour[hour] = byHour[hour] || sum(), b.pw)
  })
  var idle = mean(all, full, IDLE, LEAST_IDLE), avg = mean(all, full, STATES, LEAST)
  var out = { idle: idle, avg: avg, idleS: secs(all, IDLE), s: secs(all, STATES), idleH: hoursAt(all, full, idle), avgH: hoursAt(all, full, avg),
              states: {}, days: [], best: null, worst: null }
  STATES.forEach(function(q) { out.states[q] = { W: mean(all, full, [q], LEAST), s: all[q][0] } })
  // a line needs three days; one or two are in the numbers above it already
  for (k in days) {
    var i = mean(days[k], full, IDLE, LEAST_IDLE), a = mean(days[k], full, STATES, LEAST_IDLE)
    if (known(i) || known(a)) out.days.push({ t0: Number(k), idle: i, avg: a })
  }
  out.days.sort(function(p, q) { return p.t0 - q.t0 })
  if (out.days.length < 3) out.days = []
  var hs = []
  for (k in byHour) {
    var w = mean(byHour[k], full, IDLE, LEAST_IDLE)
    if (known(w)) hs.push({ W: w, t0: Number(k) })
  }
  hs.sort(function(p, q) { return p.W - q.W })
  if (hs.length > 1) { out.best = hs[0]; out.worst = hs[hs.length - 1] }
  return out
}

// [name, value, what it is]
function top(p) {
  if (!p) return []
  return [
    ["Idle", watts(p.idle, 2), known(p.idle) ? "screen off" : p.idleS > 0 ? NONE : p.s > 0 ? "the screen was never off" : "on the cable"],
    ["Average", watts(p.avg, p.avg < 1 ? 2 : 1), known(p.avg) ? "off the cable" : p.s > 0 ? NONE : "on the cable all the time"],
    ["Full battery", known(p.avgH) ? hours(p.avgH) : "-", known(p.avgH) ? "at this average" + (known(p.idleH) ? ", " + hours(p.idleH) + " idle" : "") : NONE]
  ]
}

// [name, value, how long]
function states(p, span) {
  if (!p || !(p.s > 0)) return []
  var between = p.states.mix.s > 0          // time in which the screen went on or off is neither
  return [["Screen on", "on"], ["Off, awake", "off"], ["Asleep", "sleep"]].map(function(x) {
    var y = p.states[x[1]]
    return [x[0], y.s > 0 ? watts(y.W, 2) : "-", y.s > 0 ? span(y.s) + (known(y.W) ? "" : ", too little to say")
      : x[1] === "off" && between ? "only for moments" : "not at all"]
  })
}

// The days as points: x and y from 0 to 1.
function line(p) {
  var days = p ? p.days.filter(function(d) { return known(d.idle) || known(d.avg) }) : []
  if (!days.length) return { days: [], idle: [], avg: [], max: 0 }
  var to = days[days.length - 1].t0, from = Math.min(days[0].t0, to - 86400)
  var most = days.reduce(function(m, d) { return Math.max(m, d.idle || 0, d.avg || 0) }, 0)
  var max = Math.max(0.5, Math.ceil(most * 2.5) / 2)          // room for the scale above the line
  var points = function(key) {
    return days.filter(function(d) { return known(d[key]) }).map(function(d) { return { x: (d.t0 - from) / (to - from), y: d[key] / max } })
  }
  return { days: days, idle: points("idle"), avg: points("avg"), max: max, from: from, to: to }
}

// The measured day nearest to x (0 to 1); -1 without any
function dayAt(l, x) {
  var best = -1, off = Infinity
  for (var i = 0; i < l.days.length; i++) {
    var d = Math.abs((l.days[i].t0 - l.from) / (l.to - l.from) - x)
    if (d < off) { off = d; best = i }
  }
  return best
}

// names: the releases the phone ran, from parse(); a day without one just doesn't say
function dayText(l, i, now, when, names) {
  var d = l.days[i < 0 || i >= l.days.length ? l.days.length - 1 : i]
  if (!d) return ""
  var same = names && names.days ? names.days.filter(function(x) { return Math.abs(x.t0 - d.t0) < 7200 })[0] : null, r = same && same.releases || []
  return when(d.t0, now) + ": idle " + (known(d.idle) ? watts(d.idle, 2) : "not known") + ", average " + (known(d.avg) ? watts(d.avg, 2) : "not known")
    + (r.length ? "  \u00b7  v" + r[0] + (r.length > 1 ? " to v" + r[r.length - 1] : "") : "")
}

function hours(h) { return h < 48 ? Math.round(h) + " h" : (h / 24).toFixed(1) + " days" }

function facts(p, now, when, clock) {
  if (!p) return []
  var out = [], hour = function(name, x) { if (x) out.push([name, watts(x.W, 2) + "  \u00b7  " + when(x.t0, now) + " " + clock(x.t0)]) }
  hour("Best idle hour", p.best)
  hour("Worst idle hour", p.worst)
  return out
}

if (typeof module !== "undefined") module.exports = { ARGV: ARGV, parse: parse, watts: watts, over: over, top: top, states: states, line: line,
  dayAt: dayAt, dayText: dayText, hours: hours, facts: facts }
