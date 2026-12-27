// SPDX-License-Identifier: MIT
import QtQuick
import QtTest
import Quickshell
import "quicksettings" as QS

// For test/reply-panel: ReplyPanel.qml under a tap beside the panel before
// sending, after a failed send, after copying, after editing copied text, and
// on a fresh reopening.
ShellRoot {
  id: shell
  FloatingWindow {
    implicitWidth: 480
    implicitHeight: 1040
    Item {
      id: screen; width: 480; height: 1040
      QS.ReplyPanel {
        id: panel
        anchors.fill: parent
        send: function(key, text, done) { done(false) }
      }
    }
  }
  TestEvent { id: finger }

  function findByName(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    for (var i = 0; i < item.children.length; i++) {
      var r = findByName(item.children[i], name)
      if (r) return r
    }
    return null
  }
  function tapBeside() {
    finger.mousePress(screen, 240, 200, Qt.LeftButton, 0, -1)
    finger.mouseMove(screen, 242, 202, -1, Qt.LeftButton, 0)
    finger.mouseRelease(screen, 242, 202, Qt.LeftButton, 0, -1)
  }
  function check(what, ok) { console.log((ok ? "GOOD " : "BAD ") + what) }

  Timer {
    interval: 1000; running: true
    onTriggered: {
      panel.open({ key: "k1", summary: "Sender", body: "Hello" })
      ready.start()
    }
  }
  Timer {
    id: ready; interval: 400
    onTriggered: {
      var f = shell.findByName(panel, "replyField")
      if (!f) { shell.check("replyField exists", false); Qt.quit(); return }

      // Empty field: tap beside closes.
      shell.tapBeside()
      shell.check("tap beside empty panel closes", !panel.opened)

      // Unsent typed text: tap beside keeps it.
      panel.open({ key: "k1", summary: "Sender", body: "Hello" })
      f.text = "Draft message"
      shell.tapBeside()
      shell.check("tap beside unsent draft keeps panel", panel.opened && f.text === "Draft message")

      // Failed send (not copied yet): tap beside keeps it.
      panel.submit()
      shell.check("failed send keeps text and sets failed", panel.failed && !panel.copied && f.text === "Draft message")
      shell.tapBeside()
      shell.check("tap beside failed uncopied text keeps panel", panel.opened && f.text === "Draft message")

      // Copy the failed text: tap beside closes!
      panel.submit()
      shell.check("second submit marks copied", panel.copied && panel.failed)
      shell.tapBeside()
      shell.check("tap beside copied text closes panel", !panel.opened && !panel.copied)

      // Editing after copy clears copied so tap beside keeps the new text.
      panel.open({ key: "k2", summary: "Sender", body: "Again" })
      shell.check("reopening resets copied and failed", !panel.copied && !panel.failed)
      f.text = "First draft"
      panel.submit()
      panel.submit()
      shell.check("copied set on second notice", panel.copied)
      f.text = "Edited after copy"
      shell.check("editing clears copied", !panel.copied)
      shell.tapBeside()
      shell.check("tap beside edited text after copy keeps panel", panel.opened && f.text === "Edited after copy")

      console.log("DONE")
      Qt.quit()
    }
  }
}
