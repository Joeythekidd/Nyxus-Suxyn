pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Storage.
//
// Backend: df + lsblk, streamed INTO this window. No terminal. Mount/eject
// for removable media is the USB page (udisks), not a second copy here.
//
// TRK-4300: "Free up space" (cleanups with sizes shown first) and an
// on-demand "What is using space" breakdown. See the block above measure.
//
// DIRECTION A (Settings batch 1, 2026-11-28). One column, one row pattern:
//   · the system disk is ONE row (its share as the hairline meter and the value), its state the
//     section's chip; the summary row that said the same figures again is gone;
//   · Free up space: each row carries ONE thing on the right, its button when there is something
//     to remove (the size is in the caption) or the size when there is nothing to do (it showed a
//     value and a dimmed button side by side, the button greyed with no reason);
//   · drives are NOT listed a second time (they were listed twice here, as VOLUMES from lsblk with
//     upper-cased kernel names and again as DISK MANAGEMENT, and a third time on Drives). Opening,
//     closing, ejecting and formatting are the Drives page's ("All drives" goes there; it shows
//     what a format erases and asks for the name - this page had a second, weaker format form).
//     What only this page's tool does stays here, one row per disk or encrypted volume with its one
//     action inside the row: Check health (SMART) or Unlock. The strip of Mount / Unmount / Unlock /
//     SMART buttons under a "Selected" pseudo-row is gone;
//   · Trash is offered once (Free up space), and its section keeps the weekly switch and Open;
//   · results are the section's chip when they went through, a banner when they did not.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    title: qsTr("Storage")
    blurb: qsTr("Disks, free space, and what is mounted.")

    // A command that fails says so in ONE banner at the top of the page, in the row family
    // (SetPage's own failure note is loose amber text above the first section; batch 1 retires it
    // on this page). The note clears itself when the same command next succeeds.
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
    // asked again while the page is in view (the drives after an unlock or a health check, the full count): a good
    // answer stands until the next one is in, a failed one gives way to "reading"
    function again(state) { return state === "good" ? "good" : "reading"; }

    property string dfState: "unread"          // df: the system disk
    property string listState: "unread"        // nyxus-storage list: every drive
    property string measureState: "unread"     // what each cleanup would free
    property string anaState: "unread"         // the full count
    property string weekState: "unread"        // the weekly timer
    function waits(state) { return state === "unread" || state === "reading"; }
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    property var problems: []
    function problem(code, msg) {
        if (code !== 0) {
            if (page.problems.indexOf(msg) < 0)
                page.problems = page.problems.concat([msg]);
        } else {
            page.problems = page.problems.filter(function (x) { return x !== msg; });
        }
    }
    SetBanner {
        visible: page.problems.length > 0
        text: page.problems.join(" · ")
    }

    property string rootLine: ""
    property bool trashWeekly: false
    property string trashNote: ""
    property var managedDisks: []
    property var storageTools: ({})
    property string listNote: ""           // why the list could not be read: the next read ends it
    property string actionNote: ""         // what an unlock or a health check answered: only the next one, or leaving, ends it
    property bool actionOk: true
    property var smartNotes: ({})          // device path -> the last SMART answer for it
    property string actionPath: ""         // the device the running action is for

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        // they left and came back: what an earlier press answered is told
        if (!cleaner.running) page.cleanNote = "";      // the ok flags stay: a button may still be ending on them
        if (!diskAction.running) page.actionNote = "";
        page.trashNote = "";
        page.problems = [];
        page.smartNotes = ({});                         // a disk's health is said again when it is checked again
        page.readAll();
    }

    Component.onCompleted: {
        page.readAll();
        // arrived from the low-disk-space toast (DiskGuardian): count everything at once
        if (Bus.storageAuto) {
            Bus.storageAuto = false;
            page.analyse();
        }
    }
    // Each of these takes a run that begins now and lets go of the figures from before it (VER-0561). The full count is not
    // among them: it runs only when asked, and it carries the time it was made.
    function readAll() { page.readDisk(); page.readList(); page.readWeekly(); page.measureAnew(); }
    function readDisk() { page.dfState = "reading"; page.rootLine = ""; collector.fresh(); }
    function readList() { page.listState = "reading"; page.managedDisks = []; diskList.fresh(); }
    function readWeekly() { page.weekState = "reading"; trashWeeklyProbe.fresh(); }
    function measureAnew() { page.measureState = "reading"; measure.fresh(); }
    // a disk that could not be read is asked again by itself (this page has no button for it)
    Timer {
        interval: 20000; repeat: true
        running: (page.dfState === "failed" || page.listState === "failed" || page.weekState === "failed") && !!(page.Window.window && page.Window.window.visible)
        onTriggered: { if (page.dfState === "failed") page.readDisk(); if (page.listState === "failed") page.readList(); if (page.weekState === "failed") page.readWeekly(); }
    }
    Connections {
        target: Bus
        // the page is already open when the toast is tapped
        function onStorageAutoChanged() { if (Bus.storageAuto) { Bus.storageAuto = false; page.measureAnew(); page.analyse(); } }
    }
    // ══ TRK-4300 · FREE UP SPACE + WHAT IS USING SPACE ═══════════════════
    // Every cleanup shows what it would reclaim BEFORE its button, is a
    // magma (danger) button with a confirm, and re-measures afterwards — the
    // number after the click is read from disk again, never subtracted.
    // Privileged ones go through pkexec with the HardwareCaps bounded pattern
    // (timeout -k 5 N; 124 = no answer, 126/127 = dismissed / not allowed).
    // The measure is cheap (du on a few small trees, dry runs, pacman -Qdtq)
    // and runs at low priority on open. The full breakdown is slow (a du over
    // the whole home) so it runs ONLY when Analyse is pressed.
    readonly property bool measured: page.measureState === "good"
    property var clean: ({})
    property string cleanNote: ""
    property bool cleanOk: true
    readonly property bool analysed: page.anaState === "good"
    // ideas-1201: Downloads older than N days (read-only count; moving them to the Trash asks first)
    readonly property int dlDays: SettingsStore.numberValue("diskfree_dl_days", 90)
    readonly property string dlDir: Quickshell.env("XDG_DOWNLOAD_DIR") || (Quickshell.env("HOME") + "/Downloads")
    // the count belongs to the age it was asked for: after another choice it is measured anew
    readonly property bool dlKnown: page.known("DL_OLD") && page.cleanValue("DL_DAYS", "") === String(page.dlDays)
    onDlDaysChanged: if (!page.waits(page.measureState)) page.measureAnew()
    readonly property var dlOld: {
        var f = String(page.dlKnown ? page.cleanValue("DL_OLD", "0 0") : "0 0").trim().split(" ");
        return { n: parseInt(f[0], 10) || 0, bytes: Number(f[1]) || 0 };
    }
    property var homeRows: []
    property var systemRows: []
    property real homeTotal: 0
    property int rootSnapshots: -1         // -1 = no access, -2 = there is no snapshot folder
    property double countedAt: 0
    // nowMs moves on each minute: a count from another day says its day
    readonly property string analyseNote: page.countedAt === 0 ? ""
        : qsTr("Measured %1").arg(Qt.formatDateTime(new Date(page.countedAt), (new Date(page.countedAt).toDateString() === new Date(page.nowMs).toDateString() ? "" : "d MMM, ") + Prefs.timeFmt))

    function fmtBytes(b) {
        var n = Number(b);
        if (!(n >= 0))
            return "—";
        var u = ["B", "KiB", "MiB", "GiB", "TiB"];   // 1024-based
        var i = 0;
        while (n >= 1024 && i < u.length - 1) { n /= 1024; ++i; }
        return (i === 0 ? String(Math.round(n)) : n.toFixed(n >= 100 ? 0 : 1)) + " " + u[i];
    }

    // "123.4M" / "1.2G" (journalctl, paccache) → bytes.
    function parseHuman(s) {
        var m = String(s || "").match(/([\d.]+)\s*([KMGT]?)i?B?/);
        if (!m)
            return -1;
        var mult = { "": 1, "K": 1024, "M": 1048576, "G": 1073741824, "T": 1099511627776 };
        return parseFloat(m[1]) * mult[m[2]];
    }

    function cleanValue(k, fallback) {
        var v = page.clean[k];
        return v === undefined ? fallback : v;
    }

    // Measured is not the same as answered: each line has its own reading, and an empty one says that tool gave
    // no answer. Nothing may be called empty, clean or in use from it.
    function known(k) { return page.measured && String(page.cleanValue(k, "")).trim() !== ""; }
    readonly property string notMeasured: page.measureState === "failed" || page.measured ? qsTr("Could not be measured") : qsTr("Measuring…")

    readonly property var orphans: {
        var s = String(page.cleanValue("ORPHANS", "")).trim();
        return s === "" || s === "-" ? [] : s.split(/\s+/);
    }
    readonly property int flatpakUnused: parseInt(page.cleanValue("FLATPAK_UNUSED", "0"), 10) || 0
    readonly property bool hasPaccache: page.cleanValue("HAVE_PACCACHE", "1") === "1"
    readonly property bool hasFlatpak: page.cleanValue("HAVE_FLATPAK", "1") === "1"
    readonly property bool hasPkexecTool: page.cleanValue("HAVE_PKEXEC", "1") === "1"
    readonly property string thumbsDir: (Quickshell.env("XDG_CACHE_HOME")
                                         || (Quickshell.env("HOME") + "/.cache")) + "/thumbnails"

    // { n, bytes, known }: "-" is paccache finding nothing, an empty value is paccache not answering
    function pacSaved(k) {
        // "==> finished dry run: 12 candidates (disk space saved: 1.23 GiB)"
        var line = String(page.cleanValue(k, ""));
        var m = line.match(/(\d+)\s+candidates?.*saved:\s*([\d.]+\s*[KMGT]?i?B)/);
        if (!m)
            return { n: 0, bytes: 0, known: line === "-" };
        return { n: parseInt(m[1], 10), bytes: page.parseHuman(m[2]), known: true };
    }
    readonly property var pacOld: page.pacSaved("PAC_DRY")
    readonly property var pacGone: page.pacSaved("PAC_DRYU")

    Reading {
        id: measure
        running: false
        // Fixed script, nothing interpolated. KEY<TAB>value per line.
        command: page.within(300, ["nice", "-n", "19", "sh", "-c",
            'e() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'have() { command -v "$1" >/dev/null 2>&1 && echo 1 || echo 0; }\n'
          + 'e HAVE_PACCACHE "$(have paccache)"; e HAVE_FLATPAK "$(have flatpak)"; e HAVE_PKEXEC "$(have pkexec)"\n'
          + 'e PKG "$(du -sb /var/cache/pacman/pkg 2>/dev/null | cut -f1)"\n'
          + 'if command -v paccache >/dev/null 2>&1; then\n'
          // "-" = it ran and found nothing; empty = it did not answer
          + '  pc() { po=$(paccache --nocolor "$1" 2>/dev/null) || return; pl=$(printf "%s\\n" "$po" | tail -n1); case "$pl" in *saved*) echo "$pl";; *) echo "-";; esac; }\n'
          + '  e PAC_DRY "$(pc -dk2)"; e PAC_DRYU "$(pc -duk0)"\n'
          + 'fi\n'
          + 'e JOURNAL "$(LC_ALL=C journalctl --disk-usage 2>/dev/null | sed -n "s/.*take up \\([0-9.]*[KMGT]\\?\\).*/\\1/p")"\n'
          // files and bytes in a folder; no folder is honestly nothing, a tool that died is an empty answer
          + 'hold() { [ -e "$1" ] || { echo "0 0"; return; }; l=$(find "$1" -mindepth 1 "$2" "$3" 2>/dev/null) || return; b=$(du -sb "$1" 2>/dev/null | cut -f1); [ -n "$b" ] && echo "$(printf %s "$l" | grep -c "") $b"; }\n'
          + 't="${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files"\n'
          + 'e TRASH "$(hold "$t" -maxdepth 1)"\n'
          + 'e THUMBS "$(hold "${XDG_CACHE_HOME:-$HOME/.cache}/thumbnails" -type f)"\n'
          // Downloads older than N days ($1): how many files and how many bytes (nothing is touched)
          + 'd="${XDG_DOWNLOAD_DIR:-$HOME/Downloads}"; e DL_DAYS "$1"\n'
          + 'if [ ! -d "$d" ]; then e DL_OLD "0 0"; else\n'
          + '  l=$(find "$d" -type f -mtime +"$1" -printf "%s\\n" 2>/dev/null); lrc=$?\n'
          + '  if [ "$lrc" -eq 0 ] || [ -n "$l" ]; then e DL_OLD "$(printf "%s\\n" "$l" | awk \'NF{n++; s+=$1} END{printf "%d %d", n, s}\')"; else e DL_OLD ""; fi\n'
          + 'fi\n'
          // pacman answers 1 for "none" and for a failure alike; only a failure has something to say
          + 'o=$(pacman -Qdtq 2>/dev/null); orc=$?; o=$(printf "%s\\n" "$o" | tr "\\n" " " | sed "s/ *$//")\n'
          + 'if [ -n "$o" ]; then e ORPHANS "$o"\n'
          + '  e ORPHAN_SIZE "$(LC_ALL=C pacman -Qi $o 2>/dev/null | awk -F": " \'/^Installed Size/{split($2,a," "); m=(a[2]=="KiB")?1024:(a[2]=="MiB")?1048576:(a[2]=="GiB")?1073741824:1; t+=a[1]*m} END{printf "%d", t}\')"\n'
          + 'elif [ "$orc" -le 1 ] && [ -z "$(pacman -Qdtq 2>&1)" ] && pacman -Qq pacman >/dev/null 2>&1; then e ORPHANS "-"\n'
          + 'else e ORPHANS ""; fi\n'
          + 'if command -v flatpak >/dev/null 2>&1; then\n'
          // Answer "n" to flatpak's own prompt: it lists what --unused would
          // remove and then removes nothing. There is no --dry-run. A flatpak
          // that dies prints nothing at all, and an empty stream must stay an
          // empty answer: grep -c would turn it into a confident 0.
          + '  fo=$(printf "n\\n" | timeout 20 flatpak uninstall --unused 2>/dev/null); frc=$?\n'
          // exit 0 = it ran and found nothing (its note may go to stderr);
          // output = it listed; neither = the reader died, and that is said.
          // Words without a list from one that failed are its complaint, not a count of 0.
          + '  fn=$(printf %s "$fo" | grep -cE "^[[:space:]]*[0-9]+\\.[[:space:]]+[A-Za-z]")\n'
          + '  if [ "$frc" -eq 0 ] || [ "$fn" -gt 0 ]; then\n'
          + '    e FLATPAK_UNUSED "$fn"\n'
          + '  else\n'
          + '    e FLATPAK_UNUSED ""\n'
          + '  fi\n'
          + 'fi\n'
          + 'e END 1\n', "sh", String(page.dlDays)])
        onAnswered: function (code, text) {
            const out = {};
            for (const l of text.split("\n")) {
                const p = l.indexOf("\t");
                if (p > 0) out[l.slice(0, p)] = l.slice(p + 1);
            }
            const good = out.END === "1";           // it got to its last line
            page.clean = good ? out : ({});
            page.measureState = good ? "good" : "failed";
            if (good && out.DL_DAYS !== String(page.dlDays)) page.measureAnew();
        }
    }

    // One runner for every cleanup, so two can never race each other or the
    // pacman lock. `what` names the row that is busy.
    function runClean(what, argv) {
        if (cleaner.running)
            return;
        page.cleanNote = "";
        page.cleanOk = false;               // not done until it is
        cleaner.what = what;
        cleaner.asks = argv.indexOf("/usr/bin/pkexec") >= 0;
        cleaner.command = argv;
        cleaner.running = true;
    }

    function pk(secs, argv) {
        return ["env", page.rootPath, "timeout", "-k", "5", String(secs), "/usr/bin/pkexec"].concat(argv);
    }
    // A root helper by absolute path (polkit matches the path + the verb). Exit 69 when it is
    // not installed, so the note can say so instead of blaming the password prompt.
    readonly property string updaterHelper: "/usr/local/libexec/nyxus-updater-helper"
    function pkHelper(secs, helper, args) {
        return ["sh", "-c", 'h="$1"; shift; [ -x "$h" ] || exit 69; exec "$@"', "sh", helper]
               .concat(page.pk(secs, [helper].concat(args)));
    }

    Reading {
        id: cleaner
        running: false
        property string what: ""
        property bool asks: false           // it goes through the password prompt
        stderr: StdioCollector { id: cleanerErr }
        onAnswered: function (code) {
            const label = cleaner.what, err = String(cleanerErr.text || "").trim().split("\n").pop() || "";
            page.cleanOk = code === 0;
            if (code === 0)
                page.cleanNote = qsTr("%1: done · sizes below are measured again.").arg(label);
            else if (cleaner.asks && (code === 124 || code === 137))
                page.cleanNote = qsTr("%1: stopped at the time limit. Either the password prompt was not answered or the work took too long · measured again below.").arg(label);
            else if (cleaner.asks && code === 126)
                page.cleanNote = qsTr("%1: the password prompt was dismissed, so nothing was removed.").arg(label);
            else if (cleaner.asks && code === 127)
                page.cleanNote = qsTr("%1: not authorised, so nothing was removed.").arg(label);
            else if (code === 69)
                page.cleanNote = qsTr("%1: the system update helper is not installed on this computer, so nothing was removed.").arg(label);
            else if (code === -1 || code === 127)
                page.cleanNote = qsTr("%1: the tool for it is not installed on this computer, so nothing was removed.").arg(label);
            else
                page.cleanNote = qsTr("%1: did not finish (exit %2). %3").arg(label).arg(code).arg(err);
            cleaner.what = "";
            page.measureAnew();
            page.readWeekly();
            page.readDisk();                // the free space at the top changed with it
        }
    }
    // the word a cleanup button ends on: Done is for the one that worked
    function cleanDone(text) { return page.cleanOk ? qsTr("Done") : text; }

    function analyse() {
        if (!analyser.running) { page.anaState = page.again(page.anaState); analyser.running = true; }
    }

    Reading {
        id: analyser
        running: false
        // Lowest CPU and I/O priority. du -x stays on the home filesystem.
        command: page.within(1800, ["sh", "-c",
            'n() { nice -n 19 ionice -c3 "$@"; }\n'
          + 'n du -xk --max-depth=1 "$HOME" 2>/dev/null | sort -rn | head -n 13 | sed "s/^/H\\t/"\n'
          + 'printf "S\\t%s\\tPackage downloads\\n" "$(n du -sk /var/cache/pacman/pkg 2>/dev/null | cut -f1)"\n'
          + 'printf "S\\t%s\\tInstalled programs\\n" "$(LC_ALL=C pacman -Qi 2>/dev/null | awk -F": " \'/^Installed Size/{split($2,a," "); m=(a[2]=="KiB")?1:(a[2]=="MiB")?1024:(a[2]=="GiB")?1048576:0.0009765625; t+=a[1]*m} END{printf "%d", t}\')"\n'
          + '[ -d /var/lib/flatpak ] && printf "S\\t%s\\tFlatpak apps (system)\\n" "$(n du -sk /var/lib/flatpak 2>/dev/null | cut -f1)"\n'
          + 'if [ ! -e /.snapshots ]; then printf "N\\t-2\\n"; elif [ -r /.snapshots ]; then s=$(find /.snapshots -mindepth 1 -maxdepth 1 -type d 2>/dev/null) && printf "N\\t%s\\n" "$(printf "%s" "$s" | grep -c "")"; fi\n'
          + 'exit 0\n'])
        onAnswered: function (code, text) {
            const home = [], sys = [], homePath = Quickshell.env("HOME");
            let total = 0, snaps = -1;
            for (const l of text.split("\n")) {
                const f = l.split("\t"), kb = parseFloat(f[1]);
                if (f[0] === "H" && f.length >= 3) {
                    if (f[2] === homePath) total = kb * 1024;
                    else home.push({ name: f[2].replace(homePath + "/", ""), bytes: kb * 1024 });
                } else if (f[0] === "S" && f.length >= 3 && kb > 0) {       // a 0 or a blank is a tool that did not answer
                    sys.push({ name: f[2], bytes: kb * 1024 });
                } else if (f[0] === "N" && !isNaN(kb)) {
                    snaps = kb;
                }
            }
            // a home folder without a size was not counted, whatever else came
            const good = code === 0 && total > 0;
            if (good) {
                // Logs come from journalctl's own count: /var/log/journal is
                // not fully readable to this user, so du would undercount it.
                const jb = page.parseHuman(page.cleanValue("JOURNAL", ""));
                if (jb > 0) sys.push({ name: qsTr("System logs"), bytes: jb });
                sys.sort(function (a, b) { return b.bytes - a.bytes; });
                page.countedAt = Date.now();
            }
            page.rootSnapshots = good ? snaps : -1;
            page.homeTotal = good ? total : 0;
            page.homeRows = good ? home.slice(0, 12) : [];
            page.systemRows = good ? sys : [];
            page.anaState = good ? "good" : "failed";
        }
    }


    function runDiskAction(action, path) {
        if (path === "" || diskAction.running)
            return;
        page.actionPath = path;
        page.actionNote = "";
        page.actionOk = false;              // not done until it is
        diskAction.action = action;
        diskAction.command = ["env", page.execPath, "nyxus-storage", action, path];
        diskAction.running = true;
    }

    Reading {
        id: collector
        running: false
        command: page.within(15, ["sh", "-c", 'df -hP / 2>/dev/null | awk "NR==2 {print \\$2 \\"\\t\\" \\$3 \\"\\t\\" \\$4 \\"\\t\\" \\$5}"'])
        onAnswered: function (_code, text) {
            // all four figures or none (VER-0548: df's dashes are a refusal, not figures)
            const line = text.trim(), good = /^[\d.,]+[KMGTPE]?\t[\d.,]+[KMGTPE]?\t[\d.,]+[KMGTPE]?\t\d+%$/.test(line);
            page.rootLine = good ? line : "";
            page.dfState = good ? "good" : "failed";
        }
    }

    // the word systemctl prints, not its exit code: no answer is not "off"
    Reading {
        id: trashWeeklyProbe
        running: false
        command: page.within(10, ["systemctl", "--user", "is-enabled", "nyxus-trash-empty.timer"])
        onAnswered: function (_code, text) {
            const w = text.trim();
            page.trashWeekly = /^enabled(-runtime)?$/.test(w);
            page.weekState = page.trashWeekly || /^(disabled|not-found|masked(-runtime)?|static|indirect|linked(-runtime)?)$/.test(w) ? "good" : "failed";
        }
    }

    Reading {
        id: trashOpen
        running: false
        command: ["env", page.execPath, "nyxus-files", "trash:///"]   // TRK-3435
        onAnswered: function (code) { page.problem(code, qsTr("Could not open the Trash.")); }
    }

    Reading {
        id: trashWeeklyWrite
        running: false
        onAnswered: function (code) {
            page.trashNote = code === 0 ? "" : qsTr("Could not change the weekly empty timer");
            page.weekState = "reading";
            trashWeeklyProbe.fresh();
        }
    }

    Reading {
        id: diskList
        running: false
        command: page.within(60, ["env", page.execPath, "nyxus-storage", "list"])   // UDisks2/smartctl probe only
        onAnswered: function (code, text) {
            const j = page.parsed(text);
            const whole = code === 0 && !!j && j.ok === true && !!j.tools && Array.isArray(j.devices)
                          && j.devices.every(function (d) { return !!d && !!d.name && !!d.path && !!d.type; });
            // a computer that runs has a disk: an empty list is lsblk not answering the tool
            const good = whole && j.devices.length > 0;
            page.listNote = good ? "" : code !== 0 ? qsTr("Not readable · the disk tool did not answer")
                          : whole ? qsTr("Not readable · the disk tool found no disk at all") : qsTr("The disk tool gave no readable answer");
            page.managedDisks = good ? j.devices : [];
            page.storageTools = good ? j.tools : ({});
            page.listState = good ? "good" : "failed";
        }
    }

    Reading {
        id: diskAction
        running: false
        property string action: ""
        onAnswered: function (code, text) {
            const j = page.parsed(text);
            let ok = code === 0 && !!j && j.ok === true;            // an answer without its verdict is not a yes
            let said = j && j.note ? String(j.note) : !j ? qsTr("The disk tool gave no readable answer") : ok ? "" : qsTr("It did not work, and the disk tool did not say why");
            if (diskAction.action === "smart" && j) {
                // The verdict is smart_status.passed. T-0122: without one the tool still says "SMART read complete",
                // and a health nobody had read looked like a good one.
                const st = j.smart && j.smart.smart_status ? j.smart.smart_status.passed : undefined;
                ok = st === true || st === false;
                if (!ok && (said === "" || said === "SMART read complete"))
                    said = JSON.stringify(j.smart || {}).indexOf("ermission denied") >= 0
                           ? qsTr("Health was not read · it needs administrator access")
                           : qsTr("Health could not be read");
            }
            if (diskAction.action === "smart") {
                const m = Object.assign({}, page.smartNotes);
                m[page.actionPath] = said;
                page.smartNotes = m;
            }
            page.actionOk = ok;
            page.actionNote = ok ? "" : said;
            page.listState = page.again(page.listState);
            diskList.fresh();                       // what is open and closed changed with it
        }
    }

    readonly property var rootBits: page.rootLine.split("\t")
    readonly property real rootPct: {
        if (page.rootBits.length < 4)
            return -1;
        var s = String(page.rootBits[3]).replace("%", "");
        var n = parseFloat(s);
        return isNaN(n) ? -1 : n;
    }
    readonly property string rootReading: page.rootPct < 0 ? "" : Math.round(page.rootPct) + "%"

    readonly property string diskState: page.rootPct < 0 ? "" : page.rootPct >= 95 ? qsTr("Almost full")
        : page.rootPct >= 85 ? qsTr("Getting full") : qsTr("Healthy")
    // A size as the rows say it: "None" for nothing, never "0 B" on one row and "0" on the next
    function sizeOrNone(b) {
        var n = Number(b);
        return String(b).trim() === "" || isNaN(n) ? "" : !(n > 0) ? qsTr("None") : page.fmtBytes(n);     // no answer is not "None"
    }
    // A drive's name as a person reads it: its label, its model, or what kind of thing it is with
    // the kernel's own name (lower case, as the system writes it: sda1, not SDA1)
    function driveTitle(d) {
        if (d.label) return String(d.label);
        // a model string as the firmware writes it uses underscores for spaces ("Micron_2400_…")
        if (d.model && d.type === "disk") return String(d.model).replace(/_/g, " ").trim();
        var n = String(d.name || "");
        if (d.type === "part") return qsTr("Partition %1").arg(n);
        if (d.type === "crypt") return qsTr("Encrypted volume %1").arg(n);
        if (d.type === "rom") return qsTr("Optical drive %1").arg(n);
        return qsTr("Disk %1").arg(n);
    }
    function driveSub(d) {
        var bits = [d.system ? qsTr("System disk") : d.removable ? qsTr("Removable") : qsTr("Built in")];
        if (d.fstype) bits.push(String(d.fstype));
        if (d.sizeText) bits.push(String(d.sizeText));
        if (d.type !== "disk")
            bits.push(d.mounted && d.mounts && d.mounts.length ? qsTr("open at %1").arg(d.mounts.join(", ")) : qsTr("not open"));
        var sm = page.smartNotes[String(d.path || "")];
        if (sm) bits.push(sm);
        return bits.join(" · ");
    }
    // What this page does to a drive that the Drives page does not: unlock an encrypted volume,
    // and read a disk's health. Opening, closing, ejecting and formatting are the Drives page's
    // (listing every partition here as well made a second list of the same devices).
    // (zram, loop and ram devices are memory, not disks: they have no health to read)
    readonly property var healthDrives: page.managedDisks.filter(function (d) {
        if (/^(zram|loop|ram)\d/.test(String(d.name || ""))) return false;
        return d.type === "disk" || (d.canUnlock && !d.system);
    })
    // the ONE action a drive's row offers; "" = none (the row is a plain fact then)
    function driveAction(d) {
        if (d.canUnlock && !d.system && page.storageTools.udisksctl) return "unlock";
        if (d.canSmart && page.storageTools.smartctl) return "smart";
        return "";
    }
    function driveGlyph(d) {
        if (d.type === "crypt" || d.fstype === "crypto_LUKS") return "lock";
        if (d.removable && !d.system) return "usb";
        return "disk";
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property bool known: page.dfState === "good"
            readonly property bool dead: page.dfState === "failed"
            function unit(t) { return String(t).replace(/^([\d.]+)([KMGT])i?B?$/, "$1 $2iB"); }       // df writes "7.5G"
            readonly property var parts_: {
                if (!page.analysed || analyser.running) return [];
                var a = page.homeRows.map(function (r) { return { name: r.name, bytes: Number(r.bytes) || 0 }; }).concat(page.systemRows.map(function (r) { return { name: r.name, bytes: Number(r.bytes) || 0 }; }));
                a.sort(function (x, y) { return y.bytes - x.bytes; }); return a.slice(0, 6);
            }
            art: "disk"; artState: page.rootPct >= 0 ? ({ v: page.rootPct / 100 }) : ({})
            title: !known ? (dead ? qsTr("The disk could not be read") : qsTr("Reading the system disk")) : qsTr("%1 free").arg(unit(page.rootBits[2]))
            status: known ? page.diskState : dead ? qsTr("Not read") : qsTr("Reading"); statusTone: !known ? "dim" : page.rootPct >= 85 ? "hot" : "ok"
            sub: known ? qsTr("%1 of %2 is used on the disk the system runs from").arg(unit(page.rootBits[1])).arg(unit(page.rootBits[0])) : dead ? qsTr("df did not answer, so nothing here is measured or guessed") : qsTr("Asking how full it is")
            id: stHero
            live: SetStorageBar { visible: stHero.known; frac: page.rootPct >= 0 ? page.rootPct / 100 : 0; total: page.parseHuman(page.rootBits.length > 0 ? page.rootBits[0] : ""); parts: stHero.parts_; fmt: page.fmtBytes }
            busy: analyser.running; busyTitle: qsTr("Counting your files"); busySub: qsTr("Every folder is read once; this can take a minute")
            SetButton { text: page.analysed ? qsTr("Measure again") : qsTr("What is using space?"); icon: "disk"; busy: analyser.running; busyText: qsTr("Counting…"); doneText: page.analysed ? qsTr("Done") : qsTr("What is using space?"); onClicked: page.analyse() }
            SetButton { text: qsTr("Drives"); icon: "usb"; onClicked: Bus.openSettings("drives") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("This system")
            summary: page.diskState
            summaryTone: page.rootPct >= 95 ? "hot" : page.rootPct >= 85 ? "warn" : "ok"
            tone: page.tone
            note: qsTr("The disk the system runs from. Leave and return to refresh it.")

            SetRow {
                icon: "disk"
                title: qsTr("System disk")
                sub: page.dfState === "failed" ? qsTr("Could not read the disk")
                     : page.dfState !== "good" ? qsTr("Reading…")
                     : qsTr("%1 used of %2 · %3 free").arg(page.rootBits[1]).arg(page.rootBits[0]).arg(page.rootBits[2])
                valueText: page.rootPct >= 0 ? page.rootReading : ""
                meter: page.rootPct >= 0 ? page.rootPct / 100 : -1
                meterWarm: true
                usage: true
            }
        } }

    property real nowMs: Date.now()
    Timer { interval: 60000; repeat: true; running: true; onTriggered: page.nowMs = Date.now() }
    // ══ LOW-SPACE WARNINGS (DiskGuardian.qml) ════════════════════════════
    SetCard {
        heading: qsTr("Low space warnings")
        summary: DiskGuardian.worstLevel > 0 ? qsTr("Disk is getting full") : ""
        summaryTone: DiskGuardian.worstLevel >= 2 ? "hot" : "warn"
        tone: page.tone
        bare: true
        note: qsTr("A notice at 10%, 5% and 2% free. Each one speaks once; Snooze holds just that level for a day.")

        SetRow {
            icon: "warn"
            title: qsTr("Warn me when space runs low")
            sub: SettingsStore.boolValue("disk_warn", true) ? qsTr("On · the system disk and your home disk are checked every 10 minutes")
                                                           : qsTr("Off · nothing will tell you before the disk is full")
            SetSwitch { key: "disk_warn"; defaultValue: true; tone: page.tone }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Snoozed warnings")
            // a snooze whose day is over holds nothing, even while it is still written down
            readonly property int held: {
                const m = SettingsStore.value("disk_snooze", {}) || {}, now = page.nowMs;
                return Object.keys(m).filter(function (k) { return Number(m[k]) > now; }).length;
            }
            id: snoozeRow
            sub: snoozeRow.held > 0 ? page.plural(snoozeRow.held, qsTr("1 on hold · it asks again when the day is over"), qsTr("%1 on hold · they ask again when the day is over"))
                                              : qsTr("None on hold")
            SetButton {
                visible: snoozeRow.held > 0
                width: visible ? implicitWidth : 0
                text: qsTr("Ask again now")
                ghost: true
                tone: page.tone
                onClicked: { DiskGuardian.clearSnoozes(); DiskGuardian.check(); }
            }
        }
    }

    // ══ FREE UP SPACE ════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Free up space")
        summary: page.cleanNote !== "" && page.cleanOk ? qsTr("Cleaned") : (page.waits(page.measureState) ? qsTr("Measuring") : "")
        summaryTone: page.cleanOk && page.cleanNote !== "" ? "ok" : "dim"
        tone: page.tone
        bare: true
        note: qsTr("Each line shows what it holds now. Removing asks first, and the size is measured again afterwards.")

        SetRow {
            readonly property real can: page.pacOld.bytes + page.pacGone.bytes
            readonly property int files: page.pacOld.n + page.pacGone.n
            id: pkgRow
            icon: "box"
            title: qsTr("Old package downloads")
            readonly property bool sized: page.measured && page.pacOld.known && page.pacGone.known
            sub: !pkgRow.sized ? page.notMeasured
                 : pkgRow.files === 0
                   ? qsTr("Keeps the last two versions of each package · nothing to clean now")
                   : qsTr("Keeps the last two versions of each package · %1 can go").arg(page.fmtBytes(pkgRow.can))
            valueText: pkgRow.sized && pkgRow.files === 0 ? page.sizeOrNone(page.cleanValue("PKG", "")) : ""
            available: !page.measured || (page.hasPaccache && page.hasPkexecTool)
            unavailableReason: !page.hasPaccache ? qsTr("Needs the pacman-contrib package, which is not installed")
                                                 : qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: pkgRow.sized && pkgRow.files > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Clean")
                doneText: page.cleanDone(qsTr("Clean"))
                danger: true
                confirmText: page.plural(pkgRow.files, qsTr("Remove 1 old package file"), qsTr("Remove %1 old package files"))
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Old package downloads")
                onClicked: page.runClean(qsTr("Old package downloads"), page.pk(120,
                    ["sh", "-c", "paccache --nocolor -rk2 && paccache --nocolor -ruk0"]))
            }
        }

        SetRow {
            readonly property real bytes: page.parseHuman(page.cleanValue("JOURNAL", ""))
            readonly property bool sized: page.known("JOURNAL")   // VER-0548: measured ≠ this tool answered
            readonly property bool trim: page.measured && logRow.sized && logRow.bytes > 200 * 1048576
            id: logRow
            icon: "log"
            title: qsTr("System logs")
            sub: page.waits(page.measureState) ? qsTr("Trims the system journal down to its newest 200 MB · not measured yet")
                             : !logRow.sized ? qsTr("The journal's size could not be measured, so nothing is claimed about it")
                             : logRow.trim ? qsTr("Trims the system journal down to its newest 200 MB · now %1").arg(page.fmtBytes(logRow.bytes))
                             : qsTr("Kept at 200 MB or less · nothing to trim now")
            valueText: page.measured && logRow.sized && !logRow.trim ? page.sizeOrNone(logRow.bytes) : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: logRow.trim
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Trim")
                doneText: page.cleanDone(qsTr("Trim"))
                danger: true
                confirmText: qsTr("Trim system logs to 200 MB")
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("System logs")
                onClicked: page.runClean(qsTr("System logs"),
                    page.pk(120, ["journalctl", "--vacuum-size=200M"]))
            }
        }

        SetRow {
            // "files bytes": it is the files that make it full or empty, a folder alone has a size too
            readonly property bool sized: page.known("TRASH")
            readonly property var held: String(page.cleanValue("TRASH", "0 0")).split(" ")
            readonly property real bytes: Number(trashRow.held[1]) || 0
            readonly property bool some: trashRow.sized && Number(trashRow.held[0]) > 0
            id: trashRow
            icon: "trash"
            title: qsTr("Trash")
            sub: page.waits(page.measureState) ? qsTr("Files you deleted · not measured yet")
                               : !trashRow.sized ? qsTr("Files you deleted · the Trash could not be measured")
                               : trashRow.some ? qsTr("Files you deleted · %1 · they cannot be put back once emptied").arg(page.fmtBytes(trashRow.bytes))
                               : qsTr("Files you deleted · the Trash is empty")
            valueText: trashRow.sized && !trashRow.some ? qsTr("Empty") : ""

            SetButton {
                visible: trashRow.some
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Empty")
                doneText: page.cleanDone(qsTr("Empty"))
                danger: true
                confirmText: qsTr("Empty Trash · cannot be undone")
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Trash")
                onClicked: page.runClean(qsTr("Trash"), ["gio", "trash", "--empty"])
            }
        }

        SetRow {
            id: dlAgeRow
            icon: "clock"
            title: qsTr("Count downloads older than")
            sub: qsTr("Files you downloaded and have not touched since")

            SetChoice {
                key: "diskfree_dl_days"
                defaultValue: 90
                tone: page.tone
                options: [
                    { value: 30, label: qsTr("30 days") }, { value: 60, label: qsTr("60 days") },
                    { value: 90, label: qsTr("90 days") }, { value: 180, label: qsTr("6 months") },
                    { value: 365, label: qsTr("1 year") }
                ]
            }
        }

        SetRow {
            id: dlRow
            icon: "folder"
            title: qsTr("Old downloads")
            sub: !page.dlKnown ? page.notMeasured
                 : page.dlOld.n === 0 ? qsTr("Nothing in Downloads is older than %1 days").arg(page.dlDays)
                 : (page.dlOld.n === 1 ? qsTr("%1 file older than %2 days · %3 · it goes to the Trash, not away")
                                       : qsTr("%1 files older than %2 days · %3 · they go to the Trash, not away")).arg(page.dlOld.n).arg(page.dlDays).arg(page.fmtBytes(page.dlOld.bytes))
            valueText: page.dlKnown && page.dlOld.n === 0 ? qsTr("None") : ""

            Row {
                spacing: Theme.s3
                visible: page.dlKnown && page.dlOld.n > 0
                width: visible ? implicitWidth : 0
                SetButton {
                    text: qsTr("Show")
                    ghost: true
                    tone: page.tone
                    onClicked: Quickshell.execDetached(["env", page.execPath, "nyxus-files", page.dlDir])
                }
                SetButton {
                    text: qsTr("Move to Trash")
                    doneText: page.cleanDone(qsTr("Move to Trash"))
                    danger: true
                    confirmText: page.plural(page.dlOld.n, qsTr("Move 1 old download to the Trash"), qsTr("Move %1 old downloads to the Trash"))
                    tone: page.tone
                    enabled: !cleaner.running
                    busy: cleaner.running && cleaner.what === qsTr("Old downloads")
                    onClicked: page.runClean(qsTr("Old downloads"), ["sh", "-c",
                        'command -v gio >/dev/null || exit 127; exec find "$1" -type f -mtime +"$2" -exec gio trash -- {} +', "sh", page.dlDir, String(page.dlDays)])
                }
            }
        }

        SetRow {
            id: orphanRow
            icon: "box"
            title: qsTr("Unused packages")
            sub: !page.known("ORPHANS") ? page.notMeasured
                 : page.orphans.length === 0
                   ? qsTr("No leftover packages")
                   : [page.orphans.length === 1 ? qsTr("1 package nothing needs") : qsTr("%1 packages nothing needs").arg(page.orphans.length),
                      Number(page.cleanValue("ORPHAN_SIZE", "0")) > 0 ? page.fmtBytes(page.cleanValue("ORPHAN_SIZE", "0")) : "",
                      page.orphans.slice(0, 3).join(", ") + (page.orphans.length > 3 ? "…" : "")]
                     .filter(function (x) { return x !== ""; }).join(" · ")
            valueText: page.known("ORPHANS") && page.orphans.length === 0 ? qsTr("None") : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: page.measured && page.orphans.length > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Remove")
                doneText: page.cleanDone(qsTr("Remove"))
                danger: true
                confirmText: page.plural(page.orphans.length, qsTr("Remove 1 unused package"), qsTr("Remove %1 unused packages"))
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Unused packages")
                // M-13: the fixed-verb root helper re-checks that every name is still
                // unused (pacman -Qdtq) before it runs pacman -Rns; never a bare pacman
                onClicked: page.runClean(qsTr("Unused packages"),
                    page.pkHelper(300, page.updaterHelper, ["remove-orphans"].concat(page.orphans)))
            }
        }

        SetRow {
            icon: "box"
            title: qsTr("Unused Flatpak runtimes")
            sub: page.waits(page.measureState) ? qsTr("Not measured yet")
                 : !page.known("FLATPAK_UNUSED") ? qsTr("Could not be measured")
                 : page.flatpakUnused > 0
                 ? (page.flatpakUnused === 1 ? qsTr("1 runtime no installed app uses")
                                             : qsTr("%1 runtimes no installed app uses").arg(page.flatpakUnused))
                 : qsTr("Every runtime is in use")
            valueText: page.known("FLATPAK_UNUSED") && page.flatpakUnused === 0 ? qsTr("None") : ""
            available: !page.measured || page.hasFlatpak
            unavailableReason: qsTr("Flatpak is not installed")

            SetButton {
                visible: page.measured && page.flatpakUnused > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Remove")
                doneText: page.cleanDone(qsTr("Remove"))
                danger: true
                confirmText: page.plural(page.flatpakUnused, qsTr("Remove 1 unused runtime"), qsTr("Remove %1 unused runtimes"))
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Unused Flatpak runtimes")
                onClicked: page.runClean(qsTr("Unused Flatpak runtimes"),
                    ["flatpak", "uninstall", "--unused", "-y", "--noninteractive"])
            }
        }

        SetRow {
            readonly property bool sized: page.known("THUMBS")
            readonly property var held: String(page.cleanValue("THUMBS", "0 0")).split(" ")
            readonly property real bytes: Number(thumbRow.held[1]) || 0
            readonly property bool some: thumbRow.sized && Number(thumbRow.held[0]) > 0
            id: thumbRow
            icon: "img"
            title: qsTr("Thumbnail cache")
            sub: page.waits(page.measureState) ? qsTr("Picture previews · not measured yet")
                               : !thumbRow.sized ? qsTr("Picture previews · their size could not be measured")
                               : thumbRow.some ? qsTr("Picture previews · %1 · Files makes them again as you browse").arg(page.fmtBytes(thumbRow.bytes))
                               : qsTr("Picture previews · nothing cached now")
            valueText: thumbRow.sized && !thumbRow.some ? qsTr("None") : ""

            SetButton {
                visible: thumbRow.some
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Clear")
                doneText: page.cleanDone(qsTr("Clear"))
                danger: true
                confirmText: qsTr("Clear the thumbnail cache")
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Thumbnail cache")
                onClicked: page.runClean(qsTr("Thumbnail cache"),
                    ["find", page.thumbsDir, "-mindepth", "1", "-delete"])
            }
        }

        SetBanner {
            visible: page.cleanNote !== "" && !page.cleanOk
            text: page.cleanNote
        }
    }

    // ══ WHAT IS USING SPACE ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("What is using space")
        summary: page.analysed && !analyser.running ? page.analyseNote : ""
        tone: page.tone
        note: qsTr("Counting every file takes a minute or so, so it only runs when you ask.")

        SetRow {
            icon: "pie"
            title: qsTr("Folders and programs by size")
            sub: analyser.running ? qsTr("Counting… this can take a minute")
                 : page.analysed ? qsTr("Counted · measure again after a big change")
                 : page.anaState === "failed" ? qsTr("Your folders could not be counted")
                 : qsTr("Your folders, programs, logs and caches · takes a minute")

            SetButton {
                text: page.analysed ? qsTr("Measure again") : qsTr("Measure")
                icon: "pie"
                tone: page.tone
                busy: analyser.running
                busyText: qsTr("Counting…")
                doneText: page.analysed ? qsTr("Done") : qsTr("Measure")
                onClicked: page.analyse()
            }
        }

        SetRow {
            visible: page.analysed && page.homeTotal > 0
            icon: "home"
            title: qsTr("Your home folder")
            sub: qsTr("Everything under %1").arg(Quickshell.env("HOME"))
            valueText: page.fmtBytes(page.homeTotal)
        }

        Repeater {
            model: page.analysed ? page.homeRows : []
            delegate: SetRow {
                required property var modelData
                icon: "folder"
                title: modelData.name
                sub: page.homeTotal > 0 ? qsTr("%1% of your home folder").arg(Math.round(100 * modelData.bytes / page.homeTotal)) : ""
                valueText: page.fmtBytes(modelData.bytes)
                usage: true
                meter: page.homeTotal > 0 ? Math.min(1, modelData.bytes / page.homeTotal) : -1
                SetButton {
                    text: qsTr("Open")
                    ghost: true
                    tone: page.tone
                    onClicked: Quickshell.execDetached(["env", page.execPath, "nyxus-files", Quickshell.env("HOME") + "/" + modelData.name])
                }
            }
        }

        SetRow {
            visible: page.analysed
            icon: "history"
            title: qsTr("Snapshots")
            sub: page.rootSnapshots === -2 ? qsTr("There are no restore points on this disk")
                 : page.rootSnapshots >= 0
                 ? page.plural(page.rootSnapshots, qsTr("1 restore point · its real size needs administrator access"), qsTr("%1 restore points · their real size needs administrator access"))
                 : qsTr("Not readable without administrator access")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }

    SetCard {
        heading: qsTr("Programs and system")
        tone: page.tone
        visible: page.analysed && page.systemRows.length > 0
        note: qsTr("Outside your home folder. The bars compare them with each other.")

        Repeater {
            model: page.analysed ? page.systemRows : []
            delegate: SetRow {
                required property var modelData
                readonly property string nm: String(modelData.name)
                icon: /log/i.test(nm) ? "log" : /program/i.test(nm) ? "apps" : "box"
                title: nm
                valueText: page.fmtBytes(modelData.bytes)
                usage: true
                meter: page.systemRows.length > 0 && page.systemRows[0].bytes > 0
                       ? modelData.bytes / page.systemRows[0].bytes : -1
            }
        }
    }

    // ══ DISKS: health and encryption; everything else is on Drives ══════
    SetCard {
        heading: qsTr("Disks")
        summary: diskAction.running ? qsTr("Working") : (page.listState === "good" && !page.storageTools.smartctl ? qsTr("No health tool") : "")
        summaryTone: "dim"
        tone: page.tone
        bare: true
        note: qsTr("Unlocking asks for your password. Disk health needs the smartmontools package.")

        SetRow {
            icon: "disk"
            title: qsTr("All drives")
            sub: qsTr("Open, close, eject or format · on Drives")
            navigates: true
            onActivated: Bus.openSettings("drives")
        }

        Repeater {
            model: page.healthDrives
            delegate: SetRow {
                id: drv
                required property var modelData
                readonly property string act: page.driveAction(drv.modelData)
                icon: page.driveGlyph(drv.modelData)
                title: page.driveTitle(drv.modelData)
                sub: page.driveSub(drv.modelData)

                SetButton {
                    visible: drv.act !== ""
                    width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                    text: drv.act === "unlock" ? qsTr("Unlock") : qsTr("Check health")
                    doneText: page.actionOk ? qsTr("Done") : drv.act === "unlock" ? qsTr("Unlock") : qsTr("Check health")
                    danger: drv.act === "unlock"
                    confirmText: qsTr("Unlock %1").arg(page.driveTitle(drv.modelData))
                    tone: page.tone
                    busy: diskAction.running && page.actionPath === String(drv.modelData.path || "")
                    onClicked: page.runDiskAction(drv.act, String(drv.modelData.path || ""))
                }
            }
        }

        SetRow {
            visible: page.listState !== "good"
            icon: "disk"
            title: qsTr("Disks")
            sub: page.listState === "failed" ? page.listNote : qsTr("Reading the drives…")
        }

        SetBanner {
            visible: page.actionNote !== ""
            text: page.actionNote
        }

        SetRow {
            icon: "usb"
            title: qsTr("USB & removable")
            sub: qsTr("Open, eject and plug-in notifications")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
    }

    SetCard {
        heading: qsTr("Trash")
        tone: page.tone
        bare: true
        note: qsTr("Put Back is in Files, in the Trash view. Emptying is under Free up space.")

        SetRow {
            icon: "clock"
            title: qsTr("Empty every week")
            sub: page.weekState === "failed" ? qsTr("Could not be read, so it is not known whether this is on")
                 : page.weekState !== "good" ? qsTr("Reading…")
                 : page.trashWeekly ? qsTr("On · once a week, anything that has been in the Trash for more than 7 days is removed")
                                  : qsTr("Off · the Trash keeps everything until you empty it")

            SetSwitch {
                tone: page.tone
                checked: page.trashWeekly
                enabled: page.weekState === "good" && !trashWeeklyWrite.running
                onToggled: {
                    page.trashNote = "";
                    trashWeeklyWrite.command = ["systemctl", "--user", page.trashWeekly ? "disable" : "enable", "--now", "nyxus-trash-empty.timer"];
                    trashWeeklyWrite.running = true;
                }
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Open the Trash")
            sub: qsTr("See what is in it, and put things back")
            navigates: true
            onActivated: trashOpen.running = true
        }

        SetBanner {
            visible: page.trashNote !== ""
            text: page.trashNote
        }
    }

    SetResetRow {
        what: qsTr("Storage")
        keys: ["disk_warn", "diskfree_dl_days"]
    }
}
