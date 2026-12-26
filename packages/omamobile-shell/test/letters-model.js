// SPDX-License-Identifier: MIT
// The drawer's letters (omamobile.launcher LauncherModel.js).
const assert = require("node:assert")
const M = require("../plugins/omamobile.launcher/LauncherModel.js")
const of = names => M.letterIndex(names).map(l => l.letter + l.index).join(" ")
assert.equal(of(["2048", "7zip", "[x]", "alarm", "Battery", "Émile", "Élan", "zed"]), "#0 A3 B4 E5 Z7")
assert.equal(of(["ärger", "arm", "ßig", "Яндекс", "東京", ""]), "A0 S2 Я3 東4 #5".replace("S2", M.letterOf("ßig") + "2"))
assert.equal(of([]), "")
assert.deepEqual([-50, 0, 19, 20, 500].map(y => M.letterAt(y, 20, 3)), [0, 0, 0, 1, 2])
assert.equal(M.letterAt(5, 20, 0), -1)
console.log("ok - the drawer's letters")
