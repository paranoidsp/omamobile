// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.keyboard/KeyboardModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.keyboard/KeyboardModel.js"))

const tests = []
const test = (name, fn) => tests.push([name, fn])

// What Keyboard.qml does, step by step, with squeekboard's answers.
function plugin() {
  const p = { shownByHand: false, oskOpen: false, home: false, calls: [] }
  p.check = () => { if (M.shouldHide(p.shownByHand, p.oskOpen, p.home)) p.setVisible(false) }
  p.setVisible = (v) => { p.shownByHand = v; p.calls.push(v) }
  p.report = (v) => { p.oskOpen = v; p.check() }
  p.goHome = (h) => {
    if (M.hideAsHomeComesUp(p.home, h, p.oskOpen)) p.setVisible(false)
    p.home = h
    p.check()
  }
  return p
}

test("the home screen is a focused workspace with no windows", () => {
  assert.strictEqual(M.homeOnScreen({ toplevels: { values: [] } }), true)
  assert.strictEqual(M.homeOnScreen({ toplevels: { values: [{}] } }), false)
  assert.strictEqual(M.homeOnScreen(null), false)
  assert.strictEqual(M.homeOnScreen({}), false)
})

test("a keyboard shown by hand over an app is put away when going home", () => {
  const p = plugin()
  p.setVisible(true)          // the pill's double tap
  p.report(true)              // squeekboard: visible
  p.goHome(true)
  assert.deepStrictEqual(p.calls, [true, false])
})

test("the order doesn't matter: shown by hand just after home came up", () => {
  const p = plugin()
  p.goHome(true)
  p.setVisible(true)          // a late second double tap of the swipe
  p.report(true)
  assert.deepStrictEqual(p.calls, [true, false])
})

test("a keyboard up for a text field is put away too as the home screen comes up", () => {
  const p = plugin()
  p.report(true)              // a field took focus, and its application keeps it
  p.goHome(true)
  assert.deepStrictEqual(p.calls, [false])
})

test("one that comes up on the home screen, for the drawer's search field, stays", () => {
  const p = plugin()
  p.goHome(true)
  p.report(true)
  assert.deepStrictEqual(p.calls, [])
  p.goHome(true)              // still home: nothing came up
  assert.deepStrictEqual(p.calls, [])
})

test("the home screen coming up is the moment: not staying home, not leaving it", () => {
  assert.strictEqual(M.hideAsHomeComesUp(false, true, true), true)
  assert.strictEqual(M.hideAsHomeComesUp(true, true, true), false)
  assert.strictEqual(M.hideAsHomeComesUp(true, false, true), false)
  assert.strictEqual(M.hideAsHomeComesUp(false, true, false), false)
})

test("back in the window it was put away for, it comes up again; not in another", () => {
  const w = {}, other = {}
  assert.strictEqual(M.showAgain(w, w, false), true)
  assert.strictEqual(M.showAgain(w, other, false), false)
  assert.strictEqual(M.showAgain(null, w, false), false)
  assert.strictEqual(M.showAgain(w, w, true), false)
})

test("hiding ends 'shown by hand': a later automatic keyboard on home stays", () => {
  const p = plugin()
  p.setVisible(true); p.report(true)
  p.setVisible(false); p.report(false)   // the hide key
  p.goHome(true)
  p.report(true)              // the drawer's search field
  assert.deepStrictEqual(p.calls, [true, false])
})

test("shown by hand and gone on its own (the input method changed): it comes up again, in the app only, not without end", () => {
  assert.strictEqual(M.holds(true, false, false, [], 1000), true)
  assert.strictEqual(M.holds(false, false, false, [], 1000), false, "put away by hand, or a text field's")
  assert.strictEqual(M.holds(true, true, false, [], 1000), false, "it is up")
  assert.strictEqual(M.holds(true, false, true, [], 1000), false, "home")
  const often = [1000, 1100, 1200, 1300]
  assert.strictEqual(often.length, M.HOLD_TRIES)
  assert.strictEqual(M.holds(true, false, false, often, 1400), false, "something else insists")
  assert.strictEqual(M.holds(true, false, false, often, 1300 + M.HOLD_WITHIN_MS), true, "a while later is another matter")
})

test("another app in front ends it; the same app's dialog doesn't", () => {
  const a = { appId: "chromium" }, b = { appId: "chromium" }, c = { appId: "foot" }
  assert.strictEqual(M.leftApp(a, a), false)
  assert.strictEqual(M.leftApp(a, b), false)
  assert.strictEqual(M.leftApp(a, c), true)
  assert.strictEqual(M.leftApp(null, c), false)
  assert.strictEqual(M.leftApp({ appId: "" }, { appId: "" }), true, "nameless windows: each its own")
})

test("staying in an app keeps a keyboard shown by hand", () => {
  const p = plugin()
  p.setVisible(true); p.report(true)
  p.goHome(false)
  assert.deepStrictEqual(p.calls, [true])
})

test("the double tap: shows when down, hides when up", () => {
  const M = require(require("path").join(__dirname, "../plugins/omamobile.keyboard/KeyboardModel.js"))
  assert.strictEqual(M.toggleTarget(false, null, 1e9), true)
  assert.strictEqual(M.toggleTarget(true, null, 1e9), false, "a second double tap hides it")
  assert.strictEqual(M.toggleTarget(false, true, 300), false, "a second double tap before the show is reported still hides")
  assert.strictEqual(M.toggleTarget(true, false, 300), true, "and one before the hide is reported shows")
  assert.strictEqual(M.toggleTarget(true, true, M.TOGGLE_SETTLE_MS + 1), false, "later, the reported state decides")
  assert.strictEqual(M.toggleTarget(false, true, M.TOGGLE_SETTLE_MS + 1), true, "a keyboard that went away on its own shows again")
})

// The language sheet (the globe key), from omamobile-keyboard-languages list.
const listing = JSON.stringify({
  current: "de", configured: 2,
  sources: [{ kind: "xkb", name: "us", label: "English (US)" }, { kind: "xkb", name: "de", label: "German" }],
  available: [{ name: "fr", label: "French" }]
})

test("the sheet's rows: each language, the current one marked, others removable, then Add", () => {
  const rows = M.languageRows(M.parseListing(listing))
  assert.deepStrictEqual(rows.map(r => [r.kind, r.name, r.label, r.current, r.removable]), [
    ["language", "us", "English (US)", false, true],
    ["language", "de", "German", true, false],
    ["add", "", "Add a language", false, false],
  ])
  assert.deepStrictEqual(M.addRows(M.parseListing(listing)).map(r => [r.name, r.label, r.current]), [["fr", "French", false]])
})

test("one language still gets its row (the globe always opens the sheet), and it can't be removed", () => {
  const one = M.parseListing(JSON.stringify({ current: "us", configured: 0,
    sources: [{ kind: "xkb", name: "us", label: "English (US)" }], available: [] }))
  assert.deepStrictEqual(M.languageRows(one).map(r => [r.name, r.current, r.removable]), [["us", true, false]])
})

test("a broken listing shows nothing rather than stale rows", () => {
  for (const bad of ["", "not json", "null", "{}", '{"sources": 3}']) {
    assert.strictEqual(M.parseListing(bad), null, bad)
    assert.deepStrictEqual(M.languageRows(M.parseListing(bad)), [])
  }
  const odd = M.parseListing('{"current": "us", "sources": [{"name": "us"}, {"label": "no name"}, null]}')
  assert.deepStrictEqual(odd.sources, [{ name: "us", label: "us" }], "a missing label falls back to the name; a row without a name goes")
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - " + name) } catch (e) { failed++; console.log("not ok - " + name + "\n  " + e.message) }
}
process.exit(failed ? 1 : 0)
