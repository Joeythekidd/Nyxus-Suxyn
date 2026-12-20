// Nyxus Suxyn — Settings ▸ System ▸ About this system.
//
// The engine's proof page. It exists to show that the scaffolding actually
// carries a real page end to end: a live backend, a card, rows, a value on the
// right, an action button, and a copy of the whole report.
//
// ── the backend ─────────────────────────────────────────────────────────
// Everything here comes from files and commands that exist on any Arch
// machine, read ONCE when the page opens and again only when asked:
//
//   /etc/os-release            edition, build id and version stamp
//   uname -r / -m              kernel and architecture
//   /proc/cpuinfo              CPU model and core count
//   /proc/meminfo              installed memory
//   /proc/uptime               uptime
//   hostnamectl                chassis and hardware vendor/model
//   lspci                      graphics adapters
//   $XDG_SESSION_TYPE, $XDG_CURRENT_DESKTOP, $WAYLAND_DISPLAY
//   hyprctl version            compositor build
//   qs --version               shell build
//
// ONE `Process`, not eleven. The `hyprlock` lesson in `HANDOFF.md` is that
// subprocess-per-field starves the event loop; the rule that came out of it is
// that a panel gathers on open, in one shot, and never on a short timer. This
// page has no timer at all — uptime is stamped "as of" the read, which is
// honest, rather than counting up and pretending it is live.
//
// Nothing here writes. About is a report, and a report with a settings control
// in it is how someone changes their hostname while trying to read it.
//
// TRK-4300 (2026-11-20) — two deliberate exceptions, both kept in their own
// cards at the bottom so the report above stays a report:
//   · RENAME. The name is typed into a field and changes ONLY on Apply,
//     never while editing. `hostnamectl set-hostname` talks to hostnamed and
//     polkit asks; it runs under `timeout -k 5 60` (HardwareCaps' bounded-
//     prompt pattern) and the result is the name the system reads back
//     afterwards, never the name we asked for.
//   · EXPORT DIAGNOSTICS. One plain-text file, written into ~/Desktop (or ~),
//     named with a timestamp, mode 600, then its folder is opened. Nothing is
//     uploaded anywhere. MAC addresses and password/token/secret values are
//     masked on the way in. The fuller redacted bundle is still Health's.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "AboutModel.js" as AboutModel

SetPage {
    id: page

    // Handed in by the window's Loader. Declared here rather than in
    // `SetPage.qml` because it is the loader's contract with a PAGE, not part
    // of what a page scaffold is.
    property var entry: null

    title: qsTr("About this system")
    blurb: qsTr("What this computer is, what it runs and how long it has been on.")

    // ── the report ──────────────────────────────────────────────────────
    // One flat map, filled by the collector below. Every row binds to a key
    // and shows `unknownText` until the collector answers — never an empty
    // string, because a blank value on the right of a row reads as a failure
    // rather than as "still reading".
    property var facts: ({})
    property bool collected: false
    readonly property string unknownText: "—"

    function fact(k) {
        var v = page.facts[k];
        return (v === undefined || v === null || v === "") ? page.unknownText : String(v);
    }

    // ── the collector ───────────────────────────────────────────────────
    // A single `sh -c` emitting `key\tvalue` lines. Tab-separated because a
    // value can contain anything — a GPU model has colons and commas in it —
    // and a tab is the one character none of these fields carry.
    //
    // Every lookup is guarded: a machine with no `lspci`, no battery, or no
    // `hyprctl` on PATH must still produce a complete report with the missing
    // line simply absent, not a shell error on stderr and a half-empty page.
    Process {
        id: collector
        running: false
        command: ["sh", "-c", `
            emit() { printf '%s\t%s\n' "$1" "$2"; }

            if [ -r /etc/os-release ]; then
              . /etc/os-release 2>/dev/null
              emit edition   "\${PRETTY_NAME:-\$NAME}"
              emit osversion "\${VERSION_ID:-rolling}"
              emit buildid   "\${BUILD_ID:-unstamped}"
            fi

            emit kernel "$(uname -r 2>/dev/null)"
            emit arch   "$(uname -m 2>/dev/null)"
            emit host   "$(uname -n 2>/dev/null)"
            if command -v hostnamectl >/dev/null 2>&1; then
              emit statichost "$(hostnamectl --static 2>/dev/null)"
              emit hasHostnamectl yes
            fi
            command -v wl-copy >/dev/null 2>&1 && emit hasWlcopy yes
            command -v journalctl >/dev/null 2>&1 && emit hasJournal yes

            if [ -r /proc/cpuinfo ]; then
              emit cpu "$(awk -F': ' '/^model name/{print $2; exit}' /proc/cpuinfo)"
              emit cores "$(awk '/^processor/{n++} END{print n+0}' /proc/cpuinfo) threads"
            fi

            if [ -r /proc/meminfo ]; then
              emit memory "$(awk '/^MemTotal:/{printf "%.1f GiB", $2/1048576}' /proc/meminfo)"
              emit memfree "$(awk '/^MemAvailable:/{printf "%.1f GiB available", $2/1048576}' /proc/meminfo)"
            fi

            if [ -r /proc/uptime ]; then
              emit uptime "$(awk '{d=int($1/86400); h=int(($1%86400)/3600); m=int(($1%3600)/60);
                                   if (d>0) printf "%dd %dh %dm", d, h, m;
                                   else if (h>0) printf "%dh %dm", h, m;
                                   else printf "%dm", m}' /proc/uptime)"
            fi

            if command -v hostnamectl >/dev/null 2>&1; then
              emit vendor  "$(hostnamectl --json=short 2>/dev/null | sed -n 's/.*"HardwareVendor":"\\([^"]*\\)".*/\\1/p')"
              emit model   "$(hostnamectl --json=short 2>/dev/null | sed -n 's/.*"HardwareModel":"\\([^"]*\\)".*/\\1/p')"
              emit chassis "$(hostnamectl --json=short 2>/dev/null | sed -n 's/.*"Chassis":"\\([^"]*\\)".*/\\1/p')"
            fi

            if command -v lspci >/dev/null 2>&1; then
              emit gpu "$(lspci 2>/dev/null | grep -iE 'vga|3d controller' \\
                          | sed 's/^[^ ]* //; s/^[^:]*: //' | paste -sd';' -)"
            fi

            # storage of the system volume, in bytes (AboutModel formats them)
            if command -v df >/dev/null 2>&1; then
              df -B1 --output=size,used,avail / 2>/dev/null | awk 'NR==2{print "storage_total\t" $1; print "storage_used\t" $2; print "storage_free\t" $3}'
            fi
            # firmware and serial: only what the kernel lets this user read. The serial is
            # root-only on most machines and is never asked for with a password prompt.
            for k in bios_vendor bios_version bios_date product_serial; do
              [ -r "/sys/class/dmi/id/$k" ] && emit "$k" "$(cat "/sys/class/dmi/id/$k" 2>/dev/null)"
            done
            emit installed "$(stat -c %w / 2>/dev/null)"
            emit machineid_short "$(cut -c1-8 /etc/machine-id 2>/dev/null)"

            emit session   "\${XDG_SESSION_TYPE:-unknown}"
            emit desktop   "\${XDG_CURRENT_DESKTOP:-unknown}"
            emit wayland   "\${WAYLAND_DISPLAY:-none}"

            if command -v hyprctl >/dev/null 2>&1; then
              emit compositor "$(hyprctl version 2>/dev/null | awk 'NR==1{print}' \\
                                 | sed 's/^Hyprland //; s/ built.*//')"
            fi
            if command -v qs >/dev/null 2>&1; then
              emit shell "$(qs --version 2>/dev/null | head -n1)"
            fi

            if [ -r /sys/firmware/efi ] || [ -d /sys/firmware/efi ]; then
              emit firmware "UEFI"
            else
              emit firmware "BIOS / legacy"
            fi
        `]

        stdout: StdioCollector {
            onStreamFinished: {
                var next = AboutModel.parse(this.text);
                page.facts = next;
                page.collected = true;
                if (page.renameVerify) {
                    page.renameVerify = false;
                    var now = String(next["statichost"] || next["host"] || "").toLowerCase();
                    page.renameNote = now === page.renameWanted
                        ? qsTr("Renamed to ") + now + qsTr(". New shells and the login screen will use it.")
                        : qsTr("The system accepted the change, but the name still reads ")
                          + (now || "—") + qsTr(".");
                }
                if (page.renameDraft === "")
                    page.renameDraft = page.currentName;
                page.stampedAt = Qt.formatDateTime(new Date(), Prefs.timeFmtSeconds);
            }
        }

        // stderr is deliberately not swallowed into the page. A tool that is
        // missing already shows as an absent row; anything else is a genuine
        // problem and belongs where a developer will see it.
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("About: collector stderr: " + this.text);
            }
        }
    }

    property string stampedAt: ""

    // Gather when the page is constructed — which, because the window's Loader
    // builds a page on selection and destroys it on the next, means "every
    // time you open About" and never while you are somewhere else.
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        collector.running = true;
        scrProbe.running = true;
    }

    Component.onCompleted: { collector.running = true; scrProbe.running = true; }

    // about-more-1212: what the compositor knows about each screen that Quickshell's own screen list does not carry:
    // its size on the desk and how often it redraws. Asked once when the page opens (and again with Refresh).
    property var scrInfo: ({})          // output name -> { hz, inch }
    Process {
        id: scrProbe
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                var o = {};
                try {
                    var a = JSON.parse(String(this.text));
                    for (var i = 0; i < a.length; i++) {
                        var w = Number(a[i].physicalWidth || 0), h = Number(a[i].physicalHeight || 0);
                        var sc = Number(a[i].scale) > 0 ? Number(a[i].scale) : 1;
                        o[String(a[i].name)] = { hz: Number(a[i].refreshRate) || 0, inch: w > 0 && h > 0 ? Math.sqrt(w * w + h * h) / 25.4 : 0,
                                                 lw: Math.round(Number(a[i].width || 0) / sc), lh: Math.round(Number(a[i].height || 0) / sc) };
                    }
                } catch (e) { o = {}; }      // no compositor answer: the line simply stays without size and rate
                page.scrInfo = o;
            }
        }
    }
    readonly property string screenLine: { var scr = Quickshell.screens; return scr && scr.length > 0 ? scr[0].width + " × " + scr[0].height : ""; }
    readonly property string screenSub: {
        var scr = Quickshell.screens;
        if (!scr || scr.length === 0) return "";
        return page._join([page._panelName(scr[0]), page._panelFacts(scr[0]), scr.length > 1 ? qsTr("and %1 more").arg(scr.length - 1) : ""]);
    }
    // "16.0 inch · 165 Hz", or whichever half is known; "" when neither
    function _panelFacts(s) {
        var k = page.scrInfo[String((s && s.name) || "")];
        if (!k && s) {      // the output goes by another name here: the ONE screen of the same size on the desktop, or none
            var hit = null, n = 0;
            for (var nm in page.scrInfo)
                if (page.scrInfo[nm].lw === s.width && page.scrInfo[nm].lh === s.height) { hit = page.scrInfo[nm]; n++; }
            if (n === 1) k = hit;
        }
        if (!k) return "";
        return page._join([k.inch > 0 ? qsTr("%1 inch").arg(k.inch.toFixed(1)) : "", k.hz > 0 ? qsTr("%1 Hz").arg(Math.round(k.hz)) : ""]);
    }

    // ── the report, as text ─────────────────────────────────────────────
    // Built from the same map the rows show, so what lands on the clipboard is
    // exactly what is on screen. A support paste that disagrees with the
    // window is worse than no button.
    function reportText() {
        var order = [
            ["Edition",     "edition"],   ["Build",       "buildid"],
            ["Kernel",      "kernel"],    ["Architecture", "arch"],
            ["Hostname",    "host"],      ["Firmware",    "firmware"],
            ["Vendor",      "vendor"],    ["Model",       "model"],
            ["CPU",         "cpu"],       ["Threads",     "cores"],
            ["Memory",      "memory"],    ["Graphics",    "gpu"],
            ["Session",     "session"],   ["Desktop",     "desktop"],
            ["Compositor",  "compositor"],["Shell",       "shell"],
            ["Uptime",      "uptime"],
            ["Firmware version", "bios_version"], ["Installed", "installed"]
        ];
        var out = "Nyxus Suxyn — system report\n";
        for (var i = 0; i < order.length; ++i)
            out += order[i][0] + ": " + page.fact(order[i][1]).split(";").join(" · ") + "\n";
        out += "Storage: " + (AboutModel.storageLine(page.facts) || page.unknownText) + "\n";
        if (page.screenLine !== "") out += "Display: " + page._join([page.screenLine, page.screenSub]) + "\n";
        return out;
    }

    Process {
        id: copyProc
        running: false
        onExited: function (code) {
            page.copyNote = code === 0
                ? qsTr("Copied. Paste it wherever you need it.")
                : qsTr("Could not copy (error ") + code + ").";
        }
    }
    property string copyNote: ""

    // ── rename (TRK-4300) ───────────────────────────────────────────────
    // Same rule as the welcome hostname step and Account's rename:
    // letters, digits, hyphens, 1–63, no hyphen at either end. Lower-cased,
    // because hostnames are case-insensitive and hostnamed stores what it
    // is given.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    property string renameDraft: ""
    property string renameNote: ""
    property string renameWanted: ""
    property bool renameVerify: false
    readonly property string currentName: page.facts["statichost"] || page.facts["host"] || ""

    function hostnameError(name) {
        var n = String(name || "").trim().toLowerCase();
        if (!n)
            return qsTr("Give the computer a name.");
        if (n.length > 63)
            return qsTr("Keep it to 63 characters.");
        if (!/^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(n))
            return qsTr("Letters, numbers and hyphens only, starting and ending with a letter or number.");
        return "";
    }

    Process {
        id: renameHost
        running: false
        property string err: ""
        // 60 s bound: a dismissed or never-drawn polkit prompt otherwise
        // leaves hostnamectl waiting indefinitely. 124 = timed out.
        command: ["env", page.execPath, "timeout", "-k", "5", "60",
                  "hostnamectl", "set-hostname", page.renameWanted]
        stderr: StdioCollector {
            onStreamFinished: renameHost.err = String(this.text).trim()
        }
        onExited: function (code) {
            if (code === 124 || code === 137) {
                page.renameNote = qsTr("No answer to the password prompt within a minute, so nothing was changed.");
            } else if (code !== 0) {
                var e = renameHost.err;
                if (/access denied|not authorized|authentication|interactive/i.test(e))
                    page.renameNote = qsTr("Administrator permission was not granted, so the name was not changed.");
                else
                    page.renameNote = qsTr("The rename did not go through (error ") + code + ")"
                                      + (e !== "" ? ": " + e : ".");
            } else {
                // Success is what the system reads back, not exit 0.
                page.renameVerify = true;
                page.renameNote = qsTr("Checking…");
            }
            collector.running = true;
        }
    }

    // ── export diagnostics (TRK-4300) ───────────────────────────────────
    // One `sh -c`, read-only on the system, writing ONE file under $HOME.
    // The path is printed on stdout as the last line so the page can show
    // and reveal exactly the file that was written.
    property string exportPath: ""
    property string exportNote: ""
    readonly property string exportScript: `
        umask 077
        dir="$HOME/Desktop"; [ -d "$dir" ] && [ -w "$dir" ] || dir="$HOME"
        out="$dir/nyxus-diagnostics-$(date +%Y%m%d-%H%M%S).txt"
        sec() { printf '\\n===== %s =====\\n' "$1"; }
        {
          echo "Nyxus Suxyn — diagnostics"
          echo "Written $(date -Is) on this machine. Nothing was uploaded."
          echo "MAC addresses, the machine ID and password/token/secret values are masked."
          sec "OS"
          cat /etc/os-release 2>/dev/null
          sec "Kernel"
          uname -a 2>/dev/null
          sec "Hardware"
          command -v hostnamectl >/dev/null 2>&1 && hostnamectl 2>/dev/null
          awk -F': ' '/^model name/{print "CPU: " $2; exit}' /proc/cpuinfo 2>/dev/null
          awk '/^MemTotal:/{printf "Memory: %.1f GiB\\n", $2/1048576}' /proc/meminfo 2>/dev/null
          command -v lspci >/dev/null 2>&1 && lspci 2>/dev/null | grep -iE 'vga|3d controller'
          sec "Compositor (hyprctl version)"
          command -v hyprctl >/dev/null 2>&1 && hyprctl version 2>/dev/null || echo "hyprctl not available"
          sec "Failed units (systemctl --failed)"
          systemctl --failed --no-pager 2>&1
          sec "Failed user units (systemctl --user --failed)"
          systemctl --user --failed --no-pager 2>&1
          sec "Errors this boot (journalctl -b -p 3, last 300 lines)"
          journalctl -b -p 3 --no-pager 2>&1 | tail -n 300
        } | sed -E \\
            -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/[mac]/g' \\
            -e 's/(Machine ID:[[:space:]]*)[0-9a-f]+/\\1[masked]/' \\
            -e 's/((password|passwd|passphrase|psk|token|secret|api[_-]?key)[A-Za-z_-]{0,12}[=:][[:space:]]*)[^[:space:]]+/\\1[masked]/Ig' \\
            > "$out" || exit 3
        printf '%s\\n' "$out"
    `

    Process {
        id: exportProc
        running: false
        command: ["sh", "-c", page.exportScript]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).trim().split("\n");
                page.exportPath = lines.length > 0 ? lines[lines.length - 1].trim() : "";
            }
        }
        onExited: function (code) {
            if (code !== 0 || page.exportPath === "") {
                page.exportNote = qsTr("Could not write the diagnostics file (error ") + code + ").";
                page.exportPath = "";
                return;
            }
            page.exportNote = "";
            page.revealExport();
        }
    }

    function revealExport() {
        if (page.exportPath === "")
            return;
        var dir = page.exportPath.substring(0, page.exportPath.lastIndexOf("/"));
        Quickshell.execDetached(["xdg-open", dir]);
    }

    // ══ the page ═══════════════════════════════════════════════════════
    // The certificate is the object. Model / CPU / RAM as a labelled
    // spreadsheet was the leftover form. Copy still dumps the same map.

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // A fact that was not reported is left out of its row rather than printed as "unknown · unknown"
    // or a bare "—"; each fact has its own row so nothing is cut off at the row's end.
    function known(k) { return page.fact(k) !== page.unknownText && page.fact(k) !== "unknown"; }
    // "Quickshell 0.3.2 (revision f10ac8a6…)" → the version on the right, the revision in the caption
    readonly property string shellVersion: page.known("shell") ? page.fact("shell").split(" (")[0] : ""
    readonly property string shellRevision: {
        var m = /\(revision ([0-9a-f]+)/.exec(page.fact("shell"));
        return m ? m[1].substring(0, 8) : "";
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            artState: ({})
            art: page.fact("chassis") === "desktop" || page.fact("chassis") === "server" ? "tower" : "laptop"
            title: page.known("model") ? page.fact("model") : page.known("host") ? page.fact("host") : qsTr("This computer")
            status: page.collected ? (page.known("edition") ? page.fact("edition") : qsTr("Nyxus Suxyn")) : qsTr("Reading")
            statusTone: page.collected ? "ok" : "dim"
            sub: [page.known("vendor") ? page.fact("vendor") : "", page.known("model") && page.known("host") ? qsTr("on the network as %1").arg(page.fact("host")) : "",
                  page.known("uptime") ? qsTr("up for %1").arg(page.fact("uptime")) : ""].filter(function (x) { return x !== ""; }).join(" · ").replace(/^./, function (c) { return c.toUpperCase(); })
            readonly property int usedPct: AboutModel.percentUsed(page.facts.storage_total, page.facts.storage_used)
            reads: [
                { label: qsTr("Processor"), value: page.known("cpu") ? page.fact("cpu").replace(/\(R\)|\(TM\)| CPU.*$| w\/.*$| with .*$|\d+-Core.*$/g, "").trim() : "", words: true, note: page.known("cores") ? page.fact("cores") : "" },
                { label: qsTr("Memory"), value: page.known("memory") ? String(Math.round(parseFloat(page.fact("memory")))) : "", unit: "GiB", frac: Sys.memPercent !== undefined ? Sys.memPercent / 100 : -1, note: page.known("memfree") ? page.fact("memfree") : "" },
                { label: qsTr("Storage"), value: usedPct >= 0 ? String(usedPct) : "", unit: "%", frac: usedPct >= 0 ? usedPct / 100 : -1, note: usedPct >= 0 ? qsTr("%1 free").arg(AboutModel.bytes(page.facts.storage_free)) : "", go: function () { Bus.openSettings("storage"); } },
                { label: qsTr("Graphics"), value: page.known("gpu") ? String(page.fact("gpu").split(";").length) : "", unit: page.known("gpu") && page.fact("gpu").split(";").length === 1 ? qsTr("chip") : qsTr("chips"), note: page.known("gpu") ? page.fact("gpu").split(";").map(function (g) { var b = /\[([^\]]+)\]/g, m, l = ""; while ((m = b.exec(g)) !== null) if (!/^AMD\/ATI$/.test(m[1])) l = m[1]; return (l !== "" ? l : g.trim()).split(" / ")[0]; }).map(function (g, i, all) { return i === 0 ? g + (all.length > 1 ? " " + qsTr("and %1 more").arg(all.length - 1) : "") : ""; }).join("") : "" } ]
            note: page.copyNote
            SetButton { visible: page.facts["hasWlcopy"] === "yes"; text: qsTr("Copy the details"); icon: "note"; onClicked: { copyProc.command = ["wl-copy", "--", page.reportText()]; copyProc.running = true; } }
            SetButton { text: qsTr("Check for updates"); icon: "refresh"; onClicked: Bus.openSettings("updates") }
            SetButton { text: qsTr("Take the tour"); icon: "help"; onClicked: Bus.openTour() }
        }
    }

    // ══ settings-centrepieces-1212 · THE PORTRAIT: the machine drawn with its parts, and what each is doing now ══
    readonly property bool isTower: page.fact("chassis") === "desktop" || page.fact("chassis") === "server"
    function _chip(s) {      // "…: Advanced Micro Devices, Inc. [AMD/ATI] Phoenix3 (rev c2)" → the name people know it by
        var t = String(s).replace(/^[^:]*:\s*/, "").replace(/\s*\(rev [0-9a-f]+\)\s*$/i, "");
        var m = t.match(/\[([^\]\/]{4,})\]\s*$/);
        if (m) return m[1];
        return t.replace(/^(Advanced Micro Devices, Inc\.|Intel Corporation|NVIDIA Corporation)\s*/i, "").replace(/\[[^\]]*\]\s*/g, "").trim();
    }
    function _join(a) { return a.filter(function (x) { return x !== ""; }).join(" · "); }
    // the panel's own name when it gives one; a panel that reports nothing useful ("Unknown", a bare hex id, or only
    // its connector) gets no second line at all: the drawing never prints a placeholder word
    function _panelName(s) {
        var model = String((s && s.model) || "").trim();
        return model === "" || /^(unknown|n\/a|none|default)$/i.test(model) || /^0x[0-9a-f]+$/i.test(model) ? "" : model;
    }
    readonly property var portraitParts: {
        var o = {};
        var scr = Quickshell.screens;
        if (scr && scr.length > 0)
            o.display = { value: scr[0].width + " × " + scr[0].height,
                          sub: page._join([page._panelFacts(scr[0]), scr.length > 1 ? qsTr("and %1 more").arg(scr.length - 1) : page._panelName(scr[0])]), frac: -1, link: "display" };
        if (page.known("cpu"))
            o.cpu = { value: page.fact("cpu").replace(/\(R\)|\(TM\)| CPU.*$| w\/.*$| with .*$|\d+-Core.*$/g, "").trim(),
                      sub: page._join([page.known("cores") ? page.fact("cores") : "", qsTr("%1% busy").arg(Sys.cpuPercent), Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""]),
                      frac: Sys.cpuPercent / 100 };
        if (page.known("gpu")) {
            var g = page.fact("gpu").split(";").map(function (x) { return page._chip(x); }).filter(function (x) { return x !== ""; });
            if (g.length > 0)
                o.gpu = { value: g[g.length - 1], sub: page._join([g.length > 1 ? qsTr("and %1").arg(g.slice(0, g.length - 1).join(", ")) : "", Sys.gpuTempC > 0 ? Sys.gpuTempC + " °C" : ""]), frac: -1 };
        }
        if (page.known("memory"))
            o.mem = { value: page.fact("memory"), sub: qsTr("%1% in use").arg(Sys.memPercent), frac: Sys.memPercent / 100 };
        var used = AboutModel.percentUsed(page.facts.storage_total, page.facts.storage_used);
        if (used >= 0)
            o.disk = { value: qsTr("%1% used").arg(used), sub: qsTr("%1 free").arg(AboutModel.bytes(page.facts.storage_free)), frac: used / 100, link: "storage" };
        o.net = { value: Sys.netIface === "" ? qsTr("Not connected") : Sys.netKind === "wifi" ? qsTr("Wi-Fi") : qsTr("Ethernet"),
                  sub: Sys.netIface === "" ? "" : page._join([Sys.netKind === "wifi" ? qsTr("signal %1").arg(Sys.netLinkText) : Sys.netLinkText, Sys.netIface]), frac: -1, link: "network" };
        if (Sys.hasBattery)
            o.battery = { value: Sys.batteryPercent + "%", sub: String(Sys.batteryStatusWord || ""), frac: Sys.batteryPercent / 100, link: "power" };
        return o;
    }
    SetCard {
        visible: Theme.mxBleed && page.collected
        heading: qsTr("Inside"); bare: true
        SetMachinePortrait {
            tower: page.isTower
            parts: page.portraitParts
            onOpened: function (link) { Bus.openSettings(link); }
        }
    }

    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: qsTr("Nyxus Suxyn is the name of this edition. The details below describe this computer.")

        SetRow {
            visible: !Theme.mxBleed
            disc: "computer-laptop"
            implicitHeight: Theme.gramRowHero
            title: page.known("edition") ? page.fact("edition") : qsTr("Nyxus Suxyn")
            sub: [page.known("vendor") ? page.fact("vendor") : "", page.known("model") ? page.fact("model") : ""]
                     .filter(function (s) { return s !== ""; }).join(" ")
            valueText: page.known("host") ? page.fact("host") : ""
        }

        SetRow {
            visible: page.known("cpu")
            icon: "chip"
            title: qsTr("Processor")
            sub: page.fact("cpu")
            valueText: page.known("cores") ? page.fact("cores") : ""
        }

        SetRow {
            visible: page.known("memory")
            icon: "chip"
            title: qsTr("Memory")
            sub: page.known("memfree") ? page.fact("memfree") : ""
            valueText: page.fact("memory")
        }

        SetRow {
            visible: AboutModel.storageLine(page.facts) !== ""
            icon: "disk"
            title: qsTr("Storage")
            sub: AboutModel.storageLine(page.facts)
            valueText: AboutModel.percentUsed(page.facts.storage_total, page.facts.storage_used) >= 0
                       ? qsTr("%1% used").arg(AboutModel.percentUsed(page.facts.storage_total, page.facts.storage_used)) : ""
            navigates: true
            onActivated: Bus.openSettings("storage")
        }

        // tour-1202: the first-run welcome and the guided tour, re-openable any time
        SetRow {
            icon: "help"
            title: qsTr("Welcome and tour")
            sub: Theme.mxBleed ? qsTr("Meet the desktop again, step by step") : qsTr("Run the first-run welcome again, or take the guided tour of the desktop")
            Row {
                spacing: Theme.s3
                SetButton { text: qsTr("Welcome"); small: true; onClicked: Bus.openWelcome() }
                SetButton { text: qsTr("Take the tour"); small: true; onClicked: Bus.openTour() }
            }
        }

        // about-more-1212: the screen this is shown on: its pixels, its size on the desk, how often it redraws
        SetRow {
            visible: page.screenLine !== ""
            icon: "display"
            title: qsTr("Display")
            sub: page.screenSub
            valueText: page.screenLine
            navigates: true
            onActivated: Bus.openSettings("display")
        }

        // one adapter per sentence: the caption shows the first, the hover text and Copy all of them
        SetRow {
            visible: page.known("gpu")
            icon: "display"
            title: qsTr("Graphics")
            // `paste -sd' · '` used to join two adapters with a bare space (paste takes each
            // character of the list in turn), so they ran together; they are ";"-separated now
            sub: page.fact("gpu").split(";").map(function (g) { return g.trim(); }).join(". ")
        }

        SetRow {
            icon: "chip"
            title: qsTr("Firmware")
            sub: AboutModel.firmwareLine(page.facts) !== "" ? AboutModel.firmwareLine(page.facts) : qsTr("How this computer starts")
            valueText: page.known("firmware") ? page.fact("firmware") : ""
        }

        SetRow {
            icon: "info"
            title: qsTr("Serial number")
            sub: AboutModel.realSerial(page.facts.product_serial) !== ""
                 ? qsTr("From the firmware of this computer")
                 : qsTr("This computer keeps it private: reading it needs administrator rights, so it is not asked for")
            valueText: AboutModel.realSerial(page.facts.product_serial)
        }

        SetRow {
            visible: AboutModel.installDate(page.facts.installed) !== ""
            icon: "clock"
            title: qsTr("Installed")
            sub: qsTr("When this system was set up")
            valueText: AboutModel.installDate(page.facts.installed)
        }

        SetRow {
            icon: "term"
            title: qsTr("Kernel")
            sub: page.known("arch") ? page.fact("arch") : ""
            valueText: page.known("kernel") ? page.fact("kernel") : ""
        }

        SetRow {
            icon: "code"
            title: qsTr("Build")
            sub: page.stampedAt === "" ? qsTr("Reading…") : qsTr("as of %1").arg(page.stampedAt)
            valueText: page.known("buildid") ? page.fact("buildid") : ""
        }

        SetRow {
            icon: "clock"
            title: qsTr("Up for")
            sub: qsTr("Since the last start")
            valueText: page.known("uptime") ? page.fact("uptime") : ""
        }
    }

    SetCard {
        heading: qsTr("The desktop")
        tone: page.tone

        // ONE look (decision #19): Glacier and copper. Still reads Theme.lookMagma so a machine
        // carrying an older look is described truthfully, but only Glacier is offered.
        SetRow {
            icon: "brush"
            title: qsTr("Look")
            sub: Theme.lookMagma ? qsTr("An older look is on · open Appearance to return to Glacier")
                                 : qsTr("Glacier · the one look")
            valueText: Theme.lookMagma ? qsTr("Older look") : qsTr("Glacier")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }

        SetRow {
            icon: "win"
            title: qsTr("Session")
            sub: page.known("session") || page.known("desktop")
                 ? qsTr("The kind of session you signed in to")
                 : qsTr("This session did not report its kind")
            valueText: [page.known("session") ? page.fact("session").charAt(0).toUpperCase() + page.fact("session").substring(1) : "",
                        page.known("desktop") ? page.fact("desktop") : ""]
                       .filter(function (s) { return s !== ""; }).join(" · ")
        }

        SetRow {
            icon: "grid"
            title: qsTr("Compositor")
            sub: page.known("compositor") ? qsTr("Hyprland · windows, workspaces and input")
                                          : qsTr("Hyprland · its version was not reported")
            valueText: page.known("compositor") ? page.fact("compositor") : ""
        }

        SetRow {
            icon: "term"
            title: qsTr("Shell")
            sub: qsTr("Quickshell · the taskbar, Start, panels and this window")
                 + (page.shellRevision !== "" ? " · " + qsTr("revision %1").arg(page.shellRevision) : "")
            valueText: page.shellVersion
        }

        SetRow {
            visible: page.known("wayland")
            icon: "display"
            title: qsTr("Wayland display")
            sub: qsTr("The display this session draws on")
            valueText: page.fact("wayland")
        }
    }

    // ══ LICENCES (Q-038) ═══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Open source")
        tone: page.tone
        note: qsTr("This desktop stands on free software. These are the main parts and the licences they come under. The full texts of every package are on this computer.")

        Repeater {
            model: AboutModel.components()
            delegate: SetRow {
                id: lc
                required property var modelData
                icon: "code"
                title: lc.modelData.name
                sub: lc.modelData.what
                valueText: lc.modelData.licence
            }
        }

        SetRow {
            icon: "folder"
            title: qsTr("Licence texts")
            sub: qsTr("Every installed package's licence, as plain files")
            navigates: true
            onActivated: Quickshell.execDetached(["xdg-open", "/usr/share/licenses"])
        }
    }

    // ══ THE MANIFESTO ═════════════════════════════════════════════════
    // the owner's words, the same ones the first-run Welcome opens with (Bus.manifestoParas).
    FontLoader { id: michroma; source: Qt.resolvedUrl("fonts/Michroma-Regular.ttf") }
    readonly property string wordmarkFont: michroma.status === FontLoader.Ready ? michroma.name : Theme.fUiTitle
    SetCard {
        heading: qsTr("Manifesto")
        tone: page.tone
        bare: true
        ColumnLayout {
            width: parent ? parent.width : 560
            spacing: Theme.s6
            Text {
                Layout.fillWidth: true; Layout.topMargin: Theme.s4; renderType: Theme.textCrisp
                text: "WELCOME TO"
                color: Theme.mxBleed ? Theme.mbT2 : Theme.weave
                font.family: page.wordmarkFont; font.pixelSize: Theme.tLabel; font.letterSpacing: 5
            }
            Text {
                Layout.fillWidth: true; Layout.topMargin: -Theme.s4; renderType: Theme.textCrisp
                text: "NYXUS."
                color: Theme.swText
                font.family: page.wordmarkFont; font.pixelSize: Math.round(Theme.tDisplay * 1.5); font.letterSpacing: 7
            }
            Rectangle { Layout.preferredWidth: 56; Layout.preferredHeight: 1; color: Theme.mxBleed ? Theme.mbA(0.3) : Theme.soften(Theme.weave, 0.8) }
            Repeater {
                model: Bus.manifestoParas
                Text {
                    required property string modelData
                    Layout.fillWidth: true; Layout.maximumWidth: 600
                    wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.6
                    text: modelData
                    color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody + 2
                }
            }
            Text {
                Layout.fillWidth: true; Layout.maximumWidth: 600; Layout.topMargin: Theme.s3
                wrapMode: Text.WordWrap; renderType: Theme.textCrisp; lineHeight: 1.6
                text: Bus.manifestoSign.toUpperCase()
                color: Theme.mxBleed ? Theme.mbT2 : Theme.accInk
                font.family: page.wordmarkFont; font.pixelSize: Theme.tCaption + 1; font.letterSpacing: 2.6
            }
        }
    }

    // Redesign build phase: the header's "?" is not in the approved header; help opens from here
    // (and from F1 anywhere in Settings).
    SetCard {
        heading: qsTr("Help")
        tone: page.tone
        SetRow {
            icon: "help"
            title: qsTr("How Settings is laid out")
            sub: qsTr("Where each thing lives, and the keys that get you there")
            valueText: "F1"
            navigates: true
            onActivated: Bus.openHelpAt("settings-map")
        }
    }

    SetCard {
        heading: qsTr("Report")
        tone: page.tone
        note: qsTr("The report is copied to the clipboard, like every other copy button here.")

        SetRow {
            icon: "clip"
            title: qsTr("Copy system report")
            sub: page.copyNote !== "" ? page.copyNote
                 : (!page.collected || page.facts["hasWlcopy"] === "yes"
                    ? qsTr("Everything on this page, as plain text, for a support message")
                    : qsTr("Copying needs the wl-clipboard package, which is not installed"))

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.collected && page.facts["hasWlcopy"] === "yes"
                    text: qsTr("Copy")
                    icon: "clip"
                    tone: page.tone
                    busy: copyProc.running
                    onClicked: {
                        copyProc.command = ["wl-copy", "--", page.reportText()];
                        copyProc.running = true;
                    }
                }
            }
        }

        // TRK-1233: the door to the doctor. About is a report; Health is the
        // check. Same deep-link every other cross-page row uses.
        SetRow {
            icon: "heart"
            title: qsTr("Check this system")
            sub: qsTr("Checks sound, network, disk, sign-in and background services")
            navigates: true
            onActivated: Bus.openSettings("health")
        }

        SetRow {
            icon: "refresh"
            title: qsTr("Read the system again")
            sub: page.stampedAt === ""
                 ? qsTr("Reading…")
                 : qsTr("Last read at %1").arg(page.stampedAt)

            SetButton {
                text: qsTr("Refresh")
                icon: "refresh"
                tone: page.tone
                busy: collector.running
                onClicked: collector.running = true
            }
        }
    }

    // ══ RENAME (TRK-4300) ══════════════════════════════════════════════
    // The name is typed in its row; the Apply row appears only once there is a valid new name to apply
    // (Apply used to sit greyed beside the field, with no reason).
    SetCard {
        heading: qsTr("Computer name")
        tone: page.tone
        visible: !page.collected || page.facts["hasHostnamectl"] === "yes"
        note: qsTr("How this computer is known on the network. The name changes only when you press Apply, and Settings shows the name the system reads back afterwards.")

        SetRow {
            disc: "computer-laptop"
            title: qsTr("Computer name")
            sub: page.renameNote !== "" ? page.renameNote
                 : (page.hostnameError(page.renameDraft) !== "" && page.renameDraft !== ""
                    ? page.hostnameError(page.renameDraft)
                    : qsTr("Letters, numbers and hyphens, up to 63 characters"))

            SetField {
                id: hostField
                Layout.fillWidth: false
                Layout.preferredWidth: 220
                maximumLength: 63
                text: page.renameDraft
                onEdited: function (t) { page.renameDraft = t; page.renameNote = ""; }
                onAccepted: if (applyName.visible) applyName.press()
            }
        }

        SetRow {
            visible: renameHost.running || (page.collected
                     && page.hostnameError(page.renameDraft) === ""
                     && page.renameDraft.trim().toLowerCase() !== page.currentName.toLowerCase())
            icon: "pen"
            title: qsTr("Rename to %1").arg(page.renameDraft.trim().toLowerCase())
            sub: qsTr("Asks for an administrator password · new shells and the sign-in screen use it")

            SetButton {
                id: applyName
                text: qsTr("Apply")
                tone: page.tone
                busy: renameHost.running
                busyText: qsTr("Waiting…")
                onClicked: {
                    var err = page.hostnameError(page.renameDraft);
                    if (err !== "") {
                        page.renameNote = err;
                        return;
                    }
                    page.renameWanted = page.renameDraft.trim().toLowerCase();
                    page.renameNote = qsTr("Asking for administrator permission…");
                    renameHost.running = true;
                }
            }
        }
    }

    // ══ DIAGNOSTICS (TRK-4300) ═════════════════════════════════════════
    SetCard {
        heading: qsTr("Diagnostics")
        tone: page.tone
        visible: !page.collected || page.facts["hasJournal"] === "yes"
        note: qsTr("A plain-text file for a support request: system, hardware, failed services and this start-up's errors. It is written on this computer and never uploaded. Health has the fuller bundle, with a preview.")

        SetRow {
            icon: "dl"
            title: qsTr("Export diagnostics")
            sub: page.exportNote !== "" ? page.exportNote
                 : qsTr("Saves a text file to Desktop and opens its folder · nothing is uploaded")

            SetButton {
                text: qsTr("Export")
                icon: "dl"
                tone: page.tone
                busy: exportProc.running
                busyText: qsTr("Writing…")
                onClicked: {
                    page.exportNote = "";
                    exportProc.running = true;
                }
            }
        }

        SetRow {
            visible: page.exportPath !== ""
            icon: "folder"
            title: qsTr("Saved")
            sub: page.exportPath

            SetButton {
                text: qsTr("Show")
                icon: "folder"
                tone: page.tone
                onClicked: page.revealExport()
            }
        }
    }

    // m-5: the switch behind the hidden Developer test benches (default off).
    SetCard {
        heading: qsTr("Developer options")
        tone: page.tone

        SetRow {
            icon: "code"
            title: qsTr("Show developer test pages")
            sub: SettingsStore.boolValue("developer_mode", false)
                 ? qsTr("On · the Developer section lists the layer lab and the fallback page")
                 : qsTr("Off · Developer keeps only Services and Logs")

            SetSwitch {
                tone: page.tone
                checked: SettingsStore.boolValue("developer_mode", false)
                onToggled: function (v) { SettingsStore.setValue("developer_mode", v); }
            }
        }
    }
}
