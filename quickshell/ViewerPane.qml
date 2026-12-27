pragma ComponentBehavior: Bound
import QtQuick

// One picture pane for COMPARE: a well, a Flickable, the picture, and a label chip ("B · name"). It has
// its own zoom and pan, and it can be LINKED to the Viewer's main pane, which then drives `fit` / `level`
// from outside and mirrors the pan through `setFrac` / `fracX` / `fracY`. The main pane stays in
// Viewer.qml; this is for the second picture (and for the difference picture).
Item {
    id: pane

    property string source: ""
    property string tag: "B"
    property string name: ""
    property string sub: ""
    property bool busy: false                   // converting
    property string error: ""
    property bool linked: true                  // true: the owner drives fit / level
    property bool fit: true
    property real level: 1
    property bool showWell: true
    property bool chipRight: false
    property real chipY: Theme.s4               // below the floating controls in Photos

    property alias flick: flick
    readonly property real imgW: pic.implicitWidth
    readonly property real imgH: pic.implicitHeight
    readonly property real fitScale: (pane.imgW > 0 && pane.imgH > 0)
        ? Math.min(1, pane.width / pane.imgW, pane.height / pane.imgH) : 1
    property bool ownFit: true
    property real ownLevel: 1
    readonly property bool isFit: pane.linked ? pane.fit : pane.ownFit
    readonly property real curScale: pane.isFit ? pane.fitScale : (pane.linked ? pane.level : pane.ownLevel)
    readonly property bool ready: pic.status === Image.Ready
    readonly property real fracX: flick.contentWidth > flick.width ? flick.contentX / (flick.contentWidth - flick.width) : 0.5
    readonly property real fracY: flick.contentHeight > flick.height ? flick.contentY / (flick.contentHeight - flick.height) : 0.5

    signal wheelZoom(real factor, real cx, real cy)       // asked of the owner while linked
    signal toggleZoom(real cx, real cy)
    signal moved()

    function setFrac(fx, fy) {
        if (flick.contentWidth > flick.width) flick.contentX = Math.max(0, Math.min(1, fx)) * (flick.contentWidth - flick.width);
        if (flick.contentHeight > flick.height) flick.contentY = Math.max(0, Math.min(1, fy)) * (flick.contentHeight - flick.height);
    }
    // zoom about a point of the pane (its own zoom, used while not linked)
    function zoomTo(s, cx, cy) {
        if (!pane.imgW || !pane.imgH) return;
        var ns = Math.max(0.25, Math.min(8, s)), os = pane.curScale;
        if (Math.abs(ns - os) < 0.0001) return;
        var ox = Math.max(0, (flick.width - pane.imgW * os) / 2), oy = Math.max(0, (flick.height - pane.imgH * os) / 2);
        var ix = (flick.contentX + cx - ox) / os, iy = (flick.contentY + cy - oy) / os;
        pane.ownLevel = ns;
        pane.ownFit = false;
        var nx = Math.max(0, (flick.width - pane.imgW * ns) / 2), ny = Math.max(0, (flick.height - pane.imgH * ns) / 2);
        flick.contentX = Math.max(0, Math.min(flick.contentWidth - flick.width, ix * ns + nx - cx));
        flick.contentY = Math.max(0, Math.min(flick.contentHeight - flick.height, iy * ns + ny - cy));
    }

    RoseFace {
        asWell: true; roseRadius: Theme.rPlate; poolA: 0.15
        visible: pane.showWell
        anchors.fill: parent
        radius: Theme.r2
        color: Theme.soften(Theme.swaVoid, 0.55)
        border.width: Theme.hair
        border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
    }
    Flickable {
        id: flick
        anchors.fill: parent
        clip: true
        visible: pane.source.length > 0 && pane.error.length === 0
        contentWidth: Math.max(width, holder.width)
        contentHeight: Math.max(height, holder.height)
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentWidth > width || contentHeight > height
        onContentXChanged: pane.moved()
        onContentYChanged: pane.moved()
        Item {
            id: holder
            width: pic.width
            height: pic.height
            x: Math.max(0, (flick.width - width) / 2)
            y: Math.max(0, (flick.height - height) / 2)
            Image {
                id: pic
                source: pane.source
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                cache: true
                smooth: true
                autoTransform: true
                width: pic.implicitWidth > 0 ? pic.implicitWidth * pane.curScale : pane.width
                height: pic.implicitHeight > 0 ? pic.implicitHeight * pane.curScale : pane.height
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: function (e) {
            var f = Math.pow(1.0012, e.angleDelta.y);
            if (pane.linked) pane.wheelZoom(f, e.x, e.y);
            else pane.zoomTo(pane.curScale * f, e.x, e.y);
        }
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onDoubleTapped: function (p) {
            if (pane.linked) pane.toggleZoom(p.position.x, p.position.y);
            else if (pane.isFit) pane.zoomTo(1, p.position.x, p.position.y);
            else { pane.ownFit = true; flick.contentX = 0; flick.contentY = 0; }
        }
    }

    // converting / cannot-open / waiting
    Text {
        visible: pane.busy || pane.error.length > 0 || pane.source.length === 0
        anchors.centerIn: parent
        width: Math.min(pane.width - 48, 360)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: pane.error.length ? pane.error : (pane.busy ? qsTr("Converting…") : qsTr("Pick a second picture"))
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        renderType: Theme.textCrisp
    }

    // the label chip: which picture this is
    Rectangle { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.78); SwaPool {}
        visible: pane.name.length > 0
        x: pane.chipRight ? pane.width - width - Theme.s4 : Theme.s4
        y: pane.chipY
        width: Math.min(pane.width - 2 * Theme.s4, chipRow.implicitWidth + 2 * Theme.s4)
        height: chipRow.implicitHeight + 2 * Theme.s2
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.78)
        Row {
            id: chipRow
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 2 * Theme.s4)
            spacing: Theme.s3
            Text {
                text: pane.tag
                color: Theme.swaAccInk
                font.family: Theme.swaNum; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                font.weight: Font.DemiBold
                renderType: Theme.textCrisp
            }
            Text {
                textFormat: Text.PlainText
                text: pane.name + (pane.sub.length ? "  ·  " + pane.sub : "")
                width: Math.min(implicitWidth, pane.width - 100)
                elide: Text.ElideMiddle
                color: Theme.swaTextValue
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption + 1
                renderType: Theme.textCrisp
            }
        }
    }
}
