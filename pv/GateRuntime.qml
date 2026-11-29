// GateRuntime - the BEHAVIOUR half of tools/gate-menu-confirm.sh. It instantiates the REAL press-handling
// components (MenuCard, the PowerMenu Item copy, Clipboard, ReminderFace, WidgetColumn) and drives their
// ACTUAL press handlers - the same functions the pointer and keyboard call - with the timing a double-click
// / a quick second press / a triple-click / a held key produce. The confirm STATE each fault corrupts
// (armedAt / pendingAt / delAt / stickyAt, and the move-disarm) lives in these components, not in
// MenuModel.js, so a one-token timing fault that keeps the text the static guards look for is caught HERE.
// A real pointer double-click on the menu card is included for the headline case. Run offscreen via
// tools/gate-runtime.sh -> lead/r.sh. Nothing real runs (log-only stand-ins; PowerMenu commands are logged).
import QtQuick
import QtTest
import Quickshell
PreviewKit {
    id: kit
    name: "popups-safety GATE runtime: real components must not confirm on a double-click / quick second press"
    sceneW: 1200; sceneH: 900
    property string got: ""
    property int fails: 0
    readonly property int dbl: Math.max(400, Qt.styleHints.mouseDoubleClickInterval)
    function say(ok, what) { if (!ok) kit.fails++; console.log("PV-TEST " + (ok ? "PASS " : "FAIL ") + what); }
    function info(what) { console.log("PV-TEST INFO " + what); }
    function pause() { tc.wait(kit.dbl + 150); }
    function find(root, test) { var h = []; (function w(o){ if(!o) return; if(test(o)) h.push(o); var c=o.children||[]; for(var i=0;i<c.length;i++) w(c[i]); })(root); return h; }

    // ── real MenuCard with a danger row (top-left, unobstructed; the power menu is parked off-screen) ──
    MenuCard {
        id: card; x: 30; y: 20; z: 100; hostX: 30; hostY: 20; boundsW: 700; boundsFloor: 880
        title: "gate"
        entries: [
            { label: "Open", action: function(){ kit.got = "Open"; } },
            { label: "Erase A", danger: true, action: function(){ kit.got = "Erase A"; } },
            { label: "Erase B", danger: true, action: function(){ kit.got = "Erase B"; } }
        ]
        onPicked: function(e){ if (e.action) e.action(); }
    }
    function rowPt(i) { var r = card.rowItem(i); return r.mapToItem(kit, r.width*0.4, r.height/2); }

    // ── real PowerMenu (Item copy), parked off-screen; driven through run() / keyRun() (its tap/key path) ──
    PowerMenuItem { id: pm; x: 0; y: 2000 }
    function ran() { return pm.pvRan.join(" ; "); }

    // ── real Clipboard (its Delete key), ReminderFace (its x), WidgetColumn Sticky ──
    Loader { id: clip; active: true; source: Qt.resolvedUrl("Clipboard.qml") }
    MockWidgetHost { id: mock
        noteItems: [ { idx: 0, text: "done it", done: true, task: true, pin: false, due: "", dueHot: false } ]
        noteDoneCount: 1; noteOpenCount: 0; orderCustom: true
        order: ["sticky", "clock", "vitals", "calendar", "weather", "nowplaying"] }
    WidgetColumn { id: wcol; x: 0; y: 2200; height: 1000; host: mock; slugs: mock.shownSlugs; order: mock.order }
    ReminderFace { id: face; x: 0; y: 2600; width: 360; when: "09:30"; caption: "Dentist"
        onRemoved: kit.got = "REMOVED"; onToggled: kit.got = "TOGGLED" }

    TestCase { id: tc; name: "g"; when: false }

    Timer { interval: 1800; running: true; onTriggered: {
        try {
        kit.info("double-click interval " + kit.dbl + " ms; PV_VIEW=" + (Quickshell.env("PV_VIEW")||""));

        // ══ MenuCard, REAL pointer double-click (headline: the two halves of one double-click) ══
        var A = kit.rowPt(1);
        kit.got=""; card.disarm(); card.currentIndex=-1;
        tc.mouseClick(kit, A.x, A.y); tc.wait(30);
        kit.say(kit.got==="" && card.armedIndex===1, "MenuCard: a real click arms the danger row (armed "+card.armedIndex+")");
        kit.got=""; card.disarm(); card.currentIndex=-1;
        tc.mouseDoubleClickSequence(kit, A.x, A.y); tc.wait(50);
        kit.say(kit.got==="" && card.armedIndex===1, "MenuCard: ONE real double-click only arms (got '"+kit.got+"')");
        kit.got=""; card.disarm(); card.currentIndex=-1;
        tc.mouseClick(kit, A.x, A.y); tc.wait(Math.round(kit.dbl*0.55)); tc.mouseClick(kit, A.x, A.y); tc.wait(Math.round(kit.dbl*0.55)); tc.mouseClick(kit, A.x, A.y); tc.wait(30);
        kit.say(kit.got==="", "MenuCard: a real triple-click never acts (got '"+kit.got+"')");

        // ══ MenuCard, the activate path (what onClicked/Enter call), timed like a double-click ══
        kit.got=""; card.disarm(); card.currentIndex=1;
        card.activateRow(1, false);                       // first press: arms
        kit.say(kit.got==="" && card.armedIndex===1, "MenuCard: first activate arms");
        card.activateRow(1, false);                       // immediate second press: refused
        kit.say(kit.got==="", "MenuCard: a second activate within the interval is refused");
        kit.pause(); card.activateRow(1, false);          // separate later press: acts
        kit.say(kit.got==="Erase A", "MenuCard: a separate later activate acts (got '"+kit.got+"')");
        kit.got=""; card.disarm(); card.currentIndex=1; card.handleKey(Qt.Key_Return,"",0,false); card.handleKey(Qt.Key_Return,"",0,false);
        kit.say(kit.got==="", "MenuCard: Enter Enter at once is refused");
        card.handleKey(Qt.Key_Return,"",0,true);
        kit.say(kit.got==="", "MenuCard: a held (auto-repeat) Enter never confirms");
        // moving the selection off the armed row must disarm (so a later press is a fresh arm, not an act)
        kit.got=""; card.disarm(); card.currentIndex=1; card.activateRow(1, false);
        kit.say(card.armedIndex===1, "MenuCard: armed before the move");
        card.currentIndex=0;
        kit.say(card.armedIndex===-1, "MenuCard: moving the selection off the armed row disarms it");

        // ══ PowerMenu, run() (the tile tap path) and keyRun() (the Enter path), timed ══
        pm.disarm(); pm.pvRan=[]; pm.run("shutdown");
        kit.say(pm.pendingId==="shutdown" && pm.pvRan.length===0, "PowerMenu: first Shut down press arms (pending "+pm.pendingId+")");
        pm.run("shutdown");
        kit.say(pm.pvRan.length===0, "PowerMenu: a second Shut down press within the interval is refused (ran '"+kit.ran()+"')");
        pm.run("shutdown");
        kit.say(pm.pvRan.length===0, "PowerMenu: a triple Shut down press never powers off (ran '"+kit.ran()+"')");
        kit.pause(); pm.run("shutdown");
        kit.say(kit.ran()==="systemctl poweroff", "PowerMenu: a separate later press powers off (ran '"+kit.ran()+"')");
        pm.disarm(); pm.pvRan=[]; pm.kbId="shutdown"; pm.keyRun({isAutoRepeat:false,accepted:false}); pm.keyRun({isAutoRepeat:false,accepted:false});
        kit.say(pm.pvRan.length===0, "PowerMenu: Enter Enter at once is refused (ran '"+kit.ran()+"')");
        pm.keyRun({isAutoRepeat:true,accepted:false});
        kit.say(pm.pvRan.length===0, "PowerMenu: a held (auto-repeat) Enter never confirms");
        // Hibernate is now danger:true: one press must arm, not run (checked when the probe shows it)
        if (pm.hibAvailable) {
            pm.disarm(); pm.pvRan=[]; pm.run("hibernate");
            kit.say(pm.pendingId==="hibernate" && pm.pvRan.length===0, "PowerMenu: Hibernate (danger) first press only arms (ran '"+kit.ran()+"')");
        } else kit.info("Hibernate not shown in this run (PV_VIEW)");

        // ══ Clipboard Delete key: pressed twice at once must not delete ══
        var cw = clip.item;
        kit.say(!!cw, "Clipboard window loaded");
        if (cw) {
            cw.entries = [ { id:"11", text:"hello", kind:"text", pinned:false }, { id:"12", text:"world", kind:"text", pinned:false } ];
            cw.cur = 0; tc.wait(30);
            cw.onListKey(Qt.Key_Delete, false);
            kit.say(cw.delArmed==="11" && cw.status.indexOf("Entry deleted")<0, "Clipboard Delete: first press only arms");
            cw.onListKey(Qt.Key_Delete, false);
            kit.say(cw.status.indexOf("Entry deleted")<0, "Clipboard Delete: Delete Delete at once does not delete (status '"+cw.status+"')");
            cw.onListKey(Qt.Key_Delete, true);
            kit.say(cw.status.indexOf("Entry deleted")<0, "Clipboard Delete: a held (auto-repeat) Delete does not delete");
            kit.pause(); cw.onListKey(Qt.Key_Delete, false);
            kit.say(cw.status==="Entry deleted.", "Clipboard Delete: a separate later Delete deletes (status '"+cw.status+"')");
        }

        // ══ ReminderFace x: pressed twice at once must not delete ══
        kit.got=""; face.disarm(); face.removePress(false, false);
        kit.say(kit.got==="" && face.armed, "Reminder x: first press only arms");
        face.removePress(false, false);
        kit.say(kit.got==="", "Reminder x: pressed twice at once does not delete");
        face.removePress(true, false);
        kit.say(kit.got==="", "Reminder x: a held (auto-repeat) press does not delete");

        // ══ WidgetColumn Sticky 'Clear done': pressed twice at once must not clear ══
        var acts0 = mock.acts; wcol.stickyDisarm(); wcol.stickyPress("clear", function(){ mock.noteClearDone(); });
        kit.say(mock.acts===acts0 && wcol.stickyArmed==="clear", "Sticky clear: first press only arms");
        wcol.stickyPress("clear", function(){ mock.noteClearDone(); });
        kit.say(mock.acts===acts0, "Sticky clear: pressed twice at once does not clear (acts "+(mock.acts-acts0)+")");

        } catch (ex) { kit.say(false, "exception "+ex+" @"+ex.lineNumber); }
        console.log("PV-TEST SUMMARY fails=" + kit.fails);
        console.log("PV-TEST END");
    } }
}
