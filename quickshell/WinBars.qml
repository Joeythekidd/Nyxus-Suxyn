// Nyxus Suxyn — the TITLE BARS of windows that have none (one surface per screen).   2026-12-04
//
// The thinking, the rules for which window gets a bar, and how a bar stays on its window are in WinDeco.qml.
// This file only draws, and since 12-18 (the owner: no filled-in bar above a window) it draws almost nothing:
// for every bar on this screen, the app's icon and title, CENTRED, floating `WinDeco.gap` px above the window
// with no plate, box or line behind them. Minimise / maximise / close are bare glyphs at the right end that
// fade in only while the pointer is on the strip. The strip itself (WinDeco's `plate` rectangle, the full
// width of the window) is still what you grab: drag to move, double-click to maximise, right-click for the
// window menu, anywhere along it.
//
// The surface is the whole screen but only the visible parts of the strips take the pointer (`mask`), and it
// draws nothing else. Layer: Top — above windows, under the shell's menus, hidden by a full-screen window.
// Nothing here animates while idle: a strip moves when its window does, the controls fade when the pointer
// comes or goes, and that is all.
//
// 12-18 (P1-T9): THE LIVE MARK. Under the title a strip may carry a white hairline (this window's program is
// playing sound right now) and a white dot (this window asked for attention). This file works out both, below;
// WinBarGlyph.qml draws them. A strip with neither is as bare as before, and a window has no way to report
// "background work", so there is no progress line: nothing is shown that is not known.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import QtQuick

PanelWindow {
    id: root

    readonly property string monName: root.screen ? root.screen.name : ""
    readonly property var mon: {
        for (var i = 0; i < WinCtl.mons.length; i++)
            if (WinCtl.mons[i].name === root.monName) return WinCtl.mons[i];
        return null;
    }
    readonly property int ox: root.mon ? root.mon.x : 0
    readonly property int oy: root.mon ? root.mon.y : 0

    // the bars of this screen, by address (the delegates below are keyed by address so a move never rebuilds them)
    readonly property var barBy: {
        var m = {}, all = WinDeco.bars;
        for (var i = 0; i < all.length; i++)
            if (all[i].mon === root.monName) { m[all[i].address] = all[i]; m[all[i].address].rank = i; }
        return m;
    }
    // One row per bar, added and removed one at a time: a window opening or closing never rebuilds the others.
    ListModel { id: keys }
    onBarByChanged: {
        var have = {}, i;
        for (i = keys.count - 1; i >= 0; i--) {
            var a = keys.get(i).addr;
            if (root.barBy[a]) have[a] = true;
            else keys.remove(i);
        }
        for (var k in root.barBy) if (!have[k]) keys.append({ addr: k });
    }
    readonly property var rects: WinDeco.inputRects.filter(function (r) { return r.mon === root.monName; })

    // Always mapped while title bars are on (an unmapped-then-mapped layer would jump above shell panels that
    // are open); it holds no buffer worth the name until a plate is drawn, and takes no input outside plates.
    visible: WinDeco.on && WinCtl.haveHypr
    color: "transparent"
    exclusiveZone: 0
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "nyxus-winbars"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { left: true; right: true; top: true; bottom: true }

    // ── the pointer only where a plate is really visible ─────────────────
    mask: Region { id: maskRoot }
    Instantiator {
        id: maskParts
        model: root.rects.length
        delegate: Region {
            required property int index
            readonly property var r: index < root.rects.length ? root.rects[index] : null
            x: r ? r.x - root.ox : 0
            y: r ? r.y - root.oy : 0
            width: r ? r.w : 0
            height: r ? r.h : 0
        }
        onObjectAdded: root._syncMask(null)
        onObjectRemoved: function (_index, object) { root._syncMask(object); }
    }
    onRectsChanged: root._syncMask(null)
    onOxChanged: root._syncMask(null)
    onOyChanged: root._syncMask(null)
    onVisibleChanged: if (root.visible) root._syncMask(null)
    function _syncMask(skip) {
        root._mask(skip);
        Qt.callLater(root._mask);
    }
    function _mask(skip) {
        let l = [];
        for (let i = 0; i < maskParts.count; i++) {
            const o = maskParts.objectAt(i);
            if (o && o !== skip) l.push(o);
        }
        maskRoot.regions = l;
        maskRoot.changed();
    }

    // A glyph that reads over anything. With no plate under it a white glyph over a light window was lost, so under
    // the icon lies the same icon four times in the void's ink, one pixel out each way: an outline of its own
    // shape. It is not a box, and with `halo` off (a control that is not showing) none of it exists.
    component BareGlyph: Item {
        id: bareGlyph
        property string name: "x"
        property color ink: FaceKit.instMuted
        property bool halo: true
        width: 16; height: 16
        Repeater {
            model: bareGlyph.halo ? 4 : 0
            delegate: NyxIcon {
                required property int index
                x: index === 0 ? -1 : index === 1 ? 1 : 0
                y: index === 2 ? -1 : index === 3 ? 1 : 0
                name: bareGlyph.name; size: 16
                color: Theme.keepVoid_
            }
        }
        NyxIcon { name: bareGlyph.name; size: 16; color: bareGlyph.ink }
    }

    // ── P1-T9 · the live mark: who is playing, who is asking ─────────────────────────────────────────────
    // SOUND. The programs PipeWire is carrying to an output right now: an app's playback stream whose link is
    // Active. A paused player keeps its stream, but its link goes to Paused, so a paused window loses its
    // hairline (measured on the owner's machine 12-18 with a silent mpv: state 4 = Active while it played,
    // 3 = Paused within two seconds of pausing). A stream names its program by process id when it comes through
    // the Pulse door (VLC, Chromium) and by name only when it is a native client (mpv gives no process id), so
    // a window is matched by process id first, then by its class against the stream's own names.
    // What this cannot know: a player run inside a terminal (the sound is the player's, the window the
    // terminal's), and which of two windows of one program is the one playing (both are marked).
    // (the two lists are held as plain values because the linter cannot see inside Quickshell's object models;
    // the bindings below follow them all the same)
    readonly property var pwNodes: Pipewire.nodes
    readonly property var pwGroups: Pipewire.linkGroups
    readonly property var outStreams: {
        var out = [], all = (root.visible && root.pwNodes) ? root.pwNodes.values : [];
        for (var i = 0; i < all.length; i++)
            if (all[i] && all[i].isStream && Number(all[i].type) === Number(PwNodeType.AudioOutStream)) out.push(all[i]);
        return out;
    }
    readonly property var outLinks: {
        var out = [], all = (root.outStreams.length && root.pwGroups) ? root.pwGroups.values : [];
        for (var i = 0; i < all.length; i++)
            if (all[i] && all[i].source && root.outStreams.indexOf(all[i].source) >= 0) out.push(all[i]);
        return out;
    }
    // a stream's properties and a link's state are only filled in once they are bound (PrivacyWatch.qml:29)
    PwObjectTracker { objects: root.outStreams }
    PwObjectTracker { objects: root.outLinks }
    readonly property var playing: {
        var out = [];
        for (var i = 0; i < root.outLinks.length; i++) {
            var g = root.outLinks[i];
            if (Number(g.state) !== Number(PwLinkState.Active)) continue;
            out.push(root.streamId(g.source.name, g.source.properties));
        }
        return out;
    }
    // { pid, names }: how a stream names its program (lower case; "chromium (deleted)" is still chromium)
    function streamId(name, props) {
        var p = props || ({}), names = [];
        var raw = [p["application.name"], p["application.process.binary"], name];
        for (var i = 0; i < raw.length; i++) {
            var v = String(raw[i] || "").toLowerCase().replace(/ \(deleted\)$/, "").trim();
            if (v !== "" && names.indexOf(v) < 0) names.push(v);
        }
        return { pid: parseInt(p["application.process.id"]) || 0, names: names };
    }
    // is this window one of `playing`? (pid, cls, initCls: the window's; all three may be empty)
    function sounds(playing, pid, cls, initCls) {
        cls = String(cls || "").toLowerCase(); initCls = String(initCls || "").toLowerCase();
        for (var i = 0; i < playing.length; i++) {
            if (pid > 0 && playing[i].pid === pid) return true;
            if (cls !== "" && playing[i].names.indexOf(cls) >= 0) return true;
            if (initCls !== "" && playing[i].names.indexOf(initCls) >= 0) return true;
        }
        return false;
    }
    function soundOf(b) {
        if (!b || root.playing.length === 0) return false;
        var w = WinCtl.byAddr[b.address] || null;
        return root.sounds(root.playing, w ? (w.pid | 0) : 0, b.cls, w ? w.initCls : "");
    }

    // ATTENTION. The compositor says when a window asks to be looked at ("urgent"). It stops asking when it is
    // focused or closed. A window that is already the focused one is not marked: it is being looked at.
    property var asking: ({})       // address -> true
    function _ask(a, on) {
        var m = {};
        for (var k in root.asking) m[k] = true;
        if (on) m[a] = true;
        else delete m[a];
        root.asking = m;
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            var n = String(ev.name || "");
            if (n !== "urgent" && n !== "activewindowv2" && n !== "closewindow") return;
            var a = WinCtl.addr(String(ev.data || "").trim());
            if (a.length <= 2) return;
            if (n === "urgent") { if (a !== WinCtl.activeAddr) root._ask(a, true); }
            else if (root.asking[a] === true) root._ask(a, false);
        }
    }

    // which plate the pointer is on (the hover of its buttons is read from the areas themselves)
    property double lastClickAt: 0
    property string lastClickAddr: ""

    Item {
        id: scene
        anchors.fill: parent

        // The dragged window's new place goes to the compositor right after the frame that shows the plate
        // there has been handed over, so the two land together (WinDeco.flush sends only when it changed).
        Connections {
            target: scene.Window.window
            ignoreUnknownSignals: true
            function onFrameSwapped() {
                WinDeco.frames++;       // every frame this surface draws (idle must add none: `winbar status`)
                if (WinDeco.dragging) { WinDeco.swaps++; WinDeco.flush(); }
            }
        }

        // nothing is ever drawn over the taskbar's strip or outside the screen's work area
        Item {
            id: work
            x: root.mon ? root.mon.wx - root.ox : 0
            y: root.mon ? root.mon.wy - root.oy : 0
            width: root.mon ? root.mon.ww : parent.width
            height: root.mon ? root.mon.wh : parent.height
            clip: true

            Repeater {
                model: keys
                delegate: Item {
                    id: slot
                    required property string addr
                    readonly property string modelData: slot.addr
                    // the MouseArea that holds a press goes with the slot: its own release would never come
                    Component.onDestruction: if (WinDeco.drag && WinDeco.drag.addr === slot.addr) WinDeco.cancelDrag()
                    readonly property var b: root.barBy[slot.modelData] || null
                    readonly property bool live: slot.b !== null
                    readonly property bool dragged: WinDeco.drag !== null && WinDeco.drag.addr === slot.modelData && WinDeco.drag.moved
                    readonly property bool tracked: WinCtl.live !== null && WinCtl.live.addr === slot.modelData
                    readonly property bool active: slot.live && slot.b.active
                    // P1-T9: the live mark. Nothing is asked of a window while nothing at all is playing.
                    readonly property bool sounding: slot.live && root.playing.length > 0 && root.soundOf(slot.b)
                    readonly property bool asking: slot.live && root.asking[slot.modelData] === true
                    // Is the pointer on this strip (or is it being dragged)? The controls show only then. A handler on
                    // the slot hears the pointer over everything in it; the areas are asked too, so a control that
                    // has the pointer keeps itself shown whatever order the two are told in.
                    HoverHandler { id: slotHover }
                    readonly property bool hot: slotHover.hovered || grab.containsMouse || grab.pressed
                                                || minArea.containsMouse || maxArea.containsMouse || closeArea.containsMouse
                                                || slot.touched
                    // A finger has no hover: a tap on the strip (`grab`, below) shows the controls for a few seconds, so
                    // that a second tap can reach them. Touch only; a mouse never sets this. One shot, then still again.
                    property bool touched: false
                    Timer { id: touchHold; interval: 4000; onTriggered: slot.touched = false }
                    // glide with the compositor's own move animation, except while following the pointer
                    property bool placed: false
                    readonly property bool glide: slot.placed && !slot.dragged && !slot.tracked && WinDeco.moveAnimated && WinDeco.gliding

                    readonly property var hitRect: slot.live ? WinDeco.plateInputRect(slot.b) : null
                    z: slot.live ? slot.b.rank : 0
                    x: slot.hitRect ? slot.hitRect.x - root.ox - work.x : 0
                    y: slot.hitRect ? slot.hitRect.y - root.oy - work.y : 0
                    width: slot.hitRect ? slot.hitRect.w : 0
                    height: slot.hitRect ? slot.hitRect.h : WinDeco.barH
                    visible: slot.live

                    Behavior on x { enabled: slot.glide; NumberAnimation { duration: WinDeco.moveMs; easing.type: Easing.BezierSpline; easing.bezierCurve: WinDeco.moveCurve } }
                    Behavior on y { enabled: slot.glide; NumberAnimation { duration: WinDeco.moveMs; easing.type: Easing.BezierSpline; easing.bezierCurve: WinDeco.moveCurve } }
                    Behavior on width { enabled: slot.glide; NumberAnimation { duration: WinDeco.moveMs; easing.type: Easing.BezierSpline; easing.bezierCurve: WinDeco.moveCurve } }
                    Component.onCompleted: placeArm.start()
                    Timer { id: placeArm; interval: 60; onTriggered: slot.placed = true }

                    // ── the plate ─────────────────────────────────────────
                    Item {
                        id: plate
                        anchors.fill: parent
                        // arrives a beat after its window has opened (the compositor pops the window in)
                        opacity: 0
                        Component.onCompleted: arrive.start()
                        SequentialAnimation {
                            id: arrive
                            PauseAnimation { duration: 140 }
                            NumberAnimation { target: plate; property: "opacity"; to: 1; duration: Theme.durBase; easing.type: Easing.OutCubic }
                        }

                        // 12-18 (the owner): NOTHING is drawn behind the title. No floor, no glass, no swell, no edge, no
                        // border, no foot marks: the strip is bare, and what is under it shows through.

                        // ── drag / double-click / menu: the whole strip under the title and the controls ──
                        MouseArea {
                            id: grab
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                            hoverEnabled: true
                            preventStealing: true
                            cursorShape: (pressed && slot.dragged) ? Qt.ClosedHandCursor : Qt.ArrowCursor
                            function at(mouse) {
                                var p = grab.mapToItem(null, mouse.x, mouse.y);
                                return { x: Math.round(p.x) + root.ox, y: Math.round(p.y) + root.oy };
                            }
                            onPressed: function (mouse) {
                                var g = grab.at(mouse);
                                if (mouse.button === Qt.LeftButton) WinDeco.press(slot.modelData, g.x, g.y);
                                else WinDeco.raise(slot.modelData);
                            }
                            onPositionChanged: function (mouse) {
                                if (!(mouse.buttons & Qt.LeftButton)) return;
                                var g = grab.at(mouse);
                                WinDeco.motion(g.x, g.y);
                            }
                            onReleased: function (mouse) {
                                var g = grab.at(mouse);
                                if (mouse.button === Qt.RightButton) { WinDeco.openMenu(slot.modelData, g.x, g.y, root.monName); return; }
                                if (mouse.button === Qt.MiddleButton) { WinDeco.lower(slot.modelData); return; }
                                var moved = WinDeco.release(g.x, g.y);
                                if (moved) { root.lastClickAt = 0; return; }
                                if (mouse.source !== Qt.MouseEventNotSynthesized) { slot.touched = true; touchHold.restart(); }     // a finger: see `touched`
                                // two clicks within 400 ms on the same plate: maximise / restore
                                var now = Date.now();
                                if (root.lastClickAddr === slot.modelData && now - root.lastClickAt < 400) {
                                    root.lastClickAt = 0;
                                    WinDeco.toggleMax(slot.modelData);
                                } else {
                                    root.lastClickAt = now;
                                    root.lastClickAddr = slot.modelData;
                                }
                            }
                            onCanceled: WinDeco.cancelDrag()
                        }

                        // ── icon + title ──────────────────────────────────────
                        Item {
                            id: face
                            anchors.fill: parent
                            opacity: slot.active ? 1 : Theme.aInactive
                            Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

                            // The mark: icon + title (+ the always-on-top pip), as one group in the CENTRE of the strip.
                            // The title may grow until the group would reach the controls' room, kept clear on BOTH
                            // sides so the group stays centred and the controls never fade in over it.
                            readonly property real room: Math.max(0, face.width - 2 * (face.ctlRoom + Theme.s5))
                            readonly property real ctlRoom: buttons.visible ? buttons.width + 5 : 0
                            Row {
                                id: mark
                                anchors.centerIn: parent
                                spacing: Theme.s4

                                // the app's own icon (by look: LookIcons); a program with none gets the house window glyph
                                Item {
                                    id: appIcon
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 18; height: 18
                                    // T-0171: a window whose icon name finds no picture is looked up once more by its app id, the tray's
                                    // way (one app of that id, or none), before it falls to the window glyph
                                    readonly property string first: slot.live ? LookIcons.path(slot.b.icon) : ""
                                    readonly property string byId: slot.live && appIcon.first === "" ? LookIcons.appIconOf(DesktopEntries.applications.values, slot.b.cls, "") : ""
                                    readonly property string src: appIcon.first !== "" ? appIcon.first : appIcon.byId !== "" ? LookIcons.path(appIcon.byId) : ""
                                    property bool broken: false
                                    Image {
                                        anchors.fill: parent
                                        visible: appIcon.src !== "" && !appIcon.broken
                                        source: appIcon.src
                                        layer.enabled: Theme.whiteIcons && slot.live && String(slot.b.icon).indexOf("nyxus-") !== 0; layer.effect: IconWhiten {}
                                        sourceSize: Qt.size(36, 36)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        onStatusChanged: if (status === Image.Error) appIcon.broken = true
                                    }
                                    BareGlyph {
                                        anchors.centerIn: parent
                                        visible: appIcon.src === "" || appIcon.broken
                                        halo: visible
                                        name: "win"
                                        ink: FaceKit.instMuted
                                    }
                                }
                                Text {
                                    id: ttl
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.min(implicitWidth, Math.max(0, face.room - appIcon.width - mark.spacing
                                                                            - (pin.visible ? pin.width + mark.spacing : 0)))
                                    textFormat: Text.PlainText
                                    text: slot.live ? (slot.b.title.length ? slot.b.title : slot.b.app) : ""
                                    color: FaceKit.text
                                    // With no plate under it the title has to read over anything: a one-pixel outline
                                    // in the void's ink, the text's own shape and nothing wider. It is not a box, and
                                    // over the dark desktop it cannot be seen at all.
                                    style: Text.Outline
                                    styleColor: Theme.keepVoid_
                                    // Inter at the body size: Inter Display is for titles of 20 px and up (Theme.fUiTitle)
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    font.weight: Font.DemiBold
                                    font.hintingPreference: Theme.textHint
                                    renderType: Theme.textRender
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    wrapMode: Text.NoWrap
                                }
                                // ── always on top: a copper pip after the title ──
                                Rectangle {
                                    id: pin
                                    visible: slot.live && slot.b.pinned
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 6; height: 6; radius: 3
                                    color: Theme.swWeave
                                }
                            }

                            // ── minimise / maximise / close: bare glyphs, there only while the pointer is on the strip ──
                            // No box, no edge, no wash: the glyph is the control, and it lights when pointed at. While
                            // they are faded out they take no click either (`shown`), so a tap on a bare strip can
                            // never land on a close it could not see.
                            Row {
                                id: buttons
                                anchors.right: parent.right
                                anchors.rightMargin: 5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s2
                                visible: plate.width >= 150 && !(slot.live && slot.b.tucked)
                                readonly property bool shown: slot.hot
                                opacity: buttons.shown ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }

                                Item {
                                    id: minBtn
                                    width: 28; height: 26
                                    BareGlyph {
                                        anchors.centerIn: parent
                                        halo: buttons.shown
                                        name: "minus"
                                        ink: minArea.containsMouse ? FaceKit.text : FaceKit.instMuted
                                    }
                                    MouseArea {
                                        id: minArea
                                        anchors.fill: parent
                                        enabled: buttons.shown
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: WinDeco.minimise(slot.modelData)
                                    }
                                    KitTip { mx: Theme.mx; hovered: minArea.containsMouse && !minArea.pressed; text: qsTr("Minimise"); kbd: "Super+M"; alignEnd: true; side: slot.live && slot.b.y - root.oy < 60 ? "below" : "above" }
                                }
                                Item {
                                    id: maxBtn
                                    width: 28; height: 26
                                    readonly property bool maxed: slot.live && slot.b.zone === "max"
                                    // square = maximise; two offset squares = restore (the app windows' own glyph)
                                    Item {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        readonly property color ink: maxArea.containsMouse ? FaceKit.text : FaceKit.instMuted
                                        // the same outline as BareGlyph, for a glyph made of frames: a dark frame one pixel wider each way
                                        Rectangle {
                                            visible: buttons.shown
                                            x: maxBtn.maxed ? -1 : -1; y: maxBtn.maxed ? 2 : -1
                                            width: maxBtn.maxed ? 11 : 14; height: maxBtn.maxed ? 11 : 14
                                            color: "transparent"
                                            border.width: 3; border.color: Theme.keepVoid_
                                        }
                                        Rectangle {
                                            visible: buttons.shown && maxBtn.maxed
                                            x: 2; y: -1; width: 11; height: 11
                                            color: "transparent"
                                            border.width: 3; border.color: Theme.keepVoid_
                                        }
                                        Rectangle {
                                            visible: !maxBtn.maxed
                                            anchors.fill: parent
                                            color: "transparent"
                                            border.width: 1; border.color: parent.ink
                                        }
                                        // the square behind: only the two sides that show (nothing is filled to hide the rest)
                                        Rectangle { visible: maxBtn.maxed; x: 3; y: 0; width: 9; height: 1; color: parent.ink }
                                        Rectangle { visible: maxBtn.maxed; x: 11; y: 0; width: 1; height: 9; color: parent.ink }
                                        Rectangle { visible: maxBtn.maxed; x: 3; y: 0; width: 1; height: 3; color: parent.ink }
                                        Rectangle { visible: maxBtn.maxed; x: 9; y: 8; width: 3; height: 1; color: parent.ink }
                                        Rectangle {
                                            visible: maxBtn.maxed
                                            x: 0; y: 3; width: 9; height: 9
                                            color: "transparent"
                                            border.width: 1; border.color: parent.ink
                                        }
                                    }
                                    Timer {
                                        id: layoutsHover
                                        interval: 450
                                        onTriggered: {
                                            if (!maxArea.containsMouse || !slot.live) return;
                                            var p = maxBtn.mapToItem(null, maxBtn.width, maxBtn.height);
                                            WinCtl.layoutsWanted(slot.modelData, p.x + root.ox, p.y + root.oy + 4);
                                        }
                                    }
                                    MouseArea {
                                        id: maxArea
                                        anchors.fill: parent
                                        enabled: buttons.shown
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onContainsMouseChanged: {
                                            if (containsMouse) { if (WinCtl.snapLayoutsOn) layoutsHover.restart(); }
                                            else { layoutsHover.stop(); WinCtl.layoutsLeft(); }
                                        }
                                        onClicked: { layoutsHover.stop(); WinCtl.layoutsClose(); WinDeco.toggleMax(slot.modelData); }
                                    }
                                    KitTip { mx: Theme.mx; hovered: maxArea.containsMouse && !maxArea.pressed; text: maxBtn.maxed ? qsTr("Restore") : qsTr("Maximise"); kbd: maxBtn.maxed ? "Super+Down" : "Super+Up"; alignEnd: true; side: slot.live && slot.b.y - root.oy < 60 ? "below" : "above" }
                                }
                                Item {
                                    id: closeBtn
                                    width: 28; height: 26
                                    BareGlyph {
                                        anchors.centerIn: parent
                                        halo: buttons.shown
                                        name: "x"
                                        ink: closeArea.containsMouse ? Theme.swDanger : FaceKit.instMuted     // the one control that says so
                                    }
                                    MouseArea {
                                        id: closeArea
                                        anchors.fill: parent
                                        enabled: buttons.shown
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: WinDeco.close(slot.modelData)
                                    }
                                    KitTip { mx: Theme.mx; hovered: closeArea.containsMouse && !closeArea.pressed; text: qsTr("Close"); kbd: "Alt+F4"; alignEnd: true; side: slot.live && slot.b.y - root.oy < 60 ? "below" : "above" }
                                }
                            }
                        }

                        // ── P1-T9: the live mark, under the title group. Nothing at rest (WinBarGlyph.qml). ──
                        // Beside `face`, not in it: a window that asks is by its nature not the focused one, and
                        // its dot must not be dimmed with its title.
                        WinBarGlyph {
                            id: liveMark
                            addr: slot.modelData
                            x: Math.round((plate.width - width) / 2)
                            y: Math.round(mark.y + mark.height) + 1
                            span: mark.width
                            dpr: Theme.dprFor(root.screen)
                            sound: slot.sounding
                            wants: slot.asking
                            dim: !slot.active
                        }
                    }

                    // ── what lies over this plate: cut it away (see shaders/winbar_cut.frag) ──
                    // Siblings of the plate, never inside anything with an opacity: an opaque node under a
                    // faded parent is blended, and a blended "nothing" cuts nothing.
                    Repeater {
                        model: slot.live ? slot.b.cuts.length : 0
                        delegate: ShaderEffect {
                            id: cutFx
                            required property int index
                            readonly property var c: (slot.live && index < slot.b.cuts.length) ? slot.b.cuts[index] : null
                            // the part of the covering rectangle that is on this plate (plus a hair, for the seam)
                            readonly property real cx: (c && slot.hitRect) ? c.x - slot.hitRect.x : 0
                            readonly property real cy: (c && slot.hitRect) ? c.y - slot.hitRect.y : 0
                            x: Math.max(-1, cutFx.cx)
                            y: Math.max(-1, cutFx.cy)
                            width: c ? Math.max(0, Math.min(slot.width + 1, cutFx.cx + c.w) - x) : 0
                            height: c ? Math.max(0, Math.min(slot.height + 1, cutFx.cy + c.h) - y) : 0
                            visible: width > 0 && height > 0
                            blending: false
                            fragmentShader: Qt.resolvedUrl("shaders/winbar_cut.frag.qsb")
                            property vector4d size: Qt.vector4d(width, height, 0, 0)
                            property vector4d rect: Qt.vector4d(cutFx.cx - x, cutFx.cy - y, c ? c.w : 0, c ? c.h : 0)
                            property vector4d look: Qt.vector4d(c ? c.r : 0, 0, 0, 0)
                        }
                    }
                }
            }
        }
    }
}
