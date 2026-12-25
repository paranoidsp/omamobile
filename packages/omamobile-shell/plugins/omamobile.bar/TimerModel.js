// SPDX-License-Identifier: MIT
// The timer: one alarm of mobile-os with the id "timer", which rings and wakes
// the phone as every alarm does. Its file is the only state; the tile, the page
// and the status bar's chip read it. Pure functions, tested by
// test/timer-model.js. The bar has the same file (a test compares them).

var ID = "timer"
var FILE = "/.config/mobile-os/alarms/timer.alarm"
var PRESETS = [1, 3, 5, 10, 15, 20, 30, 45, 60]
var MAX_MS = 24 * 3600 * 1000

// When the timer in this alarm file ends, in ms since the epoch; 0 for none.
function endOf(text) {
  var lines = String(text || "").split("\n"), end = 0
  for (var i = 0; i < lines.length; i++) {
    if (/^\s*enabled\s*=\s*no\s*$/.test(lines[i])) return 0
    var m = /^\s*calendar\s*=\s*(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\s*$/.exec(lines[i])
    if (m) end = new Date(+m[1], m[2] - 1, +m[3], +m[4], +m[5], +m[6]).getTime()
  }
  return end
}

// "4:59", "1:04:59"; "" with no timer or once it is over.
function left(endMs, nowMs) {
  var t = Math.ceil((Number(endMs) - Number(nowMs)) / 1000)
  if (!(endMs > 0) || !(t > 0)) return ""
  var h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60
  function two(n) { return (n < 10 ? "0" : "") + n }
  return h > 0 ? h + ":" + two(m) + ":" + two(s) : m + ":" + two(s)
}

// The command for a timer of this many minutes, in place of a running one.
function start(minutes) {
  var s = Math.max(1, Math.min(MAX_MS / 1000, Math.round(Number(minutes) * 60) || 60))
  return ["mobile-os", "alarm", "add", "--id", ID, "+" + s + "s", "Timer"]
}

// A minute more on the running timer.
function more(endMs, nowMs) {
  return start((Math.max(0, endMs - nowMs) + 60000) / 60000)
}

function stop() { return ["mobile-os", "alarm", "rm", ID] }

// Stay awake with an end (tile-action.sh): the file has seconds since the epoch.
var AWAKE_FILE = "/omamobile/stay-awake-until"   // under XDG_STATE_HOME
var AWAKE_ON = "/.local/state/omarchy/indicators/stay-awake"
function awakeEnd(text) {
  var t = String(text || "").trim()
  return /^\d+$/.test(t) ? Number(t) * 1000 : 0
}

// In minutes, so that nothing has to count seconds: "28m", "1h 05m"; "" once it is over.
function minutesLeft(endMs, nowMs) {
  var m = Math.ceil((Number(endMs) - Number(nowMs)) / 60000)
  if (!(endMs > 0) || !(m > 0)) return ""
  return m < 60 ? m + "m" : Math.floor(m / 60) + "h " + (m % 60 < 10 ? "0" : "") + m % 60 + "m"
}

if (typeof module !== "undefined") {
  module.exports = { ID: ID, FILE: FILE, PRESETS: PRESETS, endOf: endOf, left: left, start: start, more: more, stop: stop,
    AWAKE_FILE: AWAKE_FILE, AWAKE_ON: AWAKE_ON, awakeEnd: awakeEnd, minutesLeft: minutesLeft }
}
