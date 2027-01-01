// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// One kind of vibration on the page Sound & Haptics > Vibration: its values as sliders, how it starts, "Try" (plays this one
// alone, backends/haptics.py try) and the way back to the values it came with. Every value is a setting of its own.
Rectangle {
    id: card
    property string title
    property string what                // what `haptics.py try` calls it
    property string enabledId: ""       // a switch of its own
    property var sliders: []            // [{ id, name }]
    property string softId: ""
    property bool playing: false
    signal tried(string what)
    readonly property var ids: sliders.map(s => s.id).concat(softId ? [softId] : [])
    readonly property var soft: (store.revision, softId ? store.setting(softId) : ({}))
    readonly property var power: (store.revision, enabledId ? store.setting(enabledId) : ({ value: true }))
    readonly property int limit: { const m = (store.revision, store.setting("haptics.max")).value; return typeof m === "number" ? m : 100 }
    readonly property bool changed: (store.revision, ids.some(i => { const s = store.setting(i); return s.default !== undefined && s.value !== undefined && s.value !== null && String(s.value) !== String(s.default) }))
    property int strength: 0
    property double movedAt: 0
    property var savers: []

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 28
    radius: SettingsStyle.radius(width, 64)
    color: SettingsStyle.fill("normal")
    border.width: 1; border.color: SettingsStyle.separator

    function back() { for (const i of ids) { const s = store.setting(i); if (String(s.value) !== String(s.default)) store.reset(i) } }
    // the phone gets a slider's value while it moves, one after the other: what is tried is the last of them
    function play() { wait.interval = Math.max(1, 700 - (Date.now() - movedAt)); wait.restart() }
    Timer { id: wait; onTriggered: card.tried(card.what) }

    ColumnLayout {
        id: col
        anchors.fill: parent; anchors.margins: 14; spacing: 6
        RowLayout {
            Layout.fillWidth: true; spacing: 12
            SettingsLabel { text: card.title; color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); wrapMode: Text.Wrap; Layout.fillWidth: true }
            SettingsSwitch {
                visible: card.enabledId !== ""
                Accessible.name: card.power.title || ""
                checked: card.power.value === true
                enabled: card.power.checking !== true && card.power.unread !== true && card.power.locked !== true
                onToggled: store.set(card.enabledId, checked)
            }
            SettingsButton {
                objectName: "try-" + card.what
                Accessible.name: qsTr("Try: %1").arg(card.title)
                text: card.playing ? qsTr("Stop") : qsTr("Try"); highlighted: true
                onClicked: card.play()
            }
        }
        Repeater {
            model: card.sliders
            delegate: ColumnLayout {
                id: line
                required property var modelData
                required property int index
                readonly property var s: (store.revision, store.setting(modelData.id))
                readonly property bool known: s.checking !== true && s.unread !== true && s.value !== undefined && s.value !== null
                visible: s.id !== undefined
                Layout.fillWidth: true; spacing: 0
                opacity: s.offBecause !== undefined ? .5 : 1
                RowLayout {
                    Layout.fillWidth: true
                    SettingsLabel { text: line.modelData.name; color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(14); Layout.fillWidth: true }
                    SettingsLabel {
                        text: line.s.unread === true ? qsTr("can't read it") : !line.known ? "…" : store.display(slider.value, line.modelData.id)
                        color: SettingsStyle.accent; font.pixelSize: SettingsStyle.fontPx(15)
                    }
                }
                SettingsSlider {
                    id: slider
                    objectName: line.modelData.id
                    Accessible.name: line.s.title || ""
                    Layout.fillWidth: true
                    from: line.s.min !== undefined ? line.s.min : 0; to: line.s.max !== undefined ? line.s.max : 100
                    stepSize: line.s.step || 1; snapMode: Slider.SnapAlways
                    enabled: line.known && line.s.locked !== true && line.s.offBecause === undefined
                    // as on a setting's own page: what the finger chose counts until it is saved
                    property var held: null
                    property var sent: null
                    value: held !== null ? held : typeof line.s.value === "number" ? line.s.value : from
                    onValueChanged: if (line.index === 0) card.strength = value
                    onMoved: { held = value; card.movedAt = Date.now(); store.preview(line.modelData.id, value); settle.restart() }
                    onPressedChanged: if (!pressed && held !== null) settle.restart()
                    function save() { if (held !== null && held !== sent && held !== line.s.value) { sent = held; store.set(line.modelData.id, held) } }
                    Component.onDestruction: save()
                    Timer {
                        id: settle
                        interval: 1000
                        onTriggered: {
                            if (slider.pressed || line.s.saving === true) restart()
                            else if (slider.held !== null && slider.held !== slider.sent && slider.held !== line.s.value) { slider.save(); restart() }
                            else { slider.held = null; slider.sent = null }
                        }
                    }
                }
            }
        }
        RowLayout {
            objectName: card.softId
            visible: card.soft.id !== undefined
            Layout.fillWidth: true; spacing: 8
            SettingsLabel { text: qsTr("Starts"); color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(14); Layout.fillWidth: true }
            Repeater {
                model: [{ on: false, name: qsTr("At once") }, { on: true, name: qsTr("Softly") }]
                delegate: SettingsButton {
                    required property var modelData
                    objectName: card.softId + (modelData.on ? "-on" : "-off")
                    text: modelData.name
                    enabled: card.soft.checking !== true && card.soft.unread !== true && card.soft.locked !== true
                    highlighted: card.soft.value === modelData.on
                    onClicked: if (!highlighted) { card.movedAt = Date.now(); store.set(card.softId, modelData.on) }
                }
            }
        }
        SettingsLabel {
            visible: text !== ""
            text: card.soft.note || ""
            color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true
        }
        SettingsLabel {
            visible: card.strength > card.limit
            text: qsTr("The vibration limit is %1 %: it buzzes no harder than that.").arg(card.limit)
            color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true
        }
        SettingsButton {
            objectName: "back-" + card.what
            visible: card.changed
            flat: true; Layout.fillWidth: true
            text: qsTr("Back to our values")
            onClicked: card.back()
        }
    }
}
