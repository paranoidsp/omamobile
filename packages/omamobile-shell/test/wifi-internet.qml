// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "bar" as Bar

// Driven by test/wifi-internet: prints the sign whenever it changes, for a
// connection that is there from the start; "gone" / "back" come by file.
ShellRoot {
  Bar.WifiInternet {
    id: net
    connected: link.text().trim() !== "gone"
    networkName: link.text().trim()
    onTroubleChanged: console.log("SIGN", JSON.stringify(trouble))
  }
  FileView { id: link; path: Quickshell.env("LINK"); watchChanges: true; onFileChanged: reload(); blockLoading: true }
  Component.onCompleted: console.log("UP")
}
