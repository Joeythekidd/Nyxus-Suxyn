pragma ComponentBehavior: Bound
// ShotCountdownCard — the face of the delay countdown: a disc with the seconds left and a ring that runs down.
// A plain Item so it can be rendered on its own (the harness cannot show a layer surface); ShotCountdown puts
// it in a PanelWindow above everything.
import QtQuick

Item {
    id: cd
    implicitWidth: 232
    implicitHeight: 248

    property int seconds: 0
    property int total: 3
    property string label: ""
    signal cancelled()
    property real frac: cd.total > 0 ? Math.max(0, Math.min(1, cd.seconds / cd.total)) : 0
    Behavior on frac { NumberAnimation { duration: 900; easing.type: Easing.Linear } }


    StartSlab {
        id: card
        anchors.fill: parent
        cornerRadius: Theme.r3
        level: 2
        floorOn: true
        ground: Theme.elevated
    }

    // T-0218: what is about to be taken, in the wine line when it fits there
    AskFrame { id: askF; anchors.fill: parent; anchors.margins: Theme.s5; question: cd.label; more: true }

    Item {
        id: dial
        width: 148
        height: 148
        x: Math.round((parent.width - width) / 2)
        y: askF.inLine ? Theme.s5 + askF.inset + Theme.s3 : Theme.s8

        Canvas {
            id: arc
            anchors.fill: parent
            canvasSize: Qt.size(148, 148)
            renderTarget: Canvas.Image
            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var d = Theme.dpr, S = 148 * d, w = Math.max(3, Math.round(5 * d));
                ctx.scale(1 / d, 1 / d);
                ctx.lineWidth = w;
                ctx.lineCap = "round";
                ctx.strokeStyle = Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.boardLineA) : Theme.soften(Theme.washDim, Theme.aRim);
                ctx.beginPath(); ctx.arc(S / 2, S / 2, S / 2 - w, 0, Math.PI * 2, false); ctx.stroke();
                if (cd.frac > 0.001) {
                    ctx.strokeStyle = Theme.mxBleed ? Theme.meterCopper : Theme.weaveGlow;     // copper weave: the live countdown ring
                    ctx.beginPath();
                    ctx.arc(S / 2, S / 2, S / 2 - w, -Math.PI / 2, -Math.PI / 2 + Math.PI * 2 * cd.frac, false);
                    ctx.stroke();
                }
            }
            Connections {
                target: cd
                function onFracChanged() { arc.requestPaint(); }
            }
            Connections { target: Theme; function onLookMagmaChanged() { arc.requestPaint() } }
            Component.onCompleted: arc.requestPaint()
        }
        Text {
            anchors.centerIn: parent
            text: String(cd.seconds)
            color: Theme.swText
            font.family: Theme.fUiTitle
            font.pixelSize: 76
            font.weight: Theme.swaHeroW(Font.DemiBold)
            font.features: ({ "tnum": 1 })
            renderType: Theme.textCrisp
        }
    }
    Text {
        x: 0
        width: parent.width
        y: dial.y + dial.height + Theme.s5
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        visible: !askF.inLine
        text: cd.label
        color: Theme.swText
        font.family: Theme.fUi
        font.pixelSize: Theme.tBody
        font.weight: Font.Medium
        renderType: Theme.textCrisp
    }
    Text {
        x: 0
        width: parent.width
        y: dial.y + dial.height + Theme.s5 + (askF.inLine ? 0 : Theme.tBody + Theme.s4)
        horizontalAlignment: Text.AlignHCenter
        text: qsTr("Click to cancel")
        color: Theme.swBody
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption + 1
        renderType: Theme.textCrisp
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: cd.cancelled() }
}
