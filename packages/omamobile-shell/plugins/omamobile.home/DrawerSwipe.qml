// SPDX-License-Identifier: MIT
import QtQuick
import "HomeModel.js" as HomeModel

// Swipe down anywhere on the home screen for the notifications, and
// swipe up for the app drawer, as on Android:
// the drawer (omamobile.launcher, reached through its DrawerLink.js) rises
// with the finger, and letting go opens it on an upward flick or past a
// quarter of the way, or lets it fall back (the drawer decides, in
// gestureEnd). Home.qml lays this over the pages, above LongPressEdit.
//
// The direction is Qt's own decision at its drag threshold (about 10 px):
// a DragHandler with its x axis off activates only on a mostly vertical
// drag, so a mostly sideways one stays the pager's and turns the page
// (`vertical` holds the pager off a mostly vertical one: it needs only
// 10 px sideways, and a quick stroke leaning 20 degrees has those in its
// first move), and
// a tap or a hold never moves that far, so tiles, widgets and the long
// press keep theirs; once it activates it takes the touch, and whatever
// was pressed under it lets go without a click. It takes touch only: a
// DragHandler stops a mouse press from reaching the tiles under it (as
// LongPressEdit found, issue #147).
//
// A touch that lands on something that drags vertically itself (an OWL
// column that scrolls, a widget's own drag, a slider) is that widget's:
// the press is checked first, from the item above, and this swipe sits
// that touch out.
Item {
  id: swipe

  // The home screen (sawTouch), the pager the widgets are in, and the
  // drawer (DrawerLinkClient's), or null when it is out of reach.
  property var home: null
  property Item pages: null
  property var drawer: null
  // HomeModel.drawerSwipeAllowed: nothing over the home screen.
  property bool active: true

  // The finger is moving the drawer now, and how far up it has gone (px).
  readonly property bool swiping: drag.active && drag.up
  property real travel: 0
  // This touch landed on a widget's own vertical gesture.
  property bool blocked: false
  // This touch went more up or down than sideways as it passed the drag
  // threshold: the pager is not interactive meanwhile.
  property bool vertical: false
  property bool decided: false
  // The time (ms) the finger's speed is measured by; the tests set their own.
  property var clock: function() { return Date.now() }

  // Without the drawer in reach: open it through the host.
  signal fallbackOpen()
  // A swipe down came far enough: the shade opens under the finger, once.
  signal shade()

  // The item under a point (scene coordinates) that claims vertical drags
  // for itself, if any, below `pages`.
  function innerGestureAt(scenePos) {
    return pages ? claimedIn(pages, scenePos) : false
  }

  // Every item under the point, not only the topmost that childAt gives: a
  // ListView has an empty highlight item over its pages, and childAt stopped
  // there, so no widget's own gesture was ever found.
  function claimedIn(item, scenePos) {
    var kids = item.children
    for (var i = 0; i < kids.length; i++) {
      var kid = kids[i]
      if (!kid.visible) continue
      var p = kid.mapFromItem(null, scenePos.x, scenePos.y)
      var inside = kid.contains(p)
      if (inside && claimsVertical(kid)) return true
      if ((inside || kid === item.contentItem) && claimedIn(kid, scenePos)) return true
    }
    return false
  }

  function claimsVertical(item) {
    if (item.enabled === false) return false
    // A Flickable with somewhere to scroll up or down.
    if (item.flickableDirection !== undefined && item.interactive === true
        && item.flickableDirection !== Flickable.HorizontalFlick && item.contentHeight > item.height + 1) return true
    // An OWL node with an onDrag handler.
    if (item.handlers && item.handlers.onDrag) return true
    // A MouseArea that keeps its drags (an OWL slider).
    if (item.preventStealing === true) return true
    return false
  }

  // Decides at the press, before the DragHandler below sees it.
  Item {
    anchors.fill: parent
    z: 1
    PointHandler {
      acceptedDevices: PointerDevice.TouchScreen
      enabled: swipe.active
      onPointChanged: {
        if (!active || swipe.decided || swipe.blocked) return
        var dx = Math.abs(point.scenePosition.x - point.scenePressPosition.x)
        var dy = Math.abs(point.scenePosition.y - point.scenePressPosition.y)
        if (Math.max(dx, dy) < dragThreshold) return
        swipe.decided = true
        swipe.vertical = dy > dx
      }
      onActiveChanged: {
        swipe.vertical = false
        swipe.decided = false
        if (!active) return
        swipe.blocked = swipe.innerGestureAt(point.scenePressPosition)
        // Wake the drawer's window now, while the finger hasn't moved, so
        // its first frame of the swipe isn't a wake-up from idle.
        if (!swipe.blocked && swipe.drawer && typeof swipe.drawer.gesturePrepare === "function") {
          try { swipe.drawer.gesturePrepare() } catch (e) { }
        }
      }
    }
  }

  Item {
    anchors.fill: parent

    DragHandler {
      id: drag
      target: null
      xAxis.enabled: false
      acceptedDevices: PointerDevice.TouchScreen
      enabled: swipe.active && !swipe.blocked

      // Going up (decided at activation), the drawer took the swipe, and
      // the finger's recent positions (scene y), for its speed.
      property bool up: false
      property bool shadeSent: false
      property bool linked: false
      property var samples: []

      onActiveChanged: {
        if (active) {
          up = centroid.scenePosition.y < centroid.scenePressPosition.y
          samples = HomeModel.addSample([], swipe.clock(), centroid.scenePosition.y)
          swipe.travel = 0
          linked = false
          shadeSent = false
          if (swipe.home && typeof swipe.home.sawTouch === "function") swipe.home.sawTouch()
          if (!up) return
          swipe.travel = Math.max(0, centroid.scenePressPosition.y - centroid.scenePosition.y)
          try {
            linked = !!swipe.drawer && swipe.drawer.gestureBegin() === true
            if (linked && swipe.travel > 0) swipe.drawer.gestureMove(swipe.travel)
          } catch (e) { linked = false }
          return
        }
        if (!up) return
        up = false
        var speed = HomeModel.speedOf(samples, swipe.clock())
        var travel = swipe.travel
        swipe.travel = 0
        if (linked) {
          linked = false
          try { swipe.drawer.gestureEnd(speed) } catch (e) { }
        } else if (HomeModel.drawerFallbackOpens(travel, speed)) {
          swipe.fallbackOpen()
        }
      }

      onCentroidChanged: {
        if (active && !up && !shadeSent
            && centroid.scenePosition.y - centroid.scenePressPosition.y >= HomeModel.SHADE_TRAVEL) {
          shadeSent = true
          swipe.shade()
        }
        if (!active || !up) return
        swipe.travel = Math.max(0, centroid.scenePressPosition.y - centroid.scenePosition.y)
        HomeModel.addSampleInPlace(samples, swipe.clock(), centroid.scenePosition.y)
        if (linked) {
          try { swipe.drawer.gestureMove(swipe.travel) } catch (e) { linked = false }
        }
      }
    }
  }
}
