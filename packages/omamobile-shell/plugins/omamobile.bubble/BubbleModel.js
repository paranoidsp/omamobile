// SPDX-License-Identifier: MIT
// The screen agent bubble's pure parts (Bubble.qml): where the bubble rests
// and what a tap runs. No QML here, so test/bubble-model.js runs it under
// Node.

// A tap: bin/omamobile-bubble starts the agent in a background foot window,
// or swaps to it, or back to the app. Nothing is captured.
var TOGGLE_ARGV = ["omamobile-bubble", "toggle"]
// The agent's window class (bin/omamobile-bubble APP_ID).
var AGENT_APP_ID = "org.omamobile.bubble-agent"

// Rest against the nearer side edge, `margin` in from it.
function edgeOf(x, size, width) {
  return (x + size / 2) < width / 2 ? "left" : "right"
}

// The dismiss zone: a circle near the bottom edge, shown while the bubble is
// dragged. Dropping the bubble with its centre inside it hides the bubble
// for the session (KV, 2026-12-21: long press must not dismiss).
function dismissZone(width, height, size, margin) {
  var r = Math.round(size * 1.1)
  return { cx: width / 2, cy: height - margin - Math.round(size * 0.9), r: r }
}

// Is the bubble (top-left x, y; square `size`) over the dismiss zone?
function overDismiss(x, y, size, width, height, margin) {
  if (width <= 0 || height <= 0) return false
  var z = dismissZone(width, height, size, margin)
  var dx = x + size / 2 - z.cx, dy = y + size / 2 - z.cy
  return Math.sqrt(dx * dx + dy * dy) <= z.r
}

function clamp(v, lo, hi) {
  if (hi < lo) return lo
  return Math.max(lo, Math.min(hi, v))
}

// The height is kept as a fraction of the free area (between the bar and
// the keyboard), so the bubble stays in view when the keyboard comes up.
function yFrac(y, size, height, margin) {
  var span = height - size - 2 * margin
  if (span <= 0) return 0
  return clamp((y - margin) / span, 0, 1)
}

function yFor(frac, size, height, margin) {
  var span = height - size - 2 * margin
  if (span <= 0) return margin
  return Math.round(margin + clamp(Number(frac) || 0, 0, 1) * span)
}

function xFor(edge, size, width, margin) {
  return edge === "left" ? margin : Math.max(margin, width - size - margin)
}

// Left alone, the bubble tucks into its edge: a pill no wider than the empty
// margin apps keep there (Settings' cards start 20 px in), so it covers no
// control. It stays the full height, and a tap on it is a tap on the bubble.
function tuckedWidth(margin20, size) {
  return Math.max(12, Math.min(margin20, size))
}

// Where the bubble is drawn and touched: tucked at the very edge, or resting
// `margin` in from it.
function restX(edge, tucked, size, tuckWidth, width, margin) {
  if (!tucked) return xFor(edge, size, width, margin)
  return edge === "left" ? 0 : Math.max(0, width - tuckWidth)
}

// The saved place: {"edge": "left"|"right", "y": 0..1}. Default: right
// edge, a little below the middle (in the thumb's reach).
function readPlace(text) {
  var p = { edge: "right", y: 0.62 }
  try {
    var o = JSON.parse(String(text || ""))
    if (o && (o.edge === "left" || o.edge === "right")) p.edge = o.edge
    if (o && typeof o.y === "number" && o.y >= 0 && o.y <= 1) p.y = o.y
  } catch (e) { }
  return p
}

// ~/.config/omamobile/bubble.json: {"enabled": false} turns it off
// (Settings > Screen agent).
// {"tap": "agent"}: the alpha's tap (start or swap to the agent) instead of
// the voice popup (bubble v2, the default).
// {"tuck": false}: the whole bubble stays in view when left alone.
function readConfig(text) {
  var c = { enabled: true, tap: "voice", tuck: true }
  try {
    var o = JSON.parse(String(text || ""))
    if (o && o.enabled === false) c.enabled = false
    if (o && o.tap === "agent") c.tap = "agent"
    if (o && o.tuck === false) c.tuck = false
  } catch (e) { }
  return c
}

// Is one of these toplevels (ToplevelManager's, with appId) the agent's?
function agentOpen(toplevels) {
  for (var i = 0; i < (toplevels || []).length; i++)
    if (toplevels[i] && toplevels[i].appId === AGENT_APP_ID) return true
  return false
}

if (typeof module !== "undefined") {
  module.exports = {
    TOGGLE_ARGV: TOGGLE_ARGV, AGENT_APP_ID: AGENT_APP_ID, edgeOf: edgeOf, dismissZone: dismissZone, overDismiss: overDismiss, clamp: clamp, yFrac: yFrac,
    yFor: yFor, xFor: xFor, tuckedWidth: tuckedWidth, restX: restX, readPlace: readPlace, readConfig: readConfig, agentOpen: agentOpen
  }
}
