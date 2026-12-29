// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.bar/MeterModel.js. Run by test/all.
"use strict"
const assert = require("assert")
const M = require(require("path").join(__dirname, "../plugins/omamobile.bar/MeterModel.js"))

// the sign: without a cable always out, whatever the driver's sign; on it, the current says
assert.strictEqual(M.wattText(M.watts("500000", "3800000", false, 1)), "\u22121.9W")
assert.strictEqual(M.wattText(M.watts("-500000", "3800000", false, 1)), "\u22121.9W")
assert.strictEqual(M.wattText(M.watts("1900000", "4000000\n", true, 1)), "+7.6W")
assert.strictEqual(M.wattText(M.watts("-250000", "4000000", true, 1)), "\u22121.0W", "on a weak charger the battery still empties")
assert.strictEqual(M.wattText(M.watts("-1900000", "4000000", true, -1)), "+7.6W", "a driver with the other sign")
assert.strictEqual(M.wattText(M.watts("1000", "4000000", true, 1)), "0W")
assert.strictEqual(M.wattText(M.watts("", "4000000", true, 1)), "", "no reading, nothing shown")
assert.strictEqual(M.wattText(M.watts("4500000", "4000000", true, 1)), "+18W")
for (const w of [-0.06, 9.94, -9.94, 9.96, -99]) assert.ok(M.wattText(w).length <= M.WATT_WIDEST.length, String(w))

assert.ok(isNaN(M.chargerWatts("900000", "5000000", false)))
assert.ok(isNaN(M.chargerWatts("", "5000000", true)))
assert.strictEqual(M.powerLine(7.4, M.chargerWatts("1800000", "5000000", true)), "Battery +7.4 W  \u00b7  charger 9.0 W")
// the OnePlus charger's "current" is a voltage (#69): no figure from it
assert.ok(isNaN(M.chargerWatts("98000", "5000000", true, "/sys/class/power_supply/pm8150b-charger")))
assert.ok(isNaN(M.chargerWatts("98000", "5000000", true, "/sys/class/power_supply/pmi8998-charger")))
assert.strictEqual(M.chargerWatts("1800000", "5000000", true, "/sys/class/power_supply/max77759-charger"), 9)
assert.strictEqual(M.powerLine(-1.94, NaN), "Battery \u22121.9 W")
assert.strictEqual(M.powerLine(0, NaN), "Battery 0 W")
assert.strictEqual(M.powerLine(NaN, NaN), "")

const dev = (rows) => "Inter-| Receive\n face |bytes\n" + rows.map((r) => r[0] + ": " + r[1] + " 1 0 0 0 0 0 0 " + r[2] + " 1 0 0 0 0 0 0").join("\n") + "\n"
const a = M.counters(dev([["lo", 9e9, 9e9], ["wlan0", 1000, 500], ["tailscale0", 5e6, 5e6], ["rmnet_ipa0", 7e6, 1], ["wwan0", 10, 10], ["qmapmux0.0", 4000, 100]]))
assert.deepStrictEqual(a, { wifi: { name: "wlan0", down: 1000, up: 500 }, cell: { name: "qmapmux0.0", down: 4000, up: 100 } })
const b = M.counters(dev([["wlan0", 2501000, 25500], ["qmapmux0.0", 4000, 100]]))
assert.deepStrictEqual(M.rates(a, b, 2500), { down: 1000000, up: 10000 })
assert.strictEqual(M.rates(null, b, 2500), null)
assert.strictEqual(M.rates(a, b, -3), null, "the clock moved")
assert.strictEqual(M.rates(a, b, 600000), null, "dark in between")
assert.deepStrictEqual(M.rates(b, a, 2500), { down: 0, up: 0 }, "a restarted interface")

assert.strictEqual(M.shortRate(850400), "850k")
assert.strictEqual(M.shortRate(999600), "1.0M")
assert.strictEqual(M.shortRate(9960000), "10M")
for (const r of [0, 4999, 999499, 999500, 9949999, 9950000, 99e6]) assert.ok(("\u2193" + M.shortRate(r)).length <= M.RATE_WIDEST.length, String(r))

let s = { shown: false, quiet: 0 }
const step = (down) => (s = M.showing(s, { down: down, up: 0 })).shown
assert.deepStrictEqual([4000, 6000, 10, 10, 10, 10, 6000].map(step), [false, true, true, true, false, false, true])
assert.strictEqual(M.showing(s, null).shown, false)

assert.deepStrictEqual(M.paths("battery /b\ncharger /c\ncharger /d\npanel /p\nsign -1\n"), { battery: "/b", charger: "/c", panel: "/p", sign: -1 })
assert.deepStrictEqual(M.paths(""), { battery: "", charger: "", panel: "", sign: 1 })
console.log("ok - meter model: battery power and network speed")
