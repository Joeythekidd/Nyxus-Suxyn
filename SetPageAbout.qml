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

SetPage {
    id: page

    // Handed in by the window's Loader. Declared here rather than in
    // `SetPage.qml` because it is the loader's contract with a PAGE, not part
    // of what a page scaffold is.
    property var entry: null

    title: qsTr("About this system")
    blurb: qsTr("Nyxus Suxyn — this machine, this installation, Horizon glass, ice accent.")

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
                          | sed 's/^[^ ]* //; s/^[^:]*: //' | paste -sd' · ' -)"
            fi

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
                var next = {};
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var line = lines[i];
                    if (line.length === 0)
                        continue;
                    var tab = line.indexOf("\t");
                    if (tab <= 0)
                        continue;
                    var v = line.substring(tab + 1).trim();
                    if (v !== "")
                        next[line.substring(0, tab)] = v;
                }
                page.facts = next;
                page.collected = true;
                if (page.renameVerify) {
                    page.renameVerify = false;
                    var now = String(next["statichost"] || next["host"] || "").toLowerCase();
                    page.renameNote = now === page.renameWanted
                        ? qsTr("Renamed to ") + now + qsTr(". New shells and the login screen will use it.")
                        : qsTr("hostnamectl reported success, but the system still reads ")
                          + (now || "—") + qsTr(". Nothing was assumed.");
                }
                if (page.renameDraft === "")
                    page.renameDraft = page.currentName;
                page.stampedAt = Qt.formatDateTime(new Date(), "HH:mm:ss");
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
    }

    Component.onCompleted: collector.running = true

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
            ["Uptime",      "uptime"]
        ];
        var out = "Nyxus Suxyn — system report\n";
        for (var i = 0; i < order.length; ++i)
            out += order[i][0] + ": " + page.fact(order[i][1]) + "\n";
        return out;
    }

    Process {
        id: copyProc
        running: false
        onExited: function (code) {
            page.copyNote = code === 0
                ? qsTr("Copied. Paste it wherever you need it.")
                : qsTr("Could not copy (wl-copy exit ") + code + ").";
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
                    page.renameNote = qsTr("The rename did not go through (exit ") + code + ")"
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
                page.exportNote = qsTr("Could not write the diagnostics file (exit ") + code + ").";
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

    SetInstGeneric {
        label: qsTr("This machine")
        status: page.collected ? qsTr("Online") : qsTr("Reading…")
        level: page.collected ? 0 : -1
        live: page.fact("edition") === page.unknownText ? qsTr("Nyxus Suxyn") : page.fact("edition")
        readouts: [
            { label: qsTr("Name"), value: page.fact("host") },
            { label: qsTr("Kernel"), value: page.fact("kernel") },
            { label: qsTr("Uptime"), value: page.fact("uptime") },
            { label: qsTr("Shell"), value: page.fact("shell").split(" (")[0] }
        ]
    }

    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: qsTr("Nyxus Suxyn. Horizon layout, Nyxus Glass, glacier/ice accent. ")
              + "Suxyn is the edition name on this stamp."

        SetRow {
            title: page.fact("edition") === page.unknownText
                   ? qsTr("Nyxus Suxyn") : page.fact("edition")
            sub: page.fact("vendor") === page.unknownText
                 ? page.fact("model")
                 : (page.fact("vendor") + " " + page.fact("model"))
            valueText: page.fact("host")
        }

        SetRow {
            title: qsTr("Hardware")
            sub: [
                     page.fact("cpu"),
                     page.fact("memory"),
                     page.fact("gpu"),
                     page.fact("firmware")
                 ].filter(function (s) {
                     return s && s !== page.unknownText;
                 }).join(" · ")
        }

        SetRow {
            glyph: "\uf013"
            title: qsTr("Kernel")
            sub: page.fact("arch")
            valueText: page.fact("kernel")
        }

        SetRow {
            glyph: "\uf02e"
            title: qsTr("Build")
            sub: page.stampedAt === "" ? "" : qsTr("as of ") + page.stampedAt
            valueText: page.fact("buildid")
        }

        SetRow {
            glyph: "\uf017"
            title: qsTr("Up for")
            valueText: page.fact("uptime")
        }
    }

    SetCard {
        heading: qsTr("The desktop")
        tone: page.tone

        SetRow {
            glyph: "\uf53f"
            title: qsTr("Look")
            sub: qsTr("Horizon layout, Nyxus Glass, glacier/ice chrome")
            valueText: qsTr("Nyxus Suxyn")
        }

        SetRow {
            glyph: "\uf108"
            title: qsTr("Session")
            valueText: page.fact("session") + " · " + page.fact("desktop")
        }

        SetRow {
            glyph: "\uf009"
            title: qsTr("Compositor")
            sub: qsTr("Hyprland — windows, workspaces, input and the border")
            valueText: page.fact("compositor")
        }

        SetRow {
            glyph: "\uf120"
            title: qsTr("Shell")
            sub: qsTr("Quickshell — the taskbar, Start menu, panels and this window")
            valueText: page.fact("shell")
        }

        SetRow {
            glyph: "\uf26c"
            title: qsTr("Wayland display")
            valueText: page.fact("wayland")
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
        note: qsTr("The copy goes to the Wayland clipboard through wl-copy, which is ")
              + "what every other copy button in this build uses."

        SetRow {
            glyph: "\uf0c5"
            title: qsTr("Copy system report")
            sub: page.copyNote !== "" ? page.copyNote
                 : qsTr("Everything on this page, as plain text, for a support message")
            available: !page.collected || page.facts["hasWlcopy"] === "yes"
            unavailableReason: qsTr("wl-copy (wl-clipboard) is not installed, so nothing can be put on the clipboard.")

            SetButton {
                text: qsTr("Copy")
                glyph: "\uf0c5"
                tone: page.tone
                busy: copyProc.running
                enabled: page.collected
                onClicked: {
                    copyProc.command = ["wl-copy", "--", page.reportText()];
                    copyProc.running = true;
                }
            }
        }

        // TRK-1233: the door to the doctor. About is a report; Health is the
        // check. Same deep-link every other cross-page row uses.
        SetRow {
            glyph: "\uf21e"
            title: qsTr("Check this system")
            sub: qsTr("nyxus doctor — portals, keyring, polkit, audio, network, disk, units — and the off switches")
            navigates: true
            onActivated: Bus.openSettings("health")
        }

        SetRow {
            glyph: "\uf021"
            title: qsTr("Read the system again")
            sub: page.stampedAt === ""
                 ? "Reading…"
                 : "Last read at " + page.stampedAt + ". Nothing here polls."

            SetButton {
                text: qsTr("Refresh")
                glyph: "\uf021"
                tone: page.tone
                busy: collector.running
                onClicked: collector.running = true
            }
        }
    }

    // ══ RENAME (TRK-4300) ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Computer name")
        tone: page.tone
        note: qsTr("How this computer is known on the network. The name changes only when you press Apply, and Settings shows the name the system reads back afterwards.")

        SetRow {
            glyph: "\uf109"
            title: qsTr("Rename this computer")
            sub: page.renameNote !== "" ? page.renameNote
                 : (page.hostnameError(page.renameDraft) !== "" && page.renameDraft !== ""
                    ? page.hostnameError(page.renameDraft)
                    : qsTr("Letters, numbers and hyphens, up to 63 characters"))
            available: !page.collected || page.facts["hasHostnamectl"] === "yes"
            unavailableReason: qsTr("hostnamectl is not available on this system, so the name cannot be changed here.")

            RowLayout {
                spacing: Theme.s3

                SetField {
                    id: hostField
                    Layout.fillWidth: false
                    Layout.preferredWidth: 200
                    maximumLength: 63
                    text: page.renameDraft
                    onEdited: function (t) { page.renameDraft = t; page.renameNote = ""; }
                    onAccepted: applyName.press()
                }

                SetButton {
                    id: applyName
                    text: qsTr("Apply")
                    primary: true
                    tone: page.tone
                    busy: renameHost.running
                    busyText: qsTr("Waiting…")
                    enabled: !renameHost.running && page.collected
                             && page.hostnameError(page.renameDraft) === ""
                             && page.renameDraft.trim().toLowerCase() !== page.currentName.toLowerCase()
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
    }

    // ══ DIAGNOSTICS (TRK-4300) ═════════════════════════════════════════
    SetCard {
        heading: qsTr("Diagnostics")
        tone: page.tone
        note: qsTr("A plain-text file for a support request: OS, kernel, hardware, failed services, this boot's errors and the compositor version. It is written on this computer and never uploaded. Health has the fuller, previewed bundle.")

        SetRow {
            glyph: "\uf56d"
            title: qsTr("Export diagnostics")
            sub: page.exportNote !== "" ? page.exportNote
                 : page.exportPath !== "" ? qsTr("Written: ") + page.exportPath
                 : qsTr("Saves a timestamped text file to Desktop (or your home folder), then opens its folder")
            available: !page.collected || page.facts["hasJournal"] === "yes"
            unavailableReason: qsTr("journalctl is not available, so this boot's errors cannot be collected.")

            RowLayout {
                spacing: Theme.s3

                SetButton {
                    visible: page.exportPath !== ""
                    text: qsTr("Show")
                    glyph: "\uf07c"
                    tone: page.tone
                    onClicked: page.revealExport()
                }

                SetButton {
                    text: qsTr("Export")
                    glyph: "\uf56d"
                    tone: page.tone
                    busy: exportProc.running
                    busyText: qsTr("Writing…")
                    onClicked: {
                        page.exportNote = "";
                        exportProc.running = true;
                    }
                }
            }
        }
    }
}
