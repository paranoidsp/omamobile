// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import "quicksettings" as QS

// For test/typed-password: the real Wi-Fi and Bluetooth pages with a sheet
// open and something typed, under a finger beside the sheet.
ShellRoot {
  id: shell
  FloatingWindow {
    implicitWidth: 480
    implicitHeight: 1040
    Item {
      id: screen; width: 480; height: 1040
      QS.WifiPanel { id: wifi; anchors.fill: parent }
      QS.BluetoothPanel { id: bluetooth; anchors.fill: parent }
    }
  }
  TestEvent { id: finger }

  function field(item, hint) {
    if (item.placeholderText === hint && item.visible) return item
    for (var i = 0; i < item.children.length; i++) { var r = field(item.children[i], hint); if (r) return r }
    return null
  }
  function touch(moves) {   // [x, y] each; down at the first, up at the last
    var m = moves[0], e = moves[moves.length - 1]
    finger.mousePress(screen, m[0], m[1], Qt.LeftButton, 0, -1)
    for (var i = 1; i < moves.length; i++) finger.mouseMove(screen, moves[i][0], moves[i][1], -1, Qt.LeftButton, 0)
    finger.mouseRelease(screen, e[0], e[1], Qt.LeftButton, 0, -1)
  }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }

  Timer { interval: 1000; running: true; onTriggered: { wifi.open(); wifi.sheetSsid = "Test"; wifi.sheet = "password"; settled.start() } }
  Timer { id: settled; interval: 600; onTriggered: {
    var f = shell.field(wifi, "Password")
    if (!f) { shell.check("the password box is there", false); Qt.quit(); return }
    // A swipe beside the box, with nothing typed: not a tap.
    shell.touch([[240, 300], [240, 340], [240, 420]])
    shell.check("a swipe beside the empty box keeps the sheet", wifi.sheet === "password")
    f.text = "not a real one"
    shell.touch([[240, 300], [240, 340], [240, 420]])
    shell.check("a swipe beside the box keeps the password", wifi.sheet === "password" && f.text === "not a real one")
    shell.touch([[240, 300], [242, 303]])
    shell.check("a tap beside the box keeps the password", wifi.opened && wifi.sheet === "password" && f.text === "not a real one")
    f.text = ""
    shell.touch([[240, 300], [242, 303]])
    shell.check("a tap beside the empty box closes the sheet", wifi.opened && wifi.sheet === "")
    wifi.sheet = "password"; f.text = "not a real one"
    wifi.cancelSheet()
    shell.check("Cancel empties the box", wifi.sheet === "" && f.text === "")
    wifi.close(); bluetooth.open(); bluetooth.sheetLabel = "Speaker"; bluetooth.sheet = "rename"; named.start() } }
  Timer { id: named; interval: 600; onTriggered: {
    var f = shell.field(bluetooth, "Name")
    if (!f) { shell.check("the name box is there", false); Qt.quit(); return }
    f.text = "Kitchen"
    shell.touch([[240, 300], [242, 303]])
    shell.check("a tap beside a half-typed name keeps it", bluetooth.sheet === "rename" && f.text === "Kitchen")
    f.text = "Speaker"
    shell.touch([[240, 300], [240, 420]])
    shell.check("a swipe beside the name box keeps the sheet", bluetooth.sheet === "rename")
    shell.touch([[240, 300], [242, 303]])
    shell.check("a tap beside an unchanged name closes the sheet", bluetooth.sheet === "")
    console.log("DONE"); Qt.quit() } }
}
