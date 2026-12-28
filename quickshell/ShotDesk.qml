pragma ComponentBehavior: Bound
// ShotDesk — THE DESK, DRAWN (T-0266): what a capture would take, in the strokes of the machine's portrait.
//
// Every screen stands where it stands on the desk and in its own proportions, every window that is on show lies in it at
// its real place (WinCtl, the compositor's own list), and the last region stands in the viewfinder's corners exactly
// where it was taken. The part the chosen capture would take is lit: the corners, the windows, or the whole of every
// screen. Nothing in it is made up: with no compositor there are no windows, and before the first region no corners.
// It is still: it is drawn again when a window opens, goes or moves, and has no clock.
import Quickshell
import QtQuick

Item {
    id: desk
    property string pick: "region"           // region | window | fullscreen
    property string region: ""               // "x,y wxh", as slurp writes it
    property string regionText: ""           // its size, in the picture's own pixels
    property real footX: width / 2           // where the line to the chosen card goes
    property int drop: 0                     // how far below this drawing that card's own line runs

    // what of a piece of the desk lies on a screen; null = nothing. (A region stays remembered when a screen goes or shrinks,
    // and a window can hang over the edge: the drawing never runs out of its screens.)
    function shown(r) {
        var o = null, s = desk.screens;
        for (var i = 0; i < s.length; i++) {
            var x0 = Math.max(r.x, s[i].x), y0 = Math.max(r.y, s[i].y), x1 = Math.min(r.x + r.w, s[i].x + s[i].w), y1 = Math.min(r.y + r.h, s[i].y + s[i].h);
            if (x1 <= x0 || y1 <= y0) continue;
            o = o ? { x: Math.min(o.x, x0), y: Math.min(o.y, y0), r: Math.max(o.r, x1), b: Math.max(o.b, y1) } : { x: x0, y: y0, r: x1, b: y1 };
        }
        return o ? { x: o.x, y: o.y, w: o.r - o.x, h: o.b - o.y } : null;
    }
    readonly property var screens: {
        var out = [], m = WinCtl.mons, i;
        for (i = 0; i < m.length; i++) out.push({ id: m[i].id, x: m[i].x, y: m[i].y, w: m[i].w, h: m[i].h, ws: m[i].wsId, special: m[i].special || "" });
        if (out.length > 0) return out;
        var s = Quickshell.screens;
        for (i = 0; i < s.length; i++) out.push({ id: -1 - i, x: s[i].x, y: s[i].y, w: s[i].width, h: s[i].height, ws: 0, special: "" });
        return out;
    }
    readonly property var wins: {
        var by = {}, out = [], i;
        for (i = 0; i < desk.screens.length; i++) by[desk.screens[i].id] = desk.screens[i];
        for (i = 0; i < WinCtl.wins.length; i++) {
            var w = WinCtl.wins[i], m = by[w.mon];
            if (!m || w.mini || !w.vis || w.w < 2 || w.h < 2) continue;
            if (w.special ? w.wsName !== m.special : w.wsId !== m.ws && !w.pinned) continue;
            var part = desk.shown(w);
            if (part) out.push({ x: part.x, y: part.y, w: part.w, h: part.h, top: w.address === WinCtl.activeAddr });
        }
        return out;
    }
    readonly property var box: {
        var x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity, s = desk.screens;
        for (var i = 0; i < s.length; i++) { x0 = Math.min(x0, s[i].x); y0 = Math.min(y0, s[i].y); x1 = Math.max(x1, s[i].x + s[i].w); y1 = Math.max(y1, s[i].y + s[i].h); }
        return s.length > 0 ? { x: x0, y: y0, w: Math.max(1, x1 - x0), h: Math.max(1, y1 - y0) } : { x: 0, y: 0, w: 1, h: 1 };
    }
    readonly property var reg: {
        var m = /^\s*(-?\d+),(-?\d+)\s+(\d+)x(\d+)\s*$/.exec(String(desk.region || ""));
        return m ? desk.shown({ x: Number(m[1]), y: Number(m[2]), w: Number(m[3]), h: Number(m[4]) }) : null;
    }
    readonly property int foot: 26                                        // neck and base, and the line to the card
    readonly property int bezel: 5
    readonly property real k: Math.max(0.001, Math.min((width - 2 * desk.bezel) / desk.box.w, (height - desk.foot - 2 * desk.bezel) / desk.box.h))
    readonly property real ox: (width - desk.box.w * desk.k) / 2
    readonly property real oy: Math.max(desk.bezel, (height - desk.foot - desk.box.h * desk.k) / 2)
    function px(x) { return Math.round(desk.ox + (x - desk.box.x) * desk.k); }
    function py(y) { return Math.round(desk.oy + (y - desk.box.y) * desk.k); }
    readonly property color dim: Theme.soften(Theme.mbW, Theme.swOffRimA + 0.10)
    readonly property color lit: Theme.soften(Theme.mbW, 0.88)

    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Your desk: %1 screens, %2 windows on show").arg(desk.screens.length).arg(desk.wins.length)

    // the screens: case, glass, neck and base
    Repeater {
        model: desk.screens
        delegate: Item {
            id: scr
            required property var modelData
            readonly property bool on: desk.pick === "fullscreen"
            // a screen with another one under it has no base of its own
            readonly property bool stands: !desk.screens.some(function (o) { return o.y >= scr.modelData.y + scr.modelData.h && o.x < scr.modelData.x + scr.modelData.w && o.x + o.w > scr.modelData.x; })
            x: desk.px(scr.modelData.x); y: desk.py(scr.modelData.y)
            width: desk.px(scr.modelData.x + scr.modelData.w) - x; height: desk.py(scr.modelData.y + scr.modelData.h) - y
            Rectangle {
                anchors.fill: parent; anchors.margins: -desk.bezel + (desk.screens.length > 1 ? 2 : 0)
                radius: Theme.s3; antialiasing: true
                color: Theme.soften(Theme.mbW, 0.03); border.width: 1; border.color: desk.dim
            }
            Rectangle {
                anchors.fill: parent; anchors.margins: desk.screens.length > 1 ? 2 : 0
                radius: Theme.s1; antialiasing: true
                color: Theme.soften(Theme.mbW, scr.on ? 0.10 : 0.03)
                border.width: 1; border.color: scr.on ? desk.lit : Theme.soften(Theme.mbW, Theme.swOffRimA)
                Behavior on color { enabled: !Theme.stillMotion; ColorAnimation { duration: Theme.durBase } }
            }
            Rectangle { visible: scr.stands; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height + desk.bezel; width: Math.min(34, parent.width * 0.12); height: 8; color: Theme.soften(Theme.mbW, 0.05); border.width: 1; border.color: Theme.soften(Theme.mbW, Theme.swOffRimA) }
            Rectangle { visible: scr.stands; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height + desk.bezel + 8; width: Math.min(130, parent.width * 0.42); height: 2; radius: 1; color: desk.dim }
        }
    }
    // the windows on show, bottom-most first
    Repeater {
        model: desk.wins
        delegate: Rectangle {
            id: wn
            required property var modelData
            readonly property bool on: desk.pick === "window"
            x: desk.px(wn.modelData.x); y: desk.py(wn.modelData.y)
            width: Math.max(3, desk.px(wn.modelData.x + wn.modelData.w) - x); height: Math.max(3, desk.py(wn.modelData.y + wn.modelData.h) - y)
            radius: Theme.s1; antialiasing: true
            color: Qt.tint(Theme.swaVoid, Theme.soften(Theme.mbW, wn.on ? 0.12 : 0.06))
            border.width: 1
            border.color: wn.on ? (wn.modelData.top ? desk.lit : Theme.soften(Theme.mbW, 0.55)) : Theme.soften(Theme.mbW, Theme.swOffRimA + 0.02)
            Rectangle { x: 1; y: Math.min(7, Math.round(parent.height * 0.2)); width: parent.width - 2; height: 1; visible: parent.height > 18; color: Theme.soften(Theme.mbW, wn.on ? 0.30 : 0.12) }
        }
    }
    // the last region, in the viewfinder's corners
    Item {
        id: finder
        readonly property bool on: desk.pick === "region"
        visible: desk.reg !== null
        x: desk.reg ? desk.px(desk.reg.x) : 0; y: desk.reg ? desk.py(desk.reg.y) : 0
        width: desk.reg ? Math.max(12, desk.px(desk.reg.x + desk.reg.w) - x) : 0; height: desk.reg ? Math.max(10, desk.py(desk.reg.y + desk.reg.h) - y) : 0
        Rectangle { anchors.fill: parent; color: Theme.soften(Theme.mbW, finder.on ? 0.09 : 0) }
        Repeater {
            model: 4
            delegate: Item {
                id: cor
                required property int index
                readonly property bool east: cor.index % 2 === 1
                readonly property bool south: cor.index >= 2
                readonly property int arm: Math.max(4, Math.min(16, Math.round(Math.min(finder.width, finder.height) * 0.28)))
                readonly property color ink: finder.on ? desk.lit : Theme.soften(Theme.mbW, 0.34)
                x: cor.east ? finder.width - width : 0; y: cor.south ? finder.height - height : 0
                width: cor.arm; height: cor.arm
                Rectangle { y: cor.south ? parent.height - height : 0; width: parent.width; height: finder.on ? 2 : 1; color: cor.ink }
                Rectangle { x: cor.east ? parent.width - width : 0; width: finder.on ? 2 : 1; height: parent.height; color: cor.ink }
            }
        }
        MbT { anchors.centerIn: parent; visible: finder.on && desk.regionText !== "" && finder.width > width + 16 && finder.height > 22; px: 12; tone: 0; text: desk.regionText }
    }
    // the line from the desk to the card of the capture that would be taken
    Item {
        id: lead
        readonly property int fromX: Math.round(desk.width / 2)
        readonly property int toX: Math.round(desk.footX)
        readonly property int fromY: desk.py(desk.box.y + desk.box.h) + desk.bezel + 11
        readonly property int mid: desk.height + Math.round(Theme.s4 / 2)
        Rectangle { x: lead.fromX; y: lead.fromY; width: 1; height: Math.max(0, lead.mid - lead.fromY); color: desk.dim }
        Rectangle { x: Math.min(lead.fromX, lead.toX); y: lead.mid; width: Math.abs(lead.toX - lead.fromX) + 1; height: 1; color: desk.dim }
        Rectangle { x: lead.toX; y: lead.mid; width: 1; height: Math.max(0, desk.height + desk.drop - lead.mid); color: desk.dim }
        MbDot { x: lead.fromX - width / 2; y: lead.fromY - height / 2 }
    }
}
