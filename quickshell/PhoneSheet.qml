// PhoneSheet.qml — phone-hub-1211: the frame every phone sheet sits in (Trust, Import summary, Browse files).
// The same veil, card and keys as AppSheet.qml (the one dialog of the kit): the veil dims the page, the card is the
// ONE glass recipe (StartSlab, floating: floorOn + the token floor, seam), it rises in on Theme.durOpen and takes the
// keyboard while it is up (Esc = close). Only the card's width and its content are the sheet's own:
//     PhoneSheet { shown: …; cardW: 880; title: …; sub: …; glyph: "shieldok"; <content>; footer: [ … ] }
import QtQuick
import QtQuick.Layouts

FocusScope {
    id: sh
    property bool shown: false
    property int cardW: 880
    property string title: ""
    property string sub: ""
    property string glyph: "phone"
    default property alias content: body.data
    property alias footer: foot.data
    property alias footerLead: footLead.data
    readonly property bool hasFooter: foot.children.length > 0 || footLead.children.length > 0
    signal closeRequested()

    anchors.fill: parent
    z: 1000
    visible: sh._p > 0.001
    enabled: sh.shown
    Accessible.role: Accessible.Dialog
    Accessible.name: sh.title
    property real _p: sh.shown ? 1 : 0
    Behavior on _p { NumberAnimation { duration: Theme.durOpen; easing.type: Easing.BezierSpline; easing.bezierCurve: sh.shown ? Theme.curveRise : Theme.curveSink } }
    onShownChanged: if (sh.shown) Qt.callLater(function () { sh.forceActiveFocus(); })
    // A Canvas (every NyxIcon) asked to paint while the sheet was hidden never paints (fence 12-11: blank header
    // and note glyphs). When the sheet shows, ask every Canvas in the card once more.
    onVisibleChanged: if (sh.visible) Qt.callLater(function () { sh._repaint(card, 0); })
    function _repaint(it, d) {
        if (!it || d > 60) return;
        if (typeof it.requestPaint === "function") it.requestPaint();
        var k = it.children;
        if (k) for (var i = 0; i < k.length; i++) sh._repaint(k[i], d + 1);
        if (it.contentItem && it.contentItem !== it) sh._repaint(it.contentItem, d + 1);
    }
    // Esc: each sheet says what Esc means (Keys.onEscapePressed in PhoneTrustSheet / PhoneImportSheet / PhoneFilesSheet)

    Rectangle { anchors.fill: parent; opacity: sh._p; color: Theme.soften(Theme.void_, 0.55) }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: sh.closeRequested()
        onWheel: function (w) { w.accepted = true; }
    }
    Item {
        id: card
        anchors.centerIn: parent
        anchors.verticalCenterOffset: (1 - sh._p) * Theme.openRisePx
        opacity: sh._p
        width: Math.min(parent.width - 2 * Theme.s8, sh.cardW)
        height: Math.min(parent.height - 2 * Theme.s8, col.implicitHeight + 2 * Theme.s8)
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r3; floorOn: true; floorAlpha: Theme.floorAlpha; seam: true }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }
        Flickable {
            id: fl
            anchors.fill: parent
            anchors.margins: Theme.s8
            clip: contentHeight > height
            contentWidth: width
            contentHeight: col.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height
            ColumnLayout {
                id: col
                width: fl.width
                spacing: Theme.s7
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s6
                    PhoneRaised {
                        Layout.preferredWidth: 44; Layout.preferredHeight: 44
                        Layout.alignment: Qt.AlignTop
                        radius: Theme.r1
                        NyxIcon { anchors.centerIn: parent; name: sh.glyph; size: 20; color: Theme.phLight }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: sh.title
                            color: Theme.phT1
                            font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(24); font.weight: Font.Light
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                        PhoneT { visible: sh.sub !== ""; Layout.fillWidth: true; px: 12; tone: 2; text: sh.sub; wrapMode: Text.WordWrap; lineHeightMode: Text.ProportionalHeight; lineHeight: 1.0 }
                    }
                }
                ColumnLayout { id: body; Layout.fillWidth: true; spacing: Theme.s6 }
                Rectangle { visible: sh.hasFooter; Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.mxA(Theme.phInk, 0.06) }
                RowLayout {
                    visible: sh.hasFooter
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    RowLayout { id: footLead; Layout.fillWidth: true; spacing: Theme.s4 }
                    RowLayout { id: foot; spacing: Theme.s4 }
                }
            }
        }
    }
}
