pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell

// The 100 % loupe of the Detail section: the picture's own pixels round one place, one for one, with the edit on
// them (Detail from the helper, light and colour from the same shader as the big picture). Sharpening, noise and
// grain are judged here; the big picture shows the whole at the window's size. Drag it to look somewhere else, or
// press on the big picture. While the original is held (\ or the eye) it shows the place without Detail.
Item {
    id: lp
    required property var ed
    property var link: null
    property bool peek: false
    property int rot: 0                // the window's quarter turns and mirror, so the loupe stands as the picture does
    property bool flipH: false
    property bool flipV: false
    readonly property real dpr: Theme.dpr > 0 ? Theme.dpr : 1
    readonly property bool turned: lp.rot === 90 || lp.rot === 270
    implicitHeight: 168
    function tell() {
        if (!lp.link) return;
        lp.link.loupeW = Math.max(16, Math.round((lp.turned ? lp.height : lp.width) * lp.dpr));
        lp.link.loupeH = Math.max(16, Math.round((lp.turned ? lp.width : lp.height) * lp.dpr));
    }
    onWidthChanged: lp.tell()
    onHeightChanged: lp.tell()
    onTurnedChanged: lp.tell()
    onLinkChanged: lp.tell()
    Component.onCompleted: lp.tell()
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("The picture at 100 %, with the edit")

    Rectangle {
        id: frame
        anchors.fill: parent
        radius: Theme.r2
        color: "#0b0b0d"
        border.width: 1
        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
        // the picture is cut by a plain box set in from the frame: far enough that its square corners stay inside the arc
        Item {
            anchors.fill: parent
            anchors.margins: Math.ceil(Theme.r2 * 0.3) + 1
            clip: true
            Item {
                id: turnBox
                anchors.centerIn: parent
                width: lp.turned ? parent.height : parent.width
                height: lp.turned ? parent.width : parent.height
                rotation: lp.rot
                transform: Scale { origin.x: turnBox.width / 2; origin.y: turnBox.height / 2; xScale: lp.flipH ? -1 : 1; yScale: lp.flipV ? -1 : 1 }
                Image {
                    id: img
                    anchors.centerIn: parent
                    width: implicitWidth / lp.dpr
                    height: implicitHeight / lp.dpr
                    source: !lp.link ? "" : lp.peek ? lp.link.plainUrl : lp.link.loupeUrl
                    cache: false
                    asynchronous: false
                    smooth: false
                    mipmap: false
                    layer.enabled: !!lp.ed && lp.ed.toned && !lp.peek
                    layer.effect: PhotoEditTone { ed: lp.ed }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property real px: 0
            property real py: 0
            onPressed: function (m) { px = m.x; py = m.y; }
            onPositionChanged: function (m) {
                if (!lp.link || lp.link.fullW <= 0) return;
                var dx = (m.x - px) * lp.dpr, dy = (m.y - py) * lp.dpr, t;
                px = m.x; py = m.y;
                // back through the turn and the mirror into the picture's own directions
                if (lp.rot === 90) { t = dx; dx = dy; dy = -t; } else if (lp.rot === 180) { dx = -dx; dy = -dy; } else if (lp.rot === 270) { t = dx; dx = -dy; dy = t; }
                if (lp.flipH) dx = -dx;
                if (lp.flipV) dy = -dy;
                lp.ed.loupeX = Math.max(0, Math.min(1, lp.ed.loupeX - dx / lp.link.fullW));
                lp.ed.loupeY = Math.max(0, Math.min(1, lp.ed.loupeY - dy / lp.link.fullH));
            }
        }
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: Theme.s2
            width: tag.implicitWidth + Theme.s3
            height: tag.implicitHeight + Theme.s1
            radius: height / 2
            color: Qt.rgba(0, 0, 0, 0.55)
            Text {
                id: tag
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: lp.peek ? qsTr("100 % · original") : (lp.ed.detailBusy ? qsTr("100 % · working…") : qsTr("100 %"))
                color: "#ffffff"
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
            }
        }
    }
}
