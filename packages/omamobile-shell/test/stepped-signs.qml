import QtQuick
import QtTest
import "../plugins/omamobile.quicksettings" as QS

// GlyphButton's spinner: it turns while spinning, a few steps a second, and stands upright again afterwards.
// TestCase itself is invisible, so the button stands beside it
Item {
  width: 100; height: 100
  QS.GlyphButton { id: b; glyph: "x"; width: 60; height: 60 }
  TestCase {
  name: "stepped-signs"
  when: windowShown
  function textItem() {
    for (const c of b.children) if (c.text === "x") return c
    return null
  }
  function test_spins_in_steps_and_rests() {
    const t = textItem()
    verify(t !== null)
    var seen = [t.rotation]
    b.spinning = true
    for (var i = 0; i < 20; i++) { wait(50); if (seen[seen.length - 1] !== t.rotation) seen.push(t.rotation) }
    verify(seen.length >= 4, "it turns: " + seen)
    verify(seen.length <= 9, "in steps, not at every frame: " + seen.length)
    b.spinning = false
    compare(t.rotation, 0)
  }
  }
}
