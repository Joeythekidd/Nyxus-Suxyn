pragma ComponentBehavior: Bound
// Nyxus Suxyn — a REMINDER ICE OBJECT. One coming-up plate, not a text row.
//
// The store is a singleton of facts (epoch ms, text, done). This is the
// face a reminder is: opaque elevated body, seam, hover, glacier[0]
// time lens. Magma only the delete mark — toggling
// done is ice.
import QtQuick
import QtQuick.Layouts
import "MenuModel.js" as MenuModel

Item {
    id: face

    property string when: ""
    property string caption: ""
    property bool done: false
    property bool canRemove: true

    signal toggled()
    signal removed()

    Layout.fillWidth: true
    implicitWidth: 240
    implicitHeight: 44
    Layout.preferredHeight: 44
    activeFocusOnTab: true
    Accessible.role: Accessible.ListItem
    Accessible.name: {
        var bits = [face.when, face.caption];
        if (face.done)
            bits.push("done");
        return bits.filter(function (s) { return s && s !== ""; }).join(" · ");
    }

    readonly property color iceElevated: Theme.elevated
    readonly property color iceSeam:     Theme.seamInk
    readonly property color icePeak: Theme.litState[6]
    readonly property color iceHover: Theme.litState[5]
    readonly property color iceFocus: Theme.litState[0]
    readonly property color magmaMark:   Theme.paintLayers.magma[5]

    readonly property bool lit: face.activeFocus
    property bool hovered: false

    // popups-safety: deleting a reminder loses it for good (Reminders.remove), so the x and the Delete
    // key ask first, through the same two-press rule as the menus (MenuModel.confirmStep): the first
    // press arms (the caption asks "Delete this reminder? Press again"), a second, SEPARATE press
    // within 4 s deletes. A double-click, a held Delete, the pointer leaving, focus leaving or the
    // timeout never delete.
    property bool armed: false
    property bool armedByKey: false       // armed from the keyboard: focus leaving ends it, not the pointer
    property real armedAt: 0
    function disarm() {
        rmT.stop();
        face.armed = false;
        face.armedByKey = false;
        face.armedAt = 0;
    }
    function removePress(autoRepeat, byKey) {
        if (autoRepeat || !face.canRemove)
            return;
        face.armedByKey = !!byKey;
        var r = MenuModel.confirmStep(face.armed ? "rm" : "", face.armedAt, "rm", Date.now(), MenuModel.dblMs(Qt.styleHints));
        if (r.verdict !== "act") {
            face.armed = true;
            face.armedAt = r.at;
            rmT.restart();
            return;
        }
        face.disarm();
        face.removed();
    }
    Timer { id: rmT; interval: MenuModel.confirmMs(); onTriggered: face.disarm() }
    onActiveFocusChanged: if (!face.activeFocus) face.disarm()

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
    SeptSlab {
        anchors.fill: parent
        anchors.margins: 1.5
        cornerRadius: 16
        lifted: face.hovered
        seam: false
    }

    Canvas {
        id: plate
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

    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Theme.s4
        anchors.rightMargin: Theme.s4
        spacing: Theme.s3

        Rectangle {
            id: tick
            Layout.preferredWidth: 12
            Layout.preferredHeight: 12
            Layout.alignment: Qt.AlignVCenter
            radius: 6
            color: face.done ? face.iceFocus : "transparent"
            border.width: face.done ? 0 : 1.2
            border.color: face.hovered ? face.iceHover : face.iceSeam
            Accessible.role: Accessible.CheckBox
            Accessible.name: face.done ? qsTr("Mark not done") : qsTr("Mark done")
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: face.toggled() }
        }

        Rectangle {
            visible: face.when !== ""
            Layout.preferredHeight: Math.max(28, whenTxt.implicitHeight + 8)
            Layout.preferredWidth: Math.max(implicitHeight, whenTxt.implicitWidth + 20)
            Layout.alignment: Qt.AlignVCenter
            radius: height / 2
            color: Theme.soften(face.iceFocus, 0.16)
            border.width: 1.6
            border.color: face.iceFocus

            Text {
                renderType: Theme.textCrisp
                id: whenTxt
                anchors.centerIn: parent
                text: face.when
                color: face.icePeak
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tCaption
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            textFormat: Text.PlainText
            text: face.armed ? qsTr("Delete this reminder? Press again") : face.caption
            color: face.armed ? Theme.dangerMi : (face.done ? Theme.swLabel : Theme.swText)
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.strikeout: face.done && !face.armed
            elide: Text.ElideRight
        }

        Text {
            renderType: Theme.textCrisp
            visible: face.canRemove
            Layout.alignment: Qt.AlignVCenter
            text: "×"
            color: (delHov.hovered || face.armed) ? face.magmaMark : Theme.soften(face.magmaMark, 0.72)
            font.pixelSize: Theme.tHead
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Delete reminder")
            KitTip { mx: Theme.mx; hovered: delHov.hovered; text: qsTr("Delete reminder"); alignEnd: true }
            HoverHandler {
                id: delHov
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler { onTapped: face.removePress(false) }
        }
    }

    HoverHandler {
        onHoveredChanged: {
            face.hovered = hovered;
            if (!hovered && face.armed && !face.armedByKey)
                face.disarm();          // the pointer left: the question it asked ends
            plate.requestPaint();
        }
    }

    TapHandler {
        onTapped: face.forceActiveFocus()
    }

    Keys.onReturnPressed: function (e) {
        face.toggled();
        e.accepted = true;
    }
    Keys.onDeletePressed: function (e) {
        if (face.canRemove) {
            face.removePress(e.isAutoRepeat, true);
            e.accepted = true;
        }
    }

    onLitChanged: plate.requestPaint()
    onHoveredChanged: plate.requestPaint()
    onWidthChanged: plate.requestPaint()
    onHeightChanged: plate.requestPaint()
    Component.onCompleted: plate.requestPaint()
}
