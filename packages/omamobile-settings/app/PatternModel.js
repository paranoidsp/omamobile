.pragma library

// The lock's swipe pattern (omamobile 0053): the grid's geometry, a stroke
// turned into dots, and the verifier's answers turned into words. No QML
// here, so it runs under node in the tests.
//
// Dots are numbered by position, as the PIN pad's digits are:
//   1 2 3
//   4 5 6
//   7 8 9
// A pattern is the dots in the order they were drawn, as digits.

var MIN_DOTS = 4

// The dot under a point, or 0. The grid is `size` square; a dot is hit
// within `hit` (a fraction of a cell) of its centre, so a stroke that
// cuts a corner between two dots takes neither.
function dotAt(x, y, size, hit) {
  if (!(size > 0)) return 0
  var cell = size / 3
  var col = Math.floor(x / cell)
  var row = Math.floor(y / cell)
  if (col < 0 || col > 2 || row < 0 || row > 2) return 0
  var cx = (col + 0.5) * cell
  var cy = (row + 0.5) * cell
  var r = cell * (hit > 0 ? hit : 0.38)
  var dx = x - cx
  var dy = y - cy
  return dx * dx + dy * dy <= r * r ? row * 3 + col + 1 : 0
}

// The dot halfway between two dots in a line (1 and 3 -> 2, 1 and 9 -> 5),
// or 0 when there is none (neighbours, a knight's move).
function between(a, b) {
  var ra = Math.floor((a - 1) / 3), ca = (a - 1) % 3
  var rb = Math.floor((b - 1) / 3), cb = (b - 1) % 3
  if ((ra + rb) % 2 !== 0 || (ca + cb) % 2 !== 0) return 0
  var m = ((ra + rb) / 2) * 3 + (ca + cb) / 2 + 1
  return m === a || m === b ? 0 : m
}

// The stroke reaching dot `d`: a new sequence (the old one is left as it
// is). A dot is taken once; passing straight over an untaken dot takes it
// too, as Android does, so 1 then 3 is 1 2 3.
function extend(seq, d) {
  if (!(d >= 1 && d <= 9) || seq.indexOf(d) >= 0) return seq
  var out = seq.slice()
  if (out.length > 0) {
    var m = between(out[out.length - 1], d)
    if (m && out.indexOf(m) < 0) out.push(m)
  }
  out.push(d)
  return out
}

function digits(seq) {
  return seq.join("")
}

function longEnough(seq) {
  return seq.length >= MIN_DOTS
}

// `omamobile-pattern state`'s one line: ready, unset, wait <s>,
// password <reason>. Anything else reads as unset, and the lock shows
// the password: a broken pattern setup never locks the owner out.
function parseState(text) {
  var w = String(text || "").trim().split(/\s+/)
  if (w[0] === "ready" && w.length === 1) return { state: "ready", wait: 0, reason: "" }
  if (w[0] === "wait" && w.length === 2 && /^[0-9]+$/.test(w[1])) {
    var s = parseInt(w[1], 10)
    return s > 0 ? { state: "wait", wait: s, reason: "" } : { state: "ready", wait: 0, reason: "" }
  }
  if (w[0] === "password" && w.length === 2 && /^[a-z]+$/.test(w[1])) return { state: "password", wait: 0, reason: w[1] }
  return { state: "unset", wait: 0, reason: "" }
}

// Whether the lock offers the pattern: set, and not waiting on the password.
function offered(state) {
  return state === "ready" || state === "wait"
}

function waitText(seconds) {
  if (seconds >= 120) return "Try again in " + Math.ceil(seconds / 60) + " min"
  return "Try again in " + seconds + " s"
}

// Why the password is asked for instead of the pattern; "" when it isn't.
function reasonText(state, reason) {
  if (state !== "password") return ""
  switch (reason) {
  case "boot": return "Enter your password once after a restart, then the pattern unlocks"
  case "timeout": return "Enter your password: it's needed every 72 hours"
  case "lockout": return "Too many wrong patterns. Enter your password"
  case "remote": return "Locked remotely. Enter your password"
  default: return "Enter your password"
  }
}

// The line in the field over the grid.
function promptText(state, wait, failure, checking) {
  if (checking) return "Checking…"
  if (state === "wait" && wait > 0) return waitText(wait)
  if (failure) return failure
  return "Draw your pattern"
}

// The words after a stroke that didn't unlock. A wait or the password
// that follows says so itself (promptText, reasonText).
function failureText(tooShort) {
  return tooShort ? "Connect at least " + MIN_DOTS + " dots" : "Wrong pattern"
}

// Whether a "Wrong pattern" line still belongs on the lock. It belongs to the
// attempt that made it: a dark screen ends that attempt (the next wake
// starts clean, as on a phone), and so does any state but ready (a wait
// shows its countdown, then a clean grid; unset or password has no grid).
function keepFailure(state, dark) {
  return !dark && state === "ready"
}

// The dev hook's argument: the digits of a pattern, nothing else.
function validDigits(s) {
  s = String(s || "")
  if (!/^[1-9]{4,9}$/.test(s)) return false
  for (var i = 0; i < s.length; i++) if (s.indexOf(s[i]) !== i) return false
  return true
}
