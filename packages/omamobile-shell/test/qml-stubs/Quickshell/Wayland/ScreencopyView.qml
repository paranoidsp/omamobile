// SPDX-License-Identifier: MIT
import QtQuick

// A capture that never gets a frame until a test says so (hasContent), and
// then paints its window's colour (a test window's `colour`, else grey).
// Without a source it has no frame, as Quickshell's drops its context.
Item {
  property var captureSource: null
  property bool live: false
  property bool hasContent: false
  // A recording Hyprland fails just never gets a frame, as Quickshell's
  // (0.3.2) ends it without emitting its stopped signal.
  property int starts: 0
  // The window's size in pixels as of the latest picture (a test window's
  // `pixels`), and how often a picture was asked for again.
  property size sourceSize: Qt.size(-1, -1)
  property int retakes: 0
  function look() { sourceSize = hasContent && captureSource && captureSource.pixels ? captureSource.pixels : Qt.size(-1, -1) }
  function captureFrame() { retakes++; look() }
  onHasContentChanged: look()
  onCaptureSourceChanged: if (!captureSource) hasContent = false; else starts++
  Rectangle {
    anchors.fill: parent
    visible: parent.hasContent
    color: parent.captureSource && parent.captureSource.colour !== undefined ? parent.captureSource.colour : "grey"
  }
}
