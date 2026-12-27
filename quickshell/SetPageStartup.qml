pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Apps ▸ Startup apps.   TRK-4300.
//
// What starts by itself when you sign in, and a switch for each.
//
// ── where the list comes from ───────────────────────────────────────────
// Two sources, and they are NOT the same kind of thing:
//
//   XDG autostart   ~/.config/autostart/*.desktop and /etc/xdg/autostart.
//                   hyprland.conf runs `dex --autostart --environment
//                   Hyprland`, and dex is what reads these — so "on" here
//                   means what dex will do: not Hidden=true, OnlyShowIn /
//                   NotShowIn allow Hyprland, TryExec present. dex ignores
//                   X-GNOME-Autostart-enabled, so that key alone does not
//                   turn an entry off; the helper writes it anyway so other
//                   desktops agree.
//   exec-once       lines in hyprland.conf and the files it sources. They
//                   are the desktop's own plumbing (the shell, the idle
//                   daemon, the clipboard) and are shown READ-ONLY. A switch
//                   that edits the compositor config is how a person turns
//                   off the bar by accident.
//
// ── how a switch writes ─────────────────────────────────────────────────
// settings-io.py `startup-set NAME on|off`: a user override of the same name
// in ~/.config/autostart with Hidden=true/false. /etc is never edited. A
// user file it rewrites is copied first to
// ~/.local/state/nyxus/autostart-backup/ (no-delete rule). A blank stand-in
// (Exec=/bin/true, the 2026-09-08 blueman / nm-applet masks) turned back on
// becomes a copy of the real system entry, so "on" starts the real program.
// The list is re-read after every write; the switch shows the file, never the
// click.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Startup apps")
    blurb: qsTr("What opens by itself when you sign in.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))

    property var entries: []
    property var hypr: []
    property bool dex: true
    property bool probed: false
    property bool failed: false
    property string busyFile: ""
    property string note: ""
    property var addable: []
    property string addPick: ""
    // batch 5: the installed-apps list's own state, said on its row (it was a floating amber line
    // at the top of the page, "Could not read the startup apps.", outside every section)
    property bool appsProbed: false
    property bool appsFailed: false
    readonly property string addPickLabel: {
        for (let i = 0; i < page.addable.length; ++i)
            if (String(page.addable[i].value) === page.addPick)
                return String(page.addable[i].label || page.addPick);
        return page.addPick;
    }

    function reload() {
        if (!listProc.running)
            listProc.running = true;
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
        appsProc.running = true;
    }

    Component.onCompleted: { page.reload(); appsProc.running = true; }

    Process {
        id: listProc
        running: false
        command: ["python3", page.io, "startup-list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.probed = true;
                if (!v || !v.ok) { page.failed = true; return; }
                page.failed = false;
                page.entries = v.entries || [];
                page.hypr = v.hypr || [];
                page.dex = !!(v.dex && v.dexInstalled);
            }
        }
        onExited: function (code) { if (code !== 0) page.failed = true; }
    }

    Process {
        id: appsProc
        running: false
        command: ["python3", page.io, "startup-apps"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                page.addable = (v && v.apps) ? v.apps : [];
            }
        }
        onExited: function (code) { page.appsProbed = true; page.appsFailed = code !== 0; }
    }

    Process {
        id: setProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v)
                    page.note = qsTr("The change produced no readable answer, so the list below is re-read as it is.");
                else if (!v.ok)
                    page.note = qsTr("Not changed: %1").arg(String(v.error || ""));
                else if (v.label !== undefined)
                    page.note = qsTr("%1 will start the next time you sign in.").arg(String(v.label));
                else
                    page.note = "";
            }
        }
        onRunningChanged: {
            if (!setProc.running) {
                if (page.busyFile === page.addPick)
                    page.addPick = "";
                page.busyFile = "";
                page.reload();
                appsProc.running = true;
            }
        }
    }

    readonly property int enabledCount: {
        var n = 0;
        for (let i = 0; i < page.entries.length; ++i)
            if (page.entries[i].enabled)
                ++n;
        return n;
    }

    function setOn(file, on) {
        if (setProc.running)
            return;
        page.busyFile = file;
        page.note = "";
        setProc.command = ["python3", page.io, "startup-set", String(file), on ? "on" : "off"];
        setProc.running = true;
    }

    function addApp(file) {
        if (setProc.running || file === "")
            return;
        page.busyFile = file;
        page.note = "";
        setProc.command = ["python3", page.io, "startup-add", String(file)];
        setProc.running = true;
    }

    function iconSource(name) {
        if (!name)
            return "";
        if (name.charAt(0) === "/")
            return "file://" + name;
        return Quickshell.iconPath(name, true);
    }

    ownStage: true

    // ══ THE LINE AT SIGN-IN (T-0146): what the page opens on ═════════════════════════════════════
    // What happens when you sign in, left to right on one line: you sign in, the desktop starts its own parts (counted,
    // never switchable), then every app on the list in the order the list holds them. An app that starts stands in its
    // own colour with its light in the glass; one that is switched off is a faint outline of itself. It is the list
    // the page already read: nothing new is asked, and nothing moves by itself.
    readonly property bool listKnown: page.probed && !page.failed
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero.Stage {
            id: stage
            name: qsTr("Startup apps")
            tone: page.probed && page.failed ? "bad" : page.listKnown && !page.dex ? "warn" : page.listKnown && page.enabledCount > 0 ? "ok" : "dim"
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s8
                SetHero.Words {
                    Layout.alignment: Qt.AlignVCenter
                    tone: stage.tone
                    // what is wrong comes first: the list cannot be read, then nothing starts the apps
                    title: !page.probed ? qsTr("Reading what starts by itself") : page.failed ? qsTr("Startup apps cannot be read")
                         : !page.dex ? qsTr("Nothing on this desktop starts these")
                         : page.enabledCount === 0 ? qsTr("Nothing starts by itself") : page.enabledCount === 1 ? qsTr("1 app starts with you") : qsTr("%1 apps start with you").arg(page.enabledCount)
                    sub: page.probed && page.failed ? qsTr("The helper that reads it gave no answer · Settings asks again when it reopens")
                       : page.listKnown && !page.dex ? qsTr("The helper that starts them is missing, so they only start by hand") + " \u00b7 " + qsTr("install the dex package")
                       : qsTr("They open when you sign in. Fewer of them means a quicker start.")
                }
                SetHero.Figure { Layout.alignment: Qt.AlignVCenter; px: Theme.typePx(40); value: page.listKnown ? String(page.enabledCount) : ""; caption: page.listKnown ? qsTr("of %1 listed").arg(page.entries.length) : qsTr("On") }
            }
            // the line
            Item {
                id: line
                Layout.fillWidth: true
                implicitHeight: 96
                readonly property int cell: stage.wide ? 92 : 80
                readonly property int lead: 84 + 112                       // "sign in" and "the desktop"
                readonly property int fits: Math.max(1, Math.floor((line.width - line.lead) / line.cell))
                readonly property var shown: page.entries.slice(0, page.entries.length > line.fits ? line.fits - 1 : line.fits)
                SetHero.Rule { y: 24; width: parent.width; half: true; strength: page.listKnown && page.dex ? 0.6 : 0.25 }
                Row {
                    // you sign in
                    Item {
                        width: 84; height: line.implicitHeight
                        Accessible.ignored: true
                        SetHero.Lamp { x: Theme.s2; y: 24 - height / 2; tone: page.listKnown && page.dex ? "ok" : "dim" }
                        SetHero.Tag { x: 0; y: 56; text: qsTr("Sign in"); on: true }
                    }
                    // the desktop's own parts: one stroke each
                    Item {
                        id: desk
                        width: 112; height: line.implicitHeight
                        Accessible.role: Accessible.StaticText
                        Accessible.name: qsTr("The desktop") + ": " + (page.listKnown ? qsTr("%1 parts of Nyxus itself").arg(page.hypr.length) : "")
                        Row {
                            y: 14
                            spacing: 2
                            Repeater {
                                model: page.listKnown ? Math.min(24, page.hypr.length) : 0
                                Rectangle { width: 2; height: 20; color: Theme.soften(Theme.swaW, 0.55) }
                            }
                        }
                        SetHero.Tag { y: 56; width: parent.width - Theme.s3; text: qsTr("The desktop") }
                        Text {
                            y: 56 + Theme.tMicro + Theme.s3
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: page.listKnown ? String(page.hypr.length) : ""
                            color: Theme.swLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                        }
                    }
                    Repeater {
                        model: line.shown
                        delegate: Item {
                            id: app
                            required property var modelData
                            readonly property bool starts: app.modelData.enabled === true && page.dex
                            width: line.cell; height: line.implicitHeight
                            Accessible.role: Accessible.StaticText
                            Accessible.name: String(app.modelData.name || "") + ": " + (app.starts ? qsTr("starts with the computer") : qsTr("does not start by itself"))
                            SetHero.Mark {
                                x: Theme.s2; y: 4
                                size: 40
                                glow: app.starts ? 0.36 : 0
                                opacity: app.starts ? 1 : 0.32
                                icon: String(app.modelData.icon || "")
                                name: String(app.modelData.name || "")
                                Accessible.ignored: true
                            }
                            Text {
                                x: 0; y: 56
                                width: parent.width - Theme.s3
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: String(app.modelData.name || "")
                                color: app.starts ? Theme.swText : Theme.swHint
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                            SetHero.Tag { x: 0; y: 56 + Theme.tCaption + Theme.s3; text: app.starts ? qsTr("On") : qsTr("Off"); on: app.starts }
                        }
                    }
                    Item {
                        visible: page.entries.length > line.shown.length
                        width: line.cell; height: line.implicitHeight
                        SetHero.Tag { y: 18; text: qsTr("and %1 more").arg(page.entries.length - line.shown.length) }
                    }
                }
            }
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
                    SetHero.Pill { label: qsTr("On"); value: page.listKnown ? page.enabledCount + " \u00b7 " + qsTr("of %1 listed").arg(page.entries.length) : ""; tone: page.listKnown && page.enabledCount > 0 ? "ok" : ""; go: function () { page.reveal(listCard); } }
                    SetHero.Pill { label: qsTr("The desktop"); value: page.listKnown ? qsTr("%1 parts of Nyxus itself").arg(page.hypr.length) : ""; go: function () { page.reveal(deskCard); } }
                    SetHero.Pill { label: qsTr("Helper"); value: !page.probed ? "" : page.dex ? qsTr("Ready") : qsTr("Missing"); tone: page.probed && !page.dex ? "warn" : ""; hollow: true }
                }
                RowLayout {
                    id: acts
                    Layout.alignment: Qt.AlignVCenter | (foot.columns === 2 ? Qt.AlignRight : Qt.AlignLeft)
                    spacing: Theme.s5
                    SetButton { Layout.alignment: Qt.AlignVCenter; text: qsTr("Add an app"); icon: "plus"; onClicked: page.reveal(addCard) }
                }
            }
        }
    }

    // the summary row of the older look (theme_bleed off): exactly as it was
    SetInstGeneric {
        visible: !Theme.mxBleed
        label: qsTr("Startup")
        icon: "rocket"
        status: !page.probed ? qsTr("Reading") : (page.failed ? qsTr("Unreadable") : (page.dex ? qsTr("%1 autostart").arg(page.enabledCount) : qsTr("Start-up tool missing")))
        level: !page.probed ? -1 : ((page.failed || !page.dex) ? 1 : 0)
        live: qsTr("start-up apps")
        readouts: [
            { label: qsTr("Listed"), value: page.probed && !page.failed ? String(page.entries.length) : "—" },
            { label: qsTr("On"), value: page.probed && !page.failed ? String(page.enabledCount) : "—" },
            { label: qsTr("Desktop"), value: page.probed && !page.failed ? String(page.hypr.length) : "—" },
            { label: qsTr("Start-up tool"), value: page.probed ? (page.dex ? qsTr("Active") : qsTr("Missing")) : "—", level: page.probed && !page.dex ? 1 : 0 }
        ]
    }

    SetCard {
        id: listCard
        heading: qsTr("Apps that start when you sign in")
        tone: page.tone
        note: qsTr("Turning one off saves a small override. Apps that came with the system are never edited, and nothing is deleted.")

        SetRow {
            visible: page.probed && !page.failed && !page.dex
            icon: "warn"
            title: qsTr("Nothing on this desktop starts these")
            sub: qsTr("The start-up tool is not set to run, so these switches would have no effect")
        }

        SetRow {
            visible: !page.probed
            icon: "clock"
            title: qsTr("Reading the startup list…")
            sub: qsTr("Looking in your autostart folder and the system's")
        }

        // batch 5: it was a title-only row named "Startup apps" (the page's own name) with no state,
        // drawn "unavailable" with its reason never shown
        SetRow {
            visible: page.probed && page.failed
            icon: "warn"
            title: qsTr("The startup list could not be read")
            sub: qsTr("The helper that reads it gave no answer · Settings asks again when it reopens")
        }

        SetRow {
            visible: page.probed && !page.failed && page.entries.length === 0
            icon: "rocket"
            title: qsTr("Nothing starts by itself")
            sub: qsTr("Add an app below to open it when you sign in")
        }

        // Each app wears its own icon on the app plate (SetAppIcon, the app tier, grammar 9c2), in
        // the row's leading slot. It was a bare 20 px picture laid OVER the row's disc. An entry
        // that cannot be switched stays listed (it does start) and says why instead of hiding.
        Repeater {
            model: page.entries
            delegate: SetRow {
                id: er
                required property var modelData
                lead: SetAppIcon {
                    icon: String(er.modelData.icon || "")
                    name: String(er.modelData.name || "")
                    size: 32
                }
                title: er.modelData.name
                sub: {
                    var s = er.modelData.comment !== "" ? er.modelData.comment : er.modelData.exec;
                    var src = er.modelData.source === "system" ? qsTr("system")
                            : (er.modelData.source === "override" ? qsTr("system, changed by you")
                                                                  : qsTr("yours"));
                    var bits = [];
                    if (s !== "") bits.push(s);
                    bits.push(src);
                    if (!er.modelData.switchable && er.modelData.reason !== "") bits.push(er.modelData.reason);
                    return bits.join(" · ");
                }

                // a Loader, not `visible`: a hidden switch still counts in the row's trailing width
                Loader {
                    active: er.modelData.switchable && page.dex
                    sourceComponent: SetSwitch {
                        tone: page.tone
                        checked: er.modelData.enabled
                        pending: page.busyFile === er.modelData.file
                        enabled: !setProc.running || page.busyFile === er.modelData.file
                        onToggled: function (v) { page.setOn(er.modelData.file, v); }
                    }
                }
            }
        }

        SetRow {
            visible: page.note !== ""
            icon: "rocket"
            title: page.note
        }
    }

    // ONE control per row (batch 5): the picker, then, once an app is picked, the row that adds it.
    // The Add button had sat greyed beside the picker until something was chosen.
    SetCard {
        id: addCard
        heading: qsTr("Add an app")
        tone: page.tone
        note: qsTr("Adds the app so it opens when you sign in. Switch it off above to stop it again.")

        SetRow {
            icon: "plus"
            title: qsTr("App to start at sign-in")
            sub: !page.appsProbed ? qsTr("Looking for installed apps…")
                 : page.appsFailed ? qsTr("The list of installed apps could not be read · Settings asks again when it reopens")
                 : page.addable.length > 0 ? qsTr("%1 installed apps can be added").arg(page.addable.length)
                 : qsTr("Every installed app already starts at sign-in")

            Loader {
                active: page.addable.length > 0
                sourceComponent: SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: page.addPick
                    options: page.addable
                    emptyText: qsTr("Choose an app")
                    onChosen: function (v) { page.addPick = String(v); }
                }
            }
        }

        SetRow {
            visible: page.addPick !== ""
            icon: "rocket"
            title: qsTr("Start %1 at sign-in").arg(page.addPickLabel)
            sub: qsTr("Adds it to the list above, switched on")

            SetButton {
                text: qsTr("Add to startup")
                icon: "plus"
                tone: page.tone
                busy: setProc.running && page.busyFile === page.addPick
                busyText: qsTr("Adding…")
                onClicked: page.addApp(page.addPick)
            }
        }
    }

    // what the desktop itself starts is only known when the list was read
    SetCard {
        id: deskCard
        heading: qsTr("Started by the desktop itself")
        tone: page.tone
        visible: page.probed && !page.failed
        note: qsTr("These keep the desktop running, so they are shown here but cannot be switched off.")

        Repeater {
            model: page.hypr
            delegate: SetRow {
                required property var modelData
                icon: "gear"
                title: modelData.label
                sub: String(modelData.command).length > 110 ? String(modelData.command).substring(0, 107) + "…" : modelData.command
                valueText: String(modelData.file).replace(/^.*\//, "") + ":" + modelData.line
            }
        }

        SetRow {
            visible: page.hypr.length === 0
            icon: "win"
            title: qsTr("Nothing is started by the desktop itself")
            sub: qsTr("No start-up lines were found in the desktop's own settings")
        }
    }
}
