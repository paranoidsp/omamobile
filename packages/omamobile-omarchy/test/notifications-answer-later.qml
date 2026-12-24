// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import "notifications" as Notifications

// Driven by test/notifications-answer-later, which sends and takes back.
ShellRoot {
  id: shell
  Notifications.Service { id: svc }
  Loader { id: link; source: Qt.resolvedUrl("notifications/ShadeLinkClient.qml") }

  property int step: 0
  property string gone: ""
  // By now the script has ended the sender of the last message.
  Timer {
    id: ended
    interval: 1500
    onTriggered: svc.openFromList("none", null) || svc.replyFromList(shell.gone, "Too late", function(took) {
      shell.say("ended took=" + took + " replies=" + svc.canReply(shell.gone) + " waiting=" + shell.waiting().length + " history=" + shell.history())
      Qt.quit()
    })
  }
  function say(s) { console.log("T " + s) }
  function live() { return Object.keys(svc.liveKeys) }
  function waiting() { return Object.keys(svc.parked) }
  function history() { return svc.historyEntries.map(function(e) { return e.summary }).sort(function(a, b) { return a < b ? 1 : -1 }).join(",") }

  Timer {
    interval: 100; repeat: true; running: true
    onTriggered: {
      if (shell.step === 0 && shell.live().length === 2) {
        shell.step = 1
        shell.live().forEach(function(key) { svc.closeToast(key, "expired", true) })
      } else if (shell.step === 1 && shell.live().length === 0) {
        shell.step = 2
        shell.say("left waiting=" + shell.waiting().length + " history=" + shell.history() + " client=" + (link.item.service === svc))
      } else if (shell.step === 2 && shell.live().length === 1 && svc.refs[shell.live()[0]].summary === "Ada (2)") {
        shell.step = 3
        shell.say("again history=" + shell.history() + " replies=" + svc.canReply(shell.live()[0]))
        svc.closeToast(shell.live()[0], "expired", true)
      } else if (shell.step === 3 && shell.waiting().length === 1) {
        shell.step = 4
        var key = shell.waiting()[0]
        svc.replyFromList(key, "  ", function(blank) {
          svc.replyFromList(key, "On my way", function(took) {
            svc.replyFromList(key, "Twice", function(again) {
              shell.say("answered blank=" + blank + " took=" + took + " again=" + again
                        + " waiting=" + shell.waiting().length + " history=" + shell.history())
              svc.setDoNotDisturb(true)
            })
          })
        })
      } else if (shell.step === 4 && shell.waiting().length === 1) {
        shell.step = 5
        shell.say("quiet toasts=" + shell.live().length + " waiting=1 history=" + shell.history())
      } else if (shell.step === 5 && shell.waiting().length === 0) {
        shell.step = 6
        shell.say("taken waiting=0 history=" + shell.history())
      } else if (shell.step === 6 && shell.waiting().length === 1 && !shell.gone && svc.canReply(shell.waiting()[0])) {
        shell.gone = shell.waiting()[0]
        shell.say("open replies=true")
        ended.start()
      }
    }
  }
}
