// SPDX-License-Identifier: MIT
// The History tab's model with made-up answers (omamobile-battery-stats test/history.py writes them).   node test/history-model.js
const fs = require("fs"), assert = require("assert")
const M = require("../plugins/omamobile.sysmon/HistoryModel.js")
const load = n => M.parse(fs.readFileSync(__dirname + "/fixtures/history-" + n + ".json", "utf8"))
const name = id => id
for (const [range, n] of [["day", 24], ["week", 7], ["month", 30]]) {
  const h = load(range), list = M.people(h, name)
  assert.strictEqual(M.bars(h, "screen").list.length, n)
  for (const m of ["screen", "battery", "data"]) {
    const rows = M.rows(list, m, -1, h)
    assert(rows.length > 2 && rows.every((r, i) => !i || rows[i - 1].value >= r.value), range + " " + m)
    // one bar's apps, added up over all bars, are the whole
    let one = 0
    for (let i = 0; i < n; i++) one += M.value(rows[0].who.by, m, i) || 0
    assert(Math.abs(one - rows[0].value) < 1)
  }
  assert(M.rows(list, "screen", -1, h).reduce((s, r) => s + r.value, 0) <= M.value(h.by, "screen", -1))
}
const w = load("week")
assert.strictEqual(M.slotName(w, 6), "Today")
assert(/a day on average/.test(M.head(w, "screen", -1).sub))
assert.strictEqual(M.people(w, name).filter(p => p.id === "system").length, 1)
assert(M.phone(w, -1, name).some(f => /Battery, hottest/.test(f[0])))
assert.strictEqual(M.parse("Usage: omamobile-battery"), null)
assert.strictEqual(M.rows([], "screen", -1, w).length, 0)
assert.strictEqual(M.text(M.value({}, "screen", 2), "screen", w), "-")
assert.deepStrictEqual([M.span(30), M.span(3660), M.bytes(2500), M.bytes(1.2e6)], ["1 min", "1 h 1 min", "2.5 MB", "1.2 GB"])
console.log("ok - history model")
