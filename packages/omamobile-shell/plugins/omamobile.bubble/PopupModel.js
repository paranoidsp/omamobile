// SPDX-License-Identifier: MIT
// The bubble's voice popup (bubble v2), pure parts: the phases, the argv it
// runs, and how a plan from omamobile-bubble-route becomes what the popup
// shows. No QML here, so test/bubble-popup-model.js runs it under Node.
//
// Phases: idle -> starting -> listening -> transcribing -> review
//   -> routing -> (confirm ->) running -> done | error
//   or routing -> unmatched -> (Ask Claude -> routing ...) | (Type into app -> running) | Cancel
// A tap on the bubble opens it listening; Done stops Voxtype and the words
// come back editable (review); "Do it" asks omamobile-bubble-route for a
// plan; a call, an SMS and a feedback issue wait on a confirm step showing
// exactly what will happen; everything else runs at once.
//
// Bubble v3 (2026-12-20): "Do it" classifies with local rules only (omamobile-bubble-route plan: offline, free).
// A phrase no rule matches comes back "unmatched" and the popup shows the words with Ask Claude, Type into app
// and Cancel. Only the Ask Claude button runs `omamobile-bubble-route ask`, the one call that reaches a cloud
// model. Nothing sends words to a model by itself.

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
// Local rules only: never a model.
function planArgv(text) { return [ROUTE, "plan", String(text)] }
// The explicit cloud step, behind the Ask Claude button.
function askArgv(text) { return [ROUTE, "ask", String(text)] }
// Type into app: the words become keystrokes in the app that had the focus.
function typePlan(text) { return { ok: true, category: "type", text: String(text) } }
function runArgv(plan, confirmed) {
  var a = [ROUTE, "run", JSON.stringify(plan)]
  if (confirmed) a.push("--confirmed")
  return a
}

// ---------------------------------------------------------------- what to do with the words
//
// KV 2026-12-21 ~19:20: "should work more like squeekboard - it has a drop down that asks what to do with the
// text". The keyboard's dictation (the voice bar, plugins/omamobile.voice) has a destination chip with a
// chevron; a tap drops down the choices (name + what it does) and the primary button says "Done · <verb>".
// The bubble uses the same chip and list, with its own destinations. Choosing only selects; the primary button
// acts, so Ask Claude still runs only from an explicit tap on a button that says "Ask Claude".
var DESTS = ["command", "ask", "type", "copy"]
var ASK_LIMIT_S = 90          // omamobile-bubble-route ASK_TIMEOUT
var ASK_GUARD_MS = (ASK_LIMIT_S + 20) * 1000   // the popup's own guard, in case the router itself never returns
var TRANSCRIBE_GUARD_MS = 75000                 // transcriptArgv waits 60 s at most

function destLabel(d) {
  switch (d) {
  case "command": return "Phone command"
  case "ask": return "Ask Claude"
  case "type": return "Type here"
  case "copy": return "Copy to clipboard"
  }
  return "Choose what to do"
}
function destNote(d) {
  switch (d) {
  case "command": return "offline, on this phone"
  case "ask": return "uses your Claude plan"
  case "type": return "into the focused field"
  case "copy": return "paste anywhere"
  }
  return ""
}
// nf-md glyphs, as the voice bar's chip: console, robot, keyboard, copy.
function destGlyph(d) {
  switch (d) {
  case "command": return String.fromCodePoint(0xF018D)
  case "ask": return String.fromCodePoint(0xF06A9)
  case "type": return String.fromCodePoint(0xF030C)
  case "copy": return String.fromCodePoint(0xF018F)
  }
  return String.fromCodePoint(0xF0625)   // help-circle-outline: nothing chosen yet
}
// The primary button: "Do it", "Ask Claude", "Type it", "Copy".
function destVerb(d) {
  switch (d) {
  case "command": return "Do it"
  case "ask": return "Ask Claude"
  case "type": return "Type it"
  case "copy": return "Copy"
  }
  return "Choose above"
}
// What the list offers: everything, except that after "no phone command matches" the command row goes.
function destChoices(phase) {
  return phase === "unmatched" ? ["ask", "type", "copy"] : DESTS.slice()
}
// Copy to clipboard: the words on stdin of wl-copy, never in a shell string.
function copyArgv(text) {
  return ["sh", "-c", 'printf %s "$1" | exec wl-copy', "sh", String(text || "")]
}
// The counter while Claude thinks, so a slow cold start never looks like a hang.
function askStatus(seconds) {
  var s = Math.max(0, Math.floor(seconds || 0))
  return "Asking Claude… " + s + " s"
}
function askNote(seconds) {
  var s = Math.max(0, Math.floor(seconds || 0))
  if (s < 15) return "Sent to Claude (your plan). The first answer on the phone can take half a minute."
  if (s < 60) return "Still waiting for Claude. Stop ends it; nothing has been done yet."
  return "Claude is slow to answer (the limit is " + ASK_LIMIT_S + " s). Stop ends it; nothing has been done yet."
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

// After Done, with no words: say so, and hint at the mic when the recording really had nothing.
var NOTHING_HEARD = "Didn't catch anything. Say it again, or type it. If this keeps happening, the mic may not be recording (check the notifications)."

var CATEGORY_LABELS = {
  phone: "Phone",
  unmatched: "No local match",
  type: "Type into app",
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
  if (plan.category === "work") return "Start session"
  if (plan.category === "other") return "Ask agent"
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
  if (p.category === "unmatched") {
    return { phase: "unmatched", plan: p,
             message: "\u201c" + String(p.text || "") + "\u201d\nNo phone command matches. Choose what to do with the words; nothing was sent yet." }
  }
  // Ask Claude answered (a question): show the answer; the agent stays one tap away.
  if (p.category === "other" && p.answer) return { phase: "answer", plan: p, message: String(p.answer) }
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
          : did === "type" ? "Typed."
          : did === "copy" ? "Copied. Paste it anywhere."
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
  case "review": return "What should I do with this?"
  case "routing": return "Working out what to do…"
  case "asking": return "Asking Claude…"
  case "unmatched": return "No phone command matched"
  case "confirm": return "Confirm"
  case "answer": return "Claude says"
  case "running": return "On it…"
  case "done": return "Done"
  case "error": return "Couldn't do that"
  }
  return ""
}

if (typeof module !== "undefined") {
  module.exports = {
    ROUTE: ROUTE, TRANSCRIPT_NAME: TRANSCRIPT_NAME, MAX_LISTEN_MS: MAX_LISTEN_MS, askArgv: askArgv, typePlan: typePlan, DONE_CLOSE_MS: DONE_CLOSE_MS,
    STOP_ARGV: STOP_ARGV, CANCEL_ARGV: CANCEL_ARGV, PREVIEW_ARGV: PREVIEW_ARGV, CATEGORY_LABELS: CATEGORY_LABELS,
    transcriptPath: transcriptPath, startArgv: startArgv, transcriptArgv: transcriptArgv, planArgv: planArgv,
    runArgv: runArgv, recordingPhase: recordingPhase, busyPhase: busyPhase, previewRuns: previewRuns,
    wantsKeyboard: wantsKeyboard, parseJson: parseJson, clean: clean, parsePartial: parsePartial,
    reviewText: reviewText, confirmVerb: confirmVerb, afterPlan: afterPlan, afterRun: afterRun,
    draftPreview: draftPreview, statusText: statusText,
    DESTS: DESTS, ASK_LIMIT_S: ASK_LIMIT_S, ASK_GUARD_MS: ASK_GUARD_MS, TRANSCRIBE_GUARD_MS: TRANSCRIBE_GUARD_MS,
    NOTHING_HEARD: NOTHING_HEARD, destLabel: destLabel, destNote: destNote, destGlyph: destGlyph, destVerb: destVerb,
    destChoices: destChoices, copyArgv: copyArgv, askStatus: askStatus, askNote: askNote
  }
}
