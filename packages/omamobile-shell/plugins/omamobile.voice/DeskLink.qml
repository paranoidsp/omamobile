// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io

// The bar's line to omamobile-voice-agent (the desk: local rules first, then
// a Claude Code session with only the phone's tools). Nothing runs until
// the owner speaks: ready() or say() starts its service and connects, close()
// hangs up; the desk ends itself later. ready() lets Claude Code start while
// the owner is still talking. Off unless voice-agent.json says on.
Item {
  id: link
  property bool on: false
  property bool jobs: false   // searches in the background
  signal event(var message)
  signal lost()

  property string waiting: ""
  property int tries: 0

  function ready() { hand({ ready: true }) }
  // job: the search these words are a follow-up to.
  function say(words, job) { hand(job ? { say: words, job: job } : { say: words }) }
  function hand(message) {
    stopGuard.stop()
    waiting += JSON.stringify(message) + "\n"
    tries = 0
    if (socket.connected) flush()
    else {
      Quickshell.execDetached(["systemctl", "--user", "start", "omamobile-voice-agent.service"])
      knock.restart()
    }
  }
  function answer(id, yes) { send({ answer: id, yes: yes === true }) }
  // Stop always works: a desk that isn't there yet or doesn't answer is ended.
  function stop() {
    if (socket.connected) { send({ stop: true }); stopGuard.restart() }
    else endDesk()
  }
  function endDesk() {
    close()
    Quickshell.execDetached(["systemctl", "--user", "stop", "omamobile-voice-agent.service"])
    link.event({ event: "done", text: "Stopped." })
  }
  Timer { id: stopGuard; interval: 3000; onTriggered: link.endDesk() }
  function close() { waiting = ""; knock.stop(); stopGuard.stop(); socket.connected = false }

  function send(message) {
    if (!socket.connected) return
    socket.write(JSON.stringify(message) + "\n")
    socket.flush()
  }
  function flush() {
    knock.stop()
    if (!waiting) return
    socket.write(waiting)
    socket.flush()
    waiting = ""
  }

  Socket {
    id: socket
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omamobile-voice-agent/front"
    onConnectedChanged: {
      if (connected) link.flush()
      else if (!link.waiting) link.lost()
    }
    parser: SplitParser {
      onRead: function(line) {
        try {
          var e = JSON.parse(line)
          if (e.event === "done" || e.event === "error") stopGuard.stop()
          link.event(e)
        } catch (e) { console.warn("omamobile-voice: the desk said", line) }
      }
    }
  }

  // The service needs a moment to come up.
  Timer {
    id: knock
    interval: 250
    repeat: true
    onTriggered: {
      if (++link.tries > 20) { link.close(); link.event({ event: "error", text: "The voice agent didn't start." }) }
      else socket.connected = true
    }
  }

  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/omamobile/voice-agent.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { try { var c = JSON.parse(text()); link.on = c.on === true; link.jobs = link.on && c.jobs === true } catch (e) { link.on = link.jobs = false } }
    onLoadFailed: link.on = link.jobs = false
  }
}
