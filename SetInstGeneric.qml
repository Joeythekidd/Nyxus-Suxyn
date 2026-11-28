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
    property bool labelClashes: false
    Component.onCompleted: {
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
    heading: gi.labelClashes ? qsTr("Overview") : gi.label

    SetRow {
        disc: gi.disc
        icon: gi.icon
        title: gi.headline !== "" ? gi.headline : (gi.live !== "" ? gi.live : gi.label)
        sub: gi.figures
        chip: gi.status
        chipTone: gi.level === 0 ? "ok" : gi.level === 1 ? "warn" : gi.level === 2 ? "hot" : "dim"
        meter: gi.pipFrac >= 0 ? gi.pipFrac : (gi.ringFrac >= 0 ? gi.ringFrac : -1)
    }
}
