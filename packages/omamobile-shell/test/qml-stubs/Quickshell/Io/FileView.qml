// SPDX-License-Identifier: MIT
import QtQuick

// Reads nothing: the test calls the handlers itself where it needs a file,
// or sets stubText.
QtObject {
  property string path: ""
  property bool printErrors: true
  property bool watchChanges: false
  property bool blockLoading: false
  property string stubText: ""
  signal loaded()
  signal loadFailed()
  signal fileChanged()
  function reload() { if (stubText !== "") loaded() }
  function text() { return stubText }
}
