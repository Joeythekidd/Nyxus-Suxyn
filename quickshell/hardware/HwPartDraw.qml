pragma ComponentBehavior: Bound
import ".."
import QtQuick
import QtQuick.Layouts

// A PART OF THE MACHINE, DRAWN (T-0246): the thing itself in the strokes of the machine's portrait (SetMachinePortrait),
// not a sign for it. It is a drawing of the kind of part, with what the reading tells laid in it and nothing else:
//   kind    nvme (a stick with its contacts and its screw's notch) · hdd (platter and arm) · ssd (a closed case) · stick (a memory module)
//           gpu (a chip; `own` = with memory of its own round it) · battery
//   frac    how full it is, as the line along its foot; below 0 it is not known and there is no line
//   usage   that line says how much is used (copper); otherwise it is what is there (white)
//   busy    0..1, how brightly the chip's die shines
Item {
    id: pd
    property string kind: "ssd"
    property real frac: -1
    property bool usage: true
    property bool own: false
    property real busy: 0
    property real most: 180                        // it is never drawn higher than this
    readonly property color ink: Theme.mbW
    readonly property real inkBody: Theme.swOffRimA + 0.04
    readonly property real inkPart: Theme.swOffRimA + 0.10
    readonly property real ratio: pd.kind === "nvme" ? 3.3 : pd.kind === "stick" ? 2.3 : pd.kind === "battery" ? 2.6 : pd.kind === "gpu" ? 1.3 : 1.4
    readonly property real size: Math.max(0, Math.min(pd.width / pd.ratio, pd.height, pd.most))
    Layout.fillWidth: true
    Layout.fillHeight: true

    // one piece of it, placed in hundredths of the drawing's width and height
    component Piece: Rectangle {
        id: pc
        required property Item on
        property real px: 0
        property real py: 0
        property real pw: 0
        property real ph: 0
        x: Math.round(pc.on.width * pc.px); y: Math.round(pc.on.height * pc.py)
        width: Math.round(pc.on.width * pc.pw); height: Math.round(pc.on.height * pc.ph)
        radius: Theme.s1
        antialiasing: true
        color: Theme.soften(Theme.mbW, 0.06)
        border.width: 1
        border.color: Theme.soften(Theme.mbW, Theme.swOffRimA + 0.10)
    }

    Item {
        id: art
        width: Math.round(pd.size * pd.ratio); height: Math.round(pd.size)
        anchors.centerIn: parent
        visible: pd.size >= 24
        readonly property real u: art.height

        // the body of a drive on a stick: its outline runs round the half notch of its screw
        Canvas {
            id: board
            visible: pd.kind === "nvme"
            anchors.fill: parent
            readonly property color line: Theme.soften(pd.ink, pd.inkBody)
            readonly property color face: Theme.soften(pd.ink, 0.03)
            onLineChanged: board.requestPaint()
            onFaceChanged: board.requestPaint()
            onVisibleChanged: board.requestPaint()
            onPaint: {
                var c = board.getContext("2d"), w = board.width - 0.5, h = board.height - 0.5, r = Theme.s1, n = Math.round(board.height * 0.13), m = Math.round(board.height / 2);
                c.reset();
                c.beginPath();
                c.moveTo(r, 0.5);
                c.lineTo(w - r, 0.5); c.arcTo(w, 0.5, w, r, r - 0.5);
                c.lineTo(w, m - n); c.arc(w, m, n, -Math.PI / 2, Math.PI / 2, true);
                c.lineTo(w, h - r); c.arcTo(w, h, w - r, h, r - 0.5);
                c.lineTo(r, h); c.arcTo(0.5, h, 0.5, h - r, r - 0.5);
                c.lineTo(0.5, r); c.arcTo(0.5, 0.5, r, 0.5, r - 0.5);
                c.closePath();
                c.fillStyle = board.face; c.fill();
                c.lineWidth = 1; c.strokeStyle = board.line; c.stroke();
            }
        }
        // the body
        Rectangle {
            visible: pd.kind !== "nvme"
            anchors.fill: parent
            anchors.rightMargin: pd.kind === "battery" ? Math.round(art.u * 0.07) : 0
            radius: pd.kind === "nvme" || pd.kind === "stick" ? Theme.s1 : Theme.s3
            antialiasing: true
            color: Theme.soften(pd.ink, 0.03)
            border.width: 1
            border.color: Theme.soften(pd.ink, pd.inkBody)
        }

        // ── a drive on a stick: contacts at one end, its controller and its memory, the half round of its screw at the other
        Repeater {
            model: pd.kind === "nvme" ? 9 : 0
            Rectangle {
                id: pin
                required property int index
                visible: pin.index !== 6                // the key
                x: 1; width: Math.round(art.width * 0.035); height: 1
                y: Math.round(art.u * (0.12 + pin.index * 0.095))
                color: Theme.soften(pd.ink, pd.inkPart)
            }
        }
        Piece { on: art; visible: pd.kind === "nvme"; px: 0.10; py: 0.22; pw: 0.13; ph: 0.42 }
        Piece { on: art; visible: pd.kind === "nvme"; px: 0.29; py: 0.14; pw: 0.26; ph: 0.58 }
        Piece { on: art; visible: pd.kind === "nvme"; px: 0.60; py: 0.14; pw: 0.26; ph: 0.58 }
        // ── a turning disk: the platter, its hub, and the arm over it
        Repeater {
            model: pd.kind === "hdd" ? [0.76, 0.56, 0.20] : []
            Rectangle {
                id: disc
                required property real modelData
                width: Math.round(art.u * disc.modelData); height: width; radius: width / 2; antialiasing: true
                x: Math.round(art.width * 0.40 - width / 2); y: Math.round(art.u * 0.44 - height / 2)
                color: Theme.soften(pd.ink, 0.03); border.width: 1
                border.color: Theme.soften(pd.ink, disc.modelData === 0.56 ? 0.18 : pd.inkPart)
            }
        }
        Item {
            visible: pd.kind === "hdd"
            x: Math.round(art.width * 0.84); y: Math.round(art.u * 0.72)
            Rectangle { x: -width; y: -1; width: Math.round(art.u * 0.52); height: 2; radius: 1; antialiasing: true; color: Theme.soften(pd.ink, pd.inkPart)
                        transformOrigin: Item.Right; rotation: 24 }
            Rectangle { width: Math.round(art.u * 0.13); height: width; radius: width / 2; x: -Math.round(width / 2); y: -Math.round(width / 2); antialiasing: true
                        color: Theme.soften(pd.ink, 0.10); border.width: 1; border.color: Theme.soften(pd.ink, pd.inkPart) }
        }

        // ── a closed drive: its label
        Piece { on: art; visible: pd.kind === "ssd"; px: 0.10; py: 0.14; pw: 0.80; ph: 0.52 }

        // ── a memory module: its chips, and the contacts along its foot with the key between them
        Repeater {
            model: pd.kind === "stick" ? 4 : 0
            Piece { id: ram; required property int index; on: art; px: 0.06 + ram.index * 0.225; py: 0.14; pw: 0.195; ph: 0.50 }
        }
        Repeater {
            model: pd.kind === "stick" ? 32 : 0
            Rectangle {
                id: foot
                required property int index
                visible: foot.index !== 13 && foot.index !== 14
                width: 1; height: Math.round(art.u * 0.11)
                x: Math.round(art.width * (0.05 + foot.index * 0.029)); y: art.height - height - 1
                color: Theme.soften(pd.ink, pd.inkPart)
            }
        }

        // ── a graphics chip: the die, and its own memory round it where it has any
        Repeater {
            model: pd.kind === "gpu" && pd.own ? 4 : 0
            Piece {
                id: vr
                required property int index
                on: art
                px: vr.index < 2 ? 0.07 : 0.80
                py: vr.index % 2 ? 0.52 : 0.20
                pw: 0.13; ph: 0.26
            }
        }
        Piece { id: die; on: art; visible: pd.kind === "gpu"; px: 0.31; py: 0.25; pw: 0.38; ph: 0.50 }
        Rectangle {
            visible: pd.kind === "gpu"
            width: Math.round(die.width * 0.46); height: Math.round(die.height * 0.46); radius: 2; antialiasing: true
            x: die.x + Math.round((die.width - width) / 2); y: die.y + Math.round((die.height - height) / 2)
            color: Theme.soften(pd.ink, 0.14 + 0.66 * Math.max(0, Math.min(1, pd.busy)))
            Behavior on color { ColorAnimation { duration: Theme.durBase } }
        }

        // ── a battery: its pole, and the walls between its cells
        Rectangle {
            visible: pd.kind === "battery"
            width: Math.round(art.u * 0.07); height: Math.round(art.u * 0.34); radius: 2; antialiasing: true
            x: art.width - width; y: Math.round((art.u - height) / 2)
            color: Theme.soften(pd.ink, 0.10); border.width: 1; border.color: Theme.soften(pd.ink, pd.inkBody)
        }
        Repeater {
            model: pd.kind === "battery" ? 3 : 0
            Rectangle {
                id: wall
                required property int index
                width: 1; height: Math.round(art.u * 0.52); y: Math.round(art.u * 0.16)
                x: Math.round((art.width - art.u * 0.07) * (wall.index + 1) / 4)
                color: Theme.soften(pd.ink, 0.18)
            }
        }

        // how full it is: a line along its foot, as in the portrait
        MbBar {
            visible: pd.frac >= 0
            x: Math.round(art.width * 0.08); width: Math.round(art.width * (pd.kind === "battery" ? 0.78 : 0.84))
            height: 3; y: Math.round(art.u * 0.85)
            trackH: 3; knob: false; meter: pd.usage
            value: pd.frac
        }
    }
}
