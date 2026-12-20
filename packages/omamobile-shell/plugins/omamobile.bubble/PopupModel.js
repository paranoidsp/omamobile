// SPDX-License-Identifier: MIT
// The bubble's voice popup (bubble v2), pure parts: the phases, the argv it
// runs, and how a plan from omamobile-bubble-route becomes what the popup
// shows. No QML here, so test/bubble-popup-model.js runs it under Node.
//
// Phases: idle -> starting -> listening -> transcribing -> review
//   -> routing -> (confirm ->) running -> done | error
// A tap on the bubble opens it listening; Done stops Voxtype and the words
// come back editable (review); "Do it" asks omamobile-bubble-route for a
// plan; a call, an SMS and a feedback issue wait on a confirm step showing
// exactly what will happen; everything else runs at once.

var ROUTE = "omamobile-bubble-route"
var VOXTYPE = "voxtype"
var TRANSCRIPT_NAME = "omamobile-bubble-voice.txt"
// Voxtype's own cap is 60 s by default; the popup stops a little earlier
// than the preview's 75 s hard limit so the mic is never left open.
var MAX_LISTEN_MS = 70000
var DONE_CLOSE_MS = 1800

function transcriptPath(runtimeDir) {
  return String(runtimeDir || "/tmp") + "/" + TRANSCRIPT_NAME
}

// The old transcript goes first: a recording that writes nothing must not
// hand back the last one.
function startArgv(path) {
  return ["sh", "-c", 'rm -f -- "$1"; exec ' + VOXTYPE + ' record start --no-osd --file="$1"', "sh", path]
}
var STOP_ARGV = [VOXTYPE, "record", "stop"]
var CANCEL_ARGV = [VOXTYPE, "record", "cancel"]
var PREVIEW_ARGV = ["omamobile-voice-preview"]

function transcriptArgv(path) { return [ROUTE, "transcript", path, "--wait", "60"] }
function planArgv(text) { return [ROUTE, "plan", String(text)] }
function runArgv(plan, confirmed) {
  var a = [ROUTE, "run", JSON.stringify(plan)]
  if (confirmed) a.push("--confirmed")
  return a
}

// Does Voxtype hold the mic (so a Cancel must cancel it)?
function recordingPhase(phase) {
  return phase === "starting" || phase === "listening"
}
function busyPhase(phase) {
  return phase !== "idle"
}
// The preview's second capture runs only while listening.
function previewRuns(phase) {
  return phase === "listening"
}
// The keyboard may go to the popup only where there is text to edit.
function wantsKeyboard(phase) {
  return phase === "review"
}

function parseJson(text) {
  try {
    var o = JSON.parse(String(text || "").trim().split("\n").pop())
    return (o && typeof o === "object") ? o : null
  } catch (e) {
    return null
  }
}

function clean(text) {
  return String(text || "").replace(/\[[^\]]*\]|\([^)]*\)|\*[^*]*\*/g, " ").replace(/\s+/g, " ").trim()
}

// One line of omamobile-voice-preview: {"text"} for a pass, {"status"} if it can't run.
function parsePartial(line) {
  var o = parseJson(line)
  if (!o) return null
  if (typeof o.text === "string") return { text: clean(o.text) }
  if (typeof o.status === "string") return { status: o.status }
  return null
}

// The transcript after Done: Voxtype's own words, else the last preview.
function reviewText(transcriptJson, partial) {
  var o = parseJson(transcriptJson)
  var t = o && typeof o.text === "string" ? clean(o.text) : ""
  return t !== "" ? t : clean(partial)
}

var CATEGORY_LABELS = {
  phone: "Phone",
  work: "Agent on daresso",
  feedback: "Feedback issue",
  other: "Agent on this phone"
}

// What the confirm button says for a plan.
function confirmVerb(plan) {
  if (!plan) return "Do it"
  if (plan.category === "feedback") return "File issue"
  if (plan.tool === "call") return "Call"
  if (plan.tool === "sms") return "Send text"
  return "Do it"
}

// After "Do it": { phase, plan, message, candidates } from the plan's JSON.
function afterPlan(text) {
  var p = parseJson(text)
  if (!p) return { phase: "error", message: "The router gave no answer." }
  if (!p.ok) {
    var c = p.candidates || []
    return { phase: "error", plan: p,
             message: (p.error || "Couldn't do that.") + (c.length ? ": " + c.join(", ") : ""),
             candidates: c, refused: !!p.refused }
  }
  if (p.confirm) return { phase: "confirm", plan: p, message: p.summary || "" }
  return { phase: "running", plan: p, message: p.summary || "" }
}

// After the run: { phase, message, url }.
function afterRun(text, code) {
  var r = parseJson(text) || {}
  if (code === 3) return { phase: "confirm", message: r.summary || "Confirm first." }
  if (code !== 0) return { phase: "error", message: r.error || r.err || "It didn't work (exit " + code + ")." }
  var did = r.did || ""
  var msg = did === "feedback" ? "Issue filed" + (r.url ? ": " + r.url : ".")
          : did === "work" ? "Started on daresso. It's in its own window."
          : did === "agent" ? "Asked the agent. Tap the bubble's dot to see it."
          : did === "call" ? "Calling."
          : did === "sms" ? "Text sent."
          : did === "setting" ? "Done."
          : did === "open_app" ? "Opened."
          : did === "alarm" ? "Alarm set."
          : "Done."
  if (/dry_run/.test(r.out || "")) msg = "Dry run: " + msg
  return { phase: "done", message: msg, url: r.url || "" }
}

// The feedback draft, shortened for the popup (the whole body is filed).
function draftPreview(plan, maxChars) {
  if (!plan || !plan.draft) return ""
  var d = plan.draft
  var body = String(d.body || "")
  var max = maxChars || 900
  if (body.length > max) body = body.slice(0, max) + "\n…"
  return d.title + "\n[" + (d.labels || []).join(", ") + "] → " + d.repo + "\n\n" + body
}

function statusText(phase) {
  switch (phase) {
  case "starting": return "Starting the mic…"
  case "listening": return "Listening"
  case "transcribing": return "Transcribing…"
  case "review": return "Check the words, then Do it"
  case "routing": return "Working out what to do…"
  case "confirm": return "Confirm"
  case "running": return "On it…"
  case "done": return "Done"
  case "error": return "Couldn't do that"
  }
  return ""
}

if (typeof module !== "undefined") {
  module.exports = {
    ROUTE: ROUTE, TRANSCRIPT_NAME: TRANSCRIPT_NAME, MAX_LISTEN_MS: MAX_LISTEN_MS, DONE_CLOSE_MS: DONE_CLOSE_MS,
    STOP_ARGV: STOP_ARGV, CANCEL_ARGV: CANCEL_ARGV, PREVIEW_ARGV: PREVIEW_ARGV, CATEGORY_LABELS: CATEGORY_LABELS,
    transcriptPath: transcriptPath, startArgv: startArgv, transcriptArgv: transcriptArgv, planArgv: planArgv,
    runArgv: runArgv, recordingPhase: recordingPhase, busyPhase: busyPhase, previewRuns: previewRuns,
    wantsKeyboard: wantsKeyboard, parseJson: parseJson, clean: clean, parsePartial: parsePartial,
    reviewText: reviewText, confirmVerb: confirmVerb, afterPlan: afterPlan, afterRun: afterRun,
    draftPreview: draftPreview, statusText: statusText
  }
}
