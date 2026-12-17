import QtQuick
import QtQuick.Layouts

// AppRow — one row of an AppPlate (v2, 2026-11-25): a 32 icon tile (cut 4,
// NyxIcon 16), title (14/20), subtitle (12/16 dim), a mono value, and a
// trailing slot (buttons, switches). Hover washes the row; `selected` lights
// the tile. A 1-hair soft separator sits on the foot unless `last`.
//   AppRow { icon: "note"; title: "a.txt"; sub: "89 KB"; value: "HTML"; onTapped: ... }
Item {
    id: r
    property string icon: ""
    property string title: ""
    property string sub: ""
    property string value: ""
    property bool selected: false
    property bool last: false
    property bool tappable: true
    property bool elideMiddle: false
    default property alias trailing: tr.data
    readonly property bool hovered: hh.hovered
    signal tapped()
    signal doubleTapped()
    // Redesign build phase (INTERACTION_GAPS §3): the same tap, with the modifier keys held, so a
    // list can do Ctrl-click and Shift-click; and a right-click, so a list can open its menu.
    // `tapped()` still fires for every caller that does not care.
    signal tappedWith(int modifiers)
    signal contextRequested()

    // B7: a tappable row is a Tab stop (Enter / Space opens it, Up / Down walk to the neighbouring row,
    // the Menu key opens its context menu), and a screen reader hears "title, sub" with the value as its description.
    readonly property bool isAppRow: true
    activeFocusOnTab: r.tappable && r.enabled && r.visible
    Accessible.role: r.tappable ? Accessible.Button : Accessible.ListItem
    Accessible.name: r.sub.length > 0 ? r.title + ", " + r.sub : r.title
    Accessible.description: r.value
    Accessible.focusable: r.tappable
    Accessible.selectable: true
    Accessible.selected: r.selected
    Accessible.onPressAction: if (r.tappable) { r.tappedWith(0); r.tapped(); }
    function _step(fwd) {
        var it = r.nextItemInFocusChain(fwd), guard = 0;
        while (it && it !== r && guard++ < 64) {
            if (it.isAppRow === true && it.parent === r.parent) { it.forceActiveFocus(Qt.TabFocusReason); return true; }
            it = it.nextItemInFocusChain(fwd);
        }
        return false;
    }
    Keys.onReturnPressed: function (e) { if (r.tappable) { r.tappedWith(0); r.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onEnterPressed: function (e) { if (r.tappable) { r.tappedWith(0); r.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onSpacePressed: function (e) { if (r.tappable) { r.tappedWith(0); r.tapped(); e.accepted = true; } else e.accepted = false; }
    Keys.onMenuPressed: function (e) { if (r.tappable) { r.contextRequested(); e.accepted = true; } else e.accepted = false; }
    Keys.onUpPressed: function (e) { e.accepted = r._step(false); }
    Keys.onDownPressed: function (e) { e.accepted = r._step(true); }

    Layout.fillWidth: true
    implicitWidth: 320
    implicitHeight: sub.length > 0 ? Theme.instRowH - 8 : Theme.up4(Theme.instRowHMono + 8)

    // ROSE (PORT.md 3.6): a quiet row: lavender wash and the rim on hover; the chosen row is lit
    // 12-11 black from the glass: a row is a pool. Hover deepens it; the chosen row is the deepest pool + a white point; press settles 1 px; focus = 1.5 px white ring
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; anchors.topMargin: rowTap.pressed ? 1 : 0; kind: r.selected ? "deep" : "none"; radius: Theme.rIn; hover: (hh.hovered && r.tappable) || rowTap.pressed
        reading: false; wear: false; feather: rowTap.pressed ? Theme.swRowPress : Theme.mbRow
        MbMark { on: r.selected; pointX: 7 } }
    Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: HoverWash { rose: Theme.rose; radius: Theme.rIn; hovered: hh.hovered && r.tappable && !r.selected; pressed: rowTap.pressed } }
    Loader { active: Theme.rose && r.selected; anchors.fill: parent; sourceComponent: RimLight { mx: Theme.mx; radius: Theme.rIn; on: r.selected; ignite: false; spill: 0; small: true; hot: hh.hovered; opacity: 0.8 } }
    Rectangle {
        visible: !Theme.rose && !Theme.mxBleed
        anchors.fill: parent
        color: r.selected ? FaceKit.instWashHot : hh.hovered && r.tappable ? FaceKit.instWash : "transparent"
    }
    Rectangle {
        visible: !r.last && !Theme.mxBleed
        anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
        height: Theme.hair
        color: FaceKit.instLineSoft
    }
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s4
        spacing: Theme.s3
        Item {
            visible: r.icon.length > 0
            Layout.preferredWidth: 32; Layout.preferredHeight: 32
            Layout.alignment: Qt.AlignVCenter
            MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "chip"; radius: 8; reading: false; wear: false }
            Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
                sourceComponent: SetEtch { mx: Theme.mx
                    cut: Theme.instChamferSm
                    edge: r.selected ? FaceKit.instLine : FaceKit.instLineSoft
                    fill: r.selected ? FaceKit.instWashHot : FaceKit.instWash
                } }
            NyxIcon {
                anchors.centerIn: parent
                name: r.icon; size: 16
                color: Theme.mxBleed ? (r.selected ? Theme.mbW : Theme.mbT1) : r.selected ? FaceKit.instLit : FaceKit.instMuted
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: r.title
                color: Theme.mxBleed ? Theme.mbW : FaceKit.text
                font.family: Theme.fUi
                font.pixelSize: Theme.instTBody
                font.weight: Font.Medium
                font.hintingPreference: Theme.textHint
                renderType: Theme.textRender
                elide: r.elideMiddle ? Text.ElideMiddle : Text.ElideRight
                maximumLineCount: 1
            }
            Text {
                visible: r.sub.length > 0
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: r.sub
                color: Theme.mxBleed ? Theme.mbT3 : Theme.rose && r.selected ? Theme.roseWhite : FaceKit.instDim
                font.family: Theme.fUi
                font.pixelSize: Theme.instTCap
                font.hintingPreference: Theme.textHint
                renderType: Theme.textRender
                elide: Text.ElideRight
                maximumLineCount: 1
            }
        }
        Text {
            visible: r.value.length > 0
            Layout.alignment: Qt.AlignVCenter
            text: r.value
            color: Theme.mxBleed ? Theme.mbT3 : Theme.rose && r.selected ? Theme.roseWhite : FaceKit.instDim
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTCap
            font.weight: Font.Medium
            renderType: Theme.textRender
        }
        RowLayout {
            id: tr
            Layout.alignment: Qt.AlignVCenter
            spacing: Theme.s2
        }
    }
    Rectangle {
        visible: r.activeFocus
        anchors.fill: parent
        anchors.margins: 1
        radius: Theme.rose ? Theme.rIn : 0
        color: "transparent"
        border.width: Theme.mxBleed ? 1.5 : Theme.focusW
        border.color: Theme.mxBleed ? Theme.mbW : Theme.rose ? Theme.ringInk : Theme.soften(Theme.weave, Theme.focusA)     // copper weave: keyboard ring
    }
    HoverHandler { id: hh; cursorShape: r.tappable ? Qt.PointingHandCursor : Qt.ArrowCursor }
    TapHandler { id: rowTap; enabled: r.tappable
        onTapped: { r.tappedWith(point.modifiers); r.tapped(); }
        onDoubleTapped: r.doubleTapped() }
    TapHandler { enabled: r.tappable; acceptedButtons: Qt.RightButton; onTapped: r.contextRequested() }
}
