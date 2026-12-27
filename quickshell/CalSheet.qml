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
// T-0218: under the black glass what the sheet is stands in the Board's frame (AskFrame.qml), its rows inside. `foot` is
// the row of answers when it is the last thing in the form: it stands under the frame, as in every sheet that asks.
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
    property Item foot: null

    signal cancelled()
    signal closed()

    anchors.fill: parent
    visible: _p > 0.001
    enabled: sh.shown
    z: 1000
    property real _p: shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }

    // the answers: out to the frame's own edges, and clear of its foot
    Binding { target: sh.foot; property: "Layout.leftMargin"; value: -card.side; when: sh.foot !== null }
    Binding { target: sh.foot; property: "Layout.rightMargin"; value: -card.side; when: sh.foot !== null }
    Binding { target: sh.foot; property: "Layout.topMargin"; value: Theme.s5; when: sh.foot !== null && asked.on }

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
        height: Math.min(parent.height - 2 * Theme.s5, col.implicitHeight + 2 * card.edge)
        readonly property int edge: asked.on ? Theme.s5 : Theme.s6
        readonly property int side: asked.on ? Theme.s6 : 0          // the rows' own margin inside the frame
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
            anchors.margins: card.edge
            clip: true
            contentWidth: width
            contentHeight: col.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height

            AskFrame {
                id: asked
                width: parent.width
                height: sh.foot ? Math.max(0, body.y + sh.foot.y - Theme.s4) : col.height
                question: sh.title
                more: true
            }
            ColumnLayout {
                id: col
                width: parent.width
                spacing: Theme.s4

                Item { visible: asked.on; Layout.preferredHeight: asked.inLine ? asked.inset - Theme.s2 : Theme.s3 }      // under the line
                Text {
                    visible: !asked.inLine
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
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
                    Layout.topMargin: asked.inLine ? 0 : -Theme.s2
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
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
                    Layout.leftMargin: card.side; Layout.rightMargin: card.side
                    Layout.bottomMargin: asked.on && !sh.foot ? Theme.s6 : 0          // the frame's own foot
                    spacing: Theme.s4
                }
            }
        }
    }
}
