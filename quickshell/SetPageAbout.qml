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
// that a panel gathers on open, in one shot, and never on a short timer. What
// moves by itself is kept apart from it (T-0252): the time up counts on from
// the moment the kernel gave (no process is started for it), and the loads,
// the heat and the network come from the shell's own meter while this page
// is on screen. A read that fails says so; what stands from before keeps its
// time stamp.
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
    ownStage: true

    // ══ THE IDENTITY STAGE (T-0109): what the page opens on ══════════════════════════════════
    // The system's own name in its wordmark face beside a crest on the look's velvet plum, the release and architecture
    // under it, and the facts that say WHICH system this is (build, kernel, shell, firmware, time up) as small plates.
    // The hero under it is the machine; this is the system that runs on it. Every word is one the collector read (the
    // same `facts` map the rows and the copied report use): nothing is written in by hand, a fact that has not been read
    // is an em dash, and the computer's network name is not repeated here. A plate copies its own value through the
    // page's one copy process, only where the clipboard tool was found.
    readonly property string stageEdition: page.known("edition") ? page.fact("edition") : qsTr("Nyxus Suxyn")
    readonly property string stageRelease: page._join([page.known("osversion") ? page.fact("osversion") : "",
                                                       page.known("arch") ? page.fact("arch") : ""])
    function stageFact(k) { return page.known(k) ? page.fact(k) : page.unknownText; }
    readonly property bool stageCanCopy: page.collected && page.facts["hasWlcopy"] === "yes"
    function stageCopy(v) {
        if (!page.stageCanCopy || copyProc.running || String(v) === page.unknownText)
            return;
        copyProc.command = ["wl-copy", "--", String(v)];
        copyProc.running = true;
    }
    // one fact as a small plate: its name in small capitals, its value under it. It lights under the pointer and the
    // keyboard focus and gives under the press only when a tap can do something (copy).
    component IdentityFact: Item {
        id: fc
        property string label: ""
        property string value: ""
        property bool canCopy: false
        property real widest: 360                    // a long value (a build stamp) is cut with an ellipsis past this
        signal copyWanted()
        readonly property bool lit: fc.canCopy && (fcHov.hovered || fc.activeFocus)
        implicitWidth: Math.min(fc.widest, Math.max(fcLabel.implicitWidth, fcValue.implicitWidth) + 2 * Theme.s5)
        implicitHeight: fcLabel.implicitHeight + fcValue.implicitHeight + Theme.s1 + 2 * Theme.s3
        activeFocusOnTab: fc.canCopy
        scale: fc.canCopy && fcTap.pressed ? 0.985 : 1
        Accessible.role: fc.canCopy ? Accessible.Button : Accessible.StaticText
        Accessible.name: fc.label + " " + fc.value
        Accessible.focusable: fc.canCopy
        Accessible.onPressAction: if (fc.canCopy) fc.copyWanted()
        Keys.onPressed: function (ev) {
            if (fc.canCopy && (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { fc.copyWanted(); ev.accepted = true; }
        }
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.swText, fcTap.pressed && fc.canCopy ? 0.12 : fc.lit ? 0.08 : 0.03)
            border.width: 1
            border.color: Theme.soften(Theme.swaPlumLit, fc.lit ? 0.62 : 0.24)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
        }
        Text {
            id: fcLabel
            x: Theme.s5
            y: Theme.s3
            width: fc.width - 2 * Theme.s5
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: fc.label
            color: Theme.swHint
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Theme.wStrong
            font.letterSpacing: Theme.trackMicro
            font.capitalization: Font.AllUppercase
            elide: Text.ElideRight
        }
        Text {
            id: fcValue
            x: Theme.s5
            anchors.top: fcLabel.bottom
            anchors.topMargin: Theme.s1
            width: fc.width - 2 * Theme.s5
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: fc.value
            color: Theme.swText
            font.family: Theme.fUi
            font.pixelSize: Theme.tBody
            font.weight: Theme.wStrong
            font.features: ({ "tnum": 1 })
            elide: Text.ElideRight
        }
        HoverHandler { id: fcHov; cursorShape: fc.canCopy ? Qt.PointingHandCursor : Qt.ArrowCursor }
        TapHandler { id: fcTap; enabled: fc.canCopy; onTapped: fc.copyWanted() }
        FocusRing { anchors.fill: parent; active: fc.activeFocus; radius: Theme.r1 }
    }
    Item {
        id: identityStage
        Layout.fillWidth: true
        // T-0229: on the black glass the stage wears the Board's frame, like the hero's ledger under it and every section
        // of the page (T-0218 framed the ledger and left the stage bare); the brow keeps the crest clear of the line
        readonly property int brow: Theme.mxBleed ? Theme.s5 : 0
        implicitHeight: idCol.implicitHeight + 2 * Theme.s6 + identityStage.brow
        Accessible.role: Accessible.Grouping
        Accessible.name: page.stageEdition
        HoverHandler { id: identityHov }
        BoardFrame { anchors.fill: parent; capH: 20; title: qsTranslate("SetHero", "Overview"); lit: identityHov.hovered }

        // the plum hairline over the stage: it fades out before the corners, and is quiet until the system has answered
        // (the old look's line; on the black glass the frame's line stands in its place)
        Rectangle {
            id: identityHair
            visible: !Theme.mxBleed
            x: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: 1
            opacity: page.collected ? 1 : 0.5
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(Theme.swaPlumLit, 0) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.swaPlumLit, 0.78) }
                GradientStop { position: 1.0; color: Theme.soften(Theme.swaPlumLit, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        ColumnLayout {
            id: idCol
            x: Theme.s5
            y: Theme.s6 + identityStage.brow
            width: parent.width - 2 * Theme.s5
            spacing: Theme.s6

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s6

                // the crest: the system's initial on a pool of velvet plum; it beats once each time the system is read
                Item {
                    id: identityCrest
                    Layout.preferredWidth: Theme.s12 + Theme.s6
                    Layout.preferredHeight: Theme.s12 + Theme.s6
                    Layout.alignment: Qt.AlignVCenter
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.soften(Theme.calTodayPool, page.collected ? 0.86 : 0.5)
                        border.width: 1
                        border.color: Theme.soften(Theme.swaPlumLit, page.collected ? 0.62 : 0.3)
                        Behavior on color { ColorAnimation { duration: Theme.durSettle } }
                    }
                    Text {
                        anchors.centerIn: parent
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.stageEdition.charAt(0).toUpperCase()
                        color: Theme.swText
                        font.family: page.wordmarkFont
                        font.pixelSize: Theme.tDisplay
                    }
                    SequentialAnimation {
                        id: crestBeat
                        NumberAnimation { target: identityCrest; property: "scale"; to: 1.06; duration: Theme.durHover; easing.type: Easing.OutQuad }
                        NumberAnimation { target: identityCrest; property: "scale"; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                    }
                    Connections {
                        target: page
                        function onStampedAtChanged() { if (page.stampedAt !== "" && !Theme.stillMotion) crestBeat.restart(); }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s2
                    Text {
                        id: identityName
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.stageEdition.toUpperCase()
                        color: Theme.swText
                        font.family: page.wordmarkFont
                        font.pixelSize: Theme.tTitle
                        font.letterSpacing: 4
                        elide: Text.ElideRight
                        Accessible.role: Accessible.Heading
                        Accessible.name: page.stageEdition
                    }
                    Text {
                        Layout.fillWidth: true
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.stageRelease !== "" ? page.stageRelease : page.unknownText
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                    }
                    // when it was read (or that it is being read), and what the last copy did
                    Row {
                        spacing: Theme.s3
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: Theme.soften(Theme.swOk, page.collected && !page.readBad ? 1 : 0)
                            border.width: page.collected && !page.readBad ? 0 : 1
                            border.color: Theme.swHint
                        }
                        Text {
                            id: identityStamp
                            width: Math.min(implicitWidth, idCol.width - identityCrest.width - Theme.s6 - Theme.s5)
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: page.copyNote !== "" ? page.copyNote
                                : page.readBad ? (page.collected ? qsTr("could not be read again · as of %1").arg(page.stampedAt) : qsTr("This system could not be read"))
                                : page.stampedAt === "" ? qsTr("Reading…") : qsTr("as of %1").arg(page.stampedAt)
                            color: Theme.swHint
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // which system this is, fact by fact
            Flow {
                id: identityFacts
                Layout.fillWidth: true
                spacing: Theme.s4
                IdentityFact {
                    id: factBuild
                    label: qsTr("Build"); value: page.stageFact("buildid")
                    canCopy: page.stageCanCopy && factBuild.value !== page.unknownText
                    onCopyWanted: page.stageCopy(factBuild.value)
                }
                IdentityFact {
                    id: factKernel
                    label: qsTr("Kernel"); value: page.stageFact("kernel")
                    canCopy: page.stageCanCopy && factKernel.value !== page.unknownText
                    onCopyWanted: page.stageCopy(factKernel.value)
                }
                IdentityFact {
                    id: factShell
                    label: qsTr("Shell"); value: page.shellVersion !== "" ? page.shellVersion : page.unknownText
                    canCopy: page.stageCanCopy && factShell.value !== page.unknownText
                    onCopyWanted: page.stageCopy(factShell.value)
                }
                IdentityFact {
                    id: factFirmware
                    label: qsTr("Firmware"); value: page.stageFact("firmware")
                    canCopy: page.stageCanCopy && factFirmware.value !== page.unknownText
                    onCopyWanted: page.stageCopy(factFirmware.value)
                }
                IdentityFact {
                    id: factUptime
                    label: qsTr("Up for"); value: page.upText !== "" ? page.upText : page.unknownText
                    canCopy: page.stageCanCopy && factUptime.value !== page.unknownText
                    onCopyWanted: page.stageCopy(factUptime.value)
                }
            }
        }
    }

    // ── the report ──────────────────────────────────────────────────────
    // One flat map, filled by the collector below. Every row binds to a key
    // and shows `unknownText` until the collector answers — never an empty
    // string, because a blank value on the right of a row reads as a failure
    // rather than as "still reading".
    property var facts: ({})
    property bool collected: false             // a read came back; what it said stands, with its time
    property bool readBad: false               // the last read gave nothing at all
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
              emit uptime_s "$(cut -d. -f1 /proc/uptime)"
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

        stdout: StdioCollector { id: collectorOut }
        onExited: {
            {
                var next = AboutModel.parse(collectorOut.text);
                // the kernel names itself on every machine: an answer without it is no answer
                page.readBad = !next["kernel"];
                if (page.readBad) {
                    if (page.renameVerify) {
                        page.renameVerify = false;
                        page.renameNote = qsTr("The system accepted the change, but the name could not be read back.");
                    }
                    return;
                }
                page.bootMs = next["uptime_s"] ? Date.now() - Number(next["uptime_s"]) * 1000 : 0;
                page.nowMs = Date.now();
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
    function readAll() { collector.running = true; scrProbe.running = true; partsProc.running = true; }
    onReshown: page.readAll()
    Component.onCompleted: page.readAll()

    // ── what moves by itself (T-0252) ───────────────────────────────────
    // The time up is counted on from the kernel's own figure. The loads come from the shell's meter, which reads only
    // while somebody asks: this page asks for the quiet 5 s reading while it is on screen, and shows a number once one
    // came in since then (before, it printed "0% busy" and "Not connected" on a meter nobody had started).
    readonly property bool onScreen: page.visible && page.Window.window !== null && page.Window.window.visible
    property real bootMs: 0
    property real nowMs: 0
    Timer { interval: 15000; repeat: true; running: page.onScreen && page.bootMs > 0; onTriggered: page.nowMs = Date.now() }
    readonly property string upText: {
        if (!(page.bootMs > 0)) return "";
        var m = Math.max(0, Math.floor((page.nowMs - page.bootMs) / 60000)), d = Math.floor(m / 1440), h = Math.floor(m % 1440 / 60);
        return d > 0 ? qsTr("%1d %2h %3m").arg(d).arg(h).arg(m % 60) : h > 0 ? qsTr("%1h %2m").arg(h).arg(m % 60) : qsTr("%1m").arg(m);
    }
    property int samples: 0                 // since the page came on screen
    readonly property bool metered: page.samples > 0
    property bool meterLate: false
    Timer { interval: 16000; running: page.onScreen && !page.metered; onTriggered: page.meterLate = true }
    // a load is the difference of two samples: the very first one of all says 0 %, which is not true
    readonly property bool loadKnown: page.metered && (page.samples > 1 || (Sys.histCpu || []).length > 1)
    onOnScreenChanged: { page.samples = 0; page.meterLate = false; page.nowMs = Date.now(); Sys.ambientVitals = page.onScreen; }
    Component.onDestruction: if (page.onScreen) Sys.ambientVitals = false
    Connections { target: Sys; enabled: page.onScreen; function onHistCpuChanged() { page.samples++; page.meterLate = false; } }
    // the page before this one may have asked for it too, and lets go only once this one is up: then it is asked for again
    Connections { target: Sys; enabled: page.onScreen; function onAmbientVitalsChanged() { if (!Sys.ambientVitals) Sys.ambientVitals = true; } }

    // ── the parts and since when (T-0252) ───────────────────────────────
    // The package manager writes down every change with its time. The last change of each main part says which version is
    // on this computer, since when, and which one it took over from.   "" not read | "ok" | "bad"
    property string partsState: ""
    property var parts: []
    property int packages: 0
    Process {
        id: partsProc
        command: ["sh", "-c", `
            awk '$2 == "[ALPM]" && $4 ~ /^(linux|linux-lts|linux-zen|linux-hardened|hyprland|quickshell|qt6-base|mesa|nvidia-utils|pipewire|systemd)$/ {
                   if ($3 == "removed") delete last[$4]
                   else if ($3 == "upgraded" || $3 == "installed" || $3 == "downgraded") last[$4] = $1 "\t" $4 "\t" $5 "\t" $7
                 }
                 END { for (p in last) print last[p] }' /var/log/pacman.log || exit 1
            printf 'packages\t%s\n' "$(ls /var/lib/pacman/local | grep -c -e '-[0-9]')"`]
        stdout: StdioCollector { id: partsOut }
        onExited: function (code) {
            var got = ({}), n = 0;
            String(partsOut.text || "").split("\n").forEach(function (line) {
                var f = line.split("\t");
                if (f[0] === "packages") { n = parseInt(f[1], 10) || 0; return; }
                var t = Date.parse(f[0].replace(/^\[/, "").replace(/([+-]\d\d)(\d\d)\]$/, "$1:$2"));
                if (f.length < 3 || isNaN(t)) return;
                var a = f[2].replace(/[()]/g, ""), b = String(f[3] || "").replace(/[()]/g, "");
                got[f[1]] = { at: t, now: b !== "" ? b : a, was: b !== "" ? a : "" };
            });
            var some = Object.keys(got).length > 0;
            page.partsState = code === 0 && some ? "ok" : "bad";
            page.parts = page.partsState === "ok" ? page.partList(got) : [];
            page.packages = page.partsState === "ok" ? n : 0;
        }
    }
    function partList(got) {
        var k = page.fact("kernel"), kern = /-lts/.test(k) ? "linux-lts" : /-zen/.test(k) ? "linux-zen" : /-hardened/.test(k) ? "linux-hardened" : "linux";
        return [[kern, qsTr("Linux kernel"), "chip"], ["hyprland", qsTr("Hyprland, the windows"), "win"], ["quickshell", qsTr("Quickshell, the shell"), "grid"],
                ["qt6-base", qsTr("Qt, what everything is drawn with"), "brush"], ["mesa", qsTr("Mesa, the graphics drivers"), "display"], ["nvidia-utils", qsTr("NVIDIA driver"), "display"],
                ["pipewire", qsTr("PipeWire, the sound"), "sound-high"], ["systemd", qsTr("systemd, the start and the services"), "gear"]]
            .filter(function (p) { return got[p[0]] !== undefined; })
            .map(function (p) { var g = got[p[0]]; return { title: p[1], icon: p[2], now: page.plainVersion(g.now), was: page.plainVersion(g.was), at: g.at }; });
    }
    // "1:26.3.3-1" → "26.3.3": the epoch and the packaging number say nothing about the part itself
    function plainVersion(v) { return String(v || "").replace(/^\d+:/, "").replace(/-[\d.]+$/, ""); }
    function sinceOf(t) { var d = new Date(t); return Qt.formatDate(d, d.getFullYear() === new Date().getFullYear() ? "MMM d" : "MMM d, yyyy"); }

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
                        ["Firmware version", "bios_version"], ["Installed", "installed"]
        ];
        var out = "Nyxus Suxyn — system report\n";
        for (var i = 0; i < order.length; ++i)
            out += order[i][0] + ": " + page.fact(order[i][1]).split(";").join(" · ") + "\n";
        out += "Uptime: " + (page.upText !== "" ? page.upText : page.unknownText) + "\n";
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
            readonly property var pg: page
            artState: ({})
            art: pg.fact("chassis") === "desktop" || pg.fact("chassis") === "server" ? "tower" : "laptop"
            title: pg.known("model") ? pg.fact("model") : pg.known("host") ? pg.fact("host") : qsTr("This computer")
            status: pg.readBad ? qsTr("No answer") : pg.collected ? (pg.known("edition") ? pg.fact("edition") : qsTr("Nyxus Suxyn")) : qsTr("Reading")
            statusTone: pg.readBad ? "hot" : pg.collected ? "ok" : "dim"
            sub: pg.readBad && !pg.collected ? qsTr("This computer could not be read, so nothing about it is shown") : [pg.known("vendor") ? pg.fact("vendor") : "", pg.known("model") && pg.known("host") ? qsTr("on the network as %1").arg(pg.fact("host")) : "",
                  pg.upText !== "" ? qsTr("up for %1").arg(pg.upText) : ""].filter(function (x) { return x !== ""; }).join(" · ").replace(/^./, function (c) { return c.toUpperCase(); })
            readonly property int usedPct: AboutModel.percentUsed(pg.facts.storage_total, pg.facts.storage_used)
            reads: [
                { label: qsTr("Processor"), value: pg.known("cpu") ? pg.fact("cpu").replace(/\(R\)|\(TM\)| CPU.*$| w\/.*$| with .*$|\d+-Core.*$/g, "").trim() : "", words: true, note: pg.known("cores") ? pg.fact("cores") : "" },
                { label: qsTr("Busy now"), value: pg.loadKnown ? String(Sys.cpuPercent) : "", unit: pg.loadKnown ? "%" : "", spark: pg.loadKnown ? Sys.histCpu : [], sparkMax: 100, note: !pg.loadKnown ? (pg.meterLate ? qsTr("no answer") : qsTr("Reading…")) : Sys.cpuTempC > 0 ? qsTr("%1 °C").arg(Sys.cpuTempC) : "", go: function () { Bus.openSettings("health"); } },
                { label: qsTr("Memory"), usage: true, value: pg.known("memory") ? String(Math.round(parseFloat(pg.fact("memory")))) : "", unit: "GiB", frac: pg.metered && Sys.memPercent > 0 ? Sys.memPercent / 100 : -1, note: pg.metered && Sys.memPercent > 0 ? qsTr("%1% in use").arg(Sys.memPercent) : pg.known("memfree") ? pg.fact("memfree") : "" },
                { label: qsTr("Storage"), usage: true, value: usedPct >= 0 ? String(usedPct) : "", unit: "%", frac: usedPct >= 0 ? usedPct / 100 : -1, note: usedPct >= 0 ? qsTr("%1 free").arg(AboutModel.bytes(pg.facts.storage_free)) : "", go: function () { Bus.openSettings("storage"); } },
                { label: qsTr("Graphics"), value: pg.known("gpu") ? String(pg.fact("gpu").split(";").length) : "", unit: pg.known("gpu") && pg.fact("gpu").split(";").length === 1 ? qsTr("chip") : qsTr("chips"), note: pg.known("gpu") ? pg.fact("gpu").split(";").map(function (g) { var b = /\[([^\]]+)\]/g, m, l = ""; while ((m = b.exec(g)) !== null) if (!/^AMD\/ATI$/.test(m[1])) l = m[1]; return (l !== "" ? l : g.trim()).split(" / ")[0]; }).map(function (g, i, all) { return i === 0 ? g + (all.length > 1 ? " " + qsTr("and %1 more").arg(all.length - 1) : "") : ""; }).join("") : "" } ]
            note: pg.copyNote
            SetButton { visible: pg.readBad; text: qsTr("Try again"); icon: "refresh"; busy: collector.running; onClicked: pg.readAll() }
            SetButton { visible: pg.facts["hasWlcopy"] === "yes"; text: qsTr("Copy the details"); icon: "note"; onClicked: { copyProc.command = ["wl-copy", "--", pg.reportText()]; copyProc.running = true; } }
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
                      sub: page._join([page.known("cores") ? page.fact("cores") : "", page.loadKnown ? qsTr("%1% busy").arg(Sys.cpuPercent) : "", page.metered && Sys.cpuTempC > 0 ? Sys.cpuTempC + " °C" : ""]),
                      frac: page.loadKnown ? Sys.cpuPercent / 100 : -1 };
        if (page.known("gpu")) {
            var g = page.fact("gpu").split(";").map(function (x) { return page._chip(x); }).filter(function (x) { return x !== ""; });
            if (g.length > 0)
                o.gpu = { value: g[g.length - 1], sub: page._join([g.length > 1 ? qsTr("and %1").arg(g.slice(0, g.length - 1).join(", ")) : "", page.metered && Sys.gpuTempC > 0 ? Sys.gpuTempC + " °C" : ""]), frac: -1 };
        }
        if (page.known("memory"))
            o.mem = { value: page.fact("memory"), sub: page.metered ? qsTr("%1% in use").arg(Sys.memPercent) : "", frac: page.metered ? Sys.memPercent / 100 : -1 };
        var used = AboutModel.percentUsed(page.facts.storage_total, page.facts.storage_used);
        if (used >= 0)
            o.disk = { value: qsTr("%1% used").arg(used), sub: qsTr("%1 free").arg(AboutModel.bytes(page.facts.storage_free)), frac: used / 100, link: "storage" };
        if (page.metered)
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

        // nothing was read yet, or the read gave nothing: one row says so instead of a list of blanks
        SetRow {
            visible: !page.collected
            icon: page.readBad ? "warn" : "info"
            title: page.readBad ? qsTr("This computer could not be read") : qsTr("Reading this computer…")
            sub: page.readBad ? qsTr("What it is made of and what runs on it is not known just now") : ""
            Loader {
                active: page.readBad; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; tone: page.tone; busy: collector.running; onClicked: page.readAll() }
            }
        }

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
            visible: page.collected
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
            visible: page.collected
        }

        SetRow {
            visible: AboutModel.installDate(page.facts.installed) !== ""
            icon: "clock"
            title: qsTr("Installed")
            sub: { var t = Date.parse(String(page.facts.installed || "").slice(0, 10)), n = isNaN(t) || page.nowMs <= 0 ? 0 : Math.floor((page.nowMs - t) / 86400000);
                   return n > 1 ? qsTr("When this system was set up · %1 days ago").arg(n) : qsTr("When this system was set up"); }
            valueText: AboutModel.installDate(page.facts.installed)
        }

        SetRow {
            visible: page.collected
            icon: "term"
            title: qsTr("Kernel")
            sub: page.known("arch") ? page.fact("arch") : ""
            valueText: page.known("kernel") ? page.fact("kernel") : ""
        }

        SetRow {
            visible: page.collected
            icon: "code"
            title: qsTr("Build")
            sub: page.stampedAt === "" ? qsTr("Reading…") : qsTr("as of %1").arg(page.stampedAt)
            valueText: page.known("buildid") ? page.fact("buildid") : ""
        }

        SetRow {
            visible: page.collected
            icon: "clock"
            title: qsTr("Up for")
            sub: qsTr("Since the last start")
            valueText: page.upText
        }
    }

    // ══ THE PARTS AND SINCE WHEN (T-0252): every main part with the version that is on this computer now, the day it came
    // and the one it took over from, out of the package manager's own record.
    SetCard {
        heading: qsTr("Versions")
        tone: page.tone
        summary: page.partsState === "bad" ? qsTr("Not known") : page.partsState === "ok" && page.packages > 0 ? qsTr("%1 packages").arg(Number(page.packages).toLocaleString(Qt.locale(), "f", 0)) : ""
        summaryTone: "dim"
        note: qsTr("From the package manager's own record on this computer. A new kernel or shell runs from the next start on.")
        SetRow {
            visible: page.partsState !== "ok"
            icon: page.partsState === "bad" ? "warn" : "box"
            title: page.partsState === "bad" ? qsTr("The record of versions could not be read") : qsTr("Reading…")
            sub: page.partsState === "bad" ? qsTr("Which version came when is not known just now") : ""
            Loader {
                active: page.partsState === "bad"; visible: active
                sourceComponent: SetButton { text: qsTr("Try again"); icon: "refresh"; tone: page.tone; busy: partsProc.running; onClicked: partsProc.running = true }
            }
        }
        Repeater {
            model: page.parts
            delegate: SetRow {
                id: part
                required property var modelData
                icon: part.modelData.icon
                title: part.modelData.title
                sub: part.modelData.was !== "" && part.modelData.was !== part.modelData.now ? qsTr("Since %1 · before that %2").arg(page.sinceOf(part.modelData.at)).arg(part.modelData.was) : qsTr("Since %1").arg(page.sinceOf(part.modelData.at))
                valueText: part.modelData.now
            }
        }
        SetRow {
            icon: "refresh"
            title: qsTr("Updates")
            sub: qsTr("What is waiting, and what came with the last ones")
            navigates: true
            onActivated: Bus.openSettings("updates")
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
            sub: Theme.lookMagma ? qsTr("An older look is on · open Appearance to return to the standard one")
                                 : Theme.mxBleed ? qsTr("Black from the glass, with white as the light") : qsTr("Glacier")
            valueText: Theme.lookMagma ? qsTr("Older look") : Theme.mxBleed ? qsTr("Standard") : qsTr("Glacier")
            navigates: true
            onActivated: Bus.openSettings("appearance")
        }

        SetRow {
            visible: page.collected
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
            visible: page.collected
            icon: "grid"
            title: qsTr("Compositor")
            sub: page.known("compositor") ? qsTr("Hyprland · windows, workspaces and input")
                                          : qsTr("Hyprland · its version was not reported")
            valueText: page.known("compositor") ? page.fact("compositor") : ""
        }

        SetRow {
            visible: page.collected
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
                onClicked: page.readAll()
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
