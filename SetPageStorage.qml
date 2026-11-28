pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Storage.
//
// Backend: df + lsblk, streamed INTO this window. No terminal. Mount/eject
// for removable media is the USB page (udisks), not a second copy here.
//
// TRK-4300: "Free up space" (cleanups with sizes shown first) and an
// on-demand "What is using space" breakdown. See the block above measure.
//
// The system disk is an ice instrument (lens + trough), not a "Used on /"
// spreadsheet row. Volumes are plates, not NAME/SIZE/MOUNT columns.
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

    title: qsTr("Storage")
    blurb: qsTr("Disks, free space, and what is mounted.")

    property var disks: []
    property string rootLine: ""
    property string lastNote: ""
    property bool trashWeekly: false
    property string trashNote: ""
    property var managedDisks: []
    property var storageTools: ({})
    property string selectedDiskPath: ""
    property string diskNote: ""
    property string smartNote: ""
    property string formatFs: "exfat"
    property string formatConfirm: ""

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        collector.running = true;
        diskList.running = true;
        trashWeeklyProbe.running = true;
    }

    Component.onCompleted: {
        collector.running = true;
        diskList.running = true;
        trashWeeklyProbe.running = true;
        measure.running = true;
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
    property bool measured: false
    property var clean: ({})
    property string cleanNote: ""
    property bool analysed: false
    property var homeRows: []
    property var systemRows: []
    property real homeTotal: 0
    property int rootSnapshots: -1
    property string analyseNote: ""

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

    readonly property var orphans: {
        var s = String(page.cleanValue("ORPHANS", "")).trim();
        return s === "" ? [] : s.split(/\s+/);
    }
    readonly property int flatpakUnused: parseInt(page.cleanValue("FLATPAK_UNUSED", "0"), 10) || 0
    readonly property bool hasPaccache: page.cleanValue("HAVE_PACCACHE", "0") === "1"
    readonly property bool hasFlatpak: page.cleanValue("HAVE_FLATPAK", "0") === "1"
    readonly property bool hasPkexecTool: page.cleanValue("HAVE_PKEXEC", "0") === "1"
    readonly property string thumbsDir: (Quickshell.env("XDG_CACHE_HOME")
                                         || (Quickshell.env("HOME") + "/.cache")) + "/thumbnails"

    function pacSaved(k) {
        // "==> finished dry run: 12 candidates (disk space saved: 1.23 GiB)"
        var line = String(page.cleanValue(k, ""));
        var m = line.match(/(\d+)\s+candidates?.*saved:\s*([\d.]+\s*[KMGT]?i?B)/);
        if (!m)
            return { n: 0, bytes: 0 };
        return { n: parseInt(m[1], 10), bytes: page.parseHuman(m[2]) };
    }
    readonly property var pacOld: page.pacSaved("PAC_DRY")
    readonly property var pacGone: page.pacSaved("PAC_DRYU")

    Process {
        id: measure
        running: false
        // Fixed script, nothing interpolated. KEY<TAB>value per line.
        command: ["nice", "-n", "19", "sh", "-c",
            'e() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'have() { command -v "$1" >/dev/null 2>&1 && echo 1 || echo 0; }\n'
          + 'e HAVE_PACCACHE "$(have paccache)"; e HAVE_FLATPAK "$(have flatpak)"; e HAVE_PKEXEC "$(have pkexec)"\n'
          + 'e PKG "$(du -sb /var/cache/pacman/pkg 2>/dev/null | cut -f1)"\n'
          + 'if command -v paccache >/dev/null 2>&1; then\n'
          + '  e PAC_DRY "$(paccache --nocolor -dk2 2>/dev/null | tail -n1)"\n'
          + '  e PAC_DRYU "$(paccache --nocolor -duk0 2>/dev/null | tail -n1)"\n'
          + 'fi\n'
          + 'e JOURNAL "$(LC_ALL=C journalctl --disk-usage 2>/dev/null | sed -n "s/.*take up \\([0-9.]*[KMGT]\\?\\).*/\\1/p")"\n'
          + 't="${XDG_DATA_HOME:-$HOME/.local/share}/Trash"\n'
          + 'e TRASH "$(du -sb "$t" 2>/dev/null | cut -f1)"\n'
          + 'e THUMBS "$(du -sb "${XDG_CACHE_HOME:-$HOME/.cache}/thumbnails" 2>/dev/null | cut -f1)"\n'
          + 'o=$(pacman -Qdtq 2>/dev/null | tr "\\n" " ")\n'
          + 'e ORPHANS "$o"\n'
          + 'if [ -n "$o" ]; then\n'
          + '  e ORPHAN_SIZE "$(LC_ALL=C pacman -Qi $o 2>/dev/null | awk -F": " \'/^Installed Size/{split($2,a," "); m=(a[2]=="KiB")?1024:(a[2]=="MiB")?1048576:(a[2]=="GiB")?1073741824:1; t+=a[1]*m} END{printf "%d", t}\')"\n'
          + 'fi\n'
          + 'if command -v flatpak >/dev/null 2>&1; then\n'
          // Answer "n" to flatpak's own prompt: it lists what --unused would
          // remove and then removes nothing. There is no --dry-run.
          + '  e FLATPAK_UNUSED "$(printf "n\\n" | timeout 20 flatpak uninstall --unused 2>/dev/null | grep -cE "^[[:space:]]*[0-9]+\\.[[:space:]]+[A-Za-z]")"\n'
          + 'fi\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var out = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var p = lines[i].indexOf("\t");
                    if (p > 0)
                        out[lines[i].slice(0, p)] = lines[i].slice(p + 1);
                }
                page.clean = out;
                page.measured = true;
            }
        }
    }

    // One runner for every cleanup, so two can never race each other or the
    // pacman lock. `what` names the row that is busy.
    function runClean(what, argv) {
        if (cleaner.running)
            return;
        page.cleanNote = "";
        cleaner.what = what;
        cleaner.errText = "";
        cleaner.command = argv;
        cleaner.running = true;
    }

    function pk(secs, argv) {
        return ["env", page.execPath, "timeout", "-k", "5", String(secs), "pkexec"].concat(argv);
    }

    Process {
        id: cleaner
        running: false
        property string what: ""
        property string errText: ""
        stderr: StdioCollector {
            onStreamFinished: cleaner.errText = String(this.text).trim().split("\n").pop() || ""
        }
        onExited: function (code) {
            var label = cleaner.what;
            if (code === 0)
                page.cleanNote = qsTr("%1: done · sizes below are measured again.").arg(label);
            else if (code === 124 || code === 137)
                page.cleanNote = qsTr("%1: no answer to the password prompt in time, so nothing was removed.").arg(label);
            else if (code === 126)
                page.cleanNote = qsTr("%1: the password prompt was dismissed, so nothing was removed.").arg(label);
            else if (code === 127)
                page.cleanNote = qsTr("%1: not authorised, so nothing was removed.").arg(label);
            else
                page.cleanNote = qsTr("%1: did not finish (exit %2). %3").arg(label).arg(code).arg(cleaner.errText);
            cleaner.what = "";
            measure.running = true;
            trashWeeklyProbe.running = true;
        }
    }

    function analyse() {
        if (!analyser.running)
            analyser.running = true;
    }

    Process {
        id: analyser
        running: false
        // Lowest CPU and I/O priority. du -x stays on the home filesystem.
        command: ["sh", "-c",
            'n() { nice -n 19 ionice -c3 "$@"; }\n'
          + 'n du -xk --max-depth=1 "$HOME" 2>/dev/null | sort -rn | head -n 13 | sed "s/^/H\\t/"\n'
          + 'printf "S\\t%s\\tPackage downloads\\n" "$(n du -sk /var/cache/pacman/pkg 2>/dev/null | cut -f1)"\n'
          + 'printf "S\\t%s\\tInstalled programs\\n" "$(LC_ALL=C pacman -Qi 2>/dev/null | awk -F": " \'/^Installed Size/{split($2,a," "); m=(a[2]=="KiB")?1:(a[2]=="MiB")?1024:(a[2]=="GiB")?1048576:0.0009765625; t+=a[1]*m} END{printf "%d", t}\')"\n'
          + '[ -d /var/lib/flatpak ] && printf "S\\t%s\\tFlatpak apps (system)\\n" "$(n du -sk /var/lib/flatpak 2>/dev/null | cut -f1)"\n'
          + 'if [ -r /.snapshots ]; then printf "N\\t%s\\n" "$(find /.snapshots -mindepth 1 -maxdepth 1 -type d 2>/dev/null | wc -l)"; fi\n'
          + 'exit 0\n']
        stdout: StdioCollector {
            onStreamFinished: {
                var home = [], sys = [];
                var total = 0;
                var homePath = Quickshell.env("HOME");
                var lines = String(this.text).split("\n");
                page.rootSnapshots = -1;
                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f[0] === "H" && f.length >= 3) {
                        var kb = parseFloat(f[1]);
                        if (f[2] === homePath) { total = kb * 1024; continue; }
                        home.push({ name: f[2].replace(homePath + "/", ""), bytes: kb * 1024 });
                    } else if (f[0] === "S" && f.length >= 3 && f[1] !== "") {
                        sys.push({ name: f[2], bytes: parseFloat(f[1]) * 1024 });
                    } else if (f[0] === "N") {
                        page.rootSnapshots = parseInt(f[1], 10);
                    }
                }
                // Logs come from journalctl's own count: /var/log/journal is
                // not fully readable to this user, so du would undercount it.
                var jb = page.parseHuman(page.cleanValue("JOURNAL", ""));
                if (jb > 0)
                    sys.push({ name: qsTr("System logs"), bytes: jb });
                sys.sort(function (a, b) { return b.bytes - a.bytes; });
                page.homeTotal = total;
                page.homeRows = home.slice(0, 12);
                page.systemRows = sys;
                page.analysed = true;
                page.analyseNote = qsTr("Measured %1").arg(Qt.formatTime(new Date(), "hh:mm"));
            }
        }
    }


    function lookupDisk(path) {
        for (var i = 0; i < page.managedDisks.length; i++)
            if (String(page.managedDisks[i].path || "") === path)
                return page.managedDisks[i];
        return ({});
    }

    function selectDisk(d) {
        page.selectedDiskPath = String(d.path || "");
        page.formatConfirm = "";
        page.smartNote = "";
    }

    readonly property var selectedDisk: page.lookupDisk(page.selectedDiskPath)
    readonly property string selectedDiskLabel: page.selectedDisk.path
        ? (String(page.selectedDisk.path) + " · " + String(page.selectedDisk.sizeText || ""))
        : qsTr("Choose a volume above")
    readonly property string formatPhrase: page.selectedDisk.path
        ? ("FORMAT " + page.selectedDisk.path + " " + page.selectedDisk.sizeText)
        : ""

    function runDiskAction(action) {
        if (!page.selectedDisk.path || diskAction.running)
            return;
        diskAction.command = ["env", page.execPath, "nyxus-storage",
                              action, page.selectedDisk.path];
        diskAction.running = true;
    }

    function formatSelected() {
        if (!page.selectedDisk.path || page.formatConfirm !== page.formatPhrase
                || diskAction.running)
            return;
        diskAction.command = ["env", page.execPath, "nyxus-storage", "format",
                              page.selectedDisk.path, page.formatFs,
                              "--confirm", page.formatConfirm];
        diskAction.running = true;
    }

    Process {
        id: collector
        running: false
        command: ["sh", "-c",
            'df -hP / 2>/dev/null | awk "NR==2 {print \\$2 \\"\\t\\" \\$3 \\"\\t\\" \\$4 \\"\\t\\" \\$5}"\n'
          + 'printf "\\037\\n"\n'
          + 'lsblk -o NAME,FSTYPE,SIZE,FSAVAIL,MOUNTPOINT,TYPE -nP 2>/dev/null || true\n'
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = String(this.text).split("\u001f");
                page.rootLine = String(parts[0] || "").trim();
                var rest = String(parts[1] || "");
                var out = [];
                var lines = rest.split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i].trim();
                    if (l === "") continue;
                    var rec = {};
                    var re = /([A-Z]+)=("(?:[^"]*)"|\\S+)/g;
                    var m;
                    while ((m = re.exec(l)) !== null)
                        rec[m[1].toLowerCase()] = m[2].replace(/^"|"$/g, "");
                    if (rec.name)
                        out.push(rec);
                }
                page.disks = out;
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.lastNote = "Could not read disks.";
        }
    }

    Process {
        id: trashWeeklyProbe
        running: false
        command: ["systemctl", "--user", "is-enabled", "nyxus-trash-empty.timer"]
        onExited: function (code) {
            page.trashWeekly = (code === 0);
        }
    }

    Process {
        id: trashEmpty
        running: false
        command: ["gio", "trash", "--empty"]
        onExited: function (code) {
            page.trashNote = code === 0
                             ? qsTr("Trash emptied")
                             : qsTr("Could not empty trash");
            measure.running = true;   // TRK-4300: Free up space re-reads
        }
    }

    Process {
        id: trashOpen
        running: false
        command: ["env", page.execPath, "nyxus-files", "trash:///"]   // TRK-3435
        onExited: function (code) { page.track(code, qsTr("Could not open the Trash.")); }
    }

    Process {
        id: trashWeeklyWrite
        running: false
        command: ["systemctl", "--user",
                  page.trashWeekly ? "disable" : "enable",
                  "--now", "nyxus-trash-empty.timer"]
        onExited: function (code) {
            page.trashNote = code === 0
                             ? (page.trashWeekly ? qsTr("Weekly empty off") : qsTr("Weekly empty on"))
                             : qsTr("Could not change the weekly empty timer");
            trashWeeklyProbe.running = true;
        }
    }

    Process {
        id: diskList
        running: false
        command: ["env", page.execPath, "nyxus-storage", "list"]   // UDisks2/smartctl probe only
        onExited: function (code) {
            if (code !== 0)
                page.diskNote = qsTr("Could not read UDisks2 devices.");
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.managedDisks = j.devices || [];
                    page.storageTools = j.tools || ({});
                    if (page.selectedDiskPath !== ""
                            && !page.lookupDisk(page.selectedDiskPath).path)
                        page.selectedDiskPath = "";
                } catch (e) {
                    page.diskNote = qsTr("Could not parse disk data.");
                }
            }
        }
    }

    Process {
        id: diskAction
        running: false
        command: ["env", page.execPath, "nyxus-storage", "list"]
        onExited: function (_code) {
            diskList.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.diskNote = j.note || "";
                    if (j.smart)
                        page.smartNote = j.note || qsTr("SMART read complete.");
                } catch (e) {
                    page.diskNote = qsTr("Disk action finished.");
                }
            }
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
    readonly property string rootReading: {
        if (page.rootPct < 0)
            return "—";
        return Math.round(page.rootPct) + "%";
    }
    readonly property string rootCaption: {
        if (page.rootBits.length < 4)
            return "Not readable";
        return page.rootBits[1] + " used of " + page.rootBits[0];
    }
    readonly property string rootDetail: {
        if (page.rootBits.length < 4)
            return "";
        return page.rootBits[2] + " free on /";
    }

    SetInstGeneric {
        label: qsTr("Disk")
        status: page.rootPct < 0 ? qsTr("Not readable") : page.rootPct >= 95 ? qsTr("Almost full") : page.rootPct >= 85 ? qsTr("Getting full") : qsTr("Healthy")
        level: page.rootPct < 0 ? -1 : page.rootPct >= 95 ? 2 : page.rootPct >= 85 ? 1 : 0
        live: qsTr("system disk")
        ringFrac: page.rootPct >= 0 ? page.rootPct / 100 : -1
        ringHot: page.rootPct >= 85
        ringValue: page.rootPct >= 0 ? String(Math.round(page.rootPct)) : ""
        ringUnit: page.rootPct >= 0 ? qsTr("% used") : ""
        readouts: [
            { label: qsTr("Size"), value: page.rootBits.length >= 4 ? String(page.rootBits[0]) : "—" },
            { label: qsTr("Used"), value: page.rootBits.length >= 4 ? String(page.rootBits[1]) : "—" },
            { label: qsTr("Free"), value: page.rootBits.length >= 4 ? String(page.rootBits[2]) : "—" },
            { label: qsTr("Restore points"), value: page.rootSnapshots >= 0 ? String(page.rootSnapshots) : "—" }
        ]
    }

    SetCard {
        heading: qsTr("This system")
        tone: page.tone
        note: qsTr("The disk the system runs from. Leave and return to refresh it.")

        SetRow {
            title: qsTr("System disk")
            sub: page.rootDetail !== "" ? page.rootCaption + " · " + page.rootDetail
                                        : page.rootCaption
            valueText: page.rootReading
        }

        SetRow {
            visible: page.lastNote !== ""
            title: page.lastNote
        }
    }

    // ══ FREE UP SPACE ════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Free up space")
        tone: page.tone
        note: qsTr("Each line shows what it holds now. Removing asks first, and the size is measured again afterwards.")

        SetRow {
            icon: "box"
            title: qsTr("Old package downloads")
            sub: !page.measured ? qsTr("Measuring…")
                 : (page.pacOld.n + page.pacGone.n) === 0
                   ? qsTr("Keeps the last two versions of each package · nothing to clean now")
                   : qsTr("Keeps the last two versions of each package · %1 can go")
                         .arg(page.fmtBytes(page.pacOld.bytes + page.pacGone.bytes))
            valueText: page.measured ? page.fmtBytes(page.cleanValue("PKG", "")) : ""
            available: !page.measured || (page.hasPaccache && page.hasPkexecTool)
            unavailableReason: !page.hasPaccache ? qsTr("Needs the pacman-contrib package, which is not installed")
                                                 : qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                text: qsTr("Clean")
                danger: true
                confirmText: qsTr("Remove %1 old package files").arg(page.pacOld.n + page.pacGone.n)
                tone: page.tone
                enabled: page.measured && (page.pacOld.n + page.pacGone.n) > 0 && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Old package downloads")
                onClicked: page.runClean(qsTr("Old package downloads"), page.pk(120,
                    ["sh", "-c", "paccache --nocolor -rk2 && paccache --nocolor -ruk0"]))
            }
        }

        SetRow {
            icon: "log"
            title: qsTr("System logs")
            sub: qsTr("Trims the system journal down to its newest 200 MB")
            valueText: page.measured ? page.fmtBytes(page.parseHuman(page.cleanValue("JOURNAL", ""))) : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                text: qsTr("Trim")
                danger: true
                confirmText: qsTr("Trim system logs to 200 MB")
                tone: page.tone
                enabled: page.measured && page.parseHuman(page.cleanValue("JOURNAL", "")) > 200 * 1048576
                         && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("System logs")
                onClicked: page.runClean(qsTr("System logs"),
                    page.pk(120, ["journalctl", "--vacuum-size=200M"]))
            }
        }

        SetRow {
            icon: "trash"
            title: qsTr("Trash")
            sub: qsTr("Files you deleted · they cannot be put back once emptied")
            valueText: page.measured ? page.fmtBytes(page.cleanValue("TRASH", "0")) : ""

            SetButton {
                text: qsTr("Empty")
                danger: true
                confirmText: qsTr("Empty Trash · cannot be undone")
                tone: page.tone
                enabled: page.measured && Number(page.cleanValue("TRASH", "0")) > 4096 && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Trash")
                onClicked: page.runClean(qsTr("Trash"), ["gio", "trash", "--empty"])
            }
        }

        SetRow {
            icon: "box"
            title: qsTr("Unused packages")
            sub: !page.measured ? qsTr("Measuring…")
                 : page.orphans.length === 0
                   ? qsTr("No leftover packages")
                   : qsTr("%1 leftover packages nothing needs: %2")
                         .arg(page.orphans.length)
                         .arg(page.orphans.slice(0, 4).join(", ") + (page.orphans.length > 4 ? "…" : ""))
            valueText: page.measured && page.orphans.length > 0
                       ? page.fmtBytes(page.cleanValue("ORPHAN_SIZE", "")) : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                text: qsTr("Remove")
                danger: true
                confirmText: qsTr("Remove %1 unused packages").arg(page.orphans.length)
                tone: page.tone
                enabled: page.measured && page.orphans.length > 0 && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Unused packages")
                onClicked: page.runClean(qsTr("Unused packages"),
                    page.pk(300, ["pacman", "-Rns", "--noconfirm", "--"].concat(page.orphans)))
            }
        }

        SetRow {
            icon: "box"
            title: qsTr("Unused Flatpak runtimes")
            sub: page.flatpakUnused > 0
                 ? qsTr("%1 runtimes no installed app uses").arg(page.flatpakUnused)
                 : qsTr("Nothing unused")
            valueText: page.measured && page.hasFlatpak ? String(page.flatpakUnused) : ""
            available: !page.measured || page.hasFlatpak
            unavailableReason: qsTr("Flatpak is not installed")

            SetButton {
                text: qsTr("Remove")
                danger: true
                confirmText: qsTr("Remove %1 unused runtimes").arg(page.flatpakUnused)
                tone: page.tone
                enabled: page.measured && page.flatpakUnused > 0 && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Unused Flatpak runtimes")
                onClicked: page.runClean(qsTr("Unused Flatpak runtimes"),
                    ["flatpak", "uninstall", "--unused", "-y", "--noninteractive"])
            }
        }

        SetRow {
            icon: "img"
            title: qsTr("Thumbnail cache")
            sub: qsTr("Picture previews · Files makes them again as you browse")
            valueText: page.measured ? page.fmtBytes(page.cleanValue("THUMBS", "0")) : ""

            SetButton {
                text: qsTr("Clear")
                danger: true
                confirmText: qsTr("Clear the thumbnail cache")
                tone: page.tone
                enabled: page.measured && Number(page.cleanValue("THUMBS", "0")) > 4096 && !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Thumbnail cache")
                onClicked: page.runClean(qsTr("Thumbnail cache"),
                    ["find", page.thumbsDir, "-mindepth", "1", "-delete"])
            }
        }

        SetRow {
            visible: page.cleanNote !== ""
            title: page.cleanNote
        }
    }

    // ══ WHAT IS USING SPACE ══════════════════════════════════════════════
    component UsageBar: SetPips {
        implicitWidth: 180
        pipH: Theme.instPipHMini
    }

    SetCard {
        heading: qsTr("What is using space")
        tone: page.tone
        note: qsTr("Counting every file takes a minute or so, so it only runs when you ask.")

        SetRow {
            icon: "grid"
            title: qsTr("Analyse")
            sub: analyser.running ? qsTr("Counting… this can take a minute")
                 : page.analysed ? page.analyseNote
                 : qsTr("Your folders, programs, logs and caches by size")

            SetButton {
                text: page.analysed ? qsTr("Again") : qsTr("Analyse")
                icon: "grid"
                tone: page.tone
                busy: analyser.running
                busyText: qsTr("Counting…")
                enabled: !analyser.running
                onClicked: page.analyse()
            }
        }

        SetRow {
            visible: page.analysed && page.homeTotal > 0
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
                valueText: page.fmtBytes(modelData.bytes)
                UsageBar {
                    frac: page.homeTotal > 0 ? modelData.bytes / page.homeTotal : 0
                }
            }
        }

        SetRow {
            visible: page.analysed && page.systemRows.length > 0
            title: qsTr("Programs and system")
            sub: qsTr("Outside your home folder · bars compare them with each other")
        }

        Repeater {
            model: page.analysed ? page.systemRows : []
            delegate: SetRow {
                required property var modelData
                icon: "disk"
                title: modelData.name
                valueText: page.fmtBytes(modelData.bytes)
                UsageBar {
                    frac: page.systemRows.length > 0 && page.systemRows[0].bytes > 0
                          ? modelData.bytes / page.systemRows[0].bytes : 0
                }
            }
        }

        SetRow {
            visible: page.analysed
            icon: "clock"
            title: qsTr("Snapshots")
            sub: page.rootSnapshots >= 0
                 ? qsTr("%1 restore points · they share space with the system, so their real size needs administrator access").arg(page.rootSnapshots)
                 : qsTr("Not readable without administrator access")
            navigates: true
            onActivated: Bus.openSettings("backup")
        }
    }

    SetCard {
        heading: qsTr("Volumes")
        tone: page.tone
        note: qsTr("Encrypted volumes show as crypto_LUKS. Removable drives can be ejected.")

        Repeater {
            model: page.disks
            delegate: SetRow {
                required property var modelData
                title: String(modelData.name || "").toUpperCase()
                sub: [modelData.fstype, modelData.size, modelData.mountpoint]
                     .filter(function (x) { return x && x !== ""; }).join(" · ")
                valueText: modelData.fsavail || modelData.size || ""
            }
        }

        SetRow {
            visible: page.disks.length === 0
            title: qsTr("Volumes")
            sub: qsTr("No volumes reported")
        }

        SetRow {
            title: qsTr("USB & removable")
            sub: qsTr("Open, eject and plug-in notifications")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
    }

    SetCard {
        heading: qsTr("Disk management")
        tone: page.tone
        note: qsTr("Opening, unlocking and formatting ask for your password. Formatting is blocked on the system disk and needs the exact phrase shown below.")

        SetIceFace {
            compact: true
            kicker: qsTr("DISK TOOLS")
            reading: page.storageTools.udisksctl ? qsTr("Ready") : qsTr("Missing")
            caption: page.storageTools.udisksctl
                     ? qsTr("Opening and unlocking drives is available")
                     : qsTr("The disk tool is not installed")
            detail: page.storageTools.smartctl
                    ? qsTr("Disk health checks are available")
                    : qsTr("Disk health checks need the smartmontools package")
            selected: !!page.storageTools.udisksctl
        }

        Repeater {
            model: page.managedDisks
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: modelData.system ? qsTr("SYSTEM")
                        : modelData.removable ? qsTr("REMOVABLE")
                        : String(modelData.type || "").toUpperCase()
                reading: modelData.mounted ? qsTr("Mounted")
                         : (modelData.fstype || qsTr("Unformatted"))
                caption: String(modelData.path || "") + " · " + String(modelData.sizeText || "")
                detail: (modelData.mounts && modelData.mounts.length)
                        ? modelData.mounts.join(", ")
                        : [modelData.model, modelData.tran].filter(function (x) {
                            return x && x !== "";
                        }).join(" · ")
                selected: String(modelData.path || "") === page.selectedDiskPath
                interactive: true
                onActivated: page.selectDisk(modelData)
            }
        }

        SetIceFace {
            visible: page.managedDisks.length === 0
            compact: true
            kicker: qsTr("DISKS")
            caption: qsTr("No block devices reported")
        }

        SetRow {
            title: qsTr("Selected")
            sub: page.selectedDisk.system
                 ? qsTr("System disk · it cannot be formatted, unlocked or opened here")
                 : page.selectedDiskLabel
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Mount")
                tone: page.tone
                enabled: !!page.selectedDisk.canMount && !diskAction.running
                busy: diskAction.running
                onClicked: page.runDiskAction("mount")
            }
            SetButton {
                text: qsTr("Unmount")
                tone: page.tone
                enabled: !!page.selectedDisk.canUnmount && !diskAction.running
                busy: diskAction.running
                onClicked: page.runDiskAction("unmount")
            }
            SetButton {
                text: qsTr("Unlock")
                danger: true
                confirmText: qsTr("Unlock %1").arg(page.selectedDiskLabel)
                tone: page.tone
                enabled: !!page.selectedDisk.canUnlock && !page.selectedDisk.system
                         && !diskAction.running
                busy: diskAction.running
                onClicked: page.runDiskAction("unlock")
            }
            SetButton {
                text: qsTr("SMART")
                tone: page.tone
                enabled: !!page.selectedDisk.canSmart && !diskAction.running
                busy: diskAction.running
                onClicked: page.runDiskAction("smart")
            }
        }

        SetRow {
            title: qsTr("Format as")
            sub: page.selectedDisk.canFormat
                 ? qsTr("Type the phrase below to enable the button · formatting erases everything")
                 : qsTr("Only closed, non-system disks can be formatted")

            SetChoice {
                tone: page.tone
                defaultValue: page.formatFs
                options: [
                    { value: "exfat", label: qsTr("exFAT") },
                    { value: "vfat",  label: qsTr("FAT32") },
                    { value: "ext4",  label: qsTr("ext4") }
                ]
                onChosen: function (v) { page.formatFs = String(v); }
            }
        }

        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            text: page.formatPhrase !== ""
                  ? qsTr("To format, type exactly: %1").arg(page.formatPhrase)
                  : qsTr("Select a volume to see what to type to confirm.")
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WordWrap
        }

        TextInput {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.preferredHeight: Theme.s9
            enabled: !!page.selectedDisk.canFormat
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            clip: true
            text: page.formatConfirm
            onTextChanged: page.formatConfirm = text
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Format")
                danger: true
                confirmText: qsTr("Format %1 as %2").arg(page.selectedDiskLabel).arg(page.formatFs)
                tone: page.tone
                enabled: !!page.selectedDisk.canFormat
                         && page.formatConfirm === page.formatPhrase
                         && !diskAction.running
                busy: diskAction.running
                onClicked: page.formatSelected()
            }
        }

        SetIceFace {
            visible: page.diskNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.diskNote
            detail: page.smartNote
        }
    }

    SetCard {
        heading: qsTr("Trash")
        tone: page.tone
        note: qsTr("Put Back is in Files, in the Trash view. Emptying here does the same as there.")

        SetRow {
            title: qsTr("Weekly empty")
            sub: qsTr("Empties the Trash once a week · off until you turn it on")

            SetSwitch {
                tone: page.tone
                checked: page.trashWeekly
                onToggled: trashWeeklyWrite.running = true
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s4

            SetButton {
                text: qsTr("Open Trash")
                tone: page.tone
                onClicked: trashOpen.running = true
            }
            SetButton {
                text: qsTr("Empty now")
                danger: true
                confirmText: qsTr("Empty Trash · cannot be undone")
                tone: page.tone
                busy: trashEmpty.running
                onClicked: trashEmpty.running = true
            }
        }

        SetRow {
            visible: page.trashNote !== ""
            title: page.trashNote
        }
    }
}
