#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""The pull-down's volume slider, as QuickSettings.qml chooses what it moves: on the pinned speaker the playing
role's sink, with earphones their own level, without role sinks the speaker as before."""
import os
import subprocess
import sys
import tempfile
from pathlib import Path

RUNNER = "/usr/lib/qt6/bin/qmltestrunner"
if not os.path.exists(RUNNER):
    sys.exit(77)
source = (Path(__file__).parent.parent / "plugins/omamobile.quicksettings/QuickSettings.qml").read_text()
start = source.index("    function node(name) {", source.index("id: audio\n"))
end = source.index("    function firstSink() {", start)
functions = source[start:end]
start = source.index("  function volumeBar(direction) {")
bar = source[start:source.index("\n  }\n", start) + 5]

qml = """import QtQuick
import QtTest
TestCase {
    name: "VolumeTarget"
    QtObject {
        id: Pipewire
        property var nodes: ({ values: [] })
        property var linkGroups: ({ values: [] })
    }
    QtObject {
        id: quickshell
        property var executed: []
        function execDetached(argv) { executed = executed.concat([argv.join(" ")]) }
    }
    %s
    QtObject {
        id: audio
        property var output: null
        %s
    }
    function sinkNamed(n) { return { name: n, audio: ({}) } }
    function test_target() {
        var speaker = sinkNamed("alsa_output.platform-sound.HiFi__Speaker__sink")
        var media = sinkNamed("omamobile.role.media"), ring = sinkNamed("omamobile.role.ring")
        audio.output = speaker
        Pipewire.nodes = { values: [speaker, media, ring] }
        compare(audio.controlled().name, "omamobile.role.media")
        media.audio = { volume: 0.3 }
        compare(audio.keyLevel("up"), 35)
        compare(audio.keyLevel("down"), 25)
        media.audio = { volume: 0.02 }
        compare(audio.keyLevel("down"), 0)
        // the key's bar is really asked for (a plugin's shell.summon of the OSD is refused by the shell)
        compare(volumeBar("up"), "7")
        compare(volumeBar("down"), "0")
        compare(quickshell.executed, ["omarchy-osd -i volume-high -p 7", "omarchy-osd -i volume-muted -p 0"])
        Pipewire.linkGroups = { values: [{ source: { isStream: true }, target: ring }] }
        compare(audio.controlled().name, "omamobile.role.ring")
        compare(audio.keyLevel("up"), -1)
        var phones = sinkNamed("bluez_output.made-up")
        audio.output = phones
        compare(audio.controlled().name, "bluez_output.made-up")
        audio.output = speaker
        Pipewire.nodes = { values: [speaker] }
        compare(audio.controlled().name, speaker.name)
    }
}
""" % (bar.replace("Quickshell.", "quickshell."), functions)

with tempfile.TemporaryDirectory() as d:
    path = Path(d) / "tst_volume.qml"
    path.write_text(qml.replace("id: Pipewire", "id: pipewire").replace("Pipewire.", "pipewire."))
    r = subprocess.run([RUNNER, "-input", str(path)], env=dict(os.environ, QT_QPA_PLATFORM="offscreen"), capture_output=True, text=True, timeout=60)
    print(r.stdout[-3000:])
    sys.exit(r.returncode)
