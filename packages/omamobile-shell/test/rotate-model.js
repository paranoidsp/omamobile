// SPDX-License-Identifier: MIT
const fs = require("fs"), path = require("path"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "../plugins/omamobile.rotate/RotateModel.js"), "utf8").replace(".pragma library", "")
const M = new Function(src + "; return { parse, place, argv }")()
assert.deepStrictEqual(M.parse('{"from":0,"to":1}'), { from: 0, to: 1 })
for (const bad of ["", "null", "{}", '{"from":0,"to":0}', '{"from":0,"to":2}', '{"from":0,"to":"1; x"}']) assert.strictEqual(M.parse(bad), null, bad)
// The person sees the button at the bottom right: where that corner of theirs
// lies in the picture, for each quarter turn.
const seen = (p, quarter) => {   // the picture's corner, turned by how the phone is held
  let [x, y] = [p.right ? 1 : -1, p.bottom ? 1 : -1]
  for (let i = 0; i < quarter; i++) [x, y] = [-y, x]   // a quarter clockwise, y down
  return [x, y]
}
for (const [from, to] of [[0, 1], [0, 3], [1, 0], [3, 0], [1, 3], [3, 1]]) {
  const q = (to - from + 4) % 4, p = M.place({ from, to })
  assert.deepStrictEqual(seen(p, q), [1, 1], from + " to " + to)
  assert.strictEqual((((p.angle + 90 * q) % 360) + 360) % 360, 0, "the sign is upright")
}
assert.deepStrictEqual(M.argv({ from: 0, to: 3 }), ["omamobile-autorotate", "turn", "3"])
console.log("ok - the turn button: offers, its corner, its sign")
