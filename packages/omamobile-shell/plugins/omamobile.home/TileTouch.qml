// SPDX-License-Identifier: MIT
import QtQuick

// The touch on an app or folder tile: a tap opens it, and a hold picks it up
// without letting go first, as on Android. On a page the hold is
// LongPressEdit's (it turns edit mode on under the finger); in an open
// folder (`carryOnHold`) it is this area's own. `carrier` is who moves the
// tile then (Home.qml's Cell, FolderView.qml): carryStart, carry, carryEnd
// and carryCancel, with positions in this area's coordinates.
MouseArea {
  id: touch

  property bool editing: false
  property bool carryOnHold: false
  property var carrier: null
  signal tapped()

  property bool held: false
  property bool carrying: false
  property point start
  // Where the finger went down on the screen: the rows move under it when
  // edit mode's toolbar comes, and that is no drag.
  property point pressedAt

  // Kept through the press when edit mode comes on, so the same finger can
  // go on to drag. In edit mode Home's own area lies over the tile.
  enabled: !editing || pressed
  preventStealing: held || (editing && pressed)
  // A hold is the long press, not a click: taking it here keeps its release
  // from launching the app. Qt 6.12 still sent the click after edit mode had
  // disabled this MouseArea mid-press.
  pressAndHoldInterval: 500
  onPressAndHold: function(mouse) { mouse.accepted = true; held = true }
  onPressed: function(mouse) { held = false; carrying = false; start = Qt.point(mouse.x, mouse.y); pressedAt = mapToItem(null, mouse.x, mouse.y) }
  onPositionChanged: function(mouse) {
    if (!carrier || !pressed || !(editing || (carryOnHold && held))) return
    if (!carrying) {
      var now = mapToItem(null, mouse.x, mouse.y)
      if (Math.abs(now.x - pressedAt.x) + Math.abs(now.y - pressedAt.y) < 12) return
      carrying = true
      carrier.carryStart(touch, start.x, start.y)
    }
    carrier.carry(touch, mouse.x, mouse.y)
  }
  onReleased: {
    if (!carrying) return
    carrying = false
    carrier.carryEnd()
  }
  onCanceled: {
    held = false
    if (carrying) { carrying = false; carrier.carryCancel() }
  }
  onClicked: if (!editing && !held) tapped()
}
