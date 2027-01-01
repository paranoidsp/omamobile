// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Marsel Nenaj
import QtQuick
import "."
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
ApplicationWindow {
    id: window
    // Initial size only, as constants. A binding to Screen re-runs when the display scale changes (Screen's logical
    // size changes) and resizes the window back to it right after the compositor's configure, so the content stayed
    // at the old size until the next configure. The compositor tiles it.
    width: 420
    height: 880
    visible: true
    title: backend.title
    font.family: SettingsStyle.fontFamily
    palette.window: SettingsStyle.background
    palette.windowText: SettingsStyle.foreground
    palette.text: SettingsStyle.foreground
    palette.buttonText: SettingsStyle.foreground
    palette.highlight: SettingsStyle.accent
    color: backend.background
    // The schema-driven, journaled Settings (JournalView) replaces the classic catalogue wherever omamobile-set
    // answers; About stays the classic page.
    readonly property bool journal: typeof store !== "undefined" && store.ready
    // the first seconds after a cold start: neither the journal nor the classic page (OP7 #46 showed the classic
    // three-category page for a few seconds before the real one)
    readonly property bool loadingJournal: typeof store !== "undefined" && !store.ready && store.loading
    property bool journalAbout: false
    // a catalogue page the journal has no category for (accessibility): drawn by the classic page, as About is
    property bool journalClassic: false
    // --page and D-Bus Open() name a catalogue page (backend.page). The journal draws over the catalogue, so it
    // has to open the matching category itself, at start and on every Open(); before this, --page Display changed
    // only the window title.
    readonly property var journalCategories: ({ display: "Display", battery: "Power & Battery", keyboard: "Keyboard", sound: "Sound & Haptics" })
    function routeJournal() {
        if (!journal || !journalLoader.item) return
        const page = backend.page
        journalAbout = page === "about"
        journalClassic = page !== "root" && page !== "about" && !journalCategories[page]
        if (journalAbout) deviceInfo.refresh()
        if (journalCategories[page]) journalLoader.item.showCategory(journalCategories[page])
        else if (page === "root") journalLoader.item.home()
    }
    readonly property string drawnView: journalAbout ? "about"
        : journal ? (journalClassic ? "classic:" + backend.page : "journal:" + (journalLoader.item ? journalLoader.item.drawn : ""))
        : loadingJournal ? "loading" : "classic:" + backend.page
    Binding { target: backend; property: "shown"; value: window.drawnView }
    function goBack() {
        if (pageLoader.visible && pageLoader.item && pageLoader.item.inner === true) { pageLoader.item.back(); return }   // out of the page's own form
        if (journal && journalClassic) { journalClassic = false; backend.back(); return }
        if (journal && !journalAbout && triedCategory !== "" && journalLoader.item) {
            const there = journalLoader.item.drawn === triedCategory
            if (there && journalLoader.item.back()) {
                if (journalLoader.item.drawn === "home") { triedCategory = ""; if (backend.page === "whatsnew") journalClassic = true }
                return
            }
            if (!there && journalLoader.item.drawn === "home") triedCategory = ""
        }
        if (journal && !journalAbout) { if (!journalLoader.item || !journalLoader.item.back()) backend.back(); return }
        if (journal && journalAbout) { journalAbout = false; return }
        search.focus = false
        Qt.inputMethod.hide()
        if (backend.searching) search.clear()
        // a page with an inner level (a detail view) steps out of it first
        else if (pageLoader.item && pageLoader.item.canGoBack === true) { pageLoader.item.goBack(); return }
        backend.back()
    }
    readonly property var customPages: ({ display: "DisplayPage.qml", battery: "BatteryPage.qml", accessibility: "AccessibilityPage.qml", apps: "AppsPage.qml", services: "ServicesPage.qml", network: "NetworkPage.qml", alarms: "AlarmsPage.qml", report: "ReportPage.qml", backup: "BackupPage.qml", whatsnew: "WhatsNewPage.qml", changes: "ChangesPage.qml", credits: "CreditsPage.qml", disclaimer: "DisclaimerPage.qml" })
    readonly property string customSource: backend.searching ? "" : (customPages[backend.page] || "")
    readonly property bool showingAbout: (backend.page === "about" && !backend.searching) || journalAbout
    Connections {
        target: backend
        function onRaiseRequested() { window.show(); window.raise(); window.requestActivate() }
        function onPageChanged() { search.text = ""; search.focus = false; Qt.inputMethod.hide(); if (backend.page === "about") deviceInfo.refresh(); window.routeJournal() }
    }
    Component.onCompleted: if (backend.page === "about") deviceInfo.refresh()
    Shortcut { sequence: "Escape"; onActivated: window.goBack() }
    Rectangle {
        id: journalCanvas
        anchors.fill: parent
        color: backend.background
        visible: window.journal && !window.journalAbout && !window.journalClassic
        Loader {
            id: journalLoader
            anchors.fill: parent; anchors.margins: 20
            active: window.journal
            source: "JournalView.qml"
            onLoaded: window.routeJournal()
        }
    }
    Connections {
        target: journalLoader.item
        ignoreUnknownSignals: true
        function onAboutRequested() { window.journalAbout = true; deviceInfo.refresh() }
        function onAppsRequested() { backend.navigate("apps") }
        function onAlarmsRequested() { backend.navigate("alarms") }
        function onNetworkRequested() { backend.navigate("network") }
        function onBackupRequested() { backend.navigate("backup") }
        function onReportRequested() { backend.navigate("report") }
        function onWhatsNewRequested() { window.whatsNewAt = 0; backend.navigate("whatsnew") }
    }
    // "Try it" on What's new opens another page; Back comes back to the same place in its list
    property real whatsNewAt: 0
    property string triedCategory: ""
    Connections {
        target: pageLoader.item
        ignoreUnknownSignals: true
        function onLeaving(at) { window.whatsNewAt = at }
        function onCategoryRequested(name) {
            if (!window.journal || !journalLoader.item) return
            window.triedCategory = name
            journalLoader.item.showCategory(name)
            window.journalClassic = false
        }
    }
    Column {
        anchors.centerIn: parent
        spacing: 16
        visible: window.loadingJournal
        SettingsBusy { anchors.horizontalCenter: parent.horizontalCenter; running: window.loadingJournal }
        SettingsLabel { text: qsTr("Settings"); color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(20); anchors.horizontalCenter: parent.horizontalCenter }
    }
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 20
        spacing: 18
        visible: (!window.journal && !window.loadingJournal) || window.journalAbout || window.journalClassic
        SettingsButton {
            visible: backend.alone ? pageLoader.item !== null && pageLoader.item.inner === true : backend.page !== "root" || backend.searching || window.journalAbout || window.journalClassic
            Layout.preferredHeight: 52
            leftPadding: 0; rightPadding: 12; topPadding: 0; bottomPadding: 0
            onClicked: window.goBack()
            contentItem: Row {
                spacing: 4
                SettingsLabel { text: "‹"; font.pixelSize: SettingsStyle.fontPx(30); color: backend.foreground }
                SettingsLabel { text: qsTr("Back"); font.pixelSize: SettingsStyle.fontPx(17); color: backend.foreground; anchors.verticalCenter: parent.verticalCenter }
            }
            background: Rectangle { color: parent.down ? SettingsStyle.fill("normal") : "transparent"; radius: Math.min(backend.radius, width / 2, height / 2) }
        }
        SettingsLabel { text: backend.title; Layout.fillWidth: true; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(30); font.weight: Font.DemiBold; wrapMode: Text.Wrap }
        SettingsTextField {
            id: search
            objectName: "settingsSearch"
            Layout.fillWidth: true; Layout.preferredHeight: 52
            visible: !window.showingAbout && window.customSource === ""
            placeholderText: qsTr("Search settings")
            color: backend.foreground; placeholderTextColor: backend.muted
            onTextEdited: backend.search(text)
            background: Rectangle { radius: Math.min(backend.radius, width / 2, height / 2); color: SettingsStyle.fill("normal") }
        }
        AboutPage { visible: window.showingAbout; Layout.fillWidth: true; Layout.fillHeight: true; controller: deviceInfo; colors: backend }
        Loader { id: pageLoader; active: window.customSource !== ""; source: window.customSource; visible: active; Layout.fillWidth: true; Layout.fillHeight: true; onLoaded: if (item.startAt !== undefined) item.startAt = window.whatsNewAt }
        ListView {
            id: list
            visible: !window.showingAbout && window.customSource === ""
            Layout.fillWidth: true; Layout.fillHeight: true
            clip: true; model: backend.rows
            delegate: SettingsItemDelegate {
                required property var modelData
                width: list.width; implicitHeight: Math.max(80, copy.implicitHeight + 28)
                onClicked: { search.focus = false; Qt.inputMethod.hide(); backend.activate(modelData.id) }
                contentItem: RowLayout {
                    spacing: 14
                    Image { source: backend.icon(modelData.icon); sourceSize: Qt.size(24, 24); Layout.preferredWidth: 24; Layout.preferredHeight: 24; Accessible.ignored: true }
                    ColumnLayout {
                        id: copy
                        Layout.fillWidth: true; spacing: 5
                        SettingsLabel { text: modelData.title; color: backend.foreground; font.pixelSize: SettingsStyle.fontPx(17); wrapMode: Text.Wrap; Layout.fillWidth: true }
                        SettingsLabel { text: modelData.detail; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
                    }
                    SettingsLabel { text: "›"; color: backend.muted; font.pixelSize: SettingsStyle.fontPx(24); Accessible.ignored: true }
                }
                background: Rectangle { radius: Math.min(backend.radius, width / 2, height / 2); color: parent.down ? SettingsStyle.fill("pressed") : SettingsStyle.fill("normal") }
            }
        }
    }
}
