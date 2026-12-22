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

test("bubble v3: an unmatched phrase offers Ask Claude / Type / Copy; only askArgv reaches the model", () => {
  const evil = 'x"; rm -rf ~; echo "'
  assert.strictEqual(M.planArgv(evil)[1], "plan")   // "Do it" is local rules only
  assert.deepStrictEqual(M.askArgv(evil), ["omamobile-bubble-route", "ask", evil])
  let r = M.afterPlan('{"ok":true,"category":"unmatched","text":"what is the capital of Australia","confirm":false}')
  assert.strictEqual(r.phase, "unmatched")
  assert.ok(/capital of Australia/.test(r.message) && /nothing was sent/.test(r.message))
  assert.strictEqual(M.statusText("unmatched"), "No phone command matched")
  assert.deepStrictEqual(M.destChoices("unmatched"), ["ask", "type", "copy"])
  const t = M.typePlan("hello")
  assert.deepStrictEqual(M.runArgv(t, false).slice(0, 2), ["omamobile-bubble-route", "run"])
  assert.strictEqual(M.parseJson(M.runArgv(t, false)[2]).category, "type")
  assert.strictEqual(M.afterRun('{"did":"type","rc":0}', 0).message, "Typed.")
  assert.strictEqual(M.confirmVerb({ category: "work" }), "Start session")
  // The QML calls askArgv only in askClaude(); askClaude() is reached only from primary() when the user chose
  // Ask Claude, and primary() only from a button tap (or, after Done, for Type here / Copy only); no timer.
  const qml = require("fs").readFileSync(path.join(__dirname, "../plugins/omamobile.bubble/VoicePopup.qml"), "utf8")
  assert.strictEqual((qml.match(/askArgv/g) || []).length, 1)
  const fn = qml.slice(qml.indexOf("function askClaude()"), qml.indexOf("function stopAsk()"))
  assert.ok(/askArgv/.test(fn))
  const calls = qml.replace("function askClaude()", "").match(/[\w.]*askClaude\(\)/g)
  assert.deepStrictEqual(calls, ["askClaude()"], "only primary() calls askClaude: " + calls)
  assert.ok(/if \(dest === "ask"\) return askClaude\(\)/.test(qml))
  const prim = qml.replace("function primary()", "").match(/[\w.]*primary\(\)/g)
  assert.strictEqual(prim.filter(c => c === "popup.primary()").length, 3, "two buttons + the type/copy delivery")
  assert.ok(/popup\.dest === "type" \|\| popup\.dest === "copy"\)\) popup\.primary\(\)/.test(qml))
  // dest becomes "ask" only through choose() (a tap on the list) or askClaude() itself.
  assert.deepStrictEqual(qml.match(/dest = "ask"/g), ['dest = "ask"'])
  assert.ok(!/Timer \{[^}]*(askClaude|primary)/.test(qml))
  assert.ok(/function listen\(\) \{[\s\S]{0,400}\n    dest = "command"/.test(qml), "every recording starts on Phone command")
  assert.ok(/property string dest: "command"/.test(qml), "the default is never the cloud")
})

test("squeekboard-like chooser: the voice bar's chip and list, verbs follow the choice", () => {
  assert.deepStrictEqual(M.DESTS, ["command", "ask", "type", "copy"])
  assert.deepStrictEqual(M.DESTS.map(M.destLabel), ["Phone command", "Ask Claude", "Type here", "Copy to clipboard"])
  assert.deepStrictEqual(M.DESTS.map(M.destVerb), ["Do it", "Ask Claude", "Type it", "Copy"])
  assert.strictEqual(M.destNote("ask"), "uses your Claude plan")
  assert.strictEqual(M.destVerb(""), "Choose above")
  for (const d of M.DESTS) assert.ok(M.destGlyph(d).codePointAt(0) >= 0xF0000, d)
  const evil = 'x"; rm -rf ~; echo "'
  assert.deepStrictEqual(M.copyArgv(evil), ["sh", "-c", 'printf %s "$1" | exec wl-copy', "sh", evil])
  const qml = require("fs").readFileSync(path.join(__dirname, "../plugins/omamobile.bubble/VoicePopup.qml"), "utf8")
  assert.ok(/component DestChip/.test(qml) && /component OptionRow/.test(qml))
  assert.ok(/objectName: "destChooser"/.test(qml))
})

test("Ask Claude's answer is shown (it was hidden behind 'Ask the agent on this phone?')", () => {
  const r = M.afterPlan('{"ok":true,"category":"other","answer":"Smokey, Ash or Pebble.","summary":"Smokey, Ash or Pebble.","confirm":true,"text":"cat names"}')
  assert.strictEqual(r.phase, "answer")
  assert.strictEqual(r.message, "Smokey, Ash or Pebble.")
  assert.strictEqual(M.statusText("answer"), "Claude says")
  const n = M.afterPlan('{"ok":true,"category":"other","summary":"Ask the agent on this phone?","confirm":true,"text":"x"}')
  assert.strictEqual(n.phase, "confirm")
  const qml = require("fs").readFileSync(path.join(__dirname, "../plugins/omamobile.bubble/VoicePopup.qml"), "utf8")
  assert.ok(/visible: popup\.phase === "answer"[\s\S]{0,200}label: "Copy"/.test(qml))
})

test("Ask Claude never looks hung: a counter, Stop, a guard past the router's limit", () => {
  assert.strictEqual(M.askStatus(0), "Asking Claude… 0 s")
  assert.strictEqual(M.askStatus(41.7), "Asking Claude… 41 s")
  assert.ok(/half a minute/.test(M.askNote(3)))
  assert.ok(/Stop ends it/.test(M.askNote(30)))
  assert.ok(/limit is 90 s/.test(M.askNote(75)))
  assert.ok(M.ASK_GUARD_MS > M.ASK_LIMIT_S * 1000)
  assert.ok(M.TRANSCRIBE_GUARD_MS > 60000)
  assert.ok(/mic may not be recording/.test(M.NOTHING_HEARD))
  const route = require("fs").readFileSync(path.join(__dirname, "../bin/omamobile-bubble-route"), "utf8")
  assert.ok(new RegExp("ASK_TIMEOUT = " + M.ASK_LIMIT_S + "\\b").test(route), "popup and router agree on the limit")
  const qml = require("fs").readFileSync(path.join(__dirname, "../plugins/omamobile.bubble/VoicePopup.qml"), "utf8")
  assert.ok(/objectName: "stopAsk"/.test(qml))
  assert.ok(/function stopAsk\(\)[\s\S]{0,200}planProc\.running = false/.test(qml))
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
