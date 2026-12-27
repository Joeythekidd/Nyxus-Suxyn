pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ System ▸ Rooms (TRK-1703).
//
// EVERY CONTROL ON THIS PAGE IS WIRED END TO END. This repo has twice shipped
// a setting that recorded a preference nothing read, and that is exactly why
// "nothing changes" kept coming back. So: the five switches write Prefs keys
// that Rooms.qml and Station.qml read on the next binding evaluation, and
// everything that belongs to the MAP FILE — grid size, wrap, animation speed,
// a room's name, a room's wallpaper, a room's shelf — is written by
// `nyxus-house`, the single writer of ~/.config/nyxus/station.json, and read
// straight back by the same live FileView the HUD uses.
//
// THE ONE THING THIS PAGE DOES NOT OFFER is a carry-key picker. The carry key
// is a Hyprland bind; changing it means writing Hyprland config, and gate
// 16dup fails any chord bound twice and does not honour `unbind`. A picker
// here would be a control that records a value nothing acts on — the exact
// failure class above. Instead the page READS the chord out of the shard
// Hyprland actually sources and says where to change it. Refused on purpose;
// see docs/BRIEF_AGENT_ROOMS_2026-08-22.md.
//
// DIRECTION A (Settings batch 1, 2026-11-28): every control is inside its own row. Twelve sat
// outside (grid-size chips, a speed drop-down, three segmented groups for the map, a room
// picker, rename / wallpaper / pin fields with their buttons). Rows that restated the controls
// above them ("Switch · 200 ms", "How it behaves · Auto") are gone, the on / off facts are
// switches (they were rows with an ember stripe and the word "On"), and the summary row went
// with them. The grid preview box is gone too: the map on screen is the live picture, and the
// room is picked by name. "1 rooms" is said properly.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    title: qsTr("Rooms")
    blurb: qsTr("Walk your workspaces as a grid · up, down and side to side.")

    readonly property bool roomsOn: SettingsStore.boolValue("station_enabled", true)
    readonly property bool plateOn: SettingsStore.boolValue("station_plate", true)
    readonly property string mapMode: SettingsStore.stringValue("station_map", "auto")
    readonly property string mapCorner: SettingsStore.stringValue("station_map_corner", "bottom-right")
    readonly property int mapFade: SettingsStore.numberValue("station_map_fade", 2200)

    // the rooms, in reading order, straight off the live map
    readonly property var roomList: {
        var out = [];
        for (var r = 0; r < Rooms.rows; ++r)
            for (var c = 0; c < Rooms.cols; ++c) {
                var n = Rooms.roomAt(r, c);
                if (n !== "") out.push(n);
            }
        return out;
    }
    property string pick: ""
    readonly property string room: (pick !== "" && roomList.indexOf(pick) >= 0)
                                   ? pick : (roomList.length ? roomList[0] : "")
    readonly property var shelf: room !== "" ? Rooms.shelfOf(room) : []
    readonly property string roomWall: room !== "" ? Rooms.wallpaperOf(room) : ""
    readonly property int gridSize: Rooms.cols === Rooms.rows ? Rooms.cols : 0
    readonly property int animMs: {
        var parts = String(Rooms.animFor("horizontal")).split(",");
        var ds = parts.length > 2 ? parseInt(parts[2], 10) : 2;
        return (isNaN(ds) ? 2 : ds) * 100;
    }

    // ── the single writer ────────────────────────────────────────────────
    property string lastResult: ""
    property bool lastOk: true
    Process {
        id: houseProc
        running: false
        stdout: StdioCollector { onStreamFinished: page.lastResult = this.text.trim() }
        stderr: StdioCollector { onStreamFinished: if (this.text.trim() !== "") page.lastResult = this.text.trim() }
        onExited: function (code) {
            page.lastOk = code === 0;
            if (code === 127) page.lastResult = qsTr("The Rooms tool is not installed, so nothing was changed");
            else if (code !== 0 && page.lastResult === "") page.lastResult = qsTr("The Rooms tool stopped before it finished (code %1)").arg(code);
            Rooms.reloadMap();
        }
    }
    function house(args) {
        // TRK-3435 RULING: this line used to put `~/.local/bin` FIRST on
        // purpose (the preview session's dev copy of nyxus-house). That is
        // the exact shape of the TRK-3367 trap — a stale preview copy
        // silently shadowing the shipped tool — so it is normalized to the
        // batch's shipped-first rule via `env`. Args (such as a room name)
        // are passed strictly as argv parameters to `"$@"` (never interpolated
        // into the shell string), while `command -v` exits 0 cleanly when
        // the optional personal helper is absent. A dev session that wants
        // its checkout copy says so explicitly with NYXUS_BIN_DIR; nothing
        // prefers a shadow by default any more.
        var cmd = ["env", "PATH="
                   + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
                   + ":" + Quickshell.env("PATH"),
                   "sh", "-c",
                   // T-0244: a missing tool exits 127 so the honest "not installed" line fires
                   // (exit 0 swallowed it: six controls did nothing and said nothing)
                   "command -v nyxus-house >/dev/null 2>&1 || exit 127; exec nyxus-house \"$@\"",
                   "_"];
        houseProc.command = cmd.concat(args);
        page.lastResult = "";
        page.lastOk = true;
        houseProc.running = true;
    }

    // ── the keys, read from the shard Hyprland actually sources ─────────
    readonly property string shardPath: Quickshell.env("HOME") + "/.config/hypr/conf.d/nyxus-station.conf"
    property var keyRows: []
    function chordOf(mods, key) {
        var m = mods.replace("$mod", "SUPER").trim().split(/\s+/).filter(function (s) { return s !== ""; });
        var k = key.trim();
        var arrows = { left: "←", right: "→", up: "↑", down: "↓" };
        if (arrows[k.toLowerCase()] !== undefined) k = arrows[k.toLowerCase()];
        else if (k.length === 1) k = k.toUpperCase();
        return (m.length ? m.join("+") + "+" : "") + k;
    }
    function parseShard(t) {
        var out = [], lines = t.split("\n");
        for (var i = 0; i < lines.length; ++i) {
            var ln = lines[i];
            if (/^\s*#/.test(ln)) continue;
            var m = ln.match(/^\s*bind[a-z]*\s*=\s*([^,]*),([^,]+),\s*exec\s*,(.*)$/);
            if (!m) continue;
            var cmd = m[3], what = "";
            var w = cmd.match(/house walk (\w+)/);
            if (w) what = qsTr("walk %1").arg(w[1]);
            else if (/nyxus-house carry/.test(cmd)) what = qsTr("carry · pick up or drop the focused window");
            else if (/house map/.test(cmd)) what = qsTr("pin / unpin the map");
            else if (/house shelf|nyxus-house shelf/.test(cmd)) what = qsTr("open the first item on this room's shelf");
            else what = cmd.trim();
            out.push({ chord: page.chordOf(m[1], m[2]), what: what });
        }
        return out;
    }
    readonly property string carryChord: {
        for (var i = 0; i < keyRows.length; ++i)
            if (String(keyRows[i].what).indexOf("carry") === 0) return keyRows[i].chord;
        return "";
    }
    FileView {
        id: shardFile
        path: page.shardPath
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { page.keysUnread = false; page.keyRows = page.parseShard(text()); }
        onLoadFailed: function (error) { page.keyRows = []; page.keysUnread = error !== FileViewError.FileNotFound; }
    }
    property bool keysUnread: false        // the file is there and would not open: that is not "not installed"
    onReshown: shardFile.reload()

    // ── said in words ──────────────────────────────────────────────────────
    readonly property int roomCount: Rooms.cols * Rooms.rows
    readonly property string gridLine: page.roomCount === 1
        ? qsTr("1 room on workspace 1 · HOME is workspace %1").arg(Rooms.homeWs)
        : qsTr("%1 rooms on workspaces 1 to %1 · HOME is workspace %2").arg(page.roomCount).arg(Rooms.homeWs)
    // the grid sizes offered, and the current one even when it is not square or not in the list,
    // so the chooser always shows what the map is now
    readonly property var gridOptions: {
        var out = [{ label: qsTr("2 × 2"), value: 2 }, { label: qsTr("3 × 3"), value: 3 }, { label: qsTr("4 × 4"), value: 4 }];
        if (page.gridSize === 0)
            out.unshift({ label: Rooms.cols + " × " + Rooms.rows, value: 0 });
        else if (page.gridSize < 2 || page.gridSize > 4)
            out.unshift({ label: page.gridSize + " × " + page.gridSize, value: page.gridSize });
        return out;
    }
    function cornerWord(c) {
        return c === "bottom-left" ? qsTr("bottom left") : c === "top-right" ? qsTr("top right")
             : c === "top-left" ? qsTr("top left") : qsTr("bottom right");
    }
    function sentence(t) { var s = String(t || ""); return s === "" ? "" : s.charAt(0).toUpperCase() + s.substring(1); }
    // a pin's label when none is typed: the app id, the folder's last part, or the command's first word
    function guessLabel(what) {
        var w = String(what || "").trim();
        if (/\.desktop$/.test(w)) w = w.replace(/\.desktop$/, "").split(".").pop();
        else if (w.charAt(0) === "/" || w.charAt(0) === "~") w = w.replace(/\/+$/, "").split("/").pop();
        else w = w.split(/\s+/)[0];
        return page.sentence(w);
    }
    function pin() {
        var what = whatField.text.trim();
        if (what === "" || houseProc.running) return;
        var kind = /\.desktop$/.test(what) ? "desktop"
                 : (what.charAt(0) === "/" || what.charAt(0) === "~") ? "folder" : "exec";
        var item = { label: labelField.text.trim() !== "" ? labelField.text.trim() : page.guessLabel(what) };
        item[kind] = what;
        page.house(["shelf-add", page.room, JSON.stringify(item)]);
        labelField.text = "";
        whatField.text = "";
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "rooms"; artState: ({ n: Math.max(Rooms.cols, Rooms.rows) })
            // T-0244: the lead is the LIVE room you stand in, not only the configuration
            title: page.roomsOn && Rooms.roomLabel !== "" ? qsTr("In %1").arg(Rooms.roomLabel)
                 // (no workspace reported yet is not "outside": then the rooms are simply counted)
                 : page.roomsOn && Rooms.liveWs > 0 && Rooms.outside ? qsTr("Outside the rooms")
                 : page.roomCount === 1 ? qsTr("1 room") : qsTr("%1 rooms").arg(page.roomCount)
            status: page.roomsOn ? qsTr("On") : qsTr("Off"); statusTone: page.roomsOn ? "ok" : "dim"
            sub: !page.roomsOn ? qsTr("Super+1 to 9 and every other key work as they always did") : page.keysUnread ? qsTr("The keys for walking between them could not be read; see Keys") : page.keyRows.length === 0 ? qsTr("The keys for walking between them are not installed; see Keys") : page.roomCount === 1 ? qsTr("1 room as a grid you walk through, with Home in the middle") : qsTr("%1 rooms as a grid you walk through, with Home in the middle").arg(page.roomCount)
            reads: [
                { label: qsTr("Grid"), value: Rooms.cols + "×" + Rooms.rows, note: page.roomList.slice(0, 3).join(", ") + (page.roomList.length > 3 ? "…" : "") },
                { label: qsTr("Map"), value: page.mapMode === "auto" ? qsTr("Appears") : page.mapMode === "off" ? qsTr("Off") : qsTr("Always"), note: page.mapMode === "auto" ? qsTr("for %1 s when you move").arg((page.mapFade / 1000).toFixed(1)) : page.mapMode === "off" ? qsTr("never shown") : qsTr("stays in its corner") },
                { label: qsTr("Carry"), value: page.carryChord !== "" ? page.carryChord : page.keysUnread ? "" : qsTr("None"), words: true, note: page.keysUnread ? qsTr("could not be read") : qsTr("takes a window with you") } ]
            SetButton { text: page.roomsOn ? qsTr("Turn Rooms off") : qsTr("Turn Rooms on"); primary: !page.roomsOn; icon: "grid"; onClicked: SettingsStore.setValue("station_enabled", !page.roomsOn) }
            SetButton { text: qsTr("Shortcuts"); icon: "kb"; onClicked: Bus.openSettings("shortcuts") }
        }
    }
    SetCard {
        heading: qsTr("Rooms")
        tone: page.tone
        note: qsTr("Your workspaces laid out as a grid you walk through: HOME in the middle. The bottom bar never moves, and the wallpaper stays put. Off leaves Super+1 to 9 and every other key as they are.")

        SetRow {
            icon: "right"
            title: qsTr("Walking")
            // the same page says whether the keys exist (Keys › Carry): never "the arrows walk" without them
            sub: !page.roomsOn ? qsTr("Off · the Rooms keys do nothing")
               : page.keysUnread ? qsTr("On · but the Rooms keys could not be read (see Keys)")
               : page.keyRows.length === 0 ? qsTr("On · but the Rooms keys are not installed (see Keys)")
               : qsTr("On · the arrows walk the grid, and the map and carry key work")
            SetSwitch {
                tone: page.tone
                checked: page.roomsOn
                onToggled: function (v) { SettingsStore.setValue("station_enabled", v); }
            }
        }
        SetRow {
            icon: "type"
            title: qsTr("Room name on arrival")
            sub: page.plateOn ? qsTr("On · the room's name shows once as you arrive")
                              : qsTr("Off · arrivals are silent")
            SetSwitch {
                tone: page.tone
                checked: page.plateOn
                onToggled: function (v) { SettingsStore.setValue("station_plate", v); }
            }
        }
        SetRow {
            visible: Rooms.degraded
            icon: "file"
            title: qsTr("Map file")
            sub: String(Rooms.note || "")
            chip: qsTr("Default")
            chipTone: "warn"
        }
    }

    SetCard {
        heading: qsTr("The grid")
        tone: page.tone
        note: qsTr("Each room is a fixed workspace, so the 3×3 grid is workspaces 1 to 9 and Super+1 to 9 take you exactly where the map says. HOME is always the centre. You can also edit %1 by hand, and this page updates when you save.").arg(Rooms.mapPath)

        SetRow {
            icon: "grid"
            // T-0122: the map file is read only while Rooms is on; off, these showed the standard grid, not yours
            available: page.roomsOn
            unavailableReason: qsTr("Turn on Rooms first")
            title: qsTr("Grid size")
            sub: page.gridLine
            SetChoice {
                tone: page.tone
                value: page.gridSize
                options: page.gridOptions
                onChosen: function (v) { if (Number(v) >= 2) page.house(["resize", String(v), String(v)]); }
            }
        }
        SetRow {
            icon: "swap"
            available: page.roomsOn
            unavailableReason: qsTr("Turn on Rooms first")
            title: qsTr("Wrap at the edges")
            sub: Rooms.wrap ? qsTr("On · walking off an edge comes round to the other side")
                            : qsTr("Off · walking off an edge does nothing")
            SetSwitch {
                tone: page.tone
                checked: Rooms.wrap
                onToggled: function (v) { page.house(["wrap", v ? "on" : "off"]); }
            }
        }
        SetRow {
            icon: "wind"
            available: page.roomsOn
            unavailableReason: qsTr("Turn on Rooms first")
            title: qsTr("Switch speed")
            sub: qsTr("The slide always matches the way you travelled")
            SetChoice {
                tone: page.tone
                segmentLimit: 0
                value: page.animMs
                options: [
                    // Hyprland counts tenths of a second, so 120 and 450 were saved as 100 and 400
                    { label: qsTr("Quick · 100 ms"), value: 100 },
                    { label: qsTr("Default · 200 ms"), value: 200 },
                    { label: qsTr("Easy · 300 ms"), value: 300 },
                    { label: qsTr("Slow · 400 ms"), value: 400 }
                ]
                onChosen: function (v) { page.house(["speed", String(v)]); }
            }
        }
    }

    SetCard {
        heading: qsTr("The map")
        tone: page.tone
        note: qsTr("A small card in a corner that shows the grid, the room you are in and which rooms hold windows. Clicking a room goes there.")

        SetRow {
            icon: "eye"
            title: qsTr("Show the map")
            sub: page.mapMode === "off" ? qsTr("Never shown")
               : page.mapMode === "pinned" ? qsTr("Always up, %1").arg(page.cornerWord(page.mapCorner))
               : qsTr("Appears as you move, then fades")
            SetChoice {
                key: "station_map"
                defaultValue: "auto"
                options: [
                    { label: qsTr("Off"), value: "off" },
                    { label: qsTr("Auto-fade"), value: "auto" },
                    { label: qsTr("Always on"), value: "pinned" }
                ]
                tone: page.tone
            }
        }
        SetRow {
            icon: "screen"
            title: qsTr("Corner")
            sub: qsTr("Where the map sits")
            available: page.mapMode !== "off"
            SetChoice {
                key: "station_map_corner"
                defaultValue: "bottom-right"
                segmentLimit: 0
                options: [
                    { label: qsTr("Bottom right"), value: "bottom-right" },
                    { label: qsTr("Bottom left"), value: "bottom-left" },
                    { label: qsTr("Top right"), value: "top-right" },
                    { label: qsTr("Top left"), value: "top-left" }
                ]
                tone: page.tone
            }
        }
        SetRow {
            icon: "clock"
            title: qsTr("Fade after")
            sub: qsTr("How long it stays once you stop")
            available: page.mapMode === "auto"
            SetChoice {
                key: "station_map_fade"
                defaultValue: 2200
                options: [
                    { label: qsTr("1.2 s"), value: 1200 },
                    { label: qsTr("2.2 s"), value: 2200 },
                    { label: qsTr("3.5 s"), value: 3500 },
                    { label: qsTr("5 s"), value: 5000 }
                ]
                tone: page.tone
            }
        }
    }

    SetCard {
        heading: qsTr("Keys")
        tone: page.tone
        note: qsTr("Read from %1. These keys cannot be changed with a switch here, so this page shows them as they are. Edit that file to move them.").arg(page.shardPath)

        SetRow {
            icon: "kb"
            title: qsTr("Carry")
            sub: page.carryChord !== ""
                 ? qsTr("Picks up the focused window · press it again to drop it")
                 : page.keysUnread ? qsTr("The file with the Rooms keys could not be read")
                 : qsTr("The Rooms keys are not installed, so there are no walking or carry keys")
            valueText: page.carryChord
            chip: page.carryChord !== "" ? "" : page.keysUnread ? qsTr("Not read") : qsTr("Not installed")
            chipTone: page.keysUnread ? "warn" : "dim"
        }
        Repeater {
            model: page.keyRows
            SetRow {
                required property var modelData
                icon: "kb"
                title: page.sentence(modelData.what)
                valueText: modelData.chord
            }
        }
    }

    SetCard {
        heading: qsTr("Rooms and their shelves")
        summary: page.lastResult !== "" && page.lastOk ? qsTr("Saved") : (houseProc.running ? qsTr("Saving") : "")
        summaryTone: "ok"
        tone: page.tone
        bare: true
        note: qsTr("Pick a room, give it a name, a wallpaper of its own if you like, and pin the apps and folders that belong in it. Opening from a shelf opens the app in that room, wherever you are.")

        SetRow {
            icon: "home"
            title: qsTr("Room")
            sub: page.room !== "" ? qsTr("Workspace %1 · %2").arg(Rooms.wsOfRoom(page.room))
                                        .arg(page.shelf.length === 0 ? qsTr("nothing pinned")
                                             : page.shelf.length === 1 ? qsTr("1 pinned") : qsTr("%1 pinned").arg(page.shelf.length))
                                  : qsTr("No rooms yet")
            SetChoice {
                visible: page.roomList.length > 0
                width: visible ? implicitWidth : 0   // a hidden control takes no room (the row's trailing slot measures it)
                tone: page.tone
                segmentLimit: 0
                value: page.room
                options: page.roomList
                onChosen: function (v) { page.pick = String(v); }
            }
        }

        SetRow {
            visible: page.room !== ""
            icon: "pen"
            title: qsTr("Name")
            sub: qsTr("Now %1 · type a new name and press Enter").arg(Rooms.labelOf(page.room))
            SetField {
                id: nameField
                width: 200
                placeholder: qsTr("New name")
                onAccepted: if (nameField.text.trim() !== "") { page.house(["rename", page.room, nameField.text.trim()]); nameField.text = ""; }
            }
        }

        SetRow {
            visible: page.room !== ""
            icon: "img"
            title: qsTr("Wallpaper")
            sub: page.roomWall !== "" ? page.roomWall
                                      : qsTr("The main one · type a path and press Enter")
            SetField {
                id: wallField
                width: 200
                placeholder: qsTr("Path to an image")
                onAccepted: if (wallField.text.trim() !== "") { page.house(["wallpaper", page.room, wallField.text.trim()]); wallField.text = ""; }
            }
        }

        // ── TRK-2935 · "BACK TO MAIN" DISCARDS A CHOICE ─────────────
        // `house wallpaper <room> --clear` throws away the wallpaper the
        // user picked for this room and cannot put it back, so the button is
        // `danger`: it asks a second time, in place. Shown only while the room
        // HAS a wallpaper of its own (there is nothing to clear otherwise).
        SetRow {
            visible: page.room !== "" && page.roomWall !== ""
            icon: "undo"
            title: qsTr("Back to the main wallpaper")
            sub: qsTr("Forgets this room's own picture")
            SetButton {
                text: qsTr("Use main")
                tone: page.tone
                danger: true
                confirmText: qsTr("Clear the %1 wallpaper").arg(page.room)
                onClicked: page.house(["wallpaper", page.room, "--clear"])
            }
        }

        // ── the shelf: each pin is a row; the row opens it here, its button unpins it ──
        Repeater {
            model: page.shelf
            SetRow {
                id: pinRow
                required property var modelData
                required property int index
                readonly property string what: String(pinRow.modelData.folder || pinRow.modelData.desktop || pinRow.modelData.exec || "")
                icon: pinRow.modelData.folder ? "folder" : pinRow.modelData.desktop ? "apps" : "term"
                title: String(pinRow.modelData.label || page.guessLabel(pinRow.what))
                sub: qsTr("Opens in %1 · %2").arg(page.room).arg(pinRow.what)
                navigates: true
                chevron: false
                onActivated: Rooms.launchShelf(page.room, pinRow.index + 1)
                SetButton {
                    text: qsTr("Unpin")
                    tone: page.tone
                    onClicked: page.house(["shelf-del", page.room, String(pinRow.index + 1)])
                }
            }
        }
        SetRow {
            visible: page.room !== "" && page.shelf.length === 0
            icon: "bookmark"
            title: qsTr("Nothing pinned to %1 yet").arg(page.room)
            sub: qsTr("Pin an app or a folder below")
        }

        SetRow {
            visible: page.room !== ""
            icon: "plus"
            title: qsTr("Pin to this shelf")
            sub: qsTr("An app id, a folder or a command · Enter pins it")
            SetField {
                id: whatField
                width: 200
                placeholder: qsTr("What to pin")
                onAccepted: page.pin()
            }
        }
        SetRow {
            visible: page.room !== ""
            icon: "type"
            title: qsTr("Its label")
            sub: qsTr("Optional · the name on the shelf")
            SetField {
                id: labelField
                width: 200
                placeholder: whatField.text.trim() !== "" ? page.guessLabel(whatField.text) : qsTr("Label")
                onAccepted: page.pin()
            }
        }

        SetBanner {
            visible: page.lastResult !== "" && !page.lastOk
            text: page.lastResult
        }
    }

    // ── audit-0908 · TRK-3970 ───────────────────────────────────────────
    // The five keys this page writes. The ROOMS are not among them and must
    // not be: the shelf lives in nyxus-house's own JSON and is edited through
    // `page.house(...)`, so a settings reset that took them would silently
    // delete the owner's rooms — a reset row clears settings, never data.
    // What this clears is how the map is shown.
    SetResetRow {
        what: qsTr("Rooms")
        keys: ["station_enabled", "station_plate", "station_map",
               "station_map_corner", "station_map_fade"]
    }
}
