pragma ComponentBehavior: Bound
// SetMachinePortrait.qml - settings-centrepieces-1212: THE PORTRAIT, the centre-piece of Settings > About.
//
// The machine drawn open, seen from above, with its parts where they sit and a label for each: what it is,
// and what it is doing right now. A laptop shows its lid and deck (and its battery); a desktop shows its case.
// Point at a label and its part lights up; a label with somewhere to go opens that page.
// It only shows: every figure is handed in by the page. Drawn ON the page's one glass surface, in white.
//   tower    draw a desktop case instead of a laptop
//   parts    { display, cpu, gpu, net, mem, disk, battery }, each { value, sub, frac (0..1, or -1 for no bar), link }
//            a part that is missing or has no value is left out, label and drawing both
import QtQuick
import QtQuick.Layouts

Item {
    id: pt
    property bool tower: false
    property var parts: ({})
    signal opened(string link)

    // readable-dark-1212: nothing here is a dark thing in a dark place. The machine's outline and each part hold 3:1 on
    // the glass (the OFF switch's rim is the yardstick); only inner detail (bezel, shelf lines) is allowed to be quieter.
    // T-0175: the machine and its parts in their signs' colours; a colour at a white line's strength would sink into the black
    readonly property color shell: Theme.mbW
    function tint(c, a) { return Theme.soften(c, c.hsvSaturation > 0 ? Math.min(1, a * 2.2) : a); }
    readonly property real inkBody: Theme.swOffRimA + 0.04
    readonly property real inkPart: Theme.swOffRimA + 0.10
    readonly property real inkLead: Theme.swOffRimA - 0.06
    readonly property real inkDetail: 0.18
    property string hot: ""                                  // the part pointed at
    // hw-hero-1212: `labels: false` = the drawing alone, 320 x 264, for a host that brings its own labels (Hardware's
    // live tiles). The parts then answer the pointer themselves (they light, and a click opens their link), and the
    // host can light one from outside with `point`.
    property bool labels: true
    property string point: ""
    function rowOf(id) { var g = pt.lay[id]; return g ? g.row : -1; }
    function edgeOf(id, side) { var g = pt.lay[id]; return !g ? -1 : side === "l" ? g.x : g.x + g.w; }
    readonly property int drawW: 320
    readonly property int drawH: 264
    readonly property int gap: 22
    readonly property int labelW: Math.max(120, Math.min(260, Math.round((pt.width - pt.drawW) / 2 - pt.gap - Theme.s6)))
    readonly property bool hasBattery: !pt.tower && pt.has("battery")
    function has(id) { var p = pt.parts[id]; return !!p && p.value !== undefined && String(p.value) !== ""; }
    function part(id) { return pt.parts[id] || ({}); }

    // where each part sits in the drawing (x, y, w, h), which side its label is on, and the height of its row
    readonly property var lay: pt.tower ? ({
        "display": { x: 100, y: 34,  w: 14,  h: 24, side: "l", row: 46 },
        "net":     { x: 206, y: 34,  w: 14,  h: 24, side: "r", row: 46 },
        "cpu":     { x: 116, y: 100, w: 34,  h: 34, side: "l", row: 117 },
        "mem":     { x: 164, y: 100, w: 40,  h: 34, side: "r", row: 117 },
        "gpu":     { x: 112, y: 176, w: 60,  h: 16, side: "l", row: 184 },
        "disk":    { x: 164, y: 214, w: 40,  h: 26, side: "r", row: 227 }
    }) : ({
        "display": { x: 30,  y: 0,   w: 260, h: 120, side: "l", row: 46 },
        "net":     { x: 268, y: 36,  w: 14,  h: 20, side: "r", row: 46 },
        "cpu":     { x: 26,  y: 146, w: 30,  h: 30, side: "l", row: 161 },
        "mem":     { x: 238, y: 149, w: 56,  h: 24, side: "r", row: 161 },
        "gpu":     { x: 26,  y: 214, w: 30,  h: 30, side: "l", row: 229 },
        "disk":    { x: 238, y: 216, w: 56,  h: 26, side: "r", row: 229 },
        "battery": { x: 84,  y: 188, w: 152, h: 36, side: "b", row: 264 }
    })
    readonly property var names: ({ "display": qsTr("Display"), "cpu": qsTr("Processor"), "gpu": qsTr("Graphics"), "net": qsTr("Network"),
                                    "mem": qsTr("Memory"), "disk": qsTr("Storage"), "battery": qsTr("Battery") })

    Layout.fillWidth: true
    implicitHeight: pt.labels ? Theme.s6 + pt.drawH + (pt.hasBattery ? 74 : Theme.s5) + Theme.s4 : pt.drawH
    Accessible.role: Accessible.Pane
    Accessible.name: qsTr("This machine, drawn with its parts")

    Item {
        id: draw
        width: pt.drawW; height: pt.drawH
        x: Math.round((pt.width - pt.drawW) / 2); y: pt.labels ? Theme.s6 : 0

        // ── the body ──
        // laptop: the lid (its screen) above, the deck below
        Rectangle { visible: !pt.tower; x: 30; y: 0; width: 260; height: 120; radius: Theme.r1; color: "transparent"; antialiasing: true
                    border.width: 1; border.color: pt.tint(pt.shell, pt.hot === "display" || pt.point === "display" ? 0.80 : pt.inkBody) }
        Rectangle { visible: !pt.tower; x: 39; y: 9; width: 242; height: 102; radius: Theme.s2; color: pt.tint(pt.shell, pt.hot === "display" || pt.point === "display" ? 0.09 : 0.04); antialiasing: true
                    border.width: 1; border.color: pt.tint(pt.shell, pt.inkDetail) }
        Rectangle { visible: !pt.tower; x: 44; y: 124; width: 232; height: 2; radius: 1; color: pt.tint(pt.shell, pt.inkBody) }
        Rectangle { visible: !pt.tower; x: 10; y: 132; width: 300; height: 132; radius: Theme.r1; color: "transparent"; antialiasing: true
                    border.width: 1; border.color: pt.tint(pt.shell, pt.inkBody) }
        // desktop: the case, and the ports on its top edge
        Rectangle { visible: pt.tower; x: 90; y: 20; width: 140; height: 244; radius: Theme.r1; color: "transparent"; antialiasing: true
                    border.width: 1; border.color: pt.tint(pt.shell, pt.inkBody) }
        Rectangle { visible: pt.tower; x: 104; y: 82; width: 112; height: 1; color: pt.tint(pt.shell, pt.inkDetail) }
        Rectangle { visible: pt.tower; x: 104; y: 158; width: 112; height: 1; color: pt.tint(pt.shell, pt.inkDetail) }
        Rectangle { visible: pt.tower; x: 104; y: 204; width: 112; height: 1; color: pt.tint(pt.shell, pt.inkDetail) }

        // ── the parts ──
        Repeater {
            model: ["display", "net", "cpu", "mem", "gpu", "disk", "battery"]
            Item {
                id: pp
                readonly property color ink: Theme.mbW
                required property string modelData
                readonly property var g: pt.lay[pp.modelData] || null
                readonly property bool lit: pt.hot === pp.modelData || pt.point === pp.modelData
                HoverHandler { enabled: !pt.labels; cursorShape: pt.part(pp.modelData).link ? Qt.PointingHandCursor : Qt.ArrowCursor
                               onHoveredChanged: { if (hovered) pt.hot = pp.modelData; else if (pt.hot === pp.modelData) pt.hot = ""; } }
                TapHandler { enabled: !pt.labels && !!pt.part(pp.modelData).link; onTapped: pt.opened(String(pt.part(pp.modelData).link)) }
                visible: pp.g !== null && pt.has(pp.modelData) && !(pp.modelData === "display" && !pt.tower)
                x: pp.g ? pp.g.x : 0; y: pp.g ? pp.g.y : 0; width: pp.g ? pp.g.w : 0; height: pp.g ? pp.g.h : 0
                Rectangle { anchors.fill: parent; radius: pp.modelData === "battery" ? Theme.s3 : pp.modelData === "net" || pp.modelData === "display" ? 2 : Theme.s2; antialiasing: true
                            color: pt.tint(pp.ink, pp.lit ? 0.16 : 0.06); border.width: 1; border.color: pt.tint(pp.ink, pp.lit ? 0.90 : pt.inkPart)
                            Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                            Behavior on color { ColorAnimation { duration: Theme.durHover } } }
                // a chip has a die; memory is two sticks; a battery shows its charge
                Rectangle { visible: pp.modelData === "cpu" || (pp.modelData === "gpu" && !pt.tower); anchors.centerIn: parent; width: 12; height: 12; radius: 2; color: pt.tint(pp.ink, pp.lit ? 0.70 : 0.34) }
                Rectangle { visible: pp.modelData === "mem"; x: 4; width: parent.width - 8; height: 1; y: Math.round(parent.height / 2); color: pt.tint(pp.ink, pp.lit ? 0.80 : pt.inkPart) }
                // its charge is a line of light along its foot, not a filled block (hw-hero-1212: a full battery was a grey slab)
                Rectangle { visible: pp.modelData === "battery"; x: 6; y: parent.height - 7; height: 2; radius: 1; width: parent.width - 12; color: pt.tint(pp.ink, 0.16) }
                Rectangle { visible: pp.modelData === "battery"; x: 6; y: parent.height - 7; height: 2; radius: 1
                            width: Math.max(0, Math.round((parent.width - 12) * Math.max(0, Math.min(1, Number(pt.part("battery").frac) || 0))))
                            color: pt.tint(pp.ink, pp.lit ? 1 : 0.85) }
            }
        }
    }

    // ── the labels, each with a line to its part ──
    Repeater {
        model: pt.labels ? ["display", "cpu", "gpu", "net", "mem", "disk", "battery"] : []
        Item {
            id: lb
            required property string modelData
            readonly property var g: pt.lay[lb.modelData] || null
            readonly property var p: pt.part(lb.modelData)
            readonly property string side: lb.g ? lb.g.side : "l"
            readonly property bool lit: pt.hot === lb.modelData
            readonly property bool goes: !!lb.p.link
            readonly property real frac: lb.p.frac === undefined ? -1 : Number(lb.p.frac)
            visible: lb.g !== null && pt.has(lb.modelData)
            width: lb.side === "b" ? 260 : pt.labelW
            height: words.implicitHeight
            x: lb.side === "l" ? draw.x - pt.gap - lb.width : lb.side === "r" ? draw.x + pt.drawW + pt.gap : Math.round(draw.x + pt.drawW / 2 - lb.width / 2)
            y: lb.side === "b" ? draw.y + pt.drawH + 28 : draw.y + (lb.g ? lb.g.row : 0) - Math.round(lb.height / 2)

            // the line: straight across to the part (below the machine: straight down from the battery)
            Rectangle {
                visible: lb.side !== "b"
                height: 1; color: Theme.mbA(lb.lit ? 0.80 : pt.inkLead)
                y: Math.round(lb.height / 2)
                x: lb.side === "l" ? lb.width + Theme.s3 : -(width + Theme.s3)
                width: lb.g ? (lb.side === "l" ? pt.gap - Theme.s3 + lb.g.x - 3 : pt.gap - Theme.s3 + (pt.drawW - lb.g.x - lb.g.w) - 3) : 0
                Rectangle { width: 5; height: 5; radius: 2.5; y: -2; x: lb.side === "l" ? parent.width - 2 : -3; color: Theme.mbA(lb.lit ? 1 : 0.70) }
            }
            Rectangle {
                visible: lb.side === "b"
                width: 1; color: Theme.mbA(lb.lit ? 0.80 : pt.inkLead)
                x: Math.round(lb.width / 2); y: -(height + Theme.s2)
                height: lb.g ? 28 - Theme.s2 + (pt.drawH - lb.g.y - lb.g.h) - 3 : 0
                Rectangle { width: 5; height: 5; radius: 2.5; x: -2; y: -3; color: Theme.mbA(lb.lit ? 1 : 0.70) }
            }
            Column {
                id: words
                width: parent.width
                spacing: 2
                MbT { width: parent.width; px: 10.5; tone: lb.lit ? 0 : 2; track: 0.14; caps: true; elide: Text.ElideRight
                      horizontalAlignment: lb.side === "l" ? Text.AlignRight : lb.side === "b" ? Text.AlignHCenter : Text.AlignLeft
                      text: String(pt.names[lb.modelData] || "") + (lb.goes ? "  ›" : "") }
                MbT { width: parent.width; px: 13.5; tone: 0; elide: Text.ElideRight
                      horizontalAlignment: lb.side === "l" ? Text.AlignRight : lb.side === "b" ? Text.AlignHCenter : Text.AlignLeft
                      text: String(lb.p.value === undefined ? "" : lb.p.value) }
                MbT { width: parent.width; visible: text !== ""; px: 11.5; tone: 2; elide: Text.ElideRight
                      horizontalAlignment: lb.side === "l" ? Text.AlignRight : lb.side === "b" ? Text.AlignHCenter : Text.AlignLeft
                      text: String(lb.p.sub === undefined ? "" : lb.p.sub) }
                Item { visible: lb.frac >= 0 && lb.side !== "b"; width: parent.width; height: 6
                       // T-0191: how much is used: the one meter fill, wine into copper (it was a flat white bar)
                       MbBar { visible: Theme.mxBleed; y: 3; height: 2; trackH: 2; knob: false; width: Math.min(120, parent.width); x: lb.side === "l" ? parent.width - width : 0
                               value: Math.max(0, Math.min(1, lb.frac)); meter: true }
                       Rectangle { visible: !Theme.mxBleed; y: 3; height: 2; radius: 1; width: Math.min(120, parent.width); x: lb.side === "l" ? parent.width - width : 0; color: Theme.mbA(0.20)
                                   Rectangle { height: 2; radius: 1; width: Math.round(parent.width * Math.max(0, Math.min(1, lb.frac))); color: Theme.mbA(0.85) } } }
            }
            HoverHandler { cursorShape: lb.goes ? Qt.PointingHandCursor : Qt.ArrowCursor
                           onHoveredChanged: { if (hovered) pt.hot = lb.modelData; else if (pt.hot === lb.modelData) pt.hot = ""; } }
            TapHandler { enabled: lb.goes; onTapped: pt.opened(String(lb.p.link)) }
            Accessible.role: lb.goes ? Accessible.Link : Accessible.StaticText
            Accessible.name: String(pt.names[lb.modelData] || "") + ": " + String(lb.p.value === undefined ? "" : lb.p.value)
            Accessible.onPressAction: if (lb.goes) pt.opened(String(lb.p.link))
        }
    }
}
