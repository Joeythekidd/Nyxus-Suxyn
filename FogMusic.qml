// Nyxus Suxyn — the music view INSIDE the fog bar.            bar lane · 2026-11-28
//
// One lyric line at a time and a drift of notes, standing IN the fog and not
// laid over it. This item is never seen: BarSeam hands it to the bar's Swirl
// as `inlaySource`, which takes it as a texture and draws the fog round it
// (swirl_view.frag § SOMETHING STANDING IN THE FOG).
//
// ⚠ THE COLOURS HERE ARE NOT COLOURS. A thing's `color` is three facts the
// fog reads: red = its STAGE (0 not yet there … 0.5 formed and held … 1 gone), green/blue =
// which of the fog's three lights it is (none = the lyric's, green = warm
// note, blue = cool note). Its `opacity` is how much of it there is. Looked
// at directly this item is black and red smears — that is correct.
//
// WHERE things are in the fog at each moment is FogMusic.js (pure arithmetic,
// run by this file, the lab and the concept page alike). This file only owns
// the clock, the pool and the feed.
//
// There is no bar-style visualizer in here on purpose (owner direction §3:
// "Remove the bar-style visualizer … Replace it with lightning-in-the-
// clouds"); the lightning is BarSeam's.
import QtQuick
import "FogMusic.js" as FM

Item {
    id: fm

    // ── geometry: this item is the bar's Swirl, TWICE OVER ───────────────
    // Two layers, one above the other, each `layerH` high: consecutive lyric
    // lines go in different layers, so one can leave while the next arrives
    // through it and the fog can still tell them apart. Notes are in the
    // first. (`height` must be 2 × layerH.)
    property real layerH: height / 2
    property real barTop: 0             // y of the bar's top edge in here
    property real barH: 84
    // the line lives in one clear span of the bar; notes rise in any of them
    property real lyricX0: 0.03 * width
    property real lyricX1: 0.45 * width
    property var noteSpans: [[0.02, 0.46], [0.56, 0.98]]
    property real riseAbove: 26         // px a note drifts up over its life
    property string fontFamily: ""
    property int linePx: 38             // "too small, thin" at 28 (owner)
    property int poolSize: 14

    // ── feed ─────────────────────────────────────────────────────────────
    property bool active: false         // music is playing and the bar is fog
    property var lines: []              // [[start s, end s, text], …]
    property bool lyricsLoaded: false   // a synced timeline exists
    property string title: ""
    property real posBase: 0            // song position (s) …
    property double posBaseMs: 0        // … as of this Date.now()
    property real energy: 0             // Beat.energy
    property real kick: 0               // Beat.kick

    // true while there is anything in the fog (it keeps the clock running
    // after the music stops, until the last note has dissolved)
    readonly property bool busy: active || _live > 0
    property int _live: 0

    // a function, not a binding: a binding on Date.now() is read once and never again
    function songPos() { return posBase + (Date.now() - posBaseMs) / 1000; }

    // ── the lyric: two slots, a line in one while the last leaves the other
    property double _stopMs: 0
    onActiveChanged: if (!active) _stopMs = Date.now()
    property int _idx: -1               // last line whose arrival has begun
    property double _trackAt: 0         // when this title was first seen
    onTitleChanged: { _trackAt = Date.now(); _idx = -1; }
    onLinesChanged: _idx = -1

    Repeater {
        id: slots
        model: 2
        Text {   // pixel-lint: type — neon lyric line living inside the bar fog: a glow source, fitted and in motion, intentionally soft
            property real depth: 1
            x: fm.lyricX0; width: fm.lyricX1 - fm.lyricX0
            height: Theme.px(fm.linePx * 1.5)
            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            font.family: fm.fontFamily; font.pixelSize: fm.linePx; font.weight: Font.DemiBold  // heavier: a script needs it to read as neon
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 17
            maximumLineCount: 1; elide: Text.ElideRight
            renderType: Text.QtRendering
            color: Qt.rgba(depth, 0, 0, 1)
            opacity: 0; visible: opacity > 0.002
            transformOrigin: Item.Center
        }
    }
    // the stage of the line in each layer (−1 = none): the Swirl draws each
    // line's ribbon from it
    property real stage0: -1
    property real stage1: -1
    readonly property real lineY: (barTop + barH * 0.46) / Math.max(1, layerH)
    // ── WHERE A LINE LANDS · the live bar's own rule ─────────────────────
    // BarSpectrum picks a spectrum BIN (weighted by the levels when it has
    // them, uniform when it does not), turns it into an x, jitters it by 4% of
    // the bar's width, and then LyricPhrase.place snaps it into a run that is
    // actually free, so the line walks the bar instead of parking in one gap.
    // Same shape here, with the two runs either side of the clock as the free
    // spans. Each line therefore appears somewhere different.
    readonly property var lineSpans: [[0.02, 0.44], [0.56, 0.97]]
    function _placeLine(it) {
        const n = 16;
        const bi = Math.floor(Math.random() * n);
        const cx = ((bi + 0.5) / n) * width + (Math.random() - 0.5) * width * 0.04;
        const w = Math.min(it.implicitWidth, width * 0.40), box = w + 10;
        it.width = box;
        let best = null, bestD = Infinity;
        for (let k = 0; k < lineSpans.length; k++) {
            const lo = lineSpans[k][0] * width, hi = lineSpans[k][1] * width;
            if (hi - lo < box) continue;
            const at = Math.max(lo + box / 2, Math.min(hi - box / 2, cx));
            const d = Math.abs(at - cx);
            if (d < bestD) { bestD = d; best = at; }
        }
        if (best === null) best = width * 0.23;
        it.x = best - box / 2;
    }
    function _put(slot, text, st) {
        const it = slots.itemAt(slot);
        if (!it) return 0;
        const on = st && st.a > 0.002;
        if (slot === 0) stage0 = on ? st.stage : -1; else stage1 = on ? st.stage : -1;
        if (!st || st.a <= 0.002) { it.opacity = 0; return 0; }
        if (it.text !== text) { it.text = text; fm._placeLine(it); }
        // pixel-lint: soft — this item is never drawn 1:1: it is the mask the fog shader reads (see the head of this file), and st.s is the note's or line's size on its way through the fog
        it.depth = st.stage; it.opacity = st.a; it.scale = st.s;
        it.y = slot * fm.layerH + fm.barTop + fm.barH * 0.46 - it.height / 2;
        return 1;
    }
    function _lyricTick() {
        let live = 0;
        if (!active) {
            // The music stopped. BarSeam is sinking the whole layer into the
            // fog (Swirl.inlayDepth → 1); the line stays where it is for that
            // long so there is something to sink, and is then let go.
            if (Date.now() - _stopMs < 1100) {
                for (let k = 0; k < 2; k++) { const it = slots.itemAt(k); if (it && it.opacity > 0.002) live++; }
                return live;
            }
            live += _put(0, "", null); live += _put(1, "", null); return live;
        }
        const L = lines;
        if (!lyricsLoaded || !L || L.length === 0) {
            // no timeline: the title, once, and then nothing (§1)
            live += _put(0, title, title !== "" ? FM.title((Date.now() - _trackAt) / 1000) : null);
            live += _put(1, "", null);
            return live;
        }
        const t = songPos();
        // walk to the last line whose arrival has begun; a seek back restarts the walk
        if (_idx >= L.length || (_idx >= 0 && t < L[_idx][0] - FM.LINE_IN - 0.05)) _idx = -1;
        while (_idx + 1 < L.length && t >= L[_idx + 1][0] - FM.LINE_IN) _idx++;
        for (let k = 0; k < 2; k++) {
            const i = _idx - k;                       // the arriving/current line, and the one before it
            if (i < 0) { live += _put((i & 1), "", null); continue; }
            const nx = i + 1 < L.length ? L[i + 1][0] : -1;
            live += _put(i & 1, L[i][2], FM.line(t, L[i][0], L[i][1], nx));
        }
        return live;
    }

    // ── the notes: a fixed pool, each one a life from 0 to 1 ─────────────
    readonly property var _glyphs: ["♪", "♫", "♩", "♬", "♪", "♫"]
    property var _notes: []             // per pool slot: null or { u, life, seed, x, gain, cool }
    property real _spawnAcc: 0
    property bool _kickUp: false
    Repeater {
        id: pool
        model: fm.poolSize
        Text {   // pixel-lint: type — floating note glyphs inside the bar fog: glow sources in motion, intentionally soft
            property real depth: 1
            property bool cool: false
            font.family: "DejaVu Sans"; font.pixelSize: 26
            renderType: Text.QtRendering
            color: Qt.rgba(depth, cool ? 0 : 1, cool ? 1 : 0, 1)
            opacity: 0; visible: opacity > 0.002
            transformOrigin: Item.Center
        }
    }
    function _spawn() {
        const N = _notes;
        for (let i = 0; i < poolSize; i++) {
            if (N[i]) continue;
            const seed = Math.random(), it = pool.itemAt(i);
            if (!it) return;
            // not through the words: a note rising across a line is clutter,
            // and the line is the thing being read
            let x = 0;
            for (let tries = 0; tries < 8; tries++) {
                const span = noteSpans[(Math.random() * noteSpans.length) | 0];
                x = (span[0] + (span[1] - span[0]) * Math.random()) * width;
                let clear = true;
                for (let k = 0; k < 2; k++) {
                    const ln = slots.itemAt(k);
                    if (!ln || ln.opacity < 0.05) continue;
                    const cx = ln.x + ln.width / 2, half = ln.contentWidth / 2 + 30;
                    if (x > cx - half && x < cx + half) clear = false;
                }
                if (clear) break;
            }
            // "at varied depths and speeds": where in the bar's height it
            // surfaces, how big it gets and how long it lives are its own
            N[i] = { u: 0, life: FM.noteLife(seed), seed: seed, x: x, gain: FM.noteGain(energy),
                     y0: barTop + barH * (0.34 + 0.56 * Math.random()) };
            it.text = _glyphs[(Math.random() * _glyphs.length) | 0];
            it.font.pixelSize = 30 + Math.round(26 * seed);        // smoke needs room: a stroke, its body, its trail
            it.cool = Math.random() < 0.30;
            return;
        }
    }
    function _noteTick(dt) {
        const N = _notes;
        if (active) {
            _spawnAcc += FM.noteRate(energy) * dt;
            const up = kick > 0.55;
            if (up && !_kickUp) _spawnAcc += 0.6;         // a kick brings one nearer
            _kickUp = up;
            while (_spawnAcc >= 1) { _spawnAcc -= 1; _spawn(); }
        }
        let live = 0;
        for (let i = 0; i < poolSize; i++) {
            const n = N[i], it = pool.itemAt(i);
            if (!n || !it) continue;
            n.u += dt;                                   // seconds lived
            if (n.u >= n.life) { N[i] = null; it.opacity = 0; continue; }
            const st = FM.note(n.u, n.life, n.seed);
            // pixel-lint: soft — this item is never drawn 1:1: it is the mask the fog shader reads (see the head of this file), and st.s is the note's or line's size on its way through the fog
            it.depth = st.stage; it.opacity = st.a * n.gain; it.scale = st.s;
            it.x = n.x + st.x - it.width / 2;
            it.y = n.y0 - riseAbove * st.y - it.height / 2;
            live++;
        }
        return live;
    }

    FrameAnimation {
        running: fm.busy
        onTriggered: fm._live = fm._lyricTick() + fm._noteTick(Math.min(0.1, frameTime > 0 ? frameTime : 1 / 60))
    }
    Component.onCompleted: { const a = []; for (let i = 0; i < poolSize; i++) a.push(null); _notes = a; _trackAt = Date.now(); }
}
