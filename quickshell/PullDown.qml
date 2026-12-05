// Nyxus Suxyn — THE PULL-DOWN. The quick glance at the top edge.
//
// Owner 2026-11-27: "i possible was thinking of a top bar/fly out maybe". Of
// the three top ideas he was shown he chose this one: nothing lives at the top
// of the screen until it is wanted.
//
// What it is: a short lit grip in the middle of the top edge, and a sheet of
// the same layered glass as the widgets that drops from it. On the sheet: six
// quick switches, sound and light, what is playing, the time, and the newest
// notices. The switches and sliders are the side panel's own parts
// (TogglePill, SliderRow) used exactly as they are, wired to the same Sys /
// SettingsStore calls the side panel makes — so the two can never disagree.
//
// What it is NOT: a second control centre. The right-side flyout stays the
// full panel (Wi-Fi list, Bluetooth devices, sound devices, clipboard,
// capture, every notice). Opening either closes the other (Bus.togglePullDown
// and the Connections below), and the last line of the sheet points there.
//
// How it opens
//   · the pointer held against the middle third of the top edge for 0.2 s
//   · a click on the grip
//   · `qs ipc call nyxus pulldown` (Super+N; Super+A stays the side panel)
// How it closes
//   · Escape · a click anywhere outside · the pointer away from it for 0.6 s
//     (only once the pointer has been on it, so a key-opened sheet does not
//     close by itself) · the side panel, Start, Task View or the power menu
//     opening · a window going full screen
//
// ⚠ COST AT REST IS ONE 2 px STRIP. No timer runs and nothing polls: the two
// timers below are one-shots started when "the pointer is on the edge and the
// sheet is shut" / "the sheet is open and the pointer has left it" becomes
// true and stopped when it stops being true, so they exist only inside those
// moments. (One-shots started by hand on purpose. The first draft used
// `repeat: true` with `running` bound, and in the off-screen harness the hold
// timer of that shape once fired the instant it was started; a stand-alone
// probe of the same shape did not reproduce it, so the cause is not known.
// The one-shot form has no such run on record.) The sheet's contents are not
// even built until the first pull (`_built`), and its clock is `enabled` only
// while open.
//
// ⚠ FULL SCREEN. While the focused desktop has a full-screen window the edge
// strip is not mapped at all, so a game or a film can never trip it; an open
// sheet closes the moment a window goes full screen.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

Scope {
    id: pd

    readonly property var screen: Prefs.primaryScreen   // Q-010: the main screen (was screens[0])
    readonly property bool open: Bus.pullDownOpen

    // The same question Widgets.qml asks before it animates a chip.
    function _fullscreenNow() {
        var mon = pd.screen ? Hyprland.monitorFor(pd.screen) : null;
        var ws = mon ? mon.activeWorkspace : null;
        return !!(ws && ws.hasFullscreen === true);
    }
    readonly property bool fullscreen: pd._fullscreenNow()
    onFullscreenChanged: if (pd.fullscreen) Bus.pullDownOpen = false

    // `pulldown_edge` (Settings > Taskbar): the top-edge touch can be switched
    // off and the sheet kept on its key alone.
    readonly property bool edgeWanted: SettingsStore.boolValue("pulldown_edge", true)
    readonly property bool onTv: Prefs.tvScreen(pd.screen)
    readonly property bool armed: pd.edgeWanted && !pd.fullscreen && !pd.onTv && !Prefs.arcadeMode

    readonly property int holdMs: 200       // how long the pointer rests on the edge
    readonly property int awayMs: 600       // how long it may be away before the sheet lifts
    readonly property int sheetW: 928       // 24 + 336 + 32 + 264 + 32 + 216 + 24
    readonly property int gripW: 64

    // Built on the first pull, kept afterwards (a second pull must be instant).
    property bool _built: false
    onOpenChanged: {
        if (pd.open) pd._built = true;
        pd._entered = false;
    }
    property bool _entered: false

    // 0 shut, 1 down. Travel is rounded to whole pixels where it is used, so
    // the sheet's last frame is its resting frame and its text never sits on
    // a half pixel.
    property real t: pd.open ? 1 : 0
    Behavior on t {
        enabled: !Prefs.reducedMotion
        NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic }
    }

    Connections {
        target: Bus
        function onFlyoutOpenChanged()   { if (Bus.flyoutOpen)   Bus.pullDownOpen = false; }
        function onLauncherOpenChanged() { if (Bus.launcherOpen) Bus.pullDownOpen = false; }
        function onTaskViewOpenChanged() { if (Bus.taskViewOpen) Bus.pullDownOpen = false; }
        function onPowerOpenChanged()    { if (Bus.powerOpen)    Bus.pullDownOpen = false; }
    }

    // ── the edge: a 2 px strip across the middle third, and the grip ─────
    PanelWindow {
        id: edge
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.namespace: "nyxus-pulldown-edge"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: strip }
        visible: pd.armed && !pd.open && pd.t < 0.001
        implicitWidth: pd.screen ? Math.round(pd.screen.width / 3) : 640
        implicitHeight: 8

        Item {
            Accessible.ignored: true
            id: strip
            width: parent.width
            height: 2
            HoverHandler { id: edgeHover }
            TapHandler { id: edgeTap; onTapped: Bus.togglePullDown() }
        }
        // The hold. A one-shot started and stopped by hand (see the header):
        // it exists only while the pointer is resting on the edge, and never
        // while the edge is switched off or a window is full screen.
        readonly property bool hot: pd.armed && edgeHover.hovered && !pd.open
        onHotChanged: edge.hot ? holdTimer.restart() : holdTimer.stop()
        Timer {
            id: holdTimer
            interval: pd.holdMs
            onTriggered: if (edge.hot) Bus.togglePullDown()
        }
        Rectangle {
            // the grip: 64 x 2 on whole pixels, brighter under the pointer
            x: Math.round((parent.width - pd.gripW) / 2)
            y: 3
            width: pd.gripW
            height: 2
            radius: 1
            // rest / under the pointer / pressed
            color: edgeTap.pressed ? Theme.copperGlow : (edgeHover.hovered ? Theme.copper : Theme.soften(Theme.lookSeam, 0.72))     // copper accent (aud-J1): hover / press; rest stays the seam
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
    }

    // ── the sheet ────────────────────────────────────────────────────────
    PanelWindow {
        id: win
        screen: pd.screen
        anchors { top: true }
        exclusionMode: ExclusionMode.Ignore
        exclusiveZone: 0
        color: "transparent"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "nyxus-pulldown"
        WlrLayershell.keyboardFocus: pd.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        mask: Region { item: catcher }
        HyprlandFocusGrab { windows: [win]; active: pd.open; onCleared: Bus.pullDownOpen = false }
        visible: pd.open || pd.t > 0.001
        implicitWidth: pd.sheetW + Theme.bloomPad * 2
        implicitHeight: (body.item ? body.item.sheetH : 280) + Theme.bloomPad

        Shortcut {
            sequence: "Escape"
            enabled: pd.open
            onActivated: Bus.pullDownOpen = false
        }
        // "Moving away closes". Also a one-shot started by hand: it exists
        // only while the sheet is open, the pointer has been on it, has left
        // it, and nothing is being held.
        readonly property bool away: pd.open && pd._entered && !sheetHover.hovered && !holding.active
        onAwayChanged: win.away ? awayTimer.restart() : awayTimer.stop()
        Timer {
            id: awayTimer
            interval: pd.awayMs
            onTriggered: if (win.away) Bus.pullDownOpen = false
        }
        Item {
            // What takes the pointer: the sheet where it is right now. The
            // sheet is its CHILD, so "the pointer is on the sheet" is asked of
            // the parent of every control on it — a switch or a slider under
            // the pointer cannot make the sheet think the pointer has left.
            id: catcher
            x: Theme.bloomPad
            y: 0
            width: pd.sheetW
            height: body.item ? Math.max(0, body.item.y + body.item.sheetH) : 0
            HoverHandler {
                id: sheetHover
                onHoveredChanged: if (hovered) pd._entered = true
            }
            // A slider dragged past the edge of the sheet is still being held.
            PointHandler { id: holding; acceptedButtons: Qt.LeftButton }
            Loader {
                id: body
                active: pd._built
                sourceComponent: sheetComp
            }
        }
    }

    // A section heading, as the side panel writes one.
    component Head: RowLayout {
        id: head
        property string text: ""
        property real tone: 0.3
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            text: head.text
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        Rail { Layout.fillWidth: true; tone: head.tone; strength: 0.22; waist: 0.9 }
    }

    // A glyph button with all three states: hover, pressed, focus.
    component GlyphButton: Item {
        activeFocusOnTab: gb.enabled
        Accessible.role: Accessible.Button
        Accessible.name: gb.hint.length > 0 ? gb.hint : gb.glyph
        Accessible.focusable: true
        Accessible.onPressAction: gb.activated()
        Keys.onReturnPressed: function (e) { gb.activated(); e.accepted = true; }
        Keys.onSpacePressed: function (e) { gb.activated(); e.accepted = true; }
        FocusRing { anchors.fill: parent; radius: Theme.r1; active: parent.activeFocus }
        id: gb
        property string glyph: ""
        property int px: Theme.tBody
        property bool strong: false
        property string hint: ""
        signal activated()
        width: 32
        height: 32
        opacity: gb.enabled ? 1.0 : 0.4
        Rectangle {
            anchors.fill: parent
            radius: Theme.r1
            color: Theme.soften(Theme.text, gbTap.pressed ? 0.14 : (gbHov.hovered ? 0.07 : 0))
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: gb.glyph
            font.family: Theme.fIcon
            font.pixelSize: gb.px
            color: (gb.strong || gbHov.hovered) ? Theme.text : Theme.textMuted
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        HoverHandler { id: gbHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: gbTap; enabled: gb.enabled; onTapped: gb.activated() }
    }

    Component {
        id: sheetComp

        FocusScope {
            id: sheet
            width: pd.sheetW
            readonly property int padX: Theme.s8        // 24
            readonly property int padTop: Theme.s7      // 20
            readonly property int padFoot: Theme.s8     // 24, holds the grip
            readonly property int sheetH: cols.implicitHeight + sheet.padTop + sheet.padFoot
            height: sheet.sheetH
            y: -Math.round((1 - pd.t) * (sheet.sheetH + Theme.s8))
            opacity: Math.min(1, pd.t * 3)
            focus: true

            // ── keyboard: nothing here is reachable only by pointer ──────
            // Tab / Shift+Tab walk every control; arrows move inside the
            // switch grid and nudge a slider; Space or Enter presses.
            property int sel: -1
            readonly property var ctl: [pWifi, pBt, pAir, pDnd, pNight, pMic, sVol, sBri, bPrev, bPlay, bNext, moreLink]
            function _usable(i) { return i >= 0 && i < ctl.length && ctl[i].visible && ctl[i].enabled; }
            function step(d) {
                var i = sheet.sel;
                for (var n = 0; n < ctl.length; n++) {
                    i = (i + d + ctl.length) % ctl.length;
                    if (sheet._usable(i)) { sheet.sel = i; return; }
                }
            }
            function press() {
                var i = sheet.sel;
                if (!sheet._usable(i)) return;
                if (i <= 5) ctl[i].toggled();
                else if (i >= 8) ctl[i].activated();
            }
            function nudge(d) {
                if (sheet.sel === 6) Sys.setVolume(Math.max(0, Math.min(1, Sys.volume + d * 0.05)));
                else if (sheet.sel === 7) sheet.setBrightness(Math.max(0.01, Math.min(1, sheet.brightness + d * 0.05)));
            }
            Keys.onPressed: (e) => {
                var s = sheet.sel;
                if (e.key === Qt.Key_Tab) { sheet.step(1); e.accepted = true; }
                else if (e.key === Qt.Key_Backtab) { sheet.step(-1); e.accepted = true; }
                else if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sheet.press(); e.accepted = true; }
                else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {
                    var d = e.key === Qt.Key_Right ? 1 : -1;
                    if (s === 6 || s === 7) sheet.nudge(d);
                    else if (s >= 0 && s <= 5) { if (sheet._usable(s + d) && Math.floor((s + d) / 2) === Math.floor(s / 2)) sheet.sel = s + d; }
                    else sheet.step(d);
                    e.accepted = true;
                } else if (e.key === Qt.Key_Down || e.key === Qt.Key_Up) {
                    var v = e.key === Qt.Key_Down ? 1 : -1;
                    if (s >= 0 && s <= 5 && sheet._usable(s + 2 * v) && s + 2 * v <= 5) sheet.sel = s + 2 * v;
                    else sheet.step(v);
                    e.accepted = true;
                }
            }
            Connections {
                target: pd
                function onOpenChanged() {
                    sheet.sel = -1;
                    if (pd.open) { sheet.forceActiveFocus(); briGet.running = true; }
                }
            }
            Component.onCompleted: { sheet.forceActiveFocus(); briGet.running = true; }

            // ── brightness: the one writer the side panel and the OSD use ─
            property real brightness: 0.7
            property bool hasBacklight: false
            property int _briWant: -1
            function setBrightness(v) {
                sheet.brightness = v;
                sheet._briWant = Math.max(1, Math.round(v * 100));
                if (!briSet.running) sheet._briSend();
            }
            function _briSend() {
                if (sheet._briWant < 0) return;
                briSet.command = ["nyxus-brightness", "set", String(sheet._briWant)];
                sheet._briWant = -1;
                briSet.running = true;
            }
            Process {
                id: briGet
                command: ["nyxus-brightness", "get"]
                stdout: StdioCollector {
                    onStreamFinished: {
                        var n = parseInt(String(text).trim(), 10);
                        if (!isNaN(n)) { sheet.hasBacklight = true; sheet.brightness = Math.max(0, Math.min(1, n / 100)); }
                    }
                }
            }
            Process { id: briSet; onExited: sheet._briSend() }

            // One clock, minute precision, and only while the sheet is down.
            SystemClock { id: clock; precision: SystemClock.Minutes; enabled: pd.open }

            // ── the glass: the widget chip's own stack (Widgets.qml) ─────
            // Pane + cut body + GlassEdge + MirrorEdge + cut outline. It
            // starts 24 px above the screen so the sheet has no top corners:
            // it hangs from the edge instead of floating under it.
            Pane {
                x: 0
                y: -Theme.s8
                width: parent.width
                height: parent.height + Theme.s8
                elevation: 2
                fill: Theme.panelMid
                radius: Theme.r3
                radiusTL: 0; radiusTR: 0

                CutRect {
                    anchors.fill: parent
                    radius: Theme.r3
                    gradTop:  Theme.swellGroundTop
                    gradMid:  Theme.swellGroundMid
                    gradFoot: Theme.swellGroundFoot
                }
                GlassEdge {
                    anchors.fill: parent
                    radiusTL: 0; radiusTR: 0
                    radiusBR: Theme.r3; radiusBL: Theme.r3
                    body: 0
                    wash: 0
                    edging: Theme.edgeG(0.85)
                }
                MirrorEdge {
                    radiusTL: 0; radiusTR: 0
                    radiusBR: Theme.r3; radiusBL: Theme.r3
                    depth: 10
                    strength: 0.58
                }
                CutRect {
                    anchors.fill: parent
                    radius: Theme.r3
                    color: "transparent"
                    borderWidth: Theme.lookOutlineW
                    borderColor: Theme.seamC(Theme.lookMagma ? 0.62 : 0.45)
                }
            }

            RowLayout {
                id: cols
                x: sheet.padX
                y: sheet.padTop
                width: sheet.width - sheet.padX * 2
                spacing: Theme.s9

                // ── quick switches ──────────────────────────────────────
                ColumnLayout {
                    Layout.preferredWidth: 336
                    Layout.maximumWidth: 336
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    Head { Layout.fillWidth: true; text: qsTr("QUICK"); tone: 0.1 }
                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Theme.s4
                        rowSpacing: Theme.s4
                        TogglePill {
                            id: pWifi
                            label: "Wi-Fi"; sub: Sys.wifiOn ? (Sys.wifiName || qsTr("Nearby")) : qsTr("Off")
                            icon: ""; active: Sys.wifiOn; tone: 0.0
                            onToggled: Bus.openFlyoutAt("network")
                        }
                        TogglePill {
                            id: pBt
                            label: "Bluetooth"; sub: Sys.btOn ? qsTr("Nearby") : qsTr("Off")
                            icon: ""; active: Sys.btOn; tone: 0.15
                            onToggled: Bus.openFlyoutAt("bluetooth")
                        }
                        TogglePill {
                            id: pAir
                            label: qsTr("Airplane"); sub: active ? qsTr("On") : qsTr("Off")
                            icon: ""; active: !Sys.wifiOn && !Sys.btOn; tone: 0.3
                            onToggled: {
                                var goingOn = !active;
Run.cmd(["nmcli", "radio", "all", goingOn ? "off" : "on"], function () {
                                    if (Sys.btAdapter) Sys.btAdapter.enabled = !goingOn;   // only after the radios really changed
                                }, function (why) {
                                    Sys.announce(qsTr("Airplane mode did not change"), qsTr("Couldn't switch the radios — %1").arg(why), "Nyxus", "notification", true);
                                });
                            }
                        }
                        TogglePill {
                            id: pDnd
                            label: qsTr("Do Not Disturb"); sub: Sys.dnd ? qsTr("On") : qsTr("Off")
                            icon: ""; active: Sys.dnd; tone: 0.6
                            onToggled: Sys.dnd = !Sys.dnd
                        }
                        TogglePill {
                            id: pNight
                            label: qsTr("Night Light")
                            sub: SettingsStore.boolValue("display_nightlight", false) ? qsTr("On") : qsTr("Off")
                            icon: ""
                            active: SettingsStore.boolValue("display_nightlight", false)
                            tone: 0.45
                            onToggled: {
                                SettingsStore.setValue("display_nightlight",
                                    !SettingsStore.boolValue("display_nightlight", false));
                                HyprApply.applyNight();
                            }
                        }
                        TogglePill {
                            id: pMic
                            label: qsTr("Mic")
                            sub: Sys.micMuted ? qsTr("Muted") : qsTr("On")
                            icon: ""
                            active: !Sys.micMuted
                            tone: 0.95
                            onToggled: Sys.toggleMic()
                        }
                    }
                    // the way to the full panel
                    Item {
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("More quick settings")
                        Accessible.focusable: true
                        Accessible.onPressAction: moreLink.activated()
                        Keys.onReturnPressed: function (e) { moreLink.activated(); e.accepted = true; }
                        Keys.onSpacePressed: function (e) { moreLink.activated(); e.accepted = true; }
                        FocusRing { anchors.fill: parent; radius: Theme.r1; active: parent.activeFocus }
                        id: moreLink
                        signal activated()
                        onActivated: Bus.openFlyoutAt("quick")
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        Rectangle {
                            x: -Theme.s4
                            width: moreRow.width + Theme.s4 * 2
                            height: parent.height
                            radius: Theme.r1
                            color: Theme.soften(Theme.text, moreTap.pressed ? 0.14 : (moreHov.hovered ? 0.07 : 0))
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                        Row {
                            id: moreRow
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.s4
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                text: qsTr("FULL PANEL")
                                // whole pixels, so the arrow after it is not drawn on a fraction
                                width: Math.ceil(implicitWidth)
                                color: moreHov.hovered ? Theme.text : Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tMicro
                                font.weight: Font.Medium
                                font.letterSpacing: Theme.trackMicro
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                            }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.verticalCenter: parent.verticalCenter
                                text: ""
                                color: moreHov.hovered ? Theme.copperGlow : Theme.textMuted     // copper accent (aud-J1): the arrow lights
                                font.family: Theme.fIcon
                                font.pixelSize: Theme.tMicro
                            }
                        }
                        HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { id: moreTap; onTapped: moreLink.activated() }
                    }
                }

                // ── sound, light, what is playing ───────────────────────
                ColumnLayout {
                    Layout.preferredWidth: 264
                    Layout.maximumWidth: 264
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    Head { Layout.fillWidth: true; text: qsTr("SOUND & LIGHT"); tone: 0.3 }
                    SliderRow {
                        id: sVol
                        Layout.fillWidth: true
                        icon: Sys.muted ? "" : ""
                        label: qsTr("Volume"); showReadout: true
                        value: Sys.volume
                        onMoved: v => Sys.setVolume(v)
                    }
                    SliderRow {
                        id: sBri
                        Layout.fillWidth: true
                        icon: ""; label: qsTr("Brightness"); showReadout: true
                        visible: sheet.hasBacklight
                        value: sheet.brightness
                        onMoved: v => sheet.setBrightness(v)
                    }
                    Item { Layout.preferredHeight: Theme.s2; Layout.fillWidth: true }
                    Head { Layout.fillWidth: true; text: qsTr("NOW PLAYING"); tone: 0.5 }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: Sys.playerHasTrack ? Sys.playerTitle : qsTr("Nothing playing")
                                elide: Text.ElideRight
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                font.weight: Font.Medium
                                color: Sys.playerHasTrack ? Theme.text : Theme.textMuted
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                visible: Sys.playerHasTrack && Sys.playerArtist !== ""
                                text: Sys.playerArtist
                                elide: Text.ElideRight
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                color: Theme.textMuted
                            }
                        }
                        GlyphButton {
                            id: bPrev
                            glyph: ""
                            enabled: Sys.playerCanGoPrevious === true
                            onActivated: Sys.playerPrevious()
                        }
                        GlyphButton {
                            id: bPlay
                            glyph: Sys.playerPlaying ? "" : ""
                            px: Theme.tBody + 2
                            strong: true
                            enabled: Sys.hasPlayer
                            onActivated: Sys.playerTogglePlaying()
                        }
                        GlyphButton {
                            id: bNext
                            glyph: ""
                            enabled: Sys.playerCanGoNext === true
                            onActivated: Sys.playerNext()
                        }
                    }
                }

                // ── today ───────────────────────────────────────────────
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: Theme.s5
                    Head { Layout.fillWidth: true; text: qsTr("TODAY"); tone: 0.7 }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s1
                        Text {
                            renderType: Theme.textCrisp
                            text: Qt.formatDateTime(clock.date, Prefs.timeFmt)
                            font.family: Theme.fTech
                            font.pixelSize: Theme.tDisplay
                            font.weight: Theme.wLabel
                            font.letterSpacing: Theme.trackTech
                            font.features: ({ "tnum": 1 })
                            color: Theme.text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: Qt.formatDateTime(clock.date, "dddd, d MMMM")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody
                            color: Theme.textMuted
                        }
                    }
                    Item { Layout.preferredHeight: Theme.s2; Layout.fillWidth: true }
                    Head {
                        Layout.fillWidth: true
                        readonly property int n: Sys.notifications && Sys.notifications.values
                                                 ? Sys.notifications.values.length : 0
                        text: n > 0 ? qsTr("NOTICES") + "  ·  " + n : qsTr("NOTICES")
                        tone: 0.9
                    }
                    Text {
                        renderType: Theme.textCrisp
                        visible: notices.count === 0
                        text: Sys.dnd ? qsTr("Do Not Disturb is on") : qsTr("Nothing waiting")
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        color: Theme.textMuted
                    }
                    Repeater {
                        id: notices
                        // the two newest, newest first
                        model: {
                            var v = Sys.notifications && Sys.notifications.values ? Sys.notifications.values : [];
                            var out = [];
                            for (var i = v.length - 1; i >= 0 && out.length < 2; i--)
                                out.push(v[i]);
                            return out;
                        }
                        delegate: Item {
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Open notifications")
                            Accessible.focusable: true
                            Accessible.onPressAction: Bus.openFlyoutAt("notifications")
                            Keys.onReturnPressed: function (e) { Bus.openFlyoutAt("notifications"); e.accepted = true; }
                            Keys.onSpacePressed: function (e) { Bus.openFlyoutAt("notifications"); e.accepted = true; }
                            FocusRing { anchors.fill: parent; radius: Theme.r1; active: parent.activeFocus }
                            id: note
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredHeight: 32
                            Rectangle {
                                x: -Theme.s4
                                width: parent.width + Theme.s4 * 2
                                height: parent.height
                                radius: Theme.r1
                                color: Theme.soften(Theme.text, noteTap.pressed ? 0.14 : (noteHov.hovered ? 0.07 : 0))
                                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width
                                spacing: 0
                                Text {
                                    renderType: Theme.textCrisp
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: String(note.modelData.appName || qsTr("Notice"))
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tLabel
                                    font.weight: Font.Medium
                                    color: Theme.text
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    width: parent.width
                                    elide: Text.ElideRight
                                    text: String(note.modelData.summary || note.modelData.body || "")
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    color: Theme.textMuted
                                }
                            }
                            HoverHandler { id: noteHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { id: noteTap; onTapped: Bus.openFlyoutAt("notifications") }
                        }
                    }
                }
            }

            // ── the focus ring: one, drawn over whichever control has it ──
            Rectangle {
                id: ring
                visible: sheet.sel >= 0 && sheet._usable(sheet.sel)
                readonly property Item target: sheet.sel >= 0 ? sheet.ctl[sheet.sel] : null
                readonly property point at: (ring.target && pd.t >= 0)
                                            ? ring.target.mapToItem(sheet, 0, 0) : Qt.point(0, 0)
                x: Math.round(ring.at.x) - 3
                y: Math.round(ring.at.y) - 3
                width: ring.target ? Math.round(ring.target.width) + 6 : 0
                height: ring.target ? Math.round(ring.target.height) + 6 : 0
                radius: Theme.r1 + 3
                color: "transparent"
                border.width: 2
                border.color: Theme.soften(Theme.copper, 0.9)     // copper accent (aud-J1): the keyboard ring, as SetButton's
            }

            // the grip the sheet hangs by
            Rectangle {
                x: Math.round((parent.width - pd.gripW) / 2)
                y: parent.height - Theme.s5
                width: pd.gripW
                height: 2
                radius: 1
                color: Theme.soften(Theme.lookSeam, 0.72)
            }
        }
    }
}
