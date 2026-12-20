// SPDX-License-Identifier: MIT
// Node tests for plugins/omamobile.bubble/PopupModel.js (bubble v2's voice popup). Run by test/all.
"use strict"
const assert = require("assert")
const path = require("path")
const M = require(path.join(__dirname, "../plugins/omamobile.bubble/PopupModel.js"))

const tests = []
const test = (name, fn) => tests.push([name, fn])

test("a recording removes the old transcript first and never shows Voxtype's OSD", () => {
  const a = M.startArgv("/run/user/1000/omamobile-bubble-voice.txt")
  assert.strictEqual(a[0], "sh")
  assert.ok(/rm -f -- "\$1"; exec voxtype record start --no-osd --file="\$1"/.test(a[2]))
  assert.strictEqual(a[4], "/run/user/1000/omamobile-bubble-voice.txt")
  assert.strictEqual(M.transcriptPath("/run/user/1000"), "/run/user/1000/omamobile-bubble-voice.txt")
})

test("the mic: the preview runs only while listening; cancel covers starting and listening", () => {
  for (const p of ["idle", "starting", "transcribing", "review", "routing", "confirm", "running", "done", "error"])
    assert.strictEqual(M.previewRuns(p), false, p)
  assert.strictEqual(M.previewRuns("listening"), true)
  assert.strictEqual(M.recordingPhase("starting"), true)
  assert.strictEqual(M.recordingPhase("listening"), true)
  assert.strictEqual(M.recordingPhase("review"), false)
  assert.deepStrictEqual(M.CANCEL_ARGV, ["voxtype", "record", "cancel"])
  assert.deepStrictEqual(M.STOP_ARGV, ["voxtype", "record", "stop"])
  assert.ok(M.MAX_LISTEN_MS <= 70000, "stops before the preview's 75 s limit")
})

test("the keyboard goes to the popup only on the review page", () => {
  assert.strictEqual(M.wantsKeyboard("review"), true)
  assert.strictEqual(M.wantsKeyboard("listening"), false)
  assert.strictEqual(M.wantsKeyboard("confirm"), false)
})

test("live words: preview lines, status lines, noise tags", () => {
  assert.deepStrictEqual(M.parsePartial('{"text":" turn on [BLANK_AUDIO] wifi","secs":2,"ms":400}'), { text: "turn on wifi" })
  assert.deepStrictEqual(M.parsePartial('{"status":"no-model"}'), { status: "no-model" })
  assert.strictEqual(M.parsePartial("garbage"), null)
})

test("review text: Voxtype's transcript, else the last preview", () => {
  assert.strictEqual(M.reviewText('{"text":"call ramya","state":"idle"}', "call rami"), "call ramya")
  assert.strictEqual(M.reviewText('{"text":"","state":"idle"}', "call rami"), "call rami")
  assert.strictEqual(M.reviewText("", ""), "")
})

test("argv to the router: the text and the plan are single arguments, never a shell", () => {
  const evil = 'x"; rm -rf ~; echo "'
  assert.deepStrictEqual(M.planArgv(evil), ["omamobile-bubble-route", "plan", evil])
  const r = M.runArgv({ ok: true, category: "phone", tool: "call" }, true)
  assert.strictEqual(r.length, 4)
  assert.strictEqual(r[3], "--confirmed")
  assert.strictEqual(M.runArgv({ ok: true }, false).length, 3)
})

test("a plan: confirm for call/sms/feedback, straight on otherwise, refusals show candidates", () => {
  let r = M.afterPlan('{"ok":true,"category":"phone","tool":"call","confirm":true,"summary":"Call Ramya Iyer (+919845012345)?"}')
  assert.strictEqual(r.phase, "confirm")
  assert.ok(/Ramya Iyer/.test(r.message) && /\+919845012345/.test(r.message))
  assert.strictEqual(M.confirmVerb(r.plan), "Call")
  r = M.afterPlan('{"ok":true,"category":"phone","tool":"setting","confirm":false,"summary":"Set x"}')
  assert.strictEqual(r.phase, "running")
  r = M.afterPlan('{"ok":false,"refused":true,"error":"more than one contact matches arun","candidates":["Arun Kumar","Arun Shah"]}')
  assert.strictEqual(r.phase, "error")
  assert.ok(/Arun Kumar, Arun Shah/.test(r.message))
  assert.strictEqual(M.afterPlan("").phase, "error")
  assert.strictEqual(M.confirmVerb({ category: "feedback" }), "File issue")
  assert.strictEqual(M.confirmVerb({ category: "phone", tool: "sms" }), "Send text")
})

test("bubble v3: an unmatched phrase offers Ask Claude / Type / Cancel; only askArgv reaches the model", () => {
  const evil = 'x"; rm -rf ~; echo "'
  assert.strictEqual(M.planArgv(evil)[1], "plan")   // "Do it" is local rules only
  assert.deepStrictEqual(M.askArgv(evil), ["omamobile-bubble-route", "ask", evil])
  let r = M.afterPlan('{"ok":true,"category":"unmatched","text":"what is the capital of Australia","confirm":false}')
  assert.strictEqual(r.phase, "unmatched")
  assert.ok(/capital of Australia/.test(r.message) && /Nothing was sent/.test(r.message))
  assert.strictEqual(M.statusText("unmatched"), "No command matched")
  const t = M.typePlan("hello")
  assert.deepStrictEqual(M.runArgv(t, false).slice(0, 2), ["omamobile-bubble-route", "run"])
  assert.strictEqual(M.parseJson(M.runArgv(t, false)[2]).category, "type")
  assert.strictEqual(M.afterRun('{"did":"type","rc":0}', 0).message, "Typed.")
  assert.strictEqual(M.confirmVerb({ category: "work" }), "Start session")
  // The QML never calls askArgv except from askClaude(), and nothing calls it from a timer.
  const qml = require("fs").readFileSync(path.join(__dirname, "../plugins/omamobile.bubble/VoicePopup.qml"), "utf8")
  assert.strictEqual((qml.match(/askArgv/g) || []).length, 1)
  const fn = qml.slice(qml.indexOf("function askClaude()"), qml.indexOf("function typeIntoApp()"))
  assert.ok(/askArgv/.test(fn))
  assert.ok(/label: "Ask Claude"[\s\S]{0,120}onTapped: popup\.askClaude\(\)/.test(qml))
  assert.ok(!/Timer \{[^}]*askClaude/.test(qml))
})

test("after the run: messages, dry run marked, the issue URL kept", () => {
  assert.strictEqual(M.afterRun('{"did":"setting","rc":0,"out":""}', 0).message, "Done.")
  assert.ok(/^Dry run/.test(M.afterRun('{"did":"call","rc":0,"out":"{\\"dry_run\\": [\\"busctl\\"]}"}', 0).message))
  const f = M.afterRun('{"did":"feedback","url":"https://github.com/paranoidsp/mobile-os/issues/9"}', 0)
  assert.strictEqual(f.url, "https://github.com/paranoidsp/mobile-os/issues/9")
  assert.strictEqual(M.afterRun('{"error":"setting not allowed"}', 4).phase, "error")
  assert.strictEqual(M.afterRun('{"needs":"confirm"}', 3).phase, "confirm")
})

test("the feedback draft preview names the repo and the labels", () => {
  const p = { draft: { repo: "paranoidsp/mobile-os", title: "Keyboard too small", labels: ["feedback", "device:op7"], body: "x".repeat(2000) } }
  const s = M.draftPreview(p, 100)
  assert.ok(s.startsWith("Keyboard too small\n[feedback, device:op7] → paranoidsp/mobile-os"))
  assert.ok(s.endsWith("…"))
  assert.strictEqual(M.draftPreview(null), "")
})

let failed = 0
for (const [name, fn] of tests) {
  try { fn(); console.log("ok - " + name) } catch (e) { failed++; console.log("not ok - " + name + "\n  " + e.message) }
}
process.exit(failed ? 1 : 0)
