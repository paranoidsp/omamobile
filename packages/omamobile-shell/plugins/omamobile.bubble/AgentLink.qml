// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell
import Quickshell.Io
import "AgentModel.js" as Model

// The line to the desk (bin/omamobile-agent). ready() starts it, words are kept here until the desk says it has them.
Item {
  id: link
  property var desk: ({ phase: "off" })
  property var words: []       // [{ id, say }]
  property int count: 0
  property bool shown: false
  property int tries: 0
  signal failed()

  function ready() {
    tries = 0
    if (socket.connected) { send({ ready: true }); return }
    Quickshell.execDetached(Model.START_ARGV)
    knock.restart()
  }
  function say(text) {
    words = words.concat([{ id: ++count, say: String(text) }])
    if (socket.connected) sendWords(words[words.length - 1])
    else ready()
  }
  onShownChanged: send({ shown: shown })

  function send(m) {
    if (!socket.connected) return
    socket.write(JSON.stringify(m) + "\n")
    socket.flush()
  }
  function sendWords(w) { send({ say: w.say, id: w.id }) }

  Socket {
    id: socket
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omamobile-agent/desk"
    onConnectedChanged: {
      if (connected) {
        knock.stop()
        link.send({ shown: link.shown })
        for (var i = 0; i < link.words.length; i++) link.sendWords(link.words[i])
      } else {
        link.desk = { phase: "off" }
        if (link.words.length > 0) link.ready()
      }
    }
    parser: SplitParser {
      onRead: function(line) {
        var m = Model.readState(line)
        if (!m) return
        if (m.got !== undefined) link.words = link.words.filter(function(w) { return w.id !== m.got })
        else link.desk = m
      }
    }
  }
  Timer {
    id: knock
    interval: 200
    repeat: true
    onTriggered: {
      if (++link.tries > 75) { stop(); link.failed(); return }
      if (link.tries % 25 === 0) Quickshell.execDetached(Model.START_ARGV)
      socket.connected = true
    }
  }
  // After the shell restarted: a desk that still runs.
  FileView {
    path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omamobile-agent/state.json"
    printErrors: false
    onLoaded: if (!socket.connected) socket.connected = true
  }
}
