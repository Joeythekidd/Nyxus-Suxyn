// MenuSafeTest - HARNESS ONLY (popups-safety). The REAL MenuCard.qml + MenuModel.js, driven by real
// pointer events (QtTest mouseClick / mouseDoubleClickSequence) and by handleKey exactly as
// ContextMenu.qml calls it (key, text, modifiers, event.isAutoRepeat).
// PV_VIEW picks the section: "i1" double-click / held key / IPC door, "i2" flag robustness,
// "i3" trail path, "" or "all" = every section. Nothing here runs a command: actions set kit.got.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "popups-safety: REAL MenuCard confirm guards (" + (Quickshell.env("PV_VIEW") || "all") + ")"
    sceneW: 900; sceneH: 1000
    property string got: ""
    readonly property string view: Quickshell.env("PV_VIEW") || "all"
    function mk(label, extra) {
        var e = { label: label, danger: true, action: function () { kit.got = label; } };
        for (var k in extra) e[k] = extra[k];
        return e;
    }
    MenuCard {
        id: card; x: 300; y: 20; hostX: 300; hostY: 20; boundsW: 900; boundsFloor: 1000
        title: "danger rows"
        entries: [
            { label: "Open", action: function () { kit.got = "Open"; } },
            kit.mk("Uninstall", {}), kit.mk("Format", {}), kit.mk("Supprimer définitivement", {}), kit.mk("永久删除", {}),
            kit.mk("Kill", { confirm: true, danger: false }),
            kit.mk("Move to Trash", { confirm: false, why: "recoverable" }),
            kit.mk("Trash no reason", { confirm: false }),
            kit.mk("Trash bad reason", { confirm: false, why: "because" }),
            kit.mk("Erase string flag", { danger: "true" }),
            kit.mk("Erase number flag", { danger: 1 }),
            kit.mk("Confirm string false", { confirm: "false" }),
            { label: "More", items: [ kit.mk("Wipe disk", {}), { label: "Nothing", action: function () { kit.got = "Nothing"; } } ] },
            { label: "Window A", action: function () { kit.got = "raise A"; },
              trail: { glyph: "✕", tip: "Close", action: function () { kit.got = "TRAIL close A"; } } },
            { label: "Window B", action: function () { kit.got = "raise B"; },
              trail: { glyph: "✕", tip: "Delete B", danger: true, action: function () { kit.got = "TRAIL delete B"; } } }
        ]
        onPicked: function (e) { if (e.action) e.action(); }
        onTrailPicked: function (e) { if (e.trail && e.trail.action) e.trail.action(); }
    }
    TestCase { id: tc; name: "m"; when: false }
    property int fails: 0
    function say(ok, what) { if (!ok) kit.fails++; console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function info(what) { console.log("PV-TEST INFO " + what); }
    function idx(label) { for (var i = 0; i < card.rows.length; i++) if (card.rows[i].label === label) return i; return -1; }
    function rowPt(i) { var r = card.rowItem(i); return r.mapToItem(kit, r.width * 0.4, r.height / 2); }
    function trailPt(i) { var r = card.rowItem(i); return r.mapToItem(kit, r.width - Theme.s2 - Theme.s8 / 2, r.height / 2); }
    readonly property int dbl: Math.max(400, Qt.styleHints.mouseDoubleClickInterval)
    function pause() { tc.wait(kit.dbl + 120); }          // a deliberate second press: longer than a double-click
    function reset() { kit.got = ""; card.disarm(); card.currentIndex = -1; tc.wait(20); }
    function enter(rep) { return card.handleKey(Qt.Key_Return, "", 0, rep === true); }
    function on(s) { return kit.view === "all" || kit.view === s; }

    Timer { interval: 1500; running: true; onTriggered: {
        try {
        kit.info("double-click interval used: " + kit.dbl + " ms (styleHints " + Qt.styleHints.mouseDoubleClickInterval + ")");
        if (kit.on("i1")) {
            var labels = ["Uninstall", "Format", "Supprimer définitivement", "永久删除", "Kill"];
            for (var j = 0; j < labels.length; j++) {
                var L = labels[j], i = kit.idx(L), P = kit.rowPt(i);
                // pointer: click arms; an immediate second click is refused; a later click acts
                kit.reset(); tc.mouseClick(kit, P.x, P.y); tc.wait(30);
                kit.say(kit.got === "" && card.armedIndex === i, L + ": click 1 only arms");
                tc.mouseClick(kit, P.x, P.y); tc.wait(30);
                kit.say(kit.got === "" && card.armedIndex === i, L + ": click 2 inside the double-click interval is refused, still armed");
                kit.pause(); tc.mouseClick(kit, P.x, P.y); tc.wait(30);
                kit.say(kit.got === L, L + ": a separate click after the interval acts (got '" + kit.got + "')");
                // ONE double-click never acts
                kit.reset(); tc.mouseDoubleClickSequence(kit, P.x, P.y); tc.wait(60);
                kit.say(kit.got === "" && card.armedIndex === i, L + ": ONE double-click only arms (got '" + kit.got + "')");
                // a triple-click never acts either (each quick press restarts the wait)
                kit.reset(); tc.mouseClick(kit, P.x, P.y); tc.wait(Math.round(kit.dbl * 0.6)); tc.mouseClick(kit, P.x, P.y);
                tc.wait(Math.round(kit.dbl * 0.6)); tc.mouseClick(kit, P.x, P.y); tc.wait(30);
                kit.say(kit.got === "", L + ": three clicks each " + Math.round(kit.dbl * 0.6) + " ms apart never act (got '" + kit.got + "')");
                // keyboard: Enter, Enter at once -> refused; Enter after the interval acts
                kit.reset(); card.currentIndex = i; kit.enter(); kit.enter();
                kit.say(kit.got === "" && card.armedIndex === i, L + ": Enter, Enter at once: refused");
                kit.pause(); kit.enter();
                kit.say(kit.got === L, L + ": Enter after the interval acts (got '" + kit.got + "')");
                // Space the same
                kit.reset(); card.currentIndex = i; card.handleKey(Qt.Key_Space, " ", 0, false); card.handleKey(Qt.Key_Space, " ", 0, false);
                kit.say(kit.got === "", L + ": Space, Space at once: refused");
                kit.pause(); card.handleKey(Qt.Key_Space, " ", 0, false);
                kit.say(kit.got === L, L + ": Space after the interval acts (got '" + kit.got + "')");
            }
            // HELD Enter: the first press arms, the repeats (isAutoRepeat) never confirm - over 2 s
            var F = kit.idx("Format");
            kit.reset(); card.currentIndex = F; kit.enter();
            for (var r = 0; r < 8; r++) { tc.wait(250); kit.enter(true); }
            kit.say(kit.got === "" && card.armedIndex === F, "HELD Enter on Format (press + 8 repeats over 2 s): never acts, stays armed");
            kit.reset(); card.currentIndex = F; kit.enter(true); kit.say(card.armedIndex === -1 && kit.got === "", "an auto-repeated Enter as the FIRST event does not even arm");
            kit.reset(); card.currentIndex = F; card.handleKey(Qt.Key_Space, " ", 0, false);
            for (r = 0; r < 4; r++) { tc.wait(250); card.handleKey(Qt.Key_Space, " ", 0, true); }
            kit.say(kit.got === "", "HELD Space: never acts");
            kit.reset(); card.currentIndex = kit.idx("Open"); kit.enter(true);
            kit.say(kit.got === "", "auto-repeat Enter on a safe row does nothing either (a held key never activates)");
            // the IPC door: ContextMenu's `key` calls handleKey(key, "", 0) with no event; two calls in a row
            kit.reset(); card.currentIndex = F; card.handleKey(Qt.Key_Return, "", 0); card.handleKey(Qt.Key_Return, "", 0);
            kit.say(kit.got === "", "IPC door: two `key Enter` calls in a row do not confirm (got '" + kit.got + "')");
            kit.pause(); card.handleKey(Qt.Key_Return, "", 0);
            kit.say(kit.got === "Format", "IPC door: a third call after the interval acts (got '" + kit.got + "')");
            // timeout / moving away / another row
            var U = kit.idx("Uninstall");
            kit.reset(); card.currentIndex = U; kit.enter(); tc.wait(4300);
            kit.say(card.armedIndex === -1, "armed row disarms after 4 s"); kit.enter();
            kit.say(kit.got === "" && card.armedIndex === U, "Enter after the timeout only re-arms");
            kit.reset(); card.currentIndex = U; kit.enter(); card.handleKey(Qt.Key_Down, "", 0, false); card.handleKey(Qt.Key_Up, "", 0, false); kit.pause(); kit.enter();
            kit.say(kit.got === "", "Down+Up after arming disarms (got '" + kit.got + "')");
            kit.reset(); var A = kit.rowPt(U), B0 = kit.rowPt(0); tc.mouseClick(kit, A.x, A.y); tc.mouseMove(kit, B0.x, B0.y); tc.wait(50); tc.mouseMove(kit, A.x, A.y); tc.wait(50); kit.pause(); tc.mouseClick(kit, A.x, A.y); tc.wait(30);
            kit.say(kit.got === "", "pointer away and back disarms (got '" + kit.got + "')");
            kit.reset(); var PU = kit.rowPt(U), PF = kit.rowPt(F); tc.mouseClick(kit, PU.x, PU.y); kit.pause(); tc.mouseClick(kit, PF.x, PF.y); tc.wait(30);
            kit.say(kit.got === "" && card.armedIndex === F, "click Uninstall, then Format: Format only arms (got '" + kit.got + "')");
            // safe rows: one press, no wait
            kit.reset(); var O = kit.rowPt(kit.idx("Open")); tc.mouseClick(kit, O.x, O.y); tc.wait(30);
            kit.say(kit.got === "Open", "a safe row acts on one click (got '" + kit.got + "')");
            kit.reset(); card.currentIndex = kit.idx("Open"); kit.enter(); kit.say(kit.got === "Open", "a safe row acts on one Enter");
            kit.reset(); var T = kit.rowPt(kit.idx("Move to Trash")); tc.mouseClick(kit, T.x, T.y); tc.wait(30);
            kit.say(kit.got === "Move to Trash", "confirm:false + why:recoverable acts on one click (got '" + kit.got + "')");
            // a submenu danger row: arm, a refused quick press, then act
            kit.reset(); card.currentIndex = kit.idx("More"); card.handleKey(Qt.Key_Right, "", 0, false); tc.wait(250);
            card.handleKey(Qt.Key_Return, "", 0, false); card.handleKey(Qt.Key_Return, "", 0, false); var s1 = kit.got;
            card.handleKey(Qt.Key_Return, "", 0, true); var s2 = kit.got; kit.pause(); card.handleKey(Qt.Key_Return, "", 0, false);
            kit.say(s1 === "" && s2 === "" && kit.got === "Wipe disk", "submenu danger row: Enter Enter (quick) and a repeat refused, a later Enter acts (" + JSON.stringify([s1, s2, kit.got]) + ")");
            card.closeSubmenu();
        }
        if (kit.on("i2")) {
            var cases = [["Erase string flag", true], ["Erase number flag", true], ["Trash no reason", true], ["Trash bad reason", true],
                         ["Confirm string false", true], ["Move to Trash", false]];
            for (var c = 0; c < cases.length; c++) {
                var CL = cases[c][0], CI = kit.idx(CL), CP = kit.rowPt(CI);
                kit.reset(); tc.mouseClick(kit, CP.x, CP.y); tc.wait(30);
                if (cases[c][1]) {
                    kit.say(kit.got === "" && card.armedIndex === CI, CL + ": asks (first click only arms)");
                    kit.pause(); tc.mouseClick(kit, CP.x, CP.y); tc.wait(30);
                    kit.say(kit.got === CL, CL + ": second click acts");
                } else kit.say(kit.got === CL, CL + ": one click acts (allowed reason)");
            }
            var sr = card.rowItem(kit.idx("Erase string flag"));
            kit.say(sr && sr.danger === true, "a truthy non-boolean danger is drawn as danger too");
        }
        if (kit.on("i3")) {
            var WA = kit.idx("Window A"), WB = kit.idx("Window B");
            kit.reset(); card.currentIndex = WA; card.handleKey(Qt.Key_Delete, "", 0, false);
            kit.say(kit.got === "TRAIL close A", "an unflagged trail (close a window: not dangerous) runs on one Delete (got '" + kit.got + "')");
            kit.reset(); card.currentIndex = WB; card.handleKey(Qt.Key_Delete, "", 0, false);
            kit.say(kit.got === "" && card.armedIndex === WB && card.armedTrail, "a danger trail: Delete only arms");
            card.handleKey(Qt.Key_Delete, "", 0, false); kit.say(kit.got === "", "a danger trail: Delete Delete at once refused");
            card.handleKey(Qt.Key_Delete, "", 0, true); kit.say(kit.got === "", "a danger trail: held Delete refused");
            kit.pause(); card.handleKey(Qt.Key_Delete, "", 0, false);
            kit.say(kit.got === "TRAIL delete B", "a danger trail: a later Delete acts (got '" + kit.got + "')");
            kit.reset(); var TB = kit.trailPt(WB); tc.mouseMove(kit, TB.x, TB.y); tc.wait(40); tc.mouseClick(kit, TB.x, TB.y); tc.wait(30);
            kit.say(kit.got === "" && card.armedIndex === WB && card.armedTrail, "a danger trail: click on the x only arms (got '" + kit.got + "')");
            tc.mouseDoubleClickSequence(kit, TB.x, TB.y); tc.wait(40);
            kit.say(kit.got === "", "a danger trail: a double-click on the x does not act");
            kit.pause(); tc.mouseClick(kit, TB.x, TB.y); tc.wait(30);
            kit.say(kit.got === "TRAIL delete B", "a danger trail: a later click on the x acts (got '" + kit.got + "')");
            kit.reset(); card.currentIndex = WB; card.handleKey(Qt.Key_Delete, "", 0, false); var RB = kit.rowPt(WB); kit.pause(); tc.mouseClick(kit, RB.x, RB.y); tc.wait(30);
            kit.say(kit.got === "raise B", "arming the trail does not arm the row: a click on the row itself raises (got '" + kit.got + "')");
            kit.reset(); var TA = kit.trailPt(WA); tc.mouseMove(kit, TA.x, TA.y); tc.wait(40); tc.mouseClick(kit, TA.x, TA.y); tc.wait(30);
            kit.say(kit.got === "TRAIL close A", "an unflagged trail x: one click (got '" + kit.got + "')");
        }
        } catch (ex) { kit.say(false, "exception " + ex + " @" + ex.lineNumber); }
        console.log("PV-TEST SUMMARY fails=" + kit.fails);
        console.log("PV-TEST END");
    } }
}
