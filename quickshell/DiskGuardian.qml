pragma Singleton
// Nyxus Suxyn — DISK-SPACE GUARDIAN.   ideas-1201 / p27-ideas #2
//
// Watches the free space of the system disk (/) and of the home folder's disk, and says so BEFORE
// it hurts: a toast at 10 %, 5 % and 2 % free (three levels, each announced once when the disk
// crosses INTO it; a level re-arms only when the disk climbs 2 points back above it, so a disk
// sitting on a line does not nag).  The toast's buttons: "Free up space" (Settings > Storage, which
// measures at once and asks before every removal) and "Snooze 1 day" (that level only; it comes back
// after the day if the disk is still that full).
//
// Cost: ONE `df` on a 10-minute timer (first look 40 s after login) and one more ~20 s after a
// big file operation finishes in Files (DiskGuardian.checkSoon()). Nothing is scanned, nothing is
// deleted: this file only reads two numbers and writes two small settings.
//
// Settings > Notifications > "Low disk space" (`disk_warn`, default on). Remembered state:
//   disk_warned  { "<mount>": level }   what was last announced
//   disk_snooze  { "<mount>|<level>": until-ms }
import Quickshell
import Quickshell.Io
import QtQuick

Singleton {
    id: dg

    readonly property bool enabled: SettingsStore.boolValue("disk_warn", true)
    // percent FREE at which level 1, 2, 3 begin
    readonly property var thresholds: [10, 5, 2]
    readonly property int rearmMargin: 2

    // [{ key, label, size, avail, freePct, level }]  newest reading
    property var disks: []
    readonly property int worstLevel: {
        var w = 0;
        for (var i = 0; i < disks.length; i++) w = Math.max(w, disks[i].level);
        return w;
    }

    function start() {}

    function levelFor(freePct) {
        for (var i = dg.thresholds.length - 1; i >= 0; i--)
            if (freePct <= dg.thresholds[i]) return i + 1;
        return 0;
    }
    function fmtBytes(b) {
        var n = Number(b), u = ["B", "KB", "MB", "GB", "TB"], i = 0;
        while (n >= 1000 && i < u.length - 1) { n /= 1000; ++i; }
        return (i === 0 ? String(Math.round(n)) : n.toFixed(n >= 100 ? 0 : 1)) + " " + u[i];
    }

    function check() { if (!reader.running) reader.running = true; }
    function checkSoon() { soon.restart(); }

    // ── the settings it keeps ──────────────────────────────────────────────────────────────────
    function _map(key) { var v = SettingsStore.value(key, {}); return (v && typeof v === "object") ? v : {}; }
    function snooze(diskKey, level, ms) {
        var m = Object.assign({}, dg._map("disk_snooze"));
        m[diskKey + "|" + level] = Date.now() + (ms || 86400000);
        SettingsStore.setValue("disk_snooze", m);
    }
    function clearSnoozes() { SettingsStore.setValue("disk_snooze", {}); }
    readonly property int snoozeCount: Object.keys(SettingsStore.value("disk_snooze", {}) || {}).length

    function openFreeUp() {
        Bus.storageAuto = true;
        Bus.openSettings("storage");
    }

    // ── the decision ───────────────────────────────────────────────────────────────────────────
    function evaluate(list) {
        dg.disks = list;
        if (!SettingsStore.loaded) return;
        var warned = Object.assign({}, dg._map("disk_warned"));
        var snz = Object.assign({}, dg._map("disk_snooze"));
        var wChanged = false, sChanged = false, now = Date.now();
        for (var i = 0; i < list.length; i++) {
            var d = list[i], was = Number(warned[d.key]) || 0, L = d.level;
            // re-arm: only after a real margin back above the level that was announced
            if (L < was && d.freePct > dg.thresholds[was - 1] + dg.rearmMargin) {
                warned[d.key] = L; wChanged = true; was = L;
            }
            if (L === 0) continue;
            var sk = d.key + "|" + L, until = Number(snz[sk]) || 0;
            var fresh = L > was;
            var due = !fresh && L === was && until > 0 && now >= until;       // a snooze that ran out
            if (!fresh && !due) continue;
            if (until > now) continue;                                          // snoozed: stay quiet, ask again later
            if (until > 0) { delete snz[sk]; sChanged = true; }
            warned[d.key] = L; wChanged = true;
            if (dg.enabled) dg._announce(d);
        }
        if (wChanged) SettingsStore.setValue("disk_warned", warned);
        if (sChanged) SettingsStore.setValue("disk_snooze", snz);
    }

    function _announce(d) {
        var pct = d.freePct < 10 ? d.freePct.toFixed(1) : String(Math.round(d.freePct));
        var head = d.level === 1 ? qsTr("Disk space is getting low")
                 : d.level === 2 ? qsTr("Disk space is low") : qsTr("Disk is almost full");
        var body = qsTr("%1: %2% free (%3 of %4)").arg(d.label).arg(pct).arg(dg.fmtBytes(d.avail)).arg(dg.fmtBytes(d.size));
        Bus.announceWith(head, body, "Disk space", d.level === 3 ? "battery-critical" : "notification", [
            { text: qsTr("Free space"), invoke: function () { dg.openFreeUp(); } },
            { text: qsTr("Snooze 1 day"),  invoke: function () { dg.snooze(d.key, d.level); } }
        ], d.level === 3, d.level === 3);
    }

    // ── reading ───────────────────────────────────────────────────────────────────────────────
    function _fromDf(text) {
        var out = [], seen = {};
        var home = Quickshell.env("HOME");
        var lines = String(text).split("\n");
        for (var i = 1; i < lines.length; i++) {
            var f = lines[i].trim().split(/\s+/);
            if (f.length < 6) continue;
            var size = Number(f[1]), avail = Number(f[3]), mount = f.slice(5).join(" ");
            if (!(size > 0)) continue;
            var id = f[0] + "|" + size;
            if (seen[id] !== undefined) {                         // the home folder lives on the same disk as /
                out[seen[id]].label = qsTr("System disk (also your home folder)");
                continue;
            }
            seen[id] = out.length;
            var pct = avail / size * 100;
            out.push({ key: mount, label: i === 1 ? qsTr("System disk") : qsTr("Home disk"), size: size, avail: avail,
                       freePct: pct, level: dg.levelFor(pct) });
        }
        return out;
    }

    Process {
        id: reader
        command: ["df", "-P", "-B1", "/", Quickshell.env("HOME")]
        stdout: StdioCollector { onStreamFinished: dg.evaluate(dg._fromDf(this.text)) }
    }
    Timer { id: soon; interval: 20000; onTriggered: dg.check() }
    Timer { interval: 600000; repeat: true; running: true; onTriggered: dg.check() }
    Timer { interval: 40000; running: true; onTriggered: dg.check() }

    IpcHandler {
        target: "diskguard"
        // pretend the disk reads `pct` % free (fence proofs; the real df is untouched)
        function inject(pct: string): string {
            var p = Number(pct), size = 500e9;
            dg.evaluate([{ key: "/", label: qsTr("System disk (also your home folder)"), size: size, avail: size * p / 100,
                           freePct: p, level: dg.levelFor(p) }]);
            return "injected " + p + "% -> level " + dg.levelFor(p);
        }
        function check(): string { dg.check(); return "checking"; }
        function forget(): string { SettingsStore.setValue("disk_warned", {}); SettingsStore.setValue("disk_snooze", {}); return "forgotten"; }
        function state(): string { return JSON.stringify({ enabled: dg.enabled, disks: dg.disks, warned: dg._map("disk_warned"), snooze: dg._map("disk_snooze") }); }
    }
}
