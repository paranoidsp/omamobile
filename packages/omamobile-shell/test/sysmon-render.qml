// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "sysmon" as S
import "sysmon/BatteryModel.js" as B
import "sysmon/HistoryModel.js" as H

// Offscreen review shots of the system monitor (test/sysmon-render): the real
// Sysmon.qml at the phone's 480x1040 logical px and on its side at 1040x480,
// set from the made-up samples in $SYSMON_JOB (nothing runs omamobile-sysmon),
// saved as PNGs with the card's, the header's and every button's geometry
// printed for the checks. Then it quits.
ShellRoot {
  id: harness

  FileView { id: jobFile; path: Quickshell.env("SYSMON_JOB"); blockLoading: true }
  readonly property var job: JSON.parse(jobFile.text())
  property int index: -1
  readonly property var shot: harness.index >= 0 && harness.index < harness.job.shots.length ? harness.job.shots[harness.index] : null

  FloatingWindow {
    id: win
    implicitWidth: 1040
    implicitHeight: 1040
    color: "black"

    Item {
      id: screen
      width: harness.shot ? harness.shot.w : 480
      height: harness.shot ? harness.shot.h : 1040

      Rectangle { width: parent.width; height: 44; color: Commons.Color.bar.background
        Text { x: 16; anchors.verticalCenter: parent.verticalCenter; text: "13:27"; color: Commons.Color.bar.text; font.family: Style.font.family; font.pixelSize: 15 } }

      S.Sysmon {
        id: sysmon
        y: 44
        width: screen.width
        height: screen.height - 44
      }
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
    if (item.glyph !== undefined && item.touchSize !== undefined && !out.parts.close) out.parts.close = harness.rectOf(item)
    for (var i = 0; i < item.children.length; i++) harness.describe(item.children[i], out)
    return out
  }

  function next() {
    harness.index++
    if (harness.index >= harness.job.shots.length) { Qt.quit(); return }
    var s = harness.shot
    sysmon.opened = true
    sysmon.sample = harness.job[s.sample]
    var t = {}
    t[s.range || "day"] = s.timeline ? harness.job[s.timeline] : null
    sysmon.batteryRange = s.range || "day"
    sysmon.timelines = t
    sysmon.power = s.power ? harness.job[s.power] : null
    var h = {}
    h[s.range || "day"] = s.history ? H.parse(JSON.stringify(harness.job[s.history])) : null
    sysmon.historyRange = s.range || "day"
    sysmon.histories = h
    sysmon.tab = s.tab || "system"
    var hv = sysmon.historyView
    if (hv) {
      hv.metric = s.metric || "screen"
      hv.slot = s.slot === undefined ? -1 : s.slot
      hv.appId = s.app || ""
    }
    var v = sysmon.batteryView
    if (v) {
      v.clearChoice()
      v.list = s.list || "parts"
      v.openRow = s.open || ""
      if (s.tap) v.choose(B.stretchAt(v.timeline, v.timeline.from + s.tap * (v.timeline.to - v.timeline.from)))
      if (s.drag) v.choose(B.snap(v.timeline, v.timeline.from + s.drag[0] * 86400, v.timeline.from + s.drag[1] * 86400))
    }
    sysmon.sortBy = s.sort || "cpu"
    sysmon.confirmPid = s.confirm || 0
    settle.restart()
  }

  Timer { id: settle; interval: 1500; onTriggered: { harness.scrollTo(sysmon, harness.shot.scroll ? 1 : 0); shoot.restart() } }
  Timer { id: shoot; interval: 300; onTriggered: harness.capture() }

  function scrollTo(item, end) {
    if (item.objectName === "batteryPage" || item.objectName === "historyPage") item.contentY = end * Math.max(0, item.contentHeight - item.height)
    for (var i = 0; i < item.children.length; i++) harness.scrollTo(item.children[i], end)
  }

  function capture() {
    var s = harness.shot
    var out = harness.describe(sysmon, { parts: {}, buttons: [] })
    console.log("geometry " + s.name + " " + screen.width + "x" + screen.height + " " + JSON.stringify({ parts: out.parts, buttons: out.buttons, sample: s.sample, now: sysmon.batteryView && s.tab ? sysmon.batteryView.now.big : "" }))
    screen.grabToImage(function(result) {
      result.saveToFile(s.png)
      console.log("shot " + s.png)
      Qt.callLater(harness.next)
    })
  }

  Timer { interval: 800; running: true; onTriggered: harness.next() }
}
