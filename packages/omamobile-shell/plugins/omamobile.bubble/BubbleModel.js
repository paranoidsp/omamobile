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
// for the session (a long press must not dismiss).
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

// How much of the agent strip (from top to bottom) the button stands on.
function stripRoom(shown, bubbleY, size, top, bottom, width) {
  return shown && bubbleY < bottom && bubbleY + size > top ? width + 4 : 0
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
// {"tap": "session"}: the audio button (Settings > Audio button), off until it
// is asked for: words go to the agent's session. Without it the voice popup
// opens, as before; {"tap": "agent"}: start or swap to the screen agent's window.
// {"tuck": false}: the whole bubble stays in view when left alone.
function readConfig(text) {
  var c = { enabled: true, tap: "voice", tuck: true }
  try {
    var o = JSON.parse(String(text || ""))
    if (o && o.enabled === false) c.enabled = false
    if (o && (o.tap === "agent" || o.tap === "session")) c.tap = o.tap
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

// Matches omamobile.back/Back.qml's touchable edge strip width and threshold.
var BACK_EDGE = 14
var BACK_THRESHOLD = 56
var BACK_ARGV = ["omarchy-shell", "-q", "shell", "call", "omamobile.back", "back", ""]

// Did a gesture starting at window-local x begin on a back-gesture edge strip?
function backEdgeAt(startX, width, edge) {
  var e = edge > 0 ? edge : BACK_EDGE
  var w = Number(width) || 0
  var x = Number(startX) || 0
  if (w <= 0) return ""
  if (x < e) return "left"
  if (x >= w - e) return "right"
  return ""
}

// Same firing rule as omamobile.back/BackModel.js: inward travel >= threshold
// and more horizontal than vertical.
function isBackSwipe(edge, translationX, translationY, threshold) {
  if (edge !== "left" && edge !== "right") return false
  var t = threshold > 0 ? threshold : BACK_THRESHOLD
  var inward = edge === "right" ? -(Number(translationX) || 0) : (Number(translationX) || 0)
  return inward >= t && Math.abs(Number(translationY) || 0) < inward
}

// Clearly vertical drag along an edge strip repositions a tucked bubble.
function isVerticalEdgeDrag(translationX, translationY, minVertical) {
  var m = minVertical > 0 ? minVertical : 16
  var ay = Math.abs(Number(translationY) || 0)
  var ax = Math.abs(Number(translationX) || 0)
  return ay >= m && ay > ax * 1.5
}

// The bubble's Wayland input hit rect: full width while tucked (so the whole
// thin pill stays tappable) or dragging, and clipped clear of the back-gesture
// edge strips while out in full so edge swipes pass straight to omamobile-back.
// reach: how far a tucked pill can be hit beyond what is drawn, towards the middle of the screen.
function hitBounds(bubbleX, bubbleWidth, windowWidth, tucked, dragging, backEdge, reach) {
  var x = Number(bubbleX) || 0
  var w = Math.max(0, Number(bubbleWidth) || 0)
  var winW = Number(windowWidth) || 0
  var e = backEdge > 0 ? backEdge : BACK_EDGE
  var r = tucked && !dragging && winW > 0 ? Math.max(0, Number(reach) || 0) : 0
  if (r > 0) return x + w / 2 > winW / 2 ? { x: Math.max(0, x - r), width: w + r } : { x: x, width: w + r }
  if (tucked || dragging || winW <= 0) return { x: x, width: w }
  var left = Math.max(x, e)
  var right = Math.min(x + w, Math.max(left, winW - e))
  return { x: left, width: Math.max(0, right - left) }
}

if (typeof module !== "undefined") {
  module.exports = {
    TOGGLE_ARGV: TOGGLE_ARGV, AGENT_APP_ID: AGENT_APP_ID, edgeOf: edgeOf, dismissZone: dismissZone, overDismiss: overDismiss, clamp: clamp, yFrac: yFrac,
    yFor: yFor, xFor: xFor, tuckedWidth: tuckedWidth, restX: restX, stripRoom: stripRoom, readPlace: readPlace, readConfig: readConfig, agentOpen: agentOpen,
    BACK_EDGE: BACK_EDGE, BACK_THRESHOLD: BACK_THRESHOLD, BACK_ARGV: BACK_ARGV,
    backEdgeAt: backEdgeAt, isBackSwipe: isBackSwipe, isVerticalEdgeDrag: isVerticalEdgeDrag, hitBounds: hitBounds
  }
}
