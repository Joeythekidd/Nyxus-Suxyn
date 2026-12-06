// LayoutAuditTest - HARNESS ONLY (lane 1). Deliberately BROKEN Settings rows, each next to a good one,
// and what SetRow.layoutFaults() says about each. Run once with the OLD SetRow (before the rewrite) and
// once with the NEW one: "PV-AUDIT <row> | <faults>" is printed either way; the PV-TEST lines assert the
// NEW behaviour (a broken row must report a fault, a good row must report none), so on the OLD SetRow
// they FAIL exactly where the old check was blind.
import QtQuick
import QtQuick.Layouts
import QtTest

PreviewKit {
    id: kit
    name: "LayoutAuditTest - broken rows"
    StandInWindow {}
    readonly property string longCap: "Firewall on · Encrypted volume present · Secure Boot: firmware reports it is on · and a fourth part"
    Item {
        id: stage; x: 80; y: 60; width: 1420; height: 900
        ColumnLayout {
            id: col
            width: 680; spacing: Theme.s2
            // 0 a good row: value, chip, switch, chevron
            SetRow { id: good; title: "Storage"; sub: "496 of 953 GiB used"; valueText: "52%"; chip: "On"; chipTone: "ok"; navigates: true; meter: 0.52
                SetSwitch { checked: true } }
            // 1 a trailing control drawn one row LOW (its box is in the slot, its drawing 64 px below)
            SetRow { id: lowCtl; title: "Rename"; sub: "nyx-cosmic"
                Item { width: 60; height: 20; Rectangle { y: 64; width: 60; height: 20; radius: 10; color: Theme.soften(Theme.accent, Theme.aStrong) } } }
            // 2 the row under it (the low control lands on this card)
            SetRow { id: victim; title: "Updates"; sub: "Up to date" }
            // 3 a caption that runs past its card (a lead text that does not elide)
            SetRow { id: capOver; title: "Protection"
                lead: Text { renderType: Theme.textCrisp; y: 30; text: kit.longCap + " " + kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption + 1 } }
            // 4 a meter wider than its row (the bar drawn from a small slot box)
            SetRow { id: meterOver; title: "Storage bar"; sub: "the bar is wider than the row"
                Item { width: 120; height: 8; Rectangle { x: -420; width: 1000; height: 4; radius: 2; color: Theme.soften(Theme.accent, 0.95) } } }
            // 5 a row whose caption is cut, for the hover tip
            SetRow { id: tipRow; title: "Protection (hover)"; sub: kit.longCap + " " + kit.longCap; navigates: true; chevron: false; chip: "1 of 3 on"; chipTone: "warn" }
            // 6 the row the tip lands on
            SetRow { id: under; title: "Storage (under the tip)"; sub: "496 of 953 GiB used"; valueText: "52%" }
            // 7 a good row with only a title
            SetRow { id: plain; title: "Computer name"; valueText: "nyx-cosmic" }
            // 8 a row covered by something that is no row's (a section chip placed over it)
            SetRow { id: covered; title: "Wi-Fi"; sub: "HomeNet"; chip: "On"; chipTone: "ok" }
        }
        // (d) a summary chip that is not part of any row, drawn over row 8
        SetChip { id: stray; z: 5; text: "Connected"; tone: "ok"; x: 300; y: covered.y + 8 }
    }
    TestCase { id: tc; name: "layoutaudit"; when: false }
    function say(ok, what) { console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function dumpTexts(it, d) {
        if (!it || d > 5) return;
        if (it.truncated !== undefined) console.log("PV: text '" + String(it.text).substring(0, 20) + "' w=" + Math.round(it.width) + " painted=" + Math.round(it.paintedWidth) + " truncated=" + it.truncated + " visible=" + it.visible);
        for (var i = 0; i < it.children.length; i++) kit.dumpTexts(it.children[i], d + 1);
    }
    function findTip(it, d) {
        if (!it || d > 6) return null;
        if (it.ownerRow === tipRow) return it;
        for (var i = 0; i < it.children.length; i++) { var t = kit.findTip(it.children[i], d + 1); if (t) return t; }
        return null;
    }
    function audit(r) { var f = typeof r.layoutFaults === "function" ? r.layoutFaults() : "(no layoutFaults)"; console.log("PV-AUDIT " + r.title + " | " + (f === "" ? "(no faults)" : f)); return f; }
    Timer {
        interval: 2500; running: true
        onTriggered: {
            try {
                kit.say(kit.audit(good) === "", "a good row (value, chip, switch, meter) reports no fault");
                kit.say(kit.audit(plain) === "", "a good title-only row reports no fault");
                var fv = kit.audit(victim);
                kit.say(fv.indexOf("of the row 'Rename' lies over this row's card") >= 0,
                        "the row under another row's stray part reports it too (seen even if that row is never audited)");
                var f1 = kit.audit(lowCtl);
                kit.say(f1.indexOf("outside its row") >= 0 && f1.indexOf("Updates") >= 0 && f1.indexOf("centred") >= 0,
                        "a trailing control drawn one row low: outside its card, over the next card, not centred on its row");
                var f3 = kit.audit(capOver);
                kit.say(f3.indexOf("outside its row") >= 0 && f3.indexOf("text") >= 0, "a caption painted past its card is reported");
                var f4 = kit.audit(meterOver);
                kit.say(f4.indexOf("outside its row") >= 0, "a meter wider than its row is reported");
                kit.say(kit.audit(tipRow) === "", "the cut-caption row with the pointer away: no fault");
                var f8 = kit.audit(covered);
                kit.say(f8.indexOf("not part of any row") >= 0, "a chip that is no row's, drawn over a row, is reported on that row");
                if (typeof good.layoutPending === "function") {
                    var pend = good.layoutPending();
                    kit.say(pend === "", "a settled row has nothing pending, got '" + pend + "'");
                }
                // last, and left open for the picture: the pointer rests on the cut-caption row
                var c = tipRow.mapToItem(stage, tipRow.width * 0.3, tipRow.height / 2);
                tc.mouseMove(stage, c.x, c.y); tc.wait(1200);
                var tipItem = kit.findTip(kit.Window.window.contentItem, 0);
                console.log("PV: tip debug hot=" + tipRow.hot + " shown=" + (tipItem ? tipItem.shown : "-") + " parent=" + (tipItem ? tipItem.parent : "-") + " cap=" + tipRow.caption.length + "/" + tipRow.fullCaption.length);
                kit.say(tipItem !== null && tipItem.visible, "the hover tip SHOWS after 650 ms on a cut caption (it never did), visible=" + (tipItem ? tipItem.visible : "no tip"));
                kit.say(tipItem !== null && tipItem.parent !== tipRow, "the tip is a detached popup on the window layer, not a card hung in the row");
                var tb = tipItem ? tipItem.mapToItem(stage, 0, 0) : null, rb = tipRow.mapToItem(stage, 0, 0);
                var clear = tb !== null && (tb.y >= rb.y + tipRow.height || tb.y + tipItem.height <= rb.y);
                kit.say(clear, "the tip sits CLEAR of the row it describes (tip y " + (tb ? Math.round(tb.y) + ".." + Math.round(tb.y + tipItem.height) : "-") + ", row " + Math.round(rb.y) + ".." + Math.round(rb.y + tipRow.height) + ")");
                var f5 = kit.audit(tipRow);
                kit.say(f5 === "", "the tip is not drawn on its own row, got '" + f5 + "'");
                var fu = kit.audit(under);
                kit.say(fu.indexOf("not part of any row") >= 0, "the row under the open tip REPORTS it (no skip: a popup over a row is said), got '" + fu.substring(0, 90) + "'");
                kit.say(String(tipRow.layoutPending()).indexOf("tooltip is open") >= 0, "pending() says a tooltip is open, got '" + tipRow.layoutPending() + "'");
                tc.mouseClick(stage, c.x, c.y, Qt.RightButton); tc.wait(200);
                kit.say(!tipItem.visible, "a click on the row closes the tip");
                tc.mouseMove(stage, c.x + 3, c.y); tc.wait(50); tc.mouseMove(stage, c.x, c.y); tc.wait(1100);
                kit.say(tipItem.visible, "it opens again after a rest");
                tc.mouseMove(stage, 5, 5); tc.wait(300);
                kit.say(tipItem !== null && !tipItem.visible, "the tip goes when the pointer leaves the row");
                tc.mouseMove(stage, c.x, c.y); tc.wait(1200);   // and back, for the picture
            } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
            console.log("PV-TEST END");
        }
    }
}
