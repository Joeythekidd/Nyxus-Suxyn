pragma ComponentBehavior: Bound
// Nyxus Suxyn — AppCornerArt (T-0317): a still picture of the night sky, in ASCII characters, behind a window's corner.
//
// The owner, 2026-12-28: art "in the right upper corner ... that sits behind the rest of the stuff so it naturally looks
// like it's there but you can only see so much because the rest is covered". So this is laid UNDER the window's chrome and
// content, and what stands in front of it covers it: a character that would lie under one of `covers` is not drawn at all
// (the cards are glass, so drawing it and hoping would put dots behind their text).
//
//   piece      which picture: one of the 28 of appkit/CornerArt.js PIECES. "" draws nothing.
//   place      where it stands, from one row of appkit/CornerArtPlaces.js: { piece, seed, dx, dy, k }. It sets the piece, its
//              middle and its size (CornerArt.fit: the size of the moon in Files) from this item's top RIGHT corner. A
//              caller that sets piece, pieceX, pieceY and pieceR itself (Files) leaves it null.
//   pieceX, pieceY, pieceR   the middle of the piece from this item's top left, and its radius, in pixels
//   covers     the items in front of the picture. Each one's place is read when the picture is painted.
//   coverKey   anything that changes when one of `covers` has moved or come or gone: the picture is painted again, once,
//              after the changes have settled (a window being dragged wider paints it once, not at every step).
//
// WHAT STANDS IN FRONT, FOUND BY ITSELF (T-0319). `over` names the item that holds the page or the app's content. The art
// walks it and leaves out every character under a word, a picture, a drawing, a filled or outlined box, a control and
// the body of a button, each with `coverPad` round it. Not cut out: a card's own ground and frame (the art is seen
// THROUGH the glass) and a hairline. A list that can scroll is cut out whole: its words move, and the picture does not.
//   The walk is one shot and only ever started by a change: a thing in the picture's band came, went, moved or grew
// past the place that was kept free for it (`mask`, in characters). A number that changes inside its own place starts
// nothing, and a place once kept is not given back for a few characters' difference, so a window full of live figures
// comes to rest after its first moments. Nothing is painted before the first walk, and what moves onto the painted picture
// later (a page fills in) takes its characters away before the next frame is drawn: never a frame under a word.
//
// WHAT IT COSTS. Painted once into a Canvas and then it is a picture: no timer runs, nothing animates, nothing is asked
// while the window sits there, shown, hidden, minimised or with the screens off. `settle` is one shot and only starts
// from a change, and so is `lookSoon`. The characters are their own 5 x 7 dots (CornerArt.js), so no fixed-width typeface is involved.
//
// It is decoration: it takes no pointer, no key and no focus (`enabled: false`, no handler in it), and assistive
// technology does not hear of it. High contrast draws none of it.
import QtQuick
import "appkit/CornerArt.js" as CornerArt
import "MbPaint.js" as MbPaint

Item {
    id: art

    property string piece: ""
    property real pieceX: 0
    property real pieceY: 0
    property real pieceR: 0
    property int seed: 0
    property real pieceFlat: 1                   // the constellation only: its height, as a part of what it is by nature (for a low strip)
    property real starGate: 0                    // above 0: exactly this few stars, whatever the piece (a page with a few stars only)
    property real stars: 0.975                   // how few stars: a cell holds one when its number is above this
    property var covers: []
    property string coverKey: ""
    property real coverPad: Theme.s2
    property real strength: 0.92
    property var place: null
    property Item over: null
    readonly property var fit: art.place ? CornerArt.fit(art.place.piece) : null
    readonly property real fitK: art.place && art.place.k ? art.place.k : 1
    Binding on piece { when: art.place !== null; value: art.place ? art.place.piece : "" }
    Binding on pieceX { when: art.place !== null; value: art.fit ? art.width + art.fit.x + (art.place.dx || 0) : 0 }
    Binding on pieceY { when: art.place !== null; value: art.fit ? art.fit.y + (art.place.dy || 0) : 0 }
    Binding on pieceR { when: art.place !== null; value: art.fit ? art.fit.r * art.fitK : 0 }
    Binding on seed { when: art.place !== null; value: art.place && art.place.seed ? art.place.seed : 0 }
    readonly property bool drawn: art.piece.length > 0 && !Theme.highContrast && art.width >= CornerArt.CW && art.height >= CornerArt.CH
    // what was painted last, for tests: how many characters, how many more a cover took away, and the picture itself
    property int inked: 0
    property int covered: 0
    property int paints: 0
    property var picture: null                   // the characters on the canvas
    // the same, for who asks from outside: null between a change and the sweep before the next frame, when it is not settled yet what that frame shows
    readonly property var painted: art.pending ? null : art.picture
    property int looks: 0
    // how many characters of the painted picture stand under the item `it` (there must be none under a cover)
    function inkUnder(it) {
        if (!art.painted || !it) return 0;
        const q = art.frontRect(it);
        return CornerArt.inkedIn(art.painted, { x: q.x, y: q.y, w: q.width, h: q.height });
    }
    // Where a cover stands, in this picture's own measure. Words stand where their letters are, not across the whole
    // width they were given: a short line in a wide column leaves the rest of the column to the picture.
    function frontRect(it) {
        let ox = 0, w = it.width;
        if (typeof it.text === "string" && it.contentWidth !== undefined && it.contentWidth < w) {
            const al = it.effectiveHorizontalAlignment !== undefined ? it.effectiveHorizontalAlignment : it.horizontalAlignment;
            if (al === Text.AlignRight) ox = w - it.contentWidth; else if (al === Text.AlignHCenter) ox = (w - it.contentWidth) / 2;
            w = it.contentWidth;
        }
        return cv.mapFromItem(it, ox, 0, w, it.height);
    }

    // The ramp of the system's own meters: wine, its lighter wine, the copper, and a pale tip. Then the stars' two greys.
    readonly property var ramp: {
        const stops = [Theme.wineLine, Theme.wineGraph, Theme.meterCopper, Qt.tint(Theme.meterCopper, Theme.soften(Theme.swaW, 0.55))];
        const at = [0, 0.33, 0.70, 1], out = [""];
        for (let lvl = 1; lvl <= 10; lvl++) {
            const t = (lvl - 1) / 9;
            let i = 1;
            while (i < at.length - 1 && t > at[i]) i++;
            const a = stops[i - 1], b = stops[i], f = (t - at[i - 1]) / (at[i] - at[i - 1]);
            out.push(MbPaint.css(Qt.rgba(a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, 1), 1));
        }
        out.push(MbPaint.css(Theme.swaW, 0.42));
        out.push(MbPaint.css(Theme.swaW, 0.86));
        return out;
    }
    readonly property string paintKey: [art.piece, art.pieceX, art.pieceY, art.pieceR, art.pieceFlat, art.seed, art.stars, art.starGate, art.ramp.join()].join("|")

    enabled: false
    visible: art.drawn
    opacity: art.strength
    Accessible.ignored: true

    onPaintKeyChanged: cv.requestPaint()
    onCoverKeyChanged: settle.restart()
    onCoversChanged: settle.restart()

    // ---- what stands in front, found by itself (`over`) ----------------------------------------------------------------
    property var mask: null                      // per character of the picture: 1 = kept free. null = not looked yet
    property var seen: null                      // the things that are watched already
    property int calm: 0                         // how many looks in a row changed nothing
    property real lastLook: 0
    property bool late: false                    // something changed while the window was not shown
    readonly property bool shown: art.drawn && !!art.Window.window && art.Window.window.visible
    readonly property int cols: Math.floor(cv.width / CornerArt.CW)
    readonly property int rows: Math.floor(cv.height / CornerArt.CH)
    onOverChanged: { art.mask = null; art.seen = null; art.ask(); }
    onPlaceChanged: { art.mask = null; art.ask(); }           // another room in the same window: nothing of its piece before it was looked over
    onShownChanged: if (art.shown && (art.late || art.mask === null)) art.ask()
    onColsChanged: { art.mask = null; art.ask(); }
    onRowsChanged: { art.mask = null; art.ask(); }
    Component.onCompleted: art.ask()
    function ask() {
        if (!art.over || lookSoon.running) return;
        if (!art.shown) { art.late = true; return; }
        if (Date.now() - art.lastLook > 5000) art.calm = 0;       // a page that was quiet answers its next change at once
        lookSoon.start();
    }
    // NEVER UNDER A WORD, NOT FOR ONE FRAME. A look is put off until the page is quiet, but what moves onto the picture does
    // not wait for it. Everything watched that changed is noted here (`touch`), and before the next frame is drawn (`sweep`:
    // at the end of the change, and once more when the layouts have put everything in its place) the characters under it
    // are taken out of the picture. Until the picture is painted again without them it is not shown (`stale`). The look
    // that follows gives back what became free.
    property var touched: null                   // what changed since the last sweep: a Set of things, each with all that is in it
    property bool pending: false
    property bool stale: false
    function touch(it) {
        if (!art.over || !art.mask) return;      // nothing was painted yet: the first look sees it
        if (art.touched === null) art.touched = new Set();
        art.touched.add(it);
        if (!art.pending) { art.pending = true; Qt.callLater(art.sweep); }
    }
    function sweep() {
        if (!art || typeof art.takeOut !== "function") return;
        const all = art.touched;
        art.touched = null;
        if (all && art.over && art.mask && art.mask.length === art.cols * art.rows) art.takeOut(all);
        art.pending = false;
    }
    function takeOut(all) {
        const now = new Array(art.mask.length).fill(0), left = { n: 6000 };
        all.forEach(function (it) {
            if (!it || it.visible !== true) return;
            // what the things it stands in let through of it; nothing to do when one of them is looked at whole already
            let clip = null, frame = false, depth = 0;
            for (let p = it; p !== art.over; ) {
                p = p.parent;
                if (!p || all.has(p)) return;
                if (p.noteRoom !== undefined) frame = true;
                if (p.clip === true && p.width > 0 && p.height > 0) clip = art.within(cv.mapFromItem(p, 0, 0, p.width, p.height), clip);
                depth += 1;
            }
            art.front(it, depth, clip, frame, now, left);
        });
        let hit = false;
        const pic = art.picture, same = pic && pic.g.length === now.length;
        for (let i = 0; i < now.length; i++) if (now[i] && !art.mask[i]) { art.mask[i] = 1; if (same && pic.g[i] > 0) { pic.g[i] = 0; hit = true; } }
        if (hit) { art.stale = true; cv.requestPaint(); }
    }
    Connections { target: art.pending ? art.Window.window : null; function onAfterAnimating() { art.sweep(); } }
    // the picture itself moved (the window is being made wider): everything stands somewhere else in it
    onXChanged: if (art.over) { art.touch(art.over); art.ask(); }
    onYChanged: if (art.over) { art.touch(art.over); art.ask(); }

    // A thing in the band is watched once. One that moves or grows inside the place that is kept free for it and for what
    // it holds (a figure, a meter's fill, the end dot of a live line) asks for nothing.
    function watch(it) {
        // (a Set, never a WeakSet: Qt 6.12 dies in WeakSet.has once one of its items has been destroyed)
        if (art.seen === null) art.seen = new Set();
        if (art.seen.has(it)) return;
        if (art.seen.size > 1500) { const live = new Set(); art.seen.forEach(function (x) { if (x && x.parent) live.add(x); }); art.seen = live; }
        art.seen.add(it);
        // A page that is being taken down still hears its children go, when the art has no functions of its own any more:
        // then there is nothing to ask (`gone`).
        const gone = function () { return !art || typeof art.keeps !== "function" || !it; };
        const moved = function () {
            if (gone() || !it.visible || (art.keeps(it) && art.knows(it))) return;       // (what is hidden asks when it is shown)
            art.touch(it);
            art.ask();
        };
        const filled = function () { if (gone()) return; art.touch(it); art.ask(); };
        let turns = 0, first = 0, last = 0;
        it.visibleChanged.connect(function () {                       // a light that goes on and off (the clock's second) is no change of the page
            if (gone()) return;
            const now = Date.now(), kept = it.visible && art.keeps(it);
            if (it.visible && !kept) art.touch(it);
            if (now - last > 5000) { turns = 0; first = now; }
            last = now;
            turns += 1;
            if ((turns > 4 && art.lastLook > first) || kept) return;
            art.ask();
        });
        it.childrenChanged.connect(filled);
        it.xChanged.connect(moved); it.yChanged.connect(moved);
        it.widthChanged.connect(moved); it.heightChanged.connect(moved);
        it.activeFocusOnTabChanged.connect(moved);                    // a row that can be pressed from now on
        if (it.contentWidth !== undefined && it.contentWidthChanged) { it.contentWidthChanged.connect(moved); it.contentHeightChanged.connect(moved); }
        if (it.contentY !== undefined && it.contentYChanged) it.contentYChanged.connect(filled);
    }
    function cellsOf(q) {                        // the characters under a rectangle, with the room round it
        const m = art.coverPad;
        return { c0: Math.max(0, Math.floor((q.x - m) / CornerArt.CW)), c1: Math.min(art.cols - 1, Math.ceil((q.x + q.width + m) / CornerArt.CW) - 1),
                 r0: Math.max(0, Math.floor((q.y - m) / CornerArt.CH)), r1: Math.min(art.rows - 1, Math.ceil((q.y + q.height + m) / CornerArt.CH) - 1) };
    }
    function keeps(it) {                         // is the place it stands in kept free already?
        if (!art.mask) return false;
        let q = art.frontRect(it);
        if (it.children.length > 0) {
            const c = it.childrenRect, x0 = Math.min(0, c.x), y0 = Math.min(0, c.y);
            q = cv.mapFromItem(it, x0, y0, Math.max(it.width, c.x + c.width) - x0, Math.max(it.height, c.y + c.height) - y0);
        }
        const k = art.cellsOf(q);
        for (let r = k.r0; r <= k.r1; r++) for (let c = k.c0; c <= k.c1; c++) if (!art.mask[r * art.cols + c]) return false;
        return true;
    }
    function within(q, clip) {                   // the part of a rectangle that a clipping thing round it lets through
        return { x0: Math.max(q.x, clip ? clip.x0 : -1e6), y0: Math.max(q.y, clip ? clip.y0 : -1e6),
                 x1: Math.min(q.x + q.width, clip ? clip.x1 : 1e6), y1: Math.min(q.y + q.height, clip ? clip.y1 : 1e6) };
    }
    function keep(q, clip, now) {                // marks the characters under a rectangle
        const b = art.within(q, clip);
        if (b.x1 <= b.x0 || b.y1 <= b.y0) return;
        const k = art.cellsOf({ x: b.x0, y: b.y0, width: b.x1 - b.x0, height: b.y1 - b.y0 });
        for (let r = k.r0; r <= k.r1; r++) for (let c = k.c0; c <= k.c1; c++) now[r * art.cols + c] = 1;
    }
    // marks in `now` what of `it`, and of all that is in it, stands in front of the picture, and watches it
    function front(it, depth, clip, frame, now, left) {
        if (!it || depth > 64 || left.n-- <= 0 || it === art) return;
        const pad = art.coverPad, big = 0.30 * art.width * art.height;
        const q = cv.mapFromItem(it, 0, 0, it.width, it.height), w = q.width, h = q.height, sized = w > 0 && h > 0;
        const inBand = !sized || (q.x < art.width + pad && q.x + w > -pad && q.y < art.height + pad && q.y + h > -pad);
        if (!inBand) {
            // out of the band, and what is in it stays in it: nothing of it can stand in front of the picture. It is
            // still watched: it may come in.
            const c = it.childrenRect;
            if (it.clip === true || (c.x >= 0 && c.y >= 0 && c.x + c.width <= it.width && c.y + c.height <= it.height)) { if (depth < 16) art.watch(it); return; }
        }
        if (inBand) art.watch(it);
        if (!it.visible) return;
        const inFrame = frame || it.noteRoom !== undefined;      // a card's own frame (BoardFrame): only its name and its note are in front
        if (inBand && sized) {
            const area = w * h, thin = w <= 2 || h <= 2;
            if (it.flicking !== undefined && it.contentY !== undefined && it.interactive !== false
                && (it.contentHeight > it.height + 1 || it.contentWidth > it.width + 1)) { art.keep(q, clip, now); return; }      // it scrolls: its words move under the picture
            const word = typeof it.text === "string" && it.contentWidth !== undefined && it.text !== "";
            const pic = it.source !== undefined && it.status !== undefined && String(it.source) !== "";
            const drawing = (typeof it.requestPaint === "function" || it.preferredRendererType !== undefined) && area < big;
            const box = it.border !== undefined && it.color !== undefined && area < big
                        && (!thin || (!it.gradient && it.color.a * Math.max(it.color.r, it.color.g, it.color.b) > 0.55))          // (a dim hairline, or one that fades out, is not in front of anything; a bright tick is)
                        && (it.color.a > 0.04 || (it.border.width > 0 && it.border.color.a > 0.04));
            const pool = it.feather !== undefined && it._on === true && it.strength > 0 && area < big;                   // MbPool: the body of a button
            const control = it.activeFocusOnTab === true && h <= 64;       // however wide. A tall tile has no body of its own: its words are cut out, not its glass
            if (word) art.keep(art.frontRect(it), clip, now);
            if (!inFrame && (pic || drawing || box || pool || control)) art.keep(q, clip, now);
        }
        const inner = it.clip === true && sized ? art.within(q, clip) : clip, k = it.children;
        for (let i = 0; k && i < k.length; i++) art.front(k[i], depth + 1, inner, inFrame, now, left);
    }
    function knows(it) {                         // is all that stands in it watched? (a row may have got something new while it was elsewhere)
        for (let i = 0; i < it.children.length; i++) if (it.children[i] !== art && !art.seen.has(it.children[i])) return false;
        return true;
    }
    function look() {
        if (!art.over || art.cols <= 0 || art.rows <= 0) return;
        art.looks += 1;
        art.lastLook = Date.now();
        art.late = false;
        const cols = art.cols, rows = art.rows, now = new Array(cols * rows).fill(0);
        art.front(art.over, 0, null, false, now, { n: 6000 });
        // a slip of sky between two things that stand close together is no sky, it is litter: it is left out too
        for (let c = 0; c < cols; c++) {
            let last = -1;
            for (let r = 0; r < rows; r++) if (now[r * cols + c]) { if (last >= 0 && r - last > 1 && r - last <= 3) for (let i = last + 1; i < r; i++) now[i * cols + c] = 1; last = r; }
        }
        for (let r = 0; r < rows; r++) {
            let last = -1;
            for (let c = 0; c < cols; c++) if (now[r * cols + c]) { if (last >= 0 && c - last > 1 && c - last <= 8) for (let i = last + 1; i < c; i++) now[r * cols + i] = 1; last = c; }
        }
        let more = 0, fewer = 0;
        const old = art.mask;
        if (old) for (let i = 0; i < now.length; i++) { if (now[i] && !old[i]) more++; else if (old[i] && !now[i]) fewer++; }
        const few = 0.04 * now.length;
        if (old && more === 0 && fewer <= few) { art.calm = Math.min(3, art.calm + 1); return; }
        if (old && fewer <= few) for (let i = 0; i < now.length; i++) if (old[i]) now[i] = 1;      // it only grew: what was kept stays kept
        art.calm = 0;
        art.mask = now;
        cv.requestPaint();
    }
    // One shot. When looks keep finding nothing new the next one waits longer: 250 ms, then up to 2 s.
    Timer { id: lookSoon; interval: Math.min(2000, 250 * Math.pow(2, art.calm)); onTriggered: art.look() }

    Timer { id: settle; interval: Theme.durBase; onTriggered: cv.requestPaint() }

    Canvas {
        id: cv
        anchors.fill: parent
        opacity: art.stale ? 0 : 1
        onPaint: {
            const g = getContext("2d");
            g.reset();
            art.paints += 1;
            art.stale = false;
            if (!art.drawn || (art.over && !art.mask)) { art.inked = 0; art.covered = 0; art.picture = null; return; }
            const pic = CornerArt.grid({ piece: art.piece, cols: Math.floor(cv.width / CornerArt.CW), rows: Math.floor(cv.height / CornerArt.CH),
                                         cw: CornerArt.CW, ch: CornerArt.CH, cx: art.pieceX, cy: art.pieceY, r: Math.max(1, art.pieceR),
                                         seed: art.seed, stars: art.stars, flat: art.pieceFlat, gate: art.starGate > 0 ? art.starGate : undefined });
            const whole = CornerArt.inked(pic), front = [];
            for (let i = 0; i < art.covers.length; i++) {
                const it = art.covers[i];
                if (!it || !it.visible || it.width <= 0 || it.height <= 0) continue;
                const q = art.frontRect(it);
                front.push({ x: q.x, y: q.y, w: q.width, h: q.height });
            }
            CornerArt.blank(pic, front, art.coverPad);
            if (art.over && art.mask.length === pic.g.length) for (let i = 0; i < pic.g.length; i++) if (art.mask[i]) pic.g[i] = 0;
            art.inked = CornerArt.inked(pic);
            art.covered = whole - art.inked;
            art.picture = pic;
            CornerArt.paint(g, pic, art.ramp, 1);
        }
    }
}
