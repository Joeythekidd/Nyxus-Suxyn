// Nyxus Suxyn — CALENDAR SYNC (perf-memory-1212, 2026-12-12). The calendar's work that goes on while its window is shut.
//
// WHY. The Calendar window used to be built at login and kept for ever (85,000 objects, about 200 MB) because two small
// jobs lived inside it: keeping the event alerts right in the Reminders store, and refreshing subscribed / account
// calendars when they are due. Those two jobs live here now, with no window, so the window exists only while it is open.
//
// ALERTS. The helper plans every alert (calendar-io alert_plan): a rule the store can repeat by itself stays ONE repeating
// alert; anything else ("every 2 weeks", skipped days, an end date, a count, another zone) keeps ONE one-off alert armed
// for the next time and is moved on after it fires. Existing alerts are matched by the event they belong to (`ref`), so an
// alert that is already right is never rewritten. Run at start-up, when an event's alert fires, and whenever the window
// asks (on open, on close, after every edit). No clock runs here for it.
//
// SUBSCRIPTIONS. Refreshed when due: once shortly after the shell starts (the desktop widget shows them too), then ONE
// one-shot timer armed for the next due refresh, never a repeating poll. `changed()` tells an open window to look again.
pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: cal

    property int alertChanges: 0
    signal changed()
    function start() { alertLater.restart(); }       // touching it builds it (shell.qml)

    function io() { return Quickshell.shellPath("calendar-io.py"); }
    // one short-lived helper call; the reply is its JSON (null when it said nothing parseable)
    function job(args, cb) {
        var p = jobC.createObject(cal, { command: ["python3", cal.io()].concat(args), cb: cb || null });
        p.running = true;
    }
    Component {
        id: jobC
        Process {
            id: jp
            property var cb: null
            stdout: StdioCollector {
                onStreamFinished: {
                    var j = null;
                    try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                    var f = jp.cb;
                    jp.cb = null;
                    if (f) f(j);
                    Qt.callLater(jp.destroy);
                }
            }
        }
    }

    property bool alertBusy: false
    Timer { id: alertLater; interval: 2500; onTriggered: cal.syncAlerts() }
    Connections {
        target: Reminders
        function onFired(item) { if (item && item.ref) alertLater.restart(); }
    }
    function syncAlerts() {
        if (cal.alertBusy) { alertLater.restart(); return; }
        cal.alertBusy = true;
        cal.job(["alerts"], function (j) { cal.alertBusy = false; cal.applyAlertPlan(j); });
    }
    function sameAlert(h, t) {
        return h.ts === t.ts && (h.recur || "none") === t.recur && JSON.stringify(h.days || []) === JSON.stringify(t.days || [])
               && h.text === t.text && h.kind === "event";
    }
    function applyAlertPlan(j) {
        if (!j || !j.ok) return;
        if (j.remDisk === -2 || (Reminders.items.length === 0 && j.remDisk > 0)) { alertLater.restart(); return; }   // still loading / being repaired
        var now = Date.now(), grace = 600000, known = {}, want = {}, have = {}, refs = {}, i, k;
        for (i = 0; i < j.ids.length; i++) known[j.ids[i]] = true;
        for (i = 0; i < j.alerts.length; i++) { (want[j.alerts[i].ref] = want[j.alerts[i].ref] || []).push(j.alerts[i]); refs[j.alerts[i].ref] = true; }
        for (i = 0; i < Reminders.items.length; i++) {
            var it = Reminders.items[i];
            if (it && it.ref && (it.kind === "event")) { (have[it.ref] = have[it.ref] || []).push(it); refs[it.ref] = true; }
        }
        var changes = 0;
        for (var ref in refs) {
            if (!known[ref] && !j.complete) continue;            // no full picture: leave what we do not know alone
            var ds = want[ref] || [], hs = (have[ref] || []).slice(), targets = [], keepPast = 0;
            for (i = 0; i < ds.length; i++) {
                var d = ds[i];
                if (d.mode === "recur") { targets.push({ ts: d.ts, recur: d.recur, days: d.days || [], text: d.text }); continue; }
                var ts = -1;
                for (k = 0; k < d.cands.length; k++) {
                    var c = d.cands[k];
                    if (c > now) { ts = c; break; }
                    var pending = hs.some(function (h) { return h.ts === c && (h.recur || "none") === "none" && (h.lastFired || 0) < c; });
                    if (c > now - grace && pending) { ts = c; break; }
                }
                if (ts < 0) { keepPast++; continue; }            // nothing ahead: an old fired one may stay as it is
                targets.push({ ts: ts, recur: "none", days: [], text: d.text });
            }
            var free = [];
            for (i = 0; i < targets.length; i++) {
                var hit = -1;
                for (k = 0; k < hs.length; k++) if (cal.sameAlert(hs[k], targets[i])) { hit = k; break; }
                if (hit >= 0) hs.splice(hit, 1); else free.push(targets[i]);
            }
            for (i = 0; i < free.length; i++) {
                var t = free[i];
                if (hs.length) { var h = hs.shift(); Reminders.update(h.id, { ts: t.ts, recur: t.recur, days: t.days, text: t.text, kind: "event" }); }
                else Reminders.add(t.ts, t.text, "event", t.recur, { ref: ref, days: t.days });
                changes++;
            }
            for (i = 0; i < hs.length; i++) {
                if (keepPast > 0 && (hs[i].recur || "none") === "none" && hs[i].ts <= now) { keepPast--; continue; }
                Reminders.remove(hs[i].id);
                changes++;
            }
        }
        cal.alertChanges = changes;
    }

    // ══ subscriptions ══
    Timer { interval: 9000; running: true; repeat: false; onTriggered: cal.refreshDue() }
    Timer { id: subNext; repeat: false; onTriggered: cal.refreshDue() }
    property bool dueBusy: false
    function refreshDue() {
        if (cal.dueBusy) return;
        cal.dueBusy = true;
        cal.job(["sub-refresh", "due"], function (j) {
            if (j && j.changed) cal.changed();
            var d = new Date(), iso = d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
            cal.job(["range", iso, iso], function (r) { cal.dueBusy = false; if (r && r.calendars) cal.armNextSub(r.calendars); });
        });
    }
    // the soonest a subscription is due again (minutes left of its interval), as ONE one-shot timer
    function armNextSub(calendars) {
        var now = Date.now(), best = -1;
        for (var i = 0; i < calendars.length; i++) {
            var sb = calendars[i].sub;
            if (!sb) continue;
            var t = Date.parse(sb.tried || "") || 0, due = t + Math.max(15, sb.interval || 1440) * 60000;
            if (best < 0 || due < best) best = due;
        }
        if (best < 0) { subNext.stop(); return; }
        subNext.interval = Math.max(60000, Math.min(best - now + 5000, 24 * 3600000));
        subNext.restart();
    }
}
