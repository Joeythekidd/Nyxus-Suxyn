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
//   · jeTT / Cerberus / Hades units are never listed and never offered an
//     action (owner: do not touch jeTT). Anything whose name or
//     description matches jett|cerberus|hades is dropped while parsing and
//     only counted, so the page can say one line about it.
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
    blurb: qsTr("Background services — what is running, what failed, and what starts with the computer.")

    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    // "user" | "system"
    property string scope: "user"
    // "all" | "active" | "failed" | "inactive"
    property string stateFilter: "all"
    property string query: ""
    readonly property int rowCap: 150

    property var userUnits: []
    property var systemUnits: []
    property int userHidden: 0
    property int systemHidden: 0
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

    readonly property var units: page.scope === "user" ? page.userUnits : page.systemUnits
    readonly property int hiddenCount: page.scope === "user" ? page.userHidden : page.systemHidden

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
    function isHiddenUnit(name, desc) {
        return /jett|cerberus|hades/i.test(String(name) + " " + String(desc));
    }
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
        if (a < 0 || b < 0)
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
        var hidden = {};
        for (var k = 0; k < units.length; ++k) {
            var u = units[k];
            var name = String(u.unit || "");
            if (!/\.service$/.test(name)) continue;
            if (page.isHiddenUnit(name, u.description)) { hidden[name] = true; continue; }
            if (u.load === "not-found" && u.active !== "failed") continue;
            map[name] = { unit: name, load: String(u.load || ""),
                          active: String(u.active || ""), sub: String(u.sub || ""),
                          description: String(u.description || ""), enabled: "" };
        }
        for (var m = 0; m < files.length; ++m) {
            var f = files[m];
            var fn = String(f.unit_file || "");
            if (!/\.service$/.test(fn) || /@\.service$/.test(fn)) continue;
            if (page.isHiddenUnit(fn, "")) { hidden[fn] = true; continue; }
            if (map[fn] === undefined)
                map[fn] = { unit: fn, load: "", active: "inactive", sub: "dead",
                            description: "", enabled: "" };
            map[fn].enabled = String(f.state || "");
        }
        var out = [];
        for (var n in map) {
            // A description can only be checked once it is known.
            if (page.isHiddenUnit(n, map[n].description)) { hidden[n] = true; continue; }
            out.push(map[n]);
        }
        out.sort(function (x, y) {
            var r = (x.active === "failed" ? 0 : x.active === "active" ? 1 : 2)
                  - (y.active === "failed" ? 0 : y.active === "active" ? 1 : 2);
            return r !== 0 ? r : (x.unit < y.unit ? -1 : x.unit > y.unit ? 1 : 0);
        });
        return { units: out, hidden: Object.keys(hidden).length };
    }

    // One script, two lists, for either scope. `$1` is "--user" or "--system".
    readonly property string listScript:
        'if systemctl "$1" list-units --type=service --all --output=json --no-pager >/dev/null 2>&1; then\n'
      + '  echo @@UNITS; systemctl "$1" list-units --type=service --all --output=json --no-pager\n'
      + '  echo; echo @@FILES; systemctl "$1" list-unit-files --type=service --output=json --no-pager\n'
      + 'else\n'
      + '  echo @@PLAIN; echo @@UNITS; systemctl "$1" list-units --type=service --all --plain --no-legend --no-pager\n'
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
                    page.userError = qsTr("systemctl --user did not answer in a form this page can read.");
                } else {
                    page.userError = "";
                    page.userUnits = r.units;
                    page.userHidden = r.hidden;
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
                    page.systemError = qsTr("systemctl did not answer in a form this page can read.");
                } else {
                    page.systemError = "";
                    page.systemUnits = r.units;
                    page.systemHidden = r.hidden;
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

    Component.onCompleted: page.refresh()

    // ── actions ─────────────────────────────────────────────────────────
    function run(verb, u, scope) {
        if (!u || actionProc.running)
            return;
        // Belt and braces: the buttons are already hidden for these.
        if (page.isHiddenUnit(u.unit, u.description) || page.isCore(u.unit))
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
            : ["env", page.execPath, "timeout", "-k", "5", "60",
               "pkexec", "systemctl", verb, u.unit];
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
        page.actionNote = ok
            ? qsTr("Done — ") + u.unit + qsTr(" now reads ") + now + "."
            : qsTr("systemctl finished, but ") + u.unit + qsTr(" reads ") + now
              + qsTr(". It may have exited or failed — see Logs.");
    }

    Process {
        id: actionProc
        running: false
        property string err: ""
        stderr: StdioCollector {
            onStreamFinished: actionProc.err = String(this.text).trim()
        }
        onExited: function (code) {
            if (code === 124 || code === 137) {
                page.actionNote = qsTr("No answer to the password prompt within a minute, so nothing was changed.");
            } else if (page.pendingScope === "system" && (code === 126 || code === 127)) {
                page.actionNote = qsTr("Administrator permission was not granted, so nothing was changed.");
            } else if (code !== 0) {
                page.actionNote = qsTr("systemctl ") + page.pendingVerb + qsTr(" failed (exit ") + code + ")"
                                + (actionProc.err !== "" ? ": " + actionProc.err.split("\n")[0] : ".");
            } else {
                page.verifying = true;
                page.actionNote = qsTr("Checking…");
            }
            page.refresh();
        }
    }

    // ══ FIND ═══════════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Find a service")
        tone: page.tone
        note: page.hiddenCount > 0
              ? qsTr("Security agent units (jeTT / Cerberus) are not listed here and are managed on their own.")
              : ""

        SetRow {
            glyph: ""
            title: qsTr("Which services")
            sub: page.scope === "user"
                 ? qsTr("Your own session's services — no password needed")
                 : qsTr("The whole computer's services — changes ask for an administrator password")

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
            glyph: ""
            title: qsTr("Show")
            sub: page.failedCount > 0
                 ? (page.failedCount === 1 ? qsTr("1 service has failed") : page.failedCount + qsTr(" services have failed"))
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
            glyph: ""
            title: qsTr("Filter")
            sub: qsTr("Matches the name or the description")

            RowLayout {
                spacing: Theme.s3

                Pane {
                    implicitWidth: 220
                    implicitHeight: 28
                    elevation: 1
                    radius: Theme.r1
                    fill: Theme.soften(Theme.void_, 0.50)
                    focusLevel: filterField.activeFocus ? 1.0 : 0.0

                    Rectangle {
                        anchors.fill: parent
                        radius: Theme.r1
                        color: "transparent"
                        border.width: 1
                        border.color: filterField.activeFocus
                                      ? Theme.paintLayers.glacier[0]
                                      : Theme.soften(Theme.text, 0.14)
                    }

                    TextInput {
                        id: filterField
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s4
                        verticalAlignment: TextInput.AlignVCenter
                        color: Theme.text
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        selectByMouse: true
                        clip: true
                        onTextEdited: page.query = text
                    }
                }

                SetButton {
                    text: qsTr("Refresh")
                    glyph: ""
                    tone: page.tone
                    busy: userList.running || systemList.running
                    onClicked: page.refresh()
                }
            }
        }
    }

    // ══ SELECTED ═══════════════════════════════════════════════════════
    SetCard {
        heading: qsTr("Selected service")
        tone: page.tone
        visible: page.selectedUnit !== null || page.actionNote !== ""
        note: page.selectedScope === "system"
              ? qsTr("System services ask for an administrator password. Stop and Disable need a second click.")
              : qsTr("Your own services change without a password. Stop and Disable need a second click.")

        SetRow {
            visible: page.selectedUnit !== null
            glyph: ""
            title: page.selectedUnit ? page.selectedUnit.unit : ""
            sub: page.selectedUnit
                 ? ((page.selectedUnit.description !== "" ? page.selectedUnit.description + " · " : "")
                    + page.selectedUnit.active
                    + (page.selectedUnit.sub !== "" ? " (" + page.selectedUnit.sub + ")" : "")
                    + (page.selectedUnit.enabled !== "" ? " · " + page.selectedUnit.enabled : ""))
                 : ""
        }

        SetRow {
            visible: page.selectedUnit !== null && page.isCore(page.selected)
            title: qsTr("Protected")
            sub: qsTr("A core service — stopping or restarting it would end the session or lock the computer, so Settings offers no action on it.")
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.bottomMargin: Theme.s3
            spacing: Theme.s3
            visible: page.selectedUnit !== null && !page.isCore(page.selected)

            SetButton {
                text: qsTr("Start")
                glyph: ""
                tone: page.tone
                enabled: !actionProc.running && page.selectedUnit !== null
                         && page.selectedUnit.active !== "active"
                busy: actionProc.running && page.pendingVerb === "start"
                onClicked: page.run("start", page.selectedUnit, page.selectedScope)
            }
            SetButton {
                text: qsTr("Stop")
                glyph: ""
                danger: true
                confirmText: qsTr("Click again to stop")
                tone: page.tone
                visible: !page.isSession(page.selected)
                enabled: !actionProc.running && page.selectedUnit !== null
                         && page.selectedUnit.active === "active"
                busy: actionProc.running && page.pendingVerb === "stop"
                onClicked: page.run("stop", page.selectedUnit, page.selectedScope)
            }
            SetButton {
                text: qsTr("Restart")
                glyph: ""
                tone: page.tone
                enabled: !actionProc.running && page.selectedUnit !== null
                busy: actionProc.running && page.pendingVerb === "restart"
                onClicked: page.run("restart", page.selectedUnit, page.selectedScope)
            }
            SetButton {
                text: qsTr("Enable")
                glyph: ""
                tone: page.tone
                visible: page.canToggleEnable(page.selectedUnit)
                enabled: !actionProc.running && page.selectedUnit !== null
                         && page.selectedUnit.enabled === "disabled"
                busy: actionProc.running && page.pendingVerb === "enable"
                onClicked: page.run("enable", page.selectedUnit, page.selectedScope)
            }
            SetButton {
                text: qsTr("Disable")
                glyph: ""
                danger: true
                confirmText: qsTr("Click again to disable")
                tone: page.tone
                visible: page.canToggleEnable(page.selectedUnit) && !page.isSession(page.selected)
                enabled: !actionProc.running && page.selectedUnit !== null
                         && page.selectedUnit.enabled === "enabled"
                busy: actionProc.running && page.pendingVerb === "disable"
                onClicked: page.run("disable", page.selectedUnit, page.selectedScope)
            }
            Item { Layout.fillWidth: true }
        }

        SetRow {
            visible: page.selectedUnit !== null && !page.isCore(page.selected)
                     && (page.isSession(page.selected) || !page.canToggleEnable(page.selectedUnit))
            title: qsTr("Limits")
            sub: page.isSession(page.selected)
                 ? qsTr("A session service — it can be restarted here, but not stopped or disabled.")
                 : qsTr("Its start-up state is \"") + (page.selectedUnit ? page.selectedUnit.enabled || "none" : "")
                   + qsTr("\", which is set by other units, so Enable and Disable are not offered.")
        }

        SetRow {
            visible: page.actionNote !== ""
            title: qsTr("Result")
            sub: page.actionNote
        }
    }

    // ══ LIST ═══════════════════════════════════════════════════════════
    SetCard {
        heading: page.scope === "user" ? qsTr("My services") : qsTr("System services")
        tone: page.tone
        note: page.filtered.length > page.rowCap
              ? qsTr("Showing the first ") + page.rowCap + qsTr(" of ") + page.filtered.length
                + qsTr(". Narrow the filter to see the rest.")
              : ""

        SetRow {
            visible: (page.scope === "user" ? page.userError : page.systemError) !== ""
            title: qsTr("Could not read services")
            sub: page.scope === "user" ? page.userError : page.systemError
        }

        SetRow {
            visible: (page.scope === "user" ? page.userProbed : page.systemProbed)
                     && page.filtered.length === 0
            title: page.units.length === 0 ? qsTr("Reading…") : qsTr("No service matches")
            sub: page.units.length === 0 ? "" : qsTr("Try another filter, or show All.")
        }

        Repeater {
            model: page.filtered.slice(0, page.rowCap)

            delegate: SetRow {
                id: unitRow
                required property var modelData
                title: modelData.unit.replace(/\.service$/, "")
                sub: modelData.description !== "" && modelData.description !== modelData.unit
                     ? modelData.description : ""
                navigates: true
                onActivated: {
                    page.selected = unitRow.modelData.unit;
                    page.selectedScope = page.scope;
                    page.actionNote = "";
                }

                RowLayout {
                    spacing: Theme.s2

                    Rectangle {
                        readonly property color ink: unitRow.modelData.active === "active" ? Theme.ok
                                                   : unitRow.modelData.active === "failed" ? Theme.danger
                                                   : Theme.textDim
                        implicitWidth: stateText.implicitWidth + 2 * Theme.s3
                        implicitHeight: 18
                        radius: 9
                        color: Theme.soften(ink, 0.14)
                        border.width: 1
                        border.color: Theme.soften(ink, 0.45)
                        Text {
                            id: stateText
                            anchors.centerIn: parent
                            text: unitRow.modelData.active === "active"
                                  ? (unitRow.modelData.sub === "running" ? qsTr("running") : qsTr("active"))
                                  : unitRow.modelData.active === "failed" ? qsTr("failed")
                                  : unitRow.modelData.active
                            color: parent.ink
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }

                    Rectangle {
                        visible: unitRow.modelData.enabled !== ""
                        readonly property bool on: unitRow.modelData.enabled === "enabled"
                        implicitWidth: enText.implicitWidth + 2 * Theme.s3
                        implicitHeight: 18
                        radius: 9
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.soften(on ? Theme.tokenAccentInteractive : Theme.textDim, 0.45)
                        Text {
                            id: enText
                            anchors.centerIn: parent
                            text: unitRow.modelData.enabled
                            color: parent.on ? Theme.tokenAccentInteractive : Theme.textDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                }
            }
        }
    }
}
