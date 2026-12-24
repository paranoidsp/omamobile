// SPDX-License-Identifier: MIT
// Folders on the home screen under a finger (test/home-folders runs this).
import QtQuick
import QtTest
import "home"

Item {
  id: view
  width: 412
  height: 892

  HomeHarness { id: home; width: 412; height: 892 }

  TestCase {
    id: test
    name: "HomeFolders"
    when: windowShown

    function app(id, a, x, y) { return { id: id, kind: "app", app: a, x: x, y: y, w: 1, h: 1 } }
    function folder(id, name, apps, x, y) { return { id: id, kind: "folder", name: name, apps: apps, x: x, y: y, w: 1, h: 1 } }
    function lay(first, second) {
      home.layout = { version: 1, grid: { columns: 4, rows: 6 }, home: 0, nextId: 50,
                      pages: [{ items: first }].concat(second ? [{ items: second }] : []) }
      settle()
    }
    function settle() { waitForRendering(home, 200); wait(30) }
    // The middle of a cell, moved by (dx, dy) cells.
    function at(x, y, dx, dy) {
      var g = home.viewLayout.grid
      return Qt.point((x + 0.5 + (dx || 0)) * home.pages.width / g.columns, (y + 0.5 + (dy || 0)) * home.pages.height / g.rows)
    }
    function what(x, y) {
      var hit = home.layout.pages[home.currentPage].items.filter(function(i) { return i.x === x && i.y === y })[0]
      return !hit ? "" : hit.kind === "folder" ? hit.name + ":" + hit.apps.join("") : hit.app
    }
    function moveFinger(t, from, to) {
      for (var i = 1; i <= 8; i++) {
        t.move(0, view, from.x + (to.x - from.x) * i / 8, from.y + (to.y - from.y) * i / 8).commit()
        wait(20)
      }
    }
    function holdAndDrag(from, to, before) {
      var t = touchEvent(view)
      t.press(0, view, from.x, from.y).commit()
      wait(800)
      // Edit mode's toolbar has made the page lower by now: where to go is
      // asked only then.
      if (typeof to === "function") to = to()
      moveFinger(t, from, to)
      if (before) before()
      t.release(0, view, to.x, to.y).commit()
      settle()
    }
    function drag(from, to) {
      var t = touchEvent(view)
      t.press(0, view, from.x, from.y).commit()
      moveFinger(t, from, to)
      t.release(0, view, to.x, to.y).commit()
      settle()
    }
    function tap(p) {
      var t = touchEvent(view)
      t.press(0, view, p.x, p.y).commit()
      t.release(0, view, p.x, p.y).commit()
      settle()
    }
    function middle(item) { return item.mapToItem(view, item.width / 2, item.height / 2) }
    function inFolder(n) { return middle(findChild(home, "folderTiles").children[n]) }

    function init() {
      home.width = 412
      home.height = 892
      home.setEditing(false)
      home.sheet = ""
      home.notice = ""
      home.undoRemoved = null
      home.undoLayout = null
      home.installed = ["x", "y", "z", "k", "m"]
      home.launched = []
      lay([])
      home.goToPage(0, false)
    }

    function test_hold_and_drop_in_one_motion_makes_a_folder() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 2, 1)])
      holdAndDrag(at(0, 0), function() { return at(2, 1) })
      compare(what(2, 1), "Folder:yx")
      compare(what(0, 0), "")
      compare(home.launched, [])
      verify(home.editing, "a hold is edit mode, as before")
      var chip = findChild(home, "notice")
      verify(chip.visible && chip.canUndo)
      home.undoRemove()
      compare(what(2, 1), "y")
      compare(what(0, 0), "x")
    }

    // The rows move up under the finger as the toolbar comes: a hold with a
    // little tremble is still no drag.
    function test_a_hold_moves_nothing() {
      lay([app("a1", "x", 1, 4), app("a2", "y", 1, 5)])
      var p = at(1, 4), t = touchEvent(view)
      t.press(0, view, p.x, p.y).commit()
      wait(800)
      verify(home.editing)
      for (var i = 0; i < 4; i++) { t.move(0, view, p.x + (i % 2 ? 4 : 0), p.y + 3).commit(); wait(20) }
      t.release(0, view, p.x, p.y + 3).commit()
      settle()
      compare(what(1, 4), "x")
      compare(what(1, 5), "y")
    }

    function test_hold_and_drag_from_a_low_row() {
      lay([app("a1", "x", 1, 5), app("a2", "y", 2, 2)])
      holdAndDrag(at(1, 5), function() { return at(2, 2) })
      compare(what(2, 2), "Folder:yx", "the app is under the finger, wherever the rows went")
    }

    function test_drag_in_edit_mode_makes_and_joins() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 2, 1), app("a3", "z", 3, 3)])
      home.setEditing(true)
      settle()
      drag(at(0, 0), at(2, 1))
      compare(what(2, 1), "Folder:yx")
      drag(at(3, 3), at(2, 1, 0.4, 0.3))
      compare(what(2, 1), "Folder:yxz", "a folder takes an app anywhere on its cell")
    }

    function test_off_the_middle_the_two_swap() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 2, 1)])
      home.setEditing(true)
      settle()
      drag(at(0, 0), at(2, 1, 0.42, 0))
      compare(what(2, 1), "x")
      compare(what(0, 0), "y")
    }

    function test_a_folder_moves_and_is_removed_like_an_app() {
      lay([folder("f1", "F", ["x", "y"], 1, 1), app("a2", "z", 2, 1)])
      home.setEditing(true)
      settle()
      drag(at(1, 1), at(2, 1))
      compare(what(2, 1), "F:xy", "onto an app: they swap")
      compare(what(1, 1), "z")
      drag(at(2, 1), at(0, 4))
      compare(what(0, 4), "F:xy")
      home.removeItem("f1")
      compare(what(0, 4), "")
      compare(home.notice, "Folder removed")
      home.undoRemove()
      compare(what(0, 4), "F:xy")
    }

    function test_a_folder_goes_to_the_next_page() {
      lay([folder("f1", "F", ["x", "y"], 3, 1)], [app("a2", "z", 1, 1)])
      home.setEditing(true)
      settle()
      drag(at(3, 1), Qt.point(411, at(3, 1).y))
      compare(home.currentPage, 0)
      compare(what(3, 1), "F:xy", "not past the edge: it stays")
      home.moveItem("f1", 1, 0, 1)
      compare(home.currentPage, 1)
      compare(what(0, 1), "F:xy")
    }

    function test_tap_opens_and_an_app_in_it_starts() {
      lay([folder("f1", "F", ["x", "y"], 1, 1)])
      tap(at(1, 1))
      compare(home.sheet, "folder")
      verify(findChild(home, "folderPanel").visible)
      tap(inFolder(1))
      compare(home.launched, ["y"])
      compare(home.sheet, "", "and the folder closes")
    }

    function test_an_uninstalled_app_is_not_shown_but_kept() {
      lay([folder("f1", "F", ["x", "gone", "y"], 1, 1)])
      tap(at(1, 1))
      compare(home.view.apps, ["x", "y"])
      home.installed = ["x", "gone", "y"]
      compare(home.view.apps, ["x", "gone", "y"], "it came back")
    }

    function test_drag_out_to_the_page() {
      lay([folder("f1", "F", ["x", "y", "z"], 1, 1)])
      tap(at(1, 1))
      var ghost = findChild(home, "carriedApp"), panel = findChild(home, "folderPanel")
      holdAndDrag(inFolder(0), at(3, 5), function() {
        verify(ghost.visible, "the app follows the finger")
        compare(panel.opacity, 0, "the page shows under it")
        compare(home.folderPreview.x, 3)
        compare(home.folderPreview.y, 5)
      })
      compare(home.sheet, "")
      compare(what(3, 5), "x")
      compare(what(1, 1), "F:yz")
      compare(home.launched, [])
      compare(home.folderPreview, null)
      home.undoRemove()
      compare(what(1, 1), "F:xyz")
      compare(what(3, 5), "")
    }

    function test_the_last_one_left_is_an_app_again() {
      lay([folder("f1", "F", ["x", "y"], 1, 1)])
      tap(at(1, 1))
      holdAndDrag(inFolder(0), at(0, 5))
      compare(what(0, 5), "x")
      compare(what(1, 1), "y")
    }

    function test_reorder_in_the_folder() {
      lay([folder("f1", "F", ["x", "y", "z"], 1, 1)])
      tap(at(1, 1))
      holdAndDrag(inFolder(0), inFolder(2))
      compare(what(1, 1), "F:yzx")
      compare(home.sheet, "folder", "it stays open")
    }

    function test_the_name_is_changed_and_kept_by_back() {
      lay([folder("f1", "F", ["x", "y"], 1, 1)])
      tap(at(1, 1))
      tap(middle(findChild(home, "folderName")))
      var field = findChild(home, "folderNameField")
      verify(field.visible)
      field.text = "Work"
      compare(home.backOneLevel(), true)
      compare(what(1, 1), "Work:xy")
      compare(home.sheet, "folder", "the first Back ends the typing")
      home.backOneLevel()
      compare(home.sheet, "")
    }

    function test_a_tap_beside_it_closes() {
      lay([folder("f1", "F", ["x", "y"], 1, 1)])
      tap(at(1, 1))
      tap(Qt.point(20, 20))
      compare(home.sheet, "")
      compare(home.launched, [])
    }

    function test_undo_closes_a_folder_that_is_gone() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 2, 1)])
      home.dropInto("a1", "a2")
      settle()
      tap(at(2, 1))
      compare(home.sheet, "folder")
      home.undoRemove()
      settle()
      compare(home.sheet, "")
    }

    function test_undo_is_over_once_something_else_changes() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 2, 1), app("a3", "z", 3, 3)])
      home.dropInto("a1", "a2")
      home.moveItem("a3", 0, 0, 5)
      compare(home.undoLayout, null)
      compare(home.undoRemove(), "none")
      compare(what(0, 5), "z")
    }

    function test_on_its_side_it_opens_and_starts_apps_only() {
      lay([folder("f1", "F", ["x", "y"], 1, 1)])
      home.width = 892
      home.height = 412
      settle()
      tap(at(1, 1))
      compare(home.sheet, "folder")
      var panel = findChild(home, "folderPanel")
      verify(panel.y >= 0 && panel.height <= home.view.height, "it fits")
      holdAndDrag(inFolder(0), Qt.point(860, 300))
      compare(what(1, 1), "F:xy", "nothing is taken out")
      tap(inFolder(0))
      compare(home.launched, ["x"])
    }

    function test_a_tap_and_a_plain_move_still_work() {
      lay([app("a1", "x", 0, 0)])
      tap(at(0, 0))
      compare(home.launched, ["x"])
      holdAndDrag(at(0, 0), function() { return at(2, 3) })
      compare(what(2, 3), "x")
      compare(home.launched, ["x"], "a hold starts nothing")
    }

    function test_the_command_moves_with_one_undo() {
      lay([app("a1", "x", 0, 0), app("a2", "y", 1, 0)], [app("a3", "z", 0, 0)])
      compare(home.addFolder(JSON.stringify({ name: "Google", apps: ["x", "z", "k"], move: true })), "made 3 2")
      compare(home.keepBeforeMove, true, "the file is copied before it is saved")
      compare(what(0, 0), "Google:xzk")
      compare(home.layout.pages[1].items.length, 0)
      home.undoRemove()
      compare(what(0, 0), "x")
      compare(home.layout.pages[1].items[0].app, "z")
    }

    function test_the_command_adds_and_does_not_disturb() {
      lay([app("a1", "x", 0, 0)], [app("a2", "y", 0, 0)])
      compare(home.addFolder(JSON.stringify({ name: "Google", apps: ["App x", ["nope", "App z"], "App q"] })), "made 2")
      compare(what(1, 0), "Google:xz")
      compare(what(0, 0), "x")
      compare(home.addFolder(JSON.stringify({ name: "Google", apps: ["App x", "App k"] })), "added 1")
      compare(home.addFolder(JSON.stringify({ name: "Google", apps: ["App x"] })), "same 0")
      compare(home.addFolder("nonsense"), "bad")
      home.installed = []
      compare(home.addFolder(JSON.stringify({ name: "Other", apps: ["App x"] })), "wait")
    }
  }
}
