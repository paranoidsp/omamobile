// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.sysmon/SysmonModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.sysmon/SysmonModel.js"))
const fx = (n) => JSON.parse(fs.readFileSync(path.join(__dirname, "fixtures", n + ".json"), "utf8"))
const phone = fx("sysmon-phone"), minimal = fx("sysmon-minimal"), apps = fx("sysmon-apps")

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("formats", () => {
  assert.strictEqual(M.kbText(512), "0.5 MB")
  assert.strictEqual(M.kbText(7612932), "7.3 GB")
  assert.strictEqual(M.khzText(1708800), "1.71 GHz")
  assert.strictEqual(M.khzText(403200), "403 MHz")
  assert.strictEqual(M.hzText(499200000), "499 MHz")
  assert.strictEqual(M.rateText(999), "999 B/s")
  assert.strictEqual(M.rateText(1850000), "1.9 MB/s")
  assert.strictEqual(M.rateText(null), "-")
  assert.strictEqual(M.pctText(null), "-")
  assert.strictEqual(M.tempText(47.14), "47.1\u00b0C")
})

test("levels", () => {
  assert.deepStrictEqual([M.level(10), M.level(70), M.level(95), M.level(null)], ["ok", "warn", "crit", "ok"])
  assert.deepStrictEqual([M.tempLevel(40), M.tempLevel(65), M.tempLevel(85)], ["ok", "warn", "crit"])
  assert.strictEqual(M.fill(150), 1)
  assert.strictEqual(M.fill(null), 0)
})

test("cpu: one row per cluster with its frequency", () => {
  const rows = M.cpuRows(phone)
  assert.deepStrictEqual(rows.map((r) => r.name), ["Little", "Big", "Prime"])
  assert.deepStrictEqual(rows.map((r) => r.cores), [4, 3, 1])
  assert.strictEqual(rows[2].level, "crit")
  assert.strictEqual(rows[0].freqText, "1.71 GHz")
  assert.strictEqual(Math.round(M.cpuTotal(phone)), 52)
  assert.ok(M.loadText(phone).startsWith("Load 2.31"))
})

test("hardware the device lacks is hidden", () => {
  assert.strictEqual(M.gpuView(minimal), null)
  assert.strictEqual(M.batteryView(minimal), null)
  assert.deepStrictEqual(M.thermalRows(minimal), [])
  assert.deepStrictEqual(M.netRows(minimal), [])
  assert.deepStrictEqual(M.memRows(minimal).map((r) => r.name), ["RAM"])
  assert.strictEqual(M.cpuRows(minimal)[0].freqText, "")
  assert.deepStrictEqual(M.cpuRows(null), [])
  assert.strictEqual(M.cpuTotal(null), null)
  assert.strictEqual(M.loadText(minimal), "")
})

test("memory: swap and zram rows", () => {
  const rows = M.memRows(phone)
  assert.deepStrictEqual(rows.map((r) => r.name), ["RAM", "Swap", "zram"])
  assert.strictEqual(rows[0].level, "warn")
  assert.ok(/3\.0x/.test(rows[2].text))
})

test("gpu, thermals and network", () => {
  const g = M.gpuView(phone)
  assert.strictEqual(g.busyText, "42%")
  assert.strictEqual(g.freqText, "499 MHz")
  assert.strictEqual(M.gpuView({ gpu: { busy_pct: null, hz: 1, max_hz: 2 } }).busyKnown, false)
  const t = M.thermalRows(phone)
  assert.strictEqual(t[0].name, "CPU")
  assert.strictEqual(t[0].level, "warn")
  const n = M.netRows(phone)
  assert.deepStrictEqual(n.map((r) => r.label), ["Mobile", "Wi-Fi"])
  assert.strictEqual(n[1].down, "1.9 MB/s")
})

test("battery: discharge, charge and unknown flow", () => {
  const b = M.batteryView(phone)
  assert.strictEqual(b.capacityText, "66%")
  assert.strictEqual(b.flowText, "-412 mA  1.63 W")
  const c = M.batteryView({ battery: { capacity: 10, status: "Charging", current_ma: 900, power_w: 4.2, temp_c: 31, volt_v: 4.1 } })
  assert.strictEqual(c.flowText, "+900 mA  4.20 W")
  assert.strictEqual(c.level, "ok")
  assert.strictEqual(M.batteryView({ battery: { capacity: 10, status: "Discharging" } }).level, "crit")
  assert.strictEqual(M.batteryView({ battery: { capacity: 100, status: "Full", current_ma: 5 } }).flowText, "5 mA")
})

test("top apps by energy only when omamobile-battery has some", () => {
  assert.strictEqual(M.appRows(null), null)
  assert.strictEqual(M.appRows({ available: false }), null)
  assert.strictEqual(M.appRows({ available: true, apps: [] }), null)
  const rows = M.appRows(apps)
  assert.strictEqual(rows[0].label, "chromium")
  assert.strictEqual(rows[0].text, "41.2 mAh  38%")
})

test("processes: sorted by cpu or memory, kill needs a real pid", () => {
  const cpu = M.procRows(phone, "cpu", 3)
  assert.deepStrictEqual(cpu.map((r) => r.name), ["chromium", "quickshell", "t3"])
  const mem = M.procRows(phone, "mem", 2)
  assert.deepStrictEqual(mem.map((r) => r.name), ["quickshell", "chromium"])
  assert.strictEqual(M.procRows(phone, "cpu").length, 6)
  assert.strictEqual(M.procRows(phone, "cpu").find((r) => r.name === "Hyprland").killable, false)
  assert.deepStrictEqual(M.killArgv(1234, false), ["omamobile-sysmon", "kill", "1234"])
  assert.deepStrictEqual(M.killArgv("1234", true), ["omamobile-sysmon", "kill", "-9", "1234"])
  assert.strictEqual(M.killArgv(1, false), null)
  assert.strictEqual(M.killArgv("x; rm", false), null)
  assert.strictEqual(M.killPrompt({ name: "t3", pid: 7 }), "End t3 (7)?")
})

test("snapshot holds no process names", () => {
  const s = M.snapshot(true, phone)
  assert.ok(!/chromium|quickshell/.test(s))
  assert.strictEqual(JSON.parse(s).clusters, 3)
  assert.strictEqual(JSON.parse(M.snapshot(false, null)).sampled, false)
})

test("parseJson", () => {
  assert.strictEqual(M.parseJson("nope"), null)
  assert.strictEqual(M.parseJson(""), null)
  assert.strictEqual(M.parseJson('{"a":1}').a, 1)
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - " + name) } catch (e) { failed++; console.log("not ok - " + name + "\n  " + e.message) }
}
process.exit(failed ? 1 : 0)
