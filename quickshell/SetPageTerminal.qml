pragma ComponentBehavior: Bound
// Settings ▸ Apps ▸ Terminal  (Q-022).
//
// Ghostty is the terminal. It already has tabs, splits, search and a command palette; this page is
// the Nyxus layer on top: font, size, opacity, cursor, tabs, scrollback, and named PROFILES.
//
// How a change reaches the terminal: every value here is a normal setting (term_*, new keys with
// defaults). terminal-io.py turns them into ~/.config/nyxus/terminal/user.conf, the LAST include of
// ghostty's own config, and tells running terminals to reload (SIGUSR2). The values are passed on
// the command line, not re-read from settings.json, so a change never races the debounced save.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null

    title: qsTr("Terminal")
    blurb: qsTr("Font, size, opacity, tabs and profiles for the terminal that Super+Return opens.")

    readonly property string io: decodeURIComponent(
        String(Qt.resolvedUrl("terminal-io.py")).replace(/^file:\/\//, ""))

    // ── what the engine says ───────────────────────────────────────────────
    property bool probed: false
    property bool probeFailed: false
    property string probeNote: ""
    property bool installed: true
    property var fonts: []
    property var profiles: []
    property int running: 0
    property string lastNote: ""
    property bool lastFailed: false

    // ── current settings (one place; the engine gets this whole object) ───
    readonly property string vFont: String(SettingsStore.value("term_font", ""))
    readonly property int vSize: Math.round(SettingsStore.numberValue("term_font_size", 12))
    readonly property int vOpacity: Math.round(SettingsStore.numberValue("term_opacity", 100))
    readonly property int vPadding: Math.round(SettingsStore.numberValue("term_padding", 16))
    readonly property string vCursor: String(SettingsStore.value("term_cursor", "block"))
    readonly property string vBlink: String(SettingsStore.value("term_cursor_blink", "auto"))
    readonly property string vTabBar: String(SettingsStore.value("term_tab_bar", "auto"))
    readonly property string vNewTab: String(SettingsStore.value("term_new_tab", "current"))
    readonly property int vScroll: Math.round(SettingsStore.numberValue("term_scrollback", 10000))
    readonly property string vCopy: String(SettingsStore.value("term_copy_on_select", "primary"))
    readonly property bool vConfirm: SettingsStore.value("term_confirm_close", false) === true
    readonly property string vDefault: String(SettingsStore.value("term_default_profile", "default"))

    readonly property var snapshot: ({
        term_font: page.vFont, term_font_size: page.vSize, term_opacity: page.vOpacity,
        term_padding: page.vPadding, term_cursor: page.vCursor, term_cursor_blink: page.vBlink,
        term_tab_bar: page.vTabBar, term_new_tab: page.vNewTab, term_scrollback: page.vScroll,
        term_copy_on_select: page.vCopy, term_confirm_close: page.vConfirm,
        term_default_profile: page.vDefault
    })
    readonly property string sig: JSON.stringify(page.snapshot)
    property string appliedSig: ""
    property bool quietApply: false     // the apply that follows opening the page says nothing
    onSigChanged: if (page.probed) { page.quietApply = false; applyTimer.restart(); }

    readonly property string fontShown: page.vFont !== "" ? page.vFont : "JetBrains Mono Nerd Font"
    function profileName(id) {
        if (id === "default")
            return qsTr("Default");
        for (var i = 0; i < page.profiles.length; ++i)
            if (page.profiles[i].id === id)
                return page.profiles[i].name;
        return qsTr("Default");
    }
    readonly property string defaultName: page.profileName(page.vDefault)
    readonly property var fontOptions: {
        var o = [{ value: "", label: qsTr("Nyxus default") }];
        for (var i = 0; i < page.fonts.length; ++i)
            o.push({ value: page.fonts[i], label: page.fonts[i] });
        return o;
    }

    onReshown: stateProc.running = true
    Component.onCompleted: stateProc.running = true

    Timer {
        id: applyTimer
        interval: 350
        onTriggered: {
            if (applyProc.running) { applyTimer.restart(); return; }
            applyProc.command = ["python3", page.io, "apply", "--settings", page.sig];
            applyProc.running = true;
        }
    }

    Process {
        id: stateProc
        running: false
        command: ["python3", page.io, "state"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (!v || !v.ok) {
                    page.probeFailed = true;
                    page.probeNote = v ? String(v.error || "") : "";
                    page.probed = true;
                    return;
                }
                page.probeFailed = false;
                page.installed = v.installed !== false;
                page.fonts = v.fonts || [];
                page.profiles = v.profiles || [];
                page.running = v.running || 0;
                page.probed = true;
                page.appliedSig = page.sig;
                page.quietApply = true;
                applyTimer.restart();      // the file always matches what the page shows
            }
        }
    }

    Process {
        id: applyProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                var quiet = page.quietApply && v && v.ok && v.valid !== false;
                page.quietApply = false;
                if (quiet) { page.appliedSig = page.sig; return; }
                page.lastFailed = !(v && v.ok && v.valid !== false);
                page.lastNote = v && v.ok && v.valid === false
                    ? qsTr("The terminal refused part of it: %1").arg(String((v.problems || [])[0] || ""))
                    : v && v.ok
                    ? (v.reloaded > 0 ? qsTr("Applied to %1 open terminal(s).").arg(v.reloaded)
                                      : qsTr("Saved. New terminals use it."))
                    : (v ? String(v.error || "") : qsTr("The helper gave no answer."));
                if (v && v.ok) {
                    page.appliedSig = page.sig;
                    stateProc.running = true;
                }
            }
        }
    }

    Process {
        id: profProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok) {
                    page.editError = "";
                    page.editing = false;
                    page.quietApply = false;
                    if (v.warning && v.warning !== "") {
                        page.lastFailed = true;
                        page.lastNote = String(v.warning);
                    }
                    stateProc.running = true;
                } else {
                    page.editError = v ? String(v.error || "") : qsTr("The helper gave no answer.");
                }
            }
        }
    }

    // ── profile editor state ───────────────────────────────────────────────
    property bool editing: false
    property string edId: ""
    property string edName: ""
    property string edFont: ""
    property int edSize: 7            // 7 = same as Settings
    property int edOpacity: 29        // 29 = same as Settings
    property string edCursor: ""
    property string edAccent: ""
    property string edCommand: ""
    property string edCwd: ""
    property string editError: ""

    function openEditor(p) {
        page.editError = "";
        page.edId = p ? p.id : "";
        page.edName = p ? p.name : "";
        page.edFont = p ? p.font : "";
        page.edSize = p && p.size > 0 ? p.size : 7;
        page.edOpacity = p && p.opacity > 0 ? p.opacity : 29;
        page.edCursor = p ? p.cursor : "";
        page.edAccent = p ? p.accent : "";
        page.edCommand = p ? p.command : "";
        page.edCwd = p ? p.cwd : "";
        page.editing = true;
    }
    function saveProfile() {
        if (profProc.running)
            return;
        if (page.edName.trim() === "") {
            page.editError = qsTr("Give the profile a name.");
            return;
        }
        var p = { name: page.edName.trim(), font: page.edFont,
                  size: page.edSize <= 7 ? 0 : page.edSize,
                  opacity: page.edOpacity <= 29 ? 0 : page.edOpacity,
                  cursor: page.edCursor, accent: page.edAccent,
                  command: page.edCommand, cwd: page.edCwd };
        if (page.edId !== "")
            p.id = page.edId;
        profProc.command = ["python3", page.io, "profile-save", JSON.stringify(p)];
        profProc.running = true;
    }
    function removeProfile(id) {
        if (profProc.running)
            return;
        if (page.vDefault === id)
            SettingsStore.setValue("term_default_profile", "default");
        profProc.command = ["python3", page.io, "profile-delete", id];
        profProc.running = true;
    }
    function openTerminal(id) {
        Quickshell.execDetached(id && id !== "default" ? ["nyxus-terminal", "--profile", id] : ["nyxus-terminal"]);
    }

    // ── instrument ─────────────────────────────────────────────────────────
    SetInstGeneric {
        // ── settings-hub-1211: the hero's own drawing, words and readings (black from the glass) ──
        art: "prompt"
        heroTitle: !page.probed ? qsTr("Reading the terminal") : page.probeFailed ? qsTr("Terminal settings cannot be read") : !page.installed ? qsTr("No terminal installed") : qsTr("Ghostty")
        heroSub: !page.installed && page.probed ? qsTr("These settings wait until Ghostty is installed") : qsTr("New windows open with the %1 profile").arg(page.defaultName)
        heroReads: !page.probed || page.probeFailed ? [] : [
            { label: qsTr("Text"), value: String(page.vSize), unit: "pt", note: page.vFont !== "" ? page.vFont : qsTr("the default face") },
            { label: qsTr("Glass"), value: String(page.vOpacity), unit: "%", frac: Number(page.vOpacity) / 100, note: Number(page.vOpacity) >= 100 ? qsTr("solid") : qsTr("the desktop shows through") },
            { label: qsTr("Profiles"), value: String(page.profiles.length + 1), note: page.running > 0 ? qsTr("%1 windows open now").arg(page.running) : qsTr("no window open") } ]
        label: qsTr("Terminal")
        icon: "term"
        status: !page.probed ? qsTr("Reading")
                : page.probeFailed ? qsTr("Unreadable")
                : !page.installed ? qsTr("Not installed")
                : page.running > 0 ? qsTr("%1 open").arg(page.running) : qsTr("Ready")
        level: !page.probed ? -1 : ((page.probeFailed || !page.installed) ? 1 : 0)
        live: qsTr("ghostty")
        readouts: [
            { label: qsTr("Font"), value: page.vFont !== "" ? page.vFont : qsTr("Default") },
            { label: qsTr("Size"), value: qsTr("%1 pt").arg(page.vSize) },
            { label: qsTr("Opacity"), value: page.vOpacity + " %" },
            { label: qsTr("Profile"), value: page.defaultName },
            { label: qsTr("Profiles"), value: String(page.profiles.length + 1) }
        ]
    }

    SetEmpty {
        visible: page.probeFailed
        error: true
        icon: "warn"
        title: qsTr("The terminal helper could not be read")
        text: page.probeNote !== "" ? page.probeNote
              : qsTr("Settings asks again when this page is shown. Changes below still save.")
    }

    // ── live preview: the chosen face, size, opacity and cursor ───────────
    SetCard {
        heading: qsTr("Preview")
        tone: page.tone
        note: qsTr("What a terminal looks like with these settings. Below 100 % opacity the desktop shows through.")
        Item {
            id: pv
            Layout.fillWidth: true
            Layout.preferredHeight: 150
            Rectangle {      // something behind the glass, so opacity is visible
                anchors.fill: parent
                radius: Theme.r2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Theme.mxBleed ? Theme.mbTrk : Theme.weaveDeep }
                    GradientStop { position: 0.5; color: Theme.mxBleed ? Theme.mbT3 : Theme.tealInk }
                    GradientStop { position: 1.0; color: Theme.mxBleed ? Theme.mbT1 : Theme.weave }
                }
            }
            Rectangle {
                id: termGlass
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.mxBleed ? Theme.mbGlassFloor : Theme.voidBase
                opacity: page.vOpacity / 100
                border.width: Theme.mxBleed ? 0 : 1
                border.color: Theme.seamInk
            }
            Column {
                anchors.fill: parent
                anchors.margins: Math.max(6, page.vPadding)
                spacing: 2
                clip: true
                Text {
                    renderType: Theme.textCrisp
                    font.family: page.fontShown
                    font.pixelSize: Math.round(page.vSize * 96 / 72)
                    color: Theme.swText
                    elide: Text.ElideRight
                    width: parent.width
                    text: "~/projects  main  ❯ ls -la"
                }
                Text {
                    renderType: Theme.textCrisp
                    font.family: page.fontShown
                    font.pixelSize: Math.round(page.vSize * 96 / 72)
                    color: Theme.mxBleed ? Theme.mbT2 : Theme.tealInk
                    elide: Text.ElideRight
                    width: parent.width
                    text: "drwxr-xr-x  docs   notes.md   build.sh"
                }
                Row {
                    spacing: 0
                    Text {
                        id: pvPrompt
                        renderType: Theme.textCrisp
                        font.family: page.fontShown
                        font.pixelSize: Math.round(page.vSize * 96 / 72)
                        color: Theme.mxBleed ? Theme.mbW : Theme.weave
                        text: "❯ "
                    }
                    Rectangle {      // the cursor, in the chosen shape
                        width: page.vCursor === "bar" ? 2 : Math.round(page.vSize * 96 / 72 * 0.6)
                        height: page.vCursor === "underline" ? 2 : Math.round(page.vSize * 96 / 72 * 1.25)
                        anchors.verticalCenter: undefined
                        y: page.vCursor === "underline" ? Math.round(page.vSize * 96 / 72 * 1.1) : 0
                        color: page.vCursor === "block_hollow" ? "transparent" : (Theme.mxBleed ? Theme.mbW : Theme.tealInk)
                        border.width: page.vCursor === "block_hollow" ? 1 : 0
                        border.color: Theme.mxBleed ? Theme.mbW : Theme.tealInk
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Text")
        tone: page.tone
        SetRow {
            icon: "type"
            title: qsTr("Font")
            sub: qsTr("Monospace faces installed on this machine")
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.vFont
                options: page.fontOptions
                emptyText: qsTr("Nyxus default")
                onChosen: function (v) { SettingsStore.setValue("term_font", v); }
            }
        }
        SetRow {
            icon: "type"
            title: qsTr("Size")
            sub: qsTr("Ctrl + plus and Ctrl + minus change it for one window only")
            SetSlider {
                key: "term_font_size"
                defaultValue: 12
                from: 8; to: 32; snap: 1
                suffix: qsTr(" pt")
            }
        }
        SetRow {
            icon: "win"
            title: qsTr("Padding")
            sub: qsTr("Space between the text and the window edge")
            SetSlider {
                key: "term_padding"
                defaultValue: 16
                from: 0; to: 40; snap: 2
                suffix: qsTr(" px")
            }
        }
    }

    SetCard {
        heading: qsTr("Window")
        tone: page.tone
        SetRow {
            icon: "drop"
            title: qsTr("Opacity")
            sub: qsTr("100 % keeps the Nyxus material solid. Lower lets the desktop show through.")
            SetSlider {
                key: "term_opacity"
                defaultValue: 100
                from: 30; to: 100; snap: 1
                suffix: " %"
            }
        }
        SetRow {
            icon: "cur"
            title: qsTr("Cursor")
            SetChoice {
                key: "term_cursor"
                defaultValue: "block"
                options: [{ value: "block", label: qsTr("Block") }, { value: "bar", label: qsTr("Bar") },
                          { value: "underline", label: qsTr("Underline") },
                          { value: "block_hollow", label: qsTr("Outline") }]
                segmentLimit: 4
            }
        }
        SetRow {
            icon: "cur"
            title: qsTr("Cursor blink")
            sub: qsTr("Automatic follows what the program asks for")
            SetChoice {
                key: "term_cursor_blink"
                defaultValue: "auto"
                options: [{ value: "auto", label: qsTr("Automatic") }, { value: "on", label: qsTr("On") },
                          { value: "off", label: qsTr("Off") }]
            }
        }
    }

    SetCard {
        heading: qsTr("Tabs")
        tone: page.tone
        note: qsTr("A terminal window holds as many tabs as you open. The tab bar draws under the title bar.")
        SetRow {
            icon: "layers"
            title: qsTr("Tab bar")
            SetChoice {
                key: "term_tab_bar"
                defaultValue: "auto"
                options: [{ value: "auto", label: qsTr("With two or more") }, { value: "always", label: qsTr("Always") },
                          { value: "never", label: qsTr("Never") }]
            }
        }
        SetRow {
            icon: "layers"
            title: qsTr("New tab opens")
            SetChoice {
                key: "term_new_tab"
                defaultValue: "current"
                options: [{ value: "current", label: qsTr("Next to this one") }, { value: "end", label: qsTr("At the end") }]
            }
        }
        SetRow {
            icon: "kb"
            title: qsTr("New tab")
            sub: qsTr("Opens in the same folder")
            SetKeycap { text: "Ctrl Shift T" }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Close tab")
            SetKeycap { text: "Ctrl Shift W" }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Next / previous tab")
            SetKeycap { text: "Ctrl Tab" }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Go to tab 1 to 8")
            SetKeycap { text: "Alt 1 to 8" }
        }
        SetRow {
            icon: "kb"
            title: qsTr("Move tab")
            SetKeycap { text: "Ctrl Shift PgUp" }
        }
    }

    SetCard {
        heading: qsTr("Scrollback and selection")
        tone: page.tone
        SetRow {
            icon: "log"
            title: qsTr("Scrollback")
            sub: qsTr("Lines kept per terminal before the oldest are dropped")
            SetSlider {
                key: "term_scrollback"
                defaultValue: 10000
                from: 1000; to: 100000; snap: 1000
                suffix: qsTr(" lines")
            }
        }
        SetRow {
            icon: "clip"
            title: qsTr("Copy on select")
            sub: qsTr("Selecting text copies it without a key press")
            SetChoice {
                key: "term_copy_on_select"
                defaultValue: "primary"
                options: [{ value: "off", label: qsTr("Off") }, { value: "primary", label: qsTr("Middle-click") },
                          { value: "clipboard", label: qsTr("Clipboard") },
                          { value: "both", label: qsTr("Both") }]
            }
        }
        SetRow {
            icon: "warn"
            title: qsTr("Ask before closing a running terminal")
            sub: qsTr("A program is still running in it")
            SetSwitch { key: "term_confirm_close"; defaultValue: false }
        }
    }

    // ── profiles ───────────────────────────────────────────────────────────
    SetCard {
        heading: qsTr("Profiles")
        tone: page.tone
        note: qsTr("A profile is a named terminal: its own font, size, opacity, cursor colour, program and folder. Each one also gets an entry in Start.")

        SetRow {
            icon: "term"
            title: qsTr("Default")
            sub: qsTr("The settings above, nothing else")
            chip: page.vDefault === "default" ? qsTr("Starts with Super+Return") : ""
            chipTone: "ok"
            Row {
                spacing: Theme.s3
                SetButton {
                    small: true; text: qsTr("Open")
                    onClicked: page.openTerminal("default")
                }
                SetButton {
                    small: true; ghost: true; text: qsTr("Make default")
                    visible: page.vDefault !== "default"
                    onClicked: SettingsStore.setValue("term_default_profile", "default")
                }
            }
        }

        Repeater {
            model: page.profiles
            delegate: SetRow {
                id: pr
                required property var modelData
                icon: "term"
                title: pr.modelData.name
                sub: [pr.modelData.size > 0 ? qsTr("%1 pt").arg(pr.modelData.size) : "",
                      pr.modelData.opacity > 0 ? pr.modelData.opacity + " %" : "",
                      pr.modelData.font, pr.modelData.command, pr.modelData.cwd]
                     .filter(function (x) { return x !== ""; }).join(" · ")
                chip: page.vDefault === pr.modelData.id ? qsTr("Starts with Super+Return") : ""
                chipTone: "ok"
                Row {
                    spacing: Theme.s3
                    SetButton {
                        small: true; text: qsTr("Open")
                        onClicked: page.openTerminal(pr.modelData.id)
                    }
                    SetButton {
                        small: true; ghost: true; text: qsTr("Make default")
                        visible: page.vDefault !== pr.modelData.id
                        onClicked: SettingsStore.setValue("term_default_profile", pr.modelData.id)
                    }
                    SetButton {
                        small: true; ghost: true; text: qsTr("Edit")
                        onClicked: page.openEditor(pr.modelData)
                    }
                    SetButton {
                        small: true; ghost: true; danger: true; text: qsTr("Remove")
                        confirmText: qsTr("Remove it")
                        onClicked: page.removeProfile(pr.modelData.id)
                    }
                }
            }
        }

        SetRow {
            visible: page.probed && page.profiles.length === 0 && !page.editing
            icon: "info"
            title: qsTr("No profiles of your own yet")
            sub: qsTr("Make one for a server you log in to, a bigger font for a talk, or a see-through one")
        }
        SetRow {
            visible: !page.editing && page.profiles.length < 12
            icon: "plus"
            title: qsTr("New profile")
            navigates: true
            onActivated: page.openEditor(null)
        }
    }

    SetCard {
        visible: page.editing
        heading: page.edId !== "" ? qsTr("Edit profile") : qsTr("New profile")
        tone: page.tone
        SetRow {
            icon: "term"
            title: qsTr("Name")
            SetField {
                id: nameField
                placeholder: qsTr("Server, Talk, Glass…")
                maximumLength: 40
                text: page.edName
                invalid: page.editError !== "" && page.edName.trim() === ""
                onEdited: function (t) { page.edName = t; page.editError = ""; }
                onAccepted: page.saveProfile()
            }
        }
        SetRow {
            icon: "type"
            title: qsTr("Font")
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.edFont
                options: [{ value: "", label: qsTr("Same") }].concat(
                    page.fonts.map(function (f) { return { value: f, label: f }; }))
                onChosen: function (v) { page.edFont = v; }
            }
        }
        SetRow {
            icon: "type"
            title: qsTr("Size")
            SetSlider {
                defaultValue: page.edSize
                from: 7; to: 32; snap: 1
                format: function (v) { return v <= 7 ? qsTr("Same") : qsTr("%1 pt").arg(Math.round(v)); }
                onMoved: function (v) { page.edSize = Math.round(v); }
                onReleased: function (v) { page.edSize = Math.round(v); }
            }
        }
        SetRow {
            icon: "drop"
            title: qsTr("Opacity")
            SetSlider {
                defaultValue: page.edOpacity
                from: 29; to: 100; snap: 1
                format: function (v) { return v <= 29 ? qsTr("Same") : Math.round(v) + " %"; }
                onMoved: function (v) { page.edOpacity = Math.round(v); }
                onReleased: function (v) { page.edOpacity = Math.round(v); }
            }
        }
        SetRow {
            icon: "cur"
            title: qsTr("Cursor colour")
            SetChoice {
                value: page.edAccent
                options: [{ value: "", label: qsTr("Same") }, { value: "ice", label: qsTr("Cyan") },
                          { value: "copper", label: qsTr("Copper") }, { value: "violet", label: qsTr("Violet") },
                          { value: "green", label: qsTr("Green") }]
                segmentLimit: 5
                onChosen: function (v) { page.edAccent = v; }
            }
        }
        SetRow {
            icon: "cur"
            title: qsTr("Cursor shape")
            SetChoice {
                value: page.edCursor
                options: [{ value: "", label: qsTr("Same") }, { value: "block", label: qsTr("Block") },
                          { value: "bar", label: qsTr("Bar") }, { value: "underline", label: qsTr("Underline") }]
                segmentLimit: 4
                onChosen: function (v) { page.edCursor = v; }
            }
        }
        SetRow {
            icon: "term"
            title: qsTr("Program")
            sub: qsTr("Runs instead of your shell, for example ssh host. Empty = your shell.")
            SetField {
                placeholder: qsTr("Your shell")
                maximumLength: 200
                text: page.edCommand
                onEdited: function (t) { page.edCommand = t; }
                onAccepted: page.saveProfile()
            }
        }
        SetRow {
            icon: "folder"
            title: qsTr("Folder")
            sub: qsTr("Where it starts. Empty = the folder it was opened from.")
            SetField {
                placeholder: qsTr("Home")
                maximumLength: 300
                text: page.edCwd
                onEdited: function (t) { page.edCwd = t; }
                onAccepted: page.saveProfile()
            }
        }
        SetRow {
            visible: page.editError !== ""
            icon: "warn"
            title: qsTr("Not saved")
            sub: page.editError
        }
        SetRow {
            icon: "check"
            title: qsTr("Save this profile")
            Row {
                spacing: Theme.s3
                SetButton {
                    primary: true; text: qsTr("Save")
                    onClicked: page.saveProfile()
                }
                SetButton {
                    ghost: true; text: qsTr("Cancel")
                    onClicked: { page.editing = false; page.editError = ""; }
                }
            }
        }
    }

    SetCard {
        visible: page.lastNote !== ""
        heading: qsTr("Last change")
        tone: page.tone
        SetRow {
            icon: page.lastFailed ? "warn" : "check"
            title: page.lastFailed ? qsTr("Needs attention") : qsTr("Saved")
            sub: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Open")
        tone: page.tone
        SetRow {
            icon: "term"
            title: qsTr("Open a terminal")
            sub: qsTr("With the %1 profile").arg(page.defaultName)
            SetButton {
                primary: true; text: qsTr("Open terminal")
                onClicked: page.openTerminal(page.vDefault)
            }
        }
        SetRow {
            icon: "apps"
            title: qsTr("Which app is the terminal")
            sub: qsTr("Super+Return, the taskbar and Open terminal here start the default terminal")
            navigates: true
            onActivated: Bus.openSettings("apps")
        }
    }

    SetResetRow {
        what: qsTr("Terminal")
        keys: ["term_font", "term_font_size", "term_opacity", "term_padding", "term_cursor",
               "term_cursor_blink", "term_tab_bar", "term_new_tab", "term_scrollback",
               "term_copy_on_select", "term_confirm_close", "term_default_profile"]
    }
}
