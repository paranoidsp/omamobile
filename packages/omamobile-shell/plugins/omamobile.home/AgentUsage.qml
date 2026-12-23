// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "AgentLimits.js" as AgentLimits
import "UserWidgets.js" as UserWidgets

// What the agent limits widget shows, asked from Omarchy's own collectors.
// One for the whole home screen (Home.qml), so that rebuilding a widget or
// having two of them asks nothing extra. It never asks by itself: a widget
// someone is looking at calls ask(), and at most every five minutes that
// runs the collectors. They print limits and a status, no credentials, and
// nothing of it is logged or stored here. They don't renew a sign-in.
//
// Another computer signed in to the same account can fill in while the
// phone's own sign-in has lapsed: it leaves its numbers in
// ~/.local/state/omamobile/agent-limits.json (AgentLimits.js, parseOther).
// The phone never asks for them, and without the file nothing changes.
QtObject {
  id: usage

  property var agents: ({})
  property var others: ({})
  property real askedAt: 0
  property int running: 0
  readonly property bool answered: askedAt > 0 && running === 0

  readonly property string omarchy: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property Component process: Component { BoundedProcess { } }

  property FileView otherFile: FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omamobile/agent-limits.json"
    printErrors: false
    onLoaded: usage.others = AgentLimits.parseOther(text(), Date.now())
    onLoadFailed: usage.others = ({})
  }

  function ask() {
    otherFile.reload()
    var now = Date.now()
    if (running > 0 || !AgentLimits.due(askedAt, now)) return
    askedAt = now
    running = AgentLimits.COLLECTORS.length
    AgentLimits.COLLECTORS.forEach(function(collector) {
      var proc = process.createObject(usage, {
        command: UserWidgets.timeoutArgv(["omarchy-agent-usage-" + collector.id, "--limits-only"], 40),
        environment: { OMARCHY_PATH: usage.omarchy }
      })
      proc.done = function(code, out) {
        var next = Object.assign({}, usage.agents)
        next[collector.id] = AgentLimits.merge(next[collector.id], code === 0 ? AgentLimits.parse(out, collector, Date.now()) : null)
        usage.agents = next
        usage.running--
      }
      proc.running = true
    })
  }
}
