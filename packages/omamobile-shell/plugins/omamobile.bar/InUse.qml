// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell.Io
import Quickshell.Services.Pipewire
import "InUseModel.js" as InUseModel

// Who uses the microphone or a camera: PipeWire's links (sent as they change),
// the call in progress, and omamobile-camera-watch for programs that open the
// camera themselves. A sign goes up at once and stays a second after the end.
Item {
  id: root
  visible: false

  property string callLine: ""
  property string cameraLine: ""
  readonly property var groups: {
    var all = Pipewire.linkGroups ? Pipewire.linkGroups.values : [], out = []
    for (var i = 0; i < all.length; i++) if (InUseModel.kindOf(all[i])) out.push(all[i])
    return out
  }
  readonly property var now: InUseModel.users(groups, PwLinkState.Active, callLine, cameraLine)
  readonly property bool microphoneNow: now.microphone.length > 0
  readonly property bool cameraNow: now.camera.length > 0
  readonly property bool microphone: microphoneNow || microphoneEnd.running
  readonly property bool camera: cameraNow || cameraEnd.running
  readonly property bool active: microphone || camera
  readonly property var lines: InUseModel.lines(now)

  // A link's state and a stream's properties (the app's name) are filled in
  // only for tracked objects.
  PwObjectTracker { objects: root.groups.concat(root.groups.map(function(g) { return g.target })) }

  Timer { id: microphoneEnd; interval: 1000 }
  Timer { id: cameraEnd; interval: 1000 }
  onMicrophoneNowChanged: if (!microphoneNow) microphoneEnd.restart()
  onCameraNowChanged: if (!cameraNow) cameraEnd.restart()

  Process {
    id: cameraWatch
    command: ["omamobile-camera-watch"]
    running: true
    stdout: SplitParser { onRead: function(line) { root.cameraLine = String(line) } }
    onExited: { root.cameraLine = ""; cameraRestart.restart() }
  }
  Timer { id: cameraRestart; interval: 30000; onTriggered: cameraWatch.running = true }
}
