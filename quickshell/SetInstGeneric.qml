// Nyxus Suxyn — SetInstGeneric: a page's summary (redesign build phase, 2026-11-28).
//
// This used to be the HERO INSTRUMENT that opened 52 of the 56 Settings pages: a lifted card with
// corner brackets, a row of jumbo read-outs in the wide display face ("1920x1080 · 144 Hz · 1x"),
// a ring gauge, a pip bar, a sparkline. The approved pages have no hero. They open on a section
// whose row says the same thing in the one row pattern (StSettingsDisplay: DISPLAYS, then
// "eDP-1 / Single display · 1920 x 1200 · 60 Hz" with a "Primary" chip).
//
// So this is now that: a section labelled with the instrument's `label`, holding ONE row -
// what it is (`live`), its figures run together as the caption, its `status` as the chip, and its
// pip bar or ring as the hairline meter. Every page that had a hero keeps every figure it showed;
// no page file changed. The sparkline is the one thing with no place in a row, and is not drawn.
import QtQuick
import QtQuick.Layouts
import "SetHeroArt.js" as Art

SetCard {
    id: gi

    // the instrument's contract, unchanged
    property string label: ""
    property string status: ""
    property int level: 0              // 0 ok · 1 warn · 2 hot · -1 quiet
    property string live: ""
    property string headline: ""
    property string subtitle: ""
    property var readouts: []
    property real pipFrac: -1
    property bool pipHot: false
    property string pipLeft: ""
    property string pipRight: ""
    property real ringFrac: -1
    property bool ringHot: false
    property string ringValue: ""
    property string ringUnit: ""
    property var spark: []
    property bool sparkHot: false
    // an instrument can name its own disc; otherwise the row takes the page's
    property string disc: ""
    property string icon: ""

    readonly property string figures: {
        var out = [];
        if (gi.ringValue !== "")
            out.push(gi.ringValue + (gi.ringUnit !== "" ? " " + gi.ringUnit : ""));
        var r = gi.readouts || [];
        for (var i = 0; i < r.length; i++) {
            if (!r[i]) continue;
            var v = String(r[i].value === undefined ? "" : r[i].value);
            if (v === "" || v === "—") continue;
            var u = r[i].unit === undefined ? "" : String(r[i].unit);
            out.push(String(r[i].label) + " " + v + (u !== "" ? " " + u.trim() : ""));
        }
        if (gi.subtitle !== "") out.push(gi.subtitle);
        return out.join(" · ");
    }

    // A page whose first section carries the same name as its summary ("Journal" over "Journal",
    // "This machine" over "This machine") would show one label twice; the summary then reads
    // "Overview". Judged once, when the page is built.
    // The summary row's NAME. The old hero showed a "live" value in large type; as a row title a
    // raw token reads badly ("settings", "polling", "udisks2", "weather.json", "xdg-mime"). When
    // the live value starts in lower case it is such a token or a status phrase: the row is then
    // named after its page and the value leads the caption. A proper name ("Hyprland",
    // "America/New_York", "Nyxus Suxyn") stays the title.
    property string pageTitle: ""
    property string pageBlurb: ""
    readonly property bool liveIsToken: gi.live !== "" && gi.live.charAt(0) === gi.live.charAt(0).toLowerCase()
                                        && gi.live.charAt(0) !== gi.live.charAt(0).toUpperCase()
    readonly property bool liveIsFiller: gi.live === "settings" || gi.live === "polling"
    property bool labelClashes: false
    Component.onCompleted: {
        var a = gi.parent;
        while (a) {
            if (a.setPageGlyph !== undefined) { gi.pageTitle = String(a.title || ""); gi.pageBlurb = String(a.blurb || ""); gi.pageKey = a.entry && a.entry.key ? String(a.entry.key) : ""; break; }
            a = a.parent;
        }
        var sibs = gi.parent ? gi.parent.children : [];
        for (var i = 0; i < sibs.length; i++) {
            var k = sibs[i];
            if (k && k !== gi && k.heading !== undefined
                    && String(k.heading).toUpperCase() === String(gi.label).toUpperCase() && gi.label !== "") {
                gi.labelClashes = true;
                break;
            }
        }
    }
    heading: Theme.mxBleed ? "" : gi.labelClashes ? qsTr("Overview") : gi.label
    bare: Theme.mxBleed

    // ══ settings-hub-1211: under black-from-the-glass the same facts open the page as its HERO (SetHero) ══
    // the drawing (`art`, or the page's own from SetHeroArt.js PAGE), the name large, the status chip, the figures as
    // reading tiles, the actions a page hands in. theme_bleed off = the one row below, exactly as it was.
    property string art: ""
    property var artState: ({})
    property Component artItem: null
    property string heroTitle: ""              // the page's own words for the top line ("" = worked out as the row does)
    property string heroSub: ""
    property var heroReads: null               // the page's own tiles; null = made from `readouts`, the pips, the ring and the spark
    property var menu: []
    property string note: ""
    property string problem: ""
    property bool busy: false
    property real pct: -1
    property string busyTitle: ""
    property string busySub: ""
    property var steps: []
    property int stepAt: 0
    property string foot: ""
    property Component heroActions: null       // the hero's action line (a Flow of SetButtons)
    property string pageKey: ""
    readonly property var madeReads: {
        var out = [], r = gi.readouts || [], i, v;
        if (gi.ringFrac >= 0)
            out.push({ label: gi.pageTitle !== "" && gi.label === "" ? gi.pageTitle : gi.label, value: gi.ringValue, unit: gi.ringUnit, frac: gi.ringFrac, dial: true, hot: gi.ringHot });
        if (gi.pipFrac >= 0)
            out.push({ label: qsTr("Used"), value: String(Math.round(100 * Math.max(0, Math.min(1, gi.pipFrac)))), unit: "%", frac: gi.pipFrac, hot: gi.pipHot, note: gi.pipLeft, corner: gi.pipRight });
        for (i = 0; i < r.length && out.length < 4; i++) {
            if (!r[i]) continue;
            v = r[i].value === undefined || r[i].value === null ? "" : String(r[i].value);
            var d = { label: String(r[i].label || ""), value: v, unit: r[i].unit === undefined ? "" : String(r[i].unit).trim(),
                      note: r[i].note || "", corner: r[i].corner || "", hot: r[i].level === 2 };
            if (r[i].frac !== undefined) d.frac = r[i].frac;
            if (r[i].dial) d.dial = true;
            if (r[i].pips) { d.pips = r[i].pips; d.pipsOn = r[i].pipsOn; }
            if (typeof r[i].go === "function") d.go = r[i].go;
            if (i === 0 && gi.spark && gi.spark.length > 1) d.spark = gi.spark;
            out.push(d);
        }
        return out;
    }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed
        visible: active
        sourceComponent: SetHero {
            art: gi.art !== "" ? gi.art : Art.forPage(gi.pageKey)
            artState: gi.artState
            artItem: gi.artItem
            title: gi.heroTitle !== "" ? gi.heroTitle : gi.headline !== "" ? gi.headline
                 : (gi.live !== "" && !gi.liveIsToken) ? gi.live : (gi.pageTitle !== "" ? gi.pageTitle : gi.label)
            status: gi.status
            statusTone: gi.level === 0 ? "ok" : gi.level < 0 ? "dim" : "hot"
            sub: gi.heroSub !== "" ? gi.heroSub : gi.subtitle !== "" ? gi.subtitle : gi.pageBlurb
            reads: gi.heroReads !== null ? gi.heroReads : gi.madeReads
            menu: gi.menu
            note: gi.note
            problem: gi.problem
            busy: gi.busy; pct: gi.pct; busyTitle: gi.busyTitle; busySub: gi.busySub; steps: gi.steps; stepAt: gi.stepAt; foot: gi.foot
            actionsItem: gi.heroActions
        }
    }

    SetRow {
        visible: available && !Theme.mxBleed
        disc: gi.disc
        icon: gi.icon
        title: gi.headline !== "" ? gi.headline
             : (gi.liveIsToken && gi.pageTitle !== "") ? gi.pageTitle
             : (gi.live !== "" ? gi.live : gi.label)
        // ONE plain phrase, as the approved status rows carry ("496 of 953 GiB used", "On · 1
        // connected"). It was the old hero's readout tiles strung together ("scanning · Paired 0 ·
        // Connected 0 · Visible Off · Nearby 4"), which the page verifier failed on seven pages as
        // a row of stamps. The page's own words win (`subtitle`); otherwise the live phrase, said
        // as a sentence; the single figures are on the rows below, where each has its own name.
        // The caption, in this order: the page's own words for it (`subtitle`); on a row with a
        // meter, WHAT the meter measures (its first reading, as the approved Storage row says
        // "687 / 953 GiB used"); otherwise the page's one-line description of itself (`blurb`, the
        // same kind of line the approved ROOMS rows carry: "Display, sound, notifications, power and
        // storage"); last, the live phrase.
        readonly property bool hasMeter: gi.pipFrac >= 0 || gi.ringFrac >= 0
        sub: {
            if (gi.subtitle !== "") return gi.subtitle;
            if (hasMeter) {
                if (gi.pipLeft !== "") return gi.pipLeft;
                var r = gi.readouts || [];
                for (var i = 0; i < r.length; i++) {
                    if (!r[i]) continue;
                    var v = String(r[i].value === undefined ? "" : r[i].value);
                    if (v === "" || v === "—") continue;
                    return String(r[i].label) + " " + v + (r[i].unit === undefined ? "" : " " + String(r[i].unit).trim());
                }
            }
            if (gi.pageBlurb !== "") return gi.pageBlurb;
            if (gi.headline === "" && gi.liveIsToken && gi.pageTitle !== "" && !gi.liveIsFiller
                    && gi.live.toLowerCase() !== gi.pageTitle.toLowerCase())
                return gi.live.charAt(0).toUpperCase() + gi.live.substring(1);
            return "";
        }
        // the meter's value, at the right, as the approved Storage row shows "72%"
        valueText: hasMeter ? Math.round(100 * Math.max(0, Math.min(1, gi.pipFrac >= 0 ? gi.pipFrac : gi.ringFrac))) + "%" : ""
        minH: 70
        chip: gi.status
        chipTone: gi.level === 0 ? "ok" : gi.level === 1 ? "warn" : gi.level === 2 ? "hot" : "dim"
        meter: gi.pipFrac >= 0 ? gi.pipFrac : (gi.ringFrac >= 0 ? gi.ringFrac : -1)
    }
}
