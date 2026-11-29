pragma ComponentBehavior: Bound
// Nyxus Suxyn — CLIPBOARD. Native cliphist browser with search, pins and
// image previews. Secrets are not guessed here: `bin/nyxus-clipboard store`
// preserves wl-paste's CLIPBOARD_STATE=sensitive hint and lets cliphist's own
// store path reject password-manager offers before they ever reach this list.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "MenuModel.js" as MenuModel

AppWindow {
    id: win

    titleText: qsTr("Clipboard")
    iconName: "nyxus-clipboard"
    subtitleText: qsTr("Search, pin and restore history")
    open: true
    onDismissed: Qt.quit()
    implicitWidth: 920
    implicitHeight: 660
    minimumSize: Qt.size(680, 460)

    property var entries: []
    property string query: ""
    property string status: qsTr("Secrets with a sensitive clipboard hint are excluded before storage.")

    readonly property color ice: Theme.tokenAccentPrimary
    readonly property color iceHair: Theme.tokenAccentHairline
    readonly property color magma: Theme.paintLayers.magma[5]
    readonly property int historyCount: {
        var n = 0;
        for (var i = 0; i < win.entries.length; i++)
            if (!win.entries[i].pinned)
                n++;
        return n;
    }
    readonly property var shown: {
        var q = win.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < win.entries.length; i++) {
            var e = win.entries[i];
            var hay = String((e.text || "") + " " + (e.detail || "") + " " + (e.kind || "")).toLowerCase();
            if (q.length && hay.indexOf(q) < 0)
                continue;
            out.push(e);
        }
        return out;
    }

    function run(args, message) {
        if (message)
            win.status = message;
        actProc.command = ["nyxus-clipboard"].concat(args);
        actProc.running = false;
        actProc.running = true;
    }
    function copyEntry(e) {
        if (e.pinned)
            win.run(["copy-pin", e.pinKey], qsTr("Pinned item copied."));
        else
            win.run(["copy", e.id], qsTr("Clipboard entry copied."));
    }
    function pinEntry(e) {
        if (e.pinned)
            win.run(["unpin", e.pinKey], qsTr("Pin removed."));
        else
            win.run(["pin", e.id], qsTr("Pinned."));
    }
    function refresh() {
        listProc.running = false;
        listProc.running = true;
    }
    // ── Redesign build phase, INTERACTION_GAPS §10 (Clipboard app): the list answers the keyboard
    // (Up / Down, Enter copies, Delete removes an unpinned entry) and a right-click. ──
    property int cur: -1
    function stepRow(d) {
        if (!win.shown.length) return;
        win.cur = Math.max(0, Math.min(win.shown.length - 1, (win.cur < 0 ? (d > 0 ? 0 : win.shown.length - 1) : win.cur + d)));
    }
    function entryMenu(e) {
        var rows = [];
        if (!e) return rows;
        rows.push({ label: qsTr("Copy"), icon: "clip", hint: "Enter", action: function () { win.copyEntry(e); } });
        rows.push({ label: e.pinned ? qsTr("Unpin") : qsTr("Pin"), icon: "star", action: function () { win.pinEntry(e); } });
        if (!e.pinned) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, confirm: true,
                        action: function () { win.run(["delete", e.id], qsTr("Entry deleted.")); } });
        }
        return rows;
    }
    function openEntryMenu(e) {
        var r = win.entryMenu(e);
        if (r.length) Menu.openAtPointer(r, null, qsTr("Clipboard"), 0, 0);
    }
    // popups-safety: the Delete key reaches the SAME destructive action as the menu's "Delete" row
    // (cliphist delete: the entry is gone for good), so it asks the same way - MenuModel.confirmStep,
    // keyed on the entry's id: the first Delete arms that entry (the status line asks), a second,
    // separate Delete within 4 s removes it. A held Delete (auto-repeat), a quick double press, moving
    // to another entry or the timeout never remove anything.
    property string delArmed: ""          // id of the entry the Delete key armed ("" = none)
    property real delAt: 0
    property string statusRest: ""        // the status line to put back when the question ends
    function disarmDelete() {
        delT.stop();
        if (win.delArmed !== "" && win.statusRest !== "")
            win.status = win.statusRest;
        win.delArmed = "";
        win.delAt = 0;
        win.statusRest = "";
    }
    function deleteKey(e, autoRepeat) {
        if (autoRepeat)
            return;
        var r = MenuModel.confirmStep(win.delArmed, win.delAt, String(e.id), Date.now(), MenuModel.dblMs(Qt.styleHints));
        if (r.verdict !== "act") {
            if (win.delArmed === "")
                win.statusRest = win.status;
            win.delArmed = r.key;
            win.delAt = r.at;
            win.status = qsTr("Delete this entry for good? Press Delete again.");
            delT.restart();
            return;
        }
        win.statusRest = "";
        win.disarmDelete();
        win.run(["delete", e.id], qsTr("Entry deleted."));
    }
    Timer { id: delT; interval: MenuModel.confirmMs(); onTriggered: win.disarmDelete() }
    onCurChanged: win.disarmDelete()
    function onListKey(key, autoRepeat) {
        var e = (win.cur >= 0 && win.cur < win.shown.length) ? win.shown[win.cur] : null;
        switch (key) {
        case Qt.Key_Down: win.stepRow(1); return true;
        case Qt.Key_Up: win.stepRow(-1); return true;
        case Qt.Key_Home: if (win.shown.length) win.cur = 0; return true;
        case Qt.Key_End: if (win.shown.length) win.cur = win.shown.length - 1; return true;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (e) { win.copyEntry(e); return true; }
            return false;
        case Qt.Key_Delete:
            if (e && !e.pinned) { win.deleteKey(e, autoRepeat === true); return true; }
            return false;
        case Qt.Key_Menu:
            if (e) { win.openEntryMenu(e); return true; }
            return false;
        }
        return false;
    }

    Component.onCompleted: win.refresh()

    Process {
        id: listProc
        running: false
        command: ["nyxus-clipboard", "json"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    win.entries = j.entries || [];
                    win.status = win.entries.length
                        ? qsTr("%1 entries").arg(win.entries.length)
                        : qsTr("Nothing copied yet.");
                } catch (e) {
                    win.entries = [];
                    win.status = qsTr("Clipboard history could not be read.");
                }
            }
        }
    }
    Process {
        id: actProc
        running: false
        command: ["true"]
        onExited: win.refresh()
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s4

            Row {
                spacing: Theme.s3
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 7; height: 7; radius: 3.5
                    color: win.ice
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("CLIPHIST")
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                }
            }

            Rectangle {
                Layout.fillWidth: true
                Layout.preferredHeight: 34
                radius: Theme.r1
                color: Theme.soften(Theme.void_, searchHov.hovered ? 0.70 : 0.62)
                border.width: 1
                border.color: Theme.soften(win.iceHair, searchField.activeFocus ? 0.82 : 0.45)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s4
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: ""
                        color: searchField.activeFocus ? win.ice : Theme.textDim
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tCaption
                    }
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        TextInput {
                            renderType: Theme.textCrisp
                            id: searchField
                            anchors.fill: parent
                            verticalAlignment: TextInput.AlignVCenter
                            color: Theme.text
                            selectionColor: Theme.soften(win.ice, 0.55)
                            selectedTextColor: Theme.void_
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            onTextChanged: win.query = text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.fill: searchField
                            verticalAlignment: Text.AlignVCenter
                            visible: searchField.text.length === 0 && !searchField.activeFocus
                            text: qsTr("Search clipboard")
                            color: Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            enabled: false
                        }
                    }
                }
                HoverHandler { id: searchHov; cursorShape: Qt.IBeamCursor }
            }

            Flickable {
                id: clipList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                contentWidth: width
                contentHeight: rows.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollRail { flick: clipList }
                // the list takes the keys when the window opens and when Tab reaches it
                activeFocusOnTab: true
                focus: true
                Keys.onPressed: function (ev) { ev.accepted = win.onListKey(ev.key, ev.isAutoRepeat); }

                ColumnLayout {
                    id: rows
                    width: clipList.width
                    spacing: Theme.s3

                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        visible: win.shown.length === 0
                        text: win.query.length ? qsTr("No matches.") : qsTr("Nothing copied yet.")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                    }

                    Repeater {
                        model: win.shown
                        delegate: Pane {
                            id: row
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredHeight: modelData.kind === "image" ? 104 : 60
                            elevation: 1
                            livingPaint: true
                            radius: Theme.r1
                            fill: Theme.soften(Theme.void_, rowHov.hovered ? 0.66 : 0.34)
                            focusLevel: rowHov.hovered ? 0.45 : 0.0

                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.s4
                                spacing: Theme.s4

                                Rectangle {
                                    Layout.preferredWidth: row.modelData.kind === "image" ? 92 : 32
                                    Layout.preferredHeight: row.modelData.kind === "image" ? 72 : 32
                                    radius: Theme.r1
                                    color: Theme.soften(Theme.void_, 0.54)
                                    border.width: 1
                                    border.color: Theme.soften(row.modelData.pinned ? win.magma : win.iceHair, 0.55)
                                    clip: true
                                    Image {
                                        id: thumb
                                        anchors.fill: parent
                                        anchors.margins: 1
                                        source: row.modelData.imagePath ? "file://" + row.modelData.imagePath : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        smooth: true
                                        visible: row.modelData.kind === "image" && status === Image.Ready
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        anchors.centerIn: parent
                                        text: row.modelData.kind === "image" ? ""
                                             : (row.modelData.pinned ? "" : "")
                                        color: row.modelData.pinned ? win.magma : Theme.textDim
                                        font.family: Theme.fIcon
                                        font.pixelSize: Theme.tHead
                                        visible: row.modelData.kind !== "image" || thumb.status !== Image.Ready
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: Theme.s1
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: row.modelData.text || qsTr("Clipboard item")
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        wrapMode: Text.WordWrap
                                        maximumLineCount: row.modelData.kind === "image" ? 2 : 1
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: (row.modelData.pinned ? qsTr("Pinned") + " · " : "")
                                              + (row.modelData.kind || qsTr("text"))
                                        color: Theme.textDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                        elide: Text.ElideRight
                                    }
                                }

                                SetButton {
                                    text: row.modelData.pinned ? qsTr("Unpin") : qsTr("Pin")
                                    glyph: ""
                                    danger: row.modelData.pinned
                                    confirmText: qsTr("Unpin")
                                    onClicked: win.pinEntry(row.modelData)
                                }
                                SetButton {
                                    text: qsTr("Copy")
                                    glyph: ""
                                    primary: true
                                    onClicked: win.copyEntry(row.modelData)
                                }
                                SetButton {
                                    visible: !row.modelData.pinned
                                    text: qsTr("Delete")
                                    glyph: ""
                                    danger: true
                                    confirmText: qsTr("Delete")
                                    onClicked: win.run(["delete", row.modelData.id], qsTr("Entry deleted."))
                                }
                            }
                            // (this line was here twice, with the same id: the file did not load, so the
                            // Clipboard app could not open at all. One of the 33 findings that pre-date the
                            // redesign; found while fixing the app's interaction gaps.)
                            HoverHandler { id: rowHov; cursorShape: Qt.PointingHandCursor }
                            // INTERACTION_GAPS §10: a click on a row copies it, a right-click opens its menu
                            TapHandler { onTapped: { win.cur = row.index; win.copyEntry(row.modelData); } }
                            TapHandler { acceptedButtons: Qt.RightButton
                                onTapped: { win.cur = row.index; win.openEntryMenu(row.modelData); } }
                            // the keyboard's row
                            Rectangle {
                                anchors.fill: parent; z: 9; radius: Theme.r1; color: "transparent"
                                visible: win.cur === row.index && clipList.activeFocus
                                border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                            }
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: win.status
                    color: win.delArmed !== "" ? Theme.danger : Theme.textDim   // the Delete key's question
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    elide: Text.ElideRight
                }
                SetButton {
                    text: qsTr("Refresh")
                    glyph: ""
                    onClicked: win.refresh()
                }
                SetButton {
                    visible: win.historyCount > 0
                    text: qsTr("Clear history")
                    glyph: ""
                    danger: true
                    confirmText: qsTr("Wipe clipboard history")
                    onClicked: win.run(["wipe"], qsTr("History wiped."))
                }
            }
        }
    }
}
