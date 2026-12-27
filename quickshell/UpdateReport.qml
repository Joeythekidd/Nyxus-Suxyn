pragma Singleton
// Nyxus Suxyn — "what changed" after an update.   ideas-1201 / p27-ideas #4
//
// The nightly autoupdate (and a manual update) leaves its record in pacman.log. Condition's
// Updates page already lists the history; this is the one-shot summary: after an update has
// finished, ONE toast says "Updated 12 packages" with the notable ones (kernel, mesa, quickshell,
// hyprland, nvidia …), whether a restart is needed, and a button into Condition > Updates, where
// the same summary stays as a card you can dismiss and bring back.
//
// Cost: nothing polls the log. A 20-minute timer `stat`s pacman.log; only a changed mtime runs the
// reader (condition-io.py `lastupdate`, read-only). The toast is announced once per update: the
// update's own timestamp is remembered (`update_report_seen`), a stale one (older than 36 h, e.g.
// the first login after this feature shipped) is marked seen silently.
// Switch: Settings > Notifications > "What changed after an update" (`notify_update_report`).
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: ur

    readonly property bool notify: SettingsStore.boolValue("notify_update_report", true)
    readonly property string seen: SettingsStore.stringValue("update_report_seen", "")
    readonly property string dismissed: SettingsStore.stringValue("update_report_dismissed", "")

    property var report: null            // condition-io.py lastupdate (found == true), or null
    readonly property bool has: report !== null && report.found === true
    // the Condition card is showing: not dismissed (the toast does not count as a dismissal)
    readonly property bool cardShown: has && dismissed !== report.when
    property string logOverride: ""      // tests only (ipc updatereport replay)
    property string _mtime: ""
    property bool _announceAfter: false

    function start() {}

    function io() { return Quickshell.shellPath("condition-io.py"); }

    function dismiss() { if (ur.has) SettingsStore.setValue("update_report_dismissed", ur.report.when); }
    function reopen() { SettingsStore.setValue("update_report_dismissed", ""); }

    // "linux, thunderbird, noto-fonts and 9 more"
    function line(r) {
        if (!r || !r.found) return "";
        var n = r.notable || [], names = [];
        for (var i = 0; i < n.length && names.length < 3; i++) names.push(n[i].name);
        var rest = r.count - names.length;
        var s = names.length ? names.join(", ") + (rest > 0 ? qsTr(" and %1 more").arg(rest) : "") : qsTr("%1 packages").arg(r.count);
        if (r.restart_needed) s += " · " + qsTr("restart needed");
        return s;
    }
    function title(r) { return r.count === 1 ? qsTr("Updated 1 package") : qsTr("Updated %1 packages").arg(r.count); }

    function openCard() { Bus.openCondition("Updates"); }

    function _announce() {
        var r = ur.report;
        if (!ur.has || r.when === ur.seen) return;
        SettingsStore.setValue("update_report_seen", r.when);
        var age = (Date.now() - new Date(r.when).getTime()) / 3600000;
        if (!ur.notify || age > 36) return;          // off, or an old one: remembered, not announced
        Bus.announceWith(ur.title(r), ur.line(r), "Updates", "notification", [
            { text: qsTr("Details"), invoke: function () { ur.reopen(); ur.openCard(); } },
            { text: qsTr("Dismiss"), invoke: function () { ur.dismiss(); } }
        ], false, false);
    }

    function check() {
        if (reader.running) return;
        reader.command = ["python3", ur.io(), "lastupdate"].concat(ur.logOverride !== "" ? [ur.logOverride] : []);
        reader.running = true;
    }

    Process {
        id: reader
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(this.text); } catch (e) { j = null; }
                ur.report = (j && j.ok && j.found) ? j : null;
                if (SettingsStore.loaded) ur._announce(); else ur._announceAfter = true;
            }
        }
    }
    Connections {
        target: SettingsStore
        function onLoadedChanged() { if (SettingsStore.loaded && ur._announceAfter) { ur._announceAfter = false; ur._announce(); } }
    }

    Process {
        id: stamp
        command: ["stat", "-c", "%Y", "/var/log/pacman.log"]
        stdout: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "" && m !== ur._mtime) { ur._mtime = m; ur.check(); UpdateWatch.checkRestart(); }
            }
        }
    }
    Timer { interval: 1200000; repeat: true; running: true; onTriggered: stamp.running = true }
    Timer { interval: 25000; running: true; onTriggered: stamp.running = true }     // once, soon after login

    IpcHandler {
        target: "updatereport"
        // read a pacman.log slice instead of the real one (fence proofs), and announce as if it had just run
        function replay(path: string): string { ur.logOverride = path; ur.check(); return "replaying " + path; }
        function forget(): string { SettingsStore.setValue("update_report_seen", ""); SettingsStore.setValue("update_report_dismissed", ""); return "forgotten"; }
        function state(): string { return JSON.stringify({ has: ur.has, shown: ur.cardShown, seen: ur.seen, dismissed: ur.dismissed,
                                                           count: ur.has ? ur.report.count : 0, notify: ur.notify }); }
    }
}
