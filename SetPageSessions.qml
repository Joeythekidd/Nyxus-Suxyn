pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Session Layouts (TRK-4242).
//
// This is the honest half of "save my session". Hyprland IPC gives us
// clients, workspaces, classes and geometry, so the helper can reopen apps and
// put their windows back on the intended workspaces. It cannot see or restore
// browser tabs, editor buffers, game state, unsaved files, or any other
// app-internal state, and the page says that in the first card instead of
// implying a full resurrection.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Session Layouts")
    blurb: qsTr("Save and restore Work or Gaming window layouts.")

    property string result: ""
    property bool failed: false
    property string activeName: ""
    property string activeAction: ""
    property var profiles: []

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refresh();
    }

    Component.onCompleted: page.refresh()

    // TRK-4300: the absolute /usr/local/bin path failed outright on a machine
    // whose nyxus tools live in ~/.local/bin ("Process failed to start").
    // Same PATH-with-preference idiom as SetPageDisplay (TRK-3435): the
    // shipped dir wins, the session PATH is the fallback.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")
    function bin() {
        return (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin") + "/nyxus-session-layout";
    }
    function run(args, name, action) {
        if (layoutProc.running)
            return;
        page.activeName = name;
        page.activeAction = action;
        page.result = "";
        page.failed = false;
        layoutProc.command = ["env", page.execPath, "nyxus-session-layout"].concat(args);
        layoutProc.running = true;
    }
    function refresh() { page.run(["list"], "", "refresh"); }
    function save(name) { page.run(["save", name], name, "save"); }
    function restore(name) { page.run(["restore", name], name, "restore"); }
    function parse(text) {
        try {
            var j = JSON.parse(String(text || "{}"));
            if (j.profiles)
                page.profiles = j.profiles;
            if (j.ok === false)
                page.failed = true;
            if (j.path)
                page.result = qsTr("Saved %1 window(s) to %2").arg(j.windows || 0).arg(j.path);
            else if (j.commands !== undefined)
                page.result = j.ok ? qsTr("Restore plan sent (%1 command(s)).").arg(j.commands) : qsTr("Restore did not finish.");
            else if (j.dir && page.activeAction !== "refresh")
                page.result = qsTr("Layouts live in %1").arg(j.dir);
            if (j.warnings && j.warnings.length)
                page.result += "\n" + j.warnings.join("\n");
        } catch (e) {
            page.failed = true;
            page.result = String(text || "").trim();
        }
    }
    function isSaved(name) {
        for (var i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i].name === name)
                return page.profiles[i].saved;
        return false;
    }
    function busy(name, action) {
        return layoutProc.running && page.activeName === name && page.activeAction === action;
    }

    Process {
        id: layoutProc
        running: false
        stdout: StdioCollector { onStreamFinished: page.parse(this.text) }
        stderr: StdioCollector {
            onStreamFinished: {
                var m = String(this.text).trim();
                if (m !== "") {
                    page.failed = true;
                    page.result = m;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0) {
                page.failed = true;
                if (page.result === "")
                    page.result = qsTr("nyxus-session-layout exited %1").arg(code);
            }
            if (page.activeAction !== "" && page.activeAction !== "refresh")
                page.refresh();
        }
    }

    component ProfileButtons: Item {
        id: row
        property string name: "work"
        property string label: "Work"
        property string detail: ""
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight
        Column {
            id: col
            width: parent.width
            spacing: Theme.s3
            SetIceFace {
                width: col.width
                kicker: row.label
                reading: page.isSaved(row.name) ? qsTr("SAVED") : qsTr("EMPTY")
                caption: row.detail
                selected: page.isSaved(row.name)
            }
            Row {
                spacing: Theme.s3
                SetButton {
                    text: qsTr("Save current layout")
                    busy: page.busy(row.name, "save")
                    busyText: qsTr("Saving…")
                    primary: row.name === "work"
                    onClicked: page.save(row.name)
                }
                SetButton {
                    text: qsTr("Restore layout")
                    busy: page.busy(row.name, "restore")
                    busyText: qsTr("Restoring…")
                    enabled: page.isSaved(row.name)
                    onClicked: page.restore(row.name)
                }
            }
        }
    }

    readonly property int savedCount: {
        var n = 0;
        for (var i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i] && page.profiles[i].saved)
                ++n;
        return n;
    }

    SetInstGeneric {
        label: qsTr("Saved")
        status: layoutProc.running ? qsTr("Working") : (page.failed ? qsTr("Check") : qsTr("Ready"))
        level: page.failed ? 1 : (layoutProc.running ? 0 : (page.savedCount > 0 ? 0 : -1))
        live: qsTr("Hyprland IPC")
        readouts: [
            { label: qsTr("Saved"), value: String(page.savedCount), unit: qsTr("of 2") },
            { label: qsTr("Work"), value: page.isSaved("work") ? qsTr("Saved") : qsTr("Empty") },
            { label: qsTr("Gaming"), value: page.isSaved("gaming") ? qsTr("Saved") : qsTr("Empty") }
        ]
    }

    SetCard {
        heading: qsTr("What returns")
        tone: page.tone
        note: qsTr("Work and Gaming store applications, workspaces, floating geometry and monitor names from hyprctl clients/workspaces. App contents are not restorable: a browser opens again, but its tabs are the browser's job.")

        SetIceFace {
            kicker: qsTr("BACKEND")
            reading: qsTr("HYPRLAND IPC")
            caption: qsTr("Save reads hyprctl clients -j and workspaces -j; Restore sends dispatch commands")
            selected: true
        }
    }

    SetCard {
        heading: qsTr("Layouts")
        tone: page.tone
        note: qsTr("Use Work for daily windows and Gaming for launchers or overlays. Restore can place matching windows that already exist even when an app has no launch command.")

        ProfileButtons {
            name: "work"
            label: qsTr("Work")
            detail: qsTr("Apps and windows for a normal desktop")
        }
        ProfileButtons {
            name: "gaming"
            label: qsTr("Gaming")
            detail: qsTr("Launchers, chat, overlays and game-adjacent windows")
        }
    }

    SetCard {
        heading: qsTr("Result")
        tone: page.tone
        note: page.result !== "" ? page.result : qsTr("No layout action has run yet.")

        SetIceFace {
            kicker: qsTr("STATUS")
            reading: layoutProc.running ? qsTr("WORKING") : (page.failed ? qsTr("CHECK") : qsTr("READY"))
            caption: page.failed ? qsTr("The helper returned an error; no shell setting is being faked") : qsTr("Profiles are plain JSON below the user's config directory")
            selected: !page.failed
        }
    }
}
