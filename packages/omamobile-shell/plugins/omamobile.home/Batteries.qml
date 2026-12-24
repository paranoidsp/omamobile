// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import "Batteries.js" as Model

// The batteries of the Bluetooth devices around the phone, in one list for
// whoever shows them (the widget, the Bluetooth panel): earphones with left,
// right and case from the helper's file, everything else from BlueZ. Both
// tell us when something changes; nothing is asked on a clock. The file may
// come later, its folder has to be there (the shell keeps other state in it).
Item {
  id: source

  // [{ id, name, kind, connected, parts: [{ part, percent, charging, live, at }] }]
  readonly property var devices: Model.merge(fromFile, fromBluez)

  property string path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omamobile/bluetooth-batteries.json"
  property var fromFile: []
  property var fromBluez: []
  property var bluez: {
    var all = Bluetooth.devices ? Bluetooth.devices.values : []
    return all.filter(function(d) { return d.connected && d.batteryAvailable })
      .map(function(d) { return { id: d.address, name: d.name || d.deviceName, kind: Model.kindOf(d.icon), percent: d.battery * 100 } })
  }
  onBluezChanged: fromBluez = Model.remember(fromBluez, bluez, Date.now() / 1000)
  Component.onCompleted: fromBluez = Model.remember(fromBluez, bluez, Date.now() / 1000)

  FileView {
    path: source.path
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: source.fromFile = Model.parse(text())
    onLoadFailed: source.fromFile = []
  }
}
