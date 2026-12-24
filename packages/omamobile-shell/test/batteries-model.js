#!/usr/bin/env node
// SPDX-License-Identifier: MIT
// The batteries widget's model. Addresses are made up.
const assert = require("assert"), fs = require("fs"), path = require("path"), vm = require("vm")
const m = vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(__dirname, "../plugins/omamobile.home/Batteries.js"), "utf8").replace(/^\.pragma library$/m, ""), m)
const same = (a, b, why) => assert.deepStrictEqual(JSON.parse(JSON.stringify(a)), b, why)
const now = 1000000, H = 3600, A = "02:00:00:00:00:01", B = "02:00:00:00:00:02"
const part = (part, percent, more) => Object.assign({ part, percent, charging: false, live: true, at: now - 60 }, more)
const file = devices => JSON.stringify({ schema: 1, devices })
const buds = more => Object.assign({ id: A, name: "Sample Buds", kind: "earbuds", connected: true,
  parts: [part("case", 40, { live: false, at: now - 2 * H }), part("left", 80), part("right", 12)] }, more)

for (const bad of ["", "{", "[]", "null", '{"schema":2,"devices":[]}', '{"schema":1,"devices":[null,{"id":3},{"id":"x"}]}']) same(m.parse(bad), [], bad)
same(m.parse(file([buds({ kind: "nonsense", parts: [part("nose", 5), part("left", 101), part("left", "8"), null, part("right", 7)] })]))[0].parts.map(p => p.part), ["right"], "broken parts are left out")

const d = m.parse(file([buds()]))
same(d[0].parts.map(p => p.part), ["left", "right", "case"], "in order")
let r = m.rings({ percent: 55.4, charging: true }, d, now)
same(r.map(x => [x.label, x.percent, x.charging, x.low, x.old]), [["This phone", 55, true, false, false], ["Left", 80, false, false, false],
  ["Right", 12, false, true, false], ["2 h ago", 40, false, false, true]])
same(m.rings(null, d, now + 23 * H).length, 2, "a value older than a day is gone")
same(m.rings(null, m.parse(file([buds({ connected: false })])), now).length, 3, "an open case shows though the earphones play elsewhere")
same(m.rings({ percent: 9, charging: true }, [], now)[0].low, false, "charging isn't low")

// BlueZ: a mouse that goes keeps its value from then on, comes back live, and is dropped after a day.
const mouse = p => ({ id: B, name: "Mouse", kind: m.kindOf("input-mouse"), percent: p })
let k = m.remember([], [mouse(70)], now)
k = m.remember(k, [], now + 100)
same([k[0].parts[0].percent, k[0].parts[0].live, k[0].parts[0].at], [70, false, now + 100])
k = m.remember(k, [], now + 200)
same(k[0].parts[0].at, now + 100, "the age counts from when it went")
same(m.remember(k, [mouse(69)], now + 300)[0].parts[0].live, true)
same(m.remember(k, [], now + 26 * H), [])
same(m.merge(d, m.remember([], [{ id: A.toLowerCase(), name: "x", kind: "headphones", percent: 50 }, mouse(70)], now)).map(x => x.id), [A, B], "the file wins")
same(["audio-headset", "input-keyboard", "phone", "", undefined].map(m.kindOf), ["headphones", "keyboard", "phone", "other", "other"])

const fit = (n, w, h) => { const f = m.fit(n, w, h, 58); return [f.columns, f.rows, f.shown] }
same(fit(4, 400, 140), [4, 1, 4])
same(fit(6, 400, 180), [3, 2, 6])
same(fit(1, 180, 80), [1, 1, 1])
same(fit(20, 200, 80), [3, 1, 3], "what doesn't fit is left out")
same(fit(0, 200, 80)[2], 0)
console.log("ok - batteries model")
