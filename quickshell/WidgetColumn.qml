// Nyxus Suxyn — WidgetColumn: the desktop widgets as ONE stream (redesign build phase, 2026-11-28).
//
// PORTED FROM THE APPROVED MOCKUP, .preview-home/shell/FxWidgetColumn.qml (renders FxWidgets-magma.png,
// top of the stream, and FxWidgetsAll-magma.png, the same stream scrolled). LAYOUT_GRAMMAR rule 4:
// "The widget column is one continuous borderless stream — no frame, panel or background behind the
// scroll area; each widget is its own glass card floating in it. Kinetic momentum scrolling." Rule 5:
// the Start menu's machine meters live here now, inside VITALS (MACHINE).
//
// WHAT IT REPLACES: Widgets.qml drew six free-floating cards, each its own layer surface, dragged
// anywhere on the desktop and snapped to a 24 px grid. Here the cards are one column, Theme.wWidget
// wide, stacked Theme.s6 apart, scrolling as one stream (the wheel over any card scrolls it, with
// momentum). A card is moved by dragging it up or down WITHIN the stream; the new order is handed to
// the host to save. Nothing is drawn behind the cards: between them is wallpaper.
//
// MATERIAL: each card is the canonical widget glass, the live classic chip's own stack (`Glass` below:
// Pane panelMid + swell ramp + GlassEdge body 0 + MirrorEdge 10/0.46 + the seam). Desktop-level surface,
// so NO floor (LAYOUT_GRAMMAR 1c: widgets are only ever over wallpaper). Hover is light, never an outline.
//
// HOST CONTRACT. This file draws and routes input; it reads no singleton but Theme and starts no
// process. Everything it shows comes from `host` (Widgets.qml live; MockWidgetHost in the harness),
// and everything it does is a call on `host`:
//   data    clockTime clockDate clockPlace clockNext · vitRings vitMeters vitTrace vitTraceLabel ·
//           noteItems noteOpenCount noteDoneCount noteSavedAt · calTitle calYear calMonth calToday
//           calSelDay calMarks calFocusLine · wxHas wxNote wxPlace wxTemp wxIcon wxCond wxFeels wxSun
//           wxAlert wxView · mpTitle mpSub mpSource mpPlaying mpFrac mpTimes mpCanSeek mpCanPrev mpCanNext
//           mpCanToggle · orderCustom
//   actions openApp(slug) saveOrder(order) resetOrder() hide(slug) openSettings() openMenu(entries,
//           title) copyText(s) copyFor(slug) canRefresh(slug) refresh(slug) · noteAdd(text)
//           noteToggle(i) notePin(i) noteDue(i) noteRemove(i) noteClearDone() · calDayTapped(y,m,d)
//           calBackToToday() · wxPick(cityKey) wxPickDay(i) · mpPrev() mpToggle() mpNext() mpSeek(f)
import QtQuick
import "ClockWorld.js" as ClockWorld
import QtQuick.Shapes
import "MenuModel.js" as MenuModel
import "MbPaint.js" as MbP

Flickable {
    id: col

    property var host: null
    // The visible widgets, in stream order. The host leaves hidden ones out.
    property var slugs: []
    // The whole saved order, hidden widgets included, so a move keeps them where they were.
    property var order: slugs
    // The flyout is open over the right edge: the cards step back (owner 2026-09-07: dim, not hide).
    property bool dimmed: false

    readonly property int wWidget: Theme.wWidget
    width: wWidget
    clip: true
    contentWidth: wWidget
    contentHeight: stream.height
    topMargin: Theme.s6
    bottomMargin: Theme.s6
    contentY: -Theme.s6
    flickDeceleration: 1500
    maximumFlickVelocity: 4000
    boundsBehavior: Flickable.DragAndOvershootBounds

    // ── P1-T10: nobody is using the widgets, so they fade into the desktop (owner 2026-12-18) ──────────
    // IN USE = the pointer is on the column, it is scrolling, a card is being dragged, the note is being
    // written (or the pointer is on it), one of its menus is open, or an alarm or timer is ringing on the
    // Clock card. Once none of that is true the column stays for `restT` (2.2 s) and then fades out, slowly;
    // the pointer coming back brings it in at once. It also shows for those 2.2 s when the shell starts, so a
    // new session is shown where the widgets are.
    // The WINDOW does not change: its input region is still the cards' extent (Widgets.qml), so the pointer
    // arriving there is felt while nothing is drawn. A card only takes a click once it is back in view
    // (`ready`, half the fade-in later): nobody presses a button they cannot see.
    // Settings › Desktop widgets, "Fade away when idle" (`widgets_auto_fade`, on to start with) turns it off.
    // No new motion numbers: the Theme's duration tokens, so Reduce motion makes both fades instant.
    readonly property bool autoFade: SettingsStore.boolValue("widgets_auto_fade", true)
    readonly property bool inUse: colHov.hovered || col.moving || col.dragSlug !== "" || col.editing || col.stickyHover
                                  || col.h("menuUp", false) === true || col.h("clockRinging", []).length > 0
    property bool lingering: true
    readonly property bool awake: !col.autoFade || col.inUse || col.lingering
    property bool ready: true
    onInUseChanged: { if (col.inUse) { col.lingering = true; restT.stop(); } else restT.restart(); }
    onAwakeChanged: { if (col.awake) readyT.restart(); else { readyT.stop(); col.ready = false; } }
    Timer { id: restT; interval: 2200; running: true; onTriggered: col.lingering = false }
    Timer { id: readyT; interval: Math.round(Theme.durBase / 2); onTriggered: col.ready = true }
    HoverHandler { id: colHov }

    opacity: !col.awake ? 0 : col.dimmed ? 0.22 : 1
    Behavior on opacity { NumberAnimation { duration: col.awake ? Theme.durBase : Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }

    // ── where the stream runs on past the column's edge, it dissolves there ─────────────────────────
    // The stream is taller than the space above the bar on a 1200 px screen (Clock + Vitals at medium already
    // are), and `clip` ended the lowest card on a hard line a gutter above the bar: it read as a card cut off
    // by the bar (the owner's screen and the 12-12 independent audit). The cards have nothing behind them but the
    // wallpaper, so nothing can be painted over them; the column's own alpha is eased out instead, with the
    // widgets' existing edge shader (shaders/edge_fade.frag, the one ChipScroll uses). Only an edge that hides
    // something fades, and the ramp grows with how much is hidden, so there is no fade at either end of the
    // stream and none at all when the stream fits.
    readonly property real moreAbove: Math.max(0, col.contentY + col.topMargin)
    readonly property real moreBelow: Math.max(0, stream.height + col.bottomMargin - col.contentY - col.height)
    readonly property int edgeFade: Theme.s10
    layer.enabled: col.height > 0 && (col.moreAbove > 0.5 || col.moreBelow > 0.5)
    layer.smooth: false
    layer.effect: ShaderEffect {
        property real before: Math.min(col.edgeFade, col.moreAbove) / Math.max(1, col.height)
        property real after: Math.min(col.edgeFade, col.moreBelow) / Math.max(1, col.height)
        property real horiz: 0
        fragmentShader: Qt.resolvedUrl("shaders/edge_fade.frag.qsb")
    }

    // ── what the host window needs ──────────────────────────────────────────────────────────────────
    // The input region: only the part of the column the stream actually covers, so the wallpaper
    // below a short stream stays click-through. (Beside the column is outside the window entirely.)
    readonly property real inputTop: Math.max(0, -col.contentY)
    readonly property real inputBottom: Math.min(col.height, stream.height - col.contentY)
    // The note's field has the caret (the host opens keyboard focus for exactly this long), or the
    // pointer is on the note (so the click that focuses the field can be given the keys).
    readonly property bool editing: col.noteField !== null && col.noteField.activeFocus
    property bool stickyHover: false
    property Item noteField: null

    // ── the host, guarded so the column also draws with no host ─────────────────────────────────────
    function h(name, fallback) { return (col.host && col.host[name] !== undefined && col.host[name] !== null) ? col.host[name] : fallback; }
    function call(name, a, b, c) { if (col.host && typeof col.host[name] === "function") return col.host[name](a, b, c); return undefined; }

    // ── ordering ────────────────────────────────────────────────────────────────────────────────────
    ListModel { id: slots }
    property bool animOn: false
    // Keep the model in the host's order without rebuilding delegates (a rebuilt note would drop the
    // caret mid-word): move what exists, insert what is new, remove what is gone.
    function syncSlots() {
        if (col.dragSlug !== "") return;
        var want = col.slugs || [];
        for (var i = 0; i < want.length; i++) {
            if (i < slots.count && slots.get(i).slug === want[i]) continue;
            var at = -1;
            for (var j = i + 1; j < slots.count; j++) if (slots.get(j).slug === want[i]) { at = j; break; }
            if (at >= 0) slots.move(at, i, 1);
            else slots.insert(i, { slug: want[i] });
        }
        while (slots.count > want.length) slots.remove(slots.count - 1);
        col.relayout();
    }
    onSlugsChanged: syncSlots()
    Component.onCompleted: { syncSlots(); Qt.callLater(function () { col.relayout(); col.animOn = true; }); }

    function shownNow() { var out = []; for (var i = 0; i < slots.count; i++) out.push(slots.get(i).slug); return out; }
    // Put a new visible order back into the full order: hidden widgets keep their places.
    function mergeOrder(shown) {
        var full = (col.order && col.order.length) ? col.order.slice() : shown.slice();
        var k = 0;
        for (var i = 0; i < full.length; i++) if (shown.indexOf(full[i]) >= 0) full[i] = shown[k++];
        for (; k < shown.length; k++) full.push(shown[k]);
        return full;
    }
    function sameList(a, b) { if (a.length !== b.length) return false; for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false; return true; }
    function moveBy(slug, delta) {
        var s = col.shownNow(), i = s.indexOf(slug), j = i + delta;
        if (i < 0 || j < 0 || j >= s.length) return;
        s.splice(j, 0, s.splice(i, 1)[0]);
        col.call("saveOrder", col.mergeOrder(s));
    }

    // Layout: every card's slot, top to bottom, one s6 apart (the mockup's Column spacing).
    function relayout() {
        var y = 0;
        for (var i = 0; i < rep.count; i++) {
            var it = rep.itemAt(i);
            if (!it) continue;
            it.slotY = y;
            y += it.height + Theme.s6;
        }
        stream.height = Math.max(0, y - Theme.s6);
    }
    function relayoutLater() { Qt.callLater(col.relayout); }
    function cardFor(slug) { for (var i = 0; i < rep.count; i++) { var it = rep.itemAt(i); if (it && it.slug === slug) return it; } return null; }
    function faceFor(slug) { var c = col.cardFor(slug); return c ? c.face : null; }

    // ── drag a card up or down the stream ───────────────────────────────────────────────────────────
    property string dragSlug: ""
    property real grabDY: 0        // where in the card the pointer took hold
    property real pointerVY: 0     // pointer, in the column's own (viewport) coordinates
    function dragBegin(card, vy, cardY) { col.grabDY = cardY; col.pointerVY = vy; col.dragSlug = card.slug; }
    function dragStep() {
        for (var guard = 0; guard < 8; guard++) {
            var s = col.shownNow(), i = s.indexOf(col.dragSlug);
            if (i < 0) return;
            var me = rep.itemAt(i), c = me.dragY + me.height / 2;
            var nx = i + 1 < rep.count ? rep.itemAt(i + 1) : null;
            var pv = i > 0 ? rep.itemAt(i - 1) : null;
            if (nx && c > nx.slotY + nx.height / 2) { slots.move(i, i + 1, 1); col.relayout(); continue; }
            if (pv && c < pv.slotY + pv.height / 2) { slots.move(i, i - 1, 1); col.relayout(); continue; }
            return;
        }
    }
    function dragEnd() {
        if (col.dragSlug === "") return;
        col.dragSlug = "";
        col.relayout();
        var s = col.shownNow();
        if (!col.sameList(s, col.slugs || [])) col.call("saveOrder", col.mergeOrder(s));
        else col.syncSlots();
    }
    // Near the top or bottom edge while carrying a card, the stream scrolls under it.
    Timer {
        interval: 16; repeat: true
        running: col.dragSlug !== "" && (col.pointerVY < Theme.s10 || col.pointerVY > col.height - Theme.s10)
        onTriggered: {
            var lo = -col.topMargin, hi = Math.max(lo, stream.height + col.bottomMargin - col.height);
            var step = col.pointerVY < Theme.s10 ? -Theme.s4 : Theme.s4;
            col.contentY = Math.max(lo, Math.min(hi, col.contentY + step));
            col.dragStep();
        }
    }

    // ── a click, and the right-click menu ───────────────────────────────────────────────────────────
    function activate(slug) {
        if (slug === "sticky") {
            var f = col.faceFor("sticky");
            if (f && typeof f.focusAdd === "function") { f.focusAdd(); return; }
            if (col.noteField) { col.noteField.forceActiveFocus(); return; }
        }
        col.call("openApp", slug);
    }
    readonly property var appNames: ({ clock: qsTr("Clock"), vitals: qsTr("Hardware"), sticky: qsTr("Notes"),
        calendar: qsTr("Calendar"), weather: qsTr("Weather"), nowplaying: qsTr("Media"), photos: qsTr("Photos") })
    readonly property var appGlyphs: ({ clock: "clock", vitals: "chip", sticky: "note", calendar: "cal",
        weather: "cloud", nowplaying: "music", photos: "img" })
    readonly property var copyNames: ({ clock: qsTr("Copy time"), vitals: qsTr("Copy readings"), sticky: qsTr("Copy note"),
        calendar: qsTr("Copy date"), weather: qsTr("Copy weather"), nowplaying: qsTr("Copy track") })
    readonly property var titles: ({ clock: qsTr("Clock"), vitals: qsTr("Vitals"), sticky: qsTr("Sticky"),
        calendar: qsTr("Calendar"), weather: qsTr("Weather"), nowplaying: qsTr("Now playing"), photos: qsTr("Photos") })
    property var lastMenu: []
    // popups-safety: the Sticky's two destructive presses OUTSIDE its menu - "Clear %1 done" beside
    // the title and a line's x - lose to-dos for good (no undo), so they ask through the same two-press
    // rule as the menus (MenuModel.confirmStep). Keyed on identity: "clear", or a line's index AND
    // text, so a list that changes under the pointer cannot turn the second press onto another line.
    // A double-click, the pointer leaving the line, or the 4 s timeout never delete.
    property string stickyArmed: ""
    property real stickyAt: 0
    function stickyDisarm() {
        stickyT.stop();
        col.stickyArmed = "";
        col.stickyAt = 0;
    }
    function stickyPress(key, run) {
        var r = MenuModel.confirmStep(col.stickyArmed, col.stickyAt, key, Date.now(), MenuModel.dblMs(Qt.styleHints));
        if (r.verdict !== "act") {
            col.stickyArmed = r.key;
            col.stickyAt = r.at;
            stickyT.restart();
            return;
        }
        col.stickyDisarm();
        run();
    }
    function lineKey(it) { return "rm:" + it.idx + ":" + String(it.text); }
    // where the note's caret is (for checks): "", "add", "line:<text>", "name"
    function caretWhere() {
        var f = col.faceFor("sticky");
        return f && typeof f.caretWhere === "function" ? f.caretWhere() : "";
    }
    Timer { id: stickyT; interval: MenuModel.confirmMs(); onTriggered: col.stickyDisarm() }
    function menuFor(slug) {
        var e = [];
        e.push({ label: qsTr("Open %1").arg(col.appNames[slug] || slug), icon: col.appGlyphs[slug] || "apps",
                 action: function () { col.call("openApp", slug); } });
        var copy = col.call("copyFor", slug);
        if (copy !== undefined && copy !== null && String(copy) !== "")
            e.push({ label: col.copyNames[slug] || qsTr("Copy"), icon: "clip", action: function () { col.call("copyText", String(col.call("copyFor", slug))); } });
        if (col.call("canRefresh", slug) === true)
            e.push({ label: qsTr("Refresh"), icon: "refresh", action: function () { col.call("refresh", slug); } });
        if (slug === "weather") {
            // the other cities saved in Weather: one row each (the one on show is not offered)
            var wv = col.h("wxView", null);
            var cities = wv && wv.cities ? wv.cities : [];
            for (var ci = 0; ci < cities.length; ci++) {
                if (cities[ci].sel) continue;
                e.push({ label: qsTr("Show %1").arg(cities[ci].name), icon: "cloud",
                         action: (function (k) { return function () { col.call("wxPick", k); }; })(cities[ci].key) });
            }
        }
        if (slug === "sticky") {
            e.push({ label: qsTr("Save now"), icon: "disk", hint: "Ctrl+S",
                     action: function () { var f = col.faceFor("sticky"); if (f) f.save(); else col.call("noteSaveNow"); } });
            e.push({ label: qsTr("Put this note on the desktop"), icon: "share",
                     action: function () { col.call("noteTearOff", col.h("notePage", 0)); } });
        }
        if (slug === "sticky" && col.h("noteDoneCount", 0) > 0)
            e.push({ label: qsTr("Clear %1 done").arg(col.h("noteDoneCount", 0)), icon: "check", danger: true,   // deletes the ticked to-dos, no undo: asks first
                     action: function () { col.call("noteClearDone"); } });
        if (slug === "calendar" && col.h("calSelDay", -1) > 0)
            e.push({ label: qsTr("Back to today"), icon: "clock", action: function () { col.call("calBackToToday"); } });
        if (slug === "nowplaying" && col.h("mpCanToggle", false))
            e.push({ label: col.h("mpPlaying", false) ? qsTr("Pause") : qsTr("Play"), icon: col.h("mpPlaying", false) ? "pause" : "play",
                     action: function () { col.call("mpToggle"); } });
        e.push({ separator: true });
        if (slug === "clock" && Theme.analogClock && col.h("clockFace", "") !== "") {     // clock-dial-1211: the face and its seconds hand
            e.push(col.pickMenu(qsTr("Face: %1"), "clock", [["analog", qsTr("Analog")], ["digital", qsTr("Digital")]], col.h("clockFace", "analog"), "setClockFace"));
            if (col.h("clockFace", "") === "analog")
                e.push(col.pickMenu(qsTr("Seconds hand: %1"), "clock", [["beat", qsTr("Beat")], ["sweep", qsTr("Sweep")], ["tick", qsTr("Tick")], ["off", qsTr("Hidden")]],
                                    col.h("clockSecondsHand", "beat"), "setClockSecondsHand"));
        }
        e.push(col.sizeMenu(slug));
        var s = col.shownNow(), i = s.indexOf(slug);
        var moves = [];
        if (i > 0) moves.push({ label: qsTr("Move up"), icon: "up", action: function () { col.moveBy(slug, -1); } });
        if (i >= 0 && i < s.length - 1) moves.push({ label: qsTr("Move down"), icon: "down", action: function () { col.moveBy(slug, 1); } });
        if (col.h("orderCustom", false)) moves.push({ label: qsTr("Reset order"), icon: "list", danger: true,   // drops the custom order (a setting, no undo): asks first
                                                      action: function () { col.call("resetOrder"); } });
        if (moves.length > 0) { e.push({ separator: true, label: qsTr("Order") }); e = e.concat(moves); }
        e.push({ separator: true });
        e.push({ label: qsTr("Add widgets..."), icon: "plus", action: function () { col.call("openGallery"); } });
        e.push({ label: qsTr("Hide this widget"), icon: "eye", action: function () { col.call("hide", slug); } });
        e.push({ label: qsTr("Widget settings"), icon: "gear", action: function () { col.call("openSettings"); } });
        return e;
    }
    // SIZE: 0 small, 1 medium (the card as it always was), 2 large. The host keeps it per widget.
    function sz(slug) { return col.h("sz" + slug.charAt(0).toUpperCase() + slug.slice(1), 1); }
    function sizeMenu(slug) {
        var cur = col.sz(slug), names = [qsTr("Small"), qsTr("Medium"), qsTr("Large")], items = [];
        for (var k = 0; k < 3; k++) items.push({ label: names[k], icon: k === cur ? "check" : "",
                                                 action: (function (n) { return function () { col.call("setSize", slug, n); }; })(k) });
        return { label: qsTr("Size: %1").arg(names[cur]), icon: "layers", items: items };
    }
    // a "pick one" sub-menu (clock-dial-1211): `opts` = [[value, label], ...]; the host's `setter(value)` saves it
    function pickMenu(title, icon, opts, cur, setter) {
        var items = [], name = "";
        for (var k = 0; k < opts.length; k++) {
            if (opts[k][0] === cur) name = opts[k][1];
            items.push({ label: opts[k][1], icon: opts[k][0] === cur ? "check" : "",
                         action: (function (v) { return function () { col.call(setter, v); }; })(opts[k][0]) });
        }
        return { label: title.arg(name), icon: icon, items: items };
    }
    function openMenuFor(slug) {
        col.lastMenu = col.menuFor(slug);
        col.call("openMenu", col.lastMenu, col.titles[slug] || slug);
    }

    // ══ the stream ══════════════════════════════════════════════════════════════════════════════════
    // NOTHING behind it: no Rectangle, no panel, no frame. Only cards.
    Item {
        id: stream
        width: col.wWidget
        height: 0
        enabled: col.ready                  // faded away: the cards take no click (P1-T10, above)
        Repeater {
            id: rep
            model: slots
            delegate: Card {}
            onItemAdded: col.relayoutLater()
            onItemRemoved: col.relayoutLater()
        }
    }

    // ══ parts (the mockup's preview helpers, on the live tokens) ═════════════════════════════════════

    // DETACHED PARTS (note-bleed-1213): a sticky note borrows T / Link / IconKey / Glass outside any column, where `col` is
    // undefined, and a name nobody knows while no column of this file stands (T-0259: the other styles; every widget off), hence the
    // `typeof`. Each binding below falls back to what it used to leave behind when it threw there (the
    // property's own default), so the detached note looks exactly as before and the log stays clean.
    // text on a whole-pixel baseline grid (FxT)
    component T: Text {
        textFormat: Text.PlainText
        property bool mono: false
        color: (typeof col === "undefined" || !col) ? "black" : col.bleed ? Theme.mbT1 : (Theme.mx && Theme.rose && Theme.threeBlacks) ? col.bT1 : col.bVal
        // one typeface in every look and on a detached note too (T-0253): a number (`mono`) is the UI sans with tabular
        // figures, never the monospace face
        font.family: Theme.fUi
        font.features: mono ? ({ "tnum": 1 }) : ({})
        font.pixelSize: Theme.tBody
        lineHeightMode: Text.FixedHeight
        lineHeight: Math.round(font.pixelSize * 1.4)
        renderType: Theme.textCrisp
        verticalAlignment: Text.AlignVCenter
        // a whole-pixel width: a Text's own width is its measured one (49.70 px), and everything that sits
        // after it or against its right edge (a legend dot, the next chip, a right-aligned reading) inherited
        // the fraction and drew its glyphs and edges between device pixels
        width: Math.ceil(implicitWidth)
    }
    // the section label: tLabel caps, tracked, never boxed (FxLabel)
    component Label: T {
        // THEME MASTER: the same tracked caps as the Clock and Vitals faces' own labels (MxLabel `head`: 11 px, t2)
        color: col.bleed ? Theme.mbT2 : (Theme.mx && Theme.rose && Theme.threeBlacks) ? col.bT2 : col.bLab
        // BLACK FROM THE GLASS: the spec's heads - a card's name 10 px at .32em, a section's 9 px at .28em, weight 500
        property bool title: false
        font.pixelSize: col.bleed ? Theme.typePx(title ? 10 : 9) : (Theme.mx && Theme.rose && Theme.threeBlacks) ? Theme.typePx(11) : Theme.tLabel
        font.weight: col.bleed ? Font.Medium : Font.DemiBold
        font.letterSpacing: col.bleed ? (title ? 0.32 * 10 : 0.28 * 9) * Theme.typeScale : (Theme.mx && Theme.rose && Theme.threeBlacks) ? 2.4 : Theme.trackMicro
        font.capitalization: Font.AllUppercase
        lineHeight: Theme.lhLabel
    }
    // ROSE (PORT.md 3.6 + decision #99): a section rule, 1 px, cobalt .60 -> violet .30 -> copper .70, laid over a plain hairline
    component RoseRule: Rectangle {
        visible: Theme.rose && !(Theme.mx && Theme.rose && Theme.threeBlacks)      // THEME MASTER: no rules - the sections part by their labels and the materials
        anchors.fill: parent
        gradient: Gradient { orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.soften(Theme.swPlat, 0) }      // 12-09: one divider everywhere -
            GradientStop { position: 0.5; color: Theme.soften(Theme.swPlat, 0.16) } // a platinum hairline fading at both ends
            GradientStop { position: 1; color: Theme.soften(Theme.swPlat, 0) } }
    }
    // meter groove with its fill (FxBar)
    component Groove: Item {
        id: b
        property bool warm: false
        property bool heat: true    // BLACK VALUES: false = a progress, not a load (time, a place in a range): its light never turns copper
        // polish-1207 H — A READING SWEEPS, IT DOES NOT SNAP (the owner 12-07: the system needs "a little life
        // into key elements"). Every meter, gauge and bar in the shell jumped straight to its new sample, which
        // is what a NUMBER DISPLAY does; an INSTRUMENT travels to it. This is the cheapest life in the system:
        // no new colour, no new element, no permanent animation — one eased move when the value actually
        // changes, then static again. It uses the Theme duration tokens, so Reduce motion zeroes it for free.
        // READ-ONLY displays only. A control that follows the pointer (a slider) must NEVER be eased: lag
        // under your own finger reads as broken, not as polish.
        property real value: 0
        property bool knob: false
        Behavior on value { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        height: 8
        SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: height / 2; antialiasing: true; color: Theme.soften(Theme.void_, 0.9)
            border.width: Theme.hair; border.color: Theme.soften(col.bVal, 0.07) }
        // ROSE (PORT.md 3.3): the carved groove, the ramp across the fill, a lit tip and its bloom
        // BLACK FROM THE GLASS: a 2 px track and the white building along it (MbBar); `knob` = the white point (a scrubber)
        MbBar { visible: col.bleed; anchors.fill: parent; value: b.value; knob: b.knob; knobD: 9 }
        RoseGroove { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent; warm: b.warm; heat: b.heat; rest: true
            fillW: Math.round(Math.max(0, Math.min(1, b.value)) * b.width) }
        Rectangle {
            visible: !Theme.rose
            x: Theme.hair; y: Theme.hair; antialiasing: true
            width: Theme.px(Math.max(parent.height - 2 * Theme.hair, (parent.width - 2 * Theme.hair) * Math.max(0, Math.min(1, b.value))))
            height: parent.height - 2 * Theme.hair; radius: height / 2
            gradient: Gradient { orientation: Gradient.Horizontal
                GradientStop { position: 0; color: b.warm ? Theme.weaveDeep : Theme.lookLayer[3] }
                GradientStop { position: 1; color: b.warm ? Theme.weaveGlow : Theme.lookLayer[5] } }
        }
    }
    // the Vitals line colour (arc + CPU trace): one look token. Magma's lookLayer[4] is a near-black rung
    // (1.41:1 on its ground); the lit-part peak reads, Glacier keeps its own hairline rung.
    readonly property color vitalsLine: Theme.lookMagma ? Theme.instLit : Theme.accentIce  // 12-09: cobalt blue CPU trace/arc (was teal lookLayer[4])
    // the arc gauge, drawn at device resolution (FxRing)
    component Ring: Canvas {
        id: rg
        // polish-1207 H: the gauge needle travels to the new reading (see the Groove note above). The arc is
        // painted on change only, so the Behavior simply gives it more frames to paint through, not a clock.
        property real p: 0
        Behavior on p { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
        property color track: Qt.rgba(1, 1, 1, 0.08)
        property color arc: col.vitalsLine
        // ROSE (PORT.md 3.3 gauge): the arc on the ramp (each part the ramp at its place on the dial), a white tip,
        // a 15 % halo, on a quiet track. Painted only when the reading changes.
        readonly property bool rose: Theme.rose
        onRoseChanged: requestPaint()
        property bool warm: false         // ROSE: the copper ring (the GPU's, as it was)
        onWarmChanged: requestPaint()
        readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
        width: 120; height: 120
        canvasSize: Qt.size(width, height)
        renderTarget: Canvas.Image
        onDprChanged: requestPaint()      // canvasSize is in item units: the Canvas applies the screen's scale itself (times dpr tore it on a live change)
        onPChanged: requestPaint()
        onArcChanged: requestPaint()
        // a Canvas asked to paint before it is `available` paints nothing, and the rings stayed
        // empty until a reading changed (seen live: no rings for the first seconds after a start)
        onAvailableChanged: if (available) requestPaint()
        // the stroke and the radius follow the size, so the same ring draws at the old fixed 120 and at
        // the density pass's 84 without the arc walking off its own edge
        property real stroke: Math.max(4, Math.round(width / 15))
        onPaint: {
            var g = getContext("2d"); g.reset();   // the context is already in item units (Canvas applies the dpr)
            var c = rg.width / 2, r = c - rg.stroke / 2 - 2;
            if (rg.rose) { if (col.bv) col.paintBvRing(g, c, r, rg.stroke, rg.p); else col.paintRoseRing(g, c, r, rg.stroke, rg.p, rg.warm); return; }
            g.lineWidth = rg.stroke; g.lineCap = "round";
            g.strokeStyle = rg.track; g.beginPath(); g.arc(c, c, r, 0.75 * Math.PI, 2.25 * Math.PI); g.stroke();
            var p = Math.max(0, Math.min(1, rg.p));
            g.strokeStyle = rg.arc; g.beginPath(); g.arc(c, c, r, 0.75 * Math.PI, (0.75 + 1.5 * p) * Math.PI); g.stroke();
        }
        onWidthChanged: requestPaint()
        Component.onCompleted: requestPaint()
        // BLACK VALUES: the halo round the point of light at the reading. It is an item of its own (not paint), so it
        // rides with the eased `p` and a live gauge can breathe it through `glow` without repainting the arc.
        readonly property bool bv: col.bv
        onBvChanged: requestPaint()
        property real glow: 1
        readonly property real _pp: Math.max(0, Math.min(1, rg.p))
        readonly property real _ae: (0.75 + 1.5 * rg._pp) * Math.PI
        readonly property real _rr: rg.width / 2 - rg.stroke / 2 - 2
        Shape {
            visible: rg.bv && rg._pp > 0.002 && rg.glow > 0
            x: rg.width / 2 + rg._rr * Math.cos(rg._ae) - 8; y: rg.height / 2 + rg._rr * Math.sin(rg._ae) - 8; width: 16; height: 16
            opacity: Math.min(1, Theme.bvBloom * rg.glow)
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                id: rgHalo
                readonly property color tone: Theme.bvAt(rg._pp)
                strokeColor: "transparent"
                fillGradient: RadialGradient { centerX: 8; centerY: 8; focalX: 8; focalY: 8; centerRadius: 8
                    GradientStop { position: 0.0; color: rgHalo.tone }
                    GradientStop { position: 0.45; color: Theme.soften(rgHalo.tone, 0.30) }
                    GradientStop { position: 1.0; color: Theme.soften(rgHalo.tone, 0) } }
                PathRectangle { x: 0; y: 0; width: 16; height: 16; radius: 8 }
            }
        }
    }
    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
    // 12-11 BLACK VALUES (Theme.blackValues): every reading in the column is a black construction - a Raised band in a
    // Deep channel, told by a lit edge and a point of light (LitFill; the painters below are the same thing on a Canvas)
    readonly property bool bv: Theme.blackValues && Theme.threeBlacks && Theme.rose
    // 12-11 THEME MASTER (Theme.mx): black on black on black with ONE light, built to the head's pixel target. The Clock
    // and Vitals faces are their own files on the Mx kit (MxClockFace / MxVitalsFace); the other faces wear the same kit
    // through the parts they already use (`mx: col.mx` on MatteWell, RoseWell, RoseGroove, RoseEmpty, RimLight, LitRim,
    // CrystalCover). Theme.mx false = every face below exactly as it was (one-step rollback).
    readonly property bool mx: Theme.mx && Theme.rose && Theme.threeBlacks
    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed, settings key theme_bleed): on top of the Theme Master the column's black
    // has no edges (pools that feather into the glass, MbPool) and WHITE is the only light. The Clock and Vitals faces
    // are their own files on the Mb kit (MbClockFace / MbVitalsFace). theme_bleed false = the Theme Master column
    // exactly as it was (one-step undo).
    readonly property bool bleed: col.mx && Theme.mxBleed
    // The faces that are not their own Mx files (Sticky, Calendar, Weather, Now Playing) read their inks through these:
    // under `mx` each resolves to the kit's token (three text tones, the three blacks, the ONE light, ember for a
    // warning); with it off each is exactly the token the line used before.
    readonly property color cT1: bleed ? Theme.mbT1 : mx ? Theme.mxT1 : Theme.textValue
    readonly property color cT2: bleed ? Theme.mbT2 : mx ? Theme.mxT2 : Theme.textLabel
    readonly property color cT1w: bleed ? Theme.mbW : mx ? Theme.mxT1 : Theme.roseWhite
    readonly property color cT1i: bleed ? Theme.mbW : mx ? Theme.mxT1 : Theme.iceHi
    readonly property color cT3x: bleed ? Theme.mbT3 : mx ? Theme.mxT3 : Theme.platinumDim
    readonly property color cPlat: bleed ? Theme.mbT2 : mx ? Theme.mxT2 : Theme.platinum
    readonly property color cScale: bleed ? Theme.mbT3 : mx ? Theme.mxT3 : Theme.roseScale
    readonly property color cBlush: bleed ? Theme.mbW : mx ? Theme.mxT1 : Theme.roseBlush
    readonly property color cWet: bleed ? Theme.mbT1 : mx ? Theme.mxT1 : Theme.roseAzureText
    readonly property color cLit: bleed ? Theme.mbW : mx ? Theme.mxL : Theme.weaveGlow
    readonly property color cIce: bleed ? Theme.mbW : mx ? Theme.mxL : Theme.accentIce
    readonly property color cIceDim: bleed ? Theme.mbT2 : mx ? Theme.mxL2 : Theme.accentIceDim
    readonly property color cTeal: bleed ? Theme.mbW : mx ? Theme.mxL : Theme.tealGlow
    readonly property color cPink: bleed ? Theme.mbW : mx ? Theme.mxL : Theme.rosePink
    readonly property color cWarn: bleed ? Theme.mbW : mx ? Theme.mxHot : Theme.goldGlow
    readonly property color cDanger: bleed ? Theme.mbW : mx ? Theme.mxHot : Theme.dangerMi
    readonly property color cOk: bleed ? Theme.mbT2 : mx ? Theme.mxT2 : Theme.okMi
    readonly property color cRule: bleed ? "transparent" : mx ? Theme.mxA(Theme.mxWarm, 0.05) : Theme.roseTrack
    readonly property color cLav: bleed ? Theme.mbK0 : mx ? Theme.mxWarm : Theme.roseLavender
    readonly property color cInk: bleed ? Theme.mbK0 : mx ? Theme.mxDeep : Theme.roseInk
    readonly property color cNowGlow: bleed ? "transparent" : mx ? Theme.mxA(Theme.mxL, Theme.mxGlowA * 0.5) : Theme.roseNowGlow
    readonly property color cNowA: bleed ? Theme.mbA(0.35) : mx ? Theme.mxL2 : Theme.roseCobalt
    readonly property color cNowB: bleed ? Theme.mbW : mx ? Theme.mxL : Theme.roseViolet
    readonly property color kRaisedTop: bleed ? Theme.mbK0 : mx ? Theme.mxRaisedTop : Theme.tbRaisedTop
    readonly property color kRaisedBot: bleed ? Theme.mbK0 : mx ? Theme.mxRaisedBot : Theme.tbRaisedFoot
    readonly property color kOnTop: bleed ? Theme.mbK0 : mx ? Theme.mxRaisedTop : Theme.chipMiOnTop
    readonly property color kOnBot: bleed ? Theme.mbK0 : mx ? Theme.mxRaisedBot : Theme.chipMiOnFoot
    readonly property color kBodyTop: bleed ? Theme.mbK1 : mx ? Theme.mxBodyTop : Theme.tbBodyTop
    readonly property color kBodyBot: bleed ? Theme.mbK1 : mx ? Theme.mxBodyBot : Theme.tbBodyFoot
    readonly property color kDeepTop: bleed ? Theme.mbK0 : mx ? Theme.mxDeep : Theme.tbDeepTop
    readonly property color kDeepBot: bleed ? Theme.mbK0 : mx ? Theme.mxDeep : Theme.tbDeepFoot
    readonly property color kEdge: bleed ? "transparent" : mx ? Theme.mxA(Theme.mxWarm, Theme.mxRimBot) : Theme.tbEdgeBody
    readonly property color kEdgeHot: bleed ? "transparent" : mx ? Theme.mxA(Theme.mxWarm, Theme.mxRaisedLineHot) : Theme.tbEdgeHot
    readonly property color kEdgeDeep: bleed ? "transparent" : mx ? Theme.mxA(Theme.mxShade, 0.7) : Theme.tbEdgeDeep
    readonly property color kOnRim: bleed ? "transparent" : mx ? Theme.mxL : Theme.tbOnRim
    readonly property color kOnRimHot: bleed ? "transparent" : mx ? Theme.mxL : Theme.tbOnRimHot
    readonly property color kOnFlat: bleed ? "transparent" : mx ? "transparent" : Theme.tbOnFlat
    // ROSE (decisions #97, #99): the look's ice "hot" accent becomes blush; what is NOW, next, due or pinned is copper
    // THEME MASTER: both are the ONE light
    readonly property color hot: col.bleed ? Theme.mbW : col.mx ? Theme.mxL : (Theme.rose ? Theme.roseBlush : Theme.lookHot)
    readonly property color warm: col.bleed ? Theme.mbW : col.mx ? Theme.mxL : (Theme.rose ? Theme.weaveGlow : Theme.lookHot)
    // and a selection inside a field is the rose at .45
    readonly property color selColor: col.bleed ? Theme.mbA(0.28) : col.mx ? Theme.mxA(Theme.mxL, 0.32) : (Theme.rose ? Theme.soften(Theme.roseViolet, 0.45) : Theme.soften(Theme.accent, 0.45))
    // ROSE: a temperature's colour on a 0..1 scale: the ramp, then copper for the warmest fifth
    // BLACK FROM THE GLASS: the same tier in front of every ink a face takes straight from Theme (off the look each is the
    // Theme value itself, so nothing moves)
    readonly property color bSoft: col.bleed ? Theme.mbT2 : Theme.textSoft
    readonly property color bVal: col.bleed ? Theme.mbT1 : Theme.textValue
    readonly property color bBase: col.bleed ? Theme.mbT1 : Theme.textBase
    readonly property color bLab: col.bleed ? Theme.mbT2 : Theme.textLabel
    readonly property color bDim: col.bleed ? Theme.mbT3 : Theme.textDim
    readonly property color bWhite: col.bleed ? Theme.mbW : Theme.roseWhite
    readonly property color bT1: col.bleed ? Theme.mbT1 : Theme.mxT1
    readonly property color bT2: col.bleed ? Theme.mbT2 : Theme.mxT2
    readonly property color bT3: col.bleed ? Theme.mbT3 : Theme.mxT3
    readonly property color bL: col.bleed ? Theme.mbW : Theme.mxL
    readonly property color bL2: col.bleed ? Theme.mbA(0.35) : Theme.mxL2
    readonly property color bLcore: col.bleed ? Theme.mbW : Theme.mxLcore
    readonly property color bEmber: col.bleed ? Theme.mbW : Theme.mxHot
    readonly property color bWarm: col.bleed ? Theme.mbK0 : Theme.mxWarm
    readonly property color bLine: col.bleed ? Theme.mbW : Theme.mxLine
    readonly property color bDeep: col.bleed ? Theme.mbK0 : Theme.mxDeep
    readonly property color bRaisedTop: col.bleed ? Theme.mbK0 : Theme.mxRaisedTop
    readonly property color bRaisedBot: col.bleed ? Theme.mbK0 : Theme.mxRaisedBot
    readonly property color bBodyTop: col.bleed ? Theme.mbK1 : Theme.mxBodyTop
    readonly property color bBodyBot: col.bleed ? Theme.mbK1 : Theme.mxBodyBot
    readonly property real bGlowA: col.bleed ? 0 : Theme.mxGlowA
    function catC(id) { return col.bleed ? Theme.mbW : Theme.calCategoryColor(id); }      // a category is its word and its place, never a hue
    // the pool that stands where a kit well, plate or lit rim stood (solid black + its feather). Built only while the look is on.
    //   `on` false: nothing there      `kind: "none"` + `hover`: nothing at rest, the deep black pool under the pointer / on a choice
    component BPool: Loader {
        id: bp
        property string kind: "tile"
        property real radius: Theme.rIn
        property bool hover: false
        property bool on: true
        active: (typeof col === "undefined" || !col) ? true : col.bleed
        visible: bp.active && bp.on
        z: -1                                   // under its neighbours' words: a feather never lies over text
        sourceComponent: Component { MbPool { kind: bp.kind; plain: bp.kind !== "none"; radius: bp.radius; hover: bp.hover; feather: bp.kind === "none" ? Theme.mbRow : null } }
    }
    // an empty state: a glyph and one quiet line (no chip, no plate)
    component BEmpty: Item {
        id: be
        property string icon: "bell"
        property string text: ""
        property int pixelSize: Theme.tCaption
        width: parent ? parent.width : 0; height: 24
        // centred in its area (the owner 12-11: "evenly set, not pushed all to one side")
        Row {
            x: Math.round((be.width - width) / 2); height: 24; spacing: Theme.s3
            // T-0171: the mark is the thing it names, in the theme's colours (the bell); another mark stays a line
            Item { anchors.verticalCenter: parent.verticalCenter; width: 12; height: 12
                LookIcons.Sign { id: beSign; visible: beSign.drawn; anchors.centerIn: parent; name: LookIcons.signName(be.icon); box: 14; ink: Theme.mbT2 }
                NyxIcon { visible: !beSign.drawn; anchors.centerIn: parent; size: 12; name: be.icon; color: Theme.mbT2 } }
            T { width: Math.min(Math.ceil(implicitWidth), be.width - 12 - Theme.s3); height: 24; verticalAlignment: Text.AlignVCenter
                text: be.text; elide: Text.ElideRight; color: Theme.mbT2; font.pixelSize: be.pixelSize }
        }
    }
    function tempAt(t) {
        // THEME MASTER: a temperature on the scale is the ONE light, deep at the cold end to full at the warm end
        // BLACK FROM THE GLASS: white, faint at the cold end to solid at the warm end
        if (col.bleed) return Theme.mbA(0.35 + 0.65 * Math.max(0, Math.min(1, t)));
        if (col.mx) { var u0 = Math.max(0, Math.min(1, t)), c0 = Theme.mxL2, c1 = Theme.mxL;
            return Qt.rgba(c0.r + (c1.r - c0.r) * u0, c0.g + (c1.g - c0.g) * u0, c0.b + (c1.b - c0.b) * u0, 1); }
        // 12-09: cold reads as steel, mild as champagne, warm as copper - the two metals, no blue
        var st = [Qt.color("#3A363E"), Qt.color("#8E8B92"), Qt.color("#CFCCD3"), Qt.color("#F6F4F7")],   // 12-10: smoke -> pearl
            at = [0, 0.38, 0.66, 1];
        t = Math.max(0, Math.min(1, t));
        for (var i = 1; i < 4; i++) if (t <= at[i]) {
            var u = (t - at[i - 1]) / (at[i] - at[i - 1]), a = st[i - 1], b = st[i];
            return Qt.rgba(a.r + (b.r - a.r) * u, a.g + (b.g - a.g) * u, a.b + (b.b - a.b) * u, 1);
        }
        return st[3];
    }
    // ROSE: a colour as a Canvas style string
    function cssOf(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + (a === undefined ? c.a : a) + ")"; }
    // ROSE gauge: 270 degrees; the track, the halo (the arc at 15 %, wide), the arc in short parts each the ramp at
    // its own place on the dial, and a white tip.
    // `warm`: the copper ramp (deep, copper, glow) in its place.
    function paintRoseRing(g, c, r, stroke, p0, warm) {
        function at(t) { return Theme.heatAt(t); }   // 12-10: by value - smoke, off-white, cream, then ember near the top
        var p = Math.max(0, Math.min(1, p0)), a0 = 0.75 * Math.PI, sweep = 1.5 * Math.PI;
        g.lineCap = "round"; g.lineWidth = stroke; g.strokeStyle = col.cssOf(Theme.roseTrack);
        g.beginPath(); g.arc(c, c, r, a0, a0 + sweep); g.stroke();
        // 12-09: the track is CARVED - shade on its outer (upper) wall, a pearl lip on the inner floor
        g.lineWidth = Math.max(1, stroke * 0.22);
        g.strokeStyle = "rgba(0,0,0,0.55)"; g.beginPath(); g.arc(c, c, r + stroke * 0.36, a0, a0 + sweep); g.stroke();
        g.strokeStyle = col.cssOf(Theme.roseBlush, 0.07); g.beginPath(); g.arc(c, c, r - stroke * 0.38, a0, a0 + sweep); g.stroke();
        g.lineWidth = stroke;
        if (p <= 0.002) return;
        g.lineWidth = stroke * 2.4; g.strokeStyle = col.cssOf(at(p), 0.15);
        g.beginPath(); g.arc(c, c, r, a0, a0 + sweep * p); g.stroke();
        g.lineWidth = stroke;
        g.strokeStyle = col.cssOf(at(0), 1);
        g.beginPath(); g.arc(c, c, r, a0, a0 + 0.001); g.stroke();       // the round cap at the start
        g.lineCap = "butt";
        var n = Math.max(2, Math.ceil(48 * p));
        for (var i = 0; i < n; i++) {
            var t0 = p * i / n, t1 = p * (i + 1) / n;
            g.strokeStyle = col.cssOf(at((t0 + t1) / 2), 1);
            g.beginPath(); g.arc(c, c, r, a0 + sweep * t0, a0 + sweep * Math.min(p, t1 + 0.004)); g.stroke();
        }
        // 12-09: a polished metal TUBE - specular on the outer edge, shade on the inner edge
        g.lineCap = "round";
        g.lineWidth = Math.max(1, stroke * 0.26);
        g.strokeStyle = "rgba(255,252,246,0.34)"; g.beginPath(); g.arc(c, c, r + stroke * 0.24, a0, a0 + sweep * p); g.stroke();
        g.lineWidth = Math.max(1, stroke * 0.30);
        g.strokeStyle = "rgba(0,0,0,0.30)"; g.beginPath(); g.arc(c, c, r - stroke * 0.30, a0, a0 + sweep * p); g.stroke();
        var ae = a0 + sweep * p;
        g.fillStyle = col.cssOf(col.bWhite, 1);
        g.beginPath(); g.arc(c + r * Math.cos(ae), c + r * Math.sin(ae), stroke / 2 - 0.5, 0, 2 * Math.PI); g.fill();
    }
    // BLACK VALUES gauge: the same 270 degrees as a black construction. The Deep channel (cut in: its far walls catch the
    // light), the value as a Raised band riding in it, the band's lit outer edge - one warm hairline, faint at the start and
    // brightening to the reading - and the cap: a 2 px index of light across the channel AT the reading. One colour, the
    // reading's own (Theme.bvAt: cream, copper when it runs hot, ember at the limit). The halo is the Ring's own item.
    function paintBvRing(g, c, r, stroke, p0) {
        var p = Math.max(0, Math.min(1, p0)), a0 = 0.75 * Math.PI, sweep = 1.5 * Math.PI;
        var chW = stroke + 2, bandW = Math.max(2, stroke - 1), d = (r + chW) * 0.7071;
        g.lineCap = "round"; g.lineWidth = chW; g.strokeStyle = col.cssOf(Theme.tbDeepTop);
        g.beginPath(); g.arc(c, c, r, a0, a0 + sweep); g.stroke();
        // the channel's walls, 1 px each: a hairline all the way round, lit where a wall faces the light (top-left)
        var wo = g.createLinearGradient(c - d, c - d, c + d, c + d);
        wo.addColorStop(0, col.cssOf(Theme.tbGrooveRim)); wo.addColorStop(0.55, col.cssOf(Theme.tbGrooveRim));
        wo.addColorStop(1, col.cssOf(Theme.bvChannelLip, Theme.bvChannelLip.a * 1.7));
        var wi = g.createLinearGradient(c - d, c - d, c + d, c + d);
        wi.addColorStop(0, col.cssOf(Theme.bvChannelLip, Theme.bvChannelLip.a * 0.7)); wi.addColorStop(0.5, col.cssOf(Theme.tbGrooveRim, Theme.tbGrooveRim.a * 0.35));
        wi.addColorStop(1, col.cssOf(Theme.tbGrooveRim, Theme.tbGrooveRim.a * 0.3));   // the inner wall stays a breath: the dial face's rim is the line there
        g.lineCap = "butt"; g.lineWidth = 1;
        g.strokeStyle = wo; g.beginPath(); g.arc(c, c, r + chW / 2 - 0.5, a0, a0 + sweep); g.stroke();
        g.strokeStyle = wi; g.beginPath(); g.arc(c, c, r - chW / 2 + 0.5, a0, a0 + sweep); g.stroke();
        if (p <= 0.002) {
            // at zero the index of light rests at the root, dim (the gauge is on, the reading is nothing)
            var cz = Math.cos(a0), sz = Math.sin(a0);
            g.lineCap = "round"; g.lineWidth = 2; g.strokeStyle = col.cssOf(Theme.bvLight, Theme.bvRest);
            g.beginPath(); g.moveTo(c + (r - chW / 2 + 2.5) * cz, c + (r - chW / 2 + 2.5) * sz); g.lineTo(c + (r + chW / 2 - 2.5) * cz, c + (r + chW / 2 - 2.5) * sz); g.stroke();
            return;
        }
        var ae = a0 + sweep * p, tone = Theme.bvAt(p);
        // the band: the Raised black, with its own hairline along the inner edge
        g.lineCap = "round"; g.lineWidth = bandW; g.strokeStyle = col.cssOf(Theme.tbRaisedTop);
        g.beginPath(); g.arc(c, c, r, a0, ae); g.stroke();
        g.lineCap = "butt"; g.lineWidth = 1; g.strokeStyle = col.cssOf(Theme.bvBandEdge);
        g.beginPath(); g.arc(c, c, r - bandW / 2 + 0.5, a0, ae); g.stroke();
        // the lit edge: laid in N layers that each start a little further on, so the light builds toward the reading
        // with no joints (a chain of short parts at different strengths beads at every joint)
        var n = 26, re = r + bandW / 2 - 0.5;
        var k = 1 - Math.pow((1 - Theme.bvEdgeTip) / (1 - Theme.bvEdgeRoot), 1 / n);
        g.lineWidth = 1.5;
        g.strokeStyle = col.cssOf(tone, Theme.bvEdgeRoot); g.beginPath(); g.arc(c, c, re, a0, ae); g.stroke();
        g.strokeStyle = col.cssOf(tone, k);
        for (var i = 0; i < n; i++) {
            var t = Math.pow((i + 1) / (n + 1), 0.8) * p;
            g.beginPath(); g.arc(c, c, re, a0 + sweep * t, ae); g.stroke();
        }
        // the cap: an index of light across the channel at the reading
        var ca = Math.cos(ae), sa = Math.sin(ae), r0 = r - chW / 2 + 1.5, r1 = r + chW / 2 - 1.5;
        g.lineCap = "round"; g.lineWidth = 2; g.strokeStyle = col.cssOf(tone, 1);
        g.beginPath(); g.moveTo(c + r0 * ca, c + r0 * sa); g.lineTo(c + r1 * ca, c + r1 * sa); g.stroke();
    }
    // ROSE weather trend (PORT.md 3.4): rain as 5 px bars on whole pixels (cobalt at the foot to azure at the tip, a 3 x 1
    // lit cap; a slight chance is fainter), the temperature over them in the ramp (cobalt, violet, rose, blush) with a 16 %
    // area, and a white point at now with a cool glow
    function paintTrendRose(g, W, H, t) {
        var n = t.temps.length, padX = 6, top = 6, floor = H - 1, rainH = 14;
        // THEME MASTER: the line is soft white over a faint fill of the light, the point at "now" is the light's core in
        // its glow, and the rain bars are the light (as the Vitals graphs are drawn)
        if (col.bleed) { MbP.trend(g, W, H, t, { core: String(Theme.mbCore), stem: Theme.glassRich, line: Theme.mbLineFade, at: Theme.mbFadeAt }); return; }
        var mx = col.mx;
        var span = Math.max(1, t.hi - t.lo);
        function X(i) { return padX + i * (W - 2 * padX) / (n - 1); }
        function Y(v) { return top + (t.hi - v) / span * (floor - rainH - 4 - top); }
        for (var i = 0; i < n; i++) {
            var p = t.pops[i] || 0;
            if (p <= 0) continue;
            var bh = Math.max(2, Math.round(p / 100 * rainH)), bx = Math.round(X(i)) - 2, by = floor - bh, strong = p >= 30;
            var lg = g.createLinearGradient(0, by, 0, floor);
            lg.addColorStop(0, col.cssOf(mx ? col.bL : Theme.roseRainTip, strong ? 0.95 : 0.50)); lg.addColorStop(1, col.cssOf(mx ? col.bL2 : Theme.roseRainFoot, strong ? 0.42 : 0.20));
            g.fillStyle = lg; g.fillRect(bx, by, 5, bh);
            g.fillStyle = col.cssOf(mx ? col.bLcore : Theme.roseRainCap, strong ? 0.95 : 0.60); g.fillRect(bx + 1, by, 3, 1);
        }
        var idx = [];
        for (var k = 0; k < n; k++) if (t.temps[k] !== null && t.temps[k] !== undefined) idx.push(k);
        if (idx.length < 2) return;
        function path() {
            g.beginPath(); g.moveTo(X(idx[0]), Y(t.temps[idx[0]]));
            for (var q = 1; q < idx.length; q++) {
                var px = X(idx[q - 1]), py = Y(t.temps[idx[q - 1]]), cx = X(idx[q]), cy = Y(t.temps[idx[q]]);
                g.quadraticCurveTo(px, py, (px + cx) / 2, (py + cy) / 2);
            }
            g.lineTo(X(idx[idx.length - 1]), Y(t.temps[idx[idx.length - 1]]));
        }
        var rmp = g.createLinearGradient(padX, 0, W - padX, 0);
        rmp.addColorStop(0, col.cssOf(Theme.roseCobalt, 1)); rmp.addColorStop(1 / 3, col.cssOf(Theme.roseViolet, 1));
        rmp.addColorStop(2 / 3, col.cssOf(Theme.rosePink, 1)); rmp.addColorStop(1, col.cssOf(Theme.roseBlush, 1));
        g.save(); path(); g.lineTo(X(idx[idx.length - 1]), floor - rainH); g.lineTo(X(idx[0]), floor - rainH); g.closePath();
        if (mx) {
            var ar = g.createLinearGradient(0, top, 0, floor - rainH);
            ar.addColorStop(0, col.cssOf(col.bL, 0.17)); ar.addColorStop(0.75, col.cssOf(col.bL, 0)); ar.addColorStop(1, col.cssOf(col.bL, 0));
            g.fillStyle = ar; g.fill(); g.restore();
            g.lineWidth = 1.25; g.lineJoin = "round"; g.lineCap = "round"; g.strokeStyle = col.cssOf(col.bLine); path(); g.stroke();
        } else {
            g.globalAlpha = 0.16; g.fillStyle = rmp; g.fill(); g.restore();
            g.globalAlpha = 1; g.lineWidth = 2; g.lineJoin = "round"; g.lineCap = "round"; g.strokeStyle = rmp; path(); g.stroke();
        }
        var tx = X(idx[0]), ty = Y(t.temps[idx[0]]), rg = g.createRadialGradient(tx, ty, 0, tx, ty, 8);
        var tipC = mx ? col.bL : Theme.roseCalBlue, tipK = mx ? col.bGlowA / 0.55 : 1;
        rg.addColorStop(0, col.cssOf(tipC, 0.75 * tipK)); rg.addColorStop(0.4, col.cssOf(tipC, 0.22 * tipK)); rg.addColorStop(1, col.cssOf(tipC, 0));
        g.fillStyle = rg; g.beginPath(); g.arc(tx, ty, 8, 0, 2 * Math.PI); g.fill();
        g.fillStyle = col.cssOf(mx ? col.bLcore : col.bWhite, 1); g.beginPath(); g.arc(tx, ty, mx ? 2.4 : 2, 0, 2 * Math.PI); g.fill();
    }
    // WHOLE DEVICE PIXELS (pixel-grid pass; the Alienware's Widgets.qml onBase/mid, on Theme.px). A position that
    // lands between device pixels draws every edge and glyph on it soft or dotted, so cards place by these and
    // never by a bare "/ 2". `mid` centres `inner` in `outer`; `snap` rounds a free coordinate or length.
    function snap(v) { return Theme.px(v); }
    function mid(outer, inner) { return Theme.px((outer - inner) / 2); }
    function onBase(ref, me) { return Theme.px(ref.y + ref.baselineOffset - me.baselineOffset); }
    // a Canvas line of one DEVICE pixel: a vertex on a pixel centre (+0.5 device px), so the stroke is one solid
    // row or column and never a pair of half-strength ones
    function crisp(v) { return (Math.round(v * col.dpr) + 0.5) / col.dpr; }

    // ══ DENSITY (owner 2026-11-29) ═══════════════════════════════════════════════════════════════════
    // "cant we fit them to fit make it smaller in size i dont want everything huge or taking up all the
    // room" / "dont take away from them make them all fit to a size". His screen is 1200 px tall and the
    // enrichment lanes had grown the stream to 3868 px, so ONE card filled it. These rules are the same on
    // every face, so the cards read as one size family. NOTHING was deleted to meet them: what does not
    // fit by default is behind a "+N more" / "Fewer" that is always on the section's own header.
    //   D1  the card inset is `padCard` (s5, 12) on every side, not s6 (16).
    //   D2  the face Column's spacing is s4 (8) between sections — s3 (6) on the two longest cards; a
    //       section's own rows use s2 or 0 and carry their pitch in the row height.
    //   D3  a section header is exactly Theme.lhLabel high, with no padding slot, and whatever used to be
    //       a line of its own under it (a count, a "+N more", a stamp) rides on the header, right-aligned.
    //   D4  list pitch: a primary row is `rowList` (30), a one-line secondary row `rowTight` (24).
    //       Nothing in a card is 38-40 px tall any more.
    //   D5  the display numeral steps down one rung (clock 56 -> 44, weather 64 -> 48) and its line box
    //       with it. Every other size on the ladder is unchanged, so the ladder keeps its shape.
    //   D6  default caps: world clock 3, clock agenda 2, calendar day 3, coming up 3, weather detail
    //       tiles 3, Vitals system facts 6. Each says how many more there are and opens them in place.
    //   D7  label and value share a row wherever the value is short; a stacked pair becomes a 2-up group.
    //       CENTRING (owner, same day: "nothing uneven or not centred … nothing pushed to one side") wins
    //       over this: a head that is centred stays centred and is compressed by type size, not by being
    //       pushed left. Anything centred goes through col.mid() so it stays on the pixel grid.
    //   D8  a chart is 24 px (the cores strip 14, the weather sparkline 34); its scale text is drawn
    //       inside the chart, as it already was.
    // The pitches live here so one change moves every list at once.
    readonly property int rowList: 30
    readonly property int rowTight: 24
    readonly property int padCard: Theme.s5
    // T-0218: the Control Board's wine line (BoardFrame.qml) inside a card's edge, the card's name in it and what the card
    // says beside its name at the line's far end. A face tells the two (`headName`, `headR` = px the second one needs) and
    // starts at `padTop`, so that the row it always began with stands on the line. No light under the pointer: the owner,
    // 2026-11-29. The other looks keep the row where it was.
    readonly property bool framed: Theme.mxBleed
    readonly property int edgeIn: 5                                                  // the line, from the card's edge
    readonly property int lineAt: 11                                                 // the line's height in the card
    readonly property int padTop: col.framed ? col.lineAt - Theme.lhLabel / 2 : col.padCard
    readonly property int headIn: Theme.r2 + Theme.s4                                // the far end's words, from the card's edge
    // a two-line row inside `rowList`: T's default leading is pixelSize x 1.4 (18 + 14 = 32), which does
    // not fit 30. These are the same type on a tighter leading.
    readonly property int lhRow: 17
    readonly property int lhSub: 13
    // the house glyph (SetGlyph: ring-less at <= 20 px, a disc with the look's ring above); ink col.bBase
    component Glyph: SetGlyph {
        color: (typeof col === "undefined" || !col) ? "black" : col.bBase
    }
    // one MACHINE row: label, mono reading, the groove (the mockup's Meter)
    component Meter: Item {
        id: mt
        property bool warm: false   // a heat reading (fan, temperature): the groove fills copper
        property string label: ""
        property string val: ""
        property real v: 0
        width: parent ? parent.width : 0
        height: 28   // D4: was 40; the label row and the groove both lost their slack
        T { text: mt.label; color: col.bleed ? Theme.mbT2 : (Theme.mx && Theme.rose && Theme.threeBlacks) ? col.bT2 : col.bSoft; font.pixelSize: Theme.tLabel; lineHeight: 16; anchors { left: parent.left; top: parent.top } }
        T { text: mt.val; mono: true; font.pixelSize: Theme.tLabel; lineHeight: 16; anchors { right: parent.right; top: parent.top } }
        Groove { height: 6; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Theme.s1 } value: mt.v; warm: mt.warm }
    }
    // a small text action inside a face: answers hover and press, takes the click so the card under
    // it does not also act
    component Link: T {
        id: lk
        signal tapped()
        property bool armed: false        // asking for its second press (popups-safety)
        color: (typeof col === "undefined" || !col) ? "black" : col.bleed ? (lk.armed || lkArea.pressed || lkArea.containsMouse ? Theme.mbW : Theme.mbT2)
                      : (Theme.mx && Theme.rose && Theme.threeBlacks) ? (lk.armed ? col.bEmber : (lkArea.pressed || lkArea.containsMouse ? col.bT1 : col.bT2))
                      : lk.armed ? Theme.dangerMi : (lkArea.pressed || lkArea.containsMouse ? (Theme.rose ? col.bWhite : col.bVal) : col.bSoft)
        font.pixelSize: Theme.tCaption
        signal pointerLeft()              // the pointer moved off it
        // ROSE (PORT.md 3.6): white on hover with a 1 px blush underline 3 px under the baseline
        Rectangle { visible: Theme.rose && !lk.armed && lkArea.containsMouse; x: 0; y: Math.round(lk.baselineOffset) + 3 - 1
            width: Math.ceil(lk.implicitWidth); height: 1; color: (typeof col === "undefined" || !col) ? "white" : col.bleed ? Theme.mbW : (Theme.mx && Theme.rose && Theme.threeBlacks) ? Theme.mxA(col.bL, 0.85) : Theme.soften(Theme.roseBlush, 0.75) }
        MouseArea { id: lkArea; anchors.fill: parent; anchors.margins: -Theme.s2; hoverEnabled: true
            acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor; onClicked: lk.tapped()
            onContainsMouseChanged: if (!containsMouse) lk.pointerLeft() }
    }
    // a 16 px house glyph you can press (row actions, transport)
    // T-0171: a SKY by the icon name the weather helper gives ("weather-showers-symbolic"): the theme's colour
    // drawing of that sky (LookIcons.Sign: the same sun, moon, cloud and rain the Weather app and the bar's set
    // show), and the line glyph of before for a name the theme has no sky of (wind, a severe-weather alert).
    component Sky: Item {
        id: sy
        property string name: ""
        property int size: 16
        property color color: col ? col.bBase : "white"
        readonly property string sign: sy.name.indexOf("weather-") !== 0 ? ""
            : sy.name.length > 9 && sy.name.substring(sy.name.length - 9) === "-symbolic" ? sy.name.substring(0, sy.name.length - 9) : sy.name
        width: size; height: size
        LookIcons.Sign { id: sySign; visible: sySign.drawn; anchors.centerIn: parent; name: sy.sign; box: sy.size; ink: sy.color }
        Glyph { visible: !sySign.drawn; anchors.centerIn: parent; name: sy.name; size: sy.size; color: sy.color }
    }
    component IconKey: Item {
        id: ik
        property string name: "x"
        property int glyph: 16
        property bool on: false
        property color onColor: (Theme.rose ? Theme.roseBlush : Theme.lookHot)
        property bool theme: false        // true: a symbolic icon by path (Glyph), false: NyxIcon
        signal tapped()
        Accessible.role: Accessible.Button
        property string tip: ""           // what it does: the hover tooltip and the screen reader's name
        property string tipSide: "below"
        property bool tipEnd: true        // these keys sit at a card's right edge: the tip grows to the left
        Accessible.name: ik.tip !== "" ? ik.tip : ik.name          // an icon-only key still says what it is (check-esc-tooltips)
        z: ikArea.containsMouse ? 1 : 0   // its tip over the key beside it
        property bool round: false        // ROSE: the play key (a round plate, ON while it plays)
        property bool lit: ik.on
        width: 24; height: 24
        // ROSE (PORT.md 3.1): a small plate, r 6 (the play key round); a transport key's plate shows only on hover
        BPool { anchors.fill: parent; kind: ik.round ? "dish" : "none"; radius: ik.round ? width / 2 : Theme.rIn; hover: !ik.round && (ik.lit || ikArea.containsMouse) }
        RimLight { mx: (Theme.mx && Theme.rose && Theme.threeBlacks); visible: Theme.rose && ((typeof col === "undefined" || !col) || (!col.bleed && (ik.round || ik.lit || ikArea.containsMouse))); anchors.fill: parent; small: true
            radius: ik.round ? width / 2 : Theme.rIn; playKey: ik.round
            heat: ik.lit && Qt.colorEqual(ik.onColor, Theme.dangerMi)      // asking before it deletes: warm, not a lit choice
            on: ik.lit; hot: ikArea.containsMouse; pressed: ikArea.pressed; spill: ik.round ? 1 : 0.55 }
        transform: Translate { y: Theme.rose && ikArea.pressed ? 1 : 0 }
        HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: ikArea.containsMouse; pressed: ikArea.pressed }
        NyxIcon { visible: !ik.theme; anchors.centerIn: parent; name: ik.name; size: ik.glyph
            color: (typeof col === "undefined" || !col) ? "black" : col.bleed ? (ik.on || ikArea.containsMouse ? Theme.mbW : Theme.mbT2) : ik.on ? (Theme.rose && Qt.colorEqual(ik.onColor, (Theme.rose ? Theme.roseBlush : Theme.lookHot)) ? col.bWhite : ik.onColor)
                         : (ikArea.containsMouse ? (Theme.rose ? col.bWhite : col.bVal) : col.bSoft) }
        Glyph { visible: ik.theme; anchors.centerIn: parent; name: ik.name; size: ik.glyph
            color: (typeof col === "undefined" || !col) ? "black" : Theme.rose && (ik.round || ikArea.containsMouse) ? col.bWhite : col.bBase
            opacity: Theme.rose ? 1 : (ikArea.pressed ? Theme.aStrong : (ikArea.containsMouse ? 1 : Theme.aFocus)) }
        MouseArea { id: ikArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
            cursorShape: Qt.PointingHandCursor; onClicked: ik.tapped() }
        KitTip { mx: Theme.mx; hovered: ikArea.containsMouse && !ikArea.pressed; text: ik.tip; side: ik.tipSide; alignEnd: ik.tipEnd }
    }

    // ══ the canonical widget glass (LAYOUT_GRAMMAR 1b: the live classic chip, Widgets.qml:733-888) ═══
    // Pane panelMid at elevation 1 · the swell ramp · GlassEdge body 0 / wash 0 / edging 0.85 (glaze and
    // bleed at their 1.0 defaults) · MirrorEdge depth 10 / strength 0.46 · the seam. NO floor: a widget only
    // ever has wallpaper behind it (1c). Hover and press are LIGHT on the same rim (focusLevel), and the seam
    // brightens with hover, exactly as the chip did; nothing else changes.
    // The approved render draws every card as `SetSlab { cornerRadius: r2; seam: true }` and nothing
    // else; StartSlab is that component in the live tree (the same file the Start menu, the flyout
    // and the toasts stand on), so the card is that, with NO floor: a widget only ever has
    // wallpaper behind it (LAYOUT_GRAMMAR 1c). The first port assembled the old chip's stack by
    // hand (Pane + swell + GlassEdge + MirrorEdge + seam); the verifier saw a faint warm patch in
    // it that the approved glass does not have, and it was there in the harness too (Pane's own
    // sweep). Hover and press are the slab's own `lifted` light.
    // StartSlab stands on the approved render's own (dithered, anti-aliased) glass files; see the
    // notes at the top of StartSlab.qml and CutRectFine.qml.
    // one-surface-1212 (the owner 12-12, "one source of truth"): the card no longer carries its OWN copy of the glass layers. It is
    // the one shared slab, StartSlab, with the card's own parameters: the same floor (Theme.elevated at 0.98), the same Pane
    // (elevation 1, panelMid, bloom at rest), swell, GlassEdge (body 0, wash 0, edging .85) and MirrorEdge (10 / .46), and no
    // seam line - layer for layer what stood here, proven pixel-identical on the blank card in the fence. Change the glass in
    // StartSlab and the widget cards follow with every other panel.
    component Glass: StartSlab {
        id: gl
        property bool hovered: false
        property bool pressed: false
        cornerRadius: Theme.r2
        level: 1
        seam: false
        floorOn: true
        floorAlpha: 0.98
        ground: Theme.elevated
        bloomAtRest: true
        lifted: gl.hovered || gl.pressed
    }

    // ══ the card: glass, the whole-card gestures, and its face ═══════════════════════════════════════
    component Card: Item {
        // polish-1207 J: the card tells anything inside it (an AppStats tile, for one) which hue this
        // surface carries, so a Clock tile reads cyan and a Weather tile reads sky — the same hue the card's
        // own HueWash is already using. One source, no second table to drift.
        readonly property color surfaceAccent: card.slug === "clock"      ? Theme.appHue[0]
                                             : card.slug === "weather"    ? Theme.appHue[1]
                                             : card.slug === "vitals"     ? Theme.appHue[3]
                                             : card.slug === "calendar"   ? Theme.appHue[7]
                                             : card.slug === "nowplaying" ? Theme.appHue[9]
                                             : card.slug === "sticky"     ? Theme.appHue[6]
                                                                          : Theme.accentIce
        id: card
        required property string slug
        required property int index
        property real slotY: 0
        readonly property bool dragging: col.dragSlug === card.slug
        readonly property real dragY: col.pointerVY + col.contentY - col.grabDY
        readonly property alias face: faceLd.item
        width: col.wWidget
        height: faceLd.item ? Math.max(faceLd.item.minH, Math.ceil(faceLd.item.implicitHeight)) : 0
        y: card.dragging ? card.dragY : card.slotY
        z: card.dragging ? 10 : 0
        onHeightChanged: col.relayoutLater()
        Behavior on y {
            enabled: col.animOn && !card.dragging
            NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove }
        }

        Glass {
            anchors.fill: parent
            // owner 2026-11-29: NO hover lightening on a widget card. The lift stays
            // while the card is being DRAGGED (that one is useful feedback), never on hover.
            hovered: card.dragging
            pressed: bg.pressed && bg.pressedButtons === Qt.LeftButton && card.slug !== "sticky"
        }
        // polish-1207 D — each widget carries its own light, the same way an app icon does.
        // The Sept glass above is NOT modified (rule 45): this is a sibling laid over it, exactly as the
        // app-icon tile lays its bloom over its own ground. Clock reads cyan, Weather sky, Vitals steel,
        // Calendar purple, Now Playing magenta, Sticky violet — while every card keeps the identical glass,
        // corner, seam, shadow and type. This is the column the owner looks at all day and it was six identical
        // grey cards; it is the clearest place in the system to answer "it's almost all one colour".
        HueWash {
            anchors.fill: parent
            radius: Theme.r2
            // 12-09 (the owner, head): OFF. The per-widget hue bloom (clock/weather/vitals cyan, calendar plum)
            // is exactly the "corners are teal / not all the same" he wants gone. Cards keep their neutral
            // Sept glass edges but no colour tint — uniform dark glass like the keyboard/toast OSD.
            visible: false
            edge: false
            hue: card.slug === "clock"      ? Theme.appHue[0]
               : card.slug === "weather"    ? Theme.appHue[1]
               : card.slug === "vitals"     ? Theme.appHue[3]
               : card.slug === "calendar"   ? Theme.appHue[7]
               : card.slug === "nowplaying" ? Theme.appHue[9]
               : card.slug === "sticky"     ? Theme.appHue[6]
                                            : Theme.accentIce
        }
        // press still dims; hover does nothing (owner 2026-11-29). The sticky note is
        // a text field (no whole-card click), so it only ever saw the wash anyway.
        HoverWash {
            anchors.fill: parent; radius: Theme.r2
            hovered: card.dragging
            pressed: bg.pressed && bg.pressedButtons === Qt.LeftButton && card.slug !== "sticky"
        }
        BoardFrame {
            visible: col.framed && faceLd.item !== null
            anchors { fill: parent; margins: col.edgeIn; topMargin: col.lineAt - Theme.lhLabel / 2 }
            radius: Theme.r2 - col.edgeIn
            pool: false
            lit: card.dragging
            title: faceLd.item && faceLd.item.headName !== undefined ? faceLd.item.headName : ""
            gapRight: faceLd.item && faceLd.item.headR !== undefined ? Math.ceil(faceLd.item.headR) : 0
        }
        HoverHandler {
            id: hov
            onHoveredChanged: if (card.slug === "sticky") col.stickyHover = hovered
        }

        // The card's own gestures, UNDER the face: a press that lands on a control in the face is that
        // control's; anything else is the card's. Left click opens the widget's app, a left drag moves
        // the card along the stream, right click opens the widget's menu. The wheel is not taken, so
        // it reaches the stream.
        MouseArea {
            id: bg
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            preventStealing: true
            cursorShape: (card.dragging || bg.tearing) ? Qt.ClosedHandCursor : (card.slug === "sticky" ? Qt.IBeamCursor : Qt.PointingHandCursor)
            property real pressVY: 0
            property real pressVX: 0
            property bool moved: false
            // PEEL THE NOTE OFF (owner 2026-12-01: "I want it so I can pretty much just drag the note onto my
            // screen" - no click, button, mode or menu first). The Sticky card itself is the handle: a press
            // anywhere on it that is not a box, a key or a line with the caret in it, MOVED past the drag
            // threshold, pulls the note on show off the pad; it lands where it is let go. A press let go
            // without moving is a click (the caret goes into that line). On this one card a drag therefore
            // never moves the card along the stream; its menu (Move up / Move down) does that.
            property bool tearing: false
            onPressed: function (m) {
                bg.moved = false;
                bg.tearing = false;
                if (m.button !== Qt.LeftButton) return;
                var w = bg.mapToItem(col, m.x, m.y);
                bg.pressVY = w.y;
                bg.pressVX = w.x;
            }
            onPositionChanged: function (m) {
                if (!(m.buttons & Qt.LeftButton)) return;
                var w = bg.mapToItem(col, m.x, m.y), vy = w.y;
                if (card.slug === "sticky") {
                    if (!bg.tearing) {
                        var dx = w.x - bg.pressVX, dy = vy - bg.pressVY;
                        if (Math.sqrt(dx * dx + dy * dy) < Qt.styleHints.startDragDistance) return;
                        bg.moved = true;
                        bg.tearing = true;
                    }
                    col.call("noteTearMove", col.h("notePage", 0), w.x, vy);
                    return;
                }
                if (!bg.moved) {
                    if (Math.abs(vy - bg.pressVY) < Qt.styleHints.startDragDistance) return;
                    bg.moved = true;
                    col.dragBegin(card, bg.pressVY, bg.pressVY - (card.y - col.contentY));
                }
                col.pointerVY = vy;
                col.dragStep();
            }
            onReleased: function (m) {
                if (m.button !== Qt.LeftButton) return;
                if (bg.tearing) {
                    var w = bg.mapToItem(col, m.x, m.y);
                    bg.tearing = false;
                    col.call("noteTearDrop", col.h("notePage", 0), w.x, w.y);
                    return;
                }
                if (bg.moved) col.dragEnd();
            }
            onCanceled: {
                if (bg.tearing) { bg.tearing = false; col.call("ghostHide"); }
                else if (bg.moved) col.dragEnd();
            }
            onClicked: function (m) {
                if (bg.moved) return;
                if (m.button === Qt.RightButton) col.openMenuFor(card.slug);
                else if (card.slug === "sticky" && card.face && typeof card.face.clickAt === "function") {
                    var q = bg.mapToItem(card.face, m.x, m.y);
                    card.face.clickAt(q.x, q.y);              // the caret goes into the line that was clicked
                }
                else col.activate(card.slug);
            }
        }

        Loader {
            id: faceLd
            anchors.fill: parent
            sourceComponent: card.slug === "clock" ? (col.bleed ? mbClockFace : col.mx ? mxClockFace : clockFace)
                           : card.slug === "vitals" ? (col.bleed ? mbVitalsFace : col.mx ? mxVitalsFace : vitalsFace)
                           : card.slug === "sticky" ? stickyFace
                           : card.slug === "calendar" ? calendarFace
                           : card.slug === "weather" ? weatherFace
                           : card.slug === "nowplaying" ? playingFace
                           : card.slug === "photos" ? photosFace : null
        }
    }

    // ══ the faces ═══════════════════════════════════════════════════════════════════════════════════
    // THEME MASTER: the Clock and Vitals faces on the three blacks (their own files; they read the same host data)
    Component { id: mxClockFace; MxClockFace { wc: col } }
    Component { id: mxVitalsFace; MxVitalsFace { wc: col } }
    // BLACK FROM THE GLASS: the same two faces as pools of black with white as the only light
    Component { id: mbClockFace; MbClockFace { wc: col } }
    Component { id: mbVitalsFace; MbVitalsFace { wc: col } }

    // ---- CLOCK (mockup 348 x 235; now fuller: date, world clock, next alarm / timer) ----
    Component {
        id: clockFace
        Item {
            id: cf
            readonly property int minH: cf.sz === 0 ? 0 : 235
            readonly property int sz: col.sz("clock")
            readonly property var zones: col.h("clockZones", [])
            readonly property var agenda: col.h("clockAgenda", [])
            readonly property var ringing: col.h("clockRinging", [])
            readonly property int agendaPitch: col.rowList
            readonly property bool hasNew: col.h("clockDateLong", "") !== ""   // a host that predates the fuller card draws the old four lines
            // 12-11 clock-dial-1211: the round analog watch (WatchFace) instead of the digital plate. Theme.analogClock off, or
            // "Digital" picked in the card's menu / Settings, = the digital face exactly as before.
            // the card is inside the part of the stream that is on screen (a card scrolled out of view runs nothing)
            readonly property bool onScreen: {
                var c = cf.parent ? cf.parent.parent : null;
                return !c || (c.y + c.height > col.contentY && c.y < col.contentY + col.height);
            }
            readonly property bool analog: Theme.analogClock && Theme.rose && cf.hasNew && col.h("clockBare", "") !== "" && col.h("clockFace", "digital") === "analog"
            implicitHeight: clockCol.implicitHeight + 2 * col.padCard
            Column {
                id: clockCol
                x: col.padCard
                y: cf.hasNew ? col.padCard : col.mid(cf.height, height)
                width: parent.width - 2 * col.padCard
                spacing: Theme.s4
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; text: qsTr("Clock") }
                    T { anchors.right: parent.right; visible: cf.hasNew; text: col.h("clockZoneName", ""); mono: true
                        font.pixelSize: Theme.tCaption; color: col.bLab; lineHeight: Theme.lhLabel }
                }
                T { visible: !cf.hasNew || col.h("clockBare", "") === ""; anchors.horizontalCenter: parent.horizontalCenter
                    text: col.h("clockTime", ""); font.pixelSize: 44; font.weight: Font.Light; lineHeight: 50 }
                // the numeral with the seconds and AM/PM beside it, as the owner-approved desktop clock had them
                // ROSE (PORT.md 3.4): the time stands in a well whose floor is the 24 hours, lit up to now; over the floor the
                // daylight is an arc from sunrise to sunset with the sun on it. Under the well: sunrise, how much of today
                // has gone, sunset. The horizon is a Canvas painted once a minute (its inputs change once a minute).
                // 12-09 CLOCK REDESIGN (the owner: "redesign that please"): a watch face, not a dashboard.
                // A CLEAR-GLASS plate holds the date in spaced caps and the time in thin pearl numerals; under it a
                // single day band (night graphite -> dawn copper -> champagne noon -> dusk copper) lit up to now,
                // with the sun as a pearl bead. Rose only; the other look keeps bigWrap below.
                Loader {
                    active: cf.analog; visible: active
                    width: parent.width; height: item ? item.implicitHeight : 0
                    sourceComponent: Component {
                        WatchFace {
                            sz: cf.sz
                            dateLong: col.h("clockDateLong", ""); timeText: col.h("clockTime", ""); place: col.h("clockPlace", "")
                            yearFacts: col.h("clockYearFacts", []); dayFrac: col.h("clockDayFrac", 0)
                            daylight: stage.dl
                            running: col.h("live", true) && cf.onScreen; idle: col.h("clockIdle", false) || col.dimmed
                            seconds: col.h("clockSecondsHand", "beat"); freezeMs: col.h("clockFreezeMs", -1)
                        }
                    }
                }
                Item {
                    id: stage
                    visible: Theme.rose && cf.hasNew && col.h("clockBare", "") !== "" && !cf.analog
                    readonly property int big: cf.sz === 2 ? 76 : 64
                    readonly property int lh: big + 6
                    width: parent.width; height: plate.height + 10 + band.height + 16
                    readonly property var dl: { var v = col.h("wxView", null); return v && v.daylight && v.daylight.riseMin !== undefined ? v.daylight : null; }
                    readonly property real f: Math.floor(col.h("clockDayFrac", 0) * 1440) / 1440
                    readonly property int nowX: Math.max(6, Math.min(stage.width - 6, Math.round(stage.f * stage.width)))
                    Rectangle {
                        id: plate
                        width: parent.width; height: 14 + 14 + 2 + stage.lh + 2 + 22
                        radius: Theme.rPlate + 2; antialiasing: true
                        // 12-11 CRYSTAL OVER (owner: "they have to be black - and layer real glass over"): the dial is the BODY
                        // black under a sapphire crystal (CrystalCover, last child). crystalCoverClock off = the clear plate as before.
                        readonly property bool dial: Theme.threeBlacks && Theme.crystalCover && Theme.crystalCoverClock
                        gradient: plate.dial ? plateTb : plateGlass
                        Gradient { id: plateGlass
                            GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 0.060) }
                            GradientStop { position: 0.42; color: Qt.rgba(1, 1, 1, 0.016) }
                            GradientStop { position: 1.00; color: Qt.rgba(0, 0, 0, 0.22) } }
                        Gradient { id: plateTb
                            GradientStop { position: 0.00; color: Theme.tbBodyTop }
                            GradientStop { position: 1.00; color: Theme.tbBodyFoot } }
                        border.width: 1; border.color: plate.dial ? Theme.soften(Theme.tbEdgeBody, Theme.tbEdgeBody.a * Theme.tbEdgeUnderCrystal) : Qt.rgba(Theme.swPlat.r, Theme.swPlat.g, Theme.swPlat.b, 0.12)
                        // the floor of the glass catches the warm light of the room
                        Rectangle { visible: !plate.dial; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                            height: parent.height * 0.46; radius: parent.radius - 1
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(Theme.weaveGlow.r, Theme.weaveGlow.g, Theme.weaveGlow.b, 0) }
                                GradientStop { position: 1; color: Qt.rgba(Theme.weaveGlow.r, Theme.weaveGlow.g, Theme.weaveGlow.b, 0.075) } } }
                        // the cut top edge: a pearl line that fades out at both corners (the crystal's rim, on the dial)
                        Rectangle { visible: !plate.dial; x: parent.radius; y: 1; width: parent.width - 2 * parent.radius; height: 1
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                                GradientStop { position: 0.5; color: Qt.rgba(1, 0.98, 0.95, 0.30) }
                                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) } } }
                        Text { id: stDate; textFormat: Text.PlainText; renderType: Theme.textCrisp
                            x: col.mid(parent.width, width); y: 14
                            text: String(col.h("clockDateLong", "")).toUpperCase().replace(/ (\d+) /, "  ·  $1 ")
                            color: Theme.swPlat; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                            font.letterSpacing: 2.6; lineHeightMode: Text.FixedHeight; lineHeight: 14 }
                        Row {
                            id: stRow
                            x: col.mid(parent.width, width); y: 14 + 14 + 2
                            spacing: Theme.s4
                            Text { id: stT; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: col.h("clockBare", ""); color: Theme.roseBlush
                                font.family: Theme.fUiTitle; font.pixelSize: stage.big; font.weight: Font.ExtraLight
                                font.letterSpacing: -1.0; font.features: { "tnum": 1 }
                                lineHeightMode: Text.FixedHeight; lineHeight: stage.lh }
                            Column {
                                y: stage.lh - height - Math.round(stage.big * 0.16)
                                spacing: 2
                                Text { textFormat: Text.PlainText; renderType: Theme.textCrisp
                                    text: col.h("clockSeconds", ""); color: Theme.accentIce
                                    font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.features: { "tnum": 1 } }
                                Text { visible: text !== ""; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                    text: col.h("clockAp", ""); color: Theme.platinumDim
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold; font.letterSpacing: 2.0 }
                            }
                        }
                        // 12-09 THE SIGNATURE: NYXUS engraved into the dial's glass, like a maker's name on a watch face.
                        // Orbitron (the original Nyxus face), wide-tracked; cut in: a dark edge above, a pearl catch-light
                        // below, champagne in the cut.
                        Item {
                            id: dialMark
                            readonly property string word: "NYXUS"
                            width: dmFill.implicitWidth; height: 12
                            x: col.mid(parent.width, width - 4.2); y: parent.height - 20   // tracking trails the last letter
                            Text { y: -1; text: dialMark.word; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                color: Qt.rgba(0, 0, 0, 0.75); font.family: "Michroma"; font.pixelSize: 8; font.weight: Font.Normal; font.letterSpacing: 3.4 }
                            Text { y: 1; text: dialMark.word; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                color: Qt.rgba(1, 0.97, 0.92, 0.16); font.family: "Michroma"; font.pixelSize: 8; font.weight: Font.Normal; font.letterSpacing: 3.4 }
                            Text { id: dmFill; y: 0; text: dialMark.word; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, 0.92)
                                font.family: "Michroma"; font.pixelSize: 8; font.weight: Font.Normal; font.letterSpacing: 3.4 }
                        }
                        CrystalCover { mx: Theme.mx; visible: plate.dial; anchors.fill: parent; radius: plate.radius; sweepX: 0.22 }
                    }
                    Canvas {
                        id: band
                        y: plate.height + 10; width: parent.width; height: 14
                        readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                        canvasSize: Qt.size(width, height)
                        renderTarget: Canvas.Image
                        onDprChanged: requestPaint()
                        readonly property real f: stage.f
                        readonly property var dl: stage.dl
                        onFChanged: requestPaint()
                        onDlChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onAvailableChanged: if (available) requestPaint()
                        Component.onCompleted: requestPaint()
                        readonly property bool bv: col.bv
                        onBvChanged: requestPaint()
                        onPaint: {
                            var g = getContext("2d"); g.reset();
                            var W = width, ty = 6, x = stage.nowX;
                            var rise = band.dl ? band.dl.riseMin / 1440 : 0.30, set = band.dl ? band.dl.setMin / 1440 : 0.72;
                            if (band.bv) {
                                // BLACK VALUES: the day is a meter (the groove below, lit up to now). The canvas keeps only the marks:
                                // 6 / 12 / 18 o'clock as quiet ticks under the groove, sunrise and sunset as two lit ticks over it
                                g.lineWidth = 1;
                                g.strokeStyle = col.cssOf(Theme.bvRail, Theme.bvRail.a * 1.5);
                                for (var q = 1; q < 4; q++) { var qx = Math.round(q * W / 4) + 0.5; g.beginPath(); g.moveTo(qx, 11); g.lineTo(qx, 14); g.stroke(); }
                                if (band.dl) {
                                    var b0 = Math.round(rise * W) + 0.5, b1 = Math.round(set * W) + 0.5;
                                    g.strokeStyle = col.cssOf(Theme.bvLight, Theme.bvSecond);
                                    g.beginPath(); g.moveTo(b0, 0); g.lineTo(b0, 3); g.moveTo(b1, 0); g.lineTo(b1, 3); g.stroke();
                                }
                                return;
                            }
                            var night = "#141217";
                            var gr = g.createLinearGradient(0, 0, W, 0);
                            gr.addColorStop(0, night);
                            gr.addColorStop(Math.max(0.001, rise - 0.05), night);
                            gr.addColorStop(rise, "#6A666E");
                            gr.addColorStop((rise + set) / 2, "#F2F0F3");
                            gr.addColorStop(set, "#6A666E");
                            gr.addColorStop(Math.min(0.999, set + 0.05), night);
                            gr.addColorStop(1, night);
                            function track() { g.beginPath(); g.moveTo(1, ty); g.lineTo(W - 1, ty); g.stroke(); }
                            g.lineCap = "round"; g.lineWidth = 2; g.strokeStyle = gr;
                            g.globalAlpha = 0.26; track();                       // the rest of the day, unlit
                            g.save(); g.beginPath(); g.rect(0, 0, x, 14); g.clip();
                            g.globalAlpha = 1; track(); g.restore();            // the day so far, lit
                            g.globalAlpha = 1; g.lineWidth = 1;
                            g.strokeStyle = col.cssOf(Theme.swPlat, 0.22);     // 6, 12, 18 o'clock
                            for (var i = 1; i < 4; i++) { var tx = Math.round(i * W / 4) + 0.5; g.beginPath(); g.moveTo(tx, ty + 4); g.lineTo(tx, ty + 7); g.stroke(); }
                            if (band.dl) {
                                g.strokeStyle = col.cssOf(Theme.roseBlush, 0.55);  // sunrise and sunset
                                var x0 = Math.round(rise * W) + 0.5, x1 = Math.round(set * W) + 0.5;
                                g.beginPath(); g.moveTo(x0, ty - 4); g.lineTo(x0, ty + 4); g.moveTo(x1, ty - 4); g.lineTo(x1, ty + 4); g.stroke();
                            }
                            var day = stage.f > rise && stage.f < set;
                            var hg = g.createRadialGradient(x, ty, 0, x, ty, 7);  // the bead's halo
                            hg.addColorStop(0, col.cssOf(day ? Theme.weaveGlow : Theme.swPlat, 0.55)); hg.addColorStop(1, col.cssOf(day ? Theme.weaveGlow : Theme.swPlat, 0));
                            g.fillStyle = hg; g.beginPath(); g.arc(x, ty, 7, 0, 2 * Math.PI); g.fill();
                            g.fillStyle = col.cssOf(Theme.roseBlush, 1); g.beginPath(); g.arc(x, ty, 3, 0, 2 * Math.PI); g.fill();
                            g.strokeStyle = col.cssOf(day ? Theme.weaveGlow : Theme.platinumDim, 0.9); g.beginPath(); g.arc(x, ty, 3.5, 0, 2 * Math.PI); g.stroke();
                        }
                    }
                    // BLACK VALUES: the day so far, as every meter in the column reads - a Raised band in the Deep channel, lit
                    // along its edge, the point of light at now. Not a heat reading: the light stays cream all day.
                    RoseGroove { mx: Theme.mx; visible: col.bv; y: band.y + 4; width: parent.width; height: 6; heat: false
                        fillW: Math.max(3, stage.nowX) }
                    Item {
                        y: band.y + band.height + 2; width: parent.width; height: 14
                        T { x: 0; text: stage.dl ? stage.dl.rise : ""; font.pixelSize: Theme.tCaption; color: col.bLab; lineHeight: 14 }
                        T { x: col.mid(parent.width, width); text: qsTr("%1% of today").arg(Math.round(col.h("clockDayFrac", 0) * 100)); mono: true
                            font.pixelSize: Theme.tCaption; color: Theme.accentIce; lineHeight: 14 }
                        T { x: parent.width - width; text: stage.dl ? stage.dl.set : ""; font.pixelSize: Theme.tCaption; color: col.bLab; lineHeight: 14 }
                    }
                }
                Item {
                    id: bigWrap
                    visible: !Theme.rose && cf.hasNew && col.h("clockBare", "") !== ""
                    width: parent.width; height: cf.sz === 2 ? 64 : 50
                    // the numeral and its seconds/AM column centre together as one group (D5: 56 -> 44)
                    readonly property real grpW: bigT.width + Theme.s4 + Math.ceil(apCol.implicitWidth)
                    T { id: bigT; x: Math.max(0, col.mid(bigWrap.width, bigWrap.grpW))
                        text: col.h("clockBare", ""); mono: false; font.pixelSize: cf.sz === 2 ? 58 : 44; font.weight: Font.Light; lineHeight: cf.sz === 2 ? 64 : 50 }
                    Column {
                        id: apCol
                        anchors { left: bigT.right; leftMargin: Theme.s4; bottom: parent.bottom; bottomMargin: Theme.s2 }
                        T { text: col.h("clockSeconds", ""); mono: true; font.pixelSize: Theme.tLabel; color: col.bLab; lineHeight: Theme.lhLabel }
                        T { visible: text !== ""; text: col.h("clockAp", ""); font.pixelSize: Theme.tCaption; color: col.bLab; font.letterSpacing: Theme.trackMicro; lineHeight: Theme.lhLabel }
                    }
                }
                T { visible: !(Theme.rose && stage.visible) && !cf.analog; anchors.horizontalCenter: parent.horizontalCenter
                    text: cf.hasNew ? col.h("clockDateLong", "") : col.h("clockDate", ""); font.pixelSize: Theme.tHead
                    color: Theme.rose ? col.bVal : col.bSoft; font.letterSpacing: Theme.rose ? 1.6 : 1.5 }
                T { visible: cf.sz > 0 && text !== "" && !cf.analog; anchors.horizontalCenter: parent.horizontalCenter; lineHeight: col.lhSub
                    text: Theme.rose && stage.visible ? [col.h("clockPlace", ""), col.h("clockYearLine", "")].filter(function (s) { return s !== ""; }).join("  ·  ")
                        : (cf.hasNew && !(Theme.rose && stage.dl) ? col.h("clockPlaceLine", "") : col.h("clockPlace", ""))
                    font.pixelSize: Theme.tCaption; color: col.bLab }
                // polish-1207 I, REVERTED (the owner 12-07, looking at it live: "change that back to just basic
                // clock and stuff as before"). Week / Day / Days left as three AppStats tiles ate three rows
                // of the card and dominated a widget whose whole job is to show the time at a glance. The
                // bounded-tile pattern is right for a DATA surface (Weather's Right Now, the Store) and wrong
                // for a clock. `clockYearFacts` stays in Widgets.qml, unused, for anything that wants it.
                T { visible: !(Theme.rose && stage.visible) && !cf.analog && cf.sz > 0 && cf.hasNew && text !== ""; anchors.horizontalCenter: parent.horizontalCenter; lineHeight: col.lhSub
                    text: col.h("clockYearLine", ""); font.pixelSize: Theme.tCaption; color: col.bLab }
                // how much of today has gone
                Item {
                    visible: cf.hasNew && !Theme.rose        // ROSE: the horizon's floor says it
                    width: parent.width; height: 14
                    Groove { height: 6; heat: false; anchors { left: parent.left; right: dayWord.left; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter } value: col.h("clockDayFrac", 0) }
                    T { id: dayWord; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; mono: true
                        text: qsTr("%1% of today").arg(Math.round(col.h("clockDayFrac", 0) * 100)); font.pixelSize: Theme.tCaption; color: col.bLab; lineHeight: 14 }
                }

                // the world clock: ClockApp's own zone list, so a zone added there shows up here
                Rectangle { visible: cf.sz > 0 && cf.hasNew && cf.zones.length > 0; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                Item {
                    visible: cf.sz > 0 && cf.hasNew && cf.zones.length > 0
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("World clock") }
                    T { visible: col.h("clockZonesMore", 0) > 0; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: qsTr("+%1 more in Clock").arg(col.h("clockZonesMore", 0)); font.pixelSize: Theme.tCaption
                        color: col.bLab; lineHeight: Theme.lhLabel }
                }
                Grid {
                    id: zGrid
                    visible: Theme.rose && cf.sz > 0 && cf.hasNew && cf.zones.length > 0
                    width: parent.width
                    columns: Math.max(1, Math.min(3, cf.zones.length))
                    spacing: Theme.s4
                    readonly property real cw: Math.floor((width - (columns - 1) * spacing) / columns)
                    Repeater {
                        model: Theme.rose ? cf.zones : []
                        delegate: Item {
                            id: zc
                            required property var modelData
                            readonly property var tp: String(zc.modelData.time || "").split(" ")
                            width: zGrid.cw; height: 68
                            MatteWell { mx: Theme.mx; anchors.fill: parent; radius: Theme.rPlate; role: "body" }
                            Text { x: 10; y: 9; width: parent.width - 34; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: zc.modelData.city; elide: Text.ElideRight; color: col.bLab
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption - 1; font.weight: Font.DemiBold
                                font.letterSpacing: 1.2; font.capitalization: Font.AllUppercase }
                            // T-0171: day or night there, as the theme's sun or moon in colour
                            Item { x: parent.width - 10 - 12; y: 9; width: 12; height: 12
                                LookIcons.Sign { id: zcSky; visible: zcSky.drawn; anchors.centerIn: parent; box: 14
                                    name: ClockWorld.dark(zc.modelData.band) ? "weather-clear-night" : "weather-clear"   // T-0229: dusk reads dark
                                    ink: zc.modelData.band === "day" ? Theme.accentIce : (zc.modelData.band === "night" ? Theme.platinumDim : Theme.weaveGlow) }
                                NyxIcon { visible: !zcSky.drawn; anchors.centerIn: parent; size: 12
                                    name: ClockWorld.dark(zc.modelData.band) ? "moon" : "sun"
                                    color: zc.modelData.band === "day" ? Theme.accentIce : (zc.modelData.band === "night" ? Theme.platinumDim : Theme.weaveGlow) } }
                            Row { x: 10; y: 24; spacing: 3
                                Text { textFormat: Text.PlainText; renderType: Theme.textCrisp; text: zc.tp[0] || ""
                                    color: Theme.roseBlush; font.family: Theme.fUiTitle; font.pixelSize: 22; font.weight: Font.Light
                                    font.features: { "tnum": 1 } }
                                Text { anchors.baseline: parent.children[0].baseline; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                    text: zc.tp.slice(1).join(" "); color: Theme.platinumDim
                                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption - 1; font.weight: Font.DemiBold; font.letterSpacing: 1.0 } }
                            Text { x: 10; y: 50; width: parent.width - 20; textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: zc.modelData.dayShift === 0 ? zc.modelData.off : zc.modelData.day + "  ·  " + zc.modelData.off
                                elide: Text.ElideRight; color: zc.modelData.dayShift === 0 ? col.bLab : col.bSoft
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption - 1 }
                        }
                    }
                }
                Column {
                    visible: !Theme.rose && cf.sz > 0 && cf.hasNew && cf.zones.length > 0
                    width: parent.width
                    Repeater {
                        model: cf.zones
                        delegate: Item {
                            id: zr
                            required property var modelData
                            width: parent ? parent.width : 0
                            height: Theme.rose ? 32 : col.rowList
                            // ROSE (PORT.md 3.4): each zone's sun sits on a 24 px flat chip (the icon rule)
                            IconChip { mx: Theme.mx; matte: true; visible: Theme.rose; x: 0; anchors.verticalCenter: parent.verticalCenter; size: 24; inset: 0; name: " "; tone: Theme.chipArcA }
                            Item { id: zIcon; x: Theme.rose ? 5 : 0; anchors.verticalCenter: parent.verticalCenter; width: Theme.rose ? 14 : 16; height: width
                                readonly property int size: width
                                LookIcons.Sign { id: zrSky; visible: zrSky.drawn; anchors.centerIn: parent; box: zIcon.size
                                    name: ClockWorld.dark(zr.modelData.band) ? "weather-clear-night" : "weather-clear"   // T-0229: dusk reads dark
                                    ink: zr.modelData.band === "day" ? Theme.swGoldGlow : (zr.modelData.band === "night" ? col.bLab : col.hot) }
                                NyxIcon { visible: !zrSky.drawn; anchors.centerIn: parent; size: zIcon.size
                                    name: ClockWorld.dark(zr.modelData.band) ? "moon" : "sun"
                                    color: zr.modelData.band === "day" ? Theme.swGoldGlow : (zr.modelData.band === "night" ? col.bLab : col.hot) } }
                            Column {
                                anchors { left: zIcon.right; leftMargin: Theme.rose ? 5 + Theme.s4 : Theme.s4; verticalCenter: parent.verticalCenter }
                                width: parent.width - 16 - Theme.s4 - zTime.width - Theme.s4 - (Theme.rose ? 8 : 0)
                                T { width: parent.width; text: zr.modelData.city; elide: Text.ElideRight; lineHeight: col.lhRow }
                                T { width: parent.width; lineHeight: col.lhSub; text: (zr.modelData.dayShift === 0 ? "" : zr.modelData.day + "  ·  ") + (zr.modelData.abbr !== "" && zr.modelData.abbr !== zr.modelData.city ? zr.modelData.abbr + "  ·  " : "") + zr.modelData.off
                                    font.pixelSize: Theme.tCaption; color: zr.modelData.dayShift === 0 ? col.bLab : col.bSoft; elide: Text.ElideRight }
                            }
                            T { id: zTime; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: zr.modelData.time; mono: true; font.pixelSize: Theme.tHead }
                        }
                    }
                }
                // alarms, timers and what is ringing
                Rectangle { visible: cf.hasNew && (cf.sz > 0 || cf.ringing.length > 0); width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                Item {
                    visible: cf.hasNew && (cf.sz > 0 || cf.ringing.length > 0)
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Next") }
                    T { visible: col.h("clockAgendaMore", 0) > 0; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: qsTr("+%1 more in Clock").arg(col.h("clockAgendaMore", 0)); font.pixelSize: Theme.tCaption
                        color: col.bLab; lineHeight: Theme.lhLabel }
                }
                Repeater {
                    model: cf.hasNew ? cf.ringing : []
                    delegate: Item {
                        id: rg
                        required property var modelData
                        width: clockCol.width; height: cf.agendaPitch
                        NyxIcon { id: rgIcon; anchors.verticalCenter: parent.verticalCenter; name: "bell"; size: 16; color: Theme.dangerMi }
                        T { anchors { left: rgIcon.right; leftMargin: Theme.s4; right: rgActs.left; rightMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                            text: rg.modelData.text; color: Theme.dangerMi; elide: Text.ElideRight }
                        Row { id: rgActs; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s5
                            Link { text: qsTr("Snooze"); onTapped: col.call("clockSnooze") }
                            Link { text: qsTr("Dismiss"); onTapped: col.call("clockDismiss") } }
                    }
                }
                Repeater {
                    model: cf.hasNew && cf.sz > 0 ? cf.agenda : []
                    delegate: Item {
                        id: ag
                        required property var modelData
                        width: clockCol.width; height: cf.agendaPitch
                        // T-0171: an alarm is the theme's bell, a timer the Clock's own icon, an event the Calendar's
                        Item { id: agIcon; anchors.verticalCenter: parent.verticalCenter; width: 16; height: 16
                            LookIcons.Sign { id: agBell; visible: ag.modelData.kind === "alarm" && agBell.drawn; anchors.centerIn: parent; name: "notifications"; box: 16; ink: col.bBase }
                            LookIcons.Art { id: agArt; anchors.centerIn: parent; size: 20
                                name: ag.modelData.kind === "alarm" ? "" : ag.modelData.kind === "timer" ? "nyxus-clock" : "nyxus-calendar" }
                            NyxIcon { visible: ag.modelData.kind === "alarm" ? !agBell.drawn : !agArt.drawn; anchors.centerIn: parent; size: 16
                                name: ag.modelData.kind === "alarm" ? "bell" : (ag.modelData.kind === "timer" ? "clock" : "cal")
                                color: ag.modelData.kind === "timer" ? col.warm : col.bBase } }
                        Column {
                            anchors { left: agIcon.right; leftMargin: Theme.s4; verticalCenter: parent.verticalCenter }
                            width: parent.width - 16 - Theme.s4 - agRight.width - Theme.s4
                            T { width: parent.width; text: ag.modelData.title; elide: Text.ElideRight; lineHeight: col.lhRow }
                            T { width: parent.width; lineHeight: col.lhSub; text: ag.modelData.kind === "timer" ? ag.modelData.rel : ag.modelData.when
                                font.pixelSize: Theme.tCaption; color: col.bSoft; elide: Text.ElideRight }
                        }
                        T { id: agRight; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: ag.modelData.kind === "timer" ? ag.modelData.left : ag.modelData.rel
                            mono: ag.modelData.kind === "timer"; font.pixelSize: ag.modelData.kind === "timer" ? Theme.tHead : Theme.tCaption
                            color: ag.modelData.kind === "timer" ? col.warm : col.bLab }
                    }
                }
                T { visible: !Theme.rose && cf.sz > 0 && cf.hasNew && cf.agenda.length === 0 && cf.ringing.length === 0; text: qsTr("No alarm, timer or reminder set"); font.pixelSize: Theme.tCaption; color: col.bLab }
                // ROSE: an empty state is the chip drawn as a well, and one quiet line; never a bare sentence
                RoseEmpty { mx: Theme.mx; visible: Theme.rose && cf.sz > 0 && cf.hasNew && cf.agenda.length === 0 && cf.ringing.length === 0
                    icon: "bell"; text: qsTr("No alarm, timer or reminder set") }
                // a host that predates the fuller card still gets its one "next" line
                T { visible: !cf.hasNew && text !== ""; text: col.h("clockNext", ""); font.pixelSize: Theme.tCaption; color: col.hot }
            }
        }
    }

    // ---- VITALS (mockup 348 x 756, enriched 2026-11-29): the two rings, the live graphs (CPU+GPU with the cores,
    // memory+swap, network down/up, disk read/write, temperature, battery), the top consumers, the machine rows
    // and the small facts. Every number is drawn from `vitView`, which Widgets.qml builds in VitalsModel.js from
    // Sys's history and sysmon-io.py's snapshot. A host with no `vitView` (an old harness) keeps the old card:
    // the MACHINE meters and the CPU trace. ----
    Component {
        id: vitalsFace
        Item {
            id: vf
            // the mockup's 756 was this card's FLOOR; after the density pass the content is shorter than
            // that, and a floor above the content would put the saving straight back. 320 is the family's
            // smallest card, so Vitals still never collapses while a reading is missing.
            readonly property int minH: vf.sz === 0 ? 0 : 320
            readonly property var view: col.h("vitView", null)
            readonly property bool hasView: vf.view !== null
            readonly property int sz: col.sz("vitals")
            readonly property bool sec: vf.hasView && vf.sz > 0
            readonly property var graphs: vf.hasView ? vf.view.graphs : []
            readonly property var statsList: vf.hasView ? vf.view.stats : []
            readonly property var rowsList: vf.hasView ? vf.view.rows : []
            readonly property var topCpu: vf.hasView ? vf.view.topCpu : []
            readonly property var topMem: vf.hasView ? vf.view.topMem : []
            readonly property real colW: Math.floor((vCol.width - Theme.s5) / 2)
            implicitHeight: vCol.implicitHeight + 2 * col.padCard
            // D6: the SYSTEM facts are a long tail of small readings. Six are always on show and the rest
            // are one tap away on the section's own link. Nothing is dropped.
            property bool statsAll: vf.sz === 2
            readonly property int statsShown: vf.statsAll ? vf.statsList.length : Math.min(6, vf.statsList.length)

            // a series' colour: the line token, the look's pale rung, a quiet text tone for the third
            function tone(t) {
                if (Theme.rose) return t === 0 ? Theme.roseViolet : (t === 1 ? Theme.roseBlush : Theme.weaveGlow);   // ROSE: the max line is heat
                return t === 0 ? col.vitalsLine : (t === 1 ? Theme.lookPale : col.bLab);
            }
            // ROSE (PORT.md 3.3): the scale in the graph well's gutter: "scale 0–100%" reads 100 over 0, "recent peak" pk over 0
            function axisOf(top) {
                var m = /([0-9.]+)\s*[–-]\s*([0-9.]+)/.exec(top || "");
                return m ? [m[2], m[1]] : [qsTr("pk"), "0"];
            }
            // ROSE graph: grid, then each series (quietest first). The first line is the ramp left to right, 2 px, its area
            // the ramp at .34 fading to nothing at the floor, a white tip with a rose glow; the second blush; the third copper.
            function paintGraphRose(c, w, h, g) {
                c.reset();
                c.strokeStyle = col.cssOf(Theme.roseTrack); c.lineWidth = 1;
                for (var k = 1; k < 4; k++) { var gy = col.crisp(k * h / 4); c.beginPath(); c.moveTo(0, gy); c.lineTo(w, gy); c.stroke(); }
                if (!g) return;
                // 12-10: a VERTICAL heat ramp - the line takes the colour of how high it runs (floor = 0, top = 100 %)
                var ramp = c.createLinearGradient(0, h - 2, 0, 2);
                for (var rs = 0; rs <= 10; rs++) ramp.addColorStop(rs / 10, col.cssOf(Theme.heatAt(0.18 + 0.82 * rs / 10), 1));
                var order = g.series.slice().sort(function (a, b) { return b.tone - a.tone; });
                for (var si = 0; si < order.length; si++) {
                    var s = order[si], n = s.pts.length;
                    if (n < 2) continue;
                    var xs = [], ys = [];
                    for (var i = 0; i < n; i++) {
                        xs.push(Math.min(w - 1.5, (s.cap - n + i) / (s.cap - 1) * w));
                        ys.push(h - 2 - Math.max(0, Math.min(1, s.pts[i])) * (h - 4));
                    }
                    var path = function () {
                        c.beginPath(); c.moveTo(xs[0], ys[0]);
                        for (var q = 1; q < n; q++) c.quadraticCurveTo(xs[q - 1], ys[q - 1], (xs[q - 1] + xs[q]) / 2, (ys[q - 1] + ys[q]) / 2);
                        c.lineTo(xs[n - 1], ys[n - 1]);
                    };
                    var stroke = ramp;   // 12-10: every series is coloured by its height; the second is thinner, the third finer still
                    if (s.area && s.tone === 0) {
                        // the area: clipped to the shape, the ramp laid in 2 px bands that fade from .34 to 0 at the floor
                        c.save(); path(); c.lineTo(xs[n - 1], h); c.lineTo(xs[0], h); c.closePath(); c.clip();
                        c.fillStyle = ramp;
                        for (var by = 0; by < h; by += 2) { c.globalAlpha = 0.26 * (1 - (by + 1) / h); c.fillRect(0, by, w, 2); }
                        c.globalAlpha = 1; c.restore();
                    }
                    path(); c.strokeStyle = stroke; c.globalAlpha = s.tone === 1 ? 0.80 : 1; c.lineWidth = s.tone === 0 ? 2 : (s.tone === 1 ? 1.5 : 1)
                    c.lineJoin = "round"; c.lineCap = "round"; c.stroke(); c.globalAlpha = 1;
                    var tx = xs[n - 1], ty = ys[n - 1];
                    if (s.tone === 0) {
                        var gl = c.createRadialGradient(tx, ty, 0, tx, ty, 8);
                        gl.addColorStop(0, col.cssOf(Theme.roseTipGlow)); gl.addColorStop(0.4, col.cssOf(Theme.roseTipGlow, 0.22));
                        gl.addColorStop(1, col.cssOf(Theme.roseTipGlow, 0));
                        c.fillStyle = gl; c.beginPath(); c.arc(tx, ty, 8, 0, 2 * Math.PI); c.fill();
                        c.fillStyle = col.cssOf(col.bWhite, 1);
                    } else c.fillStyle = col.cssOf(Theme.heatAt(0.18 + 0.82 * (h - 2 - ty) / Math.max(1, h - 4)), 1);
                    c.beginPath(); c.arc(tx, ty, s.tone === 2 ? 1.5 : 2, 0, 2 * Math.PI); c.fill();
                }
            }
            // where the first series ends, as a share of the plot's height (-1 = nothing drawn yet): the chart's halo sits there
            function tipOf(g) {
                if (!g || !g.series) return -1;
                for (var i = 0; i < g.series.length; i++) { var s = g.series[i]; if (s.tone === 0 && s.pts && s.pts.length >= 2) return Math.max(0, Math.min(1, s.pts[s.pts.length - 1])); }
                return -1;
            }
            // BLACK VALUES graph: a faint rail grid, then each series as a warm HAIRLINE - no filled area. The first carries a
            // low glow and the point of light at its tip; the second and third are the same light, quieter. A line takes
            // heat's colour only where it runs in the top quarter of its scale (copper, ember at the limit).
            function paintGraphBv(c, w, h, g) {
                c.reset();
                c.strokeStyle = col.cssOf(Theme.bvRail, Theme.bvRail.a * 0.45); c.lineWidth = 1;
                for (var k = 1; k < 4; k++) { var gy = col.crisp(k * h / 4); c.beginPath(); c.moveTo(0, gy); c.lineTo(w, gy); c.stroke(); }
                if (!g) return;
                function lightAt(a) {
                    var r = c.createLinearGradient(0, h - 2, 0, 2);
                    for (var rs = 0; rs <= 10; rs++) r.addColorStop(rs / 10, col.cssOf(Theme.bvAt(rs / 10), a));
                    return r;
                }
                var order = g.series.slice().sort(function (a, b) { return b.tone - a.tone; });
                for (var si = 0; si < order.length; si++) {
                    var s = order[si], n = s.pts.length;
                    if (n < 2) continue;
                    var xs = [], ys = [];
                    for (var i = 0; i < n; i++) {
                        xs.push(Math.min(w - 2.5, (s.cap - n + i) / (s.cap - 1) * w));
                        ys.push(h - 2 - Math.max(0, Math.min(1, s.pts[i])) * (h - 4));
                    }
                    c.beginPath(); c.moveTo(xs[0], ys[0]);
                    for (var q = 1; q < n; q++) c.quadraticCurveTo(xs[q - 1], ys[q - 1], (xs[q - 1] + xs[q]) / 2, (ys[q - 1] + ys[q]) / 2);
                    c.lineTo(xs[n - 1], ys[n - 1]);
                    c.lineJoin = "round"; c.lineCap = "round";
                    var a = s.tone === 0 ? Theme.bvEdgeTip : (s.tone === 1 ? Theme.bvSecond : Theme.bvThird);
                    if (s.tone === 0) { c.strokeStyle = lightAt(Theme.bvUnderGlow); c.lineWidth = 5; c.stroke(); }
                    c.strokeStyle = lightAt(a); c.lineWidth = s.tone === 0 ? 1.25 : 1; c.stroke();
                    var tx = xs[n - 1], ty = ys[n - 1], tone = Theme.bvAt((h - 2 - ty) / Math.max(1, h - 4));
                    // (the first series' halo is the chart's own item, so a live graph can breathe it without a repaint)
                    c.fillStyle = col.cssOf(tone, s.tone === 0 ? 1 : Math.min(1, a + 0.25));
                    c.beginPath(); c.arc(tx, ty, s.tone === 0 ? 2 : 1.5, 0, 2 * Math.PI); c.fill();
                }
            }
            // BLACK VALUES core strip: each core a Raised column standing on the bed, with a 1 px lit cap; the cap brightens
            // with the load and takes heat's colour when the core runs hot
            function paintCoresBv(c, w, h, cores) {
                c.reset();
                if (!cores || cores.length === 0) return;
                var n = cores.length, gap = 2, pitch = (w + gap) / n;
                for (var i = 0; i < n; i++) {
                    var x0 = col.snap(i * pitch), x1 = col.snap((i + 1) * pitch - gap), bw = Math.max(1, x1 - x0);
                    var v = Math.max(0, Math.min(1, cores[i])), bh = col.snap(Math.max(2, v * h));
                    c.fillStyle = col.cssOf(Theme.bvRail, Theme.bvRail.a * 0.5); c.fillRect(x0, h - 1, bw, 1);   // the foot rail: where the column stands
                    c.fillStyle = col.cssOf(Theme.tbRaisedTop); c.fillRect(x0, h - bh, bw, bh);
                    c.fillStyle = col.cssOf(Theme.bvAt(v), Theme.bvEdgeRoot + (Theme.bvEdgeTip - Theme.bvEdgeRoot) * Math.min(1, v * 2.5)); c.fillRect(x0, h - bh, bw, 1);
                }
            }
            // ROSE core strip: each cell a fixed vertical ramp (cobalt at the foot, violet at 55 %, rose at the top) shown from the
            // floor up to the load, so a tall bar turns rose at its top; an unlit cell is lavender .08
            function paintCoresRose(c, w, h, cores) {
                c.reset();
                if (!cores || cores.length === 0) return;
                var n = cores.length, gap = 2, pitch = (w + gap) / n;
                var vr = c.createLinearGradient(0, h, 0, 0);
                for (var vs = 0; vs <= 8; vs++) vr.addColorStop(vs / 8, col.cssOf(Theme.heatAt(0.10 + 0.90 * vs / 8), 1));   // 12-10: heat by height  // 12-09: copper->blue->glint cores (was teal cobalt/violet/pink)
                for (var i = 0; i < n; i++) {
                    var x0 = col.snap(i * pitch), x1 = col.snap((i + 1) * pitch - gap), bw = Math.max(1, x1 - x0);
                    var v = Math.max(0, Math.min(1, cores[i])), bh = col.snap(Math.max(2, v * h));
                    c.fillStyle = col.cssOf(Theme.matteWell, 0.45); c.fillRect(x0, 0, bw, h);   // 12-09: a fine recessed column, not a black box
                    c.fillStyle = vr; c.fillRect(x0, h - bh, bw, bh);
                    if (bh > 2) { c.fillStyle = col.cssOf(Theme.roseBlush, 0.55); c.fillRect(x0, h - bh, bw, 1); }   // the pearl cap: light on the bar's top
                }
            }
            // the reading's band: rest, near the limit, at it (the colours MeterRow uses for the same states)
            function bandColor(b, rest) {
                // amber ONLY at the limit (a real warning); near it stays ice (Midnight Ink review 1:30)
                return b >= 2 ? (Theme.mxBleed ? Theme.mbW : Theme.matteWarn) : b === 1 ? Theme.iceHi : rest;
            }
            function rgba(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")"; }
            // one chart: grid, then each series (quietest first) as a smoothed line, the first with its area; the points
            // of a series sit at the right edge and fill leftward, so a young history reads as young
            function paintGraph(c, w, h, g) {
                c.reset();
                c.strokeStyle = Qt.rgba(1, 1, 1, 0.07); c.lineWidth = Theme.hair;
                for (var k = 1; k < 4; k++) { var gy = col.crisp(k * h / 4); c.beginPath(); c.moveTo(0, gy); c.lineTo(w, gy); c.stroke(); }
                if (!g) return;
                var order = g.series.slice().sort(function (a, b) { return b.tone - a.tone; });
                for (var si = 0; si < order.length; si++) {
                    var s = order[si], n = s.pts.length;
                    if (n < 2) continue;
                    var col0 = vf.tone(s.tone), xs = [], ys = [];
                    for (var i = 0; i < n; i++) {
                        xs.push((s.cap - n + i) / (s.cap - 1) * w);
                        ys.push(h - 2 - Math.max(0, Math.min(1, s.pts[i])) * (h - 4));
                    }
                    c.beginPath(); c.moveTo(xs[0], ys[0]);
                    for (var q = 1; q < n; q++) { var mx = (xs[q - 1] + xs[q]) / 2, my = (ys[q - 1] + ys[q]) / 2; c.quadraticCurveTo(xs[q - 1], ys[q - 1], mx, my); }
                    c.lineTo(xs[n - 1], ys[n - 1]);
                    if (s.area) {
                        c.save(); c.lineTo(xs[n - 1], h); c.lineTo(xs[0], h); c.closePath();
                        var gr = c.createLinearGradient(0, 0, 0, h);
                        gr.addColorStop(0, vf.rgba(col0, 0.30)); gr.addColorStop(1, vf.rgba(col0, 0.0));
                        c.fillStyle = gr; c.fill(); c.restore();
                        c.beginPath(); c.moveTo(xs[0], ys[0]);
                        for (var q2 = 1; q2 < n; q2++) { var mx2 = (xs[q2 - 1] + xs[q2]) / 2, my2 = (ys[q2 - 1] + ys[q2]) / 2; c.quadraticCurveTo(xs[q2 - 1], ys[q2 - 1], mx2, my2); }
                        c.lineTo(xs[n - 1], ys[n - 1]);
                    }
                    if (s.tone === 0) {   // 12-09: the primary line glows - light, not ink
                        c.save(); c.strokeStyle = vf.rgba(col0, 0.16); c.lineWidth = 6; c.lineJoin = "round"; c.lineCap = "round"; c.stroke(); c.restore();
                    }
                    c.strokeStyle = col0; c.lineWidth = s.tone === 2 ? 1 : 2; c.lineJoin = "round"; c.lineCap = "round"; c.stroke();
                    c.fillStyle = col0; c.beginPath(); c.arc(xs[n - 1], ys[n - 1], s.tone === 2 ? 2 : 3, 0, 2 * Math.PI); c.fill();
                }
            }
            function paintCores(c, w, h, cores) {
                c.reset();
                if (!cores || cores.length === 0) return;
                // every bar edge on a whole device pixel: a fractional bar width (150 px over 20 cores) put the edges
                // on fractions and the gaps between the bars came out a pixel wide, then two, then one
                var n = cores.length, gap = 2, pitch = (w + gap) / n;
                for (var i = 0; i < n; i++) {
                    var x0 = col.snap(i * pitch), x1 = col.snap((i + 1) * pitch - gap), bw = Math.max(1, x1 - x0);
                    var v = Math.max(0, Math.min(1, cores[i])), bh = col.snap(Math.max(2, v * h));
                    c.fillStyle = Qt.rgba(1, 1, 1, 0.10); c.fillRect(x0, 0, bw, h);
                    c.fillStyle = vf.rgba(col.vitalsLine, 0.7 + 0.3 * v); c.fillRect(x0, h - bh, bw, bh);
                }
            }

            Column {
                id: vCol
                x: col.padCard; y: col.padCard
                width: parent.width - 2 * col.padCard
                spacing: Theme.s3   // D2: Vitals has fourteen sections, so it takes the tighter rung
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; text: qsTr("Vitals") }
                    // the state light (the Alienware card's rule): green while nothing measured is hot
                    Row {
                        anchors.right: parent.right
                        spacing: Theme.s4
                        Rectangle {
                            id: stateLight
                            visible: vf.hasView
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8; height: 8; radius: 4; antialiasing: true
                            // BLACK VALUES: the state light is a point of light like every reading's - a small lamp in a soft halo
                            // (the warm cream while all is well, amber when something measured is hot), not a pearl disc
                            readonly property color lamp: vf.hasView && vf.view.inBand ? (col.bv ? Theme.bvLight : Theme.statusOk) : vf.bandColor(2, col.bLab)
                            color: col.bv ? Theme.soften(stateLight.lamp, 0.16) : stateLight.lamp
                            Rectangle { visible: col.bv; anchors.centerIn: parent; width: 4; height: 4; radius: 2; antialiasing: true; color: stateLight.lamp }
                        }
                        T { visible: vf.hasView && vf.view.up !== ""; text: vf.hasView ? qsTr("Up %1").arg(vf.view.up) : ""
                            color: col.bLab; font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel }
                    }
                }
                // D7: the two gauges were a 168 px stack - ring, then the name, then the temperature. They are
                // 84 px now: the ring with its name and temperature beside it, and the pair of them centred
                // in its half of the card, so neither is pushed to a side.
                Row {
                    id: rings
                    spacing: Theme.s5
                    width: parent.width
                    Repeater {
                        // perf-diag 12-06: a COUNT, not the array. `vitRings` is a fresh array on every 2 s
                        // vitals poll, and an array model rebuilt both gauge delegates (two Canvas rings,
                        // ~125 ms each) every time: a ~150 ms UI stall every 2 s. The count never changes,
                        // so the delegates live on and only their text/arc bindings update.
                        model: col.h("vitRings", []).length
                        delegate: Item {
                            id: rgw
                            required property int index
                            readonly property var modelData: col.h("vitRings", [])[rgw.index] || ({})
                            // 12-09: three dials (CPU, GPU, RAM) stand side by side, each with its name + reading under it
                            readonly property bool tri: col.h("vitRings", []).length >= 3
                            readonly property int dia: rgw.tri ? 78 : 84
                            readonly property real grpW: rgw.tri ? rgw.dia : rgw.dia + Theme.s3 + Math.ceil(rgTxt.implicitWidth)
                            width: rgw.tri ? Math.floor((rings.width - 2 * Theme.s5) / 3) : Math.floor((rings.width - Theme.s5) / 2)
                            height: rgw.tri ? rgw.dia + 6 + 16 : rgw.dia
                            Ring {
                                id: rgRing
                                warm: rgw.modelData.warm === true
                                arc: rgw.modelData.warm === true ? Theme.weaveGlow : (rgw.modelData.mem === true && Theme.rose ? Theme.swPlat : col.vitalsLine)   // GPU copper, RAM platinum
                                x: Math.max(0, col.mid(rgw.width, rgw.grpW)); y: 0
                                width: rgw.dia; height: rgw.dia
                                p: rgw.modelData.p
                                // 12-10 (the owner: "pure see-through glass?"): the reading sits under a CLEAR WATCH CRYSTAL, not in a
                                // dark well - the card's plum glass shows straight through; a thin edge, a curved specular
                                // across the top of the dome, the glass's thickness as a dark lower rim, a soft caustic at its foot.
                                Loader {
                                    active: Theme.rose
                                    x: 12; y: 12; width: rgw.dia - 24; height: rgw.dia - 24
                                    sourceComponent: Item {
                                        // BLACK VALUES: in an instrument the light is the reading and nothing else. The dial face is the Deep
                                        // black with its hairline and a quiet lit far lip (the kit's recess); the crystal's breath,
                                        // caustic and specular arc are gone - that arc sat just inside the value's own arc.
                                        Rectangle { visible: col.bv; anchors.fill: parent; radius: width / 2; antialiasing: true
                                            gradient: Gradient {
                                                GradientStop { position: 0; color: Theme.tbDeepTop }
                                                GradientStop { position: 1; color: Theme.tbDeepFoot } }
                                            border.width: 1; border.color: Theme.tbEdgeDeep }
                                        LitRim { mx: Theme.mx; visible: col.bv; anchors.fill: parent; radius: width / 2; inset: true; ink: Theme.litRimInset; gain: 0.6 }
                                        Shape {
                                            visible: !col.bv
                                            anchors.fill: parent
                                            preferredRendererType: Shape.CurveRenderer
                                            // the crystal's body: almost nothing - a breath of light at the top, a breath of shade at the foot
                                            ShapePath {
                                                strokeColor: Qt.rgba(Theme.swPlat.r, Theme.swPlat.g, Theme.swPlat.b, 0.16); strokeWidth: 1
                                                // 12-10 (the owner: "i still want that nice black behind it"): a BLACK DIAL FACE under the crystal
                                                fillGradient: LinearGradient { x1: 0; y1: 0; x2: 0; y2: height
                                                    GradientStop { position: 0.00; color: Theme.wellTop }
                                                    GradientStop { position: 1.00; color: Theme.wellFoot } }
                                                PathAngleArc { centerX: width / 2; centerY: height / 2; radiusX: width / 2 - 0.5; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                                            }
                                            // the crystal over the face: a breath of light at the top, clearing toward the middle
                                            ShapePath {
                                                strokeColor: "transparent"
                                                fillGradient: LinearGradient { x1: 0; y1: 0; x2: 0; y2: height
                                                    GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 0.085) }
                                                    GradientStop { position: 0.40; color: Qt.rgba(1, 1, 1, 0.010) }
                                                    GradientStop { position: 1.00; color: Qt.rgba(1, 1, 1, 0.0) } }
                                                PathAngleArc { centerX: width / 2; centerY: height / 2; radiusX: width / 2 - 1; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                                            }
                                            // the caustic: light gathered at the foot of the dome
                                            ShapePath {
                                                strokeColor: "transparent"
                                                fillGradient: RadialGradient { centerX: width / 2; centerY: height * 0.92; focalX: centerX; focalY: centerY; centerRadius: width * 0.42
                                                    GradientStop { position: 0; color: Qt.rgba(Theme.cream.r, Theme.cream.g, Theme.cream.b, 0.10) }
                                                    GradientStop { position: 1; color: Qt.rgba(Theme.cream.r, Theme.cream.g, Theme.cream.b, 0) } }
                                                PathAngleArc { centerX: width / 2; centerY: height / 2; radiusX: width / 2 - 1; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                                            }
                                        }
                                        Shape {
                                            visible: !col.bv
                                            anchors.fill: parent
                                            preferredRendererType: Shape.CurveRenderer
                                            // the specular: a curved highlight across the top of the dome
                                            ShapePath {
                                                strokeColor: Qt.rgba(1, 1, 1, 0.34); strokeWidth: 1.5; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                                PathAngleArc { centerX: width / 2; centerY: height / 2; radiusX: width / 2 - 3; radiusY: radiusX; startAngle: 212; sweepAngle: 116 }
                                            }
                                            // the glass's thickness: a dark rim along the bottom edge
                                            ShapePath {
                                                strokeColor: Qt.rgba(0, 0, 0, 0.45); strokeWidth: 1.25; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                                PathAngleArc { centerX: width / 2; centerY: height / 2 - 0.5; radiusX: width / 2 - 1.5; radiusY: radiusX; startAngle: 25; sweepAngle: 130 }
                                            }
                                        }
                                    }
                                }
                                T { visible: !Theme.rose; x: col.mid(parent.width, width); y: col.mid(parent.height, height)
                                    text: Math.round(rgw.modelData.p * 100) + "%"; font.pixelSize: Theme.tHead
                                    font.family: Theme.fUiTitle; font.weight: Font.Medium; lineHeight: 22 }
                                // ROSE: 20/28 digits with a 10/14 "%" in textDim, on one baseline
                                Item {
                                    visible: Theme.rose
                                    readonly property int nw: Math.ceil(rgNum.implicitWidth)
                                    readonly property int pw: Math.ceil(rgPct.implicitWidth)
                                    width: nw + 1 + pw; height: 28
                                    x: col.mid(parent.width, width) + 2; y: col.mid(parent.height, height)
                                    T { id: rgNum; x: 0; y: 0; text: Math.round(rgw.modelData.p * 100); mono: true
                                        font.pixelSize: Theme.tTitle; font.weight: Font.Normal; lineHeight: 28 }
                                    T { id: rgPct; x: parent.nw + 1; y: col.onBase(rgNum, rgPct); text: "%"; color: col.bLab
                                        font.pixelSize: Theme.tCaption; font.weight: Font.Medium; lineHeight: 14 }
                                }
                            }
                            Grid {
                                id: rgTxt
                                columns: rgw.tri ? 2 : 1
                                columnSpacing: Theme.s2
                                verticalItemAlignment: Grid.AlignVCenter
                                x: rgw.tri ? col.mid(rgw.width, width) : rgRing.x + rgw.dia + Theme.s3
                                y: rgw.tri ? rgw.dia + 6 : col.mid(rgw.height, height)
                                rowSpacing: Theme.rose ? 0 : Theme.s1
                                T { text: rgw.modelData.n; color: Theme.rose ? col.bLab : col.bSoft
                                    font.pixelSize: rgw.tri ? Theme.tCaption : Theme.tLabel; font.letterSpacing: Theme.rose ? 1.4 : 1.5; lineHeight: Theme.rose ? 16 : Theme.lhLabel
                                    font.weight: Theme.rose ? Font.DemiBold : Font.Normal }
                                T { text: rgw.modelData.t; mono: true; font.pixelSize: rgw.tri ? Theme.tCaption + 1 : Theme.tHead; lineHeight: rgw.tri ? 16 : 20 }
                            }
                        }
                    }
                }
                Rectangle { visible: vf.sz > 0; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }

                // ── the live graphs ──
                Item {
                    visible: vf.sec
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; text: qsTr("Live") }
                    T { anchors.right: parent.right; text: qsTr("last 72 s"); color: col.bLab; font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel }
                }
                // D8: the chart is 24 px and the cores strip 14 (they were 36 and 20); the title/legend strip
                // keeps its own line, at the label's own height rather than in a 20 px slot.
                Column {
                    visible: vf.sec
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        model: vf.graphs.length
                        delegate: Item {
                            id: gd
                            required property int index
                            readonly property var g: vf.graphs[gd.index]
                            readonly property int headH: Theme.rose ? 16 : 14
                            readonly property int chartH: 24
                            readonly property bool hasCores: !!(gd.g && gd.g.cores)
                            // ROSE (PORT.md 3.3): the chart lies in a well 4 px under its title: 6 px of headroom, a 26 px
                            // gutter on the left for the scale, the plot standing on the floor, the cores 3 px under it
                            readonly property int wellY: gd.headH + 4
                            readonly property int plotY: gd.wellY + 6
                            readonly property int wellH: 6 + gd.chartH + (gd.hasCores ? 3 + 14 : 0)
                            readonly property var axis: vf.axisOf(gd.g ? gd.g.top : "")
                            width: parent.width
                            height: Theme.rose ? gd.wellY + gd.wellH : gd.headH + gd.chartH + (gd.g && gd.g.cores ? 2 + 14 : 0)
                            Loader {
                                active: Theme.rose
                                y: gd.wellY; width: parent.width; height: gd.wellH
                                sourceComponent: Item {
                                    RoseWell { mx: Theme.mx; anchors.fill: parent }
                                    // the plot's own left edge
                                    Rectangle { x: 25; y: 6; width: 1; height: gd.chartH; color: Theme.soften(Theme.roseLavender, 0.16) }
                                    T { anchors.right: parent.left; anchors.rightMargin: -20; y: 6; text: gd.axis[0]; mono: true; color: Theme.roseScale
                                        font.pixelSize: Theme.tMicro; lineHeight: 9; horizontalAlignment: Text.AlignRight }
                                    T { anchors.right: parent.left; anchors.rightMargin: -20; y: 6 + gd.chartH - 3 - 9; text: gd.axis[1]; mono: true; color: Theme.roseScale
                                        font.pixelSize: Theme.tMicro; lineHeight: 9; horizontalAlignment: Text.AlignRight }
                                }
                            }
                            Row {
                                x: 0; y: 0; height: gd.headH; spacing: Theme.s4
                                Label { renderType: Theme.textCrisp; id: gdTitle; textFormat: Text.PlainText; text: gd.g ? gd.g.title : ""; anchors.verticalCenter: parent.verticalCenter }
                                // a long network name gives way to the readings, it never runs under them
                                T { visible: !!(gd.g && gd.g.note) && width >= 24; text: gd.g && gd.g.note ? gd.g.note : ""; color: col.bLab
                                    elide: Text.ElideRight; width: Math.max(0, Math.min(Math.ceil(implicitWidth), gd.width - gdTitle.width - gdLegend.width - 2 * Theme.s4))
                                    font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel; anchors.verticalCenter: parent.verticalCenter }
                            }
                            Row {
                                id: gdLegend
                                anchors.right: parent.right; y: 0; height: gd.headH; spacing: Theme.rose ? Theme.s4 : Theme.s5
                                Repeater {
                                    model: gd.g ? gd.g.legend.length : 0
                                    delegate: Row {
                                        id: lg
                                        required property int index
                                        readonly property var it: gd.g.legend[lg.index]
                                        spacing: Theme.s2
                                        anchors.verticalCenter: parent.verticalCenter
                                        Rectangle { width: 6; height: 6; radius: 3; antialiasing: true; anchors.verticalCenter: parent.verticalCenter
                                            // BLACK VALUES: the dot is its line - the light, the same light quieter, and (the third) a ring of it
                                            color: col.bv ? (lg.it.tone === 2 ? "transparent" : Theme.soften(Theme.bvLight, lg.it.tone === 0 ? Theme.bvEdgeTip : Theme.bvSecond)) : vf.tone(lg.it.tone)
                                            border.width: col.bv && lg.it.tone === 2 ? 1 : 0; border.color: Theme.soften(Theme.bvLight, Theme.bvSecond)
                                            // ROSE: the first series' dot is the ramp it is drawn in
                                            gradient: Theme.rose && !col.bv && lg.it.tone === 0 ? dotRamp : null
                                            Gradient { id: dotRamp; orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: Theme.roseCobalt } GradientStop { position: 1; color: Theme.rosePink } } }
                                        T { text: lg.it.text; mono: true; font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel
                                            color: vf.bandColor(lg.it.band || 0, Theme.rose && lg.it.tone === 2 ? Theme.weaveGlow : col.bVal) }
                                    }
                                }
                            }
                            Canvas {
                                id: ch
                                x: Theme.rose ? 26 : 0
                                y: Theme.rose ? gd.plotY : gd.headH; width: parent.width - x - (Theme.rose ? 6 : 0); height: gd.chartH
                                readonly property bool rose: Theme.rose
                                onRoseChanged: requestPaint()
                                readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                                canvasSize: Qt.size(width, height)
                                renderTarget: Canvas.Image
                                onDprChanged: requestPaint()
                                property var gs: gd.g
                                onGsChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                onAvailableChanged: if (available) requestPaint()
                                readonly property bool bv: col.bv
                                onBvChanged: requestPaint()
                                onPaint: ch.rose ? (ch.bv ? vf.paintGraphBv(getContext("2d"), width, height, ch.gs) : vf.paintGraphRose(getContext("2d"), width, height, ch.gs)) : vf.paintGraph(getContext("2d"), width, height, ch.gs)
                                Component.onCompleted: requestPaint()
                                // BLACK VALUES: the halo round the point of light at the newest sample. `glow` (0..1.5) is the hook for a
                                // live graph: ease or breathe it; nothing animates here.
                                property real glow: 1
                                readonly property real tip: vf.tipOf(ch.gs)
                                Shape {
                                    visible: ch.bv && ch.tip >= 0 && ch.glow > 0
                                    x: ch.width - 2.5 - 7; y: ch.height - 2 - ch.tip * (ch.height - 4) - 7; width: 14; height: 14
                                    opacity: Math.min(1, Theme.bvBloom * ch.glow)
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        id: chHalo
                                        readonly property color tone: Theme.bvAt(Math.max(0, ch.tip))
                                        strokeColor: "transparent"
                                        fillGradient: RadialGradient { centerX: 7; centerY: 7; focalX: 7; focalY: 7; centerRadius: 7
                                            GradientStop { position: 0.0; color: chHalo.tone }
                                            GradientStop { position: 0.45; color: Theme.soften(chHalo.tone, 0.30) }
                                            GradientStop { position: 1.0; color: Theme.soften(chHalo.tone, 0) } }
                                        PathRectangle { x: 0; y: 0; width: 14; height: 14; radius: 7 }
                                    }
                                }
                                T { visible: !Theme.rose; x: 0; y: 0; text: gd.g ? gd.g.top : ""; color: col.bLab; font.pixelSize: Theme.tCaption; lineHeight: 12 }
                            }
                            Canvas {
                                id: cr
                                visible: !!(gd.g && gd.g.cores)
                                x: Theme.rose ? 26 : 0
                                y: Theme.rose ? gd.plotY + gd.chartH + 3 : gd.headH + gd.chartH + 2; width: parent.width - x - (Theme.rose ? 6 : 0); height: 14
                                readonly property bool rose: Theme.rose
                                onRoseChanged: requestPaint()
                                readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                                canvasSize: Qt.size(width, height)
                                renderTarget: Canvas.Image
                                onDprChanged: requestPaint()
                                property var cs: gd.g && gd.g.cores ? gd.g.cores : []
                                onCsChanged: requestPaint()
                                onWidthChanged: requestPaint()
                                onAvailableChanged: if (available) requestPaint()
                                readonly property bool bv: col.bv
                                onBvChanged: requestPaint()
                                onPaint: cr.rose ? (cr.bv ? vf.paintCoresBv(getContext("2d"), width, height, cr.cs) : vf.paintCoresRose(getContext("2d"), width, height, cr.cs)) : vf.paintCores(getContext("2d"), width, height, cr.cs)
                                Component.onCompleted: requestPaint()
                            }
                        }
                    }
                }

                // ── who is using it: the top three by processor and by memory, same-named processes summed ──
                Rectangle { visible: vf.sec; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                Label { renderType: Theme.textCrisp; visible: vf.sec; text: qsTr("Top consumers") }
                Row {
                    visible: vf.sec
                    width: parent.width
                    spacing: Theme.s5
                    Repeater {
                        model: 2
                        delegate: Column {
                            id: tc
                            required property int index
                            readonly property var list: tc.index === 0 ? vf.topCpu : vf.topMem
                            width: vf.colW
                            spacing: 0
                            T { text: tc.index === 0 ? qsTr("Processor") : qsTr("Memory"); color: col.bLab; font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel }
                            T { visible: tc.list.length === 0; text: qsTr("Reading processes…"); color: col.bLab; font.pixelSize: Theme.tCaption }
                            Repeater {
                                model: tc.list.length
                                delegate: Item {
                                    id: tr
                                    required property int index
                                    readonly property var it: tc.list[tr.index]
                                    width: tc.width; height: 20
                                    T { x: 0; y: 0; width: parent.width - valT.width - Theme.s4; elide: Text.ElideRight
                                        text: tr.it ? tr.it.name : ""; font.pixelSize: Theme.tLabel; lineHeight: 15 }
                                    T { id: valT; anchors.right: parent.right; y: 0; text: tr.it ? tr.it.val : ""; mono: true
                                        font.pixelSize: Theme.tLabel; lineHeight: 15; color: col.bSoft }
                                    Rectangle { visible: !col.bv; y: Theme.rose ? 17 : 16; width: parent.width; height: 2; radius: 1; color: Theme.rose ? Theme.roseTrack : Theme.soften(col.bVal, 0.08) }
                                    // BLACK VALUES: a share this fine has no body - it is the lit edge alone (2 px, in its own low glow)
                                    // on a hairline rail, and the point of light where it ends; at zero that point rests at the root, dim.
                                    // It starts 1 px in, on the stem of the row's first letter.
                                    Item {
                                        id: tcBv
                                        visible: col.bv
                                        x: 1; y: 17; width: parent.width - 1; height: 2
                                        readonly property real f: Math.max(0, Math.min(1, tr.it ? tr.it.frac : 0))
                                        readonly property color tone: Theme.bvAt(tcBv.f)
                                        readonly property int fw: Math.max(2, Theme.px(width * tcBv.f))
                                        Rectangle { y: 1; width: parent.width; height: 1; color: Theme.bvRail }
                                        Rectangle { visible: tcBv.fw > 2; y: -2; width: tcBv.fw; height: 6
                                            gradient: Gradient {
                                                GradientStop { position: 0; color: Theme.soften(tcBv.tone, 0) }
                                                GradientStop { position: 0.5; color: Theme.soften(tcBv.tone, Theme.bvBodyGlow * 1.4) }
                                                GradientStop { position: 1; color: Theme.soften(tcBv.tone, 0) } } }
                                        Rectangle { width: Math.max(0, tcBv.fw - 2); height: 2
                                            gradient: Gradient { orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: Theme.soften(tcBv.tone, Theme.bvEdgeRoot) }
                                                GradientStop { position: 1; color: Theme.soften(tcBv.tone, Theme.bvEdgeTip) } } }
                                        Rectangle { x: tcBv.fw - 2; y: -2; width: 2; height: 6; radius: 1; antialiasing: true
                                            color: tcBv.f > 0 ? tcBv.tone : Theme.soften(Theme.bvLight, Theme.bvRest) }
                                    }
                                    Rectangle { visible: !col.bv; y: Theme.rose ? 17 : 16; width: Math.max(2, Theme.px(parent.width * (tr.it ? tr.it.frac : 0))); height: 2; radius: 1
                                        color: col.vitalsLine
                                        // ROSE: the ramp across the bar's own width
                                        gradient: Theme.rose ? tcRamp : null
                                        Gradient { id: tcRamp; orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: Theme.heatAt(0) }    // 12-10: warms to its own share
                                            GradientStop { position: 0.5; color: Theme.heatAt((tr.it ? tr.it.frac : 0) * 0.5) }
                                            GradientStop { position: 1; color: Theme.heatAt(tr.it ? tr.it.frac : 0) } } }
                                }
                            }
                        }
                    }
                }

                // ── the machine: a meter each for storage, fans and battery, two to a row (the band picks the colour) ──
                Rectangle { visible: vf.sec && vf.rowsList.length > 0; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                Label { renderType: Theme.textCrisp; visible: vf.sec && vf.rowsList.length > 0; text: qsTr("Machine") }
                Grid {
                    visible: vf.sec && vf.rowsList.length > 0
                    width: parent.width
                    columns: 2
                    columnSpacing: Theme.s5
                    rowSpacing: Theme.s2
                    Repeater {
                        model: vf.rowsList.length
                        delegate: Item {
                            id: mr
                            required property int index
                            readonly property var it: vf.rowsList[mr.index]
                            width: vf.colW; height: 22
                            T { text: mr.it ? mr.it.label : ""; color: col.bSoft; font.pixelSize: Theme.tCaption; lineHeight: 14; anchors { left: parent.left; top: parent.top } }
                            T { text: mr.it ? mr.it.val : ""; mono: true; font.pixelSize: Theme.tCaption; lineHeight: 14; anchors { right: parent.right; top: parent.top }
                                color: vf.bandColor(mr.it ? mr.it.band : 0, col.bVal) }
                            // ROSE: the carved groove; fans and temperatures run copper (heat), a reading near its limit its band's colour
                            RoseGroove { mx: Theme.mx; visible: Theme.rose; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 6
                                warm: !!(mr.it && mr.it.warm); rest: true
                                tint: mr.it && mr.it.band >= 2 ? vf.bandColor(mr.it.band, col.bVal) : "transparent"   // 12-10: near = its heat; AT the limit = amber
                                fillW: Math.round(width * Math.max(0, Math.min(1, mr.it ? mr.it.v : 0))) }
                            SmoothRect { visible: !Theme.rose; anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 6
                                radius: 3; antialiasing: true; color: Theme.soften(Theme.void_, 0.9); border.width: Theme.hair; border.color: Theme.soften(col.bVal, 0.07)
                                Rectangle {
                                    x: Theme.hair; y: Theme.hair; antialiasing: true; height: parent.height - 2 * Theme.hair; radius: height / 2
                                    width: Theme.px(Math.max(height, (parent.width - 2 * Theme.hair) * Math.max(0, Math.min(1, mr.it ? mr.it.v : 0))))
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: mr.it && mr.it.band > 0 ? Theme.soften(vf.bandColor(mr.it.band, col.bVal), 0.55) : (mr.it && mr.it.warm ? Theme.weaveDeep : Theme.lookLayer[3]) }
                                        GradientStop { position: 1; color: mr.it && mr.it.band > 0 ? vf.bandColor(mr.it.band, col.bVal) : (mr.it && mr.it.warm ? Theme.weaveGlow : Theme.lookLayer[5]) } }
                                }
                            }
                        }
                    }
                }

                // ── the small facts: load, tasks, swap, VRAM, named temperatures, sound, Bluetooth ──
                Rectangle { visible: vf.sec && vf.statsList.length > 0; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(Theme.swPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                // D3/D6: six facts on show, the rest one tap away on the header's own link. Every reading the
                // card ever had is still here - the card just does not open at its tallest.
                Item {
                    visible: vf.sec && vf.statsList.length > 0
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("System") }
                    Link { visible: vf.statsList.length > 6; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: vf.statsAll ? qsTr("Fewer") : qsTr("+%1 more").arg(vf.statsList.length - 6)
                        onTapped: vf.statsAll = !vf.statsAll }
                }
                Grid {
                    visible: vf.sec && vf.statsList.length > 0
                    width: parent.width
                    columns: 2
                    columnSpacing: Theme.s5
                    rowSpacing: 0
                    Repeater {
                        model: vf.statsShown
                        delegate: Item {
                            id: st
                            required property int index
                            readonly property var it: vf.statsList[st.index]
                            width: vf.colW; height: 15
                            T { id: stK; text: st.it ? st.it.k : ""; color: col.bLab; font.pixelSize: Theme.tCaption; lineHeight: 15 }
                            T { anchors.right: parent.right; width: parent.width - stK.width - Theme.s4; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                text: st.it ? st.it.v : ""; mono: true; font.pixelSize: Theme.tCaption; lineHeight: 15
                                color: vf.bandColor(st.it && st.it.band ? st.it.band : 0, col.bSoft) }
                        }
                    }
                }

                // ── the old card, for a host with no `vitView` ──
                Label { renderType: Theme.textCrisp; visible: !vf.hasView; text: qsTr("Machine") }
                Column {
                    visible: !vf.hasView
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        // perf2 12-06: the old fallback card is `visible: !vf.hasView`; it was still BUILT (and rebuilt
                        // on every vitals poll: ~45 Texts + ~22 meters) behind the real card. Empty while the real card shows.
                        model: vf.hasView ? [] : col.h("vitMeters", [])
                        delegate: Meter {
                            required property var modelData
                            label: modelData.label; val: modelData.val; v: modelData.v; warm: modelData.warm === true
                        }
                    }
                }
                Label { renderType: Theme.textCrisp; visible: !vf.hasView; text: col.h("vitTraceLabel", "") }
                Canvas {
                    id: trace
                    visible: !vf.hasView
                    width: parent.width; height: 90
                    property var samples: vf.hasView ? [] : col.h("vitTrace", [])
                    readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                    canvasSize: Qt.size(width, height)
                    renderTarget: Canvas.Image
                    onDprChanged: requestPaint()
                    onSamplesChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onAvailableChanged: if (available) requestPaint()
                    onPaint: {
                        var c = getContext("2d"); c.reset();
                        c.strokeStyle = Qt.rgba(1, 1, 1, 0.07); c.lineWidth = Theme.hair;
                        for (var g = 1; g < 4; g++) { var gy = col.crisp(g * height / 4); c.beginPath(); c.moveTo(0, gy); c.lineTo(width, gy); c.stroke(); }
                        var s = trace.samples || [];
                        if (s.length < 2) return;
                        c.strokeStyle = col.vitalsLine; c.lineWidth = 2; c.lineJoin = "round"; c.beginPath();
                        for (var i = 0; i < s.length; i++) {
                            var v = Math.max(0, Math.min(1, Number(s[i])));
                            var x = i / (s.length - 1) * width, y = height - v * height;
                            if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
                        }
                        c.stroke();
                    }
                    Component.onCompleted: requestPaint()
                }
            }
        }
    }

    // ---- STICKY (mockup 348 wide): ruled lines; each row a line, the next free line is where you write ----
    // 2026-11-29 enrichment (CONTENT only; the glass and the ruled paper are as approved): the notes as tabs
    // (add, rename, reorder, delete), a progress groove for the boxes, headings that count their own boxes,
    // edit-in-place (double-click or right-click > Edit), a right-click menu on every line (due day, pin,
    // move up/down, move to another note), and Undo after any delete. The file format is the owner's, plus
    // `## note` and `### heading` lines (StickyModel.js).
    Component {
        id: stickyFace
        Item {
            id: sf
            readonly property int sz: col.sz("sticky")
            readonly property int minH: sf.sz === 1 ? 300 : 0
            readonly property int pitch: Theme.rose ? Theme.s9 : Theme.s9 + Theme.s4   // a ruled row and the gap under it (ROSE: the 32 px pitch)
            readonly property int maxRows: sf.sz === 0 ? 4 : (sf.sz === 2 ? 16 : 10)                         // more than this folds behind "Show N more"
            readonly property string headName: qsTr("Sticky")
            readonly property real headR: doneT.text !== "" ? doneT.implicitWidth : 0
            readonly property int tabsY: (col.framed ? col.padTop + Theme.s3 : Theme.s6) + Theme.lhLabel + Theme.s4
            readonly property int tabsH: 28
            readonly property int barY: sf.tabsY + sf.tabsH + Theme.s3
            // ROSE: lines centre in their 32 px pitch like the mockup, so the first one starts right under the progress groove
            readonly property int firstY: Theme.rose ? sf.barY + 2 : sf.barY + 6 + Theme.s4
            readonly property var items: col.h("noteItems", [])
            readonly property var pages: col.h("notePages", [])
            readonly property int page: col.h("notePage", 0)
            readonly property var prog: col.h("noteProgress", ({ total: 0, done: 0 }))
            property bool expanded: false
            readonly property int shown: sf.expanded ? sf.items.length : Math.min(sf.items.length, sf.maxRows)
            readonly property int hidden: sf.items.length - sf.shown
            readonly property int addSlot: sf.shown + (sf.items.length > sf.maxRows ? 1 : 0)
            readonly property int rows: Math.max(sf.sz === 1 ? 5 : 1, sf.addSlot + 1)
            property alias field: addField
            // inline editing: a line (its place in the file) or a note's name (-1 = a new note, >= 0 = rename)
            property int editIdx: -1
            property string editWas: ""
            property int nameEdit: -2
            readonly property int footH: 26                            // the foot: saved or not, and Save
            implicitHeight: sf.firstY + sf.rows * sf.pitch + Theme.s9 - Theme.s4 + sf.footH + (col.framed ? Theme.s2 : 0)
            Component.onCompleted: col.noteField = addField
            // SAVE (owner 2026-12-01). Words on the card that are not in the file yet: text still in the
            // next free line, an edit in progress, or the second before the note writes itself.
            readonly property bool dirty: addField.text.trim() !== "" || (sf.editIdx >= 0 && lineEdit.text.trim() !== sf.editWas)
                                          || col.h("noteSavePending", false)
            function commitDraft() {
                var t = addField.text.trim();
                if (t !== "") { col.call("noteAdd", t); addField.text = ""; }
            }
            function save() {
                sf.endEdit(true);
                sf.commitDraft();
                col.call("noteSaveNow");
            }
            function saveKey(ev) {
                if (ev.key === Qt.Key_S && (ev.modifiers & Qt.ControlModifier)) { sf.save(); ev.accepted = true; }
            }
            // The keyboard walks the note: Tab / Down to the next line, Shift+Tab / Up to the one before, the
            // free line last. The caret goes from field to field directly (the card only has the keyboard while
            // a field has the caret; a gap would hand it back to the desktop mid-walk).
            function stepLine(d) {
                var k = sf.editIdx >= 0 ? sf.rowAt(sf.editIdx) : sf.shown, to = Math.max(0, k + d);
                if (to >= sf.shown) { sf.focusAdd(); return; }
                var target = sf.items[to].idx;
                if (sf.editIdx >= 0) {
                    var idx = sf.editIdx, t = lineEdit.text.trim();
                    sf.editIdx = -1;
                    if (t !== "" && t !== sf.editWas) col.call("noteEdit", idx, t);
                }
                sf.startEdit(target);
            }
            Component.onDestruction: if (col.noteField === addField || col.noteField === lineEdit || col.noteField === nameField) col.noteField = null

            function rowAt(idx) { for (var k = 0; k < sf.items.length; k++) if (sf.items[k].idx === idx) return k; return -1; }
            // caret: true = the caret at the end (a click on the line), else the whole line selected
            function startEdit(idx, caret) {
                sf.endNameEdit(false);
                var k = sf.rowAt(idx);
                if (k < 0) return;
                sf.editWas = String(col.call("noteEditText", idx));
                sf.editIdx = idx;
                lineEdit.text = sf.editWas;
                col.noteField = lineEdit;
                lineEdit.forceActiveFocus();
                if (caret === true) { lineEdit.deselect(); lineEdit.cursorPosition = lineEdit.text.length; }
                else lineEdit.selectAll();
            }
            // The free line only takes the pointer while it has the caret: until then a press on it belongs to
            // the card, so a drag that starts on it pulls the note off like a drag anywhere else.
            function caretWhere() {
                if (lineEdit.activeFocus && sf.editIdx >= 0) return "line:" + lineEdit.text + " @" + lineEdit.cursorPosition;
                if (addField.activeFocus) return "add";
                if (nameField.activeFocus) return "name";
                return "";
            }
            property bool addLive: false
            function focusAdd() {
                sf.addLive = true;
                col.noteField = addField;
                addField.forceActiveFocus();
            }
            // a still click at (x, y) of the face: on a line -> the caret in that line; anywhere else -> the free line
            function clickAt(x, y) {
                var k = Math.floor((y - sf.firstY) / sf.pitch);
                if (y >= sf.firstY && k >= 0 && k < sf.shown && x >= Theme.s6 && x <= sf.width - Theme.s6) {
                    if (sf.editIdx === sf.items[k].idx) return;
                    sf.startEdit(sf.items[k].idx, true);
                    return;
                }
                sf.focusAdd();
            }
            function endEdit(commit) {
                var idx = sf.editIdx;
                if (idx < 0) return;
                sf.editIdx = -1;
                if (col.noteField === lineEdit) col.noteField = addField;
                var t = lineEdit.text.trim();
                if (commit && t !== "" && t !== sf.editWas) col.call("noteEdit", idx, t);
                lineEdit.focus = false;
            }
            function startNameEdit(p) {
                sf.endEdit(false);
                sf.nameEdit = p;
                nameField.text = p >= 0 && p < sf.pages.length ? String(sf.pages[p].name) : "";
                col.noteField = nameField;
                nameField.forceActiveFocus();
                nameField.selectAll();
            }
            function endNameEdit(commit) {
                var p = sf.nameEdit;
                if (p === -2) return;
                sf.nameEdit = -2;
                if (col.noteField === nameField) col.noteField = addField;
                var t = nameField.text.trim();
                if (commit && t !== "") { if (p === -1) col.call("noteNew", t); else col.call("noteRename", p, t); }
                nameField.focus = false;
            }

            // the menus on a line and on a note's tab
            function lineMenu(r) {
                var e = [], pg = sf.pages, others = [];
                e.push({ label: qsTr("Edit"), icon: "pen", action: function () { sf.startEdit(r.idx); } });
                if (!r.head) {
                    e.push({ label: r.done ? qsTr("Mark not done") : qsTr("Mark done"), icon: "check", action: function () { col.call("noteToggle", r.idx); } });
                    e.push({ label: r.pin ? qsTr("Unpin") : qsTr("Pin to top"), icon: "star", action: function () { col.call("notePin", r.idx); } });
                    if (!r.done) e.push({ label: qsTr("Due day"), icon: "cal", items: [
                        { label: qsTr("Today"), action: function () { col.call("noteDueTo", r.idx, "today"); } },
                        { label: qsTr("Tomorrow"), action: function () { col.call("noteDueTo", r.idx, "tomorrow"); } },
                        { label: qsTr("In a week"), action: function () { col.call("noteDueTo", r.idx, "week"); } },
                        { label: qsTr("No due day"), action: function () { col.call("noteDueTo", r.idx, ""); } } ] });
                    e.push({ label: r.task ? qsTr("Make it a plain note") : qsTr("Make it a to-do"), icon: r.task ? "note" : "task",
                             action: function () { col.call("noteTask", r.idx, !r.task); } });
                    if (r.canUp) e.push({ label: qsTr("Move up"), icon: "up", action: function () { col.call("noteShift", r.idx, -1); } });
                    if (r.canDown) e.push({ label: qsTr("Move down"), icon: "down", action: function () { col.call("noteShift", r.idx, 1); } });
                    for (var p = 0; p < pg.length; p++) if (p !== sf.page) (function (q) {
                        others.push({ label: String(pg[q].name), action: function () { col.call("noteMoveTo", r.idx, q); } });
                    })(p);
                    if (others.length > 0) e.push({ label: qsTr("Move to note"), icon: "folder", items: others });
                }
                e.push({ separator: true });
                e.push({ label: r.head ? qsTr("Delete heading") : qsTr("Delete line"), icon: "trash", danger: true,
                         action: function () { col.call("noteRemove", r.idx); } });
                return e;
            }
            function tabMenu(p) {
                var e = [], n = sf.pages.length;
                e.push({ label: qsTr("Rename note"), icon: "pen", action: function () { sf.startNameEdit(p); } });
                e.push({ label: qsTr("New note"), icon: "plus", action: function () { sf.startNameEdit(-1); } });
                e.push({ label: qsTr("Put on the desktop"), icon: "share", action: function () { col.call("noteTearOff", p); } });
                if (p > 0) e.push({ label: qsTr("Move left"), icon: "prev", action: function () { col.call("noteMovePage", p, -1); } });
                if (p < n - 1) e.push({ label: qsTr("Move right"), icon: "next", action: function () { col.call("noteMovePage", p, 1); } });
                e.push({ separator: true });
                e.push({ label: n > 1 ? qsTr("Delete note") : qsTr("Clear note"), icon: "trash", danger: true,
                         action: function () { col.call("noteDelete", p); } });
                return e;
            }

            Label { renderType: Theme.textCrisp; id: titleLbl; title: true; visible: !col.framed; x: Theme.s6; y: Theme.s6; text: qsTr("Sticky") }
            // beside the label: how far along the boxes are
            T {
                id: doneT
                x: col.framed ? sf.width - col.headIn - implicitWidth : titleLbl.x + titleLbl.width + Theme.s4
                y: col.framed ? col.padTop : Theme.s6; lineHeight: Theme.lhLabel
                text: sf.prog.total > 0 ? qsTr("%1 of %2 done").arg(sf.prog.done).arg(sf.prog.total) : ""
                mono: true; font.pixelSize: Theme.tCaption; color: col.cT2
            }
            // right of the label: Undo after a delete, else "Clear 2 done" when there is something to clear, else when it last saved
            Link {
                visible: col.h("noteCanUndo", false)
                anchors { right: parent.right; rightMargin: Theme.s6 }
                y: Theme.s6; lineHeight: Theme.lhLabel
                text: qsTr("%1 · Undo").arg(col.h("noteUndoWhat", ""))
                onTapped: col.call("noteUndo")
            }
            Link {
                visible: !col.h("noteCanUndo", false) && col.h("noteDoneCount", 0) > 0
                anchors { right: parent.right; rightMargin: Theme.s6 }
                y: Theme.s6; lineHeight: Theme.lhLabel
                armed: col.stickyArmed === "clear"
                text: armed ? qsTr("Clear %1 done? Press again").arg(col.h("noteDoneCount", 0))
                            : qsTr("Clear %1 done").arg(col.h("noteDoneCount", 0))
                onTapped: col.stickyPress("clear", function () { col.call("noteClearDone"); })
                onPointerLeft: if (armed) col.stickyDisarm()
            }

            // ── the notes: one tab each, then "+" ─────────────────────────────────────────────────────
            Item {
                id: tabBar
                x: Theme.s6; y: sf.tabsY; width: sf.width - 2 * Theme.s6; height: sf.tabsH
                // the "+" stays put at the right; the tabs scroll beside it when there are many
                Flickable {
                    id: tabFlick
                    visible: sf.nameEdit === -2
                    anchors { left: parent.left; right: plusKey.left; rightMargin: Theme.s2; top: parent.top; bottom: parent.bottom }
                    clip: true
                    contentWidth: tabRow.width; contentHeight: height
                    flickableDirection: Flickable.HorizontalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: contentWidth > width
                    Behavior on contentX { NumberAnimation { duration: Theme.durBase; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.curveMove } }
                    function reveal(x0, w) {
                        if (x0 < tabFlick.contentX) tabFlick.contentX = Math.max(0, x0);
                        else if (x0 + w > tabFlick.contentX + tabFlick.width) tabFlick.contentX = Math.min(tabFlick.contentWidth - tabFlick.width, x0 + w - tabFlick.width + Theme.s4);
                    }
                    Row {
                        id: tabRow
                        spacing: Theme.s2
                        Repeater {
                            model: sf.pages
                            delegate: Item {
                                id: tb
                                required property var modelData
                                required property int index
                                readonly property bool on: tb.index === sf.page
                                visible: tb.modelData.desk !== true           // out on the desktop: not on the pad
                                readonly property real want: 12 + nameT.implicitWidth + (cnt.visible ? 6 + cnt.implicitWidth : 0) + 12
                                width: Math.min(132, Math.ceil(tb.want)); height: sf.tabsH
                                onOnChanged: if (tb.on) tabFlick.reveal(tb.x, tb.width)
                                Component.onCompleted: if (tb.on) tabFlick.reveal(tb.x, tb.width)
                                // ROSE (PORT.md 3.1): a note tab is a small plate, r 6; the open note is ON. The weight never changes.
                                BPool { anchors.fill: parent; kind: "none"; hover: (tb.on && !Theme.glassRich) || tbArea.containsMouse }
                                Rectangle { visible: col.bleed && tb.on; x: tb.width - 9; y: Math.round((tb.height - 5) / 2); width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.lmLive }      // the page shown: the deepest pool and a white point after its name
                                RimLight { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent; radius: Theme.rIn; small: true
                                    on: tb.on; hot: tbArea.containsMouse; pressed: tbArea.pressed }
                                transform: Translate { y: Theme.rose && tbArea.pressed ? 1 : 0 }
                                SmoothRect {
                                    visible: !Theme.rose
                                    anchors.fill: parent; radius: Theme.r1; antialiasing: true
                                    color: tb.on ? Theme.soften(Theme.accent, 0.32) : "transparent"
                                    border.width: 1
                                    border.color: tb.on ? Theme.uiSeam : Theme.soften(col.cT1, tbArea.containsMouse ? 0.22 : 0.10)
                                }
                                HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: tbArea.containsMouse && !tb.on; pressed: tbArea.pressed }
                                T {
                                    id: nameT
                                    x: 12; width: tb.width - 12 - (cnt.visible ? 6 + cnt.implicitWidth : 0) - 12
                                    height: tb.height
                                    text: String(tb.modelData.name); elide: Text.ElideRight
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Theme.rose ? Font.Medium : (tb.on ? Font.DemiBold : Font.Normal)
                                    color: Theme.rose ? (tb.on ? col.cT1w : tbArea.containsMouse ? col.cT1 : col.bSoft)
                                                      : (tb.on ? col.cT1 : col.bSoft)
                                    style: Theme.rose && tb.on ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk
                                    lineHeight: Theme.lhLabel
                                }
                                T {
                                    id: cnt
                                    visible: tb.modelData.open > 0
                                    anchors { right: parent.right; rightMargin: 12 }
                                    height: tb.height
                                    text: String(tb.modelData.open); mono: true
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.rose ? (tb.on ? col.cT1w : col.cT2) : (tb.on ? col.bSoft : col.cT2)
                                    lineHeight: Theme.lhLabel
                                }
                                MouseArea {
                                    id: tbArea
                                    anchors.fill: parent; hoverEnabled: true
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: tbArea.tearing ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    // PEEL IT OFF (owner 2026-12-01): drag a note's tab off the pad and let go over the
                                    // desktop; it becomes a sticky note there. The press stays ours (the stream and the
                                    // tab strip would otherwise take the drag as a scroll); a sideways drag that stays
                                    // on the strip still scrolls the tabs.
                                    preventStealing: true
                                    property real px: 0
                                    property real py: 0
                                    property real cx0: 0
                                    property bool moved: false
                                    property bool tearing: false
                                    function where(m) { return tbArea.mapToItem(col, m.x, m.y); }
                                    onPressed: function (m) {
                                        var w = tbArea.where(m);
                                        tbArea.px = w.x; tbArea.py = w.y; tbArea.cx0 = tabFlick.contentX;
                                        tbArea.moved = false; tbArea.tearing = false;
                                    }
                                    onPositionChanged: function (m) {
                                        if (!(m.buttons & Qt.LeftButton)) return;
                                        var w = tbArea.where(m), dx = w.x - tbArea.px, dy = w.y - tbArea.py;
                                        if (!tbArea.moved && Math.abs(dx) + Math.abs(dy) < Qt.styleHints.startDragDistance) return;
                                        tbArea.moved = true;
                                        if (!tbArea.tearing && Math.abs(dy) < 18 && w.x > 0) {      // still on the strip: scroll the tabs
                                            if (tabFlick.interactive)
                                                tabFlick.contentX = Math.max(0, Math.min(tabFlick.contentWidth - tabFlick.width, tbArea.cx0 - dx));
                                            return;
                                        }
                                        tbArea.tearing = true;
                                        col.call("noteTearMove", tb.index, w.x, w.y);
                                    }
                                    onReleased: function (m) {
                                        if (!tbArea.tearing) return;
                                        var w = tbArea.where(m);
                                        tbArea.tearing = false;
                                        col.call("noteTearDrop", tb.index, w.x, w.y);
                                    }
                                    onCanceled: { if (tbArea.tearing) { tbArea.tearing = false; col.call("ghostHide"); } }
                                    onClicked: function (m) {
                                        if (tbArea.moved) return;
                                        if (m.button === Qt.RightButton) col.call("openMenu", sf.tabMenu(tb.index), String(tb.modelData.name));
                                        else col.call("noteSelect", tb.index);
                                    }
                                    onDoubleClicked: function (m) { if (m.button === Qt.LeftButton) sf.startNameEdit(tb.index); }
                                }
                            }
                        }
                    }
                }
                IconKey {
                    id: plusKey
                    visible: sf.nameEdit === -2
                    anchors { right: tearKey.left; verticalCenter: parent.verticalCenter }
                    name: "plus"; glyph: 16; tip: qsTr("New note")
                    onTapped: sf.startNameEdit(-1)
                }
                // the note on show goes onto the desktop (the same as dragging its tab off the pad)
                IconKey {
                    id: tearKey
                    visible: sf.nameEdit === -2
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    name: "share"; glyph: 16; tip: qsTr("Put on the desktop")
                    onTapped: col.call("noteTearOff", sf.page)
                }
                // typing a note's name takes the strip's place
                Rectangle {
                    visible: sf.nameEdit !== -2
                    anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; color: Theme.rose ? Theme.wellTop : Theme.soften(Theme.void_, 0.92)
                    border.width: 1; border.color: Theme.rose ? col.cLit : Theme.uiSeam
                    TextInput {
                        id: nameField
                        anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                        verticalAlignment: TextInput.AlignVCenter
                        color: col.cT1; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                        renderType: Theme.textCrisp; selectByMouse: true; maximumLength: 24
                        selectionColor: col.selColor
                        onAccepted: sf.endNameEdit(true)
                        Keys.onEscapePressed: sf.endNameEdit(false)
                        Keys.onPressed: function (ev) { sf.saveKey(ev); }
                        onActiveFocusChanged: if (!activeFocus && sf.nameEdit !== -2) sf.endNameEdit(false)
                        T {
                            visible: nameField.text.length === 0
                            anchors.fill: parent
                            text: qsTr("Name this note, then Enter"); color: col.cT2
                            font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel
                        }
                    }
                }
            }
            // progress of the boxes in this note
            Groove {
                x: Theme.s6; y: sf.barY; width: sf.width - 2 * Theme.s6; height: 6; heat: false
                value: sf.prog.total > 0 ? sf.prog.done / sf.prog.total : 0
                opacity: sf.prog.total > 0 ? 1 : 0.45
            }

            // the ruling
            Repeater {
                model: sf.rows
                delegate: Rectangle {
                    required property int index
                    x: Theme.s6; y: sf.firstY + index * sf.pitch + Theme.s9 - Theme.hair
                    width: sf.width - 2 * Theme.s6; height: Theme.hair
                    color: Theme.rose ? col.cRule : Theme.soften(col.cT1, 0.10)
                }
            }
            // the lines, one per row, sitting on it
            Repeater {
                id: noteRep
                model: sf.items.slice(0, sf.shown)
                delegate: Item {
                    id: nr
                    required property var modelData
                    required property int index
                    readonly property bool head: nr.modelData.head === true
                    // theme-master-1211 (shell.log, 12-10 8:33 AM: "Binding loop detected for property hot"): `hot` was BOUND to
                    // the hover handler, and its own change handler (and the bindings on it: the row's keys show, the text
                    // narrows, a tooltip opens) can move what is under the pointer, which re-enters that binding while it is
                    // still being written. It is now a plain value SET from the handler's signal, and the disarm that used
                    // to run inside the change is deferred to the end of the event, so nothing re-enters.
                    property bool hot: false
                    readonly property bool armed: col.stickyArmed === col.lineKey(nr.modelData)
                    readonly property bool editing: sf.editIdx === nr.modelData.idx
                    onHotChanged: if (!nr.hot && nr.armed) { var k = col.stickyArmed; Qt.callLater(function () { if (col.stickyArmed === k) col.stickyDisarm(); }); }   // the pointer left the line
                    x: Theme.s6; y: sf.firstY + index * sf.pitch
                    z: nr.hot ? 1 : 0             // its tooltips over the line below
                    width: sf.width - 2 * Theme.s6; height: Theme.s9
                    HoverHandler { id: nrHov; onHoveredChanged: nr.hot = nrHov.hovered }
                    // right-click anywhere on the line: its menu. Left clicks fall through to the card.
                    MouseArea {
                        anchors.fill: parent; acceptedButtons: Qt.RightButton
                        onClicked: col.call("openMenu", sf.lineMenu(nr.modelData), nr.head ? qsTr("Heading") : qsTr("Line"))
                    }
                    // (No tap handler here any more: it took the left press, so a press on a line never reached the
                    // card: a click on a line did nothing and a drag from a line scrolled the stream instead.
                    // The card now gets both: a still click puts the caret in the line (clickAt), a drag
                    // pulls the note off. Found with the real pointer in the test fence, 2026-12-01.)
                    // the box (a thing to do); a plain note gets a quiet dot; a heading neither
                    SmoothRect {
                        id: box
                        visible: !nr.head && nr.modelData.task === true
                        x: 0; y: Theme.s9 - 4 - 16
                        width: 16; height: 16; radius: Theme.s2; antialiasing: true
                        color: Theme.rose ? "transparent" : nr.modelData.done ? Theme.soften(Theme.accent, 0.55) : (boxArea.containsMouse ? Theme.soften(col.cT1, 0.10) : "transparent")
                        border.width: Theme.rose ? 0 : Theme.hair
                        border.color: nr.modelData.done ? Theme.uiSeam : Theme.soften(col.cT1, boxArea.containsMouse ? 0.60 : 0.35)
                        // ROSE (PORT.md 3.2): a carved box, r 4, its rim at .66 (full on hover); ticked = the light rises, with a
                        // magenta glow under it and a white tick
                        // Midnight Ink: a matte well box; ticked = an ice-lit jewel with a soft glow and an ice tick
                        Rectangle { visible: col.bleed && nr.modelData.done === true; anchors.fill: parent; radius: 5; antialiasing: true; color: Theme.mbW }      // done: solid white, the tick black
                        MatteWell { mx: col.mx; visible: Theme.rose && !col.bleed && nr.modelData.done !== true; anchors.fill: parent; radius: 5; grain: false
                            ringed: boxArea.containsMouse || nr.hot }
                        // THEME MASTER: an empty box needs a visible edge on the three blacks (check 12-11: black-on-black
                        // squares were near invisible) - a fine warm-grey rim, brighter on hover/hot
                        Rectangle { visible: col.mx && nr.modelData.done !== true; anchors.fill: parent; radius: 5; antialiasing: true
                            color: "transparent"; border.width: 1
                            border.color: col.bleed ? (boxArea.containsMouse || nr.hot ? Theme.mbW : Theme.mbT2) : Theme.mxA(col.bT2, boxArea.containsMouse || nr.hot ? 0.80 : 0.45) }
                        // BLACK VALUES: ticked = the kit's ON - the Raised black with the lit cream rim and the tick; no grey jewel
                        MatteWell { mx: col.mx; visible: col.bv && !col.bleed && nr.modelData.done === true; anchors.fill: parent; radius: 5; grain: false; role: "raised"; edgeGain: Theme.tbEdgeUnderCrystal }
                        LitRim { mx: col.mx; visible: col.bv && !col.bleed && nr.modelData.done === true; anchors.fill: parent; radius: 5; on: true; hot: boxArea.containsMouse }
                        Rectangle { visible: Theme.rose && !col.bv && nr.modelData.done === true; anchors.fill: parent; radius: 5; antialiasing: true
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(col.cIceDim.r, col.cIceDim.g, col.cIceDim.b, 0.55) }
                                GradientStop { position: 1; color: Qt.rgba(Theme.iceDeep.r, Theme.iceDeep.g, Theme.iceDeep.b, 0.85) } }
                            border.width: 1; border.color: Qt.rgba(col.cIce.r, col.cIce.g, col.cIce.b, 0.55) }
                        transform: Translate { y: Theme.rose && boxArea.pressed ? 1 : 0 }
                        NyxIcon { visible: nr.modelData.done === true; anchors.centerIn: parent; name: "check"; size: 12; color: col.bleed ? Theme.mbK0 : Theme.rose ? col.cT1i : col.cT1 }
                        MouseArea { id: boxArea; anchors.fill: parent; anchors.margins: -Theme.s2; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor
                            onClicked: col.call("noteToggle", nr.modelData.idx) }
                        KitTip { mx: Theme.mx; hovered: boxArea.containsMouse; text: nr.modelData.done ? qsTr("Mark not done") : qsTr("Mark done") }
                    }
                    Rectangle { visible: !nr.head && nr.modelData.task !== true; x: 6; y: Theme.s9 - 4 - 10; width: 4; height: 4; radius: 2; color: col.cT2 }
                    T {
                        visible: !nr.head && !nr.editing
                        x: 16 + Theme.s4
                        y: Theme.s9 - 4 - height
                        width: nr.width - x - (nr.hot ? acts.width + Theme.s2 : tail.width + (tail.width > 0 ? Theme.s2 : 0))
                        text: nr.armed ? qsTr("Delete this line? Press x again") : nr.modelData.text
                        color: nr.armed ? col.cDanger : (nr.modelData.done ? col.cT2 : col.cT1)
                        font.strikeout: nr.modelData.done === true && !nr.armed && !Theme.rose
                        elide: Text.ElideRight
                        // ROSE: the strike drawn at .6 of the quiet line colour, so a ticked line reads done but quiet
                        Rectangle { visible: Theme.rose && nr.modelData.done === true && !nr.armed
                            x: 0; y: Math.round(parent.height / 2); width: Math.min(parent.width, Math.ceil(parent.implicitWidth)); height: 1
                            color: Theme.soften(col.cScale, 0.6) }
                    }
                    // a heading: the section label, and its own boxes counted
                    Label {
                        renderType: Theme.textCrisp
                        visible: nr.head && !nr.editing
                        x: 0; y: Theme.s9 - 4 - height
                        width: nr.width - (nr.hot ? acts.width + Theme.s2 : cntH.width + Theme.s2)
                        textFormat: Text.PlainText
                        text: nr.armed ? qsTr("Delete this heading? Press x again") : nr.modelData.text
                        color: nr.armed ? col.cDanger : col.bSoft
                        font.pixelSize: Theme.tLabel; elide: Text.ElideRight
                    }
                    T {
                        id: cntH
                        visible: nr.head && !nr.hot && nr.modelData.secTotal > 0
                        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                        text: nr.modelData.secDone + "/" + nr.modelData.secTotal; mono: true
                        font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel
                        color: nr.modelData.secDone === nr.modelData.secTotal ? col.hot : col.bSoft
                    }
                    // the due day and the pin, at the right end
                    Row {
                        id: tail
                        visible: !nr.hot && !nr.head && !nr.editing
                        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 4 }
                        spacing: Theme.s2
                        T { visible: nr.modelData.due !== "" && !nr.modelData.done; text: nr.modelData.due; mono: true
                            font.pixelSize: Theme.tLabel; lineHeight: Theme.rose ? 18 : Theme.lhLabel
                            leftPadding: Theme.rose ? Theme.s3 : 0; rightPadding: Theme.rose ? Theme.s3 : 0
                            color: nr.modelData.dueHot ? col.warm : col.bSoft
                            // ROSE: the due day is a small carved pill
                            Rectangle { visible: Theme.rose; z: -1; x: 0; y: 0; width: Math.ceil(parent.width); height: Math.ceil(parent.height); radius: height / 2
                                color: Theme.soften(col.cInk, 0.5); border.width: 1; border.color: Theme.soften(col.cLav, 0.18) } }
                        NyxIcon { visible: nr.modelData.pin === true; name: "star"; size: 16; color: col.warm }
                    }
                    // pointing at a row shows what you can do to it: set the day, pin, remove
                    Row {
                        id: acts
                        visible: nr.hot
                        anchors { right: parent.right; bottom: parent.bottom; bottomMargin: 0 }
                        spacing: 0
                        IconKey { visible: !nr.head && !nr.modelData.done; name: "cal"; tip: qsTr("Due day"); on: nr.modelData.due !== ""; onTapped: col.call("noteDue", nr.modelData.idx) }
                        IconKey { visible: !nr.head; name: "star"; tip: nr.modelData.pin === true ? qsTr("Unpin") : qsTr("Pin"); on: nr.modelData.pin === true; onTapped: col.call("notePin", nr.modelData.idx) }
                        IconKey { name: "x"; tip: nr.armed ? qsTr("Press again to remove") : qsTr("Remove"); on: nr.armed; onColor: col.cDanger
                            onTapped: col.stickyPress(col.lineKey(nr.modelData), function () { col.call("noteRemove", nr.modelData.idx); }) }
                    }
                }
            }
            // the line being edited, over its row (one field for the whole note, outside the rows, so
            // the minute tick that refreshes them cannot take the caret away)
            TextInput {
                id: lineEdit
                visible: sf.editIdx >= 0 && sf.rowAt(sf.editIdx) >= 0
                readonly property int k: sf.rowAt(sf.editIdx)
                readonly property bool head: k >= 0 && sf.items[k].head === true
                x: Theme.s6 + (lineEdit.head ? 0 : 16 + Theme.s4)
                y: sf.firstY + Math.max(0, lineEdit.k) * sf.pitch + Theme.s9 - 4 - height
                width: sf.width - x - Theme.s6
                height: Math.round(Theme.tBody * 1.4)
                verticalAlignment: TextInput.AlignVCenter
                color: col.cT1; font.family: Theme.fUi; font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp; selectByMouse: true
                selectionColor: col.selColor
                onAccepted: sf.focusAdd()                                              // Enter: kept, on to the free line
                Keys.onEscapePressed: sf.endEdit(false)
                Keys.onTabPressed: function (ev) { sf.stepLine(1); ev.accepted = true; }
                Keys.onBacktabPressed: function (ev) { sf.stepLine(-1); ev.accepted = true; }
                Keys.onDownPressed: function (ev) { sf.stepLine(1); ev.accepted = true; }
                Keys.onUpPressed: function (ev) { sf.stepLine(-1); ev.accepted = true; }
                Keys.onPressed: function (ev) { sf.saveKey(ev); }
                onActiveFocusChanged: if (!activeFocus && sf.editIdx >= 0) sf.endEdit(true)
            }
            // the rest of a long note
            Link {
                visible: sf.items.length > sf.maxRows
                x: Theme.s6 + 16 + Theme.s4
                y: sf.firstY + sf.shown * sf.pitch + Theme.s9 - 4 - height
                lineHeight: Math.round(Theme.tBody * 1.4)
                text: sf.expanded ? qsTr("Show fewer") : qsTr("Show %1 more").arg(sf.hidden)
                onTapped: sf.expanded = !sf.expanded
            }
            // the foot: is what is on the card in the file, and the button that makes it so
            Rectangle {
                x: Theme.s6; y: sf.height - sf.footH - Theme.s2 + 9
                width: 6; height: 6; radius: 3
                color: sf.dirty ? col.cLit : col.cOk
            }
            T {
                x: Theme.s6 + 6 + Theme.s3; y: sf.height - sf.footH - Theme.s2
                lineHeight: 24
                text: sf.dirty ? qsTr("Not saved yet")
                      : (col.h("noteSavedAt", "") !== "" ? qsTr("Saved %1").arg(col.h("noteSavedAt", "")) : qsTr("Saved"))
                color: sf.dirty ? col.cLit : col.cT2; font.pixelSize: Theme.tCaption
            }
            Link {
                anchors { right: parent.right; rightMargin: Theme.s6 }
                y: sf.height - sf.footH - Theme.s2; lineHeight: 24
                text: qsTr("Save")
                font.weight: sf.dirty ? Font.DemiBold : Font.Normal
                onTapped: sf.save()
            }
            // BLACK FROM THE GLASS: keyboard focus is a 1.5 px white ring, 3 px off the thing that has it
            // T-0187: the one outline
            FocusRing { active: col.bleed && addField.activeFocus; x: addField.x - 8; y: addField.y - 4.5; width: addField.width + 16; height: addField.height + 9; radius: 8 }
            FocusRing { active: col.bleed && lineEdit.activeFocus; x: lineEdit.x - 8; y: lineEdit.y - 4.5; width: lineEdit.width + 16; height: lineEdit.height + 9; radius: 8 }
            // the next free line: click and write; Enter hands the text to the host
            TextInput {
                id: addField
                x: Theme.s6
                y: sf.firstY + sf.addSlot * sf.pitch + Theme.s9 - 4 - height
                width: sf.width - 2 * Theme.s6
                height: Math.round(Theme.tBody * 1.4)
                verticalAlignment: TextInput.AlignVCenter
                color: col.cT1
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                renderType: Theme.textCrisp
                selectByMouse: true
                activeFocusOnPress: true
                enabled: sf.addLive                // (see addLive: a press here is the card's until the line has the caret)
                clip: addField.text.length > 0     // the dropped placeholder must not be cut off
                selectionColor: col.selColor
                onAccepted: { var t = addField.text.trim(); if (t !== "") col.call("noteAdd", t); addField.text = ""; }
                Keys.onEscapePressed: { addField.text = ""; addField.focus = false; }
                Keys.onTabPressed: function (ev) { ev.accepted = true; }                 // the free line is the last stop
                Keys.onBacktabPressed: function (ev) { sf.stepLine(-1); ev.accepted = true; }
                Keys.onUpPressed: function (ev) { sf.stepLine(-1); ev.accepted = true; }
                Keys.onPressed: function (ev) { sf.saveKey(ev); }
                // the caret leaves with words still in the line: they are kept as a line, never dropped
                // (Escape is the way to throw them away)
                onActiveFocusChanged: if (!activeFocus) { sf.commitDraft(); sf.addLive = false; }
                HoverHandler { cursorShape: Qt.IBeamCursor }
                T {
                    // On an EMPTY note the approved render sets "Click to write a note" 12 px lower,
                    // across the first rule (FxWidgetColumn.qml:86, y 62). Reproduced as approved;
                    // once there is a line, or the caret is in the line, the words sit on the line.
                    readonly property int drop: (!addField.activeFocus && sf.items.length === 0) ? 12 : 0
                    x: 0; y: drop; width: parent.width; height: parent.height
                    visible: addField.text.length === 0
                    text: addField.activeFocus ? qsTr("Type, Enter.  @fri a day,  ! pins,  # heading,  - note")
                                               : (sf.items.length === 0 ? qsTr("Click to write a note") : qsTr("Add a line"))
                    color: col.cT2
                    font.pixelSize: addField.activeFocus ? Theme.tCaption : Theme.tBody
                    elide: Text.ElideRight
                }
            }
        }
    }

    // ---- CALENDAR (mockup 348 x 399, the month) + the day's schedule, what is coming up, the categories ----
    // The month grid is the approved one. Under it (suxyn-widget-calendar): the picked day's schedule (today's, until a
    // day is tapped), what is coming up, and the categories in use. All of it is `calAgenda`, which the host builds from
    // CalendarApp's own events; a host without it (an older one) gets the month alone, as before.
    Component {
        id: calendarFace
        Item {
            id: cf
            readonly property int sz: col.sz("calendar")
            readonly property int minH: cf.sz === 0 ? 0 : 320   // the mockup's 399 floor is taller than the compressed month
            readonly property int year: col.h("calYear", 2026)
            readonly property int month: col.h("calMonth", 0)
            readonly property int offset: new Date(cf.year, cf.month, 1).getDay()   // Sunday-first, as approved
            readonly property int days: new Date(cf.year, cf.month + 1, 0).getDate()
            readonly property int cells: Math.ceil((cf.offset + cf.days) / 7) * 7
            readonly property var marks: col.h("calMarks", ({}))
            readonly property var ag: col.h("calAgenda", null)
            readonly property var dots: cf.ag ? cf.ag.dots : ({})
            // D6: two of what is coming up, the rest on the section's own link. `upHidden` counts both the
            // rows held back here and the ones beyond what the host loaded, so the count is never a lie.
            property bool upAll: cf.sz === 2
            readonly property var upList: !cf.ag ? [] : (cf.upAll ? cf.ag.up : cf.ag.up.slice(0, 2))
            readonly property int upHidden: !cf.ag ? 0 : Math.max(0, cf.ag.up.length - cf.upList.length) + cf.ag.upMore
                        function dayItem(d) { return dayRep.itemAt(d - 1 + cf.offset); }
            // a category is a colour from the Calendar's own tokens; the three non-events wear the colours the grid's marks do
            function rowColor(r) {
                // THEME MASTER: one light. What is due or urgent is ember, an event is the light, a note is quiet.
                if (col.mx) return r.kind === "note" ? (r.hk === "dst" ? col.bL2 : col.bT2)
                                 : (r.kind === "due" || r.cat === "Urgent") ? col.bEmber : col.bL;
                // ROSE (PORT.md 3.5): a holiday is quiet, a note due is rose
                if (r.kind === "note") return r.hk === "dst" ? col.cWarn : (r.hk === "federal" || r.hk === "season") ? (Theme.rose ? col.cT2 : (Theme.mxBleed ? Theme.mbW : Theme.teal)) : col.cT2;
                if (r.kind === "due") return Theme.rose ? col.cPink : (Theme.mxBleed ? Theme.mbW : Theme.gold);
                if (r.cat === "Reminder") return col.hot;
                return col.catC(r.cat);
            }
            // BLACK FROM THE GLASS (the owner 12-11: the agenda "evenly set, not pushed all to one side"): every row spans the card -
            // when at the left edge, the title, and a reading at the right edge. These make the reading a row has none of.
            readonly property string focusDayName: !cf.ag ? "" : Qt.formatDate(new Date((cf.ag.focusIso ? cf.ag.focusIso : cf.ag.todayIso ? cf.ag.todayIso : "2000-01-01") + "T00:00:00"), "dddd")
            function dayRead(r) {       // a row of the day shown: how far off it is, else what it is to the day
                if (r.rel) return r.rel;
                if (r.allDay) return cf.focusDayName;
                return r.done ? qsTr("Done") : r.state === "past" ? qsTr("Earlier") : (r.end ? r.end : "");
            }
            function upRead(r) {        // a row of what is coming: its time, else how many days off (tomorrow: the weekday)
                if (!r.allDay) return r.start;
                if (r.kind === "event" && !col.bleed) return qsTr("All day");
                if (!col.bleed) return "";
                if (!r.iso || !cf.ag || !cf.ag.todayIso) return r.rel ? r.rel : (r.kind === "event" ? qsTr("All day") : "");
                var d = new Date(r.iso + "T00:00:00"), n = Math.round((d.getTime() - new Date(cf.ag.todayIso + "T00:00:00").getTime()) / 86400000);
                return n <= 1 ? Qt.formatDate(d, "dddd") : qsTr("in %1 days").arg(n);
            }
            function subText(r) {
                var s = r.kind === "note" ? (r.where !== "" ? r.where : qsTr("Day of note"))
                      : r.kind === "due" ? qsTr("Note due")
                      : r.cat === "Reminder" ? qsTr("Reminder") : r.cat;
                if (r.kind === "event" && r.where !== "") s += " · " + r.where;
                if (r.repeat) s += " · " + qsTr("repeats");
                return s;
            }
            readonly property string headName: qsTr("Calendar")
            readonly property real headR: backLink.visible ? backLink.width : 0
            implicitHeight: calCol.implicitHeight + col.padTop + col.padCard
            Column {
                id: calCol
                x: col.padCard; y: col.padTop
                width: parent.width - 2 * col.padCard
                spacing: Theme.s3   // D2: the calendar is the other long card
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; id: calLbl; title: true; visible: !col.framed; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Calendar") }
                    Link { id: backLink; anchors { right: parent.right; rightMargin: col.framed ? col.headIn - col.padCard : 0 } anchors.verticalCenter: parent.verticalCenter
                        visible: col.h("calSelDay", -1) > 0; text: qsTr("Back to today"); onTapped: col.call("calBackToToday") }
                }
                Item { visible: col.framed; width: 1; height: 1 }          // a breath under the line (with the column's own spacing)
                Item {
                    width: parent.width; height: 22
                    T { id: calTtl; anchors.verticalCenter: parent.verticalCenter; text: col.h("calTitle", "")
                        font.pixelSize: Theme.tTitle; lineHeight: 22 }
                    T { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        visible: !!cf.ag && cf.ag.focusIsToday; font.pixelSize: Theme.tCaption; color: col.bSoft
                        text: !cf.ag ? "" : cf.ag.dayN === 0 ? qsTr("Nothing today")
                            : cf.ag.left > 0 ? qsTr("%1 today · %2 left").arg(cf.ag.dayN).arg(cf.ag.left) : qsTr("%1 today · all done").arg(cf.ag.dayN) }
                }
                Grid {
                    id: grid
                    columns: 7
                    // CENTRED (owner): seven whole-pixel columns never fill the card exactly, and the
                    // remainder used to be dead space on the right. It is split between the two sides now.
                    x: col.mid(calCol.width, width)
                    readonly property int cw: Math.floor(calCol.width / 7)
                    width: 7 * cw
                    Repeater {
                        model: [qsTr("S"), qsTr("M"), qsTr("T"), qsTr("W"), qsTr("T"), qsTr("F"), qsTr("S")]
                        delegate: Item {
                            required property var modelData
                            width: grid.cw; height: Theme.lhLabel
                            T { x: col.mid(parent.width, width); y: col.mid(parent.height, height)
                                text: modelData; color: col.cT2; font.pixelSize: Theme.tCaption }
                        }
                    }
                    Repeater {
                        id: dayRep
                        model: cf.cells
                        delegate: Item {
                            id: cell
                            required property int index
                            readonly property int d: index - cf.offset + 1
                            readonly property bool inMonth: d >= 1 && d <= cf.days
                            readonly property bool today: inMonth && d === col.h("calToday", -1)
                            readonly property bool sel: inMonth && !today && d === col.h("calSelDay", -1)
                            readonly property var mk: inMonth ? (cf.marks[String(d)] || null) : null
                            readonly property var cd: inMonth ? (cf.dots[String(d)] || []) : []
                            width: grid.cw; height: Theme.rose ? 30 : 26
                            // ROSE (PORT.md 3.5): this week lies in a well (34 high) so the eye lands on the row first; drawn by the
                            // week's first cell, under the rest of the row
                            RoseWell { mx: Theme.mx; visible: false && Theme.rose && cell.index % 7 === 0 && col.h("calToday", -1) > 0   // 12-09 the owner: no week bar
                                           && Math.floor((cf.offset + col.h("calToday", -1) - 1) / 7) === Math.floor(cell.index / 7)
                                x: 0; y: -2; z: -1; width: 7 * grid.cw; height: 34 }
                            // today: a 24 px round plate, ON. Hover: the rim at .7 on a lavender .06 disc; picked: the rim on .08.
                            // BLACK FROM THE GLASS: under the pointer a day is the deep black pool; a picked day is that pool and a white
                            // point at its shoulder; today is the one solid white disc (its numeral black)
                            BPool { on: cell.inMonth && !cell.today; x: col.mid(parent.width, 24); y: 2; width: 24; height: 24; radius: 12; kind: "none"; hover: (cell.sel && !Theme.glassRich) || dayArea.containsMouse }
                            Rectangle { visible: col.bleed && cell.sel && !cell.today; x: col.mid(parent.width, 24) + 21; y: 1; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.lmLive }
                            Rectangle { visible: col.bleed && cell.today; x: col.mid(parent.width, 24); y: 2; width: 24; height: 24; radius: 12; antialiasing: true; color: Theme.lmLive }
                            Rectangle { visible: Theme.rose && !col.bleed && !cell.today && (cell.sel || (cell.inMonth && dayArea.containsMouse))
                                x: col.mid(parent.width, 24); y: 2; width: 24; height: 24; radius: 12
                                // 12-11 (the kit): no grey wash - under the pointer a day is the Raised black with a brighter hairline;
                                // a picked day is the Raised black with the lit cream rim
                                color: Theme.threeBlacks ? col.kRaisedTop : cell.sel ? Theme.selWash : Theme.soften(col.cT1, 0.06)
                                border.width: Theme.threeBlacks || cell.sel ? 1 : 0; border.color: Theme.threeBlacks ? (cell.sel ? col.kOnFlat : col.kEdgeHot) : Theme.selRing
                                LitRim { mx: col.mx; visible: Theme.threeBlacks && Theme.litRims && cell.sel && !col.bleed; anchors.fill: parent; radius: 12; on: true; gain: 0.8 } }
                            // today (Midnight Ink): the jewel ring - an ice disc, a 1 px ice ring at .70, a lit top line, a soft glow
                            Rectangle { visible: Theme.rose && cell.today && !col.bleed
                                x: col.mid(parent.width, 24) - 3; y: -1; width: 30; height: 30; radius: 15; color: "transparent"
                                border.width: 3; border.color: Qt.rgba(col.cLit.r, col.cLit.g, col.cLit.b, 0.10) }
                            // 12-09: today is a JEWEL - a dark disc lit from its floor in copper, champagne ring, pearl sheen
                            Rectangle { visible: Theme.rose && cell.today && !col.bleed
                                x: col.mid(parent.width, 24); y: 2; width: 24; height: 24; radius: 12; antialiasing: true
                                gradient: Gradient {
                                    GradientStop { position: 0; color: col.kOnTop }
                                    GradientStop { position: 0.50; color: col.kOnBot }
                                    // 12-11 (the kit): on the three blacks today is the Raised black disc under the lit cream rim - no
                                    // light from its floor (that ramp rendered grey), no flat ring
                                    GradientStop { position: 1; color: Theme.threeBlacks ? col.kOnBot : Qt.tint(col.kOnBot, Qt.rgba(col.cLit.r, col.cLit.g, col.cLit.b, 0.55)) } }
                                border.width: 1; border.color: Theme.threeBlacks && Theme.litRims ? "transparent" : Qt.rgba(col.cIce.r, col.cIce.g, col.cIce.b, 0.78)
                                Rectangle { visible: !(Theme.threeBlacks && Theme.litRims); x: 6; y: 1; width: parent.width - 12; height: 1; color: Qt.rgba(1, 0.98, 0.95, 0.42) }
                                LitRim { mx: col.mx; visible: Theme.threeBlacks && Theme.litRims; anchors.fill: parent; radius: 12; on: true } }
                            RimLight { mx: col.mx; visible: false && Theme.rose && cell.inMonth && (cell.today || cell.sel || dayArea.containsMouse)
                                x: col.mid(parent.width, 24); y: 2; width: 24; height: 24; radius: 12; small: true
                                on: cell.today; still: true; body: cell.today; spill: cell.today ? 0.8 : 0
                                rimRest: cell.today || cell.sel ? 1 : 0.7
                                transform: Translate { y: dayArea.pressed ? 1 : 0 } }
                            SmoothRect {
                                visible: !Theme.rose && (cell.today || cell.sel || (cell.inMonth && dayArea.containsMouse))
                                anchors.centerIn: parent; width: 24; height: 24; radius: Theme.r2; antialiasing: true
                                color: cell.today ? Theme.soften(Theme.accent, 0.55)
                                     : Theme.soften(col.cT1, dayArea.pressed ? 0.14 : (cell.sel ? 0.08 : 0.06))
                                border.width: cell.today || cell.sel ? Theme.hair : 0
                                border.color: cell.today ? Theme.uiSeam : Theme.soften(Theme.accent, Theme.aStrong)
                            }
                            T { visible: !Theme.rose && cell.inMonth; anchors.centerIn: parent; text: cell.d; mono: true
                                font.pixelSize: Theme.tBody; font.weight: cell.today ? Font.DemiBold : Font.Normal }
                            T { visible: Theme.rose && cell.inMonth; x: col.mid(parent.width, width); y: 2 + col.mid(24, height) + (dayArea.pressed ? 1 : 0)
                                text: cell.d; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tBody; lineHeight: 18
                                font.weight: cell.today ? Font.DemiBold : Font.Normal
                                color: col.bleed && cell.today ? Theme.lmInk : cell.today || cell.sel || dayArea.containsMouse ? col.cT1w : col.cT1
                                style: cell.today ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk }
                            // ROSE: the marks are 4 x 2 dashes 27 px down: an event its category's colour (up to three, as before), a note due rose, a
                            // reminder white, a holiday / season / observance quiet, a clock change gold
                            Row {
                                visible: Theme.rose && (cell.mk !== null || cell.cd.length > 0)
                                x: col.mid(parent.width, width); y: 27
                                spacing: Theme.s1
                                Repeater {
                                    model: cell.cd
                                    delegate: Rectangle { required property var modelData; width: 4; height: 2; radius: 1; color: col.catC(modelData) }
                                }
                                Rectangle { visible: !!cell.mk && cell.mk.rem > 0; width: 4; height: 2; radius: 1; color: col.cT1 }
                                Rectangle { visible: !!cell.mk && (cell.mk.hol === true || cell.mk.obs === true); width: 4; height: 2; radius: 1; color: col.cT2 }
                                Rectangle { visible: !!cell.mk && cell.mk.dst === true; width: 4; height: 2; radius: 1; color: col.cIceDim }
                                Rectangle { visible: !!cell.mk && cell.mk.note > 0; width: 4; height: 2; radius: 1; color: col.cIce }
                            }
                            // the day marks: an event's category colour (up to three), reminder, holiday or season, clock change,
                            // observance, a note due
                            Row {
                                visible: !Theme.rose && (cell.mk !== null || cell.cd.length > 0)
                                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Theme.s1 }
                                spacing: Theme.s1
                                Repeater {
                                    model: cell.cd
                                    delegate: Rectangle { required property var modelData; width: 4; height: 4; radius: 2; color: col.catC(modelData) }
                                }
                                Rectangle { visible: !!cell.mk && cell.mk.rem > 0; width: 4; height: 4; radius: 2; color: col.cT1 }
                                Rectangle { visible: !!cell.mk && cell.mk.hol === true; width: 4; height: 4; radius: 2; color: (Theme.mxBleed ? Theme.mbW : Theme.teal) }
                                Rectangle { visible: !!cell.mk && cell.mk.dst === true; width: 4; height: 4; radius: 2; color: col.cWarn }
                                Rectangle { visible: !!cell.mk && cell.mk.obs === true; width: 4; height: 4; radius: 2; color: col.cT2 }
                                Rectangle { visible: !!cell.mk && cell.mk.note > 0; width: 4; height: 4; color: (Theme.mxBleed ? Theme.mbW : Theme.gold) }
                            }
                            MouseArea {
                                id: dayArea
                                anchors.fill: parent
                                enabled: cell.inMonth
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor
                                onClicked: col.call("calDayTapped", cf.year, cf.month, cell.d)
                            }
                        }
                    }
                }
                // a host without the agenda: what the day you picked (or today) is, as before
                T { visible: !cf.ag && text !== ""; width: parent.width; text: col.h("calFocusLine", ""); color: col.bSoft
                    font.pixelSize: Theme.tCaption; elide: Text.ElideRight }

                // ── the picked day's schedule (today's until a day is tapped) ──
                Column {
                    visible: cf.sz > 0 && !!cf.ag
                    width: parent.width
                    spacing: Theme.s2
                    Rectangle { width: parent.width; height: Theme.hair; color: Theme.rose ? "transparent" : Theme.soften(col.cT1, 0.08); RoseRule {} }
                    Item {
                        width: parent.width; height: Theme.lhLabel
                        Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter
                            text: !cf.ag ? "" : cf.ag.focusIsToday ? qsTr("Today") : Qt.formatDate(new Date(cf.ag.focusIso + "T00:00:00"), "ddd d MMM") }
                    }
                    // D3: "Next ·" and the over-cap count were two lines of their own; they share one now
                    Item {
                        visible: !!cf.ag && (!!cf.ag.next || cf.ag.dayMore > 0 || cf.ag.dayEarlier > 0)
                        width: parent.width; height: Theme.lhLabel
                        T { anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            width: Math.min(Math.ceil(implicitWidth), parent.width - (calMore.text !== "" ? calMore.width + Theme.s4 : 0))
                            elide: Text.ElideRight; lineHeight: Theme.lhLabel
                            font.pixelSize: Theme.tCaption; color: col.warm
                            text: (cf.ag && cf.ag.next) ? qsTr("Next · %1 · %2").arg(cf.ag.next.title).arg(cf.ag.next.rel) : "" }
                        T { id: calMore; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            font.pixelSize: Theme.tCaption; color: col.cT2; lineHeight: Theme.lhLabel
                            text: !cf.ag ? "" : (cf.ag.dayMore > 0 ? qsTr("+%1 more").arg(cf.ag.dayMore) : "")
                                  + (cf.ag.dayMore > 0 && cf.ag.dayEarlier > 0 ? " · " : "")
                                  + (cf.ag.dayEarlier > 0 ? qsTr("%1 earlier").arg(cf.ag.dayEarlier) : "") }
                    }
                    Repeater {
                        model: cf.ag ? cf.ag.dayView : []
                        delegate: Item {
                            id: dr
                            required property var modelData
                            readonly property var r: dr.modelData
                            readonly property color cc: cf.rowColor(dr.r)
                            readonly property bool showRel: dr.r.state === "now" || dr.r.state === "next"
                            width: calCol.width; height: col.rowList
                            opacity: dr.r.state === "past" ? 0.5 : 1
                            BPool { on: dr.r.state === "now" && !Theme.glassRich; anchors.fill: parent; kind: "none"; hover: true }
                            SmoothRect { visible: dr.r.state === "now" && !col.bleed; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; antialiasing: true
                                // 12-11 (the kit): the event that is on NOW is the Raised black with the lit cream rim (was a grey wash)
                                color: Theme.rose ? (Theme.threeBlacks ? col.kRaisedTop : Theme.soften(col.cLav, 0.085)) : Theme.soften(col.cT1, 0.07)
                                border.width: Theme.rose ? 1 : 0; border.color: Theme.threeBlacks && Theme.litRims ? "transparent" : Theme.soften(Theme.weave, 0.75) }
                            LitRim { mx: col.mx; visible: Theme.rose && Theme.threeBlacks && Theme.litRims && dr.r.state === "now" && !col.bleed; anchors.fill: parent; radius: Theme.rIn; on: true }
                            Column {
                                x: Theme.s2; width: 62; anchors.verticalCenter: parent.verticalCenter
                                T { visible: !dr.r.allDay; text: dr.r.start; mono: true; font.pixelSize: Theme.tCaption; lineHeight: col.lhSub
                                    color: dr.r.state === "now" ? col.cT1 : col.bSoft }
                                T { visible: !dr.r.allDay && dr.r.end !== ""; text: dr.r.end; mono: true; font.pixelSize: Theme.tCaption; lineHeight: col.lhSub; color: col.cT2 }
                                T { visible: dr.r.allDay && (dr.r.kind === "event" || col.bleed); text: qsTr("All day"); font.pixelSize: Theme.tCaption; lineHeight: col.lhSub; color: col.cT2 }
                            }
                            Rectangle { x: 68; width: 3; height: 22; radius: 1; anchors.verticalCenter: parent.verticalCenter; color: dr.cc }
                            Column {
                                x: 79; width: dr.width - 79 - (rel.visible ? rel.width + Theme.s4 : Theme.s2)
                                anchors.verticalCenter: parent.verticalCenter
                                T { width: parent.width; text: dr.r.title; elide: Text.ElideRight; font.strikeout: dr.r.done; lineHeight: col.lhRow }
                                T { width: parent.width; text: cf.subText(dr.r); elide: Text.ElideRight; color: col.cT2; font.pixelSize: Theme.tCaption; lineHeight: col.lhSub }
                            }
                            T { id: rel; visible: dr.showRel || (col.bleed && text !== ""); anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                text: col.bleed ? cf.dayRead(dr.r) : dr.r.rel; font.pixelSize: Theme.tCaption; color: dr.r.state === "now" ? col.warm : col.bSoft }
                        }
                    }
                    T { visible: !Theme.rose && !!cf.ag && cf.ag.day.length === 0; width: parent.width; height: col.rowTight
                        text: qsTr("Nothing scheduled"); color: col.cT2 }
                    RoseEmpty { mx: col.mx; visible: Theme.rose && !col.bleed && !!cf.ag && cf.ag.day.length === 0; icon: "cal"; pixelSize: Theme.tBody; text: qsTr("Nothing scheduled") }
                    BEmpty { visible: col.bleed && !!cf.ag && cf.ag.day.length === 0; icon: "cal"; pixelSize: Theme.tBody; text: qsTr("Nothing scheduled") }
                }

                // ── what is coming up ──
                Column {
                    visible: cf.sz > 0 && !!cf.ag
                    width: parent.width
                    spacing: Theme.s2
                    Rectangle { width: parent.width; height: Theme.hair; color: Theme.rose ? "transparent" : Theme.soften(col.cT1, 0.08); RoseRule {} }
                    Item {
                        width: parent.width; height: Theme.lhLabel
                        Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Coming up") }
                        Link { visible: cf.upHidden > 0 || cf.upAll; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: cf.upAll ? qsTr("Fewer") : qsTr("+%1 more").arg(cf.upHidden)
                            onTapped: cf.upAll = !cf.upAll }
                    }
                    Repeater {
                        model: cf.upList
                        delegate: Item {
                            id: ur
                            required property var modelData
                            readonly property var r: ur.modelData
                            width: calCol.width; height: 22
                            T { x: Theme.s2; width: 58; anchors.verticalCenter: parent.verticalCenter; text: ur.r.first || col.bleed ? ur.r.dayLabel : ""
                                mono: true; font.pixelSize: Theme.tCaption; color: col.bleed && !ur.r.first ? Theme.mbT3 : col.bSoft; elide: Text.ElideRight }
                            Rectangle { x: 68; width: ur.r.kind === "due" ? 5 : 6; height: width; radius: ur.r.kind === "due" ? 1 : width / 2
                                anchors.verticalCenter: parent.verticalCenter; color: cf.rowColor(ur.r) }
                            T { x: 81; width: ur.width - 81 - ut.width - Theme.s4; anchors.verticalCenter: parent.verticalCenter
                                text: ur.r.title; elide: Text.ElideRight }
                            T { id: ut; anchors { right: parent.right; rightMargin: Theme.s2; verticalCenter: parent.verticalCenter }
                                text: cf.upRead(ur.r)
                                mono: true; font.pixelSize: Theme.tCaption; color: col.bSoft }
                        }
                    }
                    T { visible: !Theme.rose && !!cf.ag && cf.ag.up.length === 0; width: parent.width; height: col.rowTight
                        text: qsTr("Nothing in the next two weeks"); color: col.cT2 }
                    RoseEmpty { mx: col.mx; visible: Theme.rose && !col.bleed && !!cf.ag && cf.ag.up.length === 0; icon: "cal"; text: qsTr("Nothing in the next two weeks") }
                    BEmpty { visible: col.bleed && !!cf.ag && cf.ag.up.length === 0; icon: "cal"; text: qsTr("Nothing in the next two weeks") }
                }

                // ── the categories this month uses (its own rule, but no section gap of its own: D2) ──
                Column {
                    visible: cf.sz > 0 && !!cf.ag && cf.ag.cats.length > 0
                    width: parent.width
                    spacing: Theme.s1
                    Rectangle { width: parent.width; height: Theme.hair; color: Theme.rose ? "transparent" : Theme.soften(col.cT1, 0.08); RoseRule {} }
                    Flow {
                        width: parent.width
                        spacing: Theme.s5
                        Repeater {
                            model: cf.ag ? cf.ag.cats.slice(0, 4) : []
                            delegate: Row {
                                required property var modelData
                                spacing: Theme.s2
                                Rectangle { width: 6; height: 6; radius: 3; anchors.verticalCenter: parent.verticalCenter; color: col.catC(modelData.id) }
                                T { text: modelData.id; font.pixelSize: Theme.tCaption; color: col.bSoft }
                                T { text: modelData.n; mono: true; font.pixelSize: Theme.tCaption; color: col.cT2 }
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- WEATHER (the approved card, now with its whole forecast) ----
    // CONTENT ONLY: the glass under it is the card's (Glass above), untouched. What the card shows comes
    // from the host's `wxView` (WeatherModel.build over forecast-io.py's cache): the cities you saved in
    // Weather as chips, right now, an official alert, rain when it matters, the next hours and the rest of
    // the day as a sparkline, seven days (tap one for its details), and the details. The nine older keys
    // (wxPlace wxTemp wxCond wxFeels wxIcon wxSun wxAlert wxHas wxNote) still drive the head of the card
    // and the waiting state, and are all the card needs if a host has no `wxView`.
    Component {
        id: weatherFace
        Item {
            id: wf
            readonly property int sz: col.sz("weather")
            // 12-10 the owner "weather, that's too much for the widget": compact = hours row, 5 days, 3 tiles; the full detail lives in Weather
            readonly property bool compact: Theme.rose
            readonly property int minH: wf.sz === 1 ? 302 : 0
            readonly property var alert: col.h("wxAlert", null)
            readonly property var v: col.h("wxView", null)
            readonly property bool rich: wf.v !== null && wf.v !== undefined && wf.v.has === true
            readonly property int cw: width - 2 * col.padCard        // the content width
            readonly property var rain: wf.rich ? wf.v.rain : null
            readonly property bool week: col.h("wxWeek", false)
            // D6: the detail tiles (wind, gusts, humidity, UV, rain, daylight ...) were a two-row block.
            // The first three are always on show; the rest open in place on the section's own link.
            property bool tilesAll: wf.sz === 2 || (Theme.rose && !wf.compact)   // 12-10 compact: 3 tiles · 12-09 the owner: "more in depth" - every detail on show
            readonly property var tiles: wf.rich ? wf.v.detail.tiles : []
            readonly property var tilesShown: wf.tilesAll ? wf.tiles : wf.tiles.slice(0, 3)
            readonly property string alertNote: wf.alert && wf.alert.note !== undefined && wf.alert.note !== null
                ? (wf.alert.more > 0 ? qsTr("+%1 more  ·  ").arg(wf.alert.more) : "") + wf.alert.note : ""
            readonly property string headName: qsTr("Weather")
            readonly property real headR: !col.h("wxHas", false) ? 0 : (wxUpd.visible ? wxUpd.implicitWidth : 0) + (wxPlus.visible ? wxPlus.width + Theme.s2 : 0)
            implicitHeight: (col.h("wxHas", false) ? wxCol.implicitHeight : wxWait.y + wxWait.implicitHeight) + col.padTop + col.padCard
            // the numeral + glyph are ONE centred group (owner: nothing pushed to a side). D5 steps the
            // numeral 64 -> 48 and the glyph 48 -> 40; the group stays centred, it is not moved to a side.
            readonly property int headGlyph: 40
            readonly property real headGrpW: wxTempT.width + Theme.s4 + wf.headGlyph
            readonly property real headX: Math.max(0, col.mid(wf.cw, wf.headGrpW))
            Glyph {
                visible: col.h("wxHas", false) && !Theme.rose
                x: col.padCard + wf.headX + wxTempT.width + Theme.s4
                y: col.snap(wxCol.y + wxTempT.y + (54 - wf.headGlyph) / 2)
                name: col.h("wxIcon", "weather-overcast-symbolic"); size: wf.headGlyph
            }
            Label { renderType: Theme.textCrisp; visible: !col.h("wxHas", false) && !col.framed; title: true; x: col.padCard; y: col.padCard; text: qsTr("Weather") }
            // weather-light-1213 (black look): no forecast yet is the family's cloud picture with its one line centred
            // under it, not a bare line in the corner of an empty card
            EmptyArt { id: wxArt; visible: Theme.mxBleed && !col.h("wxHas", false) && wxArt.has; name: "cloud"; size: 132
                x: col.padCard + Math.max(0, col.mid(wf.cw, wxArt.width)); y: col.padCard + Theme.lhLabel + Theme.s5 }
            T { id: wxWait; visible: !col.h("wxHas", false)
                x: wxArt.visible ? col.padCard + Math.max(0, col.mid(wf.cw, wxWait.implicitWidth)) : col.padCard
                y: wxArt.visible ? wxArt.y + wxArt.height + Theme.s3 : col.padCard + Theme.lhLabel + Theme.s4
                text: col.h("wxNote", qsTr("Waiting for weather.")); color: col.cT2 }
            Column {
                id: wxCol
                visible: col.h("wxHas", false)
                x: col.padCard; y: col.padTop
                width: parent.width - 2 * col.padCard
                spacing: Theme.s3   // D2: weather has thirteen sections, so it takes the tighter rung too

                // the label, and how old the copy on show is
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; id: wxLbl; title: true; visible: !col.framed; text: qsTr("Weather") }
                    IconKey { id: wxPlus; visible: Theme.rose && cityFlow.visible && !cityFlow.plusFits
                        x: col.framed ? parent.width - (col.headIn - col.padCard) - (wxUpd.visible ? wxUpd.implicitWidth + Theme.s2 : 0) - width : wxLbl.width + Theme.s2; y: col.mid(parent.height, height)
                        name: "plus"; tip: qsTr("Add a city"); tipEnd: false; onTapped: col.call("openApp", "weather") }
                    T { id: wxUpd; visible: wf.rich && wf.v.updated !== ""; anchors { right: parent.right; rightMargin: col.framed ? col.headIn - col.padCard : 0 } y: col.mid(parent.height, height)
                        text: wf.rich ? qsTr("Updated %1").arg(wf.v.updated) : ""; mono: true; font.pixelSize: Theme.tCaption
                        color: wf.rich && wf.v.stale ? col.cWarn : col.cT2 }
                }

                Item { visible: col.framed; width: 1; height: 1 }          // a breath under the line
                // the cities saved in Weather: tap one to see it here; + opens Weather to add another
                Flow {
                    id: cityFlow
                    visible: wf.sz > 0 && wf.rich && wf.v.cities.length > 0
                    // ROSE: does "+" fit after the last city? If it would stand alone on a row of its own it goes up beside the title
                    readonly property bool plusFits: {
                        let x = 0;
                        for (let i = 0; i < cityRep.count; i++) {
                            let it = cityRep.itemAt(i), w = it ? it.width : 0;
                            if (x > 0 && x + w > wf.cw) x = 0;
                            x += w + Theme.s2;
                        }
                        return x + 22 <= wf.cw;
                    }
                    width: parent.width
                    spacing: Theme.s2
                    Repeater {
                        id: cityRep
                        model: wf.rich ? wf.v.cities : []
                        delegate: Item {
                            id: chip
                            required property var modelData
                            readonly property bool sel: modelData.sel
                            width: Math.min(wf.cw, Math.ceil(chipRow.implicitWidth) + 2 * (Theme.rose ? Theme.s3 : Theme.s4)); height: 22
                            // ROSE (PORT.md 3.1): a small plate, r 6; the picked city is ON. The weight never changes.
                            Rectangle { visible: Theme.rose && !Theme.threeBlacks; anchors.fill: parent; radius: height / 2; antialiasing: true
                                color: chip.sel ? Theme.selWash : (chipArea.containsMouse ? Theme.soften(col.cT1, 0.07) : Theme.soften(col.cT1, 0.04))
                                border.width: 1; border.color: chip.sel ? Theme.selRing : Theme.soften(col.cT1, 0.12) }
                            // 12-11 THREE BLACKS: a city is a DEEP black pill (hover: its hairline brightens); the picked city is the
                            // RAISED black with the cream on-rim. No grey wash, no grey outline.
                            BPool { anchors.fill: parent; kind: "none"; radius: height / 2; hover: (chip.sel && !Theme.glassRich) || chipArea.containsMouse }
                            Rectangle { visible: Theme.rose && Theme.threeBlacks && !col.bleed; anchors.fill: parent; radius: height / 2; antialiasing: true
                                gradient: Gradient {
                                    GradientStop { position: 0; color: chip.sel ? col.kRaisedTop : col.kDeepTop }
                                    GradientStop { position: 1; color: chip.sel ? col.kRaisedBot : col.kDeepBot } }
                                border.width: 1
                                border.color: chip.sel ? (Theme.crystalCover ? "transparent" : chipArea.containsMouse ? col.kOnRimHot : col.kOnRim) : (chipArea.containsMouse ? col.kEdgeHot : col.mx ? Theme.mxA(col.bWarm, Theme.mxLip) : col.kEdgeDeep) }
                            transform: Translate { y: Theme.rose && chipArea.pressed ? 1 : 0 }
                            SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; antialiasing: true
                                color: Theme.soften(col.cT1, chip.sel ? 0.10 : (chipArea.pressed ? 0.12 : (chipArea.containsMouse ? 0.08 : 0.05)))
                                border.width: Theme.hair
                                border.color: chip.sel ? Theme.soften(Theme.accent, Theme.aStrong) : Theme.soften(col.cT1, 0.07) }
                            Row {
                                id: chipRow
                                x: col.mid(parent.width, width); y: col.mid(parent.height, height)
                                spacing: Theme.rose ? Theme.s2 : Theme.s3
                                T { id: chipName; width: Math.min(Math.ceil(implicitWidth), wf.cw - 2 * Theme.s4 - (chipTemp.visible ? chipTemp.width + Theme.s3 : 0))
                                    text: chip.modelData.name; elide: Text.ElideRight; font.pixelSize: Theme.tLabel
                                    font.weight: Theme.rose ? Font.Medium : (chip.sel ? Font.DemiBold : Font.Normal)
                                    color: Theme.rose ? (chip.sel ? col.cT1w : chipArea.containsMouse ? col.cT1 : col.bSoft)
                                                      : (chip.sel ? col.cT1 : col.bSoft)
                                    style: Theme.rose && chip.sel ? Text.Raised : Text.Normal; styleColor: Theme.roseShadowInk }
                                T { id: chipTemp; visible: chip.modelData.temp !== ""; text: chip.modelData.temp; mono: true
                                    font.pixelSize: Theme.tLabel
                                    color: Theme.rose ? (chip.sel ? col.cT1w : col.cT2) : (chip.sel ? col.bSoft : col.cT2) }
                                // BLACK FROM THE GLASS: the place shown is the deepest pool and a white point after its name
                                Rectangle { visible: col.bleed && chip.sel; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.lmLive; anchors.verticalCenter: parent.verticalCenter }
                            }
                            // 12-11 CRYSTAL OVER: the picked city is the Raised black under a crystal pill with the cream on-rim
                            CrystalCover { mx: col.mx; visible: Theme.rose && Theme.threeBlacks && Theme.crystalCover && chip.sel && !col.bleed; anchors.fill: parent; radius: height / 2
                                on: true; hot: chipArea.containsMouse; sweepDepth: 0.5; sweepX: 0.2 }
                            MouseArea { id: chipArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor; onClicked: col.call("wxPick", chip.modelData.key) }
                        }
                    }
                    Item {
                        visible: !Theme.rose || cityFlow.plusFits
                        width: 22; height: 22
                        BPool { anchors.fill: parent; kind: "none"; hover: addArea.containsMouse }
                        RimLight { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent; radius: Theme.rIn; small: true
                            hot: addArea.containsMouse; pressed: addArea.pressed }
                        transform: Translate { y: Theme.rose && addArea.pressed ? 1 : 0 }
                        SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; antialiasing: true
                            color: Theme.soften(col.cT1, addArea.pressed ? 0.12 : (addArea.containsMouse ? 0.08 : 0.05))
                            border.width: Theme.hair; border.color: Theme.soften(col.cT1, 0.07) }
                        Glyph { anchors.centerIn: parent; name: "plus"; size: 16
                            color: Theme.rose && addArea.containsMouse ? col.cT1w : col.bSoft }
                        MouseArea { id: addArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor; onClicked: col.call("openApp", "weather") }
                    }
                }

                T { visible: !wf.rich; anchors.horizontalCenter: parent.horizontalCenter
                    text: col.h("wxPlace", ""); font.pixelSize: Theme.tHead }
                T { id: wxTempT; x: wf.headX; visible: !Theme.rose
                    text: col.h("wxTemp", ""); font.pixelSize: 48; font.weight: Font.Light; mono: true; lineHeight: 50 }
                // ROSE (PORT.md 3.4): the same stage as the clock. The glyph on a 40 px flat chip beside the temperature
                // (44/48 with a 20/28 unit); the floor is today's range, low to high, and the bright point is now.
                Item {
                    id: wxHero
                    visible: Theme.rose
                    width: parent.width; height: hPlate.height + 8 + 14
                    readonly property string tAll: col.h("wxTemp", "")
                    readonly property int degAt: wxHero.tAll.indexOf("°")
                    readonly property string tNum: wxHero.degAt >= 0 ? wxHero.tAll.slice(0, wxHero.degAt) : wxHero.tAll
                    readonly property string tUnit: wxHero.degAt >= 0 ? wxHero.tAll.slice(wxHero.degAt) : ""
                    readonly property var rg: wf.rich ? wf.v.range : null
                    Rectangle {
                        id: hPlate
                        width: parent.width; height: 88
                        radius: Theme.rPlate + 2; antialiasing: true
                        // 12-11 THREE BLACKS: the current-conditions card is the BODY black (its icon well below is DEEP)
                        gradient: col.mx ? null : (Theme.threeBlacks ? hPlateTb : hPlateGlass)
                        // THEME MASTER: it is the Clock plate's sibling - a DEEP well under clear crystal, the temperature in the same lit
                        // numerals, the sky on a Raised disc
                        color: "transparent"
                        BPool { anchors.fill: parent; kind: "deep"; radius: hPlate.radius }
                        Loader { anchors.fill: parent; active: col.mx && !col.bleed; sourceComponent: Component { MxWell { radius: hPlate.radius } } }
                        Gradient { id: hPlateGlass
                            GradientStop { position: 0.00; color: Qt.rgba(1, 1, 1, 0.060) }
                            GradientStop { position: 0.42; color: Qt.rgba(1, 1, 1, 0.016) }
                            GradientStop { position: 1.00; color: Qt.rgba(0, 0, 0, 0.22) } }
                        Gradient { id: hPlateTb
                            GradientStop { position: 0.00; color: col.kBodyTop }
                            GradientStop { position: 1.00; color: col.kBodyBot } }
                        border.width: col.mx ? 0 : 1; border.color: Theme.threeBlacks ? (Theme.crystalCover ? Theme.soften(col.kEdge, col.kEdge.a * Theme.tbEdgeUnderCrystal) : col.kEdge) : Qt.rgba(col.cPlat.r, col.cPlat.g, col.cPlat.b, 0.12)
                        Rectangle { visible: !Theme.threeBlacks; anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
                            height: parent.height * 0.46; radius: parent.radius - 1
                            gradient: Gradient {
                                GradientStop { position: 0; color: Qt.rgba(col.cLit.r, col.cLit.g, col.cLit.b, 0) }
                                GradientStop { position: 1; color: Qt.rgba(col.cLit.r, col.cLit.g, col.cLit.b, 0.075) } } }
                        Rectangle { visible: !(Theme.threeBlacks && Theme.crystalCover) && !col.mx   // 12-11: the crystal's rim is the top edge now
                            x: parent.radius; y: 1; width: parent.width - 2 * parent.radius; height: 1
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 0) }
                                GradientStop { position: 0.5; color: Theme.threeBlacks ? Theme.tbSheen : Qt.rgba(1, 0.98, 0.95, 0.30) }
                                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 0) } } }
                        // the sky, in a lens
                        Item { id: hLens; x: 14; y: col.mid(parent.height, 52); width: 52; height: 52
                            MatteWell { mx: col.mx; visible: !col.bleed; anchors.fill: parent; radius: 26; role: col.mx ? "raised" : "deep" }
                            // 12-11 (the kit): a sub-dial sunk into the face - its far lip catches the light
                            LitRim { mx: Theme.mx; visible: Theme.threeBlacks && !col.mx; anchors.fill: parent; radius: 26; inset: true; ink: Theme.litRimInset }
                            BPool { x: 9; y: 9; width: 34; height: 34; kind: "dish"; radius: 17 }      // BLACK FROM THE GLASS: the glyph's holder is a small black pool
                            Sky { anchors.centerIn: parent; name: col.h("wxIcon", "weather-overcast-symbolic"); size: col.bleed ? Theme.s8 : 28; color: col.cBlush } }
                        Text { id: wxNum; textFormat: Text.PlainText; renderType: Theme.textCrisp
                            x: hLens.x + hLens.width + 14; y: col.mid(parent.height, 64) - 2
                            text: wxHero.tNum; color: col.cBlush
                            opacity: col.mx && !col.bleed ? 0 : 1          // THEME MASTER: it keeps the place; MxDigits below draws the figure
                            font.family: col.bleed ? Theme.fUi : Theme.fUiTitle; font.pixelSize: 58; font.weight: col.bleed ? Font.Thin : Font.ExtraLight; font.letterSpacing: -1.0
                            font.features: { "tnum": 1 }; lineHeightMode: Text.FixedHeight; lineHeight: 64 }
                        Loader { id: wxDig; active: col.mx && !col.bleed; x: wxNum.x; y: wxNum.y + (item ? Math.round(wxNum.baselineOffset - item.baselineOffset) : 0)
                            sourceComponent: Component { MxDigits { text: wxHero.tNum; pixelSize: 58; letterSpacing: -1.0; lineHeight: 64 } } }
                        Text { id: wxUnit; textFormat: Text.PlainText; renderType: Theme.textCrisp
                            x: (col.mx && wxDig.item ? wxDig.x + wxDig.item.width : wxNum.x + wxNum.width) + 2; y: wxNum.y + 10; text: wxHero.tUnit; color: col.cT3x
                            font.family: Theme.fUiTitle; font.pixelSize: 20; font.weight: Font.Light }
                        Column {
                            id: hSide
                            readonly property real room: hPlate.width - 14 - (wxUnit.x + wxUnit.width + Theme.s5)
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            width: Math.max(40, hSide.room)
                            spacing: 2
                            Text { width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: wf.rich && wf.v.text !== "" ? wf.v.text : col.h("wxCond", ""); color: col.cT1
                                font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold }
                            Text { visible: text !== ""; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: col.h("wxFeels", ""); color: col.bSoft; font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                            Text { visible: text !== ""; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                                textFormat: Text.PlainText; renderType: Theme.textCrisp
                                text: wf.rich && wf.v.windNow ? qsTr("Wind %1").arg(wf.v.windNow) : ""; color: col.cT2
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption }
                        }
                        // 12-11 CRYSTAL OVER: the watch face - the Body black dial under its sapphire crystal (the sweep hangs
                        // lowest over the sky lens, so the numerals stay clear)
                        CrystalCover { mx: Theme.mx; visible: Theme.threeBlacks && Theme.crystalCover && !col.mx; anchors.fill: parent; radius: hPlate.radius; sweepX: 0.12 }
                        Loader { anchors.fill: parent; active: col.mx && !col.bleed; sourceComponent: Component { MxCrystal { radius: hPlate.radius } } }
                    }
                    // today's low to high, steel to copper, lit up to now
                    Item {
                        y: hPlate.height + 8; width: parent.width; height: 14
                        T { id: hLo; x: 0; text: wxHero.rg ? wxHero.rg.lo : ""; mono: true; font.pixelSize: Theme.tCaption; color: col.cPlat; lineHeight: 14 }
                        T { id: hHi; anchors.right: parent.right; text: wxHero.rg ? wxHero.rg.hi : ""; mono: true; font.pixelSize: Theme.tCaption; color: col.mx ? col.bT1 : col.cIce; lineHeight: 14 }
                        // 12-11 THREE BLACKS: today's range is a DEEP groove, lit (pearl to cream) up to now, with the crystal knob at now
                        Item {
                            id: hBandTb
                            visible: Theme.threeBlacks
                            x: hLo.width + Theme.s4; width: parent.width - hLo.width - hHi.width - 2 * Theme.s4; height: 14
                            readonly property real fr: wxHero.rg ? Math.max(0, Math.min(1, wxHero.rg.frac)) : -1
                            // BLACK VALUES: this is a READING (nobody drags it), so it ends in the point of light like every meter;
                            // the crystal knob stays for what you can hold (sliders)
                            MbBar { visible: col.bleed; y: 4; width: parent.width; height: 6; knob: hBandTb.fr >= 0; value: Math.max(0, hBandTb.fr) }
                            RoseGroove { mx: col.mx; mxTip: true; visible: !col.bleed; y: 4; width: parent.width; height: 6; slider: !col.bv; heat: false
                                fillW: hBandTb.fr < 0 ? 0 : Math.round(Math.max(6, hBandTb.fr * parent.width)) }
                            CrystalCap { visible: hBandTb.fr >= 0 && !col.bv; width: 12; height: 12; radius: 6; y: 1
                                x: Math.round(Math.max(0, Math.min(parent.width - width, hBandTb.fr * parent.width - width / 2))) }
                        }
                        Canvas {
                            id: hBand
                            visible: !Theme.threeBlacks
                            x: hLo.width + Theme.s4; width: parent.width - hLo.width - hHi.width - 2 * Theme.s4; height: 14
                            readonly property real fr: wxHero.rg ? Math.max(0, Math.min(1, wxHero.rg.frac)) : -1
                            onFrChanged: requestPaint(); onWidthChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: {
                                var g = getContext("2d"); g.reset();
                                var W = width, ty = 7;
                                var gr = g.createLinearGradient(0, 0, W, 0);
                                gr.addColorStop(0, col.cssOf(col.tempAt(0.25), 1)); gr.addColorStop(0.5, col.cssOf(col.tempAt(0.6), 1)); gr.addColorStop(1, col.cssOf(col.tempAt(0.9), 1));
                                g.lineCap = "round"; g.lineWidth = 2; g.strokeStyle = gr;
                                g.globalAlpha = 0.28; g.beginPath(); g.moveTo(1, ty); g.lineTo(W - 1, ty); g.stroke();
                                if (hBand.fr < 0) return;
                                var x = Math.max(4, Math.min(W - 4, hBand.fr * W));
                                g.save(); g.beginPath(); g.rect(0, 0, x, 14); g.clip();
                                g.globalAlpha = 1; g.beginPath(); g.moveTo(1, ty); g.lineTo(W - 1, ty); g.stroke(); g.restore();
                                g.globalAlpha = 1;
                                var hg = g.createRadialGradient(x, ty, 0, x, ty, 7);
                                hg.addColorStop(0, col.cssOf(col.cLit, 0.55)); hg.addColorStop(1, col.cssOf(col.cLit, 0));
                                g.fillStyle = hg; g.beginPath(); g.arc(x, ty, 7, 0, 2 * Math.PI); g.fill();
                                g.fillStyle = col.cssOf(col.mx ? col.bLcore : col.cBlush, 1); g.beginPath(); g.arc(x, ty, 3, 0, 2 * Math.PI); g.fill();
                                g.lineWidth = 1; g.strokeStyle = col.cssOf(col.cLit, 0.9); g.beginPath(); g.arc(x, ty, 3.5, 0, 2 * Math.PI); g.stroke();
                            }
                        }
                    }
                }
                // D7: the condition and the feels/hi-lo were two centred lines under the numeral; they are
                // ONE centred line now. Still centred, still both readings - one line box instead of two.
                T { visible: !Theme.rose; anchors.horizontalCenter: parent.horizontalCenter; lineHeight: Theme.lhLabel
                    width: Math.min(Math.ceil(implicitWidth), wf.cw); elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter; font.pixelSize: Theme.tLabel; color: col.bSoft
                    text: (Theme.rose && wf.rich && wf.v.text !== "" ? wf.v.text : col.h("wxCond", ""))      // ROSE: the hero says the temperature
                          + (col.h("wxFeels", "") !== "" ? "  ·  " + col.h("wxFeels", "") : "")
                          + (Theme.rose ? (wf.rich && wf.v.windNow ? "  ·  " + wf.v.windNow : "")      // ROSE: the floor says the high and low
                                        : (wf.rich && wf.v.hiLo !== "" ? "  ·  " + wf.v.hiLo : "")) }

                // an official alert, only while one is in force; a tap opens Weather for the whole text
                Item {
                    visible: wf.alert !== null
                    width: parent.width; height: wf.alertNote !== "" ? 38 : 28
                    BPool { on: !Theme.glassRich; anchors.fill: parent; kind: "none"; hover: true }
                    SmoothRect { visible: !col.bleed; anchors.fill: parent; radius: Theme.rose ? Theme.rIn : Theme.r1; antialiasing: true
                        color: Theme.soften(wf.alert ? wf.alert.tone : col.bSoft, alArea.containsMouse ? 0.20 : 0.12)
                        border.width: Theme.hair; border.color: Theme.soften(wf.alert ? wf.alert.tone : col.bSoft, Theme.aBorder) }
                    Glyph { x: Theme.s3; y: col.mid(parent.height, 16); name: "weather-severe-alert-symbolic"; size: 16
                        color: col.bleed ? Theme.mbW : wf.alert ? wf.alert.tone : col.bSoft }
                    T { x: Theme.s3 + 16 + Theme.s3; y: wf.alertNote !== "" ? Theme.s1 : col.mid(parent.height, height)
                        width: parent.width - x - alUntil.width - 2 * Theme.s3; lineHeight: col.lhRow
                        text: wf.alert ? wf.alert.event : ""; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; elide: Text.ElideRight }
                    T { id: alUntil; anchors { right: parent.right; rightMargin: Theme.s3 } y: wf.alertNote !== "" ? Theme.s1 + 2 : col.mid(parent.height, height)
                        text: wf.alert ? wf.alert.until : ""; mono: true; font.pixelSize: Theme.tCaption; lineHeight: col.lhSub; color: col.bSoft }
                    // its first official instruction (else who issued it), and how many more are in force
                    T { visible: wf.alertNote !== ""; x: Theme.s3 + 16 + Theme.s3; y: Theme.s1 + col.lhRow
                        width: parent.width - x - Theme.s3; lineHeight: col.lhSub
                        text: wf.alertNote; font.pixelSize: Theme.tCaption; color: col.bSoft; elide: Text.ElideRight }
                    MouseArea { id: alArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor; onClicked: col.call("openApp", "weather") }
                }

                // rain or snow, only while it is falling or about to: when, how much, how likely
                Item {
                    visible: wf.rain !== null && wf.rain !== undefined
                    width: parent.width; height: Theme.rose ? 36 : (rainSub.visible ? 34 : 26)
                    // ROSE: the banner is a water well (azure floor and pool), 36 high
                    BPool { anchors.fill: parent; kind: "deep" }
                    RoseWell { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent; water: true }
                    SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; antialiasing: true
                        color: Theme.soften(col.cTeal, 0.10)
                        border.width: Theme.hair; border.color: Theme.soften(col.cTeal, 0.32) }
                    Sky { x: Theme.rose ? Theme.s4 : Theme.s3; y: col.mid(parent.height, 18); size: 18; color: Theme.rose ? col.cWet : col.cTeal
                        name: wf.rain ? wf.rain.icon : "weather-showers-symbolic" }
                    Column {
                        x: Theme.rose ? Theme.s4 + 18 + Theme.s4 : Theme.s3 + 18 + Theme.s3; y: col.mid(parent.height, height)
                        width: parent.width - x - rainPop.width - 2 * Theme.s3
                        T { width: parent.width; text: wf.rain ? wf.rain.title : ""; font.pixelSize: Theme.tLabel
                            font.weight: Font.DemiBold; elide: Text.ElideRight; lineHeight: Theme.rose ? 16 : col.lhRow }
                        T { id: rainSub; visible: text !== ""; width: parent.width; text: wf.rain ? wf.rain.sub : ""
                            font.pixelSize: Theme.tCaption; color: col.bSoft; elide: Text.ElideRight; lineHeight: Theme.rose ? 14 : col.lhSub }
                    }
                    T { id: rainPop; visible: wf.rain !== null && wf.rain !== undefined && wf.rain.pop !== null
                        anchors { right: parent.right; rightMargin: Theme.rose ? Theme.s4 : Theme.s3 } y: col.mid(parent.height, height)
                        text: wf.rain && wf.rain.pop !== null ? wf.rain.pop + "%" : ""; mono: true
                        font.pixelSize: Theme.tHead; color: Theme.rose ? col.cWet : col.cTeal; lineHeight: Theme.rose ? 20 : Math.round(font.pixelSize * 1.4) }
                }

                // the two faces of the forecast area, as on the approved card: Today (the next 24 hours and
                // daylight) and the ten days. The choice is remembered (`widget_weather_week`).
                Item {
                    visible: wf.sz > 0 && wf.rich
                    width: parent.width; height: Theme.lhLabel
                    // `wf.v` is null until forecast.json has been read, and this binding runs before then:
                    // the unguarded wf.v.days.length threw "Cannot read property 'length' of undefined" on
                    // every start with the ten-day face remembered (seen in live d18d114 too, line 1495)
                    Label { renderType: Theme.textCrisp; text: wf.week && !Theme.rose ? qsTr("%1-day forecast").arg(wf.rich ? wf.v.days.length : 10) : qsTr("Next 24 hours") }
                    Link { visible: !Theme.rose; anchors.right: parent.right; y: col.mid(parent.height, height)
                        text: wf.week ? qsTr("Today") : qsTr("%1 days").arg(wf.rich ? wf.v.days.length : 10)
                        onTapped: col.call("wxToggleWeek") }
                }
                Column {
                    visible: wf.sz > 0 && wf.rich && (!wf.week || Theme.rose)
                    width: parent.width
                    spacing: Theme.s3
                    // the next six hours
                    Row {
                        visible: wf.rich && wf.v.hours.length > 0
                        width: parent.width
                        Repeater {
                            model: wf.rich ? wf.v.hours : []
                            delegate: Item {
                                id: hr
                                required property var modelData
                                required property int index
                                // 12-11 CRYSTAL OVER: the hour that is now is a RAISED black under a crystal with the cream
                                // on-rim (replaces the grey light pool); threeBlacks/crystalCover off = the pool as before
                                readonly property bool tb: Theme.rose && Theme.threeBlacks && Theme.crystalCover && hr.index === 0
                                width: Math.round((hr.index + 1) * wf.cw / 6) - Math.round(hr.index * wf.cw / 6)
                                height: hrCol.height
                                // sized to what it holds: the hour, its sky and its temperature (+ the chance of rain only when the hour is wet)
                                readonly property real tileH: 13 + 16 + 16 + (hr.modelData.wet ? 13 : 0) + 6
                                BPool { on: hr.tb && !Theme.glassRich; x: 4; y: -3; width: hr.width - 8; height: hr.tileH; kind: "none"; hover: true }      // now: the deep black pool
                                MatteWell { mx: col.mx; visible: hr.tb && !col.bleed; x: 4; y: -3; width: hr.width - 8; height: hr.tileH; radius: Theme.rIn; role: "raised"; edgeGain: Theme.tbEdgeUnderCrystal }
                                Column {
                                id: hrCol
                                width: parent.width
                                spacing: 0
                                T { id: hrLab; x: col.mid(parent.width, width); text: hr.modelData.label
                                    font.pixelSize: Theme.tCaption; lineHeight: 13; color: hr.index === 0 ? col.cT1 : col.bSoft
                                    // ROSE: the hour that is now stands on a small pool with a lit floor (drawn under the column)
                                    Item {
                                        id: nowPool
                                        visible: Theme.rose && hr.index === 0 && !hr.tb
                                        z: -1
                                        x: 4 - hrLab.x; y: 0; width: hr.width - 8; height: hr.height
                                        Shape {
                                            anchors.fill: parent
                                            preferredRendererType: Shape.CurveRenderer
                                            ShapePath {
                                                strokeColor: "transparent"
                                                fillGradient: RadialGradient { centerX: nowPool.width / 2; centerY: nowPool.height; focalX: nowPool.width / 2; focalY: nowPool.height
                                                    centerRadius: nowPool.height * 0.7
                                                    GradientStop { position: 0; color: Theme.soften(col.cNowGlow, 0.30) }
                                                    GradientStop { position: 1; color: Theme.soften(col.cNowGlow, 0) } }
                                                PathRectangle { x: 0; y: 0; width: nowPool.width; height: nowPool.height; radius: Theme.rIn }
                                            }
                                        }
                                        Rectangle { x: 0; y: nowPool.height - 1; width: nowPool.width; height: 1
                                            gradient: Gradient { orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: Theme.soften(col.cNowA, 0) }
                                                GradientStop { position: 0.5; color: Theme.soften(col.cNowB, 0.90) }
                                                GradientStop { position: 1; color: Theme.soften(col.cPink, 0) } } }
                                    }
                                }
                                Sky { x: col.mid(parent.width, width); name: hr.modelData.icon; size: 16 }
                                T { x: col.mid(parent.width, width); text: hr.modelData.temp; mono: true; lineHeight: 16 }
                                T { x: col.mid(parent.width, width); mono: true
                                    font.pixelSize: Theme.tCaption; lineHeight: 13
                                    text: hr.modelData.wet ? hr.modelData.pop + "%" : " "; color: Theme.rose ? col.cWet : col.cTeal }
                                }
                                CrystalCover { mx: col.mx; visible: hr.tb && !col.bleed; x: 4; y: -3; width: hr.width - 8; height: hr.tileH; radius: Theme.rIn; on: true; sweepX: 0.3; sweepDepth: 0.34 }   // now = lit: the cream rim all round, the bloom kept shallow (the hour's label sits just under the top edge)
                            }
                        }
                    }

                    // the rest of the day: temperature as a line, chance of rain as bars under it
                    Item {
                        visible: !wf.compact && wf.rich && wf.v.trend.temps.length > 2
                        width: parent.width; height: Theme.rose ? 66 : 28 + 13
                        // ROSE: the trend lies in a well; rain is 5 px bars, cobalt at the foot to azure at a lit cap, under the
                        // temperature drawn in the ramp with a white point at now
                        BPool { width: parent.width; height: 48; kind: "deep" }
                        RoseWell { mx: col.mx; visible: Theme.rose && !col.bleed; width: parent.width; height: 48 }
                        Canvas {
                            id: spark
                            width: parent.width; height: Theme.rose ? 48 : 28
                            readonly property bool rose: Theme.rose
                            onRoseChanged: requestPaint()
                            readonly property string mxKey: col.mx + "|" + col.bL + "|" + col.bGlowA      // the light changed (Gold / Cream, Reduce transparency)
                            onMxKeyChanged: requestPaint()
                            property var tr: wf.rich ? wf.v.trend : null
                            property color lineA: Theme.lookLayer[3]
                            property color lineB: Theme.lookLayer[5]
                            property color rainC: col.cTeal
                            property color dotC: col.cT1
                            readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                            canvasSize: Qt.size(width, height)
                            renderTarget: Canvas.Image
                            onDprChanged: requestPaint()
                            onTrChanged: requestPaint()
                            onLineAChanged: requestPaint()
                            onLineBChanged: requestPaint()
                            onRainCChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            onPaint: {
                                var g = getContext("2d"); g.reset();
                                var t = spark.tr;
                                if (!t || !t.temps || t.temps.length < 3 || t.lo === null) return;
                                if (spark.rose) { col.paintTrendRose(g, width, height, t); return; }
                                var n = t.temps.length, W = width, H = height, pad = 3, bars = 10;
                                var span = Math.max(1, t.hi - t.lo);
                                function X(i) { return pad + i * (W - 2 * pad) / (n - 1); }
                                function Y(v) { return pad + (t.hi - v) / span * (H - 2 * pad - 6); }
                                var bw = Math.max(2, (W - 2 * pad) / n - 3);
                                for (var i = 0; i < n; i++) {
                                    var p = t.pops[i] || 0;
                                    if (p <= 0) continue;
                                    g.globalAlpha = p >= 30 ? 0.55 : 0.18;
                                    g.fillStyle = spark.rainC;
                                    var bh = Math.max(1, col.snap(p / 100 * bars));
                                    g.fillRect(col.snap(X(i) - bw / 2), H - bh, col.snap(bw), bh);
                                }
                                g.globalAlpha = 1;
                                var lg = g.createLinearGradient(0, 0, W, 0);
                                lg.addColorStop(0, spark.lineA); lg.addColorStop(1, spark.lineB);
                                g.lineWidth = 2; g.lineJoin = "round"; g.lineCap = "round";
                                g.strokeStyle = lg;
                                g.beginPath();
                                var first = true;
                                for (i = 0; i < n; i++) {
                                    if (t.temps[i] === null) continue;
                                    if (first) { g.moveTo(X(i), Y(t.temps[i])); first = false; } else g.lineTo(X(i), Y(t.temps[i]));
                                }
                                g.stroke();
                                g.fillStyle = spark.dotC;
                                g.beginPath(); g.arc(X(0), Y(t.temps[0]), 3, 0, 2 * Math.PI); g.fill();
                            }
                            Component.onCompleted: requestPaint()
                        }
                        T { y: Theme.rose ? 52 : 28; x: Theme.rose ? 6 : 0; text: wf.rich ? wf.v.trend.first : ""; font.pixelSize: Theme.tCaption
                            lineHeight: Theme.rose ? 14 : 13; color: col.cT2 }
                        T { y: Theme.rose ? 52 : 28; anchors.horizontalCenter: parent.horizontalCenter; text: wf.rich ? wf.v.trend.mid : ""
                            font.pixelSize: Theme.tCaption; lineHeight: Theme.rose ? 14 : 13; color: col.cT2 }
                        T { y: Theme.rose ? 52 : 28; anchors.right: parent.right; anchors.rightMargin: Theme.rose ? 6 : 0; text: wf.rich ? wf.v.trend.last : ""
                            font.pixelSize: Theme.tCaption; lineHeight: Theme.rose ? 14 : 13; color: col.cT2 }
                    }

                    // daylight: sunrise, the groove, sunset. D7 - it was the shared stacked Meter (a label row
                    // over a groove); the two times sit either side of the groove on one line now, which also
                    // fills the width evenly instead of leaving the right half of the label row empty.
                    Item {
                        visible: !wf.compact && wf.v.daylight !== null
                        width: parent.width; height: Theme.lhLabel
                        T { id: dlRise; anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                            text: wf.v.daylight ? wf.v.daylight.rise : ""; color: col.bSoft
                            font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel }
                        T { id: dlSet; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: wf.v.daylight ? wf.v.daylight.set : ""; mono: !Theme.rose; color: col.bSoft
                            font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel }
                        Groove { height: 6; warm: Theme.rose; heat: false; value: wf.v.daylight ? wf.v.daylight.frac : 0
                            anchors { left: dlRise.right; leftMargin: Theme.s4; right: dlSet.left; rightMargin: Theme.s4
                                      verticalCenter: parent.verticalCenter } }
                    }
                }

                // DAYS: label, sky, chance of rain, low, the range on the ten days' scale, high. A tap picks the day for
                // the details below; a second tap on it goes back to right now.
                Item {
                    visible: Theme.rose && wf.sz > 0 && wf.rich && wf.v.days.length > 0
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; text: qsTr("%1-day forecast").arg(wf.rich ? (wf.compact ? Math.min(5, wf.v.days.length) : wf.v.days.length) : 10) }
                }
                Column {
                    visible: wf.sz > 0 && wf.rich && (wf.week || Theme.rose) && wf.v.days.length > 0
                    width: parent.width
                    spacing: Theme.rose ? 2 : 0
                    Repeater {
                        model: wf.rich ? (wf.compact ? wf.v.days.slice(0, 5) : wf.v.days) : []
                        delegate: Item {
                            id: dr
                            required property var modelData
                            required property int index
                            width: wf.cw; height: 22
                            // ROSE: a row answers like every row (wash + rim); the picked day takes half the light and the copper edge
                            BPool { anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2 } kind: "none"; hover: (dr.modelData.sel && !Theme.glassRich) || drArea.containsMouse }
                            Rectangle { visible: Theme.glassRich && dr.modelData.sel; x: -8; y: Math.round((dr.height - 5) / 2); width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.lmLive }      // richglass-1212: the picked day is a white point, not a bar
                            HoverWash { visible: Theme.rose && !dr.modelData.sel && !col.bleed; anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2 }
                                rose: Theme.rose; radius: Theme.rIn; hovered: drArea.containsMouse; pressed: drArea.pressed }
                            RimLight { mx: col.mx; visible: Theme.rose && dr.modelData.sel && !col.bleed; anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2 }
                                radius: Theme.rIn; small: true; spill: 0; ignite: false; on: dr.modelData.sel; onLit: 0.50; hot: drArea.containsMouse; pressed: drArea.pressed }
                            SmoothRect {
                                visible: !Theme.rose && (dr.modelData.sel || drArea.containsMouse)
                                anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2 }
                                radius: Theme.r1; antialiasing: true
                                color: Theme.soften(col.cT1, drArea.pressed ? 0.14 : (dr.modelData.sel ? 0.08 : 0.06))
                                border.width: dr.modelData.sel ? Theme.hair : 0
                                border.color: Theme.soften(Theme.accent, Theme.aStrong)
                            }
                            T { x: 0; width: 56; anchors.verticalCenter: parent.verticalCenter; text: dr.modelData.label
                                font.weight: dr.index === 0 ? Font.DemiBold : Font.Normal }
                            Sky { x: 58; anchors.verticalCenter: parent.verticalCenter; name: dr.modelData.icon; size: 18 }
                            T { x: 84; width: 44; anchors.verticalCenter: parent.verticalCenter; mono: true; font.pixelSize: Theme.tCaption
                                text: dr.modelData.popText; color: dr.modelData.wet ? (Theme.rose ? col.cPlat : col.cTeal) : col.cT2 }
                            T { x: 128; width: 34; anchors.verticalCenter: parent.verticalCenter; horizontalAlignment: Text.AlignRight; mono: true
                                text: dr.modelData.lo; color: col.bSoft }
                            Item {
                                x: 170; width: parent.width - 170 - 34 - Theme.s4; height: 6; anchors.verticalCenter: parent.verticalCenter
                                SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: height / 2; antialiasing: true; color: Theme.soften(Theme.void_, 0.9)
                                    border.width: Theme.hair; border.color: Theme.soften(col.cT1, 0.07) }
                                Rectangle { visible: col.bleed; y: 2; width: parent.width; height: 2; radius: 1; color: Theme.mbTrk }
                                RoseGroove { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent }
                                // BLACK VALUES: the day's low to high is a Raised band in the channel with a lit edge that brightens
                                // toward the high, a quiet cap at the low and the point of light at the high
                                LitFill { visible: col.bv && !col.mx; y: 1; height: parent.height - 2; radius: 2
                                    x: Math.round(dr.modelData.f0 * (parent.width - 6)) + 1
                                    width: Math.round(Math.max(6, (dr.modelData.f1 - dr.modelData.f0) * (parent.width - 6) + 6)) - 2
                                    capStart: true; capOver: 1; bloom: false }
                                Rectangle {
                                    visible: !col.bv || col.mx          // THEME MASTER: the day's low to high is a bar of the ONE light in the groove
                                    antialiasing: true; y: col.bleed ? 2 : col.mx ? 1 : 0; height: col.bleed ? 2 : col.mx ? parent.height - 2 : parent.height; radius: height / 2
                                    x: Math.round(dr.modelData.f0 * (parent.width - height))
                                    width: Math.round(Math.max(height, (dr.modelData.f1 - dr.modelData.f0) * (parent.width - height) + height))
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        // ROSE: each end is its own temperature on the ten days' scale, cobalt cold to copper warm
                                        GradientStop { position: 0; color: Theme.rose ? col.tempAt(dr.modelData.f0) : Theme.lookLayer[3] }
                                        GradientStop { position: 1; color: Theme.rose ? col.tempAt(dr.modelData.f1) : Theme.lookLayer[5] } }
                                }
                            }
                            T { anchors.right: parent.right; width: 34; anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignRight; mono: true; text: dr.modelData.hi }
                            MouseArea { id: drArea; anchors { fill: parent; leftMargin: -Theme.s2; rightMargin: -Theme.s2 }
                                hoverEnabled: true; acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor
                                onClicked: col.call("wxPickDay", dr.index) }
                        }
                    }
                }

                // the details: right now, or the day picked above
                Column {
                    visible: wf.sz > 0 && wf.rich && wf.v.detail.tiles.length > 0
                    width: parent.width
                    spacing: Theme.s2
                    Item {
                        width: parent.width; height: Theme.lhLabel
                        Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; textFormat: Text.PlainText; text: wf.rich ? wf.v.detail.title : "" }
                        Row {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: Theme.s4
                            T { anchors.verticalCenter: parent.verticalCenter; text: wf.rich ? wf.v.detail.sub : ""
                                font.pixelSize: Theme.tCaption; lineHeight: Theme.lhLabel; color: col.cT2 }
                            Link { anchors.verticalCenter: parent.verticalCenter; visible: !Theme.rose && wf.tiles.length > 3
                                text: wf.tilesAll ? qsTr("Fewer") : qsTr("+%1 more").arg(wf.tiles.length - 3)
                                onTapped: wf.tilesAll = !wf.tilesAll }
                        }
                    }
                    // 12-11 THREE BLACKS (owner: "black on black on black, then my glass"): the stat tiles are RAISED blacks
                    // on a BODY black bed, on the plum glass. threeBlacks off = the tiles straight on the glass, as before.
                    Item {
                        width: parent.width
                        height: wxTiles.height + (Theme.threeBlacks && Theme.rose ? 2 * Theme.s3 : 0)
                        // 12-11 (the kit): the bed is a TRAY - the DEEP black, cut into the glass, its far lip catching the light
                        // (LitRim inset) - and the readings are Raised blacks under crystal standing in it: black on black
                        // on black in one piece. The tiles' corners are concentric with the tray's (12 - 6 = 6).
                        MatteWell { mx: col.mx; visible: Theme.threeBlacks && Theme.rose && !col.bleed; anchors.fill: parent; radius: Theme.rPlate + 2; role: "deep" }
                        LitRim { mx: Theme.mx; visible: Theme.threeBlacks && Theme.rose && !col.mx; anchors.fill: parent; radius: Theme.rPlate + 2; inset: true; ink: Theme.litRimInset }
                    Grid {
                        id: wxTiles
                        x: Theme.threeBlacks && Theme.rose ? Theme.s3 : 0; y: x
                        columns: 3
                        spacing: Theme.s3
                        width: parent.width - 2 * x
                        Repeater {
                            model: wf.tilesShown
                            delegate: Item {
                                id: tl
                                required property var modelData
                                width: Math.floor((wf.cw - 2 * Theme.s3 - (Theme.threeBlacks && Theme.rose ? 2 * Theme.s3 : 0)) / 3); height: Theme.rose ? 52 : 40
                                // ROSE (PORT.md 3.1): a still plate, r 6
                                readonly property real rad: Theme.threeBlacks ? Theme.rIn : Theme.rPlate
                                BPool { id: tlPool; anchors.fill: parent; kind: "tile"; radius: 14; hover: tlHover.hovered }
                                HoverHandler { id: tlHover; enabled: col.bleed }
                                MatteWell { mx: col.mx; visible: Theme.rose && !col.bleed; anchors.fill: parent; radius: tl.rad; role: "raised"; edgeGain: Theme.threeBlacks && Theme.crystalCover ? Theme.tbEdgeUnderCrystal : 1 }   // 12-11: a RAISED black in the Deep tray (12-10: glass; was a RimLight plate)
                                SmoothRect { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r1; antialiasing: true
                                    color: Theme.soften(col.cT1, 0.045); border.width: Theme.hair; border.color: Theme.soften(col.cT1, 0.07) }
                                Column {
                                    visible: !Theme.rose
                                    x: Theme.s3; y: Theme.s2; width: parent.width - 2 * Theme.s3
                                    spacing: 0
                                    T { width: parent.width; text: tl.modelData.label; elide: Text.ElideRight; color: col.cT2
                                        font.pixelSize: Theme.tCaption; lineHeight: 13; font.capitalization: Font.AllUppercase
                                        font.letterSpacing: Theme.trackMicro }
                                    T { width: parent.width; text: tl.modelData.value; elide: Text.ElideRight; mono: true
                                        font.weight: Font.DemiBold; lineHeight: col.lhRow }
                                    T { width: parent.width; text: tl.modelData.sub; elide: Text.ElideRight; color: col.bSoft
                                        font.pixelSize: Theme.tCaption; lineHeight: 13 }
                                }
                                // ROSE: the name 14 high (tracked), then the reading 18 high with its note beside it
                                Item {
                                    visible: Theme.rose
                                    x: Theme.s4; y: Theme.s4; width: parent.width - 2 * Theme.s4; height: parent.height - Theme.s4
                                    T { width: parent.width; text: tl.modelData.label; elide: Text.ElideRight; color: col.cT2
                                        font.pixelSize: Theme.tCaption; lineHeight: 14; font.capitalization: Font.AllUppercase; font.letterSpacing: 1.2 }
                                    T { id: tlV; y: 18; width: Math.min(Math.ceil(implicitWidth), parent.width); text: tl.modelData.value; elide: Text.ElideRight; mono: false
                                        font.weight: Font.DemiBold; lineHeight: 18 }
                                    T { id: tlS; visible: tl.modelData.sub !== "" && tlV.width + Theme.s2 + implicitWidth <= parent.width; x: tlV.width + Theme.s2; y: col.onBase(tlV, tlS)
                                        width: Math.max(0, Math.min(Math.ceil(implicitWidth), parent.width - x)); text: tl.modelData.sub; elide: Text.ElideRight
                                        color: col.cT2; font.pixelSize: Theme.tCaption; lineHeight: 14 }
                                }
                                // 12-11 CRYSTAL OVER: each Right Now reading is a Raised black under its own crystal
                                CrystalCover { mx: col.mx; visible: Theme.rose && Theme.threeBlacks && Theme.crystalCover && !col.bleed; anchors.fill: parent; radius: tl.rad; sweepX: 0.18; sweepDepth: 0.42 }
                            }
                        }
                    }
                    }
                }

                // the ten-day face has no meter: the day's sunrise and sunset, as the meter's two ends
                Item {
                    visible: !Theme.rose && wf.sz > 0 && wf.rich && wf.week && (wf.v.detail.rise !== "" || wf.v.detail.set !== "")
                    width: parent.width; height: Theme.lhLabel
                    T { anchors.verticalCenter: parent.verticalCenter; text: wf.rich ? wf.v.detail.rise : ""
                        color: col.bSoft; font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel }
                    T { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: wf.rich ? wf.v.detail.set : ""; mono: !Theme.rose; color: Theme.rose ? col.bSoft : col.cT1; font.pixelSize: Theme.tLabel; lineHeight: Theme.lhLabel }
                }

                // no details to show (a host with no forecast detail): the old sun line
                Rectangle { visible: !wf.rich && !col.bleed; width: parent.width; height: Theme.hair
                    gradient: Gradient { orientation: Gradient.Horizontal   // card divider: seam → copper (ROSE: cobalt → violet → copper)
                        GradientStop { position: 0; color: Theme.rose ? Theme.soften(col.cPlat, 0) : Theme.soften(Theme.uiSeam, 0.30) }
                        GradientStop { position: Theme.rose ? 0.5 : 1; color: Theme.rose ? Theme.soften(col.cPlat, 0.16) : Theme.soften(Theme.weave, 0.42) }
                        GradientStop { position: 1; color: Theme.rose ? Theme.soften(col.cPlat, 0) : Theme.soften(Theme.weave, 0.42) } } }
                T { visible: !wf.rich; text: col.h("wxSun", ""); color: col.bSoft; font.pixelSize: Theme.tLabel }
                T { visible: !wf.compact && wf.sz > 0 && wf.rich; text: qsTr("Open-Meteo · US National Weather Service"); font.pixelSize: Theme.tCaption
                    lineHeight: 14; color: col.cT2 }
            }
        }
    }

    // ---- NOW PLAYING: source + state, the art, the track, the lyric line, the scrubber with a real readout,
    //      the transport, the queue peek and the other players (suxyn-widget-nowplaying, 2026-11-29) ----
    // Nothing here starts a process or reads a singleton: every value is a host key (see the NOW PLAYING
    // ENRICHMENT block in Widgets.qml), every press is a host call. The art is MediaArt (the media app's own
    // cover: rounded, with a generated sleeve while it loads or when the source has no cover).
    Component {
        id: playingFace
        Item {
            id: np
            readonly property int minH: 0
            readonly property int sz: col.sz("nowplaying")
            readonly property string headName: col.h("mpSource", "") !== "" ? col.h("mpSource", "") : qsTr("Now playing")
            readonly property real headR: np.has ? stateRow.width : 0
            implicitHeight: mpCol.implicitHeight + col.padTop + col.padCard
            readonly property bool has: col.h("mpHasPlayer", false)
            readonly property bool playing: col.h("mpPlaying", false)
            readonly property real lenSec: col.h("mpLenSec", 0)
            readonly property real posSec: col.h("mpPosSec", 0)
            readonly property bool timeline: np.lenSec > 0
            readonly property bool canSeek: col.h("mpCanSeek", false)
            readonly property var queue: col.h("mpQueue", [])
            readonly property var others: col.h("mpOthers", [])
            readonly property string repeatMode: col.h("mpRepeat", "Off")
            readonly property int artSize: np.sz === 0 ? 56 : (np.sz === 2 ? 116 : 76)
            // scrubbing: the groove follows the pointer while it is down; the seek is sent on release
            property bool scrubbing: false
            property real scrubFrac: 0
            readonly property real hoverFrac: seekArea.containsMouse && np.canSeek ? Math.max(0, Math.min(1, seekArea.mouseX / seekArea.width)) : -1
            readonly property real shownFrac: np.scrubbing ? np.scrubFrac : Math.max(0, col.h("mpFrac", 0))
            readonly property real probeFrac: np.scrubbing ? np.scrubFrac : np.hoverFrac
            function clock(sec) {
                var s = Math.max(0, Math.floor(sec)), m = Math.floor(s / 60), h = Math.floor(m / 60);
                function p(n) { return (n < 10 ? "0" : "") + n; }
                return h > 0 ? h + ":" + p(m % 60) + ":" + p(s % 60) : m + ":" + p(s % 60);
            }

            Column {
                id: mpCol
                x: col.padCard; y: col.padTop
                width: parent.width - 2 * col.padCard
                spacing: Theme.s4

                // source (which player), and whether it is playing
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; title: true; visible: !col.framed; width: parent.width - stateRow.width - Theme.s4; elide: Text.ElideRight
                        text: col.h("mpSource", "") !== "" ? col.h("mpSource", "") : qsTr("Now playing") }
                    Row {
                        id: stateRow
                        visible: np.has
                        anchors { right: parent.right; rightMargin: col.framed ? col.headIn - col.padCard : 0; verticalCenter: parent.verticalCenter }
                        spacing: Theme.s3
                        Rectangle { width: Theme.s3; height: Theme.s3; radius: width / 2; anchors.verticalCenter: parent.verticalCenter
                            color: np.playing ? col.hot : col.cT2 }
                        Label { renderType: Theme.textCrisp; text: np.playing ? qsTr("Playing") : qsTr("Paused"); color: np.playing ? col.hot : col.cT2 }
                    }
                }

                // art + track
                Item {
                    width: parent.width; height: np.artSize
                    BPool { width: np.artSize; height: np.artSize; kind: "deep" }
                    MediaArt {
                        id: artWell
                        mx: col.mx
                        bleed: col.bleed
                        width: np.artSize; height: np.artSize
                        radius: Theme.rose ? Theme.rIn : Theme.r1
                        art: col.h("mpArt", "")
                        seed: !np.has ? "" : (col.h("mpAlbum", "") !== "" ? col.h("mpAlbum", "") : col.h("mpTitle", ""))
                    }
                    Column {
                        anchors { left: artWell.right; leftMargin: Theme.s4; right: parent.right; verticalCenter: parent.verticalCenter }
                        spacing: 0
                        T { width: parent.width; text: col.h("mpTitle", ""); font.pixelSize: Theme.tHead; font.weight: Font.DemiBold
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight; lineHeight: 20 }
                        T { visible: text !== ""; width: parent.width; text: col.h("mpSub", ""); color: col.bSoft; elide: Text.ElideRight; lineHeight: col.lhRow }
                        T { visible: text !== ""; width: parent.width; text: col.h("mpAlbum", ""); font.pixelSize: Theme.tCaption; color: col.cT2; elide: Text.ElideRight; lineHeight: col.lhSub }
                        T { visible: !np.has; width: parent.width; text: qsTr("Nothing is playing right now."); font.pixelSize: Theme.tCaption; color: col.cT2; wrapMode: Text.Wrap }
                        Link { visible: !np.has; text: qsTr("Open Media"); onTapped: col.call("openApp", "nowplaying") }
                    }
                }

                // the line being sung, when synced lyrics are on and found
                Item {
                    visible: np.sz > 0 && np.has && col.h("mpLyric", "") !== ""
                    width: parent.width; height: Theme.lhLabel
                    NyxIcon { id: lyIcon; name: "music"; size: 12; color: col.hot; anchors.verticalCenter: parent.verticalCenter }
                    T { anchors { left: lyIcon.right; leftMargin: Theme.s4; right: parent.right; verticalCenter: parent.verticalCenter }
                        text: col.h("mpLyric", ""); font.italic: true; color: col.bSoft; font.pixelSize: Theme.tLabel; elide: Text.ElideRight }
                }

                // the scrubber: press / drag / release seeks (only where the player can seek); the readout
                // is elapsed, remaining and the whole length, and follows the pointer while it is over the bar
                Column {
                    visible: np.has
                    width: parent.width
                    spacing: 0
                    Item {
                        visible: np.timeline
                        width: parent.width; height: Theme.s6
                        Groove { id: mpBar; anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; heat: false; value: np.shownFrac
                            knob: col.bleed && np.canSeek && (np.scrubbing || np.hoverFrac >= 0) }
                        // the knob: only while the bar answers the pointer
                        // ROSE: the pearl thumb, lit from below
                        RosePearl { visible: Theme.rose && !col.bleed && np.canSeek && (np.scrubbing || np.hoverFrac >= 0)
                            hot: np.hoverFrac >= 0; held: np.scrubbing
                            x: Math.round(Math.max(0, Math.min(1, np.shownFrac)) * (parent.width - 16)); anchors.verticalCenter: parent.verticalCenter }
                        Rectangle {
                            visible: !Theme.rose && np.canSeek && (np.scrubbing || np.hoverFrac >= 0)
                            width: Theme.s5; height: Theme.s5; radius: width / 2
                            x: Math.round(Math.max(0, Math.min(1, np.shownFrac)) * (parent.width - width))
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.lookPale
                            border.width: Theme.hair; border.color: Theme.soften(Theme.void_, 0.5)
                        }
                        // a tick where the pointer is, so the target of a click is visible before it lands
                        Rectangle {
                            visible: np.canSeek && !np.scrubbing && np.hoverFrac >= 0
                            width: Theme.hair; height: Theme.s5
                            x: Theme.px(np.hoverFrac * (parent.width - Theme.hair))
                            anchors.verticalCenter: parent.verticalCenter
                            color: Theme.soften(col.bBase, Theme.aStrong)
                        }
                        MouseArea { id: seekArea; anchors.fill: parent; enabled: np.canSeek; hoverEnabled: true
                            acceptedButtons: Qt.LeftButton; cursorShape: Qt.PointingHandCursor
                            onPressed: function (m) { np.scrubFrac = Math.max(0, Math.min(1, m.x / width)); np.scrubbing = true; }
                            onPositionChanged: function (m) { if (pressed) np.scrubFrac = Math.max(0, Math.min(1, m.x / width)); }
                            onReleased: function (m) {
                                if (!np.scrubbing) return;
                                np.scrubbing = false;
                                col.call("mpSeek", Math.max(0, Math.min(1, m.x / width)));
                            }
                            onCanceled: np.scrubbing = false }
                    }
                    Item {
                        width: parent.width; height: Theme.lhLabel
                        // while the pointer is on the bar, the left reads the time it would seek to
                        T { anchors { left: parent.left; verticalCenter: parent.verticalCenter } mono: true; font.pixelSize: Theme.tLabel
                            color: np.probeFrac >= 0 ? col.hot : col.bSoft
                            text: np.timeline ? np.clock(np.probeFrac >= 0 ? np.probeFrac * np.lenSec : np.posSec) : (np.posSec > 0 ? np.clock(np.posSec) : "") }
                        T { visible: np.timeline; anchors.centerIn: parent; mono: true; font.pixelSize: Theme.tCaption; color: col.cT2
                            text: "\u2212" + np.clock(Math.max(0, np.lenSec - (np.probeFrac >= 0 ? np.probeFrac * np.lenSec : np.posSec))) }
                        T { visible: np.timeline; anchors { right: parent.right; verticalCenter: parent.verticalCenter } mono: true; font.pixelSize: Theme.tLabel; color: col.bSoft
                            text: np.clock(np.lenSec) }
                        T { visible: !np.timeline && np.posSec > 0; anchors { right: parent.right; verticalCenter: parent.verticalCenter } font.pixelSize: Theme.tCaption; color: col.cT2
                            text: qsTr("Stream, no length") }
                    }
                }

                // transport: repeat on the left, the three keys centred, Media on the right
                Item {
                    visible: np.has
                    // D4: the transport keys were on a 36 px grammar row; 32 still clears the keys' own target
                    width: parent.width; height: Theme.s9
                    readonly property int edgePull: Math.round((Theme.s9 - Theme.iconMenu) / 2) + Theme.s1
                    Item {
                        visible: np.has && col.h("mpCanRepeat", false)
                        anchors { left: parent.left; leftMargin: -parent.edgePull; verticalCenter: parent.verticalCenter }
                        width: Theme.s9; height: Theme.s9
                        IconKey { anchors.fill: parent; name: "refresh"; tip: np.repeatMode === "One" ? qsTr("Repeating this song") : np.repeatMode !== "Off" ? qsTr("Repeating all") : qsTr("Repeat"); tipSide: "above"; tipEnd: false; on: np.repeatMode !== "Off"; onTapped: col.call("mpCycleRepeat") }
                        T { visible: np.repeatMode === "One"; text: "1"; mono: true; font.pixelSize: Theme.tMicro; font.weight: Font.DemiBold; color: col.hot
                            anchors { right: parent.right; rightMargin: Theme.s2; top: parent.top; topMargin: Theme.s2 } }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        IconKey { visible: col.h("mpCanPrev", false); theme: true; name: "prev"; tip: qsTr("Previous"); tipSide: "above"; tipEnd: false; width: Theme.s9; height: Theme.s9; onTapped: col.call("mpPrev") }
                        IconKey { visible: col.h("mpCanToggle", false); theme: true; name: np.playing ? "pause" : "play"; glyph: 20; tip: np.playing ? qsTr("Pause") : qsTr("Play"); tipSide: "above"; tipEnd: false
                            round: true; lit: np.playing
                            width: Theme.s9; height: Theme.s9; onTapped: col.call("mpToggle") }
                        IconKey { visible: col.h("mpCanNext", false); theme: true; name: "next"; tip: qsTr("Next"); tipSide: "above"; tipEnd: false; width: Theme.s9; height: Theme.s9; onTapped: col.call("mpNext") }
                    }
                    IconKey { anchors { right: parent.right; rightMargin: -parent.edgePull; verticalCenter: parent.verticalCenter }
                        name: "list"; tip: qsTr("Open Media"); tipSide: "above"; width: Theme.s9; height: Theme.s9; onTapped: col.call("openApp", "nowplaying") }
                }

                // QUEUE PEEK: what is next, where the player says (the media app's own queue); otherwise
                // it says so plainly instead of leaving a blank
                Column {
                    visible: np.sz > 0 && np.has
                    width: parent.width
                    spacing: Theme.s2
                    Rectangle { width: parent.width; height: Theme.hair; color: Theme.rose ? "transparent" : Theme.soften(col.cT1, 0.07); RoseRule {} }
                    Item {
                        width: parent.width; height: Theme.lhLabel
                        Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Up next") }
                        T { visible: col.h("mpQueueKnown", false); anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            mono: true; font.pixelSize: Theme.tCaption; color: col.cT2
                            text: qsTr("%1 of %2").arg(col.h("mpQueuePos", 0)).arg(col.h("mpQueueCount", 0)) }
                    }
                    Repeater {
                        model: col.h("mpQueueKnown", false) ? np.queue : []
                        delegate: Item {
                            required property var modelData
                            required property int index
                            width: mpCol.width; height: col.rowTight - Theme.s1
                            T { width: Theme.s7; anchors.verticalCenter: parent.verticalCenter; mono: true; font.pixelSize: Theme.tCaption; color: col.cT2
                                text: String(col.h("mpQueuePos", 0) + 1 + parent.index) }
                            T { anchors { left: parent.left; leftMargin: Theme.s7; right: parent.right; verticalCenter: parent.verticalCenter }
                                text: parent.modelData.title; color: parent.index === 0 ? col.cT1 : col.bSoft; elide: Text.ElideRight }
                        }
                    }
                    T { visible: col.h("mpQueueKnown", false) && np.queue.length === 0; width: parent.width; font.pixelSize: Theme.tCaption; color: col.cT2
                        text: qsTr("That is the last track in the queue.") }
                    T { visible: !col.h("mpQueueKnown", false); width: parent.width; font.pixelSize: Theme.tCaption; color: col.cT2; wrapMode: Text.Wrap
                        text: col.h("mpSource", "") !== "" ? qsTr("%1 does not share its queue.").arg(col.h("mpSource", "")) : qsTr("This source does not share its queue.") }
                }

                // OTHER PLAYERS that are open; a press plays or pauses that one
                Column {
                    visible: np.sz > 0 && np.others.length > 0
                    width: parent.width
                    spacing: Theme.s2
                    Rectangle { width: parent.width; height: Theme.hair; color: Theme.rose ? "transparent" : Theme.soften(col.cT1, 0.07); RoseRule {} }
                    Item { width: parent.width; height: Theme.lhLabel; Label { renderType: Theme.textCrisp; anchors.verticalCenter: parent.verticalCenter; text: qsTr("Also open") } }
                    Repeater {
                        model: np.others
                        delegate: Item {
                            id: orow
                            required property var modelData
                            required property int index
                            width: mpCol.width; height: col.rowTight
                            BPool { anchors.fill: parent; kind: "none"; hover: oArea.containsMouse }
                            HoverWash { visible: !col.bleed; anchors.fill: parent; radius: Theme.rose ? Theme.rPlate : Theme.r1; rose: Theme.rose; hovered: oArea.containsMouse; pressed: oArea.pressed }
                            Glyph { id: oGl; name: orow.modelData.playing ? "pause" : "play"; size: 16; anchors { left: parent.left; leftMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                                opacity: oArea.containsMouse ? 1 : Theme.aFocus }
                            T { anchors { left: oGl.right; leftMargin: Theme.s4; right: parent.right; rightMargin: Theme.s3; verticalCenter: parent.verticalCenter }
                                elide: Text.ElideRight; font.pixelSize: Theme.tLabel
                                text: orow.modelData.name + (orow.modelData.title !== "" ? "  \u00b7  " + orow.modelData.title : "")
                                color: orow.modelData.playing ? col.cT1 : col.bSoft }
                            MouseArea { id: oArea; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton
                                cursorShape: Qt.PointingHandCursor; onClicked: col.call("mpToggleOther", orow.index) }
                        }
                    }
                }
            }
        }
    }

    // ---- PHOTOS (T-0259): one picture of the library a day (WidgetPhotos.qml, `photoDay` of the host), with its date in the
    //      frame's line and its place under it. A picture taller than it is wide keeps its shape and has its place beside it ----
    Component {
        id: photosFace
        Item {
            id: pf
            readonly property int minH: 0
            readonly property int sz: col.sz("photos")
            readonly property string headName: qsTr("Photos")
            readonly property real headR: pfDate.visible ? pfDate.width : 0
            readonly property var day: col.h("photoDay", null)
            readonly property string face: pf.day ? pf.day.face : "reading"
            readonly property bool has: pf.face === "read"
            readonly property string place: pf.has ? pf.day.place : ""
            readonly property real ratio: !pf.has ? 0 : pf.day.ratio > 0 ? pf.day.ratio : pfPic.ratio > 0 ? pfPic.ratio : 1.5
            readonly property bool tall: pf.has && pf.place !== "" && pf.ratio < 1
            readonly property int iw: pf.width - 2 * col.padCard
            readonly property int ih: pf.sz === 0 ? 120 : pf.sz === 2 ? pf.iw : 200
            readonly property int pw: pf.tall ? Math.min(pf.iw - 112, Math.round(pf.ih * Math.max(0.6, pf.ratio))) : pf.iw      // its place keeps 100 px
            implicitHeight: pfCol.implicitHeight + col.padTop + col.padCard
            Column {
                id: pfCol
                x: col.padCard; y: col.padTop
                width: pf.iw
                spacing: Theme.s4
                Item {
                    width: parent.width; height: Theme.lhLabel
                    Label { renderType: Theme.textCrisp; title: true; visible: !col.framed; textFormat: Text.PlainText; text: pf.headName }
                    T {
                        id: pfDate
                        visible: text !== ""
                        anchors { right: parent.right; rightMargin: col.framed ? col.headIn - col.padCard : 0; verticalCenter: parent.verticalCenter }
                        text: pf.has ? pf.day.date : ""
                        font.pixelSize: Theme.tLabel; color: col.cT2
                    }
                }
                Item {
                    width: parent.width; height: pf.ih
                    BPool { visible: !pf.has; anchors.fill: parent; kind: "deep" }
                    WidgetPicture {
                        id: pfPic
                        visible: pf.has
                        width: pf.pw; height: pf.ih
                        tl: Theme.rIn; tr: Theme.rIn; bl: Theme.rIn; br: Theme.rIn
                        path: pf.has ? pf.day.path : ""
                        onBroken: if (pf.day) pf.day.broken(pfPic.path)
                    }
                    T { visible: pf.tall; x: pf.pw + Theme.s5; y: pf.ih - height; width: parent.width - x; text: pf.place
                        font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; wrapMode: Text.Wrap; maximumLineCount: 4; elide: Text.ElideRight }
                    // no picture: its place, drawn in line, and why
                    Shape {
                        visible: !pf.has
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath { strokeColor: col.cT2; strokeWidth: 1.3; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                            PathPolyline { path: [[-63, 26], [-26, -12], [-3, 10], [16, -6], [63, 26]].map(function (q) { return Qt.point(pf.iw / 2 + q[0], pf.ih / 2 - 22 + q[1]); }) } }
                        ShapePath { strokeColor: col.cT2; strokeWidth: 1.3; fillColor: "transparent"
                            PathAngleArc { centerX: pf.iw / 2 + 26; centerY: pf.ih / 2 - 50; radiusX: 7; radiusY: 7; startAngle: 0; sweepAngle: 360 } }
                    }
                    T { visible: !pf.has; width: parent.width; y: Math.round(pf.ih / 2 + 22); horizontalAlignment: Text.AlignHCenter; color: col.cT1; elide: Text.ElideRight
                        text: pf.face === "empty" ? qsTr("A picture a day, from your own") : pf.face === "failed" ? qsTr("The pictures could not be read") : qsTr("Choosing the picture of the day") }
                    Link { visible: !pf.has && text !== ""; x: Math.round((parent.width - width) / 2); y: Math.round(pf.ih / 2 + 42)
                        text: pf.face === "empty" ? qsTr("Add pictures in Photos") : pf.face === "failed" ? qsTr("Open Photos to see why") : ""
                        onTapped: col.call("openApp", "photos") }
                }
                T { visible: !pf.tall && pf.place !== ""; width: parent.width; text: pf.place; font.pixelSize: Theme.tHead; font.weight: Font.DemiBold; lineHeight: 20; elide: Text.ElideRight }
            }
        }
    }
}
