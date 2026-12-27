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
    // T-0242: the list has answered once; before that "No layout saved yet" is a guess
    property bool listRead: false
    // T-0242 fault 21: the NEWEST list read failed. The last good list stays on screen,
    // said as old; Restore never runs a tool whose last read failed.
    property bool listFailed: false
    // whether the run now ending delivered a list (exit 0 with no list is a failed read)
    property bool runGotList: false
    // the last save/restore outcome, said on that layout's own row; it survives the quiet
    // re-list after the action (result/failed belong to the NEWEST run, fault 2)
    property string actionNote: ""
    // the layout and action the last result belongs to, so it is shown on that layout's own row
    property string resultName: ""
    property string resultAction: ""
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
        page.runGotList = false;
        // T-0242 fault 2: every run starts clean, as the base did — the old warning must
        // not outlive a retry (it stood over good lists, after close/reopen too). The
        // action's own outcome lives in actionNote and survives the quiet re-list.
        page.result = "";
        page.failed = false;
        if (action !== "refresh") {
            page.actionNote = "";
            page.resultName = "";
            page.resultAction = "";
        }
        layoutProc.command = ["env", page.execPath, "nyxus-session-layout"].concat(args);
        layoutProc.running = true;
    }
    function refresh() { page.run(["list"], "", "refresh"); }
    function save(name) { page.run(["save", name], name, "save"); }
    function restore(name) { page.run(["restore", name], name, "restore"); }
    function parse(text) {
        try {
            var j = JSON.parse(String(text || "{}"));
            if (j.profiles) {
                page.profiles = j.profiles;
                page.listRead = true;
                page.runGotList = true;
                // T-0242 fault 2: a good list clears the failed-read mark
                page.listFailed = false;
            }
            if (j.ok === false)
                page.failed = true;
            var w = Number(j.windows || 0), c = Number(j.commands || 0);
            var msg = "";
            if (j.path)
                msg = w === 1 ? qsTr("Saved 1 window just now") : qsTr("Saved %1 windows just now").arg(w);
            else if (j.commands !== undefined)
                msg = j.ok ? (c === 1 ? qsTr("Restored · 1 step sent") : qsTr("Restored · %1 steps sent").arg(c))
                           : qsTr("Restore did not finish");
            else if (j.dir && page.activeAction !== "refresh")
                msg = qsTr("Layouts live in %1").arg(j.dir);
            if (j.warnings && j.warnings.length)
                msg += (msg !== "" ? " · " : "") + j.warnings.join(" · ");
            if (msg !== "")
                page.result = msg;
            if (page.activeAction !== "refresh" && msg !== "") {
                page.actionNote = msg;
                page.resultName = page.activeName;
                page.resultAction = page.activeAction;
            }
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
                    page.result = /No such file or directory/.test(m)
                                  ? qsTr("The layout tool is not installed, so layouts cannot be saved or restored") : m;
                }
            }
        }
        onExited: function (code) {
            if (code !== 0) {
                page.failed = true;
                // 127 is "no such program": say that, not env's own line from stderr
                if (code === 127)
                    page.result = qsTr("The layout tool is not installed, so layouts cannot be saved or restored");
                else if (page.result === "")
                    page.result = qsTr("The layout tool stopped before it finished (code %1)").arg(code);
            } else if (page.activeAction === "refresh" && !page.runGotList && !page.failed) {
                // T-0242 fault 21: exit 0 with no list is a failed read, not "Reading…" for ever
                page.failed = true;
                page.result = qsTr("The layout tool ended without answering, so the layouts could not be read");
            }
            // any refresh that ends without delivering a list leaves the list not-read
            if (page.activeAction === "refresh" && !page.runGotList && page.failed)
                page.listFailed = true;
            // a failed action keeps its words on that layout's row past the quiet re-list
            if (code !== 0 && page.activeAction !== "" && page.activeAction !== "refresh") {
                page.actionNote = page.result;
                page.resultName = page.activeName;
                page.resultAction = page.activeAction;
            }
            if (page.activeAction !== "" && page.activeAction !== "refresh")
                page.refresh();
        }
    }

    readonly property int savedCount: {
        var n = 0;
        for (var i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i] && page.profiles[i].saved)
                ++n;
        return n;
    }
    // the result of the last save or restore of THIS layout, said on that layout's row
    function noteFor(name, action) {
        return page.resultName === name && page.resultAction === action ? page.actionNote : "";
    }

    // DIRECTION A (Settings batch 1, 2026-11-28). Each layout is a section of two rows, each row
    // with its one button: Save (always) and Restore (only once there is something to restore; the
    // section's chip says "Empty" until then). They were a face over a strip of two loose
    // buttons, Restore greyed with no reason. The summary row and the "Result" section that
    // repeated "Ready" are gone: a save or restore reports on its own row, and a failure is a
    // banner. "Works with" says what returns in words, not as hyprctl command lines.
    component LayoutSection: SetCard {
        id: sec
        property string name: "work"
        property string label: "Work"
        property string detail: ""
        property string glyph: "win"
        property string discName: ""     // a drawn disc, when one says it better than a glyph
        heading: sec.label
        summary: !page.listRead ? (page.failed ? qsTr("Not read") : qsTr("Reading…"))
                                : page.isSaved(sec.name) ? (page.listFailed ? qsTr("Saved · not re-read") : qsTr("Saved"))
                                                         : (page.listFailed ? qsTr("Empty · not re-read") : qsTr("Empty"))
        summaryTone: page.isSaved(sec.name) && page.listRead && !page.listFailed ? "ok" : "dim"
        tone: page.tone

        SetRow {
            icon: sec.glyph
            disc: sec.discName
            title: qsTr("Save the current layout")
            sub: page.noteFor(sec.name, "save") !== "" ? page.noteFor(sec.name, "save") : sec.detail
            SetButton {
                text: qsTr("Save")
                icon: "save"
                busy: page.busy(sec.name, "save")
                busyText: qsTr("Saving…")
                onClicked: page.save(sec.name)
            }
        }
        SetRow {
            icon: "history"
            title: qsTr("Restore this layout")
            sub: page.noteFor(sec.name, "restore") !== "" ? page.noteFor(sec.name, "restore")
                                                          : qsTr("Opens the apps again on their workspaces · floating windows return to their places")
            available: page.listRead && !page.listFailed && page.isSaved(sec.name)
            unavailableReason: !page.listRead ? (page.failed ? qsTr("The layouts could not be read")
                                                             : qsTr("The layouts are being read"))
                             : page.listFailed ? qsTr("The layouts could not be re-read just now")
                                               : qsTr("Save a layout first")
            SetButton {
                text: qsTr("Restore")
                icon: "history"
                busy: page.busy(sec.name, "restore")
                busyText: qsTr("Restoring…")
                onClicked: page.restore(sec.name)
            }
        }
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "windows"
            title: !page.listRead ? (page.failed ? qsTr("The layouts could not be read") : qsTr("Reading the saved layouts…")) : page.listFailed ? qsTr("The layouts could not be re-read") : page.savedCount === 0 ? qsTr("No layout saved yet") : page.savedCount === 1 ? qsTr("1 layout saved") : qsTr("%1 layouts saved").arg(page.savedCount)
            status: page.activeName !== "" ? (page.activeAction === "restore" ? qsTr("Restoring") : qsTr("Saving")) : !page.listRead ? (page.failed ? qsTr("Not read") : qsTr("Reading")) : page.listFailed ? qsTr("Not read") : page.savedCount > 0 ? qsTr("Ready") : qsTr("Empty"); statusTone: page.activeName !== "" || !page.listRead || page.listFailed || page.savedCount === 0 ? "dim" : "ok"
            sub: qsTr("Remembers which apps were open, where, and on which workspace")
            problem: page.failed ? page.result : ""; note: page.failed ? "" : page.result
            reads: ["work", "gaming"].map(function (n) { return { label: n === "work" ? qsTr("Work") : qsTr("Gaming"), value: !page.listRead ? (page.failed ? qsTr("Not read") : qsTr("…")) : page.isSaved(n) ? qsTr("Saved") : qsTr("Empty"), note: !page.listRead ? (page.failed ? qsTr("the list could not be read") : qsTr("being read now")) : page.listFailed ? qsTr("from the last good read") : page.isSaved(n) ? qsTr("bring it back below") : qsTr("save it from below") }; })
        }
    }
    SetCard {
        heading: qsTr("What returns")
        tone: page.tone
        note: qsTr("Work and Gaming remember which apps were open, their workspaces, and where floating windows were. App contents are not restored: a browser opens again, but its tabs are up to the browser.")

        SetRow {
            icon: "win"
            title: qsTr("Apps, workspaces and window places")
            sub: qsTr("What is inside an app does not come back · tabs, open files and games are up to the app")
        }
    }

    SetBanner {
        visible: page.failed && page.result !== ""
        text: page.result
    }

    LayoutSection {
        name: "work"
        label: qsTr("Work")
        glyph: "win"
        discName: "computer-laptop"
        detail: qsTr("Apps and windows for a normal desktop")
    }
    LayoutSection {
        name: "gaming"
        label: qsTr("Gaming")
        glyph: "pad"
        detail: qsTr("Launchers, chat, overlays and game-adjacent windows")
    }
}
