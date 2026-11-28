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
// ── the backend ─────────────────────────────────────────────────────────
//   `checkupdates`        what is waiting — reads a private sync DB, so it
//                         never touches the real one and never needs root
//   `pkexec pacman -Syu`  the install, elevated through polkit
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
    blurb: qsTr("What's waiting, installing it, and reloading the desktop.")

    property var pending: []
    // feat/updates: nyxus-* packages from the signed [nyxus] channel are
    // shown in their own card with a changelog; the list above them is Arch.
    readonly property var archPending: page.pending.filter(function (e) { return String(e.name).indexOf("nyxus-") !== 0; })
    property var nyx: ({ channel: false, nyxus: [], adopt: [], shell_mode: "" })
    property bool nyxChecked: false
    property string shellModeNote: ""
    property bool checked: false
    property string checkNote: ""
    property var firmware: []

    ListModel { id: log }
    property int logCap: 400

    readonly property bool autoCheck: SettingsStore.boolValue("updates_autocheck", true)
    // TRK-3419: `updates_interval` deleted — nothing ever wrote it, nothing
    // in this file used it, and the "How often" row is deliberately the
    // honest hard-coded "6 hours" the timer actually runs at.
    readonly property bool snapBefore: SettingsStore.boolValue("updates_snapshot", true)

    function say(line) {
        if (String(line).trim() === "")
            return;
        log.append({ line: String(line) });
        while (log.count > page.logCap)
            log.remove(0);
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.check();
        historyProc.running = true;
        undoCheck.running = true;
    }

    Component.onCompleted: {
        page.syncAutoCheckFile(page.autoCheck);
        page.check();
        historyProc.running = true;
        undoCheck.running = true;
    }

    function syncAutoCheckFile(on) {
        SettingsStore.setValue("updates_autocheck", on);
        autoGate.command = ["sh", "-c",
            'd="$HOME/.config/nyxus"; mkdir -p "$d"; '
          + 'if [ "$1" = "on" ]; then rm -f "$d/update-check.disabled"; '
          + 'else : > "$d/update-check.disabled"; fi',
            "sh", on ? "on" : "off"];
        autoGate.running = true;
    }

    Process {
        id: autoGate
        running: false
        onExited: function (code) {
            if (code !== 0) console.warn("[Updates] auto-check toggle exited code " + code);
            page.track(code, qsTr("Could not save the automatic-check choice."));
        }
    }

    function check() {
        if (!checker.running) { page.checked = false; checker.running = true; }
        if (!nyxChecker.running) { page.nyxChecked = false; nyxChecker.running = true; }
        if (!shellModeProbe.running) shellModeProbe.running = true;
    }

    // `nyxus-update --json` adds what --check cannot: whether the [nyxus]
    // channel is on, each pending nyxus-* package's VERIFIED changelog (the
    // CLI checks the release signature before it returns a line), which
    // packages a first update will adopt, and which desktop copy runs.
    Process {
        id: nyxChecker
        running: false
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'command -v nyxus-update >/dev/null 2>&1 && exec nyxus-update --json 2>/dev/null; '
          + 'echo "{}"']
        onExited: function (code) { if (code !== 0) console.warn("[Updates] nyxus check exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text)); } catch (e) { d = {}; }
                page.nyx = {
                    channel: !!d.channel,
                    nyxus: d.nyxus || [],
                    adopt: d.adopt || [],
                    shell_mode: d.shell_mode || ""
                };
                page.nyxChecked = true;
            }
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
    property bool shellProbed: false
    readonly property string shellModeWhy: !page.shellProbed ? qsTr("Checking whether this can be switched…")
        : (!page.shellHelperHere ? qsTr("Not available on this machine: the switch helper (nyxus-shell-mode) is not installed.")
           : (!page.shellSystemHere ? qsTr("Not available on this machine: the packaged desktop (nyxus-shell) is not installed, so there is nothing to switch to.")
              : ""))
    Process {
        id: shellModeProbe
        running: false
        command: ["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
            + 'command -v nyxus-shell-mode >/dev/null 2>&1 || { echo helper=0; exit 0; }; echo helper=1; '
            + 'nyxus-shell-mode status --json 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text);
                page.shellHelperHere = t.indexOf("helper=1") >= 0;
                page.shellSystemHere = t.indexOf('"system_installed":true') >= 0;
                page.shellProbed = true;
            }
        }
        onExited: function (code) { if (code !== 0) page.shellProbed = true; }
    }

    Process {
        id: shellModeProc
        running: false
        command: ["sh", "-c", 'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; exec nyxus-shell-mode use-system 2>&1']
        stdout: StdioCollector { onStreamFinished: page.shellModeNote = String(this.text).trim() }
        onExited: function (code) { page.check(); }
    }

    Process {
        id: checker
        running: false
        // ONE updater (TRK-1282): `nyxus-update --check` prints checkupdates
        // lines ("name old -> new") and exits 10 when something is waiting, 2
        // when checkupdates is missing. The in-line fallback survives for a
        // checkout where the CLI is not on PATH.
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
          + 'if command -v nyxus-update >/dev/null 2>&1; then '
          + '  nyxus-update --check 2>/dev/null; ec=$?; '
          + '  [ "$ec" = "2" ] && echo "__NOCHECK__"; '
          + '  exit 0; '
          + 'elif command -v checkupdates >/dev/null 2>&1; then '
          + '  checkupdates 2>/dev/null; ec=$?; '
          + '  [ "$ec" = "2" ] && exit 0; '
          + '  exit 0; '
          + 'else echo "__NOCHECK__"; fi']

        onExited: function (code) { if (code !== 0) console.warn("[Updates] update check exited code " + code); }

        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i].trim();
                    if (l === "")
                        continue;
                    if (l === "__NOCHECK__") {
                        page.checkNote = "Update information is unavailable right now. "
                                       + "Nothing has been checked, and your package "
                                       + "database has not been touched.";
                        page.pending = [];
                        page.checked = true;
                        return;
                    }
                    var m = /^(\S+)\s+(\S+)\s+->\s+(\S+)$/.exec(l);
                    if (m)
                        out.push({ name: m[1], from: m[2], to: m[3] });
                    else
                        out.push({ name: l, from: "", to: "" });
                }
                page.checkNote = "";
                page.pending = out;
                page.checked = true;
                UpdateWatch.publish(out.length);
            }
        }
    }

    property bool updating: false

    Process {
        id: updater
        running: false
        stdinEnabled: false

        onExited: function (code) { if (code !== 0) console.warn("[Updates] updater exited code " + code); }

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: function (l) { page.say(l); }
        }
        stderr: SplitParser {
            splitMarker: "\n"
            onRead: function (l) { page.say(l); }
        }

        onRunningChanged: {
            if (updater.running) {
                page.updating = true;
                return;
            }
            page.updating = false;
            page.say("— finished —");
            page.check();
            historyProc.running = true;
        }
    }

    function runUpdate() {
        if (updater.running)
            return;
        log.clear();
        page.say(page.snapBefore
                 ? "Taking a snapshot first, then updating."
                 : "Updating without a snapshot.");
        // ONE updater (TRK-1282): snapshot → pkexec pacman -Syu → self-check
        // all live in nyxus-update; this page streams its output. The inline
        // sequence below is the fallback for a checkout without the CLI.
        updater.command = ["sh", "-c", `
            snap="$1"
            PATH="\${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"   # TRK-3435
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
            if command -v pkexec >/dev/null 2>&1; then
              pkexec pacman -Syu --noconfirm 2>&1
            else
              echo "pkexec is not available, so this cannot be elevated." >&2
              exit 1
            fi
        `, "sh", page.snapBefore ? "1" : "0"];
        updater.running = true;
    }

    Process {
        id: fw
        running: false
        command: ["sh", "-c",
            'command -v fwupdmgr >/dev/null 2>&1 || exit 0; '
          + 'fwupdmgr get-updates 2>/dev/null | sed -n "s/^ *• //p"']
        onExited: function (code) { if (code !== 0) console.warn("[Updates] firmware check exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var out = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i)
                    if (lines[i].trim() !== "")
                        out.push(lines[i].trim());
                page.firmware = out;
            }
        }
    }

    readonly property int _pendingTotal: page.archPending.length + (page.nyxChecked ? page.nyx.nyxus.length : 0)

    SetInstGeneric {
        label: qsTr("System")
        status: page.updating ? qsTr("Updating…")
                : !page.checked ? qsTr("Checking…")
                : page._pendingTotal === 0 ? qsTr("Up to date")
                : qsTr("%1 pending").arg(page._pendingTotal)
        level: page.updating || !page.checked ? -1 : (page._pendingTotal > 0 ? 1 : 0)
        live: page.historyRead && page.history.length > 0
              ? qsTr("last run %1").arg(page.stamp(page.history[0].when)) : ""
        readouts: [
            { label: qsTr("Pending"), value: page.checked ? String(page._pendingTotal) : "—",
              level: page.checked && page._pendingTotal > 0 ? 1 : 0 },
            { label: qsTr("Snapshot"), value: page.snapBefore ? qsTr("Before each") : qsTr("Off"),
              level: page.snapBefore ? 0 : 1 },
            { label: qsTr("Auto-check"), value: page.autoCheck ? qsTr("On") : qsTr("Off") },
            { label: qsTr("Firmware"), value: String(page.firmware.length) }
        ]
    }

    SetCard {
        heading: qsTr("Available updates")
        tone: page.tone
        note: page.checkNote !== ""
              ? page.checkNote
              : (page.checked && page.pending.length > 0
                 ? "A snapshot is taken automatically before anything is installed"
                 : "Checked against the mirrors without touching your package database")

        SetRow {
            title: qsTr("System packages")
            sub: !page.checked ? qsTr("Looking at the mirrors")
                 : (page.archPending.length === 0 ? qsTr("Everything is up to date")
                    : (page.archPending.length === 1
                       ? qsTr("1 package can be updated")
                       : qsTr("%1 packages can be updated").arg(page.archPending.length)))
            valueText: !page.checked ? "…"
                     : (page.archPending.length === 0 ? "0" : String(page.archPending.length))
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Check again")
                glyph: ""
                tone: page.tone
                busy: checker.running
                enabled: !page.updating
                onClicked: { page.check(); fw.running = true; }
            }

            SetButton {
                text: qsTr("Install updates")
                glyph: ""
                tone: page.tone
                danger: true
                confirmText: qsTr("Install now — snapshot, then packages")
                enabled: (page.pending.length > 0 || page.nyx.adopt.length > 0) && !page.updating
                busy: page.updating
                onClicked: page.runUpdate()
            }
        }

        Repeater {
            model: page.archPending.slice(0, 40)
            delegate: SetRow {
                required property var modelData
                title: modelData.name
                sub: modelData.to !== "" ? modelData.from + " → " + modelData.to : ""
                valueText: modelData.to !== "" ? modelData.to : ""
            }
        }

        SetRow {
            visible: page.archPending.length > 40
            title: qsTr("And more")
            sub: qsTr("The full list is in the log below once the update runs")
            valueText: String(page.archPending.length - 40)
        }
    }

    // ══ Nyxus updates — the desktop, apps and tools themselves ══════════
    // Same button, same transaction: `Install updates` runs one
    // `pacman -Syu` that covers Arch and [nyxus] together, wrapped in the
    // snapshot pair (and snap-pac's), so the way back is the same too.
    SetCard {
        heading: qsTr("Nyxus updates")
        tone: page.tone
        note: !page.nyx.channel
              ? qsTr("This system has no Nyxus update channel yet. The desktop, apps and tools are updated by the next Nyxus release.")
              : qsTr("The desktop, apps and tools, signed by Nyxus. Installed with the button above, in the same snapshot-protected update.")

        SetRow {
            title: qsTr("Nyxus packages")
            sub: !page.nyx.channel ? qsTr("Channel not configured")
                 : (!page.nyxChecked ? qsTr("Checking the Nyxus channel")
                    : (page.nyx.nyxus.length === 0 && page.nyx.adopt.length === 0
                       ? qsTr("Nyxus is up to date")
                       : qsTr("%1 Nyxus update(s) waiting").arg(page.nyx.nyxus.length + page.nyx.adopt.length)))
            valueText: !page.nyxChecked ? "…" : String(page.nyx.nyxus.length + page.nyx.adopt.length)
        }

        SetRow {
            visible: page.nyx.adopt.length > 0
            title: qsTr("First Nyxus update")
            sub: qsTr("Takes over the files this install was set up with, so they can be updated from now on: %1").arg(page.nyx.adopt.join(", "))
        }

        Repeater {
            model: page.nyx.nyxus
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                SetRow {
                    Layout.fillWidth: true
                    title: modelData.name
                    sub: modelData.from + " → " + modelData.to
                    valueText: modelData.to
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s6
                    Layout.rightMargin: Theme.s4
                    text: (modelData.changes && modelData.changes.length > 0)
                          ? modelData.changes.slice(0, 8).map(function (c) { return "• " + c.replace(/^[0-9a-f]{7,} [0-9-]{10} /, ""); }).join("\n")
                            + (modelData.changes.length > 8 ? "\n" + qsTr("…and %1 more").arg(modelData.changes.length - 8) : "")
                          : qsTr("No verified changelog for this version")
                    color: Theme.textMuted
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.Wrap
                }
            }
        }

        SetRow {
            visible: page.nyx.shell_mode === "own"
            available: page.shellModeWhy === ""
            unavailableReason: page.shellModeWhy
            title: qsTr("Your desktop copy")
            sub: page.shellModeNote !== "" ? page.shellModeNote
                 : qsTr("This account runs its own copy of the desktop (~/.config/quickshell), which Nyxus updates do not change. Switching keeps your copy, renamed.")

            SetButton {
                text: qsTr("Use the updated desktop")
                glyph: ""
                tone: page.tone
                confirmText: qsTr("Switch at next login — your copy is kept")
                enabled: page.shellModeWhy === "" && !shellModeProc.running && page.shellModeNote === ""
                onClicked: shellModeProc.running = true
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

    property var history: []
    property bool historyRead: false
    property string historyNote: ""
    property bool historyAll: false
    property int historyOpen: -1

    function stamp(raw) {
        // "2026-11-19T05:22:24-0500" → a Date (JS wants the colon in the zone)
        var s = String(raw).replace(/([+-]\d\d)(\d\d)$/, "$1:$2");
        var d = new Date(s);
        return isNaN(d.getTime()) ? String(raw) : Qt.formatDateTime(d, "ddd d MMM yyyy, HH:mm");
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

    Process {
        id: historyProc
        running: false
        command: ["python3", page.io, "pacman-history", "30"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.historyRead = true;
                if (!v || !v.ok) {
                    page.history = [];
                    page.historyNote = v && v.error ? String(v.error)
                                                    : qsTr("The update log could not be read.");
                    return;
                }
                page.historyNote = "";
                page.history = v.transactions || [];
            }
        }
        onExited: function (code) { page.track(code, qsTr("Could not read the update history.")); }
    }

    // ── undo ────────────────────────────────────────────────────────────
    property bool undoProbed: false
    property bool undoAvailable: false
    property string undoReason: ""
    property var undoPlan: null          // the plan the person was SHOWN
    property string undoHeadline: ""
    property string undoDetail: ""
    property bool undoDone: false

    // snapper's dates are UTC; say them in local time like everything else.
    function snapTime(raw) {
        var d = new Date(String(raw).replace(" ", "T") + "Z");
        return isNaN(d.getTime()) ? String(raw) : Qt.formatDateTime(d, "ddd d MMM yyyy, HH:mm");
    }

    function planLine(p) {
        return qsTr("%1 · snapshots #%2 → #%3 · %4 package(s) · %5 file(s) would change back")
            .arg(page.snapTime(p.when)).arg(p.pre).arg(p.post)
            .arg(p.package_count).arg(p.files);
    }

    function undoExitText(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer in time — either the password prompt was not answered or the work ran past its limit. Nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        return "";
    }

    Process {
        id: undoCheck
        running: false
        command: ["env", page.execPath, "nyxus-undo", "check", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.undoProbed = true;
                if (!v) {
                    page.undoAvailable = false;
                    page.undoReason = qsTr("nyxus-undo is not installed, so updates cannot be undone from here.");
                    return;
                }
                page.undoAvailable = v.ok === true && !v.refusal;
                page.undoReason = page.undoAvailable ? "" : String(v.headline || "");
            }
        }
        onExited: function (code) {
            if (code === 127 && !page.undoProbed) {
                page.undoProbed = true;
                page.undoAvailable = false;
                page.undoReason = qsTr("nyxus-undo is not installed, so updates cannot be undone from here.");
            }
        }
    }

    Process {
        id: undoPreview
        running: false
        command: ["env", page.execPath, "timeout", "-k", "5", "180",
                  "pkexec", "nyxus-undo", "preview", "--json"]
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: undoPreview.outText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(undoPreview.outText); } catch (e) { v = null; }
            page.undoDone = false;
            if (v && v.ok && v.plan) {
                page.undoPlan = v.plan;
                page.undoHeadline = String(v.plan.label);
                page.undoDetail = page.planLine(v.plan);
                return;
            }
            page.undoPlan = null;
            if (v && v.headline) {
                page.undoHeadline = String(v.headline);
                page.undoDetail = String(v.detail || "");
            } else {
                page.undoHeadline = qsTr("Could not check what would be undone");
                page.undoDetail = page.undoExitText(code) !== "" ? page.undoExitText(code)
                                  : qsTr("nyxus-undo exited %1 without a readable answer.").arg(code);
            }
        }
    }

    Process {
        id: undoApply
        running: false
        property string outText: ""
        onRunningChanged: if (running) outText = ""
        stdout: StdioCollector { onStreamFinished: undoApply.outText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { v = JSON.parse(undoApply.outText); } catch (e) { v = null; }
            page.undoPlan = null;
            if (v && v.headline) {
                page.undoDone = v.ok === true;
                page.undoHeadline = String(v.headline);
                page.undoDetail = String(v.detail || "");
            } else {
                page.undoDone = false;
                page.undoHeadline = qsTr("The undo did not report back");
                page.undoDetail = page.undoExitText(code) !== "" ? page.undoExitText(code)
                                  : qsTr("nyxus-undo exited %1 without a readable answer.").arg(code);
            }
            historyProc.running = true;
        }
    }

    // Backstops in case `timeout` itself is missing or stuck.
    Timer {
        interval: 200000
        running: undoPreview.running
        onTriggered: if (undoPreview.running) undoPreview.running = false
    }
    Timer {
        interval: 3960000
        running: undoApply.running
        onTriggered: if (undoApply.running) undoApply.running = false
    }

    function runUndo() {
        if (undoApply.running || !page.undoPlan)
            return;
        var pair = String(page.undoPlan.pre) + ".." + String(page.undoPlan.post);
        undoApply.command = ["env", page.execPath, "timeout", "-k", "5", "3900",
                             "pkexec", "nyxus-undo", "apply", "--pair", pair,
                             "--confirm", "--json"];
        undoApply.running = true;
    }

    SetCard {
        heading: qsTr("Undo the last update")
        tone: page.tone
        note: qsTr("Puts back exactly what the last package change altered, and nothing else — work you did since is kept. A restore point is taken first, so the undo can itself be undone. Polkit asks for your password.")

        SetRow {
            glyph: "\uf2ea"
            title: qsTr("Undo the last package change")
            sub: !page.undoProbed ? qsTr("Checking whether undo works on this system")
                 : qsTr("Check first: you see what it was and what would change before anything happens")
            available: page.undoAvailable || !page.undoProbed
            unavailableReason: page.undoReason

            SetButton {
                text: qsTr("Check what it would undo")
                tone: page.tone
                busy: undoPreview.running
                busyText: qsTr("Waiting for password…")
                enabled: page.undoAvailable && !undoPreview.running && !undoApply.running
                onClicked: undoPreview.running = true
            }
        }

        SetRow {
            visible: page.undoHeadline !== ""
            glyph: page.undoDone ? "\uf00c" : (page.undoPlan ? "\uf05a" : "\uf071")
            title: page.undoHeadline
            sub: page.undoDetail
        }

        Repeater {
            model: page.undoPlan ? page.undoPlan.packages.slice(0, 12) : []
            delegate: SetRow {
                required property var modelData
                title: modelData.name
                sub: modelData.versions
                valueText: modelData.verb
            }
        }

        SetRow {
            visible: !!page.undoPlan && page.undoPlan.package_count > 12
            title: qsTr("And %1 more packages").arg(page.undoPlan ? page.undoPlan.package_count - 12 : 0)
        }

        SetRow {
            visible: !!page.undoPlan
            glyph: "\uf071"
            title: qsTr("Undo this change")
            sub: page.undoPlan && page.undoPlan.kernel && page.undoPlan.kernel.is_kernel
                 ? qsTr("This includes a kernel update: the start-up image is rebuilt afterwards. Restart when it finishes.")
                 : qsTr("Programs that are already open keep the new version until you restart them.")

            SetButton {
                text: qsTr("Undo this change")
                tone: page.tone
                danger: true
                confirmText: qsTr("Undo now — snapshot #%1 → #%2")
                             .arg(page.undoPlan ? page.undoPlan.pre : 0)
                             .arg(page.undoPlan ? page.undoPlan.post : 0)
                busy: undoApply.running
                busyText: qsTr("Undoing…")
                enabled: !!page.undoPlan && !undoApply.running && !page.updating
                onClicked: page.runUndo()
            }
        }
    }

    SetCard {
        heading: qsTr("Update history")
        tone: page.tone
        note: qsTr("Every install, update and removal pacman recorded in /var/log/pacman.log, newest first. Reading it changes nothing.")

        SetRow {
            visible: page.historyRead && page.history.length === 0
            title: page.historyNote !== "" ? page.historyNote : qsTr("No package changes are recorded yet")
        }

        Repeater {
            model: page.historyAll ? page.history : page.history.slice(0, 8)
            delegate: ColumnLayout {
                id: tx
                required property var modelData
                required property int index
                Layout.fillWidth: true
                spacing: 0

                SetRow {
                    glyph: tx.modelData.removed.length > 0 && tx.modelData.upgraded.length === 0
                           && tx.modelData.installed.length === 0 ? "\uf1f8"
                         : (tx.modelData.installed.length > 0 && tx.modelData.upgraded.length === 0
                            ? "\uf019" : "\uf021")
                    title: page.stamp(tx.modelData.when)
                    sub: page.txSummary(tx.modelData)

                    SetButton {
                        text: page.historyOpen === tx.index ? qsTr("Hide") : qsTr("Details")
                        tone: page.tone
                        onClicked: page.historyOpen = page.historyOpen === tx.index ? -1 : tx.index
                    }
                }

                Text {
                    renderType: Theme.textCrisp
                    visible: page.historyOpen === tx.index
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s6 + 20 + Theme.s5
                    Layout.rightMargin: Theme.s6
                    Layout.bottomMargin: Theme.s4
                    text: page.txDetail(tx.modelData)
                    color: Theme.textMuted
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    wrapMode: Text.WrapAnywhere
                }
            }
        }

        SetRow {
            visible: page.history.length > 8
            title: page.historyAll ? qsTr("Showing the last %1 changes").arg(page.history.length)
                                   : qsTr("%1 older changes").arg(page.history.length - 8)

            SetButton {
                text: page.historyAll ? qsTr("Show fewer") : qsTr("Show all")
                tone: page.tone
                onClicked: { page.historyAll = !page.historyAll; page.historyOpen = -1; }
            }
        }
    }

    // ══ TRK-1602 → TRK-1608 · REMOVED ON THE OWNER'S RULING ═══════════════
    //
    // "Split the console, keep the config" (owner, 2026-08-22, relayed by SUP).
    // The test is not whether a thing is about updates — it is whether the
    // thing CHANGES WITHOUT YOU. The post-update self-check verdict, the list
    // of failed checks and the rollback it offers all change on their own, so
    // they are not settings. This seat BUILT that card here, gated it, and
    // then deleted it on the ruling rather than ship a surface the owner has
    // said belongs somewhere else. It is specified for the Condition surface
    // in TRK-1608, feed and all.
    //
    // What is left is one line and NO control. A pointer with a button that
    // cannot do anything would be the launcher-honesty defect wearing a
    // signpost, and naming a surface that does not exist yet would be worse.
    SetCard {
        heading: qsTr("After an update")
        tone: page.tone
        note: qsTr("This page is the settings for updating. Whether the last update left this machine able to boot is a reading, not a setting.")

        SetRow {
            title: qsTr("Self-check verdict")
            sub: qsTr("Every update takes a snapshot pair and records a verdict afterwards — kernel, initramfs, bootloader, login, shell supervisor.")
        }
    }

    SetCard {
        heading: qsTr("Output")
        tone: page.tone
        visible: log.count > 0
        note: qsTr("This is pacman's own output, live. Nothing is hidden and no ")
              + "terminal is opened."

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 180
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            // TRK-3430: 16 was off the r-ladder. The flat `elevated` ground
            // stays — a live pacman console is an instrument body (the
            // Hardware page's own vocabulary), not chrome that must blend.
            radius: Theme.r2
            color: Theme.elevated
            border.width: Theme.hair
            border.color: Theme.lookSeam

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                // TRK-2913: 16 written twice as a literal is s6, the rung the
                // rest of this file uses. Same pixels, one vocabulary.
                anchors.leftMargin: Theme.s6
                anchors.rightMargin: Theme.s6
                anchors.topMargin: 1
                height: 1
                color: Theme.soften(Qt.color(Theme.paintLayers.glacier[6]), Theme.gSunk)
            }

            ListView {
                ScrollRail { flick: logView }
                id: logView
                anchors.fill: parent
                anchors.margins: Theme.s4
                clip: true
                model: log
                boundsBehavior: Flickable.StopAtBounds
                onCountChanged: if (page.updating && !logView.moving) logView.positionViewAtEnd()

                delegate: Text {
                    renderType: Theme.textCrisp
                    required property string line
                    width: logView.width
                    text: line
                    color: /error|failed|cannot/i.test(line) ? Theme.danger
                         : /warning/i.test(line) ? Theme.warn
                         : Theme.textMuted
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
        note: qsTr("Firmware updates come from the vendor through fwupd. They install ")
              + "on the next restart, and some of them cannot be undone."

        SetRow {
            title: qsTr("Firmware")
            sub: page.firmware.length === 0
                 ? qsTr("No firmware updates offered")
                 : (page.firmware.length === 1
                    ? qsTr("1 firmware update offered — %1").arg(page.firmware.join(" · "))
                    : qsTr("%1 firmware updates offered — %2").arg(page.firmware.length).arg(page.firmware.join(" · ")))
            valueText: page.firmware.length === 0 ? "0" : String(page.firmware.length)
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Check")
                glyph: ""
                tone: page.tone
                busy: fw.running
                onClicked: fw.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Checking automatically")
        tone: page.tone
        note: qsTr("Checking is safe and quiet. Installing is never automatic — an ")
              + "update that reboots your machine while you are working is not "
              + "a feature. Off writes ~/.config/nyxus/update-check.disabled, "
              + "which the user timer already honours."

        SetRow {
            title: qsTr("Background check")
            sub: qsTr("Check for updates in the background")

            SetSwitch {
                tone: page.tone
                checked: page.autoCheck
                onToggled: function (v) { page.syncAutoCheckFile(v); }
            }
        }

        SetRow {
            title: qsTr("How often")
            sub: qsTr("The user timer is every 6 hours. Hourly / daily / weekly stones are not wired to that timer.")
            valueText: qsTr("6 hours")
        }

        SetRow {
            title: qsTr("Snapshot first")
            sub: qsTr("So the whole update can be rolled back from Backup (Condition, not Accounts)")

            SetSwitch { key: "updates_snapshot"; defaultValue: true; tone: page.tone }
        }

        SetRow {
            title: qsTr("Backup & rollback")
            sub: qsTr("Snapshots on this disk — Condition opens the same page")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }

    SetCard {
        heading: qsTr("Reload the desktop")
        tone: page.tone
        note: qsTr("None of these log you out or close your windows. If the desktop ")
              + "ever looks wrong after an update, these are the two things to "
              + "try before restarting."

        SetRow {
            title: qsTr("Reload shell")
            sub: qsTr("Rebuilds the taskbar, the Start menu, the panels and this window from their current source. Your windows are untouched.")

            SetButton {
                text: qsTr("Reload shell")
                glyph: ""
                tone: page.tone
                danger: true
                confirmText: qsTr("Reload now — this window will blink")
                onClicked: Quickshell.reload(false);
            }
        }

        SetRow {
            title: qsTr("Reload Hyprland")
            sub: qsTr("Re-reads hyprland.conf — window rules, borders, gestures, keybinds. Windows and workspaces stay exactly as they are.")

            SetButton {
                text: qsTr("Reload Hyprland")
                glyph: ""
                tone: page.tone
                busy: hyprReload.running
                onClicked: hyprReload.running = true
            }
        }

        SetRow {
            title: qsTr("Re-apply input")
            sub: qsTr("Pushes pointer speed, key repeat, layout and cursor to the compositor again — the same thing that happens at login")

            SetButton {
                text: qsTr("Re-apply")
                glyph: ""
                tone: page.tone
                onClicked: HyprApply.apply()
            }
        }
    }

    SetResetRow {
        what: qsTr("Updates")
        keys: ["updates_autocheck", "updates_snapshot"]
    }

    Process {
        id: hyprReload
        running: false
        command: ["hyprctl", "reload"]
        onExited: function (code) { if (code !== 0) console.warn("[Updates] hyprctl reload exited code " + code); }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Updates: hyprctl reload — " + m);
            }
        }
    }
}
