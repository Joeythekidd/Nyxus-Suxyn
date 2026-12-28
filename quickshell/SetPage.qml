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
import Quickshell
import QtQuick
import QtQuick.Layouts
import "SetIcons.js" as SetIcons
import "appkit/CornerArtPlaces.js" as CornerArtPlaces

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
    // page-hero (T-0109): a page that opens on a centerpiece stage of its own says so, and the shared page hero below
    // steps back to its plum hairline alone (one focal point per page, never two stacked).
    property bool ownStage: false

    // ══ THE PAGE HERO (T-0109, the owner: "pages need to have that centerpiece everywhere and in depth") ══
    // What every Settings page now opens with, printed on the window's own glass (no card and no pool of its own):
    //   a plum hairline across the head of the column · the page's glyph on a plum halo · the room and this page's
    //   place in it ("SYSTEM · 3 / 9") · the page's own one-line lead · what the page is doing right now.
    // A page that already opens on a stage of its own (a SetHero, or `ownStage`) keeps that as its one focal point:
    // there the strip steps aside and only the hairline is drawn, as the top light of that stage.
    // Nothing here is typed: the catalogue entry the window hands the page, the page's own `blurb`, and the window's
    // SetLive line for this page (the same words its tile carries on the section's landing page).
    readonly property var heroEntry: { var e = page["entry"]; return (e === undefined || e === null) ? null : e; }
    // The page brought a hero of its own: a SetHero in its body. Most pages hold theirs in a Loader, or inside the
    // SetInstGeneric they open with (a SetCard: the hero stands four levels in, among its rows), so a part of the
    // body is looked into five levels deep and no further.
    function holdsHero(it, depth) {
        if (!it)
            return false;
        if (it.isSetHero === true)
            return true;
        if (it.item !== undefined && it.item !== null && page.holdsHero(it.item, depth))
            return true;
        if (depth <= 0)
            return false;
        var k = it.children;
        for (var i = 0; k && i < k.length; i++)
            if (page.holdsHero(k[i], depth - 1))
                return true;
        return false;
    }
    // the part of the body that holds it (a page opens on it, so only the first eight parts are asked), or null
    readonly property Item heroCard: {
        var k = column.children;
        for (var i = 0; i < k.length && i < 8; i++)
            if (k[i] && k[i].visible && page.holdsHero(k[i], 5))
                return k[i];
        return null;
    }
    readonly property bool hasHero: page.heroCard !== null
    // what the page opens on: the stage it says it brings (`ownStage`: the first thing in its body), else its own hero
    readonly property Item stageCard: (page.ownStage || page.heroCard === null) ? page.firstCard : page.heroCard
    // T-0218: the stage wears the Board's frame (SetHero.qml), so it needs no light and no second line of the page's own
    readonly property bool stageFramed: Theme.mxBleed && (page.heroStrip || page.hasHero || page.ownStage)
    readonly property bool heroStrip: Theme.mxBleed && !page.ownStage && !page.hasHero && page.heroEntry !== null
    readonly property string heroGlyph: {
        var e = page.heroEntry;
        return e ? SetIcons.pick("", e.glyph, e.title, page.setPageGlyph) : page.setPageGlyph;
    }
    // this page's place among the pages of its room, in the catalogue's order: { at: 3, of: 9 } ; 0 of 0 = not known
    readonly property var heroPlace: {
        var e = page.heroEntry, out = { at: 0, of: 0 };
        if (!e || !e.cat)
            return out;
        var all = SettingsCatalog.inCategory(e.cat);
        for (var i = 0; i < all.length; i++)
            if (all[i].key === e.key)
                out.at = i + 1;
        out.of = out.at > 0 ? all.length : 0;
        return out;
    }
    readonly property string heroKicker: page.kinOf + (page.heroPlace.of > 1 ? "  ·  " + page.heroPlace.at + " / " + page.heroPlace.of : "")
    readonly property string heroLead: page.blurb !== "" ? page.blurb : (page.heroEntry && page.heroEntry.blurb ? String(page.heroEntry.blurb) : "")
    readonly property string heroLive: {
        var e = page.heroEntry;
        if (!e || !page.roomLive)
            return "";
        var line = page.roomLive.of(e.key);
        return line === undefined || line === null ? "" : String(line);
    }

    // ── THE SECTION LIGHT (T-0109) ───────────────────────────────────────────────────────────────
    // The section the pointer is over, or the one the keyboard is working in, is framed by a plum light: a line
    // down its left edge and a short hairline over its head. ONE light for the page; it slides to the next section
    // (Theme.durBase, so Reduce motion makes it a step). A section is a direct child of the page body.
    property Item focusCard: null
    function cardUnder(fy) {            // fy: a height in the column frame's own coordinates
        var yy = fy - column.y, k = column.children;
        for (var i = 0; i < k.length; i++) {
            var c = k[i];
            if (c && c.visible && c.height > 0 && yy >= c.y && yy < c.y + c.height)
                return c;
        }
        return null;
    }
    function cardOf(it) {               // the section an item of this page stands in, or null
        var p = it, guard = 0;
        while (p && p.parent !== column && guard++ < 64)
            p = p.parent;
        return (p && p.parent === column) ? p : null;
    }

    // THE PAGE'S OWN PIECE OF SKY: its row in appkit/CornerArtPlaces.js, by the page's key; a page without one has none.
    // (not `sky`: the Appearance page has a property of that name, and a page's own property would take this one's place)
    readonly property var skyRow: {
        var e = page.heroEntry, o = e ? CornerArtPlaces.PAGES[e.key] : undefined;
        return o !== undefined && SettingsStore.value("sky_art", true) !== false ? o : null;
    }
    readonly property Item skyItem: pageSky                // for tests: what was painted, and that it takes no pointer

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
    // T-0166: the icon of an app a page knows only by a name or a program (a notification's sender, a sound stream, a
    // stored permission): its desktop entry's. "" when no entry answers; SetAppIcon then shows the app's initial.
    function appIconFor(name) {
        var n = String(name || "");
        if (n === "" || n.length > 96) return "";
        var de = DesktopEntries.heuristicLookup(n);
        return de ? String(de.icon || "") : "";
    }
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
    Connections {
        target: page.Window.window
        ignoreUnknownSignals: true
        function onActiveFocusItemChanged() {
            var qw = page.Window.window;
            page.focusCard = page.cardOf(qw ? qw.activeFocusItem : null);
        }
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

        // the stage light: a faint plum light that falls from the hairline over the page's own stage and is gone by its
        // foot, so the hero stands in light on the glass (it is a light, not a fill: the glass shows through it).
        // Declared before the column, so it lies under everything the page draws.
        Rectangle {
            id: stageLight
            readonly property Item card: page.heroStrip ? null : page.stageCard
            visible: Theme.mxBleed && stageLight.card !== null && (page.hasHero || page.ownStage) && !page.stageFramed
            x: frame.x
            y: frame.y + column.y + (stageLight.card ? stageLight.card.y : 0)
            width: frame.width
            height: stageLight.card ? Math.min(stageLight.card.height, 260) : 0
            radius: Theme.r2
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, Theme.stageLightA) }      // T-0185: one number, Theme's
                GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            }
        }
        // the plum hairline: the top light of what the page opens with (the hero strip, or the page's own stage).
        // It fades out before the corners, so it never draws a second curve at a rounded card's corner.
        Rectangle {
            id: heroLine
            visible: Theme.mxBleed && frame.width > 0 && !page.stageFramed
            x: frame.x + Theme.s6
            y: frame.y + (page.heroStrip || page.stageCard === null ? 0 : column.y + page.stageCard.y)
            z: 2
            width: Math.max(0, frame.width - 2 * Theme.s6)
            height: 1
            opacity: heroHov.hovered || page.litCard !== null ? 0.95 : 0.62
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.9) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        // the section light: see THE SECTION LIGHT above
        Item {
            id: cardLight
            readonly property Item card: page.litCard
            property real restY: 0          // where it last stood, so it fades out in place
            property real restH: 0
            onCardChanged: if (cardLight.card) { cardLight.restY = cardLight.card.y; cardLight.restH = cardLight.card.height; }
            visible: Theme.mxBleed && cardLight.opacity > 0.01
            opacity: cardLight.card ? 1 : 0
            x: frame.x - Theme.s5
            y: frame.y + column.y + (cardLight.card ? cardLight.card.y : cardLight.restY)
            z: 2
            width: frame.width + Theme.s5
            height: cardLight.card ? cardLight.card.height : cardLight.restH
            Behavior on y { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
            Rectangle {                     // the line down the section's left edge, out in the gutter
                id: cardLightBar
                x: 0; y: Theme.s2
                width: 2; height: Math.max(0, parent.height - 2 * Theme.s2); radius: 1
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                    GradientStop { position: 0.18; color: Theme.soften(Theme.swaPlumLit, 0.85) }
                    GradientStop { position: 0.82; color: Theme.soften(Theme.swaPlumLit, 0.85) }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                }
            }
            Rectangle {                     // the hairline over its head: from the bar, fading out along the label
                id: cardLightHead
                x: Theme.s5; y: -Theme.s3
                width: Math.min(parent.width - Theme.s5, 280); height: 1
                visible: cardLight.card !== page.firstCard          // the first section has the page's own hairline
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0.7) }
                    GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                }
            }
        }

        // The piece of sky (T-0317, T-0319): a still picture behind the cards, in the column's upper right corner. It is part of
        // the page, so it scrolls with it. Nothing of it is drawn under a word, a picture, a drawing, a box or a control of the
        // page: the art looks the page over itself (`over`). Declared before the column and under it.
        AppCornerArt {
            id: pageSky
            z: -1
            place: page.skyRow
            over: page.skyRow ? frame : null
            width: Math.min(420, frame.width); height: 190
            x: frame.x + frame.width - width
        }

        ColumnLayout {
            id: frame
            // GRAMMAR s3: centred in the content area, pixel-snapped
            x: Math.max(page.gutter, Math.round((flick.width - width) / 2))
            y: Theme.s8          // the column starts one gutter under the header and scrolls with the page
            width: Math.max(0, Math.min(page.colMax, flick.width - 2 * page.gutter))
            spacing: Theme.s6

            // the pointer over the column: which section it is on (THE SECTION LIGHT). Passive: it takes nothing
            // from the rows under it.
            HoverHandler { id: frameHov }

            // ══ the page hero strip (T-0109): see THE PAGE HERO at the head of this file ══
            Item {
                id: pageHero
                Layout.fillWidth: true
                Layout.bottomMargin: Theme.s4          // breathing room before the first section
                visible: page.heroStrip
                implicitHeight: pageHero.headroom + Math.max(heroHalo.height, heroWords.implicitHeight) + Theme.s6
                Accessible.role: Accessible.Heading
                Accessible.name: page.heroKicker + (page.heroLead !== "" ? ". " + page.heroLead : "")
                                 + (page.heroLive !== "" ? ". " + page.heroLive : "")
                HoverHandler { id: heroHov }
                // T-0218: the strip is the page's first card, so it wears the Board's frame as every other page's does
                readonly property int headroom: 20 + Theme.s4
                readonly property int lead: Math.round(Theme.rPlate) + Theme.s4
                BoardFrame { anchors.fill: parent; capH: 20; title: qsTr("Overview") }

                // the page's glyph in a ring of the wine line; the ring wakes under the pointer
                Rectangle {
                    id: heroHalo
                    x: pageHero.lead; y: pageHero.headroom
                    width: 48; height: 48; radius: 24
                    color: Theme.soften(Theme.wineLine, 0)
                    border.width: 1
                    border.color: heroHov.hovered ? Theme.wineGraph : Theme.wineLine
                    scale: heroHov.hovered ? 1.04 : 1
                    Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                    Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                    SetGlyph {
                        mx: true
                        visible: !haloThing.real
                        anchors.centerIn: parent
                        size: 20
                        color: Theme.mbW
                        name: page.heroGlyph
                    }
                    // T-0166: a page about a real thing shows the thing's own icon there
                    SetDisc { id: haloThing; visible: haloThing.real; anchors.centerIn: parent; bare: true; size: 28; glyph: page.heroGlyph }
                }
                ColumnLayout {
                    id: heroWords
                    x: pageHero.lead + heroHalo.width + Theme.s6
                    y: pageHero.headroom
                    width: Math.max(0, pageHero.width - x - pageHero.lead - (heroPill.visible ? heroPill.width + Theme.s6 : 0))
                    spacing: Theme.s2
                    MbT {
                        Layout.fillWidth: true
                        px: 32; tone: 0
                        text: page.title
                        font.family: Theme.fUiTitle
                        font.weight: Font.Light
                        elide: Text.ElideRight
                    }
                    // the room, and this page's place in it
                    MbT {
                        id: heroKickerText
                        visible: text !== ""
                        Layout.fillWidth: true
                        px: 9.5; tone: 2; track: 0.28; caps: true
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                        text: page.heroKicker
                    }
                    // the page's own lead: the one line its catalogue entry carries
                    MbT {
                        id: heroLeadText
                        visible: text !== ""
                        Layout.fillWidth: true
                        px: 14; tone: 0
                        wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        text: page.heroLead
                    }
                }
                // what the page is doing right now: the live line of its tile, with a point of light
                Rectangle {
                    id: heroPill
                    visible: page.heroLive !== ""
                    anchors { right: parent.right; rightMargin: pageHero.lead }
                    y: pageHero.headroom + Math.round((heroHalo.height - height) / 2)
                    readonly property int most: Math.round(pageHero.width * 0.42)      // the lead keeps the rest of the line
                    width: heroPillRow.width + 2 * Theme.s5
                    height: 28; radius: 14
                    color: Theme.soften(Theme.wineLine, 0)
                    border.width: 1
                    border.color: heroHov.hovered ? Theme.wineGraph : Theme.wineLine
                    Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
                    Row {
                        id: heroPillRow
                        x: Theme.s5
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s3
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: Theme.swaOkMi
                        }
                        MbT {
                            id: heroLiveText
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(Math.ceil(implicitWidth), Math.max(0, heroPill.most - 2 * Theme.s5 - 6 - Theme.s3))
                            px: 11.5; tone: 1
                            elide: Text.ElideRight
                            text: page.heroLive
                        }
                    }
                }
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                // The approved pages open on their first section, with no intro line. The
                // sentence is still each page's `blurb` and is the caption of its row on the
                // section's landing page; it is shown here only to someone who has asked for
                // help text everywhere.
                // (page hero, T-0109: where the strip already says the lead, it is not said a second time)
                visible: page.blurb !== "" && Prefs.settingsHelp && !page.heroStrip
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
    // the section that wears the light: the one under the pointer, else the one the keyboard is in
    readonly property Item hoverCard: frameHov.hovered ? page.cardUnder(frameHov.point.position.y) : null
    readonly property Item litCard: page.hoverCard !== null ? page.hoverCard : page.focusCard
    readonly property Item firstCard: {
        var k = column.children;
        for (var i = 0; i < k.length; i++)
            if (k[i] && k[i].visible && k[i].height > 0)
                return k[i];
        return null;
    }
    readonly property string kinOf: { var e = page.heroEntry, c = e ? SettingsCatalog.category(e.cat) : null; return c ? c.title : ""; }   // (reads the entry through heroEntry: one safe read of it, the same answer)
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
