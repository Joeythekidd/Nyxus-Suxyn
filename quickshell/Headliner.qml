// Nyxus Suxyn — STARLIGHT HEADLINER. The owner's commission, 2026-08-17.
//
// His brief, in his own priority order (1 beats 2 beats 3 beats 4): tiny, very
// bright, very sparse points on true black, with NO halo and NO diffraction
// spikes — "a fibre tip is a hard point of light, not a photographed star."
// The picture itself is `shaders/headliner.frag`, and its header carries the
// four properties and how each one is satisfied by construction. This file is
// only the surface, the gates and the clock.
//
// ── WHY IT IS THE BACKGROUND AND NOT A LAYER OVER ONE ────────────────────────
// Property 3 is "truly black in the gaps, not near-black", and a TRANSPARENT
// black is a promise about somebody else's pixels. `Starlight.qml` is
// premultiplied-additive over the wallpaper on purpose — it lights a picture.
// This one IS the picture, so it is opaque, and the void in the gaps is this
// shader's own 0/0/0 rather than whatever the wallpaper happens to have there.
//
// It sits on the BOTTOM layer, which is where both existing skies sit and is
// the mechanism `Prefs.qml` already writes down: "a sky is a Bottom-layer
// surface, the wallpaper is Background, one layer further down, so a live sky
// always wins the pixel regardless of what wallpaper.conf names." That is the
// property that makes this work with NOTHING stopped — no daemon killed, no
// config rewritten, no race with `awww`. The still wallpaper carries on
// existing underneath, unwatched and unharmed, and flipping `sky_mode` back
// reveals it again in the same frame.
//
// ── AND NOTHING PAINTS OVER IT — ESTABLISHED, NOT ASSUMED ────────────────────
// `WIP-783` is the standing lesson: `nyxus_desktop.py` is a full-screen
// `bottom`-layer surface and it was silently painted over by `gtk.css`'s
// window glass, costing 96% of the wallpaper. So the stack was READ off the
// owner's running compositor rather than reasoned about — `hyprctl layers` on
// his session, recorded in the brief. Bottom holds, in stacking order: the
// three widget chips (small, and they are meant to be over the ground), then
// `nyxus-desktop` full-screen — which since commit 042f80da no longer wears
// the app-window glass and is transparent. This surface is declared BEFORE
// `Widgets{}` in shell.qml so qs creates it first and it lands beneath both.
// Above Bottom there is only the bar, the side panel and the overlays, all of
// which are supposed to be over the desktop.
//
// ── THE GATES ARE THE SHELL'S, EXTENDED, NOT REPLACED ────────────────────────
// `windowExposed` is `Starlight.qml`'s two-stage gate verbatim, off
// `backingWindowVisible` and not `visible` (they are different things on a
// Quickshell PanelWindow, and only the backer's is read-only and true), plus
// the 250 ms settle past the Wayland configure round-trip. `batterySaver` and
// `_saving` are `Swirl.qml`'s, with the same meaning and the same opt-out
// property name, and `running` is the same conjunction shape. The quality
// ladder is `Theme.swirlTiers` — READ, not copied, and not re-declared: this
// surface has no tier table of its own to drift from `accent.json`'s.
//
// ── WHAT MOVED OUT, 2026-08-17 (the lock + screensaver commission) ───────────
// The owner asked for this same sky behind the login screen and behind a real
// screensaver. `Headliner` is a PanelWindow and Qt will not parent a window
// into the lock surface's item tree, so the DRAWING half of this file — the
// ShaderEffect, its uniforms, the tier ladder and the twinkle clock — now lives
// in `HeadlinerSky.qml`, and all three surfaces instantiate that one Item.
//
// Nothing about the desktop's sky changed. This window keeps its layer, its
// namespace, its mask, its true-black ground and its two-stage exposure gate,
// and hands that gate to the Item as `active`. `batterySaver` and `qualityTier`
// are forwarded so the property names an operator would reach for are still on
// the type they have always been on. `shaders/headliner.frag` was not opened.
//
// T-0177: the pragma binds the inline components to this file, so the planet's three names from its host
// (`skyItem`, `root`) are known where they are written.
pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import QtQuick

PanelWindow {
    id: root

    anchors { left: true; right: true; top: true; bottom: true }
    exclusionMode: ExclusionMode.Ignore
    // TRK-3605 · THE SKY LIVES ON `Background`, NOT `Bottom`.
    //
    // The owner, 2026-09-01: "my background image goes over the widgets some
    // how". It does, and it is a stacking order rather than anything about the
    // material. `Widgets.qml` puts its chips on `WlrLayer.Bottom`, this surface
    // was on `WlrLayer.Bottom` too, and wlr-layer-shell stacks surfaces WITHIN
    // one layer by the order they map — so a full-screen opaque sky that maps
    // after the chips simply covers them. `Widgets.qml:483-492` had already
    // MEASURED this exact effect (card range 178.57 -> 128.96 with a sky on the
    // same level) and filed it as TRK-3605, concluding it "is NOT fixable in
    // this file" because `Bottom` is the highest rung the widgets can hold
    // without covering the owner's windows. That is true, and it points at the
    // other end of the problem: the fix is not to RAISE the widgets, it is to
    // LOWER the sky.
    //
    // `Background` is the layer below `Bottom`, which is where a wallpaper
    // belongs — `LiveWall.qml` has always used it, for this reason. Moving here
    // makes the sky-vs-widget order a LAYER fact instead of a map-order race,
    // so it cannot come back depending on which surface happened to map first.
    //
    // The sky surfaces keep their order relative to EACH OTHER: they are
    // mutually exclusive by gate anyway (`shell.qml:157/176/189` — Headliner
    // maps only when `skyWantsHeadliner`, Starlight only when it is neither
    // headliner nor plain wallpaper), and the two Starlight windows still stack
    // in instantiation order inside `Background` exactly as they did inside
    // `Bottom`. Nothing about what the sky LOOKS like changes; only what it is
    // allowed to cover.
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "nyxus-headliner"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    // THE VOID. Opaque, and it is exactly #000000 rather than the ground token
    // `_tokens.edges.ground` (#020506) — which is a deliberate, reported
    // departure and not an oversight. #020506 measures luminance 4 on the
    // 0-255 ruler; the owner's acceptance target for this surface is that the
    // gaps measure 0. This is the one place in the build where near-black is
    // not black enough, because it is the only surface whose subject IS the
    // contrast between a point and nothing. Owner ruling requested in the
    // brief; until he rules, the four properties win, because he ranked them.
    //
    // The KEYWORD and not the hex, and that is gate 13pu's rule rather than a
    // preference: "black / white / transparent are allowed anywhere: a
    // MultiEffect mask and a gradient terminator are structure, not colour",
    // while any `"#rrggbb"` outside Theme.qml is drift by definition. `black`
    // is the same pixel and it is not a colour choice — which is exactly the
    // claim being made here. `LiveWall.qml` writes it the same way for the
    // same reason.
    color: "black"

    // Stars on every head including HDMI (Floor hub is glass over this sky).

    // 12-11 (the owner: "right click on my screen doesn't appear anymore"): with the sky on `headliner`
    // and no living wallpaper, LiveWall is not created, so NOTHING took a click on bare desktop
    // (the icon layer takes input only over its icons). This surface is the lowest one on the
    // Background layer, under every window, bar, menu and icon, so taking input here can only ever
    // receive the clicks nothing else wanted (the WIP-7 trap was a stale mask on a HIGHER surface).
    // It does exactly what LiveWall does on bare wallpaper: right-click -> the desktop menu at the
    // pointer, left-click -> the icon layer drops its selection. No visual change.
    mask: null
    Process {
        id: deskMenu
        property real px: 0
        property real py: 0
        command: ["qs", "ipc", "call", "menu", "desktop",
                  String(Math.round(px)), String(Math.round(py))]
    }
    Process {
        id: deskClear
        command: ["sh", "-c",
                  "s=\"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/nyxus-desktop.sock\"; "
                  + "[ -S \"$s\" ] && printf 'CLEAR\\n' | socat -T1 - UNIX-CONNECT:\"$s\" >/dev/null 2>&1; true"]
    }
    Process { id: deskDrop }
    TapHandler {
        acceptedButtons: Qt.RightButton
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: (point) => {
            deskMenu.px = point.position.x;
            deskMenu.py = point.position.y;
            deskMenu.running = false;
            deskMenu.running = true;
        }
    }
    TapHandler {
        acceptedButtons: Qt.LeftButton
        onTapped: { deskClear.running = false; deskClear.running = true; }
    }
    // Bare-desktop file drops (parity with LiveWall.qml): forwards local paths to nyxus-desktop --drop.
    DropArea {
        id: deskDropArea
        anchors.fill: parent
        visible: root.visible
        enabled: root.visible && root.backingWindowVisible
        function _decodeFileUrl(url) {
            const m = /^file:\/\/(?:localhost)?(\/.*)$/.exec(String(url));
            if (!m) return "";
            const raw = m[1];
            try {
                return decodeURIComponent(raw);
            } catch (_e) {
                return raw.replace(/(?:%[0-9A-Fa-f]{2})+/g, (seq) => {
                    try { return decodeURIComponent(seq); } catch (_e2) { return seq; }
                });
            }
        }
        onEntered: (drag) => {
            if (!drag.hasUrls) drag.accepted = false;
        }
        onDropped: (drop) => {
            if (!root.visible || !root.backingWindowVisible || !drop.hasUrls) return;
            const files = [];
            for (let i = 0; i < drop.urls.length; i++) {
                const path = deskDropArea._decodeFileUrl(drop.urls[i]);
                if (path !== "") files.push(path);
            }
            if (!files.length) return;
            const mv = drop.proposedAction === Qt.MoveAction;
            drop.acceptProposedAction();
            deskDrop.command = ["nyxus-desktop", "--drop", mv ? "move" : "copy"].concat(files);
            deskDrop.running = false;
            deskDrop.running = true;
        }
    }

    // ── the two-stage window gate (WIP-245/249), Starlight.qml's exactly ─────
    property bool windowExposed: false
    onBackingWindowVisibleChanged: {
        if (backingWindowVisible) Bus.skyGroundStamp += 1;             // multimon-skin-1213: SkyForeground restacks above
        if (backingWindowVisible) expose.restart();
        else { expose.stop(); windowExposed = false; }
    }
    Component.onCompleted: {
        Bus.skyWindows += 1;                                           // login-sky-handoff-1213: the curtain waits for this window's first full frame
        if (root.backingWindowVisible) expose.restart();
    }
    Component.onDestruction: {
        if (root._paintedDone) Bus.skyPainted = Math.max(0, Bus.skyPainted - 1);
        Bus.skyWindows = Math.max(0, Bus.skyWindows - 1);
    }
    Timer {
        id: expose
        interval: 250
        onTriggered: root.windowExposed = true
    }

    readonly property var hlMonitor: Hyprland.monitorFor(root.screen)
    readonly property var topIpc: {
        const t = Hyprland.activeToplevel;
        return (t && t.lastIpcObject) ? t.lastIpcObject : null;
    }
    function _coversViewport(o) {
        if (!o || !root.hlMonitor)
            return false;
        if (o.monitor !== root.hlMonitor.id)
            return false;
        if (o.fullscreen !== 0)
            return true;
        const at = o.at;
        const size = o.size;
        if (!at || !size || at.length < 2 || size.length < 2)
            return false;
        const pad = 6;
        return at[0] <= pad && at[1] <= pad
            && size[0] >= root.screen.width - pad * 2
            && size[1] >= root.screen.height - pad * 2;
    }
    readonly property bool coveredByViewport: {
        const o = root.topIpc;
        return root._coversViewport(o);
    }
    // T-0116: the focused window alone never says "covered" on a tiled desk (each window is only part of the screen), so
    // the sky went on twinkling in the gaps all day. PowerState asks whether ALL the windows in view cover it together.
    readonly property bool coveredByWindows: PowerState.screenCovered(root.screen)
    Timer {
        id: headlinerRefresh
        interval: 40
        repeat: false
        onTriggered: Hyprland.refreshToplevels()
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n === "fullscreen" || n === "openwindow" || n === "closewindow"
                || n === "activewindow" || n === "activewindowv2"
                || n === "workspace" || n === "workspacev2" || n === "monitorfocus")
                headlinerRefresh.restart();
        }
    }

    // ── ON BATTERY (Swirl.qml's rule, extended not replaced) ─────────────────
    // Swirl's `_saving` exists because half a core, continuously, is a real
    // bite out of an unplugged afternoon. The same argument applies here and
    // the same property name is kept so one habit covers both surfaces — but
    // the CONSEQUENCE is different, and deliberately gentler: the swirl stops
    // drifting, this one stops TWINKLING. The field is still there, every
    // point still at its own brightness, because the still is the picture and
    // the twinkle is what makes it alive. A wallpaper that goes black on
    // battery is a bug report; a wallpaper that stops breathing is a battery
    // saving. Costs nothing to prove: with `running` false the Timer stops,
    // `uTime` freezes, and the ShaderEffect renders the frozen frame the
    // scene graph is already compositing — which is exactly what the swirl's
    // `floor` tier does, "a still frame, not a paused animation mid-motion"
    // (COMPLETION_SPEC 3.6, NYXUS_GLASS 1.9).
    //
    // FORWARDED, not re-implemented: the behaviour lives in `HeadlinerSky.qml`
    // and this is the name an operator reaches for on the type they know.
    property bool batterySaver: true
    property string qualityTier: "auto"

    // Kept as the window's own read-outs so anything that watched them still
    // can, and so nothing has two definitions.
    readonly property bool _saving: skyItem._saving
    readonly property bool running: skyItem.stepping

    // login-sky-handoff-1213: THE GALAXY IS PAINTED once the window is exposed (stars running), every picture the setting names (the four
    // layers, the glass picture, the backdrop) has loaded (or failed: a missing file must never hold the login curtain), and two frames
    // have been handed to the compositor after that (the first draws the pictures' textures, the second the layers over them). Then, once,
    // this window tells Bus.skyPainted. LoginCurtain lifts on that; nothing else reads it.
    property bool _paintedDone: false
    property int _picsSettled: 0
    property int _framesSince: 0
    readonly property int _picsWanted: (root.skyLayers !== "" ? 4 : 0) + (root.skyGlassImage !== "" ? 1 : 0) + (root.backdrop !== "" ? 1 : 0)
    readonly property bool _paintReady: root.windowExposed && root._picsSettled >= root._picsWanted
    function _pic(st) { if (st === Image.Ready || st === Image.Error) root._picsSettled += 1; }
    function _reportPainted(how) {
        if (root._paintedDone) return;
        root._paintedDone = true;
        Bus.skyPainted += 1;
        console.info("[Headliner] galaxy painted at " + Date.now() + " (" + how + ")");
    }
    Connections {
        target: (root._paintReady && !root._paintedDone) ? skyItem.Window.window : null
        function onFrameSwapped() {
            root._framesSince += 1;
            if (root._framesSince >= 2) root._reportPainted("frames");
        }
    }
    // P0-LoginB (2026-12-18) · THE TWO FRAMES ARE ASKED FOR, NOT WAITED FOR. A window only draws a frame when something
    // in it changes. On mains the twinkle changes every step, so the two frames came by themselves. On battery
    // (`_saving`), under Reduce motion, or on a still tier nothing moves once the pictures are in, so no frame was
    // drawn until something unrelated touched the window: Bus.skyPainted came 12 to 18 s late, and the login curtain
    // and every app that waits for the sky (Bus.loginSkyWait) hung on it. So from the moment the picture is ready
    // this asks the window for a frame each tick until the two have been counted, then stops for good. And a bound,
    // because a report that never comes must not hold a login: `_paintCapMs` after ready it is reported regardless
    // (the pictures are loaded by then, so what is on screen is the finished sky or one frame short of it).
    readonly property int _paintNudgeMs: 16
    readonly property int _paintCapMs: 300
    Timer {
        interval: root._paintNudgeMs; repeat: true; triggeredOnStart: true
        running: root._paintReady && !root._paintedDone
        onTriggered: { var w = skyItem.Window.window; if (w) w.update(); }
    }
    Timer {
        interval: root._paintCapMs
        running: root._paintReady && !root._paintedDone
        onTriggered: root._reportPainted("cap")
    }

    HeadlinerSky {
        id: skyItem
        anchors.fill: parent
        z: 2
        // 12-11: over the glass ground the black between the stars is keyed clear (shaders/starkey.frag)
        layer.enabled: root.skyGlass
        layer.effect: ShaderEffect {
            fragmentShader: Qt.resolvedUrl("shaders/starkey.frag.qsb")
        }
        // The window half of the gate, which an Item cannot compute for itself.
        active: root.windowExposed && !root.coveredByViewport && !root.coveredByWindows
        restWhenAway: true
        batterySaver: root.batterySaver
        qualityTier: root.qualityTier
        // The commissioned look, unchanged: 0.45 twinkle depth, full density,
        // full master. These are the three numbers `uLook` has always carried.
        // ── TRK-3491 · owner 2026-08-30: "intensify the stars even more" ──
        // ⚠ THESE ARE THE LIVE VALUES, and the defaults in HeadlinerSky.qml
        // are not. That file declares 0.45 / 1.0 / 1.0 too, so raising them
        // there looks like it should work and changes nothing — this
        // instance overrides them. One source of truth, and it is here.
        //
        // The shader clamps density to 0..2, so 1.0 sat at half the available
        // range. 1.65 with TRK-3490's five strata roughly doubles the
        // population again, and because it scales every lattice's occupancy
        // together the near/far size ladder survives instead of being
        // flattened into one stratum.
        twinkleDepth: 0.45
        density: 1.65
        // A modest lift only. The field is meant to be mostly dark — pushing
        // master hard turns a scatter of fibres into a grey haze.
        master: 1.18
        // T-0126: shooting stars. `starlight_shooting` is the switch the
        // photographic sky already had for its own; off there is off here.
        shootingStars: Prefs.starlightShooting
    }

    // 12-11 (the owner: "using my same stars ... layered glass so we get that plum ... galaxy"):
    // an optional backdrop ABOVE the live stars. The picture is RGBA: its black is fully clear, so
    // the stars keep twinkling through the dark sky and glow faintly through nebula and glass.
    // One static texture, no per-frame cost of its own. Setting `sky_backdrop` = a file path;
    // empty = the plain star field exactly as before (the one-step undo).
    readonly property string backdrop: SettingsStore.stringValue("sky_backdrop", "")

    // 12-11 (the owner: "the glass cards ... that exact layers of glass, do that, then put my stars on top"):
    // the GROUND is real glass: a full-screen base of the exact widget stack (WidgetGlass: Pane material,
    // swell ground, GlassEdge, MirrorEdge, seam) with layered glass cards stacked on it at three depths,
    // and the live stars drawn ABOVE it all (keyed clear between the points). Cached once as a texture.
    // `sky_glass` false = the plain star field exactly as before (the undo).
    // T-0195 (the owner, 12-24: "Yes, plain black"): a new install opens to the plain black star field. With nothing
    // stored, `sky_glass` is OFF. Where it is turned on, `sky_glass_lift` is 1.8 and `sky_glass_plum` is 2.2, the two
    // numbers settled on 12-18. It is drawn, not a picture, so it is sharp at any size. A stored value always wins.
    readonly property string skyGlassImage: SettingsStore.stringValue("sky_glass_image", "")
    readonly property bool skyGlass: SettingsStore.boolValue("sky_glass", false)
    Item {
        id: skyGlassGround
        anchors.fill: parent
        z: 1
        visible: root.skyGlass
        layer.enabled: root.skyGlass
        layer.smooth: true
        // T-0099 (PRP-0158 / PRP-0191): the ground is kept at 16 bits a channel until the lift has run. In an 8-bit
        // layer the smallest light above black is 1/255, and the lift below (1.8) turns that one step into red 7 /
        // blue 9: the glow could not fade into the black, it stopped at a cliff with no level 1 to 8. With half
        // floats the lift has the fine steps to work on. Still one texture, drawn once and cached (the ground is
        // still). The black area is the area it was: plumkey.frag keeps everything under half a level of this layer
        // exactly black (its `toe`), and the plum scale and the lift are the numbers they were.
        layer.format: ShaderEffectSource.RGBA16F
        // exact widget plum by brightness: no teal at full-screen size (shaders/plumkey.frag)
        layer.effect: ShaderEffect {
            fragmentShader: Qt.resolvedUrl("shaders/plumkey.frag.qsb")
            // the owner 11:55 PM "it needs to show itself more": live, 1 = as measured; higher = more plum across the glass
            property real lift: SettingsStore.numberValue("sky_glass_lift", 1.8)
        }
        // the owner 12-11 11:45 PM: "one image that's just the layered glass of mine, then put the stars on top
        // of that, so it's one complete image". ONE full-screen picture of layered plum glass (near-black glass,
        // the plum built up by the layers, exact widget plum, no grey), generator beside it (gen.py).
        // the owner 11:50 PM: "just do my layered glass, just the layers that create my glass look, then put my stars
        // on top". THE live widget card glass (WidgetColumn.qml `component Glass`), layer for layer, as ONE
        // full-screen piece (edges just past the screen): floor > Sept Pane > swell ground > GlassEdge > MirrorEdge.
        Item {
            visible: root.skyGlassImage === ""
            x: -16; y: -16; width: parent.width + 32; height: parent.height + 32
            // one-glass-builder-1212: the widget card's own stack, now from the one shared slab (same values)
            StartSlab {
                anchors.fill: parent
                cornerRadius: Theme.r2; level: 1; seam: false
                floorOn: true; floorAlpha: 0.98; ground: Theme.elevated
                bloomAtRest: true
                edgeBleed: SettingsStore.numberValue("sky_glass_plum", 2.2)
            }
        }
        Image {
            visible: root.skyGlassImage !== ""
            anchors.fill: parent
            source: root.skyGlassImage !== "" ? ("file://" + root.skyGlassImage) : ""
            onStatusChanged: root._pic(status)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            smooth: true
            sourceSize.width: root.width
            sourceSize.height: root.height
        }
    }

    // 12-11 (the owner: "a real galaxy ... the same plum, exact colour", built in layers): four
    // stacked layers over the live stars, back to front: 1 haze, 2 clouds, 3 detail (arms, dust,
    // sparkle), 4 core light. Every layer is ramped from the widget plum measured off the live
    // cards (#080408 / #140b13 / #1a111a, hue 300) up to white light; black is clear, so the
    // stars keep twinkling through. Generator: ~/.local/share/nyxus/walls/sky-plum-gen.py.
    // Cached once as one texture (layer.enabled), so no per-frame cost of its own.
    // `sky_layers` = the folder; empty = the plain star field exactly as before (the undo).
    readonly property string skyLayers: SettingsStore.stringValue("sky_layers", "")
    Item {
        id: skyLayerStack
        anchors.fill: parent
        z: 1
        visible: root.skyLayers !== ""
        layer.enabled: visible
        layer.smooth: true
        Repeater {
            model: root.skyLayers !== "" ? ["1-haze", "2-clouds", "3-detail", "4-core"] : []
            Image {
                required property string modelData
                anchors.fill: parent
                source: "file://" + root.skyLayers + "/" + modelData + ".png"
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
                smooth: true
                onStatusChanged: root._pic(status)
                // perf-memory-1212: no sourceSize. Setting it stretches a small layer to the whole screen in RAM,
                // and an empty layer is an 8x5 file: three of them cost 9 MB each for nothing. The GPU stretches
                // them instead. Author a full layer at the screen's own size (the haze is 1920x1200).
            }
        }
    }
    Image {
        anchors.fill: parent
        visible: root.backdrop !== "" && status === Image.Ready
        source: root.backdrop !== "" ? ("file://" + root.backdrop) : ""
        onStatusChanged: root._pic(status)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        smooth: true
        sourceSize.width: root.width
        sourceSize.height: root.height
    }

    // T-0177 (the owner 12-23: "a glass planets made by these exact layers ... my black swirls inside"): the GLASS
    // PLANET, over the stars and whatever ground or backdrop is set. Setting `sky_planet`: false unless set, and
    // while it is false nothing is loaded, so the sky is drawn exactly as before (the one-step undo). The planet
    // rests on the sky's own word: `skyItem.active` is "this window is exposed and no window covers it".
    readonly property bool skyPlanet: SettingsStore.boolValue("sky_planet", false)
    Loader {
        anchors.fill: parent
        z: 4
        active: root.skyPlanet
        sourceComponent: PlanetSky {
            active: skyItem.active
            batterySaver: root.batterySaver
            qualityTier: root.qualityTier
        }
    }
}
