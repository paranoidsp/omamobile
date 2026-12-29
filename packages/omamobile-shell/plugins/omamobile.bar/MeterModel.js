// SPDX-License-Identifier: MIT
// What Meter.qml reads, turned into the bar's few characters. Node-testable.

// The rules of omamobile-sysmon's battery_sample and net_counters.
var SKIP = /^(lo|tailscale|docker|veth|br-|virbr|rmnet_ipa|dummy|sit|ip6|bond)/
var KINDS = [[/^wl/, "wifi"], [/^(qmapmux|rmnet|wwan|ccmni)/, "cell"], [/^(eth|en)/, "eth"]]
var SHOW_BPS = 5000        // the speed appears from here,
var HIDE_AFTER = 3         // and goes after this many readings below it

function num(text) {
  var t = String(text === undefined || text === null ? "" : text).trim()
  return /^[+-]?\d+$/.test(t) ? parseInt(t, 10) : NaN
}

// Watts, + into the battery, - out of it; NaN when not known. On the cable the current's sign says which (sign:
// -1 where a driver has it the other way round); without a cable it can only go out.
function watts(ua, uv, plugged, sign) {
  var a = num(ua), v = num(uv)
  if (isNaN(a) || isNaN(v)) return NaN
  var w = Math.abs(a) * v / 1e12
  return plugged ? (a * (sign === -1 ? -1 : 1) < 0 ? -w : w) : -w
}

// At most 5 characters: -1.9W, +18W. A plain hyphen is easily missed at this size, so it is the minus sign.
function wattText(w) {
  if (typeof w !== "number" || isNaN(w)) return ""
  var a = Math.abs(w)
  if (a < 0.05) return "0W"
  return (w < 0 ? "\u2212" : "+") + (a < 9.95 ? a.toFixed(1) : String(Math.round(a))) + "W"
}
var WATT_WIDEST = "\u22128.8W"

// What the charger delivers, in watts; NaN without a reading or a cable. supply is the charger's folder. Qualcomm's
// PMIC chargers (pm8150b-charger on the OnePlus 7 and 7T) hand out a sense voltage as current_now, far too low and not a
// current (kernel: ADC channel usb_in_i_uv), so their figure is left out.
function chargerWatts(ua, uv, plugged, supply) {
  var a = num(ua), v = num(uv)
  if (/(^|\/)pmi?\d+[a-z]?-charger$/.test(String(supply || ""))) return NaN
  return !plugged || isNaN(a) || isNaN(v) || a <= 0 || v <= 0 ? NaN : a * v / 1e12
}

// The pull-down's line. The two numbers differ by what the phone itself uses.
function powerLine(w, charger) {
  if (typeof w !== "number" || isNaN(w)) return ""
  var a = Math.abs(w)
  return "Battery " + (a < 0.05 ? "0" : (w < 0 ? "\u2212" : "+") + a.toFixed(1)) + " W"
    + (typeof charger === "number" && !isNaN(charger) ? "  \u00b7  charger " + charger.toFixed(1) + " W" : "")
}

// {down, up} bytes since the interface came up. Mobile data can show as several layers of one link: the largest counts.
function counters(text) {
  var best = {}
  String(text || "").split("\n").slice(2).forEach(function(line) {
    var at = line.indexOf(":")
    if (at < 0) return
    var name = line.slice(0, at).trim(), f = line.slice(at + 1).trim().split(/\s+/)
    if (f.length < 9 || SKIP.test(name)) return
    var kind = KINDS.filter(function(k) { return k[0].test(name) })[0]
    if (!kind) return
    var down = Number(f[0]), up = Number(f[8]), b = best[kind[1]]
    if (!b || down + up > b.down + b.up) best[kind[1]] = { name: name, down: down, up: up }
  })
  return best
}

// Bytes per second between two readings; null when they don't belong together (first one, clock moved, dark in between)
function rates(before, after, ms) {
  if (!before || !after || !(ms >= 500 && ms <= 15000)) return null
  var out = { down: 0, up: 0 }
  Object.keys(after).forEach(function(k) {
    var a = after[k], b = before[k]
    if (!b || b.name !== a.name || a.down < b.down || a.up < b.up) return
    out.down += (a.down - b.down) * 1000 / ms
    out.up += (a.up - b.up) * 1000 / ms
  })
  return out
}

// At most 4 characters
function shortRate(bps) {
  if (bps < 999500) return Math.round(bps / 1000) + "k"
  return bps < 9950000 ? (bps / 1e6).toFixed(1) + "M" : Math.round(bps / 1e6) + "M"
}
function longRate(bps) {
  return bps < 1e6 ? Math.round(bps / 1000) + " kB/s" : (bps / 1e6).toFixed(1) + " MB/s"
}
var RATE_WIDEST = "\u2193888k"

// {shown, quiet}: on at once, off after HIDE_AFTER quiet readings, so it doesn't flicker
function showing(state, r) {
  if (!r) return { shown: false, quiet: 0 }
  if (Math.max(r.down, r.up) >= SHOW_BPS) return { shown: true, quiet: 0 }
  var quiet = state.quiet + 1
  return { shown: state.shown && quiet < HIDE_AFTER, quiet: quiet }
}

// The lines of Meter.qml's one look for the paths: "battery DIR", "charger DIR", "panel FILE", "sign -1"
function paths(text) {
  var out = { battery: "", charger: "", panel: "", sign: 1 }
  String(text || "").split("\n").forEach(function(l) {
    var at = l.indexOf(" "), key = l.slice(0, at), value = l.slice(at + 1).trim()
    if (key === "sign") out.sign = value === "-1" ? -1 : 1
    else if (at > 0 && out[key] === "") out[key] = value
  })
  return out
}

if (typeof module !== "undefined") {
  module.exports = { num: num, watts: watts, wattText: wattText, chargerWatts: chargerWatts, powerLine: powerLine, counters: counters,
    rates: rates, shortRate: shortRate, longRate: longRate, showing: showing, paths: paths, WATT_WIDEST: WATT_WIDEST, RATE_WIDEST: RATE_WIDEST }
}
