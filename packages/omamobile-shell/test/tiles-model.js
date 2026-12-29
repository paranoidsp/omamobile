// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.quicksettings/TilesModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.quicksettings/TilesModel.js"))

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("the catalog has unique ids and every default is in it", () => {
  const ids = M.CATALOG.map((t) => t.id)
  assert.strictEqual(new Set(ids).size, ids.length)
  for (const id of M.DEFAULT_LAYOUT) assert.ok(M.known(id), id)
  assert.strictEqual(new Set(M.DEFAULT_LAYOUT).size, M.DEFAULT_LAYOUT.length)
})

test("the sheet has a backend for every catalog tile", () => {
  const qml = fs.readFileSync(path.join(__dirname, "../plugins/omamobile.quicksettings/QuickSettings.qml"), "utf8")
  const block = qml.slice(qml.indexOf("readonly property var backends:"), qml.indexOf("})", qml.indexOf("readonly property var backends:")))
  for (const { id } of M.CATALOG) assert.ok(block.includes(`"${id}":`), `backend for ${id}`)
})

test("the default keeps the old ten tiles and leads with the most used", () => {
  for (const id of ["wifi", "bluetooth", "mobile-data", "rotation-lock", "torch", "dnd", "location", "nfc", "fingerprint", "keyboard"])
    assert.ok(M.DEFAULT_LAYOUT.includes(id), id)
  assert.deepStrictEqual(M.quickRow(M.defaults()), ["wifi", "bluetooth", "dnd", "keyboard"])
})

test("Clipboard and Dictation close the default's second page", () => {
  assert.deepStrictEqual(M.pages(M.defaults())[0],
    ["wifi", "bluetooth", "dnd", "keyboard", "torch", "mobile-data", "rotation-lock", "airplane"])
  assert.deepStrictEqual(M.DEFAULT_LAYOUT.slice(-2), ["clipboard", "dictation"])
  assert.strictEqual(M.pages(M.defaults()).length, 2)
  assert.strictEqual(M.label("clipboard"), "Clipboard")
  assert.strictEqual(M.label("dictation"), "Dictation")
})

test("pickTorch finds white:torch, a torch LED, or the flash LEDs", () => {
  const list = (...rows) => rows.join("\n")
  assert.deepStrictEqual(M.pickTorch(list("white:torch,leds,0,0%,255", "white:flash-0,leds,0,0%,255")),
    { devices: ["white:torch"], on: false })
  assert.deepStrictEqual(M.pickTorch(list("led:torch_0,leds,3,1%,200", "red:status,leds,0,0%,255")),
    { devices: ["led:torch_0"], on: true })
  assert.deepStrictEqual(M.pickTorch(list("white:flash-0,leds,0,0%,500", "yellow:flash-1,leds,0,0%,500", "rgb:status,leds,0,0%,255")),
    { devices: ["white:flash-0", "yellow:flash-1"], on: false })
  assert.deepStrictEqual(M.pickTorch(list("rgb:status,leds,0,0%,255", "backlight,backlight,80,50%,160")), { devices: [], on: false })
  assert.deepStrictEqual(M.pickTorch(""), { devices: [], on: false })
})

test("dataOffStatus: a modem problem shows instead of Off", () => {
  assert.strictEqual(M.dataOffStatus("No SIM"), "No SIM")
  assert.strictEqual(M.dataOffStatus("Modem failed"), "Modem failed")
  assert.strictEqual(M.dataOffStatus("IND airtel LTE"), "Off")
  assert.strictEqual(M.dataOffStatus(undefined), "Off")
})

test("stayAwakeStatus: off, on until switched off, on until a time", () => {
  const now = new Date(2026, 11, 19, 19, 0, 0)
  assert.strictEqual(M.stayAwakeStatus(false, 0, now), "Off")
  assert.strictEqual(M.stayAwakeStatus(true, 0, now), "Screen stays on")
  assert.strictEqual(M.stayAwakeStatus(true, now.getTime() / 1000 - 5, now), "Screen stays on")
  assert.strictEqual(M.stayAwakeStatus(true, new Date(2026, 11, 19, 19, 30, 0).getTime() / 1000, now), "On · until 19:30")
  assert.strictEqual(M.stayAwakeStatus(true, new Date(2026, 11, 19, 21, 5, 0).getTime() / 1000, now), "On · until 21:05")
})

test("defaults() is a copy", () => {
  const list = M.defaults()
  list.push("hotspot")
  assert.ok(!M.DEFAULT_LAYOUT.includes("hotspot"))
})

test("sanitize drops unknown ids, non-strings and duplicates, keeping order", () => {
  assert.deepStrictEqual(M.sanitize(["torch", "bogus", 3, null, "wifi", "torch"]), ["torch", "wifi"])
  assert.deepStrictEqual(M.sanitize([]), [])
  assert.deepStrictEqual(M.sanitize("wifi"), M.DEFAULT_LAYOUT)
  assert.deepStrictEqual(M.sanitize(null), M.DEFAULT_LAYOUT)
})

test("parseConfig falls back to the default on anything unreadable", () => {
  assert.deepStrictEqual(M.parseConfig(""), M.DEFAULT_LAYOUT)
  assert.deepStrictEqual(M.parseConfig("{"), M.DEFAULT_LAYOUT)
  assert.deepStrictEqual(M.parseConfig("[]"), M.DEFAULT_LAYOUT)
  assert.deepStrictEqual(M.parseConfig('{"tiles": "wifi"}'), M.DEFAULT_LAYOUT)
  assert.deepStrictEqual(M.parseConfig('{"version": 2, "tiles": ["mic", "nope", "wifi"]}'), ["mic", "wifi"])
  assert.deepStrictEqual(M.parseConfig('{"version": 1, "tiles": []}'), [])
})

test("a layout from before gets the Keyboard tile into the first row, once", () => {
  const old = tiles => M.parseConfig(JSON.stringify({ version: 1, tiles }))
  assert.deepStrictEqual(old(["wifi", "bluetooth", "dnd", "torch", "nfc", "keyboard", "mic"]), ["wifi", "bluetooth", "dnd", "keyboard", "torch", "nfc", "mic"])
  assert.deepStrictEqual(old(["wifi", "bluetooth", "dnd", "torch", "nfc"]), ["wifi", "bluetooth", "dnd", "keyboard", "torch", "nfc"])
  assert.deepStrictEqual(old(["wifi"]), ["wifi", "keyboard"])
  assert.deepStrictEqual(old(["keyboard", "wifi", "dnd", "torch", "nfc"]), ["keyboard", "wifi", "dnd", "torch", "nfc"], "in the row already: untouched")
  assert.deepStrictEqual(old([]), [])
  // Removed or moved by hand afterwards: it stays so
  assert.deepStrictEqual(M.parseConfig(M.serialize(M.remove(old(["wifi", "nfc"]), "keyboard"))), ["wifi", "nfc"])
  assert.deepStrictEqual(M.parseConfig(M.serialize(["wifi", "bluetooth", "dnd", "torch", "keyboard"])), ["wifi", "bluetooth", "dnd", "torch", "keyboard"])
  assert.ok(M.quickRow(M.defaults()).includes("keyboard"))
})

test("serialize round-trips through parseConfig", () => {
  const text = M.serialize(["hotspot", "wifi", "bogus"])
  assert.ok(text.endsWith("\n"))
  assert.deepStrictEqual(JSON.parse(text), { version: 2, tiles: ["hotspot", "wifi"] })
  assert.deepStrictEqual(M.parseConfig(text), ["hotspot", "wifi"])
})

test("parseList takes JSON or space- and comma-separated ids", () => {
  assert.deepStrictEqual(M.parseList("wifi torch  dnd"), ["wifi", "torch", "dnd"])
  assert.deepStrictEqual(M.parseList("wifi,torch"), ["wifi", "torch"])
  assert.deepStrictEqual(M.parseList('["mic","x"]'), ["mic"])
  assert.deepStrictEqual(M.parseList("[]"), [])
  assert.strictEqual(M.parseList(""), null)
  assert.strictEqual(M.parseList("[nope"), null)
  assert.strictEqual(M.parseList("wifi; rm"), null)
})

test("available lists the hidden tiles in catalog order", () => {
  const spare = M.available(M.defaults())
  assert.deepStrictEqual(spare, ["hotspot", "tailscale", "sound", "stay-awake", "mic", "screenshot", "screen-record", "sysmon", "timer", "sleep-now", "sleep-power"].toSpliced(3, 0, "reading"))
  assert.deepStrictEqual(["off", "on", "offline", "unfinished", "none"].map(M.readingStatus), ["Off", "On", "On · airplane", "Tap to finish", "Not installed"])
  assert.strictEqual(M.available([]).length, M.CATALOG.length)
  assert.deepStrictEqual(M.available(M.CATALOG.map((t) => t.id)), [])
})

test("move reorders and clamps", () => {
  assert.deepStrictEqual(M.move(["wifi", "bluetooth", "dnd"], 0, 2), ["bluetooth", "dnd", "wifi"])
  assert.deepStrictEqual(M.move(["wifi", "bluetooth", "dnd"], 2, 0), ["dnd", "wifi", "bluetooth"])
  assert.deepStrictEqual(M.move(["wifi", "bluetooth", "dnd"], 1, 99), ["wifi", "dnd", "bluetooth"])
  assert.deepStrictEqual(M.move(["wifi", "bluetooth"], 5, 0), ["wifi", "bluetooth"])
})

test("add appends or inserts, once, known ids only", () => {
  assert.deepStrictEqual(M.add(["wifi"], "mic"), ["wifi", "mic"])
  assert.deepStrictEqual(M.add(["wifi", "dnd"], "mic", 1), ["wifi", "mic", "dnd"])
  assert.deepStrictEqual(M.add(["wifi"], "wifi"), ["wifi"])
  assert.deepStrictEqual(M.add(["wifi"], "bogus"), ["wifi"])
})

test("remove takes a tile out and leaves the rest in order", () => {
  assert.deepStrictEqual(M.remove(["wifi", "mic", "dnd"], "mic"), ["wifi", "dnd"])
  assert.deepStrictEqual(M.remove(["wifi"], "absent"), ["wifi"])
})

test("isDefault and sameLayout compare order too", () => {
  assert.ok(M.isDefault(M.defaults()))
  assert.ok(!M.isDefault(M.move(M.defaults(), 0, 1)))
  assert.ok(M.sameLayout(["a"], ["a"]))
  assert.ok(!M.sameLayout(["a", "b"], ["b", "a"]))
  assert.ok(!M.sameLayout(["a"], null))
})

test("pages split by eight and keep one empty page for an empty layout", () => {
  const all = M.CATALOG.map((t) => t.id)
  const pages = M.pages(all)
  assert.strictEqual(pages.length, Math.ceil(all.length / 8))
  assert.deepStrictEqual(pages[0], all.slice(0, 8))
  assert.deepStrictEqual([].concat(...pages), all)
  assert.deepStrictEqual(M.pages([]), [[]])
  assert.deepStrictEqual(M.pages(["wifi", "dnd", "mic"], 2), [["wifi", "dnd"], ["mic"]])
})

test("the Mobile data icon shows bars, crossed out only with no modem, data off or no network", () => {
  const S = require(path.join(__dirname, "../plugins/omamobile.bar/StatusModel.js"))
  const crossed = String.fromCodePoint(0xF0783)
  assert.strictEqual(M.dataIcon(false, false, "80"), crossed, "no modem")
  assert.strictEqual(M.dataIcon(true, false, "80"), crossed, "data off")
  assert.strictEqual(M.dataIcon(true, true, "-1"), crossed, "no network")
  assert.strictEqual(M.dataIcon(true, true, undefined), crossed, "an older probe without data_signal")
  assert.strictEqual(M.dataIcon(true, true, "junk"), crossed, "garbage")
  assert.strictEqual(M.dataIcon(true, true, "0"), String.fromCodePoint(0xF08BF), "registered, no reading: empty bars")
  // The same bars as the status bar's cellular icon, at every strength.
  for (let s = 0; s <= 100; s++) assert.strictEqual(M.dataIcon(true, true, String(s)), S.cellularIcon(s), `strength ${s}`)
  assert.strictEqual(M.dataIcon(true, true, "250"), S.cellularIcon(100), "capped")
  assert.notStrictEqual(M.dataIcon(true, true, "100"), crossed)
  const qml = fs.readFileSync(path.join(__dirname, "../plugins/omamobile.quicksettings/QuickSettings.qml"), "utf8")
  assert.ok(/icon: TilesModel\.dataIcon\(available, enabled, root\.probed\.data_signal\)/.test(qml), "the tile uses it")
})

test("parseProbe reads key=value lines and ignores the rest", () => {
  const values = M.parseProbe("airplane=off\nhotspot=on\n\ngarbage\nBAD=x\ntheme_name=tokyo-night\ndata_status=Op LTE\nairplane=on\n")
  assert.deepStrictEqual(values, { airplane: "on", hotspot: "on", theme_name: "tokyo-night", data_status: "Op LTE" })
  assert.deepStrictEqual(M.parseProbe(""), {})
})

test("Sound mode: a tile, its status words, and parseProbe reads the mode", () => {
  assert.ok(M.known("sound"))
  assert.deepStrictEqual([M.soundStatus("ring"), M.soundStatus("vibrate"), M.soundStatus("silent"), M.soundStatus("")],
                         ["Ring", "Vibrate", "Silent", "No sound profile"])
  assert.deepStrictEqual([[true, "off"], [true, "loud"], [true, "vibrate"], [true, undefined], [false, "off"]].map(a => M.dndStatus(...a)),
    ["On, no alarms", "On, alarms ring", "On, alarms vibrate", "On", "Off"])
  assert.strictEqual(M.parseProbe("sound=on\nsound_mode=silent\n").sound_mode, "silent")
})

test("status helpers", () => {
  assert.strictEqual(M.powerStatus("power-saver"), "On")
  assert.strictEqual(M.powerStatus("balanced"), "Off")
  assert.strictEqual(M.powerStatus("performance"), "Off · performance")
  assert.strictEqual(M.powerStatus("none"), "No power profiles")
  assert.strictEqual(M.themeName("catppuccin-latte"), "Catppuccin Latte")
  assert.strictEqual(M.themeName(""), "")
  assert.strictEqual(M.label("dnd"), "Do not disturb")
  assert.strictEqual(M.dictationStatus("on"), "Listening")
  assert.strictEqual(M.dictationStatus("busy"), "Transcribing…")
  assert.strictEqual(M.dictationStatus("off"), "Off")
  assert.strictEqual(M.dictationStatus("down"), "Not running")
  assert.strictEqual(M.dictationStatus("none"), "Not installed")
  assert.strictEqual(M.dictationStatus(undefined), "Not installed")
})

let failed = 0
for (const [name, fn] of tests) {
  try {
    fn()
    console.log(`ok - tiles model: ${name}`)
  } catch (error) {
    failed++
    console.log(`not ok - tiles model: ${name}\n  ${error.message}`)
  }
}
process.exit(failed ? 1 : 0)
