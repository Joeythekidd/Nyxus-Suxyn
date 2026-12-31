pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Updates.   MODULE 6.
//
// ── the no-terminal rule, which this page is the hardest case for ───────
// `audit.sh` items 14 and 15 ban an app from spawning a terminal, and this
// build has already been caught doing exactly that twice — `nyxus_updater.py`
// and `nyxus_store.py` both walked a list of emulators and ran pacman inside
// one (`WIP-255`). An update has output you must be able to read, which is why
// it is the control that tempts every desktop into opening a terminal.
//
// So the output comes **into this window**: `pacman` is run with its stdout and
// stderr streamed line by line into the log below, live, with the button
// disabled while it runs. No emulator, no `-e sh -c`, and stdin is closed so a
// backend that unexpectedly prompts fails fast rather than hanging behind a
// window that cannot answer it.
//
// The install and the undo do NOT belong to this page (audit B1): they are jobs
// of UpdateWatch, systemd user units that go on when the page or the whole shell
// goes away. The page shows the job there is, whoever started it, from its first line.
//
// ── the backend ─────────────────────────────────────────────────────────
//   `checkupdates`        what is waiting — reads a private sync DB, so it
//                         never touches the real one and never needs root
//   `nyxus-update --yes`  the install: snapshot, then pacman -Syu through the
//                         fixed-verb root helper nyxus-updater-helper (polkit
//                         com.nyxus.updater.upgrade, one password per run; M-13)
//   `fwupdmgr`            firmware
//   `snapper`             a snapshot taken BEFORE the update
//   Quickshell.reload()   the shell, live
//   `hyprctl reload`      the compositor's config, live
//
// **`checkupdates`, never `pacman -Sy`.** A bare `-Sy` leaves the system in a
// partially-synced state that is the documented way to break an Arch install.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Updates")
    blurb: qsTr("What is waiting, installing it, and reloading the desktop.")

    property var pending: []
    // feat/updates: nyxus-* packages from the signed [nyxus] channel are
    // shown in their own card with a changelog; the list above them is Arch.
    readonly property var archPending: page.pending.filter(function (e) { return String(e.name).indexOf("nyxus-") !== 0; })
    readonly property var _noNyx: ({ channel: false, nyxus: [], adopt: [], shell_mode: "" })
    property var nyx: page._noNyx
    // T-0239 · ONE STATE PER READING. "unread" and "reading" say so, "good" is the only state that may claim anything,
    // "failed" says it could not be read. Every row, tile, chip and button of a reading asks its state and nothing else.
    // `answered` comes exactly once per run: a tool that died has its code, one that could not be started has -1
    // (Quickshell sends no `exited` then, and the old handlers waited for one).
    component Reading: Process {
        id: rd
        property int _code: -1
        property string _out: ""
        property bool _again: false
        signal answered(int code, string text)
        // after a change: an answer from now on, not the one that may be under way from before it
        function fresh() { if (rd.running) rd._again = true; else rd.running = true; }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) { rd._code = -1; rd._out = ""; return; }
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            rd.answered(c, t);
        }
    }
    function parsed(text) { try { return JSON.parse(text); } catch (e) { return null; } }
    // every reader has a time limit: one that never ends is a reading that failed, and what it started ends with it
    function within(secs, argv) { return ["timeout", "-k", "2", String(secs)].concat(argv); }

    property string pkgState: "unread"         // the packages check (nyxus-update --check)
    property bool pkgNoTool: false             // it failed because nothing here can list updates
    property string nyxRead: "unread"          // nyxus-update --json
    // it takes "no checkupdates" for "nothing is waiting": then the desktop's own updates are not known either
    readonly property string nyxState: page.nyxRead === "good" && page.pkgNoTool && page.nyx.nyxus.length === 0 ? "failed" : page.nyxRead
    property string fwState: "unread"          // fwupdmgr
    // the two halves of one check: "half" = the packages are known, the Nyxus updates are not
    readonly property string checkState: page.pkgState === "failed" ? "failed"
        : page.pkgState !== "good" || page.nyxState === "unread" || page.nyxState === "reading" ? "reading"
        : page.nyxState === "failed" ? "half" : "good"
    readonly property string halfNote: qsTr("The Nyxus updates could not be read, so they are not counted here.")
    property string shellModeNote: ""
    property bool shellModeOk: false
    property string checkNote: ""
    property var firmware: []
    property string fwAt: ""
    property string checkedAt: ""
    property string autoNote: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    readonly property bool autoCheck: SettingsStore.boolValue("updates_autocheck", true)
    // TRK-3419: `updates_interval` deleted — nothing ever wrote it, nothing
    // in this file used it, and the "How often" row is deliberately the
    // honest hard-coded "6 hours" the timer actually runs at.
    // Q-036: it is read from the timers now (updates-io.py cadence), so the caption can never disagree with them.
    readonly property bool snapBefore: SettingsStore.boolValue("updates_snapshot", true)

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        UpdateWatch.lookForJobs();
        undoPreview.old = undoPreview.running;
        page.readAll();
        page.undoTell();
    }

    Component.onCompleted: {
        UpdateWatch.lookForJobs();
        page.upReplay();
        page.syncAutoCheckFile(page.autoCheck);
        page.readAll();
        page.undoTell();
    }
    // while the page is on screen it shows how a job came out itself; otherwise UpdateWatch says so in a toast
    Binding { target: UpdateWatch; property: "updatesOpen"; value: !!(page.Window.window && page.Window.window.visible) }

    // The background-check timer is gated by the file ~/.config/nyxus/update-check.disabled. The file follows the
    // SETTING whoever changed it: the switch, the page's first open, or Reset (which clears the key, so the
    // default "on" comes back and the file must go with it, audit m-4).
    property var _gateWritten: undefined
    onAutoCheckChanged: if (page._gateWritten !== page.autoCheck) page.writeAutoCheckFile(page.autoCheck)

    function syncAutoCheckFile(on) {
        SettingsStore.setValue("updates_autocheck", on);
        page.writeAutoCheckFile(on);
    }
    function writeAutoCheckFile(on) {
        page._gateWritten = !!on;
        autoGate.command = ["sh", "-c",
            'd="$HOME/.config/nyxus"; mkdir -p "$d"; '
          + 'if [ "$1" = "on" ]; then rm -f "$d/update-check.disabled"; '
          + 'else : > "$d/update-check.disabled"; fi',
            "sh", on ? "on" : "off"];
        autoGate.running = true;
    }

    Reading {
        id: autoGate
        onAnswered: function (code) {
            if (code !== 0) console.warn("[Updates] auto-check toggle exited code " + code);
            // said on the Background check row itself, not as a line above the page (batch 4)
            page.autoNote = code === 0 ? "" : qsTr("That choice could not be saved for the background check · try the switch again");
        }
    }

    // Each of these takes a run that begins now and lets go of what was read before it: nothing is offered from a list,
    // and nothing is undone from a record, that is being read again (VER-0561).
    function check() {
        page.pkgState = "reading"; page.pending = []; checker.fresh();
        page.nyxRead = "reading"; page.nyx = page._noNyx; nyxChecker.fresh();
        page.shellState = "reading"; shellModeProbe.fresh();
        page.readFirmware();   // T-0229: the firmware tile said Checking… while nothing was checking
    }
    function readFirmware() { page.fwState = "reading"; fw.fresh(); }
    function readNotes() { page.notesState = "reading"; page.notes = page._noNotes; notesProc.fresh(); }
    function readHistory() { page.histState = "reading"; page.history = []; historyProc.fresh(); }
    function readRecord() {
        page.luState = "reading"; page.lu = ({});
        page.cacheState = "reading"; page.cache = ({}); cacheProc.old = cacheProc.running;
        page.modeState = "reading"; modeProc.fresh();
        luProc.fresh();
    }
    // shown for the first time, and shown again: every reader of this page
    function readAll() {
        page.check();
        page.cadState = "reading"; cadProc.fresh();
        page.readNotes();
        page.readHistory();
        page.lookAgain();
        UpdateWatch.checkRestart();
    }
    // an install or an undo ended: what was read before it does not count any more
    function changed() { page.check(); page.readNotes(); page.readHistory(); page.readRecord(); }

    // `nyxus-update --json` adds what --check cannot: whether the [nyxus]
    // channel is on, each pending nyxus-* package's VERIFIED changelog (the
    // CLI checks the release signature before it returns a line), which
    // packages a first update will adopt, and which desktop copy runs.
    Reading {
        id: nyxChecker
        running: false
        command: page.within(180, ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'command -v nyxus-update >/dev/null 2>&1 && exec nyxus-update --json 2>/dev/null; '
          + 'echo "{}"'])
        onAnswered: function (code, text) {
            if (code !== 0) console.warn("[Updates] nyxus check exited code " + code);
            const d = page.parsed(text);
            // an answer without its fields (the "{}" of a computer without the tool) says nothing about the desktop
            const good = code === 0 && !!d && !d.error && typeof d.channel === "boolean" && Array.isArray(d.nyxus) && Array.isArray(d.adopt)
                         && d.nyxus.every(function (p) { return !!p && !!p.name; });
            page.nyx = good ? {
                channel: d.channel,
                nyxus: d.nyxus.map(function (p) { return { name: String(p.name), from: String(p.from || ""), to: String(p.to || ""), changes: Array.isArray(p.changes) ? p.changes : [] }; }),
                adopt: d.adopt,
                shell_mode: String(d.shell_mode || "")
            } : page._noNyx;
            page.nyxRead = good ? "good" : "failed";
        }
    }

    // "Use the updated desktop" runs `nyxus-shell-mode use-system`, which moves
    // ~/.config/quickshell aside so the packaged desktop (nyxus-shell, under
    // /usr/share/nyxus/quickshell) runs at the next login. That only means
    // something when BOTH the helper and that package exist, so the row asks
    // first and says plainly which one is missing instead of offering a button
    // that answers "command not found".
    property bool shellHelperHere: false
    property bool shellSystemHere: false
    property string shellState: "unread"
    readonly property string shellModeWhy: page.shellState === "failed" ? qsTr("Could not check whether this can be switched")
        : page.shellState !== "good" ? qsTr("Checking whether this can be switched…")
        : (!page.shellHelperHere ? qsTr("Not available · the switching tool is not installed")
           : (!page.shellSystemHere ? qsTr("Not available · the updated desktop is not installed, so there is nothing to switch to")
              : ""))
    Reading {
        id: shellModeProbe
        running: false
        command: page.within(15, ["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
            + 'command -v nyxus-shell-mode >/dev/null 2>&1 || { echo helper=0; exit 0; }; echo helper=1; '
            + 'nyxus-shell-mode status --json 2>/dev/null'])
        onAnswered: function (code, text) {
            const gone = text.trim() === "helper=0";
            const d = text.indexOf("helper=1") === 0 ? page.parsed(text.slice(8)) : null;
            const good = code === 0 && (gone || (!!d && typeof d.system_installed === "boolean"));
            page.shellHelperHere = good && !gone;
            page.shellSystemHere = good && !gone && d.system_installed;
            page.shellState = good ? "good" : "failed";
        }
    }

    Reading {
        id: shellModeProc
        running: false
        command: ["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; exec nyxus-shell-mode use-system 2>&1']
        onAnswered: function (code, text) {
            page.shellModeOk = code === 0;
            page.shellModeNote = text.trim() !== "" ? text.trim()
                : code === 0 ? qsTr("Switch at next sign-in · your copy is kept") : qsTr("The switch did not finish (exit %1)").arg(code);
            page.check();
        }
    }

    Reading {
        id: checker
        running: false
        // ONE updater (TRK-1282): `nyxus-update --check` prints checkupdates
        // lines ("name old -> new") and exits 10 when something is waiting, 2
        // when checkupdates is missing. The in-line fallback survives for a
        // checkout where the CLI is not on PATH.
        command: page.within(180, ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
          + 'if command -v nyxus-update >/dev/null 2>&1; then '
          + '  o=$(nyxus-update --check 2>/dev/null); ec=$?; '
          + '  [ -n "$o" ] && printf "%s\\n" "$o"; '
          // 0 = nothing, 10 = these lines, 1 = could not refresh (T-0229). Anything else, or a 10 without
          // a line, is a checker that did not finish its work: never "nothing is waiting"
          + '  case "$ec" in 0) ;; 10) [ -n "$o" ] || echo "__NOCHECK__";; 1) echo "__NOREACH__";; *) echo "__NOCHECK__";; esac; '
          + '  exit 0; '
          + 'elif command -v checkupdates >/dev/null 2>&1; then '
          + '  checkupdates 2>/dev/null; ec=$?; '
          + '  case "$ec" in 0|2) ;; 1) echo "__NOREACH__";; *) echo "__NOCHECK__";; esac; '
          + '  exit 0; '
          + 'else echo "__NOCHECK__"; fi'])

        onAnswered: function (code, text) {
            if (code !== 0) console.warn("[Updates] update check exited code " + code);
            const lines = text.split("\n").map(function (l) { return l.trim(); }).filter(function (l) { return l !== ""; });
            const out = [];
            for (const l of lines) {
                const m = /^(\S+)\s+(\S+)\s+->\s+(\S+)$/.exec(l);
                // any other line is the checker talking (a warning, a notice), not a package (VER-0548)
                if (m) out.push({ name: m[1], from: m[2], to: m[3] });
            }
            const reach = lines.indexOf("__NOREACH__") >= 0, none = lines.indexOf("__NOCHECK__") >= 0;
            // lines came and none of them is a package: that is no list either (VER-0554)
            if (code !== 0 || reach || none || (lines.length > 0 && out.length === 0)) {
                page.checkNote = reach ? qsTr("The update servers could not be reached. "
                                              + "Nothing has been checked or changed.")
                                       : qsTr("Update information is not available right now. "
                                              + "Nothing has been checked or changed.");
                page.pkgNoTool = none && !reach;
                page.pending = [];
                page.pkgState = "failed";       // no count is published, and "Checked at" stays that of the last good check
                return;
            }
            page.checkNote = "";
            page.pkgNoTool = false;
            page.pending = out;
            page.checkedAt = Qt.formatDateTime(new Date(), Prefs.timeFmt);
            page.pkgState = "good";
            UpdateWatch.publish(out.length);
        }
    }

    readonly property var updateJob: UpdateWatch.updateJob
    readonly property var undoJob: UpdateWatch.rollbackJob
    readonly property bool updating: page.updateJob.busy
    // settings-hub-1211: what the installer is doing, read from its own lines ("(12/45) upgrading glibc..."); a figure
    // is shown only while the installer counts, never guessed
    property int upStage: -1
    property real upPct: -1
    property string upWhat: ""
    property string upLine: ""
    onUpdatingChanged: if (page.updating) { page.upStage = -1; page.upPct = -1; page.upWhat = ""; page.upLine = ""; }
    // opened while it is already installing: read what it has said so far
    function upReplay() {
        if (!page.updating) return;
        for (let i = 0; i < page.updateJob.lines.count; i++) page.upRead(page.updateJob.lines.get(i).line);
    }
    Connections {
        target: page.updateJob
        function onLine(text) { page.upRead(text); }
        function onFinished() { page.changed(); }
    }
    function upRead(l) {
        var t = String(l).replace(/\x1b\[[0-9;]*m/g, "").trim(); if (t === "") return;
        page.upLine = t;
        if (/snapshot/i.test(t) && page.upStage < 1) page.upStage = 0;
        if (/^:: Retrieving|downloading\.\.\.|^:: Synchroni/i.test(t)) { page.upStage = 1; page.upPct = -1; page.upWhat = ""; }
        if (/post-transaction|self-check|^:: Running/i.test(t)) { page.upStage = 3; page.upPct = -1; page.upWhat = ""; }
        var m = /^\((\d+)\/(\d+)\)\s*(upgrading|installing|reinstalling|downgrading|removing)\s+([^\s.]+)/.exec(t);
        if (m) { page.upStage = 2; page.upPct = 100 * Number(m[1]) / Math.max(1, Number(m[2])); page.upWhat = qsTr("%1 · %2 of %3").arg(m[4]).arg(m[1]).arg(m[2]); }
    }

    function runUpdate() {
        // ONE updater (TRK-1282): snapshot → pacman -Syu (nyxus-updater-helper) → self-check
        // all live in nyxus-update; this page streams its output. The inline
        // sequence below is the fallback for a checkout without the CLI.
        page.updateJob.start(["sh", "-c", `
            snap="$1"
            echo "$2"
            PATH="/usr/local/sbin:/usr/local/bin:/usr/bin"   # S-1: root-owned dirs only; this runs the updater that asks for root
            if command -v nyxus-update >/dev/null 2>&1; then
              if [ "$snap" = "0" ]; then
                exec nyxus-update --yes --no-snapshot 2>&1
              fi
              exec nyxus-update --yes 2>&1
            fi
            if [ "$snap" != "0" ] && command -v snapper >/dev/null 2>&1; then
              echo "Snapshot: taking one before the update…"
              snapper -c root create -d "before update (NYXUS Settings)" 2>&1 \\
                || echo "Snapshot: not taken (snapper is installed but no root config)"
            elif [ "$snap" = "0" ]; then
              echo "Snapshot: skipped (Settings ▸ Snapshot first is off)"
            else
              echo "Snapshot: snapper is not installed — updating without one"
            fi
            echo "Updating packages…"
            # M-13: root only ever runs the fixed-verb helper, never a bare pacman
            if [ -x /usr/bin/pkexec ] && [ -x /usr/local/libexec/nyxus-updater-helper ]; then
              /usr/bin/pkexec /usr/local/libexec/nyxus-updater-helper upgrade --noconfirm 2>&1
            elif [ -x /usr/bin/pkexec ]; then
              echo "The system update helper is not installed, so the update cannot ask for the administrator password safely. Nothing was changed." >&2
              exit 1
            else
              echo "pkexec is not available, so this cannot be elevated." >&2
              exit 1
            fi
        `, "sh", page.snapBefore ? "1" : "0", page.snapBefore ? qsTr("Taking a snapshot first, then updating.")
                                                             : qsTr("Updating without an extra snapshot.")],
            { from: "updates", title: qsTr("Installing updates") });
    }

    Reading {
        id: fw
        running: false
        command: page.within(120, ["sh", "-c",
            'command -v fwupdmgr >/dev/null 2>&1 || exit 0; '
          + 'fwupdmgr get-updates --json 2>/dev/null || true'])
        onAnswered: function (code, text) {
            if (code !== 0) console.warn("[Updates] firmware check exited code " + code);
            // T-0122: only a device that has a release to install counts. An unreachable daemon prints
            // {"Error": {...}}, and an answer without a list of devices is no offer either (VER-0548).
            const d = page.parsed(text);
            const good = code === 0 && !!d && d.Error === undefined && Array.isArray(d.Devices);
            page.firmware = !good ? [] : d.Devices.filter(function (v) { return !!v && !!v.Releases && v.Releases.length > 0; })
                .map(function (v) { return [v.Name, v.Releases[0].Version].filter(Boolean).join(" "); });
            page.fwAt = good ? Qt.formatDateTime(new Date(), Prefs.timeFmt) : "";
            page.fwState = good ? "good" : "failed";
        }
    }

    // ── Q-036: what this machine really does, and what the last update changed ───────────────
    // updates-io.py is read-only: `cadence` reads the two timers, `notes` the pacman record.
    readonly property var _noCad: ({ ok: false, install_enabled: false, install: "", check_enabled: false, check: "" })
    property var cad: page._noCad
    property string cadState: "unread"
    readonly property var _noNotes: ({ found: false, groups: [] })
    property var notes: page._noNotes
    property string notesState: "unread"
    readonly property string checkEvery: page.cad.check_enabled && page.cad.check !== "" ? page.cad.check : ""
    // "Looks for updates every 6 hours · installs daily around 05:00 (snapshot first)"
    readonly property string cadenceLine: {
        if (page.cadState === "failed") return qsTr("Could not read the update schedule");
        if (page.cadState !== "good") return qsTr("Reading the update schedule");
        var chk = !page.autoCheck || !page.cad.check_enabled ? qsTr("Background looking is off")
                : page.checkEvery !== "" ? qsTr("Looks for updates %1").arg(page.checkEvery) : qsTr("Looks for updates in the background");
        var ins = page.cad.install_enabled ? qsTr("installs %1, snapshot first").arg(page.cad.install !== "" ? page.cad.install : qsTr("on a schedule"))
                                           : qsTr("installing is never automatic");
        return chk + " · " + ins;
    }
    // the notes as ONE flat list of rows (a group header, then up to 8 of its packages, then "N more"):
    // a SetCard lays out only SetRow children, so no nested containers
    readonly property var noteRows: {
        var out = [], g = page.notes.groups || [];
        for (var i = 0; i < g.length; ++i) {
            var k = g[i].key;
            out.push({ icon: k === "drivers" ? "chip" : (k === "apps" ? "box" : "refresh"), title: g[i].title, chip: String(g[i].count),
                       sub: k === "system" ? qsTr("The desktop and the parts it runs on")
                            : (k === "drivers" ? qsTr("Graphics, firmware and hardware support") : qsTr("Programs you use")) });
            for (var j = 0; j < g[i].items.length && j < 8; ++j) {
                var it = g[i].items[j];
                out.push({ icon: "dl", title: it.name, chip: "",
                           sub: (it.from !== "" ? it.from + " → " : "") + it.to + (it.plain !== "" ? " · " + it.plain : "") });
            }
            if (g[i].items.length > 8)
                out.push({ icon: "list", title: qsTr("%1 more").arg(g[i].items.length - 8), chip: "",
                           sub: qsTr("Copy the whole list from Update history below") });
        }
        return out;
    }
    function reasonLine(r) {
        if (!r.running || !r.installed) return "";      // half a pair of versions says nothing
        if (r.kind === "kernel") return qsTr("Kernel %1 is running, %2 is installed").arg(r.running).arg(r.installed);
        if (r.kind === "nvidia") return qsTr("NVIDIA driver %1 is loaded, %2 is installed").arg(r.running).arg(r.installed);
        return qsTr("%1 was updated after this start (%2 → %3)").arg(r.package).arg(r.running).arg(r.installed);
    }
    Reading {
        id: cadProc
        running: false
        command: page.within(30, ["python3", Quickshell.shellPath("updates-io.py"), "cadence"])
        onAnswered: function (code, text) {
            if (code !== 0) console.warn("[Updates] cadence read exited code " + code);
            const d = page.parsed(text);
            const good = code === 0 && !!d && d.ok === true && typeof d.install_enabled === "boolean" && typeof d.check_enabled === "boolean";
            page.cad = good ? { ok: true, install_enabled: d.install_enabled, install: String(d.install || ""),
                                check_enabled: d.check_enabled, check: String(d.check || "") } : page._noCad;
            page.cadState = good ? "good" : "failed";
        }
    }
    Reading {
        id: notesProc
        running: false
        command: page.within(30, ["python3", Quickshell.shellPath("updates-io.py"), "notes"])
        onAnswered: function (code, text) {
            if (code !== 0) console.warn("[Updates] notes read exited code " + code);
            const j = page.parsed(text);
            const good = code === 0 && !!j && j.ok === true
                         && (j.found === false || (j.found === true && !isNaN(new Date(j.when).getTime()) && Array.isArray(j.groups)
                                                   && j.groups.every(function (g) { return !!g && Array.isArray(g.items); })));
            page.notes = good && j.found ? j : page._noNotes;
            page.notesState = good ? "good" : "failed";
        }
    }

    // ONE count of what is waiting (batch 4): the summary chip said "Up to date" while the Nyxus row
    // below it said "5 Nyxus update(s) waiting", because the chip left out the packages a first
    // Nyxus update adopts. Every line on the page now reads these three numbers.
    readonly property int nyxPending: page.nyxState === "good" ? page.nyx.nyxus.length + page.nyx.adopt.length : 0
    readonly property int _pendingTotal: page.archPending.length + page.nyxPending
    // never from a list that is being read again: both halves are in, or one of them has said that it failed
    readonly property bool canInstall: page.checkState !== "reading" && (page.pending.length > 0 || page.nyx.adopt.length > 0)

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property bool wait: page.checkState === "reading"
            readonly property bool bad: page.checkState === "failed"
            readonly property bool half: page.checkState === "half"
            readonly property bool none: page._pendingTotal === 0
            // the drawing claims too: its tick is for all of it checked, and while it looks there is none
            art: wait && !page.updating ? "find" : "update"; artState: ({ n: wait ? 0 : page._pendingTotal, on: !bad && !(half && none), v: page.updating && page.upPct >= 0 ? page.upPct / 100 : page.checkState === "good" && none ? 1 : 0.28 })
            title: page.updating ? qsTr("Installing updates") : wait ? qsTr("Checking for updates") : bad ? qsTr("Could not check") : half && none ? qsTr("Not everything could be checked") : none ? qsTr("Everything is up to date") : page.plural(page._pendingTotal, qsTr("1 update is waiting"), qsTr("%1 updates are waiting"))
            status: page.updating ? qsTr("Installing") : wait ? qsTr("Checking") : bad ? qsTr("Not checked") : UpdateWatch.restartNeeded ? qsTr("Restart to finish") : half && none ? qsTr("Partly checked") : none ? qsTr("Up to date") : qsTr("Ready")
            statusTone: page.updating || wait ? "dim" : bad || half && none || UpdateWatch.restartNeeded ? "hot" : "ok"
            sub: page.updating ? qsTr("Keep the computer on. You can close Settings: the update goes on without it.") : wait ? qsTr("Looking at what is waiting. Nothing is changed.") : bad ? qsTr("Nothing has been checked or changed") : qsTr("Checked at %1 · %2").arg(page.checkedAt).arg(page.cadenceLine)
            problem: page.updating ? "" : bad ? page.checkNote : half ? page.halfNote : ""
            busy: page.updating; pct: page.upPct; busyTitle: page.upStage >= 0 ? [qsTr("Taking a snapshot"), qsTr("Downloading"), qsTr("Installing"), qsTr("Finishing")][page.upStage] : qsTr("Starting"); busySub: page.upWhat
            steps: [qsTr("Snapshot"), qsTr("Download"), qsTr("Install"), qsTr("Finish")]; stepAt: Math.max(0, page.upStage); foot: page.upLine
            reads: [
                { label: qsTr("System"), value: page.pkgState === "good" ? String(page.archPending.length) : "", note: page.pkgState === "failed" ? qsTr("not checked") : page.pkgState !== "good" ? qsTr("Checking…") : page.archPending.length === 0 ? qsTr("packages, all current") : page.archPending.slice(0, 2).map(function (e) { return e.name; }).join(", ") },
                { label: qsTr("Nyxus"), value: page.nyxState === "good" && page.nyx.channel ? String(page.nyxPending) : "", note: page.nyxState === "failed" ? qsTr("could not be read") : page.nyxState !== "good" ? qsTr("Checking…") : !page.nyx.channel ? qsTr("no update source yet") : page.nyxPending === 0 ? qsTr("the desktop is current") : qsTr("for the desktop itself") },
                { label: qsTr("Firmware"), value: page.fwState === "good" ? String(page.firmware.length) : "", note: page.fwState === "failed" ? qsTr("could not be read") : page.fwState !== "good" ? qsTr("Checking…") : page.firmware.length === 0 ? qsTr("nothing offered") : qsTr("offered by the maker") },
                { label: qsTr("Way back"), value: page.snapBefore ? qsTr("Ready") : qsTr("Off"), hot: !page.snapBefore, note: page.snapBefore ? qsTr("a snapshot comes first") : qsTr("no extra snapshot") } ]
            SetButton { visible: page.canInstall && !page.updating && !page.txBusy; primary: true; danger: true; text: qsTr("Install all"); icon: "dl"; confirmText: page.snapBefore ? qsTr("Install now · snapshot first") : qsTr("Install now · no extra snapshot"); onClicked: page.runUpdate() }
            SetButton { visible: !page.updating; text: qsTr("Check now"); icon: "refresh"; busy: checker.running || nyxChecker.running; busyText: qsTr("Checking…"); doneText: page.checkState === "good" ? qsTr("Done") : qsTr("Check now"); onClicked: page.check() }
            SetButton { text: qsTr("Restore points"); icon: "history"; onClicked: Bus.openSettings("recovery") }
        }
    }

    // ══ RUNNING ON ITS OWN (audit B1) — a job is going, or one did not get to its end ══
    SetCard {
        id: jobsCard
        readonly property var shown: [page.updateJob, page.undoJob].filter(function (j) { return j.busy || j.phase === "lost" || j.phase === "refused" || j.seen && j.phase === "ended" && j.code !== 0; })
        visible: jobsCard.shown.length > 0
        heading: UpdateWatch.activeJobs.length > 0 ? qsTr("Running in the background") : qsTr("Did not finish")
        tone: page.tone
        note: UpdateWatch.activeJobs.length > 0
              ? qsTr("This does not need Settings. Close it or open another page: the work goes on, and this page shows it again when you come back. Do not turn the computer off or log out until it is done.")
              : ""

        Repeater {
            model: jobsCard.shown
            delegate: SetRow {
                id: jobRow
                required property var modelData
                readonly property bool isUpdate: jobRow.modelData.kind === "update"
                icon: jobRow.modelData.busy ? "clock" : "warn"
                title: jobRow.modelData.busy ? String(jobRow.modelData.meta.title || (jobRow.isUpdate ? qsTr("Installing updates") : qsTr("Undoing the update")))
                     : jobRow.isUpdate ? qsTr("The update did not finish") : qsTr("The undo did not finish")
                sub: jobRow.modelData.busy
                     ? [qsTr("Goes on if you close Settings"),
                        qsTr("do not turn off or log out"),
                        jobRow.modelData.startedAt > 0 ? qsTr("started at %1").arg(Qt.formatDateTime(new Date(jobRow.modelData.startedAt * 1000), Prefs.timeFmt)) : ""].filter(function (x) { return x !== ""; }).join(" · ")
                     : jobRow.modelData.phase === "refused" ? jobRow.modelData.problem
                     : jobRow.modelData.phase === "lost" ? (jobRow.isUpdate ? qsTr("It was stopped part way, by a power cut or a restart · check for updates and install them again")
                                                                            : qsTr("It was stopped part way, by a power cut or a restart · Check first, below, shows where things stand"))
                     : jobRow.isUpdate ? qsTr("What went wrong is in the output below")
                     : jobRow.modelData.meta.from === "updates" ? qsTr("What went wrong is shown under Undo the last update")
                     : qsTr("What went wrong is shown in Settings > Backup")
                chip: jobRow.modelData.busy ? qsTr("Running") : qsTr("Not finished")
                chipTone: "warn"

                Row {
                    SetButton {
                        visible: !jobRow.modelData.busy
                        text: qsTr("Dismiss")
                        ghost: true
                        tone: page.tone
                        onClicked: jobRow.modelData.forget()
                    }
                }
            }
        }
    }

    // ══ RESTART TO FINISH UPDATING (Q-036) — only while something updated is still the old one in memory ══
    SetCard {
        visible: UpdateWatch.restartNeeded || UpdateWatch.tonightAt > 0
        heading: qsTr("Restart to finish updating")
        tone: page.tone
        note: qsTr("Until you restart, programs started from now on may not work with what was updated. ")
              + qsTr("A restart asks every open app to save and close first. Restart now asks you to confirm; Tonight restarts at 03:00 by itself, and is skipped if an app holds back.")

        SetRow {
            icon: "refresh"
            implicitHeight: Theme.gramRowHero
            title: UpdateWatch.restartNeeded ? qsTr("Restart to finish updating") : qsTr("Restart planned")
            sub: UpdateWatch.tonightAt > 0
                 ? qsTr("Planned for tonight at %1 · cancel it any time").arg(Qt.formatDateTime(new Date(UpdateWatch.tonightAt * 1000), Prefs.timeFmt))
                 : (UpdateWatch.restartWhat !== "" ? UpdateWatch.restartWhat.charAt(0).toUpperCase() + UpdateWatch.restartWhat.slice(1) : "")
            chip: UpdateWatch.tonightAt > 0 ? qsTr("Tonight") : UpdateWatch.restartShellOnly ? qsTr("Shell restart") : qsTr("Restart needed")
            chipTone: "warn"
        }

        Repeater {
            model: UpdateWatch.restartReasons
            delegate: SetRow {
                required property var modelData
                icon: "refresh"
                title: modelData.what.charAt(0).toUpperCase() + modelData.what.slice(1)
                sub: page.reasonLine(modelData)
            }
        }

        SetRow {
            icon: "power"
            title: UpdateWatch.updateBusy ? qsTr("Updating first") : qsTr("When to restart")
            sub: UpdateWatch.updateBusy ? UpdateWatch.updateNote
                 : qsTr("Now, tonight at 03:00 or later")

            Row {
                spacing: Theme.s4
                SetButton {
                    visible: !UpdateWatch.updateBusy
                    text: qsTr("Restart now")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Restart now · asks apps to close")
                    onClicked: UpdateWatch.restartNow()
                }
                SetButton {
                    visible: !UpdateWatch.updateBusy && UpdateWatch.tonightAt <= 0
                    text: qsTr("Tonight")
                    tone: page.tone
                    onClicked: UpdateWatch.restartTonight()
                }
                SetButton {
                    visible: !UpdateWatch.updateBusy && UpdateWatch.tonightAt > 0
                    text: qsTr("Cancel tonight")
                    tone: page.tone
                    onClicked: UpdateWatch.cancelTonight()
                }
                SetButton {
                    visible: !UpdateWatch.updateBusy && UpdateWatch.tonightAt <= 0
                    text: qsTr("Remind me later")
                    tone: page.tone
                    onClicked: UpdateWatch.remindLater()
                }
            }
        }
    }

    // ══ UPDATES ════════════════════════════════════════════════════════
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Updates")
            tone: page.tone
            note: page.checkState === "failed" ? page.checkNote : page.checkState === "half" ? page.halfNote
                  : qsTr("Checking changes nothing on your computer. A snapshot is taken automatically before anything is installed.")

            SetRow {
                disc: "system-software-update"
                icon: "refresh"
                implicitHeight: Theme.gramRowHero
                title: page.updating ? qsTr("Installing updates")
                     : page.checkState === "reading" ? qsTr("Checking for updates")
                     : page.checkState === "failed" ? qsTr("Updates could not be checked")
                     : page._pendingTotal > 0 ? page.plural(page._pendingTotal, qsTr("1 update is waiting"), qsTr("%1 updates are waiting"))
                     : page.checkState === "half" ? qsTr("Not everything could be checked") : qsTr("Everything is up to date")
                sub: page.updating ? qsTr("You can close Settings: the update goes on without it · its output is shown below")
                     : page.checkState === "reading" ? qsTr("Looking at what is waiting · nothing is changed")
                     : page.checkState === "failed" ? qsTr("Nothing has been checked or changed")
                     : page.checkState === "half" ? qsTr("Checked at %1 · %2").arg(page.checkedAt).arg(page.plural(page.archPending.length, qsTr("1 system package"), qsTr("%1 system packages")))
                     : qsTr("%1 · %2 · checked at %3")
                           .arg(page.plural(page.archPending.length, qsTr("1 system package"), qsTr("%1 system packages")))
                           .arg(page.plural(page.nyxPending, qsTr("1 Nyxus update"), qsTr("%1 Nyxus updates")))
                           .arg(page.checkedAt)
                chip: page.updating ? qsTr("Installing")
                    : page.checkState === "reading" ? qsTr("Checking")
                    : page.checkState === "failed" ? qsTr("Not checked")
                    : page._pendingTotal > 0 ? qsTr("%1 waiting").arg(page._pendingTotal)
                    : page.checkState === "half" ? qsTr("Partly checked") : qsTr("Up to date")
                chipTone: page.updating || page.checkState === "reading" ? "dim" : page.checkState === "good" && page._pendingTotal === 0 ? "ok" : "warn"
            }

            SetRow {
                icon: "search"
                title: qsTr("Check for updates")
                sub: page.autoCheck && page.cadState !== "good" ? page.cadenceLine
                   : page.autoCheck && page.cad.check_enabled ? (page.checkEvery !== "" ? qsTr("Also checked in the background %1").arg(page.checkEvery)
                                                                                       : qsTr("Also checked in the background"))
                                    : qsTr("Background checking is off · check here when you want")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        visible: !page.updating
                        text: qsTr("Check now")
                        tone: page.tone
                        busy: checker.running || nyxChecker.running
                        busyText: qsTr("Checking…")
                        doneText: page.checkState === "good" ? qsTr("Done") : qsTr("Check now")
                        onClicked: page.check()
                    }
                }
            }

            // Shown only when there is something to install (it was a red button with nothing behind it)
            SetRow {
                visible: (page.canInstall || page.updating) && !page.txBusy
                icon: "dl"
                title: qsTr("Install updates")
                sub: page.snapBefore ? qsTr("Takes a snapshot first, then installs everything listed below · asks for your password")
                                     : qsTr("Installs everything listed below · Snapshot first is off · asks for your password")

                SetButton {
                    text: qsTr("Install")
                    tone: page.tone
                    danger: true
                    confirmText: page.snapBefore ? qsTr("Install now · snapshot first") : qsTr("Install now · no extra snapshot")
                    busy: page.updating
                    busyText: qsTr("Installing…")
                    doneText: page.updateJob.ok ? qsTr("Done") : qsTr("Install")
                    onClicked: page.runUpdate()
                }
            }
        } }

    SetCard {
        heading: qsTr("System packages")
        tone: page.tone
        summary: page.pkgState === "good" && page.archPending.length > 0 ? String(page.archPending.length) : ""

        SetRow {
            icon: "box"
            title: qsTr("System packages")
            sub: page.pkgState === "failed" ? qsTr("The last check did not finish, so nothing is known")
                 : page.pkgState !== "good" ? qsTr("Checking for updates")
                 : (page.archPending.length === 0 ? qsTr("Everything is up to date")
                    : page.plural(page.archPending.length, qsTr("1 package can be updated"),
                                  qsTr("%1 packages can be updated")))
            visible: page.archPending.length === 0
        }

        Repeater {
            model: page.archPending.slice(0, 40)
            delegate: SetRow {
                required property var modelData
                icon: "box"
                title: modelData.name
                sub: modelData.to !== "" ? modelData.from + " → " + modelData.to : ""
            }
        }

        SetRow {
            visible: page.archPending.length > 40
            icon: "list"
            title: page.plural(page.archPending.length - 40, qsTr("1 more package"), qsTr("%1 more packages"))
            sub: qsTr("The full list is in the installer's output once the update runs")
        }
    }

    // ══ Nyxus updates — the desktop, apps and tools themselves ══════════
    // Same button, same transaction: `Install updates` runs one
    // `pacman -Syu` that covers Arch and [nyxus] together, wrapped in the
    // snapshot pair (and snap-pac's), so the way back is the same too.
    SetCard {
        heading: qsTr("Nyxus updates")
        tone: page.tone
        note: page.nyxState !== "good" ? qsTr("The desktop, apps and tools, signed by Nyxus.")
              : !page.nyx.channel
              ? qsTr("This system has no Nyxus update source yet. The desktop, apps and tools update with the next Nyxus release.")
              : qsTr("The desktop, apps and tools, signed by Nyxus. Installed with Install updates above, in the same protected update.")

        SetRow {
            icon: "dl"
            title: qsTr("Nyxus packages")
            sub: page.nyxState === "failed" ? qsTr("The Nyxus updates could not be read, so nothing is known about them")
                 : page.nyxState !== "good" ? qsTr("Checking for Nyxus updates")
                 : (!page.nyx.channel ? qsTr("No update source set up")
                    : (page.nyxPending === 0
                       ? qsTr("Nyxus is up to date")
                       : page.plural(page.nyxPending, qsTr("1 Nyxus update is waiting · installed with Install updates"),
                                     qsTr("%1 Nyxus updates are waiting · installed with Install updates"))))
        }

        // one sentence on the row; the names are in its hover text (they were cut off mid-name)
        SetRow {
            visible: page.nyx.adopt.length > 0
            icon: "dl"
            title: qsTr("First Nyxus update")
            sub: page.plural(page.nyx.adopt.length,
                             qsTr("Takes over 1 part this install came with, so it updates from now on."),
                             qsTr("Takes over %1 parts this install came with, so they update from now on."))
                 + " " + page.nyx.adopt.join(", ")
        }

        // each package is ONE row; its verified changelog is the rest of its caption (hover / Copy),
        // where it used to be loose text under the row
        Repeater {
            model: page.nyx.nyxus
            delegate: SetRow {
                required property var modelData
                icon: "dl"
                title: modelData.name
                sub: (modelData.from !== "" && modelData.to !== "" ? modelData.from + " → " + modelData.to + ". " : "")
                     + ((modelData.changes && modelData.changes.length > 0)
                        ? modelData.changes.slice(0, 8).map(function (c) { return c.replace(/^[0-9a-f]{7,} [0-9-]{10} /, ""); }).join(". ")
                          + (modelData.changes.length > 8 ? ". " + qsTr("And %1 more").arg(modelData.changes.length - 8) : "")
                        : qsTr("No verified changelog for this version"))
            }
        }

        SetRow {
            visible: page.nyx.shell_mode === "own"
            icon: "win"
            title: qsTr("Your desktop copy")
            sub: page.shellModeNote !== "" ? page.shellModeNote
                 : (page.shellModeWhy !== "" ? page.shellModeWhy
                    : qsTr("This account runs its own copy of the desktop, which Nyxus updates do not change. Switching keeps your copy under a new name."))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.shellModeWhy === "" && !(page.shellModeOk && page.shellModeNote !== "")
                    text: qsTr("Use the updated desktop")
                    tone: page.tone
                    // it moves this account's own desktop copy aside at the next sign-in: it asks twice
                    danger: true
                    confirmText: qsTr("Switch at next sign-in · your copy is kept")
                    busy: shellModeProc.running
                    doneText: page.shellModeOk ? qsTr("Done") : qsTr("Use the updated desktop")
                    onClicked: { page.shellModeNote = ""; page.shellModeOk = false; shellModeProc.running = true; }
                }
            }
        }

        // Q-036 / upd-channel: which Nyxus releases this computer follows. Nothing reads this key yet and no
        // update source is hosted (audit m-4), so the control is shown but switched off, with the reason,
        // instead of a switch that does nothing. It comes alive with the update service.
        SetRow {
            icon: "dl"
            // T-0122: hidden (grammar 9c) until there is a second source: nothing reads update_channel, so the choice, greyed
            // or not, chose nothing. The key stays, and stays in the Reset list below.
            available: false
            title: qsTr("Update channel")
            sub: SettingsStore.stringValue("update_channel", "stable") === "testing"
                 ? qsTr("No testing source yet · your Testing pick applies once there is one")
                 : qsTr("No update source is hosted yet · every computer gets Stable")

            SetChoice {
                tone: page.tone
                key: "update_channel"
                defaultValue: "stable"
                enabled: false
                options: [{ value: "stable", label: qsTr("Stable") }, { value: "testing", label: qsTr("Testing") }]
            }
        }
    }

    // ══ TRK-4300 · UPDATE HISTORY + UNDO THE LAST CHANGE ══════════════════
    //
    // History is /var/log/pacman.log (world-readable), grouped by pacman's
    // own "transaction started … completed" markers, newest first. It is a
    // record of what already happened, so it changes nothing and needs no
    // password. settings-io.py `pacman-history` does the parsing.
    //
    // Undo is `nyxus-undo`, the build's ONE undochange engine (read its
    // header before touching this): `check` is unprivileged; `preview` and
    // `apply` need root because snapper will not even LIST snapshots for this
    // account (ALLOW_USERS is empty — an unprivileged preview answers "no
    // pair", which is the wrong sentence). So the flow is:
    //
    //   1. "Check what it would undo"   pkexec nyxus-undo preview --json
    //   2. the plan is shown: what the change was, packages, files
    //   3. "Undo this change"           danger button, second click arms
    //      → pkexec nyxus-undo apply --pair PRE..POST --confirm --json
    //
    // apply is pinned to the PRE..POST the person was shown, so a package
    // change that lands between preview and click cannot swap what gets
    // undone. nyxus-undo rebuilds and re-guards the plan itself, takes a
    // safety snapshot first, and refuses kernel undos it cannot finish.
    //
    // Timeouts, from the tool's own numbers: preview runs `snapper status`
    // with a 120 s limit, so it gets 180 s (120 + a minute for the password);
    // apply documents 180 s snapshot + 1800 s undochange + 1800 s mkinitcpio,
    // so it gets 3900 s. Killing an undo half-way is worse than waiting.
    // 124/137 = timed out, 126/127 = the password prompt was cancelled or
    // refused; nyxus-undo's own 10–21 come back with a sentence in --json.
    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    property var history: []
    property string histState: "unread"
    property string historyNote: ""
    property bool historyAll: false
    property int historyOpen: -1

    function stamp(raw) {
        // "2026-11-19T05:22:24-0500" → a Date (JS wants the colon in the zone)
        var s = String(raw).replace(/([+-]\d\d)(\d\d)$/, "$1:$2");
        var d = new Date(s);
        return isNaN(d.getTime()) ? String(raw) : Qt.formatDateTime(d, ("ddd d MMM yyyy, " + Prefs.timeFmt));
    }

    function txSummary(t) {
        var parts = [];
        if (t.upgraded.length) parts.push(qsTr("%1 updated").arg(t.upgraded.length));
        if (t.installed.length) parts.push(qsTr("%1 installed").arg(t.installed.length));
        if (t.removed.length) parts.push(qsTr("%1 removed").arg(t.removed.length));
        if (t.downgraded.length) parts.push(qsTr("%1 downgraded").arg(t.downgraded.length));
        if (t.reinstalled.length) parts.push(qsTr("%1 reinstalled").arg(t.reinstalled.length));
        var names = [];
        var all = t.upgraded.concat(t.installed, t.removed, t.downgraded, t.reinstalled);
        for (var i = 0; i < Math.min(4, all.length); ++i)
            names.push(all[i].name);
        var tail = all.length > 4 ? qsTr(", +%1 more").arg(all.length - 4) : "";
        var bad = t.status !== "completed" ? qsTr(" · did not finish") : "";
        return parts.join(" · ") + bad + " — " + names.join(", ") + tail;
    }

    // T-0122: the rows said "Copy the row above" and there was nothing to press
    property int copiedTx: -1
    Reading {
        id: txCopy
        property int index: -1
        onAnswered: function (code) { page.copiedTx = code === 0 ? txCopy.index : -1; }
    }
    function txDetail(t) {
        var lines = [];
        var groups = [["upgraded", qsTr("Updated")], ["installed", qsTr("Installed")],
                      ["removed", qsTr("Removed")], ["downgraded", qsTr("Downgraded")],
                      ["reinstalled", qsTr("Reinstalled")]];
        for (var g = 0; g < groups.length; ++g) {
            var list = t[groups[g][0]];
            if (!list.length)
                continue;
            lines.push(groups[g][1] + ":");
            for (var i = 0; i < list.length; ++i)
                lines.push("   " + list[i].name + "  " + list[i].versions);
        }
        return lines.join("\n");
    }

    Reading {
        id: historyProc
        running: false
        command: page.within(30, ["python3", page.io, "pacman-history", "30"])
        // a failed read is said on the history row itself, once (it was also a line above the page)
        onAnswered: function (code, text) {
            const v = page.parsed(text);
            const kinds = ["upgraded", "installed", "removed", "downgraded", "reinstalled"];
            const good = code === 0 && !!v && v.ok === true && Array.isArray(v.transactions)
                         && v.transactions.every(function (t) { return !!t && kinds.every(function (k) { return Array.isArray(t[k]); }); });
            page.history = good ? v.transactions : [];
            page.historyNote = good ? "" : v && v.error ? String(v.error) : qsTr("The update log could not be read");
            page.histState = good ? "good" : "failed";
        }
    }

    // ── undo the last update (upd-rollback, 2026-12-05) ─────────────────
    //
    // Built on the Store's update engine (Q-021c): what the last update was
    // is read by store-io.py `lastupdate` (pacman.log, no password), and both
    // ways back are store-io `transaction`s, so the command, the sealed test
    // path, the plain-words refusals and the after-check are the Store's own:
    //
    //   1. Put the earlier versions back   store-io transaction downgrade pacman FILE...
    //      → pkexec nyxus-pkg-helper downgrade-files: ONE pacman -U from the
    //      package cache, every file with its .sig (pacman checks them); the
    //      files are found by snapshots-io.py cache-check. snap-pac snapshots
    //      around it, so this too can be undone.
    //   2. Undo with the restore point      store-io transaction rollback pacman --expect=PRE..POST
    //      → nyxus-update --rollback --expect → nyxus-update-helper →
    //      nyxus-undo (safety snapshot first, kernel guard, initramfs). It
    //      refuses (23) if another update has become the last one since.
    //      "Check first" shows the file counts: pkexec nyxus-undo preview
    //      --pair PRE..POST (the same pair).
    readonly property string storeIo: decodeURIComponent(
        String(Qt.resolvedUrl("store-io.py")).replace(/^file:\/\//, ""))
    readonly property string snapIo: decodeURIComponent(
        String(Qt.resolvedUrl("snapshots-io.py")).replace(/^file:\/\//, ""))
    property var lu: ({})                // store-io lastupdate
    property string luState: "unread"
    property var cache: ({})             // snapshots-io cache-check
    property string cacheState: "unread"
    property var helperVerbs: []
    property string modeState: "unread"
    property bool luOpen: false
    property var undoPlan: null          // nyxus-undo preview of the same pair (file counts)
    property string undoHeadline: ""
    property string undoDetail: ""
    property bool undoDone: false
    readonly property string undoRoute: String(page.undoJob.meta.route || "rollback")    // "downgrade" | "rollback" (the one that ran last)
    readonly property string txLine: page.undoJob.lastLine      // the last line the engine printed while it works

    // snapper's CSV dates are local time (unless --utc is given); honour an explicit Z or offset if present.
    function snapTime(raw) {
        var s = String(raw || "").trim();
        var m = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?$/.exec(s);
        var d = m
            ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6] || 0))
            : new Date(s.replace(" ", "T").replace(/z$/, "Z").replace(/([+-]\d\d)(\d\d)$/, "$1:$2"));
        return isNaN(d.getTime()) ? String(raw) : Qt.formatDateTime(d, ("ddd d MMM yyyy, " + Prefs.timeFmt));
    }
    function luRows() {
        var l = page.lu, rows = [];
        if (!l || !l.found) return rows;
        var c = {};
        var cp = page.cache && page.cache.packages ? page.cache.packages : [];
        for (var i = 0; i < cp.length; ++i) c[cp[i].name + "=" + cp[i].version] = cp[i].state;
        function add(list, verb) {
            for (var j = 0; j < (list || []).length; ++j) {
                var p = list[j], want = verb === "removed" ? p.to : p.from;
                var st = verb === "installed" ? "added" : verb === "reinstalled" ? "same" : (c[p.name + "=" + want] || (page.cacheState === "failed" ? "unknown" : "checking"));
                rows.push({ name: p.name, verb: verb, from: p.from, to: p.to, want: want, state: st });
            }
        }
        add(l.upgraded, "upgraded"); add(l.downgraded, "downgraded"); add(l.removed, "removed");
        add(l.installed, "installed"); add(l.reinstalled, "reinstalled");
        return rows;
    }
    readonly property var undoRows: page.luRows()
    readonly property var needRows: page.undoRows.filter(function (r) { return r.verb === "upgraded" || r.verb === "downgraded" || r.verb === "removed"; })
    readonly property var readyFiles: page.cache && page.cache.files ? page.cache.files : []
    readonly property var missingNames: page.needRows.filter(function (r) { return r.state !== "ready"; }).map(function (r) { return r.name; })
    readonly property var addedNames: page.undoRows.filter(function (r) { return r.verb === "installed"; }).map(function (r) { return r.name; })
    readonly property bool canDowngrade: page.cacheState === "good" && page.modeState === "good" && page.readyFiles.length > 0 && page.helperVerbs.indexOf("downgrade-files") >= 0
    readonly property bool txBusy: page.undoJob.busy

    function rowSub(r) {
        var v = r.verb === "removed" ? qsTr("removed %1").arg(r.to)
              : r.verb === "installed" ? qsTr("added %1").arg(r.to)
              : r.verb === "reinstalled" ? qsTr("reinstalled %1").arg(r.to)
              : r.from + "  →  " + r.to;
        var s = r.state === "ready" ? qsTr("earlier version saved") : r.state === "no-signature" ? qsTr("saved, but without its signature")
              : r.state === "not-cached" ? qsTr("earlier version not saved") : r.state === "added" ? qsTr("stays (added by the update)")
              : r.state === "checking" ? qsTr("checking…") : r.state === "unknown" ? qsTr("could not be checked") : "";
        return s !== "" ? v + " · " + s : v;
    }
    function lookAgain() {
        page.undoPlan = null; page.undoDone = false; page.undoDetail = ""; page.undoHeadline = "";
        page.readRecord();
    }
    // store-io's answer, whole or not at all: a missing field read as "No update recorded" or "undefined packages"
    function luGood(v) {
        if (!v || v.ok !== true) return false;
        if (v.found === false) return true;
        return v.found === true && Number(v.ts) > 0 && typeof v.count === "number" && typeof v.status === "string" && typeof v.undo === "string"
               && ["upgraded", "installed", "removed", "downgraded", "reinstalled"].every(function (k) { return Array.isArray(v[k]); })
               && (v.undo !== "ok" || (!!v.pair && Number(v.pre) > 0 && Number(v.post) > 0));
    }
    Reading {
        id: luProc
        running: false
        command: page.within(60, ["python3", page.storeIo, "lastupdate"])
        onAnswered: function (code, text) {
            const v = page.parsed(text), good = page.luGood(v);
            page.cache = ({});
            page.cacheState = "reading";
            page.lu = good ? v : { ok: false, error: v && v.error ? String(v.error) : "" };
            page.luState = good ? "good" : "failed";
            if (good && v.found) page.readCache();
        }
    }
    // the earlier version of everything the update changed: is that exact file still here?
    function readCache() {
        const want = page.needRows.filter(function (r) { return !!r.want; }).map(function (r) { return r.name + "=" + r.want; });
        if (want.length === 0) { page.cacheState = page.needRows.length === 0 ? "good" : "failed"; return; }
        cacheProc.asked = want.join(" ");
        if (cacheProc.running) return;          // its answer is for the list before this one: asked again when it is in
        cacheProc.now = cacheProc.asked;
        cacheProc.command = page.within(60, ["python3", page.snapIo, "cache-check"].concat(want));
        cacheProc.running = true;
    }
    Reading {
        id: cacheProc
        property string asked: ""
        property string now: ""
        property bool old: false            // it began before the record was read again: its answer is not used
        running: false
        onAnswered: function (code, text) {
            if (cacheProc.old || cacheProc.now !== cacheProc.asked) {
                cacheProc.old = false;
                if (page.luState === "good" && page.lu.found) page.readCache();     // else the record asks when it is in
                return;
            }
            const c = page.parsed(text);
            const good = !!c && c.ok === true && Array.isArray(c.packages) && Array.isArray(c.files);
            page.cache = good ? c : { ok: false, error: c && c.error ? String(c.error) : qsTr("The package cache could not be read.") };
            page.cacheState = good ? "good" : "failed";
        }
    }
    Reading {
        id: modeProc
        running: false
        command: page.within(30, ["python3", page.storeIo, "mode"])
        onAnswered: function (code, text) {
            const m = page.parsed(text), good = !!m && Array.isArray(m.helperVerbs);
            page.helperVerbs = good ? m.helperVerbs : [];
            page.modeState = good ? "good" : "failed";
        }
    }

    function undoExitText(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer in time · either the password prompt was not answered or the work ran past its limit. Nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        return "";
    }
    function planLine(p) {
        return qsTr("%1 · snapshots #%2 → #%3 · %4 · %5 would change back")
            .arg(page.snapTime(p.when)).arg(p.pre).arg(p.post)
            .arg(page.plural(p.package_count, qsTr("1 package"), qsTr("%1 packages")))
            .arg(page.plural(p.files, qsTr("1 file"), qsTr("%1 files")));
    }
    // "Check first": what the restore point route would change, file by file (asks for the password once)
    Process {
        id: undoPreview
        running: false
        property bool old: false            // asked before they left and came back: the last update may be another one by now
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: undoPreview.outText = String(this.text) }
        onExited: function (code) {
            if (undoPreview.old) { undoPreview.old = false; return; }
            var v = null;
            try { v = JSON.parse(undoPreview.outText); } catch (e) { v = null; }
            page.undoDone = false;
            if (v && v.ok && v.plan && ["pre", "post", "package_count", "files"].every(function (k) { return typeof v.plan[k] === "number"; })) {
                page.undoPlan = v.plan;
                page.undoHeadline = qsTr("The restore point route would change this");
                page.undoDetail = page.planLine(v.plan);
                return;
            }
            page.undoPlan = null;
            page.undoHeadline = v && v.headline ? String(v.headline) : qsTr("Could not check what would be undone");
            page.undoDetail = v && v.detail ? String(v.detail)
                            : (page.undoExitText(code) !== "" ? page.undoExitText(code)
                               : qsTr("The undo tool stopped (%1) without a readable answer.").arg(code));
        }
    }
    function checkFirst() {
        if (undoPreview.running || !page.lu.pair) return;
        undoPreview.command = ["env", page.rootPath, "timeout", "-k", "5", "180",
                               "/usr/bin/pkexec", "nyxus-undo", "preview", "--pair", String(page.lu.pair), "--json"];
        undoPreview.running = true;
    }
    // both ways back run through the Store's engine; its JSON lines end with one "done", which the job keeps
    function undoAnswer() {
        const d = page.undoJob.result, code = page.undoJob.code;
        page.undoPlan = null;
        page.undoFix = "";
        if (page.undoJob.busy || page.undoJob.phase === "") return;
        if (page.undoJob.ok && d && d.ok) {
            page.undoDone = true;
            page.undoHeadline = page.undoRoute === "downgrade" ? qsTr("The earlier versions are back")
                                                               : qsTr("The update was undone");
            page.undoDetail = page.undoRoute === "downgrade"
                ? qsTr("A restore point pair was made around it, so this can be undone too. Programs that are open keep the newer version until they restart.")
                  + (page.undoJob.meta.kernel ? " " + qsTr("The kernel changed: restart the computer.") : "")
                : qsTr("System files are back to how they were before that update. A safety restore point holds the state from before the undo. Restart the computer to finish.");
            return;
        }
        page.undoDone = false;
        // past its time limit it may have been half way: that is not "nothing was changed"
        const cut = page.undoJob.phase === "lost" || page.undoJob.phase === "ended" && !d && (code === 124 || code === 137);
        page.undoHeadline = cut ? qsTr("The undo did not finish")
                          : page.undoRoute === "downgrade" ? qsTr("The earlier versions were not put back") : qsTr("The update was not undone");
        page.undoDetail = page.undoJob.phase === "refused" ? page.undoJob.problem
                        : cut ? qsTr("It was stopped before it finished. Check first to see where things stand.")
                        : d ? String(d.error || "") + (d.detail ? " (" + String(d.detail) + ")" : "")
                        : (page.undoExitText(code) !== "" ? page.undoExitText(code) : qsTr("The update engine stopped (%1) without an answer. Nothing is claimed.").arg(code));
        page.undoFix = d && d.fix ? String(d.fix) : "";
    }
    // an undo from this page that ended while the page was away, unless something was installed since
    function undoTell() {
        if (page.undoJob.seen && page.undoJob.meta.from === "updates" && page.undoJob.endedAt >= page.updateJob.endedAt) page.undoAnswer();
    }
    Connections {
        target: page.undoJob
        function onFinished() {
            if (page.undoJob.meta.from === "updates") page.undoAnswer();
            page.changed();
        }
    }
    property string undoFix: ""
    // the answer is shown where it is read: scroll just enough that the row (and its detail) is in view
    function showUndoAnswer(it) {
        var f = it ? it.parent : null;
        while (f && f.contentY === undefined) f = f.parent;
        if (!f || !f.contentItem || !it.visible) return;
        var top = it.mapToItem(f.contentItem, 0, 0).y, bottom = top + it.height + (undoDetailText.visible ? undoDetailText.height + Theme.s4 : 0);
        if (bottom > f.contentY + f.height - Theme.s6) f.contentY = Math.min(bottom - f.height + Theme.s8, f.contentHeight - f.height);
        else if (top < f.contentY) f.contentY = Math.max(0, top - Theme.s8);
    }
    // after the layout has placed the new row (a frame later is not always enough while the card regrows)
    Timer { id: answerTimer; interval: 180; property var item: null; onTriggered: page.showUndoAnswer(item) }
    onUndoHeadlineChanged: if (page.undoHeadline !== "") { answerTimer.item = undoAnswerRow; answerTimer.restart(); }
    onTxBusyChanged: if (page.txBusy) { answerTimer.item = undoBusyRow; answerTimer.restart(); }
    Timer { interval: 200000; running: undoPreview.running; onTriggered: if (undoPreview.running) undoPreview.running = false }

    // the engine keeps its own time limit: there is no page left to do it once Settings is closed
    function undoStart(route, args) {
        page.undoFix = ""; page.undoHeadline = "";
        page.undoJob.start(["timeout", "-k", "5", "3900", "python3", page.storeIo, "transaction", route, "pacman"].concat(args),
                           { from: "updates", route: route, kernel: !!page.lu.kernel,
                             title: route === "downgrade" ? qsTr("Putting the earlier versions back") : qsTr("Undoing the update") });
    }
    function runDowngrade() { if (!page.txBusy && page.canDowngrade) page.undoStart("downgrade", page.readyFiles); }
    function runRollback() { if (!page.txBusy && page.lu.pair) page.undoStart("rollback", ["--expect=" + String(page.lu.pair)]); }
    function noRollbackReason() {
        var u = String(page.lu.undo || "");
        return u === "unfinished" ? qsTr("Not offered: that update did not finish · Recovery can restore a point from before it")
             : u === "nopair" ? qsTr("Not offered: no restore point pair was recorded around that update · see Recovery")
             : u === "notool" ? qsTr("Not offered: the undo tool (nyxus-update) is not on this computer")
             : u === "oldtool" ? qsTr("Not offered: the installed undo tool cannot be pinned to this update, so it could undo a different one")
             : "";
    }

    SetCard {
        heading: qsTr("Undo the last update")
        tone: page.tone
        note: qsTr("Two ways back, both shown before anything changes. Putting the earlier versions back reinstalls exactly the packages that changed, from copies already on this computer. The restore point puts back the system files that update changed, while keeping your passwords, accounts, saved networks and program data. Work you did since is kept either way, and each one can itself be undone.")

        SetRow {
            icon: "history"
            title: page.luState === "failed" ? qsTr("The update record could not be read")
                   : page.luState !== "good" ? qsTr("Reading the update record…")
                   : !page.lu.found ? qsTr("No update recorded yet")
                   : qsTr("Last update · %1").arg(Qt.formatDateTime(new Date(Number(page.lu.ts) * 1000), ("ddd d MMM yyyy, " + Prefs.timeFmt)))
            sub: page.luState === "failed" ? String(page.lu.error || qsTr("Nothing can be undone from here until it is read"))
                 : !page.lu.found ? qsTr("When an update runs, it is listed here with a way to undo it")
                 : [page.plural(page.lu.count, qsTr("1 package changed"), qsTr("%1 packages changed")),
                    page.lu.pair ? qsTr("restore points #%1 → #%2").arg(page.lu.pre).arg(page.lu.post) : qsTr("no restore point pair"),
                    page.lu.kernel ? qsTr("kernel included") : "",
                    page.lu.status !== "completed" ? qsTr("did not finish") : ""].filter(function (x) { return x !== ""; }).join(" · ")
            chip: page.lu.found && page.lu.status !== "completed" ? qsTr("Unfinished") : ""
            chipTone: "warn"
            Row {
                SetButton {
                    visible: !!page.lu.found
                    text: page.luOpen ? qsTr("Hide packages") : qsTr("Show packages")
                    icon: page.luOpen ? "chevd" : "list"
                    ghost: true
                    tone: page.tone
                    onClicked: page.luOpen = !page.luOpen
                }
            }
        }
        Repeater {
            model: page.luOpen ? page.undoRows.slice(0, 40) : []
            delegate: SetRow {
                required property var modelData
                icon: "box"
                title: modelData.name
                sub: page.rowSub(modelData)
                chip: modelData.state === "ready" ? qsTr("Saved") : (modelData.state === "not-cached" || modelData.state === "no-signature") ? qsTr("Not saved") : ""
                chipTone: modelData.state === "ready" ? "ok" : "warn"
            }
        }
        SetRow {
            visible: page.luOpen && page.undoRows.length > 40
            icon: "list"
            title: page.plural(page.undoRows.length - 40, qsTr("1 more package"), qsTr("%1 more packages"))
        }

        // way 1: the earlier versions from the package cache
        SetRow {
            visible: !!page.lu.found && page.needRows.length > 0
            icon: "box"
            title: qsTr("Put the earlier versions back")
            // one line (SetRow shows a caption's first sentence; the hover shows all of it): the facts joined by " · "
            sub: page.cacheState === "failed" ? String(page.cache.error || qsTr("The package cache could not be read."))
                 : page.cacheState !== "good" || page.modeState === "unread" || page.modeState === "reading" ? qsTr("Looking in the package cache…")
                 : page.readyFiles.length === 0 && page.needRows.length === 1
                   ? qsTr("Not possible here: the earlier version is not saved on this computer · use the restore point below")
                 : page.readyFiles.length === 0
                   ? qsTr("Not possible here: none of the %1 earlier versions is saved on this computer · use the restore point below").arg(page.needRows.length)
                   : page.modeState === "failed"
                   ? qsTr("The package helper could not be read, so nothing is offered here")
                 : page.helperVerbs.indexOf("downgrade-files") < 0
                   ? qsTr("Needs the newer package helper, which is not installed yet · nothing is asked or changed")
                   : [page.missingNames.length === 0 ? page.plural(page.readyFiles.length, qsTr("The earlier version is saved here, signed"), qsTr("All %1 earlier versions are saved here, each signed"))
                                                     : qsTr("%1 of %2 earlier versions saved").arg(page.readyFiles.length).arg(page.needRows.length),
                      page.missingNames.length > 0 ? (page.missingNames.length === 1 ? qsTr("%1 stays new") : qsTr("%1 stay new")).arg(page.missingNames.slice(0, 2).join(", ") + (page.missingNames.length > 2 ? "…" : "")) : "",
                      page.addedNames.length > 0 ? page.plural(page.addedNames.length, qsTr("1 added package stays"), qsTr("%1 added packages stay")) : "",
                      qsTr("one step, checked by the package manager")].filter(function (x) { return x !== ""; }).join(" · ")
            Row {
                SetButton {
                    visible: page.canDowngrade && !page.txBusy && !page.updating
                    text: page.plural(page.readyFiles.length, qsTr("Put 1 version back"), qsTr("Put %1 versions back"))
                    icon: "undo"
                    danger: true
                    confirmText: qsTr("Yes, put them back (password)")
                    tone: page.tone
                    onClicked: page.runDowngrade()
                }
            }
        }
        // way 2: the restore point pair around the update
        SetRow {
            visible: !!page.lu.found
            icon: "refresh"
            title: qsTr("Undo with the restore point")
            sub: page.lu.undo === "ok"
                 ? [qsTr("System files changed by this update go back to #%1, added packages included").arg(page.lu.pre),
                    qsTr("passwords, accounts, saved networks and program data stay"),
                    qsTr("safety restore point first"),
                    page.lu.kernel ? qsTr("start-up image rebuilt") : "",
                    qsTr("restart after")].filter(function (x) { return x !== ""; }).join(" · ")
                 : page.noRollbackReason()
            Row {
                spacing: 8
                SetButton {
                    visible: page.lu.undo === "ok" && !page.txBusy
                    text: qsTr("Check first")
                    ghost: true
                    tone: page.tone
                    busy: undoPreview.running
                    busyText: qsTr("Waiting for password…")
                    doneText: page.undoPlan ? qsTr("Done") : qsTr("Check first")
                    onClicked: page.checkFirst()
                }
                SetButton {
                    visible: page.lu.undo === "ok" && !page.txBusy && !page.updating
                    text: qsTr("Undo update")
                    icon: "undo"
                    danger: true
                    confirmText: qsTr("Yes, undo #%1 → #%2 (restart after)").arg(page.lu.pre).arg(page.lu.post)
                    tone: page.tone
                    onClicked: page.runRollback()
                }
            }
        }
        SetRow {
            id: undoBusyRow
            visible: page.txBusy
            icon: "clock"
            title: page.undoRoute === "downgrade" ? qsTr("Putting the earlier versions back…") : qsTr("Undoing the update…")
            sub: page.txLine !== "" ? page.txLine : qsTr("Waiting for your password")
        }
        SetRow {
            id: undoAnswerRow
            visible: page.undoHeadline !== "" && !page.txBusy
            icon: page.undoDone ? "check" : (page.undoPlan ? "list" : "warn")
            title: page.undoHeadline
            sub: page.undoDetail
            Row {
                spacing: 8
                SetButton {
                    visible: page.undoDone && (page.undoRoute === "rollback" || !!page.lu.kernel)
                    text: qsTr("Restart now…")
                    onClicked: Bus.requestSessionEnd("restart")
                }
                SetButton {
                    visible: !page.undoDone && page.undoFix === "lookagain"
                    text: qsTr("Look again")
                    onClicked: page.lookAgain()
                }
                SetButton {
                    visible: !page.undoDone && page.undoFix === "recovery"
                    text: qsTr("Open Recovery")
                    onClicked: Bus.openSettings("recovery")
                }
            }
        }
        // the whole answer in plain words, not only its first sentence (the row's caption)
        Text {
            id: undoDetailText
            visible: page.undoHeadline !== "" && !page.txBusy && page.undoDetail.search(/[.!?]\s+\S/) > 0
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s6
            Layout.rightMargin: Theme.s6
            renderType: Theme.textCrisp
            wrapMode: Text.WordWrap
            text: page.undoDetail
            color: Theme.mxBleed ? (page.undoDone ? Theme.mbT3 : Theme.mbW) : page.undoDone ? Theme.textSoft : Theme.warnMi
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
        }
    }

    // ══ WHAT CHANGED in the last update, in plain words (Q-036 / upd-notes) ══════════════════════════════
    SetCard {
        heading: qsTr("What changed in the last update")
        tone: page.tone
        note: page.notes.found
              ? qsTr("Read from the update record · %1 · %2").arg(Qt.formatDateTime(new Date(page.notes.when), ("d MMM " + Prefs.timeFmt))).arg(page.notes.summary || "")
              : page.notesState === "good" ? qsTr("Read from the update record, 45 days back.") : ""

        SetRow {
            visible: !page.notes.found
            icon: "history"
            title: page.notesState === "failed" ? qsTr("The update record could not be read")
                   : page.notesState !== "good" ? qsTr("Reading the update record") : qsTr("No update in the last 45 days")
            sub: qsTr("After the next update, what changed is listed here in plain words")
        }

        Repeater {
            model: page.noteRows
            delegate: SetRow {
                required property var modelData
                icon: modelData.icon
                title: modelData.title
                sub: modelData.sub
                chip: modelData.chip
            }
        }
    }

    SetCard {
        heading: qsTr("Update history")
        tone: page.tone
        // every child is a row or a column of rows, each drawing its own card
        bare: true
        note: qsTr("Every install, update and removal recorded, newest first. Reading it changes nothing.")

        SetRow {
            visible: page.histState === "failed" || page.histState === "good" && page.history.length === 0
            icon: page.historyNote !== "" ? "warn" : "history"
            title: page.historyNote !== "" ? qsTr("History not available") : qsTr("No changes yet")
            sub: page.historyNote !== "" ? page.historyNote : qsTr("No package changes are recorded yet")
        }

        Repeater {
            model: page.historyAll ? page.history : page.history.slice(0, 8)
            delegate: ColumnLayout {
                id: tx
                required property var modelData
                required property int index
                readonly property var all: tx.modelData.upgraded.map(function (e) { return { name: e.name, versions: e.versions, verb: qsTr("Updated") }; })
                    .concat(tx.modelData.installed.map(function (e) { return { name: e.name, versions: e.versions, verb: qsTr("Installed") }; }),
                            tx.modelData.removed.map(function (e) { return { name: e.name, versions: e.versions, verb: qsTr("Removed") }; }),
                            tx.modelData.downgraded.map(function (e) { return { name: e.name, versions: e.versions, verb: qsTr("Downgraded") }; }),
                            tx.modelData.reinstalled.map(function (e) { return { name: e.name, versions: e.versions, verb: qsTr("Reinstalled") }; }))
                Layout.fillWidth: true
                spacing: Theme.s2

                SetRow {
                    icon: tx.modelData.removed.length > 0 && tx.modelData.upgraded.length === 0
                           && tx.modelData.installed.length === 0 ? "trash"
                         : (tx.modelData.installed.length > 0 && tx.modelData.upgraded.length === 0
                            ? "dl" : "refresh")
                    title: page.stamp(tx.modelData.when)
                    sub: page.txSummary(tx.modelData)

                    RowLayout {
                        spacing: Theme.s3
                        SetButton {
                            visible: page.historyOpen === tx.index
                            text: page.copiedTx === tx.index ? qsTr("Copied") : qsTr("Copy")
                            tone: page.tone
                            busy: txCopy.running
                            doneText: page.copiedTx === tx.index ? qsTr("Copied") : qsTr("Copy")
                            onClicked: {
                                page.copiedTx = -1;
                                txCopy.index = tx.index;
                                txCopy.command = ["wl-copy", "--", page.stamp(tx.modelData.when) + "\n" + page.txDetail(tx.modelData)];
                                txCopy.running = true;
                            }
                        }
                        SetButton {
                            text: page.historyOpen === tx.index ? qsTr("Hide") : qsTr("Details")
                            tone: page.tone
                            onClicked: { page.copiedTx = -1; page.historyOpen = page.historyOpen === tx.index ? -1 : tx.index; }
                        }
                    }
                }

                // the details are rows too, one per package (they were a block of monospace text)
                Repeater {
                    model: page.historyOpen === tx.index ? tx.all.slice(0, 12) : []
                    delegate: SetRow {
                        required property var modelData
                        icon: "box"
                        title: modelData.name
                        sub: modelData.verb + " · " + modelData.versions
                    }
                }
                SetRow {
                    visible: page.historyOpen === tx.index && tx.all.length > 12
                    icon: "list"
                    title: page.plural(tx.all.length - 12, qsTr("1 more package"), qsTr("%1 more packages"))
                    sub: qsTr("Copy takes the whole list")
                }
            }
        }

        SetRow {
            visible: page.history.length > 8
            icon: "history"
            title: page.historyAll ? qsTr("Showing the last %1 changes").arg(page.history.length)
                                   : page.plural(page.history.length - 8, qsTr("1 older change"), qsTr("%1 older changes"))

            SetButton {
                text: page.historyAll ? qsTr("Show fewer") : qsTr("Show all")
                tone: page.tone
                onClicked: { page.historyAll = !page.historyAll; page.historyOpen = -1; }
            }
        }
    }

    // (The "After an update · Self-check result" row was removed in batch 4: it showed no result and
    //  had no control. The owner ruling it carried (TRK-1602 → TRK-1608: the self-check verdict is a
    //  report for the Condition surface, not a setting) is why nothing replaces it here.)

    SetCard {
        heading: qsTr("Output")
        tone: page.tone
        visible: page.updateJob.lines.count > 0
        note: qsTr("This is the installer's own output as it happens. Nothing is hidden.")

        RoseFace {
            plain: true; asWell: true; roseRadius: Theme.rPlate
            Layout.fillWidth: true
            Layout.preferredHeight: 180
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            // TRK-3430: 16 was off the r-ladder. The flat `elevated` ground
            // stays — a live pacman console is an instrument body (the
            // Hardware page's own vocabulary), not chrome that must blend.
            radius: Theme.r2
            color: Theme.sheetInk
            border.width: Theme.mxBleed ? 0 : Theme.hair
            border.color: Theme.seamInk

            ListView {
                ScrollRail { flick: logView }
                id: logView
                anchors.fill: parent
                anchors.margins: Theme.s4
                clip: true
                model: page.updateJob.lines
                boundsBehavior: Flickable.StopAtBounds
                onCountChanged: if (page.updating && !logView.moving) logView.positionViewAtEnd()

                delegate: Text {
                    renderType: Theme.textCrisp
                    required property string line
                    width: logView.width
                    textFormat: Text.PlainText
                    text: line
                    color: Theme.mxBleed ? (/error|failed|cannot|warning/i.test(line) ? Theme.mbW : Theme.mbT3)
                         : /error|failed|cannot/i.test(line) ? Theme.dangerMi
                         : /warning/i.test(line) ? Theme.warnMi
                         : Theme.swBody
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone
        note: qsTr("Firmware updates come from the maker of your hardware. They install ")
              + qsTr("on the next restart, and some of them cannot be undone.")

        SetRow {
            icon: "chip"
            title: qsTr("Firmware")
            sub: page.fwState === "unread" ? qsTr("Not checked yet · checking changes nothing")
                 : page.fwState === "reading" ? qsTr("Checking…")
                 : page.fwState === "failed" ? qsTr("The firmware service could not be read. Checking again may help.")
                 : (page.firmware.length === 0
                    ? qsTr("No firmware updates offered · checked at %1").arg(page.fwAt)
                    : page.plural(page.firmware.length, qsTr("1 firmware update offered"), qsTr("%1 firmware updates offered"))
                      + " · " + page.firmware.join(" · "))

            SetButton {
                text: qsTr("Check")
                tone: page.tone
                busy: fw.running
                busyText: qsTr("Checking…")
                doneText: page.fwState === "good" ? qsTr("Done") : qsTr("Check")
                onClicked: page.readFirmware()
            }
        }
    }

    SetCard {
        heading: qsTr("Checking automatically")
        tone: page.tone
        note: page.cadState === "failed" ? qsTr("Checking is safe and quiet. The update schedule could not be read, so this page cannot say whether updates are installed by themselves.")
              : page.cadState !== "good" ? qsTr("Checking is safe and quiet.")
              : page.cad.install_enabled
              ? qsTr("Checking is safe and quiet. This computer also installs updates by itself, with a snapshot first, ")
                + qsTr("and never restarts without asking: when a restart is needed it tells you here.")
              : qsTr("Checking is safe and quiet. Installing is never automatic, because an ")
                + qsTr("update that restarts your computer while you are working is not "
                       + "a feature.")

        SetRow {
            icon: "clock"
            title: qsTr("Background check")
            sub: page.autoNote !== "" ? page.autoNote
                 : page.cadenceLine

            SetSwitch {
                tone: page.tone
                checked: page.autoCheck
                onToggled: function (v) { page.syncAutoCheckFile(v); }
            }
        }

        SetRow {
            icon: "history"
            title: qsTr("Snapshot first")
            sub: qsTr("So the whole update can be rolled back from Backup")

            SetSwitch { key: "updates_snapshot"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            icon: "disk"
            title: qsTr("Backup & rollback")
            sub: qsTr("Snapshots on this disk")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }

    SetCard {
        heading: qsTr("Reload the desktop")
        tone: page.tone
        note: qsTr("None of these sign you out or close your windows. If the desktop ")
              + qsTr("looks wrong after an update, try these before restarting.")

        SetRow {
            icon: "term"
            title: qsTr("Reload shell")
            sub: qsTr("Rebuilds the taskbar, Start, the panels and this window · your windows are untouched")

            SetButton {
                text: qsTr("Reload")
                tone: page.tone
                danger: true
                confirmText: qsTr("Reload now · this window will blink")
                onClicked: Quickshell.reload(false);
            }
        }

        SetRow {
            icon: "win"
            title: qsTr("Reload Hyprland")
            sub: page.hyprNote !== "" ? page.hyprNote : qsTr("Reads the Hyprland settings again · windows and workspaces stay as they are")

            SetButton {
                text: qsTr("Reload")
                tone: page.tone
                busy: hyprReload.running
                doneText: page.hyprNote === "" ? qsTr("Done") : qsTr("Reload")
                onClicked: { page.hyprNote = ""; hyprReload.running = true; }
            }
        }

        SetRow {
            icon: "kb"
            title: qsTr("Re-apply input")
            sub: qsTr("Applies pointer speed, key repeat, layout and cursor again, as happens at sign-in")

            SetButton {
                text: qsTr("Re-apply")
                tone: page.tone
                onClicked: HyprApply.apply()
            }
        }
    }

    SetResetRow {
        what: qsTr("Updates")
        keys: ["updates_autocheck", "updates_snapshot", "update_channel"]
    }

    property string hyprNote: ""
    Reading {
        id: hyprReload
        running: false
        command: ["hyprctl", "reload"]
        onAnswered: function (code) {
            if (code === 0) return;
            console.warn("[Updates] hyprctl reload exited code " + code);
            page.hyprNote = qsTr("The reload did not go through");
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Updates: hyprctl reload — " + m);
            }
        }
    }
}
