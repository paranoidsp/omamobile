// SPDX-License-Identifier: MIT
// The 3x3 pattern grid for enrolment in Settings. The geometry and the stroke rules are the lock's own
// PatternModel.js (omamobile-omarchy 0053, vendored byte for byte; test/pattern-model-sync checks it), so a
// pattern drawn here is the same digits the lock will see. The lock's PatternPad.qml itself needs Quickshell,
// which this app does not load, so this is its Settings-styled twin.
import QtQuick
import "PatternModel.js" as PatternModel

Item {
    id: pad
    signal drawn(string digits)
    signal tooShort()
    property var sequence: []
    property bool error: false
    property point finger: Qt.point(-1, -1)
    property bool tracking: false
    property color tone: error ? SettingsStyle.error : SettingsStyle.accent
    readonly property real cell: width / 3
    readonly property real dot: Math.max(10, Math.round(cell * 0.14))
    implicitWidth: 300; implicitHeight: width; height: width

    function clear() { sequence = []; tracking = false; finger = Qt.point(-1, -1); error = false; trail.requestPaint() }
    function centre(d) { const i = d - 1; return Qt.point((i % 3 + 0.5) * cell, (Math.floor(i / 3) + 0.5) * cell) }
    function take(x, y) {
        const d = PatternModel.dotAt(x, y, width, 0.38)
        if (d) sequence = PatternModel.extend(sequence, d)
    }

    Canvas {
        id: trail
        anchors.fill: parent
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            const seq = pad.sequence
            if (seq.length === 0) return
            ctx.strokeStyle = pad.tone; ctx.globalAlpha = 0.75
            ctx.lineWidth = Math.max(3, pad.dot * 0.45); ctx.lineCap = "round"; ctx.lineJoin = "round"
            ctx.beginPath()
            let p = pad.centre(seq[0]); ctx.moveTo(p.x, p.y)
            for (let i = 1; i < seq.length; i++) { p = pad.centre(seq[i]); ctx.lineTo(p.x, p.y) }
            if (pad.tracking && pad.finger.x >= 0) ctx.lineTo(pad.finger.x, pad.finger.y)
            ctx.stroke()
        }
    }
    Repeater {
        model: 9
        delegate: Item {
            required property int index
            readonly property bool taken: pad.sequence.indexOf(index + 1) >= 0
            x: (index % 3) * pad.cell; y: Math.floor(index / 3) * pad.cell
            width: pad.cell; height: pad.cell
            Rectangle {
                anchors.centerIn: parent
                width: pad.cell * 0.6; height: width; radius: width / 2
                color: "transparent"
                border.width: parent.taken ? 2 : 1
                border.color: parent.taken ? pad.tone : SettingsStyle.separator
            }
            Rectangle {
                anchors.centerIn: parent
                width: parent.taken ? pad.dot * 1.5 : pad.dot; height: width; radius: width / 2
                color: parent.taken ? pad.tone : SettingsStyle.foreground
                Behavior on width { NumberAnimation { duration: 90 } }
            }
        }
    }
    onSequenceChanged: trail.requestPaint()
    onFingerChanged: trail.requestPaint()
    onErrorChanged: trail.requestPaint()

    MouseArea {
        anchors.fill: parent
        preventStealing: true
        onPressed: m => { pad.error = false; pad.sequence = []; pad.tracking = true; pad.finger = Qt.point(m.x, m.y); pad.take(m.x, m.y) }
        onPositionChanged: m => { if (pad.tracking) { pad.finger = Qt.point(m.x, m.y); pad.take(m.x, m.y) } }
        onReleased: {
            pad.tracking = false; pad.finger = Qt.point(-1, -1)
            if (pad.sequence.length === 0) return
            if (PatternModel.longEnough(pad.sequence)) pad.drawn(PatternModel.digits(pad.sequence))
            else { pad.error = true; pad.tooShort() }
        }
    }
}
