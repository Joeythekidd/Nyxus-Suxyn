pragma Singleton
// Nyxus Suxyn — update count without asking. GAP-942 / WIP-526.
//
// nyxus-update-check already writes ~/.cache/nyxus/update-check.json and
// notifies. The Store sidebar already badges. This is the flyout / Start
// reader of that same file so a count exists without editing Bar.qml (BQ).
// FileView is inotify, not a poll.
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: watch

    property int count: 0
    readonly property bool hasUpdates: count > 0

    // TRK-3215 — WHEN it was last checked, not just how many. The same file
    // already carries it: `nyxus-update-check` writes
    // `{"count": N, "checked": <epoch seconds>}`. Zero means the check has
    // never run on this machine (or the file is unreadable).
    //
    // TRK-3538 — every branch here is a fragment meant to follow a
    // "checked " prefix ("checked 5 min ago", "checked just now", "checked
    // never"). It used to return the standalone clause "never checked" for
    // the zero case, which read fine alone but stuttered wherever a caller
    // (Settings.qml's status strip, currently the only one) prepends its own
    // "checked ". Keep every branch a bare fragment so any future caller can
    // prepend "checked " without re-checking this file for the one outlier.
    property int checkedAt: 0
    readonly property string checkedLabel: {
        if (watch.checkedAt <= 0)
            return qsTr("never");
        var mins = Math.floor((Date.now() / 1000 - watch.checkedAt) / 60);
        if (mins < 0)
            return Qt.formatDateTime(new Date(watch.checkedAt * 1000), "d MMM HH:mm");
        if (mins < 1)
            return qsTr("just now");
        if (mins < 60)
            return mins + qsTr(" min ago");
        if (mins < 24 * 60)
            return Math.floor(mins / 60) + qsTr(" h ago");
        return Qt.formatDateTime(new Date(watch.checkedAt * 1000), "d MMM HH:mm");
    }
    readonly property string label: count <= 0
        ? "Updates"
        : (count === 1 ? "1 update" : count + " updates")

    function openStore() {
        Quickshell.execDetached(["nyxus-store", "--section", "updates"]);
    }
    function openSettings() {
        Bus.openSettings("updates");
    }
    function openBackup() {
        Bus.openSettings("backup");
    }
    function start() {}

    // ── the once-a-day "updates available" toast ────────────────────────────────────────────────
    // Reuses the check that already runs (nyxus-update-check writes the file above; the Store and
    // Settings publish their own live results): no new polling, no new process. `nyxus-update-check`
    // already announces a NEW set of updates itself, so this only covers what it stays quiet about:
    // the same backlog still waiting on a later day. A change in the count counts as announced.
    // The day it last spoke is remembered in ~/.cache/nyxus/update-toast.json (survives a restart).
    property int _seenCount: -1
    property string _toastDay: ""
    property bool _toastDayLoaded: false
    function _today() { return Qt.formatDate(new Date(), "yyyy-MM-dd"); }
    function _remind() {
        if (!watch._toastDayLoaded || watch.count <= 0)
            return;
        var today = watch._today();
        if (watch._toastDay === today)
            return;
        watch._toastDay = today;
        toastDayFile.setText(JSON.stringify({ day: today }));
        Bus.announceWith(watch.count === 1 ? qsTr("1 update available") : qsTr("%1 updates available").arg(watch.count),
                         qsTr("Open Store → Updates."), "Store", "notification",
                         [{ text: qsTr("Open Store"), invoke: function () { watch.openStore(); } }], false, false);
    }
    // a change in the count is announced by nyxus-update-check itself: count that as today's toast
    function _noteCount(n) {
        var changed = watch._seenCount >= 0 && n !== watch._seenCount;
        watch._seenCount = n;
        if (changed && n > 0 && watch._toastDayLoaded && watch._toastDay !== watch._today()) {
            watch._toastDay = watch._today();
            toastDayFile.setText(JSON.stringify({ day: watch._toastDay }));
        }
    }
    // let the file read, the settings (do-not-disturb) and the toast window settle first
    Timer { id: remindTimer; interval: 20000; onTriggered: watch._remind() }
    FileView {
        id: toastDayFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/update-toast.json"
        printErrors: false
        onLoaded: {
            try { watch._toastDay = String(JSON.parse(toastDayFile.text()).day || ""); } catch (e) { watch._toastDay = ""; }
            watch._toastDayLoaded = true;
            if (watch.count > 0) remindTimer.restart();
        }
        onLoadFailed: { watch._toastDay = ""; watch._toastDayLoaded = true; if (watch.count > 0) remindTimer.restart(); }
    }

    // QA 2026-11-20: Settings ▸ Updates said 0, the Home tile "Not checked
    // yet" and Condition "1 update ready" at the same moment: three readers,
    // three clocks. The two surfaces that run a live `nyxus-update --check`
    // now hand their result here, so this singleton is the one count every
    // surface shows until nyxus-update-check next rewrites its cache file.
    function publish(n) {
        var v = parseInt(n, 10);
        if (isNaN(v) || v < 0)
            return;
        watch.count = v;
        watch.checkedAt = Math.floor(Date.now() / 1000);
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.cache/nyxus/update-check.json"
        watchChanges: true
        printErrors: false
        onFileChanged: stateFile.reload()
        onLoaded: {
            try {
                var d = JSON.parse(stateFile.text());
                var n = parseInt(d.count, 10);
                watch._noteCount(isNaN(n) ? 0 : n);
                watch.count = isNaN(n) ? 0 : n;
                if (watch.count > 0 && watch._toastDayLoaded) remindTimer.restart();
                var c = parseInt(d.checked, 10);
                watch.checkedAt = isNaN(c) ? 0 : c;
            } catch (e) {
                watch.count = 0;
                watch.checkedAt = 0;
            }
        }
        onLoadFailed: {
            watch.count = 0;
            watch.checkedAt = 0;
        }
    }
}
