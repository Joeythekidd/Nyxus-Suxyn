pragma Singleton
// Nyxus Suxyn - the virtual desktops (Q-033, win-desktops).
//
// Hyprland only knows numbered workspaces and drops an empty one the moment you leave it. A desktop, to a
// person, is something you made, named and keep. This is the list of those:
//   desktop_ids          [1,2,3,4]   the desktops that exist (settings.json; a desktop that has windows or is the
//                                    one you are on always shows, even when it is not listed)
//   desktop_names        {"2":"Mail"} what you called them (the number is the fallback)
//   desktops_autoclean   false       an empty desktop you are not on disappears by itself
// Add, remove (its windows move to its neighbour), rename and reorder (swap with a neighbour: windows and
// name go together). All rules are in WinLogic.js (tested); this file only reads the world and carries them out.
import Quickshell
import QtQuick
import "WinLogic.js" as WL

Singleton {
    id: desks

    readonly property bool autoclean: SettingsStore.boolValue("desktops_autoclean", false)
    readonly property var names: {
        void SettingsStore.loaded;
        var v = SettingsStore.doc ? SettingsStore.doc.desktop_names : null;
        return (v && typeof v === "object") ? v : ({});
    }
    readonly property var ids: {
        void SettingsStore.loaded;
        return WL.cleanIds(SettingsStore.doc ? SettingsStore.doc.desktop_ids : null);
    }

    // windows per desktop, from the one list the shell keeps (parked windows are not on a desktop)
    readonly property var counts: {
        var out = {}, ws = WinCtl.wins;
        for (var i = 0; i < ws.length; i++)
            if (!ws[i].special && ws[i].wsId > 0)
                out[ws[i].wsId] = (out[ws[i].wsId] || 0) + 1;
        return out;
    }
    readonly property int active: {
        var m = WinCtl.focusedMon();
        return (m && m.wsId > 0) ? m.wsId : 1;
    }
    readonly property var shown: WL.view(desks.ids, desks.counts, desks.active, desks.autoclean)
    readonly property bool canAdd: WL.nextId(desks.shown) > 0

    function label(id) { return WL.label(id, desks.names); }
    function windowsOn(id) {
        var out = [], ws = WinCtl.wins;
        for (var i = 0; i < ws.length; i++)
            if (!ws[i].special && ws[i].wsId === id) out.push(ws[i].address);
        return out;
    }
    function go(id) { if (id > 0) HyprCompat.dispatch("workspace " + id); }

    // a new, empty desktop; you are taken to it. Returns its number (0 when all ten exist).
    function add() {
        var id = WL.nextId(desks.shown);
        if (id < 1) return 0;
        var next = desks.shown.slice();
        next.push(id);
        next.sort(function (a, b) { return a - b; });
        SettingsStore.setValue("desktop_ids", next);
        desks.go(id);
        return id;
    }
    // take a desktop away; its windows go to its neighbour on the left (right for the first)
    function remove(id) {
        var plan = WL.removePlan(id, desks.shown, desks.active);
        if (!plan) return false;
        var addrs = desks.windowsOn(id);
        for (var i = 0; i < addrs.length; i++)
            HyprCompat.dispatch("movetoworkspacesilent " + plan.moveTo + ",address:" + addrs[i]);
        if (plan.switchTo > 0) desks.go(plan.switchTo);
        var keep = desks.shown.filter(function (d) { return d !== id; });
        var nm = {};
        for (var k in desks.names) if (Number(k) !== id) nm[k] = desks.names[k];
        SettingsStore.setValues({ desktop_ids: keep, desktop_names: nm });
        return true;
    }
    function rename(id, text) {
        var nm = {};
        for (var k in desks.names) nm[k] = desks.names[k];
        var t = WL.cleanName(text);
        if (t.length) nm[String(id)] = t; else delete nm[String(id)];
        SettingsStore.setValue("desktop_names", nm);
    }
    // swap with the neighbour on the left (-1) or right (+1); windows, names and (if you were there) you go along
    function move(id, dir) {
        var other = WL.neighbour(id, desks.shown, dir);
        if (!other) return false;
        var cmds = WL.swapPlan(id, other, desks.windowsOn(id), desks.windowsOn(other));
        for (var i = 0; i < cmds.length; i++) HyprCompat.dispatch(cmds[i]);
        var nm = {};
        for (var k in desks.names) nm[k] = desks.names[k];
        var a = nm[String(id)], b = nm[String(other)];
        if (b !== undefined) nm[String(id)] = b; else delete nm[String(id)];
        if (a !== undefined) nm[String(other)] = a; else delete nm[String(other)];
        SettingsStore.setValue("desktop_names", nm);
        if (desks.active === id) desks.go(other);
        else if (desks.active === other) desks.go(id);
        return true;
    }

    // auto-clean: the store forgets desktops that are empty and not in use (a moment after the last window leaves)
    Timer {
        id: prune
        interval: 1500
        onTriggered: {
            if (!desks.autoclean || !SettingsStore.loaded) return;
            var cur = desks.ids, want = desks.shown;
            if (cur.length === want.length && cur.every(function (v, i) { return v === want[i]; })) return;
            SettingsStore.setValue("desktop_ids", want);
        }
    }
    onShownChanged: if (desks.autoclean) prune.restart()
}
