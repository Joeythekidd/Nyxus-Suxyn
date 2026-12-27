// StoreLightbox — a screenshot at full size over the window. Left / Right (or
// the side arrows, or the wheel) step through, Esc or a click outside closes.
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

Item {
    id: lb
    property var store: null
    readonly property var s: lb.store
    readonly property var shot: lb.s && lb.s.lightboxAt >= 0 && lb.s.lightboxAt < lb.s.detailShots.length ? lb.s.detailShots[lb.s.lightboxAt] : null
    readonly property int n: lb.s ? lb.s.detailShots.length : 0
    onShotChanged: if (lb.shot && !lb.shot.path && lb.s) lb.s.fetchShot(lb.s.lightboxAt)
    function step(d) { if (lb.n > 0) lb.s.lightboxAt = (lb.s.lightboxAt + d + lb.n) % lb.n; }

    Rectangle { anchors.fill: parent; color: Theme.soften(Theme.swaVoid, 0.92) }
    TapHandler { onTapped: lb.s.lightboxAt = -1 }
    WheelHandler { acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad; property real acc: 0; onWheel: function (ev) { acc += ev.angleDelta.y; if (Math.abs(acc) < 120) return; var down = acc < 0; acc = 0; lb.step(down ? 1 : -1); } }

    Image {
        id: big
        anchors.fill: parent
        anchors.margins: Theme.s10
        anchors.bottomMargin: Theme.s10 + 40
        source: lb.shot && lb.shot.path ? "file://" + lb.shot.path : ""
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
        TapHandler { onTapped: lb.step(1) }
    }
    Text {
        renderType: Theme.textCrisp
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s8
        textFormat: Text.PlainText
        text: (lb.shot && lb.shot.caption ? lb.shot.caption + "   ·   " : "") + (lb.s ? (lb.s.lightboxAt + 1) + " / " + lb.n : "")
        color: Theme.swaTextMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
    }
    Repeater {
        model: [{ d: -1, x: 0 }, { d: 1, x: 1 }]
        delegate: Item {
            id: arrow
            required property var modelData
            visible: lb.n > 1
            width: 48; height: 48
            anchors.verticalCenter: parent.verticalCenter
            x: arrow.modelData.x === 0 ? Theme.s6 : lb.width - width - Theme.s6
            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: ah.hovered
                anchors.fill: parent; radius: Theme.rFull
                color: Theme.soften(Theme.swaElevated, ah.hovered ? 0.95 : 0.75)
                border.width: Theme.hair; border.color: Theme.soften(Theme.swaSeamInk, ah.hovered ? Theme.aFocus : 0.5)
            }
            SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "chev"; size: 18; color: Theme.swaText; rotation: arrow.modelData.d < 0 ? 180 : 0 }
            HoverHandler { id: ah; cursorShape: Qt.PointingHandCursor }
            TapHandler { id: rfTap1; onTapped: lb.step(arrow.modelData.d) }
        }
    }
    AppGhost {
        anchors.right: parent.right; anchors.top: parent.top; anchors.margins: Theme.s6
        icon: "x"
        onTapped: lb.s.lightboxAt = -1
    }
}
