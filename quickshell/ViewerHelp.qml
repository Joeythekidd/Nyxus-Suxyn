pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Photos' keyboard sheet: every key, grouped, on the same card and veil as AppSheet. Press ? to open
// it, Esc or a click outside to put it away.
FocusScope {
    id: sh

    property bool shown: false
    signal closed()
    signal cancelled()

    readonly property var groups: [
        { cap: qsTr("Library"), rows: [
            [qsTr("Move between pictures"), "← → ↑ ↓"], [qsTr("Open / enlarge"), "Enter  double-click"],
            [qsTr("Select more"), "Ctrl-click  Shift-click  Shift ←→"], [qsTr("Select all / none"), "Ctrl A  Esc"],
            [qsTr("Years · Months · Days · All"), "Ctrl 1 2 3 4"], [qsTr("Bigger / smaller tiles"), "+ −  Ctrl-wheel"],
            [qsTr("Search"), "Ctrl F  /"], [qsTr("Favourite"), "F  ."], [qsTr("New album from the selection"), "Ctrl N"],
            [qsTr("Hide / unhide"), "Ctrl H"], [qsTr("Import"), "Ctrl I"], [qsTr("Rescan library"), "F5"],
            [qsTr("Sidebar"), "Ctrl B"], [qsTr("Move to Recently Deleted"), "Del"] ] },
        { cap: qsTr("Look"), rows: [
            [qsTr("Next / previous"), "← →"], [qsTr("First / last"), "Home End"],
            [qsTr("Zoom in / out"), "+ −  wheel"], [qsTr("Whole picture / actual size"), "0  1  Enter  click"],
            [qsTr("Pan"), "↑ ↓  drag"], [qsTr("Full screen"), "F  F11  double-click"],
            [qsTr("Slideshow"), "Space"], [qsTr("Information"), "I"], [qsTr("Filmstrip"), "T"],
            [qsTr("Favourite"), "."], [qsTr("Back to the library"), "Esc  Backspace"] ] },
        { cap: qsTr("Clips"), rows: [
            [qsTr("Play / pause"), "Space  K  click"], [qsTr("Back / forward 10 s"), "J  L"],
            [qsTr("A frame back / on"), ",  ."], [qsTr("Volume / mute"), "↑ ↓  M"] ] },
        { cap: qsTr("Slideshow"), rows: [
            [qsTr("Pause"), "Space  click"], [qsTr("Previous / next"), "← →  wheel"],
            [qsTr("Shuffle / transition"), "S  T"], [qsTr("Stop"), "Esc  double-click"] ] },
        { cap: qsTr("Turn and mirror"), rows: [
            [qsTr("Turn right / left"), "R  L"], [qsTr("Mirror across / down"), "H  V"] ] },
        { cap: qsTr("Edit"), rows: [
            [qsTr("Edit this picture"), "E"], [qsTr("See the original while held"), "\\"],
            [qsTr("Undo"), "Ctrl Z"], [qsTr("Redo"), "Ctrl Shift Z"], [qsTr("Save a copy"), "Ctrl S"],
            [qsTr("Save as…"), "Ctrl Shift S"], [qsTr("Leave without saving"), "Esc"] ] },
        { cap: qsTr("Compare"), rows: [
            [qsTr("Compare with another"), "C  Shift-click"], [qsTr("Choose the second picture"), "[ ]"],
            [qsTr("Swap the two"), "X"], [qsTr("Split / swipe / difference"), "D"] ] },
        { cap: qsTr("File"), rows: [
            [qsTr("Open a file…"), "Ctrl O"], [qsTr("Copy the picture"), "Ctrl C"],
            [qsTr("Show in Files"), "Ctrl R"], [qsTr("Move to Recently Deleted"), "Del"] ] }
    ]

    anchors.fill: parent
    visible: _p > 0.001
    enabled: sh.shown
    z: 1001
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }
    onShownChanged: {
        if (sh.shown) Qt.callLater(function () { sh.forceActiveFocus(); });
        else sh.closed();
    }
    Keys.onEscapePressed: function (ev) { sh.cancelled(); ev.accepted = true; }
    Keys.onPressed: function (ev) {
        if (ev.key === Qt.Key_Question || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) sh.cancelled();
        ev.accepted = true;
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.55)
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onClicked: sh.cancelled()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, 1000)
        height: Math.min(parent.height - 2 * Theme.s8, grid.implicitHeight + 2 * Theme.s6 + head.height + Theme.s5)
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Text {
            id: head
            x: Theme.s6; y: Theme.s6
            text: qsTr("Keyboard")
            color: Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
        Flickable {
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: head.bottom; anchors.bottom: parent.bottom
            anchors.margins: Theme.s6
            anchors.topMargin: Theme.s5
            clip: true
            contentWidth: width
            contentHeight: grid.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            GridLayout {
                id: grid
                width: parent.width
                columns: width > 880 ? 3 : (width > 560 ? 2 : 1)
                columnSpacing: Theme.s8
                rowSpacing: Theme.s5
                Repeater {
                    model: sh.groups
                    delegate: ColumnLayout {
                        id: grp
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s3
                        AppCap { Layout.fillWidth: true; label: grp.modelData.cap }
                        Repeater {
                            model: grp.modelData.rows
                            delegate: RowLayout {
                                id: kr
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s4
                                Text {
                                    Layout.fillWidth: true
                                    text: kr.modelData[0]
                                    elide: Text.ElideRight
                                    color: Theme.swaTextValue
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp
                                }
                                Row {
                                    spacing: Theme.s2
                                    Repeater {
                                        model: String(kr.modelData[1]).split("  ")
                                        delegate: SetKeycap {
                                            required property string modelData
                                            text: modelData
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
