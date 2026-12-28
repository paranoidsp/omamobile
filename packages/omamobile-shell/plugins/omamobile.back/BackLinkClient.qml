// SPDX-License-Identifier: MIT
import QtQuick
import "BackLink.js" as BackLink

// A surface's place in Back's list (BackLink.js says why it exists). Another
// plugin loads this file from here, beside BackLink.js, so every plugin
// shares the one script:
//
//   Loader {
//     source: Qt.resolvedUrl("../omamobile.back/BackLinkClient.qml")
//     onLoaded: {
//       item.name = "my sheet"
//       item.handler = function() { root.close() }
//       item.active = Qt.binding(function() { return root.opened })
//     }
//   }
//
// While `active` is true the handler is on the list; the moment it is false,
// or this item goes, it is off. `handler` does one level of Back and returns
// false only when it found nothing to do. `tier` is "surface", "keyboard" for
// the on-screen keyboard, or "on-keyboard" for what sits on it.
Item {
  id: client

  property bool active: false
  property var handler: null
  property string tier: "surface"
  property string name: ""
  // The layer namespace of a full-screen sheet whose window stays mapped while
  // it is closed: Hyprland can't tell Back that it opened, so `sheetOpen` does.
  // Set it once the window is on the screen: the strips have to come after it.
  property string sheet: ""
  property bool sheetOpen: false
  // Optional password-prompt state published by this owner (e.g. Wi-Fi password
  // or Bluetooth PIN/passkey sheet), and the combined live state across all
  // prompt sources (foreign polkit prompts included).
  property string promptName: ""
  property bool promptActive: false
  property bool promptOpen: false
  // Whether it is on the list now, for the tests.
  property bool registered: false

  function onPromptChanged(open) {
    client.promptOpen = !!open
  }

  function run() {
    if (typeof client.handler !== "function") return false
    return client.handler() !== false
  }

  function sync() {
    if (client.active && typeof client.handler === "function") {
      client.registered = BackLink.register(client, client.run, client.tier, client.name)
    } else {
      BackLink.unregister(client)
      client.registered = false
    }
    if (client.sheet) BackLink.setSheet(client.sheet, client.sheetOpen)
    if (client.promptName) BackLink.setPromptSource(client.promptName, client.promptActive)
  }

  Component.onCompleted: BackLink.watchPrompt(onPromptChanged)
  onActiveChanged: sync()
  onHandlerChanged: sync()
  onTierChanged: sync()
  onNameChanged: sync()
  onSheetChanged: sync()
  onSheetOpenChanged: sync()
  onPromptNameChanged: sync()
  onPromptActiveChanged: sync()
  Component.onDestruction: {
    BackLink.unwatchPrompt(onPromptChanged)
    BackLink.unregister(client)
    if (client.sheet) BackLink.setSheet(client.sheet, false)
    if (client.promptName) BackLink.setPromptSource(client.promptName, false)
  }
}
