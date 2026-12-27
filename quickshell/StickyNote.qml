// Nyxus Suxyn — a sticky note on the desktop (owner 2026-12-01).
//
// "Drag a note off the widget onto the screen like a real sticky note — it stays where I drop it."
// One of these windows per note that was peeled off the Sticky pad (Widgets.qml makes them, `Variants` over
// the names in ~/.local/state/nyxus/sticky-desk.json). It is the SAME note the pad had: its lines live in
// sticky.txt (StickyModel), so the calendar's due marks, the Notes app and a text editor all still see it.
// This window only draws it and edits it in place:
//
//   · the top strip carries it (drag to move; let go over the widget column and it is back on the pad)
//   · the corner pulls it larger or smaller; place, size and colour are remembered across restarts
//   · every line: tick its box, double-click to edit, right-click for the line's menu
//   · the next free line is where you write; Enter adds it. Save / Ctrl+S writes the file NOW and says so;
//     words still in the line when you click away are kept as a line, never dropped
//   · the x puts it back on the pad (nothing is deleted); the menu has colour, rename, copy, delete
//
// Bottom layer, like the widget cards: windows always cover it, only the wallpaper is behind it. It takes
// the keyboard only while the pointer is on it or a line has the caret.
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick

PanelWindow {
    id: nw

    required property string modelData          // the note's name (a `## Name` page of sticky.txt)
    property var host: null

    readonly property string name: nw.modelData
    readonly property var ent: nw.host ? nw.host.deskEntry(nw.name) : null
    readonly property int page: nw.host ? nw.host.deskPage(nw.name) : -1
    readonly property var rows: (nw.host && nw.page >= 0) ? nw.host.rowsFor(nw.page) : []
    readonly property string paper: nw.ent ? String(nw.ent.color) : "glass"
    readonly property color tint: nw.host ? nw.host.paperColor(nw.paper) : "transparent"
    readonly property bool tinted: nw.paper !== "glass"
    // floats above windows (the note's own choice; off = on the desktop, under them, like the widget cards)
    readonly property bool onTop: nw.ent ? nw.ent.top === true : false
    // the note's text: small / medium / large (the row follows it)
    readonly property string textSize: nw.ent ? String(nw.ent.size || "m") : "m"
    readonly property int fontPx: nw.textSize === "s" ? Theme.tBody - 2 : (nw.textSize === "l" ? Theme.tBody + 4 : Theme.tBody)

    // being carried (the ghost shows where it will land) / being pulled larger or smaller
    property bool carrying: false
    property bool sizing: false
    property int liveW: 0
    property int liveH: 0

    // editing in place
    property int editIdx: -1
    property string editWas: ""
    property bool renaming: false
    readonly property bool editing: addField.activeFocus || lineEdit.activeFocus || nameField.activeFocus
    // words that are on screen and not in the file yet
    readonly property bool dirty: addField.text.trim() !== "" || (nw.editIdx >= 0 && lineEdit.text.trim() !== nw.editWas)
                                  || (nw.host ? nw.host.noteSavePending : false)

    screen: nw.host ? nw.host.deskScreen : null
    // Q-010f: a note is mapped again after an unplug closes it (see SurfaceKeeper.qml)
    SurfaceKeeper { id: noteKeep; window: nw }
    visible: noteKeep.gen >= 0 && !!nw.host && nw.host.deskShown && nw.ent !== null && nw.page >= 0
    anchors { top: true; left: true }
    margins { left: nw.ent ? nw.ent.x : 0; top: nw.ent ? nw.ent.y : 0 }
    implicitWidth: nw.sizing ? nw.liveW : (nw.ent ? nw.ent.w : 280)
    implicitHeight: nw.sizing ? nw.liveH : (nw.ent ? nw.ent.h : 300)
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: nw.onTop ? WlrLayer.Top : WlrLayer.Bottom
    // matches the compositor's `^(nyxus-widget-.*)` layer rule, like the widget column
    WlrLayershell.namespace: "nyxus-widget-note"
    WlrLayershell.keyboardFocus: (nw.editing || hov.hovered) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    HyprlandFocusGrab { windows: [nw]; active: nw.editing }

    readonly property int headH: 34
    readonly property int footH: 28
    readonly property int rowH: nw.textSize === "s" ? 26 : (nw.textSize === "l" ? 38 : 30)
    readonly property int pad: Theme.s5

    function call(fn, a, b, c) { if (nw.host && typeof nw.host[fn] === "function") return nw.host[fn](a, b, c); return undefined; }

    // ── carrying it ──────────────────────────────────────────────────────────────────────────────────
    // A press on the note that is not a box, a key or a line with the caret in it, MOVED past the drag
    // threshold, carries the note (the strip, a line, bare paper: all the same); let go and it sits there, or
    // over the widget column and it is back on the pad. A press let go without moving is a click.
    // Coordinates are the note's own (its top-left is fixed on the screen while it is carried: the ghost moves).
    property real carryPX: 0
    property real carryPY: 0
    function carrySpot(x, y) { return { x: nw.ent.x + x - nw.carryPX, y: nw.ent.y + y - nw.carryPY }; }
    function carryPress(x, y) { nw.carryPX = x; nw.carryPY = y; }
    function carryMove(x, y) {
        if (!nw.ent) return false;
        if (!nw.carrying) {
            var dx = x - nw.carryPX, dy = y - nw.carryPY;
            if (Math.sqrt(dx * dx + dy * dy) < Qt.styleHints.startDragDistance) return false;
            nw.carrying = true;
        }
        var s = nw.carrySpot(x, y);
        nw.host.ghostHome = nw.host.overColumn(s.x + nw.carryPX, s.y + nw.carryPY);
        nw.host.ghostShow(nw.name, nw.paper, s.x, s.y, nw.ent.w, nw.ent.h);
        return true;
    }
    function carryRelease(x, y) {
        if (!nw.carrying) return false;
        nw.carrying = false;
        var s = nw.carrySpot(x, y), home = nw.host.overColumn(s.x + nw.carryPX, s.y + nw.carryPY);
        nw.host.ghostHide();
        if (home) nw.call("notePutBack", nw.name);
        else nw.call("deskSet", nw.name, { x: s.x, y: s.y });
        return true;
    }
    function carryCancel() { if (nw.carrying) { nw.carrying = false; nw.host.ghostHide(); } }
    // where the caret is (for checks): "", "add", "line:<text> @pos", "name"
    function caretWhere() {
        if (lineEdit.activeFocus && nw.editIdx >= 0) return "line:" + lineEdit.text + " @" + lineEdit.cursorPosition;
        if (addField.activeFocus) return "add";
        if (nameField.activeFocus) return "name";
        return "";
    }
    // the free line only takes the pointer while it has the caret (a drag that starts on it carries the note)
    property bool addLive: false
    function focusAdd() { nw.addLive = true; addField.forceActiveFocus(); }

    // ── saving ───────────────────────────────────────────────────────────────────────────────────────
    function commitDraft() {
        var t = addField.text.trim();
        if (t !== "") { nw.call("noteAddTo", nw.page, t); addField.text = ""; }
    }
    function save() {
        nw.endEdit(true);
        nw.commitDraft();
        nw.call("noteSaveNow");
    }
    // ── editing a line / the name ────────────────────────────────────────────────────────────────────
    function rowAt(idx) { for (var k = 0; k < nw.rows.length; k++) if (nw.rows[k].idx === idx) return k; return -1; }
    // caret: true = the caret at the end (a click on the line), else the whole line selected
    function startEdit(idx, caret) {
        nw.endRename(false);
        if (nw.rowAt(idx) < 0) return;
        nw.editWas = String(nw.call("noteEditText", idx));
        nw.editIdx = idx;
        lineEdit.text = nw.editWas;
        lineEdit.forceActiveFocus();
        if (caret === true) { lineEdit.deselect(); lineEdit.cursorPosition = lineEdit.text.length; }
        else lineEdit.selectAll();
    }
    function endEdit(commit) {
        var idx = nw.editIdx;
        if (idx < 0) return;
        nw.editIdx = -1;
        var t = lineEdit.text.trim();
        if (commit && t !== "" && t !== nw.editWas) nw.call("noteEdit", idx, t);
        lineEdit.focus = false;
    }
    // the keyboard walks the note: from the line being edited (or the free line) to the one after / before
    // The caret moves from field to field DIRECTLY, never through "no field": the window only has the keyboard
    // while a field has the caret, so a gap would hand the keyboard back to the desktop mid-walk.
    function stepLine(d) {
        var k = nw.editIdx >= 0 ? nw.rowAt(nw.editIdx) : nw.rows.length, to = Math.max(0, k + d);
        if (to >= nw.rows.length) { nw.focusAdd(); return; }                    // the edit is kept as the caret leaves it
        var target = nw.rows[to].idx;                // its place in the file: an edit does not move it
        if (nw.editIdx >= 0) {
            var idx = nw.editIdx, t = lineEdit.text.trim();
            nw.editIdx = -1;
            if (t !== "" && t !== nw.editWas) nw.call("noteEdit", idx, t);
        }
        nw.startEdit(target);
        flick.reveal(Math.max(0, nw.rowAt(target)) * nw.rowH);
    }
    // keys every field of the note answers: Ctrl+S saves now; Ctrl+Enter ticks the line being edited
    function fieldKey(ev) {
        var ctrl = (ev.modifiers & Qt.ControlModifier) !== 0;
        if (ctrl && ev.key === Qt.Key_S) { nw.save(); ev.accepted = true; }
        else if (ctrl && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && nw.editIdx >= 0) {
            var idx = nw.editIdx;
            nw.endEdit(true);
            nw.call("noteToggle", idx);
            ev.accepted = true;
        }
    }
    function startRename() {
        nw.endEdit(true);
        nw.renaming = true;
        nameField.text = nw.name;
        nameField.forceActiveFocus();
        nameField.selectAll();
    }
    function endRename(commit) {
        if (!nw.renaming) return;
        nw.renaming = false;
        var t = nameField.text.trim();
        nameField.focus = false;
        if (commit && t !== "" && t !== nw.name) nw.call("noteRename", nw.page, t);   // the window follows the new name
    }

    // ── menus ────────────────────────────────────────────────────────────────────────────────────────
    function colourRows() {
        var out = [], ids = nw.host ? nw.host.paperOffered : [];
        for (var i = 0; i < ids.length; i++) (function (id) {
            out.push({ label: String(nw.host.paperNames[id] || id), check: nw.host.paperOf(nw.paper) === id,
                       action: function () { nw.call("deskSet", nw.name, { color: id }); } });
        })(ids[i]);
        return out;
    }
    function noteMenu() {
        var e = [];
        e.push({ label: qsTr("Save now"), icon: "disk", hint: "Ctrl+S", action: function () { nw.save(); } });
        e.push({ label: qsTr("Colour"), icon: "brush", items: nw.colourRows() });
        e.push({ label: qsTr("Text size"), icon: "type", items: [
            { label: qsTr("Small"), check: nw.textSize === "s", action: function () { nw.call("deskSet", nw.name, { size: "s" }); } },
            { label: qsTr("Medium"), check: nw.textSize === "m", action: function () { nw.call("deskSet", nw.name, { size: "m" }); } },
            { label: qsTr("Large"), check: nw.textSize === "l", action: function () { nw.call("deskSet", nw.name, { size: "l" }); } } ] });
        e.push({ label: qsTr("Float on top of windows"), icon: "layers", check: nw.onTop,
                 action: function () { nw.call("deskSet", nw.name, { top: !nw.onTop }); } });
        e.push({ label: qsTr("Rename note"), icon: "pen", action: function () { nw.startRename(); } });
        e.push({ label: qsTr("Copy note"), icon: "clip", enabled: nw.rows.length > 0,
                 action: function () { nw.call("copyText", String(nw.call("noteTextOf", nw.page))); } });
        e.push({ label: qsTr("New note beside this one"), icon: "plus",
                 action: function () { nw.call("noteNewOnDesk", nw.ent.x + 28, nw.ent.y + 36); } });
        e.push({ separator: true });
        e.push({ label: qsTr("Put back on the pad"), icon: "widget", action: function () { nw.call("notePutBack", nw.name); } });
        e.push({ label: qsTr("Open Notes"), icon: "note", action: function () { nw.call("openApp", "sticky"); } });
        e.push({ separator: true });
        // deletes the note and its lines (Undo is offered on the pad for a few seconds): asks first
        e.push({ label: qsTr("Delete note"), icon: "trash", danger: true, action: function () { nw.call("noteDelete", nw.page); } });
        return e;
    }
    function lineMenu(r) {
        var e = [], others = [], pg = nw.host ? nw.host.notePages : [];
        e.push({ label: qsTr("Edit"), icon: "pen", action: function () { nw.startEdit(r.idx); } });
        if (!r.head) {
            e.push({ label: r.done ? qsTr("Mark not done") : qsTr("Mark done"), icon: "check", action: function () { nw.call("noteToggle", r.idx); } });
            e.push({ label: r.pin ? qsTr("Unpin") : qsTr("Pin to top"), icon: "star", action: function () { nw.call("notePin", r.idx); } });
            if (!r.done) e.push({ label: qsTr("Due day"), icon: "cal", items: [
                { label: qsTr("Today"), action: function () { nw.call("noteDueTo", r.idx, "today"); } },
                { label: qsTr("Tomorrow"), action: function () { nw.call("noteDueTo", r.idx, "tomorrow"); } },
                { label: qsTr("In a week"), action: function () { nw.call("noteDueTo", r.idx, "week"); } },
                { label: qsTr("No due day"), action: function () { nw.call("noteDueTo", r.idx, ""); } } ] });
            e.push({ label: r.task ? qsTr("Make it a plain note") : qsTr("Make it a to-do"), icon: r.task ? "note" : "task",
                     action: function () { nw.call("noteTask", r.idx, !r.task); } });
            if (r.canUp) e.push({ label: qsTr("Move up"), icon: "up", action: function () { nw.call("noteShift", r.idx, -1); } });
            if (r.canDown) e.push({ label: qsTr("Move down"), icon: "down", action: function () { nw.call("noteShift", r.idx, 1); } });
            for (var p = 0; p < pg.length; p++) if (p !== nw.page) (function (q) {
                others.push({ label: String(pg[q].name), action: function () { nw.call("noteMoveTo", r.idx, q); } });
            })(p);
            if (others.length > 0) e.push({ label: qsTr("Move to note"), icon: "folder", items: others });
        }
        e.push({ separator: true });
        e.push({ label: r.head ? qsTr("Delete heading") : qsTr("Delete line"), icon: "trash", danger: true,
                 action: function () { nw.call("noteRemove", r.idx); } });
        return e;
    }
    function openMenu(rows, title) { Menu.openAtPointer(rows, nw.screen, title, nw.ent ? nw.ent.x + 40 : 0, nw.ent ? nw.ent.y + 40 : 0); }

    Item {
        id: body
        anchors.fill: parent
        opacity: nw.carrying ? 0.30 : 1
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

        HoverHandler { id: hov }

        // the paper: the widget cards' own glass, a wash of the note's colour, a stronger strip at the top
        // (floating over windows it gets the floating surfaces' floor, so what is under it does not read through)
        WidgetColumn.Glass { anchors.fill: parent; hovered: nw.carrying || nw.sizing; floorOn: nw.onTop; floorAlpha: Theme.floorAlpha }
        Rectangle {
            visible: nw.tinted
            anchors.fill: parent; radius: Theme.r2
            color: Theme.soften(nw.tint, 0.13)
        }
        Item {
            visible: nw.tinted
            x: 0; y: 0; width: parent.width; height: nw.headH
            clip: true
            Rectangle { x: 0; y: 0; width: parent.width; height: nw.headH + Theme.r2; radius: Theme.r2; color: Theme.soften(nw.tint, 0.30) }
        }
        Rectangle { x: nw.pad; y: nw.headH - Theme.hair; width: parent.width - 2 * nw.pad; height: Theme.hair
            color: nw.tinted ? Theme.soften(nw.tint, 0.55) : Theme.soften(Theme.washInk, 0.12) }

        // right-click on the paper: the note's menu
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: nw.openMenu(nw.noteMenu(), nw.name)
        }

        // ── the strip: carry it; its name; colour, menu, back on the pad ─────────────────────────────
        MouseArea {
            id: carry
            x: 0; y: 0; width: parent.width; height: nw.headH
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            cursorShape: nw.carrying ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            onPressed: function (m) { nw.carryPress(m.x, m.y); }
            onPositionChanged: function (m) {
                if (!(m.buttons & Qt.LeftButton)) return;
                if (!nw.carrying) nw.endEdit(true);
                nw.carryMove(m.x, m.y);
            }
            onReleased: function (m) { nw.carryRelease(m.x, m.y); }
            onCanceled: nw.carryCancel()
            onClicked: function (m) { if (m.button === Qt.RightButton) nw.openMenu(nw.noteMenu(), nw.name); }
            onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) nw.startRename(); }
        }
        WidgetColumn.T {
            visible: !nw.renaming
            x: nw.pad; y: 0; height: nw.headH
            width: parent.width - nw.pad - keys.width - Theme.s2
            text: nw.name; elide: Text.ElideRight
            font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
            lineHeight: nw.headH
        }
        TextInput {
            id: nameField
            visible: nw.renaming
            x: nw.pad; y: 0; height: nw.headH
            width: parent.width - nw.pad - keys.width - Theme.s2
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
            renderType: Theme.textCrisp; selectByMouse: true; maximumLength: 24; clip: true
            selectionColor: Theme.soften(Theme.accFill, 0.45)
            onAccepted: nw.endRename(true)
            Keys.onEscapePressed: nw.endRename(false)
            Keys.onPressed: function (ev) { nw.fieldKey(ev); }
            onActiveFocusChanged: if (!activeFocus && nw.renaming) nw.endRename(true)
        }
        Row {
            id: keys
            z: 2                          // the keys' tooltips over the lines
            anchors { right: parent.right; rightMargin: Theme.s2 }
            y: Math.round((nw.headH - 24) / 2)
            spacing: 0
            // the colour: a dot of the paper; press for the colours
            Item {
                width: 24; height: 24
                HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: dotArea.containsMouse; pressed: dotArea.pressed }
                Rectangle {
                    anchors.centerIn: parent; width: 12; height: 12; radius: 6
                    color: nw.tinted ? nw.tint : "transparent"
                    border.width: Theme.hair; border.color: nw.tinted ? Theme.soften(Theme.swText, 0.55) : Theme.swBody
                }
                MouseArea { id: dotArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: nw.openMenu(nw.colourRows(), qsTr("Colour")) }
            }
            WidgetColumn.IconKey { name: "more"; tip: qsTr("Note menu"); onTapped: nw.openMenu(nw.noteMenu(), nw.name) }
            WidgetColumn.IconKey { name: "x"; tip: qsTr("Put back on the pad"); onTapped: nw.call("notePutBack", nw.name) }
        }

        // ── the lines ────────────────────────────────────────────────────────────────────────────────
        Flickable {
            id: flick
            x: 0; y: nw.headH + Theme.s2
            width: parent.width
            height: parent.height - nw.headH - Theme.s2 - nw.footH
            clip: true
            contentWidth: width
            contentHeight: (nw.rows.length + 1) * nw.rowH + Theme.s2
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            interactive: contentHeight > height
            function reveal(y0) {
                if (y0 < flick.contentY) flick.contentY = Math.max(0, y0);
                else if (y0 + nw.rowH > flick.contentY + flick.height) flick.contentY = Math.min(flick.contentHeight - flick.height, y0 + nw.rowH - flick.height);
            }
            // bare paper: a drag carries the note; a click puts the caret in the next free line
            MouseArea {
                id: paper
                width: flick.width; height: Math.max(flick.height, flick.contentHeight)
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: nw.carrying ? Qt.ClosedHandCursor : Qt.IBeamCursor
                preventStealing: true
                property bool moved: false
                function at(m) { return paper.mapToItem(body, m.x, m.y); }
                onPressed: function (m) { var q = paper.at(m); paper.moved = false; nw.carryPress(q.x, q.y); }
                onPositionChanged: function (m) {
                    if (!(m.buttons & Qt.LeftButton)) return;
                    var q = paper.at(m);
                    if (nw.carryMove(q.x, q.y)) paper.moved = true;
                }
                onReleased: function (m) { var q = paper.at(m); nw.carryRelease(q.x, q.y); }
                onCanceled: nw.carryCancel()
                onClicked: function (m) {
                    if (paper.moved) return;
                    if (m.button === Qt.RightButton) nw.openMenu(nw.noteMenu(), nw.name); else nw.focusAdd();
                }
            }
            Repeater {
                model: nw.rows
                delegate: Item {
                    id: nr
                    required property var modelData
                    required property int index
                    readonly property bool head: nr.modelData.head === true
                    readonly property bool hot: nrHov.hovered
                    readonly property bool editing: nw.editIdx === nr.modelData.idx
                    x: nw.pad; y: nr.index * nw.rowH
                    z: nr.hot ? 1 : 0             // its tooltips over the line below
                    width: flick.width - 2 * nw.pad; height: nw.rowH
                    HoverHandler { id: nrHov }
                    Rectangle { x: 0; y: nr.height - Theme.hair; width: nr.width; height: Theme.hair
                        color: nw.tinted ? Theme.soften(nw.tint, 0.22) : Theme.soften(Theme.washInk, 0.08) }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: nw.carrying ? Qt.ClosedHandCursor : Qt.IBeamCursor
                        preventStealing: true
                        property bool moved: false
                        function at(m) { return rowArea.mapToItem(body, m.x, m.y); }
                        onPressed: function (m) { var q = rowArea.at(m); rowArea.moved = false; nw.carryPress(q.x, q.y); }
                        onPositionChanged: function (m) {
                            if (!(m.buttons & Qt.LeftButton)) return;
                            var q = rowArea.at(m);
                            if (nw.carryMove(q.x, q.y)) rowArea.moved = true;
                        }
                        onReleased: function (m) { var q = rowArea.at(m); nw.carryRelease(q.x, q.y); }
                        onCanceled: nw.carryCancel()
                        onClicked: function (m) {
                            if (rowArea.moved) return;
                            if (m.button === Qt.RightButton) nw.openMenu(nw.lineMenu(nr.modelData), nr.head ? qsTr("Heading") : qsTr("Line"));
                            else nw.startEdit(nr.modelData.idx, true);          // the caret goes into this line
                        }
                        onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) nw.startEdit(nr.modelData.idx, false); }
                    }
                    // the box (a thing to do); a plain note gets a quiet dot; a heading neither
                    RoseFace {
                        small: true; roseRadius: 4; spillA: 0.6; on: nr.modelData.done === true; hot: boxArea.containsMouse; pressed: boxArea.pressed
                        visible: !nr.head && nr.modelData.task === true
                        x: 0; y: Math.round((nr.height - 16) / 2)
                        width: 16; height: 16; radius: Theme.s2; antialiasing: true
                        color: nr.modelData.done ? Theme.soften(nw.tinted ? nw.tint : Theme.accInk, 0.55) : (boxArea.containsMouse ? Theme.soften(Theme.washInk, 0.10) : "transparent")
                        border.width: Theme.hair
                        border.color: nr.modelData.done ? Theme.seamInk : Theme.soften(Theme.swText, boxArea.containsMouse ? 0.60 : 0.35)
                        NyxIcon { visible: nr.modelData.done === true; anchors.centerIn: parent; name: "check"; size: 12; color: Theme.swText }
                        MouseArea { id: boxArea; anchors.fill: parent; anchors.margins: -Theme.s2; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor
                            onClicked: nw.call("noteToggle", nr.modelData.idx) }
                        KitTip { mx: Theme.mx; hovered: boxArea.containsMouse; text: nr.modelData.done ? qsTr("Mark not done") : qsTr("Mark done") }
                    }
                    Rectangle { visible: !nr.head && nr.modelData.task !== true; x: 6; y: Math.round(nr.height / 2) - 2; width: 4; height: 4; radius: 2; color: Theme.swLabel }
                    WidgetColumn.T {
                        visible: !nr.editing
                        x: nr.head ? 0 : 16 + Theme.s4
                        y: 0; height: nr.height; lineHeight: nr.height
                        width: nr.width - x - (nr.hot ? acts.width + Theme.s2 : tail.width + (tail.width > 0 ? Theme.s2 : 0))
                        text: nr.modelData.text
                        color: nr.head ? Theme.swBody : (nr.modelData.done ? Theme.swLabel : Theme.swText)
                        font.strikeout: !nr.head && nr.modelData.done === true
                        font.pixelSize: nr.head ? Math.max(Theme.tLabel, nw.fontPx - 2) : nw.fontPx
                        font.weight: nr.head ? Font.DemiBold : Font.Normal
                        font.capitalization: nr.head ? Font.AllUppercase : Font.MixedCase
                        font.letterSpacing: nr.head ? Theme.trackMicro : 0
                        elide: Text.ElideRight
                    }
                    Row {
                        id: tail
                        visible: !nr.hot && !nr.editing
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s2
                        WidgetColumn.T { visible: nr.head && nr.modelData.secTotal > 0; text: nr.modelData.secDone + "/" + nr.modelData.secTotal; mono: true
                            font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel; color: Theme.swBody }
                        WidgetColumn.T { visible: !nr.head && nr.modelData.due !== "" && !nr.modelData.done; text: nr.modelData.due; mono: true
                            font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel
                            color: nr.modelData.dueHot ? (Theme.rose ? Theme.weaveGlow : Theme.lookHot) : Theme.swBody }
                        NyxIcon { visible: !nr.head && nr.modelData.pin === true; name: "star"; size: 16; color: Theme.rose ? Theme.weaveGlow : Theme.lookHot }
                    }
                    // pointing at a line shows what you can do to it
                    Row {
                        id: acts
                        visible: nr.hot && !nr.editing
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 0
                        WidgetColumn.IconKey { visible: !nr.head && !nr.modelData.done; name: "cal"; tip: qsTr("Due day"); on: nr.modelData.due !== ""; onTapped: nw.call("noteDue", nr.modelData.idx) }
                        WidgetColumn.IconKey { visible: !nr.head; name: "star"; tip: nr.modelData.pin === true ? qsTr("Unpin") : qsTr("Pin"); on: nr.modelData.pin === true; onTapped: nw.call("notePin", nr.modelData.idx) }
                        WidgetColumn.IconKey { name: "pen"; tip: qsTr("Edit"); onTapped: nw.startEdit(nr.modelData.idx) }
                    }
                }
            }
            // the line being edited, over its row
            TextInput {
                id: lineEdit
                readonly property int k: nw.rowAt(nw.editIdx)
                readonly property bool head: k >= 0 && nw.rows[k].head === true
                visible: nw.editIdx >= 0 && k >= 0
                x: nw.pad + (lineEdit.head ? 0 : 16 + Theme.s4)
                y: Math.max(0, lineEdit.k) * nw.rowH
                width: flick.width - x - nw.pad
                height: nw.rowH
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.swText; font.family: Theme.fUi; font.pixelSize: nw.fontPx
                renderType: Theme.textCrisp; selectByMouse: true; clip: true
                selectionColor: Theme.soften(Theme.accFill, 0.45)
                // Enter keeps the edit and goes to the next free line (a new line); Tab / Down the next line,
                // Shift+Tab / Up the one before; Escape leaves the line as it was
                onAccepted: nw.focusAdd()                      // (the caret leaving the line keeps the edit)
                Keys.onEscapePressed: nw.endEdit(false)
                Keys.onTabPressed: function (ev) { nw.stepLine(1); ev.accepted = true; }
                Keys.onBacktabPressed: function (ev) { nw.stepLine(-1); ev.accepted = true; }
                Keys.onDownPressed: function (ev) { nw.stepLine(1); ev.accepted = true; }
                Keys.onUpPressed: function (ev) { nw.stepLine(-1); ev.accepted = true; }
                Keys.onPressed: function (ev) { nw.fieldKey(ev); }
                onActiveFocusChanged: if (!activeFocus && nw.editIdx >= 0) nw.endEdit(true)      // click away: the edit is kept
            }
            // the next free line: click and write; Enter adds it
            TextInput {
                id: addField
                x: nw.pad
                y: nw.rows.length * nw.rowH
                width: flick.width - 2 * nw.pad
                height: nw.rowH
                verticalAlignment: TextInput.AlignVCenter
                color: Theme.swText; font.family: Theme.fUi; font.pixelSize: nw.fontPx
                renderType: Theme.textCrisp; selectByMouse: true; activeFocusOnPress: true
                enabled: nw.addLive
                clip: addField.text.length > 0
                selectionColor: Theme.soften(Theme.accFill, 0.45)
                onAccepted: { nw.commitDraft(); flick.reveal(addField.y); }
                Keys.onEscapePressed: { addField.text = ""; addField.focus = false; }
                // Shift+Tab / Up from the free line: the last line of the note (Tab stays here: it is the last stop)
                Keys.onTabPressed: function (ev) { ev.accepted = true; }
                Keys.onBacktabPressed: function (ev) { nw.stepLine(-1); ev.accepted = true; }
                Keys.onUpPressed: function (ev) { nw.stepLine(-1); ev.accepted = true; }
                Keys.onPressed: function (ev) { nw.fieldKey(ev); }
                // click away with words still in the line: they are kept as a line (never dropped)
                onActiveFocusChanged: { if (activeFocus) flick.reveal(addField.y); else { nw.commitDraft(); nw.addLive = false; } }
                HoverHandler { cursorShape: Qt.IBeamCursor }
                WidgetColumn.T {
                    x: 0; y: 0; width: parent.width; height: parent.height; lineHeight: parent.height
                    visible: addField.text.length === 0
                    text: addField.activeFocus ? qsTr("Type, Enter.  @fri a day,  ! pins,  # heading")
                                               : (nw.rows.length === 0 ? qsTr("Click to write") : qsTr("Add a line"))
                    color: Theme.swLabel
                    font.pixelSize: addField.activeFocus ? Theme.tCaption : nw.fontPx
                    elide: Text.ElideRight
                }
            }
        }

        // ── the foot: saved or not, Save, and the corner that sizes it ───────────────────────────────
        Row {
            x: nw.pad; y: parent.height - nw.footH
            height: nw.footH; spacing: Theme.s2
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: nw.dirty ? Theme.weaveGlow : Theme.okMi
            }
            WidgetColumn.T {
                height: nw.footH; lineHeight: nw.footH
                text: nw.dirty ? qsTr("Not saved yet")
                      : (nw.host && nw.host.noteSavedAt !== "" ? qsTr("Saved %1").arg(nw.host.noteSavedAt) : qsTr("Saved"))
                color: nw.dirty ? Theme.weaveGlow : Theme.swLabel
                font.pixelSize: Theme.tCaption
            }
        }
        WidgetColumn.Link {
            anchors { right: parent.right; rightMargin: nw.pad + 18 }
            y: parent.height - nw.footH; height: nw.footH; lineHeight: nw.footH
            text: qsTr("Save")
            font.weight: nw.dirty ? Font.DemiBold : Font.Normal
            onTapped: nw.save()
        }
        // the corner: three short strokes; drag to size the note
        Item {
            id: grip
            anchors { right: parent.right; bottom: parent.bottom }
            width: 22; height: 22
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    x: 8 + index * 4; y: 16 - index * 0
                    width: 2; height: 2; radius: 1
                    color: Theme.soften(Theme.swText, gripArea.containsMouse || nw.sizing ? 0.75 : 0.35)
                }
            }
            Rectangle { x: 12; y: 12; width: 2; height: 2; radius: 1; color: Theme.soften(Theme.swText, gripArea.containsMouse || nw.sizing ? 0.75 : 0.35) }
            Rectangle { x: 16; y: 12; width: 2; height: 2; radius: 1; color: Theme.soften(Theme.swText, gripArea.containsMouse || nw.sizing ? 0.75 : 0.35) }
            Rectangle { x: 16; y: 8; width: 2; height: 2; radius: 1; color: Theme.soften(Theme.swText, gripArea.containsMouse || nw.sizing ? 0.75 : 0.35) }
            MouseArea {
                id: gripArea
                anchors.fill: parent; anchors.margins: -4
                hoverEnabled: true
                cursorShape: Qt.SizeFDiagCursor
                property real px: 0
                property real py: 0
                property int w0: 0
                property int h0: 0
                // the window grows under the pointer, so its own coordinates grow with it: measure from the
                // window's fixed top-left corner instead
                function at(m) { return gripArea.mapToItem(body, m.x, m.y); }
                onPressed: function (m) {
                    var p = gripArea.at(m);
                    gripArea.px = p.x; gripArea.py = p.y; gripArea.w0 = nw.ent.w; gripArea.h0 = nw.ent.h;
                    nw.liveW = nw.ent.w; nw.liveH = nw.ent.h;
                    nw.sizing = true;
                }
                onPositionChanged: function (m) {
                    if (!nw.sizing) return;
                    var p = gripArea.at(m);
                    nw.liveW = Math.max(nw.host.deskMinW, Math.min(nw.host.deskMaxW, Math.round(gripArea.w0 + p.x - gripArea.px)));
                    nw.liveH = Math.max(nw.host.deskMinH, Math.min(nw.host.deskMaxH, Math.round(gripArea.h0 + p.y - gripArea.py)));
                }
                onReleased: {
                    if (!nw.sizing) return;
                    nw.call("deskSet", nw.name, { w: nw.liveW, h: nw.liveH });
                    nw.sizing = false;
                }
                onCanceled: nw.sizing = false
            }
        }
    }

    // audit G1 (2026-12-02): Log out / Restart / Shut down — write any pending change NOW, before the
    // session-end flow asks windows to close (SessionEnd.qml, Bus.sessionEnding)
    Connections {
        target: Bus
        function onSessionEnding() { nw.save(); }
    }
}
