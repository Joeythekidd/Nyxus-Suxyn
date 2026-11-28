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
        id: stage; x: 400; y: 60; width: 680; height: 900
        ColumnLayout {
            id: col
            width: parent.width; spacing: Theme.s2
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
                lead: Text { y: 30; text: kit.longCap + " " + kit.longCap; color: Theme.textMuted; font.pixelSize: Theme.tCaption + 1 } }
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
                var tipItem = null;
                for (var i = 0; i < tipRow.children.length; i++) if (tipRow.children[i].shown !== undefined) tipItem = tipRow.children[i];
                console.log("PV: tip row hovered=" + tipRow.hot + " tip shown by its own timer=" + (tipItem ? tipItem.shown : "no tip item")
                            + " visible=" + (tipItem ? tipItem.visible : "-"));
                // SetRow's own timer never leaves the tip up (see the hand-back); open it by hand to prove the check sees it
                if (tipItem && !tipItem.visible) { tipItem.shown = true; tc.wait(200); console.log("PV: tip opened by the test, visible=" + tipItem.visible); }
                var f5 = kit.audit(tipRow);
                kit.say(f5.indexOf("outside its row") >= 0 && f5.indexOf("Storage (under the tip)") >= 0,
                        "the hover tip open: the row's tip card lies outside it and over the next row");
            } catch (e) { console.log("PV-TEST FAIL exception " + e + " @" + e.lineNumber); }
            console.log("PV-TEST END");
        }
    }
}
