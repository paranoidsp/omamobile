// SPDX-License-Identifier: MIT
// The real Home.qml on a full disk (test/home-storage, layer 3).
import QtQuick
import Quickshell
import Quickshell.Io
import "home" as Home

ShellRoot {
  id: harness
  property int step: 0
  readonly property var library: ({ iconSource: function(i) { return "" }, entryName: function(e) { return e ? String(e.name) : "" }, beginLaunchFeedback: function() {} })
  FloatingWindow {
    implicitWidth: 412; implicitHeight: 892
    Home.Home { id: home; anchors.fill: parent; shell: ({ appLibrary: harness.library }) }
  }
  Process { id: sh }
  function run(line) { sh.command = ["bash", "-c", "cd ~/.config/omamobile; " + line]; sh.running = true }
  function note(n) {
    var ids = home.layout.pages.map(function(p) { return p.items.map(function(i) { return i.app || i.type }).join(" ") }).join(" ").trim()
    run("cat home.json >/out/" + n + "-home 2>/dev/null; cat home.json.bad >/out/" + n + "-bad 2>/dev/null; echo '" + ids + "' >/out/" + n + "-items")
  }
  Timer {
    interval: 1200; running: true; repeat: true
    onTriggered: switch (harness.step++) {
      case 1: harness.run("cat /dev/zero >fill"); break
      case 2: home.addApp("two"); break
      case 3: harness.note(1); break
      case 4: harness.run("rm fill"); break
      case 5: home.undoLayout = null; home.commit(JSON.parse(JSON.stringify(home.layout))); break
      case 6: harness.note(2); break
      case 7: harness.run("mv home.json away"); break
      case 8: harness.note(3); break
      case 9: home.addApp("two"); break
      case 10: harness.note(4); break
      case 11: Qt.quit()
    }
  }
}
