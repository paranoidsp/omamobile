// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "quicksettings" as QS
import "plugins/notifications/Store.js" as Store

// For test/history-page. PART: first, restart (the same home, a new shell), again (switched off and on).
ShellRoot {
  id: shell
  readonly property string part: Quickshell.env("PART")
  // Omarchy's service, as far as the history looks at it: rows go through its own Store.js.
  QtObject {
    id: service
    property var liveEntries: []
    property var historyEntries: []
    property var parked: ({})
    // the sheet's list reads the service's two files
    onLiveEntriesChanged: liveFile.setText(Store.serialise(liveEntries))
    onHistoryEntriesChanged: closedFile.setText(Store.serialise(historyEntries))
    property int refsRevision: 0
    property var senders: ({})
    function canReply(key) { return false }
    function openFromList(key, otherwise) { return false }
    function arrive(key, ago, summary, body, more) {
      var row = Store.normalise(Object.assign({ key: key, ts: Date.now() / 1000 - ago, app: "Chat", summary: summary, body: body }, more || {}))
      liveEntries = Store.putLive(liveEntries, Store.persistable(row))
    }
    function closed(key) {
      var entry = Store.liveEntry(liveEntries, key), now = Date.now() / 1000
      liveEntries = Store.dropLive(liveEntries, key)
      historyEntries = Store.addHistory(historyEntries, Store.closedEntry(entry, "expired", now), now)
    }
    function forget(key) {
      liveEntries = Store.dropLive(liveEntries, key)
      historyEntries = historyEntries.filter(function(e) { return e.key !== key })
    }
  }
  readonly property string files: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/"
  FileView { id: liveFile; path: shell.files + "live.json"; printErrors: false }
  FileView { id: closedFile; path: shell.files + "history.json"; printErrors: false }
  // the instance the shade's client asks: loaded by the same address
  Loader { id: link; source: "file://" + Quickshell.shellDir + "/plugins/notifications/Publish.qml"; onLoaded: item.publish(service) }

  FloatingWindow {
    implicitWidth: 450
    implicitHeight: 1000
    Item {
      id: screen; width: 450; height: 1000
      QS.QuickSettings { id: qs; anchors.fill: parent }
    }
  }
  TestEvent { id: finger }

  readonly property var page: named(screen, "history")
  function named(item, name) {
    if (item.objectName === name) return item
    for (var i = 0; i < item.children.length; i++) { var r = named(item.children[i], name); if (r) return r }
    return null
  }
  function text(item) {
    var out = item.visible === false ? "" : typeof item.text === "string" ? item.text + "\n" : ""
    if (item.visible !== false) for (var i = 0; i < item.children.length; i++) out += text(item.children[i])
    return out
  }
  function seen() { return text(named(screen, "historyPanel")) }
  function tap(name) {
    var b = named(screen, name)
    if (!b || !b.visible) { check(name + " is there", false); return }
    var p = b.mapToItem(screen, b.width / 2, Math.min(b.height / 2, 28))
    check(name + " is big enough and on the screen", b.width >= 44 && b.height >= 44 && p.y > 0 && p.y < screen.height)
    finger.mousePress(screen, p.x, p.y, Qt.LeftButton, 0, -1)
    finger.mouseRelease(screen, p.x, p.y, Qt.LeftButton, 0, -1)
  }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }
  function shot(name) {
    var dir = Quickshell.env("SHOTS")
    if (dir) screen.grabToImage(function(r) { r.saveToFile(dir + "/" + name + ".png") })
  }
  function setting(name, value) { Quickshell.execDetached(["omamobile-notification-history", "set", name, value]) }
  property real lastReveal: -1
  function up(name) {
    var b = named(screen, name), y = b ? b.mapToItem(screen, 0, 0).y : -1, same = y === lastReveal
    lastReveal = y
    return !!b && b.visible && b.enabled && same
  }
  readonly property string longText: "Zebra here is a longer text that takes more than two lines on a phone, so that a tap has something to show. ".repeat(3) + "END"

  readonly property var parts: ({
    first: [
      ["it reads its file", () => page.storeRead, () => {
        service.arrive("n1", 50, "Zebra swiped", "gone from the list")
        service.arrive("n2", 40, "Your code", "Your verification code is 482913")
        service.liveEntries = service.liveEntries.concat([{ key: "n3", ts: Date.now() / 1000, app: "Chat", summary: "Zebra passing", body: "x", transient: true }])
        service.arrive("n4", 30, "Zebra here", longText)
      }],
      ["two are kept, not the code or the transient one", () => page.rows.length === 2, () => qs.open("{}")],
      ["the list has them too", () => up("openHistory") && qs.notifications.length > 1, () => check("a swipe asks for n1 to be forgotten", qs.dismissNotification("n1") === "ok")],
      ["it is gone from the list", () => !qs.notifications.some(n => n.key === "n1"), () => { service.closed("n1"); service.forget("n1") }],
      ["the swiped one stays in the history", () => page.rows.length === 2 && up("openHistory"), () => { shot("history-sheet"); tap("openHistory") }],
      ["the page opens over the closed sheet", () => up("historyClear") && !qs.opened, () => {
        check("both are listed, with the day", /Zebra swiped/.test(seen()) && /Zebra here/.test(seen()) && /(Today|Yesterday)/.test(seen()))
        shot("history-page"); tap("history-n4")
      }],
      ["a tap shows the whole text and Open", () => up("historyOpen") && !named(named(screen, "history-n4"), "historyBody").truncated, () => { shot("history-unfolded"); tap("historyOpen") }],
      ["Open closes the page", () => !page.opened, () => qs.open("{}")],
      ["the list again", () => qs.opened && qs.notifications.length > 0, () => { qs.clearNotifications(); ["n2", "n3", "n4"].forEach(k => { service.closed(k); service.forget(k) }); wait.start() }],
      ["Clear all empties the list", () => !wait.running && qs.notifications.length === 0, () => {}],
      ["what was cleared stays in the history", () => page.rows.length === 2, () => { console.log("DONE"); end.start() }]
    ],
    restart: [
      ["both are back after a restart", () => page.rows.length === 2, () => { service.arrive("n4", 30, "Zebra here", "again"); qs.openPage("history") }],
      ["Clear history asks", () => up("historyClear"), () => tap("historyClear")],
      ["with a way out", () => up("historyKeep") && up("historyClear"), () => { shot("history-clear"); check("nothing is gone yet", page.rows.length === 2); tap("historyKeep") }],
      ["Keep keeps", () => !page.confirming && page.rows.length === 2, () => tap("historyClear")],
      ["asked again", () => page.confirming, () => tap("historyClear")],
      ["Clear empties it", () => page.rows.length === 0 && named(screen, "historyEmpty").visible, () => { shot("history-empty"); service.closed("n4") }],
      ["what was in the list doesn't come back", () => page.rows.length === 0, () => service.arrive("n5", -1, "Zebra off", "after clearing")],
      ["a new one is kept", () => page.rows.length === 1, () => { page.save(); setting("days", "7") }],
      ["the time is followed at once", () => page.config.days === 7, () => setting("enabled", "off")],
      ["off: nothing kept, page and button gone", () => !page.keeping && page.rows.length === 0 && !page.opened && !named(screen, "openHistory").visible, () => {
        service.arrive("n6", -1, "Zebra off", "while off"); qs.openPage("history"); wait.start() }],
      ["and it stays off", () => !wait.running && page.rows.length === 0 && !page.opened, () => { console.log("DONE"); end.start() }]
    ],
    again: [
      ["still off after a restart", () => page.configRead && !page.keeping, () => { service.arrive("n6", 1, "Zebra off", "while off"); setting("enabled", "on") }],
      ["on again starts empty", () => page.storeRead && page.rows.length === 0, () => service.arrive("n7", -2, "Zebra new", "after")],
      ["and keeps new ones", () => page.rows.length === 1, () => { console.log("DONE"); end.start() }]
    ]
  })
  readonly property var steps: parts[part]
  property int step: 0
  property double since: 0
  Timer { id: wait; interval: 1500 }
  Timer { id: end; interval: 500; onTriggered: Qt.quit() }
  Timer { interval: 1000; running: true; onTriggered: { shell.since = Date.now(); poll.start() } }
  Timer { id: poll; interval: 150; repeat: true; onTriggered: {
    var s = shell.steps[shell.step], ok = s[1]()
    if (!ok && Date.now() - shell.since < 20000) return
    shell.check(s[0], ok)
    if (!ok) { stop(); Qt.quit(); return }
    s[2]()
    shell.since = Date.now()
    if (++shell.step === shell.steps.length) stop()
  } }
}
