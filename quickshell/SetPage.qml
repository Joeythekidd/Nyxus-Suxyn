// Nyxus Suxyn — the settings PAGE scaffold.
//
// Every settings page is one of these, for the same reason every surface in
// the shell is a `Pane`: so the content sits in the same place, the scrolling
// behaves the same way, and a page does not silently invent its own margins.
//
//     SetPage {
//         title: "Printers & scanners"
//         blurb: "Discover printers, watch the queue, check ink"
//         SetCard { ... }
//         SetCard { ... }
//     }
//
// ══ TRK-4300 · ONE READABLE COLUMN (owner 2026-11-20, mockup approved) ══
// the owner: "look more normal of a setup, like normal as in Windows or Mac".
// Windows 11 Settings and macOS System Settings both stack a page's groups in
// ONE column of fixed reading width. The TRK-3215 masonry deal (two or three
// columns, cards re-parented between them as heights changed) is retired:
// it put related cards side by side in whatever order balanced the heights,
// so a page read differently at every window size. Cards now stack in the
// order the page declares them, capped at `colMax` and left-aligned on the
// same gutter as the window's header breadcrumb.
//
// The TITLE is drawn by the window now (the breadcrumb in `Settings.qml`'s
// header), so it is not repeated here; `title` is kept for API and for any
// host that wants it. The BLURB stays, as the one-line lead under the
// breadcrumb.
//
// Children go straight in. The alias targets a container this file declares
// nothing else into — see the warning in `Pane.qml` about a default-property
// alias that captures its own siblings and makes an item its own child.
import QtQuick
import QtQuick.Layouts
import "SetIcons.js" as SetIcons

Item {
    id: page

    property string title: ""
    property string blurb: ""

    // Kept so every card on the page can still inherit a category stop. The
    // page chrome itself is uncoloured.
    property real tone: 0.35
    readonly property color iceHairline: Theme.seamInk

    // Reading width of the column. Matches the window's header gutter.
    property int colMax: Theme.wColumn   // GRAMMAR s3
    property int gutter: Theme.s9
    property var roomLive: null          // the window's SetLive (settings-hub-1211): what every page is doing, for the tiles at the foot

    default property alias body: column.data

    // Redesign build phase 2026-11-28. The glyph of the section this page belongs to: a row
    // that has no icon of its own takes it (SetRow walks up to here), so every row on the
    // page carries a disc and none is left bare. `entry` is the catalog entry the page
    // files declare; a page opened without one gets the gear.
    readonly property string setPageGlyph: {
        var e = page.entry;
        if (e === undefined || e === null) return "gear";
        if (e.cat !== undefined && SetIcons.CATEGORY_GLYPH[e.cat] !== undefined)
            return SetIcons.CATEGORY_GLYPH[e.cat];
        return "gear";
    }

    // Emitted each time the Settings window is shown again while this page is
    // still loaded (the window keeps its page across close and reopen). A page
    // that reads the system handles it with `onReshown: { probe.running = true; }`
    // so it never shows an answer from before the setting changed elsewhere.
    signal reshown()
    Connections {
        target: page.Window.window
        ignoreUnknownSignals: true
        function onVisibleChanged() {
            if (page.Window.window && page.Window.window.visible)
                page.reshown();
        }
    }

    // ── PLAIN-WORDS FAILURE NOTES (fix-settings, 2026-11-27) ─────────────
    // A command a page runs that fails must say so in the page, in plain
    // words, instead of leaving a blank list or a spinner. A Process adds
    //     onExited: function (code) { page.track(code, qsTr("Could not ...")); }
    // and the note shows at the top of the page until a later run of the same
    // command succeeds (then it clears itself). Same wording rules as the
    // Power and Services pages: say what could not be done, not an exit code.
    property var failNotes: []
    function fail(msg) {
        if (page.failNotes.indexOf(msg) < 0)
            page.failNotes = page.failNotes.concat([msg]);
    }
    function clearFail(msg) {
        if (page.failNotes.indexOf(msg) >= 0)
            page.failNotes = page.failNotes.filter(function (x) { return x !== msg; });
    }
    function track(code, msg) {
        if (code !== 0) page.fail(msg); else page.clearFail(msg);
    }

    // Reported upward so the window can show a scroll position; a page that
    // does not overflow reports 0.
    readonly property real scrollFraction:
        flick.contentHeight <= flick.height ? 0
        : Math.max(0, Math.min(1, flick.contentY
                                  / (flick.contentHeight - flick.height)))

    // KEYBOARD (M-40): Tab / Shift+Tab into a control that is scrolled out of view brings it into view, so the focus
    // ring is never off-screen. Does nothing for focus outside this page's scroll area (nav, search, header).
    function revealFocus() {
        var qw = page.Window.window;
        page.reveal(qw ? qw.activeFocusItem : null);
    }
    // Scroll the page just enough to bring `it` (any item on this page) into view: a button that opens or fills
    // something further down / up calls Qt.callLater(page.reveal, thatCard) (PRP-0050: Recovery's "Get files back…"
    // and "Restore…" asked for this and it did not exist). An item that is not on this page's scroll area is left
    // alone. A card taller than the view shows its top. Returns true when the item is on the page.
    // An item inside an INNER scroller (a report's text, a list, a grid) is shown only as far as that scroller's box
    // lets it be seen: its rect is clipped to every inner box on the way up, and an item scrolled wholly out of a box is
    // shown by that box. Following the bare item threw the whole panel off screen once the inner list was scrolled (its
    // top lay thousands of px above the box; T-0039 Stage 1: click into a scrolled crash report), and a row of a tall list
    // that does not scroll is still followed to the row itself.
    function reveal(it) {
        if (!it) return false;
        var p = it, inside = false, boxes = [];
        while (p) {
            if (p === flick.contentItem) { inside = true; break; }
            if (p !== flick && page.isScroller(p)) boxes.push(p);        // innermost first
            p = p.parent;
        }
        if (!inside) return false;
        var top = it.mapToItem(flick.contentItem, 0, 0).y, bot = top + it.height;
        for (var i = 0; i < boxes.length; i++) {
            var bt = boxes[i].mapToItem(flick.contentItem, 0, 0).y, bb = bt + boxes[i].height;
            top = Math.max(top, bt); bot = Math.min(bot, bb);
            if (bot <= top) { top = bt; bot = bb; }                       // scrolled out of this box: show the box
        }
        var h = bot - top, m = Theme.s6;
        var maxY = Math.max(0, flick.contentHeight - flick.height);
        if (top - m < flick.contentY || h + 2 * m > flick.height) flick.contentY = Math.max(0, Math.min(maxY, top - m));
        else if (top + h + m > flick.contentY + flick.height)
            flick.contentY = Math.min(maxY, top + h + m - flick.height);
        return true;
    }
    // a Flickable (ListView / GridView / Flickable): it scrolls its own content
    function isScroller(o) {
        return !!o && o.contentY !== undefined && o.flickableDirection !== undefined && o.contentItem !== undefined;
    }
    Connections {
        target: page.Window.window
        ignoreUnknownSignals: true
        function onActiveFocusItemChanged() { page.revealFocus(); }
    }

    Flickable {
        id: flick
        ScrollRail { flick: flick }   // WIP-332
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: frame.implicitHeight + 2 * Theme.s8
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: 3500

        ColumnLayout {
            id: frame
            // GRAMMAR s3: centred in the content area, pixel-snapped
            x: Math.max(page.gutter, Math.round((flick.width - width) / 2))
            y: Theme.s8          // the column starts one gutter under the header and scrolls with the page
            width: Math.max(0, Math.min(page.colMax, flick.width - 2 * page.gutter))
            spacing: Theme.s6

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                // The approved pages open on their first section, with no intro line. The
                // sentence is still each page's `blurb` and is the caption of its row on the
                // section's landing page; it is shown here only to someone who has asked for
                // help text everywhere.
                visible: page.blurb !== "" && Prefs.settingsHelp
                text: page.blurb
                color: Theme.mxBleed ? Theme.mbT3 : Theme.textLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: page.failNotes.length > 0
                text: page.failNotes.join("\n")
                color: Theme.mxBleed ? Theme.mbW : Theme.warnMi     // 12-11 bleed: a warning is white, never amber
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
                Accessible.role: Accessible.AlertMessage
                Accessible.name: text
            }

            ColumnLayout {
                id: column
                Layout.fillWidth: true
                // GRAMMAR s2: s9 between major sections of a column. s7 (20) is
                // allowed INSIDE a control, never as section rhythm - and this
                // is the section rhythm for every Settings page.
                spacing: Theme.s9
            }

            // WHERE NEXT (settings-hub-1211, the owner 12-12: no unused room). What Windows and macOS end a page with: the other pages
            // of the same section, each with what it is doing now. Black glass only; a section of one page has none.
            Loader {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s9 - Theme.s6
                active: Theme.mxBleed && page.kin.length > 0; visible: active
                sourceComponent: SetCard {
                    heading: qsTr("Also in %1").arg(page.kinOf); bare: true
                    GridLayout {
                        id: kinGrid
                        readonly property int fit: Math.max(1, Math.min(4, Math.floor((frame.width + 14) / (250 * Theme.typeScale + 14))))
                        Layout.fillWidth: true
                        columns: Math.min(page.kin.length, kinGrid.fit); columnSpacing: Theme.s5; rowSpacing: Theme.s5
                        Repeater {
                            model: page.kin.slice(0, kinGrid.fit === 1 ? 2 : kinGrid.fit)
                            delegate: SetNavTile {
                                id: kt
                                required property var modelData
                                columns: kinGrid.columns
                                glyph: SetIcons.pick("", kt.modelData.glyph, kt.modelData.title, page.setPageGlyph)
                                title: kt.modelData.title
                                line: page.roomLive ? page.roomLive.of(kt.modelData.key) : ""
                                blurb: kt.modelData.blurb
                                onActivated: Bus.openSettings(kt.modelData.key)
                            }
                        }
                    }
                }
            }
        }
    }
    readonly property string kinOf: { var c = page.entry ? SettingsCatalog.category(page.entry.cat) : null; return c ? c.title : ""; }
    // the neighbours of this page: its own group first, then the rest of the section
    readonly property var kin: {
        var e = page.entry; if (!Theme.mxBleed || !e || !e.cat) return [];
        var s = SettingsCatalog.sectionsOf(e.cat), near = [], far = [];
        for (var i = 0; i < s.length; i++) {
            var mine = s[i].pages.some(function (p) { return p.key === e.key; });
            for (var j = 0; j < s[i].pages.length; j++) if (s[i].pages[j].key !== e.key) (mine ? near : far).push(s[i].pages[j]);
        }
        // start after this page, so a walk along the section does not keep showing its first two
        var order = []; s.forEach(function (x) { x.pages.forEach(function (p) { order.push(p.key); }); });
        var at = order.indexOf(e.key), after = near.filter(function (p) { return order.indexOf(p.key) > at; }), before = near.filter(function (p) { return order.indexOf(p.key) < at; });
        return after.concat(before).concat(far);
    }
}
