import QtQuick
import QtQuick.Layouts

// ── CALENDAR · A SHEET WITH ROOM FOR A FORM ─────────────────────────────────
// AppSheet is for a question (title, a line of body, up to three buttons). The
// calendar's export, import, calendar and preference sheets are small FORMS:
// they need rows of their own, so this is AppSheet's card — the same veil,
// the same StartSlab at r3, the same GlassEdge lip and rise — with a default
// slot for the form and the buttons left to the caller.
//
//     CalSheet {
//         shown: win.exOpen
//         title: qsTr("Export")
//         onCancelled: win.exOpen = false
//         ...form rows...
//     }
//
// Esc closes (`cancelled()`), a click on the veil closes, nothing behind it
// takes a key while it is up. `closed()` fires when it has gone, so the window
// can take its keys back. Wider than a dialog: `cardW` (default 480).
FocusScope {
    id: sh

    property bool shown: false
    property string title: ""
    property string subtitle: ""
    property int cardW: 480
    default property alias content: body.data

    signal cancelled()
    signal closed()

    anchors.fill: parent
    visible: _p > 0.001
    enabled: sh.shown
    z: 1000
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    onShownChanged: {
        if (sh.shown) Qt.callLater(function () { sh.forceActiveFocus(); });
        else sh.closed();
    }

    Keys.onEscapePressed: function (ev) { sh.cancelled(); ev.accepted = true; }

    Rectangle {
        anchors.fill: parent
        radius: Theme.r1
        opacity: sh._p
        color: Theme.soften(Theme.swaVoid, 0.55)
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: sh.cancelled()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, sh.cardW)
        height: Math.min(parent.height - 2 * Theme.s5, col.implicitHeight + 2 * Theme.s6)
        StartSlab {
            anchors.fill: parent
            cornerRadius: Theme.r3
            floorOn: true
            floorAlpha: Theme.floorAlpha
            seam: true
        }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

        Flickable {
            anchors.fill: parent
            anchors.margins: Theme.s6
            clip: true
            contentWidth: width
            contentHeight: col.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            ColumnLayout {
                id: col
                width: parent.width
                spacing: Theme.s4

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: sh.title
                    color: Theme.swaTextValue
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: sh.subtitle.length > 0
                    Layout.fillWidth: true
                    Layout.topMargin: -Theme.s2
                    textFormat: Text.PlainText
                    text: sh.subtitle
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    wrapMode: Text.WordWrap
                }
                ColumnLayout {
                    id: body
                    Layout.fillWidth: true
                    spacing: Theme.s4
                }
            }
        }
    }
}
