pragma Singleton
// NYXUS Daily Driver — live system state.
//
// One place that reads Quickshell's real service singletons (UPower, Pipewire,
// Networking, Bluetooth, Mpris) and exposes clean, derived properties the Bar
// and Flyout bind to. Keeping the raw service access here means the surfaces
// never repeat the null-guards, and there is a single spot to retune if an API
// shifts. APIs verified against Quickshell 0.3.0's shipped qmltypes on
// 2026-08-02.
import Quickshell
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import Quickshell.Networking
import Quickshell.Bluetooth
import Quickshell.Services.Notifications
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import "HealthGate.js" as HealthGate
import "BtModel.js" as BtModel
import "NotifyRules.js" as NotifyRules

Singleton {
    id: sys

    // ── notifications ────────────────────────────────────────────────────
    // Quickshell is the notification daemon for the Daily shell (so the flyout
    // shows real notifications and toasts, and there is exactly one daemon on
    // the bus). The daily bake therefore does NOT start swaync.
    readonly property var notifications: sys.notifServer ? sys.notifServer.trackedNotifications : null
    // Do Not Disturb. The flyout's DND pill used to shell out to
    // `swaync-client`, which does nothing here because swaync is not the
    // daemon — this shell is. DND therefore has to live in this process.
    // Semantics: a silenced notification is still *tracked*, so it is waiting
    // in the flyout when you come back. Only the interruption is suppressed.
    property bool dnd: false
    property bool _dndReady: false
    // FOCUS MODE (Super+Alt+F) and GAME MODE (Super+Alt+G), audit m-2. Both used to pause dunst/mako,
    // neither of which runs (this shell is the notification server), so they silenced nothing. They now
    // drive THIS Do Not Disturb: while either is on, `dnd` is true (the bar's crescent, the flyout's
    // Do Not Disturb row, the quick tile and Settings all show it), and when the last one ends DND goes
    // back to what the person had set before. The mode itself persists (`focus_mode_on` / `game_mode_on`,
    // default off) so a shell restart does not lose it; `notify_dnd` is NOT written while a mode holds
    // DND, so the person's own Do Not Disturb choice is never overwritten by a mode.
    // Turning Do Not Disturb off by hand while a mode is on ends the mode (you asked for notifications).
    property bool focusMode: false
    property bool gameMode: false
    readonly property bool modeHold: sys.focusMode || sys.gameMode
    readonly property string modeLabel: sys.gameMode ? qsTr("Game mode") : (sys.focusMode ? qsTr("Focus mode") : "")
    readonly property string modeShort: sys.gameMode ? qsTr("Game") : (sys.focusMode ? qsTr("Focus") : "")   // short form for tight tiles
    property bool _dndBeforeMode: false
    property bool _modeBusy: false
    // which: "focus" | "game"; on: bool. Returns the mode's new state.
    function setMode(which, on) {
        var want = !!on;
        var wasHold = sys.modeHold;
        sys._modeBusy = true;
        if (which === "focus") sys.focusMode = want; else if (which === "game") sys.gameMode = want;
        if (!wasHold && sys.modeHold) { sys._dndBeforeMode = sys.dnd; sys.dnd = true; }
        else if (wasHold && !sys.modeHold) { sys.dnd = sys._dndBeforeMode; }
        sys._modeBusy = false;
        if (sys._dndReady) {
            SettingsStore.setValue(which === "focus" ? "focus_mode_on" : "game_mode_on", want);
            SettingsStore.setValue("notify_dnd", sys.modeHold ? sys._dndBeforeMode : sys.dnd);
        }
        return which === "focus" ? sys.focusMode : sys.gameMode;
    }
    property var _modeQueue: []   // `modes set` calls that arrived before the settings were loaded (HF6)
    function applyModeAction(which, action) {
        var cur = (which === "focus") ? sys.focusMode : sys.gameMode;
        sys.setMode(which, action === "toggle" ? !cur : action === "on");
        return sys.modeState(which);
    }
    function modeState(which) { return (which === "focus" ? sys.focusMode : sys.gameMode) ? "on" : "off"; }
    IpcHandler {
        target: "modes"
        // focus | game, then on | off | toggle | status. Strings back (qs ipc exits 0 on a missing target).
        function set(which: string, action: string): string {
            if (which !== "focus" && which !== "game") return "usage: set focus|game on|off|toggle|status";
            if (action === "status") return sys.modeState(which);
            if (action !== "on" && action !== "off" && action !== "toggle") return "usage: set focus|game on|off|toggle|status";
            // before the saved settings are read, hydrateDnd() would overwrite the mode: hold the call and apply it after
            if (!sys._dndReady) { sys._modeQueue.push({ which: which, action: action }); return "queued"; }
            return sys.applyModeAction(which, action);
        }
        function state(): string { return JSON.stringify({ focus: sys.focusMode, game: sys.gameMode, dnd: sys.dnd, hold: sys.holdToasts, before: sys._dndBeforeMode }); }
        // a desktop announcement through the same door the shell's own watchers use (DND decides whether a card shows)
        function announce(summary: string): string { sys.announce(summary, "test", "Nyxus", "notification", false); return sys.holdToasts ? "held" : "shown"; }
    }
    // AUTOMATIC Do Not Disturb (audit E2): while the window in front is fullscreen (a game, a film, a
    // presentation) notifications wait like they do under Do Not Disturb; alarms that are allowed through
    // quiet hours still come. `notify_auto_dnd` (Settings > Notifications, on by default). Event-driven:
    // Hyprland says when a window goes fullscreen or focus moves; nothing polls.
    // `fullscreen` in its answer is a bit field: 1 = maximised, 2 = real fullscreen. Only bit 2 counts (audit F4):
    // `> 0` also took every maximised window for a film and held its notifications back.
    property bool autoDnd: false
    readonly property bool autoDndOn: SettingsStore.boolValue("notify_auto_dnd", true)
    readonly property bool holdToasts: sys.dnd || sys.quietHoursActive() || (sys.autoDndOn && sys.autoDnd)
    // Quiet Hours start and end on time (audit F3). quietHoursActive() used to read `new Date()`, which tells a
    // binding nothing when time passes, so `holdToasts` kept its old answer until something else changed. It reads
    // this clock instead: one tick a minute, on the minute, and none at all while Quiet Hours are switched off.
    readonly property bool quietHoursOn: {
        var block = SettingsStore.value("notifications", null);
        return !!(block && typeof block === "object" && block.quiet_hours);
    }
    SystemClock { id: quietClock; precision: SystemClock.Minutes; enabled: sys.quietHoursOn }
    function checkFullscreen() {
        if (!sys.autoDndOn) { sys.autoDnd = false; return; }
        fsProc.running = false;
        fsProc.running = true;
    }
    IpcHandler {
        target: "autodnd"
        function check(): string { sys.checkFullscreen(); return "checking"; }
        function state(): string { return JSON.stringify({ on: sys.autoDndOn, fullscreen: sys.autoDnd, hold: sys.holdToasts, dnd: sys.dnd }); }
    }
    Timer { id: fsDebounce; interval: 350; onTriggered: sys.checkFullscreen() }
    Connections {
        target: Hyprland
        enabled: sys.autoDndOn
        function onRawEvent(ev) {
            var n = ev.name;
            if (n === "fullscreen" || n === "activewindowv2" || n === "closewindow" || n === "workspacev2" || n === "movewindowv2")
                fsDebounce.restart();
        }
    }
    Process {
        id: fsProc
        command: ["hyprctl", "activewindow", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                sys.autoDnd = !!(j && (Number(j.fullscreen) & 2) !== 0);
            }
        }
    }
    // Emitted for each fresh notification so the transient toast layer
    // (Toasts.qml) can show it briefly; the flyout reads trackedNotifications.
    signal notified(string summary, string body, string appName)
    // Critical only. HORIZON §5.3: routine notifications surface in the
    // horizon's Crest and live in the flyout — they do not get a floating
    // card, because a popup that covers your work to say a download finished
    // is a defect every desktop has agreed to ship. "Urgent" has to mean
    // something, so the one thing that still interrupts is the one the sender
    // marked critical.
    signal urgent(string summary, string body, string appName)
    // A sender REPLACED a notification it already sent (replaces_id: a countdown, a download, the volume).
    // The server changes the object it has and announces nothing, so `notified` does not come again; this does.
    // `serverId` says WHICH one: an app may have two up under the same name (two downloads), so neither the name nor
    // `oldSummary` (what it was called before) can find the card that is showing it. `words` is false when only its
    // buttons, its picture or its icon changed. It comes while notifications are held back too, because a card that is
    // already up must not keep dead buttons: ask `mayToast` before showing anything that is not up.
    signal renotified(real serverId, string summary, string body, string appName, string oldSummary, bool critical, bool words)
    // The server's id of the notification `notified` / `urgent` are speaking of, for as long as they speak; 0 = one of
    // the shell's own notices, which have none.
    property real arrivingId: 0

    // ── THE BOUND on the tracked list (WIP-661) ──────────────────────────
    // Until this existed, nothing in the whole shell ever expired, aged out
    // or capped `trackedNotifications`. Every notification was marked
    // `tracked = true` below and the ONLY removal in the build was the user
    // pressing "Clear all" in the flyout (SidePanel.qml § NOTIFICATIONS) or
    // the ✕ on one card. A session nobody clears therefore accumulated every
    // notification it had ever received, for the life of the process — and
    // with `imageSupported` on, the image-bearing ones hold their pixels too.
    // That is unbounded BY CONSTRUCTION, which is the shape of WIP-632's
    // "1.71 GB after a while": not a spike, a floor that only rises.
    //
    // The policy, and what it costs the person using this:
    //   · CAP — at most `notifCap` notifications are ever tracked. Past that
    //     the OLDEST are expired. Oldest is the honest choice: it is the one
    //     whose toast fired longest ago, the one that has been sitting in the
    //     flyout the longest, and the one at the TOP of the list the flyout
    //     draws. What a user loses: if more than notifCap arrive without ever
    //     clearing, the earliest ones are no longer in the flyout.
    //   · AGE-OUT — a notification older than `notifMaxAgeMs` is expired.
    //     What a user loses: something that arrived more than a day ago,
    //     was never cleared and was never acted on is gone. Critical urgency
    //     is EXEMPT from the age-out, because the spec says a critical
    //     notification does not time out and because this shell already threw
    //     it on screen as a floating card (see `urgent` above) — it was seen.
    //   · Critical is NOT exempt from the cap. Exempting it there would put
    //     the unbounded path straight back for exactly the sender most likely
    //     to flood, which is the bug this row exists to close.
    //
    // Both run on the ONE path that adds a notification, so the tracked list
    // cannot pass the cap even momentarily and the shell keeps NO clock of
    // its own — a timer here would be an idle cost the design refuses to pay
    // (Bar.qml § the Meridian records the same reasoning for the clock), and
    // nothing can grow while nothing is arriving.
    readonly property int notifCap: 100
    readonly property int notifMaxAgeMs: 24 * 60 * 60 * 1000
    // id → { t: arrival epoch ms, n: arrival sequence }. REBUILT from the live
    // model on every trim rather than appended to, so it can never outgrow or
    // outlive the model it describes — a leak fixer that leaks is the one joke
    // this row cannot afford.
    //
    // Why a sequence number and not just the clock: a FLOOD is the exact case
    // the cap defends against, and a flood arrives inside one millisecond, so
    // every stamp would be equal and Array.sort is not required to be stable.
    // With equal keys the cap could evict the notification that just arrived —
    // the newest, the one that is certainly unseen — which is the one outcome
    // this row forbids. `n` makes arrival order a TOTAL order; `t` is only ever
    // asked how old something is. `real`, not `int`: doubles are exact to 2^53,
    // and a 32-bit counter is a wrap nobody would ever find.
    property var notifBorn: ({})
    property real notifSeq: 0

    function trimNotifications() {
        var model = sys.notifServer ? sys.notifServer.trackedNotifications : null;
        var list = model ? (model.values || []) : [];
        var now = Date.now();
        var i;
        // 1 · stamp what is new, forget what is gone.
        var born = {};
        for (i = 0; i < list.length; i++) {
            var k = "" + list[i].id;
            if (sys.notifBorn[k] !== undefined) {
                born[k] = sys.notifBorn[k];
            } else {
                sys.notifSeq = sys.notifSeq + 1;
                born[k] = { t: now, n: sys.notifSeq };
            }
        }
        // Expiring mutates the model we would be walking, so decide against a
        // copy and act afterwards — clearNotifications() records the same trap.
        var copy = list.slice();
        var doomed = [];
        // 2 · the age-out.
        for (i = 0; i < copy.length; i++) {
            if (copy[i].urgency === NotificationUrgency.Critical)
                continue;
            if (now - born["" + copy[i].id].t >= sys.notifMaxAgeMs)
                doomed.push(copy[i]);
        }
        // 3 · the cap, oldest first.
        var kept = [];
        for (i = 0; i < copy.length; i++)
            if (doomed.indexOf(copy[i]) < 0)
                kept.push(copy[i]);
        kept.sort(function (a, b) {
            return born["" + a.id].n - born["" + b.id].n;
        });
        for (i = 0; kept.length - i > sys.notifCap; i++)
            doomed.push(kept[i]);
        // 4 · forget the stamps of what is about to go, THEN publish the map.
        //     Stamping before the eviction and publishing before it was the
        //     harness's one real catch: the map came out one entry longer than
        //     the model every time it evicted, so between trims it carried the
        //     dead. Self-correcting, but this row is about things that carry
        //     what nobody is using.
        for (i = 0; i < doomed.length; i++)
            delete born["" + doomed[i].id];
        sys.notifBorn = born;
        // 5 · expire(), never dismiss(): the sending application is told the
        //     truth over the bus — this one timed out; the user did not wave
        //     it away, and an app that reopens on Dismissed would be lied to.
        for (i = 0; i < doomed.length; i++)
            doomed[i].expire();
    }

    // ══ PER-APP NOTIFICATION RULES (TRK-3217) ══════════════════════════
    // The Settings notifications flyout offers a per-app Allow and a per-app
    // Sound. They are settings, so they live in `settings.json` like every
    // other one, under a single `notify_apps` object keyed by the app name
    // the notification itself carries:
    //
    //     "notify_apps": { "Thunderbird": { "allow": false, "sound": true } }
    //
    // ⚠ THE RULE IS ENFORCED HERE, on the one path that turns a notification
    // into a toast and a chime — not in the flyout that draws the switches.
    // A switch whose only effect is on the surface that draws it is the
    // decorative-toggle defect the 2026-08-27 brief forbids, and this build
    // has already shipped the shape once (a Settings page for cliphist with
    // no watcher behind it).
    //
    // ABSENT MEANS ALLOWED. An app that has never been touched has no entry
    // and is not silenced — a fresh `settings.json` must behave exactly as
    // it did before this key existed.
    //
    // The record is NOT affected. A muted app's notification is still
    // tracked, so it is still in the inbox and still counted; what a mute
    // takes away is the interruption, which is the same division DND makes.
    function _appRule(appName) {
        var all = SettingsStore.value("notify_apps", null);
        if (!all || typeof all !== "object")
            return null;
        var r = all[String(appName || "")];
        return (r && typeof r === "object") ? r : null;
    }

    function appNotifyAllowed(appName) {
        var r = sys._appRule(appName);
        return !(r && r.allow === false);
    }

    function appNotifySound(appName) {
        var r = sys._appRule(appName);
        return !(r && r.sound === false);
    }

    // Write one field of one app's rule without disturbing the others. A
    // read-modify-write of the whole object, because `SettingsStore.setValue`
    // replaces the value at a key and a per-field write would drop the rest.
    function setAppNotifyRule(appName, field, value) {
        var name = String(appName || "");
        if (name === "")
            return;
        var all = SettingsStore.value("notify_apps", null);
        var next = {};
        if (all && typeof all === "object")
            for (var k in all)
                next[k] = all[k];
        var cur = (next[name] && typeof next[name] === "object")
                  ? next[name] : {};
        var rule = {};
        for (var f in cur)
            rule[f] = cur[f];
        rule[field] = value;
        next[name] = rule;
        SettingsStore.setValue("notify_apps", next);
    }

    // Q-038 / AUD-025: forget one app's rule (back to allowed, with sound), or allow/block every
    // listed app at once. Same `notify_apps` object, same enforcement path; rules in NotifyRules.js.
    function clearAppNotifyRule(appName) {
        SettingsStore.setValue("notify_apps", NotifyRules.withoutRule(SettingsStore.value("notify_apps", null), appName));
    }
    function setAllAppNotify(allow) {
        SettingsStore.setValue("notify_apps",
            NotifyRules.withAll(SettingsStore.value("notify_apps", null), sys.notifyApps, allow));
    }
    function hasAppNotifyRule(appName) {
        var all = SettingsStore.value("notify_apps", null);
        return !!(all && typeof all === "object" && all[String(appName || "")] !== undefined);
    }

    // Every app name this session has actually seen a notification from, in
    // first-seen order, plus every app already carrying a rule. Derived, so
    // the flyout can never list an app that has not really spoken here.
    readonly property var notifyApps: {
        var seen = [];
        var mark = {};
        var model = sys.notifServer ? sys.notifServer.trackedNotifications : null;
        var list = (model && model.values) ? model.values : [];
        for (var i = 0; i < list.length; i++) {
            var a = String(list[i].appName || "");
            if (a === "" || mark[a])
                continue;
            mark[a] = true;
            seen.push(a);
        }
        var all = SettingsStore.value("notify_apps", null);
        if (all && typeof all === "object")
            for (var k in all)
                if (!mark[k] && String(k) !== "") {
                    mark[k] = true;
                    seen.push(String(k));
                }
        return seen;
    }

    // ── arrivals, last 24 h (for Settings > Notifications' sparkline) ────────
    // `trackedNotifications` is the LIVE list (capped, aged out, cleared by the user),
    // so it cannot answer "how many came in each hour". Every arrival is stamped here
    // (ms epoch, newest last, <= 24 h old, <= 600 kept) and mirrored to
    // ~/.cache/nyxus/notif-arrivals.json so a shell restart keeps the day.
    property var notifArrivals: []
    function _pruneArrivals(list, now) {
        var cut = now - 86400000;
        var out = [];
        for (var i = 0; i < list.length; i++)
            if (list[i] >= cut && list[i] <= now + 60000)
                out.push(list[i]);
        return out.length > 600 ? out.slice(out.length - 600) : out;
    }
    function recordArrival() {
        var now = Date.now();
        var next = sys._pruneArrivals(sys.notifArrivals, now);
        next.push(now);
        sys.notifArrivals = next;
        arrivalsSave.restart();
    }
    // 24 hourly counts, oldest first, the last bucket is the hour that is still running
    function hourlyArrivals() {
        var now = Date.now();
        var b = [];
        for (var h = 0; h < 24; h++) b.push(0);
        var list = sys.notifArrivals;
        for (var i = 0; i < list.length; i++) {
            var age = Math.floor((now - list[i]) / 3600000);
            if (age >= 0 && age < 24)
                b[23 - age] += 1;
        }
        return b;
    }
    Timer { id: arrivalsSave; interval: 3000; repeat: false
        onTriggered: arrivalsFile.setText(JSON.stringify(sys._pruneArrivals(sys.notifArrivals, Date.now()))) }
    FileView {
        id: arrivalsFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/notif-arrivals.json"
        printErrors: false
        onLoaded: {
            try {
                var d = JSON.parse(arrivalsFile.text());
                if (Array.isArray(d)) {
                    var now = Date.now();
                    var merged = sys._pruneArrivals(d.map(Number).filter(function (x) { return !isNaN(x); }), now)
                        .concat(sys.notifArrivals).sort(function (a, c) { return a - c; });
                    sys.notifArrivals = sys._pruneArrivals(merged, now);
                }
            } catch (e) { }
        }
    }

    // ── notification HISTORY (the top drop-down's Notifications column) ──────
    // `trackedNotifications` is the LIVE inbox: capped, aged out after a day, and
    // emptied by Clear all in the flyout, so it cannot answer "what did I miss last
    // week". Every arrival is also written here, newest FIRST, as plain data
    // ({app, summary, body, ts, urgent}) — no Notification objects, no images — and
    // mirrored to ~/.cache/nyxus/notif-history.json so a shell restart keeps it.
    // Bounded: 400 entries and 30 days. Clearing the history never touches the
    // flyout's inbox, and clearing the inbox never touches the history.
    property var notifHistory: []
    readonly property int historyCap: 400
    readonly property real historyMaxAgeMs: 30 * 86400000
    function _pruneHistory(list, now) {
        var out = [];
        for (var i = 0; i < list.length && out.length < sys.historyCap; i++) {
            var e = list[i];
            if (e && typeof e.ts === "number" && now - e.ts < sys.historyMaxAgeMs)
                out.push(e);
        }
        return out;
    }
    function recordHistory(n) {
        sys.recordArrival();
        var e = { app: String(n.appName || ""), summary: String(n.summary || ""),
                  body: String(n.body || "").slice(0, 600), ts: Date.now(),
                  urgent: n.urgency === NotificationUrgency.Critical };
        sys.notifHistory = sys._pruneHistory([e].concat(sys.notifHistory), e.ts);
        historySave.restart();
    }
    function clearHistory() {
        sys.notifHistory = [];
        historySave.restart();
    }
    // Phase 10: one notice out of the history (the Quick Workspace's right-click "Remove from history").
    // Matched by its arrival time + summary — the history keeps plain data, no ids.
    function removeHistory(ts, summary) {
        sys.notifHistory = sys.notifHistory.filter(function (e) { return !(e.ts === ts && e.summary === summary); });
        historySave.restart();
    }
    Timer { id: historySave; interval: 2000; repeat: false
        onTriggered: historyFile.setText(JSON.stringify(sys._pruneHistory(sys.notifHistory, Date.now()))) }
    FileView {
        id: historyFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/notif-history.json"
        printErrors: false
        onLoaded: {
            try {
                var d = JSON.parse(historyFile.text());
                if (Array.isArray(d)) {
                    var have = {};
                    for (var h = 0; h < sys.notifHistory.length; h++) have[sys.notifHistory[h].ts + "|" + sys.notifHistory[h].summary] = true;
                    d = d.filter(function (x) { return x && !have[x.ts + "|" + x.summary]; });
                    var merged = sys.notifHistory.concat(d).sort(function (a, c) { return c.ts - a.ts; });
                    sys.notifHistory = sys._pruneHistory(merged, Date.now());
                }
            } catch (e) { }
        }
    }

    readonly property string hostName: hostNameFile.text().trim()
    FileView {
        id: hostNameFile
        path: "/etc/hostname"
        blockLoading: true
        printErrors: false
    }

    // proc-isolation: only the MAIN shell may be the desktop's notification service and only it nags. The lock
    // process (and any app process) loads this file too; if one of them held the bus name after a main-shell
    // crash, the restarted bar would never show another notification.
    readonly property bool owner: !Quickshell.env("NYXUS_SHELL_ROLE")
    readonly property var notifServer: notifHub.item
    LazyLoader {
        id: notifHub
        active: sys.owner
        NotificationServer {
            keepOnReload: false
            bodySupported: true
            imageSupported: true
            actionsSupported: true
            actionIconsSupported: true
            inlineReplySupported: true
            onNotification: function (n) {
                n.tracked = true;
                sys.recordHistory(n);
                // WIP-661. The bound lives HERE, on the only path that adds one,
                // and it runs before anything can return early — DND leaves below
                // without touching the list, so a silenced session would otherwise
                // be the one that grows fastest and the one nobody is watching.
                sys.trimNotifications();
                var s = n.summary || n.appName || "Notification";
                var b = n.body || "";
                var a = n.appName || "";
                var crit = n.urgency === NotificationUrgency.Critical;
                // before anything can return: a notice held back now may be replaced after the hold is over
                sys.watchReplaced(n);
                // Tracked above regardless, so DND / Quiet Hours hide the toast,
                // not the record. Same rule as Sys.announce (TRK-3193).
                if (!sys.mayToast(a, s, b, crit))
                    return;
                sys.arrivingId = n.id;
                sys.notified(s, b, a);
                if (crit)
                    sys.urgent(s, b, a);
                sys.arrivingId = 0;
                if (crit || sys.appNotifySound(a))
                    sys.playSound(crit ? "alert" : "notification");
            }
        }
    }
    // May a server notification interrupt? Asked for a new one and again for every replacement of it.
    function mayToast(a, s, b, crit) {
        var block = SettingsStore.value("notifications", null);
        var always = block && typeof block === "object" && block.alarms_always;
        if (sys.holdToasts && !(always && crit))
            return false;
        // TRK-3217 — an app the user has switched off does not interrupt.
        // Deliberately AFTER tracking and BEFORE the toast: the record
        // keeps it, the screen does not.
        // Critical alerts are never silenced by a per-app switch or Block all
        // (Q-038 D1): they are the system's way of saying something is wrong.
        if (!crit && !sys.appNotifyAllowed(a))
            return false;
        // "FLEET URGENT" from Home Base about THIS machine: the bar's HEALTH line already says it.
        // Kept in the history above; no toast, no chime.
        HealthGate.setFleetNames(SettingsStore.stringValue("fleet_names", ""));
        return !HealthGate.isOwnFleetUrgent(a, s, b, sys.hostName);
    }
    // Watch one server notification for replacements. Several of its properties change in one replacement, so the
    // word goes out once, after the last of them. The connections go when the server object goes.
    function watchReplaced(n) {
        function read() {
            var value = n.hints ? n.hints["value"] : undefined;
            return { s: String(n.summary || n.appName || "Notification"), b: String(n.body || ""),
                     v: value === undefined ? "" : String(value), crit: n.urgency === NotificationUrgency.Critical };
        }
        var was = read(), queued = false, looks = false;
        function tell() {
            var cur = read(), words = cur.s !== was.s || cur.b !== was.b || cur.v !== was.v || cur.crit !== was.crit;
            var other = looks;
            queued = looks = false;
            if (!words && !other)
                return;
            var old = was;
            was = cur;
            var a = String(n.appName || "");
            sys.renotified(n.id, cur.s, cur.b, a, old.s, cur.crit, words);
            // a countdown ticks silently; turning urgent does not
            if (cur.crit && !old.crit && sys.mayToast(a, cur.s, cur.b, cur.crit))
                sys.playSound("alert");
        }
        function changed() {
            if (!queued) {
                queued = true;
                Qt.callLater(tell);
            }
        }
        n.summaryChanged.connect(changed);
        n.bodyChanged.connect(changed);
        n.urgencyChanged.connect(changed);
        n.hintsChanged.connect(changed);
        // The server makes new objects for changed buttons and ends the old ones, so these count whatever they say now.
        function look() {
            looks = true;
            changed();
        }
        n.actionsChanged.connect(look);
        n.imageChanged.connect(look);
        n.appIconChanged.connect(look);
        n.hasInlineReplyChanged.connect(look);
        n.inlineReplyPlaceholderChanged.connect(look);
    }
    function clearNotifications() {
        var list = sys.notifServer && sys.notifServer.trackedNotifications ? notifServer.trackedNotifications.values : [];
        // Dismiss a copy — expiring mutates the model we are iterating.
        var copy = list.slice();
        for (var i = 0; i < copy.length; i++) copy[i].dismiss();
    }

    // SLEEP, the one command every menu runs (audit B2). Lock first, then sleep. A bare `systemctl suspend` left the
    // locking to hypridle's before-sleep hook, so with hypridle dead the machine slept unlocked and woke up on an open
    // desktop. The guard runs BESIDE the wait and not before it: when it has to use hyprlock it stays in front until
    // somebody unlocks, and "guard, then sleep" would only sleep after that. So go to sleep as soon as the compositor
    // says "locked", or the guard is done (it never locks an account that has no password), or after 6 s: a press on
    // Sleep must never leave the machine running in a bag. hypridle's hook still checks the lock on the way down.
    readonly property var sleepCmd: ["sh", "-c",
        'nyxus-lock-guard --now & guard=$!; end=$(($(date +%s) + 6)); '
        + 'while [ "$(timeout 2 hyprctl locked)" != true ] && kill -0 "$guard" 2>/dev/null && [ "$(date +%s)" -lt "$end" ]; do sleep 0.1; done; '
        + 'exec systemctl suspend']

    // System chimes. One helper so DND / a missing binary cannot fork a
    // second path. Hyprland already calls `nyxus-sound login|lock|unlock|logout`
    // — this is the in-process half (toast, battery, USB, Start, OSD).
    // Fail silent: execDetached with a missing binary is a no-op.
    // TRK-3180. In-shell nags (reminders, battery, disks) used to emit `notified`
    // and skip the DND check NotificationServer already has. One door:
    // toast + sound, or neither. Quiet hours use the EXISTING
    // `notifications.quiet_hours` / `quiet_from` / `quiet_to` block
    // (`nyxus-quiet-hours`, GAP-917) — this is a read at announce time,
    // not a second scheduler. `alarms_always` is the existing bypass.
    function _hhmmToMin(s) {
        var m = String(s || "").match(/^\s*(\d{1,2}):(\d{2})\s*$/);
        if (!m)
            return -1;
        var h = parseInt(m[1], 10), mi = parseInt(m[2], 10);
        if (h > 23 || mi > 59)
            return -1;
        return h * 60 + mi;
    }

    function quietHoursActive() {
        if (!sys.quietHoursOn)
            return false;
        var block = SettingsStore.value("notifications", null);
        var a = sys._hhmmToMin(block.quiet_from || "22:00");
        var b = sys._hhmmToMin(block.quiet_to || "07:00");
        if (a < 0 || b < 0 || a === b)
            return false;
        // the clock's own minute, not `new Date()`: a tick may land a few ms early and still names the right minute
        var cur = quietClock.hours * 60 + quietClock.minutes;
        if (a < b)
            return cur >= a && cur < b;
        return cur >= a || cur < b;
    }

    // `isAlarm`: an alarm or timer that went off (Reminders). Nothing holds it back, see ALARMS AND TIMERS below.
    function announce(summary, body, appName, soundEv, force, isAlarm) {
        if (isAlarm === true) {
            sys.notified(summary || "", body || "", appName || "");
            sys.ringAlarm(soundEv);
            return;
        }
        var alarm = soundEv === "alert";
        var block = SettingsStore.value("notifications", null);
        var always = block && typeof block === "object" && block.alarms_always;
        if (sys.holdToasts && !force && !(always && alarm))
            return;
        sys.notified(summary || "", body || "", appName || "");
        sys.playSound(soundEv || "notification");
    }

    // ── ALARMS AND TIMERS (audit F5) ─────────────────────────────────────────────────────────────────────────────
    // Somebody set it for this very minute, so it is shown and heard whatever else is switched off: Do Not Disturb,
    // Quiet Hours, the automatic one of a fullscreen window, focus and game mode, "Interface sounds" and its volume,
    // the mute and the per-event switches of `nyxus-sound`. That is why it does not go through playSound(), which played
    // the default one as `ui-error`: a single blip of 0.1 s at a third of the volume. Only the volume and the mute of the
    // speakers themselves still count.
    // It rings, louder with each round, until the last alarm or timer has been answered (Dismiss, Snooze or deleted:
    // Reminders.ringing), for ten minutes at most. The card stays on the screen after that.
    readonly property int alarmRingMs: 600000
    property bool alarmRinging: false
    property string _alarmSound: ""
    function ringAlarm(soundEv) {
        if (!sys.owner)
            return;
        // "alert" is what Reminders asks for when nobody picked a sound. Anything else was picked for this alarm.
        var ev = String(soundEv || "alert");
        if (!sys.alarmRinging)
            sys._alarmSound = ev === "alert" || !/^[\w-]+$/.test(ev) ? "alarm-clock-elapsed" : ev;
        sys.alarmRinging = true;
        alarmEnd.restart();
        alarmListed.restart();
        alarmProc.running = true;
    }
    function stopAlarm() {
        sys.alarmRinging = false;
        alarmEnd.stop(); alarmListed.stop(); alarmAgain.stop();
        alarmProc.running = false;
    }
    function _alarmAnswered() {
        if (!Reminders.ringing.some(function (r) { return r.kind === "alarm" || r.kind === "timer"; }))
            sys.stopAlarm();
    }
    Connections {
        // Only while something rings: Reminders uses Sys, so Sys must not need Reminders to come up.
        target: sys.alarmRinging ? Reminders : null
        function onRingingChanged() { sys._alarmAnswered(); }
    }
    Timer { id: alarmEnd; interval: sys.alarmRingMs; onTriggered: sys.stopAlarm() }
    // Reminders lists it right after announce(). One that is not on the list could never be answered: it sounds once.
    Timer { id: alarmListed; interval: 1500; onTriggered: sys._alarmAnswered() }
    // No sound came out (the sound server is restarting, say): try again as long as nobody has answered.
    Timer { id: alarmAgain; interval: 3000; onTriggered: if (sys.alarmRinging) alarmProc.running = true }
    // $1 the sound, then the folders to look for it in, best first. If it is nowhere, another alarm sound will do. The
    // player is the direct child, so ending this ends the sound at once; it also ends when the shell is gone.
    readonly property string _alarmScript:
          'name=$1; shift; f=; for n in "$name" alarm-clock-elapsed complete bell; do for d; do for e in wav oga; do\n'
        + '  [ -r "$d/$n.$e" ] && { f=$d/$n.$e; break 3; }; done; done; done\n'
        + 'p=; trap \'[ -n "$p" ] && kill "$p" 2>/dev/null; exit 0\' TERM INT HUP\n'
        + 'v=45\n'
        + 'for player in paplay pw-play canberra-gtk-play; do\n'
        + '  command -v $player >/dev/null || continue; bad=0\n'
        + '  while kill -0 "$PPID" 2>/dev/null; do\n'
        + '    case $player in\n'
        + '      paplay) paplay --volume=$((v * 65536 / 100)) --client-name="Nyxus alarm" --property=media.role=alarm "$f" & ;;\n'
        + '      pw-play) pw-play --volume=$((v / 100)).$((v / 10 % 10))$((v % 10)) --media-role=Alarm "$f" & ;;\n'
        + '      *) canberra-gtk-play -i alarm-clock-elapsed & ;;\n'
        + '    esac\n'
        + '    p=$!; if wait $p; then bad=0; else bad=$((bad + 1)); [ $bad -lt 2 ] || break; fi\n'
        + '    [ $v -ge 100 ] || v=$((v + 11)); sleep 0.5 & p=$!; wait $p\n'
        + '  done\n'
        + 'done; exit 4'
    Process {
        id: alarmProc
        command: ["sh", "-c", sys._alarmScript, "alarm-sound", sys._alarmSound,
                  (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/sounds/nyxus/stereo",
                  "/usr/share/sounds/nyxus/stereo", "/usr/share/sounds/freedesktop/stereo"]
        onExited: function (code) {
            if (!sys.alarmRinging)
                return;
            console.warn("[Sys] the alarm sound stopped by itself (" + code + "), trying again");
            alarmAgain.restart();
        }
    }

    function _endGameMode() {
        if (!sys.owner)
            return;
        Quickshell.execDetached(["nyxus-gamemode", "off"]);
    }

    function hydrateDnd() {
        var savedDnd = SettingsStore.boolValue("notify_dnd", false);
        // a mode that was on when the shell last ran is still on: it takes DND again over the saved choice
        var f = SettingsStore.boolValue("focus_mode_on", false), g = SettingsStore.boolValue("game_mode_on", false);
        sys._modeBusy = true;
        sys.focusMode = f; sys.gameMode = g;
        if (f || g) { sys._dndBeforeMode = savedDnd; sys.dnd = true; }
        else { sys.dnd = savedDnd; }
        sys._dndReady = true;
        sys._modeBusy = false;
        var q = sys._modeQueue; sys._modeQueue = [];
        for (var i = 0; i < q.length; i++) sys.applyModeAction(q[i].which, q[i].action);
    }

    onDndChanged: {
        if (!sys._dndReady || sys._modeBusy)
            return;
        if (sys.modeHold) {
            // DND switched off by hand while a mode holds it: the person wants notifications back, so the mode ends.
            if (!sys.dnd) {
                var wasGame = sys.gameMode;
                sys._modeBusy = true;
                sys.focusMode = false; sys.gameMode = false;
                sys._dndBeforeMode = false;
                sys._modeBusy = false;
                SettingsStore.setValue("focus_mode_on", false); SettingsStore.setValue("game_mode_on", false);
                SettingsStore.setValue("notify_dnd", false);
                if (wasGame)
                    sys._endGameMode();
            }
            return;
        }
        SettingsStore.setValue("notify_dnd", sys.dnd);
    }

    Connections {
        target: SettingsStore
        function onLoadedChanged() {
            if (SettingsStore.loaded)
                sys.hydrateDnd();
        }
    }

    Component.onCompleted: {
        if (String(Hyprland.requestSocketPath || "") !== "")
            sys._handsOff = Qt.createQmlObject("import Quickshell.Wayland\nIdleMonitor { timeout: 5; respectInhibitors: false }", sys, "handsoff");
        if (SettingsStore.loaded)
            sys.hydrateDnd();
        sys._hadAppRoutes = sys._routesNonEmpty(sys.appRoutes);
        sys._syncPowerSourceState();
    }

    function playSound(ev) {
        if (!ev)
            return;
        if (!Prefs.uiSounds)
            return;
        if (!sys._uiEventOn(String(ev)))
            return;
        var pct = Math.round(Math.max(0, Math.min(1, Prefs.uiSoundVolume)) * 100);
        Quickshell.execDetached(["nyxus-sound", "--ui-gain", String(pct), String(ev)]);
    }

    // TRK-1087 — Prefs mute only. Does not write .disabled files.
    // Unlock shares lock. Unmapped events stay on while the master is on.
    function _uiEventOn(name) {
        switch (name) {
        case "press":
        case "tup":
        case "ui-press":
            return Prefs.uiSoundPress;
        case "notification":
        case "notify":
        case "ui-notify":
        case "message":
            return Prefs.uiSoundNotify;
        case "knock":
        case "bump":
        case "ui-knock":
        case "wall":
            return Prefs.uiSoundKnock;
        case "lock":
        case "ui-lock":
        case "unlock":
        case "ui-unlock":
            return Prefs.uiSoundLock;
        case "audio-volume-change":
        case "volume":
            return false;
        default:
            return true;
        }
    }

    // ── battery (UPower display device) ──────────────────────────────────
    readonly property var battery: UPower.displayDevice
    readonly property bool hasBattery: battery !== null && battery.isLaptopBattery && battery.isPresent
    // UPower reports 0–100; guard the 0–1 case just in case a backend normalises.
    readonly property int batteryPercent: {
        if (!battery) return 0;
        var p = battery.percentage;
        // QA 2026-11-20: p == 1 is ambiguous (100 % normalised, or 1 % raw).
        // The energy ratio settles it rather than reading 1 % as full.
        if (p === 1 && battery.energyCapacity > 0
                && battery.energy / battery.energyCapacity < 0.5)
            return 1;
        return Math.round(p <= 1 ? p * 100 : p);
    }
    // "On AC" in practice: every power/paint consumer reads it that way, so
    // its meaning stays. What the user is SHOWN uses batteryStatusWord below.
    readonly property bool batteryCharging: battery !== null
        && (battery.state === UPowerDeviceState.Charging
            || battery.state === UPowerDeviceState.FullyCharged
            || battery.state === UPowerDeviceState.PendingCharge)
    // QA 2026-11-20: a full battery that is not taking charge (upower
    // fully-charged / sysfs "Not charging" at a charge limit) read "charging".
    readonly property bool batteryChargingNow: battery !== null
        && battery.state === UPowerDeviceState.Charging
    readonly property bool batteryFull: battery !== null
        && battery.state === UPowerDeviceState.FullyCharged
    readonly property string batteryStatusWord: {
        if (!battery) return "";
        if (battery.state === UPowerDeviceState.Charging) return qsTr("charging");
        if (battery.state === UPowerDeviceState.FullyCharged) return qsTr("full");
        if (battery.state === UPowerDeviceState.PendingCharge) return qsTr("plugged in");
        return "";
    }

    // ── the power profile in force (P1-T4) ───────────────────────────────
    // Read-only, and event-driven: Quickshell's PowerProfiles object follows
    // power-profiles-daemon over D-Bus, so nothing is polled and no process
    // is run. With no daemon it reads "balanced" and nothing that reads this
    // changes. The ambient surfaces (Swirl, the skies) rest while it says
    // power-saver, on mains as well as on battery.
    readonly property string powerProfile: PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver"
                                         : PowerProfiles.profile === PowerProfile.Performance ? "performance"
                                                                                              : "balanced"
    readonly property bool isPowerSaver: sys.powerProfile === "power-saver"
    // The one rule for "an ambient surface should rest": unplugged, or the user chose power-saver.
    readonly property bool ambientSaving: (sys.hasBattery && !sys.batteryCharging) || sys.isPowerSaver

    // ── automatic AC vs battery power profile (P1-5b) ────────────────────
    // Event-driven via UPower (`hasBattery`, `batteryCharging`) — zero polling.
    // Captures the baseline AC state once UPower finishes hydrating and reports
    // a known battery state so a shell startup or restart never overwrites the
    // user's active profile. Runs `powerprofilesctl set <target>` only on a
    // debounced AC <-> battery transition (main shell owner only) or when the
    // user explicitly applies it from Settings.
    readonly property bool autoPowerProfile: SettingsStore.boolValue("power_auto_profile", true)
    readonly property string acPowerProfile: sys._validPowerProfile(
        SettingsStore.stringValue("power_profile_ac", "balanced"), "balanced")
    readonly property string batteryPowerProfile: sys._validPowerProfile(
        SettingsStore.stringValue("power_profile_battery", "power-saver"), "power-saver")
    property string _lastAutoProfileApplied: ""
    readonly property string lastAutoProfileApplied: sys._lastAutoProfileApplied
    signal autoPowerProfileApplied(string profile, bool onAc, bool ok)

    readonly property bool _batteryPowerReady: sys.hasBattery
        && sys.battery !== null
        && (sys.battery.ready === undefined || sys.battery.ready === true)
        && sys.battery.state !== UPowerDeviceState.Unknown
    property bool _acStateKnown: false
    property bool _lastOnAc: false
    property string _autoPowerRunningTarget: ""
    property bool _autoPowerRunningOnAc: false
    property string _autoPowerQueuedTarget: ""
    property bool _autoPowerQueuedOnAc: false
    property bool _autoPowerExitHandled: false
    property bool _autoPowerFallbackAttempted: false
    property string _autoPowerStderr: ""
    property string _autoPowerLastWarn: ""

    function _validPowerProfile(p, fallback) {
        const s = String(p || "").trim();
        switch (s) {
        case "power-saver":
        case "balanced":
        case "performance":
            return s;
        default:
            return fallback;
        }
    }

    function _syncPowerSourceState() {
        if (!sys.hasBattery) {
            sys._acStateKnown = false;
            autoPowerDebounce.stop();
            return;
        }
        if (!sys._batteryPowerReady)
            return;
        if (!sys._acStateKnown) {
            sys._acStateKnown = true;
            sys._lastOnAc = sys.batteryCharging;
            return;
        }
        if (sys.batteryCharging === sys._lastOnAc) {
            autoPowerDebounce.stop();
            return;
        }
        if (!sys.owner) {
            sys._lastOnAc = sys.batteryCharging;
            return;
        }
        autoPowerDebounce.restart();
    }

    onHasBatteryChanged: sys._syncPowerSourceState()
    onBatteryChargingChanged: sys._syncPowerSourceState()
    on_BatteryPowerReadyChanged: sys._syncPowerSourceState()

    Timer {
        id: autoPowerDebounce
        interval: 600
        repeat: false
        onTriggered: {
            if (!sys.owner || !sys._batteryPowerReady || !sys._acStateKnown)
                return;
            const onAc = sys.batteryCharging;
            if (onAc === sys._lastOnAc)
                return;
            sys._lastOnAc = onAc;
            if (SettingsStore.loaded && sys.autoPowerProfile)
                sys.applyAutoPowerProfile(false);
        }
    }

    function _startAutoPowerProc(want, onAc) {
        const target = sys._validPowerProfile(want, "");
        if (target === "")
            return false;
        if (autoPowerProc.running) {
            if (sys._autoPowerRunningTarget === target) {
                sys._autoPowerQueuedTarget = "";
                return true;
            }
            sys._autoPowerQueuedTarget = target;
            sys._autoPowerQueuedOnAc = onAc;
            return true;
        }
        sys._autoPowerExitHandled = false;
        sys._autoPowerStderr = "";
        sys._autoPowerRunningTarget = target;
        sys._autoPowerRunningOnAc = onAc;
        autoPowerProc.command = ["powerprofilesctl", "set", target];
        autoPowerProc.running = true;
        return true;
    }

    function applyAutoPowerProfile(force) {
        if (!sys.hasBattery || !sys.autoPowerProfile)
            return false;
        const isForced = force === true;
        if (!isForced) {
            if (!sys.owner || !sys._batteryPowerReady || !sys._acStateKnown || !SettingsStore.loaded)
                return false;
        } else {
            autoPowerDebounce.stop();
            if (sys._batteryPowerReady) {
                sys._acStateKnown = true;
                sys._lastOnAc = sys.batteryCharging;
            }
        }
        const onAc = sys.batteryCharging;
        const want = onAc ? sys.acPowerProfile : sys.batteryPowerProfile;
        sys._autoPowerFallbackAttempted = false;
        return sys._startAutoPowerProc(want, onAc);
    }

    Process {
        id: autoPowerProc
        running: false
        stderr: StdioCollector {
            id: autoPowerErr
            onStreamFinished: sys._autoPowerStderr = String(this.text || "").trim()
        }
        onExited: function (code) {
            sys._autoPowerExitHandled = true;
            const applied = sys._autoPowerRunningTarget;
            const onAc = sys._autoPowerRunningOnAc;
            const errText = String(sys._autoPowerStderr || autoPowerErr.text || "").trim();
            sys._autoPowerRunningTarget = "";
            if (code === 0) {
                sys._lastAutoProfileApplied = applied;
                sys._autoPowerLastWarn = "";
                sys._autoPowerFallbackAttempted = false;
                sys.autoPowerProfileApplied(applied, onAc, true);
            } else if (applied === "performance" && !sys._autoPowerFallbackAttempted
                       && errText.indexOf("balanced") >= 0 && sys._autoPowerQueuedTarget === "") {
                sys._autoPowerFallbackAttempted = true;
                if (sys._autoPowerLastWarn !== "fallback:performance") {
                    sys._autoPowerLastWarn = "fallback:performance";
                    console.warn("[Sys] powerprofilesctl: 'performance' unavailable, falling back to 'balanced'");
                }
                Qt.callLater(function () {
                    sys._startAutoPowerProc("balanced", onAc);
                });
                return;
            } else {
                const warnKey = applied + ":" + code;
                if (sys._autoPowerLastWarn !== warnKey) {
                    sys._autoPowerLastWarn = warnKey;
                    console.warn("[Sys] powerprofilesctl set " + applied + " failed (exit " + code + ")"
                                 + (errText !== "" ? ": " + errText : ""));
                }
                sys._autoPowerFallbackAttempted = false;
                sys.autoPowerProfileApplied(applied, onAc, false);
            }
            if (sys._autoPowerQueuedTarget !== "") {
                const nextTarget = sys._autoPowerQueuedTarget;
                const nextOnAc = sys._autoPowerQueuedOnAc;
                sys._autoPowerQueuedTarget = "";
                sys._autoPowerFallbackAttempted = false;
                Qt.callLater(function () {
                    sys._startAutoPowerProc(nextTarget, nextOnAc);
                });
            }
        }
        onRunningChanged: {
            if (!autoPowerProc.running && !sys._autoPowerExitHandled && sys._autoPowerRunningTarget !== "") {
                const failed = sys._autoPowerRunningTarget;
                const onAc = sys._autoPowerRunningOnAc;
                sys._autoPowerRunningTarget = "";
                sys._autoPowerQueuedTarget = "";
                sys._autoPowerFallbackAttempted = false;
                if (sys._autoPowerLastWarn !== "start:" + failed) {
                    sys._autoPowerLastWarn = "start:" + failed;
                    console.warn("[Sys] powerprofilesctl unavailable (could not start)");
                }
                sys.autoPowerProfileApplied(failed, onAc, false);
            }
        }
    }

    // ── audio (the sink that actually makes sound) ────────────────────
    // PipeWire's default is often Easy Effects, a virtual node. wpctl and
    // `defaultAudioSink.audio.volume` move that node's fader, the OSD
    // changes, and the DAC does not — EE already captured the stream at
    // unity and plays it out Speakers/Headphones. Volume must follow the
    // hardware (or Bluetooth) sink, not the filter.
    readonly property var sink: sys._audTest ? sys._audTestSink : Pipewire.defaultAudioSink
    readonly property var playbackSink: {
        var def = sys.sink;
        if (!def)
            return null;
        var nm = String(def.name || "").toLowerCase();
        var ds = String(def.description || "").toLowerCase();
        var virt = nm.indexOf("easyeffects") >= 0 || ds.indexOf("easy effects") >= 0
                || nm.indexOf("jamesdsp") >= 0;
        if (!virt)
            return def;
        var all = Pipewire.nodes ? Pipewire.nodes.values : [];
        var analog = null;
        for (var i = 0; i < all.length; i++) {
            var n = all[i];
            if (!n || n === def || !n.isSink || n.isStream)
                continue;
            var nname = String(n.name || "").toLowerCase();
            var ndesc = String(n.description || "").toLowerCase();
            if (nname.indexOf("easyeffects") >= 0 || ndesc.indexOf("easy effects") >= 0)
                continue;
            if (ndesc.indexOf("hdmi") >= 0 || ndesc.indexOf("displayport") >= 0)
                continue;
            if (nname.indexOf("pro-output") >= 0)
                continue;
            var lab = ndesc + " " + nname;
            if (lab.indexOf("headphone") >= 0 || lab.indexOf("headset") >= 0)
                return n;
            if (nname.indexOf("bluez_output") >= 0)
                return n;
            if (lab.indexOf("speaker") >= 0 || lab.indexOf("analog") >= 0)
                analog = analog || n;
        }
        return analog || def;
    }
    // sound-balance-1212: left / right balance belongs to the output itself: it is the output's two channel levels, and the
    // sound system remembers them per device exactly as it remembers the volume. Nothing is stored here but the lean of an
    // output whose volume is at zero (two zeros hold no lean). With the balance centred, volume and setVolume are exactly
    // as they were: one level for the whole output.
    readonly property var _chan: (playbackSink && playbackSink.audio && playbackSink.audio.volumes) ? playbackSink.audio.volumes : []
    readonly property bool canBalance: _chan.length === 2
    readonly property real _loud: canBalance ? Math.max(_chan[0], _chan[1]) : 0
    property var _leanAtZero: ({})
    readonly property real balance: {       // -1 all left … 0 centred … +1 all right
        if (!canBalance) return 0;
        if (_loud <= 0.0005) return Number(_leanAtZero[String(playbackSink.name || "")]) || 0;
        var d = (_chan[1] - _chan[0]) / _loud;
        return Math.abs(d) < 0.02 ? 0 : Math.max(-1, Math.min(1, d));
    }
    function _split(v, b) { return [v * (b > 0 ? 1 - b : 1), v * (b < 0 ? 1 + b : 1)]; }
    function _keepLean(b) { var m = {}, k; for (k in _leanAtZero) m[k] = _leanAtZero[k]; m[String(playbackSink.name || "")] = b; _leanAtZero = m; }
    function setBalance(b) {
        if (!canBalance) return;
        b = Math.max(-1, Math.min(1, Number(b) || 0));
        if (Math.abs(b) < 0.02) b = 0;
        var v = balance !== 0 ? _loud : playbackSink.audio.volume;
        _keepLean(b);
        playbackSink.audio.volumes = _split(v, b);
    }
    readonly property real volume: !(playbackSink && playbackSink.audio) ? 0 : balance !== 0 ? _loud : playbackSink.audio.volume
    readonly property bool muted: (playbackSink && playbackSink.audio) ? playbackSink.audio.muted : false
    function setVolume(v) {
        if (!(playbackSink && playbackSink.audio)) return;
        v = Math.max(0, Math.min(1, v));
        var b = balance;
        if (b !== 0) { _keepLean(b); playbackSink.audio.volumes = _split(v, b); }
        else playbackSink.audio.volume = v;
    }
    function toggleMute() {
        if (playbackSink && playbackSink.audio)
            playbackSink.audio.muted = !playbackSink.audio.muted;
    }
    readonly property var source: sys._audTest ? sys._audTestSource : Pipewire.defaultAudioSource
    readonly property bool micMuted: (source && source.audio) ? source.audio.muted : false
    function toggleMic() {
        if (source && source.audio)
            source.audio.muted = !source.audio.muted;
    }
    // Track both: default so the picker stays live, playback so the fader
    // is the DAC Easy Effects is writing to.
    PwObjectTracker {
        objects: {
            var o = [];
            if (sys.sink)
                o.push(sys.sink);
            if (sys.playbackSink && sys.playbackSink !== sys.sink)
                o.push(sys.playbackSink);
            if (sys.source)
                o.push(sys.source);
            return sys._audTest ? [] : o;
        }
    }

    readonly property var _pwNodes: Pipewire.nodes ? Pipewire.nodes.values : []

    // ── audio outputs ────────────────────────────────────────────────────
    // Every real sink Pipewire knows about, so the flyout can offer a picker
    // instead of a volume slider that silently applies to whatever the
    // system happens to have chosen. Streams are excluded — those are
    // applications playing audio, not devices you can send audio to.
    readonly property var audioSinks: {
        if (sys._audTest) return sys._audTestSinks;
        var out = [];
        var seen = {};
        var all = sys._pwNodes;
        for (var i = 0; i < all.length; i++) {
            var n = all[i];
            if (!n || !n.isSink || n.isStream)
                continue;
            // WIP-102. The owner's machine listed "HDMI 1", "HDMI 2", "HDMI 3"
            // on a laptop with ONE HDMI port, and he could not tell what any of
            // them were. PipeWire enumerates a card's HDMI outputs per profile,
            // so the extras are ports that exist in the codec and are attached
            // to nothing. The old code knew (see the note this replaces) and
            // only capped the list at five, which hides the fourth without
            // making the first three mean anything.
            //
            // Collapse by the name a PERSON would read. Two entries that say
            // the same thing are the same choice as far as the picker is
            // concerned, and the first one wins because the current sink is
            // sorted to the front below.
            var label = sys.sinkLabel(n);
            if (seen[label])
                continue;
            seen[label] = true;
            out.push(n);
        }
        out.sort(function (a, b) {
            if ((a === sys.sink) !== (b === sys.sink)) return a === sys.sink ? -1 : 1;
            return 0;
        });
        return out.slice(0, 5);
    }

    // The label a person reads in the picker. `description` first, because it
    // is the human string ("Built-in Audio Analog Stereo") where `nickname` is
    // often the raw port ("HDMI 3"); `name` last, because it is the PipeWire
    // node id and is never fit to show.
    //
    // The rewrites below turn what is left into where the sound comes out,
    // which is the only thing the person choosing actually wants to know.
    // Deliberately conservative: anything unrecognised is passed through
    // rather than mangled, so a device we have not seen still reads sensibly.
    function sinkLabel(n) {
        if (!n) return "";
        var raw = n.description || n.nickname || n.name || "Output";
        var s = String(raw);
        var low = s.toLowerCase();

        if (low.indexOf("bluez") >= 0 || low.indexOf("bluetooth") >= 0)
            return n.nickname || "Bluetooth";
        if (low.indexOf("hdmi") >= 0 || low.indexOf("displayport") >= 0)
            return "HDMI";                       // the display, whichever port
        if (low.indexOf("headphone") >= 0 || low.indexOf("headset") >= 0)
            return "Headphones";
        if (low.indexOf("usb") >= 0)
            return n.nickname || "USB audio";
        if (low.indexOf("speaker") >= 0 || low.indexOf("analog") >= 0
            || low.indexOf("built-in") >= 0 || low.indexOf("internal") >= 0)
            return "Speakers";
        return s;
    }
    function setSink(n) {
        if (!n) return;
        if (sys._audTest) {                      // harness: flip the fake default, say so in the log (read-back)
            sys._audTestDefault = String(n.name || "");
            console.log("[audtest] setSink -> " + sys._audTestDefault);
            return;
        }
        Pipewire.preferredDefaultAudioSink = n;
    }

    // ── audio inputs (P1-4 · physical microphones / line-in) ─────────────
    // Every real Audio/Source PipeWire knows about (excluding monitor
    // sources and internal peak meters), deduplicated by readable name with
    // the current default microphone first.
    readonly property var audioSources: {
        if (sys._audTest) return sys._audTestSources;
        const out = [];
        const seen = {};
        const all = sys._pwNodes;
        for (let i = 0; i < all.length; i++) {
            const n = all[i];
            if (!n || n.isSink || n.isStream)
                continue;
            const cls = n.properties ? String(n.properties["media.class"] || "") : "";
            if (cls !== "Audio/Source")
                continue;
            const nm = String(n.name || "");
            if (nm === "quickshell-peak-monitor" || (nm.length >= 8 && nm.slice(-8) === ".monitor"))
                continue;
            const label = sys.sourceLabel(n);
            if (label === "" || seen[label])
                continue;
            seen[label] = true;
            out.push(n);
        }
        out.sort(function (a, b) {
            if ((a === sys.source) !== (b === sys.source)) return a === sys.source ? -1 : 1;
            return 0;
        });
        return out;
    }
    function sourceLabel(n) {
        if (!n) return "";
        const p = n.properties || ({});
        const raw = p["node.nick"] || n.description || n.nickname || n.name || "Microphone";
        return String(raw);
    }
    function setSource(n) {
        if (!n) return;
        if (sys._audTest) {
            sys._audTestDefaultSource = String(n.name || "");
            console.log("[audtest] setSource -> " + sys._audTestDefaultSource);
            return;
        }
        Pipewire.preferredDefaultAudioSource = n;
    }

    // ── per-application volume (WIP-702 · GAP-926) ───────────────────────
    // The flyout could move ONE slider — the master — so turning a video down
    // without turning the music down meant opening `pavucontrol`, a GTK2
    // window in nobody's theme. Windows and macOS both give you a slider per
    // playing app in the panel you already opened; this is that list.
    //
    // NO NEW BACKEND AND NO POLLING. `Quickshell.Services.Pipewire` is
    // already this file's audio source — the master slider, the mute and the
    // output picker all come from it — and `Pipewire.nodes` is a live model:
    // a stream appearing or vanishing re-evaluates this binding on its own,
    // which is why there is no timer here and no list to reconcile by hand.
    //
    // WHAT COUNTS AS AN APP STREAM: the same PipeWire media.class Settings ▸
    // Sound already uses, `Stream/Output/Audio`. Live `pactl list sink-inputs`
    // on the owner's machine showed Nyxus Media and Chromium with exactly
    // that class and per-sink-input volumes; Stream/Input/Audio rows were
    // parec/cava capture clients and do not belong in a playback mixer.
    //
    // `n.audio` is required, not assumed: a node can exist for a beat before
    // its audio interface is bound, and a row whose slider has nothing behind
    // it is a control that lies.
    readonly property var appStreams: {
        if (sys._audTest) return sys._audTestStreams;
        var out = [];
        var all = sys._pwNodes;
        for (var i = 0; i < all.length; i++) {
            var n = all[i];
            var cls = (n && n.properties) ? String(n.properties["media.class"] || "") : "";
            if (!n || cls !== "Stream/Output/Audio" || !n.audio) continue;
            out.push(n);
        }
        out.sort(function (a, b) {
            return sys.streamLabel(a).localeCompare(sys.streamLabel(b));
        });
        return out;
    }

    // ⚠ THE TRACKER IS WHAT MAKES THE SLIDERS LIVE. A PwNode's `audio`
    // interface is not bound until something asks for it — the same reason
    // the default sink above has a tracker of its own. Without this the rows
    // would draw and then never move, and worse, writing a volume would go
    // nowhere. The list is bound, so a stream that goes away is untracked in
    // the same evaluation that drops its row: nothing to leak, nothing to
    // clean up on a timer.
    PwObjectTracker { objects: sys._audTest ? [] : sys.appStreams }

    // ── per-application microphone / input streams (P1-4) ────────────────
    // Real apps capturing from a microphone (`Stream/Input/Audio` with a live
    // audio interface), filtering out sink-monitor captures and internal
    // visualizers / level meters so cava, parec, beat engines, pavucontrol
    // peak meters and desktop-audio recorders never appear as mic clients.
    function _isInternalInputStream(n) {
        if (!n) return true;
        const p = n.properties || ({});
        if (String(p["stream.capture.sink"] || "").toLowerCase() === "true")
            return true;
        const target = String(p["target.object"] || p["node.target"] || "").toLowerCase();
        if (target.length >= 8 && target.slice(-8) === ".monitor")
            return true;
        const name = String(n.name || "").toLowerCase();
        const app = String(p["application.name"] || "").toLowerCase();
        const bin = String(p["application.process.binary"] || "").toLowerCase();
        const media = String(p["media.name"] || "").toLowerCase();
        if (name === "quickshell-peak-monitor" || media === "peak detect")
            return true;
        const ignored = [
            "cava",
            "parec",
            "nyxus-beat-engine",
            "pavucontrol",
            "pavucontrol-qt",
            "pulseaudio volume control",
            "pipewire-pulse",
            "quickshell-peak-monitor"
        ];
        for (let i = 0; i < ignored.length; i++) {
            const ig = ignored[i];
            if (name === ig || app === ig || bin === ig)
                return true;
        }
        return false;
    }
    readonly property var appInputStreams: {
        if (sys._audTest) return sys._audTestInputStreams;
        const out = [];
        const all = sys._pwNodes;
        for (let i = 0; i < all.length; i++) {
            const n = all[i];
            const cls = (n && n.properties) ? String(n.properties["media.class"] || "") : "";
            if (!n || cls !== "Stream/Input/Audio" || !n.audio) continue;
            if (sys._isInternalInputStream(n)) continue;
            out.push(n);
        }
        out.sort(function (a, b) {
            return sys.streamLabel(a).localeCompare(sys.streamLabel(b));
        });
        return out;
    }
    PwObjectTracker { objects: sys._audTest ? [] : sys.appInputStreams }

    // The name a person reads. `application.name` is what the app declares
    // about ITSELF ("Chromium", "mpv"); `media.name` is what is playing and
    // is often a URL or a file path, so it is a subtitle and never the title.
    // `description`/`nickname` last, because those are frequently the raw
    // node string. Deliberately conservative — anything unrecognised is
    // passed through rather than mangled, exactly like `sinkLabel`.
    function streamLabel(n) {
        if (!n) return "";
        var p = n.properties || ({});
        var name = p["application.name"] || n.description || n.nickname || n.name;
        return String(name || "Application");
    }
    function streamDetail(n) {
        if (!n) return "";
        var p = n.properties || ({});
        var media = p["media.name"] || "";
        var label = sys.streamLabel(n);
        // Never repeat the title back as its own subtitle.
        return (media && String(media) !== label) ? String(media) : "";
    }
    function streamIcon(n) {
        if (!n) return "";
        var p = n.properties || ({});
        return String(p["application.icon-name"] || "");
    }
    // ── per-app output device (Q-023 · aud-devices) ──────────────────────
    // Which output each app plays on, remembered by the app's own name in the
    // additive settings key `audio_app_routes` ({ "<app name>": "<sink node.name>" }).
    // Routing = PipeWire's own `target.object` metadata on the stream node
    // (`pw-metadata`, a plain user-session tool, no polkit); WirePlumber follows it.
    // A saved route is re-applied once for every stream that appears. "" = follow
    // the system default (the route is forgotten and the metadata cleared).
    readonly property var appRoutes: {
        var v = SettingsStore.value("audio_app_routes", null);
        return (v && typeof v === "object") ? v : ({});
    }
    property var _routeApplied: ({})
    property bool _routeWrite: false
    property bool _hadAppRoutes: false
    function _routesNonEmpty(v) {
        if (!v || typeof v !== "object") return false;
        return Object.keys(v).length > 0;
    }
    // Harness only: NYXUS_AUDIO_TEST=<file.json> ({ sinks:[{name,description}], streams:[{id,app,media}] })
    // stands in for PipeWire, which the sealed fence does not have. Never set on a real session.
    readonly property string _audTestFile: Quickshell.env("NYXUS_AUDIO_TEST") || ""
    readonly property bool _audTest: sys._audTestFile !== ""
    readonly property bool audioTestMode: sys._audTest
    property var _audTestSinks: []
    property var _audTestStreams: []
    property var _audTestSources: []
    property var _audTestInputStreams: []
    property string _audTestDefault: ""          // node.name of the fake default output ("" = none)
    property string _audTestFileDefault: "\u0000"  // last `default` seen in the file (only a CHANGE there moves the default)
    property string _audTestDefaultSource: ""
    property string _audTestFileDefaultSource: "\u0000"
    property string _audTestRaw: ""
    property var _audTestCache: ({})             // keeps one object per sink name so identity (===) is stable
    property var _audTestSourceCache: ({})       // keeps one object per source name so identity (===) is stable
    // The fake default: the chosen one if it is still plugged in, else the first remaining output (what
    // PipeWire does when the default disappears), else nothing.
    readonly property var _audTestSink: {
        const l = sys._audTestSinks;
        for (let i = 0; i < l.length; i++)
            if (l[i].name === sys._audTestDefault) return l[i];
        return l.length > 0 ? l[0] : null;
    }
    readonly property var _audTestSource: {
        const l = sys._audTestSources;
        for (let i = 0; i < l.length; i++)
            if (l[i].name === sys._audTestDefaultSource) return l[i];
        return l.length > 0 ? l[0] : null;
    }
    // The file is re-read every second, so a test can plug / unplug an output, add a stream or drop
    // the default mid-run by rewriting it (`run` verb). Unchanged text is ignored.
    Timer {
        interval: 1000; repeat: true; running: sys._audTest
        onTriggered: if (!audTestProc.running) audTestProc.running = true
    }
    Process {
        id: audTestProc
        running: sys._audTest
        command: ["cat", sys._audTestFile]
        stdout: StdioCollector {
            onStreamFinished: {
                if (this.text === sys._audTestRaw) return;
                try {
                    const d = JSON.parse(this.text);
                    sys._audTestRaw = this.text;
                    const cache = sys._audTestCache;
                    sys._audTestSinks = (d.sinks || []).map(function (x) {
                        var o = cache[x.name];
                        if (!o) {
                            o = { name: x.name, description: x.description, nickname: "", isSink: true, isStream: false, audio: { volume: 1, muted: false } };
                            cache[x.name] = o;
                        }
                        return o;
                    });
                    sys._audTestStreams = (d.streams || []).map(function (x) {
                        return { id: x.id, name: x.app, description: x.app, nickname: "", audio: { volume: 0.6, muted: false },
                                 properties: { "application.name": x.app, "media.name": x.media || "" } };
                    });
                    const srcCache = sys._audTestSourceCache;
                    sys._audTestSources = (d.sources || []).map(function (x) {
                        let o = srcCache[x.name];
                        if (!o) {
                            o = { name: x.name, description: x.description, nickname: "", isSink: false, isStream: false, audio: { volume: 1, muted: false },
                                  properties: { "media.class": "Audio/Source" } };
                            srcCache[x.name] = o;
                        }
                        return o;
                    });
                    sys._audTestInputStreams = (d.inputStreams || []).map(function (x) {
                        return { id: x.id, name: x.app, description: x.app, nickname: "", audio: { volume: 0.8, muted: false },
                                 properties: { "media.class": "Stream/Input/Audio", "application.name": x.app, "media.name": x.media || "" } };
                    });
                    const fd = d.default === undefined ? "" : String(d.default);
                    if (fd !== sys._audTestFileDefault) { sys._audTestFileDefault = fd; sys._audTestDefault = fd; }
                    const fds = d.defaultSource === undefined ? "" : String(d.defaultSource);
                    if (fds !== sys._audTestFileDefaultSource) { sys._audTestFileDefaultSource = fds; sys._audTestDefaultSource = fds; }
                } catch (e) { console.warn("NYXUS_AUDIO_TEST unreadable: " + e); }
            }
        }
    }
    // Per-STREAM picks (D3): two streams from one app (two browser tabs) can sit on different
    // outputs, so the row's route is the stream's own pick if it has one, else the app's remembered
    // route. Stream ids are per-session, so the picks live in memory; the app route is what persists.
    property var _streamPick: ({})
    function appRouteFor(n) {
        if (!n) return "";
        var pk = sys._streamPick;
        if (pk[n.id] !== undefined) return String(pk[n.id]);
        return String(sys.appRoutes[sys.streamLabel(n)] || "");
    }
    function sinkByName(name) {
        if (sys._audTest) {
            for (let t = 0; t < sys._audTestSinks.length; t++)
                if (sys._audTestSinks[t].name === name) return sys._audTestSinks[t];
            return null;
        }
        const all = sys._pwNodes;
        for (let i = 0; i < all.length; i++) {
            const n = all[i];
            if (n && n.isSink && !n.isStream && String(n.name || "") === name) return n;
        }
        return null;
    }
    function _pwTarget(n, name) {
        if (!n || n.id === undefined || n.id === null || String(n.id) === "") return;
        Quickshell.execDetached(name !== ""
            ? ["pw-metadata", String(n.id), "target.object", name]
            : ["pw-metadata", "-d", String(n.id), "target.object"]);
    }
    // Move ONE stream now and remember the choice for the app's next streams. sinkNode null = system default.
    function routeStream(n, sinkNode) {
        if (!n) return;
        var key = sys.streamLabel(n);
        var pick = {};
        for (var q in sys._streamPick) pick[q] = sys._streamPick[q];
        // Siblings of the same app keep the output they have now: pin them before the app route changes.
        var list = sys.appStreams || [];
        for (let i = 0; i < list.length; i++) {
            const o = list[i];
            if (o.id !== n.id && pick[o.id] === undefined && sys.streamLabel(o) === key)
                pick[o.id] = sys.appRouteFor(o);
        }
        var name = sinkNode && sinkNode.name ? String(sinkNode.name) : "";
        pick[n.id] = name;
        sys._streamPick = pick;
        var next = {};
        for (var k in sys.appRoutes) next[k] = sys.appRoutes[k];
        if (name !== "") next[key] = name;
        else delete next[key];
        sys._routeWrite = true;
        if (Object.keys(next).length === 0) SettingsStore.clearValue("audio_app_routes");
        else SettingsStore.setValue("audio_app_routes", next);
        sys._routeWrite = false;
        sys._pwTarget(n, name);
        var done = sys._routeApplied; if (name !== "") done[n.id] = name; else delete done[n.id]; sys._routeApplied = done;
    }
    function resetAppRoutes() {
        sys._streamPick = ({});
        sys._inputStreamPick = ({});
        Qt.callLater(sys.applyRoutes);
        Qt.callLater(sys.applyInputRoutes);
    }
    // done[id] = the output name last pushed to that stream. A route whose output is gone is
    // forgotten, so the same output coming back (re-plugged while the app keeps playing) is pushed again (D2).
    function applyRoutes() {
        var list = sys.appStreams || [];
        var done = sys._routeApplied;
        var live = {};
        for (let i = 0; i < list.length; i++) {
            const n = list[i];
            live[n.id] = true;
            const want = sys.appRouteFor(n);
            if (want === "") {
                if (done[n.id]) {
                    sys._pwTarget(n, "");
                    delete done[n.id];
                }
                continue;
            }
            if (!sys.sinkByName(want)) { delete done[n.id]; continue; }
            if (done[n.id] === want) continue;
            sys._pwTarget(n, want);
            done[n.id] = want;
        }
        for (var id in done) if (!live[id]) delete done[id];     // forget streams that ended
        sys._routeApplied = done;
        var pk = sys._streamPick, ch = false, np = {};
        for (var pid in pk) { if (live[pid]) np[pid] = pk[pid]; else ch = true; }
        if (ch) sys._streamPick = np;
    }
    onAudioSinksChanged: Qt.callLater(sys.applyRoutes)
    onAppStreamsChanged: Qt.callLater(sys.applyRoutes)
    onAppRoutesChanged: {
        var has = sys._routesNonEmpty(sys.appRoutes);
        if (!has && sys._hadAppRoutes && !sys._routeWrite)
            sys._streamPick = ({});
        sys._hadAppRoutes = has;
        Qt.callLater(sys.applyRoutes);
    }

    // ── per-app microphone / input device (P1-4) ─────────────────────────
    // Mirrors `appRoutes` above for `Stream/Input/Audio` nodes, persisted in
    // `audio_app_input_routes` ({ "<app name>": "<source node.name>" }).
    // Routing uses PipeWire's `target.object` metadata on each stream node;
    // "" resets the app to follow the system default microphone.
    readonly property var appInputRoutes: {
        const v = SettingsStore.value("audio_app_input_routes", null);
        return (v && typeof v === "object") ? v : ({});
    }
    property var _inputRouteApplied: ({})
    property bool _inputRouteWrite: false
    property bool _hadAppInputRoutes: false
    property var _inputStreamPick: ({})
    function appInputRouteFor(n) {
        if (!n) return "";
        const pk = sys._inputStreamPick;
        if (pk[n.id] !== undefined) return String(pk[n.id]);
        return String(sys.appInputRoutes[sys.streamLabel(n)] || "");
    }
    function sourceByName(name) {
        if (!name) return null;
        if (sys._audTest) {
            for (let t = 0; t < sys._audTestSources.length; t++)
                if (sys._audTestSources[t].name === name) return sys._audTestSources[t];
            return null;
        }
        const all = sys._pwNodes;
        for (let i = 0; i < all.length; i++) {
            const n = all[i];
            if (!n || n.isSink || n.isStream) continue;
            const cls = n.properties ? String(n.properties["media.class"] || "") : "";
            if (cls !== "Audio/Source") continue;
            if (String(n.name || "") === name) return n;
        }
        return null;
    }
    // Persist a per-app microphone route and apply it to every matching active input stream.
    // sourceName === "" clears the route so matching streams follow the system default.
    function setAppInputRoute(appName, sourceName) {
        const key = String(appName || "").trim();
        if (key === "") return;
        const name = String(sourceName || "").trim();
        const next = {};
        for (const k in sys.appInputRoutes) next[k] = sys.appInputRoutes[k];
        if (name !== "") next[key] = name;
        else delete next[key];
        sys._inputRouteWrite = true;
        if (Object.keys(next).length === 0) SettingsStore.clearValue("audio_app_input_routes");
        else SettingsStore.setValue("audio_app_input_routes", next);
        sys._inputRouteWrite = false;
        const list = sys.appInputStreams || [];
        const pick = {};
        for (const q in sys._inputStreamPick) pick[q] = sys._inputStreamPick[q];
        const done = sys._inputRouteApplied;
        for (let i = 0; i < list.length; i++) {
            const n = list[i];
            if (sys.streamLabel(n) !== key) continue;
            pick[n.id] = name;
            if (name === "" || sys.sourceByName(name)) {
                sys._pwTarget(n, name);
                if (name !== "") done[n.id] = name;
                else delete done[n.id];
            } else {
                delete done[n.id];
            }
        }
        sys._inputStreamPick = pick;
        sys._inputRouteApplied = done;
    }
    // Move ONE input stream now and remember the choice for the app's next input streams.
    // sourceNode null = system default microphone.
    function routeInputStream(n, sourceNode) {
        if (!n) return;
        const key = sys.streamLabel(n);
        const pick = {};
        for (const q in sys._inputStreamPick) pick[q] = sys._inputStreamPick[q];
        const list = sys.appInputStreams || [];
        for (let i = 0; i < list.length; i++) {
            const o = list[i];
            if (o.id !== n.id && pick[o.id] === undefined && sys.streamLabel(o) === key)
                pick[o.id] = sys.appInputRouteFor(o);
        }
        const name = sourceNode && sourceNode.name ? String(sourceNode.name) : "";
        pick[n.id] = name;
        sys._inputStreamPick = pick;
        const next = {};
        for (const k in sys.appInputRoutes) next[k] = sys.appInputRoutes[k];
        if (name !== "") next[key] = name;
        else delete next[key];
        sys._inputRouteWrite = true;
        if (Object.keys(next).length === 0) SettingsStore.clearValue("audio_app_input_routes");
        else SettingsStore.setValue("audio_app_input_routes", next);
        sys._inputRouteWrite = false;
        sys._pwTarget(n, name);
        const done = sys._inputRouteApplied;
        if (name !== "") done[n.id] = name;
        else delete done[n.id];
        sys._inputRouteApplied = done;
    }
    function resetAppInputRoutes() {
        sys._inputStreamPick = ({});
        Qt.callLater(sys.applyInputRoutes);
    }
    function applyInputRoutes() {
        const list = sys.appInputStreams || [];
        const done = sys._inputRouteApplied;
        const live = {};
        for (let i = 0; i < list.length; i++) {
            const n = list[i];
            live[n.id] = true;
            const want = sys.appInputRouteFor(n);
            if (want === "") {
                if (done[n.id]) {
                    sys._pwTarget(n, "");
                    delete done[n.id];
                }
                continue;
            }
            if (!sys.sourceByName(want)) { delete done[n.id]; continue; }
            if (done[n.id] === want) continue;
            sys._pwTarget(n, want);
            done[n.id] = want;
        }
        for (const id in done) if (!live[id]) delete done[id];
        sys._inputRouteApplied = done;
        const pk = sys._inputStreamPick;
        let ch = false;
        const np = {};
        for (const pid in pk) { if (live[pid]) np[pid] = pk[pid]; else ch = true; }
        if (ch) sys._inputStreamPick = np;
    }
    onAudioSourcesChanged: Qt.callLater(sys.applyInputRoutes)
    onAppInputStreamsChanged: Qt.callLater(sys.applyInputRoutes)
    onAppInputRoutesChanged: {
        const has = sys._routesNonEmpty(sys.appInputRoutes);
        if (!has && sys._hadAppInputRoutes && !sys._inputRouteWrite)
            sys._inputStreamPick = ({});
        sys._hadAppInputRoutes = has;
        Qt.callLater(sys.applyInputRoutes);
    }

    function setStreamVolume(n, v) {
        if (n && n.audio) n.audio.volume = Math.max(0, Math.min(1, v));
    }
    function toggleStreamMute(n) {
        if (n && n.audio) n.audio.muted = !n.audio.muted;
    }

    // ── Wi-Fi networks ───────────────────────────────────────────────────
    // Real scan results from NetworkManager, strongest first. `connect()`
    // works for networks NetworkManager already has a saved profile for;
    // anything else needs a password, and asking for one properly is a job
    // for nm-connection-editor rather than a text field in a flyout.
    readonly property var wifiNetworks: {
        var out = [];
        if (sys._wifiTest)
            return sys._wifiTestNets;
        if (!Networking.wifiEnabled) return out;
        var devs = sys._wifiDevices;
        for (var i = 0; i < devs.length; i++) {
            var nets = devs[i].networks ? devs[i].networks.values : [];
            for (var j = 0; j < nets.length; j++)
                if (nets[j] && nets[j].name)
                    out.push(nets[j]);
        }
        out.sort(function (a, b) {
            if (a.connected !== b.connected) return a.connected ? -1 : 1;
            return (b.signalStrength || 0) - (a.signalStrength || 0);
        });
        return out.slice(0, 24);
    }

    // ── vitals ───────────────────────────────────────────────────────────
    // CPU, memory and uptime, read from /proc — real numbers, no estimates.
    //
    // ⛔ THE HYPRLOCK LESSON (AUDIT-PLAN item 1): a label that spawns
    // subprocesses every 50 ms starved the lock screen's event loop until it
    // stopped accepting keystrokes. This is the opposite shape: ONE `sh` every
    // two seconds, and only while something is actually looking at the
    // numbers. Nothing polls while the flyout is shut.
    property bool vitalsActive: false
    // Ambient consumers (owner ruling 2026-08-09, "react to how the computer
    // is running"): the reactive borders — BorderPulse on the windows,
    // ReactiveEdge on the panes — DISPLAY the workload mood all the time, so
    // "somebody is looking" is now permanently true at border granularity.
    // Without this, cpuPercent froze whenever the flyout was shut and the
    // moods could never change at rest — WIP-198 shipped that gap unseen.
    // One `sh` every five seconds is the price of the feature; the 2 s
    // cadence below still takes over whenever a real vitals page is open.
    property bool ambientVitals: false
    property int cpuPercent: 0
    property int memPercent: 0
    property real memAvailGiB: -1      // -1 = not read yet (HealthGate stays quiet)
    property int swapPercent: 0        // 0 when the machine has no swap
    property string memText: ""
    property string uptimeText: ""
    property real _prevBusy: -1
    property real _prevTotal: -1

    // ── disk + network, for the vitals rail (WIP-334) ────────────────────
    // Owner asked for the three rings to become five or six, with network
    // among them. A ring is a RATIO, so each of these has to resolve to
    // 0..1 honestly rather than being drawn from a number that has no
    // ceiling — which is the whole difficulty with throughput.
    //
    //   diskPercent — used space on /, which is a real percentage.
    //   netPercent  — throughput against a ROLLING PEAK, not a made-up
    //                 "max speed". A link's ceiling is unknowable from
    //                 /proc (a 1 Gb NIC on a 40 Mb line reads as neither),
    //                 so the ring shows this burst relative to the biggest
    //                 burst seen recently and the readout carries the real
    //                 rate. The peak decays so one 900 MB/s copy does not
    //                 flatten the ring for the rest of the session.
    property int diskPercent: 0
    property string diskText: ""
    property int netPercent: 0
    property string netText: "—"
    property real _prevNetBytes: -1
    property real _netPeak: 262144        // 256 KB/s floor, so idle is not 100%
    property real _prevNetAt: 0
    // The LINK, as opposed to the RATE above. `netLinkText` is what the widget
    // shows so a glance answers "what am I connected at?" rather than only
    // "how much is moving this second?".
    property string netIface: ""
    property int netLinkMbps: 0
    property string netKind: ""
    // Wi-Fi link quality, 0-70 from /proc/net/wireless; -1 when not wireless.
    property int netWifiQual: -1
    readonly property string netLinkText: {
        if (sys.netIface === "")
            return "—";
        if (sys.netKind === "wifi")
            return sys.netWifiQual >= 0
                   ? Math.round(100 * Math.min(70, sys.netWifiQual) / 70) + "%"
                   : "Wi-Fi";
        if (sys.netLinkMbps >= 1000)
            return (sys.netLinkMbps / 1000).toFixed(sys.netLinkMbps % 1000 === 0 ? 0 : 1) + " Gb/s";
        return sys.netLinkMbps > 0 ? sys.netLinkMbps + " Mb/s" : "link";
    }

    // Start / flyout SYSTEM rail (owner 2026-08-19). Presence is probed
    // from sysfs once (and again whenever a vitals surface opens) so a
    // machine without fans or a discrete/util GPU does not draw empty
    // rows. Values ride the SAME sample as CPU/RAM — nvidia-smi only while
    // vitalsActive, never on the 5 s ambient tick (hyprlock lesson).
    // `lm_sensors` is already on the ISO; this reads hwmon sysfs, not
    // `sensors`. No new package.
    property bool hasGpu: false
    // nv | amd | igpu | none | unknown — swirl auto-tier uses this so an
    // Intel-only laptop does not run the 3060 "full" 60 Hz dye budget.
    property string gpuClass: "unknown"
    readonly property int swirlGpuStep: {
        if (Prefs.qualityTierSet)      // a chosen quality tier already counts the graphics (Theme § QUALITY TIERS)
            return 0;
        if (sys.gpuClass === "igpu")
            return 1;
        if (sys.gpuClass === "none")
            return 2;
        return 0;
    }
    property bool hasFans: false
    property bool hasNet: false
    property int gpuPercent: 0
    property string gpuText: "—"
    property int fanPercent: 0
    property string fanText: "—"
    // Dell reports two tachometers: the processor fan and the video (GPU) fan.
    property int cpuFanRpm: 0
    property int gpuFanRpm: 0
    property int fanMax: 0
    // Near the limit, then at it. Temps use the chip sensors. Fans use the
    // real maximum speed, not a rolling peak, so a quiet fan does not paint hot.
    function tempNear(c) { return c >= 75 }
    function tempLimit(c) { return c >= 85 }
    // A published fan*_max is the real scale. Without one, the bar still
    // moves against 7000 rpm and the color stays ice, so a quiet fan
    // cannot paint hot just because the machine never printed a maximum.
    function fanBar(rpm) {
        if (rpm <= 0)
            return 0
        var ceiling = sys.fanMax > 0 ? sys.fanMax : 7000
        return Math.min(1, rpm / ceiling)
    }
    function fanNear(rpm) { return sys.fanMax > 0 && rpm / sys.fanMax >= 0.75 }
    function fanLimit(rpm) { return sys.fanMax > 0 && rpm / sys.fanMax >= 0.90 }
    property real _fanPeak: 2000
    // Hottest hwmon temp*_input in a sane range (15–120 °C). One number
    // for Start / flyout: how warm the machine is running. Magma at ≥85 °C.
    property bool hasTemp: false
    property int tempC: 0
    property int tempPercent: 0
    property string tempText: "—"
    // Named readings. The single tempC above is whichever sensor is hottest,
    // which on this laptop is the RAM stick, not the processor the fans follow.
    property int cpuTempC: 0
    property int gpuTempC: 0       // the same chip as gpuPercent; 0 = not known now (a sleeping card)
    property int memTempC: 0
    property int caseTempC: 0
    // Slow sparkline buffers — one sample per ambient/vitals tick (5 s or 2 s),
    // never a second timer (WIP-116 / hyprlock lesson). 36 samples ≈ 3 min at 5 s.
    readonly property int histCap: 36
    property var histCpu: []
    property var histMem: []
    property var histTemp: []
    property var histNet: []
    property var histDisk: []
    property int netIfaces: 0
    property int netUp: 0
    property string _healthToastKey: ""
    property var _healthGate: HealthGate.newState()   // last RAM / disk toast: once per 4 h per kind
    // Wi-Fi roaming can briefly clear operstate while connectivity still works.
    property real _netDownSinceMs: 0
    property real _netAlertAtMs: 0
    readonly property int _netAlertGraceMs: 60 * 1000
    readonly property int _netAlertCooldownMs: 60 * 60 * 1000

    function _pushHist(arr, v) {
        var next = arr.slice();
        next.push(v);
        if (next.length > sys.histCap)
            next.splice(0, next.length - sys.histCap);
        return next;
    }
    function _maybeHealthToast() {
        var key = "", sum = "", body = "", crit = false;
        var now = Date.now();
        var networkDown = sys.netIfaces > 0 && sys.netUp === 0;
        if (networkDown) {
            if (sys._netDownSinceMs === 0)
                sys._netDownSinceMs = now;
        } else {
            sys._netDownSinceMs = 0;
        }

        if (sys.hasTemp && sys.tempC >= 85) {
            key = "thermal"; crit = sys.tempC >= 95;
            sum = "Machine is hot";
            body = sys.tempC + " °C — if you wait, clocks drop then the machine may shut down";
        } else if (networkDown
                   && now - sys._netDownSinceMs >= sys._netAlertGraceMs
                   && (sys._netAlertAtMs === 0
                       || now - sys._netAlertAtMs >= sys._netAlertCooldownMs)) {
            // T-0249: not urgent. It asked for a click long after the network was back, and in airplane mode too.
            key = "nic"; crit = false;
            sum = "Network is down";
            body = "No interface is up — if you wait, updates and time-sync stay stuck";
        }
        // RAM is quiet: the bar's HEALTH line already shows it. A toast only for really low memory, once per 4 h
        // (HealthGate.js has the rules and the tests). A full disk is DiskGuardian's alone (T-0162): it was said twice.
        var g = HealthGate.decide(sys._healthGate, {
            memAvailGiB: sys.memAvailGiB, swapPercent: sys.swapPercent, diskPercent: 0 }, now);
        sys._healthGate = g.state;
        for (var i = 0; i < g.events.length; i++) {
            var ev = g.events[i];
            sys.announce(ev.sum, ev.body, "Health", ev.crit ? "alert" : "notification", ev.crit);
            if (ev.crit)
                sys.urgent(ev.sum, ev.body, "Health");
        }
        if (key === "") {
            sys._healthToastKey = "";
            return;
        }
        if (key === sys._healthToastKey)
            return;
        sys._healthToastKey = key;
        if (key === "nic")
            sys._netAlertAtMs = now;
        sys.announce(sum, body, "Health", crit ? "alert" : "notification", crit);
        if (crit)
            sys.urgent(sum, body, "Health");
    }

    // ── the sampler (Q-002, 2026-12-12) ──────────────────────────────────────────────────────────────────
    // vitals-io.py: ONE helper that stays up while somebody draws these numbers and prints a block per sample.
    // It replaces a `sh -c` of ~60 short-lived awk/cat/df children per sample (160 ms of CPU every 2 s). The lines,
    // their order and the two cadences (2 s with GPU + fans while a vitals surface is open, 5 s ambient without)
    // are the same; its header lists them.
    // While nobody is there (AwayWatch, decision #34) it rests; the first input starts it and it reads at once.
    readonly property string _vitalsMode: AwayWatch.away ? "" : sys.vitalsActive ? "full 2000" : (sys.ambientVitals ? "core 5000" : "")
    on_VitalsModeChanged: if (vitalsProc.running && sys._vitalsMode !== "") vitalsProc.write(sys._vitalsMode + "\n")
    property bool _vitalsWant: true      // a helper that died is started again after 5 s; `running` stays one binding

    onVitalsActiveChanged: if (sys.vitalsActive) hwProbe.running = true

    Process {
        id: hwProbe
        running: true
        command: ["sh", "-c",
            "fans=0; for f in /sys/class/hwmon/hwmon*/fan*_input; do "
            + "[ -r \"$f\" ] && fans=1 && break; done; "
            + "gpu=0; [ -d /proc/driver/nvidia ] && gpu=1; "
            + "for p in /sys/class/drm/card*/device/gpu_busy_percent; do "
            + "[ -r \"$p\" ] && gpu=1; done; "
            + "for p in /sys/class/drm/card*/gt/gt0/rps_act_freq_mhz; do "
            + "[ -r \"$p\" ] && gpu=1; done; "
            + "for v in /sys/class/drm/card*/device/vendor; do "
            + "[ -r \"$v\" ] || continue; id=$(cat \"$v\"); "
            + "case \"$id\" in 0x10de|0x1002) gpu=1 ;; esac; done; "
            + "net=0; awk -F'[: ]+' '/:/ && $2 !~ /^(lo|veth|virbr|docker|br-)/ "
            + "{f=1} END{exit f?0:1}' /proc/net/dev && net=1; "
            + "temp=0; for f in /sys/class/hwmon/hwmon*/temp*_input; do "
            + "[ -r \"$f\" ] && temp=1 && break; done; "
            + "gpuclass=none; "
            + "[ -d /proc/driver/nvidia ] && gpuclass=nv; "
            + "if [ \"$gpuclass\" = none ]; then "
            + "  for p in /sys/class/drm/card*/device/gpu_busy_percent; do "
            + "    [ -r \"$p\" ] && gpuclass=amd && break; done; "
            + "fi; "
            + "if [ \"$gpuclass\" = none ]; then "
            + "  for p in /sys/class/drm/card*/gt/gt0/rps_act_freq_mhz; do "
            + "    [ -r \"$p\" ] && gpuclass=igpu && break; done; "
            + "fi; "
            + "echo $fans $gpu $net $temp $gpuclass"]
        stdout: StdioCollector {
            onStreamFinished: {
                var p = this.text.trim().split(" ");
                if (p.length < 3) return;
                sys.hasFans = p[0] === "1";
                sys.hasGpu = p[1] === "1";
                sys.hasNet = p[2] === "1";
                if (p.length > 3)
                    sys.hasTemp = p[3] === "1";
                if (p.length > 4 && p[4].length)
                    sys.gpuClass = p[4];
            }
        }
    }

    Timer { id: vitalsRetry; interval: 5000; onTriggered: sys._vitalsWant = true }
    Process {
        id: vitalsProc
        running: sys._vitalsMode !== "" && sys._vitalsWant
        command: ["setpriv", "--pdeathsig", "TERM", "python3", "-I", Quickshell.shellPath("vitals-io.py")]
        stdinEnabled: true
        onStarted: vitalsProc.write(sys._vitalsMode + "\n")
        onExited: code => {
            if (sys._vitalsMode === "")
                return;
            console.warn("[Sys] vitals helper ended (" + code + "), starting it again in 5 s");
            sys._vitalsWant = false;
            vitalsRetry.restart();
        }
        stdout: SplitParser {
            splitMarker: "\n.\n"
            onRead: block => {
                var L = block.trim().split("\n");
                if (L.length < 3) return;
                var c = L[0].split(" ");
                var busy = parseFloat(c[0]), total = parseFloat(c[1]);
                if (sys._prevTotal >= 0 && total > sys._prevTotal)
                    sys.cpuPercent = Math.max(0, Math.min(100, Math.round(
                        100 * (busy - sys._prevBusy) / (total - sys._prevTotal))));
                sys._prevBusy = busy;
                sys._prevTotal = total;

                var m = L[1].split(" ");
                var tot = parseFloat(m[0]) / 1048576.0;     // kB → GiB
                var avail = parseFloat(m[1]) / 1048576.0;
                var swT = parseFloat(m[2]), swF = parseFloat(m[3]);
                sys.swapPercent = (swT > 0 && swF >= 0) ? Math.round(100 * (swT - swF) / swT) : 0;
                if (tot > 0) {
                    sys.memAvailGiB = avail;
                    sys.memPercent = Math.round(100 * (tot - avail) / tot);
                    sys.memText = (tot - avail).toFixed(1) + " / " + tot.toFixed(1) + " GiB";   // 1024-based (QA 2026-11-20)
                }

                var up = parseInt(L[2]);
                var d = Math.floor(up / 86400), h = Math.floor((up % 86400) / 3600), mi = Math.floor((up % 3600) / 60);
                sys.uptimeText = d > 0 ? (d + "d " + h + "h") : (h > 0 ? (h + "h " + mi + "m") : (mi + "m"));

                // ── disk (WIP-334) ──────────────────────────────────────
                if (L.length > 3) {
                    var dk = L[3].split(" ");
                    var used = parseFloat(dk[0]), cap = parseFloat(dk[1]);
                    if (cap > 0) {
                        sys.diskPercent = Math.max(0, Math.min(100,
                            Math.round(100 * used / cap)));
                        // Unit by magnitude, NOT a fixed "GB". The live ISO's
                        // root is a 256 MB tmpfs overlay, so a hardcoded
                        // GB-with-no-decimals readout rendered a perfectly
                        // working meter as "0 / 0 GB" — true to the arithmetic
                        // and a lie to the reader. Anything under a GB is
                        // reported in MB, and small disks keep a decimal.
                        var gU = used / 1048576, gC = cap / 1048576;
                        if (gC >= 10)
                            sys.diskText = gU.toFixed(0) + " / " + gC.toFixed(0) + " GiB";
                        else if (gC >= 1)
                            sys.diskText = gU.toFixed(1) + " / " + gC.toFixed(1) + " GiB";
                        else
                            sys.diskText = Math.round(used / 1024) + " / "
                                         + Math.round(cap / 1024) + " MiB";
                    }
                }

                // ── network (WIP-334) ───────────────────────────────────
                // Rate from the byte delta over real elapsed time — NOT the
                // timer interval, which is 2 s or 5 s depending on whether a
                // vitals surface is open, and drifts under load either way.
                if (L.length > 4) {
                    var bytes = parseFloat(L[4]);
                    var now = Date.now();
                    if (sys._prevNetBytes >= 0 && now > sys._prevNetAt) {
                        var secs = (now - sys._prevNetAt) / 1000;
                        var rate = Math.max(0, (bytes - sys._prevNetBytes) / secs);

                        // Decay the peak ~4%/sample so one big transfer does
                        // not flatten the ring for the rest of the session,
                        // then let this sample raise it.
                        sys._netPeak = Math.max(262144, sys._netPeak * 0.96, rate);
                        sys.netPercent = Math.max(0, Math.min(100,
                            Math.round(100 * rate / sys._netPeak)));

                        sys.netText = rate >= 1048576
                            ? (rate / 1048576).toFixed(1) + " MB/s"
                            : (rate >= 1024 ? Math.round(rate / 1024) + " KB/s"
                                            : Math.round(rate) + " B/s");
                    }
                    sys._prevNetBytes = bytes;
                    sys._prevNetAt = now;
                }

                // Line 6: hottest millidegrees, then CPU, GPU, RAM, case.
                // 35–95 °C maps the hottest bar. Named values are what the
                // panel shows so the RAM stick is not the only number.
                // GPU is the chip whose busy figure is on line 8: the helper
                // picks it, so nothing here may fill a 0 from another chip.
                if (L.length > 5) {
                    var bits = L[5].trim().split(/\s+/);
                    function deg(raw) {
                        var n = parseInt(raw, 10);
                        if (isNaN(n) || n < 15000 || n > 120000)
                            return 0;
                        return Math.round(n / 1000);
                    }
                    var milli = parseInt(bits[0], 10);
                    if (!isNaN(milli) && milli >= 15000) {
                        sys.hasTemp = true;
                        sys.tempC = Math.round(milli / 1000);
                        sys.tempPercent = Math.max(0, Math.min(100,
                            Math.round(100 * (sys.tempC - 35) / 60)));
                        sys.tempText = sys.tempC + "°";
                    } else {
                        sys.tempC = 0;
                        sys.tempPercent = 0;
                        sys.tempText = "—";
                    }
                    sys.cpuTempC = bits.length > 1 ? deg(bits[1]) : 0;
                    sys.gpuTempC = bits.length > 2 ? deg(bits[2]) : 0;
                    sys.memTempC = bits.length > 3 ? deg(bits[3]) : 0;
                    sys.caseTempC = bits.length > 4 ? deg(bits[4]) : 0;
                }

                // Line 7: non-loopback ifaces / how many are operstate=up.
                if (L.length > 6) {
                    var ni = L[6].trim().split(" ");
                    var nIf = parseInt(ni[0], 10);
                    var nUp = parseInt(ni[1], 10);
                    if (!isNaN(nIf)) {
                        sys.netIfaces = nIf;
                        sys.netUp = isNaN(nUp) ? 0 : nUp;
                        if (nIf > 0)
                            sys.hasNet = true;
                        // ni[2..4] = iface, negotiated Mb/s, wired|wifi.
                        if (ni.length > 4 && ni[2] !== "-") {
                            sys.netIface = ni[2];
                            var sp = parseInt(ni[3], 10);
                            sys.netLinkMbps = isNaN(sp) ? 0 : sp;
                            sys.netKind = ni[4];
                            var wq = ni.length > 5 ? parseInt(ni[5], 10) : -1;
                            sys.netWifiQual = isNaN(wq) ? -1 : wq;
                        } else {
                            sys.netIface = "";
                            sys.netLinkMbps = 0;
                            sys.netKind = "";
                        }
                    }
                }

                sys.histCpu = sys._pushHist(sys.histCpu, sys.cpuPercent);
                sys.histMem = sys._pushHist(sys.histMem, sys.memPercent);
                sys.histDisk = sys._pushHist(sys.histDisk, sys.diskPercent);
                if (sys.hasTemp && sys.tempC > 0)
                    sys.histTemp = sys._pushHist(sys.histTemp, sys.tempC);
                sys.histNet = sys._pushHist(sys.histNet, sys.netPercent);
                sys._maybeHealthToast();

                // Line 8: GPU util. nv / amd / igpu / none.
                // Presence is hwProbe; a missing number is "—", not a hidden
                // row and not a fake 0%.
                if (L.length > 7) {
                    var g = L[7].trim().split(" ");
                    if (g[0] === "none" || g.length < 2) {
                        sys.gpuPercent = 0;
                        sys.gpuText = "—";
                    } else {
                        var gp = parseInt(g[1], 10);
                        if (isNaN(gp)) {
                            sys.gpuPercent = 0;
                            sys.gpuText = "—";
                        } else {
                            sys.gpuPercent = Math.max(0, Math.min(100, gp));
                            sys.gpuText = (g[0] === "igpu" && g.length > 2)
                                ? (g[2] + " MHz")
                                : (sys.gpuPercent + "%");
                        }
                    }
                }

                // Line 8: fan count + max RPM among readable nodes.
                if (L.length > 8) {
                    var fn = L[8].trim().split(" ");
                    var nFans = parseInt(fn[0], 10);
                    var rpm = parseInt(fn[1], 10);
                    function rpmOf(raw) {
                        var n = parseInt(raw, 10);
                        return isNaN(n) || n < 0 ? 0 : n;
                    }
                    if (!isNaN(nFans) && nFans > 0 && !isNaN(rpm)) {
                        sys._fanPeak = Math.max(2000, sys._fanPeak * 0.96, rpm);
                        sys.fanPercent = rpm <= 0 ? 0 : Math.max(0, Math.min(100,
                            Math.round(100 * rpm / sys._fanPeak)));
                        sys.fanText = rpm + " rpm";
                    }
                    sys.cpuFanRpm = fn.length > 2 ? rpmOf(fn[2]) : 0;
                    sys.gpuFanRpm = fn.length > 3 ? rpmOf(fn[3]) : 0;
                    sys.fanMax = fn.length > 4 ? rpmOf(fn[4]) : 0;
                }
            }
        }
    }

    // ── Wi-Fi ────────────────────────────────────────────────────────────
    readonly property bool wifiOn: sys._wifiTest ? true : Networking.wifiEnabled
    // Whether this machine has a Wi-Fi radio at all. A desktop on Ethernet
    // should not be shown an empty network list.
    readonly property bool hasWifi: sys._wifiTest ? true : sys._wifiDevices.length > 0
    function toggleWifi() { Networking.wifiEnabled = !Networking.wifiEnabled; }
    function wifiScan() {
        if (!Networking.wifiEnabled)
            return;
        wifiScanProc.running = false;
        wifiScanProc.running = true;
    }
    Process {
        id: wifiScanProc
        running: false
        command: ["nmcli", "device", "wifi", "rescan"]
    }

    // ── Wi-Fi ACTIONS — one place, used by the flyout AND Settings ───────
    // Why this exists (func-network, 2026-11-27): the rows used to call the
    // native connect()/disconnect() and never looked at the answer. A refused
    // request, a wrong password or a stuck join left the row looking idle,
    // "disconnect" used the device-level call (NetworkManager then stops
    // auto-connecting that adapter), and the name was matched as a profile id
    // (a hotspot SSID with a trailing space is not its own profile name).
    //   switch      saved network  -> `connection up` that profile, even while
    //               another network is connected (NM replaces the old link)
    //   disconnect  `connection down` on THAT profile only: the adapter keeps
    //               auto-connect, so another saved network in range can take
    //               over, exactly like GNOME/KDE. The one you left is not
    //               retried until you pick it again.
    //   forget      `connection delete` — callers must ask first
    //   join        new network: `device wifi connect`; a profile that this
    //               very attempt created is removed again if it failed, so a
    //               wrong password does not leave a broken saved entry behind.
    // Every run ends in one place: busy cleared, plain message set. A
    // failsafe timer ends a run that nmcli itself never ends.
    property string wifiBusyName: ""
    property string wifiBusyKind: ""
    property string wifiErr: ""
    property string wifiErrName: ""
    property string wifiNote: ""
    property string wifiExpanded: ""
    property string wifiJoinReq: ""
    property string wifiForgetAsk: ""     // row waiting for "Yes, forget"
    readonly property bool wifiBusy: sys.wifiBusyName !== ""
    property var _wifiNext: null
    property bool _wifiTimedOut: false
    readonly property int wifiTimeoutMs: Number(Quickshell.env("NYXUS_WIFI_TIMEOUT_MS")) || 30000

    readonly property string _wifiScript: ''
        + 'find() { nmcli -t -f NAME,TYPE connection show 2>/dev/null | while IFS= read -r l; do '
        + '[ "${l##*:}" = 802-11-wireless ] || continue; n=${l%:*}; n=$(printf %s "$n" | sed "s/\\\\\\\\:/:/g"); '
        + 's=$(nmcli -g 802-11-wireless.ssid connection show id "$n" 2>/dev/null); '
        + '[ "$s" = "$1" ] && { printf %s "$n"; break; }; done; }; '
        + 'a=$1; ssid=$2; hp=$3; rc=0; pw=""; [ -n "$hp" ] && IFS= read -r pw; '
        + 'case "$a" in '
        + 'connect) p=$(find "$ssid"); if [ -z "$p" ]; then echo "Error: no saved profile for $ssid"; rc=10; '
        + 'else nmcli -w 20 connection up id "$p" 2>&1; rc=$?; fi;; '
        + 'down) p=$(find "$ssid"); if [ -z "$p" ]; then echo "Error: no saved profile for $ssid"; rc=10; '
        + 'else nmcli connection down id "$p" 2>&1; rc=$?; fi;; '
        + 'forget) p=$(find "$ssid"); if [ -z "$p" ]; then echo "Error: no saved profile for $ssid"; rc=10; '
        + 'else nmcli connection delete id "$p" 2>&1; rc=$?; fi;; '
        + 'join) before=$(find "$ssid"); '
        + 'if [ -n "$hp" ]; then printf "%s\\n" "$pw" | nmcli --ask -w 20 device wifi connect "$ssid" 2>&1; rc=$?; unset pw; '
        + 'else nmcli -w 20 device wifi connect "$ssid" 2>&1; rc=$?; fi; '
        + 'if [ $rc -ne 0 ] && [ -z "$before" ]; then q=$(find "$ssid"); [ -n "$q" ] && nmcli connection delete id "$q" >/dev/null 2>&1; fi;; '
        + 'resume) nmcli device set "$ssid" autoconnect yes 2>&1; rc=$?;; '
        + 'esac; echo "::rc=$rc"'

    function _wifiMsg(kind, name, text) {
        var t = String(text || "");
        var low = t.toLowerCase();
        if (low.indexOf("not authorized") >= 0 || low.indexOf("insufficient privileges") >= 0)
            return qsTr("Not allowed: the system refused this change for this session. It is a permission problem, not your password.");
        if (low.indexOf("secrets were required") >= 0 || low.indexOf("password") >= 0
                || low.indexOf("802.1x") >= 0 || low.indexOf("4-way") >= 0)
            return qsTr("Could not join %1: wrong password.").arg(String(name).trim());
        if (low.indexOf("no network with ssid") >= 0 || low.indexOf("ssid-not-found") >= 0)
            return qsTr("%1 is not in range right now.").arg(String(name).trim());
        if (low.indexOf("no saved profile") >= 0)
            return qsTr("%1 is not saved yet.").arg(String(name).trim());
        if (low.indexOf("no suitable device") >= 0 || low.indexOf("device is not") >= 0)
            return qsTr("No Wi-Fi adapter is ready.");
        if (low.indexOf("timeout") >= 0 || low.indexOf("timed out") >= 0)
            return qsTr("%1 did not answer in time.").arg(String(name).trim());
        var first = t.split("\n")[0].replace(/^Error:\s*/, "").trim();
        return first.length ? first : qsTr("Could not finish that. Try again.");
    }

    function _wifiStart(kind, name, extra) {
        sys.wifiBusyName = name;
        sys.wifiBusyKind = kind;
        sys.wifiErr = "";
        sys.wifiErrName = "";
        sys.wifiNote = "";
        sys._wifiTimedOut = false;
        wifiActProc.command = ["sh", "-c", sys._wifiScript, "sh",
                               kind === "switch" ? "connect" : kind === "disconnect" ? "down" : kind,
                               name, extra ? "1" : ""];
        // S-10: the password is NOT an argument (it would show in /proc/<pid>/cmdline); it goes in on stdin
        sys._wifiPw = extra || "";
        wifiActProc.stdinEnabled = true;
        wifiActProc.running = true;
        wifiActTimer.restart();
    }

    // The one door. A run already in flight is stopped and the new request
    // starts as soon as it has ended, so a second click is never swallowed.
    function _wifiRequest(kind, name, extra) {
        if (!name || !name.length)
            return;
        if (wifiActProc.running) {
            sys._wifiNext = { kind: kind, name: name, extra: extra };
            wifiActProc.running = false;
            return;
        }
        sys._wifiStart(kind, name, extra);
    }
    function wifiSwitch(name)     { sys.wifiExpanded = ""; sys.wifiJoinReq = ""; sys._wifiRequest("switch", name, ""); }
    function wifiDisconnect(name) { sys.wifiExpanded = ""; sys._wifiRequest("disconnect", name, ""); }
    function wifiForget(name)     { sys.wifiExpanded = ""; sys._wifiRequest("forget", name, ""); }
    function wifiJoin(name, pass) { sys._wifiRequest("join", name, pass || ""); }
    function wifiResumeAuto() {
        var d = sys._wifiTest ? sys._wifiTestIface : (sys._wifiDevices.length ? sys._wifiDevices[0].name : "");
        if (d !== "") sys._wifiRequest("resume", d, "");
    }
    // Cancel what is connecting right now: stop the command AND tell NM to
    // drop the half-made link (killing nmcli alone does not cancel it).
    function wifiCancel() {
        if (sys.wifiBusyName === "")
            return;
        sys._wifiRequest("disconnect", sys.wifiBusyName, "");
    }
    function wifiClearError() { sys.wifiErr = ""; sys.wifiErrName = ""; }
    // A result line ("Connected to X.") fades after a few seconds; an error stays until the next tap.
    onWifiNoteChanged: if (sys.wifiNote.length) wifiNoteTimer.restart()
    Timer { id: wifiNoteTimer; interval: 7000; repeat: false; onTriggered: sys.wifiNote = "" }

    // One decision for a tap on a row, shared by every list.
    function wifiTap(n) {
        if (!n) return;
        var name = String(n.name || "");
        sys.wifiErr = ""; sys.wifiErrName = "";
        if (n.connected) {
            sys.wifiJoinReq = "";
            sys.wifiExpanded = sys.wifiExpanded === name ? "" : name;
        } else if (n.known) {
            sys.wifiSwitch(name);
        } else if (sys.wifiIsOpen(n)) {
            sys.wifiJoinReq = "";
            sys.wifiJoin(name, "");
        } else {
            sys.wifiExpanded = "";
            sys.wifiJoinReq = name;
        }
    }
    function wifiTapByName(name) {
        var l = sys.wifiNetworks;
        for (var i = 0; i < l.length; i++)
            if (String(l[i].name) === name) { sys.wifiTap(l[i]); return "tapped"; }
        return "no such row";
    }

    // Signal on a 0..100 scale whatever the source reports (native module =
    // fraction 0..1, nmcli = percent). The flyout bars compared a fraction
    // with 28/56/84 and so never lit.
    function wifiPct(n) {
        if (!n) return 0;
        var v = Number(n.signalStrength);
        if (!isFinite(v) || v < 0) return 0;
        return Math.min(100, Math.round(v <= 1 ? v * 100 : v));
    }
    function wifiIsOpen(n) {
        return !!n && (n.security === WifiSecurityType.Open || n.security === "open");
    }

    Timer {
        id: wifiActTimer
        interval: sys.wifiTimeoutMs
        repeat: false
        onTriggered: {
            if (wifiActProc.running) {
                sys._wifiTimedOut = true;
                wifiActProc.running = false;
            }
        }
    }
    property string _wifiPw: ""
    Process {
        id: wifiActProc
        running: false
        stdinEnabled: true
        onStarted: { if (sys._wifiPw !== "") wifiActProc.write(sys._wifiPw + "\n"); sys._wifiPw = ""; wifiActProc.stdinEnabled = false; }
        stdout: StdioCollector {
            onStreamFinished: {
                wifiActTimer.stop();
                var txt = String(this.text);
                var m = txt.match(/::rc=(\d+)\s*$/);
                var nx = sys._wifiNext;
                if (nx && !sys._wifiTimedOut) {      // stopped for a newer request
                    sys._wifiNext = null;
                    sys._wifiStart(nx.kind, nx.name, nx.extra);
                    return;
                }
                var kind = sys.wifiBusyKind, name = sys.wifiBusyName;
                var body = m ? txt.replace(/::rc=\d+\s*$/, "").trim() : txt.trim();
                var rc = m ? Number(m[1]) : -1;
                sys.wifiBusyName = "";
                sys.wifiBusyKind = "";
                if (sys._wifiTimedOut) {
                    sys.wifiErr = qsTr("%1 did not answer in time.").arg(String(name).trim());
                    sys.wifiErrName = name;
                } else if (rc === 0) {
                    sys.wifiJoinReq = "";
                    sys.wifiNote = kind === "forget" ? qsTr("Forgot %1.").arg(String(name).trim())
                                 : kind === "disconnect" ? qsTr("Disconnected from %1.").arg(String(name).trim())
                                 : kind === "resume" ? qsTr("Auto-connect is back on.")
                                 : qsTr("Connected to %1.").arg(String(name).trim());
                } else if (kind === "disconnect" && /not an active|unknown connection|no saved profile/i.test(body)) {
                    sys.wifiNote = qsTr("Already disconnected from %1.").arg(String(name).trim());
                } else if (rc < 0) {
                    sys.wifiErr = qsTr("Could not finish that. Try again.");
                    sys.wifiErrName = name;
                } else {
                    sys.wifiErr = sys._wifiMsg(kind, name, body);
                    sys.wifiErrName = name;
                }
                if (nx) { sys._wifiNext = null; sys._wifiStart(nx.kind, nx.name, nx.extra); }
            }
        }
    }

    // ── test list (harness only) ─────────────────────────────────────────
    // NYXUS_NET_TEST=<file.json> replaces the native scan list with a file
    // that a stand-in `nmcli` keeps up to date. Never set on a real session.
    readonly property string _wifiTestFile: Quickshell.env("NYXUS_NET_TEST") || ""
    readonly property bool _wifiTest: sys._wifiTestFile !== ""
    property var _wifiTestNets: []
    property string _wifiTestIface: "wlan0"
    property bool _wifiTestPaused: false
    // The adapter has auto-connect switched off and nothing is connected:
    // what `nmcli device disconnect` (the old Disconnect) leaves behind.
    readonly property bool wifiAutoPaused: sys._wifiTest ? sys._wifiTestPaused
        : (sys._wifiDevices.length > 0 && sys._wifiDevices[0].autoconnect === false
           && !sys._wifiDevices[0].connected)
    Process {
        id: wifiTestRead
        running: false
        command: ["cat", sys._wifiTestFile]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    var nets = j.nets || [];
                    nets.sort(function (a, b) {
                        if (!!a.connected !== !!b.connected) return a.connected ? -1 : 1;
                        return (b.signalStrength || 0) - (a.signalStrength || 0);
                    });
                    sys._wifiTestNets = nets;
                    sys._wifiTestPaused = !!j.autopaused;
                    sys._wifiTestIface = j.iface || "wlan0";
                } catch (e) { }
            }
        }
    }
    Timer {
        interval: 500
        repeat: true
        running: sys._wifiTest
        triggeredOnStart: true
        onTriggered: if (!wifiTestRead.running) wifiTestRead.running = true
    }
    // Currently-connected Wi-Fi network (null when Wi-Fi is off or disconnected).
    // ⚠ Wi-Fi DEVICES ONLY. `Networking.devices` includes the wired
    // interface, and the first "connected network" on this machine is the
    // Ethernet port — so the Wi-Fi tile proudly reported `enp47s0` as the
    // network you were on. Filtering by device type is the fix.
    readonly property var _wifiDevices: {
        var out = [];
        var devs = Networking.devices ? Networking.devices.values : [];
        for (var i = 0; i < devs.length; i++)
            if (devs[i] && devs[i].type === DeviceType.Wifi)
                out.push(devs[i]);
        return out;
    }
    readonly property var _wifiConnectedNet: {
        if (sys._wifiTest) {
            for (var t = 0; t < sys._wifiTestNets.length; t++)
                if (sys._wifiTestNets[t] && sys._wifiTestNets[t].connected
                        && String(sys._wifiTestNets[t].name || "") !== "")
                    return sys._wifiTestNets[t];
            return null;
        }
        if (!Networking.wifiEnabled) return null;
        var devs = sys._wifiDevices;
        for (var i = 0; i < devs.length; i++) {
            var nets = devs[i].networks ? devs[i].networks.values : [];
            for (var j = 0; j < nets.length; j++)
                if (nets[j] && nets[j].connected && String(nets[j].name || "") !== "")
                    return nets[j];
        }
        return null;
    }
    readonly property bool wifiConnected: sys._wifiConnectedNet !== null
    readonly property string wifiName: sys._wifiConnectedNet ? String(sys._wifiConnectedNet.name || "") : ""

    // ── Bluetooth ────────────────────────────────────────────────────────
    readonly property var btAdapter: Bluetooth.defaultAdapter
    readonly property bool btOn: btAdapter !== null && btAdapter.enabled
    function toggleBt() { if (btAdapter) btAdapter.enabled = !btAdapter.enabled; }

    // WIP-101. The shell knew whether the radio was ON and nothing else, so
    // "manage Bluetooth" could only mean launching blueman-manager — a stock
    // GTK window with an Adapter/Device/View/Help menubar, which the owner
    // photographed and correctly called default. A toggle is not a Bluetooth
    // UI; the question a person actually has is "which of my things is
    // connected, and can I connect this one".
    //
    // Defensive on purpose: this reads an external API surface, and a missing
    // adapter or an older Quickshell that names these differently must degrade
    // to an empty list rather than throw inside a property binding, which in
    // QML takes the whole panel down with it.
    readonly property var btDevices: {
        var out = [];
        var a = sys.btAdapter;
        if (!a || !a.enabled) return out;
        var list = a.devices ? (a.devices.values || a.devices) : null;
        if (!list || !list.length) return out;
        for (var i = 0; i < list.length; i++) {
            var d = list[i];
            if (!d) continue;
            // Unnamed devices are beacons, car kits advertising in passing and
            // other people's headphones. A picker that lists them is noise.
            if (!sys.btLabel(d)) continue;
            out.push(d);
        }
        // Connected first, then paired-but-not-connected, then the rest —
        // which is the order of how likely you are to want to touch it.
        out.sort(function (x, y) {
            var rx = (x.connected ? 0 : (x.paired ? 1 : 2));
            var ry = (y.connected ? 0 : (y.paired ? 1 : 2));
            if (rx !== ry) return rx - ry;
            return String(sys.btLabel(x)).localeCompare(String(sys.btLabel(y)));
        });
        return out.slice(0, 24);
    }

    function btLabel(d) {
        if (!d) return "";
        // `alias` is what the user renamed it to and wins if present.
        //
        // ⚠ BUT BLUEZ'S `Alias` FALLS BACK TO THE ADDRESS when a device has
        // no name -- the MAC with its colons turned into dashes. So `alias`
        // is NEVER empty, and the unnamed-device filter in `btDevices` above
        // (`if (!sys.btLabel(d)) continue;`) dropped nothing at all. Every
        // BLE beacon in range listed itself as a row of hex, which is exactly
        // what the owner saw: "its just number though".
        //
        // Recognising that fallback is what makes the existing filter work.
        // ⚠ MATCH THE SHAPE, NOT THE ADDRESS PROPERTY. The first cut compared
        // `alias` against `d.address` with the colons swapped for dashes, and
        // it did not filter anything -- the rows of hex were still there in
        // the render. `d.address` is not reliably exposed on the device object
        // here, so the comparison silently never ran. A label that IS a MAC is
        // recognisable on its own, in either separator, without depending on a
        // second property being present.
        //
        // bt-flyout-1204: the rule now lives in BtModel.label (tests/test_bt_model.js), which also drops
        // bare hex ids ("5a0c11e9") — beacons that put an id where a name goes are noise too.
        return BtModel.label(d);
    }

    // Start or stop discovery on the default adapter. Named here rather than
    // written out at each call site because the property differs by
    // Quickshell version (`discovering` on current, `discovery` on older),
    // and every caller getting that wrong independently is how this ends up
    // silently not scanning again.
    //
    // bt-flyout-1204: discovery is no longer a one-shot property write. It failed silently whenever the
    // adapter refused (org.bluez.Error.NotReady right after switching Bluetooth on — 22:21:04 and
    // 22:22:41 on 2026-12-04 — or InProgress while a stop was in flight) and nothing retried, so the
    // flyout showed no nearby devices. BtScan runs bt-scan.py, which owns one session, retries, stops
    // itself after 60 s, and reports what the radio hears (RSSI, which Quickshell does not carry).
    // `tag` lets two lists hold the scan at once (the flyout and Settings) without one stopping the other.
    function btSetScanning(v, tag) {
        var t = tag || "sys";
        if (v) {
            if (!sys.btAdapter) return false;
            BtScan.hold(t);
            BtScan.rescan();
        } else {
            BtScan.drop(t);
        }
        return true;
    }
    readonly property bool btScanning: BtScan.scanning

    // ── what the lists say (BtModel.js: the rules, unit-tested) ──────────
    // One plain record per device: Quickshell's live Connected / Paired / state (PropertiesChanged-driven)
    // plus the signal bt-scan heard during this session (null = not heard: not here, or gone quiet).
    function btInfo(d) {
        if (!d) return null;
        var st = d.state;
        return {
            dev: d,
            key: String(d.address || d.dbusPath || ""),
            label: sys.btLabel(d),
            connected: !!d.connected,
            paired: !!d.paired || !!d.bonded,
            pairing: !!d.pairing || BtScan.opOf(d.address) === "pair",
            connecting: st === BluetoothDeviceState.Connecting || BtScan.opOf(d.address) === "connect",
            disconnecting: st === BluetoothDeviceState.Disconnecting || BtScan.opOf(d.address) === "disconnect",
            failed: BtScan.failOf(d.address),
            rssi: BtScan.rssi(d.address),
            recent: BtScan.wasLinked(d.address)
        };
    }
    // "Connected" only while BlueZ says so; a paired device that is not here is "Not connected" (it read
    // "Paired", which read as "still connected to my JBL"); an unpaired one is "Available" only
    // while the radio hears it, with its signal.
    function btState(d) { return BtModel.stateWord(sys.btInfo(d)); }
    function btStateShort(d) { return BtModel.stateWord(sys.btInfo(d), true); }
    function btSignal(d) { return d ? BtModel.signal(BtScan.rssi(d.address)) : BtModel.signal(null); }

    // The two lists every surface shows: My devices (paired: connected, then in range, then the rest) and
    // Nearby (unpaired, named, heard during THIS scan, strongest first). A leftover BlueZ object from an
    // earlier scan, or a device that went quiet, is not "nearby".
    readonly property var btLists: {
        var a = sys.btAdapter;
        var held = BtScan.wanted;      // re-evaluate when a list opens, so devices connected now are noted
        if (!a || !a.enabled) return { mine: [], saved: [], nearby: [], distant: [] };
        var list = a.devices ? (a.devices.values || a.devices) : null;
        var items = [];
        for (var i = 0; list && i < list.length; i++) {
            if (!list[i]) continue;
            if (sys.btLinked(list[i])) BtScan.noteLinked(list[i].address);
            items.push(sys.btInfo(list[i]));
        }
        var r = BtModel.split(items);
        function devs(xs) { return xs.map(function (x) { return x.dev; }); }
        return {
            mine: devs(r.mine),
            saved: devs(r.saved),
            nearby: devs(r.nearby.slice(0, 24)),
            distant: devs(r.distant.slice(0, 24))
        };
    }
    readonly property var btMine: btLists.mine
    // paired, not connected, not heard: ONE collapsed "Saved devices · N not nearby" line, not rows
    readonly property var btSaved: btLists.saved
    readonly property var btNearby: btLists.nearby
    // heard, but weaker than -85 dBm (a neighbour's lamp): behind "Show N distant devices"
    readonly property var btDistant: btLists.distant

    // Forget = remove the pairing (BlueZ Adapter1.RemoveDevice via Quickshell)
    function btForget(d) {
        if (!d) return false;
        if (d.forget) { d.forget(); return true; }
        if (d.remove) { d.remove(); return true; }
        console.warn("Bluetooth: this Quickshell build exposes no forget/remove on a device.");
        return false;
    }

    // One entry point, so the UI never has to decide between pair and connect.
    //
    // S04-02 (2026-12-04, every pairing failed that night): ONE operation per device. A device being paired
    // is Connected=true (BlueZ brings the link up to pair), so a second tap used to land in the
    // `d.connected` branch and Disconnect() it — "Authentication Canceled" at 23:40:23 and 00:09:55. And
    // Pair/Connect went out while discovery ran (Page Timeout). With a Bluetooth list open the action goes
    // through bt-scan.py (BtScan.op): discovery paused for it, Pair waits 120 s for the person (Quickshell's
    // gives up at 25 s: "Did not receive a reply"), then Trusted + Connect. Elsewhere (the Sound
    // flyout's headphones) Quickshell's own call, behind the same busy guard.
    // linked = really connected for the person: BlueZ brings the link up to PAIR (Connected=true while the
    // code is on screen), and that must not read / toast as "Connected" (it toasted "Door Lock ·
    // Connected" under the passkey sheet in the fence)
    function btLinked(d) {
        return !!d && !!d.connected && !d.pairing && BtScan.opOf(d.address) !== "pair";
    }
    property var _btTapAt: ({})
    function btBusy(d) {
        if (!d) return true;
        var st = d.state;
        return !!d.pairing || st === BluetoothDeviceState.Connecting || st === BluetoothDeviceState.Disconnecting
            || BtScan.opOf(d.address) !== "";
    }
    function btActivate(d) {
        if (!d || sys.btBusy(d)) return;
        var a = String(d.address || "");
        // a double click / two surfaces within 1.5 s are one tap
        var now = Date.now();
        if (a && sys._btTapAt[a] && now - sys._btTapAt[a] < 1500) return;
        var m = Object.assign({}, sys._btTapAt); m[a] = now; sys._btTapAt = m;
        var kind = d.connected ? "disconnect" : ((!d.paired && !d.bonded) ? "pair" : "connect");
        if (a && BtScan.op(kind, a)) return;
        if (kind === "disconnect") { if (d.disconnect) d.disconnect(); return; }
        if (kind === "pair" && d.pair) { d.pair(); return; }
        if (d.connect) d.connect();
    }

    // GAP-932 — headphones / headsets / speakers the volume flyout can
    // connect in one tap. BlueZ Icon is audio-* for A2DP sinks; the name
    // fallback catches buds that advertise as a phone. Not every BT
    // device — a mouse in the volume list is noise.
    function btIsAudio(d) {
        if (!d) return false;
        var ic = String(d.icon || "").toLowerCase();
        if (ic.indexOf("audio") >= 0 || ic.indexOf("headset") >= 0
                || ic.indexOf("headphone") >= 0 || ic.indexOf("speaker") >= 0)
            return true;
        var n = String(sys.btLabel(d)).toLowerCase();
        return n.indexOf("head") >= 0 || n.indexOf("airpod") >= 0
            || n.indexOf("buds") >= 0 || n.indexOf("ear") >= 0
            || n.indexOf("speaker") >= 0 || n.indexOf("headset") >= 0;
    }
    readonly property var btAudioDevices: {
        var all = sys.btDevices;
        var out = [];
        for (var i = 0; i < all.length; i++) {
            if (sys.btIsAudio(all[i]))
                out.push(all[i]);
        }
        return out;
    }

    // REL-49: Quickshell's BluetoothDevice already exposes `batteryAvailable`
    // and `battery` (confirmed in the shipped qmltypes); Settings used it, the
    // bar did not. Show the lowest connected-device percentage because that is
    // the one that needs attention, and return -1 when BlueZ has no battery
    // report so the Vitals row can collapse by width/opacity, not `visible`.
    function btBatteryPercent(d) {
        if (!d || d.batteryAvailable === false)
            return -1;
        var b = d.battery;
        if (b === undefined || b === null)
            return -1;
        var n = Number(b);
        if (!isFinite(n) || n < 0)
            return -1;
        if (n <= 1)
            n = n * 100;
        return Math.max(0, Math.min(100, Math.round(n)));
    }
    readonly property int btBarBatteryPercent: {
        var all = sys.btDevices;
        var best = -1;
        for (var i = 0; i < all.length; i++) {
            var d = all[i];
            if (!d || !d.connected)
                continue;
            var p = sys.btBatteryPercent(d);
            if (p < 0)
                continue;
            if (best < 0 || p < best)
                best = p;
        }
        return best;
    }
    readonly property string btBarBatteryText: btBarBatteryPercent >= 0
        ? (btBarBatteryPercent + "%") : ""

    // ── media (the playing MPRIS player, else the first with a track) ──
    // `[0]` was wrong the moment two sources were registered: a leftover
    // Nyxus Media instance stole the overlay from YouTube Music. Prefer
    // whoever is actually Playing and has a title.
    readonly property var player: {
        const vals = (Mpris.players && Mpris.players.values) ? Mpris.players.values : [];
        const n = vals.length;
        let fallback = null;
        for (let i = 0; i < n; i++) {
            const p = vals[i];
            if (!p)
                continue;
            const title = p.trackTitle || "";
            if (title.length === 0)
                continue;
            if (p.isPlaying === true)
                return p;
            if (fallback === null)
                fallback = p;
        }
        return fallback;
    }
    readonly property bool hasPlayer: player !== null
    readonly property string playerIdentity: {
        if (!player)
            return "";
        return player.identity || player.desktopEntry || "";
    }

    // ── media, derived (Agent AE · BRIEF_AGENT_AE_2026-08-12, the Meridian
    // flips to a music dial) ───────────────────────────────────────────────
    // `hasPlayer` alone answers "does a player exist", which is not the same
    // question as "is there something to show" — a player can be REGISTERED
    // (an app is open) with nothing queued, and the state table's row 1
    // ("no player, OR NO TRACK LOADED") needs that distinguished. This file
    // is the build's single system-facts surface (see the header comment),
    // so the distinction lives here once rather than being re-derived at
    // every call site the way Widgets.qml / SidePanel.qml / LockMedia.qml
    // each independently re-read Sys.player.trackTitle today.
    readonly property string playerTitle: player ? (player.trackTitle || "").substring(0, 512) : ""     // capped: proc-iso-1212
    readonly property string playerArtist: player ? (player.trackArtist || "").substring(0, 512) : ""
    // The dial-eligibility test. Gated on a LOADED TRACK, not on playback —
    // see playerPlaying below for why those are two different questions.
    readonly property bool playerHasTrack: hasPlayer && playerTitle.length > 0

    // ⚠ Supervisor ruling, 2026-08-12: gate visibility/existence on
    // `playerHasTrack` (a player with a track), never on `playerPlaying`. If
    // the owner pauses, the dial must STAY so he can hit play from the bar —
    // "paused" is not "gone". `playerPlaying` exists only for glyph choice
    // (which icon a play/pause control shows), never for a running/visible
    // condition. Keeping both names distinct, rather than one ambiguous
    // `isPlaying`-shaped bool, is what makes that misuse grep-able.
    readonly property bool playerPlaying: hasPlayer && player.isPlaying === true
    readonly property bool playerCanGoNext: hasPlayer && player.canGoNext === true
    readonly property bool playerCanGoPrevious: hasPlayer && player.canGoPrevious === true

    // Player commands never run inside the click that asked for them: a
    // Chromium that stops answering D-Bus (MPRIS NoReply, 2026-11-20) must
    // not be able to hold up input handling. Deferred one turn, and guarded
    // so a dead player object cannot throw into the handler.
    function _playerDo(op) {
        const p = player;
        if (!p)
            return;
        Qt.callLater(function () {
            try { op(p); } catch (e) { }
        });
    }
    function playerPrevious() { if (hasPlayer && player.canGoPrevious) _playerDo(function (p) { p.previous(); }); }
    function playerNext() { if (hasPlayer && player.canGoNext) _playerDo(function (p) { p.next(); }); }
    function playerTogglePlaying() { if (hasPlayer) _playerDo(function (p) { p.togglePlaying(); }); }

    // ── the account picture (WIP-640(d)) ─────────────────────────────────
    // Three surfaces draw ~/.face — both Launcher styles and SidePanel's
    // header — and each one used to point an Image straight at the path.
    // A fresh install and the live user have no such file, so every shell
    // start logged two "Cannot open: file:///home/<user>/.face" warnings
    // before falling back to the initial-on-the-sweep disc.
    //
    // Shipping a stock avatar in skel was the other way out and is the wrong
    // one: the initial IS the identity until the user picks a photo (Lock.qml
    // says so in its own words, and BR's Accounts page photographs the honest
    // initial hero), so a generic face for everybody would be a downgrade to
    // silence a log line. So the surfaces ASK FIRST instead.
    //
    // Not a poll: one `test -f` at startup, and `refreshFace()` for the
    // moment a surface is about to show one — which is also what keeps the
    // "a picture changed in Settings shows next open" contract those Images'
    // `cache: false` was written for.
    readonly property string homeDir: Quickshell.env("HOME") || ""
    readonly property string facePath: sys.homeDir.length > 0 ? sys.homeDir + "/.face" : ""
    property bool hasFace: false
    function refreshFace() { if (sys.facePath.length > 0) faceProbe.running = true; }
    Process {
        id: faceProbe
        running: true
        command: ["test", "-f", sys.facePath]
        onExited: function (exitCode, exitStatus) {
            sys.hasFace = (exitCode === 0);
        }
    }

    // ── ARE ALL THE SCREENS OFF? (T-0297) ────────────────────────────────────────────────────────────────────────
    // `allScreensOff` is read through PowerState.allScreensOff, the shell's one gate; the watching is done here because
    // that file only follows and never ticks. True ONLY when Hyprland answered and every screen it lists is powered off.
    // No answer, an answer that makes no sense, a screen that does not say, or no screen at all: false, they count as on.
    //
    // Hyprland (0.56.2, measured) sends NO event when a screen's power goes off or on; `j/monitors` is the only place that
    // says it. So this asks, over WinCtl's socket (no process), and only when the answer can matter:
    //   somebody is there       never asked. `_handsOff` is an idle clock of our own, 5 s, that no film or Keep awake holds.
    //   5 s without input       asked once, then every 10 s: that is how a screen going off is noticed.
    //   the screens are off     asked twice a second, for the wake that comes without input (a command, the phone).
    // Input lights a screen by itself and ends the idle clock in the same moment, so that wake waits for no answer. A new
    // screen is on when it comes: the same. An answer to a question asked before the wake is thrown away.
    readonly property bool allScreensOff: sys._screensOff
    property bool _screensOff: false
    property bool _screensAsking: false
    property int _screensWakes: 0
    // Built as text for the reason `_awakeQml` is, and only where there is a Hyprland to ask.
    property var _handsOff: null
    readonly property bool _nobodyTouches: sys._handsOff !== null && sys._handsOff.isIdle === true
    on_NobodyTouchesChanged: if (!sys._nobodyTouches) sys._screensWoke()
    function _screensWoke() { sys._screensWakes++; sys._screensOff = false; }
    function _screensLook() {
        if (sys._screensAsking || !sys._nobodyTouches) return;
        const wakes = sys._screensWakes;
        sys._screensAsking = true;
        WinCtl.ask("j/monitors", function (text) {
            sys._screensAsking = false;
            if (wakes === sys._screensWakes) sys._screensOff = sys._screensDark(text);
        });
    }
    // Hyprland 0.56 / 0.57 say true / false; 0 and 1 are read too. A disabled output is not a screen.
    function _screensDark(text) {
        let list = null;
        try { list = JSON.parse(String(text || "")); } catch (e) { return false; }
        if (!Array.isArray(list)) return false;
        const lit = list.filter(m => !m || m.disabled !== true);
        return lit.length > 0 && lit.every(m => m && (m.dpmsStatus === false || m.dpmsStatus === 0));
    }
    Timer {
        interval: sys._screensOff ? 500 : 10000
        repeat: true
        triggeredOnStart: true
        running: sys._nobodyTouches
        onTriggered: sys._screensLook()
    }
    Connections {
        target: sys._handsOff !== null ? Hyprland : null
        function onRawEvent(ev) {
            const n = String(ev.name || "");
            if (n.indexOf("monitoradded") === 0) sys._screensWoke();
            if (n.indexOf("monitor") === 0 || n.indexOf("dpms") >= 0) sys._screensLook();
        }
    }

    // ── KEEP AWAKE ───────────────────────────────────────────────────────────────────────────────────────────────
    // One switch (the flyout's tile), two holds, because two kinds of idle clock run:
    //  · logind (`systemd-inhibit`): hypridle's dim, screen off and sleep obey it;
    //  · a Wayland idle inhibitor: the `ext-idle-notify-v1` monitors obey that and never see logind's. Those are the
    //    screensaver, the idle lock (Screensaver.qml) and the lock process's backstop. With only logind's hold a
    //    presentation still locked itself.
    // `running` IS the state: both holds end with it, and with the shell's process. A reload of the shell is not its
    // end: it builds this file anew, so SidePanel.qml hands the switch over and both holds are taken again.
    readonly property bool keepAwake: keepAwakeHold.running
    function toggleKeepAwake() { keepAwakeHold.running = !keepAwakeHold.running; }
    Process {
        id: keepAwakeHold
        command: ["systemd-inhibit", "--what=idle:sleep",
                  "--who=Nyxus Suxyn", "--why=Keep awake",
                  "sleep", "infinity"]
    }
    // An inhibitor belongs to a surface, and only a surface that is on screen counts: one clear pixel above
    // everything (a fullscreen window hides the lower layers), which takes no input. EVERY screen has its own, made
    // and dropped with the screen: a surface dies with its screen, and one alone took the hold with it when that
    // screen was unplugged. While there is no screen at all there is nothing to hold with; Screensaver.qml asks
    // `keepAwake` itself, so its two clocks stand still then too.
    // Hyprland ignores an inhibitor made before its surface is on screen (measured on 0.56.2 and 0.57.2; wlroots takes
    // either). So it is taken when the surface's first frame has gone out, however late that is, and the hold is
    // watched for as long as the switch is on: `lapse` is an idle clock of our own that obeys inhibitors, so it can only
    // run out when nothing holds. Then every screen takes its inhibitor again, and once more every 5 s until that clock
    // is quiet. While the hold works no timer runs here and nothing wakes up.
    // Written out as text and built when first needed: a PanelWindow declared in this file stops every page that reads
    // Sys from loading where there is no panel backend (the off-screen checks).
    readonly property string _awakeQml: `
        import Quickshell
        import Quickshell.Wayland
        import QtQuick
        Scope {
            id: awakeHold
            signal retake()
            IdleMonitor { id: lapse; timeout: 2; onIsIdleChanged: if (lapse.isIdle) awakeHold.retake() }
            Timer { interval: 5000; repeat: true; running: lapse.isIdle && Quickshell.screens.length > 0; onTriggered: awakeHold.retake() }
            Variants {
                model: Quickshell.screens
                PanelWindow {
                    id: awakeSurface
                    required property var modelData
                    screen: modelData
                    implicitWidth: 1
                    implicitHeight: 1
                    color: "transparent"
                    anchors { top: true; left: true }
                    exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.namespace: "nyxus-keepawake"
                    mask: Region {}
                    IdleInhibitor { id: awakeInhibit; window: awakeSurface; enabled: false }
                    function take() { awakeInhibit.enabled = false; awakeInhibit.enabled = true; }
                    property bool drawn: false
                    Item { id: awakeItem }
                    Connections {
                        target: awakeSurface.drawn ? null : awakeItem.Window.window
                        function onFrameSwapped() { awakeSurface.drawn = true; awakeSurface.take(); }
                    }
                    Connections { target: awakeHold; function onRetake() { awakeSurface.take(); } }
                }
            }
        }`
    property var _awakeSurfaces: null
    onKeepAwakeChanged: {
        if (sys.keepAwake && !sys._awakeSurfaces) {
            sys._awakeSurfaces = Qt.createQmlObject(sys._awakeQml, sys, "keepawake");
        } else if (!sys.keepAwake && sys._awakeSurfaces) {
            sys._awakeSurfaces.destroy();
            sys._awakeSurfaces = null;
        }
    }
}
