// SPDX-License-Identifier: MIT
// The watts on the Battery tab: `omamobile-battery power` in, what the page shows out. No QML here, so test/power-model.js
// runs it under Node. Only what the battery's gauge measured: a number that isn't there stays a dash, with the reason.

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

// [name, value, what it is]. live: the monitor's battery sample, for "now". when: BatteryModel.dayWord
function top(p, live, when) {
  if (!p) return []
  var now = live && known(live.flow_ma) && known(live.volt_v) ? Math.abs(live.flow_ma) * live.volt_v / 1000 : live ? null : p.now_W
  var cable = !!(live && live.plugged)
  var i = p.idle, s = p.since
  return [
    ["Idle", watts(i && i.W, 2), !i ? NONE : i.of === "since" ? (s.running ? "screen off" : "screen off, last time on battery") : "screen off, " + when(i.t0, p.generated).replace(/^[TY](?=oday|esterday)/, function(c) { return c.toLowerCase() })],
    ["Average", watts(s && s.W, 1), !s || !known(s.W) ? NONE : s.running ? "since the last charge" : "the last time on battery"],
    ["Now", cable ? "-" : watts(now, 1), cable ? "on the cable" : known(now) ? "" : "not known"]
  ]
}

// [name, value, how long], for the time the average is of
function states(p, span) {
  var s = p && p.since
  if (!s) return []
  var between = s.mix && s.mix.s > 0        // time in which the screen went on or off is neither
  return [["Screen on", "on"], ["Off, awake", "off"], ["Asleep", "sleep"]].map(function(x) {
    var y = s[x[1]]
    return [x[0], y.s > 0 ? watts(y.W, 2) : "-", y.s > 0 ? span(y.s) + (known(y.W) ? "" : ", too little to say")
      : x[1] === "off" && between ? "only for moments" : "not at all"]
  })
}

// The days as points: x and y from 0 to 1. A week at least, so two days aren't a slope across the whole page.
function line(p) {
  var days = p ? p.days.filter(function(d) { return known(d.idle) || known(d.avg) }) : []
  if (!days.length) return { days: [], idle: [], avg: [], max: 0 }
  var to = days[days.length - 1].t0, from = Math.min(days[0].t0, to - 6 * 86400)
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

function dayText(l, i, now, when) {
  var d = l.days[i < 0 || i >= l.days.length ? l.days.length - 1 : i]
  if (!d) return ""
  var r = d.releases || []
  return when(d.t0, now) + ": idle " + (known(d.idle) ? watts(d.idle, 2) : "not known") + ", average " + (known(d.avg) ? watts(d.avg, 2) : "not known")
    + (r.length ? "  \u00b7  v" + r[0] + (r.length > 1 ? " to v" + r[r.length - 1] : "") : "")
}

// How long a full battery is, for the numbers on top. Battery stats before 0.6.1 took use for idle: no hours from them.
function lasts(p) {
  var i = p && p.idle && p.idle.lasts_h, a = p && p.since && p.since.lasts_h
  if (!a) return ""
  return "A full battery lasts about " + (i ? hours(i) + " idle, " : "") + hours(a) + " at the average"
}

function hours(h) { return h < 48 ? Math.round(h) + " h" : (h / 24).toFixed(1) + " days" }

function facts(p, when, clock) {
  if (!p) return []
  var out = [], hour = function(name, x) { if (x) out.push([name, watts(x.W, 2) + "  \u00b7  " + when(x.t0, p.generated) + " " + clock(x.t0)]) }
  hour("Best idle hour", p.best)
  hour("Worst idle hour", p.worst)
  return out
}

if (typeof module !== "undefined") module.exports = { ARGV: ARGV, parse: parse, watts: watts, top: top, states: states, line: line,
  dayAt: dayAt, dayText: dayText, lasts: lasts, hours: hours, facts: facts }
