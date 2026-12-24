// SPDX-License-Identifier: MIT
//@ pragma UseQApplication
import QtQuick
import Quickshell
import Quickshell.Io

// Photos, an ordinary window of its own (bin/omamobile-photos starts it), so
// it is in recents and its memory is gone when it is closed.
ShellRoot {
  FloatingWindow {
    id: win
    title: "Photos"
    implicitWidth: 480
    implicitHeight: 1000
    color: photos.background
    onVisibleChanged: if (!visible) Qt.quit()
    Photos { id: photos; anchors.fill: parent }
  }
  IpcHandler {
    target: "photos"
    function show(): void {
      photos.refresh()
      Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "class:^org.omamobile.Photos$" })'])
    }
  }
}
