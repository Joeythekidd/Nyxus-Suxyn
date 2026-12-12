// Nyxus Suxyn — the TITLE BARS of windows that have none (one surface per screen).   2026-12-04
//
// The thinking, the rules for which window gets a bar, and how a bar stays on its window are in WinDeco.qml.
// This file only draws: for every bar on this screen, a glass plate floating `WinDeco.gap` px above the
// window — icon, title, minimise / maximise / close — in the same parts the Nyxus app windows use (the cut
// floor, the swell, the glass edge, the etched buttons, the instrument icons), so a terminal's bar and the
// Files window's header are one family.
//
// The surface is the whole screen but only the visible parts of the plates take the pointer (`mask`), and it
// draws nothing else. Layer: Top — above windows, under the shell's menus, hidden by a full-screen window.
// Nothing here animates while idle: a plate moves when its window does, and that is all.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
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
        onObjectAdded: root._mask()
        onObjectRemoved: root._mask()
    }
    function _mask() {
        var l = [];
        for (var i = 0; i < maskParts.count; i++) {
            var o = maskParts.objectAt(i);
            if (o) l.push(o);
        }
        maskRoot.regions = l;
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
                    // glide with the compositor's own move animation, except while following the pointer
                    property bool placed: false
                    readonly property bool glide: slot.placed && !slot.dragged && !slot.tracked && WinDeco.moveAnimated && WinDeco.gliding

                    z: slot.live ? slot.b.rank : 0
                    x: slot.live ? slot.b.x - root.ox - work.x : 0
                    y: slot.live ? slot.b.y - root.oy - work.y : 0
                    width: slot.live ? slot.b.w : 0
                    height: WinDeco.barH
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

                        SeptCutRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            color: Theme.surface
                        }
                        // the glass: the app windows' own pane shader (rim and sweep answer to focus)
                        ShaderEffect {
                            id: pane
                            anchors.fill: parent
                            fragmentShader: Qt.resolvedUrl("shaders/pane.frag.qsb")
                            blending: true
                            property real focusLevel: slot.active ? 1 : 0
                            Behavior on focusLevel { NumberAnimation { duration: Theme.durQuick } }
                            property vector4d geom: Qt.vector4d(width, height, 0, 0)
                            property vector4d radii: Qt.vector4d(Theme.r2, Theme.r2, Theme.r2, Theme.r2)
                            property vector4d body: Qt.vector4d(Theme.panelMid.r, Theme.panelMid.g,
                                                                Theme.panelMid.b, Theme.panelMid.a)
                            property vector4d look: Qt.vector4d(Theme.e2Rim, 0.42, 0.55, pane.focusLevel)
                            property vector4d state: Qt.vector4d(Math.max(0.02, Theme.rimDisp0
                                + Theme.rimDispGain * Math.max(0, Math.min(1, pane.focusLevel))),
                                Theme.lookMagma ? 0.90 : 0, 0, 0)
                            // 12-11 (the owner: "my terminal seems to look teal ... and that bar that moves up there"):
                            // the window frame's rim sweep ran teal -> copper. Under the black-from-the-glass look the
                            // only light is white: the sweep is a white ramp fading to Onyx. Look off = unchanged.
                            property vector4d sweep0: Theme.mxBleed ? Qt.vector4d(0.78, 0.76, 0.78, 1) : Theme.lookStop(0)
                            property vector4d sweep1: Theme.mxBleed ? Qt.vector4d(0.46, 0.45, 0.46, 1) : Theme.lookStop(1)
                            property vector4d sweep2: Theme.mxBleed ? Qt.vector4d(0.22, 0.21, 0.22, 1) : Theme.lookStop(2)
                            property vector4d sweep3: Theme.mxBleed ? Qt.vector4d(0.09, 0.08, 0.09, 1) : Theme.lookStop(3)
                            property vector4d sweep4: Theme.mxBleed ? Qt.vector4d(0.02, 0.016, 0.027, 1) : Theme.lookStop(4)
                        }
                        SeptCutRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            gradTop: Theme.swellGroundTop
                            gradMid: Theme.swellGroundMid
                            gradFoot: Theme.swellGroundFoot
                        }
                        SeptGlassEdge {
                            anchors.fill: parent
                            radiusTL: Theme.r2; radiusTR: Theme.r2
                            radiusBR: Theme.r2; radiusBL: Theme.r2
                            body: 0
                            wash: 0
                            glaze: 1.0
                            edging: 1.0
                            bleed: 1.0
                        }
                        SeptCutRect {
                            anchors.fill: parent
                            radius: Theme.r2
                            borderWidth: 1
                            borderColor: Theme.swSoft(Theme.seamInk, slot.active ? Theme.aBorder : Theme.aHover)
                        }
                        // the window you are in: two short copper ends on the plate's foot
                        Repeater {
                            model: 2
                            delegate: Rectangle {
                                required property int index
                                width: 18; height: 1
                                x: index === 0 ? Theme.r2 + 2 : plate.width - Theme.r2 - 2 - width
                                y: plate.height - 1
                                color: Theme.swSoft(Theme.swWeave, Theme.aFocus)
                                opacity: slot.active ? 1 : 0
                                Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
                            }
                        }

                        // ── drag / double-click / menu: the whole plate under the buttons ──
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

                            // the app's own icon (by look: LookIcons); a program with none gets the house window glyph
                            Item {
                                id: appIcon
                                x: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18; height: 18
                                readonly property string src: slot.live ? LookIcons.path(slot.b.icon) : ""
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
                                NyxIcon {
                                    anchors.centerIn: parent
                                    visible: appIcon.src === "" || appIcon.broken
                                    name: "win"; size: 16
                                    color: FaceKit.instMuted
                                }
                            }
                            Text {
                                id: ttl
                                anchors.left: appIcon.right
                                anchors.leftMargin: Theme.s4
                                anchors.right: buttons.left
                                anchors.rightMargin: Theme.s5
                                anchors.verticalCenter: parent.verticalCenter
                                textFormat: Text.PlainText
                                text: slot.live ? (slot.b.title.length ? slot.b.title : slot.b.app) : ""
                                color: FaceKit.text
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

                            // ── always on top: a copper pip before the buttons ──
                            Rectangle {
                                visible: slot.live && slot.b.pinned
                                anchors.right: buttons.left
                                anchors.rightMargin: Theme.s3
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6; height: 6; radius: 3
                                color: Theme.swWeave
                            }

                            // ── minimise / maximise / close: the app windows' etched buttons, one size down ──
                            Row {
                                id: buttons
                                anchors.right: parent.right
                                anchors.rightMargin: 5
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Theme.s2
                                visible: plate.width >= 150

                                Item {
                                    id: minBtn
                                    width: 28; height: 26
                                    SetEtch { mx: Theme.mx
                                        anchors.fill: parent
                                        cut: Theme.instChamferSm
                                        edge: minArea.containsMouse ? FaceKit.instLine : FaceKit.instLineSoft
                                        fill: minArea.pressed ? FaceKit.instWashHot : minArea.containsMouse ? FaceKit.instWash : "transparent"
                                    }
                                    NyxIcon {
                                        anchors.centerIn: parent
                                        name: "minus"; size: 16
                                        color: minArea.containsMouse ? FaceKit.text : FaceKit.instMuted
                                    }
                                    MouseArea {
                                        id: minArea
                                        anchors.fill: parent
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
                                    SetEtch { mx: Theme.mx
                                        anchors.fill: parent
                                        cut: Theme.instChamferSm
                                        edge: maxArea.containsMouse ? FaceKit.instLine : FaceKit.instLineSoft
                                        fill: maxArea.pressed ? FaceKit.instWashHot : maxArea.containsMouse ? FaceKit.instWash : "transparent"
                                    }
                                    // square = maximise; two offset squares = restore (the app windows' own glyph)
                                    Item {
                                        anchors.centerIn: parent
                                        width: 12; height: 12
                                        readonly property color ink: maxArea.containsMouse ? FaceKit.text : FaceKit.instMuted
                                        Rectangle {
                                            visible: !maxBtn.maxed
                                            anchors.fill: parent
                                            color: "transparent"
                                            border.width: 1; border.color: parent.ink
                                        }
                                        Rectangle {
                                            visible: maxBtn.maxed
                                            x: 3; y: 0; width: 9; height: 9
                                            color: "transparent"
                                            border.width: 1; border.color: parent.ink
                                        }
                                        Rectangle {
                                            visible: maxBtn.maxed
                                            x: 0; y: 3; width: 9; height: 9
                                            color: Theme.surface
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
                                    SetEtch { mx: Theme.mx
                                        anchors.fill: parent
                                        cut: Theme.instChamferSm
                                        edge: closeArea.containsMouse ? Theme.swSoft(Theme.swDanger, 0.56) : FaceKit.instLineSoft
                                        fill: closeArea.pressed ? Theme.swSoft(Theme.swDanger, 0.30) : closeArea.containsMouse ? Theme.swSoft(Theme.swDanger, 0.18) : "transparent"
                                    }
                                    NyxIcon {
                                        anchors.centerIn: parent
                                        name: "x"; size: 16
                                        color: closeArea.containsMouse ? FaceKit.text : FaceKit.instMuted
                                    }
                                    MouseArea {
                                        id: closeArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: WinDeco.close(slot.modelData)
                                    }
                                    KitTip { mx: Theme.mx; hovered: closeArea.containsMouse && !closeArea.pressed; text: qsTr("Close"); kbd: "Alt+F4"; alignEnd: true; side: slot.live && slot.b.y - root.oy < 60 ? "below" : "above" }
                                }
                            }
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
                            readonly property real cx: c ? c.x - slot.b.x : 0
                            readonly property real cy: c ? c.y - slot.b.y : 0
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
