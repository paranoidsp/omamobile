// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "bar" as Bar

// Driven by test/meter: prints the readings whenever they change, and each time a file is read; "off" in $ACTIVE stops it.
ShellRoot {
  Bar.Meter {
    id: meter
    active: flag.text().trim() !== "off"
    onWattTextChanged: console.log("WATT [" + wattText + "]")
    onPowerLineChanged: console.log("LINE [" + powerLine + "]")
    onSpeedShownChanged: console.log("SPEED " + speedShown)
    onDownChanged: if (down) console.log("DOWN " + down)
    onBeforeChanged: if (before) console.log("READ")
  }
  FileView { id: flag; path: Quickshell.env("ACTIVE"); watchChanges: true; onFileChanged: reload(); blockLoading: true }
  Component.onCompleted: console.log("UP")
}
