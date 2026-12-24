// SPDX-License-Identifier: MIT
// Which programs use the microphone or a camera now, for the status bar's
// sign. Plain functions, so test/in-use-model.js runs them in Node.

// Capture streams that aren't an app listening: the shell's own level meters
// and the echo canceller's helper (the app behind it has a stream of its own).
var HELPERS = /^(quickshell|quickshell-peak-monitor|echo-cancel[-.\w]*|input\.echo-cancel[-.\w]*)$/

// Programs under the name their user knows. The voice bar records twice: for
// Voxtype, and for its live preview.
var NAMES = {
  "voxtype": "Voice input", "pw-record": "Voice input", "omacam": "Camera", "gpu-screen-recorder": "Screen recording",
  "wf-recorder": "Screen recording", "waydroid": "Android", "chromium": "Chromium", "firefox": "Firefox", "omaphone": "Phone"
}

function prop(node, key) {
  var p = node && node.properties
  return p && p[key] ? String(p[key]) : ""
}

function known(name) {
  var n = String(name || "").toLowerCase()
  for (var key in NAMES) if (n === key || n.indexOf("alsa_capture." + key) === 0 || n.indexOf("[" + key + "]") >= 0) return NAMES[key]
  return ""
}

function programName(name) {
  var n = String(name || "").trim()
  return known(n) || (n ? n.charAt(0).toUpperCase() + n.slice(1) : "")
}

function nodeName(node) {
  var binary = prop(node, "application.process.binary"), app = prop(node, "application.name"), name = String((node && node.name) || "")
  if (/loopback|omamobile_screenrec/.test(name)) return "Screen recording"
  if (/waydroid/i.test(app + name)) return NAMES.waydroid
  return known(binary) || known(app) || known(name) || programName(app || binary || (node && node.description) || name) || "An app"
}

function isCamera(source) {
  return !source.isStream && (/^(v4l2|libcamera)_input/.test(String(source.name || "")) || prop(source, "media.role") === "Camera")
}

// "microphone", "camera" or "" for one PipeWire link group. A source that is a
// sink is that sink's monitor: the phone's own sound, not the microphone.
function kindOf(group) {
  var s = group && group.source, t = group && group.target
  if (!s || !t || s.isStream) return ""
  if (isCamera(s)) return "camera"
  if (s.isSink || !t.isStream || t.isSink) return ""
  return HELPERS.test(String(t.name || "")) ? "" : "microphone"
}

// A call's sound goes from the modem to the codec, past PipeWire. On hold or
// still ringing here, nobody hears the microphone.
function callUses(line) {
  var v
  try { v = JSON.parse(String(line || "")) } catch (e) { return false }
  if (!v || !v.agent || !Array.isArray(v.calls)) return false
  return v.calls.some(function(c) { return c && ["active", "dialing", "ringing-out"].indexOf(c.state) >= 0 })
}

// omamobile-camera-watch's line: the programs that run a camera past PipeWire.
function cameraPrograms(line) {
  var v
  try { v = JSON.parse(String(line || "")) } catch (e) { return [] }
  return v && Array.isArray(v.camera) ? v.camera.map(programName) : []
}

// {microphone: [names], camera: [names]}; `active` is PwLinkState.Active.
function users(groups, active, callLine, cameraLine) {
  var out = { microphone: [], camera: [] }
  function add(kind, name) { if (out[kind].indexOf(name) < 0) out[kind].push(name) }
  if (callUses(callLine)) add("microphone", "Phone")
  for (var i = 0; i < (groups || []).length; i++) {
    var kind = kindOf(groups[i])
    if (kind && groups[i].state === active) add(kind, nodeName(groups[i].target))
  }
  // "": a camera runs, and the watcher can't say for whom. That is PipeWire's
  // when a link above says so.
  cameraPrograms(cameraLine).forEach(function(n) { if (n || out.camera.length === 0) add("camera", n || "An app") })
  return out
}

// The card's lines: "Chromium: microphone and camera".
function lines(u) {
  var names = u.microphone.concat(u.camera.filter(function(n) { return u.microphone.indexOf(n) < 0 }))
  return names.map(function(n) {
    var m = u.microphone.indexOf(n) >= 0, c = u.camera.indexOf(n) >= 0
    return n + ": " + (m && c ? "microphone and camera" : m ? "microphone" : "camera")
  })
}

if (typeof module !== "undefined") module.exports = { users: users, lines: lines, kindOf: kindOf, nodeName: nodeName }
