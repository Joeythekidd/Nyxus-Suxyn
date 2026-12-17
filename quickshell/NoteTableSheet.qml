// Nyxus Suxyn — NOTE TABLE SHEET. "Insert table": pick rows and columns with the steppers (or the keys) and see
// the grid you will get before it goes into the note. Esc cancels, Enter inserts.
//     NoteTableSheet { id: ts; onInsert: function (r, c) { ... } }     ts.open()
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: sh

    property bool shown: false
    property int rows: 3
    property int cols: 3
    signal insert(int rows, int cols)
    signal closed()

    anchors.fill: parent
    z: 1000
    visible: _p > 0.001
    enabled: sh.shown
    Accessible.role: Accessible.Dialog
    Accessible.name: qsTr("Insert a table")
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    function open() { sh.shown = true; Qt.callLater(function () { sh.forceActiveFocus(); }); }
    function close() { sh.shown = false; sh.closed(); }
    function go() { sh.insert(sh.rows, sh.cols); sh.close(); }

    Keys.onEscapePressed: function (ev) { sh.close(); ev.accepted = true; }
    Keys.onPressed: function (ev) {
        if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) sh.go();
        else if (ev.key === Qt.Key_Up) sh.rows = Math.min(30, sh.rows + 1);
        else if (ev.key === Qt.Key_Down) sh.rows = Math.max(2, sh.rows - 1);
        else if (ev.key === Qt.Key_Right) sh.cols = Math.min(10, sh.cols + 1);
        else if (ev.key === Qt.Key_Left) sh.cols = Math.max(1, sh.cols - 1);
        ev.accepted = true;
    }

    Rectangle { anchors.fill: parent; opacity: sh._p; color: Theme.soften(Theme.swaVoid, 0.55) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: sh.close(); onWheel: function (w) { w.accepted = true; } }

    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, Theme.wDialog)
        height: col.implicitHeight + 2 * Theme.s6
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        ColumnLayout {
            id: col
            anchors.fill: parent
            anchors.margins: Theme.s6
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                text: qsTr("Insert a table")
                color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
            }
            RowLayout {
                spacing: Theme.s6
                Stepper { label: qsTr("Rows"); decTip: qsTr("Fewer rows"); incTip: qsTr("More rows"); value: sh.rows; lo: 2; hi: 30; onEdited: function (v) { sh.rows = v; } }
                Stepper { label: qsTr("Columns"); decTip: qsTr("Fewer columns"); incTip: qsTr("More columns"); value: sh.cols; lo: 1; hi: 10; onEdited: function (v) { sh.cols = v; } }
            }
            // the preview: the header row is the tinted one, as it will read
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 96
                RoseFace {
                    plain: true; asWell: true; roseRadius: Theme.rPlate
                    anchors.fill: parent
                    radius: Theme.r2
                    color: Theme.soften(Theme.swaVoid, 0.5)
                    border.width: 1
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                Grid {
                    anchors.fill: parent
                    anchors.margins: Theme.s3
                    columns: sh.cols
                    spacing: 2
                    Repeater {
                        model: Math.min(sh.rows, 6) * sh.cols
                        delegate: Rectangle { property color swaInk: head ? Theme.swaFill(Theme.swaAccFill, 0.30) : Theme.swaFill(Theme.swaWashInk, 0.07); SwaPool {}
                            required property int index
                            readonly property bool head: index < sh.cols
                            width: (parent.width - (sh.cols - 1) * 2) / sh.cols
                            height: (parent.height - (Math.min(sh.rows, 6) - 1) * 2) / Math.min(sh.rows, 6)
                            radius: 2
                            color: Theme.mxBleed ? "transparent" : head ? Theme.soften(Theme.swaAccFill, 0.30) : Theme.soften(Theme.swaWashInk, 0.07)
                        }
                    }
                }
            }
            Text {
                renderType: Theme.textCrisp
                text: qsTr("%1 columns, %2 rows including the header. Arrow keys change the size.").arg(sh.cols).arg(sh.rows)
                color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Item { Layout.fillWidth: true }
                SetButton { text: qsTr("Cancel"); ghost: true; onClicked: sh.close() }
                SetButton { text: qsTr("Insert"); onClicked: sh.go() }
            }
        }
    }

    component Stepper: RowLayout {
        id: st
        property string label: ""
        property string decTip: ""
        property string incTip: ""
        property int value: 3
        property int lo: 1
        property int hi: 10
        signal edited(int v)
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: st.label
            color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody
        }
        SetButton { small: true; ghost: true; text: "−"; tip: st.decTip; enabled: st.value > st.lo; onClicked: st.edited(st.value - 1) }
        Text {
            renderType: Theme.textCrisp
            Layout.preferredWidth: 26
            horizontalAlignment: Text.AlignHCenter
            text: String(st.value)
            color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
        }
        SetButton { small: true; ghost: true; text: "+"; tip: st.incTip; enabled: st.value < st.hi; onClicked: st.edited(st.value + 1) }
    }
}
