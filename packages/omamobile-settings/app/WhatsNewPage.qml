// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// What's new (backends/whatsnew.py): each point of the installed release's notes, Good or Not good, and a note.
// Every tap and every note is saved on the phone at once. Send shows the text first, then sends it as one message.
Flickable {
    id: page
    signal categoryRequested(string name)   // a category of the settings list (Main.qml)
    signal leaving(real at)                 // to another page: Main.qml keeps the place in the list
    property real startAt: 0
    property var data_: ({ features: [], other: ({}) })
    property bool loaded: false
    property bool sending: false
    property string status: ""
    property bool failed: false
    property string preview: ""             // the text, while it is shown before it is sent
    property var requests: ({})             // our own answers only: other pages' and older ones are not ours
    property int newest: -1
    property var notes: ({})                // typed and not saved yet, by feature
    // the rows are made once per list of features: an answer must not remake the field that is typed in
    readonly property string ids: data_.features.map(f => f.id).join("\n")
    readonly property bool inner: preview !== ""
    contentHeight: column.implicitHeight + 24
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    // back at the same place, as soon as the list is long enough for it
    onContentHeightChanged: if (startAt > 0 && contentHeight - height >= startAt) { contentY = startAt; startAt = 0 }
    onMovementStarted: startAt = 0

    function ask(args, text) { newest = actions.run("whatsnew", args, text || ""); requests[newest] = args[0] }
    function feature(id) { return data_.features.find(f => f.id === id) || ({}) }
    function escaped(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    property var openLink: url => Qt.openUrlExternally(url)
    function rate(f, vote) { flush(); ask(["rate", f.id, f.vote === vote ? "none" : vote]) }
    function typed(id, text) { notes[id] = text; saver.restart() }
    function flush() {
        saver.stop()
        const n = notes; notes = {}
        for (const id in n) ask(["note", id], n[id])   // not an argument: other programs can read those
    }
    function open(what) {
        flush()
        const i = what.indexOf(":"), kind = what.slice(0, i), name = what.slice(i + 1)
        if (kind === "category") page.categoryRequested(name)
        else if (kind === "page") { page.leaving(contentY); backend.navigate(name) }
        else if (kind === "app") actions.run("apps", ["open", name])
    }
    function look() { flush(); failed = false; status = ""; ask(["preview"]) }
    function send() { sending = true; status = qsTr("Sending..."); ask(["send"]) }
    function back() { if (!sending) { preview = ""; status = "" } }
    Timer { id: saver; interval: 700; onTriggered: page.flush() }
    Component.onCompleted: ask(["list"])
    Component.onDestruction: flush()
    Connections {
        target: Qt.application
        function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) page.flush() }
        function onAboutToQuit() { page.flush() }
    }
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "whatsnew" || page.requests[id] === undefined) return
            const verb = page.requests[id]
            delete page.requests[id]
            if (verb === "send") page.sending = false
            if (r.error) { page.failed = true; page.status = r.error; if (verb === "send") page.preview = ""; return }
            if (verb === "preview") { page.preview = r.preview; page.contentY = 0; return }
            if (verb === "send") {
                page.preview = ""; page.failed = false
                page.status = r.sent ? qsTr("Sent. Thank you.") : qsTr("Saved to send. GitHub can't be reached from this phone now, so it waits here and goes out later.")
                page.contentY = 0
            }
            if (id !== page.newest && verb !== "send") return     // a later answer is on its way
            page.data_ = r
            page.loaded = true
        }
    }
    component Note: SettingsLabel { color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    component Field: SettingsTextField {
        property string about: ""
        property string saved: ""
        Layout.fillWidth: true; Layout.preferredHeight: 52
        maximumLength: 1000
        Component.onCompleted: text = saved
        onSavedChanged: if (!activeFocus && page.notes[about] === undefined) text = saved
        onTextEdited: page.typed(about, text)
        onEditingFinished: page.flush()
        onAccepted: { focus = false; Qt.inputMethod.hide() }
    }

    ColumnLayout {
        id: column
        width: page.width
        spacing: 12
        Note { visible: page.status !== ""; text: page.status; color: page.failed ? SettingsStyle.error : backend.foreground }

        // ---- before it is sent
        Note { visible: page.inner; text: qsTr("This is sent, and nothing else. Only the people who build this phone's system can read it.") }
        Rectangle {
            visible: page.inner
            Layout.fillWidth: true
            implicitHeight: words.implicitHeight + 24
            radius: SettingsStyle.radius(width, height)
            color: SettingsStyle.fill("normal")
            SettingsLabel {
                id: words
                objectName: "preview"
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                text: page.preview; textFormat: Text.PlainText; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap
            }
        }
        SettingsButton { visible: page.inner; enabled: !page.sending; highlighted: true; Layout.fillWidth: true; Layout.preferredHeight: 56; text: qsTr("Send it"); onClicked: page.send() }
        SettingsButton { visible: page.inner; enabled: !page.sending; Layout.fillWidth: true; text: qsTr("Not yet"); onClicked: page.back() }

        // ---- the features
        Note {
            objectName: "noList"
            visible: !page.inner && page.loaded && page.data_.no_list === true
            text: qsTr("This release, v%1, has no list of what is new.").arg(page.data_.release || "")
            color: backend.foreground
        }
        Note {
            visible: !page.inner && page.loaded && (page.data_.features.length > 0 || !page.data_.no_list)
            readonly property string ask: page.data_.features.length === 0 ? qsTr("Nothing to try in this release.")
                : page.data_.can_send ? qsTr("Try a few and say how they are. Your answers stay on the phone until you tap Send.")
                : qsTr("Try a few and say how they are. Your answers stay on the phone.")
            text: page.data_.release && !page.data_.no_list ? qsTr("New in v%1. %2").arg(page.data_.release).arg(ask) : ask
        }
        Repeater {
            model: page.ids === "" ? [] : page.ids.split("\n")
            delegate: Rectangle {
                id: row
                required property string modelData
                required property int index
                readonly property var f: page.feature(modelData)
                visible: !page.inner
                Layout.fillWidth: true
                implicitHeight: body.implicitHeight + 24
                radius: SettingsStyle.radius(width, height)
                color: SettingsStyle.fill("normal")
                ColumnLayout {
                    id: body
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8
                    Note { visible: !!row.f.version && row.f.version !== (page.data_.release || page.data_.features[0].version); text: qsTr("From v%1").arg(row.f.version || "") }
                    SettingsLabel { visible: text !== ""; text: row.f.title || ""; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(16); font.weight: Font.DemiBold; wrapMode: Text.Wrap; Layout.fillWidth: true }
                    SettingsLabel {
                        objectName: "text-" + row.modelData
                        visible: text !== ""
                        text: row.f.lead ? "<b>" + page.escaped(row.f.lead) + "</b> " + page.escaped(row.f.text) : row.f.text || ""
                        textFormat: row.f.lead ? Text.StyledText : Text.PlainText
                        color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(row.f.title ? 14 : 16); wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                    Note { visible: text !== ""; text: row.f.how || "" }
                    Flow {
                        Layout.fillWidth: true; spacing: 8
                        SettingsButton { visible: !!row.f.try; text: qsTr("Try it"); onClicked: page.open(row.f.try) }
                        SettingsButton { objectName: "good-" + row.modelData; highlighted: row.f.vote === "good"; text: (highlighted ? "✓ " : "") + qsTr("Good"); onClicked: page.rate(row.f, "good") }
                        SettingsButton { objectName: "bad-" + row.modelData; highlighted: row.f.vote === "bad"; text: (highlighted ? "✓ " : "") + qsTr("Not good"); onClicked: page.rate(row.f, "bad") }
                    }
                    Field {
                        objectName: "note-" + row.modelData
                        about: row.modelData; saved: row.f.note || ""
                        visible: !!row.f.vote || saved !== "" || activeFocus
                        placeholderText: row.f.vote === "bad" ? qsTr("What is wrong? (optional)") : qsTr("A note (optional)")
                    }
                    Note { visible: text !== ""; text: row.f.state === "sent" ? qsTr("Sent") : row.f.state === "waiting" ? qsTr("Waits to be sent") : "" }
                }
            }
        }
        SettingsLabel { visible: !page.inner && (page.data_.after || []).length > 0; text: qsTr("What you do"); color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(16); Layout.topMargin: 6 }
        Repeater {
            model: page.inner ? [] : page.data_.after || []
            delegate: Note { required property string modelData; text: modelData }
        }
        Note { visible: !page.inner && !!page.data_.releases; text: qsTr("Skipped a few updates? The notes of the releases before are online.") ; Layout.topMargin: 6 }
        SettingsButton { objectName: "releases"; visible: !page.inner && !!page.data_.releases; Layout.fillWidth: true; text: qsTr("All releases"); onClicked: page.openLink(page.data_.releases) }
        SettingsLabel { visible: !page.inner && page.loaded; text: qsTr("Anything else"); color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(16); Layout.topMargin: 6 }
        Field { objectName: "note-other"; visible: !page.inner && page.loaded; about: "other"; saved: page.data_.other.state === "sent" ? "" : page.data_.other.note || ""; placeholderText: qsTr("A problem, a wish, an idea") }
        SettingsButton {
            visible: !page.inner && page.data_.can_send === true
            enabled: page.data_.unsent > 0
            highlighted: enabled
            Layout.fillWidth: true; Layout.preferredHeight: 56; Layout.topMargin: 6
            text: !enabled ? qsTr("Nothing to send yet") : page.data_.waiting ? qsTr("Try to send again") : qsTr("Send (%1)").arg(page.data_.unsent)
            onClicked: page.look()
        }
    }
}
