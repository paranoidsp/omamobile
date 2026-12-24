// SPDX-License-Identifier: MIT
// The watts on the Battery tab, with a made-up answer (omamobile-battery-stats lib/power.py wrote it).   node test/power-model.js
const fs = require("fs"), assert = require("assert")
const M = require("../plugins/omamobile.sysmon/PowerModel.js")
const p = M.parse(fs.readFileSync(__dirname + "/fixtures/power.json", "utf8")), when = () => "Today", span = s => s + " s", clock = () => "03:00"
const live = { flow_ma: -500, volt_v: 4, plugged: false }

assert.strictEqual(M.parse("Usage: omamobile-battery"), null)
const top = M.top(p, live, when)
assert(/^0\.\d\d W$/.test(top[0][1]) && /^\d\.\d W$/.test(top[1][1]) && top[1][2] === "since the last charge")
assert.strictEqual(top[2][1], "2.0 W")
assert.deepStrictEqual(M.top(p, { flow_ma: 900, volt_v: 4, plugged: true }, when)[2], ["Now", "-", "on the cable"])
assert.strictEqual(M.top(p, null, when)[2][1], "2.3 W")

// too little measured: said, never a number
const none = M.parse(JSON.stringify({ schema: "omamobile-battery-power/1", generated: 9, since: null, idle: null, best: null, worst: null, days: [{ t0: 1, idle: null, avg: null }] }))
assert.deepStrictEqual(M.top(none, live, when).slice(0, 2).map(c => c.slice(1)), [["-", "not enough data yet"], ["-", "not enough data yet"]])
assert.deepStrictEqual([M.states(none, span), M.line(none).days, M.facts(none, when, clock), M.dayText(M.line(none), -1, 9, when)], [[], [], [], ""])
const part = JSON.parse(JSON.stringify(p)); part.since.sleep = { W: null, s: 60 }; part.since.on = { W: null, s: 0 }
assert.deepStrictEqual(M.states(part, span).map(c => c.slice(1)).filter((c, i) => i !== 1), [["-", "not at all"], ["-", "60 s, too little to say"]])

const l = M.line(p)
assert(l.idle.concat(l.avg).every(d => d.x >= 0 && d.x <= 1 && d.y > 0 && d.y <= 1) && l.idle.length === p.days.length)
assert.deepStrictEqual([M.dayAt(l, 0), M.dayAt(l, 1)], [0, l.days.length - 1])
assert(/idle 0\.\d\d W, average \d\.\d\d W {2}\u00b7 {2}v1\.2\.8 to v1\.2\.9$/.test(M.dayText(l, -1, p.generated, when)))
assert.strictEqual(M.line({ days: [p.days[0]] }).idle[0].x, 1)       // one day: a point at the right
assert.strictEqual(M.facts(p, when, clock).length, 2)
assert.strictEqual(M.lasts(p), "A full battery lasts about 36 h idle, 16 h at the average")
assert.deepStrictEqual([M.lasts(null), M.lasts(none), M.lasts({ idle: { lasts_h: 9 }, since: {} })], ["", "", ""])        // 0.6.0: its idle was use
const busy = JSON.parse(JSON.stringify(p)); busy.since.off = { W: null, s: 0 }; busy.idle = null
assert.strictEqual(M.states(busy, span)[1][2], "only for moments")
assert.strictEqual(M.lasts(busy), "A full battery lasts about 16 h at the average")
console.log("ok - watts on the Battery tab")
