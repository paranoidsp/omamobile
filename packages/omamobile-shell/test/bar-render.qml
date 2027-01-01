// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "bar" as Bar
import "bar/StatusModel.js" as StatusModel

// Offscreen review shots of the status bar's right side (test/bar-render):
// a 412 px strip at the bar's 44 px with the clock, the status glyphs and
// the real BatteryIndicator, per $BAR_JOB entry (a battery style, a reading,
// the icons shown). The glyph row stands in for Bar.qml's (which needs a
// layer-shell window and live services); the battery is the bar's own
// component, fed the colours the bar uses. Prints each indicator's size.
ShellRoot {
  id: shell
  FileView { id: jobFile; path: Quickshell.env("BAR_JOB"); blockLoading: true }
  readonly property var job: JSON.parse(jobFile.text())
  property int index: -1
  readonly property var shot: index >= 0 && index < job.shots.length ? job.shots[index] : null
  readonly property var cfg: shot ? shot.config : ({})
  // A state of the one connection sign (bar.connectionSign), or null: the two icons.
  readonly property var link: shot && shot.connection ? shot.connection : null
  // All in one (bar.signs "all"): that state inside the battery's ring.
  readonly property bool all: StatusModel.signLayout(cfg) === "all"

  FloatingWindow {
    implicitWidth: 412
    implicitHeight: 400
    color: "black"

    // The connection sign's card, for the shots that name one.
    Rectangle {
      id: cardBox
      y: 48
      width: 380
      height: cardView.implicitHeight + 28
      color: Commons.Color.bar.background
      Bar.ConnectionCard {
        id: cardView
        x: 14; y: 14; width: parent.width - 28
        card: StatusModel.connectionCard(shell.link || {})
        wifiGlyph: shell.link ? StatusModel.networkIcon(shell.link.kind, 90, shell.link.trouble, 4) : ""
        mobileGlyph: shell.link ? StatusModel.cellGlyph(shell.link.cell) : ""
        foreground: Commons.Color.bar.text
        fontFamily: Style.font.family
      }
    }

    Rectangle {
      id: strip
      width: 412
      height: Math.max(44, Style.bar.sizeHorizontal)
      color: Commons.Color.bar.background

      Text {
        anchors.left: parent.left; anchors.leftMargin: Style.spacing.huge
        anchors.verticalCenter: parent.verticalCenter
        text: "13:27"; color: Commons.Color.bar.text
        font.family: Style.font.family; font.pixelSize: Style.font.title; font.bold: true
      }
      Row {
        anchors.right: parent.right; anchors.rightMargin: Style.spacing.huge
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.spacing.xl
        Rectangle {
          visible: StatusModel.iconShown(shell.cfg, "unread")
          anchors.verticalCenter: parent.verticalCenter
          height: 20; width: 20; radius: 10; color: Commons.Color.accent
          Text { anchors.centerIn: parent; text: "2"; color: Commons.Color.bar.background; font.pixelSize: Style.font.body; font.bold: true }
        }
        Glyph { visible: StatusModel.iconShown(shell.cfg, "dnd"); text: "󰂛" }
        Glyph { visible: StatusModel.iconShown(shell.cfg, "bluetooth"); text: "󰂱" }
        Glyph { visible: !shell.link && StatusModel.iconShown(shell.cfg, "cell"); text: StatusModel.cellularIcon(80) }
        Glyph { visible: !shell.link && StatusModel.iconShown(shell.cfg, "wifi"); text: StatusModel.wifiIcon(90) }
        Bar.ConnectionItem {
          id: connection
          visible: !!shell.link && !shell.all
          z: 1
          anchors.verticalCenter: parent.verticalCenter
          height: strip.height
          sign: StatusModel.connectionSign(shell.link || {})
          foreground: Commons.Color.bar.text
          urgent: Commons.Color.bar.active
          fontFamily: Style.font.family
        }
        Bar.AllInOne {
          id: allSign
          visible: shell.all
          anchors.verticalCenter: parent.verticalCenter
          height: strip.height
          sign: connection.sign
          percent: battery.percent
          charging: battery.charging
          watts: battery.watts
          emptiesClockwise: StatusModel.ringLook(shell.cfg).emptiesClockwise
          foreground: Commons.Color.bar.text
          background: Commons.Color.bar.background
          urgent: Commons.Color.bar.active
          fontFamily: Style.font.family
          textPx: Style.font.body
          barSize: strip.height
          scaling: StatusModel.signScale(shell.cfg)
        }
        Bar.BatteryIndicator {
          id: battery
          visible: !shell.all
          anchors.verticalCenter: parent.verticalCenter
          style: StatusModel.batteryStyle(shell.cfg)
          percent: shell.shot ? shell.shot.percent : 50
          charging: shell.shot ? shell.shot.charging === true : false
          watts: shell.shot && shell.shot.watts ? shell.shot.watts : ""
          foreground: Commons.Color.bar.text
          background: Commons.Color.bar.background
          urgent: Commons.Color.bar.active
          fontFamily: Style.font.family
          iconPx: Style.font.iconLarge
          textPx: Style.font.body
          barSize: strip.height
        }
      }
    }
  }

  component Glyph: Text {
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    color: Commons.Color.bar.text
    font.family: Style.font.family; font.pixelSize: Style.font.iconLarge
  }

  function next() {
    index++
    if (index >= job.shots.length) { Qt.quit(); return }
    settle.restart()
  }
  Timer { id: settle; interval: 400; onTriggered: shell.capture() }
  function capture() {
    var s = shell.shot
    var bolt = false
    for (var i = 0; i < battery.children.length; i++) {
      var c = battery.children[i]
      if (c.objectName === "batteryBolt" && c.visible) bolt = true
      if (c.objectName === "batteryGlyph" && c.visible && c.text !== StatusModel.batteryIcon(s.percent, false, false)) bolt = true
    }
    console.log("battery " + s.name + " style " + battery.style + " " + Math.round(battery.width) + "x" + Math.round(battery.height)
      + " bolt " + bolt + " low " + battery.low + " strip " + strip.height)
    if (s.connection && !shell.all) {
      var t = connection.sign
      console.log("connection " + s.name + " top " + (t.top || "-") + " bottom " + (t.bottom || "-") + " dots " + t.dots
        + " parts " + parts(connection).join(",") + " tap " + Math.round(connection.area.width) + "x" + Math.round(connection.area.height))
    }
    if (shell.all) {
      var t2 = connection.sign
      console.log("all " + s.name + " percent " + battery.percent + " charging " + battery.charging + " low " + battery.low
        + " size " + Math.round(allSign.width) + "x" + Math.round(allSign.height) + " parts " + parts(allSign).join(",")
        + " ring " + Math.round(allSign.ringArea.width) + "x" + Math.round(allSign.ringArea.height)
        + " figures " + Math.round(allSign.figuresArea.width) + "x" + Math.round(allSign.figuresArea.height)
        + " mid " + middles(allSign).join(",") + " apart " + (allSign.figuresArea.x + allSign.figuresArea.width <= allSign.ringArea.x))
    }
    var target = s.card ? cardBox : strip
    target.grabToImage(function(result) {
      result.saveToFile(s.png)
      console.log("shot " + s.png)
      Qt.callLater(shell.next)
    })
  }
  // Where the middles of the two figures are, across.
  function middles(item) {
    var found = []
    function walk(i) {
      if (i.objectName === "allPercent" || i.objectName === "allWatts") found.push(i.mapToItem(item, i.width / 2, 0).x.toFixed(0))
      for (var n = 0; n < i.children.length; n++) walk(i.children[n])
    }
    walk(item)
    return found
  }
  // What of the sign is drawn: the visible named parts.
  function parts(item) {
    var found = []
    function walk(i) {
      if (!i.visible) return
      if (i.objectName && i.objectName.indexOf("connection") === 0 && i.objectName !== "connectionTouch"
          && found.indexOf(i.objectName.slice(10)) < 0) found.push(i.objectName.slice(10))
      for (var n = 0; n < i.children.length; n++) walk(i.children[n])
    }
    walk(item)
    return found.sort()
  }
  Timer { interval: 300; running: true; onTriggered: shell.next() }
}
