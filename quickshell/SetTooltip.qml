import QtQuick

// SetTooltip — the instrument-family tooltip (v2, 2026-11-25): 28 tall, cut 4,
// 12/16 body text, optional key-cap (`kbd`) and a 4 px pointer. Pure drawing:
// place it where you need it (above / below / right of its anchor).
//   text   body            kbd    optional shortcut shown as a key-cap
//   side   "above" (pointer down, default) · "below" · "right" (pointer left)
Item {
    id: tp
    // THEME ROLLOUT 2a: opt-in master look (surfaces pass Theme.mx; bar / lock / greeter leave it false = today)
    property bool mx: false
    property string text: ""
    property string kbd: ""
    property string side: "above"
    property bool alignEnd: false          // the tip is right-aligned with its control: the pointer goes with it
    implicitWidth: Theme.up4(row.implicitWidth + 2 * Theme.s5)
    implicitHeight: Theme.instTipH

    // 12-11 BLACK FROM THE GLASS (sw-shell-1211): a tooltip is a small deep pool (spec .tip): no edge, no pointer
    MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "deep"; radius: 8; wear: false; reading: false }
    // T-0218: and the family's wine hairline round it, so a tip has an edge of its own over whatever it lands on
    Rectangle { visible: Theme.mxBleed; anchors.fill: parent; radius: 8; antialiasing: true; color: "transparent"
        border.width: Theme.hair; border.color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
    // the shortcut, key by key ("Ctrl+Shift+N" is three keys; the last key may be "+" itself)
    readonly property var keys: {
        var s = String(tp.kbd), out = [];
        if (s === "") return out;
        if (s === "+") return ["+"];
        if (/\+\+$/.test(s)) { out = s.slice(0, -2).split("+"); out.push("+"); }
        else out = s.split("+");
        return out.map(function (k) { return k.trim(); }).filter(function (k) { return k !== ""; });
    }
    Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
        sourceComponent: SetEtch { mx: tp.mx
            cut: 4
            fill: FaceKit.a(Theme.rose ? (tp.mx ? Theme.matteControl : Theme.keepMatteControl) : (tp.mx ? Theme.elevated : Theme.keepElevated), 0.96)
            edge: Theme.rose ? (tp.mx ? Theme.matteHairline : Theme.keepMatteHairline) : undefined
            edgeTop: (tp.mx ? FaceKit.instEdgeSide : FaceKit.keepInstEdgeSide)
            edgeBottom: (tp.mx ? FaceKit.instEdgeSide : FaceKit.keepInstEdgeSide)
        } }
    // pointer: 8 x 4 triangle in the edge colour
    Loader { readonly property bool horiz: tp.side === "right"; active: !Theme.mxBleed; visible: active; width: horiz ? 4 : 8; height: horiz ? 8 : 4; x: horiz ? -4 : tp.alignEnd && Theme.rose ? tp.width - 20 : 12; y: horiz ? 10 : tp.side === "below" ? -4 : tp.height
        sourceComponent: Canvas {
            id: ptr
            readonly property bool horiz: tp.side === "right"
            property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
            onPaint: {
                var c = getContext("2d"); c.reset(); c.fillStyle = Theme.rose ? (tp.mx ? Theme.matteControl : Theme.keepMatteControl) : (tp.mx ? FaceKit.instEdgeSide : FaceKit.keepInstEdgeSide);
                c.beginPath();
                if (horiz) { c.moveTo(width, 0); c.lineTo(width, height); c.lineTo(0, height / 2); }
                else if (tp.side === "below") { c.moveTo(width / 2, 0); c.lineTo(width, height); c.lineTo(0, height); }
                else { c.moveTo(0, 0); c.lineTo(width, 0); c.lineTo(width / 2, height); }
                c.closePath(); c.fill();
            }
        } }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: tp.text
            font.family: Theme.fUi
            font.pixelSize: Theme.instTCap
            font.weight: Font.Medium
            color: Theme.mxBleed ? Theme.mbW : (tp.mx ? FaceKit.text : FaceKit.keepText)
        }
        Row {
            visible: Theme.mxBleed && tp.kbd !== ""
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.s2
            Repeater { model: Theme.mxBleed ? tp.keys : []
                SetKeycap { required property var modelData; text: modelData } }
        }
        Item {
            visible: !Theme.mxBleed && tp.kbd !== ""
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: kb.implicitWidth + 2 * Theme.s2
            implicitHeight: 20
            width: implicitWidth; height: implicitHeight
            Rectangle { anchors.fill: parent; radius: Theme.rose ? 4 : 0; color: "transparent"; border.width: Theme.mxBleed ? 0 : Theme.hair
                border.color: Theme.soften((tp.mx ? Theme.weave : Theme.keepWeave), 0.55) }     // copper weave: the key-cap hairline
            Text {
                renderType: Theme.textCrisp
                id: kb
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: tp.kbd
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.8
                color: Theme.mxBleed ? Theme.mbT2 : FaceKit.instDim
            }
        }
    }
}
