// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import "AgentLimits.js" as AgentLimits
import "UserWidgets.js" as UserWidgets

// What the agent limits widget shows, asked from Omarchy's own collectors.
// One for the whole home screen (Home.qml), so that rebuilding a widget or
// having two of them asks nothing extra. It never asks by itself: a widget
// someone is looking at calls ask(), and at most every five minutes that
// runs the collectors. They print limits and a status, no credentials, and
// nothing of it is logged or stored here. They don't renew a sign-in.
QtObject {
  id: usage

  property var agents: ({})
  property real askedAt: 0
  property int running: 0
  readonly property bool answered: askedAt > 0 && running === 0

  readonly property string omarchy: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property Component process: Component { BoundedProcess { } }

  function ask() {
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
