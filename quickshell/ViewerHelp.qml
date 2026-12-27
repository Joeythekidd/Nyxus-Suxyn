pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

// Photos' keyboard sheet: every key, grouped, on the same card and veil as AppSheet. Press ? to open
// it, Esc or a click outside to put it away.
// T-0218: on the black glass its name stands in the Board's line round the keys, and each group's name carries the rule.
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
            [qsTr("Save as…"), "Ctrl Shift S"], [qsTr("Leave without saving"), "Esc"],
            [qsTr("Show what is burnt out or crushed"), "J"],
            [qsTr("Retouch brush smaller, larger"), "[  ]"] ] },
        { cap: qsTr("Markup"), rows: [
            [qsTr("Select / pen / marker"), "V  P  M"], [qsTr("Line / arrow / box / oval"), "L  A  R  O"],
            [qsTr("Text / hide"), "T  H"], [qsTr("Thinner / thicker"), "[ ]"],
            [qsTr("Nudge the selected mark"), "← → ↑ ↓"], [qsTr("Copy / delete it"), "Ctrl D  Del"] ] },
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
    // a small window cannot show them all at once: ↑ and ↓ move them, like the wheel
    function scroll(d) { flick.contentY = Math.max(0, Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + d)); }
    Keys.onUpPressed: sh.scroll(-72)
    Keys.onDownPressed: sh.scroll(72)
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
        height: Math.min(parent.height - 2 * Theme.s8, grid.implicitHeight + (edge.on ? 2 * Theme.s5 + edge.inset + 2 * Theme.s5 : 2 * Theme.s6 + head.height + Theme.s5))
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        BoardFrame {
            id: edge
            anchors.fill: parent
            anchors.margins: Theme.s5
            title: qsTr("Keyboard")
            sentence: true; capH: Theme.lhHead
            pool: false
        }
        Text {
            id: head
            visible: !edge.on
            x: Theme.s6; y: Theme.s6
            text: qsTr("Keyboard")
            color: Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
        Flickable {
            id: flick
            anchors.left: parent.left; anchors.right: parent.right
            anchors.top: edge.on ? parent.top : head.bottom; anchors.bottom: parent.bottom
            anchors.margins: edge.on ? Theme.s5 + edge.lead : Theme.s6
            anchors.topMargin: edge.on ? Theme.s5 + edge.inset + Theme.s5 : Theme.s5
            anchors.bottomMargin: edge.on ? Theme.s5 + Theme.s5 : Theme.s6
            clip: true
            contentWidth: width
            contentHeight: grid.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            RowLayout {
                id: grid
                // Each group stands in the column that is shortest so far. In a grid their unlike heights left holes, and the last six
                // keys fell below the sheet's edge at the window's usual size, with nothing to say so (T-0218).
                readonly property var cols: {
                    const n = grid.width > 880 ? 3 : grid.width > 560 ? 2 : 1, out = [], tall = [];
                    for (let i = 0; i < n; i++) { out.push([]); tall.push(0); }
                    for (let g = 0; g < sh.groups.length; g++) {
                        const at = tall.indexOf(Math.min.apply(null, tall));
                        out[at].push(sh.groups[g]);
                        tall[at] += sh.groups[g].rows.length + 2;       // its name and the space before it
                    }
                    return out;
                }
                width: parent.width
                spacing: Theme.s8
                Repeater {
                    model: grid.cols
                    delegate: ColumnLayout {
                        id: col
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.s5
                        Repeater {
                            model: col.modelData
                            delegate: ColumnLayout {
                                id: grp
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                AppCap { Layout.fillWidth: true; label: grp.modelData.cap; ruled: true }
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
                                            wrapMode: Text.WordWrap          // in a small window a long one takes two lines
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
    }
}
