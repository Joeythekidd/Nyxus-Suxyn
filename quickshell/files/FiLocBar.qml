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
    HoverHandler { id: pathHov }   // field-rest-edge-1212: the path bar's rest rim (RoseFace asField) warms under the pointer
    RoseFace {
        asField: true; hot: pathHov.hovered; edgeInk: pn.pathEdit ? Theme.swaRingInk : pn.isActive && win.split ? Theme.soften(Theme.swaWeave, 0.75) : "transparent"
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
        contentX: Math.max(0, contentWidth - width)
        Row {
            id: crumbRow
            height: crumbFlick.height
            spacing: 0
            Repeater {
                model: pn.crumbs
                delegate: Item {
                    id: crumbItem
                    required property var modelData
                    required property int index
                    readonly property bool last: crumbItem.index === pn.crumbs.length - 1
                    height: crumbRow.height
                    width: crumbChev.width + crumbBody.width
                    SetGlyph { mx: Theme.mx
                        id: crumbChev
                        visible: crumbItem.index > 0
                        width: visible ? 14 : 0
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chev"
                        size: 12
                        color: Theme.swaTextLabel
                    }
                    Item {
                        id: crumbBody
                        x: crumbChev.width
                        height: 28
                        anchors.verticalCenter: parent.verticalCenter
                        width: crumbLabel.implicitWidth + (crumbIcon.visible ? 22 : 0) + 2 * Theme.s3
                        SmoothRect { property color swaInk: crumbDrop.containsDrag ? Theme.swaFill(Theme.swaAccFill, 0.30) : (crumbItem.last ? Theme.swaFill(Theme.swaAccFill, 0.12) : "transparent"); SwaPool {}
                            anchors.fill: parent
                            radius: Theme.r1
                            color: Theme.mxBleed ? "transparent" : crumbDrop.containsDrag ? Theme.soften(Theme.swaAccFill, 0.30)
                                   : (crumbItem.last ? Theme.soften(Theme.swaAccFill, 0.12) : "transparent")
                            border.width: crumbDrop.containsDrag ? Theme.hair : 0
                            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccFill, 0.9)
                        }
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: crumbHov.hovered && !crumbItem.last }
                        SetGlyph { mx: Theme.mx
                            id: crumbIcon
                            visible: !!crumbItem.modelData.icon
                            x: Theme.s3
                            anchors.verticalCenter: parent.verticalCenter
                            name: crumbItem.modelData.icon || "folder"
                            size: 14
                            color: crumbItem.last ? Theme.swaTextValue : Theme.swaTextSoft
                        }
                        Text {
                            id: crumbLabel
                            x: Theme.s3 + (crumbIcon.visible ? 22 : 0)
                            anchors.verticalCenter: parent.verticalCenter
                            textFormat: Text.PlainText
                            text: crumbItem.modelData.label
                            color: crumbItem.last ? Theme.swaTextValue : Theme.swaTextSoft
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            font.weight: crumbItem.last ? Font.DemiBold : Font.Normal
                            renderType: Theme.textCrisp
                        }
                        HoverHandler { id: crumbHov; cursorShape: Qt.PointingHandCursor }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            onClicked: function (m) {
                                win.focusPane(pn);
                                if (m.button === Qt.RightButton)
                                    win.openMenuAt(crumbBody, Qt.point(m.x, m.y), win.crumbEntries(pn, crumbItem.modelData.path), crumbItem.modelData.label);
                                else if (m.button === Qt.MiddleButton) win.newTab(crumbItem.modelData.path);
                                else if (!crumbItem.last || pn.searchMode) pn.go(crumbItem.modelData.path);
                                else pn.startPathEdit();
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
