#!/usr/bin/env node
// SPDX-License-Identifier: MIT
// One app's bars when a day is chosen on three or seven days: those come in steps of half an hour and an hour. A step may not say "not measured" for time that was measured, nor put a whole day's data into one hour.
const M = require("../plugins/omamobile.sysmon/BatteryModel.js")
let bad = 0
for (const [range, days] of [["d3", 3], ["week", 7]]) {
  const argv = M.rangeArgv(range, true), step = +argv[argv.indexOf("--bucket") + 1]
  const to = Date.UTC(2026, 11, 22, 6, 30) / 1000, from = to - days * 86400
  const t = { from, to, users: [["x", "app"]], apps: [], parts: [], wakes: [], per_app: ["on", "on"], buckets: [] }
  for (let a = from; a < to; a += step) t.buckets.push({ t0: a, t1: a + step, seen: [step, step], n: [[0, 1000, 0, 0]], c: [[0, 5, 5]] })
  for (const d of [1, 2]) {
    const s = M.series(t, to - d * 86400, to, "n", 0), empty = s.steps.slice(0, -1).filter(x => !x.seen).length
    const ok = empty === 0
    if (!ok) bad++
    console.log(`${ok ? "ok" : "not ok"} - ${range}, ${d} day(s) chosen, all measured: ${empty} of ${s.steps.length} bars say "not measured"; "${s.most}"`)
  }
}
process.exit(bad ? 1 : 0)
