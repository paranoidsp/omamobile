// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.quicksettings/HistoryModel.js: what the notification history keeps, for how long, and its page's lines.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.quicksettings/HistoryModel.js"))
const NOW = 1790000000
const entry = (key, ago, more) => Object.assign({ key, ts: NOW - ago, app: "Chat", source: "", summary: "Title " + key, body: "Text", glyph: "", urgency: 1 }, more)
const keys = (rows) => rows.map((r) => r.key).join(" ")

const tests = {
  "keeps what is new, newest first, and nothing twice"() {
    const rows = M.merge([], [entry("a", 100), entry("b", 10)], NOW, 1, 0)
    assert.strictEqual(keys(rows), "b a")
    assert.strictEqual(M.merge(rows, [entry("a", 100), entry("b", 10)], NOW, 1, 0), null)
    assert.strictEqual(M.merge(rows, [], NOW, 1, 0), null)      // gone from Omarchy's list: stays here
    const updated = M.merge(rows, [entry("a", 5, { summary: "Now" })], NOW, 1, 0)
    assert.strictEqual(keys(updated), "a b")
    assert.strictEqual(updated[0].title, "Now")
  },
  "one-time codes, transient and empty ones are not kept"() {
    for (const bad of [{ summary: "Verification notification", body: "[redacted]" }, { code: "123456" }, { codes: "123456 654321" }, { transient: true },
                       { summary: "", body: " " }, { key: "../x" }, { ts: "soon" }, { ts: NaN }])
      assert.strictEqual(M.merge([], [entry("a", 1, bad), null, 7], NOW, 1, 0), null, JSON.stringify(bad))
  },
  "no command, link or picture is kept"() {
    const r = M.row(entry("a", 1, { execArgv: '["rm","x"]', execActions: "[]", link: "https://x.example/", image: "/x.png", rawBody: "raw" }))
    assert.deepStrictEqual(Object.keys(r).sort(), ["app", "body", "glyph", "key", "source", "title", "ts", "urgent"])
  },
  "gone after 24 hours, 3 or 7 days"() {
    const rows = [entry("h", 3600), entry("d1", 86401), entry("d3", 3 * 86400 + 1), entry("d7", 7 * 86400 + 1)].map(M.row)
    assert.strictEqual(keys(M.retain(rows, NOW, 1)), "h")
    assert.strictEqual(keys(M.retain(rows, NOW, 3)), "h d1")
    assert.strictEqual(keys(M.retain(rows, NOW, 7)), "h d1 d3")
    assert.strictEqual(M.merge([], [entry("old", 86401)], NOW, 1, 0), null)
  },
  "a clock that isn't set yet loses nothing; a date far ahead doesn't stay for ever"() {
    const rows = [M.row(entry("a", 10))]
    assert.strictEqual(M.retain(rows, 1000, 1).length, 1)
    assert.strictEqual(M.retain([M.row(entry("a", -2 * 86400))], NOW, 1).length, 0)
  },
  "never more than the limits, the newest stay"() {
    const many = Array.from({ length: M.MAX_ROWS + 50 }, (_, i) => entry("k" + i, i + 1))
    const rows = M.merge([], many, NOW, 1, 0)
    assert.strictEqual(rows.length, M.MAX_ROWS)
    assert.strictEqual(rows[0].key, "k0")
    const long = Array.from({ length: 400 }, (_, i) => entry("k" + i, i + 1, { body: "x".repeat(9000) }))
    const big = M.merge([], long, NOW, 1, 0)
    assert.ok(big.length < 400 && big[0].body.length === M.MAX_BODY)
    assert.ok(M.serialise(big, 0).length < M.MAX_CHARS + 200)
  },
  "cleared: what came before stays out, what comes after is kept"() {
    assert.strictEqual(M.merge([], [entry("a", 100)], NOW, 1, NOW - 50), null)
    assert.strictEqual(keys(M.merge([], [entry("a", 100), entry("b", 10)], NOW, 1, NOW - 50)), "b")
  },
  "the file comes back as it was; a broken one is empty"() {
    const rows = M.merge([], [entry("a", 100, { body: "one<br>two &amp; three" }), entry("b", 10, { urgency: 2 })], NOW, 1, 0)
    assert.deepStrictEqual(M.parse(M.serialise(rows, 5)), { rows, since: 5 })
    assert.strictEqual(rows[1].body, "one\ntwo & three")
    for (const bad of ["", "{", "[]", "null", '{"rows": 4}', '{"rows": [null, 3, {"key": "a"}]}', "x".repeat(M.MAX_CHARS * 2 + 1)])
      assert.deepStrictEqual(M.parse(bad), { rows: [], since: 0 })
  },
  "settings: on for a day without a file, off when it can't be read"() {
    assert.deepStrictEqual(M.config(""), { enabled: true, days: 1, since: 0 })
    assert.deepStrictEqual(M.config('{"enabled": false, "days": 7, "since": 3}'), { enabled: false, days: 7, since: 3 })
    assert.strictEqual(M.config('{"days": 400}').days, 1)
    assert.strictEqual(M.config("{").enabled, false)
  },
  "wakes for the oldest one, at most every hour"() {
    const rows = [entry("a", 100), entry("b", 86000)].map(M.row)
    assert.strictEqual(M.nextExpiry(rows, NOW, 1), 3600e3)
    assert.strictEqual(M.nextExpiry(rows.slice(0, 1), NOW, 1), 86301e3)
    assert.strictEqual(M.nextExpiry(rows, NOW, 7), 86400e3)
    assert.strictEqual(M.nextExpiry([], NOW, 1), 0)
  },
  "the page: by day, with the time in the owner's form"() {
    const at = (d, h, m) => new Date(2026, 11, d, h, m).getTime() / 1000
    const now = at(26, 9, 0)
    const rows = [["a", at(26, 8, 5)], ["b", at(26, 0, 1)], ["c", at(25, 23, 59)], ["d", at(23, 13, 0)]].map(([k, ts]) => M.row(entry(k, 0, { ts })))
    const show = (twelve) => M.lines(rows, now, twelve).map((l) => l.day || l.entry.key + " " + l.time)
    assert.deepStrictEqual(show(false), ["Today", "a 08:05", "b 00:01", "Yesterday", "c 23:59", "Wednesday 23 December", "d 13:00"])
    assert.deepStrictEqual(show(true).filter((l) => /^. /.test(l)), ["a 8:05 AM", "b 12:01 AM", "c 11:59 PM", "d 1:00 PM"])
    assert.deepStrictEqual(M.lines([], now, false), [])
  },
}
for (const [name, fn] of Object.entries(tests)) { fn(); console.log("ok - history: " + name) }
