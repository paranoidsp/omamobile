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
function readConfig(text) {
  var c = { enabled: true, tap: "voice" }
  try {
    var o = JSON.parse(String(text || ""))
    if (o && o.enabled === false) c.enabled = false
    if (o && o.tap === "agent") c.tap = "agent"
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
    TOGGLE_ARGV: TOGGLE_ARGV, AGENT_APP_ID: AGENT_APP_ID, edgeOf: edgeOf, clamp: clamp, yFrac: yFrac,
    yFor: yFor, xFor: xFor, readPlace: readPlace, readConfig: readConfig, agentOpen: agentOpen
  }
}
