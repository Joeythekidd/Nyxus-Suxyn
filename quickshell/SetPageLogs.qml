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
    blurb: qsTr("What the system has been saying — errors, warnings and messages from every service.")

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
        return Qt.formatDateTime(new Date(n / 1000), "MMM dd HH:mm:ss");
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
                    ? qsTr("This account cannot read the whole system journal; only its own lines are shown.")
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
                                       : qsTr("Could not copy (wl-copy exit ") + code + ").";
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

    // ══ SUMMARY & FILTERS ══════════════════════════════════════════════
    SetCard {
        heading: qsTr("Journal")
        tone: page.tone
        note: qsTr("Read-only. The last 300 matching lines, newest first.")

        SetRow {
            glyph: ""
            title: qsTr("Errors since boot")
            sub: qsTr("Entries at priority error or worse, this boot")
            valueText: page.errorsSinceBoot < 0 ? "—" : String(page.errorsSinceBoot)
            available: page.hasJournal
            unavailableReason: qsTr("journalctl is not available on this system.")
        }

        SetRow {
            glyph: ""
            title: qsTr("Time range")
            SetChoice {
                id: rangeChoice
                tone: page.tone
                value: page.thisBoot ? "boot" : "all"
                options: [
                    { value: "boot", label: qsTr("This boot") },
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
            glyph: ""
            title: qsTr("Priority")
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

        SetRow {
            glyph: ""
            title: qsTr("Unit")
            sub: qsTr("Only services that have written to the journal")
            SetChoice {
                id: unitChoice
                tone: page.tone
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
            glyph: ""
            title: qsTr("Text filter")
            sub: qsTr("Matches the message or the program name")

            RowLayout {
                spacing: Theme.s3

                Pane {
                    implicitWidth: 200
                    implicitHeight: 28
                    elevation: 1
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, 0.50)
                    focusLevel: textField.activeFocus ? 1.0 : 0.0

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: textField.activeFocus
                                      ? Theme.paintLayers.glacier[0]
                                      : Theme.soften(Theme.text, 0.14)
                    }

                    TextInput {
                        id: textField
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s4
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fNum
                        font.pixelSize: Theme.tLabel
                        selectByMouse: true
                        clip: true
                        onTextEdited: page.query = text
                    }
                }
            }
        }

        SetRow {
            glyph: ""
            title: qsTr("Refresh or copy")
            sub: page.copyNote !== "" ? page.copyNote
                 : page.loaded ? page.shown.length + qsTr(" lines shown") : qsTr("Reading…")

            RowLayout {
                spacing: Theme.s3
                SetButton {
                    text: qsTr("Refresh")
                    glyph: ""
                    tone: page.tone
                    busy: reader.running
                    onClicked: { page.copyNote = ""; page.reload(); }
                }
                SetButton {
                    text: qsTr("Copy")
                    glyph: ""
                    tone: page.tone
                    enabled: page.loaded && page.shown.length > 0
                    busy: copyProc.running
                    onClicked: {
                        copyProc.command = ["wl-copy", "--", page.shownText()];
                        copyProc.running = true;
                    }
                }
            }
        }
    }

    // ══ LINES ══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Lines")
        tone: page.tone

        SetRow {
            visible: page.readError !== ""
            title: qsTr("Note")
            sub: page.readError
        }

        SetRow {
            visible: page.loaded && page.shown.length === 0
            title: qsTr("Nothing matches")
            sub: page.level === "all" ? qsTr("Try another unit or filter.")
                                      : qsTr("Nothing at this priority — a quiet log is a good sign.")
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s6
            Layout.rightMargin: Theme.s6
            Layout.topMargin: Theme.s3
            Layout.bottomMargin: Theme.s4
            spacing: 2
            visible: page.shown.length > 0

            Repeater {
                model: page.shown

                delegate: Text {
                    id: line
                    required property var modelData
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    font.family: Theme.fNum
                    font.pixelSize: Theme.tCaption
                    color: line.modelData.p <= 3 ? Theme.danger
                         : line.modelData.p === 4 ? Theme.warn
                         : Theme.textMuted
                    text: line.modelData.t + "  " + page.prioLetter[line.modelData.p].padEnd(5)
                          + "  " + line.modelData.ident + ": " + line.modelData.msg
                }
            }
        }
    }
}
