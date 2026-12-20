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
            name: se.icon
            size: 16
            color: se.current ? Theme.swaTextValue : (se.action ? Theme.swaAccInk : Theme.swaTextSoft)
        }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: se.label
            color: se.current ? Theme.swaTextValue : (se.action ? Theme.swaAccInk : Theme.swaTextSoft)
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: se.current ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
            renderType: Theme.textCrisp
        }
        Text {
            visible: se.count.length > 0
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
        MbBar { visible: Theme.mxBleed; anchors.fill: parent; value: Math.min(1, se.meter); full: se.meter > 0.9 }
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
        onTapped: {
            if (se.action) { se.activated(); return; }
            if (se.info && se.info.label !== undefined && (se.section === "device" || se.section === "network")) win.sideOpen(se.info);
            else win.go(se.path);
            body.forceActiveFocus();
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton | Qt.MiddleButton
        onClicked: function (mouse) {
            if (se.action) return;
            if (mouse.button === Qt.MiddleButton) { if (se.path.length) win.newTab(se.path, false); return; }
            var inf = se.info && se.info.label !== undefined ? se.info : { "label": se.label, "path": se.path };
            win.openMenuAt(se, Qt.point(mouse.x, mouse.y), win.sideEntries(inf, se.section), se.label);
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
