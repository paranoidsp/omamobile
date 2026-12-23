// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "."
// Alarms (backends/alarms.sh): the ones `mobile-os alarm` keeps, whoever set them. "next" is systemd's own answer, so a row
// says when it will ring, not when it should.
Item {
    id: page
    property var alarms: []
    property bool stayOff: false      // the sound mode keeps them off now
    property bool loaded: false
    property bool busy: false         // a change is running: no second one
    property string status: ""
    property bool failed: false
    property int reqId: -1
    property int changeId: -1
    property string changing: ""      // the verb of changeId
    property string gone: ""          // what Undo brings back
    property bool undoable: false
    property var draft: null          // the alarm in the form; null: the list
    property real now: Date.now() / 1000
    readonly property bool inner: draft !== null   // Main.qml: Back leaves the form first
    readonly property var dayNames: [qsTr("Mon"), qsTr("Tue"), qsTr("Wed"), qsTr("Thu"), qsTr("Fri"), qsTr("Sat"), qsTr("Sun")]
    readonly property var codes: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    function back() { if (!inner) return false; close(); return true }
    function close() { nameField.focus = false; Qt.inputMethod.hide(); draft = null; failed = false; status = "" }
    function two(n) { return (n < 10 ? "0" : "") + n }
    function daysText(days) {
        const d = Array.from(days), s = d.join("")
        return s === "0123456" ? qsTr("Every day") : s === "01234" ? qsTr("Weekdays") : s === "56" ? qsTr("Weekends") : d.map(i => dayNames[i]).join(", ")
    }
    function dayText(date) {      // of a one-time alarm
        const from = new Date(now * 1000), days = Math.round((new Date(date.getFullYear(), date.getMonth(), date.getDate()) - new Date(from.getFullYear(), from.getMonth(), from.getDate())) / 864e5)
        return days === 0 ? qsTr("Today") : days === 1 ? qsTr("Tomorrow") : date.toLocaleDateString(Qt.locale(), "ddd d MMM")
    }
    function untilText(t) {
        const m = Math.max(1, Math.ceil((t - now) / 60)), h = Math.floor(m / 60), d = Math.floor(h / 24)
        return d > 0 ? qsTr("in %1 d %2 h").arg(d).arg(h % 24) : h > 0 ? qsTr("in %1 h %2 min").arg(h).arg(m % 60) : qsTr("in %1 min").arg(m)
    }
    function clock(t) { const d = new Date(t * 1000); return two(d.getHours()) + ":" + two(d.getMinutes()) }
    function detail(a) {
        if (a.damaged) return a.next > 0 ? qsTr("Its name and days can't be read. It still rings: %1, %2.").arg(dayText(new Date(a.next * 1000))).arg(clock(a.next))
                                         : qsTr("Its name and days can't be read. It won't ring.")
        if (a.ringing) return qsTr("Ringing now")
        if (a.snooze) return a.next > 0 ? qsTr("Rings again %1").arg(untilText(a.next)) : qsTr("Won't ring again")
        const at = a.date ? new Date(a.date + "T" + a.time + ":00") : null
        const when = a.days === null || a.days === undefined ? qsTr("Own schedule: %1").arg(a.calendar) : at ? (at.getTime() / 1000 > now ? dayText(at) : qsTr("Once")) : daysText(a.days)
        if (!a.on) return when
        return when + ", " + (a.next === 0 ? qsTr("but it won't ring. Turn it off and on again.") : a.next > 0 ? untilText(a.next) : qsTr("next time not known"))
    }
    function plain(a) { return !a.damaged && !a.snooze && a.days !== null && a.days !== undefined }   // the form can show it

    function refresh() { if (!busy) reqId = actions.run("alarms", ["list"]) }
    function change(args) { if (busy) return; busy = true; failed = false; status = ""; changing = args[0]; if (args[0] !== "rm") gone = ""; changeId = actions.run("alarms", args) }
    function remove(a) { const name = a.damaged ? qsTr("The damaged alarm") : qsTr("\"%1\"").arg(a.label); change(["rm", a.id]); gone = name }
    function edit(a) {
        failed = false; status = ""
        draft = a ? { id: a.id, time: a.time, days: Array.from(a.days), label: a.label, date: a.date || "" } : { id: "", time: "07:00", days: [], label: "", date: "" }
        form.days = draft.days.slice()
        nameField.text = a ? a.label : ""
        hours.set(Number(draft.time.slice(0, 2))); minutes.set(Number(draft.time.slice(3)))
    }
    function save() {
        const time = two(hours.currentIndex) + ":" + two(minutes.currentIndex), days = form.days.map(i => codes[i]).join(",") || "once"
        const label = nameField.text.trim()
        nameField.focus = false; Qt.inputMethod.hide()
        if (draft.id === "") { change(["add", time, days, label]); return }
        const sameTime = time === draft.time, sameDays = form.days.join() === draft.days.join()
        if (sameTime && sameDays && label === draft.label) close()
        else change(["edit", draft.id, sameTime ? "" : time, sameDays ? "" : days, label])
    }
    function apply(r) {
        if (!r.alarms) return
        now = Date.now() / 1000
        alarms = r.alarms; stayOff = r.stay_off === true; undoable = r.undo === true; loaded = true
    }
    Component.onCompleted: refresh()
    // the assistant may have set or changed one meanwhile
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive) page.refresh() }
    }
    Timer { interval: 30000; repeat: true; running: Qt.application.state === Qt.ApplicationActive && !page.inner; onTriggered: { page.now = Date.now() / 1000; page.refresh() } }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "alarms") return
            if (id === page.reqId && !page.busy) {        // one asked for before a change would show the old list
                page.apply(r)
                if (r.error && !page.loaded) { page.failed = true; page.status = r.error }
            } else if (id === page.changeId) {
                page.busy = false; page.changeId = -1
                page.apply(r)
                if (r.error) { page.failed = true; page.status = r.error; if (page.changing === "rm") page.gone = ""; page.refresh(); return }
                if (page.changing === "add" || page.changing === "edit") page.close()
                const a = page.alarms.find(x => x.id === r.id)
                if (a && a.on && a.next > 0) page.status = qsTr("%1 rings %2").arg(a.time || a.label).arg(page.untilText(a.next))
            }
        }
    }
    component Note: SettingsLabel { color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Wheel: Tumbler {
        id: wheel
        // a jump, not a spin: the form opens on the alarm's time
        function set(i) { positionViewAtIndex(i, Tumbler.Center); currentIndex = i }
        implicitWidth: 96; implicitHeight: 220
        visibleItemCount: 5; wrap: true
        font.family: SettingsStyle.fontFamily
        background: Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: parent.height / 5
            radius: SettingsStyle.radius(width, height); color: SettingsStyle.fill("selected")
        }
        delegate: Text {
            required property int index
            text: page.two(index)
            color: SettingsStyle.foreground
            opacity: 1 - Math.min(.75, Math.abs(Tumbler.displacement) * .35)
            font.family: SettingsStyle.fontFamily; font.pixelSize: SettingsStyle.fontPx(Math.abs(Tumbler.displacement) < .5 ? 30 : 22)
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            // the numbers move along with a finger, so turning the wheel would count as a tap on one
            TapHandler { onTapped: point => { if (Math.abs(point.scenePosition.y - point.scenePressPosition.y) < 12) wheel.currentIndex = index } }
        }
    }

    // ---- the list
    ColumnLayout {
        anchors.fill: parent
        visible: !page.inner
        spacing: 10
        Note { visible: page.status !== ""; text: page.status; color: page.failed ? SettingsStyle.error : backend.foreground }
        Note { visible: page.loaded && page.stayOff; color: SettingsStyle.warning; text: qsTr("Alarms stay off right now, because of the sound mode. You can change that in Settings, Sound & Haptics, Alarms.") }
        RowLayout {
            visible: page.gone !== "" && page.undoable && !page.busy
            Layout.fillWidth: true; spacing: 10
            SettingsLabel { text: qsTr("%1 was deleted.").arg(page.gone); color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
            SettingsButton { text: qsTr("Undo"); onClicked: page.change(["undo"]) }
        }
        Flickable {
            id: list
            objectName: "alarmList"
            Layout.fillWidth: true; Layout.fillHeight: true
            contentHeight: rows.implicitHeight
            clip: true; boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: rows
                width: list.width
                spacing: 10
                Note { visible: page.loaded && page.alarms.length === 0; Layout.topMargin: 20; horizontalAlignment: Text.AlignHCenter; text: qsTr("No alarms yet.\nYou can also ask the assistant for one.") }
                Repeater {
                    model: page.alarms
                    delegate: SettingsItemDelegate {
                        id: row
                        required property var modelData
                        readonly property bool dim: !modelData.damaged && !modelData.on
                        Layout.fillWidth: true
                        implicitHeight: Math.max(84, body.implicitHeight + 24)
                        enabled: !page.busy
                        onClicked: if (page.plain(modelData)) page.edit(modelData)
                        Accessible.name: (modelData.time || "") + " " + (modelData.label || qsTr("Damaged alarm"))
                        contentItem: RowLayout {
                            id: body
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                SettingsLabel {
                                    visible: text !== ""; text: row.modelData.time || ""
                                    color: row.dim ? backend.muted : backend.foreground; font.pixelSize: SettingsStyle.fontPx(30)
                                }
                                SettingsLabel {
                                    text: row.modelData.damaged ? qsTr("Damaged alarm") : row.modelData.label
                                    color: row.modelData.damaged ? SettingsStyle.error : row.dim ? backend.muted : backend.foreground
                                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; Layout.fillWidth: true
                                }
                                Note { text: page.detail(row.modelData); color: row.modelData.on && row.modelData.next === 0 && !row.modelData.ringing ? SettingsStyle.warning : backend.muted }
                            }
                            SettingsButton { visible: !page.plain(row.modelData); text: qsTr("Delete"); onClicked: page.remove(row.modelData) }
                            SettingsSwitch {
                                objectName: "switch-" + row.modelData.id
                                visible: !row.modelData.damaged && !row.modelData.snooze
                                checked: row.modelData.on === true
                                Accessible.name: qsTr("Alarm %1").arg(row.modelData.time || row.modelData.label || "")
                                onToggled: {
                                    page.change([checked ? "on" : "off", row.modelData.id])
                                    checked = Qt.binding(() => row.modelData.on === true)   // what is set, not the tap
                                }
                            }
                        }
                    }
                }
            }
        }
        SettingsButton {
            Layout.fillWidth: true; Layout.preferredHeight: 56
            enabled: page.loaded && !page.busy
            text: qsTr("Add alarm")
            onClicked: page.edit(null)
        }
    }

    // ---- the form
    ColumnLayout {
        id: form
        property var days: []
        anchors.fill: parent
        visible: page.inner
        spacing: 12
        SettingsLabel { text: page.draft && page.draft.id !== "" ? qsTr("Change alarm") : qsTr("New alarm"); color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(18) }
        Note { visible: page.status !== ""; text: page.status; color: SettingsStyle.error }
        RowLayout {       // makes room for the keyboard
            visible: !nameField.activeFocus
            Layout.alignment: Qt.AlignHCenter
            spacing: 8
            Wheel { id: hours; objectName: "hours"; model: 24; Accessible.name: qsTr("Hour") }
            SettingsLabel { text: ":"; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(30) }
            Wheel { id: minutes; objectName: "minutes"; model: 60; Accessible.name: qsTr("Minute") }
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 5
            Repeater {
                model: 7
                delegate: SettingsButton {
                    required property int index
                    readonly property bool chosen: form.days.indexOf(index) >= 0
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    leftPadding: 0; rightPadding: 0
                    font.pixelSize: SettingsStyle.fontPx(13)
                    contentItem: Text { text: parent.text; font: parent.font; color: parent.chosen ? SettingsStyle.background : SettingsStyle.foreground; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                    background: Rectangle {      // as clear as a switch
                        radius: SettingsStyle.radius(width, height)
                        color: parent.chosen ? SettingsStyle.accent : SettingsStyle.fill(parent.down ? "pressed" : "normal")
                        border.width: parent.chosen ? 0 : 1; border.color: SettingsStyle.border("normal")
                    }
                    text: page.dayNames[index]
                    Accessible.checkable: true; Accessible.checked: chosen
                    onClicked: form.days = chosen ? form.days.filter(d => d !== index) : form.days.concat([index]).sort()
                }
            }
        }
        Note {
            text: {
                const h = hours.currentIndex, m = minutes.currentIndex
                if (form.days.length > 0) return qsTr("Repeats: %1").arg(page.daysText(form.days))
                const d = page.draft, at = new Date(page.now * 1000)
                if (d && d.date !== "" && d.days.length === 0) { const [y, mo, da] = d.date.split("-").map(Number); at.setFullYear(y, mo - 1, da) }
                at.setHours(h, m, 0, 0)
                if (at.getTime() <= page.now * 1000) { const n = new Date(page.now * 1000); at.setFullYear(n.getFullYear(), n.getMonth(), n.getDate()); if (at.getTime() <= page.now * 1000) at.setDate(at.getDate() + 1) }
                return qsTr("Rings once: %1. Tap days to repeat it.").arg(page.dayText(at))
            }
        }
        SettingsTextField {
            id: nameField
            objectName: "alarmName"
            Layout.fillWidth: true; Layout.preferredHeight: 52
            maximumLength: 60
            placeholderText: qsTr("Name, for example Work")
            onAccepted: { focus = false; Qt.inputMethod.hide() }
        }
        SettingsButton { Layout.fillWidth: true; Layout.preferredHeight: 56; highlighted: true; enabled: !page.busy; text: qsTr("Save"); onClicked: page.save() }
        SettingsButton {
            visible: page.draft !== null && page.draft.id !== ""
            Layout.fillWidth: true; enabled: !page.busy; text: qsTr("Delete")
            onClicked: { const a = page.draft; page.close(); page.remove(a) }
        }
        Item { Layout.fillHeight: true }
    }
}
