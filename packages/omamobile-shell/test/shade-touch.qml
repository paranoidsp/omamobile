// SPDX-License-Identifier: MIT
// The quick-settings shade's rows under a finger (test/shade-touch runs
// this): NotificationRow.qml in a list built as the shade builds it (a
// Flickable over a Column of a Repeater), with a stand-in for the sheet that
// records what the rows ask of it and forgets as QuickSettings.qml does.
import QtQuick
import QtTest
import "quicksettings/NotificationsModel.js" as NotificationsModel
import "quicksettings"

Item {
  id: top
  width: 412
  height: 892

  QtObject {
    id: sheet
    property color foreground: "#c0caf5"
    property double nowMs: Date.now()
    property var notifications: []
    property var opened: []
    property var forgotten: []
    property var replied: []
    property var openGroups: ({})
    readonly property var view: NotificationsModel.rows(notifications, openGroups)
    function answerable(entry) { return entry.app === "Messages" }
    function replyTo(entry) { replied = replied.concat([entry.key]) }
    function toggleGroup(id) {
      var next = Object.assign({}, openGroups)
      if (next[id]) delete next[id]; else next[id] = true
      Qt.callLater(function() { sheet.openGroups = next })
    }
    function forgetGroup(id) {
      NotificationsModel.groups(notifications).forEach(function(g) {
        if (g.id === id) g.entries.forEach(function(e) { sheet.forgetNotification(e) })
      })
    }
    function openNotification(entry) { opened = opened.concat([entry.key]) }
    function forgetNotification(entry) {
      forgotten = forgotten.concat([entry.file])
      Qt.callLater(function() { sheet.notifications = NotificationsModel.without(sheet.notifications, entry.key) })
      return true
    }
  }

  Flickable {
    id: list
    x: 16
    y: 100
    width: 380
    height: 300
    contentWidth: width
    contentHeight: rows.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    clip: true

    Column {
      id: rows
      width: list.width
      spacing: 4

      Repeater {
        id: repeater
        model: sheet.view
        delegate: NotificationRow {
          host: sheet
          entry: modelData.entry
          more: modelData.more
          last: modelData.last
          group: modelData.group
          width: rows.width
          swipeEnabled: !list.moving
        }
      }
    }
  }

  TestCase {
    id: test
    name: "ShadeTouch"
    when: windowShown

    function fill(n) {
      var lines = []
      for (var i = 0; i < n; i++)
        lines.push(JSON.stringify({ id: i + 1, originalId: i + 1, app: "app" + i, summary: "Note " + i,
                                    body: "Body of note " + i + " that runs on to a second line of text",
                                    execArgv: JSON.stringify(["omarchy-launch-" + i]), urgency: 1,
                                    timestamp: 1760000000000 + i * 1000 }))
      sheet.notifications = NotificationsModel.parse(lines.join("\n"))
      sheet.opened = []
      sheet.forgotten = []
      list.contentY = 0
      tryCompare(repeater, "count", n)
      waitForRendering(list)
    }

    function rowAt(i) { return repeater.itemAt(i) }

    // A finger from (x, y) on the row, moved by (dx, dy) in steps.
    function drag(item, x, y, dx, dy, steps, stepMs) {
      var t = touchEvent(top)
      var p = item.mapToItem(top, x, y)
      t.press(0, top, p.x, p.y).commit()
      for (var s = 1; s <= steps; s++) {
        wait(stepMs)
        t.move(0, top, p.x + dx * s / steps, p.y + dy * s / steps).commit()
      }
      wait(stepMs)
      t.release(0, top, p.x + dx, p.y + dy).commit()
    }

    function test_a_tap_runs_the_rows_action() {
      fill(3)
      var row = rowAt(1)
      var t = touchEvent(top)
      var p = row.mapToItem(top, row.width / 2, row.height / 2)
      t.press(0, top, p.x, p.y).commit()
      t.release(0, top, p.x, p.y).commit()
      tryVerify(function() { return sheet.opened.length === 1 })
      compare(sheet.opened[0], row.entry.key)
      compare(sheet.forgotten.length, 0)
      compare(row.swipeOffset, 0)
    }

    function named(item, name) {
      if (item.objectName === name) return item
      for (var i = 0; i < item.children.length; i++) {
        var found = named(item.children[i], name)
        if (found) return found
      }
      return null
    }

    function tap(item) {
      var p = item.mapToItem(top, item.width / 2, item.height / 2)
      mouseClick(top, p.x, p.y)
    }

    function test_an_apps_messages_fold_unfold_answer_and_go_together() {
      fill(1)
      sheet.replied = []
      sheet.notifications = NotificationsModel.parse([1, 2, 3].map(function(i) {
        return JSON.stringify({ id: i, originalId: i, app: i === 2 ? "Maps" : "Messages", summary: "S" + i, body: "B", timestamp: 1760000000000 + i })
      }).join("\n"))
      tryCompare(repeater, "count", 2)
      waitForRendering(list)
      verify(!named(rowAt(1), "reply").visible, "only a message can be answered")
      tap(named(rowAt(0), "reply"))
      compare(sheet.replied.length, 1)
      compare(sheet.opened.length, 0, "the button is not also a tap on the row")
      tap(named(rowAt(0), "unfold"))
      tryCompare(repeater, "count", 3)
      waitForRendering(list)
      tap(named(rowAt(1), "clearGroup"))
      tryCompare(repeater, "count", 1)
      compare(sheet.forgotten.length, 2)
      sheet.openGroups = ({})
    }

    function test_a_swipe_takes_one_notification_away() {
      fill(3)
      var row = rowAt(0)
      var key = row.entry.key, file = row.entry.file
      drag(row, 40, row.height / 2, 260, 0, 12, 16)
      tryVerify(function() { return sheet.forgotten.length === 1 }, 2000)
      compare(sheet.forgotten[0], file)
      tryCompare(repeater, "count", 2)
      compare(sheet.opened.length, 0, "the swipe didn't also tap")
      for (var i = 0; i < repeater.count; i++) verify(rowAt(i).entry.key !== key)
    }

    function test_a_swipe_that_starts_on_a_button_takes_it_away() {
      fill(1)
      sheet.replied = []
      sheet.notifications = NotificationsModel.parse(JSON.stringify({ id: 1, originalId: 1, app: "Messages", summary: "S", body: "B", timestamp: 1760000000001 }))
      tryCompare(repeater, "count", 1)
      waitForRendering(list)
      var button = named(rowAt(0), "reply")
      verify(button.visible)
      drag(button, button.width / 2, button.height / 2, 260, 0, 12, 16)
      tryVerify(function() { return sheet.forgotten.length === 1 }, 2000)
      compare(sheet.replied.length, 0, "the swipe didn't also press Reply")
      compare(sheet.opened.length, 0, "the swipe didn't also tap")
    }

    function test_a_swipe_left_also_takes_it_away() {
      fill(2)
      var row = rowAt(1)
      var file = row.entry.file
      drag(row, row.width - 40, row.height / 2, -260, 0, 12, 16)
      tryVerify(function() { return sheet.forgotten.length === 1 }, 2000)
      compare(sheet.forgotten[0], file)
    }

    function test_the_gap_closes_as_it_goes() {
      fill(3)
      var row = rowAt(0)
      var below = rowAt(1)
      var start = below.y
      drag(row, 40, row.height / 2, 260, 0, 12, 16)
      tryVerify(function() { return row.fold < 1 }, 1000, "the row folds")
      tryVerify(function() { return sheet.forgotten.length === 1 }, 2000)
      tryCompare(repeater, "count", 2)
      tryVerify(function() { return rowAt(0).y < start }, 1000, "the next row moves up")
    }

    function test_a_short_swipe_springs_back() {
      fill(3)
      var row = rowAt(0)
      drag(row, 40, row.height / 2, 80, 0, 16, 40)
      tryCompare(row, "swipeOffset", 0, 1000)
      wait(300)
      compare(sheet.forgotten.length, 0)
      compare(sheet.opened.length, 0, "nor is it a tap")
      compare(repeater.count, 3)
      verify(!row.dismissing)
    }

    function test_a_vertical_drag_scrolls_the_list() {
      fill(8)
      verify(list.contentHeight > list.height, "more rows than fit")
      var row = rowAt(1)
      drag(row, row.width / 2, row.height / 2, 0, -180, 12, 16)
      tryVerify(function() { return list.contentY > 40 }, 1000, "the list scrolled")
      wait(400)
      compare(sheet.forgotten.length, 0)
      compare(sheet.opened.length, 0)
      for (var i = 0; i < repeater.count; i++) compare(rowAt(i).swipeOffset, 0)
    }
  }
}
