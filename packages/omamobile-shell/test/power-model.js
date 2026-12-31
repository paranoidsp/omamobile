// SPDX-License-Identifier: MIT
// The watts on the Battery tab for the chosen stretch, from the timeline's steps.   node test/power-model.js
const fs = require("fs"), assert = require("assert")
const M = require("../plugins/omamobile.sysmon/PowerModel.js")
const fx = (n) => JSON.parse(fs.readFileSync(__dirname + "/fixtures/" + n + ".json", "utf8"))
const when = () => "Today", span = s => s + " s", clock = () => "03:00"
const near = (a, b, d) => assert(Math.abs(a - b) <= d, a + " is not " + b)

// steps of a quarter of an hour: [state, watts], from midnight; full is 4 Ah at 4 V: 16 Wh
const T0 = new Date(2026, 11, 20).getTime() / 1000
function line(steps, extra) {
  return Object.assign({ from: T0, to: T0 + steps.length * 900, capacity_mAh: 5000, full_mAh: 4000, buckets: steps.map((x, i) => {
    const b = { t0: T0 + i * 900, t1: T0 + (i + 1) * 900 }
    if (x) b.pw = { [x[0]]: [900, x[1] * 250, x[2] === undefined ? 900 : x[2], x[3] || 0], v: [3600, 900] }
    return b
  }) }, extra)
}
const mix = line([["on", 2], ["on", 3], ["off", 0.5], ["off", 0.5], ["off", 0.7], ["off", 0.7]].concat([null, null]))
const all = M.over(mix, mix.from, mix.to)
near(all.avg, (2 + 3 + 0.5 * 2 + 0.7 * 2) / 6, 1e-9); near(all.idle, 0.6, 1e-9); near(all.avgH, 16 / all.avg, 1e-9)
assert.deepStrictEqual([all.s, all.idleS, all.states.on.s, all.states.sleep.s], [5400, 3600, 1800, 0])

// the chosen stretch only, and two halves are the whole
const a = M.over(mix, T0, T0 + 1800), b = M.over(mix, T0 + 1800, mix.to)
near(a.avg, 2.5, 1e-9); near(b.avg, 0.6, 1e-9)
near((a.avg * a.s + b.avg * b.s) / all.s, all.avg, 1e-9)
assert.deepStrictEqual([a.idle, M.top(a)[0].slice(1)], [null, ["-", "the screen was never off"]])
assert.deepStrictEqual([M.top(b)[0].slice(1), M.top(b)[1][1], M.top(b)[2][1]], [["0.60 W", "screen off"], "0.60 W", "27 h"])

// on the cable, too little, and battery stats that don't send it
const cable = M.over(mix, T0 + 5400, mix.to)
assert.deepStrictEqual([M.top(cable).map(c => c[1]), M.top(cable)[1][2], M.states(cable, span)], [["-", "-", "-"], "on the cable all the time", []])
assert.strictEqual(M.over(line([["off", 1]]), T0, T0 + 900).idle, null)
assert.deepStrictEqual([M.over(line([["off", 1]], { full_mAh: undefined }), T0, T0 + 900), M.over(null, 0, 1), M.top(null)], [null, null, []])
assert.strictEqual(M.top(M.over(line([null]), T0, T0 + 900))[1][2], "on the cable all the time")

// asleep nothing can be read: by the percents, once three went. 4 % of 16 Wh in an hour are 0.64 W
const night = (p) => M.over(line([["sleep", 0, 0, p], ["sleep", 0, 0, p], ["sleep", 0, 0, p], ["sleep", 0, 0, p]]), T0, T0 + 3600)
near(night(1).idle, 0.64, 1e-9); assert.strictEqual(night(0.5).idle, null)
assert.strictEqual(M.states(night(0.5), span)[2][2], "3600 s, too little to say")

// days only where there are three; the best and the worst hour lie in the stretch
const days = line(Array.from({ length: 288 }, (_x, i) => ["off", i < 96 ? 0.5 : i < 100 ? 1.5 : 1]))
const two = M.over(days, days.from, days.to), one = M.over(days, T0 + 86400 + 3600, T0 + 2 * 86400)
assert.deepStrictEqual([two.days.map(d => Math.round(d.avg * 100)), one.days], [[50, 102, 100], []])
assert.deepStrictEqual([two.best.W, two.worst.W, two.worst.t0, one.worst.W], [0.5, 1.5, T0 + 86400, 1])
assert.strictEqual(M.facts(two, days.to, when, clock)[1][1], "1.50 W  \u00b7  Today 03:00")
const l = M.line(two)
assert(l.idle.concat(l.avg).every(d => d.x >= 0 && d.x <= 1 && d.y > 0 && d.y <= 1))
assert.deepStrictEqual([M.dayAt(l, 0), M.dayAt(l, 1), M.line(null).days, M.dayText(M.line(null), -1, 9, when)], [0, 2, [], ""])
const names = { days: [{ t0: T0 + 86400, releases: ["1.2.8", "1.2.9"] }] }
assert.strictEqual(M.dayText(l, 1, days.to, when, names), "Today: idle 1.02 W, average 1.02 W  \u00b7  v1.2.8 to v1.2.9")
assert.strictEqual(M.dayText(l, 0, days.to, when, names), "Today: idle 0.50 W, average 0.50 W")

// the made-up history: every stretch of it gives numbers or says why not
for (const n of ["battery-day", "battery-week", "battery-charging"]) {
  const t = fx(n)
  for (let from = t.from; from < t.to; from += 6 * 3600) {
    const p = M.over(t, from, from + 6 * 3600)
    assert(M.top(p).every(c => c[1] === "-" ? c[2] : /^[\d.]+ (W|h|days)$/.test(c[1])), n)
  }
}
assert.strictEqual(M.parse("Usage: omamobile-battery"), null)
assert(M.parse(JSON.stringify(fx("power"))).days.length)
console.log("ok - watts on the Battery tab")
