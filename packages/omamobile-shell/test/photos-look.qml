// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell

ShellRoot {
  id: shell
  FloatingWindow {
    id: win
    implicitWidth: 1040
    implicitHeight: 1040
    color: "black"
    Item {
      id: screen
      width: 480; height: 1000
      Photos { id: photos; anchors.fill: parent }
    }
  }
  TestEvent { id: finger }

  function all(name, item, out) {
    out = out || []
    item = item || photos
    if (item.objectName === name && item.visible) out.push(item)
    for (var i = 0; i < item.children.length; i++) all(name, item.children[i], out)
    return out
  }
  function tap(item) { finger.mouseClick(item, item.width / 2, item.height / 2, Qt.LeftButton, Qt.NoModifier, 0) }
  function cell(n) {
    return all("cell").filter(function(c) { return c.modelData === n })[0]
  }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) { screen.grabToImage(function(r) { r.saveToFile(Quickshell.env("OUT") + "/photos-" + name + ".png") }) }

  function seen() { var l = all("pages")[0], it = l.itemAt(l.contentX + l.width / 2, 1); return it ? it.modelData.path : "" }
  function right() { return seen() === photos.pictures[photos.viewing].path }
  function small() { return Object.keys(photos.thumbs).filter(function(k) { return photos.thumbs[k] }).length }

  property var total: 0
  property string first: ""
  property var steps: [
    function() { total = photos.pictures.length; check("14 pictures and films, newest first (" + total + ")", total === 14 && /153012/.test(photos.pictures[0].path)); check("an odd name and a broken file are there", photos.pictures.some(function(p) { return /odd #1/.test(p.path) })) },
    // a busy machine takes a while for these
    function() { return small() >= 13 },
    function() { check("small pictures made (" + small() + ")", small() === 13); check("none of the broken file", photos.thumbs[photos.pictures.filter(function(p) { return /20261129/.test(p.path) })[0].path] === "") },
    function() { check("three to a row", photos.columns === 3); shot("grid") },
    function() { screen.width = 1000; screen.height = 460 },
    function() { check("more to a row on its side (" + photos.columns + ")", photos.columns === 6); shot("side") },
    function() { screen.width = 480; screen.height = 1000 },
    function() { first = photos.pictures[2].path; tap(cell(2)) },
    function() { check("a tap opens that picture", photos.viewing === 2 && right()); shot("one") },
    function() { finger.mousePress(photos, 400, 500, Qt.LeftButton, Qt.NoModifier, 0) },
    function() { finger.mouseMove(photos, 300, 500, 0, Qt.LeftButton, Qt.NoModifier) },
    function() { finger.mouseMove(photos, 60, 500, 0, Qt.LeftButton, Qt.NoModifier) },
    function() { finger.mouseRelease(photos, 60, 500, Qt.LeftButton, Qt.NoModifier, 0) },
    function() {},
    function() { check("a swipe shows the next (" + photos.viewing + ")", photos.viewing === 3 && right()) },
    function() { tap(all("delete")[0]) },
    function() { check("deleted, the next one is up", photos.pictures.length === total - 1 && photos.viewing === 3 && right()); shot("deleted") },
    function() { tap(all("undo")[0]) },
    function() {},
    function() { check("undo brings it back", photos.pictures.length === total && right()) },
    function() { screen.width = 1000; screen.height = 460 },
    function() { check("turned, the same picture is up", right()); shot("one-side"); screen.width = 480; screen.height = 1000 },
    function() { check("and back", right()) },
    function() { photos.back(); check("back: the grid", photos.viewing === -1) },
    function() { finger.mousePress(cell(0), 20, 20, Qt.LeftButton, Qt.NoModifier, 0) },
    function() {}, function() {},
    function() { finger.mouseRelease(cell(0), 20, 20, Qt.LeftButton, Qt.NoModifier, 0) },
    function() { tap(cell(4)) },
    function() { check("a long press selects, a tap adds", photos.chosen.length === 2); shot("selected") },
    function() { tap(all("share")[0]) },
    function() { tap(all("delete")[0]) },
    function() {},
    function() { check("two deleted", photos.pictures.length === total - 2 && !photos.selecting); photos.back() },
    function() { console.log("DONE"); Qt.quit() }
  ]
  property int at: 0
  property int tries: 0
  Timer { interval: 450; running: photos.loaded; repeat: true; onTriggered: { var s = shell.steps[shell.at]; if (s && s() === false && shell.tries++ < 60) return; shell.tries = 0; shell.at++ } }
}
