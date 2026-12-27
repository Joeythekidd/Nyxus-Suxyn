import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── location: breadcrumbs (click / drop / right-click), edit, filter ──
Item {
    id: locRow
    required property var win
    required property var pn
    required property var searchDebounce
    property alias filterField: filterField
    property alias pathInput: pathInput
    Layout.fillWidth: true
    Layout.preferredHeight: 36
    // the folders of the path are stops for the keyboard while nothing lies over the folder and no path is being typed
    readonly property bool stops: !locRow.pn.pathEdit && !locRow.win.sheet.length && !locRow.win.previewPath.length
    function crumbKb(it, on) { if (on) crumbFlick.kb = it; else if (crumbFlick.kb === it) crumbFlick.kb = null; }
    // whole folders only: one that a long path cuts at either end is left out, not shown sliced (its arrow stays); the folder
    // shown is always there. Asked when the row has been laid out, not bound: a folder would be reading its own unsettled width.
    // The room of what is left out at the front is closed up (`gap`): the path starts at the bar's edge, with its arrow
    function fit() {
        let first = -1;
        for (let i = 0; i < crumbRep.count; i++) {
            const c = crumbRep.itemAt(i);
            if (locRow.fitOne(c) && first < 0) first = c.x;
        }
        crumbFlick.gap = Math.max(0, first - crumbFlick.contentX);
    }
    function fitOne(c) {
        if (c) c.whole = (c.last && !crumbFlick.kb) || (c.x + c.arrow >= crumbFlick.contentX - 0.5
                                                        && c.x + c.width <= crumbFlick.contentX + crumbFlick.width + 0.5);
        return !!c && c.whole;
    }
    // one name never outgrows the bar: what is left of it beside the arrow, the pill's end and the word "search"
    readonly property real nameRoom: crumbFlick.width - 14 - Theme.s4 - (searchTag.visible ? searchTag.implicitWidth : 0)
    // the folder shown is the one to type over; every other one is a place to go
    function crumbPress(path, last) { if (!last || locRow.pn.searchMode) locRow.pn.go(path); else locRow.pn.startPathEdit(); }
    function crumbMenu(at, x, y, c) { locRow.win.openMenuAt(at, Qt.point(x, y), locRow.win.crumbEntries(locRow.pn, c.path), c.label); }
    HoverHandler { id: pathHov }   // field-rest-edge-1212: the path bar's rest rim (RoseFace asField) warms under the pointer
    RoseFace {
        // T-0218: in a split the half in use is told by its frame, lit; on the black glass its path keeps the warm rim only. A white
        // ring is the keyboard's sign (FocusRing), and the keyboard is in the list
        readonly property bool inUse: locRow.pn.isActive && locRow.win.split
        asField: true; hot: pathHov.hovered || (Theme.mxBleed && inUse)
        edgeInk: locRow.pn.pathEdit ? Theme.swaRingInk : !Theme.mxBleed && inUse ? Theme.soften(Theme.swaWeave, 0.75) : "transparent"
        anchors.left: parent.left
        anchors.right: filterField.left
        anchors.rightMargin: Theme.s3
        height: parent.height
        radius: Theme.r2
        color: pn.pathEdit ? Theme.soften(Theme.swaVoid, 0.55) : Theme.soften(Theme.swaVoid, 0.30)
        border.width: Theme.hair
        border.color: Theme.soften(pn.isActive && win.split ? Theme.swaAccInk : Theme.swaSeamInk,
                                   pn.pathEdit || (pn.isActive && win.split) ? 0.85 : Theme.aRule)
    }
    // empty crumb space: click to type a path
    MouseArea {
        anchors.left: parent.left
        anchors.right: filterField.left
        anchors.rightMargin: Theme.s3
        height: parent.height
        visible: !pn.pathEdit
        cursorShape: Qt.IBeamCursor
        onClicked: pn.startPathEdit()
    }
    Flickable {
        id: crumbFlick
        visible: !pn.pathEdit
        anchors.left: parent.left
        anchors.leftMargin: Theme.s2
        anchors.right: filterField.left
        anchors.rightMargin: Theme.s3 + Theme.s2
        height: parent.height
        clip: true
        interactive: false
        contentWidth: crumbRow.width
        property Item kb: null              // the folder of the path the keyboard is on: a long path shows that end of itself
        property real gap: 0                // (fit)
        contentX: Math.max(0, Math.min(contentWidth - width, crumbFlick.kb ? crumbFlick.kb.x : contentWidth))
        onContentXChanged: locRow.fit()
        onWidthChanged: locRow.fit()
        onKbChanged: locRow.fit()
        Row {
            id: crumbRow
            x: -crumbFlick.gap
            height: crumbFlick.height
            spacing: 0
            onPositioningComplete: locRow.fit()
            Repeater {
                id: crumbRep
                model: pn.crumbs
                delegate: Item {
                    id: crumbItem
                    required property var modelData
                    required property int index
                    readonly property bool last: crumbItem.index === pn.crumbs.length - 1
                    height: crumbRow.height
                    width: crumbChev.width + crumbBody.width
                    readonly property real arrow: crumbChev.width
                    property bool whole: true                        // (fit)
                    // the room its picture takes, asked of the folder and never of `crumbIcon.visible`: that is false while the name is
                    // left out (`whole`), so the row grew and shrank by a picture without end, and the pane was never laid out (T-0218)
                    readonly property int pic: crumbItem.modelData.icon ? 22 : 0
                    readonly property bool lit: crumbHov.hovered || crumbItem.last || crumbItem.activeFocus

                    // the keyboard: a stop of the path (FiBody walks them)
                    readonly property string tabPart: "path"
                    readonly property bool tabHome: crumbItem.last
                    activeFocusOnTab: crumbItem.activeFocus || locRow.stops
                    Keys.forwardTo: [locRow.pn.desk]
                    onActiveFocusChanged: locRow.crumbKb(crumbItem, crumbItem.activeFocus)
                    Accessible.role: Accessible.Button
                    Accessible.name: crumbItem.modelData.label
                    Accessible.focusable: true
                    Accessible.onPressAction: crumbItem.press()
                    function press() { locRow.crumbPress(crumbItem.modelData.path, crumbItem.last); }
                    function menu(x, y) { locRow.crumbMenu(crumbBody, x, y, crumbItem.modelData); }
                    SetGlyph { mx: Theme.mx
                        id: crumbChev
                        visible: crumbItem.index > 0
                        width: visible ? 14 : 0
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chev"
                        size: 10
                        color: Theme.swaTextLabel
                    }
                    Item {
                        id: crumbBody
                        x: crumbChev.width
                        visible: crumbItem.whole
                        height: 26
                        anchors.verticalCenter: parent.verticalCenter
                        width: crumbLabel.width + crumbItem.pic + 2 * Theme.s4
                        // (on the black glass the folder shown is told by weight and white alone: its pool's feather lay over the
                        // path bar's own hairline and broke it)
                        SmoothRect { property color swaInk: crumbDrop.containsDrag ? Theme.swaFill(Theme.swaAccFill, 0.30) : "transparent"; SwaPool {}
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.mxBleed ? "transparent" : crumbDrop.containsDrag ? Theme.soften(Theme.swaAccFill, 0.30)
                                   : (crumbItem.last ? Theme.soften(Theme.swaAccFill, 0.12) : "transparent")
                            border.width: crumbDrop.containsDrag ? Theme.hair : 0
                            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.9)
                        }
                        // under the pointer a folder of the path is a pill: a hairline of light, and the pool where the look has one
                        HoverWash { visible: !Theme.mxBleed; rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: crumbHov.hovered && !crumbItem.last }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            antialiasing: true
                            color: Theme.mbA(crumbMouse.pressed ? 0.10 : 0.05)
                            border.width: Theme.hair
                            border.color: Theme.mbA(crumbMouse.pressed ? Theme.fieldRimHover : Theme.fieldRimRest)
                            opacity: crumbHov.hovered && !crumbItem.activeFocus ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                        }
                        FocusRing { anchors.fill: parent; anchors.margins: 2; radius: height / 2; active: crumbItem.activeFocus }    // inside its own bounds: the bar's ends cut nothing off
                        // T-0171: the first crumb is the home folder or this computer's drive, in the picture each has elsewhere
                        Item {
                            id: crumbIcon
                            visible: crumbItem.pic > 0
                            x: Theme.s4
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14
                            LookIcons.Art {
                                id: crumbArt
                                anchors.centerIn: parent
                                size: 16
                                bare: crumbItem.modelData.icon === "disk"
                                lit: crumbItem.lit
                                name: crumbItem.modelData.icon === "home" ? "user-home" : crumbItem.modelData.icon === "disk" ? "drive-harddisk" : ""
                            }
                            SetGlyph { mx: Theme.mx
                                visible: !crumbArt.drawn
                                anchors.centerIn: parent
                                name: crumbItem.modelData.icon || "folder"
                                size: 14
                                color: crumbItem.lit ? Theme.swaTextValue : Theme.swaTextSoft
                            }
                        }
                        Text {
                            id: crumbLabel
                            x: Theme.s4 + crumbItem.pic
                            width: Math.min(implicitWidth, Math.max(Theme.s10, locRow.nameRoom - x))
                            elide: Text.ElideMiddle
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: crumbItem.modelData.label
                            color: crumbItem.lit ? Theme.swaTextValue : Theme.swaTextSoft
                            Behavior on color { ColorAnimation { duration: Theme.durHover } }
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            font.weight: crumbItem.last ? Font.DemiBold : Font.Normal
                            renderType: Theme.textCrisp
                        }
                        HoverHandler { id: crumbHov; cursorShape: Qt.PointingHandCursor }
                        MouseArea {
                            id: crumbMouse
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: function (m) {
                                win.focusPane(pn);
                                if (m.button === Qt.RightButton) crumbItem.menu(m.x, m.y);
                                else if (m.button === Qt.MiddleButton) win.newTab(crumbItem.modelData.path);
                                else crumbItem.press();
                            }
                        }
                        DropArea {
                            id: crumbDrop
                            anchors.fill: parent
                            enabled: crumbItem.modelData.path.indexOf(":///") < 0
                            onEntered: function (drag) { if (!drag.hasUrls) drag.accepted = false; }
                            onDropped: function (drop) { win.dropUrls(drop, crumbItem.modelData.path); }
                        }
                    }
                }
            }
            Text {
                id: searchTag
                visible: pn.searchMode
                height: crumbRow.height
                leftPadding: Theme.s3
                verticalAlignment: Text.AlignVCenter
                text: qsTr("· search")
                color: Theme.swaAccInk
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
            }
        }
    }
    // field-rest-ok: the path bar's RoseFace (asField: true) above draws the rest rim; this input sits on it
    TextInput {
        id: pathInput
        visible: pn.pathEdit
        anchors.left: parent.left
        anchors.leftMargin: Theme.s5
        anchors.right: filterField.left
        anchors.rightMargin: Theme.s3 + Theme.s5
        height: parent.height
        verticalAlignment: TextInput.AlignVCenter
        color: Theme.swaTextValue
        selectionColor: Theme.soften(Theme.swaAccFill, 0.45)
        selectedTextColor: Theme.swaTextValue
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
        clip: true
        selectByMouse: true
        onAccepted: pn.submitPath(text)
        onTextEdited: pn.completions = []
        onActiveFocusChanged: if (!activeFocus && pn.pathEdit) pn.endPathEdit()
        Keys.onEscapePressed: pn.endPathEdit()
        Keys.onTabPressed: function (e) { pn.complete(); e.accepted = true; }
    }
    SetField {
        id: filterField
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: pn.wide ? 220 : 150
        placeholder: pn.searchMode ? qsTr("Search %1…").arg(pn.sScope === "home" ? qsTr("Home") : win.baseName(pn.searchRoot) || "/")
                                   : qsTr("Filter")
        onEdited: function (t) {
            pn.setFilter(t);
            if (pn.searchMode) searchDebounce.restart();
        }
        inputItem.Keys.onEscapePressed: {
            if (pn.searchMode) { pn.exitSearch(); return; }
            pn.clearFilter();
        }
        inputItem.Keys.onDownPressed: body.forceActiveFocus()
        inputItem.Keys.onReturnPressed: {
            if (pn.searchMode) { searchDebounce.stop(); pn.runSearch(); }
            body.forceActiveFocus();
        }
        inputItem.onActiveFocusChanged: if (inputItem.activeFocus) win.focusPane(pn)
    }
    // completions under the path field
    Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
        visible: pn.pathEdit && pn.completions.length > 0
        z: 50
        anchors.top: parent.bottom
        anchors.topMargin: Theme.s2
        x: Theme.s4
        width: Math.min(360, parent.width - 2 * Theme.s4)
        height: compCol.height + 2 * Theme.s2
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.8)
        Column {
            id: compCol
            x: Theme.s2; y: Theme.s2
            width: parent.width - 2 * Theme.s2
            Repeater {
                model: pn.completions
                delegate: Item {
                    id: compRow
                    required property var modelData
                    width: compCol.width
                    height: 28
                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: compHov.hovered }
                    Text {
                        x: Theme.s3
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: compRow.modelData
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                    HoverHandler { id: compHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        onTapped: {
                            var t = pathInput.text;
                            var cut = t.lastIndexOf("/");
                            pathInput.text = t.substring(0, cut + 1) + compRow.modelData;
                            pathInput.forceActiveFocus();
                            pathInput.cursorPosition = pathInput.text.length;
                            pn.completions = [];
                        }
                    }
                }
            }
        }
    }
}
