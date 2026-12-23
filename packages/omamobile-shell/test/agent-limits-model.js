// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.home/AgentLimits.js, on made-up records.
"use strict"
const assert = require("assert")
const A = require("../plugins/omamobile.home/AgentLimits.js")
const NOW = Date.parse("2030-01-01T12:00:00Z"), H = 3600000
const [claude, codex] = A.COLLECTORS
const iso = (ms) => new Date(ms).toISOString()
const limits = [
  { label: "Session (5-hour)", percent: 0.25, resetsAt: iso(NOW + 2 * H) },
  { label: "Weekly (7-day)", percent: 0.95, resetsAt: iso(NOW + 50 * H) },
  { label: "Sample Weekly", title: "Sample Weekly", percent: 0.5, resetsAt: iso(NOW + 50 * H) }]
const read = (o, c = claude) => A.parse(JSON.stringify(Object.assign({ ready: true, limits: [], usageStatusText: "", limitsStale: false }, o)), c, NOW)

// current
let a = read({ limits })
assert.ok(A.visible(a) && !A.old(a, NOW))
let r = A.rows(a, NOW)
assert.deepStrictEqual(r.map((w) => [w.title, w.percent, w.left]), [["Session", 0.25, 2 * H], ["Weekly", 0.95, 50 * H]])
assert.deepStrictEqual(r[1].scoped, [{ model: "Sample", percent: 0.5 }])
assert.ok(A.old(a, NOW + 11 * 60000), "numbers from before the page was hidden aren't current")
assert.strictEqual(A.rows(a, NOW + 5 * 60000)[0].percent, 0.25)
// Codex's own names
r = A.rows(read({ limits: [{ label: "5h window", percent: 0.1, resetsAt: "" }, { label: "Weekly", percent: 0, resetsAt: "" }] }, codex), NOW)
assert.deepStrictEqual(r.map((w) => [w.title, w.percent]), [["Session", 0.1], ["Weekly", 0]])
// kept by the collector: old, with its own time, and a window that started over isn't known
a = read({ usageStatusText: "Limits paused", limitsStale: true, limitsFetchedAt: NOW - 3 * H,
  limits: [{ label: "Session (5-hour)", percent: 0, resetsAt: "" }, limits[1]] })
assert.ok(A.old(a, NOW)); assert.strictEqual(a.measuredAt, NOW - 3 * H)
assert.deepStrictEqual(A.rows(a, NOW).map((w) => w.percent), [-1, 0.95])
// a refusal without numbers keeps the ones we had, never as current
a = A.merge(read({ limits }), read({ usageStatusText: "Limits paused" }))
assert.ok(A.old(a, NOW) && a.limits.length === 3 && a.measuredAt === NOW)
a = A.merge(read({ limits }), A.parse("not json", claude, NOW))
assert.ok(A.old(a, NOW) && a.limits.length === 3)
assert.strictEqual(A.merge(undefined, null), null)
assert.ok(!A.visible(A.merge(read({ limits }), read({ usageStatusText: "Waiting for auth" }))), "signed out: gone")
// who is shown
assert.ok(A.visible(read({ usageStatusText: "Limits paused" })))
assert.ok(!A.visible(read({ ready: false, usageStatusText: "Codex limits unavailable" }, codex)), "never used here")
for (const bad of ["", "[]", "null", "{"]) assert.strictEqual(A.parse(bad, claude, NOW), null)
// another computer's numbers
const file = (o) => JSON.stringify({ from: "desk", agents: { claude: Object.assign({ fetchedAt: NOW - 20 * 60000, limits, accountName: "never" }, o) } })
const desk = A.parseOther(file(), NOW).claude
assert.ok(desk.from === "desk" && !A.old(desk, NOW) && A.old(desk, NOW + 30 * 60000) && !JSON.stringify(desk).includes("never"))
const paused = read({ usageStatusText: "Limits paused" })
assert.strictEqual(A.best(paused, desk), desk); assert.strictEqual(A.best(undefined, desk), desk)
assert.strictEqual(A.best(read({ limits }), desk).from, undefined, "the phone's own are newer")
assert.strictEqual(A.best(paused, undefined), paused, "no other computer: as before")
assert.strictEqual(A.rows(A.parseOther(file({ limits: [{ label: "Session (5-hour)", percent: 0.4, resetsAt: iso(NOW - 1) }] }), NOW).claude, NOW)[0].percent, -1)
for (const bad of ["", "{", "[]", "null", file({ fetchedAt: 0 }), file({ fetchedAt: NOW + H }), file({ limits: "x" }), file({ limits: [] })])
  assert.deepStrictEqual(A.parseOther(bad, NOW), {})
// at most every five minutes
assert.ok(A.due(0, NOW) && !A.due(NOW, NOW + 299999) && A.due(NOW, NOW + 300000) && A.due(NOW, NOW - 1))
assert.deepStrictEqual([90000, 2 * H + 60000, 50 * H].map((d) => A.duration(d).values), [[1], [2, 1], [2, 2]])
console.log("ok - agent limits widget model")
