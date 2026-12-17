pragma ComponentBehavior: Bound
// SetDisplayStage.qml - display-stage-1212: the screens as they stand on the desk, on the page's one glass surface.
//
// The centre-piece of the Display page when there is more than one screen. Each screen is drawn to scale as a rim of
// light (no fill of its own), numbered, named, with its size and refresh rate. Drag one and it snaps to the others:
// edge to edge, tops, bottoms or centres in line, with a guide line where it catches. Let go and it docks to the
// nearest free side, so the arrangement never has a gap the pointer cannot cross or two screens on top of each
// other. The edge two screens share is lit: that is where the pointer crosses. A line of plain words under the
// stage says what the arrangement is.
//
// It draws and asks; the staged layout and its maths belong to the page (`host`): draftRect / setDraftExact /
// setDraft / dockDraft / draftBounds / layoutProblem / mirrorOf, and the frame it fits (`host.arrangeFrame`).
import QtQuick

Item {
    id: st
    property var host: null
    property var monitors: []
    property string picked: ""
    signal pick(string name)

    implicitHeight: 320
    clip: true

    // a screen that shows a copy of another has no place of its own on the desk
    readonly property var placed: {
        var o = [];
        for (var i = 0; i < st.monitors.length; ++i)
            if (!st.host || st.host.mirrorOf(st.monitors[i]) === "") o.push(st.monitors[i]);
        return o;
    }
    readonly property var frame: st.host ? st.host.arrangeFrame : ({ minX: 0, minY: 0, w: 1, h: 1 })
    readonly property int padX: 2 * Theme.s6
    readonly property int padTop: Theme.s6
    readonly property int padBottom: Theme.s6 + 30            // the stands and the line of words
    // where the frame fits (kT, oxT, oyT: the maths uses these) and where it is drawn (k, ox, oy: they follow in a
    // short glide, so the stage steps back when a screen is picked up and comes close again when it is put down)
    readonly property real kT: Math.max(0.01, Math.min((st.width - 2 * st.padX) / st.frame.w,
                                                       (st.height - st.padTop - st.padBottom) / st.frame.h, 0.16))
    readonly property real oxT: Math.round((st.width - st.frame.w * st.kT) / 2) - st.frame.minX * st.kT
    readonly property real oyT: Math.round(st.padTop + (st.height - st.padTop - st.padBottom - st.frame.h * st.kT) / 2) - st.frame.minY * st.kT
    property real k: st.kT
    property real ox: st.oxT
    property real oy: st.oyT
    Behavior on k  { enabled: Theme.durSink > 0; NumberAnimation { duration: Theme.durSink; easing.type: Easing.OutCubic } }
    Behavior on ox { enabled: Theme.durSink > 0; NumberAnimation { duration: Theme.durSink; easing.type: Easing.OutCubic } }
    Behavior on oy { enabled: Theme.durSink > 0; NumberAnimation { duration: Theme.durSink; easing.type: Easing.OutCubic } }
    function cx(lx) { return st.ox + lx * st.k; }
    function cy(ly) { return st.oy + ly * st.k; }
    function lx(px) { return (px - st.oxT) / st.kT; }          // a point on the stage, in desk coordinates
    function ly(py) { return (py - st.oyT) / st.kT; }
    // the desk with room on every side of the other screens for the one being carried
    function roomFor(m) {
        var r = st.host.draftRect(m), x0 = 0, y0 = 0, x1 = 1, y1 = 1, first = true;
        for (var i = 0; i < st.placed.length; ++i) {
            if (st.placed[i].name === m.name) continue;
            var o = st.host.draftRect(st.placed[i]);
            if (first) { x0 = o.x; y0 = o.y; x1 = o.x + o.w; y1 = o.y + o.h; first = false; }
            else { x0 = Math.min(x0, o.x); y0 = Math.min(y0, o.y); x1 = Math.max(x1, o.x + o.w); y1 = Math.max(y1, o.y + o.h); }
        }
        return { minX: x0 - r.w, minY: y0 - r.h, w: x1 - x0 + 2 * r.w, h: y1 - y0 + 2 * r.h };
    }

    property string dragging: ""
    property var guide: ({ x: null, y: null })

    function builtin(name) { return /^(eDP|LVDS|DSI)/i.test(String(name || "")); }
    function friendly(m) {
        if (st.builtin(m.name)) return qsTr("Built-in display");
        var model = String(m.model || "").trim();
        return model === "" || /^unknown$/i.test(model) || /^0x[0-9a-f]+$/i.test(model) ? String(m.name || qsTr("Display")) : model;
    }
    function spoken(m) { return st.builtin(m.name) ? qsTr("the built-in display") : String(m.name || qsTr("the display")); }

    // where a dragged screen catches: docked to a side of another screen, or with an edge or its centre in line
    function snap(m, nx, ny) {
        var w = st.host.draftRect(m).w, h = st.host.draftRect(m).h, t = 14 / st.kT;
        var bx = t, by = t, rx = nx, ry = ny, gx = null, gy = null, i, j;
        for (i = 0; i < st.placed.length; ++i) {
            if (st.placed[i].name === m.name) continue;
            var o = st.host.draftRect(st.placed[i]);
            var xs = [[o.x - w, o.x], [o.x + o.w, o.x + o.w], [o.x, o.x], [o.x + o.w - w, o.x + o.w], [o.x + (o.w - w) / 2, o.x + o.w / 2]];
            var ys = [[o.y - h, o.y], [o.y + o.h, o.y + o.h], [o.y, o.y], [o.y + o.h - h, o.y + o.h], [o.y + (o.h - h) / 2, o.y + o.h / 2]];
            for (j = 0; j < xs.length; ++j) if (Math.abs(nx - xs[j][0]) < bx) { bx = Math.abs(nx - xs[j][0]); rx = xs[j][0]; gx = xs[j][1]; }
            for (j = 0; j < ys.length; ++j) if (Math.abs(ny - ys[j][0]) < by) { by = Math.abs(ny - ys[j][0]); ry = ys[j][0]; gy = ys[j][1]; }
        }
        return { x: Math.round(rx), y: Math.round(ry), gx: gx, gy: gy };
    }

    // the edges two screens share (where the pointer crosses), in desk coordinates
    readonly property var joins: st._joins(st.host ? st.host.arrangeDraft : null, st.placed)
    function _joins(_draft, ms) {
        var out = [];
        if (!st.host) return out;
        for (var i = 0; i < ms.length; ++i)
            for (var j = i + 1; j < ms.length; ++j) {
                var a = st.host.draftRect(ms[i]), b = st.host.draftRect(ms[j]);
                var v0 = Math.max(a.y, b.y), v1 = Math.min(a.y + a.h, b.y + b.h);
                var h0 = Math.max(a.x, b.x), h1 = Math.min(a.x + a.w, b.x + b.w);
                if (v1 > v0 && (a.x + a.w === b.x || b.x + b.w === a.x))
                    out.push({ x: a.x + a.w === b.x ? b.x : a.x, y: v0, len: v1 - v0, vert: true });
                else if (h1 > h0 && (a.y + a.h === b.y || b.y + b.h === a.y))
                    out.push({ x: h0, y: a.y + a.h === b.y ? b.y : a.y, len: h1 - h0, vert: false });
            }
        return out;
    }
    // is the strip just under this screen free (so its stand can be drawn)?
    function _clearBelow(_draft, m) {
        if (!st.host) return true;
        var a = st.host.draftRect(m);
        for (var i = 0; i < st.placed.length; ++i) {
            if (st.placed[i].name === m.name) continue;
            var b = st.host.draftRect(st.placed[i]);
            if (b.x < a.x + a.w && a.x < b.x + b.w && b.y < a.y + a.h + 14 / st.kT && b.y + b.h > a.y + a.h - 1) return false;
        }
        return true;
    }

    // the arrangement in plain words
    readonly property string problem: st.host ? st.host.layoutProblem(st.host.arrangeDraft) : ""
    readonly property string sentence: st._sentence(st.host ? st.host.arrangeDraft : null, st.placed, st.problem)
    function _sentence(_draft, ms, problem) {
        if (!st.host || ms.length === 0) return "";
        if (problem === "gap") return qsTr("These screens do not touch: the pointer cannot cross the gap");
        if (problem === "overlap") return qsTr("Two screens are on top of each other");
        var copies = [];
        for (var i = 0; i < st.monitors.length; ++i)
            if (st.host.mirrorOf(st.monitors[i]) !== "")
                copies.push(qsTr("%1 shows a copy of %2").arg(String(st.monitors[i].name || "")).arg(st.host.mirrorOf(st.monitors[i])));
        var line = "";
        if (ms.length === 2) {
            var a = st.host.draftRect(ms[0]), b = st.host.draftRect(ms[1]), A = st.spoken(ms[0]), B = st.spoken(ms[1]);
            var side = b.x >= a.x + a.w ? qsTr("%1 is to the right of %2") : b.x + b.w <= a.x ? qsTr("%1 is to the left of %2")
                     : b.y >= a.y + a.h ? qsTr("%1 is below %2") : qsTr("%1 is above %2");
            var across = b.x >= a.x + a.w || b.x + b.w <= a.x;
            var fit = across ? (a.y === b.y ? qsTr("tops in line") : a.y + a.h === b.y + b.h ? qsTr("bottoms in line")
                               : Math.abs((a.y + a.h / 2) - (b.y + b.h / 2)) <= 1 ? qsTr("centres in line") : "")
                             : (a.x === b.x ? qsTr("left edges in line") : a.x + a.w === b.x + b.w ? qsTr("right edges in line")
                               : Math.abs((a.x + a.w / 2) - (b.x + b.w / 2)) <= 1 ? qsTr("centres in line") : "");
            line = side.arg(B).arg(A) + (fit !== "" ? " · " + fit : "");
        } else if (ms.length > 2)
            line = qsTr("%1 screens · drag one to where it stands on your desk").arg(ms.length);
        return [line].concat(copies).filter(function (x) { return x !== ""; }).join(" · ");
    }

    // guides: where the dragged screen has caught
    Rectangle { visible: st.dragging !== "" && st.guide.x !== null; x: Math.round(st.cx(st.guide.x === null ? 0 : st.guide.x)); y: 0; width: 1; height: st.height - st.padBottom + 8
        gradient: Gradient { GradientStop { position: 0; color: Theme.mbA(0) } GradientStop { position: 0.2; color: Theme.mbA(0.55) }
                             GradientStop { position: 0.8; color: Theme.mbA(0.55) } GradientStop { position: 1; color: Theme.mbA(0) } } }
    Rectangle { visible: st.dragging !== "" && st.guide.y !== null; y: Math.round(st.cy(st.guide.y === null ? 0 : st.guide.y)); x: Theme.s4; height: 1; width: st.width - 2 * Theme.s4
        gradient: Gradient { orientation: Gradient.Horizontal
                             GradientStop { position: 0; color: Theme.mbA(0) } GradientStop { position: 0.2; color: Theme.mbA(0.55) }
                             GradientStop { position: 0.8; color: Theme.mbA(0.55) } GradientStop { position: 1; color: Theme.mbA(0) } } }

    Repeater {
        model: st.placed
        delegate: Item {
            id: tile
            required property var modelData
            required property int index
            readonly property string name: String(modelData.name || "")
            readonly property bool on: tile.name === st.picked
            readonly property var r: st.host ? st.host.draftRect(modelData) : ({ x: 0, y: 0, w: 1, h: 1 })
            readonly property bool lit: ma.containsMouse || tile.activeFocus
            readonly property real rim: tile.on ? 1 : tile.lit ? 0.72 : Theme.swOffRimA + 0.14
            readonly property bool roomy: tile.width >= 132 && tile.height >= 84
            property bool byPointer: false      // picked with the pointer: the rim says so; the second ring is the keyboard's

            x: Math.round(st.cx(tile.r.x)); y: Math.round(st.cy(tile.r.y))
            width: Math.max(56, Math.round(tile.r.w * st.k)); height: Math.max(38, Math.round(tile.r.h * st.k))
            z: ma.pressed ? 4 : tile.on ? 3 : 2

            // Keyboard: Tab reaches each screen; the arrow keys move it one grid step (20), Shift five; Enter docks it
            // to the nearest free side. The same staged layout as dragging, confirmed with "Apply layout".
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: qsTr("Screen %1, %2. Arrow keys move it.").arg(tile.index + 1).arg(st.friendly(tile.modelData))
            onActiveFocusChanged: { if (tile.activeFocus) st.pick(tile.name); else tile.byPointer = false; }
            Keys.onPressed: function (ev) {
                if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) {
                    st.host.dockDraft(tile.name); st.host.arrangeFrame = st.host.draftBounds(); ev.accepted = true; return;
                }
                tile.byPointer = false;
                var step = (ev.modifiers & Qt.ShiftModifier) ? 100 : 20, dx = 0, dy = 0;
                if (ev.key === Qt.Key_Left) dx = -step;
                else if (ev.key === Qt.Key_Right) dx = step;
                else if (ev.key === Qt.Key_Up) dy = -step;
                else if (ev.key === Qt.Key_Down) dy = step;
                else return;
                st.pick(tile.name);
                st.host.setDraft(tile.name, tile.r.x + dx, tile.r.y + dy);
                st.host.arrangeFrame = st.host.draftBounds();
                ev.accepted = true;
            }

            // the screen: a rim of light with a faint sheen falling from its top edge; nothing here fills
            Rectangle {
                anchors.fill: parent; radius: 5; antialiasing: true
                border.width: tile.on ? 1.5 : 1; border.color: Theme.mbA(tile.rim)
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.mbA(ma.pressed ? 0.16 : tile.on ? 0.10 : 0.05) }
                    GradientStop { position: 0.55; color: Theme.mbA(ma.pressed ? 0.05 : 0.012) }
                    GradientStop { position: 1; color: Theme.mbA(0) } }
            }
            // keyboard focus: a second ring, off the rim
            Rectangle { visible: tile.activeFocus && !tile.byPointer; anchors.fill: parent; anchors.margins: -4; radius: 8; antialiasing: true
                color: "transparent"; border.width: 1; border.color: Theme.mbA(0.80) }
            // its number, as the screens are counted on this page
            MbT { x: 10; y: 5; text: String(tile.index + 1); px: Math.max(15, Math.min(34, tile.height * 0.30)); tone: tile.on ? 0 : 2; font.weight: Font.Light }
            // the picked screen carries the one white point
            Rectangle { visible: tile.on; x: tile.width - 14; y: 10; width: 5; height: 5; radius: 2.5; color: Theme.mbW }
            MbT { visible: tile.width >= 96 && tile.height >= 60; x: 10; y: tile.height - (sub.visible ? 35 : 21); width: tile.width - 20; elide: Text.ElideRight
                text: st.friendly(tile.modelData); px: 11.5; tone: tile.on ? 0 : 1; font.weight: Font.Medium }
            MbT { id: sub; visible: tile.roomy; x: 10; y: tile.height - 19; width: tile.width - 20; elide: Text.ElideRight; px: 10; tone: 2
                text: (st.builtin(tile.name) ? "" : tile.name + " · ") + tile.modelData.width + " × " + tile.modelData.height
                      + (Number(tile.modelData.refreshRate) > 0 ? " · " + Math.round(Number(tile.modelData.refreshRate)) + " Hz" : "") }

            // what it stands on, drawn only where no other screen sits under it: a laptop's deck seen edge-on, or a
            // monitor's stem and foot
            Item {
                visible: st._clearBelow(st.host ? st.host.arrangeDraft : null, tile.modelData) && !ma.pressed
                y: tile.height; width: tile.width; height: 12
                Rectangle { visible: st.builtin(tile.name); x: 0; y: 3; width: parent.width; height: 2; radius: 1; color: Theme.mbA(tile.rim * 0.85) }
                Rectangle { visible: !st.builtin(tile.name); x: Math.round(parent.width / 2); y: 0; width: 1; height: 8; color: Theme.mbA(tile.rim * 0.85) }
                Rectangle { visible: !st.builtin(tile.name); x: Math.round(parent.width / 2) - 16; y: 8; width: 33; height: 1; color: Theme.mbA(tile.rim * 0.85) }
            }

            MouseArea {
                id: ma
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true          // a drag up or down belongs to the screen, not to the page's scroll
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property real px0: 0
                property real py0: 0
                property real offX: 0          // where on the screen it was taken hold of, in desk pixels
                property real offY: 0
                property bool carrying: false
                function drop() {
                    if (ma.carrying) st.host.dockDraft(tile.name);
                    ma.carrying = false; st.dragging = ""; st.guide = { x: null, y: null };
                    st.host.arrangeFrame = st.host.draftBounds();
                }
                onPressed: function (mouse) {
                    tile.byPointer = true;
                    tile.forceActiveFocus();
                    st.pick(tile.name);
                    var g = ma.mapToItem(st, mouse.x, mouse.y);
                    ma.px0 = g.x; ma.py0 = g.y;
                    ma.offX = st.lx(g.x) - tile.r.x; ma.offY = st.ly(g.y) - tile.r.y;
                }
                onPositionChanged: function (mouse) {
                    if (!ma.pressed) return;
                    var g = ma.mapToItem(st, mouse.x, mouse.y);
                    if (!ma.carrying) {
                        if (Math.abs(g.x - ma.px0) + Math.abs(g.y - ma.py0) < 5) return;      // a click only picks
                        ma.carrying = true; st.dragging = tile.name;
                        st.host.arrangeFrame = st.roomFor(tile.modelData);                  // step back: the whole desk
                    }
                    // carried no further than the edge of the desk that is drawn: it never leaves the stage
                    var f = st.frame;
                    var s = st.snap(tile.modelData, Math.max(f.minX, Math.min(f.minX + f.w - tile.r.w, st.lx(g.x) - ma.offX)),
                                                    Math.max(f.minY, Math.min(f.minY + f.h - tile.r.h, st.ly(g.y) - ma.offY)));
                    st.host.setDraftExact(tile.name, s.x, s.y);
                    st.guide = { x: s.gx, y: s.gy };
                }
                onReleased: ma.drop()
                onCanceled: ma.drop()
            }
        }
    }

    // the shared edges: three short stitches of light across each one, where the pointer crosses from one screen to
    // the next (a line along the edge would vanish into the picked screen's white rim; a stitch crosses it)
    Repeater {
        model: st.joins
        delegate: Item {
            id: seam
            required property var modelData
            readonly property real len: modelData.len * st.k
            z: 6
            x: Math.round(st.cx(modelData.x)); y: Math.round(st.cy(modelData.y))
            visible: st.dragging === "" && seam.len >= 40
            Repeater {
                model: 3
                delegate: Rectangle {
                    required property int index
                    readonly property real at: Math.round(seam.len * (0.5 + (index - 1) * Math.min(0.22, 26 / Math.max(1, seam.len))))
                    x: seam.modelData.vert ? -5 : at - 1
                    y: seam.modelData.vert ? at - 1 : -5
                    width: seam.modelData.vert ? 10 : 2
                    height: seam.modelData.vert ? 2 : 10
                    radius: 1; antialiasing: true
                    color: Theme.mbA(index === 1 ? 1 : 0.62)
                }
            }
        }
    }

    // the arrangement, said plainly (a problem is said in the failing colour's place: white words, the dot carries it)
    Row {
        anchors.horizontalCenter: parent.horizontalCenter
        y: st.height - 22
        spacing: Theme.s3
        MbDot { visible: st.problem !== ""; tone: "bad"; anchors.verticalCenter: parent.verticalCenter }
        MbT { text: st.sentence; px: 11.5; tone: st.problem !== "" ? 0 : 2 }
    }
}
