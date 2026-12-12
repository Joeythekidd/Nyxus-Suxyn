pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Developer ▸ Logs.   TRK-4300.
//
// A READ-ONLY window on the systemd journal. Nothing on this page writes,
// vacuums, rotates or deletes anything.
//
// ── the backend ─────────────────────────────────────────────────────────
//   journalctl -o json --no-pager -n 300 [-b] [-p N] [-u UNIT | --user-unit UNIT]
//       the rows. One JSON object per line; MESSAGE may arrive as an array
//       of bytes (non-UTF-8 or coloured output) and is decoded here, with
//       terminal colour codes stripped.
//   journalctl -F _SYSTEMD_UNIT / -F _SYSTEMD_USER_UNIT
//       the unit picker — units that have actually logged, not every unit
//       file on disk. jeTT / Cerberus / Hades units are left out of the
//       picker (owner: do not touch jeTT); their lines still appear in the
//       unfiltered view, because hiding log lines would make the error count
//       disagree with the journal itself.
//   journalctl -b -p 3 -o json | wc -l
//       "Errors since boot" — one JSON object per entry, so lines = entries.
//
// Read on open and on Refresh or a filter change. Never on a timer.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Logs")
    blurb: qsTr("Errors, warnings and messages from every service.")

    property bool thisBoot: true
    // "all" | "warn" | "err"
    property string level: "warn"
    // "" | "s:NAME" (system unit) | "u:NAME" (user unit)
    property string unitPick: ""
    property string query: ""
    readonly property int lineCount: 300

    property var rows: []
    property bool loaded: false
    property string readError: ""
    property int errorsSinceBoot: -1
    property var unitOptions: [{ value: "", label: qsTr("All units") }]
    property bool hasJournal: true
    property string copyNote: ""

    readonly property var shown: {
        var q = page.query.trim().toLowerCase();
        if (q === "")
            return page.rows;
        var out = [];
        for (var i = 0; i < page.rows.length; ++i) {
            var r = page.rows[i];
            if (r.msg.toLowerCase().indexOf(q) >= 0 || r.ident.toLowerCase().indexOf(q) >= 0)
                out.push(r);
        }
        return out;
    }

    function args() {
        var a = ["journalctl", "-o", "json", "--no-pager", "-q", "-n", String(page.lineCount)];
        if (page.thisBoot)
            a.push("-b");
        if (page.level === "warn")
            a.push("-p", "4");
        else if (page.level === "err")
            a.push("-p", "3");
        if (page.unitPick.indexOf("s:") === 0)
            a.push("-u", page.unitPick.substring(2));
        else if (page.unitPick.indexOf("u:") === 0)
            a.push("--user-unit", page.unitPick.substring(2));
        return a;
    }

    function decodeMessage(m) {
        if (m === undefined || m === null)
            return "";
        var s;
        if (Array.isArray(m)) {
            var bin = "";
            for (var i = 0; i < m.length; ++i)
                bin += String.fromCharCode(m[i] & 0xff);
            try {
                s = decodeURIComponent(escape(bin));
            } catch (e) {
                s = bin;
            }
        } else {
            s = String(m);
        }
        // Strip terminal colour / cursor codes.
        return s.replace(/\x1b\[[0-9;?]*[A-Za-z]/g, "").replace(/[\x00-\x08\x0b-\x1f]/g, " ");
    }

    function stamp(us) {
        var n = Number(us);
        if (!isFinite(n) || n <= 0)
            return "";
        return Qt.formatDateTime(new Date(n / 1000), ("MMM dd " + Prefs.timeFmtSeconds));
    }

    readonly property var prioLetter: ["EMERG", "ALERT", "CRIT", "ERR", "WARN", "NOTE", "INFO", "DEBUG"]

    function reload() {
        page.loaded = false;
        reader.command = page.args();
        reader.running = false;
        reader.running = true;
        counter.running = false;
        counter.running = true;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
    }

    Component.onCompleted: {
        probe.running = true;
        unitsProc.running = true;
        page.reload();
    }

    Process {
        id: probe
        running: false
        command: ["sh", "-c", "command -v journalctl >/dev/null 2>&1 && echo yes || echo no"]
        stdout: StdioCollector {
            onStreamFinished: page.hasJournal = String(this.text).trim() === "yes"
        }
    }

    Process {
        id: reader
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var out = [];
                for (var i = 0; i < lines.length; ++i) {
                    if (lines[i].length === 0)
                        continue;
                    var d;
                    try {
                        d = JSON.parse(lines[i]);
                    } catch (e) {
                        continue;
                    }
                    var p = parseInt(d.PRIORITY, 10);
                    p = isFinite(p) ? Math.max(0, Math.min(7, p)) : 6;
                    out.push({
                        t: page.stamp(d.__REALTIME_TIMESTAMP),
                        us: Number(d.__REALTIME_TIMESTAMP) || 0,
                        p: isFinite(p) ? p : 6,
                        ident: String(d.SYSLOG_IDENTIFIER || d._COMM
                                      || d._SYSTEMD_USER_UNIT || d._SYSTEMD_UNIT || "kernel"),
                        msg: page.decodeMessage(d.MESSAGE)
                    });
                }
                out.reverse();          // newest first
                page.rows = out;
                page.loaded = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var e = String(this.text).trim();
                page.readError = /insufficient permissions|No journal files/i.test(e)
                    ? qsTr("This account cannot read the whole system log · only its own lines are shown")
                    : (e !== "" ? e.split("\n")[0] : "");
            }
        }
    }

    Process {
        id: counter
        running: false
        command: ["sh", "-c", "journalctl -b -p 3 -q --no-pager -o json 2>/dev/null | wc -l"]
        stdout: StdioCollector {
            onStreamFinished: {
                var n = parseInt(String(this.text).trim(), 10);
                page.errorsSinceBoot = isFinite(n) ? n : -1;
            }
        }
    }

    Process {
        id: unitsProc
        running: false
        command: ["sh", "-c",
            "journalctl -F _SYSTEMD_UNIT 2>/dev/null; echo @@USER; journalctl -F _SYSTEMD_USER_UNIT 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text);
                var cut = t.indexOf("@@USER");
                var sys = (cut >= 0 ? t.substring(0, cut) : t).split("\n");
                var usr = cut >= 0 ? t.substring(cut + 6).split("\n") : [];
                function keep(n) {
                    n = n.trim();
                    return n !== "" && !/jett|cerberus|hades/i.test(n)
                        && !/^(session-|run-|init\.scope)/.test(n)
                        && !/@[0-9]/.test(n) && !/^dbus-:/.test(n);
                }
                var s = sys.filter(keep).map(function (n) { return n.trim(); }).sort();
                var u = usr.filter(keep).map(function (n) { return n.trim(); }).sort();
                var opts = [{ value: "", label: qsTr("All units") }];
                for (var i = 0; i < s.length; ++i)
                    opts.push({ value: "s:" + s[i], label: s[i].replace(/\.service$/, ""),
                                sub: qsTr("System") });
                for (var j = 0; j < u.length; ++j)
                    opts.push({ value: "u:" + u[j], label: u[j].replace(/\.service$/, ""),
                                sub: qsTr("Mine") });
                page.unitOptions = opts;
            }
        }
    }

    Process {
        id: copyProc
        running: false
        onExited: function (code) {
            page.copyNote = code === 0 ? qsTr("Copied ") + page.shown.length + qsTr(" lines.")
                                       : qsTr("Could not copy (error ") + code + ").";
        }
    }

    function shownText() {
        var out = [];
        for (var i = page.shown.length - 1; i >= 0; --i) {     // oldest first on paste
            var r = page.shown[i];
            out.push(r.t + " " + page.prioLetter[r.p] + " " + r.ident + ": " + r.msg);
        }
        return out.join("\n") + "\n";
    }

    readonly property int warnCount: {
        var n = 0;
        for (var i = 0; i < page.rows.length; ++i)
            if (page.rows[i].p === 4) n++;
        return n;
    }
    // Lines per bucket across the time the loaded lines span (oldest first).
    readonly property var rateSpark: {
        var r = page.rows;
        if (r.length < 4)
            return [];
        var lo = Infinity, hi = 0;
        for (var i = 0; i < r.length; ++i) {
            if (r[i].us <= 0) continue;
            lo = Math.min(lo, r[i].us);
            hi = Math.max(hi, r[i].us);
        }
        if (!isFinite(lo) || hi <= lo)
            return [];
        var bins = [];
        for (var b = 0; b < 20; ++b) bins.push(0);
        for (var j = 0; j < r.length; ++j) {
            if (r[j].us <= 0) continue;
            var k = Math.min(19, Math.floor((r[j].us - lo) / (hi - lo) * 20));
            bins[k]++;
        }
        return bins;
    }

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "log"; artState: ({ n: Math.max(0, page.errorsSinceBoot) })
        heroTitle: !page.hasJournal ? qsTr("No journal here") : !page.loaded ? qsTr("Reading the journal") : page.errorsSinceBoot > 0 ? (page.errorsSinceBoot === 1 ? qsTr("1 error since you started") : qsTr("%1 errors since you started").arg(page.errorsSinceBoot)) : page.errorsSinceBoot === 0 ? qsTr("No errors since you started") : qsTr("Journal")
        heroSub: page.thisBoot ? qsTr("What this computer wrote down since it started") : qsTr("Everything this computer still remembers")
        heroReads: !page.hasJournal || !page.loaded ? [] : [
            { label: qsTr("Lines"), value: String(page.shown.length), spark: page.rateSpark, note: qsTr("shown below") },
            { label: qsTr("Warnings"), value: String(page.warnCount), note: page.warnCount === 0 ? qsTr("none in this view") : qsTr("worth a look") },
            { label: qsTr("Errors"), value: page.errorsSinceBoot < 0 ? "" : String(page.errorsSinceBoot), hot: page.errorsSinceBoot > 0, note: page.errorsSinceBoot < 0 ? qsTr("not counted") : qsTr("since start-up") } ]
        label: qsTr("Journal")
        // the chip says what the log holds, never a bare "Read" (batch 5: it was a green "Read")
        status: !page.hasJournal ? qsTr("No journal")
                : !page.loaded ? qsTr("Reading…")
                : page.errorsSinceBoot > 0 ? (page.errorsSinceBoot === 1 ? qsTr("1 error") : qsTr("%1 errors").arg(page.errorsSinceBoot))
                : page.errorsSinceBoot === 0 ? qsTr("No errors")
                : (page.shown.length === 1 ? qsTr("1 line") : qsTr("%1 lines").arg(page.shown.length))
        level: !page.hasJournal || !page.loaded || page.errorsSinceBoot < 0 ? -1 : (page.errorsSinceBoot > 0 ? 1 : 0)
        live: page.thisBoot ? qsTr("since start-up") : qsTr("everything")
        readouts: [
            { label: qsTr("Lines"), value: page.loaded ? String(page.shown.length) : "—" },
            { label: qsTr("Warnings"), value: page.loaded ? String(page.warnCount) : "—",
              level: page.warnCount > 0 ? 1 : 0 },
            { label: qsTr("Errors"), value: page.errorsSinceBoot < 0 ? "—" : String(page.errorsSinceBoot),
              level: page.errorsSinceBoot > 0 ? 2 : 0 }
        ]
        spark: page.rateSpark
    }

    // ══ SUMMARY & FILTERS ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Journal")
        tone: page.tone
        note: qsTr("The last 300 matching lines, newest first. Nothing can be changed here.")

        SetRow {
            icon: "warn"
            title: qsTr("Errors since start-up")
            sub: qsTr("Errors and worse since the computer started")
            valueText: page.errorsSinceBoot < 0 ? "—" : String(page.errorsSinceBoot)
            available: page.hasJournal
            unavailableReason: qsTr("Needs the journalctl tool, which is missing")
        }

        SetRow {
            icon: "clock"
            title: qsTr("Time range")
            sub: page.thisBoot ? qsTr("Lines written since the computer started") : qsTr("Every line the journal still keeps")
            SetChoice {
                id: rangeChoice
                tone: page.tone
                value: page.thisBoot ? "boot" : "all"
                options: [
                    { value: "boot", label: qsTr("Since start-up") },
                    { value: "all",  label: qsTr("Everything") }
                ]
                onChosen: function (v) {
                    rangeChoice.value = Qt.binding(function () { return page.thisBoot ? "boot" : "all"; });
                    page.thisBoot = v === "boot";
                    page.reload();
                }
            }
        }

        SetRow {
            icon: "filter"
            title: qsTr("Priority")
            sub: page.level === "err" ? qsTr("Errors and worse")
                 : page.level === "warn" ? qsTr("Warnings, errors and worse") : qsTr("Every message")
            SetChoice {
                id: levelChoice
                tone: page.tone
                value: page.level
                options: [
                    { value: "err",  label: qsTr("Errors") },
                    { value: "warn", label: qsTr("Errors + warnings") },
                    { value: "all",  label: qsTr("Everything") }
                ]
                onChosen: function (v) {
                    levelChoice.value = Qt.binding(function () { return page.level; });
                    page.level = v;
                    page.reload();
                }
            }
        }

        // a picker, always (batch 5): with only "All units" known it was drawn as a one-option
        // segmented control, a single lit chip that looked like a status
        SetRow {
            icon: "gear"
            title: qsTr("Unit")
            sub: qsTr("Only services that have written to the log")
            SetChoice {
                id: unitChoice
                tone: page.tone
                segmentLimit: 0
                value: page.unitPick
                options: page.unitOptions
                onChosen: function (v) {
                    unitChoice.value = Qt.binding(function () { return page.unitPick; });
                    page.unitPick = v;
                    page.reload();
                }
            }
        }

        SetRow {
            icon: "search"
            title: qsTr("Text filter")
            sub: qsTr("Matches the message or the program name")

            SetField {
                implicitWidth: 220
                placeholder: qsTr("Filter…")
                onEdited: function (t) { page.query = t; }
            }
        }

        // Refresh and Copy shared one row (two trailing buttons, Copy greyed while there was nothing
        // to copy). Each is its own row now, and Copy is there only when there are lines to copy.
        SetRow {
            icon: "refresh"
            title: qsTr("Read the log again")
            sub: page.loaded ? (page.shown.length === 1 ? qsTr("1 line shown") : qsTr("%1 lines shown").arg(page.shown.length))
                             : qsTr("Reading…")
            SetButton {
                text: qsTr("Refresh")
                icon: "refresh"
                tone: page.tone
                busy: reader.running
                busyText: qsTr("Reading…")
                onClicked: { page.copyNote = ""; page.reload(); }
            }
        }

        SetRow {
            visible: (page.loaded && page.shown.length > 0) || page.copyNote !== ""
            icon: "copy"
            title: qsTr("Copy these lines")
            sub: page.copyNote !== "" ? page.copyNote : qsTr("Puts the lines shown on the clipboard, oldest first")
            SetButton {
                text: qsTr("Copy")
                icon: "copy"
                tone: page.tone
                busy: copyProc.running
                busyText: qsTr("Copying…")
                onClicked: {
                    copyProc.command = ["wl-copy", "--", page.shownText()];
                    copyProc.running = true;
                }
            }
        }
    }

    // ══ LINES ══════════════════════════════════════════════════════════
    // Reading, a read problem and an empty answer are ROWS (batch 5: a warning banner and a centred
    // hero card), so the section reads like every other one.
    SetCard {
        heading: qsTr("Lines")
        tone: page.tone

        SetRow {
            visible: page.readError !== ""
            icon: "warn"
            title: qsTr("Some of the log could not be read")
            sub: page.readError
        }

        SetRow {
            visible: !page.loaded && page.hasJournal
            icon: "clock"
            title: qsTr("Reading the log…")
            sub: qsTr("Asking the journal for the last %1 matching lines").arg(page.lineCount)
        }

        SetRow {
            visible: page.loaded && page.shown.length === 0
            icon: "check"
            title: qsTr("Nothing matches")
            sub: page.level === "all" ? qsTr("Try another unit or filter")
                                      : qsTr("Nothing at this level · a quiet log is a good sign")
        }

        // The viewer: the section draws its card behind it; the lines sit inside with the row's own
        // padding (batch 5: they ran to the card's top and bottom edge), and the card is as tall as
        // the lines need, up to 520 (a handful of lines no longer sits in a 520 px box).
        Item {
            id: linesBox
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(Theme.gramRowRoomy, Math.min(520, logView.contentHeight + 2 * Theme.s5))
            visible: page.shown.length > 0

            ListView {
                ScrollRail { flick: logView }
                id: logView
                anchors.fill: parent
                anchors.leftMargin: Theme.s6
                anchors.rightMargin: Theme.s6 + Theme.s4
                anchors.topMargin: Theme.s5
                anchors.bottomMargin: Theme.s5
                clip: true
                spacing: 2
                model: page.shown
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true

                delegate: Text {
                    id: line
                    required property var modelData
                    renderType: Theme.textCrisp
                    width: logView.width
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    color: Theme.mxBleed ? (line.modelData.p <= 4 ? Theme.mbW : Theme.mbT3)
                         : line.modelData.p <= 3 ? Theme.dangerMi
                         : line.modelData.p === 4 ? Theme.warnMi
                         : Theme.swBody
                    text: line.modelData.t + "  " + page.prioLetter[line.modelData.p].padEnd(5)
                          + "  " + line.modelData.ident + ": " + line.modelData.msg
                }
            }
        }
    }
}
