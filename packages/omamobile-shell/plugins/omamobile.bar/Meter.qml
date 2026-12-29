// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "MeterModel.js" as MeterModel

// Battery power and network speed, for the bar and quick settings' header.
// Plain file reads every 2.5 s while `active` and the panel is lit; dark, only
// the panel's switch, every 5 s. One process, at the start, finds the files.
Item {
  id: root
  visible: false

  property bool active: false
  property bool power: true
  property bool speed: true

  readonly property string wattText: power && active ? MeterModel.wattText(watts) : ""
  readonly property string powerLine: MeterModel.powerLine(watts, charger)
  readonly property bool speedShown: speed && active && net.shown
  readonly property string down: rate ? "\u2193" + MeterModel.shortRate(rate.down) : ""
  readonly property string up: rate ? "\u2191" + MeterModel.shortRate(rate.up) : ""
  readonly property string speedLine: rate ? "\u2193 " + MeterModel.longRate(rate.down) + "   \u2191 " + MeterModel.longRate(rate.up) : ""

  property real watts: NaN      // + into the battery
  property real charger: NaN    // from the charger
  property var rate: null
  property var net: ({ shown: false, quiet: 0 })

  property var files: ({ battery: "", charger: "", panel: "", sign: 1 })
  property bool dark: false
  property var before: null
  property double beforeAt: 0
  property int tries: 0

  readonly property string sys: Quickshell.env("OMAMOBILE_METER_ROOT") || ""

  Process {
    id: find
    command: ["sh", "-c", "r=$1; for d in \"$r\"/sys/class/power_supply/*; do [ -r \"$d/type\" ] && read -r t < \"$d/type\" || continue; "
      + "if [ \"$t\" = Battery ]; then [ -r \"$d/current_now\" ] && echo \"battery $d\"; "
      + "elif [ -r \"$d/online\" ]; then if [ -r \"$d/current_now\" ]; then echo \"charger $d\"; else other=$d; fi; fi; done; "
      + "[ -z \"$other\" ] || echo \"charger $other\"; "
      + "for d in \"$r\"/sys/class/backlight/*; do [ -r \"$d/bl_power\" ] && echo \"panel $d/bl_power\"; done; "
      + "[ -r \"$r/var/lib/mobile-os/battery-stats/current-sign\" ] && echo \"sign $(cat \"$r/var/lib/mobile-os/battery-stats/current-sign\")\"; true", "sh", root.sys]
    running: root.tries === 0
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: { root.files = MeterModel.paths(text); root.tries++; root.look() } }
  }
  // The gauge can appear some time after the shell: five more looks, one a minute.
  Timer {
    interval: 60000
    repeat: true
    running: root.active && root.files.battery === "" && root.tries > 0 && root.tries < 6
    onTriggered: find.running = true
  }

  onActiveChanged: { before = null; rate = null; net = { shown: false, quiet: 0 }; if (active) look() }
  Timer {
    interval: root.dark ? 5000 : 2500
    repeat: true
    running: root.active
    onTriggered: root.look()
  }
  function look() {
    if (!active) return
    if (files.panel !== "") panel.reload()
    else read()
  }
  function read() {
    if (power && files.battery !== "") { if (files.charger !== "") online.reload(); volts.reload(); amps.reload() }
    if (speed) dev.reload()
  }
  function reckon() {
    var plugged = files.charger !== "" && online.word === "1"
    watts = MeterModel.watts(amps.word, volts.word, plugged, files.sign)
    charger = MeterModel.chargerWatts(chargerAmps.word, chargerVolts.word, plugged, files.charger)
  }

  component Sys: FileView {
    property string word: ""
    blockLoading: false
    printErrors: false
    onLoaded: word = String(text()).trim()
    onLoadFailed: word = ""
  }
  Sys {
    id: panel
    path: root.files.panel
    onLoaded: {
      var off = String(text()).trim() !== "0"
      if (off !== root.dark) { root.dark = off; root.before = null }
      if (!off && root.active) root.read()
    }
  }
  Sys {
    id: online
    path: root.files.charger ? root.files.charger + "/online" : ""
    onLoaded: if (word === "1") { chargerVolts.reload(); chargerAmps.reload() }
  }
  Sys { id: chargerVolts; path: root.files.charger ? root.files.charger + "/voltage_now" : "" }
  Sys { id: chargerAmps; path: root.files.charger ? root.files.charger + "/current_now" : "" }
  Sys { id: volts; path: root.files.battery ? root.files.battery + "/voltage_now" : "" }
  Sys { id: amps; path: root.files.battery ? root.files.battery + "/current_now" : ""; onLoaded: root.reckon(); onLoadFailed: root.reckon() }
  FileView {
    id: dev
    path: root.active && root.speed ? root.sys + "/proc/net/dev" : ""
    printErrors: false
    onLoaded: {
      var now = Date.now(), c = MeterModel.counters(text())
      root.rate = MeterModel.rates(root.before, c, now - root.beforeAt)
      root.net = MeterModel.showing(root.net, root.rate)
      root.before = c
      root.beforeAt = now
    }
    onLoadFailed: { root.before = null; root.rate = null }
  }
}
