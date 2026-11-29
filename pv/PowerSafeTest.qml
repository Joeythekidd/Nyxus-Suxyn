// PowerSafeTest - HARNESS ONLY (popups-safety item 6). The branch's PowerMenu.qml as a mechanical Item copy
// (tools/pm2item.py -> PowerMenuItem.qml: window-only lines removed, nothing else changed), driven by real
// pointer clicks (QtTest) and real key events to its focused key item; keyRun() is also called with an
// auto-repeat event as Qt delivers a held key. Hibernate's availability comes from the fence's
// nyxus-hibernate stand-in through the menu's OWN probe: PV_VIEW "hib0" = unavailable, "hib1" = available.
// Every command goes to a log-only stand-in (systemctl / loginctl / hyprctl / nyxus-hibernate) and is
// recorded in pm.pvRan. Nothing real runs.
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    readonly property string view: Quickshell.env("PV_VIEW") || "hib0"
    readonly property bool hib: kit.view.indexOf("hib1") >= 0
    name: "popups-safety: REAL PowerMenu (Item copy) confirm + hidden Hibernate (" + kit.view + ")"
    sceneW: 1600; sceneH: 1000
    PowerMenuItem { id: pm }
    TestCase { id: tc; name: "p"; when: false }
    property int fails: 0
    readonly property int dbl: Math.max(400, Qt.styleHints.mouseDoubleClickInterval)
    function say(ok, what) { if (!ok) kit.fails++; console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function info(what) { console.log("PV-TEST INFO " + what); }
    function pause() { tc.wait(kit.dbl + 120); }
    function find(root, test) { var hit = []; (function w(o) { if (!o) return; if (test(o)) hit.push(o); var c = o.children || []; for (var i = 0; i < c.length; i++) w(c[i]); })(root); return hit; }
    function tiles() { var r = kit.find(pm, function (o) { return o.aid !== undefined && o.modelData !== undefined && o.armed !== undefined; }); r.sort(function (a, b) { return a.x - b.x; }); return r; }
    function tile(id) { var t = kit.tiles(); for (var i = 0; i < t.length; i++) if (t[i].aid === id) return t[i]; return null; }
    function tp(id) { var t = kit.tile(id); return t.mapToItem(kit, t.width / 2, (t.height - Theme.s5) / 2); }
    function texts(sub) { return kit.find(pm, function (o) { return o.text !== undefined && o.visible && String(o.text).indexOf(sub) >= 0; }); }
    function ran() { return pm.pvRan.join(" ; "); }
    function keyItem() { return kit.find(pm, function (o) { return o.focus === true && o.parent === pm; })[0]; }
    function fresh() { pm.disarm(); pm.pvRan = []; tc.mouseMove(kit, 800, 60); tc.wait(60); }
    function fakeKey(rep) { var ev = { isAutoRepeat: rep, accepted: false }; pm.keyRun(ev); return ev.accepted; }

    Timer { interval: 2200; running: true; onTriggered: {
        try {
        kit.info("probe: hibProbed=" + pm.hibProbed + " hibAvailable=" + pm.hibAvailable + " tiles=" + kit.tiles().map(function (t) { return t.aid; }).join(","));
        // ── Hibernate: shown when available, HIDDEN (tile and sentence) when not ──
        if (kit.hib) {
            kit.say(kit.tiles().length === 6 && !!kit.tile("hibernate"), "Hibernate available: 6 tiles, Hibernate shown");
        } else {
            kit.say(kit.tiles().length === 5 && !kit.tile("hibernate"), "Hibernate unavailable: 5 tiles, NO Hibernate tile");
            kit.say(kit.texts("Hibernate").length === 0 && kit.texts("Unavailable").length === 0 && kit.texts("unavailable").length === 0,
                    "Hibernate unavailable: no explanation line, no 'Unavailable' word anywhere");
            pm.run("hibernate"); kit.say(pm.pvRan.length === 0, "Hibernate unavailable: run('hibernate') does nothing");
        }
        kit.say(kit.texts("POWER").length === 1 && kit.texts("What would you like to do?").length === 1, "rest: POWER / What would you like to do?");
        // ── audit P8: hovering ANY tile never moves the deck (a tooltip parented into the Row did: +168 px) ──
        var xs0 = kit.tiles().map(function (t) { return Math.round(t.parent.mapToItem(kit, t.x, 0).x); });
        var moved = [];
        var all = kit.tiles();
        for (var hv = 0; hv < all.length; hv++) {
            var HP = all[hv].mapToItem(kit, all[hv].width / 2, (all[hv].height - Theme.s5) / 2);
            tc.mouseMove(kit, HP.x, HP.y);
            for (var smp = 0; smp < 20; smp++) {            // sample for 400 ms: the P8 loop flickers
                tc.wait(20);
                var xs1 = kit.tiles().map(function (t) { return Math.round(t.parent.mapToItem(kit, t.x, 0).x); });
                if (xs1.join(",") !== xs0.join(",")) { moved.push(all[hv].aid + " @" + (smp * 20) + "ms: " + xs0.join(",") + " -> " + xs1.join(",")); break; }
            }
        }
        tc.mouseMove(kit, 800, 60); tc.wait(400);
        kit.say(moved.length === 0, "hovering each tile leaves every tile where it was (" + (moved.length ? moved.join(" | ") : "deck x " + xs0.join(",")) + ")");
        // ── audit P2: house OUTLINE glyphs (SetGlyph, known names), no Font Awesome solids ──
        var want = { lock: "lock", sleep: "moon", hibernate: "hibernate", logout: "logout", restart: "refresh", shutdown: "power" };
        var gl = kit.tiles().map(function (t) { var g = kit.find(t, function (o) { return o.res !== undefined && o.name !== undefined && o.src !== undefined; }); return t.aid + "=" + (g.length ? g[0].name + (g[0].res.known ? "" : "(UNKNOWN)") + "@" + g[0].size : "none"); });
        var glOk = kit.tiles().every(function (t) { var g = kit.find(t, function (o) { return o.res !== undefined && o.name !== undefined && o.src !== undefined; }); return g.length === 1 && g[0].name === want[t.aid] && g[0].res.known && g[0].size <= Theme.iconSmallMax; });
        kit.say(glOk, "each tile draws its house glyph through SetGlyph, glyph-alone tier (" + gl.join(" ") + ")");
        var fa = kit.find(pm, function (o) { return o.font !== undefined && o.font.family === Theme.fIcon && o.visible; });
        kit.say(fa.length === 0, "no Font Awesome (Theme.fIcon) text left in the menu (" + fa.length + ")");
        var rows = kit.tiles();
        for (var r = 0; r < rows.length; r++) kit.say(Math.abs(rows[r].scale - 1) < 0.001 && rows[r].fade === 1, rows[r].aid + " rests at full opacity, scale 1");

        // ── one press (keep the session): Lock, Sleep ──
        var once = [["lock", "loginctl lock-session"], ["sleep", "systemctl suspend"]];
        for (var o = 0; o < once.length; o++) {
            kit.fresh(); var P = kit.tp(once[o][0]); tc.mouseClick(kit, P.x, P.y); tc.wait(40);
            kit.say(kit.ran() === once[o][1], once[o][0] + ": ONE click runs '" + once[o][1] + "' (ran '" + kit.ran() + "')");
        }
        // ── ask once more (a power change or the session): Shut down / Restart / Log out, and Hibernate
        //    when it is available (danger:true, popups-safety 2026-11-28) ──
        var asks = [["shutdown", "Shut down", "systemctl poweroff"], ["restart", "Restart", "systemctl reboot"], ["logout", "Log out", "hyprctl dispatch exit"]];
        if (kit.hib) asks.push(["hibernate", "Hibernate", "nyxus-hibernate now"]);
        for (var a = 0; a < asks.length; a++) {
            var id = asks[a][0], L = asks[a][1], cmd = asks[a][2];
            kit.fresh(); var Q = kit.tp(id); tc.mouseMove(kit, Q.x, Q.y); tc.wait(40); tc.mouseClick(kit, Q.x, Q.y); tc.wait(60);
            kit.say(pm.pendingId === id && pm.pvRan.length === 0, L + ": click 1 only arms (pendingId " + pm.pendingId + ")");
            var q = kit.texts(L + "? Press again to confirm.");
            kit.say(q.length === 1 && q[0].truncated === false && q[0].elide === Text.ElideNone,
                    L + ": the question reads '" + L + "? Press again to confirm.' whole (truncated " + (q.length ? q[0].truncated : "-") + ")");
            var hd = kit.texts(L.toUpperCase());
            kit.say(hd.length >= 1 && Qt.colorEqual(hd[0].color, Theme.danger), L + ": header '" + L.toUpperCase() + "' in Theme.danger");
            var T = kit.tile(id);
            kit.say(Qt.colorEqual(T.tone, Theme.danger), L + ": the armed tile is drawn in Theme.danger (tone " + T.tone + ")");
            var others = kit.tiles().filter(function (t) { return t.aid !== id; });
            kit.say(others.every(function (t) { return t.fade < 1; }), L + ": the other tiles dim");
            tc.mouseClick(kit, Q.x, Q.y); tc.wait(40);
            kit.say(pm.pvRan.length === 0 && pm.pendingId === id, L + ": click 2 inside the double-click interval refused");
            kit.pause(); tc.mouseClick(kit, Q.x, Q.y); tc.wait(40);
            kit.say(kit.ran() === cmd && pm.pendingId === "", L + ": a separate later click runs '" + cmd + "' (ran '" + kit.ran() + "')");
            kit.fresh(); tc.mouseMove(kit, Q.x, Q.y); tc.wait(40); tc.mouseDoubleClickSequence(kit, Q.x, Q.y); tc.wait(80);
            kit.say(pm.pvRan.length === 0 && pm.pendingId === id, L + ": ONE double-click only arms");
            tc.mouseClick(kit, Q.x, Q.y); tc.wait(Math.round(kit.dbl * 0.6)); tc.mouseClick(kit, Q.x, Q.y); tc.wait(40);
            kit.say(pm.pvRan.length === 0, L + ": a triple-click never runs");
        }
        // ── keyboard: real key events to the menu's key item; held Enter = auto-repeat events ──
        var K = kit.keyItem(); K.forceActiveFocus(); kit.fresh(); tc.mouseMove(kit, 800, 60);
        tc.keyClick(Qt.Key_End); tc.wait(30);
        kit.say(pm.kbId === "shutdown", "End moves the highlight to Shut down");
        tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(pm.pendingId === "shutdown" && pm.pvRan.length === 0, "Enter on Shut down only arms");
        tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(pm.pvRan.length === 0, "Enter, Enter at once: refused");
        for (var h = 0; h < 8; h++) { tc.wait(250); kit.fakeKey(true); }
        kit.say(pm.pvRan.length === 0 && pm.pendingId === "shutdown", "HELD Enter (8 auto-repeats over 2 s): never runs, still armed");
        kit.pause(); tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(kit.ran() === "systemctl poweroff", "a separate later Enter runs poweroff (ran '" + kit.ran() + "')");
        kit.fresh(); pm.kbId = "shutdown"; kit.fakeKey(true);
        kit.say(pm.pendingId === "" && pm.pvRan.length === 0, "an auto-repeated Enter as the FIRST event does not even arm");
        kit.fresh(); pm.kbId = "shutdown"; tc.keyClick(Qt.Key_Space); tc.wait(30); tc.keyClick(Qt.Key_Space); tc.wait(30);
        kit.say(pm.pendingId === "shutdown" && pm.pvRan.length === 0, "Space, Space at once: armed, refused");
        // timeout, focus move, Escape
        kit.fresh(); pm.kbId = "shutdown"; tc.keyClick(Qt.Key_Return); tc.wait(4300);
        kit.say(pm.pendingId === "", "4 s timeout disarms"); tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(pm.pendingId === "shutdown" && pm.pvRan.length === 0, "Enter after the timeout only re-arms");
        tc.keyClick(Qt.Key_Left); tc.wait(30);
        kit.say(pm.pendingId === "" && pm.kbId === "restart", "Left moves to Restart and disarms Shut down");
        tc.keyClick(Qt.Key_Right); tc.wait(30); kit.pause(); tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(pm.pendingId === "shutdown" && pm.pvRan.length === 0, "back on Shut down, Enter only re-arms");
        var c0 = pm.pvCloses; tc.keyClick(Qt.Key_Escape); tc.wait(30);
        kit.say(pm.pendingId === "" && pm.pvCloses === c0, "Esc cancels the question first (menu stays)");
        tc.keyClick(Qt.Key_Escape); tc.wait(30);
        kit.say(pm.pvCloses === c0 + 1 && pm.pvRan.length === 0, "Esc again closes, runs nothing");
        // pointer moves disarm
        kit.fresh(); var S = kit.tp("shutdown"), R = kit.tp("restart");
        tc.mouseMove(kit, S.x, S.y); tc.wait(40); tc.mouseClick(kit, S.x, S.y); tc.wait(40);
        tc.mouseMove(kit, R.x, R.y); tc.wait(60);
        kit.say(pm.pendingId === "" && pm.kbId === "restart", "pointer onto Restart disarms Shut down");
        tc.mouseMove(kit, S.x, S.y); tc.wait(40); kit.pause(); tc.mouseClick(kit, S.x, S.y); tc.wait(40);
        kit.say(pm.pendingId === "shutdown" && pm.pvRan.length === 0, "back on Shut down, a click only re-arms");
        tc.mouseMove(kit, S.x, S.y - 260); tc.wait(60);
        kit.say(pm.pendingId === "", "pointer off the armed tile (empty space) disarms");
        // identity, not index: Hibernate appearing / vanishing while an action is armed
        kit.fresh(); var hib0 = pm.hibAvailable; pm.kbId = "logout"; pm.run("logout");
        var before = kit.tiles().map(function (t) { return t.aid; }).join(",");
        pm.hibAvailable = !hib0; tc.wait(120);
        var after = kit.tiles().map(function (t) { return t.aid; }).join(",");
        kit.info("tiles " + before + " -> " + after);
        kit.say(before !== after && pm.pendingId === "logout" && pm.kbId === "logout" && kit.texts("LOG OUT").length >= 1,
                "Hibernate " + (hib0 ? "vanishing" : "appearing") + " while Log out is armed: still Log out (armed + highlight + header)");
        kit.pause(); tc.keyClick(Qt.Key_Return); tc.wait(30);
        kit.say(kit.ran() === "hyprctl dispatch exit", "the confirming Enter runs Log out, not the tile now at its old index (ran '" + kit.ran() + "')");
        kit.fresh(); pm.kbId = "restart"; pm.run("restart"); pm.hibAvailable = hib0; tc.wait(120); kit.pause(); pm.run("restart");
        kit.say(kit.ran() === "systemctl reboot", "and back: armed Restart confirms Restart (ran '" + kit.ran() + "')");
        } catch (ex) { kit.say(false, "exception " + ex + " @" + ex.lineNumber); }
        console.log("PV-TEST SUMMARY fails=" + kit.fails);
        console.log("PV-TEST END");
    } }
}
