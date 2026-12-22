// SPDX-License-Identifier: MIT
import QtQuick

// Reads nothing: the test calls the handlers itself where it needs a file.
QtObject {
  property string path: ""
  property bool printErrors: true
  property bool watchChanges: false
  signal loaded()
  signal loadFailed()
  signal fileChanged()
  function reload() {}
  function text() { return "" }
}
