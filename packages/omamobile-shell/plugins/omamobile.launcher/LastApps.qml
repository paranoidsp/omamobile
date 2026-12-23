// SPDX-License-Identifier: MIT
import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import "LauncherModel.js" as LauncherModel

// The apps by last use, for a slide along the home pill: to the right the app
// used before this one, further back with each slide, to the left forward
// again, as on Android. While slides follow each other the order stays as it
// was at the first one; else the second slide would only come back. After
// `restMs` without a slide, or once another app was opened some other way,
// the app on the screen is the last used one again.
Item {
  id: apps

  property int restMs: 5000
  // An app is on the screen; on the home screen the first step is the last app.
  property bool appOnScreen: false

  property var used: []
  property var run: null

  function noteUse(toplevel) {
    if (!toplevel || used[0] === toplevel) return
    used = [toplevel].concat(used.filter(function(w) { return w !== toplevel }))
  }

  function workspaceOf(toplevel) {
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++)
      if (list[i].wayland === toplevel) return list[i].workspace ? list[i].workspace.id : null
    return null
  }

  function current() {
    var active = ToplevelManager.activeToplevel
    if (run && rest.running && (run.at < 0 ? !appOnScreen : appOnScreen && run.windows[run.at] === active)) return run
    var open = ToplevelManager.toplevels.values
    var windows = LauncherModel.appRun(open, used, workspaceOf)
    return { windows: windows, at: appOnScreen ? windows.indexOf(active) : -1 }
  }

  // The window one step away (1: used before, -1: after), or null.
  function peek(step) {
    var now = current()
    var to = now.at + step
    var there = to >= 0 && to < now.windows.length ? now.windows[to] : null
    return there && ToplevelManager.toplevels.values.indexOf(there) >= 0 ? there : null
  }

  function go(step) {
    var there = peek(step)
    if (!there) return false
    var now = current()
    run = { windows: now.windows, at: now.at + step }
    rest.restart()
    there.activate()
    return true
  }

  Timer { id: rest; interval: apps.restMs; onTriggered: apps.run = null }

  Connections {
    target: ToplevelManager
    function onActiveToplevelChanged() { apps.noteUse(ToplevelManager.activeToplevel) }
  }
  Component.onCompleted: noteUse(ToplevelManager.activeToplevel)
}
