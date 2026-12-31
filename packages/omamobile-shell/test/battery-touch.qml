// SPDX-License-Identifier: MIT
// The Battery tab's graph under a finger (test/battery-touch runs this).
import QtQuick
import QtTest
import "fixture.js" as Fixture
import "sysmon/BatteryModel.js" as Model
import "sysmon"

Item {
  id: top
  width: 480
  height: 900

  Flickable {
    id: page
    x: 20
    y: 60
    width: 440
    height: 780
    contentHeight: view.contentHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    BatteryView { id: view; width: page.width; timeline: Fixture.DAY }
  }

  SignalSpy { id: asked; target: view; signalName: "rangeAsked" }
  SignalSpy { id: limitAsked; target: view; signalName: "limitAsked" }

  TestCase {
    id: test
    name: "BatteryTouch"
    when: windowShown

    function init() {
      view.timeline = Fixture.DAY
      view.clearChoice()
      view.list = "parts"
      page.contentY = 0
      wait(60)
    }

    // A point on the graph: `f` of its width, `v` of its height.
    function on(f, v) {
      var g = findChild(view, "graphTouch")
      return g.mapToItem(top, g.width * f, g.height * (v === undefined ? 0.4 : v))
    }
    function drag(a, b) {
      var t = touchEvent(top), n = 14
      t.press(0, top, a.x, a.y).commit()
      for (var i = 1; i <= n; i++) { wait(16); t.move(0, top, a.x + (b.x - a.x) * i / n, a.y + (b.y - a.y) * i / n).commit() }
      wait(16)
      t.release(0, top, b.x, b.y).commit()
      wait(30)
    }
    function tap(p) {
      var t = touchEvent(top)
      t.press(0, top, p.x, p.y).commit()
      wait(30)
      t.release(0, top, p.x, p.y).commit()
      wait(30)
    }
    function at(f) { return Fixture.DAY.from + f * 86400 }
    function near(a, b, what) { verify(Math.abs(a - b) <= 1000, what + ": " + Math.round((a - b) / 60) + " min off") }

    function test_a_tap_takes_the_stretch_between_two_plugs() {
      tap(on(0.9))
      verify(view.chosen)
      var s = Model.stretchAt(Fixture.DAY, at(0.9))
      compare(view.selFrom, s.from); compare(view.selTo, s.to)
      tap(on(0.9))
      verify(!view.chosen, "a second tap shows everything again")
      drag(on(0.6), on(0.8))
      tap(on(0.7))
      verify(!view.chosen, "and so does a tap inside a stretch that was dragged")
    }

    function test_a_sideways_drag_chooses_freely() {
      drag(on(0.6), on(0.8))
      verify(view.chosen)
      near(view.selFrom, at(0.6), "start"); near(view.selTo, at(0.8), "end")
      compare(page.contentY, 0, "the page stayed")
      drag(on(0.5), on(0.3))
      near(view.selFrom, at(0.3), "backwards, start"); near(view.selTo, at(0.5), "backwards, end")
    }

    function test_a_slanted_sideways_drag_keeps_the_graph() {
      drag(on(0.55, 0.2), on(0.85, 0.5))
      verify(view.chosen)
      near(view.selTo, at(0.85), "end")
      compare(page.contentY, 0)
    }

    function test_up_and_down_scrolls_and_chooses_nothing() {
      verify(page.contentHeight > page.height + 50, "there is something to scroll")
      var a = on(0.5, 0.9)
      drag(a, { x: a.x + 14, y: a.y - 160 })
      verify(page.contentY > 40, "scrolled to " + page.contentY)
      verify(!view.chosen, "nothing chosen")
    }

    function test_scrolling_from_a_handle_leaves_the_choice() {
      drag(on(0.6), on(0.8))
      var from = view.selFrom, to = view.selTo, a = on(0.8, 0.9)
      drag(a, { x: a.x + 6, y: a.y - 160 })
      verify(page.contentY > 40)
      compare(view.selFrom, from); compare(view.selTo, to)
    }

    function test_the_handles_adjust_the_stretch() {
      drag(on(0.6), on(0.8))
      var from = view.selFrom
      drag(on(0.8), on(0.9))
      compare(view.selFrom, from, "the other end stays")
      near(view.selTo, at(0.9), "end")
      drag(on(0.6), on(0.7))
      near(view.selFrom, at(0.7), "start")
      drag(on(0.7), on(0.99))
      verify(view.selTo > view.selFrom, "one handle can't pass the other")
    }

    function test_the_numbers_follow_the_stretch() {
      var all = view.stretch.used
      drag(on(0.6), on(0.8))
      verify(view.stretch.used > 0 && view.stretch.used < all)
      tap(function() { var b = findChild(view, "clearChoice"); return b.mapToItem(top, b.width / 2, b.height / 2) }())
      compare(view.stretch.used, all)
    }

    // Everything below the graph is for the chosen stretch: no text on the page may stay the same by accident.
    function texts(item, out) {
      if (!item.visible) return out
      if (item.text !== undefined && item.text !== "") out.push(String(item.text))
      for (var i = 0; i < item.children.length; i++) texts(item.children[i], out)
      return out
    }
    function test_the_watts_follow_the_stretch() {
      var power = findChild(view, "power")
      verify(power && power.visible)
      var top = findChild(view, "powerTop"), whole = texts(top, []).join("|"), parts = texts(findChild(view, "powerStates"), []).join("|")
      drag(on(0.6), on(0.8))
      wait(60)
      verify(texts(top, []).join("|") !== whole, whole)
      verify(texts(findChild(view, "powerStates"), []).join("|") !== parts, parts)
      compare(view.watts.s <= view.selTo - view.selFrom + 60, true)
      verify(power.mapToItem(view, 0, 0).y > findChild(view, "batteryGraph").y, "the watts stand below the graph they follow")
      view.clearChoice()
      wait(60)
      compare(texts(top, []).join("|"), whole)
      view.timeline = (function() { var t = JSON.parse(JSON.stringify(Fixture.DAY)); delete t.full_mAh; t.buckets.forEach(function(b) { delete b.pw }); return t })()
      verify(!power.visible, "older battery stats: no watts rather than wrong ones")
    }

    // Scrolls to a button, then taps it.
    function press(name) {
      var b = findChild(view, name)
      verify(b, name)
      page.contentY = Math.max(0, Math.min(page.contentHeight - page.height, b.mapToItem(view, 0, 0).y - page.height / 2))
      wait(60)
      tap(b.mapToItem(top, b.width / 2, b.height / 2))
    }

    function test_buttons() {
      asked.clear()
      press("range-h6")
      compare(asked.count, 1); compare(asked.signalArguments[0][0], "h6")
      press("list-apps")
      compare(view.list, "apps")
      var row = findChild(view, "row-system")
      verify(row)
      verify(!findChild(view, "limitButton").visible, "no limit button where none can be set")
    }

    function test_data_per_app_and_its_hours() {
      press("list-data")
      compare(view.list, "data")
      verify(/^Not measured yet/.test(findChild(view, "useNote").text), findChild(view, "useNote").text)
      view.timeline = Fixture.APPS
      wait(60)
      var row = findChild(view, "row-" + view.use.data.rows[0].id)
      verify(row, "the biggest has a row")
      page.contentY = page.contentHeight - page.height
      wait(60)
      tap(row.mapToItem(top, row.width / 2, 20))
      verify(row.open)
      var hours = findChild(row, "hours")
      verify(hours && hours.visible && hours.steps >= 24 && hours.height > 50)
      view.list = "wakes"
      verify(view.use.wake.rows.length > 0)
    }

    function test_new_data_keeps_the_choice_and_an_empty_day_is_fine() {
      drag(on(0.6), on(0.8))
      var from = view.selFrom
      view.timeline = JSON.parse(JSON.stringify(Fixture.DAY))
      compare(view.selFrom, from)
      view.timeline = null
      verify(!view.hasData)
      verify(findChild(view, "batteryEmpty").visible)
    }
  }
}
