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
        onExited: function (code) { page.track(code, qsTr("Could not read the startup apps.")); }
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
        label: qsTr("Startup")
        status: !page.probed ? qsTr("Reading") : (page.failed ? qsTr("Unreadable") : (page.dex ? qsTr("%1 autostart").arg(page.enabledCount) : qsTr("dex missing")))
        level: !page.probed ? -1 : ((page.failed || !page.dex) ? 1 : 0)
        live: qsTr("XDG autostart")
        readouts: [
            { label: qsTr("Autostart"), value: page.probed && !page.failed ? String(page.entries.length) : "—" },
            { label: qsTr("On"), value: page.probed && !page.failed ? String(page.enabledCount) : "—" },
            { label: qsTr("Desktop"), value: page.probed && !page.failed ? String(page.hypr.length) : "—" },
            { label: qsTr("dex"), value: page.probed ? (page.dex ? qsTr("Active") : qsTr("Missing")) : "—", level: page.probed && !page.dex ? 1 : 0 }
        ]
    }

    SetCard {
        heading: qsTr("Apps that start when you sign in")
        tone: page.tone
        note: qsTr("Turning one off writes a small override in ~/.config/autostart. Entries that came with the system in /etc/xdg/autostart are never edited, and nothing is deleted.")

        SetRow {
            visible: page.probed && !page.dex
            glyph: "\uf071"
            title: qsTr("Nothing on this desktop starts these")
            sub: qsTr("hyprland.conf has no dex --autostart line, so these switches would have no effect until it does.")
        }

        SetRow {
            visible: !page.probed
            title: qsTr("Reading the startup list")
        }

        SetRow {
            visible: page.probed && page.failed
            title: qsTr("Startup apps")
            available: false
            unavailableReason: qsTr("The startup list could not be read (python3 or the helper is missing).")
        }

        Repeater {
            model: page.entries
            delegate: Item {
                id: er
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: erRow.implicitHeight
                readonly property string iconUrl: page.iconSource(er.modelData.icon)

                SetRow {
                    id: erRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    // The glyph slot is reserved with a space and the app's own
                    // icon is drawn over it, so rows with and without icons line up.
                    glyph: er.iconUrl !== "" ? " " : "\uf135"
                    title: er.modelData.name
                    sub: {
                        var s = er.modelData.comment !== "" ? er.modelData.comment : er.modelData.exec;
                        var src = er.modelData.source === "system" ? qsTr("system")
                                : (er.modelData.source === "override" ? qsTr("system, changed by you")
                                                                      : qsTr("yours"));
                        return s !== "" ? s + " · " + src : src;
                    }
                    available: er.modelData.switchable && page.dex
                    unavailableReason: er.modelData.reason !== "" ? er.modelData.reason
                                       : qsTr("Nothing on this desktop starts these entries")

                    SetSwitch {
                        tone: page.tone
                        checked: er.modelData.enabled
                        pending: page.busyFile === er.modelData.file
                        enabled: !setProc.running
                        onToggled: function (v) { page.setOn(er.modelData.file, v); }
                    }
                }

                Image {
                    visible: er.iconUrl !== ""
                    source: er.iconUrl
                    x: Theme.s6
                    width: 20
                    height: 20
                    anchors.verticalCenter: erRow.verticalCenter
                    sourceSize.width: 40
                    sourceSize.height: 40
                    fillMode: Image.PreserveAspectFit
                    opacity: er.modelData.switchable ? 1.0 : 0.45
                    asynchronous: true
                }
            }
        }

        SetRow {
            visible: page.note !== ""
            glyph: "\uf05a"
            title: page.note
        }
    }

    SetCard {
        heading: qsTr("Add an app")
        tone: page.tone
        note: qsTr("Copies the app's launcher into ~/.config/autostart so it opens when you sign in. Switch it off above to stop it again.")

        SetRow {
            title: qsTr("App to start at sign-in")
            sub: page.addable.length > 0
                 ? qsTr("%1 installed apps can be added").arg(page.addable.length)
                 : qsTr("Looking for installed apps")

            RowLayout {
                spacing: Theme.s3

                SetChoice {
                    tone: page.tone
                    segmentLimit: 0
                    value: page.addPick
                    options: [{ value: "", label: qsTr("Choose an app") }].concat(page.addable)
                    emptyText: qsTr("Choose an app")
                    onChosen: function (v) { page.addPick = String(v); }
                }

                SetButton {
                    text: qsTr("Add to startup")
                    glyph: "\u002b"
                    primary: true
                    tone: page.tone
                    busy: setProc.running && page.busyFile === page.addPick
                    enabled: page.addPick !== "" && !setProc.running
                    onClicked: { page.addApp(page.addPick); page.addPick = ""; }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Started by the desktop itself")
        tone: page.tone
        note: qsTr("These come from exec-once lines in ~/.config/hypr/hyprland.conf and the files it includes. They keep the desktop running, so they are shown here but not switched here.")

        Repeater {
            model: page.hypr
            delegate: SetRow {
                required property var modelData
                glyph: "\uf013"
                title: modelData.label
                sub: String(modelData.command).length > 110 ? String(modelData.command).substring(0, 107) + "…" : modelData.command
                valueText: String(modelData.file).replace(/^.*\//, "") + ":" + modelData.line
            }
        }

        SetRow {
            visible: page.probed && page.hypr.length === 0
            title: qsTr("No exec-once lines were found")
        }
    }
}
