// Nyxus Suxyn — a settings TEXT FIELD.
//
// The one-line input the Settings pages kept writing by hand (a Pane, a
// hairline that lights on focus, a TextInput, a placeholder). Lifted out of
// the Keyboard shortcuts search so the Drives format form, the shortcut
// editor and the Store search all draw the same field in both looks: the
// paint is Theme's, so glacier and magma both come for free.
//
//     SetField {
//         placeholder: qsTr("Search…")
//         onEdited: page.query = text
//     }
//
// `text` is two-way: set it to fill the field, read it (or `edited`) to hear
// the user. `accepted` fires on Enter. `invalid` draws the warning seam — for
// a field whose value would be refused, said BEFORE the button is pressed.
// ── REDESIGN BUILD PHASE 2026-11-28 · the face, and the right-click menu ────
// The field's well is now the Start search field's (approved StartCard): a rounded well on the
// card, a hairline that turns to the accent when it has the caret. It replaces the etched,
// chamfered well with its inner shadow.
// INTERACTION_GAPS 15 / "gaps not on his list" 1: a text field had no right-click menu on any
// Settings page. It has one now (Cut / Copy / Paste / Select all, appkit/FieldMenu), added HERE so
// all of them get it. A caller that already hangs its own FieldMenu on the field keeps that one.
import QtQuick
import QtQuick.Layouts
import "./appkit"

Item {
    id: field

    property alias text: input.text
    property string placeholder: ""
    property bool invalid: false
    property bool numeric: false          // ports, sizes, hex: the mono face (fNum), left to right
    property int maximumLength: 32767
    property alias inputItem: input
    readonly property bool editing: input.activeFocus
    // AppSlot: the user typed in this field and has not sent it (Enter): the Settings window is not let go meanwhile
    property bool slotDirty: false
    // a control that answers the right button itself: the row it sits on leaves that click to it (SetRow)
    readonly property bool ownsContextMenu: true

    signal edited(string text)
    signal accepted()

    Layout.fillWidth: true
    Layout.preferredHeight: Theme.instBtnH
    implicitWidth: 220
    implicitHeight: Theme.instBtnH

    function focusField() { input.forceActiveFocus(); }
    // the field's menu, the same rows as its right-click menu (appkit/FieldMenu): Cut / Copy need a
    // selection, Cut / Paste a writable field, Select all some text; nothing greyed
    function openMenu() {
        var t = input, has = String(t.selectedText || "").length > 0, ro = t.readOnly === true;
        var some = String(t.text || "").length > 0, rows = [];
        if (has && !ro) rows.push({ label: qsTr("Cut"), action: function () { t.cut(); } });
        if (has)        rows.push({ label: qsTr("Copy"), action: function () { t.copy(); } });
        if (!ro)        rows.push({ label: qsTr("Paste"), action: function () { t.paste(); } });
        if (some) {
            if (rows.length > 0) rows.push({ separator: true });
            rows.push({ label: qsTr("Select all"), action: function () { t.selectAll(); } });
        }
        if (rows.length > 0) Menu.openAtPointer(rows, null, "", 0, 0);
    }
    // a press of the pointer on the field's padding (passive: it takes nothing) tells a click focus from a
    // keyboard focus there; a press on the TEXT is seen by `inPtr` inside the input (below).
    // Round 5 (verifier fr4 N1): with only this handler, a click on the TEXT of an unfocused field counted as a
    // keyboard focus and the caret jumped to the END (V3Keys: caret 17, aimed 6); the input's own handler sees it.
    PointHandler { id: fieldPtr; acceptedButtons: Qt.LeftButton | Qt.RightButton }
    // AWAY: the field's WINDOW lost the keyboard to another window (the real right-click menu is a layer-shell
    // window with exclusive keyboard focus; another app). The selection and the caret stay exactly as they were, so
    // the menu's Copy / Cut act on the selection, and coming back changes nothing (round 4, verifier fr3 N2: the
    // field jumped to its start on ANY focus loss, which cleared the selection before Copy ran).
    property bool _away: false
    readonly property bool _winActive: field.Window.active
    // the window came back but the keyboard went to something else: now the field is idle and shows its start
    on_WinActiveChanged: if (field._winActive && field._away)
        Qt.callLater(function () { if (field._away && !input.activeFocus) { field._away = false; input.cursorPosition = 0; } })

    // focus ring: a 2-hair gap and a 2-hair ring OUTSIDE the cut (mockup .field:focus)
    // ROSE (PORT.md 3.3): what holds data is a carved well; the caret wakes its rim (a blush ring when the keyboard is in it)
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): a deep black pool (hover deepens + spreads, focus = a 1.5 px white
    // ring 3 px off); invalid = a 1 px white ring inside + a white point; white text, plum-white hint.
    readonly property bool bleed: Theme.mxBleed
    MbPool { visible: field.bleed; anchors.fill: parent; kind: "deep"; radius: 10; wear: false; feather: [10, 4, 1]
        hover: hh.hovered || input.activeFocus; focused: input.activeFocus
        Loader { active: field.invalid; visible: active; anchors.fill: parent; anchors.margins: 1
            sourceComponent: Rectangle { radius: 9; color: "transparent"; antialiasing: true
                border.width: 1; border.color: Theme.mbW } }
        MbDot { visible: field.invalid; tone: "bad"; x: parent.width - 14; y: (parent.height - 5) / 2 }
    }
    // field-rest-edge-1212: the field shows its shape at REST (a white hairline), a little more under the pointer; focus is the ring above
    FieldRim { visible: field.bleed && !input.activeFocus && !field.invalid; radius: 10; hot: hh.hovered; focused: input.activeFocus; invalid: field.invalid }
    Loader { active: !field.bleed; visible: active; anchors.fill: parent
        sourceComponent: RoseFace {
            radius: Theme.r1
            carved: true; small: true; sink: false; spillA: 0
            rimFloor: 0.34; litHover: 0
            hot: hh.hovered || input.activeFocus
            Rectangle { visible: false; x: 4; y: parent.height - 1; width: parent.width - 8; height: 1
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.soften(Theme.weave, input.activeFocus ? 1 : 0.62) }
                    GradientStop { position: 0.5; color: Theme.soften(Theme.accentIce, input.activeFocus ? 1 : 0.40) }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.roseMagenta, input.activeFocus ? 1 : 0.62) } } }
            SmoothRect { visible: Theme.rose && (field.invalid || input.activeFocus); anchors.fill: parent; radius: Theme.rIn; color: "transparent"
                border.width: field.invalid ? 2 : 1; border.color: field.invalid ? Theme.dangerMi : Theme.ringInk }
            color: Theme.soften(Theme.void_, Theme.aBorder)
            border.width: input.activeFocus || field.invalid ? 2 : 1
            border.color: field.invalid ? Theme.dangerMi
                        : input.activeFocus ? Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus)
                        : Theme.soften(Theme.uiSeam, hh.hovered ? Theme.aFocus : Theme.aStrong)
        } }
    // the built-in right-click menu, unless the caller brought one
    property bool _ownMenu: false
    Component.onCompleted: {
        for (var i = 0; i < field.children.length; i++) {
            var c = field.children[i];
            if (c && c !== builtinMenu && c.target !== undefined && String(c).indexOf("FieldMenu") >= 0) {
                field._ownMenu = true;
                break;
            }
        }
    }
    Loader {
        id: builtinMenu
        anchors.fill: parent
        z: 10
        active: !field._ownMenu
        sourceComponent: FieldMenu { target: input }
    }
    HoverHandler { id: hh; cursorShape: Qt.IBeamCursor }

    TextInput {
        renderType: Theme.textCrisp
        id: input
        // Tab reaches every field (lane 1, 2026-11-28): a TextInput is not in the Tab chain by default,
        // so no Settings text field could be reached from the keyboard
        activeFocusOnTab: field.enabled
        Accessible.role: Accessible.EditableText
        Accessible.name: field.placeholder.length > 0 ? field.placeholder : Theme.a11yLabel(field)
        Accessible.editable: true
        anchors.fill: parent
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: Theme.s5
        verticalAlignment: TextInput.AlignVCenter
        color: field.bleed ? Theme.mbW : Theme.textValue
        selectionColor: field.bleed ? Theme.mbA(0.25) : Theme.rose ? Theme.soften(Theme.roseViolet, 0.60) : Theme.soften(Theme.tokenAccentInteractive, 0.45)
        selectedTextColor: field.bleed ? Theme.mbW : Theme.textValue
        font.family: Theme.fUi
        font.features: field.numeric ? ({ "tnum": 1 }) : ({})
        font.pixelSize: field.numeric ? Theme.tLabel : Theme.tBody
        selectByMouse: true
        clip: true
        maximumLength: field.maximumLength
        onTextEdited: { field.slotDirty = input.text.length > 0; field.edited(input.text); }
        onAccepted: { field.slotDirty = false; field.accepted(); }
        // A field that is not being edited shows the START of its text, as a desktop field does (round 2:
        // it showed the end, its first letters cut). Taking focus from the KEYBOARD or from code puts the
        // caret at the END, as ff0dbbf did and as a desktop field does on Tab (round-2 verifier F5.7: the
        // caret stayed at 0 and typing went in front of the value); a click places it where it lands.
        // Focus that leaves for ANOTHER WINDOW keeps everything (see `_away`); focus that moves to another item of the
        // same window makes the field idle, and it shows its start. Decided one event later, when the window's
        // active state has settled.
        onActiveFocusChanged: {
            if (!input.activeFocus) {
                Qt.callLater(function () {
                    // the row holding this field can be gone by the time this runs (page change)
                    if (!input || !field || input.activeFocus) return;
                    if (field.Window.active) { field._away = false; input.cursorPosition = 0; }
                    else field._away = true;
                });
                return;
            }
            if (field._away) { field._away = false; return; }    // back from another window: as it was
            // Round 5 (N1): decided NOW, inside the delivery that gave the focus: a pointer press focuses the input
            // during its own press, and the input's handler (inPtr) is active from the start of that press, before
            // the input handles it. Only a focus that came WITHOUT a press (Tab, Shift+Tab, code) moves the caret to
            // the end; a click leaves it where the click put it, however short the click (a synthetic press and
            // release delivered back to back have both ended by the time a deferred call runs).
            if (inPtr.active || fieldPtr.active) return;
            Qt.callLater(function () {
                if (input && input.activeFocus && !inPtr.active && !fieldPtr.active) input.cursorPosition = input.text.length;
            });
        }
        // a press on the text itself (passive: selection, drag and the input's own caret placement are untouched)
        PointHandler { id: inPtr; acceptedButtons: Qt.LeftButton | Qt.RightButton }
        onTextChanged: if (!input.activeFocus && !field._away) input.cursorPosition = 0
        Component.onCompleted: input.cursorPosition = 0
        // the keyboard opens the field's OWN menu (Shift+F10, the Menu key), the one the right button opens
        // (round-2 verifier F5.6: they opened the ROW's menu, or nothing outside a row)
        Keys.onMenuPressed: field.openMenu()
        Keys.onPressed: function (e) {
            if (e.key === Qt.Key_F10 && (e.modifiers & Qt.ShiftModifier)) { field.openMenu(); e.accepted = true; }
        }

        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            // 2e: the hint stays while the box is empty, focused or not (Windows / macOS / the Settings search all keep
            // it until you type); it only steps back a little under the caret
            visible: input.text === "" && input.preeditText === ""
            opacity: input.activeFocus ? 0.72 : 1
            textFormat: Text.PlainText
            text: field.placeholder
            color: field.bleed ? Theme.mbT3 : Theme.textLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            elide: Text.ElideRight
        }
    }
}
