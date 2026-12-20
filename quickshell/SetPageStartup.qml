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
        for (var i = 0; i < page.entries.length; ++i)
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

    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "rocket"
        heroTitle: !page.probed ? qsTr("Reading what starts by itself") : page.failed ? qsTr("Startup apps cannot be read") : page.enabledCount === 0 ? qsTr("Nothing starts by itself") : page.enabledCount === 1 ? qsTr("1 app starts with you") : qsTr("%1 apps start with you").arg(page.enabledCount)
        heroSub: page.probed && !page.failed && !page.dex ? qsTr("The helper that starts them is missing, so they only start by hand") : qsTr("They open when you sign in. Fewer of them means a quicker start.")
        heroReads: !page.probed || page.failed ? [] : [
            { label: qsTr("On"), value: String(page.enabledCount), pips: Math.min(10, page.entries.length), pipsOn: Math.min(10, Math.round(page.enabledCount * Math.min(10, page.entries.length) / Math.max(1, page.entries.length))), note: qsTr("of %1 listed").arg(page.entries.length) },
            { label: qsTr("The desktop"), value: String(page.hypr.length), note: qsTr("parts of Nyxus itself") },
            { label: qsTr("Helper"), value: page.dex ? qsTr("Ready") : qsTr("Missing"), hot: !page.dex, note: page.dex ? qsTr("starts them in order") : qsTr("install the dex package") } ]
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
