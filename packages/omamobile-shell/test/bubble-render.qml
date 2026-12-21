// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import "omamobile.bubble" as B

// Offscreen shots of the bubble v2 popup (test/bubble-render): each phase set by hand on the real
// VoicePopup.qml at the phone's 450x1000 logical px, saved as a PNG with the card's and the buttons'
// geometry printed for the checks. Then it quits.
ShellRoot {
  id: harness
  readonly property string outDir: Quickshell.env("BUBBLE_OUT")
  readonly property string theme: Quickshell.env("BUBBLE_THEME")
  readonly property var shots: ["listening", "review", "review-chooser", "unmatched", "asking", "answer", "confirm-call", "confirm-feedback", "error", "done"]
  property int index: -1

  FloatingWindow {
    implicitWidth: 450
    implicitHeight: 1000
    color: "black"
    Item {
      id: screen
      width: 450
      height: 1000
      Rectangle { anchors.fill: parent; color: Commons.Color.background
        Column { x: 16; y: 70; spacing: 12
          Repeater { model: 8
            Rectangle { required property int index; width: 200 + (index % 3) * 50; height: 44; color: index % 2 ? Commons.Color.accent : Commons.Color.muted; opacity: 0.5 } } } }
      B.VoicePopup { id: popup; anchors.fill: parent; agentOpen: true }
    }
  }

  function rectOf(item) {
    var p = item.mapToItem(screen, 0, 0)
    return { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(item.width), h: Math.round(item.height) }
  }
  function describe(item, out) {
    if (!item || !item.visible || item.opacity === 0) return out
    if (item.objectName) out.parts[item.objectName] = harness.rectOf(item)
    if (item.label !== undefined && item.primary !== undefined) out.buttons.push(Object.assign({ label: String(item.label) }, harness.rectOf(item)))
    for (var i = 0; i < item.children.length; i++) harness.describe(item.children[i], out)
    return out
  }
  function findEditor(item) {
    if (!item) return null
    if (item.objectName === "editor") return item
    for (var i = 0; i < item.children.length; i++) { var e = findEditor(item.children[i]); if (e) return e }
    if (item.contentItem) return findEditor(item.contentItem)
    return null
  }

  function next() {
    harness.index++
    if (harness.index >= harness.shots.length) { Qt.quit(); return }
    var s = harness.shots[harness.index]
    popup.plan = null; popup.message = ""; popup.partial = ""; popup.url = ""; popup.dest = "command"; popup.chooserOpen = false
    var ed = harness.findEditor(popup)
    if (s === "listening") {
      popup.listenStart = Date.now() - 7000; popup.elapsed = 7
      popup.partial = "turn on do not disturb until the meeting ends and"
      popup.phase = "listening"
    } else if (s === "review") {
      popup.phase = "review"
      if (ed) ed.text = "Call Ramya and tell her I'm running late"
    } else if (s === "review-chooser") {
      popup.phase = "review"
      popup.dest = "ask"
      popup.chooserOpen = true
      if (ed) ed.text = "what's a good name for a cat"
    } else if (s === "unmatched") {
      popup.plan = { ok: true, category: "unmatched", text: "what's a good name for a cat" }
      popup.message = "\u201cwhat's a good name for a cat\u201d\nNo phone command matches. Choose what to do with the words; nothing was sent yet."
      popup.dest = ""; popup.chooserOpen = true
      popup.phase = "unmatched"
    } else if (s === "asking") {
      popup.askStart = Date.now() - 23000
      popup.phase = "asking"
      popup.askElapsed = 23
    } else if (s === "answer") {
      popup.plan = { ok: true, category: "other", answer: "Some good names for a grey cat: Smokey, Ash, Pebble, Storm, Nimbus or Ghost.", confirm: true, text: "what is a good name for a grey cat" }
      popup.message = popup.plan.answer
      popup.phase = "answer"
    } else if (s === "confirm-call") {
      popup.plan = { ok: true, category: "phone", tool: "call", confirm: true, name: "Testy McTestface", number: "+15550100199" }
      popup.message = "Call Testy McTestface (+15550100199)?"
      popup.phase = "confirm"
    } else if (s === "confirm-feedback") {
      popup.plan = { ok: true, category: "feedback", confirm: true, draft: { repo: "paranoidsp/mobile-os", title: "Keyboard too small in landscape",
        labels: ["feedback", "bug", "device:op7"], body: "## What the owner said\n\nthe keyboard is too small in landscape\n\n## Debug info\n\n- Device: OnePlus 7\n- Kernel: 7.0.0-r10\n- Packages:\n  - `omamobile-shell 0.2.182-1.15`\n- Failed units: none\n" } }
      popup.message = "File this as an issue on paranoidsp/mobile-os?"
      popup.phase = "confirm"
    } else if (s === "error") {
      popup.plan = { ok: false, refused: true }
      popup.message = "more than one contact matches arun: Arun Kumar, Arun Shah"
      popup.phase = "error"
    } else {
      popup.plan = { ok: true, category: "phone", tool: "setting" }
      popup.message = "Done."
      popup.phase = "done"
    }
    settle.restart()
  }
  Timer { id: settle; interval: 900; onTriggered: harness.capture() }
  function capture() {
    var s = harness.shots[harness.index]
    var out = harness.describe(popup, { parts: {}, buttons: [] })
    console.log("geometry " + s + " " + screen.width + "x" + screen.height + " " + JSON.stringify(out))
    var png = harness.outDir + "/bubble-" + s + "-" + harness.theme + ".png"
    screen.grabToImage(function(result) { result.saveToFile(png); console.log("shot " + png); Qt.callLater(harness.next) })
  }
  Timer { interval: 800; running: true; onTriggered: harness.next() }
}
