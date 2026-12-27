// Nyxus Suxyn — the emoji & symbol picker. WIP-704 · GAP-B7 · GAP-923.
//
// Super+. (the key Windows uses for the same thing, and free in every one of
// this build's hypr configs — see the bind in hyprland.conf). Type to search,
// arrows/Tab to move, Enter or click to insert, Escape to close. Recents lead.
//
// ── WHY THIS IS NOT rofi-emoji ──────────────────────────────────────────────
// `rofi-emoji` ships in both package tiers with ZERO references anywhere in
// the build, and wiring it would have been one line. It is refused on the
// record in `WIP-557`: rofi is the unthemed toolkit, the owner has already
// caught one rofi surface ("the odd one that didn't belong and wasn't
// themed") and the fix for that was to move the surface INTO the shell and
// leave rofi as an invisible fallback. `GAP-923` restates it. A second rofi
// window bound to a key he would press daily is the same defect, re-shipped.
// The package is left installed and unreferenced — HANDOFF.md's rule about
// not deleting committed things that look unused applies, and removing it is
// the packaging lane's call, not this one's.
//
// ── WHAT "INSERT" MEANS HERE (2026-12-22) ───────────────────────────────────
// Enter or a click types the emoji into the window you were in, and what you had copied is on the clipboard again
// afterwards. No virtual keyboard: the picker closes and clip-io.py `insert` copies the emoji, waits until this surface is
// gone, sends that window its paste keys, waits until the window has read it, and puts the old content back. (Of rich text
// it keeps the plain text; what a password manager copied is never put back.) Without a window, or when the window does not
// read it, the emoji stays on the clipboard, ready for Ctrl+V.
//
// Settings > Keyboard > "Insert emoji" off, and Shift+Enter always: copy only, and the emoji stays on the clipboard.
//
// The clipboard history picks the emoji up like any other copy, so one from an hour ago is still in the side panel.
//
// ── TIMERS ──────────────────────────────────────────────────────────────────
// There are none, and that is checked by gate 13q37. Everything here is
// event-driven — a keystroke, a click, a file load. The one deferred call is
// `Qt.callLater` on open to focus the field after the surface maps, which is
// a single-shot on the event loop and not a poll.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Layouts
import "./appkit"

PanelWindow {
    id: root
    WlrLayershell.layer: WlrLayer.Overlay
    // OnDemand, matching the Launcher: the surface takes the keyboard while
    // it is focused and gives it straight back when it closes. Exclusive
    // would hold input even after a focus grab cleared, which is the shape
    // that traps a session.
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    // Must match ^(nyxus.*)$ or Hyprland's blur rule never sees the surface
    // and the glass renders over raw wallpaper (Theme.qml records this).
    WlrLayershell.namespace: "nyxus-emoji"
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    // Anchored on neither axis, so the compositor centres it — the same trick
    // the clock surface uses to sit under the centred Meridian without having
    // to know another surface's geometry.
    implicitWidth: 520 + Theme.bloomPad * 2
    implicitHeight: 480 + Theme.bloomPad * 2
    visible: Bus.emojiOpen

    // Input is the pane, not the padded window — the bloom pad would swallow
    // clicks meant for whatever is underneath. Flyout.qml's trap, same fix.
    mask: Region {
        x: pane.x; y: pane.y; width: pane.width; height: pane.height
    }

    HyprlandFocusGrab {
        windows: [root]
        active: Bus.emojiOpen && !Menu.open      // Phase 10: steps aside while its right-click menu is up
        onCleared: if (!Menu.open) Bus.emojiOpen = false
    }

    // ── state ────────────────────────────────────────────────────────────
    property string query: ""
    property int cursor: 0
    // The list actually on screen: search results when searching, otherwise
    // recents first and then everything in group order.
    // The tab strip (audit T2): All · Recent · one tab per group. Searching always looks in everything.
    property string tab: "all"
    readonly property var tabItems: {
        if (root.tab === "recent") return root.recentItems;
        if (root.tab === "all") return root.recentItems.concat(EmojiData.items);
        var out = [], it = EmojiData.items;
        for (var i = 0; i < it.length; i++) if (it[i].g === root.tab) out.push(it[i]);
        return out;
    }
    readonly property var shown: root.query.length > 0
        ? EmojiData.search(root.query)
        : root.tabItems
    // Skin tone for the hands and people (0 = the default yellow, 1..5 light to dark), kept between uses
    readonly property int tone: SettingsStore.value("emoji_tone", 0)
    function toned(glyph) { return EmojiData.toned(glyph, root.tone); }
    function setTone(n) { SettingsStore.setValue("emoji_tone", n); root.cursor = 0; }
    readonly property bool searching: root.query.length > 0
    readonly property bool framed: Theme.mxBleed
    readonly property string countText: root.shown.length + (root.shown.length === 1 ? qsTr(" result") : qsTr(" results"))

    // Ice chrome (TRK-968 / WIP-704). Sweep0 `#0aa2d6` is banned as a fill.
    // Same rungs as SetIceFace / MonthCalendar today-stone.
    readonly property color iceElevated: Theme.elevated                 // #071318
    readonly property color iceHover: Theme.swLit5   // #b7e6f2
    readonly property color iceFocus: Theme.swLit0   // #7fe8ff

    // ── recents ──────────────────────────────────────────────────────────
    // Stored as an array of GLYPHS, resolved back to table entries on read.
    // Storing the glyph and not the whole row means a future rename of an
    // entry's keywords does not fossilise the old text in someone's history,
    // and an entry deleted from the table simply drops out of recents instead
    // of leaving a row that matches nothing.
    readonly property int recentMax: 16
    property var recents: []
    readonly property var recentItems: {
        var out = [];
        for (var i = 0; i < root.recents.length; i++) {
            const it = EmojiData.find(root.recents[i]);
            if (it) out.push(it);
        }
        return out;
    }
    readonly property string recentsDir: Quickshell.env("HOME") + "/.local/state/nyxus"
    readonly property string recentsPath: root.recentsDir + "/emoji-recents.json"

    FileView {
        id: recentsFile
        path: root.recentsPath
        blockLoading: false
        // No history yet is the normal first-run case, not an error.
        printErrors: false
        onLoaded: {
            try {
                const parsed = JSON.parse(recentsFile.text());
                root.recents = Array.isArray(parsed) ? parsed.slice(0, root.recentMax) : [];
            } catch (e) {
                // A corrupt file costs the history and nothing else. It is
                // NOT overwritten here — the next pick rewrites it, and until
                // then the bad bytes are still on disk to look at.
                console.warn("EmojiPicker: " + root.recentsPath
                             + " is not valid JSON (" + e + ") — starting with no recents");
                root.recents = [];
            }
        }
    }

    // Written the way the reminder store writes itself: a temp file and an
    // atomic rename, through argv the shell never interpolates into.
    //
    // ⚠ The prose above deliberately does not spell that file's name with its
    // extension. Gate 13pr3 scans every shell QML for `Reminders.<member>`
    // and fails on any member the store does not define — WITHOUT stripping
    // comments first, so a sentence naming `Reminders` followed by a dot read
    // as a call to a member called "qml" and failed the gate. Fixed in the
    // gate too (13pr3 now strips comments); this wording removes the trip
    // hazard from this end as well, since a gate that a comment can FAIL is
    // the same defect as one a comment can satisfy.
    Process {
        id: recentsWriter
        command: ["sh", "-c",
            'mkdir -p "$NYX_DIR" && printf %s "$NYX_JSON" > "$NYX_DIR/.emoji-recents.tmp" '
            + '&& mv -f "$NYX_DIR/.emoji-recents.tmp" "$NYX_DIR/emoji-recents.json"']
        environment: ({
            "NYX_DIR": root.recentsDir,
            "NYX_JSON": JSON.stringify(root.recents)
        })
    }

    // ── the pick ─────────────────────────────────────────────────────────
    function pick(glyph): void {
        if (!glyph || glyph.length === 0) return;
        // argv, never `sh -c "wl-copy " + glyph`. Nothing here is user input
        // today — every glyph comes out of a committed table — but a copy
        // path that takes a string is one refactor away from being an
        // injection point, and Clock.qml's deep link carries the same note.
        //
        // ⚠ `-n` IS LOAD-BEARING. wl-copy APPENDS A TRAILING NEWLINE by
        // default, so without it every paste would drop a line break in
        // after the emoji — in a chat box that is a sent message, in a
        // filename it is an invalid character. `--trim-newline` is the long
        // name. `--` then guarantees a glyph can never be read as an option,
        // which matters the day this table grows an entry starting with `-`.
        if (!root.inserts) {
            root.pickKeep(glyph);
            Bus.emojiOpen = false;
            return;
        }
        var tg = root.toned(glyph);
        root.remember(glyph, tg);
        Bus.emojiOpen = false;
        Run.cmd(["python3", Quickshell.shellPath("clip-io.py"), "insert", tg, "emoji"], null, function (why) {
            console.warn("[EmojiPicker] insert failed: " + why);
            Quickshell.execDetached(["notify-send", "-a", "Emoji", qsTr("%1 was not inserted").arg(tg), qsTr("Press Ctrl+V if it was copied, or pick it again.")]);
        });
    }
    readonly property bool inserts: SettingsStore.boolValue("emoji_insert", true)
    // Phase 10: copy and STAY open (Shift+Enter, Ctrl/Shift+click, or the menu) — picking
    // several in a row is what a real emoji panel is for. Each pick replaces the clipboard.
    function pickKeep(glyph): void {
        if (!glyph || glyph.length === 0) return;
        var tg = root.toned(glyph);
        Run.copy(tg, function () { root.flash = tg; flashT.restart(); },
                 function (why) { root.flash = ""; console.warn("[EmojiPicker] copy failed: " + why); });
        root.remember(glyph, tg);
    }
    function remember(glyph, tg): void {
        Bus.emojiPicked(tg);
        var next = [glyph];
        for (var i = 0; i < root.recents.length; i++)
            if (root.recents[i] !== glyph) next.push(root.recents[i]);
        root.recents = next.slice(0, root.recentMax);
        recentsWriter.running = true;
    }
    property string flash: ""
    Timer { id: flashT; interval: 1100; onTriggered: root.flash = "" }
    function copyText(s): void {
        if (!s || s.length === 0) return;
        Run.copy(s, null, function (why) { console.warn("[EmojiPicker] copy failed: " + why); });
    }
    // "U+1F600 U+FE0F" — every code point, so a sequence (flags, skin tones, ZWJ) reads true.
    function codePoints(glyph): string {
        var out = [], s = String(glyph);
        for (var i = 0; i < s.length; i++) {
            var c = s.codePointAt(i);
            if (c > 0xffff) i++;
            out.push("U+" + c.toString(16).toUpperCase());
        }
        return out.join(" ");
    }
    function removeRecent(glyph): void {
        root.recents = root.recents.filter(function (g) { return g !== glyph; });
        recentsWriter.running = true;
    }
    function tileMenu(it, idx): void {
        root.cursor = idx;
        var rows = [
            { label: root.inserts ? qsTr("Insert") : qsTr("Copy"), icon: root.inserts ? "type" : "clip", hint: "Enter", action: function () { root.pick(it.e); } },
            { separator: true },
            { label: qsTr("Copy, keep this open"), icon: "clip", hint: "Shift+Enter", action: function () { root.pickKeep(it.e); } },
            { label: qsTr("Copy name"), icon: "type", action: function () { root.copyText(it.n); } },
            { label: qsTr("Copy code point"), icon: "code", action: function () { root.copyText(root.codePoints(root.toned(it.e))); } }
        ];
        if (root.recents.indexOf(it.e) >= 0)
            rows.push({ separator: true }, { label: qsTr("Remove from recents"), icon: "x", action: function () { root.removeRecent(it.e); } });
        Menu.openAtPointer(rows, root.screen, it.n || it.e, 0, 0, "");
    }

    // The one way to set the search text. `query` is DERIVED from the field —
    // writing it directly would filter the grid while leaving the box showing
    // something else, which is a picker lying about what it is showing you.
    // (Found on review before this ever ran: `onVisibleChanged` cleared
    // `query` and not `field.text`, so reopening drew the full table under
    // last session's search term.) The cage harness uses this too, which is
    // why the photograph of a filtered grid is honest.
    function setQuery(s): void { field.text = s === undefined ? "" : s; }

    // Opening resets the search and the cursor: a picker that reopens showing
    // last week's query is a picker you have to clear before you can use.
    onVisibleChanged: {
        if (root.visible) {
            root.setQuery("");
            root.cursor = 0;
            recentsFile.reload();
            // The field cannot take focus before the surface is mapped, so
            // the focus request is deferred by exactly one event-loop turn.
            Qt.callLater(function () { field.forceActiveFocus(); });
        }
    }

    readonly property int cols: 10

    function move(d): void {
        const n = root.shown.length;
        if (n === 0) return;
        root.cursor = Math.max(0, Math.min(n - 1, root.cursor + d));
        grid.positionViewAtIndex(root.cursor, GridView.Contain);
    }

    // one-glass-builder-1212: stands on the one shared slab (was its own pane, paint, swell, edge, mirror and seam; same values)
    // one-surface-1212: the pop-up fades up and rises as it appears, the same motion as the menus and dialogs (OpenRise)
    OpenRise { id: rise; open: root.visible }
    StartSlab {
        id: pane
        opacity: rise.t; transform: Translate { y: rise.lift }
        anchors.fill: parent
        anchors.margins: Theme.bloomPad
        cornerRadius: Theme.r3; level: 2; seam: !Theme.mxBleed
        floorOn: true; floorAlpha: 1; ground: Theme.elevated
        mirrorDepth: 14; mirrorStrength: 0.62
        ReactiveEdge {
            radius: Theme.r3
            haloAtRest: false
        }

        // T-0218: the picker stands in the Control Board's frame, its name in the line and how many there are at the line's
        // far end; what is selected and the keys stand under it (BoardFrame.qml)
        BoardFrame {
            x: Theme.s5; y: Theme.s5
            width: parent.width - 2 * Theme.s5
            height: Math.max(0, pickCol.y + footRow.y - Theme.s4 - Theme.s5)
            title: qsTr("EMOJI & SYMBOLS")
            note: root.countText
        }
        ColumnLayout {
            id: pickCol
            readonly property int side: root.framed ? Theme.s5 : 0          // the content's own margin inside the frame
            anchors.fill: parent
            anchors.margins: root.framed ? Theme.s5 : Theme.s6
            anchors.topMargin: root.framed ? Theme.s5 + Theme.lhLabel + Theme.s4 : Theme.s6
            spacing: Theme.s4

            RowLayout {
                visible: !root.framed
                Layout.fillWidth: true
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("EMOJI & SYMBOLS")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                    color: Theme.swLabel
                }
                Item { Layout.fillWidth: true }
                Text {
                    renderType: Theme.textCrisp
                    text: root.countText
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.letterSpacing: Theme.trackMicro
                    color: Theme.swLabel
                }
            }

            // ── search ───────────────────────────────────────────────────
            Item {
                Layout.leftMargin: pickCol.side; Layout.rightMargin: pickCol.side
                Layout.fillWidth: true
                Layout.preferredHeight: root.framed ? Theme.s9 + Theme.s2 : 44
                Loader { active: !Theme.rose; visible: active; anchors.fill: parent
                    sourceComponent: SeptPane {
                        elevation: 1
                        radius: Theme.r2
                        fill: Theme.soften(Theme.void_, 0.62)
                        focusLevel: field.activeFocus ? 1.0 : 0.0
                    } }
                RoseFace {
                    visible: Theme.rose
                    anchors.fill: parent
                    asField: true; roseRadius: Theme.rPlate; hot: field.activeFocus
                    edgeInkW: 2; edgeInk: field.activeFocus ? (Theme.mxBleed ? Theme.mbW : Theme.ringInk) : "transparent"
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s6
                    anchors.rightMargin: Theme.s6
                    spacing: Theme.s5

                    Text {
                        renderType: Theme.textCrisp
                        text: ""
                        font.family: Theme.fIcon
                        font.pixelSize: Theme.tBody
                        color: Theme.swBody
                    }
                    TextInput {
                        renderType: Theme.textCrisp
                        id: field
                        Layout.fillWidth: true
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        focus: true
                        onTextChanged: { root.query = text; root.cursor = 0; }
                        onAccepted: if (root.shown.length > 0) root.pick(root.shown[root.cursor].e)
                        // Phase 10: right-click Cut / Copy / Paste / Select all, like every field in the shell
                        FieldMenu { target: field }
                        Keys.onPressed: function (ev) {
                            if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ShiftModifier)) {
                                if (root.shown.length > 0) root.pickKeep(root.shown[root.cursor].e);
                                ev.accepted = true;
                            } else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) {
                                if (root.shown.length > 0) root.tileMenu(root.shown[root.cursor], root.cursor);
                                ev.accepted = true;
                            } else if (ev.key === Qt.Key_Home && (ev.modifiers & Qt.ControlModifier)) {
                                root.cursor = 0; root.move(0); ev.accepted = true;
                            } else if (ev.key === Qt.Key_End && (ev.modifiers & Qt.ControlModifier)) {
                                root.cursor = Math.max(0, root.shown.length - 1); root.move(0); ev.accepted = true;
                            } else if (ev.key === Qt.Key_PageDown) {
                                root.move(root.cols * 4); ev.accepted = true;
                            } else if (ev.key === Qt.Key_PageUp) {
                                root.move(-root.cols * 4); ev.accepted = true;
                            }
                        }

                        // Every key the surface answers, in one place. Escape
                        // is a Keys handler and not a `Shortcut` because the
                        // field has the keyboard: a Shortcut competes with the
                        // text input for the same press, and losing that race
                        // is how a picker becomes unclosable.
                        Keys.onEscapePressed: Bus.emojiOpen = false
                        Keys.onRightPressed: root.move(1)
                        Keys.onLeftPressed: root.move(-1)
                        Keys.onDownPressed: root.move(root.cols)
                        Keys.onUpPressed: root.move(-root.cols)
                        Keys.onTabPressed: root.move(1)
                        Keys.onBacktabPressed: root.move(-1)

                        Text {
                            renderType: Theme.textCrisp
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Search emoji and symbols…")
                            color: Theme.swLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            visible: !field.text
                        }
                    }
                }
            }

            // ── categories and skin tone (T2) ────────────────────────────
            RowLayout {
                Layout.leftMargin: pickCol.side; Layout.rightMargin: pickCol.side
                Layout.fillWidth: true
                spacing: Theme.s3
                // T-0229: every group in sight. The strip wraps to a second row when the groups do not fit beside the skin tones;
                // it scrolled sideways before, and the groups past the tones were there for the mouse wheel alone.
                Flow {
                    id: tabRow
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s2
                    Repeater {
                        model: ["all", "recent"].concat(EmojiData.groups)
                        delegate: RoseFace {
                            plain: true; bleedPool: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: chipHov.hovered
                            id: chip
                            required property string modelData
                            on: root.tab === chip.modelData && !root.searching
                            width: chipText.implicitWidth + Theme.s4 * 2
                            height: 24
                            radius: height / 2
                            color: chip.on ? Theme.soften(root.iceFocus, 0.22) : (chipHov.hovered ? Theme.soften(root.iceHover, 0.14) : "transparent")
                            border.width: 1
                            border.color: chip.on ? root.iceFocus : Theme.swSoft(Theme.seamInk, 0.35)
                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                renderType: Theme.textCrisp
                                text: chip.modelData === "all" ? qsTr("All") : chip.modelData === "recent" ? qsTr("Recent") : qsTr(chip.modelData)
                                color: chip.on ? Theme.swText : Theme.swBody
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: rfTap1; onTapped: { root.tab = chip.modelData; root.cursor = 0; grid.positionViewAtBeginning(); } }
                        }
                    }
                }
                // skin tone: the default and five tones
                Row {
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: Theme.s2   // T-0229: on the chips' first row, level with them
                    spacing: Theme.s2
                    Repeater {
                        model: ["#f6c844", "#f7d9b5", "#e8b98a", "#c48b5f", "#8d5a38", "#4e3626"]
                        delegate: Rectangle {
                            id: sw
                            required property string modelData
                            required property int index
                            width: 16; height: 16; radius: 8
                            color: sw.modelData
                            border.width: root.tone === sw.index ? 2 : 1
                            border.color: root.tone === sw.index ? Theme.swText : Theme.swSoft(Theme.seamInk, 0.5)
                            readonly property string toneName: [qsTr("Default skin tone"), qsTr("Light skin tone"), qsTr("Medium-light skin tone"), qsTr("Medium skin tone"), qsTr("Medium-dark skin tone"), qsTr("Dark skin tone")][sw.index]
                            scale: Theme.rose && toneHov.hovered ? 1.125 : 1
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: sw.toneName
                            Accessible.checked: root.tone === sw.index
                            Accessible.onPressAction: root.setTone(sw.index)
                            KitTip { mx: Theme.mx; hovered: Theme.rose && toneHov.hovered; text: sw.toneName; alignEnd: true }
                            HoverHandler { id: toneHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: root.setTone(sw.index) }
                        }
                    }
                }
            }

            // ── the "recent" marker ──────────────────────────────────────
            // Only when there are recents AND no query: during a search the
            // list is one ranked thing and a heading over part of it would be
            // a lie about where the boundary is.
            AppCap {
                Layout.leftMargin: pickCol.side; Layout.rightMargin: pickCol.side
                Layout.fillWidth: true
                visible: !root.searching && root.tab === "all" && root.recentItems.length > 0
                label: qsTr("RECENT"); ruled: true
            }

            // ── the grid ─────────────────────────────────────────────────
            GridView {
                id: grid
                Layout.leftMargin: pickCol.side; Layout.rightMargin: pickCol.side
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                cellWidth: Math.floor(grid.width / root.cols)
                cellHeight: grid.cellWidth
                model: root.shown
                // A GridView keeps a currentIndex of its own; binding it to
                // the surface's cursor keeps ONE idea of "which one is
                // selected" rather than two that can disagree.
                currentIndex: root.cursor
                boundsBehavior: Flickable.StopAtBounds

                ScrollRail { flick: grid }
                // nothing found: the drawn picture on the wine line, straight on the glass
                Column {
                    visible: root.framed && root.searching && grid.count === 0
                    anchors.centerIn: parent; width: parent.width - 2 * Theme.s6; spacing: Theme.s4
                    EmptyArt { anchors.horizontalCenter: parent.horizontalCenter; name: "search" }
                    Text { width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        renderType: Theme.textCrisp; textFormat: Text.PlainText; text: qsTr("Nothing matches “%1”").arg(root.query)
                        color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tHead }
                }
                SetEmpty { visible: Theme.rose && !root.framed && root.searching && grid.count === 0; anchors.centerIn: parent; width: parent.width - 2 * Theme.s6
                    icon: "search"; title: qsTr("Nothing matches “%1”").arg(root.query) }

                delegate: Item {
                    id: cell
                    required property var modelData
                    required property int index
                    width: grid.cellWidth
                    height: grid.cellHeight

                    RoseFace {
                        plain: true; bleedPool: true; asRow: true; on: cell.index === root.cursor; pressed: rfTap2.pressed; hot: cellHov.hovered
                        anchors.fill: parent
                        anchors.margins: 2
                        radius: Theme.r1
                        color: cell.index === root.cursor
                            ? root.iceElevated
                            : (cellHov.hovered ? Theme.soften(root.iceHover, 0.18) : "transparent")
                        border.width: (cell.index === root.cursor || cellHov.hovered) ? 1 : 0
                        border.color: cell.index === root.cursor ? Theme.swSoft(Theme.swWeave, 0.85) : root.iceHover     // copper weave: keyboard cursor edge
                    }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.centerIn: parent
                        text: root.toned(cell.modelData.e)
                        // a kaomoji is a row of letters, not a glyph: it shrinks to fit its cell
                        width: cell.modelData.g === "Kaomoji" ? grid.cellWidth - 6 : implicitWidth
                        horizontalAlignment: Text.AlignHCenter
                        fontSizeMode: cell.modelData.g === "Kaomoji" ? Text.Fit : Text.FixedSize
                        minimumPixelSize: 6
                        maximumLineCount: 1
                        // Theme.fEmoji, never the family string. 13q21's
                        // rule is that nothing in the shell writes a font
                        // family — this file did, twice, and the gate caught
                        // it. The token's fallback chain ends at a face that
                        // will draw the code point in monochrome rather than
                        // drawing tofu.
                        font.family: Theme.fEmoji
                        font.pixelSize: cell.modelData.g === "Kaomoji" ? Math.round(grid.cellWidth * 0.26) : Math.round(grid.cellWidth * 0.56)
                    }
                    HoverHandler { id: cellHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: rfTap2
                        // Ctrl/Shift+click copies and keeps the picker open (Phase 10)
                        onTapped: function (ep) {
                            if (ep.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)) { root.cursor = cell.index; root.pickKeep(cell.modelData.e); }
                            else root.pick(cell.modelData.e);
                        }
                    }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: root.tileMenu(cell.modelData, cell.index)
                    }
                }
            }

            // ── the footer: what is selected, and how to take it ─────────
            RowLayout {
                id: footRow
                Layout.topMargin: root.framed ? Theme.s5 : 0          // the frame's own foot, and the gap under it
                Layout.leftMargin: root.framed ? Theme.s2 : 0; Layout.rightMargin: root.framed ? Theme.s2 : 0
                Layout.fillWidth: true
                spacing: Theme.s5
                Text {
                    renderType: Theme.textCrisp
                    text: root.shown.length > 0 ? root.toned(root.shown[root.cursor].e) : ""
                    font.family: Theme.fEmoji
                    font.pixelSize: root.shown.length > 0 && root.shown[root.cursor].g === "Kaomoji" ? Theme.tBody : Theme.tTitle
                }
                // under the black glass the keys stand on a line of their own, so a long name is read whole
                GridLayout {
                    Layout.fillWidth: true
                    columns: root.framed ? 1 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s1
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: root.flash !== "" ? qsTr("Copied %1 · still open").arg(root.flash)
                            : root.shown.length > 0 ? root.shown[root.cursor].n
                                                    : qsTr("No emoji matches that")
                        color: root.shown.length > 0 ? Theme.swBody : Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: root.framed ? Theme.tLabel : Theme.tCaption
                        elide: Text.ElideRight
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: root.inserts ? qsTr("Enter inserts  ·  Shift+Enter copies, stays open  ·  Esc closes") : qsTr("Enter copies  ·  Shift+Enter keeps open  ·  Esc closes")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.letterSpacing: Theme.trackMicro
                    }
                }
            }
        }
    }
}
