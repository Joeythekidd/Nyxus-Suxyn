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
//   lpadmin             add a printer, set the default
//   cupsenable/disable  resume and pause a printer
//   cancel              one job, or all of a printer's jobs
//   lp                  print the test page
//   ipptool             ink and toner levels, where the printer reports them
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
    property var markers: []
    property bool gathered: false
    property bool cupsUp: true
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

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.gather();
    }

    Component.onCompleted: page.gather()

    // Re-read whenever the card's subject changes — that is exactly the case
    // the old code got wrong.
    onSubjectChanged: page.readOptions()

    function readOptions() {
        page.optionsRead = false;
        page.paper = "";
        page.quality = "";
        page.duplexState = -1;
        if (page.subject === "" || optionsProc.running)
            return;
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
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text);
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
                page.optionsRead = true;
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "")
                    console.warn("Printers: lpoptions — " + m);
            }
        }
        onExited: function (code) { page.track(code, qsTr("Could not read that printer's options.")); }
    }

    function gather() { if (!collector.running) collector.running = true; }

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
            if ! lpstat -r >/dev/null 2>&1; then
              printf 'X\tnotrunning\n'; exit 0
            fi

            # default destination
            def=$(lpstat -d 2>/dev/null | sed -n 's/^system default destination: //p')
            printf 'F\t%s\n' "$def"

            # printers: name, state word, and the reason line CUPS gives
            lpstat -p 2>/dev/null | while IFS= read -r line; do
              case "$line" in
                printer\\ *)
                  name=$(printf '%s' "$line" | awk '{print $2}')
                  if printf '%s' "$line" | grep -q 'is idle'; then st=idle
                  elif printf '%s' "$line" | grep -q 'now printing'; then st=printing
                  elif printf '%s' "$line" | grep -q 'disabled'; then st=paused
                  else st=unknown; fi
                  why=$(printf '%s' "$line" | sed -n 's/.* - //p')
                  info=$(lpstat -l -p "$name" 2>/dev/null | sed -n 's/^\\s*Description: //p' | head -n1)
                  loc=$(lpstat -l -p "$name" 2>/dev/null | sed -n 's/^\\s*Location: //p' | head -n1)
                  acc=$(lpstat -a "$name" 2>/dev/null | grep -c 'accepting requests')
                  printf 'P\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$st" "$why" "$info" "$loc" "$acc"
                  ;;
              esac
            done

            # the queue
            lpstat -o 2>/dev/null | while IFS= read -r j; do
              id=$(printf '%s' "$j" | awk '{print $1}')
              usr=$(printf '%s' "$j" | awk '{print $2}')
              sz=$(printf '%s' "$j" | awk '{print $3}')
              when=$(printf '%s' "$j" | awk '{ $1 = $2 = $3 = ""; sub(/^ +/, ""); print }')
              pr=$(printf '%s' "$id" | sed 's/-[0-9]*$//')
              printf 'J\t%s\t%s\t%s\t%s\t%s\n' "$id" "$pr" "$usr" "$sz" "$when"
            done

            # devices we could add that are not set up yet
            if command -v lpinfo >/dev/null 2>&1; then
              existing=$(lpstat -v 2>/dev/null | sed -n 's/.*: //p')
              lpinfo -v 2>/dev/null | while IFS= read -r d; do
                cls=$(printf '%s' "$d" | awk '{print $1}')
                uri=$(printf '%s' "$d" | cut -d' ' -f2-)
                case "$cls" in direct|network) ;; *) continue;; esac
                case "$uri" in *"://"*) ;; *) continue;; esac
                printf '%s\n' "$existing" | grep -qxF "$uri" && continue
                printf 'D\t%s\t%s\n' "$uri" "$cls"
              done
            fi

            # ink / toner for the default destination, when it reports any
            if [ -n "$def" ] && command -v ipptool >/dev/null 2>&1 \\
               && [ -r /usr/share/cups/ipptool/get-printer-attributes.test ]; then
              ipptool -tv "ipp://localhost/printers/$def" \\
                      /usr/share/cups/ipptool/get-printer-attributes.test 2>/dev/null \\
              | awk '
                  /marker-names/ { sub(/^[^=]*= */, ""); names=$0 }
                  /marker-levels/ { sub(/^[^=]*= */, ""); levels=$0 }
                  END {
                    if (names == "" || levels == "") exit
                    n=split(names, N, ","); l=split(levels, L, ",")
                    for (i=1; i<=n && i<=l; i++) {
                      gsub(/^ +| +$/, "", N[i]); gsub(/^ +| +$/, "", L[i])
                      printf "M\\t%s\\t%s\\n", N[i], L[i]
                    }
                  }'
            fi
        `]

        stdout: StdioCollector {
            onStreamFinished: {
                var P = [], J = [], D = [], M = [];
                var def = "";
                var up = true;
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
                                 size: page.humanBytes(f[4]), when: (f[5] || "").trim() });
                        break;
                    case "D":
                        D.push({ uri: f[1], kind: (f[2] || "").trim() });
                        break;
                    case "M":
                        var lv = parseInt(f[2], 10);
                        M.push({ name: f[1], level: isNaN(lv) ? -1 : lv });
                        break;
                    }
                }

                page.browsedKnown = bKnown;
                page.browsedInstalled = bInst;
                page.browsedActive = bAct;
                page.browsedEnabled = bEn;
                page.cupsUp = up;
                if (up)
                    page.lastError = "";
                page.defaultPrinter = def;
                page.printers = P;
                page.jobs = J;
                page.candidates = D;
                page.markers = M;
                page.gathered = true;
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

    Process {
        id: actor
        running: false
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.lastError = m;
                    console.warn("Printers: " + m);
                }
            }
        }
        onRunningChanged: {
            if (actor.running)
                return;
            page.busyTag = "";
            page.gather();
            // TRK-3975: read the queue back after every action. `lpoptions`
            // is what these controls write to, so it is what says whether the
            // write landed — the card must never show a value only because
            // this page believes it wrote it.
            page.readOptions();
        }
        onExited: function (code) { page.track(code, qsTr("The printer command did not work.")); }
    }

    function act(tag, argv) {
        if (actor.running)
            return;
        page.lastError = "";
        page.busyTag = tag;
        actor.command = argv;
        actor.running = true;
    }

    function stateText(p) {
        if (!p.accepting)
            return "Not accepting jobs";
        switch (p.state) {
        case "idle":     return "Ready";
        case "printing": return "Printing";
        case "paused":   return p.why !== "" && p.why.toLowerCase() !== "paused" ? "Paused · " + p.why : "Paused";
        default:         return p.why !== "" ? p.why : "Unknown";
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

    // ══ LAYOUT (suxyn batch 3, 2026-11-28) ═════════════════════════════════════════════════
    // Every control in its own row, as the approved pages draw them (Direction A): the printer's
    // Pause / Make default / Test page strip, each job's Cancel, Clear queue and each found
    // printer's Add stood as button strips under the rows; paper size and quality were three faces
    // side by side ("nothing sits beside anything"). Now each action is the trailing control of a
    // row, the per-printer actions are rows for the printer the page is about (`subject`, the one
    // you picked or the default), and paper, both sides and quality are one row each with the
    // shared choice and switch. Empty states are rows that say what is going on.
    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "printer"; artState: ({ on: page.cupsUp && page.printers.length > 0, n: page.jobs.length })
        heroTitle: !page.gathered ? qsTr("Looking for printers") : !page.cupsUp ? qsTr("Printing is not running") : page.printers.length === 0 ? qsTr("No printer yet") : page.defaultPrinter !== "" ? page.defaultPrinter : qsTr("%1 printers").arg(page.printers.length)
        heroSub: !page.gathered ? qsTr("Asking the printing service") : !page.cupsUp ? qsTr("The service that finds printers and holds the queue is not available") : page.printers.length === 0 ? qsTr("Printers on your network or on USB are listed under Add a printer") : qsTr("The printer apps use unless you pick another")
        heroReads: !page.gathered || !page.cupsUp ? [] : [
            { label: qsTr("Printers"), value: String(page.printers.length), note: page.candidates.length > 0 ? qsTr("%1 more found nearby").arg(page.candidates.length) : qsTr("set up here") },
            { label: qsTr("Queue"), value: String(page.jobs.length), note: page.jobs.length === 0 ? qsTr("nothing waiting") : qsTr("waiting to print") },
            { label: qsTr("Ink"), value: page.markers.length > 0 && page.markers[0].level >= 0 ? String(page.markers[0].level) : "", unit: "%", frac: page.markers.length > 0 && page.markers[0].level >= 0 ? page.markers[0].level / 100 : -1, hot: page.markers.length > 0 && page.markers[0].level >= 0 && page.markers[0].level <= 10, hotText: qsTr("LOW"), note: page.markers.length > 0 && page.markers[0].level >= 0 ? qsTr("the lowest one") : qsTr("not reported") } ]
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
            visible: page.cupsUp && page.gathered && page.printers.length === 0
            icon: "printer"
            title: qsTr("No printer is set up yet")
            sub: qsTr("Printers found on the network or by USB are listed under Add a printer")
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
                detail: {
                    var bits = [page.stateText(pr.modelData)];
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
                busy: page.busyTag === "pause-" + page.subject
                onClicked: page.act("pause-" + page.subject,
                                    [pauseRow.paused ? "cupsenable" : "cupsdisable", page.subject])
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
                busy: page.busyTag === "test-" + page.subject
                onClicked: page.act("test-" + page.subject, ["sh", "-c",
                    'for f in /usr/share/cups/data/testprint '
                  + '/usr/share/cups/data/testprint.ps; do '
                  + '[ -r "$f" ] && exec lp -d "$1" "$f"; done; '
                  + 'echo "CUPS test page not found on this system" >&2; exit 1',
                    "sh", page.subject])
            }
        }
    }

    // ══ THE QUEUE ══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Queue")
        tone: page.tone
        note: qsTr("Cancelling a job cannot undo pages the printer has already ")
              + qsTr("started. Anything still in the printer's memory finishes.")

        SetRow {
            visible: page.jobs.length === 0
            icon: "list"
            title: page.gathered ? qsTr("Nothing is waiting") : qsTr("Reading the queue…")
            sub: page.gathered ? qsTr("The queue is empty on every printer") : ""
        }

        // each job with its own Cancel (it stood under the job, in a strip)
        Repeater {
            model: page.jobs
            delegate: SetRow {
                id: jb
                required property var modelData
                icon: "doc"
                title: qsTr("Job %1").arg(page.jobNumber(jb.modelData.id))
                sub: [jb.modelData.printer, jb.modelData.user, jb.modelData.size, jb.modelData.when]
                     .filter(function (b) { return String(b || "") !== ""; }).join(" · ")
                SetButton {
                    text: qsTr("Cancel")
                    danger: true
                    confirmText: qsTr("Cancel %1").arg(jb.modelData.id)
                    tone: page.tone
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
                busy: page.busyTag === "clear"
                onClicked: page.act("clear", ["cancel", "-a"])
            }
        }
    }

    // ══ SUPPLIES ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Ink & toner")
        tone: page.tone
        visible: page.subject !== ""
        note: page.subject !== ""
              ? qsTr("Reported by ") + page.subject + qsTr(". Printers that do not "
                + "report levels show nothing here rather than a guess.")
              : ""

        SetRow {
            visible: page.markers.length === 0
            icon: "drop"
            title: qsTr("This printer does not report its levels")
            sub: qsTr("Most USB inkjets do not · network printers usually do")
        }

        Repeater {
            model: page.markers

            delegate: SetIceFace {
                required property var modelData
                icon: "drop"
                kicker: qsTr("INK")
                reading: modelData.level >= 0 ? modelData.level + "%" : "—"
                caption: modelData.name
                detail: modelData.level < 0 ? qsTr("Reported, but not as a percentage")
                      : modelData.level <= 10 ? qsTr("Low · worth ordering a replacement")
                      : ""
                fillPct: modelData.level >= 0 ? modelData.level : -1
            }
        }
    }

    // ══ ADD ════════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Add a printer")
        tone: page.tone
        note: qsTr("Printers are added without a driver, the way modern printers work. ")
              + qsTr("Nothing is downloaded from the internet.")

        // each printer found, with its own Add (it stood under the row, in a strip)
        Repeater {
            model: page.candidates

            delegate: SetRow {
                id: cand
                required property var modelData
                // A network printer is named by its host ("canon-mf"): the last word of an IPP Everywhere
                // address is the service ("print", "ipp"), and every such printer was named "print"
                // (and queued under that one name). A USB printer is its make and model.
                readonly property string shortName: {
                    var u = String(cand.modelData.uri).split("?")[0];
                    var rest = u.replace(/^[a-z]+:\/\//, "");
                    var parts = rest.split("/").filter(function (x) { return x !== ""; });
                    var name = cand.modelData.kind === "direct"
                               ? parts.join(" ")
                               : (parts.length > 0 ? parts[0].replace(/\.local\.?$/, "").replace(/:\d+$/, "") : rest);
                    try { name = decodeURIComponent(name); } catch (e) { /* keep it as written */ }
                    return String(name).trim();
                }
                readonly property string queueName:
                    cand.shortName.replace(/[^A-Za-z0-9_-]/g, "_").slice(0, 40)
                icon: cand.modelData.kind === "direct" ? "usb" : "sitemap"
                title: cand.shortName
                sub: (cand.modelData.kind === "direct" ? "USB" : qsTr("Network")) + " · " + cand.modelData.uri
                SetButton {
                    text: qsTr("Add")
                    tone: page.tone
                    busy: page.busyTag === "add-" + cand.queueName
                    onClicked: page.act("add-" + cand.queueName,
                        ["lpadmin", "-p", cand.queueName, "-E",
                         "-v", cand.modelData.uri, "-m", "everywhere"])
                }
            }
        }

        // the search, as a row with its command (it was a row with a chevron, as if it opened a page);
        // when nothing new was found, this row says so
        SetRow {
            icon: "refresh"
            title: !page.gathered || collector.running ? qsTr("Looking…")
                   : page.candidates.length === 0 ? qsTr("Nothing new found") : qsTr("Look again")
            sub: page.gathered && page.candidates.length === 0
                 ? qsTr("Network printers must be switched on and on the same network to be found")
                 : qsTr("Checks the printers, the queue and the network again")
            SetButton {
                text: qsTr("Search")
                tone: page.tone
                busy: collector.running
                onClicked: page.gather()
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
            sub: page.optionsRead ? (page.paper === "" ? qsTr("This printer reports another size") : qsTr("Used unless an app asks for another"))
                                  : qsTr("Reading this printer's setting…")
            SetChoice {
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
            sub: page.duplexState < 0 ? qsTr("Reading this printer's setting…") : qsTr("Only works on printers that can do it")
            SetSwitch {
                tone: page.tone
                checked: page.duplex
                onToggled: function (v) {
                    page.act("duplex", ["lpoptions", "-p", page.subject, "-o",
                                        "sides=" + (v ? "two-sided-long-edge" : "one-sided")]);
                }
            }
        }
        SetRow {
            icon: "star"
            title: qsTr("Quality")
            sub: page.optionsRead ? (page.quality === "" ? qsTr("This printer does not say") : qsTr("Draft saves ink · Best is slowest"))
                                  : qsTr("Reading this printer's setting…")
            SetChoice {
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
