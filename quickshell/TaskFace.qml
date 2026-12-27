pragma ComponentBehavior: Bound
// Nyxus Suxyn — a TASK VIEW ICE OBJECT. One numbered desktop, not a fill chip.
//
// Tasks.qml is the dock model (Bar paints those pins — not this file).
// This is the equivalent surface: Super+Tab desks as ice stones.
// Opaque elevated body, seam, hover, selected glacier[0] lens.
// Magma is not this object — switching a desktop does not destroy.
import QtQuick
import QtQuick.Layouts

Item {
    id: face

    property string reading: ""
    property string caption: ""
    property bool selected: false
    // T-0218, black from the glass: the desktop's name stands in its frame's line, so the tile's one reading is how many
    // windows are on it. It draws no plate of its own; `ringed` is the keyboard's place among the desktops.
    property string figure: ""
    property string unit: ""
    property bool ringed: false

    signal activated()

    implicitWidth: 88
    implicitHeight: 120
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: {
        var bits = [face.reading, face.caption].filter(function (s) {
            return s && s !== "";
        });
        return bits.join(" · ");
    }

    readonly property color iceElevated: Theme.elevated
    readonly property color iceSeam:     Theme.seamInk
    readonly property color icePeak: Theme.swLit6
    readonly property color iceHover: Theme.swLit5
    readonly property color iceFocus: Theme.swLit0

    readonly property bool lit: face.selected || face.activeFocus
    property bool hovered: false

    function _rr(ctx, x, y, w, h, r) {
        r = Math.max(0, Math.min(r, w / 2, h / 2));
        ctx.beginPath();
        ctx.moveTo(x + r, y);
        ctx.arcTo(x + w, y, x + w, y + h, r);
        ctx.arcTo(x + w, y + h, x, y + h, r);
        ctx.arcTo(x, y + h, x, y, r);
        ctx.arcTo(x, y, x + w, y, r);
        ctx.closePath();
    }

    // TRK-3370 — the ground is the widgets' own stack (SetSlab: floor +
    // panelMid paint + swellGround ramp), not a flat iceElevated fill. The
    // Canvas keeps only STATE. seam false: the Canvas draws its own ladder.
    // ROSE: a desktop is a plate: lit when it is the one you are on
    // 12-11 black from the glass: the desktop you are on is the deepest pool + a white point, no rim light
    FocusRing { active: Theme.mxBleed && (face.ringed || face.activeFocus); anchors.fill: parent; z: 3; radius: Theme.r1 }
    MbDot { visible: Theme.mxBleed && face.selected; z: 2; anchors.right: parent.right; anchors.rightMargin: Theme.s4; anchors.verticalCenter: parent.verticalCenter }
    Row {
        visible: Theme.mxBleed
        z: 2
        x: Theme.s4
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s3
        Text {
            id: figT
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: face.figure
            color: Theme.swaText
            font.family: Theme.swaNum
            font.features: ({ "tnum": 1 })
            font.pixelSize: Theme.tDisplay
            font.weight: Theme.swaHeroW(Font.DemiBold)
        }
        Text {
            anchors.baseline: figT.baseline
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: face.unit
            color: Theme.swaTextLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
        }
    }
    Loader { active: Theme.rose && !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: 1; z: 1
        sourceComponent: RimLight { mx: Theme.mx; radius: 16; body: false; on: face.lit; hot: face.hovered; ignite: false; spill: 0.6 } }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent; anchors.margins: 1.5
        sourceComponent: SeptSlab {
            cornerRadius: 16
            lifted: face.hovered
            seam: false
        } }

    Canvas {
        id: plate
        visible: !Theme.rose && !Theme.mxBleed
        anchors.fill: parent
        property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
        onPaint: {
            var ctx = getContext("2d");
            var w = plate.width, h = plate.height;
            ctx.reset();
            if (w < 8 || h < 8)
                return;
            var pad = 1.5;
            var cw = w - 2 * pad;
            var ch = h - 2 * pad;
            var rad = 16;
            if (face.hovered && !face.lit) {
                face._rr(ctx, pad, pad, cw, ch, rad);
                ctx.fillStyle = String(Theme.soften(face.iceHover, 0.10));
                ctx.fill();
            }
            var edge = face.lit ? face.iceFocus
                     : (face.hovered ? face.iceHover : face.iceSeam);
            var lw = face.lit ? 1.8 : (face.hovered ? 1.4 : 1.2);
            face._rr(ctx, pad, pad, cw, ch, rad);
            ctx.lineWidth = lw;
            ctx.strokeStyle = String(edge);
            ctx.stroke();
        }
    }

    ColumnLayout {
        visible: !Theme.mxBleed
        z: Theme.mx ? 2 : 0     // THEME ROLLOUT 12-11: above the lit plate (z 1) - the desktop you are on hid its own number (theme_master off = as before)
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s4
        anchors.topMargin: Theme.s4
        anchors.bottomMargin: Theme.s4
        spacing: Theme.s3

        Item { Layout.fillHeight: true }

        Item {
            visible: face.reading !== ""
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: lensBox.implicitWidth
            Layout.preferredHeight: lensBox.implicitHeight

            Rectangle {
                id: lensBox
                anchors.centerIn: parent
                implicitHeight: Math.max(36, lensTxt.implicitHeight + 12)
                implicitWidth: Math.max(implicitHeight, lensTxt.implicitWidth + 24)
                radius: height / 2
                color: Theme.rose ? Theme.roseBadgeInk : Theme.soften(face.iceFocus, face.lit ? 0.22 : 0.14)
                border.width: Theme.rose ? 1 : 1.6
                border.color: Theme.rose ? (face.lit ? Theme.soften(Theme.roseBlush, 0.55) : Theme.soften(Theme.roseLavender, 0.20)) : face.iceFocus

                Text {
                    renderType: Theme.textCrisp
                    id: lensTxt
                    anchors.centerIn: parent
                    text: face.reading
                    color: face.icePeak
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tTitle
                    font.weight: Font.DemiBold
                }
            }
        }

        Text {
            renderType: Theme.textCrisp
            visible: face.caption !== ""
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            textFormat: Text.PlainText
            text: face.caption
            color: face.lit ? Theme.swText : Theme.swBody
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }

        Item { Layout.fillHeight: true }
    }

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: {
            face.hovered = hovered;
            plate.requestPaint();
        }
    }

    TapHandler {
        onTapped: {
            face.forceActiveFocus();
            face.activated();
        }
    }

    Keys.onReturnPressed: function (e) {
        face.activated();
        e.accepted = true;
    }
    Keys.onSpacePressed: function (e) {
        face.activated();
        e.accepted = true;
    }

    onLitChanged: plate.requestPaint()
    onHoveredChanged: plate.requestPaint()
    onWidthChanged: plate.requestPaint()
    onHeightChanged: plate.requestPaint()
    Component.onCompleted: plate.requestPaint()
}
