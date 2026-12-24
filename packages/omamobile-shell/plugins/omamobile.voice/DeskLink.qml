// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io

// The bar's line to omamobile-voice-agent (the desk: local rules first, then
// a Claude Code session with only the phone's tools). Nothing runs until
// words are sent: say() starts its service and connects, close() hangs up;
// the desk ends itself later. Off unless voice-agent.json says on.
Item {
  id: link
  property bool on: false
  signal event(var message)
  signal lost()

  property string waiting: ""
  property int tries: 0

  function say(words) {
    waiting = JSON.stringify({ say: words }) + "\n"
    tries = 0
    if (socket.connected) flush()
    else {
      Quickshell.execDetached(["systemctl", "--user", "start", "omamobile-voice-agent.service"])
      knock.restart()
    }
  }
  function answer(id, yes) { send({ answer: id, yes: yes === true }) }
  function stop() { send({ stop: true }) }
  function close() { waiting = ""; knock.stop(); socket.connected = false }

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
        try { link.event(JSON.parse(line)) } catch (e) { console.warn("omamobile-voice: the desk said", line) }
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
    onLoaded: { try { link.on = JSON.parse(text()).on === true } catch (e) { link.on = false } }
    onLoadFailed: link.on = false
  }
}
