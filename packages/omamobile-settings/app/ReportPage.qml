// SPDX-License-Identifier: MIT
import QtQuick
import QtQuick.Layouts
import "."
// A fault report the owner reads before anybody else can (backends/report.py over bin/omamobile-report). Nothing is sent
// from here: copy, save, or open the project's issue page in the browser.
Item {
    id: page
    property bool reading: false        // the report is on screen
    property bool busy: false
    property string status: ""
    property bool bad: false            // the status says that something didn't work
    property var removed: []
    property string note: ""
    property int loadId: -1
    property int reqId: -1
    property string doing: ""           // the verb of reqId
    property bool dirty: false          // typed since it was last kept
    property bool touched: false        // typed or made here: what was kept before no longer goes over it
    readonly property bool inner: reading
    readonly property bool hasReport: reportBox.text.trim() !== ""

    function back() { if (!inner) return false; Qt.inputMethod.commit(); leave(); keep(); reading = false; status = ""; bad = false; return true }
    function leave() { wordsBox.leave(); reportBox.leave() }
    function run(verb, input) { return actions.run("report", [verb], input) }
    function keep() {
        keeper.stop()
        if (!dirty) return
        dirty = false
        run("keep", JSON.stringify({ words: wordsBox.text, report: reportBox.text }))
    }
    function typed() { dirty = true; touched = true; keeper.restart() }
    function go(verb) {
        if (busy) return
        Qt.inputMethod.commit()
        leave()
        keep()
        busy = true; status = ""; bad = false; doing = verb
        reqId = run(verb, verb === "make" ? wordsBox.text : reportBox.text)
    }
    function clear() {
        leave(); keeper.stop(); dirty = false; touched = true
        wordsBox.text = ""; reportBox.text = ""; removed = []; note = ""; status = ""; bad = false
        run("clear", "")
    }
    function answer(r) {
        if (r.error) { status = r.error; bad = true; return }
        bad = false
        if (doing === "make") {
            // the words stay as typed: only the report has them cleaned
            reportBox.text = r.report
            removed = r.removed; note = r.note || ""
            reading = true; reportBox.toStart()
        } else if (r.changed) {
            reportBox.text = r.report; removed = r.removed
            status = qsTr("More private things were taken out, so nothing was passed on yet. Read it again, then tap again.")
        } else if (r.done === "copy") status = qsTr("Copied.")
        else if (r.done === "save") status = qsTr("Saved as %1").arg(r.path)
        else if (r.done === "open") status = r.pasted
            ? qsTr("The report is long, so it has been copied: paste it into the page. Nothing is sent until you press the button there.")
            : qsTr("The browser opens the page. Nothing is sent until you press the button there.")
        typed()
        keep()
    }
    Timer { id: keeper; interval: 800; onTriggered: page.keep() }
    Component.onCompleted: loadId = run("load", "")
    Component.onDestruction: keep()
    Connections {
        target: actions
        function onFinished(tool, r, id) {
            if (tool !== "report") return
            if (id === page.loadId && !page.touched && !r.error) {
                wordsBox.text = r.words; reportBox.text = r.report
                page.dirty = false; page.touched = false; keeper.stop()
            } else if (id === page.reqId) {
                page.busy = false; page.reqId = -1
                page.answer(r)
            }
        }
    }
    component Note: SettingsLabel { color: SettingsStyle.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; textFormat: Text.PlainText; Layout.fillWidth: true }
    component Status: Note { visible: page.status !== ""; text: page.status; color: page.bad ? SettingsStyle.error : SettingsStyle.foreground }
    component Out: Note {
        visible: page.removed.length > 0
        text: qsTr("Taken out: %1").arg(page.removed.join(", "))
        maximumLineCount: 3; elide: Text.ElideRight
    }

    // ---- what went wrong
    Flickable {
        anchors.fill: parent
        visible: !page.reading
        contentHeight: ask.implicitHeight; clip: true; boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: ask
            width: parent.width
            spacing: 12
            SettingsLabel { text: qsTr("What went wrong?"); color: SettingsStyle.foreground; font.pixelSize: SettingsStyle.fontPx(18); Layout.fillWidth: true; wrapMode: Text.Wrap }
            SettingsTextArea {
                id: wordsBox
                name: "reportWords"
                Layout.fillWidth: true; Layout.preferredHeight: 140
                readOnly: page.busy
                placeholderText: qsTr("What you did, what happened, what you expected")
                onTextChanged: if (area.activeFocus) page.typed()
            }
            SettingsButton {
                objectName: "reportMake"
                Layout.fillWidth: true; Layout.preferredHeight: 52
                highlighted: true
                enabled: !page.busy && (wordsBox.text + wordsBox.area.preeditText).trim() !== ""
                text: page.busy ? qsTr("Collecting…") : page.hasReport ? qsTr("Make a new report") : qsTr("Make the report")
                onClicked: page.go("make")
            }
            Status {}
            SettingsButton {
                objectName: "reportShow"
                visible: page.hasReport
                Layout.fillWidth: true; enabled: !page.busy
                text: qsTr("Show the report again")
                onClicked: { page.leave(); page.status = ""; page.reading = true }
            }
            Note { text: qsTr("Nothing is sent by itself. You get the report to read first: the versions, the services that failed and the end of their logs, with private things taken out.") }
            SettingsButton {
                objectName: "reportClear"
                visible: page.hasReport || wordsBox.text !== ""
                flat: true; enabled: !page.busy; text: qsTr("Clear")
                onClicked: page.clear()
            }
        }
    }

    // ---- the report
    ColumnLayout {
        anchors.fill: parent
        visible: page.reading
        spacing: 10
        Note {
            objectName: "reportWarning"
            color: SettingsStyle.foreground
            text: qsTr("A program took out numbers, addresses and network names, but names of people in running text can remain: please read it.")
        }
        Note { visible: page.note !== ""; text: page.note; color: SettingsStyle.warning }
        Out {}
        Status {}
        SettingsTextArea {
            id: reportBox
            name: "reportText"
            Layout.fillWidth: true; Layout.fillHeight: true; Layout.minimumHeight: 80
            readOnly: page.busy
            onTextChanged: if (area.activeFocus) page.typed()
        }
        RowLayout {
            Layout.fillWidth: true; spacing: 8
            SettingsButton { objectName: "reportCopy"; Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 56; enabled: !page.busy && page.hasReport; text: qsTr("Copy"); onClicked: page.go("copy") }
            SettingsButton { objectName: "reportSave"; Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 56; enabled: !page.busy && page.hasReport; text: qsTr("Save file"); onClicked: page.go("save") }
            SettingsButton { objectName: "reportOpen"; Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.preferredHeight: 56; enabled: !page.busy && page.hasReport; text: qsTr("Issue page"); onClicked: page.go("open") }
        }
    }
}
