import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── one rail row: AppNav's paint + count, usage meter, eject, menu, drop ──
Item {
    id: se
    required property var win
    property string icon: "folder"
    // T-0147: the place's or the drive's own picture in the icon set ("" = the line mark alone). A drive, a folder, the
    // Trash ARE something: here they wear the picture they have everywhere else, with its soft light when the row is lit.
    property string art: ""
    readonly property bool arted: se.art !== "" && LookIcons.own(se.art) !== ""
    property string label: ""
    property string count: ""
    property string path: ""
    property var info: ({})
    property string section: "place"
    property bool dimmed: false
    property bool ejectable: false
    property real meter: -1
    property bool action: false             // a command row ("Connect to server…"), not a place
    signal activated()
    readonly property bool current: se.path.length > 0 && !!win.ap && (win.ap.searchMode ? win.ap.searchRoot : win.ap.currentPath) === se.path
    readonly property bool hot: seHov.hovered && !se.current
    readonly property bool lit: seHov.hovered || se.current || se.activeFocus

    // the keyboard: a stop of the rail (FiBody walks them), with the shell's own ring
    readonly property string tabPart: "places"
    readonly property bool tabHome: se.current
    activeFocusOnTab: se.activeFocus || (!se.win.sheet.length && !se.win.previewPath.length)
    Keys.forwardTo: se.win.ap ? [se.win.ap.desk] : []       // the body hears a stop's keys first: Qt would walk Tab entry by entry
    onActiveFocusChanged: if (se.activeFocus) se.show()
    Accessible.role: Accessible.Button
    Accessible.name: se.count.length > 0 ? se.label + ", " + se.count : se.label
    Accessible.focusable: true
    Accessible.checkable: !se.action
    Accessible.checked: se.current
    Accessible.onPressAction: se.press()
    function press() {
        if (se.action) { se.activated(); return; }
        if (se.info && se.info.label !== undefined && (se.section === "device" || se.section === "network")) se.win.sideOpen(se.info);
        else se.win.go(se.path);
        body.forceActiveFocus();
    }
    function menu(x, y) {
        if (se.action) return;
        var inf = se.info && se.info.label !== undefined ? se.info : { "label": se.label, "path": se.path };
        se.win.openMenuAt(se, Qt.point(x, y), se.win.sideEntries(inf, se.section), se.label);
    }
    // a rail longer than the window scrolls to the place the keyboard is on
    function room(it: var): var { while (it && it.contentY === undefined) it = it.parent; return it; }
    function show() {
        var f = se.room(se.parent);
        if (!f || f.contentHeight <= f.height) return;
        var y = se.mapToItem(f.contentItem, 0, 0).y;
        f.contentY = Math.max(0, Math.min(f.contentHeight - f.height, Math.min(y - Theme.s4, Math.max(f.contentY, y + se.height + Theme.s4 - f.height))));
    }
    Layout.fillWidth: true
    implicitWidth: 200
    implicitHeight: Theme.gramRowCompact + 4 + (se.meter >= 0 ? 6 : 0)
    opacity: se.dimmed ? 0.55 : 1
    RoseFace {
        on: se.current || seDrop.containsDrag; visible: !Theme.rose || on; spillA: 0.7
        anchors.fill: parent
        radius: Theme.r2
        color: seDrop.containsDrag ? Theme.soften(Theme.swaAccFill, 0.30) : (se.current ? Theme.soften(Theme.swaAccFill, 0.20) : "transparent")
        border.width: se.current || seDrop.containsDrag ? 1 : 0
        border.color: Theme.soften(seDrop.containsDrag ? Theme.swaAccInk : Theme.swaSeamInk, 0.8)
        // Midnight Ink (polish-1207 P4): the chosen place is the Settings-nav tile, not the lit ice box with a
        // .42 ring that the ON plate gives it. A DRAG landing on it still lights up — that one is feedback, not
        // a resting state, and it has to be unmistakable while the pointer is carrying a file.
        asRow: Theme.rose && !seDrop.containsDrag
        rowMarker: Theme.rose && se.current && !seDrop.containsDrag
    }
    Rectangle {
        visible: !Theme.rose && (se.current)
        x: 0
        anchors.verticalCenter: parent.verticalCenter
        width: 4; height: 20; radius: 2
        color: Theme.swaAccInk
    }
    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.rose ? Theme.rPlate : Theme.r2; hovered: se.hot; pressed: seTap.pressed && !se.current }
    MbMark { on: se.current }                // the shell's one mark for "you are here", as in every other rail
    FiLight { anchors.fill: parent; inset: Theme.r2; on: seHov.hovered; at: seHov.point.position.x }
    FocusRing { anchors.fill: parent; anchors.margins: 2; radius: Theme.rose ? Theme.rPlate : Theme.r2; active: se.activeFocus }
    RowLayout {
        id: seRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: Theme.gramRowCompact + 4
        anchors.leftMargin: Theme.s5
        anchors.rightMargin: se.ejectable ? Theme.s2 : Theme.s5
        spacing: Theme.s4
        SetGlyph { mx: Theme.mx
            visible: !se.arted
            name: se.icon
            size: 16
            color: se.lit ? Theme.swaIcePrime : (se.action ? Theme.swaAccInk : Theme.swaTextSoft)      // as AppNav does in every other app
        }
        Item {
            visible: se.arted
            Layout.preferredWidth: 16; Layout.preferredHeight: 16
            OwnKit.Mark { anchors.centerIn: parent; size: 20; icon: se.arted ? se.art : ""; glyph: se.icon; glow: se.lit ? 0.30 : 0.16; reach: 2.2 }
        }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: se.label
            color: se.lit ? Theme.swaTextValue : (se.action ? Theme.swaAccInk : Theme.swaTextSoft)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: se.current ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        Text {
            visible: se.count.length > 0
            textFormat: Text.PlainText
            text: se.count
            color: Theme.swaTextLabel
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tLabel
            renderType: Theme.textCrisp
        }
        Item {
            visible: se.ejectable
            Layout.preferredWidth: 26
            Layout.preferredHeight: 26
            HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: ejHov.hovered }
            SetGlyph { mx: Theme.mx
                anchors.centerIn: parent
                name: "eject"
                size: 14
                color: ejHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
            }
            HoverHandler { id: ejHov; cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: win.unmountDev(se.info) }
        }
    }
    // drive usage: a hairline meter under the label
    Item {
        visible: se.meter >= 0
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: Theme.s5 + 16 + Theme.s4
        anchors.rightMargin: Theme.s5
        anchors.bottomMargin: Theme.s3
        height: 3
        // 12-12 the kit's bar: a drive that is nearly full turns the hot colour, the same as every other reading
        MbBar { visible: Theme.mxBleed; anchors.fill: parent; value: Math.min(1, se.meter); full: se.meter > 0.9; meter: true }
        // polish-1207 P3: the one track token (was soften(washDim, .18), a line you could not see the fill in)
        Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: 1.5; color: Theme.swaMatteTrackOff }
        Rectangle {
            visible: !Theme.mxBleed
            width: Math.max(2, Math.round(parent.width * Math.min(1, se.meter)))
            height: parent.height
            radius: 1.5
            // polish-1207 C2: the shared threshold scale, so a drive here and a drive in Settings or Monitor
            // all cross from cool to amber at the same numbers instead of each page inventing its own
            color: Theme.swaInkThresh(se.meter)
        }
    }
    HoverHandler { id: seHov; cursorShape: Qt.PointingHandCursor }
    TapHandler {
        id: seTap
        acceptedButtons: Qt.LeftButton
        onTapped: se.press()
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton | Qt.MiddleButton
        onClicked: function (mouse) {
            if (se.action) return;
            if (mouse.button === Qt.MiddleButton) { if (se.path.length) win.newTab(se.path, false); return; }
            se.menu(mouse.x, mouse.y);
        }
    }
    DropArea {
        id: seDrop
        anchors.fill: parent
        enabled: !se.action && se.path.length > 0 && se.path !== "/" && se.path !== "recent:///" && se.path !== "starred:///"
        onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
        onDropped: function (drop) {
            if (se.path === "trash:///") win.dropToTrash(drop);
            else win.dropUrls(drop, se.path);
        }
    }
}
