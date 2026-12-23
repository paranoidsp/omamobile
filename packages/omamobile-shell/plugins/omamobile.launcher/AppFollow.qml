// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell.Wayland

// The app under the finger while it swipes on the home pill: up, it shrinks
// and follows; sideways, it slides with the app used before or after beside
// it. Let go too early and it springs back. Hyprland has no way to move a
// window with a touch, so this is a still of each window, taken as the finger
// lands, over the wallpaper and over the real one. It only draws: what a swipe
// does is decided on the pill (Launcher.qml), and without a still (the capture
// failed or is late) the swipe works as before, with nothing to see.
Item {
  id: follow

  property string wallpaper: ""
  // From this item's top to the screen's, and the screen's height: the
  // wallpaper lies where the real one does.
  property real above: 0
  property real screenHeight: height
  property color backdrop: "black"
  property int gap: 16

  property var current: null
  property var before: null
  property var after: null
  property real dx: 0
  property real lift: 0
  property bool moved: false
  readonly property bool shown: visible

  visible: moved && still.hasContent
  clip: true

  function begin(now, earlier, later) {
    stop()
    before = earlier
    after = later
    current = now
  }

  // Sideways, or up by `up` px; never both.
  function move(x, up) {
    if (!current) return
    var there = x > 0 ? before : after
    dx = there ? x : x / 6
    lift = Math.max(0, up)
    moved = true
  }

  // step: as LauncherModel.slideStep; home: gone upwards; else back in place.
  function end(step, home) {
    if (!current) return
    if (!visible) { stop(); return }
    toX.to = step === 0 ? 0 : step * (width + gap)
    toLift.to = home ? height * 0.6 : 0
    fade.to = home ? 0 : 1
    leaving.start()
  }

  function stop() {
    leaving.stop()
    moved = false
    current = before = after = null
    dx = lift = 0
    stage.opacity = 1
  }

  SequentialAnimation {
    id: leaving
    ParallelAnimation {
      NumberAnimation { id: toX; target: follow; property: "dx"; duration: 180; easing.type: Easing.OutCubic }
      NumberAnimation { id: toLift; target: follow; property: "lift"; duration: 180; easing.type: Easing.OutCubic }
      NumberAnimation { id: fade; target: stage; property: "opacity"; duration: 180 }
    }
    // The real window has faded in below by now (hypr/phone.lua: 200 ms).
    PauseAnimation { duration: 60 }
    ScriptAction { script: follow.stop() }
  }

  Item {
    id: stage
    anchors.fill: parent

    Rectangle { anchors.fill: parent; color: follow.backdrop }
    Image {
      y: -follow.above
      width: parent.width
      height: follow.screenHeight
      source: follow.current ? follow.wallpaper : ""
      sourceSize: Qt.size(width, height)
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
    }

    ScreencopyView {
      id: still
      objectName: "followStill"
      width: parent.width
      height: parent.height
      x: follow.dx
      y: -follow.lift * 0.5
      // Half its size with the finger three quarters of the way up.
      scale: 1 - 0.5 * Math.min(1, follow.lift / (follow.height * 0.75 || 1))
      captureSource: follow.current
      live: false
    }
    ScreencopyView {
      width: parent.width
      height: parent.height
      x: follow.dx - width - follow.gap
      visible: follow.dx > 0
      captureSource: follow.before
      live: false
    }
    ScreencopyView {
      width: parent.width
      height: parent.height
      x: follow.dx + width + follow.gap
      visible: follow.dx < 0
      captureSource: follow.after
      live: false
    }
  }
}
