pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects

// THE COLUMN both new widget styles stand in (WidgetOpen.qml, WidgetBoard.qml): the same doors for the host as Classic's
// WidgetColumn.qml, the same scrolling, fading, dragging and menus. Different from Classic:
//   - It comes to rest with a whole piece at its top. A piece that does not fit whole is not shown while the column rests,
//     so nothing is ever cut; one quiet line at the foot says how many wait (a press on it goes there).
//   - The words of a style without cards (`onWall`) are white or dark by what lies under each piece (WidgetGround.qml).
//     That is decided when the column RESTS, never while it moves, and only when the present words fall below 4.5 to 1.
// The host puts it at the right edge of the screen, from the top edge down to the bar: `bleed` px left of the pieces and
// Theme.s8 right of them belong to it (a style's own lines and tabs may stand there).
Item {
    id: col
    property var host: null
    property var slugs: []                    // what is on, in the host's order
    property var order: col.slugs             // the whole order, with the ones that are off
    property bool dimmed: false               // the flyout is open over the column
    // the style
    property var faces: ({})                  // slug -> Component
    property int gap: 20
    property int topY: Theme.s8
    property int bleed: Theme.s8
    property bool onWall: false
    readonly property int pw: Theme.wWidget
    width: col.bleed + col.pw + Theme.s8
    // The words follow the text size chosen in Settings, as far as the fixed lines and widths of the styles have room for it
    readonly property real textK: Math.max(0.85, Math.min(1.15, Theme.typeScale))
    function px(n) { return Math.round(n * col.textK); }

    function h(name, fallback) { return (col.host && col.host[name] !== undefined && col.host[name] !== null) ? col.host[name] : fallback; }
    function call(name, a, b, c) { if (col.host && typeof col.host[name] === "function") return col.host[name](a, b, c); return undefined; }
    function sz(slug) { return Math.max(0, Math.min(2, col.h("sz" + slug.charAt(0).toUpperCase() + slug.slice(1), 1))); }
    WidgetData { id: words; host: col.host; slugs: col.slugs }
    readonly property alias d: words
    readonly property alias ground: under
    WidgetGround { id: under; stripX: under.screenW - col.width; stripW: col.width; onTurned: col.judgeSoon() }

    // ── what the host's window asks of a column ──
    property alias contentY: flick.contentY
    readonly property real contentHeight: col.topY + col.total
    readonly property real inputTop: Math.max(0, col.topY - 2)
    readonly property real inputBottom: col.waits ? col.height : Math.min(col.height, col.foot + 4)
    readonly property real inputLeft: Math.max(0, col.bleed - Theme.s4)
    readonly property real inputWidth: col.pw + 2 * Theme.s4
    property bool editing: false              // the note has the caret (WidgetNote.qml says so)
    property bool stickyHover: false
    function shownNow() { var out = []; for (var i = 0; i < slots.count; i++) out.push(slots.get(i).slug); return out; }
    function pieceAt(i): var { return rep.itemAt(i); }
    function cardFor(slug): var { for (var i = 0; i < rep.count; i++) { var it = col.pieceAt(i); if (it && it.slug === slug) return it; } return null; }
    function faceFor(slug) { var c = col.cardFor(slug); return c ? c.face : null; }
    function caretWhere() { var f = col.faceFor("sticky"); return f && f.note ? f.note.caretWhere() : ""; }
    function open(slug) { col.call("openApp", slug === "vitals" ? "monitor" : slug); }
    function activate(slug) {
        var f = slug === "sticky" ? col.faceFor("sticky") : null;
        if (f && f.note && f.note.focusAdd()) return;
        col.open(slug);
    }
    WidgetRows { id: menus; pile: col }
    property var lastMenu: []
    function menuFor(slug) { return menus.forPiece(slug); }
    function openMenuFor(slug) { col.lastMenu = col.menuFor(slug); col.call("openMenu", col.lastMenu, menus.titles[slug] || slug); }

    // ── nobody is using the widgets: they fade into the desktop, as Classic does it (P1-T10) ──
    readonly property bool autoFade: SettingsStore.boolValue("widgets_auto_fade", true)
    readonly property bool inUse: colHov.hovered || flick.moving || col.dragSlug !== "" || col.editing || col.stickyHover || col.h("menuUp", false) === true || col.h("clockRinging", []).length > 0
    property bool lingering: true
    readonly property bool awake: !col.autoFade || col.inUse || col.lingering
    property bool ready: true                 // a piece takes a click only once it can be seen
    onInUseChanged: { if (col.inUse) { col.lingering = true; restT.stop(); } else restT.restart(); }
    onAwakeChanged: { if (col.awake) readyT.restart(); else { readyT.stop(); col.ready = false; } }
    Timer { id: restT; interval: 2200; running: true; onTriggered: col.lingering = false }
    Timer { id: readyT; interval: Math.round(Theme.durBase / 2); onTriggered: col.ready = true }
    HoverHandler { id: colHov }
    // words on the wallpaper appear with the colour they keep: at the start they wait for the first look at it (1.2 s at most)
    property bool looked: !col.onWall
    Timer { id: lookT; interval: 1200; running: col.onWall; onTriggered: col.looked = true }
    opacity: !col.awake || !col.looked ? 0 : col.dimmed ? 0.22 : 1
    Behavior on opacity { NumberAnimation { duration: col.awake ? Theme.durBase : Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }

    // ── the order ── the owner of the desktop drags the pieces; until then the styles have their own: the time and the
    // weather first, then what one writes and looks at
    readonly property var own: ["clock", "weather", "sticky", "photos", "calendar", "vitals", "nowplaying"]
    readonly property bool custom: col.h("orderCustom", false) === true
    readonly property var want: {
        if (col.custom) return col.slugs || [];
        var on = col.slugs || [];
        return col.own.filter(function (s) { return on.indexOf(s) >= 0; }).concat(on.filter(function (s) { return col.own.indexOf(s) < 0; }));
    }
    readonly property var fullOrder: {
        var all = col.order || [];
        return col.custom ? all : col.own.filter(function (s) { return all.indexOf(s) >= 0; }).concat(all.filter(function (s) { return col.own.indexOf(s) < 0; }));
    }
    ListModel { id: slots }
    property bool animOn: false
    // the model follows without rebuilding a piece (a rebuilt note would drop the caret in the middle of a word)
    function sync() {
        if (col.dragSlug !== "") return;
        var w = col.want;
        for (var i = 0; i < w.length; i++) {
            if (i < slots.count && slots.get(i).slug === w[i]) continue;
            var at = -1;
            for (var j = i + 1; j < slots.count; j++) if (slots.get(j).slug === w[i]) { at = j; break; }
            if (at >= 0) slots.move(at, i, 1); else slots.insert(i, { slug: w[i] });
        }
        while (slots.count > w.length) slots.remove(slots.count - 1);
        col.layoutSoon();
    }
    onWantChanged: col.sync()
    Component.onCompleted: { col.sync(); Qt.callLater(function () { col.relayout(); Qt.callLater(function () { col.animOn = true; }); }); }
    // a new visible order, put back into the whole one: what is off keeps its place
    function merged(shown) {
        var full = col.fullOrder.length ? col.fullOrder.slice() : shown.slice(), k = 0;
        for (var i = 0; i < full.length; i++) if (shown.indexOf(full[i]) >= 0) full[i] = shown[k++];
        for (; k < shown.length; k++) full.push(shown[k]);
        return full;
    }
    function moveBy(slug, by) {
        var s = col.shownNow(), i = s.indexOf(slug), j = i + by;
        if (i < 0 || j < 0 || j >= s.length) return;
        s.splice(j, 0, s.splice(i, 1)[0]);
        col.call("saveOrder", col.merged(s));
    }

    // ── where the pieces stand, and where the column can rest ──
    readonly property real room: col.height - col.topY - Theme.s7
    property var tops: []
    property var tall: []
    property real total: 0
    property var stops: [{ y: 0, a: 0, b: 0 }]        // y of the column, the first and the last piece shown there
    property int at: 0
    readonly property var stop: col.stops[Math.max(0, Math.min(col.at, col.stops.length - 1))]
    readonly property int first: col.stop.a
    readonly property int last: col.stop.b
    readonly property real foot: col.tops.length > col.last ? col.topY + col.tops[col.last] + col.tall[col.last] - col.stop.y : 0
    readonly property int below: Math.max(0, slots.count - 1 - col.last)
    readonly property bool waits: slots.count > 0 && (col.below > 0 || col.first > 0 || col.stops.length > 1)
    readonly property bool resting: !flick.moving && !settle.running && col.dragSlug === ""
    onRestingChanged: if (col.resting) col.judgeSoon()
    function place() {
        var y = 0, t = [], hs = [];
        for (var i = 0; i < rep.count; i++) {
            var it = col.pieceAt(i);
            if (!it) return false;
            it.slotY = y; t.push(y); hs.push(it.height);
            y += it.height + (it.height > 0 ? col.gap : 0);
        }
        col.tops = t; col.tall = hs; col.total = Math.max(0, y - col.gap);
        return true;
    }
    function relayout() {
        if (!col.place || !col.place()) return;                       // asked for late, and the style was changed since: this column is gone
        var n = col.tops.length, foot = 14, out = [];                 // the line at the foot needs 14 px when something waits
        for (var f = 0; f < n; f++) {
            var lim = col.room - (n > 1 ? foot : 0);
            if (col.tall[f] > lim) {                                  // taller than the screen: it is passed in steps
                var end = col.tops[f] + col.tall[f] - lim;
                for (var y = col.tops[f]; y < end - 1; y += Math.max(80, lim - 60)) out.push({ y: y, a: f, b: f });
                out.push({ y: end, a: f, b: f });
                continue;
            }
            var b = f;
            while (b + 1 < n && col.tops[b + 1] + col.tall[b + 1] - col.tops[f] <= col.room - (b + 2 < n || f > 0 ? foot : 0)) b++;
            out.push({ y: col.tops[f], a: f, b: b });
            if (b === n - 1) break;
        }
        col.stops = out.length ? out : [{ y: 0, a: 0, b: 0 }];
        col.at = Math.min(col.at, col.stops.length - 1);
        if (col.resting) { flick.contentY = col.stop.y; col.judgeSoon(); }
    }
    function layoutSoon() { Qt.callLater(col.relayout); }
    onHeightChanged: col.layoutSoon()
    onGapChanged: col.layoutSoon()
    function go(i) {
        col.at = Math.max(0, Math.min(col.stops.length - 1, i));
        if (Math.abs(flick.contentY - col.stop.y) < 0.5) { flick.contentY = col.stop.y; col.judgeSoon(); return; }
        settle.to = col.stop.y;
        settle.restart();
    }
    // It rests at the next place in the direction it was moving: one notch of the wheel is one step, never a step back.
    property real fromY: 0
    function rest() {
        var y = flick.contentY, by = y - col.fromY, i, best = 0, s = col.stops;
        for (i = 1; i < s.length; i++) if (Math.abs(s[i].y - y) < Math.abs(s[best].y - y)) best = i;
        if (by > 4) while (best < s.length - 1 && s[best].y < y - 4) best++;
        if (by < -4) while (best > 0 && s[best].y > y + 4) best--;
        col.go(best);
    }
    // the next pieces that wait, or back to the top
    function onward() {
        if (col.at >= col.stops.length - 1) { col.go(0); return; }
        for (var i = col.at + 1; i < col.stops.length - 1; i++) if (col.stops[i].a > col.last) break;
        col.go(i);
    }
    function measure() {
        return JSON.stringify({ height: Math.round(col.height), room: Math.round(col.room), total: Math.round(col.total), first: col.first, last: col.last, stops: col.stops.map(function (s) { return Math.round(s.y); }), at: col.at, foot: Math.round(col.foot),
            ground: under.kind, pieces: col.shownNow().map(function (s, i) { return s + " " + Math.round(col.tall[i] || 0); }), ink: col.shownNow().map(function (s) { var c = col.cardFor(s); return (c.pk.dark ? "dark" : "white") + (c.pk.veil > 0 ? "+" + c.pk.veil.toFixed(2) : ""); }) });
    }

    // ── white words or dark ones, for each piece where it stands at rest ──
    readonly property string plan: words.plan
    onPlanChanged: col.judgeSoon()
    function judgeSoon() { Qt.callLater(col.judgeAll); }
    function wordsIn(it, to, dx, dy, out) {
        for (var i = 0; i < it.children.length; i++) {
            var c = it.children[i];
            if (!c.visible) continue;
            if (c.tone !== undefined && c.contentWidth !== undefined) {
                if (c.text === "" || c.width < 1) continue;
                var p = c.mapToItem(to, 0, 0), cw = Math.min(c.width, c.contentWidth), slack = c.width - cw;
                out.push({ x: p.x + dx + (c.horizontalAlignment === Text.AlignRight ? slack : c.horizontalAlignment === Text.AlignHCenter ? slack / 2 : 0), y: p.y + dy + c.height * 0.12, w: cw, h: c.height * 0.76, tone: c.tone });
            } else col.wordsIn(c, to, dx, dy, out);
        }
        return out;
    }
    function decide(ink, list) {
        var r = under.judge(list, ink.dark);
        ink.dark = r.dark; ink.veil = r.veil;
        if (!ink.judged) { ink.judged = true; Qt.callLater(function () { ink.moves = true; }); }
    }
    // one ink for each widget, kept when its piece goes: the words of a piece that is just closing still ask for it
    Component { id: inkC; WidgetInk { ground: under } }
    property var inks: ({})
    function inkFor(slug) { if (!col.inks[slug]) col.inks[slug] = inkC.createObject(col); return col.inks[slug]; }
    property int judged: 0                    // how often it was decided (for the tests)
    function judgeAll() {
        if (!col.decide || !col.resting || under.kind === "reading") return;      // (gone: see relayout)
        var ox = under.stripX;
        for (var i = 0; i < rep.count && col.onWall; i++) {
            var pc = col.pieceAt(i);
            if (!pc || !pc.face) continue;
            // a piece that is not in view is decided for the edge it will come in by
            var y = i < col.first ? col.topY : i > col.last ? Math.max(col.topY, col.topY + col.room - pc.height) : col.topY + pc.slotY - col.stop.y;
            var list = col.wordsIn(pc.face, pc, ox + col.bleed, y, []), l = 1e6, t = 1e6, r = 0, b = 0;
            col.decide(pc.pk, list);
            list.forEach(function (q) { l = Math.min(l, q.x); t = Math.min(t, q.y); r = Math.max(r, q.x + q.w); b = Math.max(b, q.y + q.h); });
            pc.box = r > 0 ? Qt.rect(Math.round(l - ox - col.bleed), Math.round(t - y), Math.round(r - l), Math.round(b - t)) : Qt.rect(0, 0, 0, 0);
        }
        col.decide(moreInk, [{ x: ox + more.x, y: more.y, w: more.width, h: more.height, tone: 2 }]);
        col.judged++;
        col.looked = true;
    }

    // ── drag a piece up or down ──
    property string dragSlug: ""
    property real grabDY: 0                   // where in the piece the pointer took hold
    property real pointerVY: 0                // the pointer, in the column's own px
    function dragBegin(pc, vy, cardY) { settle.stop(); col.grabDY = cardY; col.pointerVY = vy; col.dragSlug = pc.slug; }
    function dragStep() {
        for (var guard = 0; guard < 8; guard++) {
            var i = col.shownNow().indexOf(col.dragSlug);
            if (i < 0) return;
            var me = col.pieceAt(i), c = me.dragY - col.topY + me.height / 2, nx = i + 1 < rep.count ? col.pieceAt(i + 1) : null, pv = i > 0 ? col.pieceAt(i - 1) : null;
            if (nx && c > nx.slotY + nx.height / 2) { slots.move(i, i + 1, 1); col.place(); continue; }
            if (pv && c < pv.slotY + pv.height / 2) { slots.move(i, i - 1, 1); col.place(); continue; }
            return;
        }
    }
    function dragEnd() {
        if (col.dragSlug === "") return;
        col.dragSlug = "";
        var s = col.shownNow(), w = col.want;
        if (s.join() !== w.join()) col.call("saveOrder", col.merged(s));
        col.relayout();
        col.fromY = flick.contentY;
        col.rest();
    }
    Timer {                                   // near the top or the foot the column scrolls under the piece that is carried
        interval: 16; repeat: true
        running: col.dragSlug !== "" && (col.pointerVY < col.topY + Theme.s8 || col.pointerVY > col.height - Theme.s10)
        onTriggered: {
            var hi = Math.max(0, col.total - col.room);
            flick.contentY = Math.max(0, Math.min(hi, flick.contentY + (col.pointerVY < col.topY + Theme.s8 ? -Theme.s4 : Theme.s4)));
            col.dragStep();
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: (col.stops.length ? col.stops[col.stops.length - 1].y : 0) + col.height
        flickDeceleration: 1500; maximumFlickVelocity: 4000                    // Classic's own numbers
        boundsBehavior: Flickable.DragAndOvershootBounds
        interactive: col.dragSlug === ""
        onMovementStarted: { settle.stop(); col.fromY = flick.contentY; }
        onMovementEnded: col.rest()
        NumberAnimation { id: settle; target: flick; property: "contentY"; duration: Theme.durBase; easing.type: Easing.OutCubic }
        Repeater {
            id: rep
            model: slots
            onItemRemoved: col.layoutSoon()
            Item {
                id: pc
                required property string slug
                required property int index
                property real slotY: 0
                readonly property bool dragging: col.dragSlug === pc.slug
                readonly property real dragY: col.pointerVY + flick.contentY - col.grabDY
                readonly property bool whole: !col.resting || (pc.index >= col.first && pc.index <= col.last)
                readonly property var face: ld.item
                readonly property WidgetInk pk: col.inkFor(pc.slug)
                property rect box: Qt.rect(0, 0, 0, 0)                         // round all the words of the piece
                x: col.bleed
                y: pc.dragging ? pc.dragY : col.topY + pc.slotY
                z: pc.dragging ? 10 : 0
                width: col.pw; height: pc.face ? pc.face.implicitHeight : 0
                enabled: pc.whole && col.ready
                opacity: pc.whole ? 1 : 0
                onHeightChanged: col.layoutSoon()
                Behavior on opacity { NumberAnimation { duration: Theme.durBase } }
                Behavior on y { enabled: col.animOn && !pc.dragging; NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
                Accessible.role: Accessible.Grouping
                Accessible.name: menus.titles[pc.slug] || pc.slug
                // the soft shade behind the words: one cloud for the piece, full under every word, gone 34 px outside them
                SoftShadow {
                    visible: pc.pk.veilNow > 0 && pc.box.width > 0
                    x: pc.box.x - 26; y: pc.box.y - 22; width: pc.box.width + 52; height: pc.box.height + 44
                    radius: 30; blur: 34; spread: 0
                    color: Theme.soften(pc.pk.shade, pc.pk.veilNow)
                }
                // Presses that land on nothing of the face's own: a click opens the app (on the note it puts the caret into
                // the line), a drag carries the piece (on the note it takes the note off, onto the desktop), a right click
                // opens the menu. The wheel goes on to the column.
                MouseArea {
                    id: bg
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    preventStealing: true
                    readonly property bool note: pc.slug === "sticky"
                    property bool tearing: false
                    property bool moved: false
                    property real px: 0
                    property real py: 0
                    cursorShape: pc.dragging || bg.tearing ? Qt.ClosedHandCursor : bg.note ? Qt.IBeamCursor : Qt.PointingHandCursor
                    onPressed: function (m) {
                        bg.moved = false; bg.tearing = false;
                        var w = bg.mapToItem(col, m.x, m.y);
                        bg.px = w.x; bg.py = w.y;
                    }
                    onPositionChanged: function (m) {
                        if (!(m.buttons & Qt.LeftButton)) return;
                        var w = bg.mapToItem(col, m.x, m.y), dx = w.x - bg.px, dy = w.y - bg.py;
                        if (bg.note) {
                            if (!bg.tearing && Math.sqrt(dx * dx + dy * dy) < Application.styleHints.startDragDistance) return;
                            bg.moved = true; bg.tearing = true;
                            col.call("noteTearMove", col.h("notePage", 0), w.x, w.y);
                            return;
                        }
                        if (!bg.moved) {
                            if (Math.abs(dy) < Application.styleHints.startDragDistance) return;
                            bg.moved = true;
                            col.dragBegin(pc, bg.py, bg.py - (pc.y - flick.contentY));
                        }
                        col.pointerVY = w.y;
                        col.dragStep();
                    }
                    onReleased: function (m) {
                        if (m.button !== Qt.LeftButton) return;
                        if (bg.tearing) {
                            var w = bg.mapToItem(col, m.x, m.y);
                            bg.tearing = false;
                            col.call("noteTearDrop", col.h("notePage", 0), w.x, w.y);
                        } else if (bg.moved) col.dragEnd();
                    }
                    onCanceled: { if (bg.tearing) { bg.tearing = false; col.call("ghostHide"); } else if (bg.moved) col.dragEnd(); }
                    onClicked: function (m) {
                        if (bg.moved) return;
                        var n = bg.note && pc.face ? pc.face.note : null, q = n ? bg.mapToItem(n, m.x, m.y) : null, r = n ? n.lineAt(q.y) : null;
                        if (m.button === Qt.RightButton) {
                            if (r) { col.lastMenu = menus.forLine(r); col.call("openMenu", col.lastMenu, r.text); }
                            else col.openMenuFor(pc.slug);
                        } else if (n && q.y >= 0) n.clickAt(q.x, q.y);
                        else col.activate(pc.slug);
                    }
                }
                HoverHandler { onHoveredChanged: if (pc.slug === "sticky") col.stickyHover = hovered }
                Loader {
                    id: ld
                    readonly property WidgetInk pk: pc.pk
                    readonly property int sz: col.sz(pc.slug)
                    readonly property bool dragging: pc.dragging
                    width: col.pw
                    sourceComponent: col.faces[pc.slug] || null
                }
            }
        }
    }

    // how many wait below; at the end, the way back up
    WidgetInk { id: moreInk; ground: under }
    SoftShadow {
        visible: moreInk.veilNow > 0
        opacity: more.opacity
        x: more.x - 26; y: more.y - 20; width: more.width + 52; height: more.height + 40
        radius: 24; blur: 28; spread: 0
        color: Theme.soften(moreInk.shade, moreInk.veilNow)
    }
    Row {
        id: more
        x: col.bleed + Math.round((col.pw - width) / 2)
        anchors { bottom: parent.bottom; bottomMargin: Theme.s2 }
        spacing: Theme.s3
        opacity: col.waits && col.resting ? 1 : 0
        NyxIcon { anchors.verticalCenter: parent.verticalCenter; name: col.below > 0 ? "down" : "up"; size: 10; color: moreInk.c2 }
        Text {
            textFormat: Text.PlainText; renderType: Theme.textCrisp; font.family: Theme.fUi; font.pixelSize: col.px(11); color: moreHov.hovered ? moreInk.c0 : moreInk.c2
            text: col.below > 0 ? qsTr("%1 more").arg(col.below) : qsTr("%1 above").arg(col.first)
        }
        layer.enabled: !moreInk.flat
        layer.effect: MultiEffect { shadowEnabled: true; shadowColor: moreInk.dark ? under.shadeLight : "black"; shadowBlur: 0.4; shadowHorizontalOffset: 0; shadowVerticalOffset: 0; autoPaddingEnabled: true }
        HoverHandler { id: moreHov; enabled: more.opacity > 0; cursorShape: Qt.PointingHandCursor; margin: 6 }
        TapHandler { enabled: more.opacity > 0; margin: 6; onTapped: col.onward() }
    }
}
