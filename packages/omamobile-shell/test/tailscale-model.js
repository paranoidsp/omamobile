// SPDX-License-Identifier: MIT
// The Tailscale tile's words and choices (TailscaleModel.js).
const assert = require("assert")
const M = require("../plugins/omamobile.quicksettings/TailscaleModel.js")
const of = (state, more) => M.parse(JSON.stringify(Object.assign({ state }, more)))

for (const bad of ["", "nonsense", "null", "[]", "{}"]) assert.strictEqual(M.parse(bad).state, "missing", bad)
const words = { missing: "Not installed", service: "Not running", off: "Off", connecting: "Connecting…", login: "Sign in", approval: "Approval", on: "On" }
for (const s in words) assert.strictEqual(M.status(of(s), ""), words[s])
assert.deepStrictEqual(Object.keys(words).filter((s) => M.switchedOn(of(s))), ["connecting", "on"])
assert.deepStrictEqual(Object.keys(words).filter((s) => !M.usable(of(s))), ["missing", "service"])
assert.strictEqual(M.status(of("on", { exit: "home" }), ""), "Through home")
assert.strictEqual(M.status(of("on"), "off"), "Turning off…")
assert.strictEqual(M.status(of("off"), "on"), "Connecting…")
// switched off: it says that the home computer can't reach the phone, at once
assert(/home computer.*can't reach this phone/.test(M.explain(of("off"), "")) && /can't reach this phone/.test(M.explain(of("on"), "off")))
// nothing here is a link
for (const s in words) assert(!/http/.test(M.explain(of(s), "")))

const exits = [{ name: "home", ip: "100.64.0.2", online: false, used: true }, { name: "tv", ip: "100.64.0.3", online: false, used: false }, { name: "pi", ip: "100.64.0.4", online: true, used: false }]
let c = M.exitChoices(of("on", { exit: "home", exits }))
assert.deepStrictEqual(c.map((x) => [x.id, x.selected, x.enabled]), [["none", false, true], ["100.64.0.2", true, true], ["100.64.0.3", false, false], ["100.64.0.4", false, true]])
c = M.exitChoices(of("on", { exit: "", exits: [] }))
assert.deepStrictEqual(c.map((x) => [x.id, x.selected]), [["none", true]])
// the exit node is gone from the list: None is not shown as chosen
assert.strictEqual(M.exitChoices(of("on", { exit: "unknown", exits: [] }))[0].selected, false)
// its own notices only: all of them once it is on, all but the newest while it is off
const n = (key, app, summary) => ({ key, app, summary })
const shade = [n("4", "Signal", "Tailscale is off"), n("3", "Tailscale", "Tailscale is off"), n("2", "Tailscale", "Update"), n("1", "Tailscale", "Tailscale is off")]
assert.deepStrictEqual(M.oldNotices(shade, "off").map((e) => e.key), ["1"])
assert.deepStrictEqual(M.oldNotices(shade, "on").map((e) => e.key), ["3", "1"])
console.log("ok - Tailscale tile: words, switch and exit choices")
