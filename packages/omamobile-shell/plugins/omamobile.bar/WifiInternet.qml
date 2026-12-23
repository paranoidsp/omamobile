// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "StatusModel.js" as StatusModel

// What the connected Wi-Fi itself has: trouble is "" (fine, or not known),
// "none" (no internet) or "portal" (the network asks to sign in).
//
// On the OnePlus 7 and 7T a service writes that to a file, for Wi-Fi alone.
// Elsewhere the file is missing and NetworkManager's overall answer is used;
// that one says "full" while mobile data carries on for a dead Wi-Fi.
// Shown after 3 s, so that connecting doesn't flash a warning.
Item {
  id: root
  visible: false

  property bool connected: false
  property string networkName: ""
  property string word: ""
  property string trouble: ""

  readonly property string now: connected ? StatusModel.wifiTrouble(word,
    Networking.canCheckConnectivity !== false && Networking.connectivityCheckEnabled !== false ? Networking.connectivity : -1,
    { Portal: NetworkConnectivity.Portal, Limited: NetworkConnectivity.Limited, None: NetworkConnectivity.None }) : ""

  onNowChanged: check()
  onNetworkNameChanged: { trouble = ""; check() }
  function check() {
    if (now === "") { settle.stop(); trouble = "" }
    else if (trouble !== "") trouble = now
    else settle.restart()
  }
  Timer { id: settle; interval: 3000; onTriggered: root.trouble = root.now }

  FileView {
    path: Quickshell.env("OMAMOBILE_WIFI_INTERNET") || "/run/omamobile/wifi-internet"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: root.word = text().split("\n")[0].trim()   // a longer word before may not be cut off yet
    onLoadFailed: root.word = ""
  }
}
