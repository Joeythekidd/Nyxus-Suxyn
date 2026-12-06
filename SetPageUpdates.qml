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
    blurb: qsTr("What is waiting, installing it, and reloading the desktop.")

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
    property bool fwChecked: false
    property string fwAt: ""
    property string checkedAt: ""
    property string autoNote: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    ListModel { id: log }
    property int logCap: 400

    readonly property bool autoCheck: SettingsStore.boolValue("updates_autocheck", true)
    // TRK-3419: `updates_interval` deleted — nothing ever wrote it, nothing
    // in this file used it, and the "How often" row is deliberately the
    // honest hard-coded "6 hours" the timer actually runs at.
    // Q-036: it is read from the timers now (updates-io.py cadence), so the caption can never disagree with them.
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
        page.loadExtras();
        page.check();
        historyProc.running = true;
        undoCheck.running = true;
    }

    Component.onCompleted: {
        page.loadExtras();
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
            // said on the Background check row itself, not as a line above the page (batch 4)
            page.autoNote = code === 0 ? "" : qsTr("Could not save that choice · it is still as shown");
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
        : (!page.shellHelperHere ? qsTr("Not available · the switching tool is not installed")
           : (!page.shellSystemHere ? qsTr("Not available · the updated desktop is not installed, so there is nothing to switch to")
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
                        page.checkNote = qsTr("Update information is not available right now. "
                                       + "Nothing has been checked or changed.");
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
                page.checkedAt = Qt.formatDateTime(new Date(), "HH:mm");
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
                 ? qsTr("Taking a snapshot first, then updating.")
                 : qsTr("Updating without a snapshot."));
        // ONE updater (TRK-1282): snapshot → pkexec pacman -Syu → self-check
        // all live in nyxus-update; this page streams its output. The inline
        // sequence below is the fallback for a checkout without the CLI.
        updater.command = ["sh", "-c", `
            snap="$1"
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
            if [ -x /usr/bin/pkexec ]; then
              /usr/bin/pkexec /usr/bin/pacman -Syu --noconfirm 2>&1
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
                page.fwChecked = true;
                page.fwAt = Qt.formatDateTime(new Date(), "HH:mm");
            }
        }
    }

    // ── Q-036: what this machine really does, and what the last update changed ───────────────
    // updates-io.py is read-only: `cadence` reads the two timers, `notes` the pacman record.
    property var cad: ({ ok: false, install_enabled: false, install: "", check_enabled: false, check: "" })
    property var notes: ({ found: false, groups: [] })
    property bool notesLoaded: false
    readonly property string checkEvery: page.cad.check_enabled && page.cad.check !== "" ? page.cad.check : ""
    // "Looks for updates every 6 hours · installs daily around 05:00 (snapshot first)"
    readonly property string cadenceLine: {
        if (!page.cad.ok) return qsTr("Could not read the update schedule");
        var chk = page.cad.check_enabled && page.cad.check !== "" ? qsTr("Looks for updates %1").arg(page.cad.check)
                                                                    : qsTr("Background looking is off");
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
                           sub: qsTr("The full list is in Update history below") });
        }
        return out;
    }
    function loadExtras() {
        if (!cadProc.running) cadProc.running = true;
        if (!notesProc.running) notesProc.running = true;
        UpdateWatch.checkRestart();
    }
    function reasonLine(r) {
        if (r.kind === "kernel") return qsTr("Kernel %1 is running, %2 is installed").arg(r.running).arg(r.installed);
        if (r.kind === "nvidia") return qsTr("NVIDIA driver %1 is loaded, %2 is installed").arg(r.running).arg(r.installed);
        return qsTr("%1 was updated after this start (%2 → %3)").arg(r.package).arg(r.running).arg(r.installed);
    }
    Process {
        id: cadProc
        running: false
        command: ["python3", Quickshell.shellPath("updates-io.py"), "cadence"]
        onExited: function (code) { if (code !== 0) console.warn("[Updates] cadence read exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: { try { page.cad = JSON.parse(String(this.text)); } catch (e) { page.cad = ({ ok: false }); } }
        }
    }
    Process {
        id: notesProc
        running: false
        command: ["python3", Quickshell.shellPath("updates-io.py"), "notes"]
        onExited: function (code) { if (code !== 0) console.warn("[Updates] notes read exited code " + code); }
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = null; }
                page.notes = (j && j.ok && j.found) ? j : ({ found: false, groups: [] });
                page.notesLoaded = true;
            }
        }
    }

    // ONE count of what is waiting (batch 4): the summary chip said "Up to date" while the Nyxus row
    // below it said "5 Nyxus update(s) waiting", because the chip left out the packages a first
    // Nyxus update adopts. Every line on the page now reads these three numbers.
    readonly property int nyxPending: page.nyxChecked ? page.nyx.nyxus.length + page.nyx.adopt.length : 0
    readonly property int _pendingTotal: page.archPending.length + page.nyxPending
    readonly property bool canInstall: page.pending.length > 0 || page.nyx.adopt.length > 0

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
                 ? qsTr("Planned for tonight at %1 · cancel it any time").arg(Qt.formatDateTime(new Date(UpdateWatch.tonightAt * 1000), "HH:mm"))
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
    SetCard {
        heading: qsTr("Updates")
        tone: page.tone
        note: page.checkNote !== "" ? page.checkNote
              : qsTr("Checking changes nothing on your computer. A snapshot is taken automatically before anything is installed.")

        SetRow {
            disc: "system-software-update"
            icon: "refresh"
            implicitHeight: Theme.gramRowHero
            title: page.updating ? qsTr("Installing updates")
                 : !page.checked ? qsTr("Checking for updates")
                 : page.checkNote !== "" ? qsTr("Updates could not be checked")
                 : page._pendingTotal === 0 ? qsTr("Everything is up to date")
                 : page.plural(page._pendingTotal, qsTr("1 update is waiting"), qsTr("%1 updates are waiting"))
            sub: page.updating ? qsTr("The installer's output is shown below")
                 : !page.checked ? qsTr("Looking at what is waiting · nothing is changed")
                 : page.checkNote !== "" ? qsTr("Nothing has been checked or changed")
                 : qsTr("%1 · %2 · checked at %3")
                       .arg(page.plural(page.archPending.length, qsTr("1 system package"), qsTr("%1 system packages")))
                       .arg(page.plural(page.nyxPending, qsTr("1 Nyxus update"), qsTr("%1 Nyxus updates")))
                       .arg(page.checkedAt)
            chip: page.updating ? qsTr("Installing")
                : !page.checked ? qsTr("Checking")
                : page.checkNote !== "" ? qsTr("Not checked")
                : page._pendingTotal === 0 ? qsTr("Up to date") : qsTr("%1 waiting").arg(page._pendingTotal)
            chipTone: page.updating || !page.checked ? "dim" : (page.checkNote !== "" || page._pendingTotal > 0 ? "warn" : "ok")
        }

        SetRow {
            icon: "search"
            title: qsTr("Check for updates")
            sub: page.autoCheck ? (page.checkEvery !== "" ? qsTr("Also checked in the background %1").arg(page.checkEvery)
                                                        : qsTr("Also checked in the background"))
                                : qsTr("Background checking is off · check here when you want")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !page.updating
                    text: qsTr("Check now")
                    tone: page.tone
                    busy: checker.running || nyxChecker.running
                    busyText: qsTr("Checking…")
                    onClicked: { page.check(); fw.running = true; }
                }
            }
        }

        // Shown only when there is something to install (it was a red button with nothing behind it)
        SetRow {
            visible: page.canInstall || page.updating
            icon: "dl"
            title: qsTr("Install updates")
            sub: page.snapBefore ? qsTr("Takes a snapshot first, then installs everything listed below · asks for your password")
                                 : qsTr("Installs everything listed below · Snapshot first is off · asks for your password")

            SetButton {
                text: qsTr("Install")
                tone: page.tone
                danger: true
                confirmText: page.snapBefore ? qsTr("Install now · snapshot first") : qsTr("Install now · no snapshot")
                busy: page.updating
                busyText: qsTr("Installing…")
                onClicked: page.runUpdate()
            }
        }
    }

    SetCard {
        heading: qsTr("System packages")
        tone: page.tone
        summary: page.checked && page.archPending.length > 0 ? String(page.archPending.length) : ""

        SetRow {
            icon: "box"
            title: qsTr("System packages")
            sub: !page.checked ? qsTr("Checking for updates")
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
        note: !page.nyx.channel
              ? qsTr("This system has no Nyxus update source yet. The desktop, apps and tools update with the next Nyxus release.")
              : qsTr("The desktop, apps and tools, signed by Nyxus. Installed with Install updates above, in the same protected update.")

        SetRow {
            icon: "dl"
            title: qsTr("Nyxus packages")
            sub: !page.nyx.channel ? qsTr("No update source set up")
                 : (!page.nyxChecked ? qsTr("Checking for Nyxus updates")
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
                sub: modelData.from + " → " + modelData.to + ". "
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
                    visible: page.shellModeWhy === "" && page.shellModeNote === ""
                    text: qsTr("Use the updated desktop")
                    tone: page.tone
                    // it moves this account's own desktop copy aside at the next sign-in: it asks twice
                    danger: true
                    confirmText: qsTr("Switch at next sign-in · your copy is kept")
                    busy: shellModeProc.running
                    onClicked: shellModeProc.running = true
                }
            }
        }

        // Q-036 / upd-channel: which Nyxus releases this computer follows. Stable is the default and what every
        // computer follows today. Testing is the same list shown early the day a testing source is published;
        // none is, so the page says so instead of pretending the choice changes anything yet.
        SetRow {
            icon: "dl"
            title: qsTr("Update channel")
            sub: SettingsStore.stringValue("update_channel", "stable") === "testing"
                 ? qsTr("Testing: Nyxus releases early. No testing source is published yet, so you get the same updates as Stable today.")
                 : qsTr("Stable: tested Nyxus releases only. This is the default.")

            SetChoice {
                tone: page.tone
                key: "update_channel"
                defaultValue: "stable"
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
        // a failed read is said on the history row itself, once (it was also a line above the page)
        onExited: function (code) {
            if (code !== 0 && page.historyNote === "") {
                page.historyRead = true;
                page.historyNote = qsTr("The update log could not be read");
            }
        }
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
        return qsTr("%1 · snapshots #%2 → #%3 · %4 · %5 would change back")
            .arg(page.snapTime(p.when)).arg(p.pre).arg(p.post)
            .arg(page.plural(p.package_count, qsTr("1 package"), qsTr("%1 packages")))
            .arg(page.plural(p.files, qsTr("1 file"), qsTr("%1 files")));
    }

    function undoExitText(code) {
        if (code === 124 || code === 137)
            return qsTr("No answer in time · either the password prompt was not answered or the work ran past its limit. Nothing was changed.");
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
                    page.undoReason = qsTr("The undo tool is not installed, so updates cannot be undone from here.");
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
                page.undoReason = qsTr("The undo tool is not installed, so updates cannot be undone from here.");
            }
        }
    }

    Process {
        id: undoPreview
        running: false
        command: ["env", page.rootPath, "timeout", "-k", "5", "180",
                  "/usr/bin/pkexec", "nyxus-undo", "preview", "--json"]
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
                                  : qsTr("The undo tool stopped (%1) without a readable answer.").arg(code);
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
                                  : qsTr("The undo tool stopped (%1) without a readable answer.").arg(code);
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
        undoApply.command = ["env", page.rootPath, "timeout", "-k", "5", "3900",
                             "/usr/bin/pkexec", "nyxus-undo", "apply", "--pair", pair,
                             "--confirm", "--json"];
        undoApply.running = true;
    }

    // Shown when undo can work here; on a system without the undo tool the section is not drawn at all
    // (it used to stay as an empty gap with a hidden row in it).
    SetCard {
        heading: qsTr("Undo the last update")
        tone: page.tone
        visible: !page.undoProbed || page.undoAvailable || page.undoHeadline !== ""
        note: qsTr("Puts back exactly what the last package change altered, and nothing else. Work you did since is kept. A restore point is taken first, so the undo can itself be undone. It asks for your password.")

        SetRow {
            icon: "undo"
            title: qsTr("Undo the last package change")
            sub: !page.undoProbed ? qsTr("Checking whether undo works on this system")
                 : (page.undoAvailable ? qsTr("You see what would change before anything happens · asks for your password")
                                       : page.undoReason)

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.undoAvailable && !undoApply.running
                    text: qsTr("Check first")
                    tone: page.tone
                    busy: undoPreview.running
                    busyText: qsTr("Waiting for password…")
                    onClicked: undoPreview.running = true
                }
            }
        }

        SetRow {
            visible: page.undoHeadline !== ""
            icon: page.undoDone ? "check" : (page.undoPlan ? "list" : "warn")
            title: page.undoHeadline
            sub: page.undoDetail
        }

        Repeater {
            model: page.undoPlan ? page.undoPlan.packages.slice(0, 12) : []
            delegate: SetRow {
                required property var modelData
                icon: "box"
                title: modelData.name
                sub: modelData.verb + " · " + modelData.versions
            }
        }

        SetRow {
            visible: !!page.undoPlan && page.undoPlan.package_count > 12
            icon: "list"
            title: page.plural(page.undoPlan ? page.undoPlan.package_count - 12 : 0,
                               qsTr("1 more package"), qsTr("%1 more packages"))
        }

        SetRow {
            visible: !!page.undoPlan
            icon: "undo"
            title: qsTr("Undo this change")
            sub: page.undoPlan && page.undoPlan.kernel && page.undoPlan.kernel.is_kernel
                 ? qsTr("This includes a kernel update: the start-up image is rebuilt afterwards. Restart when it finishes.")
                 : qsTr("Programs that are already open keep the new version until you restart them.")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: !page.updating
                    text: qsTr("Undo")
                    tone: page.tone
                    danger: true
                    confirmText: qsTr("Undo now · snapshot #%1 to #%2")
                                 .arg(page.undoPlan ? page.undoPlan.pre : 0)
                                 .arg(page.undoPlan ? page.undoPlan.post : 0)
                    busy: undoApply.running
                    busyText: qsTr("Undoing…")
                    onClicked: page.runUndo()
                }
            }
        }
    }

    // ══ WHAT CHANGED in the last update, in plain words (Q-036 / upd-notes) ══════════════════════════════
    SetCard {
        heading: qsTr("What changed in the last update")
        tone: page.tone
        note: page.notes.found
              ? qsTr("Read from the update record · %1 · %2").arg(Qt.formatDateTime(new Date(page.notes.when), "d MMM HH:mm")).arg(page.notes.summary)
              : qsTr("Nothing has been updated yet, or the update record could not be read.")

        SetRow {
            visible: !page.notes.found
            icon: "history"
            title: page.notesLoaded ? qsTr("No update recorded") : qsTr("Reading the update record")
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
            visible: page.historyRead && page.history.length === 0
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

                    SetButton {
                        text: page.historyOpen === tx.index ? qsTr("Hide") : qsTr("Details")
                        tone: page.tone
                        onClicked: page.historyOpen = page.historyOpen === tx.index ? -1 : tx.index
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
                    sub: qsTr("Copy the row above for the whole list")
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
        visible: log.count > 0
        note: qsTr("This is the installer's own output as it happens. Nothing is hidden.")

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
                    textFormat: Text.PlainText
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
        note: qsTr("Firmware updates come from the maker of your hardware. They install ")
              + qsTr("on the next restart, and some of them cannot be undone.")

        SetRow {
            icon: "chip"
            title: qsTr("Firmware")
            sub: !page.fwChecked ? qsTr("Not checked yet · checking changes nothing")
                 : (page.firmware.length === 0
                    ? qsTr("No firmware updates offered · checked at %1").arg(page.fwAt)
                    : page.plural(page.firmware.length, qsTr("1 firmware update offered"), qsTr("%1 firmware updates offered"))
                      + " · " + page.firmware.join(" · "))

            SetButton {
                text: qsTr("Check")
                tone: page.tone
                busy: fw.running
                busyText: qsTr("Checking…")
                onClicked: fw.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Checking automatically")
        tone: page.tone
        note: page.cad.install_enabled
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
            sub: qsTr("Reads the Hyprland settings again · windows and workspaces stay as they are")

            SetButton {
                text: qsTr("Reload")
                tone: page.tone
                busy: hyprReload.running
                onClicked: hyprReload.running = true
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
