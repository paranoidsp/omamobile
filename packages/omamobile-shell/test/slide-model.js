// SPDX-License-Identifier: MIT
// How far and how fast a swipe on the home pill counts (LauncherModel.js).
const m = require("../plugins/omamobile.launcher/LauncherModel.js"), a = require("assert")
const slides = [
  [30, 0, 700, 480, 1, "a flick to the right"], [-30, 0, -700, 480, -1, "a flick to the left"],
  [300, 0, -700, 480, 0, "far, then flicked back"], [120, 0, 0, 480, 0, "slow and short"],
  [200, 0, 0, 480, 1, "slow, past two fifths"], [60, 80, 900, 480, 0, "slanted"],
  [48, 0, 0, 0, 1, "on the dock"], [47, 0, 0, 0, 0, "on the dock, short"]]
for (const [x, y, v, w, want, what] of slides) a.strictEqual(m.slideStep(x, y, v, w), want, what)
const ways = [[-300, 200, false, "back down"], [-30, -600, true, "a short flick"], [-30, -400, false, "short and slow"],
  [-60, -100, true, "slow, far enough"], [-60, 0, true, "far enough, stopped"], [-20, -900, false, "hardly moved"]]
for (const [y, v, want, what] of ways) a.strictEqual(m.goesHome(y, v), want, what)
console.log("ok - " + (slides.length + ways.length) + " swipes on the pill")
