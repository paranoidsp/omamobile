// SPDX-License-Identifier: MIT
// The audio button's agent panel, pure parts (AgentPanel.qml). No QML here, so test/agent-model.js runs it under Node.

var APP_ID = "org.omamobile.agent"
var WINDOW_ARGV = ["foot", "--app-id=" + APP_ID, "--title=Agent", "omamobile-agent", "window"]
var START_ARGV = ["systemctl", "--user", "start", "--no-block", "omamobile-agent.service"]
var NOTHING_HEARD = "Didn't catch anything."
var DRAG = 48

function find(toplevels) {
  for (var i = 0; i < (toplevels || []).length; i++)
    if (toplevels[i] && toplevels[i].appId === APP_ID) return toplevels[i]
  return null
}

// The terminal's part of the overlay: about the lower half of what the bar and the keyboard leave free, never
// less than a few lines, never so much that the app under it is gone.
function termHeight(areaHeight, stripHeight) {
  var h = Math.round((Number(areaHeight) || 0) * 0.46)
  return Math.max(0, Math.min(Math.max(h, 220), Math.round((Number(areaHeight) || 0) - stripHeight - 40)))
}

// In Hyprland's coordinates; top: what the bar keeps free.
function place(top, areaWidth, areaHeight, stripHeight) {
  var h = termHeight(areaHeight, stripHeight)
  return { x: 0, y: Math.round(top + areaHeight - h), w: Math.round(areaWidth), h: h }
}

function win(address) { return 'window = "address:' + address + '"' }

// Hyprland's requests. Omarchy's own way to pop a window out is the same: float, size, pin.
function overlayRequests(address, r, floating, pinned) {
  var w = win(address), out = []
  if (!floating) {
    out.push('hl.dsp.window.fullscreen({ ' + w + ', mode = "maximized", action = "unset" })')
    out.push('hl.dsp.window.float({ ' + w + ', action = "on" })')
  }
  out.push("hl.dsp.window.resize({ " + w + ", x = " + r.w + ", y = " + r.h + " })")
  out.push("hl.dsp.window.move({ " + w + ", x = " + r.x + ", y = " + r.y + " })")
  if (!pinned) out.push("hl.dsp.window.pin({ " + w + " })")
  out.push("hl.dsp.window.alter_zorder({ " + w + ', mode = "top" })')
  return out
}
function fullRequests(address, pinned) {
  var w = win(address), out = []
  if (pinned) out.push("hl.dsp.window.pin({ " + w + " })")
  out.push('hl.dsp.window.move({ ' + w + ', workspace = "empty" })')
  out.push('hl.dsp.window.float({ ' + w + ', action = "off" })')
  out.push('hl.dsp.window.fullscreen({ ' + w + ', mode = "maximized", action = "set" })')
  out.push("hl.dsp.focus({ " + w + " })")
  return out
}

function recording(phase) { return phase === "starting" || phase === "listening" }

// What the strip says when it isn't listening.
function status(desk, phase, message) {
  if (recording(phase)) return "Listening"
  if (phase === "transcribing") return "Reading your words"
  if (message) return message
  if (desk.note) return desk.note
  if (desk.phase === "waiting") return "Asks for your permission"
  if (desk.queued > 0) return desk.phase === "starting" ? "Starting, your words are kept" : desk.phase === "working" ? "Working. Goes in next:" : "Sending your words"
  if (desk.phase === "starting") return "Starting"
  if (desk.phase === "working") return "Working"
  if (desk.phase === "missing") return "Claude Code isn't set up"
  return desk.question ? "Waits for your answer" : "Agent"
}

// Above the strip's row: the words as they are spoken, then those that wait for the agent.
function above(desk, phase, partial) {
  return phase !== "idle" ? String(partial || "") : String((desk && desk.waiting) || "")
}

// The button: a dot for an answer nobody has seen or a question, a ring while it works.
function dot(desk) { return desk.unseen === true || desk.phase === "waiting" }
function ring(desk) { return desk.phase === "working" || (desk.phase === "starting" && desk.queued > 0) }

// Up from the strip: the full window. Down: close (from the full window, back to the overlay).
function swipe(dx, dy) {
  if (Math.abs(dy) < DRAG || Math.abs(dy) < Math.abs(dx)) return ""
  return dy < 0 ? "up" : "down"
}

// The last words, for a strip that doesn't grow.
function tail(text, chars) {
  var t = String(text || "")
  return t.length <= chars ? t : "…" + t.slice(t.length - chars).replace(/^\S*\s/, "")
}

function readState(line) {
  try {
    var o = JSON.parse(line)
    return o && typeof o === "object" ? o : null
  } catch (e) { return null }
}

if (typeof module !== "undefined")
  module.exports = { APP_ID: APP_ID, WINDOW_ARGV: WINDOW_ARGV, START_ARGV: START_ARGV, find: find, termHeight: termHeight,
    place: place, overlayRequests: overlayRequests, fullRequests: fullRequests, recording: recording, status: status, above: above,
    dot: dot, ring: ring, swipe: swipe, tail: tail, readState: readState }
