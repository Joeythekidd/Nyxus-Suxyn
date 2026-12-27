// tst_menu_model.qml - the BEHAVIOUR half of tools/gate-menu-confirm.sh (popups-safety). Runs the real
// MenuModel.js in Qt's own test runner, offscreen (qmltestrunner -platform offscreen): no window, no shell,
// nothing executed. Every row of the confirm rule and of the two-press timing is asserted here, so a change
// to needsConfirm / confirmStep that lets a destructive row act on one press fails the gate.
import QtQuick
import QtTest
import "../MenuModel.js" as M

TestCase {
    name: "MenuConfirmModel"
    function fn() { }
    function test_danger_truthy_asks() {
        compare(M.needsConfirm({ label: "x", danger: true, action: fn }), true, "danger:true");
        compare(M.needsConfirm({ label: "x", danger: "true", action: fn }), true, "danger:\"true\"");
        compare(M.needsConfirm({ label: "x", danger: 1, action: fn }), true, "danger:1");
        compare(M.needsConfirm({ label: "x", danger: "false", action: fn }), true, "danger:\"false\" is truthy: asks");
        compare(M.needsConfirm({ label: "x", danger: {}, action: fn }), true, "danger:{}");
        compare(M.isDanger({ label: "x", danger: 1 }), true, "isDanger(1)");
    }
    function test_not_danger_one_press() {
        compare(M.needsConfirm({ label: "x", action: fn }), false, "plain row");
        compare(M.needsConfirm({ label: "x", danger: false, action: fn }), false, "danger:false");
        compare(M.needsConfirm({ label: "x", danger: 0, action: fn }), false, "danger:0");
        compare(M.needsConfirm({ separator: true, danger: true }), false, "separator");
        compare(M.needsConfirm(null), false, "null");
        compare(M.needsConfirm({ label: "x", confirm: false, action: fn }), false, "confirm:false without danger");
    }
    function test_confirm_true_asks() {
        compare(M.needsConfirm({ label: "x", confirm: true, action: fn }), true, "confirm:true");
        compare(M.needsConfirm({ label: "x", confirm: "true", action: fn }), true, "confirm:\"true\"");
        compare(M.needsConfirm({ label: "x", confirm: 1, action: fn }), true, "confirm:1");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: true, action: fn }), true, "both");
    }
    function test_skip_only_with_allowed_why() {
        var why = ["recoverable", "reference", "closes-window", "asks-itself"];
        for (var i = 0; i < why.length; i++)
            compare(M.needsConfirm({ label: "x", danger: true, confirm: false, why: why[i], action: fn }), false, "why " + why[i]);
        compare(M.needsConfirm({ label: "x", danger: true, confirm: false, action: fn }), true, "confirm:false, no why");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: false, why: "because", action: fn }), true, "unknown why");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: false, why: "", action: fn }), true, "empty why");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: false, why: "constructor", action: fn }), true, "prototype key as why");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: false, why: "toString", action: fn }), true, "prototype key as why 2");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: "false", why: "recoverable", action: fn }), true, "confirm:\"false\" string");
        compare(M.needsConfirm({ label: "x", danger: true, confirm: 0, why: "recoverable", action: fn }), true, "confirm:0");
        compare(M.needsConfirm({ label: "x", danger: "true", confirm: false, why: "recoverable", action: fn }), false, "truthy danger + allowed skip");
    }
    // T-0218: a separator may name the group under it
    function names(list) { return M.tidy(list).map(function (e) { return e.separator ? "-" + (e.label || "") : e.label; }).join(" "); }
    function test_groups() {
        compare(M.isGroup({ separator: true, label: "Sort" }), true, "a separator with a name");
        compare(M.isGroup({ separator: true }), false, "a plain one");
        compare(M.isGroup({ label: "Sort" }), false, "a row is no group");
        compare(M.isSep({ separator: true, label: "Sort" }), true, "a named one is still a separator");
        compare(M.needsConfirm({ separator: true, label: "Delete", danger: true }), false, "a group's name asks nothing");
        compare(names([{ separator: true, label: "A" }, { label: "x" }]), "-A x", "a named one may stand first");
        compare(names([{ separator: true }, { label: "x" }]), "x", "a plain one may not");
        compare(names([{ label: "x" }, { separator: true, label: "A" }, { separator: true, label: "B" }, { label: "y" }]), "x -B y", "a group with nothing in it goes, the next one stands");
        compare(names([{ label: "x" }, { separator: true, label: "A" }, { label: "z", enabled: false }, { separator: true }, { label: "y" }]), "x - y", "so does one whose rows cannot act");
        compare(names([{ separator: true, label: "A" }, { separator: true }, { label: "x" }]), "x", "an empty group at the top leaves no line behind");
        compare(names([{ label: "x" }, { separator: true, label: "A" }]), "x", "nothing stands at the end");
        compare(M.actionable([{ separator: true, label: "A" }, { separator: true, label: "B" }]), 0, "names alone are no menu");
        compare(M.findPrefix(M.tidy([{ separator: true, label: "Sort" }, { label: "Save" }]), "s", -1), 1, "typing never finds a group's name");
    }
    function test_two_press_timing() {
        var d = 400;
        var r = M.confirmStep("", 0, "r3", 1000, d);
        compare(r.verdict, "arm"); compare(r.key, "r3"); compare(r.at, 1000);
        compare(M.confirmStep("r3", 1000, "r3", 1000 + d - 1, d).verdict, "wait", "inside the double-click interval");
        compare(M.confirmStep("r3", 1000, "r3", 1000 + d, d).verdict, "act", "at the interval");
        compare(M.confirmStep("r3", 1000, "r3", 5000, d).verdict, "act", "later");
        compare(M.confirmStep("r3", 1000, "r4", 1500, d).verdict, "arm", "another row only arms");
        compare(M.confirmStep("r3", 1000, "r4", 1500, d).key, "r4");
        // a burst: each quick press restarts the wait
        var w = M.confirmStep("r3", 1000, "r3", 1300, d);
        compare(w.verdict, "wait"); compare(w.at, 1300, "a refused press restarts the wait");
        compare(M.confirmStep("r3", w.at, "r3", 1650, d).verdict, "wait", "third quick press of a burst");
        compare(M.confirmStep("r3", NaN, "r3", 5000, d).verdict, "wait", "missing time refuses");
        compare(M.confirmStep("shutdown", 1000, "shutdown", 2000, d).verdict, "act", "ids work as keys");
    }
    function test_intervals() {
        compare(M.confirmMs(), 4000);
        compare(M.dblMs({ mouseDoubleClickInterval: 0 }), 400, "floor");
        compare(M.dblMs({ mouseDoubleClickInterval: 150 }), 400, "floor 2");
        compare(M.dblMs({ mouseDoubleClickInterval: 650 }), 650, "platform longer");
        compare(M.dblMs(null), 400, "no hints");
    }
}
