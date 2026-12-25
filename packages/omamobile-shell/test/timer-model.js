#!/usr/bin/env node
// SPDX-License-Identifier: MIT
// Node tests for TimerModel.js (quick settings and the bar carry the same file). Run by test/all.
const assert = require("node:assert"), fs = require("node:fs"), os = require("node:os"), path = require("node:path")
const { spawnSync } = require("node:child_process")
const files = ["quicksettings", "bar"].map((p) => path.join(__dirname, "../plugins/omamobile." + p, "TimerModel.js"))
assert.strictEqual(fs.readFileSync(files[0], "utf8"), fs.readFileSync(files[1], "utf8"), "both copies are the same")
const M = require(files[0])

const end = new Date(2026, 0, 5, 7, 30, 10).getTime()
assert.strictEqual(M.endOf("label=Timer\nrepeat=once\ncalendar=2026-01-05 07:30:10\n"), end)
assert.strictEqual(M.endOf("calendar=2026-01-05 07:30:10\nenabled=no\n"), 0, "turned off in Settings")
for (const bad of ["", null, "calendar=*-*-* 07:30:00", "calendar=soon"]) assert.strictEqual(M.endOf(bad), 0)
assert.strictEqual(M.left(end, end - 299000), "4:59")
assert.strictEqual(M.left(end, end - 298001), "4:59", "rounds up, so 0:00 never shows while it runs")
assert.strictEqual(M.left(end, end - 3899000), "1:04:59")
assert.strictEqual(M.left(end, end), "")
assert.strictEqual(M.left(0, 5), "")
assert.strictEqual(M.start(5)[5], "+300s")
assert.strictEqual(M.more(end, end - 30000)[5], "+90s")

// Stay awake's end, in whole minutes
assert.strictEqual(M.awakeEnd("1001800\n"), 1001800000)
for (const bad of ["", null, "soon", "-5"]) assert.strictEqual(M.awakeEnd(bad), 0)
assert.strictEqual(M.minutesLeft(end, end - 1800000), "30m")
assert.strictEqual(M.minutesLeft(end, end - 1000), "1m", "the last minute, not 0")
assert.strictEqual(M.minutesLeft(end, end - 3900000), "1h 05m")
assert.strictEqual(M.minutesLeft(end, end - 3600000), "1h 00m")
assert.strictEqual(M.minutesLeft(end, end), "")
assert.strictEqual(M.minutesLeft(0, 5), "")

// The real command, with a stand-in systemctl: the file it writes is what the chip reads.
const cli = path.join(__dirname, "../../omamobile-settings/bin/mobile-os")
if (fs.existsSync(cli)) {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "timer-"))
  try {
    fs.mkdirSync(path.join(home, "bin"))
    fs.writeFileSync(path.join(home, "bin/systemctl"), "#!/bin/sh\nexit 0\n", { mode: 0o755 })
    const env = { ...process.env, HOME: home, PATH: path.join(home, "bin") + ":" + process.env.PATH }
    delete env.MOBILE_OS_CONF; delete env.MOBILE_OS_STATE
    const run = (argv) => { const r = spawnSync("python3", ["-B", cli, ...argv.slice(1)], { env, encoding: "utf8" }); assert.strictEqual(r.status, 0, r.stderr) }
    const file = home + M.FILE, near = (min) => {
      const off = M.endOf(fs.readFileSync(file, "utf8")) - Date.now() - min * 60000
      assert.ok(Math.abs(off) < 5000, "ends in " + min + " min, off by " + off + " ms")
    }
    run(M.start(5)); near(5)
    run(M.more(M.endOf(fs.readFileSync(file, "utf8")), Date.now())); near(6)
    run(M.start(60)); near(60)
    assert.strictEqual(fs.readdirSync(path.dirname(file)).length, 1, "one timer, not three")
    run(M.stop()); assert.ok(!fs.existsSync(file))
  } finally { fs.rmSync(home, { recursive: true, force: true }) }
}
console.log("timer model ok")
