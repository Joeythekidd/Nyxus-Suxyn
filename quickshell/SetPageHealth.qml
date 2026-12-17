pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Health (TRK-1233).
//
// `nyxus doctor` and `nyxus status` as a page. Two processes, each run ONCE
// when the page opens and again only when asked (About's rule: no timer, a
// panel gathers on open). Both emit JSON:
//
//   nyxus-doctor --json --fast    → { summary:{ok,warn,fail}, checks:[…] }
//   nyxus-status --json           → { units:[…], processes:[…] }
//
// `--fast` skips `pacman -Qu` so the page answers in about a second; the
// full check is one click away in a terminal (`nyxus doctor`).
//
// Levels paint with the build's own tokens and nothing else: Theme.okMi,
// Theme.warnMi, Theme.dangerMi — the three semantic rungs Theme declares for
// exactly this, and the one place `danger` is legal as a mark (errors).
// The chip is a hairline + text, never a filled badge (HORIZON §4.3: on is
// LIT, not filled).
//
// Switches: the nyxus-* user units can be turned off and on here — driven
// SetSwitch (`key: ""`), the system is the truth, not settings.json. The
// stack units (PipeWire, the portals, the polkit agent) are listed read-only;
// nyxus-status refuses them too, so the page cannot do what the CLI forbids.
//
// The diagnostic bundle is deliberately two-step in code even though it is one
// click to write: `nyxus-diagnostic-bundle --preview --json` first states the
// exact files and redactions, and the button only enables after that. The write
// command uses the same manifest, so the archive cannot quietly collect more
// than the preview showed.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page

    property var entry: null

    title: qsTr("Health")
    blurb: qsTr("Whether the desktop is working, and what to do when it is not.")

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

    // ── state ───────────────────────────────────────────────────────────
    property var checks: []
    property var summary: ({ ok: 0, warn: 0, fail: 0 })
    property bool doctorDone: false
    property string doctorError: ""
    property string doctorStamp: ""

    property var units: []
    property var processes: []
    property bool statusDone: false
    property string statusError: ""

    property string reportPath: ""
    property bool reportBusy: false
    property var diagnosticPreview: ({ includes: [], redactions: [], excludes: [] })
    property bool diagnosticPreviewDone: false
    property string diagnosticPreviewError: ""

    property var hardwareChecks: []
    property var hardwareSummary: ({ ok: 0, warn: 0, fail: 0 })
    property bool hardwareDone: false
    property string hardwareError: ""

    readonly property string unknownText: "—"

    function levelColor(level) {
        if (Theme.mxBleed) return level === "ok" ? Theme.mbT2 : Theme.mbW;     // 12-11 bleed: status is told by the chip's point and words, never a colour
        if (level === "ok")   return Theme.okMi;
        if (level === "warn") return Theme.warnMi;
        return Theme.dangerMi;
    }
    // A level is a status CHIP (ok / warn / hot), in plain words: it was bare mono "FAIL" / "WARN"
    function levelText(level) {
        if (level === "ok")   return qsTr("OK");
        if (level === "warn") return qsTr("Warning");
        return qsTr("Failed");
    }
    function levelTone(level) {
        return level === "ok" ? "ok" : level === "warn" ? "warn" : "hot";
    }
    // What a check or a checklist row is ABOUT decides its glyph, never its level: a warning
    // triangle in place of the Bluetooth glyph said "Bluetooth" and "warning" with one picture
    function checkGlyph(name) {
        var n = " " + String(name || "").toLowerCase() + " ";
        var map = [["bluetooth", "bt"], ["wi-fi", "wifi"], ["wifi", "wifi"], ["network", "net"], ["internet", "globe"],
                   ["dns", "globe"], ["audio", "sound-high"], ["sound", "sound-high"], ["pipewire", "sound-high"],
                   ["microphone", "mic"], ["display", "display"], ["screen", "display"], ["monitor", "display"],
                   ["gpu", "chip"], ["graphics", "chip"], ["backup", "history"], ["snapshot", "history"],
                   ["disk", "disk"], ["storage", "disk"], ["space", "disk"], ["memory", "layers"], ["swap", "layers"],
                   ["update", "refresh"], ["package", "box"], ["battery", "battery"], ["power", "power"],
                   ["heat", "temp"], ["temperature", "temp"], ["thermal", "temp"], ["fan", "wind"],
                   ["time", "clock"], ["clock", "clock"], ["ntp", "clock"], ["keyring", "key"], ["password", "key"],
                   ["polkit", "lock"], ["firewall", "lock"], ["secure", "lock"], ["portal", "share"],
                   ["clipboard", "clip"], ["printer", "printer"], ["usb", "usb"], ["camera", "cam"],
                   ["keyboard", "kb"], ["mouse", "mouse"], ["touchpad", "mouse"], ["session", "win"],
                   ["shell", "win"], ["greeter", "lock"], ["lock", "lock"], ["journal", "log"], ["log", "log"],
                   ["service", "gear"], ["unit", "gear"]];
        for (let i = 0; i < map.length; i++)
            if (n.indexOf(map[i][0]) >= 0) return map[i][1];
        return "check";
    }
    // settings-hub-1211: the checker's own short names ("time-sync") said as a person says them; the old look keeps them
    function niceName(name) {
        var n = String(name || "");
        if (!Theme.mxBleed || n === "") return n;
        var known = { "smart": qsTr("Drive health"), "time-sync": qsTr("Clock sync"), "updates-age": qsTr("Last update"), "dns": "DNS" }[n.toLowerCase()];
        return known || (n.charAt(0).toUpperCase() + n.slice(1)).replace(/[-_]/g, " ");
    }
    // A background process: what it does decides the glyph, the gear for the rest
    function procGlyph(name) {
        var n = String(name || "").toLowerCase();
        // most specific first: "lock-weather" is weather, "nyxus-pulsed" is the border's paint
        var map = [["weather", "cloud"], ["pulsed", "brush"], ["voice", "mic"], ["crash", "log"],
                   ["kanshi", "display"], ["kdeconnect", "phone"], ["easyeffects", "sound-high"], ["bootstrap", "rocket"],
                   ["udisk", "usb"], ["fcitx", "kb"], ["ibus", "kb"], ["quickshell", "win"], ["shell", "win"],
                   ["desktop", "win"], ["swww", "img"], ["hyprpaper", "img"], ["wallpaper", "img"],
                   ["keyring", "key"], ["cliphist", "clip"], ["clip", "clip"], ["pipewire", "sound-high"],
                   ["wireplumber", "sound-high"], ["pulse", "sound-high"], ["sound", "sound-high"],
                   ["polkit", "lock"], ["portal", "share"], ["notif", "bell"], ["idle", "sleep"], ["lock", "lock"],
                   ["blue", "bt"], ["network", "net"], ["backup", "history"], ["snap", "history"],
                   ["update", "refresh"], ["tape", "record"], ["media", "media"], ["usb", "usb"], ["battery", "battery"]];
        for (let i = 0; i < map.length; i++)
            if (n.indexOf(map[i][0]) >= 0) return map[i][1];
        return "gear";
    }
    // A unit's state as a person says it (the chip), never the raw systemd words
    function stateWord(active) {
        var a = String(active || "");
        if (a === "active") return qsTr("Running");
        if (a === "failed") return qsTr("Failed");
        if (a === "activating") return qsTr("Starting");
        if (a === "deactivating") return qsTr("Stopping");
        return qsTr("Not running");
    }
    function stateTone(active) {
        var a = String(active || "");
        return a === "active" ? "ok" : a === "failed" ? "hot" : a === "activating" ? "dim" : "warn";
    }
    function fmtRss(kb) {
        if (kb === null || kb === undefined) return "";
        if (kb >= 1024) return Math.round(kb / 1024) + " MiB";
        return kb + " KiB";
    }
    // What a running unit costs, in words: "0.3% processor · 12 MiB memory · restarted twice". The
    // state itself is the chip; the pid and the raw "active (running)" are not shown.
    function unitLine(u) {
        var bits = [];
        if (u.active !== "active") return "";
        if (u.cpu_pct !== null && u.cpu_pct !== undefined) bits.push(qsTr("%1% processor").arg(Number(u.cpu_pct).toFixed(1)));
        var r = page.fmtRss(u.rss_kb);
        if (r !== "") bits.push(qsTr("%1 memory").arg(r));
        if (u.restarts > 0) bits.push(u.restarts === 1 ? qsTr("restarted once") : qsTr("restarted %1 times").arg(u.restarts));
        return bits.join(" · ");
    }
    function checkLine(c) {
        var bits = [String(c.detail || "")];
        if (c.level !== "ok" && c.fix) bits.push(qsTr("Do this: %1").arg(c.fix));
        if (c.level !== "ok" && c.if_ignored) bits.push(qsTr("If you wait: %1").arg(c.if_ignored));
        return bits.filter(function (s) { return s !== ""; }).join(" · ");
    }
    function headlineCaption() {
        if (!page.doctorDone)
            return page.doctorError !== "" ? qsTr("The system checks did not answer · check again in a moment")
                                           : qsTr("Checking this computer…");
        var n = function (k, one, many) { return k === 1 ? one : many.arg(k); };
        return [n(page.summary.ok, qsTr("1 passed"), qsTr("%1 passed")),
                n(page.summary.warn, qsTr("1 warning"), qsTr("%1 warnings")),
                n(page.summary.fail, qsTr("1 failed"), qsTr("%1 failed"))].join(" · ")
               + (page.doctorStamp !== "" ? " · " + qsTr("checked at %1").arg(page.doctorStamp) : "");
    }
    // The bundle preview names a source as the command that reads it ("nyxus-doctor --json --fast,
    // after redaction"). The row says it in words: what collects it, and whether it is cleaned.
    function sourceText(src) {
        var s = String(src || "").trim();
        if (s === "") return "";
        // already words ("Generated by the bundle itself"), not a command: shown as it is
        if (/^[A-Z]/.test(s)) return s.replace(/\.$/, "");
        var tool = s.split(/[\s,]+/)[0].replace(/^.*\//, "");
        var cleaned = /redact/i.test(s);
        return qsTr("Collected by %1").arg(tool) + (cleaned ? " · " + qsTr("private details removed") : "");
    }
    function sentence(t) {
        var s = String(t || "").trim();
        return s === "" ? "" : s.charAt(0).toUpperCase() + s.substring(1);
    }
    function serviceRows() {
        var out = [];
        for (var i = 0; i < page.checks.length; i++) {
            var c = page.checks[i];
            if (c && c.service && c.level && c.level !== "ok")
                out.push(c);
        }
        return out;
    }
    function previewRows(name) {
        var v = page.diagnosticPreview ? page.diagnosticPreview[name] : [];
        return v || [];
    }

    // ── the doctor ──────────────────────────────────────────────────────
    // `nyxus-doctor` is the shipped launcher (/usr/local/bin); a preview
    // HOME carries its own in ~/.local/bin. The dispatcher form is the
    // fallback so a machine with only `nyxus` on PATH still answers.
    Process {
        id: doctorProc
        running: false
        command: ["sh", "-c",
                  // TRK-3435: shipped-first (ruling: SetPageBackup.qml).
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
                  + "if command -v nyxus-doctor >/dev/null 2>&1; then exec nyxus-doctor --json --fast; fi; "
                  + "exec nyxus doctor --json --fast"]
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = String(this.text).trim();
                try {
                    var d = JSON.parse(txt);
                    page.checks = d.checks || [];
                    page.summary = d.summary || { ok: 0, warn: 0, fail: 0 };
                    if (!d.summary && page.checks.length) {
                        var ok = 0, warn = 0, fail = 0;
                        for (var i = 0; i < page.checks.length; i++) {
                            var lv = String(page.checks[i].level || "").toLowerCase();
                            if (lv === "ok") ok++;
                            else if (lv === "warn") warn++;
                            else if (lv === "fail") fail++;
                        }
                        page.summary = { ok: ok, warn: warn, fail: fail };
                    }
                    page.doctorError = "";
                    page.doctorDone = true;
                    page.doctorStamp = Qt.formatDateTime(new Date(), Prefs.timeFmt);
                } catch (e) {
                    page.doctorDone = false;
                    page.doctorError = qsTr("Unavailable");
                    console.warn("Health: doctor parse failed: " + e + " :: " + txt.substring(0, 200));
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Health: doctor stderr: " + this.text);
            }
        }
    }

    // ── the inventory ───────────────────────────────────────────────────
    Process {
        id: statusProc
        running: false
        command: ["sh", "-c",
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
                  + "if command -v nyxus-status >/dev/null 2>&1; then exec nyxus-status --json; fi; "
                  + "exec nyxus status --json"]
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = String(this.text).trim();
                try {
                    var d = JSON.parse(txt);
                    page.units = d.units || [];
                    page.processes = d.processes || [];
                    page.statusError = "";
                    page.statusDone = true;
                } catch (e) {
                    page.statusDone = false;
                    page.statusError = qsTr("Unavailable");
                    console.warn("Health: status parse failed: " + e + " :: " + txt.substring(0, 200));
                }
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Health: status stderr: " + this.text);
            }
        }
    }

    // ── first-login hardware checklist ──────────────────────────────────
    Process {
        id: hardwareProc
        running: false
        command: ["sh", "-c",
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
                  + "if command -v nyxus-hardware-checklist >/dev/null 2>&1; "
                  + "then exec nyxus-hardware-checklist --json; fi; echo '__NOCHECK__'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = String(this.text).trim();
                if (txt === "" || txt.indexOf("__NOCHECK__") >= 0) {
                    page.hardwareDone = false;
                    page.hardwareError = qsTr("Unavailable");
                    return;
                }
                try {
                    var d = JSON.parse(txt);
                    page.hardwareChecks = d.checks || [];
                    page.hardwareSummary = d.summary || { ok: 0, warn: 0, fail: 0 };
                    page.hardwareDone = true;
                    page.hardwareError = "";
                } catch (e) {
                    page.hardwareDone = false;
                    page.hardwareError = qsTr("Unavailable");
                    console.warn("Health: hardware checklist parse failed: " + e);
                }
            }
        }
    }

    // ── a switch flip: enable/disable, then re-read the inventory ───────
    Process {
        id: switchProc
        running: false
        property string unit: ""
        // Re-read the inventory when the flip has finished. `onRunningChanged`
        // rather than `onExited`: the exited signal carries a QProcess enum
        // the linter cannot resolve from here, and the page does not need it.
        onRunningChanged: if (!running) statusProc.running = true
        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("Health: switch " + switchProc.unit + ": " + this.text);
            }
        }
    }
    function setUnit(unit, on) {
        switchProc.unit = unit;
        switchProc.command = ["sh", "-c",
                              'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
                              + "if command -v nyxus-status >/dev/null 2>&1; then exec nyxus-status "
                              + (on ? "--on" : "--off") + " \"$1\"; fi; exec nyxus status "
                              + (on ? "--on" : "--off") + " \"$1\"", "sh", unit];
        switchProc.running = true;
    }

    // ── the diagnostic bundle: preview first, collect only that ──────────
    Process {
        id: diagnosticPreviewProc
        running: false
        command: ["sh", "-c",
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
                  + "if command -v nyxus-diagnostic-bundle >/dev/null 2>&1; "
                  + "then exec nyxus-diagnostic-bundle --preview --json; fi; echo '__NOCHECK__'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var txt = String(this.text).trim();
                if (txt === "" || txt.indexOf("__NOCHECK__") >= 0) {
                    page.diagnosticPreviewDone = false;
                    page.diagnosticPreviewError = qsTr("Unavailable");
                    return;
                }
                try {
                    page.diagnosticPreview = JSON.parse(txt);
                    page.diagnosticPreviewDone = true;
                    page.diagnosticPreviewError = "";
                } catch (e) {
                    page.diagnosticPreviewDone = false;
                    page.diagnosticPreviewError = qsTr("Unavailable");
                    console.warn("Health: diagnostic preview parse failed: " + e);
                }
            }
        }
    }
    Process {
        id: reportProc
        running: false
        command: ["sh", "-c",
                  'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '   // TRK-3435
                  + "if command -v nyxus-diagnostic-bundle >/dev/null 2>&1; "
                  + "then exec nyxus-diagnostic-bundle --write --json; fi; echo '__NOCHECK__'"]
        onRunningChanged: page.reportBusy = running
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var txt = String(this.text).trim();
                    if (txt.indexOf("__NOCHECK__") >= 0)
                        throw new Error("missing nyxus-diagnostic-bundle");
                    var d = JSON.parse(txt);
                    page.reportPath = d.bundle || "";
                    if (page.reportPath !== "") {
                        copyProc.command = ["wl-copy", "--", page.reportPath];
                        copyProc.running = true;
                    }
                } catch (e) {
                    console.warn("Health: report parse failed: " + e);
                }
            }
        }
    }
    Process { id: copyProc; running: false; onExited: function (code) { page.problem(code, qsTr("Could not copy to the clipboard.")); } }

    function refresh() {
        doctorProc.running = true;
        statusProc.running = true;
        hardwareProc.running = true;
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refresh();
    }

    Component.onCompleted: {
        page.refresh();
        diagnosticPreviewProc.running = true;
    }

    // ══ the page ═══════════════════════════════════════════════════════
    // DIRECTION A (Settings batch 1, 2026-11-28): one column, one row pattern. The summary row
    // and "Run the checks again" are one row (its trailing control is the check button); every
    // level is a status chip (it was bare FAIL / WARN text); every row keeps the glyph of what it
    // is about (a warning triangle no longer stands in for Bluetooth); the recent trend is four
    // rows, each with its own sparkline (it was a heading over a loose canvas that drew nothing
    // until the samples arrived); the privacy lists are one row per item (they were cut off).
    readonly property int checkTotal: page.summary.ok + page.summary.warn + page.summary.fail
    readonly property string statusWord: !page.doctorDone ? (page.doctorError !== "" ? qsTr("No answer") : qsTr("Checking"))
        : page.summary.fail > 0 ? qsTr("Failing") : page.summary.warn > 0 ? qsTr("Warnings") : qsTr("All passing")
    readonly property string statusTone: !page.doctorDone ? "dim"
        : page.summary.fail > 0 ? "hot" : page.summary.warn > 0 ? "warn" : "ok"

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "pulse"
            title: !page.doctorDone ? (page.doctorError !== "" ? qsTr("The check gave no answer") : qsTr("Checking this computer")) : page.summary.fail > 0 ? (page.summary.fail === 1 ? qsTr("1 thing is broken") : qsTr("%1 things are broken").arg(page.summary.fail)) : page.summary.warn > 0 ? qsTr("Well, with %1 to note").arg(page.summary.warn) : qsTr("In good health")
            status: page.statusWord; statusTone: page.statusTone === "hot" ? "hot" : page.doctorDone ? "ok" : "dim"
            sub: page.doctorDone ? page.headlineCaption() : qsTr("Every part is looked at once; it takes a few seconds")
            problem: page.doctorError
            reads: [
                { label: qsTr("Checks"), value: page.doctorDone ? page.summary.ok + "/" + page.checkTotal : "", frac: page.doctorDone && page.checkTotal > 0 ? page.summary.ok / page.checkTotal : -1, hot: page.summary.fail > 0, note: !page.doctorDone ? qsTr("Checking…") : page.summary.fail > 0 ? qsTr("%1 failing").arg(page.summary.fail) : page.summary.warn > 0 ? qsTr("%1 to note").arg(page.summary.warn) : qsTr("all passing") },
                { label: qsTr("Processor"), value: String(Sys.cpuPercent), unit: "%", spark: Sys.histCpu, sparkMax: 100, note: Sys.cpuTempC > 0 ? qsTr("%1 °C").arg(Sys.cpuTempC) : "" },
                { label: qsTr("Memory"), value: String(Sys.memPercent), unit: "%", spark: Sys.histMem, sparkMax: 100, note: qsTr("in use") },
                { label: qsTr("Disk"), value: String(Sys.diskPercent), unit: "%", frac: Sys.diskPercent / 100, hot: Sys.diskPercent >= 90, note: qsTr("full"), go: function () { Bus.openSettings("storage"); } } ]
            SetButton { text: qsTr("Check again"); icon: "refresh"; busy: doctorProc.running || statusProc.running; busyText: qsTr("Checking…"); onClicked: page.refresh() }
            SetButton { text: qsTr("Logs"); icon: "log"; onClicked: Bus.openSettings("logs") }
            SetButton { text: qsTr("Services"); icon: "gear"; onClicked: Bus.openSettings("services") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("This machine, right now")
            summary: page.statusWord
            summaryTone: page.statusTone
            tone: page.tone
            note: qsTr("Every row is checked on this computer; nothing here uses the internet. ")
                  + qsTr("A warning is a note, a failure names what is broken and the line under it is the fix.")

            SetRow {
                icon: "heart"
                title: qsTr("Health")
                sub: page.headlineCaption()

                SetButton {
                    text: qsTr("Check again")
                    icon: "refresh"
                    tone: page.tone
                    busy: doctorProc.running || statusProc.running
                    busyText: qsTr("Checking…")
                    onClicked: page.refresh()
                }
            }
        } }

    SetCard {
        heading: qsTr("Upkeep")
        tone: page.tone
        note: qsTr("Upkeep reminders from the same checks. ")
              + qsTr("Every number is measured on this computer. A missing tool says unavailable, never zero.")

        SetRow {
            visible: !page.doctorDone
            icon: "check"
            title: qsTr("Upkeep reminders")
            sub: page.doctorError !== "" ? qsTr("Not available · the system checks did not answer")
                                         : qsTr("Checking disk, backup, updates, memory, network and heat…")
        }

        SetRow {
            visible: page.serviceRows().length === 0 && page.doctorDone
            icon: "check"
            title: qsTr("Nothing waiting")
            sub: qsTr("Disk, backup, updates, memory, network and heat are fine or not available")
        }

        Repeater {
            model: page.serviceRows()
            delegate: SetRow {
                id: svc
                required property var modelData
                icon: page.checkGlyph(svc.modelData.name)
                title: page.niceName(svc.modelData.name)
                sub: page.checkLine(svc.modelData)
                chip: page.levelText(svc.modelData.level)
                chipTone: page.levelTone(svc.modelData.level)
            }
        }

        SetRow {
            visible: Sys.hasBattery === true
            icon: "battery"
            title: qsTr("Battery remaining")
            sub: {
                var w = String(Sys.batteryStatusWord || "");
                if (Sys.batteryCharging)
                    return w !== "" ? w.charAt(0).toUpperCase() + w.substring(1) : qsTr("On the charger");
                return Sys.batteryPercent <= 15 ? qsTr("On battery · if you wait, it will sleep, then switch off")
                                                : qsTr("On battery");
            }
            valueText: qsTr("%1%").arg(Sys.batteryPercent)
        }

        SetRow {
            visible: String(Sys.uptimeText || "") !== ""
            icon: "clock"
            title: qsTr("Screen time")
            sub: qsTr("Since start-up · the whole session, not per app")
            valueText: String(Sys.uptimeText || "")
        }
    }

    // ── the recent trend: one row per series, each with its sparkline ──────
    component TrendRow: SetRow {
        id: tr
        property var samples: []
        property string now: ""
        readonly property bool ready: (tr.samples || []).length >= 2
        sub: tr.ready ? tr.now : qsTr("Collecting samples · the line appears in a few seconds")
        SetSpark {
            visible: tr.ready
            width: visible ? 180 : 0   // a hidden control takes no room (the row's trailing slot measures it)
            height: 28
            values: tr.samples || []
        }
    }

    SetCard {
        heading: qsTr("Recent trend")
        tone: page.tone
        note: qsTr("Processor, memory, temperature and network, updated every few seconds.")

        TrendRow {
            icon: "chip"
            title: qsTr("Processor")
            samples: Sys.histCpu || []
            now: qsTr("%1% busy now").arg(Number(Sys.cpuPercent || 0))
        }
        TrendRow {
            icon: "layers"
            title: qsTr("Memory")
            samples: Sys.histMem || []
            now: qsTr("%1% in use now").arg(Number(Sys.memPercent || 0))
        }
        TrendRow {
            visible: Sys.hasTemp === true
            icon: "temp"
            title: qsTr("Temperature")
            samples: Sys.histTemp || []
            now: qsTr("%1 °C now").arg(Number(Sys.tempC || 0))
        }
        TrendRow {
            icon: "net"
            title: qsTr("Network")
            samples: Sys.histNet || []
            now: String(Sys.netText || "") !== "" && String(Sys.netText) !== "—"
                 ? qsTr("%1 now").arg(String(Sys.netText)) : qsTr("Traffic over the last few minutes")
        }
    }

    SetCard {
        heading: qsTr("First-login hardware checklist")
        tone: page.tone
        // Release item 53, 2026-09-16: this is the same read-only pass
        // nyxus-hardware-checklist runs once on first login. The Health page re-runs it
        // on demand so the user can see whether audio, network, Bluetooth,
        // displays and backup are actually working on this machine.
        note: qsTr("The first sign-in runs this once and keeps the result. Check again runs the same checks without changing anything.")

        SetRow {
            visible: !page.hardwareDone
            icon: "check"
            title: qsTr("Hardware checklist")
            sub: page.hardwareError !== "" ? qsTr("Not available · the checklist tool could not run")
                                           : qsTr("Reading the hardware…")
        }

        Repeater {
            model: page.hardwareChecks
            delegate: SetRow {
                id: hw
                required property var modelData
                icon: page.checkGlyph(hw.modelData.name)
                title: page.niceName(hw.modelData.name)
                sub: String(hw.modelData.detail || "")
                     + (hw.modelData.level !== "ok" && hw.modelData.fix
                        ? " · " + qsTr("Fix: ") + hw.modelData.fix : "")
                chip: page.levelText(hw.modelData.level)
                chipTone: page.levelTone(hw.modelData.level)
            }
        }
    }

    SetCard {
        heading: qsTr("System checks")
        tone: page.tone

        SetRow {
            visible: page.checks.length === 0
            icon: "check"
            title: qsTr("System checks")
            sub: page.doctorError !== "" ? qsTr("Not available · the system check tool did not answer on this computer")
                                         : qsTr("Checking…")
        }

        Repeater {
            model: page.checks
            delegate: SetRow {
                id: chk
                required property var modelData
                icon: page.checkGlyph(chk.modelData.name)
                title: page.niceName(chk.modelData.name)
                sub: page.checkLine(chk.modelData)
                chip: page.levelText(chk.modelData.level)
                chipTone: page.levelTone(chk.modelData.level)
            }
        }
    }

    SetCard {
        heading: qsTr("Units and timers")
        tone: page.tone
        note: qsTr("The Nyxus background services can be switched off here and back on. ")
              + qsTr("Sound, the permission prompts and the other core services are listed so you can see them, "
                     + "but they cannot be switched off because the desktop does not work without them.")

        SetRow {
            visible: page.units.length === 0
            icon: "gear"
            title: qsTr("Background services")
            sub: page.statusError !== "" ? qsTr("Not available · the service list did not answer")
               : page.statusDone ? qsTr("No Nyxus background services are installed")
               : qsTr("Listing services…")
        }

        Repeater {
            model: page.units
            delegate: SetRow {
                id: ur
                required property var modelData
                icon: ur.modelData.kind === "" ? "clock" : page.procGlyph(ur.modelData.name)
                title: ur.modelData.name
                sub: [String(ur.modelData.purpose || ""), page.unitLine(ur.modelData)]
                     .filter(function (s) { return s !== ""; }).join(" · ")
                chip: ur.modelData.switchable ? "" : page.stateWord(ur.modelData.active)
                chipTone: page.stateTone(ur.modelData.active)

                SetSwitch {
                    visible: ur.modelData.switchable === true
                    width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                    tone: page.tone
                    checked: ur.modelData.active === "active"
                             || ur.modelData.enabled === "enabled"
                    enabled: !switchProc.running
                    onToggled: function (v) { page.setUnit(ur.modelData.name, v); }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Session processes")
        tone: page.tone
        note: qsTr("What the desktop starts at sign-in: the shell, the wallpaper, the keyring, the clipboard and the Nyxus background services. ")
              + qsTr("An inactive row is something that should have started and has not; the checks above say whether that matters.")

        Repeater {
            model: page.processes
            delegate: SetRow {
                id: pr
                required property var modelData
                icon: page.procGlyph(pr.modelData.name)
                title: pr.modelData.name
                sub: [String(pr.modelData.purpose || ""),
                      pr.modelData.active === "active" ? page.unitLine(pr.modelData) : ""]
                     .filter(function (s) { return s !== ""; }).join(" · ")
                chip: page.stateWord(pr.modelData.active)
                chipTone: page.stateTone(pr.modelData.active)
            }
        }
    }

    SetCard {
        heading: qsTr("Diagnostic bundle")
        tone: page.tone
        note: qsTr("Nothing is collected until this preview is visible. The archive contains only the files listed here, and private details are removed before it is written.")

        SetRow {
            visible: !page.diagnosticPreviewDone
            icon: "eye"
            title: qsTr("What the bundle holds")
            sub: page.diagnosticPreviewError !== "" ? qsTr("Not available · the bundle tool is not installed")
                                                    : qsTr("Building the preview…")
        }

        Repeater {
            model: page.previewRows("includes")
            delegate: SetRow {
                required property var modelData
                icon: "file"
                title: String(modelData.file || "")
                sub: page.sourceText(modelData.source)
            }
        }

        SetRow {
            visible: page.diagnosticPreviewDone
            icon: "clip"
            title: qsTr("Create diagnostic bundle")
            sub: page.reportPath !== ""
                 ? qsTr("Saved to %1 · the path is copied").arg(page.reportPath)
                 : qsTr("Saves the files above to Downloads and copies where")

            SetButton {
                text: qsTr("Create")
                icon: "save"
                tone: page.tone
                busy: page.reportBusy
                busyText: qsTr("Writing…")
                onClicked: reportProc.running = true
            }
        }

        SetRow {
            icon: "term"
            title: qsTr("In a terminal")
            sub: qsTr("nyxus doctor runs the full check · nyxus status lists the services")
        }
    }

    SetCard {
        heading: qsTr("Removed before saving")
        tone: page.tone
        visible: page.diagnosticPreviewDone && page.previewRows("redactions").length > 0

        Repeater {
            model: page.diagnosticPreviewDone ? page.previewRows("redactions") : []
            delegate: SetRow {
                required property var modelData
                icon: "eye-off"
                title: page.sentence(modelData)
            }
        }
    }

    SetCard {
        heading: qsTr("Never collected")
        tone: page.tone
        visible: page.diagnosticPreviewDone && page.previewRows("excludes").length > 0

        Repeater {
            model: page.diagnosticPreviewDone ? page.previewRows("excludes") : []
            delegate: SetRow {
                required property var modelData
                icon: "ban"
                title: page.sentence(modelData)
            }
        }
    }
}
