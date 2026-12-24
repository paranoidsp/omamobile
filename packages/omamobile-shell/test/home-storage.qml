// SPDX-License-Identifier: MIT
// Home.qml's load, save and backup code (test/home-storage runs this).
import QtQuick
import QtTest

Item {
  width: 10; height: 10
  Component { id: maker; StorageHarness { } }
  TestCase {
    name: "HomeStorage"
    property var home: null
    readonly property string good: '{"version":1,"grid":{"columns":4,"rows":6},"home":0,"nextId":3,"pages":[{"items":[{"id":"a1","kind":"app","app":"x","x":0,"y":0,"w":1,"h":1}]}]}'
    readonly property string unknown: good.replace('"items":[', '"items":[{"id":"q1","kind":"unheardof"},')
    function init() { home = maker.createObject(null) }
    function cleanup() { home.destroy() }
    function read(text) { home.disk.content = text; home.disk.loaded() }
    function items() { return home.layout.pages[0].items.length }
    // An edit, and the save timer running out.
    function edit() { home.commit(JSON.parse(JSON.stringify(home.layout))); home.flush() }

    function saved_only_with_a_copy(text) {
      if (text === "unreadable") { read(good); read("{ broken") } else read(text)
      edit()
      verify(home.bad.running, "the file is copied first")
      compare(home.disk.written.length, 0)
      home.bad.end(1)
      compare(home.disk.written.length, 0, "no copy, no save")
      verify(home.said !== "")
      edit()
      verify(home.bad.running, "the next edit tries again")
      home.bad.end(0)
      compare(home.disk.written.length, 1)
      edit()
      compare(home.disk.written.length, 2, "copied once is enough")
    }
    function test_a_damaged_file() { saved_only_with_a_copy("unreadable") }
    function test_items_it_does_not_know() { saved_only_with_a_copy(unknown) }

    function test_the_copy_before_folders_and_moves() {
      read(good)
      home.layout = JSON.parse(JSON.stringify(home.layout).replace('"kind":"app","app":"x"', '"kind":"folder","name":"F","apps":["x","y"]'))
      home.keepBeforeMove = true
      home.flush()
      home.keep.end(1)
      compare(home.disk.written.length, 0)
      home.flush()
      home.keep.end(0)
      compare(home.disk.written.length, 1)
    }

    function test_gone_while_it_runs() {
      read(good)
      home.disk.loadFailed()
      compare(items(), 1, "the layout stays")
      compare(home.layout.pages.length, 1)
      compare(home.disk.written.length, 0, "and nothing is written over it")
      edit()
      compare(JSON.parse(home.disk.written[0]).pages[0].items[0].app, "x")
    }
    function test_put_back_while_the_first_start_waits_for_apps() {
      home.apps = []
      home.disk.loadFailed()
      verify(home.waitingForApps)
      read(good)
      // The apps arrive, or the wait runs out: what Home.qml does then.
      home.apps = ["foot"]
      if (home.waitingForApps) home.makeDefault(true)
      compare(home.disk.written.length, 0, "the default isn't written over the file that came back")
      compare(home.layout.pages[0].items[0].app, "x")
    }
    function test_the_first_start_still_writes_the_default() {
      home.disk.loadFailed()
      compare(home.disk.written.length, 1)
      verify(home.loaded)
    }
  }
}
