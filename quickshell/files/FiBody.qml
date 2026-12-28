import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ══════════════════════════════════════════════════════════════════
// THE WINDOW BODY
// ══════════════════════════════════════════════════════════════════
Item {
    id: body
    required property var win
    property alias paneRow: stPanes.paneRow
    property alias pickAcceptBtn: stPickBar.pickAcceptBtn
    property alias pickNameField: stPickName.pickNameField
    readonly property real workX: work.x            // where the pane begins: the foot strip lines its badges up with it
    anchors.fill: parent
    focus: true

    // ── the keyboard's way round the window (T-0082) ──
    // The places in the rail, the buttons of the toolbar and the folders of the path are stops with a ring of their own; so are
    // the kinds on the stage and the cards under a short list (T-0218). Each says which part it is of (`tabPart`), whether Tab
    // lands on it (`tabHome`: the place shown, the view that is on, the folder shown) and what Enter does (`press()`). Tab goes
    // from part to part in one step, the arrows walk inside a part, and
    // Esc, or the arrow toward the folder, gives the keyboard back to the folder. Everything else (the filter, the foot's
    // buttons, the window's own) keeps Qt's order.
    readonly property Item kb: body.Window.activeFocusItem
    function partOf(it) { return it && it.tabPart ? String(it.tabPart) : ""; }
    function inBody(it) { while (it && it !== body) it = it.parent; return it === body; }
    function tabTo(fwd) {
        var at = body.kb, part = body.partOf(at), why = fwd ? Qt.TabFocusReason : Qt.BacktabFocusReason, n = 0;
        if (!at) return false;
        // Shift+Tab from the folder: what stands right above it, the filter
        var it = at === body && !fwd && body.win.ap ? body.win.ap.folderView : at;
        do it = it.nextItemInFocusChain(fwd); while (it && it !== at && part.length && body.partOf(it) === part && ++n < 400);
        if (!it) return false;
        if (!fwd && at !== body && !body.inBody(it)) { body.forceActiveFocus(why); return true; }      // back off the first part: the folder
        // into a part: the stop it is at home on, else the first one reached
        var to = it, p = body.partOf(it);
        for (var x = it; p.length && x && body.partOf(x) === p && ++n < 400; x = x.nextItemInFocusChain(fwd)) {
            if (x.tabHome === true) { to = x; break; }
            if (x.nextItemInFocusChain(fwd) === it) break;
        }
        to.forceActiveFocus(why);
        return true;
    }
    // a key while the ring is on one of those stops; true = it was for the stop
    function partKey(ev, at, part) {
        // Delete ends here, plain or with Shift, Ctrl or Alt: the ring is on a place or a button, never on the files chosen in the
        // folder. So it is asked first; every other key with a modifier is a shortcut of the window.
        if (ev.key === Qt.Key_Delete) return true;
        if (ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.ShiftModifier)) return false;
        // the rail is a column; the cards under a short list (T-0218) are walked with all four arrows, in the order they are read
        var side = part === "places", cards = part === "here", step = 0;
        switch (ev.key) {
        case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: at.press(); return true;
        case Qt.Key_Menu: if (at.menu) at.menu(Theme.s8, at.height); return true;
        case Qt.Key_Escape: body.forceActiveFocus(); return true;
        case Qt.Key_Up: if (!side && !cards) return true; step = -1; break;
        case Qt.Key_Down: if (!side && !cards) { body.forceActiveFocus(); return true; } step = 1; break;
        case Qt.Key_Left: if (side) return true; step = -1; break;
        case Qt.Key_Right: if (side) { body.forceActiveFocus(); return true; } step = 1; break;
        default: return false;
        }
        var it = at.nextItemInFocusChain(step > 0);
        if (body.partOf(it) === part) it.forceActiveFocus(step > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
        return true;
    }
    Keys.onPressed: function (event) {
        var at = body.kb, part = body.partOf(at);
        if (part.length && body.partKey(event, at, part)) { event.accepted = true; return; }
        if (win.handleKey(event)) {
            event.accepted = true;
            if (part.length && body.kb === at) body.forceActiveFocus();      // the folder did it, so the keyboard is there again
            return;
        }
        if ((event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) && !body.win.sheet.length)
            event.accepted = body.tabTo(event.key === Qt.Key_Tab && !(event.modifiers & Qt.ShiftModifier));
    }
    // the thing that had the keyboard is gone (Back switched itself off, a folder of the path was opened): the folder has it
    // (Qt leaves the keyboard on nothing, or on a scope the body itself stands in)
    readonly property bool lost: !body.kb || (body.kb !== body && !body.inBody(body.kb) && body.around(body.kb))
    function around(it) { for (var p = body.parent; p; p = p.parent) if (p === it) return true; return false; }
    onLostChanged: if (body.lost) Qt.callLater(body.keep)
    function keep() { if (body.lost && body.win.open && !body.win.sheet.length) body.forceActiveFocus(); }

    // T-0317: the sky behind the window's corner shows down to the panes and not under the tabs or the toolbar's tiles
    readonly property real skyFloor: work.y + stPanes.y
    readonly property var skyCovers: [rail, tabStrip, toolbar.leadGroup, toolbar.tailGroup]
    readonly property string skyKey: [tabStrip.visible, toolbar.y, toolbar.width, toolbar.leadGroup ? toolbar.leadGroup.width : 0,
                                      toolbar.tailGroup ? toolbar.tailGroup.width : 0, stPanes.y, rail.width].join("/")

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s5

        // >> Rail: files/FiRail.qml
        FiRail { id: rail; win: body.win; body: body }

        // ── the working area ─────────────────────────────────────
        ColumnLayout {
            id: work
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s3

            // >> TabStrip: files/FiTabStrip.qml
            FiTabStrip { id: tabStrip; win: body.win; body: body }

            // >> Toolbar: files/FiToolbar.qml
            FiToolbar { id: toolbar; win: body.win }

            // >> Panes: files/FiPanes.qml
            FiPanes { id: stPanes; win: body.win; body: body }

            // >> Progress: files/FiProgress.qml
            FiProgress { id: stProgress; win: body.win }

            // >> StatusLine: files/FiStatusLine.qml
            FiStatusLine { id: stStatus; win: body.win }
            // >> PickName: files/FiPickName.qml
            FiPickName { id: stPickName; win: body.win; pickAcceptBtn: stPickBar.pickAcceptBtn }
            // >> PickBar: files/FiPickBar.qml
            FiPickBar { id: stPickBar; win: body.win }
        }
    }
}
