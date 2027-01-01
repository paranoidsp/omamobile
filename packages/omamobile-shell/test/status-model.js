// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.bar/StatusModel.js: the mobile network
// and the call chip. Run by test/all.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.bar/StatusModel.js"))
const cp = (c) => String.fromCodePoint(c)

assert.strictEqual(M.cellGlyph(null), "", "no watcher, no icon")
assert.strictEqual(M.cellGlyph(M.parseCell('{"modem":false,"state":"none"}')), "", "no modem, no icon")
const c = (o) => Object.assign({ modem: true, state: "registered", strength: -1, tech: "LTE", roaming: false }, o)
assert.strictEqual(M.cellGlyph(c({ state: "no-sim" })), cp(0xF0783))
assert.strictEqual(M.cellText(c({ state: "no-sim" })), "No SIM")
assert.strictEqual(M.cellText(c({ state: "locked" })), "SIM locked")
assert.strictEqual(M.cellGlyph(c({ state: "off" })), cp(0xF001D), "radio off is the airplane")
assert.strictEqual(M.cellGlyph(c({ state: "searching" })), cp(0xF08BF))
assert.strictEqual(M.cellText(c({ state: "searching" })), "")
assert.strictEqual(M.cellGlyph(c({})), cp(0xF08BF), "registered with no reading: empty bars, not off")
assert.strictEqual(M.cellGlyph(c({ strength: 90 })), cp(0xF08BE))
assert.strictEqual(M.cellText(c({})), "LTE")
assert.strictEqual(M.cellText(c({ roaming: true })), "LTE R")
assert.strictEqual(M.cellText(c({ tech: "", roaming: true })), "R")
assert.strictEqual(M.parseCell("nope"), null)
assert.strictEqual(M.cellGlyph(c({ state: "connected", strength: 90, data: false })), cp(0xF08BE), "mobile data off: the bars stay, for calls and texts")
assert.strictEqual(M.cellGlyph(c({ state: "connected", strength: 90, data: true })), cp(0xF08BE))
assert.strictEqual(M.cellGlyph(M.parseCell('{"modem":true,"state":"connected","strength":90,"tech":"LTE"}')), cp(0xF08BE), "a watcher without data: the bars")
assert.strictEqual(M.parseCell('{"modem":true,"state":"connected","data":false}').data, false)
assert.strictEqual(M.cellText(c({ state: "connected", data: false })), "", "mobile data off: no network type, as on Android")
assert.strictEqual(M.cellText(c({ data: false, roaming: true })), "", "mobile data off: no roaming mark either")
assert.strictEqual(M.cellText(c({ state: "connected", data: true, roaming: true })), "LTE R")
assert.strictEqual(M.cellText(c({ state: "no-sim", data: false })), "No SIM", "a missing SIM is still said")
console.log("ok - status model: the mobile network's icon and words")

const now = 1760000000000
const line = (calls) => JSON.stringify({ agent: true, calls: calls })
assert.strictEqual(M.callChip(line([]), now), "")
assert.strictEqual(M.callChip(line([{ id: "a", state: "ringing-in" }]), now), "", "a ringing call has the card, not the chip")
assert.strictEqual(M.callChip(line([{ id: "a", state: "active", answeredMs: now - 83000 }]), now), "1:23")
assert.strictEqual(M.callChip(line([{ id: "a", state: "dialing" }]), now), "Calling")
assert.strictEqual(M.callChip(line([{ id: "a", state: "held" }]), now), "On hold")
assert.strictEqual(M.callChip(JSON.stringify({ agent: false, calls: [{ id: "a", state: "active", answeredMs: 1 }] }), now), "")
assert.strictEqual(M.callChip("bad", now), null, "a bad line keeps the chip as it was")
assert.strictEqual(M.elapsed(3725000), "1:02:05")
console.log("ok - status model: the call chip")

assert.strictEqual(M.stampOf("1760000000123-4.json"), 1760000000123)
assert.strictEqual(M.stampOf("notes.json"), 0)
assert.strictEqual(M.parseStamp(" 1760000000000\n"), 1760000000000)
assert.strictEqual(M.parseStamp("junk"), 0)
assert.strictEqual(M.parseStamp(undefined), 0)
const files = ["1000-1.json", "2000-2.json", "3000-3.json", "3000-3.json.tmp"]
assert.strictEqual(M.unreadCount(files, 0), 3, "nothing seen yet: every history file")
assert.strictEqual(M.unreadCount(files, "2000"), 1, "only what arrived after the newest one the shade showed")
assert.strictEqual(M.unreadCount(files, 3000), 0)
assert.strictEqual(M.unreadCount([], 0), 0)
// A swipe in the shade forgets one history file: the count follows the
// directory, one fewer if that one was unread, the same if it was seen.
assert.strictEqual(M.unreadCount(files.filter((f) => f !== "3000-3.json"), "2000"), 0, "the unread one forgotten")
assert.strictEqual(M.unreadCount(files.filter((f) => f !== "1000-1.json"), "2000"), 1, "a seen one forgotten")
console.log("ok - status model: unread notifications")

// Omarchy 4.5: history.json, a JSON array of rows with `ts` in seconds (as
// 4.5.0-3's Store.closedEntry writes them); the shade's mark is the newest
// ts it showed, in milliseconds.
const hist45 = JSON.stringify([{ key: "n3", ts: 3, closed_ts: 9, closed_reason: "dismissed" },
                               { key: "n2", ts: 2.0004, closed_ts: 8, closed_reason: "expired" },
                               { key: "n1", ts: 1, closed_ts: 7, closed_reason: "dismissed" }]) + "\n"
assert.strictEqual(M.unreadStored(hist45, 0), 3, "nothing seen yet: every history row")
assert.strictEqual(M.unreadStored(hist45, "2000"), 1, "only what arrived after the newest one the shade showed")
assert.strictEqual(M.unreadStored(hist45, 3000), 0)
assert.strictEqual(M.unreadStored(JSON.stringify([{ ts: 1.9996 }]), 2000), 0, "rounded as the shade rounds")
assert.strictEqual(M.unreadStored("", 0), 0, "the empty file the service creates")
assert.strictEqual(M.unreadStored("[]\n", 0), 0)
assert.strictEqual(M.unreadStored("{\"ts\": 5}", 0), 0, "not an array")
assert.strictEqual(M.unreadStored(JSON.stringify({ length: 1, 0: { ts: 5 } }), 0), 0, "not an array, even one that looks like it")
assert.strictEqual(M.unreadStored("[{\"ts\": 5", 0), 0, "torn")
assert.strictEqual(M.unreadStored(JSON.stringify([null, 4, { ts: "x" }, { ts: -1 }, {}, { ts: 5 }]), 0), 1)
assert.strictEqual(M.unreadStored(undefined, 0), 0)
console.log("ok - status model: unread notifications on Omarchy 4.5")
// shell.json bar.batteryStyle and bar.statusIcons.
assert.strictEqual(M.batteryStyle(undefined), "icon-percent", "no config: icon and number, as before")
assert.strictEqual(M.batteryStyle({}), "icon-percent")
assert.strictEqual(M.batteryStyle({ showBatteryPercent: false }), "icon", "the older switch still counts")
assert.strictEqual(M.batteryStyle({ showBatteryPercent: true }), "icon-percent")
for (const s of ["icon", "percent", "icon-percent", "horizontal", "horizontal-percent", "ring"])
  assert.strictEqual(M.batteryStyle({ batteryStyle: s, showBatteryPercent: false }), s, "the style wins over the older switch")
assert.strictEqual(M.batteryStyle({ batteryStyle: "round" }), "icon-percent", "an unknown style is the default")
assert.strictEqual(M.batteryStyle({ batteryStyle: 3, showBatteryPercent: false }), "icon")
assert.strictEqual(M.iconShown(undefined, "bluetooth"), true)
assert.strictEqual(M.iconShown({ statusIcons: { bluetooth: false } }, "bluetooth"), false)
assert.strictEqual(M.iconShown({ statusIcons: { bluetooth: false } }, "wifi"), true)
assert.strictEqual(M.iconShown({ statusIcons: { wifi: "no" } }, "wifi"), true, "only false hides")
assert.strictEqual(M.iconShown({ statusIcons: null }, "cell"), true)
// Every charging glyph differs from the plain one at the same level (it
// carries the bolt), so the icon styles show it without a side bolt.
for (let p = 0; p <= 100; p += 5)
  assert.notStrictEqual(M.batteryIcon(p, true, false), M.batteryIcon(p, false, false), "charging glyph at " + p)
assert.strictEqual(M.boltGlyph(), cp(0xF140B))
assert.deepStrictEqual(M.ringLook({}), { number: true, bolt: true, emptiesClockwise: true })
assert.deepStrictEqual(M.ringLook({ ring: { number: false, bolt: false, direction: "fills" } }), { number: false, bolt: false, emptiesClockwise: false })
assert.deepStrictEqual(M.ringLook({ ring: 3 }), M.ringLook(undefined))
assert.strictEqual(M.batteryLow(10, false), true)
assert.strictEqual(M.batteryLow(10, true), false, "charging is never the low colour")
assert.strictEqual(M.batteryLow(11, false), false)
assert.strictEqual(M.batteryLow(-1, false), false, "no reading is not low")
assert.deepStrictEqual(M.parseCutout('{"left": 56}'), { left: 56 })
assert.deepStrictEqual(M.parseCutout('{"left": 40, "right": 30}'), { left: 40, right: 30 })
assert.deepStrictEqual(M.parseCutout('{"left": "56", "right": -4}'), {}, "only positive numbers")
assert.deepStrictEqual(M.parseCutout("not json"), {})
assert.deepStrictEqual(M.parseCutout(""), {}, "no device file")
console.log("ok - status model: battery styles, icon switches, the bolt, cutout insets")
assert.strictEqual(M.recChip(0, 5000), "")
assert.strictEqual(M.recChip(100, 165000), "1:05")
assert.strictEqual(M.recChip(100, 50000), "0:00", "clock behind the start")
console.log("ok - status model: screen recording chip")

const WIFI = 1, WIRED = 2
const awareUnmanaged = { type: WIFI, connected: false, nmManaged: false, name: "aware_nmi0" }
const p2pManaged = { type: WIFI, connected: false, nmManaged: true, name: "p2p-dev-wlan0" }
const wlan0 = { type: WIFI, connected: false, nmManaged: true, name: "wlan0" }
const wiredConn = { type: WIRED, connected: true, name: "eth0" }
assert.strictEqual(M.findDevice([wiredConn, awareUnmanaged, p2pManaged, wlan0], WIFI), wlan0)
assert.strictEqual(M.findDevice([awareUnmanaged], WIFI), awareUnmanaged)
console.log("ok - status model: managed primary Wi-Fi selection")

// Wi-Fi without internet: the service's word first, NetworkManager's overall answer without one
const NC = { None: 1, Portal: 2, Limited: 3 }
for (const [word, nm, want] of [["none", 4, "none"], ["portal", 4, "portal"], ["ok", 3, ""], ["", 4, ""], ["", 0, ""], ["", -1, ""], ["", 3, "none"], ["", 1, "none"], ["", 2, "portal"], ["junk", 4, ""]])
  assert.strictEqual(M.wifiTrouble(word, nm, NC), want, JSON.stringify([word, nm]))
for (const [s, plain, mark] of [[0, 0xF092F, 0xF092B], [30, 0xF091F, 0xF0920], [50, 0xF0922, 0xF0923], [70, 0xF0925, 0xF0926], [90, 0xF0928, 0xF0929]]) {
  assert.strictEqual(M.networkIcon("wifi", s, ""), cp(plain))
  assert.strictEqual(M.networkIcon("wifi", s, "none"), cp(mark))
}
assert.strictEqual(M.networkIcon("off", -1, "none"), "󰤭")
// steady bars: 5 points past a step, from any level to any other
for (let before = 0; before <= 4; before++)
  for (let s = 0; s <= 100; s++) {
    const l = M.wifiLevel(s, before), free = M.wifiLevel(s)
    assert.ok(l === free || (Math.abs(l - free) === 1 && Math.abs(s - 20 * Math.max(l, free)) <= 5), [before, s, l].join())
    assert.strictEqual(M.wifiLevel(s, l), l, "stays put")
  }
assert.deepStrictEqual([[45, 1], [46, 1], [35, 2], [34, 2], [100, 0], [0, 4]].map(a => M.wifiLevel(...a)), [1, 2, 2, 1, 4, 0])
console.log("ok - status model: Wi-Fi without internet, steady bars")

// The one sign for the connection (bar.connectionSign) and its card: every state of #261.
assert.deepStrictEqual([undefined, {}, { connectionSign: false }, { connectionSign: true }, { signs: "all", connectionSign: true }, { signs: "two", connectionSign: true }, { signs: "one" }, { signs: "x" }].map(M.signLayout),
  ["two", "two", "two", "one", "all", "two", "one", "two"], "two icons unless chosen, the older switch is one sign")
assert.deepStrictEqual([undefined, {}, { signsSize: 80 }, { signsSize: 50 }, { signsSize: 45 }, { signsSize: "x" }].map(M.signScale), [1, 1, 0.8, 0.5, 1, 1], "the size of all in one")
const cell = (state, strength, data, roaming) => ({ modem: true, state, strength: strength === undefined ? -1 : strength, tech: "LTE", data: data === true, roaming: roaming === true })
const sign = (kind, level, trouble, c, o) => M.connectionSign(Object.assign({ kind, level, trouble, cell: c }, o))
const pick = (s, keys) => keys.map(k => s[k])
const keys = ["top", "lit", "off", "warn", "tech", "beside", "bottom", "dots", "roaming"]
const is = (got, want, what) => assert.deepStrictEqual(pick(got, keys), want, what)
is(sign("wifi", 4, "", cell("registered", 95)), ["wifi", 3, false, false, "", "", "dots", 4, false], "both fine")
is(sign("wifi", 1, "", cell("registered", 10)), ["wifi", 1, false, false, "", "", "dots", 1, false], "both weak")
is(sign("wifi", 2, "", cell("registered", 30)), ["wifi", 2, false, false, "", "", "dots", 2, false], "both medium")
is(sign("wifi", 4, "", cell("searching")), ["wifi", 3, false, false, "", "", "cross", 0, false], "no mobile network while Wi-Fi is fine")
is(sign("wifi", 4, "", cell("searching"), { searching: true }), ["wifi", 3, false, false, "", "", "dots", 0, false], "a fresh search: faint dots, no cross")
is(sign("wifi", 4, "", cell("failed"), { searching: true }), ["wifi", 3, false, false, "", "", "cross", 0, false], "a fault is no search")
assert.deepStrictEqual([["", "searching"], ["none", "searching"], ["off", "searching"], ["locked", "searching"], ["registered", "searching"],
  ["connected", "searching"], ["searching", "searching"], ["off", "registered"]].map(a => M.freshSearch(...a)),
  [true, true, true, true, false, false, false, false], "a search is fresh after a start or airplane mode, not after a loss")
is(sign("wifi", 4, "", cell("failed")), ["wifi", 3, false, false, "", "", "cross", 0, false], "modem fault")
is(sign("wifi", 4, "none", cell("registered", 70)), ["wifi", 3, false, true, "", "", "dots", 3, false], "Wi-Fi without internet")
is(sign("wifi", 4, "portal", cell("registered", 70)), ["wifi", 3, false, true, "", "", "dots", 3, false], "login page")
is(sign("wifi", 4, "none", cell("connected", 70, true)), ["wifi", 3, false, true, "", "4G", "dots", 3, false], "mobile data carries for a dead Wi-Fi")
is(sign("wifi", 4, "", cell("connected", 70, true)), ["wifi", 3, false, false, "", "", "dots", 3, false], "data on beside a good Wi-Fi: no 4G")
is(sign("disconnected", -1, "", cell("connected", 70, true)), ["data", 0, false, false, "4G", "", "dots", 3, false], "mobile data carries")
is(sign("off", -1, "", cell("connected", 70, true, true)), ["data", 0, false, false, "4G", "", "dots", 3, true], "roaming on data")
is(sign("disconnected", -1, "", cell("registered", 70)), ["wifi", 0, true, false, "", "", "dots", 3, false], "no internet at all, calls work")
is(sign("off", -1, "", cell("registered", 70)), ["wifi", 0, true, false, "", "", "dots", 3, false], "Wi-Fi switched off")
is(sign("disconnected", -1, "", cell("searching")), ["wifi", 0, true, false, "", "", "cross", 0, false], "nothing")
is(sign("wifi", 4, "", cell("no-sim")), ["wifi", 3, false, false, "", "", "sim", 0, false], "no SIM")
is(sign("wifi", 4, "", cell("locked")), ["wifi", 3, false, false, "", "", "lock", 0, false], "SIM locked")
is(sign("off", -1, "", cell("off")), ["plane", 0, false, false, "", "", "", 0, false], "airplane mode")
is(sign("wifi", 4, "", cell("off")), ["wifi", 3, false, false, "", "", "plane", 0, false], "airplane mode with Wi-Fi")
is(sign("wifi", 4, "", cell("registered", 70, false, true)), ["wifi", 3, false, false, "", "", "dots", 3, true], "roaming")
is(sign("ethernet", -1, "", cell("registered", 70, true)), ["ethernet", 0, false, false, "", "", "dots", 3, false], "cable")
is(sign("wifi", 4, "", null), ["wifi", 3, false, false, "", "", "", 0, false], "no modem")
is(sign("wifi", 4, "", cell("registered", -1)), ["wifi", 3, false, false, "", "", "dots", 0, false], "no reading")
is(sign("wifi", 4, "", cell("registered", 70), { showCell: false }), ["wifi", 3, false, false, "", "", "", 0, false], "mobile sign hidden")
is(sign("wifi", 4, "", cell("registered", 70), { showWifi: false }), ["", 0, false, false, "", "", "dots", 3, false], "Wi-Fi sign hidden")

const card = (o) => M.connectionCard(Object.assign({ kind: "wifi", trouble: "", wifiEnabled: true, name: "Example", cell: cell("registered", 70) }, o))
assert.deepStrictEqual([card({}).wifiTitle, card({}).wifiStatus, card({}).mobileStatus, card({}).mobileSwitch, card({}).dataOn],
  ["Example", "Connected", "4G \u00b7 signal 3 of 4 \u00b7 data off", true, false])
assert.strictEqual(card({ trouble: "none" }).wifiStatus, "No internet")
assert.strictEqual(card({ trouble: "portal" }).wifiStatus, "Sign in needed")
assert.deepStrictEqual([card({ kind: "off", wifiEnabled: false }).wifiStatus, card({ kind: "off", wifiEnabled: false }).wifiOn], ["Off", false])
assert.strictEqual(card({ kind: "disconnected" }).wifiStatus, "Not connected")
assert.strictEqual(card({ kind: "ethernet" }).wifiStatus, "Network cable in use")
assert.deepStrictEqual([card({ cell: cell("no-sim") }).mobileStatus, card({ cell: cell("no-sim") }).mobileSwitch], ["No SIM", false])
assert.strictEqual(card({ cell: cell("searching") }).mobileStatus, "No network: no calls")
assert.strictEqual(card({ cell: cell("searching"), searching: true }).mobileStatus, "Searching\u2026")
// the two states that draw the same sign are told apart on the card
assert.notStrictEqual(card({ kind: "off", wifiEnabled: false }).wifiStatus, card({ kind: "disconnected" }).wifiStatus)
assert.strictEqual(card({ cell: cell("off") }).mobileStatus, "Airplane mode")
assert.strictEqual(card({ cell: cell("locked") }).mobileStatus, "SIM locked")
assert.strictEqual(card({ cell: cell("connected", 90, true, true) }).mobileStatus, "Roaming \u00b7 4G \u00b7 signal 4 of 4 \u00b7 data on")
assert.strictEqual(card({ cell: null }).mobile, false, "no modem: Wi-Fi alone")
console.log("ok - status model: one sign for the connection and its card")
