pragma ComponentBehavior: Bound
// Nyxus Suxyn — CONDITION. The console half of Settings.
//
// TRK-1804. Owner ruling 2026-08-22, on the question "should Security be its
// own thing": the split that matters is not security-versus-settings, it is
// **watching versus configuring**. The test for any page is *does it change
// without me*.
//
// Security's live half did — a ring, a scan you run, a history you read, and a
// QUEUE OF QUARANTINE DECISIONS waiting on a human. So did Updates, Health and
// Backup. None of those is a value you set, and none of them can reach you from
// a Settings page, because Settings is closed. That queue is the entire
// justification for this surface existing.
//
// What STAYED in Settings, deliberately: the four protection baseline switches,
// Firewall, Privacy and Secure Boot. Those are values you set, and they belong
// where people look for settings.
//
// ── EVERY BOARD READS A REAL BACKEND ──────────────────────────────────────
// Nothing here is a placeholder, and nothing displays a number it invented:
//   updates    `nyxus-update --check`        (same source as SetPageUpdates)
//   health     `nyxus-doctor --json --fast`  (same source as SetPageHealth)
//   snapshots  `snapper list`                (same source as SetPageBackup)
//   protection `nyxus-hemera status --json`  (same source as SetPageSecurity)
// If a backend is absent the board says so in words rather than showing a
// hopeful zero — an installed-but-never-run check reported as "0 problems" is
// the dishonesty GHOST was built to avoid.
//
// ── IT IS A WINDOW, NOT A FLYOUT ──────────────────────────────────────────
// Same `FloatingWindow` as Settings, and the same 960×640, because it is
// Settings' sibling rather than a different design. HORIZON's "transient
// surfaces rise out of the Line" is about transient surfaces; this is
// something you leave open on one monitor while a scan finishes.
//
// ── REFRESH IS EVENT-DRIVEN ───────────────────────────────────────────────
// Every probe runs on OPEN and on an explicit Refresh, never on a timer. The
// repo's rule, learned the hard way: two labels spawning subprocesses every
// 50 ms once starved the event loop badly enough that the lock screen could
// not be unlocked.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Condition")
    subtitleText: qsTr("System condition")
    iconName: "nyxus-condition"
    open: Bus.conditionOpen
    onDismissed: Bus.conditionOpen = false

    implicitWidth: 960
    implicitHeight: 720
    minimumSize: Qt.size(720, 560)

    // Esc closes the board (QA 2026-11-20: it stayed open behind the next
    // surfaces). Window-scoped, so it only fires while Condition has focus.
    Shortcut {
        sequences: ["Escape"]
        enabled: win.visible
        onActivated: Bus.conditionOpen = false
    }

    readonly property color iceInteractive: Theme.lookHot
    readonly property color icePrimary: Theme.lookPale
    readonly property color iceHairline: Theme.lookSeam

    // ── state, all of it from a real probe ───────────────────────────────
    property int updateCount: -1        // -1 = not checked yet
    property bool updatesUnavailable: false
    property int snapshotCount: -1
    property bool snapshotsUnavailable: false
    // TRK-3181 — last off-disk backup lives on THIS board only
    // (nyxus-backup status --json last_run). Health board is HEALTH's.
    property bool backupProbed: false
    property bool backupUnavailable: false
    property bool backupHadRun: false
    property bool backupLastOk: false
    property string backupSummary: ""
    property int healthOk: 0
    property int healthWarn: 0
    property int healthFail: 0
    property bool healthUnavailable: false
    property var healthChecks: []
    property bool hemeraUnavailable: false
    property int quarantineCount: 0
    property string firewall: ""
    property bool probing: false

    // A board that has never been probed says so. It does NOT say zero.
    function countText(n, unavailable) {
        if (unavailable) return qsTr("unavailable");
        if (n < 0) return qsTr("not checked");
        return String(n);
    }

    // ── the queue. This is why the surface exists. ───────────────────────
    readonly property var needs: {
        var out = [];
        if (win.quarantineCount > 0)
            out.push({ tag: qsTr("Quarantine"),
                       title: qsTr("%1 file(s) held").arg(win.quarantineCount),
                       sub: qsTr("Held, not deleted — they wait for your decision") });
        if (win.updateCount > 0)
            out.push({ tag: qsTr("Updates"),
                       title: qsTr("%1 update(s) ready").arg(win.updateCount),
                       sub: qsTr("A snapshot is taken before anything is applied") });
        if (Sys.diskPercent >= 75)
            out.push({ tag: qsTr("Disk"),
                       title: qsTr("Root disk at %1%").arg(Sys.diskPercent),
                       sub: Sys.diskText });
        if (win.healthFail > 0)
            out.push({ tag: qsTr("Health"),
                       title: qsTr("%1 check(s) failing").arg(win.healthFail),
                       sub: qsTr("Settings ▸ System ▸ Health names the fix") });
        for (var hi = 0; hi < win.healthChecks.length; hi++) {
            var hc = win.healthChecks[hi];
            if (!hc || !hc.service || hc.level === "ok")
                continue;
            out.push({ tag: qsTr("Service"),
                       title: String(hc.name || ""),
                       sub: (hc.if_ignored ? qsTr("If you wait: ") + hc.if_ignored
                                           : (hc.fix || hc.detail || "")) });
        }
        if (win.firewall === "off")
            out.push({ tag: qsTr("Firewall"),
                       title: qsTr("Firewall is off"),
                       sub: qsTr("Inbound is open. Security still has the switch.") });
        return out;
    }

    function refresh() {
        win.probing = true;
        updateProbe.running = true;
        snapshotProbe.running = true;
        healthProbe.running = true;
        hemeraProbe.running = true;
        fwProbe.running = true;
        backupProbe.running = true;
    }
    onVisibleChanged: if (visible) win.refresh()

    // ── probes ───────────────────────────────────────────────────────────
    Process {
        id: updateProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-update >/dev/null 2>&1; then '
          + '  nyxus-update --check 2>/dev/null; exit 0; '
          + 'elif command -v checkupdates >/dev/null 2>&1; then '
          + '  checkupdates 2>/dev/null; exit 0; '
          + 'else echo "__NOCHECK__"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t.indexOf("__NOCHECK__") >= 0) {
                    win.updatesUnavailable = true; win.updateCount = -1;
                } else {
                    win.updatesUnavailable = false;
                    win.updateCount = t === "" ? 0 : t.split("\n").filter(function (l) {
                        return l.trim() !== "";
                    }).length;
                    UpdateWatch.publish(win.updateCount);
                }
                win.probing = false;
            }
        }
    }

    Process {
        id: snapshotProbe
        running: false
        command: ["sh", "-c",
            'if command -v snapper >/dev/null 2>&1; then '
          + '  snapper list 2>/dev/null | tail -n +3 | grep -c . ; '
          + 'else echo "__NOCHECK__"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "" || t.indexOf("__NOCHECK__") >= 0) {
                    win.snapshotsUnavailable = true; win.snapshotCount = -1;
                } else {
                    win.snapshotsUnavailable = false;
                    win.snapshotCount = parseInt(t, 10);
                    if (isNaN(win.snapshotCount)) {
                        win.snapshotCount = -1; win.snapshotsUnavailable = true;
                    }
                }
            }
        }
    }

    Process {
        id: backupProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-backup >/dev/null 2>&1; then nyxus-backup status --json 2>/dev/null; '
          + 'else echo "__NOCHECK__"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                win.backupProbed = true;
                if (t === "" || t.indexOf("__NOCHECK__") >= 0) {
                    win.backupUnavailable = true;
                    win.backupHadRun = false;
                    win.backupSummary = "";
                    return;
                }
                try {
                    var d = JSON.parse(t);
                    win.backupUnavailable = false;
                    var lr = d.last_run || null;
                    win.backupHadRun = !!(lr && lr.when);
                    win.backupLastOk = !!(lr && lr.ok);
                    win.backupSummary = String(d.summary || "");
                    if (win.backupSummary === "" && win.backupHadRun)
                        win.backupSummary = qsTr("Last backup %1").arg(String(lr.when));
                } catch (e) {
                    win.backupUnavailable = true;
                    win.backupHadRun = false;
                    win.backupSummary = "";
                }
            }
        }
    }

    Process {
        id: healthProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-doctor >/dev/null 2>&1; then exec nyxus-doctor --json --fast; fi; '
          + 'if command -v nyxus >/dev/null 2>&1; then exec nyxus doctor --json --fast; fi; '
          + 'echo "__NOCHECK__"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "" || t.indexOf("__NOCHECK__") >= 0) {
                    win.healthUnavailable = true;
                    return;
                }
                try {
                    var d = JSON.parse(t);
                    var checks = d.checks || [];
                    var ok = 0, warn = 0, fail = 0;
                    for (var i = 0; i < checks.length; i++) {
                        var lv = String(checks[i].level || checks[i].status || "").toLowerCase();
                        if (lv === "ok" || lv === "pass") ok++;
                        else if (lv === "warn") warn++;
                        else if (lv === "fail") fail++;
                    }
                    win.healthChecks = checks;
                    win.healthOk = ok; win.healthWarn = warn; win.healthFail = fail;
                    win.healthUnavailable = false;
                } catch (e) {
                    win.healthUnavailable = true;
                }
            }
        }
    }

    Process {
        id: hemeraProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-hemera >/dev/null 2>&1; then nyxus-hemera status --json 2>/dev/null; '
          + 'else echo "__NOCHECK__"; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                if (t === "" || t.indexOf("__NOCHECK__") >= 0) {
                    win.hemeraUnavailable = true; win.quarantineCount = 0;
                    return;
                }
                try {
                    var d = JSON.parse(t);
                    var v = d.vault || {};
                    var n = v.awaiting_decision;
                    if (typeof n === "number")
                        win.quarantineCount = n;
                    else if (Array.isArray(v))
                        win.quarantineCount = v.length;
                    else
                        win.quarantineCount = 0;
                    win.hemeraUnavailable = false;
                } catch (e) {
                    win.hemeraUnavailable = true; win.quarantineCount = 0;
                }
            }
        }
    }

    Process {
        id: fwProbe
        running: false
        command: ["sh", "-c",
            'if command -v nyxus-secure >/dev/null 2>&1; then '
          + '  nyxus-secure status 2>/dev/null | awk -F= \'/^firewall=/{print $2; exit}\'; '
          + 'elif command -v firewall-cmd >/dev/null 2>&1; then '
          + '  firewall-cmd --state 2>/dev/null | grep -qi running && echo on || echo off; '
          + 'else echo unknown; fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim().toLowerCase();
                if (t === "on" || t === "off")
                    win.firewall = t;
                else
                    win.firewall = "";
            }
        }
    }

    // ═══ v2 (2026-11-25) ═════════════════════════════════════════════════
    // AppWindow chrome; the body is an AppInst (overall ring = how many of the
    // four boards are green, a REAL count, never an invented score), the
    // NEEDS YOU queue as an AppPlate and the four boards as etched tiles.
    readonly property var boardOk: [
        !win.hemeraUnavailable && win.quarantineCount === 0,
        !win.updatesUnavailable && win.updateCount === 0,
        win.backupProbed && !win.backupUnavailable && win.backupHadRun ? win.backupLastOk
            : (!win.snapshotsUnavailable && win.snapshotCount > 0),
        !win.healthUnavailable && win.healthFail === 0 && win.healthWarn === 0
    ]
    readonly property int okBoards: boardOk.filter(function (b) { return b; }).length
    readonly property bool checked: win.updateCount >= 0 || win.snapshotCount >= 0 || win.healthOk + win.healthWarn + win.healthFail > 0

    ColumnLayout {
        anchors.fill: parent
        spacing: Theme.s4

        AppInst {
            Layout.fillWidth: true
            label: qsTr("Overall")
            status: win.probing ? qsTr("Checking") : (!win.checked ? qsTr("Not checked") : (win.okBoards === 4 ? qsTr("Healthy") : qsTr("Needs you")))
            level: win.probing ? 1 : (!win.checked ? -1 : (win.okBoards === 4 ? 0 : 1))
            ringFrac: win.checked ? win.okBoards / 4 : 0
            ringHot: win.checked && win.okBoards < 4
            ringValue: win.checked ? String(win.okBoards) : "—"
            ringUnit: qsTr("/4 ok")
            readouts: [{ label: qsTr("Security"), value: win.hemeraUnavailable ? qsTr("n/a") : (win.quarantineCount > 0 ? qsTr("%1 held").arg(win.quarantineCount) : qsTr("Good")),
                         level: win.quarantineCount > 0 ? 1 : 0 },
                       { label: qsTr("Updates"), value: win.updatesUnavailable ? "n/a" : (win.updateCount < 0 ? "—" : String(win.updateCount)),
                         level: win.updateCount > 0 ? 1 : 0 },
                       { label: qsTr("Storage"), value: String(Sys.diskPercent), unit: "%", level: Sys.diskPercent >= 90 ? 2 : (Sys.diskPercent >= 75 ? 1 : 0) },
                       { label: qsTr("Services"), value: String(win.healthFail), unit: qsTr("failed"), level: win.healthFail > 0 ? 2 : 0 }]
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            Text {
                renderType: Theme.textCrisp
                text: qsTr("NEEDS YOU")
                color: FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
                font.weight: Font.DemiBold
                font.letterSpacing: 0.16 * Theme.instTLabel
            }
            Text {
                renderType: Theme.textCrisp
                text: String(win.needs.length)
                color: FaceKit.instDim
                font.family: FaceKit.fNum
                font.pixelSize: Theme.instTLabel
            }
            Item { Layout.fillWidth: true }
            SetButton {
                small: true; ghost: true; icon: "refresh"
                text: win.probing ? qsTr("Checking…") : qsTr("Refresh")
                busy: win.probing
                onClicked: win.refresh()
            }
        }

        // Empty is the normal state, and it says so in one line
        // rather than leaving a blank panel that reads as broken.
        SetEmpty {
            visible: win.needs.length === 0
            Layout.fillWidth: true
            icon: "shieldok"
            title: qsTr("Nothing is waiting on you")
            text: qsTr("Every board below is quiet.")
        }
        Item {
            visible: win.needs.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(needsPlate.height, 168)
            Flickable {
                id: needsFlick
                anchors.fill: parent
                anchors.rightMargin: Theme.s4
                clip: true
                contentWidth: width
                contentHeight: needsPlate.height
                boundsBehavior: Flickable.StopAtBounds
                AppPlate {
                    id: needsPlate
                    width: parent.width
                    Repeater {
                        model: win.needs
                        delegate: AppRow {
                            required property var modelData
                            required property int index
                            icon: "warn"
                            tappable: false
                            last: index === win.needs.length - 1
                            title: modelData.title
                            sub: modelData.sub
                            value: modelData.tag
                        }
                    }
                }
            }
            ScrollRail {
                flick: needsFlick
                visible: needsPlate.height > 168
                anchors.right: parent.right
                anchors.top: parent.top; anchors.bottom: parent.bottom
            }
        }

        // ── THE FOUR BOARDS ──────────────────────────────────
        GridLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: 2
            columnSpacing: Theme.s4
            rowSpacing: Theme.s4

            Repeater {
                model: [
                    { key: "prot",  head: qsTr("PROTECTION") },
                    { key: "upd",   head: qsTr("UPDATES") },
                    { key: "snap",  head: qsTr("SNAPSHOTS") },
                    { key: "heal",  head: qsTr("HEALTH") }
                ]
                delegate: Item {
                    id: board
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 112
                    readonly property bool good: win.boardOk[board.index] === true

                    readonly property string reading: {
                        switch (board.modelData.key) {
                        case "prot": return win.hemeraUnavailable ? qsTr("unavailable")
                                    : (win.quarantineCount > 0
                                       ? qsTr("%1 held").arg(win.quarantineCount)
                                       : qsTr("Active"));
                        case "upd":  return win.countText(win.updateCount, win.updatesUnavailable);
                        case "snap":
                            if (win.backupProbed && !win.backupUnavailable && win.backupHadRun)
                                return win.backupLastOk ? qsTr("BACKED UP") : qsTr("LAST RUN FAILED");
                            if (win.snapshotsUnavailable)
                                return qsTr("unavailable");
                            return win.countText(win.snapshotCount, win.snapshotsUnavailable);
                        case "heal": return win.healthUnavailable ? qsTr("unavailable")
                                    : (win.healthFail > 0
                                       ? qsTr("%1 fail").arg(win.healthFail)
                                       : (win.healthWarn > 0
                                          ? qsTr("%1 warn").arg(win.healthWarn)
                                          : qsTr("ALL UP")));
                        }
                        return "";
                    }
                    readonly property string settingsKey: {
                        switch (board.modelData.key) {
                        case "prot": return "security";
                        case "upd":  return "updates";
                        case "snap": return "backup";
                        case "heal": return "health";
                        }
                        return "";
                    }
                    readonly property string detail: {
                        switch (board.modelData.key) {
                        case "prot": return win.hemeraUnavailable
                                    ? qsTr("nyxus-hemera is not installed")
                                    : qsTr("HEMERA is watching while you are awake");
                        case "upd":  return win.updatesUnavailable
                                    ? qsTr("No update checker on PATH")
                                    : qsTr("A snapshot is taken before anything is applied");
                        case "snap":
                            if (win.backupSummary !== "")
                                return win.backupSummary;
                            if (win.snapshotsUnavailable)
                                return qsTr("Snapshots could not be listed");
                            if (win.backupProbed && win.backupUnavailable)
                                return qsTr("No off-disk backup tool — snapper count only");
                            if (win.backupProbed && !win.backupHadRun)
                                return qsTr("No off-disk backup yet");
                            return qsTr("Taken before every update");
                        case "heal": return win.healthUnavailable
                                    ? qsTr("nyxus-doctor is not available")
                                    : qsTr("%1 warning(s), %2 failing")
                                      .arg(win.healthWarn).arg(win.healthFail);
                        }
                        return "";
                    }

                    SetEtch {
                        anchors.fill: parent
                        cut: Theme.instChamferTile
                        edge: FaceKit.instLineSoft
                        fill: FaceKit.instWash
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s4
                        spacing: Theme.s2
                        RowLayout {
                            Layout.fillWidth: true
                            Text {
                                renderType: Theme.textCrisp
                                text: board.modelData.head
                                color: FaceKit.instDim
                                font.family: FaceKit.fNum
                                font.pixelSize: Theme.instTLabel
                                font.weight: Font.DemiBold
                                font.letterSpacing: 0.16 * Theme.instTLabel
                            }
                            Item { Layout.fillWidth: true }
                            SetPill { visible: win.checked; text: board.good ? qsTr("OK") : qsTr("Look"); level: board.good ? 0 : 1 }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: board.reading
                            color: FaceKit.text
                            font.family: FaceKit.fTech
                            font.pixelSize: Theme.instTRead
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: board.detail
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.instTCap
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                        Item { Layout.fillHeight: true }

                        // TRK-1805 RESOLVED BY LINKING, NOT MOVING. The full
                        // pages carry the real controls -- apply, rollback,
                        // run a scan. Condition WATCHES and links; Settings
                        // CONFIGURES. One route to each control, not two copies.
                        SetButton {
                            small: true; ghost: true
                            text: qsTr("Open")
                            onClicked: {
                                Bus.conditionOpen = false;
                                Bus.openSettings(board.settingsKey);
                            }
                        }
                    }
                }
            }
        }
    }
}
