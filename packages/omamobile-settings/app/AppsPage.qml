// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// Apps (backends/apps.py): the store's switch, every Flatpak app with its publisher, whether Flathub verified them and
// what the app may use, then the apps that came with the phone. Nothing here is a setting with a history.
Flickable {
    id: page
    property var data_: ({ apps: [], system: [], store: {} })
    property bool loaded: false
    property bool busy: false         // a change is running: no second one
    property string status: qsTr("Reading the apps...")
    property bool failed: false
    property int reqId: -1
    property int changeId: -1
    property string openedId: ""      // the row that is unfolded
    property string askingId: ""      // ... and asks before it removes
    property bool systemShown: false
    property int stateId: -1
    property int stopId: -1
    property string runningId: ""     // the unfolded app, when it runs and can be stopped (backends/appmgr.sh)
    property string stopNote: ""      // under the unfolded app: how Stop went
    onOpenedIdChanged: { runningId = ""; stopNote = ""; stopId = -1; look() }
    function look() { stateId = openedId ? actions.run("appmgr", ["state", openedId]) : -1 }
    // the button stays enabled meanwhile: a tap on a disabled one goes through and folds the row
    function stop(id) { if (stopId >= 0) return; stopNote = qsTr("Stopping..."); stopId = actions.run("appmgr", ["stop", id]) }
    readonly property var store: data_.store || ({})
    contentHeight: column.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    function size(bytes) {
        if (!(bytes > 0)) return ""
        const mb = bytes / 1e6
        return mb >= 1000 ? qsTr("%1 GB").arg((mb / 1000).toFixed(1)) : mb >= 1 ? qsTr("%1 MB").arg(Math.round(mb)) : qsTr("under 1 MB")
    }
    function publisher(a) { return a.publisher ? qsTr("Published by %1").arg(a.publisher) : qsTr("The publisher is not named") }
    function verified(a) {
        if (!a.flathub) return qsTr("Not verified: from %1, not from Flathub").arg(a.from || qsTr("a file"))
        if (a.verified === true) return "✓ " + qsTr("Verified by %1").arg(a.by)
        return a.verified === false ? qsTr("Not verified") : qsTr("Not known yet if verified: Flathub's list is not on the phone")
    }
    function refresh() { reqId = actions.run("apps", ["list"]) }
    function change(args) { if (busy) return; busy = true; failed = false; status = ""; changeId = actions.run("apps", args) }
    function apply(r) {
        if (r.error && !r.apps) { failed = true; status = r.error; return }
        data_ = r; loaded = true
        if (r.error) { failed = true; status = r.error } else if (!failed) status = ""
    }
    Component.onCompleted: refresh()
    // back from the store: what was installed or removed there shows
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state === Qt.ApplicationActive && page.loaded && !page.busy) { page.refresh(); if (page.stopId < 0) page.look() } }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool === "appmgr") {
                if (id === page.stateId) page.runningId = r.units && r.units.length > 0 ? page.openedId : ""
                else if (id === page.stopId) { page.stopId = -1; page.stopNote = r.error ? r.error : qsTr("Stopped."); page.look() }
                return
            }
            if (tool !== "apps") return
            if (id === page.reqId) page.apply(r)
            else if (id === page.changeId) {
                page.busy = false
                page.askingId = ""
                if (r.error) { page.failed = true; page.status = r.error }
                page.refresh()
            }
        }
    }
    component Note: SettingsLabel { color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Head: SettingsLabel { font.weight: Font.DemiBold; color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true; Layout.topMargin: 10 }

    ColumnLayout {
        id: column
        width: page.width
        spacing: 10
        Note { visible: page.status !== ""; text: page.status; color: page.failed ? SettingsStyle.error : backend.muted }

        // ---- the store
        SettingsButton {
            visible: page.loaded && page.store.installed === true
            Layout.fillWidth: true; Layout.preferredHeight: 56
            text: qsTr("Open the app store")
            onClicked: actions.run("apps", ["open", "io.github.kolunmi.Bazaar"])
        }
        Note { visible: page.loaded && page.store.installed !== true; text: qsTr("No app store is installed on this phone.") }
        RowLayout {
            visible: page.loaded && page.store.installed === true && page.store.verified_only !== null && page.store.verified_only !== undefined
            Layout.fillWidth: true; spacing: 12
            ColumnLayout {
                Layout.fillWidth: true; spacing: 4
                SettingsLabel { text: qsTr("Only verified publishers"); color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
                Note { text: qsTr("The store hides apps whose publisher Flathub has not checked. Off shows them too, with an \"i\" instead of the check mark.") }
            }
            SettingsSwitch {
                id: verifiedOnly
                objectName: "verifiedOnly"
                enabled: !page.busy
                checked: page.store.verified_only === true
                Accessible.name: qsTr("Only verified publishers")
                onToggled: {
                    page.change(["store", checked ? "verified" : "all"])
                    checked = Qt.binding(() => page.store.verified_only === true)   // what the store has, not the tap
                }
            }
        }

        // ---- the person's apps
        Head { visible: page.loaded; text: qsTr("Your apps") }
        Note { visible: page.loaded && page.data_.apps.length === 0; text: qsTr("None yet. Apps from the store show here.") }
        Repeater {
            model: page.data_.apps
            delegate: Rectangle {
                id: row
                required property var modelData
                readonly property bool unfolded: page.openedId === modelData.id
                readonly property bool asking: page.askingId === modelData.id
                Layout.fillWidth: true
                implicitHeight: body.implicitHeight + 24
                radius: SettingsStyle.radius(width, height)
                color: SettingsStyle.fill(tap.pressed ? "pressed" : "normal")
                TapHandler {
                    id: tap
                    onTapped: { page.askingId = ""; page.openedId = row.unfolded ? "" : row.modelData.id }
                }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.name
                ColumnLayout {
                    id: body
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 4
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        SettingsLabel { text: row.modelData.name; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(17); wrapMode: Text.Wrap; Layout.fillWidth: true }
                        SettingsLabel { text: page.size(row.modelData.size); color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13) }
                    }
                    Note { text: page.publisher(row.modelData) }
                    Note { text: page.verified(row.modelData); color: row.modelData.verified === true ? SettingsStyle.success : SettingsStyle.warning }
                    ColumnLayout {
                        visible: row.unfolded
                        Layout.fillWidth: true; Layout.topMargin: 6; spacing: 6
                        SettingsLabel { visible: text !== ""; text: row.modelData.summary || ""; color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
                        SettingsLabel { text: qsTr("It may"); color: backend.foreground; font.weight: Font.DemiBold; Layout.topMargin: 4 }
                        Note { visible: !row.modelData.permissions; text: qsTr("not known: flatpak gave no answer") }
                        Note { visible: !!row.modelData.permissions && row.modelData.permissions.length === 0; text: qsTr("use nothing outside its own folder") }
                        Repeater {
                            model: row.unfolded && row.modelData.permissions ? row.modelData.permissions : []
                            delegate: Note {
                                required property var modelData
                                text: "•  " + modelData.text
                                color: modelData.level === 2 ? SettingsStyle.error : modelData.level === 1 ? backend.foreground : backend.muted
                            }
                        }
                        Note {
                            Layout.topMargin: 4
                            text: [row.modelData.version ? qsTr("Version %1").arg(row.modelData.version) : "", row.modelData.from ? qsTr("from %1").arg(row.modelData.from) : "",
                                   row.modelData.data > 0 ? qsTr("its own data: %1").arg(page.size(row.modelData.data)) : ""].filter(t => t !== "").join(", ")
                        }
                        Note { text: row.modelData.id; font.pixelSize: SettingsStyle.fontPx(12) }
                        Flow {
                            visible: !row.asking
                            Layout.fillWidth: true; Layout.topMargin: 4; spacing: 8
                            SettingsButton { text: qsTr("Open"); onClicked: actions.run("apps", ["open", row.modelData.id]) }
                            SettingsButton { visible: page.runningId === row.modelData.id; text: qsTr("Stop"); onClicked: page.stop(row.modelData.id) }
                            SettingsButton { visible: row.modelData.removable; enabled: !page.busy; text: qsTr("Remove"); onClicked: page.askingId = row.modelData.id }
                        }
                        Note { visible: !row.asking && row.unfolded && page.stopNote !== ""; text: page.stopNote }
                        SettingsLabel {
                            visible: row.asking
                            text: page.busy ? qsTr("Removing %1...").arg(row.modelData.name) : qsTr("Remove %1? Its own data can stay for a later install.").arg(row.modelData.name)
                            color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true; Layout.topMargin: 4
                        }
                        Flow {
                            visible: row.asking && !page.busy
                            Layout.fillWidth: true; spacing: 8
                            SettingsButton { text: qsTr("Remove, keep its data"); onClicked: page.change(["remove", row.modelData.id, "keep"]) }
                            SettingsButton { text: qsTr("Remove with its data"); onClicked: page.change(["remove", row.modelData.id, "delete"]) }
                            SettingsButton { flat: true; text: qsTr("Cancel"); onClicked: page.askingId = "" }
                        }
                    }
                }
            }
        }
        RowLayout {
            visible: page.data_.shared > 0
            Layout.fillWidth: true; spacing: 12
            ColumnLayout {
                Layout.fillWidth: true; spacing: 4
                SettingsLabel { text: qsTr("Shared parts: %1").arg(page.size(page.data_.shared)); color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
                Note { text: qsTr("Used by several apps. After removing an app, some may be left over.") }
            }
            SettingsButton { enabled: !page.busy; text: qsTr("Clean up"); onClicked: page.change(["clean"]) }
        }

        // ---- the system's apps
        SettingsButton {
            visible: page.loaded && page.data_.system.length > 0
            flat: true; leftPadding: 0
            Layout.fillWidth: true; Layout.topMargin: 10
            onClicked: page.systemShown = !page.systemShown
            contentItem: SettingsLabel { text: qsTr("Came with the phone (%1)  %2").arg(page.data_.system.length).arg(page.systemShown ? "⌄" : "›"); color: backend.foreground; font.weight: Font.DemiBold; verticalAlignment: Text.AlignVCenter }
        }
        Note { visible: page.systemShown; text: qsTr("Part of the phone's system. Updates bring them, they have no box around them, and they can't be removed here.") }
        Repeater {
            model: page.systemShown ? page.data_.system : []
            delegate: SettingsItemDelegate {
                id: sys
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: Math.max(60, sysText.implicitHeight + 20)
                readonly property bool unfolded: page.openedId === modelData.id
                onClicked: { page.askingId = ""; page.openedId = unfolded ? "" : modelData.id }
                contentItem: GridLayout {
                    id: sysText
                    columns: 2
                    columnSpacing: 10; rowSpacing: 6
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        SettingsLabel { text: sys.modelData.name; color: backend.foreground; wrapMode: Text.Wrap; Layout.fillWidth: true }
                        Note { visible: text !== ""; text: [sys.modelData.package, sys.modelData.version].filter(t => t).join(" "); elide: Text.ElideRight; wrapMode: Text.NoWrap }
                    }
                    SettingsLabel { text: page.size(sys.modelData.size); color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13) }
                    Flow {
                        visible: sys.unfolded
                        Layout.columnSpan: 2; Layout.fillWidth: true; spacing: 8
                        SettingsButton { text: qsTr("Open"); onClicked: actions.run("apps", ["open", sys.modelData.id]) }
                        SettingsButton { visible: page.runningId === sys.modelData.id; text: qsTr("Stop"); onClicked: page.stop(sys.modelData.id) }
                    }
                    Note { visible: sys.unfolded && page.stopNote !== ""; text: page.stopNote; Layout.columnSpan: 2 }
                }
            }
        }
    }
}
