// SPDX-License-Identifier: MIT
// The schema-driven Settings: every page here is drawn from `omamobile-set build` (the merged schema + layered
// values) through `store`, and every change goes through `omamobile-set ... --actor ui`. Five widget types
// (toggle, slider, stepper, choice, text); no page is hand-written per setting.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window
import "."

Item {
    id: root
    property string query: ""
    signal aboutRequested()
    signal appsRequested()
    signal alarmsRequested()
    signal networkRequested()
    signal reportRequested()
    signal backupRequested()
    signal whatsNewRequested()
    // a clock for the keep banners' countdown; it runs only while one is shown
    property double nowMs: Date.now()
    Timer {
        interval: 1000; repeat: true; running: store.pending.length > 0
        // (it used to call store.reload() every second once a deadline had passed: each one a full live probe, 9-15 s
        // on the OP7, so they piled up and the banner stayed 30-90 s; the store now looks at the pending list itself)
        onTriggered: root.nowMs = Date.now()
        onRunningChanged: if (running) root.nowMs = Date.now()
    }

    property bool passwordBusy: false      // the change is on its way: stay on its page for the answer
    function back() {
        if (passwordBusy) return true
        if (enrol.opened) { enrol.close(); return true }
        if (sheet.opened) { sheet.close(); return true }
        if (query !== "" && stack.depth === 1) { search.clear(); query = ""; return true }
        if (stack.currentItem && stack.currentItem.inner === true) return stack.currentItem.back()
        // found by searching: one step back is the page with its neighbours, the next one the results
        if (query !== "" && stack.currentItem && stack.currentItem.found === true) {
            const id = stack.currentItem.settingId, at = place(store.setting(id)).find(p => p.focus === id)
            if (at) { goTo(at); return true }
        }
        if (stack.depth > 1) { stack.pop(); return true }
        return false
    }
    function openCategory(name) { stack.push(categoryPage, { category: name }) }
    // --page and D-Bus Open() (Main.qml routes them here): back to the home page, then the category on top of it
    function home() {
        if (passwordBusy) return
        if (enrol.opened) enrol.close()
        if (sheet.opened) sheet.close()
        if (query !== "") { search.clear(); query = "" }
        if (stack.depth > 1) stack.pop(null)
    }
    function showCategory(name) { if (passwordBusy) return; home(); openCategory(name) }
    // what the stack draws, for backend.shown: the category on top, "home", or another view
    readonly property string drawn: !stack.currentItem ? "" : stack.currentItem.category !== undefined ? stack.currentItem.category
                                    : stack.depth === 1 ? "home" : "other"
    function openSetting(id) {
        const found = stack.depth === 1 && query !== ""
        if (found && searchField) { searchField.focus = false; Qt.inputMethod.hide() }   // not up again on the way back
        stack.push(detailPage, { settingId: id, found: found })
    }

    // Where a setting belongs, as its path says it: [{ name, page, focus }]. "page" is pageKey()'s word for it,
    // "focus" what to scroll to there: a setting's id, a row's objectName or "section:NAME".
    function place(s) {
        if (!s.page) return []
        const key = "category:" + s.page
        if (s.group === "Vibration" && s.page === "Sound & Haptics")   // those have the page of their own
            return [{ name: s.page, page: key, focus: "vibrationPage" }, { name: qsTr("Vibration"), page: "vibration", focus: s.id }]
        return trailTo(s.page, s.id, s.section)
    }
    function trailTo(category, focus, section) {
        const key = "category:" + category, out = [{ name: category, page: key, focus: focus }]
        if (section) out.push({ name: section, page: key, focus: "section:" + section })
        return out
    }
    function pageKey(item) { return item.category !== undefined ? "category:" + item.category : item.key || "" }
    // a page that is already under this one is gone back to; otherwise it takes this one's place, so none is there twice
    function goTo(part) {
        if (passwordBusy) return
        const there = stack.find(i => pageKey(i) === part.page)
        if (there) { if (there !== stack.currentItem) stack.pop(there); there.show(part.focus); return }
        const vibration = part.page === "vibration"
        stack.replace(stack.currentItem, vibration ? vibrationPage : categoryPage,
                      vibration ? { focusId: part.focus } : { category: part.page.slice("category:".length), focusId: part.focus },
                      StackView.PopTransition)
    }
    readonly property var trail: {
        const p = stack.currentItem
        if (!p || p.inner === true) return []
        if (p.settingId !== undefined) return (store.revision, place(store.setting(p.settingId)))
        return p.trail || []
    }
    function openPassword() { stack.push(passwordPage) }
    function openProfile(name) { stack.push(profilePage, { name: name }) }
    function openKeyboardVersion() { stack.push(keyboardVersionPage) }
    function openHotspot() { stack.push(hotspotPage) }
    function openKeyboardWords() { stack.push(keyboardWordsPage) }
    function openVibration() { stack.push(vibrationPage) }
    function openDeleteHistory() { stack.push(deleteHistoryPage) }
    function openRecent() { stack.push(recentPage) }
    function openAdvanced() { stack.push(advancedPage) }

    // What is on screen, so the store reads the phone's state for that and nothing else.
    readonly property string scope: !stack.currentItem ? "" : root.query !== "" && stack.depth === 1 ? "all" : (stack.currentItem.scope || "")
    onScopeChanged: store.show(scope)
    // values still not read after a second say so instead of showing the last ones, faded
    property bool slow: false
    Timer { interval: 1000; running: store.checking; onTriggered: root.slow = true; onRunningChanged: if (!running) root.slow = false }
    // a Repeater whose model is a list of ids, kept while the ids stay the same: values arrive one by one, and a
    // rebuilt row would lose the finger that is on it
    function ids(list) { return list.map(s => s.id).join("\n") }
    function split(key) { return key === "" ? [] : key.split("\n") }
    function valueText(s) {
        if (s.unread === true) return qsTr("can't read it")
        if (s.checking === true && (root.slow || s.value === undefined || s.value === null)) return root.slow ? qsTr("checking…") : "…"
        return store.display(s.value, s.id)
    }

    // ---- shared look ---------------------------------------------------------------------------------------
    readonly property color fg: SettingsStyle.foreground
    readonly property color muted: SettingsStyle.muted      // readable in every theme (themetokens.h)
    readonly property color soft: muted
    readonly property color accent: SettingsStyle.accent
    function layerLabel(l) { return ({ phone: qsTr("this phone"), profile: qsTr("profile"), common: qsTr("all phones") })[l] || "" }
    function actorLabel(a) { return ({ ui: qsTr("you"), ssh: "ssh", agent: qsTr("agent"), fleet: qsTr("fleet"), mechanic: qsTr("mechanic"),
                                       profile: qsTr("profile"), boot: qsTr("boot"), guard: qsTr("safety"), sync: qsTr("sync"), cli: qsTr("terminal") })[a] || a || "?" }
    // set by somebody, or, for what is also changed outside Settings, the phone has something else than the default
    // (an update took Touch vibration over as off): where `omamobile-set reset` does something (its live_elsewhere)
    function canReset(s) {
        if (s.layer !== "default") return true
        return (s.enforce === false || s.enforce === "once") && s.user_data !== true && s.available !== false
            && s.default !== undefined && s.live !== undefined && s.live !== null && String(s.live) !== String(s.default)
    }
    function pretty(v, id) { return v === "(default)" ? qsTr("default") : store.display(v, id) }
    // Undoing "pattern off" cannot bring a forgotten pattern back: it opens the enrolment sheet instead (§3.3).
    function patternCleared(entry) {
        return (entry.changes || []).some(c => c.id === "lock.pattern" && ["off", "false", false].includes(c.new))
    }
    function revertPart(commit, change) { if (patternCleared({ changes: [change] })) enrol.open(); else store.revert(commit, change.id) }
    function revertEntry(entry) { if (patternCleared(entry)) enrol.open(); else store.revert(entry.commit) }
    function patternWords(state) {
        const w = (state || "").split(/\s+/)
        if (w[0] === "ready") return qsTr("On. The password is still asked after a restart, after too many wrong patterns and every few days.")
        if (w[0] === "wait") return qsTr("Too many wrong patterns: the lock waits %1 s.").arg(w[1])
        if (w[0] === "password") return ({ boot: qsTr("Set. The lock wants the password once after this restart."),
                                           timeout: qsTr("Set. The lock wants the password (it is asked every few days)."),
                                           lockout: qsTr("Set, but off until the password is used: too many wrong patterns."),
                                           remote: qsTr("Locked remotely: the password unlocks it.") })[w[1]] || qsTr("Set. The lock wants the password.")
        return qsTr("No pattern yet. The lock uses your password.")
    }
    function describeChange(c) { return pretty(c.old, c.id) + "  →  " + pretty(c.new, c.id) }

    component Caption: SettingsLabel {
        color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase
        Layout.fillWidth: true; Layout.topMargin: 10
    }
    component Chip: Rectangle {
        property alias text: label.text
        property color tone: root.muted
        property bool solid: false
        implicitWidth: label.implicitWidth + 14; implicitHeight: label.implicitHeight + 6
        radius: SettingsStyle.radius(width, height)
        color: solid ? Qt.rgba(tone.r, tone.g, tone.b, .18) : "transparent"
        border.width: solid ? 0 : 1; border.color: Qt.rgba(tone.r, tone.g, tone.b, .55)
        SettingsLabel { id: label; anchors.centerIn: parent; color: parent.tone; font.pixelSize: SettingsStyle.fontPx(12) }
    }
    component Card: Rectangle {
        default property alias content: col.data
        property alias spacing: col.spacing
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + 28
        radius: SettingsStyle.radius(width, 64)
        color: SettingsStyle.fill("normal")
        border.width: 1; border.color: SettingsStyle.separator
        ColumnLayout { id: col; anchors.fill: parent; anchors.margins: 14; spacing: 10 }
    }
    component Icon: Image {
        property string name
        source: backend.icon(name); sourceSize: Qt.size(22, 22)
        Layout.preferredWidth: 22; Layout.preferredHeight: 22; Accessible.ignored: true
    }
    component PageHeader: ColumnLayout {
        property string title
        property string subtitle
        Layout.fillWidth: true; spacing: 4
        SettingsLabel { text: parent.title; color: root.fg; font.pixelSize: SettingsStyle.fontPx(30); font.weight: Font.DemiBold; wrapMode: Text.Wrap; Layout.fillWidth: true }
        SettingsLabel { visible: text !== ""; text: parent.subtitle; color: root.soft; font.pixelSize: SettingsStyle.fontPx(13); wrapMode: Text.Wrap; Layout.fillWidth: true }
    }
    component PageScroll: Flickable {
        id: flick
        default property alias content: body.data
        contentWidth: width; contentHeight: body.implicitHeight + 40
        clip: true; boundsBehavior: Flickable.StopAtBounds
        onContentHeightChanged: if (root.shotScrollEnd) contentY = Math.max(0, contentHeight - height)
        ColumnLayout { id: body; width: parent.width; spacing: 12 }

        // Come here from a setting's path: it is scrolled to, a third down so that what is above it shows too, and
        // marked for a moment. The mark lies over the page (a child of a layout would take a place in it).
        property string focusId: ""
        property Item marked: null
        property real placedAt: 0
        function show(id) { focusId = id; seek.restart() }
        function holding(item, id) {
            if (!item.visible) return null
            if (item.objectName === id || (item.settingId === id && item !== flick)) return item
            for (const child of item.children) { const found = holding(child, id); if (found) return found }
            return null
        }
        function reveal() {
            const item = holding(body, focusId) || (focusId === "lock.pattern" ? holding(body, "patternCard") : null)
            if (!item) return
            marked = item
            placedAt = -1
            follow()
            mark.restart()
        }
        // the page still grows while values arrive: stay on the setting until a finger has moved the page
        function follow() {
            const at = marked.mapToItem(contentItem, 0, 0)
            if (!moving && (placedAt < 0 || Math.abs(contentY - placedAt) < 1))
                contentY = placedAt = Math.max(0, Math.min(at.y - height / 3, contentHeight - height))
            box.x = at.x; box.y = at.y; box.width = marked.width; box.height = marked.height
        }
        property Timer seek: Timer { interval: 60; onTriggered: flick.reveal() }
        property Timer mark: Timer { interval: 2500; onTriggered: flick.marked = null }
        property Timer tracking: Timer { interval: 100; repeat: true; running: flick.marked !== null; onTriggered: flick.follow() }
        property Rectangle box: Rectangle {
            objectName: "mark"
            parent: flick.contentItem
            visible: flick.marked !== null
            z: 5
            radius: SettingsStyle.radius(width, height)
            color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, .18)
            border.width: 2; border.color: root.accent
        }
        Component.onCompleted: if (focusId !== "") seek.restart()
    }

    // Changes wait for their common commit: a ring that fills in the seconds until then, and a tick when it is done.
    // Twelve steps, not an animation: that would draw the whole window in every frame.
    component SaveRing: Item {
        id: ring
        property int step: 0
        readonly property int steps: 12
        readonly property int turn: store.saveTurn
        visible: store.saveState !== 0
        Accessible.role: Accessible.Indicator
        Accessible.name: store.saveState === 2 ? qsTr("Saved") : qsTr("Saving soon")
        onTurnChanged: { step = 0; if (tick.running) tick.restart() }
        Timer {
            id: tick
            interval: store.saveDelay / ring.steps; repeat: true
            running: store.saveState === 1 && ring.visible && Qt.application.state === Qt.ApplicationActive
            onTriggered: ring.step = Math.min(ring.steps, ring.step + 1)
        }
        Shape {
            anchors.fill: parent; visible: store.saveState === 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: SettingsStyle.separator; strokeWidth: 3; fillColor: "transparent"
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width / 2 - 4; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
            }
            ShapePath {
                strokeColor: root.accent; strokeWidth: 3; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width / 2 - 4; radiusY: radiusX; startAngle: -90; sweepAngle: 360 * ring.step / ring.steps }
            }
        }
        SettingsLabel { anchors.centerIn: parent; visible: store.saveState === 2; text: "✓"; color: root.accent; font.pixelSize: SettingsStyle.fontPx(20); font.weight: Font.DemiBold; Accessible.ignored: true }
    }

    // A row in a category, a search result or Advanced: title, a one-line summary, badges, the value (or an inline
    // switch for a toggle), and a tap opens the detail page.
    component SettingRow: SettingsItemDelegate {
        id: row
        required property string settingId
        readonly property var s: (store.revision, store.setting(settingId))
        property bool raw: false
        // the phone's own state is known: only then does the switch show it and take a tap
        readonly property bool known: s.checking !== true && s.unread !== true
        // no last value to show faded, or it took too long: words instead of a switch
        readonly property bool words: s.unread === true || (s.checking === true && (root.slow || s.value === undefined || s.value === null))
        readonly property bool changed: s.layer !== "default"
        readonly property bool toggle: s.widget === "toggle" && !raw
        Layout.fillWidth: true
        implicitHeight: Math.max(raw ? 52 : 64, rowBody.implicitHeight + (raw ? 16 : 24))
        onClicked: root.openSetting(settingId)
        contentItem: RowLayout {
            id: rowBody
            opacity: row.s.offBecause !== undefined ? .45 : 1
            spacing: 12
            ColumnLayout {
                Layout.fillWidth: true; spacing: 4
                SettingsLabel {
                    text: row.raw ? row.s.id : (row.s.title || row.s.id)
                    color: root.fg; font.pixelSize: SettingsStyle.fontPx(row.raw ? 14 : 16); wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    visible: text !== ""
                    text: row.raw ? "" : (row.s.note || row.s.summary || "")
                    color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; maximumLineCount: 1; Layout.fillWidth: true
                }
                Flow {
                    visible: !row.raw && (row.changed || row.s.locked || row.s.risk === "lockout" || row.s.pending === true)
                    Layout.fillWidth: true; spacing: 6
                    Chip { visible: row.s.pending === true; text: qsTr("pending: keep?"); tone: SettingsStyle.warning; solid: true }
                    Chip { visible: row.changed; text: root.layerLabel(row.s.layer); tone: root.accent; solid: true }
                    Chip { visible: row.s.locked; text: qsTr("pinned by profile") }
                    Chip { visible: row.s.risk === "lockout" && row.s.confirm !== "remote" && row.s.pending !== true; text: qsTr("asks to keep"); tone: SettingsStyle.warning }
                }
                SettingsLabel {
                    visible: row.raw
                    text: [row.s.layer, row.s.backend, row.s.type + (row.s.risk === "lockout" ? " · lockout" : ""), row.s.locked ? "pinned" : ""].filter(x => x).join("  ·  ")
                    color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); Layout.fillWidth: true; elide: Text.ElideRight
                }
            }
            SettingsLabel {
                visible: !row.toggle || row.words
                text: row.raw && !row.words ? (row.s.value === undefined || row.s.value === null ? "—" : String(row.s.value)) : root.valueText(row.s)
                opacity: row.known ? 1 : .5
                color: row.changed ? root.accent : root.muted
                font.pixelSize: SettingsStyle.fontPx(15); horizontalAlignment: Text.AlignRight
                Layout.maximumWidth: row.width * .38; elide: Text.ElideRight; wrapMode: Text.WordWrap; maximumLineCount: 2
            }
            SettingsSwitch {
                visible: row.toggle && !row.words
                checked: row.s.value === true
                enabled: row.known && !row.s.locked
                onToggled: store.set(row.s.id, checked)
            }
            SettingsLabel { visible: !row.toggle; text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
        }
    }

    // ---- the stack -------------------------------------------------------------------------------------------
    ColumnLayout {
        anchors.fill: parent
        spacing: 12
        RowLayout {
            Layout.fillWidth: true
            visible: stack.depth > 1 || root.query !== ""
            SettingsButton {
                flat: true; leftPadding: 0
                onClicked: root.back()
                contentItem: Row {
                    spacing: 4
                    SettingsLabel { text: "‹"; font.pixelSize: SettingsStyle.fontPx(30); color: root.fg }
                    SettingsLabel { text: qsTr("Back"); font.pixelSize: SettingsStyle.fontPx(17); color: root.fg; anchors.verticalCenter: parent.verticalCenter }
                }
            }
            Item { Layout.fillWidth: true }
            SaveRing { implicitWidth: 28; implicitHeight: 28 }
            SettingsBusy { running: store.busy && !store.quiet && store.saveState === 0; visible: running; implicitWidth: 28; implicitHeight: 28 }
        }
        // where this page belongs; each part is a way there
        Flow {
            id: path
            objectName: "path"
            Layout.fillWidth: true
            visible: root.trail.length > 0
            spacing: 6
            Repeater {
                model: root.split(root.trail.map(p => p.name).join("\n"))   // by name: a value arriving rebuilds no button
                delegate: Row {
                    id: step
                    required property var modelData
                    required property int index
                    spacing: 6
                    SettingsLabel {
                        id: sign
                        visible: step.index > 0; text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22)
                        anchors.verticalCenter: parent.verticalCenter; Accessible.ignored: true
                    }
                    SettingsButton {
                        objectName: "path:" + step.index
                        width: Math.min(implicitContentWidth + leftPadding + rightPadding, path.width - (sign.visible ? sign.width + step.spacing : 0))
                        height: Math.max(48, implicitContentHeight + topPadding + bottomPadding)
                        text: step.modelData
                        Accessible.name: qsTr("Open %1").arg(step.modelData)
                        onClicked: root.goTo(root.trail[step.index])
                    }
                }
            }
        }
        // a risky change waits to be kept
        Repeater {
            model: store.pending
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true; implicitHeight: pend.implicitHeight + 20
                radius: SettingsStyle.radius(width, 56)
                color: Qt.rgba(SettingsStyle.warning.r, SettingsStyle.warning.g, SettingsStyle.warning.b, .16)
                RowLayout {
                    id: pend
                    anchors.fill: parent; anchors.margins: 10
                    SettingsLabel {
                        readonly property int secsLeft: modelData.deadline ? Math.max(0, Math.ceil((modelData.deadline - root.nowMs) / 1000)) : -1
                        text: secsLeft < 0 ? modelData.text
                              : secsLeft > 0 ? qsTr("Keep %1 at %2? Going back to %3 in %4 s").arg(modelData.title).arg(modelData.now).arg(modelData.was).arg(secsLeft)
                              : qsTr("Going back to %1…").arg(modelData.was)
                        color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                    SettingsButton { text: qsTr("Keep"); highlighted: true; onClicked: store.confirm(modelData.id) }
                }
            }
        }
        StackView {
            id: stack
            Layout.fillWidth: true; Layout.fillHeight: true
            initialItem: homePage
            clip: true
        }
    }

    // a short note after each change, with Undo
    Rectangle {
        id: toast
        visible: store.message !== ""
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 8 }
        implicitHeight: toastRow.implicitHeight + 20
        radius: SettingsStyle.radius(width, 56)
        color: store.messageIsError ? Qt.rgba(SettingsStyle.error.r, SettingsStyle.error.g, SettingsStyle.error.b, .9) : SettingsStyle.raisedSurface
        border.width: 1; border.color: SettingsStyle.separator
        RowLayout {
            id: toastRow
            anchors.fill: parent; anchors.margins: 10; spacing: 8
            SettingsLabel { text: store.message; color: store.messageIsError ? SettingsStyle.background : root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true }
            SettingsButton { visible: !store.messageIsError && store.history.length > 0; text: qsTr("Undo"); flat: true; onClicked: store.undo("") }
            SettingsButton { text: "×"; flat: true; onClicked: store.clearMessage() }
        }
        Timer { running: toast.visible && !store.messageIsError; interval: 6000; onTriggered: store.clearMessage() }
    }

    // ---- home --------------------------------------------------------------------------------------------------
    Component {
        id: homePage
        PageScroll {
            id: hp
            readonly property string scope: "home"
            readonly property string foundKey: root.query !== "" ? (store.revision, root.ids(store.search(root.query))) : ""
            readonly property string categoryKey: (store.revision, store.categories.map(c => c.name).join("\n"))
            PageHeader {
                title: qsTr("Settings")
                subtitle: [store.phone, store.changedCount === 1 ? qsTr("1 setting changed") : qsTr("%1 settings changed").arg(store.changedCount)].join("  ·  ")
            }
            RowLayout {
                // the newest change, one tap from undone (the commit hash stays on Recent changes)
                readonly property var last: store.history.length ? store.history[0] : null
                visible: last !== null && last.changes.length > 0
                Layout.fillWidth: true; Layout.topMargin: -8; spacing: 8
                SettingsLabel {
                    text: parent.last ? qsTr("Last change %1").arg(store.when(parent.last.at)) : ""
                    color: root.soft; font.pixelSize: SettingsStyle.fontPx(13)
                }
                SettingsButton { text: qsTr("Undo"); flat: true; enabled: !store.busy; onClicked: root.revertEntry(parent.last) }
                Item { Layout.fillWidth: true }
            }
            SettingsTextField {
                id: search
                Layout.fillWidth: true; Layout.preferredHeight: 52
                placeholderText: qsTr("Search every setting")
                color: root.fg; placeholderTextColor: root.muted
                onTextEdited: root.query = text
                background: Rectangle { radius: SettingsStyle.radius(width, height); color: SettingsStyle.fill("normal") }
                Component.onCompleted: root.searchField = search
            }
            // search results replace the home page's content
            Repeater {
                model: root.split(hp.foundKey)
                delegate: SettingRow { required property var modelData; settingId: modelData }
            }
            SettingsLabel {
                visible: root.query !== "" && hp.foundKey === ""
                text: qsTr("No setting matches “%1”.").arg(root.query); color: root.muted
            }
            ColumnLayout {
                visible: root.query === ""
                Layout.fillWidth: true; spacing: 12

                // the profile, prominent; switching asks for the password, so it is its own flow
                Rectangle {
                    Layout.fillWidth: true; implicitHeight: prof.implicitHeight + 28
                    radius: SettingsStyle.radius(width, 80)
                    color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, .10)
                    border.width: 1; border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, .35)
                    RowLayout {
                        id: prof
                        anchors.fill: parent; anchors.margins: 14; spacing: 14
                        Icon { name: "profile" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 2
                            SettingsLabel { text: qsTr("PROFILE"); color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); font.letterSpacing: 1.2 }
                            SettingsLabel { text: store.profile || qsTr("none"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(22); font.weight: Font.DemiBold }
                            SettingsLabel {
                                text: ({ lab: qsTr("Bench phone: always reachable, test tools on"), carry: qsTr("Out of the house: locked, frugal, no test unlock") })[store.profile]
                                      || qsTr("Common settings and this phone's own")
                                color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true
                            }
                        }
                        SettingsButton { objectName: "profiles"; text: qsTr("Profiles"); onClicked: sheet.open() }
                    }
                }

                SettingsItemDelegate {
                    Layout.fillWidth: true; implicitHeight: Math.max(72, news.implicitHeight + 24)
                    onClicked: root.whatsNewRequested()
                    contentItem: RowLayout {
                        id: news
                        spacing: 14
                        Icon { name: "new" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            SettingsLabel { text: qsTr("What's new"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); Layout.fillWidth: true }
                            SettingsLabel { text: qsTr("Try what this release brought and say how it is"); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                    }
                }
                Caption { text: qsTr("Categories") }
                Repeater {
                    model: root.split(hp.categoryKey)
                    delegate: SettingsItemDelegate {
                        id: catRow
                        required property var modelData
                        readonly property var c: (store.revision, store.category(modelData))
                        Layout.fillWidth: true
                        implicitHeight: Math.max(72, cat.implicitHeight + 24)
                        visible: c.count > 0      // a category with nothing on this phone is hidden, not shown dead
                        onClicked: root.openCategory(modelData)
                        contentItem: RowLayout {
                            id: cat
                            spacing: 14
                            Icon { name: catRow.c.icon }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: catRow.modelData; color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); Layout.fillWidth: true }
                                SettingsLabel {
                                    // faded while a value in it is only the last one seen
                                    text: catRow.c.count === 0 ? qsTr("Nothing to set on this phone yet") : catRow.c.checking && root.slow ? qsTr("checking…") : catRow.c.glance
                                    opacity: catRow.c.checking ? .5 : 1
                                    color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true
                                }
                            }
                            Chip { visible: catRow.c.changed > 0; text: catRow.c.changed; tone: root.accent; solid: true }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                        }
                    }
                }

                Repeater {      // pages of their own, not settings with a history
                    model: [{ id: "network", icon: "network", title: qsTr("Network details"), detail: qsTr("Addresses, DNS and signal for Wi-Fi and mobile data") },
                            { id: "alarms", icon: "alarm", title: qsTr("Alarms"), detail: qsTr("Set, change and turn off alarms") },
                            { id: "apps", icon: "apps", title: qsTr("Apps"), detail: qsTr("App store, who made an app, what it may use, remove") },
                            { id: "backup", icon: "history", title: qsTr("Backup"), detail: qsTr("Where to, how it stands, bring something back") }]
                    delegate: SettingsItemDelegate {
                        id: ownPage
                        required property var modelData
                        objectName: "own:" + modelData.id
                        visible: modelData.id !== "backup" || backend.backupInstalled === true
                        Layout.fillWidth: true; implicitHeight: Math.max(72, ownRow.implicitHeight + 24)
                        onClicked: if (modelData.id === "backup") root.backupRequested(); else if (modelData.id === "alarms") root.alarmsRequested(); else if (modelData.id === "network") root.networkRequested(); else root.appsRequested()
                        contentItem: RowLayout {
                            id: ownRow
                            spacing: 14
                            Icon { name: ownPage.modelData.icon }
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: ownPage.modelData.title; color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); Layout.fillWidth: true }
                                SettingsLabel { text: ownPage.modelData.detail; color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                        }
                    }
                }
                Caption { text: qsTr("Your changes") }
                SettingsItemDelegate {
                    Layout.fillWidth: true; implicitHeight: Math.max(72, rec.implicitHeight + 24)
                    onClicked: root.openRecent()
                    contentItem: RowLayout {
                        id: rec
                        spacing: 14
                        Icon { name: "history" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            SettingsLabel { text: qsTr("Recent changes"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(17) }
                            SettingsLabel {
                                readonly property var last: store.history.length ? store.history[0] : null
                                text: last ? qsTr("%1 by %2: %3").arg(store.when(last.at)).arg(root.actorLabel(last.actor))
                                                .arg(last.changes.length ? (store.setting(last.changes[0].id).title || last.changes[0].id) + ": " + root.describeChange(last.changes[0]) : last.subject)
                                           : qsTr("Every change is kept and can be undone")
                                color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true
                            }
                        }
                        SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                    }
                }
                SettingsItemDelegate {
                    Layout.fillWidth: true; implicitHeight: Math.max(72, adv.implicitHeight + 24)
                    onClicked: root.openAdvanced()
                    contentItem: RowLayout {
                        id: adv
                        spacing: 14
                        Icon { name: "advanced" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            SettingsLabel { text: qsTr("Advanced"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(17) }
                            SettingsLabel { text: qsTr("All %1 keys, raw values, layers and backends").arg(store.settings.length); color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); Layout.fillWidth: true }
                        }
                        SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                    }
                }
                SettingsItemDelegate {
                    objectName: "reportRow"
                    Layout.fillWidth: true; implicitHeight: Math.max(72, fault.implicitHeight + 24)
                    onClicked: root.reportRequested()
                    contentItem: RowLayout {
                        id: fault
                        spacing: 14
                        Icon { name: "system" }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            SettingsLabel { text: qsTr("Report a problem"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); wrapMode: Text.Wrap; Layout.fillWidth: true }
                            SettingsLabel { text: qsTr("Private things are taken out, and you read it first"); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                        SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                    }
                }
                SettingsItemDelegate {
                    Layout.fillWidth: true; implicitHeight: 64
                    onClicked: root.aboutRequested()
                    contentItem: RowLayout {
                        spacing: 14
                        Icon { name: "system" }
                        SettingsLabel { text: qsTr("About phone"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); Layout.fillWidth: true }
                        SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22) }
                    }
                }
                SettingsLabel {
                    // which build this is, for bug reports
                    Layout.fillWidth: true; Layout.topMargin: 12; horizontalAlignment: Text.AlignHCenter
                    text: store.version; color: root.muted; font.pixelSize: SettingsStyle.fontPx(12)
                }
            }
        }
    }
    property var searchField: null
    function clearSearch() { if (searchField) searchField.clear(); query = "" }
    QtObject { id: search; function clear() { root.clearSearch() } }

    // ---- a category ----------------------------------------------------------------------------------------------
    Component {
        id: categoryPage
        PageScroll {
            id: cp
            property string category
            readonly property string scope: "category:" + category
            readonly property bool lockPage: category === "Lock & Security" && store.patternState !== ""
            readonly property bool patternSet: store.patternState !== "" && store.patternState !== "unset"
            // with no pattern enrolled the toggle has nothing to turn on: the page offers "Set up pattern…" instead
            readonly property var rows: (store.revision, store.settingsIn(category)).filter(s => !(s.id === "lock.pattern" && lockPage && !patternSet) && !(vibration && s.group === "Vibration"))
            readonly property bool vibration: category === "Sound & Haptics"      // those have a page of their own, behind one row here
            readonly property var sections: {
                const out = []
                for (const s of rows) { const n = s.section || ""; if (!out.includes(n)) out.push(n) }
                if (vibration && !out.includes("Vibration") && (store.revision, store.setting("haptics.alarm.strength")).id !== undefined) out.push("Vibration")
                return out
            }
            readonly property string sectionKey: sections.join("\n")
            readonly property var info: (store.revision, store.category(category))
            PageHeader { title: cp.category; subtitle: cp.info.checking ? "…" : cp.info.glance || "" }
            Caption { visible: cp.lockPage; text: qsTr("Swipe pattern") }
            Card {
                objectName: "patternCard"
                visible: cp.lockPage
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true; spacing: 14
                    Icon { name: "lock" }
                    SettingsLabel {
                        text: root.patternWords(store.patternState)
                        color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                }
                SettingsButton {
                    Layout.fillWidth: true; Layout.preferredHeight: 52
                    text: cp.patternSet ? qsTr("Change pattern…") : qsTr("Set up pattern…")
                    highlighted: !cp.patternSet
                    onClicked: enrol.open()
                }
            }
            Caption { visible: passwordCard.visible; text: qsTr("Password") }
            Card {
                id: passwordCard
                visible: cp.category === "Lock & Security" && (store.revision, store.passwordChangeable)
                spacing: 10
                SettingsLabel {
                    text: qsTr("Opens the lock screen, and is asked for changes to the system.")
                    color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsButton {
                    objectName: "changePassword"
                    Layout.fillWidth: true; Layout.preferredHeight: 52
                    text: qsTr("Change password…")
                    onClicked: root.openPassword()
                }
            }
            Repeater {
                model: cp.rows.length ? cp.sectionKey.split("\n") : []   // one section without a name is a section too
                delegate: ColumnLayout {
                    required property var modelData
                    readonly property string rowKey: root.ids(cp.rows.filter(s => (s.section || "") === modelData))
                    id: section
                    objectName: "section:" + modelData
                    readonly property bool last: modelData === cp.sections[cp.sections.length - 1]
                    Layout.fillWidth: true; spacing: 8
                    Caption { visible: modelData !== ""; text: modelData }
                    SettingsItemDelegate {
                        objectName: "vibrationPage"
                        visible: cp.vibration && section.modelData === "Vibration" && (store.revision, store.setting("haptics.alarm.strength")).id !== undefined
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, vibrationBody.implicitHeight + 24)
                        onClicked: root.openVibration()
                        contentItem: RowLayout {
                            id: vibrationBody
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: qsTr("Vibration"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                                SettingsLabel { text: qsTr("Alarm, call, notification, key press: set and try"); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                    Repeater {
                        model: root.split(section.rowKey)
                        delegate: SettingRow { required property var modelData; settingId: modelData }
                    }
                    // the row above it is "Hold a key for its symbol after": a box to try the time in (nothing keeps what is typed)
                    SettingsTextField {
                        objectName: "holdTry"
                        visible: section.rowKey.split("\n").indexOf("keyboard.hold-ms") >= 0
                        Layout.fillWidth: true
                        placeholderText: qsTr("Try it here: hold a letter")
                        color: root.fg
                    }
                    SettingsItemDelegate {
                        objectName: "networkDetails"
                        visible: cp.category === "Connectivity" && section.last
                        Layout.fillWidth: true
                        implicitHeight: 64
                        onClicked: root.networkRequested()
                        contentItem: RowLayout {
                            spacing: 12
                            SettingsLabel { text: qsTr("Network details"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); Layout.fillWidth: true }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                    SettingsItemDelegate {
                        objectName: "hotspotNames"
                        visible: section.modelData === "Sharing" && section.rowKey.indexOf("connectivity.hotspot") >= 0
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, hotspotBody.implicitHeight + 24)
                        onClicked: root.openHotspot()
                        contentItem: RowLayout {
                            id: hotspotBody
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: qsTr("Hotspot name and password"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                                SettingsLabel { text: qsTr("What others see and type to use it"); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                    SettingsItemDelegate {
                        objectName: "keyboardWords"
                        visible: cp.category === "Keyboard" && section.last && (store.revision, store.keyboardWords)
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, wordsBody.implicitHeight + 24)
                        onClicked: root.openKeyboardWords()
                        contentItem: RowLayout {
                            id: wordsBody
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: qsTr("Short forms and hidden words"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                                SettingsLabel { text: qsTr("omw for On my way; words never to suggest"); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                    SettingsItemDelegate {
                        objectName: "keyboardVersion"
                        visible: cp.category === "Keyboard" && section.last && (store.revision, store.keyboardChanges.length > 0)
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, versionBody.implicitHeight + 24)
                        onClicked: root.openKeyboardVersion()
                        contentItem: RowLayout {
                            id: versionBody
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: qsTr("Version and changes"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                                SettingsLabel { text: (store.revision, store.keyboardVersion); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                    SettingsItemDelegate {
                        objectName: "deleteHistory"
                        visible: cp.category === "Power & Battery" && section.modelData === "Battery history" && (store.revision, store.historyDeletable)
                        Layout.fillWidth: true
                        implicitHeight: Math.max(64, deleteBody.implicitHeight + 24)
                        onClicked: root.openDeleteHistory()
                        contentItem: RowLayout {
                            id: deleteBody
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 4
                                SettingsLabel { text: qsTr("Delete history"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                                SettingsLabel { text: qsTr("Battery, screen time and data use. It asks first."); color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); elide: Text.ElideRight; Layout.fillWidth: true }
                            }
                            SettingsLabel { text: "›"; color: root.muted; font.pixelSize: SettingsStyle.fontPx(22); Accessible.ignored: true }
                        }
                    }
                }
            }
        }
    }

    Component { id: hotspotPage; HotspotPage { property var trail: root.trailTo("Connectivity", "hotspotNames", "Sharing") } }
    // ---- Sound & Haptics > Vibration ------------------------------------------------------------------------------------
    Component {
        id: vibrationPage
        PageScroll {
            id: vp
            readonly property string scope: "category:Vibration"      // `build --stream --page` takes a setting's group too
            readonly property string key: "vibration"
            readonly property var trail: root.trailTo("Sound & Haptics", "vibrationPage")
            property string playing: ""
            property int job: -1
            property string failed: ""
            function play(what) {
                const stop = playing === what
                playing = stop ? "" : what; failed = ""
                job = actions.run("haptics", stop ? ["quiet"] : ["try", what])
            }
            Component.onDestruction: if (playing !== "") actions.run("haptics", ["quiet"])
            Connections {
                target: actions
                function onFinished(tool, r, id) {
                    if (tool !== "haptics" || id !== vp.job) return
                    vp.playing = ""; vp.failed = r.error || ""
                }
            }
            PageHeader { title: qsTr("Vibration"); subtitle: qsTr("What you change counts at once. Try plays one alone, also when the phone is on silent.") }
            SettingsLabel { visible: vp.failed !== ""; text: vp.failed; color: SettingsStyle.error; wrapMode: Text.Wrap; Layout.fillWidth: true }
            BuzzCard {
                title: qsTr("Alarm"); what: "alarm"; playing: vp.playing === what; onTried: w => vp.play(w)
                sliders: [{ id: "haptics.alarm.strength", name: qsTr("Strength") }, { id: "haptics.alarm.length", name: qsTr("Length") }, { id: "haptics.alarm.pause", name: qsTr("Pause") }]
                softId: "haptics.alarm.soft"
            }
            BuzzCard {
                title: qsTr("Call"); what: "call"; playing: vp.playing === what; onTried: w => vp.play(w)
                sliders: [{ id: "haptics.call.strength", name: qsTr("Strength") }, { id: "haptics.call.length", name: qsTr("Length") }, { id: "haptics.call.pause", name: qsTr("Pause") }]
                softId: "haptics.call.soft"
            }
            BuzzCard {
                title: qsTr("Notification"); what: "notification"; playing: vp.playing === what; onTried: w => vp.play(w)
                sliders: [{ id: "haptics.notification.strength", name: qsTr("Strength") }, { id: "haptics.notification.length", name: qsTr("Length") }, { id: "haptics.notification.pause", name: qsTr("Pause") }]
                softId: "haptics.notification.soft"
            }
            BuzzCard {
                title: qsTr("Key press"); what: "keypress"; playing: vp.playing === what; onTried: w => vp.play(w)
                enabledId: "haptics.keypress.enabled"
                sliders: [{ id: "haptics.keypress.strength", name: qsTr("Strength") }, { id: "haptics.keypress.length", name: qsTr("Length") }]
            }
            SettingRow { visible: s.id !== undefined; settingId: "haptics.max" }
        }
    }

    Component { id: keyboardWordsPage; KeyboardWordsPage { property var trail: root.trailTo("Keyboard", "keyboardWords") } }
    Component {
        id: keyboardVersionPage
        KeyboardVersionPage { property var trail: root.trailTo("Keyboard", "keyboardVersion"); changes: store.keyboardChanges; installed: store.keyboardVersion }
    }

    // ---- one setting -----------------------------------------------------------------------------------------------
    Component {
        id: detailPage
        PageScroll {
            id: dp
            property string settingId
            property bool found: false      // opened from the search results
            readonly property string scope: "id:" + settingId
            readonly property var s: (store.revision, store.setting(settingId))
            readonly property bool checking: s.checking === true
            readonly property bool known: !checking && s.unread !== true
            readonly property var hist: (store.history, store.historyOf(settingId))
            readonly property bool locked: s.locked === true
            readonly property bool off: s.offBecause !== undefined   // does nothing while another setting is off
            property string hearing: ""      // the sound that plays now
            property string unheard: ""
            property int hearJob: -1
            function hear(name) {
                const stop = hearing === name
                hearing = stop ? "" : name; unheard = ""
                hearJob = actions.run("haptics", stop ? ["quiet"] : ["hear", name])
            }
            Component.onDestruction: if (hearing !== "") actions.run("haptics", ["quiet"])
            Connections {
                target: actions
                enabled: dp.s.preview === "sound"
                function onFinished(tool, r, id) {
                    if (tool !== "haptics" || id !== dp.hearJob) return
                    dp.hearing = ""; dp.unheard = r.error || ""
                }
            }
            PageHeader { title: dp.s.title || dp.settingId; subtitle: [dp.s.note, dp.s.summary].filter(x => x).join("\n") }

            Card {
                // the control, by widget type
                RowLayout {
                    Layout.fillWidth: true
                    SettingsLabel { text: qsTr("Now"); color: root.muted; Layout.fillWidth: true }
                    SettingsLabel {
                        // follows the bar while it moves; the value being saved after that
                        text: slider.visible && (slider.pressed || slider.held !== null) ? store.display(slider.value, dp.settingId) : root.valueText(dp.s)
                        color: root.accent; font.pixelSize: SettingsStyle.fontPx(24); font.weight: Font.DemiBold
                        opacity: dp.known ? 1 : .5
                    }
                }
                SettingsSwitch {
                    visible: dp.s.widget === "toggle" && dp.s.value !== undefined && dp.s.value !== null; Layout.fillWidth: true
                    text: dp.s.value === true ? qsTr("On") : qsTr("Off")
                    checked: dp.s.value === true; enabled: dp.known && !dp.locked && !dp.off
                    onToggled: store.set(dp.settingId, checked)
                }
                ColumnLayout {
                    visible: dp.s.widget === "slider"; Layout.fillWidth: true; spacing: 0
                    SettingsSlider {
                        id: slider
                        Layout.fillWidth: true
                        from: dp.s.min !== undefined ? dp.s.min : 0; to: dp.s.max !== undefined ? dp.s.max : 100
                        stepSize: dp.s.step || (dp.s.type === "int" ? 1 : 0.05); snapMode: Slider.SnapAlways
                        // What the finger chose, until it is saved: the phone has it already (preview), and the save,
                        // which takes a second, comes once, a second after the last move. Never locked by a save.
                        property var held: null
                        property var sent: null
                        value: held !== null ? held : typeof dp.s.value === "number" ? dp.s.value : (dp.s.default !== undefined ? dp.s.default : from)
                        enabled: !dp.checking && !dp.locked && !dp.off
                        onMoved: { held = value; store.preview(dp.settingId, value); sliderSettle.restart() }
                        onPressedChanged: if (!pressed && held !== null) sliderSettle.restart()
                        function save() {
                            if (held !== null && held !== sent && held !== dp.s.value) { sent = held; store.set(dp.settingId, held) }
                        }
                        Component.onDestruction: save()
                        Timer {
                            id: sliderSettle
                            interval: 1000
                            onTriggered: {
                                if (slider.pressed || dp.s.saving === true) restart()
                                else if (slider.held !== null && slider.held !== slider.sent && slider.held !== dp.s.value) { slider.save(); restart() }
                                else { slider.held = null; slider.sent = null }   // saved, or refused: show what is true
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        SettingsLabel { text: store.display(slider.from, dp.settingId); color: root.muted; font.pixelSize: SettingsStyle.fontPx(12) }
                        Item { Layout.fillWidth: true }
                        SettingsLabel { visible: slider.pressed; text: store.display(slider.value, dp.settingId); color: root.fg; font.pixelSize: SettingsStyle.fontPx(12) }
                        Item { Layout.fillWidth: true }
                        SettingsLabel { text: store.display(slider.to, dp.settingId); color: root.muted; font.pixelSize: SettingsStyle.fontPx(12) }
                    }
                }
                // fonts: a row each, written in the font itself
                Repeater {
                    model: dp.s.preview === "font" ? root.split((dp.s.choices || []).join("\n")) : []
                    delegate: SettingsItemDelegate {
                        id: fontRow
                        required property var modelData
                        readonly property bool current: String(dp.s.value) === modelData
                        Layout.fillWidth: true; implicitHeight: Math.max(64, fontCol.implicitHeight + 20)
                        highlighted: current
                        enabled: !dp.checking && !dp.locked && !dp.off
                        onClicked: if (!current) store.set(dp.settingId, modelData)
                        contentItem: ColumnLayout {
                            id: fontCol
                            spacing: 4
                            SettingsLabel { text: fontRow.modelData; font.family: fontRow.modelData; color: fontRow.current ? root.accent : root.fg; font.pixelSize: SettingsStyle.fontPx(16); wrapMode: Text.Wrap; Layout.fillWidth: true }
                            SettingsLabel { text: "The quick brown fox 0O 1lI {} => 42"; font.family: fontRow.modelData; color: root.soft; font.pixelSize: SettingsStyle.fontPx(13); elide: Text.ElideRight; Layout.fillWidth: true }
                        }
                    }
                }
                // sounds: a row each; a tap plays it and takes it
                Repeater {
                    model: dp.s.preview === "sound" ? root.split((dp.s.choices || []).join("\n")) : []
                    delegate: SettingsItemDelegate {
                        id: soundRow
                        required property var modelData
                        readonly property bool current: String(dp.s.value) === modelData
                        objectName: "sound-" + modelData
                        Layout.fillWidth: true; implicitHeight: 64
                        highlighted: current
                        enabled: !dp.checking && !dp.locked && !dp.off
                        onClicked: { dp.hear(modelData); if (!current) store.set(dp.settingId, modelData) }
                        contentItem: RowLayout {
                            spacing: 12
                            SettingsLabel { text: store.display(soundRow.modelData, dp.settingId); color: soundRow.current ? root.accent : root.fg; font.pixelSize: SettingsStyle.fontPx(16); Layout.fillWidth: true }
                            SettingsLabel { text: dp.hearing === soundRow.modelData ? qsTr("Stop") : qsTr("Play"); color: root.muted; font.pixelSize: SettingsStyle.fontPx(14) }
                        }
                    }
                }
                SettingsLabel { visible: dp.unheard !== ""; text: dp.unheard; color: SettingsStyle.error; wrapMode: Text.Wrap; Layout.fillWidth: true }
                Flow {
                    visible: dp.s.widget === "choice" && dp.s.preview !== "font" && dp.s.preview !== "sound"; Layout.fillWidth: true; spacing: 8
                    Repeater {
                        model: dp.s.choices || []
                        delegate: SettingsButton {
                            required property var modelData
                            text: store.display(modelData, dp.settingId)
                            highlighted: String(dp.s.value) === String(modelData)
                            enabled: !dp.checking && !dp.locked && !dp.off
                            onClicked: if (!highlighted) store.set(dp.settingId, String(modelData))
                        }
                    }
                }
                // minus and plus. Several taps in a row are one change: it is saved half a second after the last one.
                // A text value can also be "same" (as another setting): a button of its own, and the steps start from
                // the size it stands for.
                ColumnLayout {
                    id: stepper
                    visible: dp.s.widget === "stepper"; Layout.fillWidth: true; spacing: 12
                    readonly property bool canSame: dp.s.default === "same"
                    readonly property real followed: canSame ? Math.floor(Number((store.revision, store.setting("accessibility.text_size")).value || 12) * .75 + .5) : 0   // what omarchy-display-text-size gives the terminal
                    property var next: null   // tapped, not saved yet
                    readonly property var shown: next !== null ? next : dp.s.value
                    readonly property real size: shown === "same" ? followed : Number(shown)
                    readonly property real step: dp.s.step || 1
                    readonly property var most: dp.s.step_max !== undefined ? dp.s.step_max : dp.s.max
                    readonly property bool ready: dp.known && !dp.locked && !dp.off
                    function to(v) {
                        if (dp.s.min !== undefined) v = Math.max(dp.s.min, v)
                        if (most !== undefined) v = Math.min(most, v)
                        next = canSame ? String(v) : v
                        SettingsStyle.holdSize()
                        settle.restart()
                    }
                    function save() {
                        settle.stop()
                        const v = next
                        next = null
                        if (v !== null && String(v) !== String(dp.s.value)) store.set(dp.settingId, v)
                    }
                    Timer { id: settle; interval: 500; onTriggered: if (dp.s.saving === true) restart(); else stepper.save() }
                    Component.onDestruction: save()
                    Connections { target: Qt.application; function onAboutToQuit() { stepper.save() } }   // closed before the half second is over
                    SettingsButton {
                        visible: stepper.canSame; Layout.fillWidth: true
                        text: store.display("same", dp.settingId); highlighted: stepper.shown === "same"; enabled: stepper.ready
                        onClicked: if (!highlighted) { stepper.next = "same"; settle.restart() }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 12
                        // a size between two steps (written by hand) goes to the next one
                        SettingsButton {
                            text: "−"; Accessible.name: qsTr("Smaller"); Layout.preferredWidth: 72
                            enabled: stepper.ready && !(stepper.size <= dp.s.min)
                            onClicked: stepper.to((Math.ceil(stepper.size / stepper.step) - 1) * stepper.step)
                        }
                        SettingsLabel {
                            text: !dp.known ? root.valueText(dp.s) : store.display(stepper.canSame ? String(stepper.size) : stepper.size, dp.settingId)
                            color: root.fg; horizontalAlignment: Text.AlignHCenter; Layout.fillWidth: true
                        }
                        SettingsButton {
                            text: "+"; Accessible.name: qsTr("Larger"); Layout.preferredWidth: 72
                            enabled: stepper.ready && !(stepper.size >= stepper.most)
                            onClicked: stepper.to((Math.floor(stepper.size / stepper.step) + 1) * stepper.step)
                        }
                    }
                    // a line at the size it will have: as this app's own text, which is 15 at a font size of 12; the terminal's counts in points
                    SettingsLabel {
                        visible: dp.s.preview === "text" || dp.s.preview === "terminal"
                        text: dp.s.preview === "terminal" ? "~ $ ls -l notes.txt" : qsTr("This is how text will look.")
                        font.pixelSize: Math.max(1, Math.round(stepper.size * (dp.s.preview === "terminal" ? 4 / 3 : 15 / 12)) || 12)
                        color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                }
                RowLayout {
                    visible: dp.s.widget === "text"; Layout.fillWidth: true
                    SettingsTextField { id: textValue; Layout.fillWidth: true; text: dp.s.value || ""; enabled: !dp.checking && !dp.locked && !dp.off; color: root.fg }
                    SettingsButton { text: qsTr("Save"); enabled: !dp.checking && !dp.locked && !dp.off && textValue.text !== dp.s.value; onClicked: store.set(dp.settingId, textValue.text) }
                }
                SettingsLabel {
                    visible: dp.off; Layout.fillWidth: true; wrapMode: Text.Wrap; color: root.muted
                    text: qsTr("Used when “%1” is on.").arg(dp.s.offBecause || "")
                }
                SettingsLabel {
                    visible: dp.locked; Layout.fillWidth: true; wrapMode: Text.Wrap; color: root.muted
                    text: qsTr("The %1 profile pins this. Switch profile to change it.").arg(store.profile)
                }
                SettingsLabel {
                    visible: dp.s.risk === "lockout"; Layout.fillWidth: true; wrapMode: Text.Wrap; color: dp.s.confirm === "remote" ? root.muted : SettingsStyle.warning
                    font.pixelSize: SettingsStyle.fontPx(12)
                    text: dp.s.confirm === "remote"
                          ? qsTr("A tap here stays. Over ssh or from an agent it asks to be kept and goes back after %1 s if unanswered.").arg(dp.s.confirm_seconds || 15)
                          : qsTr("A change here asks to be kept and goes back by itself after %1 s if you can't answer.").arg(dp.s.confirm_seconds || 15)
                }
            }

            Card {
                spacing: 6
                GridLayout {
                    columns: 2; columnSpacing: 16; rowSpacing: 6; Layout.fillWidth: true
                    SettingsLabel { text: qsTr("Default"); color: root.muted }
                    SettingsLabel { text: store.display(dp.s.default, dp.settingId); color: root.fg; Layout.fillWidth: true }
                    SettingsLabel { text: qsTr("Set for"); color: root.muted }
                    SettingsLabel {
                        text: dp.s.layer === "default" ? qsTr("nobody (the default)") : root.layerLabel(dp.s.layer) + (dp.s.layer === "profile" ? " " + store.profile : "")
                        color: root.fg; Layout.fillWidth: true
                    }
                    SettingsLabel { text: qsTr("Takes effect"); color: root.muted }
                    SettingsLabel {
                        // journal-only: kept and versioned, but nothing on the phone reads it yet (say so, don't pretend)
                        text: dp.s.backend === "journal" ? qsTr("saved; nothing on this phone uses it yet")
                            : (({ live: qsTr("at once"), session: qsTr("at the next login"), reboot: qsTr("after a restart") })[dp.s.apply] || qsTr("at once"))
                        color: dp.s.backend === "journal" ? SettingsStyle.warning : root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                    }
                    SettingsLabel { text: qsTr("Key"); color: root.muted }
                    SettingsLabel { text: dp.settingId; color: root.fg; font.family: "monospace"; Layout.fillWidth: true; elide: Text.ElideMiddle }
                }
                Flow {      // under each other when a large font size needs the room
                    Layout.fillWidth: true; spacing: 8
                    SettingsButton { visible: root.canReset(dp.s) && !dp.locked; text: qsTr("Reset to default"); onClicked: store.reset(dp.settingId) }
                    SettingsButton { visible: dp.hist.length > 0 && !dp.locked; text: qsTr("Undo last change"); onClicked: store.undo(dp.settingId) }
                }
            }

            Caption { text: dp.hist.length ? qsTr("History") : qsTr("No changes yet") }
            Repeater {
                model: dp.hist.slice(0, 12)
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    readonly property var ch: modelData.changes.find(c => c.id === dp.settingId)
                    Layout.fillWidth: true; spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 2
                        SettingsLabel { text: (ch ? root.describeChange(ch) : modelData.subject); color: root.fg; Layout.fillWidth: true; elide: Text.ElideRight }
                        SettingsLabel {
                            text: [store.when(modelData.at), root.actorLabel(modelData.actor),
                                   modelData.reason && modelData.reason !== "(none)" ? "“" + modelData.reason + "”" : ""].filter(x => x).join("  ·  ")
                            color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); Layout.fillWidth: true; elide: Text.ElideRight
                        }
                    }
                    SettingsButton { text: qsTr("Revert"); flat: true; enabled: !dp.locked; onClicked: parent.ch ? root.revertPart(modelData.commit, parent.ch) : root.revertEntry(modelData) }
                }
            }
        }
    }

    Component {
        id: profilePage
        ProfilePage { onOpenSetting: id => root.openSetting(id) }
    }

    // ---- recent changes ---------------------------------------------------------------------------------------------
    Component {
        id: recentPage
        PageScroll {
            PageHeader { title: qsTr("Recent changes"); subtitle: qsTr("Every change is a commit on this phone. Undo one, or put everything back as it was at that moment.") }
            Repeater {
                model: store.history.filter(t => t.changes.length > 0).slice(0, 40)
                delegate: RowLayout {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true; spacing: 12
                    // the timeline rail
                    Item {
                        Layout.preferredWidth: 14; Layout.fillHeight: true
                        Rectangle { width: 2; anchors { top: parent.top; bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } color: SettingsStyle.separator }
                        Rectangle {
                            width: 10; height: 10; radius: 5; y: 8; anchors.horizontalCenter: parent.horizontalCenter
                            color: modelData.reverts || modelData.rollback_to ? root.muted : root.accent
                        }
                    }
                    Card {
                        spacing: 6
                        RowLayout {
                            Layout.fillWidth: true; spacing: 8
                            SettingsLabel { text: store.when(modelData.at); color: root.fg; font.weight: Font.DemiBold }
                            Chip { text: root.actorLabel(modelData.actor); tone: modelData.actor === "ui" ? root.accent : root.muted; solid: modelData.actor === "ui" }
                            Chip { visible: !!(modelData.reverts || modelData.rollback_to); text: modelData.rollback_to ? qsTr("rollback") : qsTr("undo") }
                            SettingsLabel {
                                text: modelData.commit.slice(0, 7); color: root.muted; font.family: "monospace"; font.pixelSize: SettingsStyle.fontPx(12)
                                Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                            }
                        }
                        Repeater {
                            id: parts
                            readonly property string commit: modelData.commit
                            readonly property bool several: modelData.changes.length > 1
                            model: modelData.changes.slice(0, all.open ? modelData.changes.length : 4)
                            delegate: RowLayout {
                                id: part
                                required property var modelData
                                readonly property var info: store.setting(modelData.id)
                                Layout.fillWidth: true; spacing: 8
                                SettingsLabel {
                                text: (part.info.title || modelData.id) + ":  " + root.describeChange(modelData)
                                      + (modelData.scope !== "phone" ? "   (" + root.layerLabel(modelData.scope) + ")" : "")
                                color: root.fg; font.pixelSize: SettingsStyle.fontPx(14); Layout.fillWidth: true; wrapMode: Text.Wrap
                                }
                                SettingsButton { visible: parts.several; text: qsTr("Undo"); flat: true; onClicked: root.revertPart(parts.commit, part.modelData) }
                            }
                        }
                        SettingsButton {
                            id: all
                            property bool open: false
                            visible: modelData.changes.length > 4 && !open; flat: true
                            text: qsTr("%1 more").arg(modelData.changes.length - 4); onClicked: open = true
                        }
                        SettingsLabel {
                            visible: modelData.reason && modelData.reason !== "(none)"
                            text: "“" + modelData.reason + "”"; color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); Layout.fillWidth: true; wrapMode: Text.Wrap
                        }
                        Flow {
                            Layout.fillWidth: true; spacing: 8
                            SettingsButton { text: parts.several ? qsTr("Undo all") : qsTr("Undo"); flat: true; onClicked: root.revertEntry(modelData) }
                            SettingsButton { visible: index > 0; text: qsTr("Roll back to here"); flat: true; onClicked: store.rollbackTo(modelData.commit) }
                        }
                    }
                }
            }
        }
    }

    // ---- advanced: every key, raw -------------------------------------------------------------------------------------
    Component {
        id: advancedPage
        PageScroll {
            id: ap
            property string filter: ""
            readonly property string scope: "all"
            readonly property string rowKey: (store.revision, root.ids(store.settings.filter(s => ap.filter === "" || s.id.indexOf(ap.filter) >= 0)))
            PageHeader { title: qsTr("Advanced"); subtitle: qsTr("Every key with its raw value, the layer it comes from and its backend. Same as `omamobile-set list`.") }
            SettingsTextField {
                Layout.fillWidth: true; Layout.preferredHeight: 48
                placeholderText: qsTr("Filter keys"); color: root.fg; placeholderTextColor: root.muted
                onTextEdited: ap.filter = text
                background: Rectangle { radius: SettingsStyle.radius(width, height); color: SettingsStyle.fill("normal") }
            }
            Repeater {
                model: root.split(ap.rowKey)
                delegate: SettingRow { required property var modelData; settingId: modelData; raw: true }
            }
        }
    }

    // ---- delete the battery history ---------------------------------------------------------------------------------
    Component {
        id: deleteHistoryPage
        PageScroll {
            id: dh
            objectName: "deleteHistoryPage"
            readonly property string scope: "category:Power & Battery"
            readonly property var trail: root.trailTo("Power & Battery", "deleteHistory", "Battery history")
            property bool working: false
            property bool finished: false
            property string problem: ""
            Connections {
                target: store
                function onHistoryDeleted(ok, why) { dh.working = false; dh.finished = ok; dh.problem = why }
            }
            PageHeader { title: dh.finished ? qsTr("History deleted") : qsTr("Delete the whole history?") }
            SettingsLabel { visible: dh.problem !== ""; text: dh.problem; color: SettingsStyle.error; wrapMode: Text.Wrap; Layout.fillWidth: true }
            Card {
                visible: !dh.finished
                spacing: 10
                Repeater {
                    model: [qsTr("This deletes everything recorded on this phone: battery and charges, and for each app screen time, battery, data, memory and wake-ups. It can't be undone."),
                            qsTr("If a copy was sent to another computer, it isn't touched. A system snapshot made earlier can still hold the history until that snapshot is removed."),
                            qsTr("What the phone learned about its battery stays, so time left stays right. Recording goes on, from zero.")]
                    delegate: SettingsLabel { required property string modelData; text: modelData; color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true }
                }
            }
            SettingsLabel {
                visible: dh.finished
                text: qsTr("Recording has started again from zero. If a copy was sent to another computer, it is still there.")
                color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
            }
            SettingsButton {
                objectName: "deleteHistoryNo"
                Layout.fillWidth: true; Layout.preferredHeight: 52
                highlighted: true; enabled: !dh.working
                text: dh.finished ? qsTr("Done") : qsTr("Keep it")
                onClicked: root.back()
            }
            SettingsButton {
                objectName: "deleteHistoryYes"
                visible: !dh.finished
                Layout.fillWidth: true; Layout.preferredHeight: 52
                enabled: !dh.working
                text: dh.working ? qsTr("Deleting…") : qsTr("Delete everything")
                onClicked: { dh.problem = ""; dh.working = true; store.deleteHistory() }
            }
        }
    }

    // ---- change password --------------------------------------------------------------------------------------------
    // The text never leaves the masked field: Qt then refuses to copy or select it, and the field keeps telling the
    // on-screen keyboard that it is hidden and sensitive (no suggestions, no autocorrect, nothing learned). "Show"
    // draws the characters over it.
    component SecretField: SettingsTextField {
        id: secret
        property bool shown: false
        Layout.fillWidth: true
        echoMode: TextInput.Password
        passwordCharacter: "\u2022"; passwordMaskDelay: 0
        inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
        selectByMouse: false
        maximumLength: 256
        color: shown ? "transparent" : SettingsStyle.foreground
        Accessible.name: placeholderText
        Accessible.passwordEdit: true
        Text {
            objectName: "shownText"
            visible: secret.shown
            anchors { fill: parent; leftMargin: secret.leftPadding; rightMargin: secret.rightPadding }
            text: secret.shown ? secret.text : ""
            textFormat: Text.PlainText; font: secret.font; color: SettingsStyle.foreground
            verticalAlignment: Text.AlignVCenter; elide: Text.ElideLeft
        }
    }
    Component {
        id: passwordPage
        PageScroll {
            id: pw
            objectName: "passwordPage"
            readonly property string scope: "category:Lock & Security"
            readonly property var trail: root.trailTo("Lock & Security", "changePassword")
            property bool shown: false
            property bool finished: false
            property var result: ({})
            property string problem: ""
            readonly property bool working: root.passwordBusy
            readonly property bool same: next.text === again.text
            // everything on the English (US) layout is on the lock's keyboard; anything else may not be
            readonly property bool odd: /[^\x20-\x7e]/.test(next.text)
            readonly property bool spaced: next.text !== next.text.trim()
            readonly property bool complete: next.text.length >= 4 && again.text !== "" && same
            function clear() { current.text = ""; next.text = ""; again.text = ""; shown = false }
            function submit() {
                if (!complete || working) return
                problem = ""; shown = false; root.passwordBusy = true
                Qt.inputMethod.hide()
                store.changePassword(current.text, next.text)
            }
            function reveal(item) {   // the keyboard covers the lower half: keep the field being typed in view
                const y = item.mapToItem(contentItem, 0, 0).y
                contentY = Math.max(0, Math.min(y - 60, contentHeight - height))
            }
            onHeightChanged: { const f = [current, next, again].find(x => x.activeFocus); if (f) reveal(f) }
            Component.onCompleted: Qt.callLater(() => { if (store.shotFile === "") current.forceActiveFocus() })
            Connections {
                target: store
                function onPasswordDone(r) {
                    root.passwordBusy = false
                    pw.result = r
                    if (r.ok === true) { pw.clear(); pw.finished = true; pw.contentY = 0; return }
                    pw.problem = r.error || qsTr("It did not work.")
                    if (r.changed !== false) pw.clear()             // in doubt: nothing to send again by mistake
                    else if (r.why === "current") { current.text = ""; current.forceActiveFocus() }
                }
            }
            Connections { target: Qt.application; function onStateChanged() { if (Qt.application.state !== Qt.ApplicationActive) pw.shown = false } }

            PageHeader { title: qsTr("Change password") }

            SettingsLabel {
                visible: pw.problem !== ""
                objectName: "passwordProblem"
                text: pw.problem; color: SettingsStyle.error; wrapMode: Text.Wrap; Layout.fillWidth: true
            }
            ColumnLayout {
                visible: !pw.finished
                enabled: !pw.working
                Layout.fillWidth: true; spacing: 12
                SecretField { id: current; objectName: "currentPassword"; shown: pw.shown; placeholderText: qsTr("Current password or PIN")
                              onActiveFocusChanged: if (activeFocus) pw.reveal(this); onAccepted: next.forceActiveFocus()
                              onTextEdited: if (pw.result.why === "current") pw.problem = "" }   // typed again: the "not right" is about the last try
                SecretField { id: next; objectName: "newPassword"; shown: pw.shown; placeholderText: qsTr("New password")
                              onActiveFocusChanged: if (activeFocus) pw.reveal(this); onAccepted: again.forceActiveFocus() }
                SecretField { id: again; objectName: "newPasswordAgain"; shown: pw.shown; placeholderText: qsTr("New password again")
                              onActiveFocusChanged: if (activeFocus) pw.reveal(this); onAccepted: pw.submit() }
                SettingsLabel {
                    objectName: "passwordHint"
                    visible: text !== ""
                    text: next.text !== "" && next.text.length < 4 ? qsTr("At least 4 characters.")
                        : again.text !== "" && !pw.same ? qsTr("The two new passwords are not the same.")
                        : pw.odd ? qsTr("It has a character that may not be on the lock screen's keyboard. You could lock yourself out: use plain letters, digits and signs.")
                        : pw.spaced ? qsTr("It starts or ends with a space.") : ""
                    color: SettingsStyle.warning; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 12
                    SettingsButton {
                        objectName: "showPassword"
                        focusPolicy: Qt.NoFocus             // the keyboard stays up
                        text: pw.shown ? qsTr("Hide") : qsTr("Show"); onClicked: pw.shown = !pw.shown
                    }
                    Item { Layout.fillWidth: true }
                    SettingsBusy { visible: pw.working; running: visible; implicitWidth: 28; implicitHeight: 28 }
                    SettingsButton {
                        objectName: "submitPassword"
                        Layout.preferredHeight: 52
                        text: pw.working ? qsTr("Checking…") : pw.odd ? qsTr("Change anyway") : qsTr("Change password")
                        highlighted: true; enabled: pw.complete && !pw.working
                        onClicked: pw.submit()
                    }
                }
                SettingsLabel {
                    text: qsTr("The new password is tried once before it counts. If that fails, the old one stays. After 10 wrong tries the phone waits 2 minutes.")
                    color: root.muted; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true
                }
            }
            Card {
                visible: pw.finished
                objectName: "passwordFinished"
                SettingsLabel { text: qsTr("Password changed"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(18); font.weight: Font.DemiBold }
                SettingsLabel {
                    visible: pw.result.synced === false
                    objectName: "passwordUnsynced"
                    text: qsTr("It works now, but it could not be written to disk for certain. Keep the phone on for a few minutes before you restart it; if it restarts before that, try the old password too.")
                    color: SettingsStyle.warning; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    text: qsTr("It was tried and works.") + " "
                        + (pw.result.letters ? qsTr("The lock screen now opens on letters.")
                                             : qsTr("The lock screen may still open on the number pad: tap ABC there for letters."))
                    color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    text: (pw.result.lock_on_start ? qsTr("After a restart the phone asks for this password.")
                                                   : qsTr("After a restart the first unlock needs this password. The phone does not lock itself at start now: see \"Lock when the phone starts\"."))
                        + (store.patternState !== "" && store.patternState !== "unset" ? " " + qsTr("Your pattern still works, once the password was used after the restart.") : "")
                    color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    visible: pw.result.keyring === true
                    text: qsTr("The saved-passwords keyring keeps the old password and may ask for it once.")
                    color: SettingsStyle.warning; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    text: qsTr("Remember the old one too: if the phone ever goes back to an earlier snapshot, the password from that time applies.")
                    color: root.soft; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsButton { text: qsTr("Done"); highlighted: true; Layout.fillWidth: true; Layout.preferredHeight: 52; onClicked: root.back() }
            }
        }
    }

    // ---- profile switch --------------------------------------------------------------------------------------------
    Item {
        id: sheet
        property bool opened: false
        function open() { opened = true }
        function close() { opened = false }
        anchors.fill: parent
        anchors.margins: -20          // over Main's margins, edge to edge
        visible: opened
        z: 10
        Rectangle { anchors.fill: parent; color: SettingsStyle.scrim; MouseArea { anchors.fill: parent; onClicked: sheet.close() } }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: sheetBody.implicitHeight + 48
            color: SettingsStyle.raisedSurface
            radius: SettingsStyle.cornerRadius
            border.width: 1; border.color: SettingsStyle.separator
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: sheetBody
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                spacing: 12
                Rectangle { Layout.alignment: Qt.AlignHCenter; width: 44; height: 4; radius: 2; color: SettingsStyle.separator }
                SettingsLabel { text: qsTr("Profiles"); color: root.fg; font.pixelSize: SettingsStyle.fontPx(22); font.weight: Font.DemiBold }
                SettingsLabel {
                    text: qsTr("A profile changes many settings at once and can pin some of them. Tap one to see what is in it; nothing changes until you switch on its page.")
                    color: root.soft; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                SettingsLabel {
                    visible: store.profilesKnown && store.profiles.length === 0
                    text: qsTr("No profiles on this phone yet; they arrive with the next config sync.")
                    color: root.fg; wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                Repeater {
                    model: store.profiles.map(n => ({ n: n, d: ({
                                lab: qsTr("Bench phone: heartbeat every 15 min, stays awake, test unlock, debug logs"),
                                carry: qsTr("Out of the house: locked at start, sleeps, hourly heartbeat, no test unlock") })[n] || "" }))
                    delegate: SettingsItemDelegate {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: Math.max(72, pc.implicitHeight + 24)
                        objectName: "profile:" + modelData.n
                        highlighted: store.profile === modelData.n || store.switchingTo === modelData.n
                        contentItem: RowLayout {
                            id: pc
                            spacing: 12
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 2
                                SettingsLabel { text: modelData.n; color: root.fg; font.pixelSize: SettingsStyle.fontPx(17); font.weight: Font.DemiBold }
                                SettingsLabel { text: modelData.d; color: root.soft; font.pixelSize: SettingsStyle.fontPx(12); wrapMode: Text.Wrap; Layout.fillWidth: true }
                            }
                            SettingsBusy { running: store.switchingTo === modelData.n; visible: running; implicitWidth: 24; implicitHeight: 24 }
                            SettingsLabel {
                                text: store.switchingTo === modelData.n ? qsTr("switching…") : store.profile === modelData.n ? qsTr("active ›") : "›"
                                color: store.profile === modelData.n || store.switchingTo === modelData.n ? root.accent : root.muted
                            }
                        }
                        onClicked: { sheet.close(); root.openProfile(modelData.n) }
                    }
                }
            }
        }
    }

    // ---- pattern enrolment: draw twice, then pkexec asks for the password and the digits go on stdin ---------
    Item {
        id: enrol
        property bool opened: false
        property int step: 0            // 0 draw, 1 draw again, 2 waiting for the password prompt
        property string first: ""
        property string note: ""
        property bool noteIsError: false
        function open() { step = 0; first = ""; note = ""; noteIsError = false; enrolPad.clear(); opened = true }
        function close() { opened = false; enrolPad.clear() }
        anchors.fill: parent
        anchors.margins: -20
        visible: opened
        z: 11
        Rectangle { anchors.fill: parent; color: SettingsStyle.scrim; MouseArea { anchors.fill: parent; onClicked: if (enrol.step < 2) enrol.close() } }
        Rectangle {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            height: enrolBody.implicitHeight + 48
            color: SettingsStyle.raisedSurface
            radius: SettingsStyle.cornerRadius
            border.width: 1; border.color: SettingsStyle.separator
            MouseArea { anchors.fill: parent }
            ColumnLayout {
                id: enrolBody
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                spacing: 12
                Rectangle { Layout.alignment: Qt.AlignHCenter; width: 44; height: 4; radius: 2; color: SettingsStyle.separator }
                SettingsLabel {
                    text: [qsTr("Draw a pattern"), qsTr("Draw it again"), qsTr("Confirm with your password")][enrol.step]
                    color: root.fg; font.pixelSize: SettingsStyle.fontPx(22); font.weight: Font.DemiBold
                }
                SettingsLabel {
                    text: enrol.note !== "" ? enrol.note
                        : [qsTr("Connect at least 4 dots. It unlocks the screen; the password still opens everything else."),
                           qsTr("The same pattern, to be sure."),
                           qsTr("Your password is asked by the system, not by Settings. The pattern is saved only on this phone, never in the settings journal.")][enrol.step]
                    color: enrol.noteIsError ? SettingsStyle.error : root.soft
                    wrapMode: Text.Wrap; Layout.fillWidth: true
                }
                // step dots
                Row {
                    Layout.alignment: Qt.AlignHCenter; spacing: 8
                    Repeater {
                        model: 3
                        Rectangle { required property int index; width: 28; height: 4; radius: 2
                                    color: index <= enrol.step ? root.accent : SettingsStyle.separator }
                    }
                }
                EnrolPad {
                    id: enrolPad
                    Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 8; Layout.bottomMargin: 8
                    Layout.preferredWidth: Math.min(enrolBody.width * 0.78, 320); Layout.preferredHeight: Layout.preferredWidth
                    enabled: enrol.step < 2
                    opacity: enabled ? 1 : .4
                    onTooShort: { enrol.note = qsTr("Connect at least 4 dots."); enrol.noteIsError = true }
                    onDrawn: digits => {
                        if (enrol.step === 0) { enrol.first = digits; enrol.step = 1; enrol.note = ""; enrol.noteIsError = false; clearLater.restart() }
                        else if (digits !== enrol.first) { enrol.step = 0; enrol.first = ""; enrol.note = qsTr("Those didn't match. Start again."); enrol.noteIsError = true; error = true; clearLater.restart() }
                        else { enrol.step = 2; enrol.note = ""; store.setPattern(digits) }
                    }
                    Timer { id: clearLater; interval: 500; onTriggered: enrolPad.clear() }
                }
                RowLayout {
                    Layout.fillWidth: true; spacing: 12
                    SettingsButton { text: qsTr("Cancel"); flat: true; enabled: enrol.step < 2; onClicked: enrol.close() }
                    Item { Layout.fillWidth: true }
                    SettingsButton { visible: enrol.step === 1; text: qsTr("Start over"); onClicked: { enrol.step = 0; enrol.first = ""; enrolPad.clear() } }
                    SettingsBusy { visible: enrol.step === 2; running: visible; implicitWidth: 28; implicitHeight: 28 }
                }
            }
        }
        Connections {
            target: store
            function onPatternSaved(ok, why) {
                if (ok) { enrol.close(); store.clearMessage() }
                else { enrol.step = 0; enrol.first = ""; enrolPad.clear(); enrol.note = why; enrol.noteIsError = true }
            }
        }
    }

    // ---- review screenshots (the render script; inert otherwise) -------------------------------------------------------
    property bool shotTaken: false
    property bool shotScrollEnd: store.shotRoute.endsWith("+end")   // review renders: show the bottom of the page
    Timer {
        id: shotTimer
        interval: 1200
        onTriggered: {
            const canvas = root.parent && root.parent.parent ? root.parent.parent : root   // Main's full-window canvas
            const target = canvas.visible ? canvas : Array.from(canvas.parent.children).find(c => c.visible && c.height > 100)   // hidden: a page of its own is open
            const ok = target.grabToImage(r => { console.info("shot", store.shotFile, r.saveToFile(store.shotFile)); Qt.quit() })
            if (!ok) { console.warn("shot: grab failed"); Qt.quit() }
        }
    }
    Connections {
        target: store
        enabled: store.shotFile !== "" && !root.shotTaken
        function onHistoryChanged() {
            console.info("shot route", store.shotRoute)
            root.shotTaken = true
            const r = store.shotRoute.replace(/\+end$/, ""), arg = r.indexOf(":") > 0 ? r.slice(r.indexOf(":") + 1) : ""
            if (r.startsWith("category:")) root.openCategory(arg)
            else if (r.startsWith("detail:")) root.openSetting(arg)
            else if (r === "recent") root.openRecent()
            else if (r === "apps") root.appsRequested()
            else if (r === "alarms") root.alarmsRequested()
            else if (r === "network") root.networkRequested()
            else if (r === "hotspot") { root.openCategory("Connectivity"); root.openHotspot() }
            else if (r === "vibration") { root.openCategory("Sound & Haptics"); root.openVibration() }
            else if (r === "keyboardwords") { root.openCategory("Keyboard"); root.openKeyboardWords() }
            else if (r === "keyboardversion") { root.openCategory("Keyboard"); root.openKeyboardVersion() }
            else if (r === "advanced") root.openAdvanced()
            else if (r.startsWith("search:")) { root.query = arg; if (root.searchField) root.searchField.text = arg }
            else if (r.startsWith("password")) {   // review render: filled in with made-up text, shown or done
                root.openCategory("Lock & Security"); root.openPassword()
                const page = stack.currentItem, find = (i, n) => { if (i.objectName === n) return i; for (const c of i.children) { const f = find(c, n); if (f) return f } return null }
                if (arg === "done") { page.result = { ok: true, letters: true, lock_on_start: true }; page.finished = true }
                else if (arg !== "") {   // CURRENT|NEW|AGAIN[|go]
                    const w = arg.split("|"), names = ["currentPassword", "newPassword", "newPasswordAgain"]
                    names.forEach((n, i) => { find(page.contentItem, n).text = w[i] })
                    if (w[3] === "go") page.submit(); else page.shown = w[3] !== "masked"
                }
            }
            else if (r.startsWith("delete-history")) {   // review render: the question, or after a yes (:go)
                root.openCategory("Power & Battery"); root.openDeleteHistory()
                if (arg === "go") { stack.currentItem.working = true; store.deleteHistory() }
            }
            else if (r === "profile") sheet.open()
            else if (r.startsWith("profilepage:")) root.openProfile(arg)
            else if (r.startsWith("switch:")) { root.openProfile(arg); store.switchProfile(arg) }   // review render: switching
            else if (r.startsWith("set:")) {   // review render: a change being saved (ID=VALUE)
                const id = arg.split("=")[0]
                root.openSetting(id); store.set(id, Number(arg.split("=")[1]))
            }
            else if (r.startsWith("enrol")) {
                // review render: the sheet on its second step with a stroke on the grid
                root.openCategory("Lock & Security"); enrol.open()
                if (arg !== "") { enrol.first = arg; enrol.step = 1; enrolPad.sequence = arg.slice(0, 3).split("").map(Number) }
            }
            shotTimer.start()
        }
    }
}
