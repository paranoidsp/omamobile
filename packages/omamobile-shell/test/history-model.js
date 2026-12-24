// SPDX-License-Identifier: MIT
// The History tab's model with made-up answers (omamobile-battery-stats test/history.py writes them).   node test/history-model.js
const fs = require("fs"), assert = require("assert")
const M = require("../plugins/omamobile.sysmon/HistoryModel.js")
const load = n => M.parse(fs.readFileSync(__dirname + "/fixtures/history-" + n + ".json", "utf8"))
const name = id => id
for (const [range, n] of [["day", 24], ["week", 7], ["month", 30]]) {
  const h = load(range), list = M.people(h, name)
  assert.strictEqual(M.bars(h, "screen").list.length, n)
  for (const m of ["screen", "battery", "data", "wakes"]) {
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
assert.deepStrictEqual([M.count(0.4), M.count(9999), M.count(709452), M.count(999700)], ["0", "9999", "709 thousand", "1.0 million"])
// the phone's wake-ups are its apps' together, and an app that woke nothing isn't listed
const k = M.parse(JSON.stringify({ schema: "omamobile-history/1", slots: [[0, 1], [1, 2]], by: { rec: [1, 1] }, apps: [
  { name: "a", kind: "app", sum: {}, by: { wakes: [30, null] } }, { name: "b", kind: "app", sum: {}, by: { wakes: [70, null] } }, { name: "c", kind: "app", sum: {}, by: {} }] }))
assert.deepStrictEqual(k.by.wakes, [100, null])
assert.deepStrictEqual(M.rows(M.people(k, name), "wakes", 0, k).map(r => r.id), ["b", "a"])
assert.deepStrictEqual(M.bars(k, "wakes").list.map(b => b.a), [100, 0])
assert.deepStrictEqual(k.apps[0].by.wakes, [30, null])
// the average is over the days it was recorded on, not over all of the phone's
const d = M.parse(JSON.stringify({ schema: "omamobile-history/1", range: "week", slots: [[0, 1], [1, 2], [2, 3], [3, 4]], by: { rec: [1, 1, 1, 1], screen: [600, 600, 600, 600], mAh: [1, 1, 1, 1],
  wifi: [null, null, 4000, 2000], mobile: [null, null, 0, 0] }, apps: [{ name: "a", kind: "app", sum: {}, by: { wakes: [null, null, 300, 100], screen: [null, 120, null, 60], wifi: [null, null, 4000, null] } }] }))
assert.deepStrictEqual(["screen", "data", "wakes"].map(m => { const x = M.head(d, m, -1); return x.big + ", " + x.sub }),
  ["10 min, a day on average, 40 min in 4 days", "3.0 MB, a day on average, 6.0 MB in 2 days", "200, a day, 400 in 2 days"])
assert.deepStrictEqual(["screen", "data"].map(m => { const x = M.head(d, m, -1, d.apps[0].by); return x.big + ", " + x.sub }),
  ["1 min, a day on average, 3 min in 3 days", "2.0 MB, a day on average, 4.0 MB in 2 days"])
// two recorded names that read the same are one app, and the answer itself stays as it was
const twice = M.people(k, id => id === "c" ? "c" : "Browser")
assert.deepStrictEqual(twice.map(p => [p.id, p.name, p.by.wakes]), [["a", "Browser", [100, null]], ["c", "c", undefined]])
assert.deepStrictEqual(k.apps[0].by.wakes, [30, null])
assert.deepStrictEqual([M.span(30), M.span(3660), M.bytes(2500), M.bytes(1.2e6)], ["1 min", "1 h 1 min", "2.5 MB", "1.2 GB"])
console.log("ok - history model")
