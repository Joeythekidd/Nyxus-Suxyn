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

    property var disks: []
    property string rootLine: ""
    property string lastNote: ""
    property bool trashWeekly: false
    property string trashNote: ""
    property var managedDisks: []
    property var storageTools: ({})
    property string diskNote: ""
    property bool diskNoteOk: true
    property var smartNotes: ({})          // device path -> the last SMART answer for it
    property string actionPath: ""         // the device the running action is for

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
        // arrived from the low-disk-space toast (DiskGuardian): count everything at once
        if (Bus.storageAuto) {
            Bus.storageAuto = false;
            page.analyse();
        }
    }
    Connections {
        target: Bus
        // the page is already open when the toast is tapped
        function onStorageAutoChanged() { if (Bus.storageAuto) { Bus.storageAuto = false; measure.running = true; page.analyse(); } }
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
    property bool cleanOk: true
    property bool analysed: false
    // ideas-1201: Downloads older than N days (read-only count; moving them to the Trash asks first)
    readonly property int dlDays: SettingsStore.numberValue("diskfree_dl_days", 90)
    readonly property string dlDir: Quickshell.env("XDG_DOWNLOAD_DIR") || (Quickshell.env("HOME") + "/Downloads")
    readonly property var dlOld: {
        var f = String(page.cleanValue("DL_OLD", "0 0")).trim().split(" ");
        return { n: parseInt(f[0], 10) || 0, bytes: Number(f[1]) || 0 };
    }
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
          // Downloads older than N days ($1): how many files and how many bytes (nothing is touched)
          + 'e DL_OLD "$(find "${XDG_DOWNLOAD_DIR:-$HOME/Downloads}" -type f -mtime +"$1" -printf "%s\\n" 2>/dev/null | awk \'{n++; s+=$1} END{printf "%d %d", n, s}\')"\n'
          + 'o=$(pacman -Qdtq 2>/dev/null | tr "\\n" " ")\n'
          + 'e ORPHANS "$o"\n'
          + 'if [ -n "$o" ]; then\n'
          + '  e ORPHAN_SIZE "$(LC_ALL=C pacman -Qi $o 2>/dev/null | awk -F": " \'/^Installed Size/{split($2,a," "); m=(a[2]=="KiB")?1024:(a[2]=="MiB")?1048576:(a[2]=="GiB")?1073741824:1; t+=a[1]*m} END{printf "%d", t}\')"\n'
          + 'fi\n'
          + 'if command -v flatpak >/dev/null 2>&1; then\n'
          // Answer "n" to flatpak's own prompt: it lists what --unused would
          // remove and then removes nothing. There is no --dry-run.
          + '  e FLATPAK_UNUSED "$(printf "n\\n" | timeout 20 flatpak uninstall --unused 2>/dev/null | grep -cE "^[[:space:]]*[0-9]+\\.[[:space:]]+[A-Za-z]")"\n'
          + 'fi\n', "sh", String(page.dlDays)]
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
        return ["env", page.rootPath, "timeout", "-k", "5", String(secs), "/usr/bin/pkexec"].concat(argv);
    }
    // A root helper by absolute path (polkit matches the path + the verb). Exit 69 when it is
    // not installed, so the note can say so instead of blaming the password prompt.
    readonly property string updaterHelper: "/usr/local/libexec/nyxus-updater-helper"
    function pkHelper(secs, helper, args) {
        return ["sh", "-c", 'h="$1"; shift; [ -x "$h" ] || exit 69; exec "$@"', "sh", helper]
               .concat(page.pk(secs, [helper].concat(args)));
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
            page.cleanOk = code === 0;
            if (code === 0)
                page.cleanNote = qsTr("%1: done · sizes below are measured again.").arg(label);
            else if (code === 124 || code === 137)
                page.cleanNote = qsTr("%1: no answer to the password prompt in time, so nothing was removed.").arg(label);
            else if (code === 126)
                page.cleanNote = qsTr("%1: the password prompt was dismissed, so nothing was removed.").arg(label);
            else if (code === 127)
                page.cleanNote = qsTr("%1: not authorised, so nothing was removed.").arg(label);
            else if (code === 69)
                page.cleanNote = qsTr("%1: the system update helper is not installed on this computer, so nothing was removed.").arg(label);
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
                page.analyseNote = qsTr("Measured %1").arg(Qt.formatTime(new Date(), Prefs.timeFmt));
            }
        }
    }


    function runDiskAction(action, path) {
        if (path === "" || diskAction.running)
            return;
        page.actionPath = path;
        diskAction.action = action;
        diskAction.command = ["env", page.execPath, "nyxus-storage", action, path];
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
                page.lastNote = qsTr("Could not read the disk");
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
        id: trashOpen
        running: false
        command: ["env", page.execPath, "nyxus-files", "trash:///"]   // TRK-3435
        onExited: function (code) { page.problem(code, qsTr("Could not open the Trash.")); }
    }

    Process {
        id: trashWeeklyWrite
        running: false
        command: ["systemctl", "--user",
                  page.trashWeekly ? "disable" : "enable",
                  "--now", "nyxus-trash-empty.timer"]
        onExited: function (code) {
            page.trashNote = code === 0 ? "" : qsTr("Could not change the weekly empty timer");
            trashWeeklyProbe.running = true;
        }
    }

    Process {
        id: diskList
        running: false
        command: ["env", page.execPath, "nyxus-storage", "list"]   // UDisks2/smartctl probe only
        onExited: function (code) {
            if (code !== 0) {
                page.diskNote = qsTr("Could not read the disks");
                page.diskNoteOk = false;
            }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.managedDisks = j.devices || [];
                    page.storageTools = j.tools || ({});
                } catch (e) {
                    page.diskNote = qsTr("The disk tool gave no readable answer");
                    page.diskNoteOk = false;
                }
            }
        }
    }

    Process {
        id: diskAction
        running: false
        property string action: ""
        command: ["env", page.execPath, "nyxus-storage", "list"]
        onExited: function (_code) {
            diskList.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.diskNoteOk = j.ok !== false;
                    if (diskAction.action === "smart") {
                        var m = Object.assign({}, page.smartNotes);
                        m[page.actionPath] = String(j.note || qsTr("Health read"));
                        page.smartNotes = m;
                        page.diskNote = page.diskNoteOk ? "" : String(j.note || "");
                    } else {
                        page.diskNote = String(j.note || "");
                    }
                } catch (e) {
                    page.diskNoteOk = false;
                    page.diskNote = qsTr("The disk tool gave no readable answer");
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

    readonly property string diskState: page.rootPct < 0 ? "" : page.rootPct >= 95 ? qsTr("Almost full")
        : page.rootPct >= 85 ? qsTr("Getting full") : qsTr("Healthy")
    // A size as the rows say it: "None" for nothing, never "0 B" on one row and "0" on the next
    function sizeOrNone(b) {
        var n = Number(b);
        return !(n > 0) ? qsTr("None") : page.fmtBytes(n);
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
            readonly property bool known: page.rootBits.length >= 4
            function unit(t) { return String(t).replace(/^([\d.]+)([KMGT])i?B?$/, "$1 $2iB"); }       // df writes "7.5G"
            readonly property var parts_: {
                if (!page.analysed || analyser.running) return [];
                var a = page.homeRows.map(function (r) { return { name: r.name, bytes: Number(r.bytes) || 0 }; }).concat(page.systemRows.map(function (r) { return { name: r.name, bytes: Number(r.bytes) || 0 }; }));
                a.sort(function (x, y) { return y.bytes - x.bytes; }); return a.slice(0, 6);
            }
            art: "disk"; artState: ({ v: page.rootPct >= 0 ? page.rootPct / 100 : 0 })
            title: !known ? qsTr("Reading the system disk") : qsTr("%1 free").arg(unit(page.rootBits[2]))
            status: known ? page.diskState : qsTr("Reading"); statusTone: !known ? "dim" : page.rootPct >= 85 ? "hot" : "ok"
            sub: known ? qsTr("%1 of %2 is used on the disk the system runs from").arg(unit(page.rootBits[1])).arg(unit(page.rootBits[0])) : qsTr("Asking how full it is")
            id: stHero
            live: SetStorageBar { frac: page.rootPct >= 0 ? page.rootPct / 100 : 0; total: page.parseHuman(page.rootBits.length > 0 ? page.rootBits[0] : ""); parts: stHero.parts_; fmt: page.fmtBytes }
            busy: analyser.running; busyTitle: qsTr("Counting your files"); busySub: qsTr("Every folder is read once; this can take a minute")
            SetButton { text: page.analysed ? qsTr("Measure again") : qsTr("What is using space?"); icon: "disk"; busy: analyser.running; busyText: qsTr("Counting…"); onClicked: page.analyse() }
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
                sub: page.lastNote !== "" ? page.lastNote
                     : page.rootBits.length < 4 ? qsTr("Reading…")
                     : qsTr("%1 used of %2 · %3 free").arg(page.rootBits[1]).arg(page.rootBits[0]).arg(page.rootBits[2])
                valueText: page.rootPct >= 0 ? page.rootReading : ""
                meter: page.rootPct >= 0 ? page.rootPct / 100 : -1
                meterWarm: true
            }
        } }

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
            sub: DiskGuardian.snoozeCount > 0 ? qsTr("%1 on hold · they ask again when the day is over").arg(DiskGuardian.snoozeCount)
                                              : qsTr("None on hold")
            SetButton {
                visible: DiskGuardian.snoozeCount > 0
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
        summary: page.cleanNote !== "" && page.cleanOk ? qsTr("Cleaned") : (!page.measured ? qsTr("Measuring") : "")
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
            sub: !page.measured ? qsTr("Measuring…")
                 : pkgRow.files === 0
                   ? qsTr("Keeps the last two versions of each package · nothing to clean now")
                   : qsTr("Keeps the last two versions of each package · %1 can go").arg(page.fmtBytes(pkgRow.can))
            valueText: page.measured && pkgRow.files === 0 ? page.sizeOrNone(page.cleanValue("PKG", "")) : ""
            available: !page.measured || (page.hasPaccache && page.hasPkexecTool)
            unavailableReason: !page.hasPaccache ? qsTr("Needs the pacman-contrib package, which is not installed")
                                                 : qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: page.measured && pkgRow.files > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Clean")
                danger: true
                confirmText: qsTr("Remove %1 old package files").arg(pkgRow.files)
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Old package downloads")
                onClicked: page.runClean(qsTr("Old package downloads"), page.pk(120,
                    ["sh", "-c", "paccache --nocolor -rk2 && paccache --nocolor -ruk0"]))
            }
        }

        SetRow {
            readonly property real bytes: page.parseHuman(page.cleanValue("JOURNAL", ""))
            readonly property bool trim: page.measured && logRow.bytes > 200 * 1048576
            id: logRow
            icon: "log"
            title: qsTr("System logs")
            sub: logRow.trim ? qsTr("Trims the system journal down to its newest 200 MB · now %1").arg(page.fmtBytes(logRow.bytes))
                             : qsTr("Kept at 200 MB or less · nothing to trim now")
            valueText: page.measured && !logRow.trim ? page.sizeOrNone(logRow.bytes) : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: logRow.trim
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Trim")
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
            readonly property real bytes: Number(page.cleanValue("TRASH", "0"))
            readonly property bool some: page.measured && trashRow.bytes > 4096
            id: trashRow
            icon: "trash"
            title: qsTr("Trash")
            sub: trashRow.some ? qsTr("Files you deleted · %1 · they cannot be put back once emptied").arg(page.fmtBytes(trashRow.bytes))
                               : qsTr("Files you deleted · the Trash is empty")
            valueText: page.measured && !trashRow.some ? qsTr("Empty") : ""

            SetButton {
                visible: trashRow.some
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Empty")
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
                onChosen: function (v) { measure.running = true; }
            }
        }

        SetRow {
            id: dlRow
            icon: "folder"
            title: qsTr("Old downloads")
            sub: !page.measured ? qsTr("Measuring…")
                 : page.dlOld.n === 0 ? qsTr("Nothing in Downloads is older than %1 days").arg(page.dlDays)
                 : qsTr("%1 files older than %2 days · %3 · they go to the Trash, not away").arg(page.dlOld.n).arg(page.dlDays).arg(page.fmtBytes(page.dlOld.bytes))
            valueText: page.measured && page.dlOld.n === 0 ? qsTr("None") : ""

            Row {
                spacing: Theme.s3
                visible: page.measured && page.dlOld.n > 0
                width: visible ? implicitWidth : 0
                SetButton {
                    text: qsTr("Show")
                    ghost: true
                    tone: page.tone
                    onClicked: Quickshell.execDetached(["env", page.execPath, "nyxus-files", page.dlDir])
                }
                SetButton {
                    text: qsTr("Move to Trash")
                    danger: true
                    confirmText: qsTr("Move %1 old downloads to the Trash").arg(page.dlOld.n)
                    tone: page.tone
                    enabled: !cleaner.running
                    busy: cleaner.running && cleaner.what === qsTr("Old downloads")
                    onClicked: page.runClean(qsTr("Old downloads"), ["sh", "-c",
                        'find "$1" -type f -mtime +"$2" -print0 | xargs -0 -r gio trash', "sh", page.dlDir, String(page.dlDays)])
                }
            }
        }

        SetRow {
            id: orphanRow
            icon: "box"
            title: qsTr("Unused packages")
            sub: !page.measured ? qsTr("Measuring…")
                 : page.orphans.length === 0
                   ? qsTr("No leftover packages")
                   : [page.orphans.length === 1 ? qsTr("1 package nothing needs") : qsTr("%1 packages nothing needs").arg(page.orphans.length),
                      Number(page.cleanValue("ORPHAN_SIZE", "0")) > 0 ? page.fmtBytes(page.cleanValue("ORPHAN_SIZE", "0")) : "",
                      page.orphans.slice(0, 3).join(", ") + (page.orphans.length > 3 ? "…" : "")]
                     .filter(function (x) { return x !== ""; }).join(" · ")
            valueText: page.measured && page.orphans.length === 0 ? qsTr("None") : ""
            available: !page.measured || page.hasPkexecTool
            unavailableReason: qsTr("Needs the administrator prompt, which is missing")

            SetButton {
                visible: page.measured && page.orphans.length > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Remove")
                danger: true
                confirmText: qsTr("Remove %1 unused packages").arg(page.orphans.length)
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
            sub: page.flatpakUnused > 0
                 ? (page.flatpakUnused === 1 ? qsTr("1 runtime no installed app uses")
                                             : qsTr("%1 runtimes no installed app uses").arg(page.flatpakUnused))
                 : qsTr("Every runtime is in use")
            valueText: page.measured && page.flatpakUnused === 0 ? qsTr("None") : ""
            available: !page.measured || page.hasFlatpak
            unavailableReason: qsTr("Flatpak is not installed")

            SetButton {
                visible: page.measured && page.flatpakUnused > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Remove")
                danger: true
                confirmText: qsTr("Remove %1 unused runtimes").arg(page.flatpakUnused)
                tone: page.tone
                enabled: !cleaner.running
                busy: cleaner.running && cleaner.what === qsTr("Unused Flatpak runtimes")
                onClicked: page.runClean(qsTr("Unused Flatpak runtimes"),
                    ["flatpak", "uninstall", "--unused", "-y", "--noninteractive"])
            }
        }

        SetRow {
            readonly property real bytes: Number(page.cleanValue("THUMBS", "0"))
            readonly property bool some: page.measured && thumbRow.bytes > 4096
            id: thumbRow
            icon: "img"
            title: qsTr("Thumbnail cache")
            sub: thumbRow.some ? qsTr("Picture previews · %1 · Files makes them again as you browse").arg(page.fmtBytes(thumbRow.bytes))
                               : qsTr("Picture previews · nothing cached now")
            valueText: page.measured && !thumbRow.some ? qsTr("None") : ""

            SetButton {
                visible: thumbRow.some
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                text: qsTr("Clear")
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
                 : qsTr("Your folders, programs, logs and caches · takes a minute")

            SetButton {
                text: page.analysed ? qsTr("Measure again") : qsTr("Measure")
                icon: "pie"
                tone: page.tone
                busy: analyser.running
                busyText: qsTr("Counting…")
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
            sub: page.rootSnapshots >= 0
                 ? qsTr("%1 restore points · their real size needs administrator access").arg(page.rootSnapshots)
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
                meter: page.systemRows.length > 0 && page.systemRows[0].bytes > 0
                       ? modelData.bytes / page.systemRows[0].bytes : -1
            }
        }
    }

    // ══ DISKS: health and encryption; everything else is on Drives ══════
    SetCard {
        heading: qsTr("Disks")
        summary: diskAction.running ? qsTr("Working") : (!page.storageTools.smartctl && page.managedDisks.length > 0 ? qsTr("No health tool") : "")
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
                    danger: drv.act === "unlock"
                    confirmText: qsTr("Unlock %1").arg(page.driveTitle(drv.modelData))
                    tone: page.tone
                    busy: diskAction.running && page.actionPath === String(drv.modelData.path || "")
                    onClicked: page.runDiskAction(drv.act, String(drv.modelData.path || ""))
                }
            }
        }

        SetRow {
            visible: page.managedDisks.length === 0
            icon: "disk"
            title: qsTr("Disks")
            sub: page.diskNote !== "" && !page.diskNoteOk ? qsTr("Not readable · the disk tool did not answer")
                                                          : qsTr("Reading the drives…")
        }

        SetBanner {
            visible: page.diskNote !== "" && !page.diskNoteOk && page.managedDisks.length > 0
            text: page.diskNote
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
            sub: page.trashWeekly ? qsTr("On · once a week, anything that has been in the Trash for more than 7 days is removed")
                                  : qsTr("Off · the Trash keeps everything until you empty it")

            SetSwitch {
                tone: page.tone
                checked: page.trashWeekly
                enabled: !trashWeeklyWrite.running
                onToggled: trashWeeklyWrite.running = true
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
