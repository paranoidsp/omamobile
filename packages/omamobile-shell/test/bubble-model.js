// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.bubble/BubbleModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.bubble/BubbleModel.js"))

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("a tap runs the helper's toggle, a fixed argv (nothing captured)", () => {
  assert.deepStrictEqual(M.TOGGLE_ARGV, ["omamobile-bubble", "toggle"])
})

test("the bubble rests on the nearer side edge", () => {
  assert.strictEqual(M.edgeOf(10, 56, 450), "left")
  assert.strictEqual(M.edgeOf(300, 56, 450), "right")
  assert.strictEqual(M.xFor("left", 56, 450, 6), 6)
  assert.strictEqual(M.xFor("right", 56, 450, 6), 450 - 56 - 6)
})

test("its height is a fraction of the free area, so it stays above the keyboard", () => {
  const f = M.yFrac(500, 56, 956, 6)
  assert.ok(f > 0 && f < 1)
  assert.strictEqual(M.yFor(f, 56, 956, 6), 500)
  // The keyboard takes 300 pt: the bubble is still inside the smaller area.
  const y = M.yFor(1, 56, 656, 6)
  assert.ok(y + 56 <= 656 - 6)
  assert.strictEqual(M.yFrac(-50, 56, 956, 6), 0)
  assert.strictEqual(M.yFrac(5000, 56, 956, 6), 1)
  assert.strictEqual(M.yFor(0.5, 56, 40, 6), 6)
})

test("the saved place and the config read safely", () => {
  assert.deepStrictEqual(M.readPlace(""), { edge: "right", y: 0.62 })
  assert.deepStrictEqual(M.readPlace('{"edge":"left","y":0.2}'), { edge: "left", y: 0.2 })
  assert.deepStrictEqual(M.readPlace('{"edge":"top","y":7}'), { edge: "right", y: 0.62 })
  assert.strictEqual(M.readConfig("").enabled, true)
  assert.strictEqual(M.readConfig("{bad").enabled, true)
  assert.strictEqual(M.readConfig('{"enabled":false}').enabled, false)
})

test("a tap opens the voice popup unless bubble.json says tap: agent (bubble v2)", () => {
  assert.strictEqual(M.readConfig("").tap, "voice")
  assert.strictEqual(M.readConfig('{"tap":"agent"}').tap, "agent")
  assert.strictEqual(M.readConfig('{"tap":"rm -rf"}').tap, "voice")
})

test("the running dot follows the agent's window class", () => {
  assert.strictEqual(M.agentOpen([{ appId: "foot" }]), false)
  assert.strictEqual(M.agentOpen([{ appId: "foot" }, { appId: M.AGENT_APP_ID }]), true)
  assert.strictEqual(M.agentOpen(null), false)
})

test("dropping the bubble on the bottom X dismisses it; anywhere else it snaps", () => {
  // 540x960 area, 56 bubble, 6 margin: zone centre (270, 960-6-50), r 62
  const z = M.dismissZone(540, 960, 56, 6)
  assert.deepStrictEqual(z, { cx: 270, cy: 904, r: 62 })
  assert.strictEqual(M.overDismiss(242, 876, 56, 540, 960, 6), true)   // centred on the zone
  assert.strictEqual(M.overDismiss(242, 898, 56, 540, 960, 6), true)   // the lowest the bubble goes
  assert.strictEqual(M.overDismiss(484, 898, 56, 540, 960, 6), false)  // bottom right corner: snaps
  assert.strictEqual(M.overDismiss(6, 898, 56, 540, 960, 6), false)    // bottom left corner: snaps
  assert.strictEqual(M.overDismiss(242, 400, 56, 540, 960, 6), false)  // mid screen
  assert.strictEqual(M.overDismiss(242, 876, 56, 0, 0, 6), false)      // no area yet
})

test("left alone it tucks into the margin apps keep at the edge", () => {
  const w = M.tuckedWidth(20, 56)
  assert.strictEqual(w, 20)
  assert.strictEqual(M.restX("left", true, 56, w, 480, 6), 0)
  assert.strictEqual(M.restX("right", true, 56, w, 480, 6), 460)
  assert.strictEqual(M.restX("left", false, 56, w, 480, 6), 6)
  assert.strictEqual(M.restX("right", false, 56, w, 480, 6), 418)
  assert.strictEqual(M.readConfig("").tuck, true)
  assert.strictEqual(M.readConfig('{"tuck":false}').tuck, false)
  assert.strictEqual(M.readConfig('{"tuck":"no"}').tuck, true)
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - " + name) } catch (e) { failed++; console.log("not ok - " + name + "\n  " + e.message) }
}
process.exit(failed ? 1 : 0)
