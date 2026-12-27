pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Developer ▸ Services.   TRK-4300.
//
// ── the backend ─────────────────────────────────────────────────────────
//   systemctl [--user] list-units --type=service --all --output=json
//   systemctl [--user] list-unit-files --type=service --output=json
// read once when the page opens and again on Refresh or after an action —
// never on a timer (the About/hyprlock rule: a page gathers on open). If
// this systemd cannot print JSON, the same two lists are read in --plain
// form and parsed by columns.
//
// Actions: Start / Stop / Restart / Enable / Disable.
//   · user units  → `systemctl --user VERB UNIT` directly (no prompt).
//   · system units → `pkexec systemctl VERB UNIT`, bounded by
//     `timeout -k 5 60` (HardwareCaps' pattern — a dismissed polkit prompt
//     otherwise waits forever). 124 = timed out, 126/127 = not authorised.
// After every action both lists are read again and the row reports what the
// unit reads NOW, never what was asked for.
//
// ── safety rulings ──────────────────────────────────────────────────────
//   · CORE units that would end the session or lock the machine if stopped
//     (D-Bus, logind, journald, udev, polkit, the login manager, the user
//     manager, the polkit agent) get NO actions at all.
//   · SESSION units (audio, portals, NetworkManager…) may be restarted but
//     not stopped or disabled from here.
//   · Stop and Disable are `danger` buttons: a second click in place.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Services")
    blurb: qsTr("Background services: what is running, what failed and what starts with the computer.")

    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.

    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"

    // "user" | "system"
    property string scope: "user"
    // "all" | "active" | "failed" | "inactive"
    property string stateFilter: "all"
    property string query: ""
    readonly property int rowCap: 150

    property var userUnits: []
    property var systemUnits: []
    property bool userProbed: false
    property bool systemProbed: false
    property string userError: ""
    property string systemError: ""

    property string selected: ""          // unit name
    property string selectedScope: ""     // scope of the selection
    property string actionNote: ""
    property string pendingVerb: ""
    property string pendingUnit: ""
    property string pendingScope: ""
    property bool actionGood: false       // the Result row's glyph: done (check) or not (warn)

    readonly property var units: page.scope === "user" ? page.userUnits : page.systemUnits

    readonly property var filtered: {
        var q = page.query.trim().toLowerCase();
        var out = [];
        for (var i = 0; i < page.units.length; ++i) {
            var u = page.units[i];
            if (page.stateFilter === "active" && u.active !== "active") continue;
            if (page.stateFilter === "failed" && u.active !== "failed") continue;
            if (page.stateFilter === "inactive" && u.active !== "inactive") continue;
            if (q !== "" && u.unit.toLowerCase().indexOf(q) < 0
                    && u.description.toLowerCase().indexOf(q) < 0)
                continue;
            out.push(u);
        }
        return out;
    }
    readonly property int failedCount: {
        var n = 0;
        for (var i = 0; i < page.units.length; ++i)
            if (page.units[i].active === "failed") n++;
        return n;
    }

    readonly property var selectedUnit: {
        if (page.selected === "")
            return null;
        var list = page.selectedScope === "user" ? page.userUnits : page.systemUnits;
        for (var i = 0; i < list.length; ++i)
            if (list[i].unit === page.selected)
                return list[i];
        return null;
    }

    // ── guards ──────────────────────────────────────────────────────────
    // No actions at all.
    function isCore(name) {
        return /^(dbus|dbus-broker|systemd-logind|systemd-journald|systemd-udevd|polkit|greetd|display-manager|sddm|gdm|lightdm|hyprpolkitagent|systemd-homed|systemd-userdbd)\.service$/.test(name)
            || /^(user|user-runtime-dir|getty|autovt|serial-getty)@/.test(name)
            || /^dbus-/.test(name);
    }
    // Restart only.
    function isSession(name) {
        return /^(pipewire|pipewire-pulse|wireplumber|xdg-desktop-portal.*|xdg-document-portal|xdg-permission-store|at-spi-dbus-bus|NetworkManager|gnome-keyring-daemon|iwd|wpa_supplicant|bluetooth)\.service$/.test(name);
    }
    function canToggleEnable(u) {
        return u && (u.enabled === "enabled" || u.enabled === "disabled");
    }

    // ── parsing ─────────────────────────────────────────────────────────
    function parseOutput(text) {
        var t = String(text);
        var plain = t.indexOf("@@PLAIN") >= 0;
        var a = t.indexOf("@@UNITS"), b = t.indexOf("@@FILES");
        if (a < 0 || b < 0 || t.indexOf("@@FAILED") >= 0)      // systemctl gave no list: that is not an empty list
            return null;
        var unitsTxt = t.substring(a + 7, b).trim();
        var filesTxt = t.substring(b + 7).trim();
        var units = [], files = [];
        if (!plain) {
            try {
                units = JSON.parse(unitsTxt || "[]");
                files = JSON.parse(filesTxt || "[]");
            } catch (e) {
                console.warn("Services: systemctl JSON did not parse — " + e);
                return null;
            }
        } else {
            var ul = unitsTxt.split("\n");
            for (var i = 0; i < ul.length; ++i) {
                var p = ul[i].trim().replace(/^[●*]\s*/, "").split(/\s+/);
                if (p.length < 4) continue;
                units.push({ unit: p[0], load: p[1], active: p[2], sub: p[3],
                             description: p.slice(4).join(" ") });
            }
            var fl = filesTxt.split("\n");
            for (var j = 0; j < fl.length; ++j) {
                var q = fl[j].trim().split(/\s+/);
                if (q.length < 2) continue;
                files.push({ unit_file: q[0], state: q[1] });
            }
        }
        var map = {};
        for (var k = 0; k < units.length; ++k) {
            var u = units[k];
            var name = String(u.unit || "");
            if (!/\.service$/.test(name)) continue;
            if (u.load === "not-found" && u.active !== "failed") continue;
            map[name] = { unit: name, load: String(u.load || ""),
                          active: String(u.active || ""), sub: String(u.sub || ""),
                          description: String(u.description || ""), enabled: "" };
        }
        for (var m = 0; m < files.length; ++m) {
            var f = files[m];
            var fn = String(f.unit_file || "");
            if (!/\.service$/.test(fn) || /@\.service$/.test(fn)) continue;
            if (map[fn] === undefined)
                map[fn] = { unit: fn, load: "", active: "inactive", sub: "dead",
                            description: "", enabled: "" };
            map[fn].enabled = String(f.state || "");
        }
        var out = [];
        for (var n in map) {
            out.push(map[n]);
        }
        out.sort(function (x, y) {
            var r = (x.active === "failed" ? 0 : x.active === "active" ? 1 : 2)
                  - (y.active === "failed" ? 0 : y.active === "active" ? 1 : 2);
            return r !== 0 ? r : (x.unit < y.unit ? -1 : x.unit > y.unit ? 1 : 0);
        });
        return { units: out };
    }

    // One script, two lists, for either scope. `$1` is "--user" or "--system".
    readonly property string listScript:
        'if systemctl "$1" list-units --type=service --all --output=json --no-pager >/dev/null 2>&1; then\n'
      + '  echo @@UNITS; systemctl "$1" list-units --type=service --all --output=json --no-pager || echo @@FAILED\n'
      + '  echo; echo @@FILES; systemctl "$1" list-unit-files --type=service --output=json --no-pager\n'
      + 'else\n'
      + '  echo @@PLAIN; echo @@UNITS; systemctl "$1" list-units --type=service --all --plain --no-legend --no-pager || echo @@FAILED\n'
      + '  echo @@FILES; systemctl "$1" list-unit-files --type=service --plain --no-legend --no-pager\n'
      + 'fi'

    Process {
        id: userList
        running: false
        command: ["sh", "-c", page.listScript, "sh", "--user"]
        stdout: StdioCollector {
            onStreamFinished: {
                var r = page.parseOutput(this.text);
                if (r === null) {
                    page.userError = qsTr("Your services could not be read.");
                } else {
                    page.userError = "";
                    page.userUnits = r.units;
                }
                page.userProbed = true;
                page.verifyPending();
            }
        }
    }

    Process {
        id: systemList
        running: false
        command: ["sh", "-c", page.listScript, "sh", "--system"]
        stdout: StdioCollector {
            onStreamFinished: {
                var r = page.parseOutput(this.text);
                if (r === null) {
                    page.systemError = qsTr("The system services could not be read.");
                } else {
                    page.systemError = "";
                    page.systemUnits = r.units;
                }
                page.systemProbed = true;
                page.verifyPending();
            }
        }
    }

    function refresh() {
        userList.running = true;
        systemList.running = true;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refresh();
    }

    Component.onCompleted: page.refresh()

    // ── actions ─────────────────────────────────────────────────────────
    function run(verb, u, scope) {
        if (!u || actionProc.running)
            return;
        // Belt and braces: the buttons are already hidden for these.
        if (page.isCore(u.unit))
            return;
        if ((verb === "stop" || verb === "disable") && page.isSession(u.unit))
            return;
        page.pendingVerb = verb;
        page.pendingUnit = u.unit;
        page.pendingScope = scope;
        page.actionNote = scope === "system"
            ? qsTr("Asking for administrator permission…")
            : qsTr("Working…");
        actionProc.err = "";
        actionProc.command = scope === "user"
            ? ["env", page.execPath, "timeout", "-k", "5", "60",
               "systemctl", "--user", verb, u.unit]
            : ["env", page.rootPath, "timeout", "-k", "5", "60",
               "/usr/bin/pkexec", "systemctl", verb, u.unit];
        actionProc.running = true;
    }

    property bool verifying: false
    function verifyPending() {
        if (!page.verifying || userList.running || systemList.running)
            return;
        page.verifying = false;
        var list = page.pendingScope === "user" ? page.userUnits : page.systemUnits;
        var u = null;
        for (var i = 0; i < list.length; ++i)
            if (list[i].unit === page.pendingUnit) { u = list[i]; break; }
        if (u === null) {
            page.actionGood = true;
            page.actionNote = qsTr("Done, but the unit is no longer listed.");
            return;
        }
        var now = u.active + (u.sub !== "" ? " (" + u.sub + ")" : "")
                + (u.enabled !== "" ? " · " + u.enabled : "");
        var ok = page.pendingVerb === "start" || page.pendingVerb === "restart" ? u.active === "active"
               : page.pendingVerb === "stop" ? u.active !== "active"
               : page.pendingVerb === "enable" ? u.enabled === "enabled"
               : page.pendingVerb === "disable" ? u.enabled === "disabled"
               : true;
        page.actionGood = ok;
        page.actionNote = ok
            ? qsTr("Done · ") + u.unit + qsTr(" now reads ") + now + "."
            : qsTr("The change finished, but ") + u.unit + qsTr(" reads ") + now
              + qsTr(". It may have exited or failed · see Logs.");
    }

    Process {
        id: actionProc
        running: false
        property string err: ""
        stderr: StdioCollector {
            onStreamFinished: actionProc.err = String(this.text).trim()
        }
        onExited: function (code) {
            page.actionGood = false;
            if (code === 124 || code === 137) {
                page.actionNote = qsTr("No answer to the password prompt within a minute, so nothing was changed.");
            } else if (page.pendingScope === "system" && (code === 126 || code === 127)) {
                page.actionNote = qsTr("Administrator permission was not granted, so nothing was changed.");
            } else if (code !== 0) {
                page.actionNote = qsTr("The change (") + page.pendingVerb + qsTr(") failed (error ") + code + ")"
                                + (actionProc.err !== "" ? ": " + actionProc.err.split("\n")[0] : ".");
            } else {
                page.verifying = true;
                page.actionNote = qsTr("Checking…");
            }
            page.refresh();
        }
    }


    readonly property int runningCount: {
        var n = 0;
        for (var i = 0; i < page.units.length; ++i)
            if (page.units[i].active === "active") n++;
        return n;
    }
    readonly property bool probed: page.scope === "user" ? page.userProbed : page.systemProbed
    readonly property string scopeError: page.scope === "user" ? page.userError : page.systemError
    readonly property bool listing: page.scope === "user" ? userList.running : systemList.running

    // ── the words a row shows (batch 5, 2026-11-28) ─────────────────────
    // A unit's state is ONE chip ("Running", "Failed", "Stopped"); whether it starts with the
    // computer is said in its caption in words, instead of a second pill reading "enabled" /
    // "static" / "indirect" beside the first.
    function stateWord(u) {
        if (!u) return "";
        if (u.active === "active") return u.sub === "running" ? qsTr("Running") : qsTr("Active");
        if (u.active === "failed") return qsTr("Failed");
        if (u.active === "inactive") return qsTr("Stopped");
        if (u.active === "activating") return qsTr("Starting");
        if (u.active === "deactivating") return qsTr("Stopping");
        return u.active === "" ? "" : u.active.charAt(0).toUpperCase() + u.active.substring(1);
    }
    function stateTone(u) {
        if (!u) return "dim";
        if (u.active === "active") return "ok";
        if (u.active === "failed") return "hot";
        if (u.active === "activating" || u.active === "deactivating") return "warn";
        return "dim";
    }
    function startupWords(e) {
        if (e === "enabled" || e === "enabled-runtime") return qsTr("starts with the computer");
        if (e === "disabled") return qsTr("does not start by itself");
        if (e === "static" || e === "indirect") return qsTr("started by other services when needed");
        if (e === "masked" || e === "masked-runtime") return qsTr("blocked from starting");
        if (e === "generated" || e === "transient") return qsTr("made while the computer runs");
        if (e === "alias" || e === "linked" || e === "linked-runtime") return qsTr("another name for a service");
        return e;
    }
    function unitCaption(u) {
        if (!u) return "";
        var bits = [];
        if (u.description !== "" && u.description !== u.unit) bits.push(u.description);
        if (u.enabled !== "") bits.push(page.startupWords(u.enabled));
        return bits.join(" · ");
    }

    ownStage: true

    // ══ THE ROLL CALL (T-0146): what the page opens on ═══════════════════════════════════════════
    // Every service of both lists stands in a row as one stroke of light: a failed one first, tall and red, the running
    // ones lit, the stopped ones glass. What has failed is said first, by name, in both lists at once (the page used to
    // count only the list it was showing): press a name and it is the selected service, ready to be restarted.
    // Nothing new is read: these are the two lists the page already holds.
    function tally(list) {
        var t = { run: 0, failed: 0, total: list.length };
        for (var i = 0; i < list.length; ++i) {
            if (list[i].active === "active") t.run++;
            else if (list[i].active === "failed") t.failed++;
        }
        return t;
    }
    readonly property var mine: page.tally(page.userUnits)
    readonly property var theirs: page.tally(page.systemUnits)
    readonly property var failedAll: {
        var out = [], i;
        for (i = 0; i < page.userUnits.length; ++i)
            if (page.userUnits[i].active === "failed") out.push({ unit: page.userUnits[i].unit, scope: "user" });
        for (i = 0; i < page.systemUnits.length; ++i)
            if (page.systemUnits[i].active === "failed") out.push({ unit: page.systemUnits[i].unit, scope: "system" });
        return out;
    }
    readonly property bool bothProbed: page.userProbed && page.systemProbed
    readonly property bool noneRead: page.bothProbed && page.userError !== "" && page.systemError !== ""
    // one of the two lists was not read: said first, and nothing is called well or counted as if both were read
    readonly property string oneUnread: !page.bothProbed || page.noneRead ? "" : page.userError !== "" ? page.userError : page.systemError
    function pick(unit, scope) {
        page.scope = scope;
        page.selected = unit;
        page.selectedScope = scope;
        page.actionNote = "";
        Qt.callLater(page.reveal, sel);
    }
    component Lane: Item {
        id: lane
        property string name: ""
        property var units: []
        property var count: ({ run: 0, failed: 0, total: 0 })
        property bool current: false
        property bool known: false
        property string error: ""
        signal chosen()
        // one stroke for a service; with more services than strokes fit, a stroke stands for a few and shows the worst
        readonly property int room: Math.max(1, Math.floor(strokes.width / 4))
        readonly property int per: Math.max(1, Math.ceil(lane.units.length / lane.room))
        readonly property var cells: {
            var out = [];
            for (let i = 0; i < lane.units.length; i += lane.per) {
                let w = 2;
                for (let j = i; j < Math.min(lane.units.length, i + lane.per); ++j)
                    w = Math.min(w, lane.units[j].active === "failed" ? 0 : lane.units[j].active === "active" ? 1 : 2);
                out.push(w);
            }
            return out;
        }
        Layout.fillWidth: true
        implicitHeight: 44
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: lane.name + ": " + (lane.error !== "" ? lane.error : !lane.known ? qsTr("Reading…")
                         : qsTr("%1 running, %2 failed, %3 listed").arg(lane.count.run).arg(lane.count.failed).arg(lane.count.total))
        Accessible.onPressAction: lane.chosen()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { lane.chosen(); ev.accepted = true; }
        }
        SetHero.Tag { id: laneName; y: 0; text: lane.name; on: lane.current }
        Text {
            anchors.right: parent.right
            y: 0
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: lane.error !== "" ? lane.error : !lane.known ? qsTr("Reading…") : lane.count.total === 0 ? qsTr("Nothing listed")
                  : qsTr("%1 running").arg(lane.count.run) + " \u00b7 " + (lane.count.failed > 0 ? qsTr("%1 failed").arg(lane.count.failed) : qsTr("None failed"))
                    + " \u00b7 " + qsTr("of %1 listed").arg(lane.count.total)
            color: lane.count.failed > 0 ? Theme.swText : Theme.swLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            font.features: ({ "tnum": 1 })
        }
        Item {
            id: strokes
            x: 0; y: 20
            width: parent.width; height: 20
            Repeater {
                model: lane.cells
                Rectangle {
                    required property int index
                    required property int modelData
                    x: index * 4
                    width: 3
                    height: modelData === 0 ? 20 : modelData === 1 ? 14 : 6
                    y: 20 - height
                    color: modelData === 0 ? Theme.swaDangerMi : modelData === 1 ? Theme.soften(Theme.swaOkMi, lane.current ? 0.9 : 0.5) : Theme.mbA(lane.current ? 0.20 : 0.12)
                }
            }
            Rectangle { y: 21; width: parent.width; height: 1; color: Theme.soften(Theme.swaPlumLit, lane.current || laneHov.hovered ? 0.5 : 0.22) }
        }
        HoverHandler { id: laneHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: lane.chosen() }
        FocusRing { anchors.fill: parent; anchors.margins: -Theme.s2; active: lane.activeFocus; radius: Theme.r1 }
    }
    // a name somebody else wrote, cut to what a pill can hold (the page's own rows show it whole)
    function brief(s) { s = String(s || ""); return s.length > 34 ? s.slice(0, 33) + "\u2026" : s; }
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Services")
            tone: page.noneRead || page.oneUnread !== "" || page.failedAll.length > 0 ? "bad" : !page.bothProbed ? "dim" : "ok"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    // what is wrong comes first: the lists cannot be read, then what has failed
                    title: !page.bothProbed ? qsTr("Reading the services") : page.noneRead ? qsTr("Services cannot be read")
                         : page.oneUnread !== "" ? page.oneUnread
                         : page.failedAll.length > 0 ? (page.failedAll.length === 1 ? qsTr("1 service has failed") : qsTr("%1 services have failed").arg(page.failedAll.length))
                         : page.mine.total + page.theirs.total === 0 ? qsTr("No services were listed") : qsTr("All services are well")
                    sub: page.noneRead ? page.userError + " " + qsTr("Read the list again above to retry.")
                       : page.oneUnread !== "" ? (page.failedAll.length === 0 ? qsTr("The other list was read and nothing in it has failed. Read the list again above to retry.")
                                                  : page.failedAll.length === 1 ? qsTr("In the list that was read, 1 service has failed.") : qsTr("In the list that was read, %1 services have failed.").arg(page.failedAll.length))
                       : page.failedAll.length > 0 ? qsTr("Press one to select it, then restart it. Logs says why it stopped.")
                       : page.scope === "user" ? qsTr("The programs that run in the background for you") : qsTr("The programs that run in the background for the whole computer")
                }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: page.bothProbed && !page.noneRead && page.oneUnread === "" ? String(page.mine.run + page.theirs.run) : ""; caption: qsTr("Running") }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: page.bothProbed && !page.noneRead && (page.oneUnread === "" || page.failedAll.length > 0) ? String(page.failedAll.length) : ""; caption: qsTr("Failed"); hot: page.failedAll.length > 0 }
            }
            // what has failed, by name
            Flow {
                visible: page.failedAll.length > 0
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: page.failedAll.slice(0, 6)
                    SetHero.Pill {
                        id: failedPill
                        required property var modelData
                        tone: "bad"
                        label: failedPill.modelData.scope === "user" ? qsTr("Mine") : qsTr("System")
                        value: page.brief(failedPill.modelData.unit.replace(/\.service$/, ""))
                        go: function () { page.pick(failedPill.modelData.unit, failedPill.modelData.scope); }
                    }
                }
                SetHero.Pill {
                    visible: page.failedAll.length > 6
                    value: qsTr("and %1 more").arg(page.failedAll.length - 6)
                    go: function () { page.stateFilter = "failed"; page.reveal(listCard); }
                }
            }
            Lane { name: qsTr("Mine"); units: page.userUnits; count: page.mine; current: page.scope === "user"; known: page.userProbed; error: page.userError; onChosen: { page.scope = "user"; page.reveal(listCard); } }
            Lane { name: qsTr("System"); units: page.systemUnits; count: page.theirs; current: page.scope === "system"; known: page.systemProbed; error: page.systemError; onChosen: { page.scope = "system"; page.reveal(listCard); } }
            // the pills and what stands beside them share a row only while the widest pill fits there: a longer
            // language or larger text puts the actions on a row of their own, and no pill runs under them
            GridLayout {
                id: foot
                Layout.fillWidth: true
                readonly property real widest: {
                    let m = 0;
                    for (let i = 0; i < pills.children.length; ++i)
                        if (pills.children[i].visible) m = Math.max(m, pills.children[i].implicitWidth);
                    return m;
                }
                columns: acts.implicitWidth + foot.widest + Theme.s5 <= foot.width ? 2 : 1
                columnSpacing: Theme.s5
                rowSpacing: Theme.s4
                Flow {
                    id: pills
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s3
                    SetHero.Pill { label: qsTr("Show"); value: page.scope === "user" ? qsTr("My services") : qsTr("System services"); go: function () { page.reveal(findCard); } }
                    SetHero.Pill { visible: page.selectedUnit !== null; label: qsTr("Selected service"); value: page.brief(page.selected.replace(/\.service$/, "")); tone: page.selectedUnit !== null && page.selectedUnit.active === "failed" ? "bad" : page.selectedUnit !== null && page.selectedUnit.active === "active" ? "ok" : ""; go: function () { page.reveal(sel); } }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Logs"); icon: "doc"; onClicked: Bus.openSettings("logs") }
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Refresh"); icon: "refresh"; busy: userList.running || systemList.running; busyText: qsTr("Reading…"); onClicked: page.refresh() }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Units")
        status: !page.probed ? qsTr("Reading…")
                : page.scopeError !== "" ? qsTr("Unreadable")
                : page.units.length === 0 ? qsTr("Nothing listed")
                : page.failedCount > 0 ? qsTr("%1 failed").arg(page.failedCount) : qsTr("None failed")
        level: !page.probed || page.units.length === 0 ? -1
               : page.scopeError !== "" ? 1 : (page.failedCount > 0 ? 2 : 0)
        live: page.scope === "user" ? qsTr("your services") : qsTr("system services")
        readouts: [
            { label: qsTr("Running"), value: page.probed ? String(page.runningCount) : "—" },
            { label: qsTr("Failed"), value: page.probed ? String(page.failedCount) : "—",
              level: page.failedCount > 0 ? 2 : 0 },
            { label: qsTr("Listed"), value: page.probed ? String(page.units.length) : "—" }
        ]
    }

    // ══ FIND ═══════════════════════════════════════════════════════════
    SetCard {
        id: findCard
        heading: qsTr("Find a service")
        tone: page.tone

        SetRow {
            icon: "gear"
            title: qsTr("Which services")
            sub: page.scope === "user"
                 ? qsTr("Your own · no password needed")
                 : qsTr("The whole computer's · changes ask for a password")

            SetChoice {
                id: scopeChoice
                tone: page.tone
                value: page.scope
                options: [
                    { value: "user",   label: qsTr("Mine") },
                    { value: "system", label: qsTr("System") }
                ]
                onChosen: function (v) {
                    scopeChoice.value = Qt.binding(function () { return page.scope; });
                    page.scope = v;
                }
            }
        }

        SetRow {
            icon: "filter"
            title: qsTr("Show")
            sub: !page.probed ? qsTr("Reading the list")
                 : (page.scope === "user" ? page.userError : page.systemError) !== "" ? qsTr("This list could not be read")
                 : page.failedCount > 0
                 ? (page.failedCount === 1 ? qsTr("1 has failed") : qsTr("%1 have failed").arg(page.failedCount))
                 : qsTr("Nothing has failed")

            SetChoice {
                id: stateChoice
                tone: page.tone
                value: page.stateFilter
                options: [
                    { value: "all",      label: qsTr("All") },
                    { value: "active",   label: qsTr("Running") },
                    { value: "failed",   label: qsTr("Failed") },
                    { value: "inactive", label: qsTr("Stopped") }
                ]
                onChosen: function (v) {
                    stateChoice.value = Qt.binding(function () { return page.stateFilter; });
                    page.stateFilter = v;
                }
            }
        }

        SetRow {
            icon: "search"
            title: qsTr("Filter")
            sub: qsTr("Matches the name or the description")

            SetField {
                implicitWidth: 240
                placeholder: qsTr("Filter…")
                onEdited: function (t) { page.query = t; }
            }
        }

        // Refresh had shared the Filter row's trailing slot (field + button); it is its own row now.
        SetRow {
            icon: "refresh"
            title: qsTr("Read the list again")
            sub: qsTr("Services start and stop by themselves · the list was read when this page opened")

            SetButton {
                text: qsTr("Refresh")
                icon: "refresh"
                tone: page.tone
                busy: userList.running || systemList.running
                busyText: qsTr("Reading…")
                onClicked: page.refresh()
            }
        }
    }

    // ══ SELECTED ═══════════════════════════════════════════════════════
    // Every action is its own row with its one button (batch 5: they were a strip of five buttons
    // under the row, outside it), and only the actions that can be taken NOW are shown (grammar 9c:
    // no greyed buttons): Start for a unit that is not running, Stop and Restart for one that is,
    // Enable or Disable by its start-up setting. While one action runs the others step aside, and
    // the Result row says what is happening.
    SetCard {
        id: sel
        heading: qsTr("Selected service")
        tone: page.tone
        visible: page.selectedUnit !== null || page.actionNote !== ""
        note: page.selectedScope === "system"
              ? qsTr("System services ask for an administrator password. Stop and Disable need a second click.")
              : qsTr("Your own services change without a password. Stop and Disable need a second click.")

        readonly property bool acts: page.selectedUnit !== null && !page.isCore(page.selected)
        readonly property bool up: page.selectedUnit !== null && page.selectedUnit.active === "active"
        readonly property bool session: page.isSession(page.selected)
        function free(verb) { return !actionProc.running || page.pendingVerb === verb; }

        SetRow {
            visible: page.selectedUnit !== null
            icon: "gear"
            title: page.selectedUnit ? page.selectedUnit.unit : ""
            sub: page.unitCaption(page.selectedUnit)
            chip: page.stateWord(page.selectedUnit)
            chipTone: page.stateTone(page.selectedUnit)
        }

        SetRow {
            visible: page.selectedUnit !== null && page.isCore(page.selected)
            icon: "lock"
            title: qsTr("Protected")
            sub: qsTr("A core service · stopping or restarting it could end your session, so no action is offered")
        }

        SetRow {
            visible: sel.acts && !sel.up && sel.free("start")
            icon: "play"
            title: qsTr("Start it")
            sub: qsTr("Runs it now · whether it starts with the computer stays as it is")
            SetButton {
                text: qsTr("Start")
                icon: "play"
                tone: page.tone
                busy: actionProc.running && page.pendingVerb === "start"
                busyText: qsTr("Starting…")
                onClicked: page.run("start", page.selectedUnit, page.selectedScope)
            }
        }

        SetRow {
            visible: sel.acts && sel.up && !sel.session && sel.free("stop")
            icon: "stop"
            title: qsTr("Stop it")
            sub: qsTr("Ends it now · it may start again at the next sign-in")
            SetButton {
                text: qsTr("Stop")
                icon: "stop"
                danger: true
                confirmText: qsTr("Click again to stop")
                tone: page.tone
                busy: actionProc.running && page.pendingVerb === "stop"
                busyText: qsTr("Stopping…")
                onClicked: page.run("stop", page.selectedUnit, page.selectedScope)
            }
        }

        SetRow {
            visible: sel.acts && sel.up && sel.free("restart")
            icon: "refresh"
            title: qsTr("Restart it")
            sub: qsTr("Stops it and starts it again, so it picks up changed settings")
            SetButton {
                text: qsTr("Restart")
                icon: "refresh"
                tone: page.tone
                busy: actionProc.running && page.pendingVerb === "restart"
                busyText: qsTr("Restarting…")
                onClicked: page.run("restart", page.selectedUnit, page.selectedScope)
            }
        }

        SetRow {
            visible: sel.acts && page.canToggleEnable(page.selectedUnit)
                     && page.selectedUnit.enabled === "disabled" && sel.free("enable")
            icon: "rocket"
            title: qsTr("Start with the computer")
            sub: qsTr("It does not start by itself now")
            SetButton {
                text: qsTr("Enable")
                icon: "check"
                tone: page.tone
                busy: actionProc.running && page.pendingVerb === "enable"
                busyText: qsTr("Enabling…")
                onClicked: page.run("enable", page.selectedUnit, page.selectedScope)
            }
        }

        SetRow {
            visible: sel.acts && page.canToggleEnable(page.selectedUnit) && !sel.session
                     && page.selectedUnit.enabled === "enabled" && sel.free("disable")
            icon: "rocket"
            title: qsTr("Stop starting with the computer")
            sub: qsTr("It starts by itself now · it keeps running until stopped")
            SetButton {
                text: qsTr("Disable")
                icon: "ban"
                danger: true
                confirmText: qsTr("Click again to disable")
                tone: page.tone
                busy: actionProc.running && page.pendingVerb === "disable"
                busyText: qsTr("Disabling…")
                onClicked: page.run("disable", page.selectedUnit, page.selectedScope)
            }
        }

        SetRow {
            visible: sel.acts && (sel.session || !page.canToggleEnable(page.selectedUnit))
            icon: "lock"
            title: qsTr("Limits")
            sub: sel.session
                 ? qsTr("A session service · it can be restarted here, but not stopped or turned off")
                 : qsTr("Other services decide when it starts (%1), so Enable and Disable are not offered")
                   .arg(page.selectedUnit ? (page.startupWords(page.selectedUnit.enabled) || qsTr("no setting")) : "")
        }

        SetRow {
            visible: page.actionNote !== ""
            icon: actionProc.running || page.verifying ? "clock" : (page.actionGood ? "check" : "warn")
            title: qsTr("Result")
            sub: page.actionNote
        }
    }

    // ══ LIST ═══════════════════════════════════════════════════════════
    // The list's states are ROWS, as Health draws "Listing services…" (batch 5: they were centred
    // hero cards, and the finished-but-empty list said "Reading…" for ever). Reading, could not
    // read, nothing listed and nothing matches each say what is happening and what to do.
    SetCard {
        id: listCard
        heading: page.scope === "user" ? qsTr("My services") : qsTr("System services")
        tone: page.tone

        SetRow {
            visible: !page.probed || (page.listing && page.units.length === 0)
            icon: "clock"
            title: qsTr("Listing services…")
            sub: qsTr("Asking systemd what is installed and what is running · this takes a moment")
        }

        SetRow {
            visible: page.probed && !page.listing && page.scopeError !== ""
            icon: "warn"
            title: qsTr("The services could not be read")
            sub: page.scopeError + " " + qsTr("Read the list again above to retry.")
        }

        SetRow {
            visible: page.probed && !page.listing && page.scopeError === "" && page.units.length === 0
            icon: "list"
            title: qsTr("No services were listed")
            sub: qsTr("systemd answered with an empty list, which happens when Settings cannot reach it · Refresh asks again")
        }

        SetRow {
            visible: page.probed && page.units.length > 0 && page.filtered.length === 0
            icon: "search"
            title: qsTr("No service matches")
            sub: qsTr("Try another filter, or show All")
        }

        SetRow {
            visible: page.filtered.length > page.rowCap
            icon: "list"
            title: qsTr("Showing the first %1 of %2").arg(page.rowCap).arg(page.filtered.length)
            sub: qsTr("Narrow the filter to see the rest")
        }

        Repeater {
            model: page.filtered.slice(0, page.rowCap)

            delegate: SetRow {
                id: unitRow
                required property var modelData
                icon: "gear"
                title: modelData.unit.replace(/\.service$/, "")
                sub: page.unitCaption(modelData)
                chip: page.stateWord(modelData)
                chipTone: page.stateTone(modelData)
                navigates: true
                onActivated: {
                    page.selected = unitRow.modelData.unit;
                    page.selectedScope = page.scope;
                    page.actionNote = "";
                }
            }
        }
    }
}
