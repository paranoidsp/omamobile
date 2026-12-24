// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.sysmon/BatteryModel.js. Run by test/all.
"use strict"
process.env.TZ = "Europe/Berlin"
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.sysmon/BatteryModel.js"))
const fx = (n) => fs.readFileSync(path.join(__dirname, "fixtures", n + ".json"), "utf8")
const day = M.parse(fx("battery-day")), week = M.parse(fx("battery-week")), charging = M.parse(fx("battery-charging"))
const apps = M.parse(fx("battery-apps"))
const near = (a, b, tol, what) => assert.ok(Math.abs(a - b) <= tol, (what || "") + " " + a + " is not near " + b)
const all = (t) => M.summary(t, t.from, t.to)
// A phone that has been on battery at a steady `rate` (% an hour), or on a charger, for `hours`.
const steady = (hours, mah, more) => {
  const to = 1789659720, b = []
  for (let t = to - hours * 3600; t < to; t += 900)
    b.push(Object.assign({ t0: t, t1: t + 900, bat: 1, mAh: mah / 4, drop: 0, in: 0, on: 0, awake: 900, susp: 0 }, more))
  return { schema: M.SCHEMA, from: to - 86400, to: to, capacity_mAh: 4000, now: {}, level: [], bands: {}, parts: [], apps: [], wakes: [], buckets: b }
}
const live = (level, ma, plugged) => ({ capacity: level, flow_ma: ma, plugged: plugged, volt_v: 4, temp_c: 30 })

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("only its own schema", () => {
  assert.strictEqual(M.parse(""), null)
  assert.strictEqual(M.parse("usage: ..."), null)
  assert.strictEqual(M.parse('{"schema":"omamobile-battery-stats/1","buckets":[]}'), null)
  assert.ok(day)
  assert.deepStrictEqual(M.rangeArgv("month").slice(0, 2), ["omamobile-battery", "timeline"])
})

test("words: spans, rough times, shares", () => {
  assert.deepStrictEqual([20, 60, 3540, 3600, 11100].map(M.span), ["0 min", "1 min", "59 min", "1 h", "3 h 5 min"])
  assert.deepStrictEqual([60, 1500, 5000, 26000, 400000].map(M.roughly), ["5 min", "25 min", "1 h 30 min", "7 h", "5 days"])
  assert.deepStrictEqual([0, 0.4, 0.99, 44.4, null].map(M.pct), ["0%", "<1%", "<1%", "44%", "-"])
  assert.deepStrictEqual([44, 94.9, 95, 101, 161, 760].map(M.lost), ["44%", "95%", "1 charge", "1 charge", "1.6 charges", "7.6 charges"])
  assert.strictEqual(M.dayWord(day.to - 86400 * 9, day.to), "8 Sep")
})

test("the parts and what is not explained add up to the loss", () => {
  for (const t of [day, week, charging]) {
    const s = all(t)
    near(s.parts.reduce((n, p) => n + p.share, 0), 100, 1.5, "shares")
    assert.ok(s.unexplained > 0 && s.parts[s.parts.length - 1].id === "unexplained")
    near(s.apps.reduce((n, a) => n + a.share, 0), ["cpu", "gpu"].reduce((n, id) => n + s.parts.find((p) => p.id === id).share, 0), 1.5, "apps = processor + graphics")
  }
})

test("a stretch counts only its own buckets, and two halves make the whole", () => {
  const mid = day.buckets[60].t1, a = M.summary(day, day.from, mid - 1), b = M.summary(day, mid, day.to), s = all(day)
  assert.strictEqual(a.buckets + b.buckets, s.buckets)
  near(a.used + b.used, s.used, 0.01, "used")
  near(a.onS + b.onS, s.onS, 1, "screen")
})

test("a model that claims too much is cut to fit, and says so", () => {
  const t = steady(2, 40)
  t.parts = ["cpu", "screen"]
  t.buckets.forEach((b) => { b.p = [[0, 30, 1], [1, 10, 1]] })
  const s = all(t)
  assert.ok(s.scaled)
  near(s.parts.reduce((n, p) => n + p.use, 0), s.used, 0.01)
  near(s.parts[0].share, 75, 0.1)
})

test("time on the charger isn't use", () => {
  const t = steady(2, 0, { bat: 0, in: 200 }), s = all(t)
  assert.strictEqual(s.used, 0)
  assert.strictEqual(s.rate, null)
  assert.strictEqual(M.bars(t).list.length, 0)
})

test("a tap: from one plug to the next; a drag: whole buckets", () => {
  const s = M.stretchAt(day, day.to - 60)
  assert.strictEqual(s.to, day.to)
  assert.strictEqual(M.clock(s.from), "07:20")
  const c = M.stretchAt(day, s.from - 600)
  assert.strictEqual(c.to, s.from)
  const p = M.snap(day, day.to - 7200, day.to - 3600), q = M.snap(day, day.to - 3600, day.to - 7200)
  assert.deepStrictEqual(p, q)
  assert.ok(day.buckets.some((b) => b.t0 === p.from) && day.buckets.some((b) => b.t1 === p.to))
  assert.strictEqual(M.stretchAt(day, day.from - 999999), null)
})

test("the level line starts at the range's edge, and breaks where the phone was off", () => {
  const runs = M.levelRuns(day)
  assert.ok(runs.every((r) => r.every((p) => p[0] >= day.from)), "nothing before the left edge")
  assert.ok(runs[0][0][0] - day.from < 1000)
  const t = JSON.parse(fx("battery-day"))
  t.buckets.splice(40, 20)
  const a = t.buckets[39].t1, b = t.buckets[40].t0
  t.level = t.level.filter((p) => p[0] <= a || p[0] >= b)
  assert.strictEqual(M.levelRuns(t).length, 2)
})

test("a year's level: each day's range and the average", () => {
  const from = 1.7e9, level = []
  for (let h = 0; h < 200 * 24; h++) if (h < 2400 || h > 2640) level.push([from + h * 3600, h % 24 < 12 ? 20 : 80, 1])
  const t = { from: from, to: from + 200 * 86400, level: level }, d = M.dayRanges(t)
  assert.ok(M.longRange(t) && !M.longRange({ from: 0, to: 30 * 86400 }))
  assert.ok(d.length >= 188 && d.length <= 191 && d.slice(0, 90).every((x) => x[1] === 20 && x[2] === 80 && Math.abs(x[3] - 50) < 2), d.length)
  assert.strictEqual(d.filter((x, i) => i && x[4] - d[i - 1][4] > 1).length, 1)
})

test("a year: its ticks are the months, and they stay few", () => {
  const to = Date.UTC(2026, 11, 22) / 1000, t = { from: to - 365 * 86400, to: to }
  const k = M.ticks(t)
  assert.ok(k.length >= 11 && k.length <= 13, k.length)
  assert.ok(k.every(x => /^[A-Z][a-z][a-z]$/.test(x.text) && new Date(x.t * 1000).getDate() === 1))
  assert.deepStrictEqual(M.rangeArgv("year").slice(2, 6), ["-H", "8760", "--bucket", "86400"])
})

test("held at the limit looks like no cable, but isn't time left", () => {
  const t = { buckets: [], capacity_mAh: 3800, now: { limit: 80, can_limit: true, held: true, capacity: 77, est: { k: "left", s: 36000, rate: 8, secs: 9000 } } }
  assert.strictEqual(M.nowView(t, live(77, -300, false)).big, "Held at 80%")
  t.now.held = false
  assert.strictEqual(M.nowView(t, live(80, -300, false)).big, "About 10 h left")
})

test("a month's level is thinned to the pixels, and a charge draws only its own points", () => {
  const run = Array.from({ length: 5000 }, (_x, i) => [i * 500, i % 100, 1]), thin = M.thinned(run, 6000)
  assert.ok(thin.length <= 836 && thin[0] === run[0] && thin[thin.length - 1] === run[4999])
  assert.ok(thin.every((p, i) => !i || p[0] > thin[i - 1][0]), "in order")
  const year = Array.from({ length: 8760 }, (_x, i) => [i * 3600, i % 24 === 7 ? 100 : i % 24 === 6 ? 5 : 50, 1])
  const y = M.thinned(year, 73000)
  assert.ok(y.filter((p) => p[1] === 100).length > 360 && y.filter((p) => p[1] === 5).length > 360, "every day's peak and low stay")
  assert.deepStrictEqual(M.pointsIn(run, 1100, 2100).map((p) => p[0]), [1000, 1500, 2000, 2500])
  assert.deepStrictEqual(M.pointsIn(run, 1000, 2000).map((p) => p[0]), [1000, 1500, 2000])
})

test("time left: recent use, and nothing before there is enough", () => {
  const v = M.nowView(steady(5, 200), live(50, -900, false))      // 5 % an hour; this second's 900 mA doesn't count
  assert.strictEqual(v.big, "About 10 h left")
  assert.strictEqual(v.sub, "At the pace of the last 3 hours on battery")
  assert.ok(!v.charging)
  for (const t of [null, steady(0.25, 200), steady(3, 0)]) {
    const n = M.nowView(t, live(50, -900, false))
    assert.strictEqual(n.big, "Time left: not known yet")
    assert.ok(!/\d+ (h|min) left|Infinity|NaN/.test(n.big + n.sub))
  }
  const t = steady(4, 40)                                           // 1 % an hour, then a busy hour at 20 %
  t.buckets.slice(-4).forEach((b) => { b.mAh = 200 })
  const d = M.drain(t).rate
  assert.ok(d > 5 && d < 15, "the last hour counts most, not alone: " + d)
})

test("time to full: steady to 80, slower after, and to the limit", () => {
  near(M.chargeSecs(30, 80, 4000, 2000) / 3600, 1, 0.01, "steady part, h")
  const last = M.chargeSecs(80, 100, 4000, 2000), first = M.chargeSecs(60, 80, 4000, 2000)
  assert.ok(last > 1.8 * first && last < 4 * first, "the last fifth: " + last / first)
  // measured at 90 % the current is already low: the same battery, the same answer
  near(M.chargeSecs(90, 100, 4000, 2000 * 0.55), M.chargeSecs(80, 100, 4000, 2000) - M.chargeSecs(80, 90, 4000, 2000), 60, "from 90 %")
  assert.strictEqual(M.chargeSecs(80, 80, 4000, 2000), null)
  const v = M.nowView(steady(0, 0), live(30, 2000, true))
  assert.ok(/^Full in about \d/.test(v.big), v.big)
  const t = steady(0, 0)
  t.now = { limit: 80, can_limit: true }
  assert.strictEqual(M.nowView(t, live(30, 2000, true)).big, "80% in about 1 h")
  assert.ok(M.nowView(t, live(30, 2000, true)).canLimit)
})

test("what the recorder learned from this phone counts", () => {
  const taper = [[80, 1500], [85, 1000], [90, 600], [95, 350], [98, 200]]
  near(M.chargeSecs(80, 85, 3000, 1900, taper) / 3600, 0.1, 0.001, "the battery takes less than the charger gives")
  near(M.chargeSecs(80, 85, 3000, 500, taper) / 3600, 0.3, 0.001, "the charger gives less than the battery takes")
  const t = steady(0, 0), full = (now) => { t.now = now; return M.nowView(t, live(30, 2000, true)).big }
  assert.notStrictEqual(full({ full_mAh: 2000, taper }), full({}))
  assert.strictEqual(full({ full_mAh: 0, taper: null }), full({}))
  const v = (usual) => { const s = steady(5, 200); s.now = { est: { k: "left", rate: 5, secs: 10800, usual } }; return M.nowView(s, live(50, -900, false)).sub }
  assert.strictEqual(v(undefined), "At the pace of the last 3 hours on battery")
  assert.strictEqual(v(0.25), "At the pace of the last 3 hours on battery, and your usual use")
  assert.strictEqual(v(1), "At your usual pace on battery")
})

test("on a cable: full, held at the limit, too weak, too slow", () => {
  const t = steady(3, 200)
  assert.strictEqual(M.nowView(t, live(100, 0, true)).big, "Full")
  assert.strictEqual(M.nowView(t, live(55, -300, true)).big, "Draining on the cable")
  assert.strictEqual(M.nowView(t, live(55, 0, true)).big, "Not charging")
  assert.strictEqual(M.nowView(t, live(55, 40, true)).big, "Charging")
  assert.strictEqual(M.nowView(steady(0, 0), live(0, 50, true)).big, "Charging")
  t.now = { limit: 80 }
  assert.strictEqual(M.nowView(t, live(80, 0, true)).big, "Held at 80%")
  assert.strictEqual(M.nowView(t, live(81, -20, true)).big, "Held at 80%")
  assert.ok(/left$/.test(M.nowView(t, live(81, -400, false)).big), "off the cable it is time left again")
  assert.strictEqual(M.nowView(null, null).big, "")
})

test("the day before: only over a day, and only with a record", () => {
  assert.ok(/the day before$/.test(M.compare(day, all(day)).text))
  assert.strictEqual(M.compare(week, all(week)), null)
  assert.strictEqual(M.compare(Object.assign({}, day, { before: [] }), all(day)), null)
})

test("apps by name, the system behind one row", () => {
  const s = M.summary(day, day.from, day.to, (id) => id === "foot" ? "Terminal" : "")
  const names = s.apps.map((a) => a.name)
  assert.ok(names.includes("Claude") && names.includes("Terminal") && names.includes("System") && names.includes("music.youtube.com"))
  assert.ok(s.system.items.length > 5 && !names.includes("Tailscale"))
  near(s.system.items.reduce((n, a) => n + a.share, 0), s.system.share, 0.01)
  assert.strictEqual(M.appFacts(s.apps[1], s)[0][0], "Processor time")
})

test("axis labels", () => {
  assert.deepStrictEqual(M.ticks(day).map((t) => t.text), ["18:00", "00:00", "06:00", "12:00"])
  assert.strictEqual(M.ticks(week).length, 7)
  const m = M.ticks({ from: day.to - 30 * 86400, to: day.to }).map((t) => t.text)
  assert.ok(m.length >= 4 && m.length <= 5 && m.every((x) => /^\d+ [A-Z][a-z]+$/.test(x)), m.join())
})

test("data use per app: the biggest first, the total once, and what wasn't measured", () => {
  const u = M.perApp(apps, apps.from, apps.to).data, s = u.rows.map((r) => r.size)
  assert.ok(u.rows.length > 4 && s.every((v, i) => !i || v <= s[i - 1]))
  near(u.wifi + u.cell, u.rows.reduce((n, r) => n + r.wifi + r.cell, 0), 0.01, "total")
  assert.ok(u.rows.find((r) => r.id === "foot").vpn > 0)
  assert.ok(/^Measured for 17 h of these 24 h\.$/.test(u.note), u.note)
  const early = M.perApp(apps, apps.from, apps.from + 3 * 3600)
  assert.deepStrictEqual([early.data.rows.length, early.data.note, early.wake.note], [0, "Not measured yet in these hours.", "Not measured yet in these hours."])
  assert.strictEqual(M.perApp(apps, apps.to - 6 * 3600, apps.to).data.note, "")
  assert.ok(/^Not measured yet\. It needs newer/.test(M.perApp(day, day.from, day.to).data.note))
  const why = (state) => M.perApp(Object.assign({}, apps, { per_app: [state, state] }), apps.from, apps.from + 3600).wake.note
  assert.ok(/"Wake-ups per app" is off in Settings/.test(why("off")) && /can't count it/.test(why("[Errno 1] no")) && /aren't running/.test(why("")))
  const quiet = Object.assign({}, apps, { buckets: apps.buckets.map((b) => Object.assign({}, b, { n: undefined, c: [] })) })
  assert.strictEqual(M.perApp(quiet, apps.to - 6 * 3600, apps.to).data.note, "No app used data here.")
})

test("one failed call: asked without apps at once, and with them again after that", () => {
  const plain = JSON.stringify(Object.assign({}, apps, { buckets: apps.buckets.map((b) => Object.assign({}, b, { n: undefined, c: undefined, seen: undefined })) }))
  const ask = (text, asked) => { const g = M.answered(text, asked); return [g.again, g.perApp, !!g.timeline] }
  assert.deepStrictEqual(ask("", true), [true, false, false])
  assert.deepStrictEqual(ask(plain, false), [false, true, true], "newer battery stats: the next call asks for apps again")
  assert.deepStrictEqual(ask(JSON.stringify(day), false), [false, false, true], "before 0.4 it stays without")
  assert.deepStrictEqual(ask(JSON.stringify(apps), true), [false, true, true])
  assert.deepStrictEqual(ask("", false), [false, true, false], "both failed: no loop, the next minute tries all of it")
  assert.ok(/^Couldn't be read just now/.test(M.perApp(M.answered(plain, false).timeline, apps.from, apps.to).data.note))
})

test("wake-ups per app count the screen-off ones, and 'Everything smaller' comes last", () => {
  const t = Object.assign({}, apps, { users: [["(other)", "other"], ["a", "app"], ["b", "app"]],
    buckets: [{ t0: apps.to - 900, t1: apps.to, bat: 1, seen: [900, 900], c: [[0, 90, 90], [1, 500, 3], [2, 20, 20]] }] })
  const w = M.perApp(t, apps.from, apps.to).wake
  assert.deepStrictEqual(w.rows.map((r) => [r.name, r.count]), [["b", 20], ["a", 3], ["Everything smaller", 90]])
  assert.deepStrictEqual([1, 45, 12345, 2.5e6].map(M.times), ["once", "45 times", "12 000 times", "2.5 million times"])
  assert.deepStrictEqual(M.useFacts(w.rows[1], "wakes"), [["With the screen on as well", "500 times"]])
})

test("the hours of one app add up to its row; days and months over longer times", () => {
  const u = M.perApp(apps, apps.from, apps.to).data.rows[0], h = M.series(apps, apps.from, apps.to, "n", u.user)
  assert.ok(h.unit === "hour" && h.steps.length >= 24 && h.steps.length <= 25)
  near(h.steps.reduce((n, s) => n + s.a + s.b, 0), u.size, 0.01, "sum")
  assert.ok(h.gaps && !h.steps[1].seen && h.steps[h.steps.length - 1].seen)
  assert.ok(/^Most (today|yesterday) \d\d:00 - \d\d:00: \d/.test(h.most), h.most)
  assert.strictEqual(M.series(apps, apps.to - 30 * 86400, apps.to, "n", u.user).unit, "day")
  assert.strictEqual(M.series(apps, apps.to - 365 * 86400, apps.to, "n", u.user).steps.length, 13)
  // chosen on the 30 days: bars of 4 hours, each with its own amount, and a Thursday keeps its capital
  const m = { from: apps.to - 30 * 86400, to: apps.to, buckets: [] }
  for (let a = Math.floor(m.from / 14400) * 14400; a < m.to; a += 14400) m.buckets.push({ t0: a, t1: a + 14400, seen: [14400, 14400], n: [[0, a % 86400 ? 10 : 90, 0, 0]] })
  const f = M.series(m, m.to - 6 * 86400 - 40000, m.to - 5 * 86400, "n", 0)
  assert.ok(f.steps.length <= 11 && f.steps.every((s) => s.a <= 90 && s.t1 - s.t0 === 14400) && !f.gaps, JSON.stringify(f.steps.length))
  assert.ok(/^Most ([A-Z][a-z]{2}|\d+ [A-Z][a-z]{2}) \d\d:00 - \d\d:00: 90 kB$/.test(f.most), f.most)
  // the night the clocks go back has 25 hours
  const back = new Date(2026, 9, 25).getTime() / 1000
  assert.strictEqual(M.series({ from: back, to: back + 25 * 3600, buckets: [] }, back, back + 25 * 3600, "n", 0).steps.length, 25)
})

test("a part says where its number comes from", () => {
  const t = JSON.parse(require("fs").readFileSync(__dirname + "/fixtures/battery-apps.json", "utf8")), of = () => {
    const out = {}
    M.summary(t, t.from, t.to).parts.forEach(p => { out[p.id] = p.basis })
    return out
  }
  assert.ok(Object.values(of()).every(b => !b))                     // battery stats before 0.6 don't say
  t.basis = { cpu_awake: "measured", gpu: "estimate" }
  const b = of()
  assert.deepStrictEqual([b.idle, b.gpu, b.screen, b.unexplained], ["measured", "our estimate", "maker's figure", undefined])
})

test("older battery stats are asked without what they don't know", () => {
  assert.ok(M.rangeArgv("day", true).includes("--use") && !M.rangeArgv("day", false).includes("--use"))
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - " + name) } catch (e) { failed++; console.log("not ok - " + name + "\n  " + e.message) }
}
process.exit(failed ? 1 : 0)
