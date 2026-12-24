// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "omamobile.voice" as V

// See test/voice-once.
ShellRoot {
  id: t
  property int step: 0
  function ok(good, what) { console.log((good ? "GOOD " : "BAD ") + what) }
  FileView { id: vox; path: Quickshell.env("XDG_RUNTIME_DIR") + "/voxtype/state"; printErrors: false }
  FileView { id: words; path: Quickshell.env("XDG_RUNTIME_DIR") + "/omamobile-voice.txt"; printErrors: false }
  FileView { id: copied; path: Quickshell.env("COPIED"); blockLoading: true; printErrors: false }
  function count() { copied.reload(); copied.waitForJob(); return copied.text().split("copied").length - 1 }
  function find(item, name) {
    if (item.objectName === name) return item
    for (var i = 0; i < item.children.length; i++) { var f = t.find(item.children[i], name); if (f) return f }
    return null
  }
  function texts(item, out) {
    if (!item.visible) return out
    if (item.textFormat !== undefined && item.text !== undefined) out.push(item)
    for (var i = 0; i < item.children.length; i++) t.texts(item.children[i], out)
    return out
  }

  FloatingWindow {
    implicitWidth: 480; implicitHeight: 1040; color: "black"
    Item { id: screen; anchors.fill: parent; V.Voice { id: voice; anchors.fill: parent } }
  }

  property int before: 0
  readonly property var steps: [
    [1500, function() { voice.start() }],
    [300, function() { vox.setText("recording\n") }],
    [700, function() { voice.choose("copy"); words.setText("one two three\n"); vox.setText("transcribing\n") }],
    [700, function() { vox.setText("idle\n") }],
    [4000, function() { t.ok(t.count() === 1, "one recording, delivered " + t.count() + " times"); t.before = t.count(); voice.reset(); voice.start() }],
    [300, function() { vox.setText("recording\n") }],
    [700, function() { voice.choose("copy"); words.setText("not this\n"); vox.setText("transcribing\n") }],
    [600, function() { vox.setText("idle\n") }],
    [500, function() { voice.cancel() }],
    [2000, function() { t.ok(t.count() === t.before, "cancelled while its words were read: not delivered"); if (voice.searches === undefined) { t.step = 99; return } voice.open('{"page":"searches"}') }],
    [1500, function() {
      var all = t.texts(t.find(screen, "voiceSearches"), []), s = all.map(function(x) { return x.text }).join("|")
      t.ok(s.indexOf("<b>330</b>") >= 0 && all.every(function(x) { return x.textFormat === Text.PlainText }), "the page shows markup as text")
      t.ok(s.indexOf("Searching") >= 0 && s.indexOf("Stop") >= 0 && s.indexOf("Ask more") >= 0, "one at work with Stop, one done with Ask more")
      t.ok(!t.find(screen, "voiceSettings").visible, "not the settings beside it")
      if (Quickshell.env("SHOTS")) screen.grabToImage(function(r) { r.saveToFile(Quickshell.env("SHOTS") + "/searches.png") })
      voice.askMore("a")
      t.ok(voice.jobTarget === "a" && voice.dest === "do" && voice.phase === "starting", "Ask more listens for that search")
    }],
    [500, function() { voice.cancel(); t.ok(voice.jobTarget === "", "and a cancel forgets it") }]
  ]
  Timer {
    id: next
    interval: t.steps[0][0]
    running: true
    onTriggered: {
      t.steps[t.step][1]()
      t.step++
      if (t.step >= t.steps.length) { console.log("DONE"); Qt.quit(); return }
      next.interval = t.steps[t.step][0]
      next.restart()
    }
  }
}
