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
    readonly property color iceHairline: Theme.lookSeam

    // Reading width of the column. Matches the window's header gutter.
    property int colMax: Theme.wColumn   // GRAMMAR s3
    property int gutter: Theme.s9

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
    // Q-010: back to the top of the page (Display jumps to its "Keep these display settings?" card,
    // which sits under the list of screens, the moment a change is applied from further down).
    function scrollToTop() { flick.contentY = 0; }

    readonly property real scrollFraction:
        flick.contentHeight <= flick.height ? 0
        : Math.max(0, Math.min(1, flick.contentY
                                  / (flick.contentHeight - flick.height)))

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
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
            }

            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: page.failNotes.length > 0
                text: page.failNotes.join("\n")
                color: Theme.warn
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
        }
    }
}
