pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Printers & scanners.   MODULE 4.
//
// ── the backend ─────────────────────────────────────────────────────────
// CUPS, through its own command-line clients, which are the supported API and
// are shipped with the `cups` package this build already installs:
//
//   lpstat -p -d        every printer, its state, and which is default
//   lpstat -o           the queue — every job, on every printer
//   lpstat -e           destinations CUPS knows about, including discovered
//   lpinfo -v           devices attached or visible on the network
//   lpadmin             add a printer (-m everywhere, or a driver from lpinfo -m), remove one (-x)
//   cupsenable/disable  resume and pause a printer
//   cancel              one job, or all of a printer's jobs
//   lp                  print the test page
//   ipptool             ink and toner levels, where the printer reports them
//   scanimage           scanners, through SANE; scanning itself is Document Scanner (simple-scan)
//
// **One gather process, not eight.** Everything above that only READS runs in a
// single `sh -c` that emits typed, tab-separated records, and the page parses
// one stream. Eight subprocesses per refresh is the shape of the hyprlock
// failure recorded in `HANDOFF.md`; and a queue that is read by one process and
// a printer list read by another can disagree about which printer a job is on.
//
// **Nothing polls.** The gather runs when the page opens and after any action
// that could change the answer.
//
// Ice plates, not printer/queue/ink spreadsheet rows. Magma only Clear queue
// and Cancel (jobs go). Pause / default / test / add stay ice.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // S-1: fixed system PATH for pkexec/systemctl (same pattern as SetPageServices.qml)
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    title: qsTr("Printers & scanners")
    blurb: qsTr("Add a printer, watch what is printing and check ink levels.")

    property var printers: []
    property var jobs: []
    property var candidates: []
    // ══ THE READING (T-0144) ═════════════════════════════════════════════════════════════════════
    // What the stage, a printer's row and the ink card show of a printer comes from ONE reading, and a reading belongs
    // to ONE printer: the picked one (`subject`). It has two parts. KEPT: what the printing service holds from the
    // last time the printer told it (often the last print), with the time it was told. LIVE: what the printer itself
    // answers when it is on the network: one read-only question, three seconds, no password.
    //
    // The printer's name goes out with each question and comes back with its answer (`readSubject`, `heard`). An
    // answer is dropped when another printer has been picked by then, or when a newer question has replaced the one it
    // answers. Picking a printer asks that one at once, and until its answers are in, nothing of the one before is
    // shown: `shown` is the reading only while it is the picked printer's. Asked once for each read of the service
    // and once for each pick: never on a clock.
    function blank(who) { return { who: who, kept: page.inkRead(""), live: page.inkRead(""), asked: "", at: 0 }; }
    property var reading: page.blank("")
    property int readSerial: 0            // the newest question's number
    property var readers: []              // the questions that are out
    property bool gathering: false        // the service's lists are being put in place: the read follows once, at its end
    readonly property var shown: page.reading.who === page.subject ? page.reading : page.blank(page.subject)
    // the parts of the reading, by the names the page reads them by. Only `reading` is ever written by this page.
    property var keptInk: page.shown.kept
    property var liveInk: page.shown.live
    property string asked: page.shown.asked            // "" not asked · "asking" · "answered" · "silent" (on the network, no answer) · "apart" (not reachable this way)
    property real readAt: page.shown.at                // when the service's copy was read (ms)
    // the levels shown are the printer's own answer of just now when it gives a level; else the kept ones (they say
    // their age); a printer that answers "I do not say" (-1, -2, -3) with nothing kept is shown as exactly that
    property bool inkLive: {
        var some = function (l) { return l.some(function (m) { return m.level >= 0; }); };
        return page.asked === "answered" && page.liveInk.list.length > 0 && (some(page.liveInk.list) || !some(page.keptInk.list));
    }
    property var markers: page.inkLive ? page.liveInk.list : page.keptInk.list
    // no level from either: "it does not report them" may be said only when one of the two really answered
    readonly property bool inkUnread: page.markers.length === 0 && page.asked !== "answered" && (page.asked === "silent" || page.shown.kept.word !== "read")
    readonly property bool inkOld: !page.inkLive && page.keptInk.time > 0 && page.readAt / 1000 - page.keptInk.time > 86400
        || !page.inkLive && page.keptInk.time > 0 && page.nowMs / 1000 - page.keptInk.time > 86400      // … and it grows old while the page is open (T-0243)
    readonly property string inkDate: page.keptInk.time > 0 ? Qt.formatDate(new Date(page.keptInk.time * 1000), "MMM d") : ""
    readonly property string printerModel: page.asked === "answered" && page.liveInk.model !== "" ? page.liveInk.model : page.keptInk.model
    readonly property string printerFirmware: page.asked === "answered" ? page.liveInk.firmware : ""
    property bool gathered: false
    property bool cupsUp: true
    // T-0243: what the service would not answer although it runs, a word for each list: printers · queue · find · sent ·
    // all (the read itself broke off). A list that could not be read is empty here, and empty is not "none".
    property var unread: ({})
    readonly property bool listKnown: page.gathered && page.cupsUp && !page.unread.printers
    readonly property bool queueKnown: page.gathered && page.cupsUp && !page.unread.queue
    readonly property bool findKnown: page.gathered && page.cupsUp && !page.unread.find
    property string defaultPrinter: ""
    property string lastError: ""

    // Ship Audit M-22: cups-browsed is intentionally disabled by default (UDP 631 / mDNS listener).
    // Read honestly from systemd on every gather(), never auto-enabled.
    property bool browsedKnown: false
    property bool browsedInstalled: false
    property bool browsedActive: false
    property string browsedEnabled: ""
    property string browsedNote: ""

    property string focusPrinter: ""
    readonly property string subject: page.focusPrinter !== ""
                                      ? page.focusPrinter : page.defaultPrinter
    // the subject's own entry (null while it is not in the list, or nothing is chosen)
    readonly property var subjectPrinter: {
        for (let i = 0; i < page.printers.length; i++)
            if (page.printers[i].name === page.subject) return page.printers[i];
        return null;
    }

    // ── audit-0908 · TRK-3975 · read the printer, not the store ─────────
    //
    // These three were `SettingsStore.stringValue("print_paper", …)` and so
    // on: ONE global value each, for a control whose write is per-printer
    // (`lpoptions -p <subject> -o media=…`). Nothing anywhere in the tree
    // reads those keys back — a grep for `print_paper` across the shell,
    // /usr/local/bin and ~/.config/hypr on the owner's machine finds only
    // this file writing it — so the card showed the LAST CHOICE MADE ON ANY
    // PRINTER while writing to whichever printer happened to be focused.
    // Focus a second printer and the highlighted paper size does not change,
    // but the machine it applies to does.
    //
    // CUPS already stores this correctly, per queue, in the user's own
    // `~/.cups/lpoptions`, and `lpoptions -p <queue>` prints it back. So CUPS
    // is the source of truth now and this page reads it, which makes the card
    // per-printer in the same motion — the highlighted segment is what THAT
    // printer will do, because it was read off that printer.
    //
    // Nothing is selected until the read-back lands. A default of "Letter"
    // when we have not looked yet is the same lie as a static "Automatic" was
    // on the fan control: it claims to report a machine we have not asked.
    property string paper: ""
    property int duplexState: -1          // -1 unknown, 0 one-sided, 1 two-sided
    property string quality: ""
    readonly property bool duplex: page.duplexState === 1
    property bool optionsRead: false
    property bool optionsBad: false       // the last read of them failed: nothing is chosen and nothing can be changed
    property string optionsMedia: ""      // the size as the service spells it ("" it names none)
    readonly property string optionsWord: page.optionsBad ? qsTr("This printer's setting could not be read") : qsTr("Reading this printer's setting…")

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.nowMs = Date.now();
        page.gather();
    }

    Component.onCompleted: page.gather()

    // Re-read whenever the card's subject changes — that is exactly the case
    // the old code got wrong.
    onSubjectChanged: {
        page.readOptions();
        if (!page.gathering)
            page.readSubject();         // another printer is picked: it is asked at once
    }

    function readOptions() {
        page.optionsRead = false;
        page.optionsBad = false;
        page.paper = "";
        page.quality = "";
        page.duplexState = -1;
        if (page.subject === "" || optionsProc.running)
            return;
        optionsProc.who = page.subject;
        optionsProc.command = ["lpoptions", "-p", page.subject];
        optionsProc.running = true;
    }

    // `lpoptions -p X` prints one line of `key=value` pairs, values sometimes
    // quoted. Only the three this card owns are read; everything else on the
    // queue is left alone, because this page did not set it and must not
    // pretend to own it.
    Process {
        id: optionsProc
        running: false
        property string who: ""
        stdout: StdioCollector { id: optionsOut }
        // judged when it has ended, by its exit too: a read that failed is not "one side, no size"
        function take() {
                var t = String(optionsOut.text);
                function opt(name) {
                    var m = t.match(new RegExp("(?:^|\\s)" + name
                                               + "=(?:'([^']*)'|\"([^\"]*)\"|(\\S+))"));
                    if (!m)
                        return "";
                    return String(m[1] !== undefined ? m[1]
                                  : (m[2] !== undefined ? m[2] : m[3]));
                }
                var media = opt("media");
                // CUPS spells the sizes na_letter_8.5x11in / iso_a4_… as well
                // as the plain names, depending on the driver.
                page.paper = /a4/i.test(media) ? "A4"
                           : (/legal/i.test(media) ? "Legal"
                              : (/letter/i.test(media) ? "Letter" : ""));
                var sides = opt("sides");
                page.duplexState = sides === "" ? -1
                                 : (sides.indexOf("two-sided") === 0 ? 1 : 0);
                var q = opt("print-quality");
                page.quality = /^[345]$/.test(q) ? q : "";
                page.optionsMedia = media;
                page.optionsRead = true;
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Printers: lpoptions — " + m);
            }
        }
        onExited: function (code) {
            page.track(code, qsTr("Could not read that printer's options."));
            // another printer was picked while this one was being read: that one is read now, this answer is not its
            if (optionsProc.who !== page.subject) Qt.callLater(page.readOptions);
            else if (code === 0) optionsProc.take();
            else page.optionsBad = true;
        }
    }

    // one printer's answer (the service's copy or the printer's own), as rows this page reads:
    //   N the printer that was asked · M name level colours · T time the levels were told · R state reasons ·
    //   K model|firmware value · Y paper trays · W how the printer itself took the question
    readonly property string inkAwk: `awk '
                  function v() { sub(/^[^=]*= */, ""); return $0 }
                  /^[ \\t]*marker-names \\(/ { names = v() }
                  /^[ \\t]*marker-levels \\(/ { levels = v() }
                  /^[ \\t]*marker-colors \\(/ { colors = v() }
                  /^[ \\t]*marker-change-time \\(/ { printf "T\\t%s\\n", v() }
                  /^[ \\t]*printer-state-reasons \\(/ { printf "R\\t%s\\n", v() }
                  /^[ \\t]*printer-make-and-model \\(/ { printf "K\\tmodel\\t%s\\n", v() }
                  /^[ \\t]*printer-firmware-string-version \\(/ { printf "K\\tfirmware\\t%s\\n", v() }
                  /^[ \\t]*printer-input-tray \\(/ { printf "Y\\t%s\\n", v() }
                  END {
                    if (names == "" || levels == "") exit
                    n=split(names, N, ","); l=split(levels, L, ","); split(colors, C, ",")
                    for (i=1; i<=n && i<=l; i++) {
                      gsub(/^ +| +$/, "", N[i]); gsub(/^ +| +$/, "", L[i]); gsub(/^ +| +$/, "", C[i])
                      printf "M\\t%s\\t%s\\t%s\\n", N[i], L[i], C[i]
                    }
                  }'`
    function inkRead(text) {
        var r = { who: "", list: [], time: 0, reasons: [], model: "", firmware: "", trays: [], word: "" };
        String(text).split("\n").forEach(function (line) {
            var f = line.split("\t");
            if (f.length < 2)
                return;
            if (f[0] === "N") {
                r.who = f.slice(1).join("\t");
            } else if (f[0] === "M") {
                var lv = parseInt(f[2], 10);
                // the colours the printer gives that ink: one ("#00FFFF"), several in one value when one cartridge
                // holds several ("#00FFFF#FF00FF#FFFF00"), none when it does not say
                var cols = String(f[3] || "").match(/#[0-9a-fA-F]{6}/g) || [];
                r.list.push({ name: f[1], level: isNaN(lv) ? -1 : lv, colour: cols.length === 1 ? cols[0] : "", colours: cols });
            } else if (f[0] === "T") {
                r.time = parseInt(f[1], 10) || 0;
            } else if (f[0] === "R") {
                r.reasons = f[1].split(",").map(function (k) { return k.trim(); }).filter(function (k) { return k !== "" && k !== "none"; });
            } else if (f[0] === "K" && f.length > 2) {
                if (f[1] === "model") r.model = f[2].trim();
                else if (f[1] === "firmware") r.firmware = f[2].trim();
            } else if (f[0] === "Y") {
                // one paper tray after another, each with its level: 0 empty, a number, -3 some, -2 or -1 it does not say
                // (as a share of what it holds where it gives both; a count without that is only "some")
                r.trays = f[1].split(/;,|;$/).filter(function (t) { return /(^|;)level=-?\d+/.test(t); }).map(function (t) {
                    var level = parseInt(/(?:^|;)level=(-?\d+)/.exec(t)[1], 10);
                    var room = /(?:^|;)maxcapacity=(-?\d+)/.exec(t);
                    var most = room ? parseInt(room[1], 10) : -2;
                    return level <= 0 ? level : most > 0 ? Math.max(1, Math.min(100, Math.round(level * 100 / most))) : -3;
                });
            } else if (f[0] === "W") {
                r.word = f[1].trim();
            }
        });
        return r;
    }
    // The two questions, each to ONE printer, whose name is the script's only argument and its first row back.
    // KEPT: the printing service's copy. LIVE: the printer itself. Read only (Get-Printer-Attributes, the question the
    // service asks it too). Only a printer the service reaches over the network by IPP is asked: set up by address, or
    // by name (found again by its id on the local network). A raw-port or LPD printer is tried at the usual IPP place
    // and, with no answer there, counts as not reachable this way: only a printer known to speak IPP is called silent.
    readonly property string keptScript: `
            who=$1; t=/usr/share/cups/ipptool/get-printer-attributes.test
            printf 'N\\t%s\\n' "$who"
            { [ -n "$who" ] && command -v ipptool >/dev/null 2>&1 && [ -r "$t" ]; } || exit 0
            out=$(ipptool -tv "ipp://localhost/printers/$who" "$t" </dev/null 2>/dev/null)
            case "$out" in *successful-ok*) printf 'W\\tread\\n' ;; esac
            printf '%s\\n' "$out" | ${page.inkAwk}
        `
    readonly property string liveScript: `
            who=$1; t=/usr/share/cups/ipptool/get-printer-attributes.test
            printf 'N\\t%s\\n' "$who"
            { [ -n "$who" ] && command -v ipptool >/dev/null 2>&1 && [ -r "$t" ]; } || { printf 'W\\tapart\\n'; exit 0; }
            dev=$(lpstat -v "$who" 2>/dev/null | sed -n 's/^device for [^:]*: *//p' | head -n1)
            sure=1; uri=
            case "$dev" in
              ipp://*|ipps://*) uri=$dev ;;
              dnssd://*._ipp._tcp.*|dnssd://*._ipps._tcp.*)
                id=$(printf '%s' "$dev" | sed -n 's/.*[?&]uuid=\\([0-9A-Fa-f-]*\\).*/\\1/p')
                if [ -n "$id" ] && command -v ippfind >/dev/null 2>&1; then
                  uri=$(timeout -k 1 4 ippfind -T 3 --txt-uuid "$id" --print 2>/dev/null | head -n1)
                fi ;;
              socket://*|lpd://*) h=\${dev#*://}; h=\${h%%[:/?]*}; sure=0; [ -n "$h" ] && uri="ipp://$h/ipp/print" ;;
              *) printf 'W\\tapart\\n'; exit 0 ;;
            esac
            out=
            [ -n "$uri" ] && out=$(timeout -k 1 5 ipptool -T 3 -tv "$uri" "$t" </dev/null 2>/dev/null)
            case "$out" in
              *successful-ok*) printf 'W\\tanswered\\n'; printf '%s\\n' "$out" | ${page.inkAwk} ;;
              *) if [ "$sure" = 1 ]; then printf 'W\\tsilent\\n'; else printf 'W\\tapart\\n'; fi ;;
            esac
        `
    // one question that is out: it knows the printer it asks and its number, and neither changes while it lives
    Component {
        id: readerC
        Process {
            id: rd
            property string who: ""
            property int serial: 0
            property string part: ""            // "kept" or "live"
            property bool dropped: false        // a newer question replaced it: whatever it still says is not read
            stdout: StdioCollector {
                onStreamFinished: {
                    if (!rd.dropped)
                        page.heard(rd, String(this.text));
                    Qt.callLater(rd.destroy);
                }
            }
        }
    }
    // Ask the picked printer. Every question that is still out is dropped first, so a late answer cannot land.
    function readSubject() {
        var who = page.subject;
        page.readSerial += 1;
        var out = page.readers;
        page.readers = [];
        for (var i = 0; i < out.length; ++i) {
            out[i].dropped = true;
            out[i].running = false;
        }
        // nothing of the printer before, from this moment; and nothing at all of a printer that cannot be asked
        // (none picked, the service is down, or it is no longer in the service's list)
        var can = who !== "" && page.gathered && page.cupsUp && page.subjectPrinter !== null;
        if (page.reading.who !== who || !can)
            page.reading = page.blank(who);
        if (!can)
            return;
        if (page.reading.asked === "") {
            var r = page.reading;
            page.reading = { who: r.who, kept: r.kept, live: r.live, asked: "asking", at: r.at };
        }
        var kept = readerC.createObject(page, { who: who, serial: page.readSerial, part: "kept", command: ["sh", "-c", page.keptScript, "sh", who] });
        var live = readerC.createObject(page, { who: who, serial: page.readSerial, part: "live", command: ["sh", "-c", page.liveScript, "sh", who] });
        page.readers = [kept, live];
        for (var j = 0; j < page.readers.length; ++j)
            page.readers[j].running = true;
    }
    // An answer came back. It is taken only when it is to the newest question, for the printer that is picked now, and
    // names that same printer itself.
    function heard(rd, text) {
        page.readers = page.readers.filter(function (o) { return o !== rd; });
        var got = page.inkRead(text);
        if (rd.serial !== page.readSerial || rd.who !== page.subject || got.who !== rd.who)
            return;
        var now = page.reading.who === rd.who ? page.reading : page.blank(rd.who);
        if (rd.part === "kept")
            page.reading = { who: rd.who, kept: got, live: now.live, asked: now.asked, at: Date.now() };
        else
            page.reading = { who: rd.who, kept: now.kept, live: got, asked: got.word === "answered" || got.word === "silent" ? got.word : "apart", at: now.at };
    }
    // ── what is wrong, first (T-0144) ────────────────────────────────────────────────────────────
    // The printer's own state words (IPP printer-state-reasons), in plain words with what to do. From the printer
    // itself when it answered; from the service's copy otherwise, and then only what the service knows now: its copy
    // of paper and ink states is as old as the kept levels, and is not shown as today's once that is over a day.
    // (say: the plain sentence · todo: what to do about it)
    function faultWords(k) {
        if (/^media-(empty|needed)$/.test(k)) return { kind: "paper", bad: true, say: qsTr("Out of paper"), todo: qsTr("Put paper in the tray") };
        if (k === "media-jam") return { kind: "jam", bad: true, say: qsTr("Paper is jammed"), todo: qsTr("Open the printer and take the paper out") };
        if (k === "media-low") return { kind: "paperlow", bad: false, say: qsTr("Paper is running low"), todo: qsTr("Add paper soon") };
        if (/^(cover|door|interlock)-open$/.test(k)) return { kind: "cover", bad: true, say: qsTr("A cover is open"), todo: qsTr("Close it and printing goes on") };
        if (/^(toner|marker-supply)-empty$/.test(k)) return { kind: "ink", bad: true, say: qsTr("Out of ink"), todo: qsTr("Change the empty cartridge") };
        if (/^(toner|marker-supply)-low$/.test(k)) return { kind: "ink", bad: false, say: qsTr("Ink is low"), todo: qsTr("Worth ordering a replacement") };
        if (k === "marker-waste-full") return { kind: "waste", bad: true, say: qsTr("The waste ink tank is full"), todo: qsTr("The maker's service changes it") };
        if (k === "marker-waste-almost-full") return { kind: "waste", bad: false, say: qsTr("The waste ink tank is almost full"), todo: qsTr("The maker's service changes it") };
        if (k === "input-tray-missing") return { kind: "tray", bad: true, say: qsTr("The paper tray is out"), todo: qsTr("Push the tray back in") };
        if (/^output-(area|tray)-full$/.test(k)) return { kind: "out", bad: true, say: qsTr("The output tray is full"), todo: qsTr("Take the printed pages out") };
        // these the printing service knows itself, now: they are never an old copy
        if (/^(offline|connecting-to-device|timed-out|shutdown)$/.test(k)) return { kind: "offline", bad: true, now: true, say: qsTr("The printer does not answer"), todo: qsTr("Check that it is on and on the same network") };
        if (/^(paused|moving-to-paused)$/.test(k)) return { kind: "paused", bad: false, now: true, say: qsTr("Printing is paused"), todo: qsTr("Resume it below") };
        return null;
    }
    // the paper trays, as the printer counts them (from its own answer; a kept copy only while it is not old)
    readonly property var trays: page.asked === "answered" ? (page.liveInk.trays || []) : page.inkOld ? [] : (page.keptInk.trays || [])
    readonly property bool trayEmpty: page.trays.some(function (l) { return l === 0; }) && !page.trays.some(function (l) { return l > 0 || l === -3; })
    readonly property int trayMost: page.trays.reduce(function (t, l) { return Math.max(t, l); }, -9)
    // Everything that is wrong with the picked printer, the worst first. Three voices are JOINED, none replaces another:
    //   1. the printing service's list: its queue is paused, or takes no jobs;
    //   2. the service's own state words. What it knows itself, now (paused, cannot reach the printer, its own errors)
    //      always counts. Its copy of the printer's paper, ink and covers is only as new as its last talk with the
    //      printer: it counts while it is not a day old, and gives way to the printer's own answer when there is one;
    //   3. the printer's own state words, when it answered.
    // Every word is shown, none hidden. How loud: -error is wrong (red), -warning is warm (copper), -report is a note,
    // unless it is a thing that stops printing (no paper, a jam, an open cover): that stays warm. A word this page
    // has no plain sentence for is shown as the printer's own words. The printing service's working notes (cups-…) are
    // not the printer's words and are left out unless they are an error.
    readonly property var faults: {
        var out = [], seen = {};
        var add = function (kind, level, title, todo) {
            if (seen[kind]) return;
            seen[kind] = true;
            out.push({ kind: kind, level: level, title: title, todo: todo });
        };
        var p = page.subjectPrinter;
        if (!page.gathered || !page.cupsUp || page.subject === "" || !p)
            return out;
        var live = page.asked === "answered";
        if (p.state === "paused")
            add("paused", "warn", qsTr("Printing is paused"), qsTr("Resume it below"));
        if (p.accepting === false)
            add("refusing", "warn", qsTr("Not accepting jobs"), qsTr("Advanced printer setup below can switch that back on"));
        var words = page.keptInk.reasons.map(function (r) { return [r, true]; }).concat(live ? page.liveInk.reasons.map(function (r) { return [r, false]; }) : []);
        for (var i = 0; i < words.length; ++i) {
            var m = /^(.*?)(-error|-warning|-report)?$/.exec(words[i][0]), service = words[i][1];
            var k = m[1], sev = m[2] || "";
            var w = page.faultWords(k);
            var own = w ? w.now === true : /^cups-/.test(k);           // the service's own knowledge, not its copy of the printer's
            if (service && !own && (live || page.inkOld))
                continue;
            if (w && w.kind === "offline" && service && live) {
                // the service cannot reach it, yet it answered this page just now: said as exactly that
                add("unreached", sev === "-error" || sev === "" ? "bad" : "warn", qsTr("The printing service cannot reach it"), qsTr("Switch the printer off and on again"));
            } else if (w) {
                add(w.kind, sev === "-error" ? "bad" : sev === "-warning" ? "warn" : sev === "-report" ? (w.bad ? "warn" : "note") : w.bad ? "bad" : "warn", w.say, w.todo);
            } else {
                var level = sev === "-error" ? "bad" : sev === "-warning" ? "warn" : "note";
                if (/^cups-/.test(k) && level !== "bad")
                    continue;
                var words_ = k.replace(/-/g, " ");
                add(k, level, words_.charAt(0).toUpperCase() + words_.slice(1), qsTr("The printer reports a problem"));
            }
        }
        if (page.trayEmpty)
            add("paper", "warn", qsTr("Out of paper"), qsTr("Put paper in the tray"));
        if (page.asked === "silent")
            add("offline", "warn", qsTr("The printer does not answer"), qsTr("Check that it is on and on the same network"));
        if (page.lowestInk >= 0 && page.lowestInk <= 10 && !page.inkOld)
            add("ink", "warn", qsTr("Ink is low"), qsTr("Worth ordering a replacement"));
        var of = function (level) { return out.filter(function (f) { return f.level === level; }); };
        return of("bad").concat(of("warn"), of("note"));
    }
    // what is wrong (red or warm) leads; a note is a quiet pill
    readonly property var loud: page.faults.filter(function (f) { return f.level !== "note"; })
    readonly property var notes: page.faults.filter(function (f) { return f.level === "note"; })
    // What is wrong with a printer, the worst first, or null. The stage and the printer's row both read THIS, so they
    // cannot say two things. Only the picked printer has a reading; of another one the page knows its row's state.
    function lead(name) { return name !== "" && name === page.subject && page.loud.length > 0 ? page.loud[0] : null; }
    readonly property string subjectLabel: page.subjectPrinter && String(page.subjectPrinter.info || "") !== "" ? page.subjectPrinter.info : page.subject

    property bool gatherAgain: false
    function gather() {
        if (collector.running) { page.gatherAgain = true; return; }     // what it is reading now may be older than the change
        collector.running = true;
    }

    Process {
        id: collector
        running: false
        command: ["sh", "-c", `
            # Ship Audit M-22: report cups-browsed.service honestly even if CUPS is stopped
            if command -v systemctl >/dev/null 2>&1; then
              if systemctl list-unit-files --no-legend --no-pager cups-browsed.service 2>/dev/null \
                 | awk '{print $1}' | grep -qx 'cups-browsed.service'; then
                ba=$(systemctl is-active cups-browsed.service 2>/dev/null || true)
                be=$(systemctl is-enabled cups-browsed.service 2>/dev/null || true)
                printf 'B\tinstalled\t%s\t%s\n' "$ba" "$be"
              else
                printf 'B\tmissing\tinactive\tnot-found\n'
              fi
            else
              printf 'B\tunknown\tunknown\tunknown\n'
            fi

            if ! command -v lpstat >/dev/null 2>&1; then
              printf 'X\tnocups\n'; exit 0
            fi
            up=$(LC_ALL=C.UTF-8 lpstat -r 2>/dev/null) || { printf 'X\tnotrunning\n'; exit 0; }
            # an answer that is none (T-0243): nothing is known then, and nothing is listed from it
            case "$up" in *"scheduler is running"*) ;; *"not running"*) printf 'X\tnotrunning\n'; exit 0 ;;
              *) printf 'E\tprinters\nE\tqueue\nE\tsent\nE\tfind\n'; exit 0 ;; esac

            # default destination (the words below are read in English: in another language they matched nothing)
            def=$(LC_ALL=C.UTF-8 lpstat -d 2>/dev/null | sed -n 's/^system default destination: //p')
            printf 'F\t%s\n' "$def"

            # printers: name, state word, and the reason line CUPS gives
            all=$(LC_ALL=C.UTF-8 lpstat -p 2>&1); code=$?
            case "$code:$all" in *"No destinations"*|0:|0:"printer "*) ;; *) printf 'E\tprinters\n' ;; esac
            printf '%s\n' "$all" | while IFS= read -r line; do
              case "$line" in
                printer\\ *)
                  name=$(printf '%s' "$line" | awk '{print $2}')
                  if printf '%s' "$line" | grep -q 'is idle'; then st=idle
                  elif printf '%s' "$line" | grep -q 'now printing'; then st=printing
                  elif printf '%s' "$line" | grep -q 'disabled'; then st=paused
                  else st=unknown; fi
                  why=$(printf '%s' "$line" | sed -n 's/.* - //p')
                  info=$(LC_ALL=C.UTF-8 lpstat -l -p "$name" 2>/dev/null | sed -n 's/^\\s*Description: //p' | head -n1)
                  loc=$(LC_ALL=C.UTF-8 lpstat -l -p "$name" 2>/dev/null | sed -n 's/^\\s*Location: //p' | head -n1)
                  acc=$(LC_ALL=C.UTF-8 lpstat -a "$name" 2>/dev/null | grep -c 'accepting requests')
                  printf 'P\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$st" "$why" "$info" "$loc" "$acc"
                  ;;
              esac
            done

            # the queue
            jobs=$(lpstat -o 2>/dev/null) || printf 'E\tqueue\n'
            # a job is "printer-number": a line that is none means the answer is no list, and nothing in it can be cancelled
            if printf '%s\n' "$jobs" | awk 'NF && $1 !~ /-[0-9]+$/ { bad = 1 } END { exit !bad }'; then jobs=; printf 'E\tqueue\n'; fi
            printf '%s\n' "$jobs" | while IFS= read -r j; do
              [ -n "$j" ] || continue
              id=$(printf '%s' "$j" | awk '{print $1}')
              usr=$(printf '%s' "$j" | awk '{print $2}')
              sz=$(printf '%s' "$j" | awk '{print $3}')
              when=$(printf '%s' "$j" | awk '{ $1 = $2 = $3 = ""; sub(/^ +/, ""); print }')
              pr=$(printf '%s' "$id" | sed 's/-[0-9]*$//')
              printf 'J\t%s\t%s\t%s\t%s\t%s\n' "$id" "$pr" "$usr" "$sz" "$when"
            done

            # what was sent to print before (T-0243): the jobs the service still holds in its books, with the time of each
            sent=$(LC_ALL=C.UTF-8 lpstat -W completed -o 2>/dev/null) || printf 'E\tsent\n'
            printf '%s\n' "$sent" | awk 'NF >= 8 { print "H\t" $1 "\t" $3 "\t" $(NF-3) " " $(NF-2) " " $NF " " $(NF-1) }'

            # devices we could add that are not set up yet
            if command -v lpinfo >/dev/null 2>&1; then
              existing=$(lpstat -v 2>/dev/null | sed -n 's/.*: //p')
              found=$(lpinfo -l -v 2>/dev/null) || printf 'E\tfind\n'
              printf '%s\n' "$found" | awk '
                  function val() { sub(/^[^=]*= ?/, ""); gsub(/\\t/, " "); return $0 }
                  function done_() { if (u != "") printf "%s\\t%s\\t%s\\t%s\\n", u, c, i, m; u = c = i = m = "" }
                  /^Device: uri = /        { done_(); u = val(); next }
                  /^ +class = /            { c = val(); next }
                  /^ +info = /             { i = val(); next }
                  /^ +make-and-model = /   { m = val(); next }
                  END { done_() }' \\
              | while IFS= read -r d; do
                uri=$(printf '%s' "$d" | cut -f1)
                case "$(printf '%s' "$d" | cut -f2)" in direct|network) ;; *) continue;; esac
                case "$uri" in *"://"*) ;; *) continue;; esac
                printf '%s\n' "$existing" | grep -qxF "$uri" && continue
                printf 'D\t%s\n' "$d"
              done
            else
              printf 'E\tfind\n'
            fi
            printf 'Z\tend\n'
        `]
        onRunningChanged: if (!collector.running && page.gatherAgain) { page.gatherAgain = false; Qt.callLater(page.gather); }

        stdout: StdioCollector {
            onStreamFinished: {
                var P = [], J = [], D = [];
                var def = "";
                var up = true, ended = false, bad = {}, H = [];
                let bKnown = false, bInst = false, bAct = false, bEn = "";
                var lines = String(this.text).split("\n");

                for (var i = 0; i < lines.length; ++i) {
                    var f = lines[i].split("\t");
                    if (f.length < 2)
                        continue;
                    switch (f[0]) {
                    case "B": {
                        const present = String(f[1] || "").trim();
                        const actState = String(f[2] || "").trim();
                        const enState = String(f[3] || "").trim();
                        bKnown = present !== "unknown";
                        bInst = present === "installed";
                        bAct = actState === "active" || actState === "activating";
                        bEn = enState;
                        break;
                    }
                    case "X":
                        up = false;
                        page.lastError = f[1] === "nocups"
                            ? "The CUPS client tools are not installed."
                            : "The CUPS service is not running.";
                        break;
                    case "Z":
                        ended = true;
                        break;
                    case "E":
                        bad[f[1]] = true;
                        break;
                    case "H": {
                        const at = page.atOf(f[3]);
                        if (!isNaN(at)) H.push({ id: f[1], printer: String(f[1]).replace(/-\d+$/, ""), size: page.humanBytes(f[2]), at: at });
                        break;
                    }
                    case "F":
                        def = (f[1] || "").trim();
                        break;
                    case "P":
                        P.push({ name: f[1], state: f[2], why: (f[3] || "").trim(),
                                 info: (f[4] || "").trim(), location: (f[5] || "").trim(),
                                 accepting: String(f[6]).trim() !== "0" });
                        break;
                    case "J":
                        J.push({ id: f[1], printer: f[2], user: f[3],
                                 size: page.humanBytes(f[4]), at: page.atOf(f[5]), when: (f[5] || "").trim() });
                        break;
                    case "D":
                        D.push({ uri: f[1], kind: (f[2] || "").trim(), info: (f[3] || "").trim(), model: (f[4] || "").trim() });
                        break;
                    }
                }

                if (up && !ended)               // it broke off on the way: no list of it is complete
                    bad = { printers: true, queue: true, sent: true, find: true };
                page.unread = bad;
                page.sent = H.sort(function (a, b) { return b.at - a.at; });
                page.browsedKnown = bKnown;
                page.browsedInstalled = bInst;
                page.browsedActive = bAct;
                page.browsedEnabled = bEn;
                page.gathering = true;              // the picked printer may change in these lines: it is asked once, below
                page.cupsUp = up;
                if (up)
                    page.lastError = "";
                page.defaultPrinter = def;
                page.printers = P;
                page.jobs = J;
                page.candidates = page.unique(D);
                page.gathered = true;
                page.gathering = false;
                // then the picked printer, once for this read of the service
                page.readSubject();
            }
        }

        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Printers: gather — " + m);
            }
        }
    }

    // Opt-in toggle for cups-browsed.service via Polkit (Ship Audit M-22).
    // Never auto-enabled; user-initiated only.
    Process {
        id: browsedProc
        running: false
        property bool targetEnable: false
        stderr: StdioCollector { id: browsedErr }
        onExited: function (code) {
            const err = String(browsedErr.text || "").trim().split("\n")[0] || "";
            if (code === 0) {
                page.browsedNote = browsedProc.targetEnable
                    ? qsTr("Network printer auto-discovery is now active.")
                    : qsTr("Network printer auto-discovery is off.");
            } else if (code === 124 || code === 137) {
                page.browsedNote = qsTr("Timed out waiting for administrator approval.");
            } else if (code === 126 || code === 127) {
                page.browsedNote = qsTr("Administrator approval was cancelled or unavailable.");
            } else {
                page.browsedNote = err !== ""
                    ? qsTr("Could not change cups-browsed: %1").arg(err)
                    : qsTr("Could not change cups-browsed (error %1).").arg(code);
            }
            page.gather();
        }
    }

    function setBrowsed(enable) {
        if (browsedProc.running || !page.browsedInstalled)
            return;
        page.browsedNote = "";
        browsedProc.targetEnable = !!enable;
        browsedProc.command = [
            "env", page.rootPath, "timeout", "-k", "5", "60",
            "/usr/bin/pkexec", "systemctl",
            enable ? "enable" : "disable", "--now", "cups-browsed.service"
        ];
        browsedProc.running = true;
    }

    property string busyTag: ""
    property bool actFailed: false
    readonly property string doneWord: page.actFailed ? qsTr("Did not work") : qsTr("Done")

    Process {
        id: actor
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.lastError = page.plainError(m);
                    console.warn("Printers: " + m);
                }
            }
        }
        onRunningChanged: {
            if (actor.running)
                return;
            Qt.callLater(function () { page.busyTag = ""; });      // after the exit has been judged: the button says how it went
            page.gather();
            // TRK-3975: read the queue back after every action. `lpoptions`
            // is what these controls write to, so it is what says whether the
            // write landed — the card must never show a value only because
            // this page believes it wrote it.
            page.readOptions();
        }
        onExited: function (code) { page.actFailed = code !== 0; page.track(code, qsTr("The printer command did not work.")); }
    }

    function act(tag, argv) {
        if (actor.running)
            return;
        page.lastError = "";
        page.busyTag = tag;
        page.actFailed = true;                   // until it ends well (a command that cannot even start says nothing)
        actor.command = argv;
        actor.running = true;
    }

    // ── adding, with or without a driver ────────────────────────────────
    // A printer that speaks IPP needs no driver (-m everywhere asks it what it can do). One on a plain USB, socket or LPD
    // address can not be asked, and Add did nothing for it: those get a driver that is already on this computer.
    function driverless(uri) { return /^(ipps?:|dnssd:.*\._ipps?\._tcp)/i.test(String(uri)); }
    // The name to show. CUPS gives one; if not, a network printer is named by its host ("canon-mf"): the last word of an
    // IPP Everywhere address is the service ("print", "ipp"). A USB printer is its make and model.
    function candName(c) {
        if (c.info && !/^unknown$/i.test(c.info)) return c.info;
        var rest = String(c.uri).split("?")[0].replace(/^[a-z]+:\/\//, "");
        var parts = rest.split("/").filter(function (x) { return x !== ""; });
        var name = c.kind === "direct" ? parts.join(" ")
                 : (parts.length > 0 ? parts[0].replace(/:\d+$/, "").replace(/\.local\.?$/, "").replace(/\._[a-z-]+\._(tcp|udp)$/, "") : rest);
        try { name = decodeURIComponent(name); } catch (e) { /* keep it as written */ }
        return String(name).trim();
    }
    // lpadmin -p with a name that is taken changes THAT printer, so a second one of the same model gets a number
    function queueName(c) {
        var base = page.candName(c).replace(/[^A-Za-z0-9_-]+/g, "_").replace(/^[_-]+|_+$/g, "").slice(0, 40) || "Printer", name = base;
        var taken = page.printers.map(function (p) { return p.name.toLowerCase(); });
        for (let n = 2; taken.indexOf(name.toLowerCase()) >= 0; ++n) name = base + "_" + n;
        return name;
    }
    // One printer on a USB cable is found twice when ipp-usb serves it: by its USB address, and driverless as "… (USB)".
    // Only the second one can be used while ipp-usb holds the cable.
    function unique(list) {
        var key = function (t) { return String(t).toLowerCase().replace(/\(usb\)|series|[^a-z0-9]/g, ""); };
        var served = list.filter(function (c) { return page.driverless(c.uri) && /\(usb\)/i.test(page.candName(c)); }).map(function (c) { return key(page.candName(c)); });
        return list.filter(function (c) { return !(/^usb:/.test(c.uri) && served.indexOf(key(page.candName(c))) >= 0); });
    }
    function plainError(m) {
        if (/forbidden|not.authorized|unauthorized|password for /i.test(m))
            return qsTr("Changing printers needs an administrator account. Nothing was changed.");
        if (/client-error-not-possible|unable to (connect|open)|unreachable|timed? ?out/i.test(m))
            return qsTr("The printer did not answer. Check that it is switched on and connected.");
        return m;
    }
    property string driverFor: ""          // the address whose drivers are listed
    property var drivers: []
    property bool driversRead: false
    function addPrinter(c) {
        if (page.driverless(c.uri)) {
            page.act("add-" + c.uri, ["lpadmin", "-p", page.queueName(c), "-D", page.candName(c), "-E", "-v", c.uri, "-m", "everywhere"]);
            return;
        }
        if (driverProc.running) return;
        page.driverFor = page.driverFor === c.uri ? "" : c.uri;
        page.drivers = [];
        page.driversRead = false;
        if (page.driverFor === "") return;
        var model = c.model && !/^unknown$/i.test(c.model) ? c.model : page.candName(c);
        driverProc.command = ["timeout", "60", "lpinfo", "--make-and-model", model, "-m"];
        driverProc.running = true;
    }
    function addWithDriver(c, d) {
        page.act("add-" + c.uri, ["lpadmin", "-p", page.queueName(c), "-D", page.candName(c), "-E", "-v", c.uri, "-m", d.ppd]);
        page.driverFor = "";
    }
    Process {
        id: driverProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var out = String(this.text).split("\n").map(function (l) {
                    var at = l.indexOf(" ");
                    return at > 0 ? { ppd: l.slice(0, at), name: l.slice(at + 1).trim() } : null;
                }).filter(function (d) { return d !== null && d.ppd !== "everywhere"; });
                // the maker's or the database's own first choice on top, the "expert" and "simplified" twins below
                var rank = function (d) { return /recommended/i.test(d.name) ? 0 : /\/(expert|simple)$/i.test(d.ppd) || /simplified/i.test(d.name) ? 2 : 1; };
                page.drivers = out.map(function (d, i) { return [rank(d), i, d]; }).sort(function (a, b) { return a[0] - b[0] || a[1] - b[1]; })
                                  .map(function (x) { return x[2]; }).slice(0, 8);
                page.driversRead = true;
            }
        }
    }

    // ── scanners ────────────────────────────────────────────────────────
    // Looked for when the page opens and on Search, on its own: SANE asks the network and takes several seconds.
    property var scanners: []
    property string scanState: "looking"       // looking | ready | missing | failed
    property bool canScan: false               // Document Scanner is installed
    property bool canAdvanced: false           // system-config-printer is installed
    function findScanners() { if (!scanProc.running) { page.scanState = "looking"; scanProc.running = true; } }
    // One scanner answers through several drivers. eSCL (driverless) is the one that works most often, then the maker's own,
    // then WSD. A webcam is a "scanner" to SANE as well (v4l), and is left out.
    function scannerList(text) {
        var rank = function (id) { return /^airscan:e/.test(id) || /^escl:/.test(id) ? 0 : /^airscan:w/.test(id) ? 2 : 1; };
        var best = {}, order = [];
        String(text).split("\n").forEach(function (line) {
            var f = line.split("\t");
            if (f.length < 4 || /^(v4l|test):?/.test(f[0])) return;
            var generic = /^(escl|wsd|noname|unknown)?$/i.test(f[1].trim());
            var name = generic || f[2].toLowerCase().indexOf(f[1].trim().toLowerCase()) === 0 ? f[2].trim() : f[1].trim() + " " + f[2].trim();
            var key = name.toLowerCase().replace(/hewlett-packard/, "hp").replace(/series|[^a-z0-9]/g, "");
            var row = { id: f[0], name: name || f[0], network: /ip=|^airscan:|^escl:|net[;:]/.test(f[0] + " " + f[3]) };
            if (!best[key]) order.push(key);
            if (!best[key] || rank(row.id) < rank(best[key].id)) best[key] = row;
        });
        return order.map(function (k) { return best[k]; });
    }
    Process {
        id: scanProc
        running: true
        command: ["sh", "-c", 'command -v simple-scan >/dev/null 2>&1 && echo "#scan"; command -v system-config-printer >/dev/null 2>&1 && echo "#advanced"; '
            + 'command -v scanimage >/dev/null 2>&1 || { echo "#missing"; exit 0; }; '
            // scanimage loads every scanner driver, and some (HP's) abort when they cannot reach the system bus. In a sealed
            // session (its bus address points nowhere) that abort was a crash notice on the screen of whoever sat at the
            // computer. So the search runs only where the bus this session would use is really there; anywhere else it is
            // said as "did not finish". A driver that aborts all the same writes no core file.
            + 'b="${DBUS_SYSTEM_BUS_ADDRESS:-unix:path=/run/dbus/system_bus_socket}"; '
            + 'case "$b" in unix:path=*) b="${b#unix:path=}"; b="${b%%[,;]*}"; [ -S "$b" ] || { echo "#failed"; exit 0; };; esac; ulimit -c 0; '
            + 'timeout -k 2 40 scanimage -f "$(printf "%%d\\t%%v\\t%%m\\t%%t%%n")" || echo "#failed"']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text);
                page.canScan = /^#scan$/m.test(t);
                page.canAdvanced = /^#advanced$/m.test(t);
                page.scanners = page.scannerList(t);
                page.scanState = /^#missing$/m.test(t) ? "missing" : /^#failed$/m.test(t) && page.scanners.length === 0 ? "failed" : "ready";
            }
        }
        stderr: StdioCollector { onStreamFinished: { var m = String(this.text).trim(); if (m !== "") console.warn("Printers: scanimage: " + m); } }
    }
    // detached: the program stays open when Settings closes
    function openTool(argv) { Quickshell.execDetached(argv); }

    // ── what was sent to print (T-0243) ─────────────────────────────────
    property var sent: []                 // newest first: { id, printer, size, at }, from the service's own books
    readonly property int daySpan: 14
    function dayOf(ms) { var d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); }
    // "Nov 27 2026 18:27:42" and "Fri Nov 27 18:27:42 2026", as the service writes them, in the computer's own time
    function atOf(text) {
        var t = String(text || "").trim(), a = /^([A-Z][a-z]{2}) +(\d+) (\d{4}) (\d+):(\d+):(\d+)$/.exec(t);
        if (!a) { a = /^[A-Z][a-z]{2} ([A-Z][a-z]{2}) +(\d+) (\d+):(\d+):(\d+) (\d{4})$/.exec(t); if (a) a = ["", a[1], a[2], a[6], a[3], a[4], a[5]]; }
        var mon = a ? "JanFebMarAprMayJunJulAugSepOctNovDec".indexOf(a[1]) / 3 : -1;
        return mon >= 0 ? new Date(Number(a[3]), mon, Number(a[2]), Number(a[4]), Number(a[5]), Number(a[6])).getTime() : NaN;
    }
    // the moment the page speaks from (T-0243): "Yesterday", "3 h ago" and the fourteen days are said against it, never against
    // the moment they were written. It moves on with each minute, so the first one of a new day too, and when the page is shown again.
    property real nowMs: Date.now()
    readonly property int dayNow: page.dayOf(page.nowMs)
    SystemClock { id: minute; precision: SystemClock.Minutes; onDateChanged: page.nowMs = Math.max(Date.now(), minute.date.getTime()) }
    function dateOf(day) { var d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); }     // dayOf, the other way round
    function whenOf(ms) {
        if (isNaN(ms)) return "";
        var back = page.dayNow - page.dayOf(ms), t = Qt.formatTime(new Date(ms), Prefs.timeFmt);
        return back === 0 ? t : back === 1 ? qsTr("Yesterday") + " " + t : Qt.formatDate(new Date(ms), "MMM d") + ", " + t;
    }
    // the name a printer is known by here, not the queue's ("Office Laser", not "Office_Laser")
    function printerWord(q) {
        for (const p of page.printers) if (p.name === q) return p.info !== "" ? p.info : p.name;
        return String(q || "");
    }
    // fourteen days, oldest first; before the oldest job the books hold, nothing is known (they are cleared in time)
    readonly property var sentDays: {
        var today = page.dayNow, n = page.sent.length, from = n > 0 ? page.dayOf(page.sent[n - 1].at) : today + 1, out = [];
        for (var i = page.daySpan - 1; i >= 0; --i) {
            var at = page.dateOf(today - i);
            out.push({ n: 0, dom: at.getDate(), known: today - i >= from });
        }
        page.sent.forEach(function (j) { var back = today - page.dayOf(j.at); if (back >= 0 && back < page.daySpan) out[page.daySpan - 1 - back].n++; });
        return out;
    }
    function many(n) { return Number(n).toLocaleString(Qt.locale(), "f", 0); }
    readonly property int sentCount: page.sentDays.reduce(function (n, d) { return n + d.n; }, 0)
    readonly property int sentRows: Math.max(4, Math.min(12, Math.floor((page.height - 2441) / 56)))
    component Days: Item {
        id: days
        property var list: []
        readonly property int most: { var m = 1; days.list.forEach(function (d) { m = Math.max(m, d.n); }); return m; }
        readonly property int tall: 56
        readonly property real cell: days.width / Math.max(1, days.list.length)
        implicitHeight: days.tall + Theme.s3 + Theme.tMicro + Theme.s2
        Accessible.role: Accessible.StaticText
        SetHero.Rule { y: days.tall; width: parent.width; strength: 0.4 }
        Repeater {
            model: days.list
            delegate: Item {
                id: day
                required property var modelData
                required property int index
                x: day.index * days.cell; width: days.cell; height: days.implicitHeight
                SetHero.Bar {
                    visible: day.modelData.n > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.max(Theme.s3, Math.min(Theme.s6, Math.round(days.cell * 0.34)))
                    height: Math.round(Theme.s4 + (days.tall - Theme.s4 - Theme.s2) * day.modelData.n / days.most)
                    y: days.tall - height
                }
                Rectangle {
                    visible: day.modelData.n === 0 && day.modelData.known
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall - height; width: Theme.s2; height: Theme.s2; radius: width / 2
                    color: Theme.swaClear; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.28)
                }
                SetHero.Tag {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: days.tall + Theme.s3
                    text: String(day.modelData.dom); on: day.index === days.list.length - 1
                    opacity: day.modelData.known ? 1 : 0.4
                }
            }
        }
    }

    function stateText(p) {
        if (!p.accepting)
            return qsTr("Not accepting jobs");
        switch (p.state) {
        case "idle":     return qsTr("Ready");
        case "printing": return qsTr("Printing");
        case "paused":   return p.why !== "" && p.why.toLowerCase() !== "paused" ? qsTr("Paused") + " · " + p.why : qsTr("Paused");
        default:         return p.why !== "" ? p.why : qsTr("State not known");
        }
    }

    // lpstat gives a job's size in bytes ("104448"); a person reads "102 KB"
    function humanBytes(v) {
        var b = Number(v);
        if (!isFinite(b) || b <= 0) return String(v || "");
        var u = ["B", "KB", "MB", "GB"], i = 0;
        while (b >= 1024 && i < u.length - 1) { b /= 1024; ++i; }
        return (b >= 10 || i === 0 ? Math.round(b) : b.toFixed(1)) + " " + u[i];
    }
    // "Office_Laser-12" -> "12": the job's own number (the printer is named in the caption)
    function jobNumber(id) { var m = /-(\d+)$/.exec(String(id)); return m ? m[1] : String(id); }

    function jobsFor(name) {
        return page.jobs.filter(function (j) { return j.printer === name; });
    }
    // the picked printer's own jobs: what the stage (which carries that printer's name) counts and draws
    readonly property var subjectJobs: page.jobsFor(page.subject)

    // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
    // Every control in its own row, as the approved pages draw them (Direction A): the printer's
    // Pause / Make default / Test page strip, each job's Cancel, Clear queue and each found
    // printer's Add stood as button strips under the rows; paper size and quality were three faces
    // side by side ("nothing sits beside anything"). Now each action is the trailing control of a
    // row, the per-printer actions are rows for the printer the page is about (`subject`, the one
    // you picked or the default), and paper, both sides and quality are one row each with the
    // shared choice and switch. Empty states are rows that say what is going on.
    ownStage: true

    // ══ THE PAPER PATH (T-0144): what the page opens on ══════════════════════════════════════════
    // The printer as it stands: a sheet in its mouth, the jobs waiting drawn as the stack under it (one leaf a job),
    // and beside it one column for every ink or toner the printer reports, filled to its level (warm at a tenth or
    // less). All of it is the read this page already makes of the printing service. No printer: the body is an
    // outline with an empty mouth. Service not there: the same outline, and the words say so. A printer that reports
    // no supplies has no columns: none are drawn empty to look like a reading.
    readonly property bool printReady: page.gathered && page.cupsUp && page.printers.length > 0
    // the default printer by the name people gave it (the same choice its row makes), else its queue name
    readonly property string defaultLabel: {
        for (let i = 0; i < page.printers.length; ++i)
            if (page.printers[i].name === page.defaultPrinter)
                return String(page.printers[i].info || "") !== "" ? page.printers[i].info : page.defaultPrinter;
        return page.defaultPrinter;
    }
    readonly property var supplies: page.markers.filter(function (m) { return m.level >= 0; })
    readonly property int lowestInk: page.supplies.reduce(function (t, m) { return t < 0 ? m.level : Math.min(t, m.level); }, -1)
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Printing")
            tone: !page.gathered ? "dim" : !page.cupsUp ? "bad" : !page.listKnown ? "warn" : page.printers.length === 0 ? "dim" : page.lead(page.subject) ? page.lead(page.subject).level : "ok"
            GridLayout {
                Layout.fillWidth: true
                columns: stage.wide ? 2 : 1
                columnSpacing: Theme.s8
                rowSpacing: Theme.s6
                RowLayout {
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s7
                    // the printer
                    Item {
                        id: machine
                        readonly property color ink: Theme.mbW
                        readonly property bool inked: Theme.mxBleed && LookIcons.colour
                        implicitWidth: 148
                        implicitHeight: 132
                        Accessible.ignored: true
                        // the sheet in its mouth
                        SetHero.Plate {
                            visible: page.printReady
                            x: Theme.s8; y: 0
                            width: parent.width - 2 * Theme.s8; height: Theme.s12
                            lift: 2
                            lit: stage.lit
                            edge: machine.inked ? machine.ink : Theme.swaPlumLit
                            Repeater {
                                model: 3
                                delegate: SetHero.Rule {
                                    required property int index
                                    x: Theme.s4; y: Theme.s5 + index * Theme.s4
                                    width: (parent.width - 2 * Theme.s4) * (index === 2 ? 0.5 : 1)
                                    half: true; strength: machine.inked ? 0.8 : 0.3; ink: machine.inked ? machine.ink : Theme.swaPlumLit
                                }
                            }
                        }
                        // the body, and its mouth
                        SetHero.Plate {
                            x: 0; y: Theme.s10
                            width: parent.width; height: Theme.s12 + Theme.s4
                            lift: 1
                            edge: machine.inked ? machine.ink : Theme.swaPlumLit
                            hollow: !page.printReady
                            Rectangle { x: Theme.s6; y: Theme.s4; width: parent.width - 2 * Theme.s6; height: 2; radius: 1; color: Theme.soften(machine.ink, page.printReady ? 0.5 : 0.16) }
                            Rectangle {
                                anchors.right: parent.right; anchors.rightMargin: Theme.s5
                                anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s5
                                width: Theme.s3; height: Theme.s3; radius: Theme.s2
                                color: Theme.soften(stage.light, page.printReady ? 1 : 0)
                                border.width: 1
                                border.color: Theme.soften(stage.light, 0.7)
                            }
                        }
                        // the queue: a leaf a job
                        Repeater {
                            objectName: "queueLeaves"
                            model: Math.min(5, page.subjectJobs.length)
                            delegate: Rectangle {
                                required property int index
                                x: Theme.s6 + index * Theme.s1
                                y: Theme.s10 + Theme.s12 + Theme.s4 + Theme.s2 + index * Theme.s2
                                width: machine.width - 2 * Theme.s6 - index * Theme.s2
                                height: 2; radius: 1
                                color: Theme.soften(machine.ink, 0.7 - index * 0.1)
                            }
                        }
                    }
                    // the supplies
                    Row {
                        visible: page.printReady && page.supplies.length > 0
                        Layout.alignment: Qt.AlignBottom
                        spacing: Theme.s5
                        Repeater {
                            model: page.supplies.slice(0, 6)
                            delegate: Column {
                                id: supply
                                required property var modelData
                                spacing: Theme.s2
                                Accessible.role: Accessible.StaticText
                                Accessible.name: String(supply.modelData.name) + ": " + supply.modelData.level + "%" + (page.inkOld ? ", " + qsTr("as of %1").arg(page.inkDate) : "")
                                // each ink in its own colour, as the printer reports it (black, or no report: the white light);
                                // a cartridge that holds several inks is ONE bar, in their colours side by side
                                readonly property var cols: supply.modelData.colours || (String(supply.modelData.colour || "") !== "" ? [supply.modelData.colour] : [])
                                readonly property bool many: supply.cols.length > 1
                                SetHero.Own { id: inkHue; given: supply.many ? "" : String(supply.cols[0] || "") }
                                Item {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Theme.s7; height: 88
                                    // a level kept from an earlier day is drawn fainter: it is not a reading of now
                                    opacity: page.inkOld ? 0.5 : 1
                                    SetHero.Light {
                                        visible: inkHue.known
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: Math.round((1 - supply.modelData.level / 100) * parent.height) - Theme.s6
                                        width: Theme.s10 + Theme.s4; height: parent.height - y + Theme.s6
                                        tone: inkHue.tint
                                    }
                                    SetHero.Meter {
                                        anchors.fill: parent
                                        vertical: true
                                        thick: supply.many ? Theme.s5 : Theme.s4
                                        value: supply.modelData.level / 100
                                        ink: inkHue.known ? inkHue.tint : supply.modelData.level <= 10 ? Theme.swaWarnMi : Theme.swaW
                                        inks: supply.many ? supply.cols.map(function (c) { return inkHue.of(c); }) : []
                                    }
                                }
                                SetHero.Tag { anchors.horizontalCenter: parent.horizontalCenter; text: supply.modelData.level + "%"; on: true; ink: supply.modelData.level <= 10 ? Theme.swaWarnMi : Theme.swLabel }
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s5
                    SetHero.Words {
                        tone: stage.tone
                        // what is wrong comes first, in plain words, with what to do about it; else the picked printer by
                        // its name (the default one while none is picked), and whether apps use it by themselves
                        readonly property var wrong: page.lead(page.subject)
                        title: !page.gathered ? qsTr("Looking for printers") : !page.cupsUp ? qsTr("Printing is not running") : !page.listKnown ? qsTr("The printers could not be listed") : page.printers.length === 0 ? qsTr("No printer yet") : wrong ? wrong.title : page.subjectPrinter ? page.subjectLabel : qsTr("%1 printers").arg(page.printers.length)
                        sub: !page.gathered ? qsTr("Asking the printing service") : !page.cupsUp ? qsTr("The service that finds printers and holds the queue is not available") : !page.listKnown ? qsTr("The printing service runs but did not answer. Press Search below to ask again.") : page.printers.length === 0 ? qsTr("Printers on your network or on USB are listed under Add a printer")
                           : wrong ? page.subjectLabel + " · " + wrong.todo
                           : !page.subjectPrinter ? qsTr("Pick one under Printers")
                           : page.subject === page.defaultPrinter ? qsTr("The printer apps use unless you pick another")
                           : qsTr("Not the default printer") + (page.defaultPrinter !== "" ? " · " + qsTr("apps use %1").arg(page.defaultLabel) : "")
                    }
                    Flow {
                        visible: page.gathered && page.cupsUp
                        Layout.fillWidth: true
                        spacing: Theme.s3
                        // anything else that is wrong, each in its own words
                        Repeater {
                            model: page.printReady ? page.loud.slice(1, 4).concat(page.notes.slice(0, 3)) : []
                            delegate: SetHero.Pill {
                                required property var modelData
                                value: modelData.title
                                tone: modelData.level === "note" ? "" : modelData.level
                            }
                        }
                        SetHero.Pill { label: qsTr("Printers"); value: page.listKnown ? String(page.printers.length) : qsTr("not known"); tone: page.listKnown ? "" : "warn"; go: function () { page.reveal(printersCard); } }
                        SetHero.Pill { visible: page.candidates.length > 0; value: qsTr("%1 more found nearby").arg(page.candidates.length); tone: "ok"; go: function () { page.reveal(addCard); } }
                        SetHero.Pill { label: qsTr("Queue"); value: !page.queueKnown ? qsTr("not known") : page.subjectJobs.length === 0 ? qsTr("nothing waiting") : page.subjectJobs.length + " · " + qsTr("waiting to print"); tone: page.subjectJobs.length > 0 ? "ok" : ""; go: function () { page.reveal(queueCard); } }
                        SetHero.Pill { visible: page.printers.length > 0; label: qsTr("Ink"); value: page.lowestInk >= 0 ? page.lowestInk + "% · " + qsTr("the lowest one") + (page.inkOld ? " · " + qsTr("as of %1").arg(page.inkDate) : "") : page.markers.length > 0 ? qsTr("the printer does not say") : page.asked === "asking" ? qsTr("asking the printer…") : page.inkUnread ? qsTr("not known") : qsTr("not reported"); tone: page.lowestInk >= 0 && page.lowestInk <= 10 ? "warn" : ""; go: function () { page.reveal(inkCard); } }
                        // the paper in its trays, when the printer counts it
                        SetHero.Pill { visible: page.printReady && page.trays.length > 0; label: qsTr("Paper"); value: page.trayEmpty ? qsTr("tray empty") : page.trayMost > 0 ? page.trayMost + "%" : page.trayMost === -3 ? qsTr("in the tray") : qsTr("the printer does not say"); tone: page.trayEmpty ? "warn" : "" }
                    }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        // "Printing", not "Printer": the PRINTERS section right under it read as the same heading
        label: qsTr("Printing")
        icon: "printer"
        status: !page.gathered ? qsTr("Reading") : (!page.cupsUp ? qsTr("Not running") : (page.printers.length === 0 ? qsTr("None added") : qsTr("Ready")))
        level: !page.gathered || page.printers.length === 0 ? -1 : (!page.cupsUp ? 2 : 0)
        live: page.defaultPrinter
        readouts: [
            { label: qsTr("Printers"), value: page.gathered ? String(page.printers.length) : "—" },
            { label: qsTr("Queue"), value: page.gathered ? String(page.jobs.length) : "—", level: page.jobs.length > 0 ? 1 : 0 },
            { label: qsTr("Supplies"), value: page.markers.length > 0 && page.markers[0].level >= 0 ? String(page.markers[0].level) : "—", unit: page.markers.length > 0 && page.markers[0].level >= 0 ? "%" : "", level: page.markers.length > 0 && page.markers[0].level >= 0 && page.markers[0].level <= 10 ? 2 : 0 }
        ]
        pipFrac: page.markers.length > 0 && page.markers[0].level >= 0 ? page.markers[0].level / 100 : -1
        pipHot: page.markers.length > 0 && page.markers[0].level >= 0 && page.markers[0].level <= 10
    }

    // ══ PRINTERS ═══════════════════════════════════════════════════════
    SetCard {
        id: printersCard
        heading: qsTr("Printers")
        tone: page.tone
        note: page.lastError !== "" ? page.lastError : ""

        SetRow {
            visible: !page.cupsUp
            icon: "warn"
            title: qsTr("The printing service is not available")
            sub: qsTr("It finds printers and holds the queue · nothing on this page can work without it")
        }

        SetRow {
            visible: page.cupsUp && page.printers.length === 0
            icon: "printer"
            title: !page.gathered ? qsTr("Looking for printers") : !page.listKnown ? qsTr("Which printers are set up is not known") : qsTr("No printer is set up yet")
            sub: !page.gathered ? "" : !page.listKnown ? qsTr("The printing service did not answer · Search below asks again") : qsTr("Printers found on the network or by USB are listed under Add a printer")
        }

        Repeater {
            model: page.printers
            delegate: SetIceFace {
                id: pr
                required property var modelData
                readonly property bool isDefault: modelData.name === page.defaultPrinter
                readonly property int queued: page.jobsFor(modelData.name).length
                icon: "printer"
                kicker: pr.isDefault ? qsTr("DEFAULT") : (pr.modelData.state === "printing" ? qsTr("PRINTING") : qsTr("PRINTER"))
                reading: pr.queued > 0 ? (pr.queued === 1 ? qsTr("1 job") : qsTr("%1 jobs").arg(pr.queued)) : ""
                caption: pr.modelData.info !== "" ? pr.modelData.info : pr.modelData.name
                // the picked printer's row says what the stage says (the same `lead`): what is wrong with it, not "Ready"
                readonly property var wrong: page.lead(pr.modelData.name)
                detail: {
                    var bits = [pr.wrong ? pr.wrong.title : page.stateText(pr.modelData)];
                    if (pr.modelData.location !== "")
                        bits.push(pr.modelData.location);
                    return bits.join(" · ");
                }
                // the picked printer is named by the section under PRINTERS; no accent stripe on the row
                // (Direction A rows carry none), and its row keeps the arrow like the others
                interactive: true
                onActivated: page.focusPrinter = pr.modelData.name
            }
        }
    }

    // the printer the page is about: its actions, one row each (they stood as a button strip under
    // every printer)
    SetCard {
        heading: page.subjectPrinter !== null ? (page.subjectPrinter.info !== "" ? page.subjectPrinter.info : page.subjectPrinter.name) : ""
        tone: page.tone
        visible: page.subjectPrinter !== null

        SetRow {
            readonly property bool paused: page.subjectPrinter !== null && page.subjectPrinter.state === "paused"
            id: pauseRow
            icon: pauseRow.paused ? "play" : "pause"
            title: pauseRow.paused ? qsTr("Resume printing") : qsTr("Pause printing")
            sub: pauseRow.paused ? qsTr("Jobs wait in the queue until you resume") : qsTr("New jobs wait in the queue")
            SetButton {
                text: pauseRow.paused ? qsTr("Resume") : qsTr("Pause")
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "pause-" + page.subject
                onClicked: page.act("pause-" + page.subject,
                                    [pauseRow.paused ? "cupsenable" : "cupsdisable", page.subject])
            }
        }
        SetRow {
            visible: page.subjectPrinter !== null && !page.subjectPrinter.accepting
            icon: "warn"
            title: qsTr("This printer refuses new jobs")
            sub: qsTr("Printing from an app fails until it accepts them again")
            SetButton {
                text: qsTr("Accept jobs")
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "accept-" + page.subject
                onClicked: page.act("accept-" + page.subject, ["cupsaccept", page.subject])
            }
        }
        SetRow {
            visible: page.subject !== page.defaultPrinter
            icon: "star"
            title: qsTr("Make default")
            sub: qsTr("Apps print here unless you pick another printer")
            SetButton {
                text: qsTr("Make default")
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "def-" + page.subject
                onClicked: page.act("def-" + page.subject, ["lpoptions", "-d", page.subject])
            }
        }
        SetRow {
            icon: "doc"
            title: qsTr("Test page")
            sub: qsTr("Prints the CUPS test page")
            SetButton {
                text: qsTr("Print")
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "test-" + page.subject
                onClicked: page.act("test-" + page.subject, ["sh", "-c",
                    'for f in /usr/share/cups/data/testprint '
                  + '/usr/share/cups/data/testprint.ps; do '
                  + '[ -r "$f" ] && exec lp -d "$1" "$f"; done; '
                  + 'echo "CUPS test page not found on this system" >&2; exit 1',
                    "sh", page.subject])
            }
        }
        SetRow {
            readonly property int waiting: page.jobsFor(page.subject).length
            id: removeRow
            icon: "trash"
            title: qsTr("Remove this printer")
            sub: removeRow.waiting === 1 ? qsTr("The job that is waiting for it goes too · you can add it again below")
                 : removeRow.waiting > 1 ? qsTr("The %1 jobs that are waiting for it go too · you can add it again below").arg(removeRow.waiting)
                 : qsTr("Its settings on this computer go · you can add it again below")
            SetButton {
                text: qsTr("Remove")
                danger: true
                confirmText: qsTr("Remove %1").arg(page.subject)
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "remove-" + page.subject
                onClicked: { page.act("remove-" + page.subject, ["lpadmin", "-x", page.subject]); page.focusPrinter = ""; }
            }
        }
    }

    // ══ SCANNERS ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Scanners")
        tone: page.tone

        Repeater {
            model: page.scanners
            delegate: SetRow {
                id: sc
                required property var modelData
                icon: "printer"
                title: sc.modelData.name
                sub: sc.modelData.network ? qsTr("Network · ready to scan") : qsTr("USB · ready to scan")
                SetButton {
                    visible: page.canScan
                    text: qsTr("Scan")
                    tone: page.tone
                    onClicked: page.openTool(["simple-scan", sc.modelData.id])
                }
            }
        }
        SetRow {
            icon: page.scanState === "failed" || page.scanState === "missing" ? "warn" : "refresh"
            title: page.scanState === "looking" ? qsTr("Looking for scanners…")
                   : page.scanState === "missing" ? qsTr("Scanning is not installed")
                   : page.scanState === "failed" ? qsTr("The search for scanners did not finish")
                   : page.scanners.length === 0 ? qsTr("No scanner found") : qsTr("Look again")
            sub: page.scanState === "looking" ? qsTr("The network is asked too, which takes a few seconds")
                 : page.scanState === "missing" ? qsTr("It needs the sane package")
                 : page.scanners.length > 0 && !page.canScan ? qsTr("Scanning needs a program such as Document Scanner (simple-scan)")
                 : qsTr("It has to be switched on, and on the same network or connected by USB")
            SetButton {
                visible: page.scanState !== "missing"
                text: qsTr("Search")
                tone: page.tone
                busy: scanProc.running
                onClicked: page.findScanners()
            }
        }
    }

    // ══ THE QUEUE ══════════════════════════════════════════════════════
    SetCard {
        id: queueCard
        heading: qsTr("Queue")
        tone: page.tone
        note: qsTr("Cancelling a job cannot undo pages the printer has already ")
              + qsTr("started. Anything still in the printer's memory finishes.")

        SetRow {
            visible: page.jobs.length === 0
            icon: "list"
            title: !page.gathered ? qsTr("Reading the queue…") : !page.queueKnown ? qsTr("What is waiting is not known") : qsTr("Nothing is waiting")
            sub: !page.gathered ? "" : !page.cupsUp ? qsTr("The printing service holds the queue, and it is not available") : !page.queueKnown ? qsTr("The printing service did not answer") : qsTr("The queue is empty on every printer")
        }

        // each job with its own Cancel (it stood under the job, in a strip)
        Repeater {
            model: page.jobs
            delegate: SetRow {
                id: jb
                required property var modelData
                icon: "doc"
                title: qsTr("Job %1").arg(page.jobNumber(jb.modelData.id))
                sub: [page.printerWord(jb.modelData.printer), jb.modelData.user, jb.modelData.size, page.whenOf(jb.modelData.at) || jb.modelData.when]
                     .filter(function (b) { return String(b || "") !== ""; }).join(" · ")
                SetButton {
                    text: qsTr("Cancel")
                    danger: true
                    confirmText: qsTr("Cancel %1").arg(jb.modelData.id)
                    tone: page.tone
                    doneText: page.doneWord
                    busy: page.busyTag === "cancel-" + jb.modelData.id
                    onClicked: page.act("cancel-" + jb.modelData.id, ["cancel", jb.modelData.id])
                }
            }
        }

        SetRow {
            visible: page.jobs.length > 0
            icon: "trash"
            title: qsTr("Clear queue")
            sub: qsTr("Cancels every job on every printer, including other people's jobs")
            SetButton {
                text: qsTr("Clear")
                danger: true
                confirmText: page.jobs.length === 1 ? qsTr("Cancel 1 job") : qsTr("Cancel %1 jobs").arg(page.jobs.length)
                tone: page.tone
                doneText: page.doneWord
                busy: page.busyTag === "clear"
                onClicked: page.act("clear", ["cancel", "-a"])
            }
        }
    }

    // ══ SENT TO PRINT (T-0243) ═ the service keeps the jobs it has finished with (printed, or cancelled) for a while
    SetCard {
        heading: qsTr("Sent to print")
        tone: page.tone
        visible: page.gathered && page.cupsUp && (page.sent.length > 0 || page.unread.sent === true)
        summary: page.unread.sent === true ? qsTr("Not known") : ""
        note: qsTr("From the printing service's own books on this computer. It keeps finished jobs for a while and then clears them.")
        SetRow {
            visible: page.unread.sent === true
            icon: "history"
            title: qsTr("What was printed before could not be read")
            sub: qsTr("The printing service did not answer")
        }
        Item {
            visible: page.sent.length > 0
            Layout.fillWidth: true
            implicitHeight: sentRow.implicitHeight + 2 * Theme.s6
            RowLayout {
                id: sentRow
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s6 }
                spacing: Theme.s8
                SetHero.Figure {
                    Layout.alignment: Qt.AlignVCenter
                    px: Theme.typePx(40)
                    value: page.many(page.sentCount)
                    unit: page.sentCount === 1 ? qsTr("job") : qsTr("jobs")
                    caption: qsTr("in 14 days")
                }
                Days {
                    Layout.fillWidth: true
                    list: page.sentDays
                    Accessible.name: qsTr("%1 jobs sent to print in the last 14 days").arg(page.many(page.sentCount))
                }
            }
        }
        Repeater {
            model: page.sent.slice(0, page.sentRows)
            delegate: SetRow {
                id: was
                required property var modelData
                icon: "doc"
                title: qsTr("Job %1").arg(page.jobNumber(was.modelData.id))
                sub: [page.printerWord(was.modelData.printer), was.modelData.size].filter(function (b) { return String(b || "") !== ""; }).join(" · ")
                valueText: page.whenOf(was.modelData.at)
            }
        }
    }

    // ══ SUPPLIES ═══════════════════════════════════════════════════════
    SetCard {
        id: inkCard
        heading: qsTr("Ink & toner")
        tone: page.tone
        visible: page.subject !== ""
        // when the levels are from: the printer's own answer of just now, or the day the service was last told
        readonly property string inkWhen: page.markers.length === 0 ? ""
            : page.inkLive ? qsTr("Read from the printer itself just now.")
            : page.inkOld ? qsTr("These levels are from %1, when the printer last told the printing service.").arg(page.inkDate)
                            + (page.asked === "silent" ? " " + qsTr("The printer did not answer just now.") : "")
            : ""
        note: page.subject !== ""
              ? qsTr("Reported by ") + page.subject + qsTr(". Printers that do not "
                + "report levels show nothing here rather than a guess.") + (inkCard.inkWhen !== "" ? " " + inkCard.inkWhen : "")
              : ""

        // who made it and what runs on it, as the printer itself says
        SetRow {
            visible: page.printerModel !== ""
            icon: "printer"
            title: page.printerModel
            sub: page.printerFirmware !== "" ? qsTr("Firmware %1").arg(page.printerFirmware) : ""
        }

        SetRow {
            visible: page.markers.length === 0
            icon: "drop"
            title: page.asked === "asking" || page.asked === "" && page.gathering ? qsTr("Asking the printer…") : page.inkUnread ? qsTr("Its levels are not known just now") : qsTr("This printer does not report its levels")
            sub: page.asked === "asking" ? "" : page.asked === "silent" ? qsTr("The printer did not answer · check that it is on and on the same network") : page.inkUnread ? qsTr("Neither the printer nor the printing service answered") : qsTr("Most USB inkjets do not · network printers usually do")
        }

        Repeater {
            model: page.markers

            delegate: SetIceFace {
                required property var modelData
                icon: "drop"
                kicker: qsTr("INK")
                reading: modelData.level >= 0 ? modelData.level + "%" : "—"
                caption: modelData.name
                // -1, -2, -3: the printer names the ink and does not say how much (an honest state, no bar)
                detail: modelData.level === -3 ? qsTr("Some is left · the printer does not say how much")
                      : modelData.level < 0 ? qsTr("The printer does not say how much is left")
                      : [page.inkOld ? qsTr("as of %1").arg(page.inkDate) : "", modelData.level <= 10 ? qsTr("Low · worth ordering a replacement") : ""]
                            .filter(function (t) { return t !== ""; }).join(" · ")
                fillPct: modelData.level >= 0 ? modelData.level : -1
            }
        }
    }

    // ══ ADD ════════════════════════════════════════════════════════════
    SetCard {
        id: addCard
        heading: qsTr("Add a printer")
        tone: page.tone
        note: qsTr("Modern printers need no driver. For an older one, a driver that is already on this computer is used. ")
              + qsTr("Nothing is downloaded from the internet.")

        // each printer found, with its own Add (it stood under the row, in a strip)
        Repeater {
            model: page.candidates

            delegate: Column {
                id: cand
                required property var modelData
                readonly property bool open: page.driverFor === cand.modelData.uri
                width: parent ? parent.width : 0
                SetRow {
                    width: cand.width
                    icon: cand.modelData.kind === "direct" ? "usb" : "sitemap"
                    title: page.candName(cand.modelData)
                    sub: (cand.modelData.kind === "direct" ? "USB" : qsTr("Network")) + " · "
                         + (page.driverless(cand.modelData.uri) ? qsTr("needs no driver") : qsTr("needs a driver")) + " · " + cand.modelData.uri
                    SetButton {
                        text: page.driverless(cand.modelData.uri) ? qsTr("Add") : cand.open ? qsTr("Close") : qsTr("Choose driver")
                        tone: page.tone
                        doneText: page.doneWord
                        busy: page.busyTag === "add-" + cand.modelData.uri || (cand.open && driverProc.running)
                        onClicked: page.addPrinter(cand.modelData)
                    }
                }
                Repeater {
                    model: cand.open ? page.drivers : []
                    delegate: SetRow {
                        id: drv
                        required property var modelData
                        required property int index
                        width: cand.width
                        icon: "doc"
                        title: drv.modelData.name
                        sub: drv.index === 0 ? qsTr("Try this one first · print a test page afterwards") : ""
                        SetButton {
                            text: qsTr("Add")
                            tone: page.tone
                            onClicked: page.addWithDriver(cand.modelData, drv.modelData)
                        }
                    }
                }
                SetRow {
                    visible: cand.open && page.driversRead && page.drivers.length === 0
                    width: cand.width
                    icon: "warn"
                    title: qsTr("No driver for it on this computer")
                    sub: page.canAdvanced ? qsTr("Advanced printer setup below can use a driver file from the maker") : qsTr("The maker may offer one")
                }
            }
        }

        // the search, as a row with its command (it was a row with a chevron, as if it opened a page);
        // when nothing new was found, this row says so
        SetRow {
            icon: "refresh"
            title: !page.gathered || collector.running ? qsTr("Looking…")
                   : !page.findKnown ? qsTr("The search did not work") : page.candidates.length === 0 ? qsTr("Nothing new found") : qsTr("Look again")
            sub: page.gathered && !collector.running && !page.findKnown ? qsTr("Whether there is a printer nearby is not known · the printing service has to answer first")
                 : page.gathered && page.candidates.length === 0
                 ? qsTr("Network printers must be switched on and on the same network to be found")
                 : qsTr("Checks the printers, the queue and the network again")
            SetButton {
                text: qsTr("Search")
                tone: page.tone
                busy: collector.running
                onClicked: page.gather()
            }
        }
        SetRow {
            visible: page.canAdvanced
            icon: "gear"
            title: qsTr("Advanced printer setup")
            sub: qsTr("Printers by address, driver files, sharing and every option a printer has")
            SetButton {
                text: qsTr("Open")
                tone: page.tone
                onClicked: page.openTool(["system-config-printer"])
            }
        }
    }

    // ══ NETWORK AUTO-DISCOVERY (Ship Audit M-22) ═══════════════════════
    SetCard {
        heading: qsTr("Network printer auto-discovery")
        tone: page.tone
        note: qsTr("cups-browsed listens on UDP port 631 and mDNS for legacy network printer broadcasts, so Nyxus keeps it off by default for security (Ship Audit M-22). Manual setup and driverless IPP Everywhere discovery in Add a printer still work with it off.")

        SetRow {
            icon: "sitemap"
            title: qsTr("Auto-discover legacy network printers (cups-browsed)")
            sub: !page.gathered
                 ? qsTr("Checking cups-browsed service…")
                 : !page.browsedKnown
                   ? qsTr("Service status could not be read from systemd")
                   : !page.browsedInstalled
                     ? qsTr("Not installed · manual and IPP Everywhere discovery above still work")
                     : page.browsedActive
                       ? qsTr("Active · listening on UDP 631 / mDNS for shared printers on the local network")
                       : page.browsedEnabled === "masked"
                         ? qsTr("Masked · disabled by system policy (manual & IPP Everywhere discovery still work)")
                         : qsTr("Off (recommended for security — manual & IPP Everywhere discovery still work)")
            chip: !page.gathered ? qsTr("Checking")
                  : !page.browsedKnown ? qsTr("Unknown")
                  : !page.browsedInstalled ? qsTr("Not installed")
                  : page.browsedActive ? qsTr("Active")
                  : qsTr("Off")
            chipTone: !page.gathered || !page.browsedKnown || !page.browsedInstalled ? "dim"
                      : page.browsedActive ? "warn" : "ok"

            SetSwitch {
                visible: page.gathered && page.browsedInstalled && page.browsedEnabled !== "masked"
                checked: page.browsedActive
                pending: browsedProc.running
                enabled: !browsedProc.running
                tone: page.tone
                onToggled: function (v) { page.setBrowsed(v); }
            }
        }

        SetIceFace {
            visible: page.browsedNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.browsedNote
        }
    }

    // ══ DEFAULTS ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Printing defaults")
        tone: page.tone
        visible: page.subject !== ""
        // The note names the printer these apply to AND says the values were
        // read off it, because the previous version of this card could show
        // one printer's settings over another printer's name (TRK-3975).
        note: page.subject === ""
              ? ""
              : (page.optionsRead
                 ? qsTr("Read from ") + page.subject + qsTr(" just now, and applied to it "
                   + "for every job that does not ask for something else.")
                 : qsTr("Reading what ") + page.subject + qsTr(" is currently set to…"))

        // one row per setting, with the shared choice and switch (the three sizes and the three
        // qualities were faces side by side). Nothing is chosen until the read-back lands
        // (TRK-3975), and the row says so.
        SetRow {
            icon: "doc"
            title: qsTr("Paper size")
            sub: page.optionsRead ? (page.paper !== "" ? qsTr("Used unless an app asks for another") : page.optionsMedia !== "" ? qsTr("This printer reports another size") : qsTr("Not set here · the printer uses its own"))
                                  : page.optionsWord
            SetChoice {
                enabled: page.optionsRead
                tone: page.tone
                value: page.paper
                options: [ { value: "Letter", label: qsTr("Letter") }, { value: "A4", label: "A4" },
                           { value: "Legal", label: qsTr("Legal") } ]
                onChosen: function (v) { page.act("paper", ["lpoptions", "-p", page.subject, "-o", "media=" + v]); }
            }
        }
        SetRow {
            icon: "copy"
            title: qsTr("Both sides")
            sub: !page.optionsRead ? page.optionsWord : page.duplexState < 0 ? qsTr("Not set here · the printer uses its own") : qsTr("Only works on printers that can do it")
            // a switch has no third position: while nobody knows which it is, it would stand at "off". So it is a choice of
            // two, with neither chosen until the printer's own setting says one
            SetChoice {
                enabled: page.optionsRead
                tone: page.tone
                value: page.duplexState < 0 ? "" : page.duplex ? "two" : "one"
                options: [ { value: "one", label: qsTr("Off") }, { value: "two", label: qsTr("On") } ]
                onChosen: function (v) {
                    page.act("duplex", ["lpoptions", "-p", page.subject, "-o",
                                        "sides=" + (v === "two" ? "two-sided-long-edge" : "one-sided")]);
                }
            }
        }
        SetRow {
            icon: "star"
            title: qsTr("Quality")
            sub: page.optionsRead ? (page.quality === "" ? qsTr("Not set here · the printer uses its own") : qsTr("Draft saves ink · Best is slowest"))
                                  : page.optionsWord
            SetChoice {
                enabled: page.optionsRead
                tone: page.tone
                value: page.quality
                options: [ { value: "3", label: qsTr("Draft") }, { value: "4", label: qsTr("Normal") },
                           { value: "5", label: qsTr("Best") } ]
                onChosen: function (v) { page.act("quality", ["lpoptions", "-p", page.subject, "-o", "print-quality=" + v]); }
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone
        note: qsTr("Other settings for connecting and using devices.")

        SetRow {
            title: qsTr("Wi-Fi")
            sub: qsTr("Scan, join and forget networks")
            navigates: true
            onActivated: Bus.openSettings("network")
        }
        SetRow {
            title: qsTr("Bluetooth")
            sub: qsTr("Headphones, speakers, keyboards and other nearby devices")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Choose where sound plays")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Screens and Night light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
    }
}
