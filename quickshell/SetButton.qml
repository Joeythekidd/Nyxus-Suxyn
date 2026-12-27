// Nyxus Suxyn — a settings BUTTON. The control for things that HAPPEN rather
// than things that are.
//
// "Clear the print queue", "Forget this network", "Reload the shell", "Roll
// back". Three properties carry the weight, and they exist because an action
// button in a control center has three jobs a toggle does not:
//
//   `danger`    the action destroys something or interrupts the session.
//               Owner 2026-08-19 palette roles: MAGMA, not ice and not
//               Theme.dangerMi (errors). magma[5] `#ff7847` is the armed
//               fill; magma[0] `#f7a83b` is the armed label. REQUIRES A
//               SECOND CLICK, in place, with the label changed to say
//               what will happen. Not a modal dialogue: a dialogue is a
//               thing you dismiss reflexively, and the second click on
//               the button you already aimed at is both harder to do by
//               accident and faster to do on purpose.
//
//   `busy`      the action is running. The button says so and stops accepting
//               clicks. A `Process` that takes two seconds with no feedback is
//               indistinguishable from a button that does nothing, and the
//               second click starts it twice.
//
//   `done`      the action finished. Says so for a moment and returns to rest.
//               Set it from the process's `onExited`; it clears itself.
// ── REDESIGN BUILD PHASE 2026-11-28 · the face ──────────────────────────────
// The button now belongs to the approved control family (the value pill and the segmented chips
// of .preview-home/shell/StChoice.qml / StSegment.qml): a 32 px rounded pill, a quiet fill, a
// hairline border. PRIMARY takes the accent the chosen segment takes. DANGER is the same pill in
// the danger colour, and still asks twice. It replaces the etched, chamfered plate with its glow
// stack, white top highlight and pressed shadow.
// The contract and the press / confirm / busy / done logic are untouched (`text`, `icon`, `glyph`,
// `primary`, `danger`, `ghost`, `small`, `busy`, `clicked()`), so nothing that uses it changed:
// the Settings pages, and the first-party apps and sheets that share it.
import QtQuick
import "SetIcons.js" as SetIcons

Item {
    id: btn

    property string text: ""
    property string glyph: ""
    property bool danger: false
    // ── TRK-3645 · THE PAGE NEEDS A PRIMARY ─────────────────────────────
    // Owner ruling 2026-09-01. A Settings page had no way to say which
    // control is the one you came for: "Save changes" (which COMMITS the
    // page) and "Reload shell" (disabled) drew identically at rest, both a
    // transparent face with a glacier seam.
    //
    // `primary` carries `Theme.tokenAccentGround` — the SAME rung SetIceFace
    // already uses for `grounded`, not a new colour invented for buttons.
    //
    // AT MOST ONE PER CARD. Two primaries is not twice the emphasis, it is
    // none: if two controls want it, the page is wrong, not the button.
    // `danger` wins where both are set — a destructive action's warning
    // outranks a page's suggestion, and `_armed` overrides everything.
    // ROUND 2 (2026-11-28, owner rule "action buttons one style, only the dangerous action
    // accented"; decided for the owner and logged): `primary` no longer paints anything. It is kept
    // so the pages that set it do not break, and the face it used to get is the face every button has.
    property bool primary: false
    // Midnight Ink .btn.second: a matte tile with a hairline, no ice fill (Reset / Discard / Reset to defaults)
    property bool second: false
    // 2026-11-25 instrument family: quiet variant (hairline, no ground) and
    // the compact size. Both default off, so every existing call is unchanged.
    // ROUND 2: `ghost` and `small` no longer change the button either (same face, edge, height,
    // padding, glyph and type as every other button); kept so their callers do not break.
    property bool ghost: false
    property bool small: false
    property bool busy: false
    property string busyText: "Working…"
    property string doneText: "Done"
    // What the button says when it is asking you to confirm. Say what will
    // happen — "Clear 4 jobs" — never "Are you sure?".
    property string confirmText: "Click again to confirm"

    // `enabled` is INHERITED from Item and used as-is. It was briefly declared
    // here as a new property, which qmllint calls out as shadowing: a second
    // `enabled` would leave the Item's real one true, so the handlers would go
    // on accepting clicks while the button drew itself greyed. That is the
    // ContextMenu class of defect — the property that looks set and is not —
    // and it is why the shadow warning is worth listening to rather than
    // silencing with a `final`.

    // ── MAGMA AT REST · owner ruling 2026-08-24 ──────────────────────────
    // "Destructive actions carry magma at rest, not just once armed. That's
    // your third color family, and it's justified functionally, not just
    // aesthetically." Before this, `danger: true` painted exactly like a safe
    // button until the FIRST of the two taps had already been made — the
    // colour only told you the truth AFTER you had acted on it. Now a
    // destructive button is magma from the moment you can see it.
    //
    // ARMING IS STILL A VISIBLE STEP UP, and it has to be: if resting danger
    // and armed danger collapse into one appearance, the two-tap safety
    // mechanism stops being legible. The ladder is ordered on FOUR axes at
    // once, not one — fill 0.11 → 0.34, edge 0.60 → 0.95 alpha, plus the
    // 1.04 scale snap, the DemiBold weight and the label changing to say what
    // will happen. None of the arming logic moved; only paint was added below
    // it.
    //
    // ONE FAMILY PER CONTROL (`ContextMenu.qml`, 2026-08-19: "ice rest/hover;
    // magma = danger. One family per row — a danger row is magma, not
    // ice+gold"). So on a danger button the WHOLE ladder swaps family: the
    // glacier StateEdge and the glacier swirl are gated off and magma draws
    // rest / hover / focus itself. Focus stays distinguishable from hover the
    // way `ContextMenu`'s own hot rows do it — by SHAPE and rung (a 2 px
    // magma[0] ring against a 1 px magma[5] hairline), not by a second hue,
    // because a second hue here would be the ice+magma mix the ruling names.
    //
    // WHICH RUNGS, AND MEASURED. `_ladder` in `theme/accent.json`: index 4 is
    // the DULLEST rung, "demoted to 1px hairlines only"; 0 and 5 "are where
    // the interface takes its accents". magma[1]–[4] are GROUND and are never
    // the mark here — that is the `#891955` failure `AGENTS.md` records, the
    // dullest rung painting the most-clicked control. Ruler: WCAG 2.x
    // relative luminance, (Lhi+0.05)/(Llo+0.05); mark floor 3:1; bed is the
    // real composite — elevated card body `#071318`, `void_`@0.50 face, then
    // the ember tint, computed not assumed:
    //
    //   state        tint   edge                  mark      mark ratio
    //   rest         0.11   magma[5]@0.60  3.22:1 magma[5]  6.68:1
    //   hover/press  0.20   magma[5]@0.80  4.92:1 magma[0]  8.73:1
    //   focus-vis    0.14   magma[0]@0.78  6.12:1 magma[0]  8.44:1  (2 px)
    //   armed        0.34   magma[5]@0.95  6.57:1 magma[0]  5.33:1
    //   disabled     as rest, at face opacity 0.40, and inert
    //
    // Kept so SetPage* callers (`tone: page.tone`) do not break. TRK-3023:
    // a safe button at rest is no longer a bald void plate — glacier[4] seam,
    // 5 px sheen, 3 px glacier[0] lip. TRK-3060 retints the sheen peak
    // (glacier[6] × tealGlow 0.30); lip stays glacier[0]. Magma numbers
    // do not move.
    property real tone: 0.35
    // TRK-3060 — 5 px sheen only: glacier peak toward swirl teal glow.
    // Mix at the call site. Both args are already `property color`.
    readonly property color markDanger: Theme.paintLayers.magma[5]
    readonly property color markDangerCap: Theme.paintLayers.magma[0]

    signal clicked()

    property bool _armed: false
    property bool _done: false

    // A destructive button that has not been armed yet. This is the state the
    // ruling is about: it is what the user sees BEFORE the first tap.
    readonly property bool _dangerRest: btn.danger && !btn._armed

    // TRK-3645 — primary paints only when nothing louder is happening.
    // `danger` and `_armed` both outrank it, so a destructive button never
    // acquires an inviting glacier ground by a caller setting both flags.
    readonly property bool _primaryRest: btn.primary && !btn.danger && !btn._armed

    // ── SELECTED (round 2, 2026-11-28) ── a toggle button that is ON. The app toolbars build
    // toggles as `component Ghost: SetButton { property bool on; ghost: !on }` (AppGhost and the
    // local Ghost / GhostPill / ToolBtn of Calendar, Clock, Calculator, Files, Notes, Reader, Viewer,
    // Weather): "on" used to show only as filled-vs-ghost, and one style made both the same face, so
    // Month / Week / Day, Fit / 1:1, Bookmark, Full screen ... lost their on state. ON is now the
    // chosen-segment paint of SetChoice (the accent at aRim, its edge at aFocus): a STATE like armed
    // or focus, not a variant. `checked` is the same thing for callers that want to say it directly;
    // `on` is read from the subtype that declares it (plain buttons have none, so it stays false).
    property bool checked: false
    readonly property bool _on: btn.checked || btn._callerOn()
    // (looked up by name on purpose: `on` is the subtype's property, not SetButton's)
    function _callerOn() { var k = "on"; return btn[k] === true; }

    // v2: padding 16 (12 small), glyph 16 (12 small) + gap 8 (4 small); width
    // rounded UP to the 4 px grid so the neighbours stay on whole device px.
    property string icon: ""          // NyxIcon name (preferred over `glyph`)
    // TOOLTIP (B-F16): an icon-only button names itself on hover (plus its shortcut in `keys`). `tip` wins;
    // otherwise the glyph's own name from the table below, so every bare icon in the apps explains itself.
    property string tip: ""
    property string keys: ""
    property bool tipEnd: false          // the button sits at the right edge of a clipped area: right-align its tip with it
    readonly property string _tipText: btn.tip !== "" ? btn.tip
        : (btn.text === "" && btn.icon !== "" ? (btn._iconNames[btn.icon] || "") : "")
    readonly property var _iconNames: ({
        "x": qsTr("Close"), "plus": qsTr("Add"), "minus": qsTr("Remove"), "refresh": qsTr("Refresh"),
        "trash": qsTr("Delete"), "dl": qsTr("Save"), "save": qsTr("Save"), "list": qsTr("List"),
        "more": qsTr("More"), "search": qsTr("Search"), "prev": qsTr("Previous"), "next": qsTr("Next"),
        "up": qsTr("Up one level"), "home": qsTr("Home"), "star": qsTr("Bookmark"), "copy": qsTr("Copy"),
        "pen": qsTr("Edit"), "eye": qsTr("Preview"), "play": qsTr("Play"), "undo": qsTr("Undo"),
        "share": qsTr("Share"), "printer": qsTr("Print"), "folder": qsTr("Open folder"),
        "filter": qsTr("Filter"), "swap": qsTr("Swap"), "check": qsTr("Done"), "gear": qsTr("Settings"),
        "info": qsTr("Details"), "zoom": qsTr("Zoom"), "history": qsTr("History")
    })
    // COMPACT (round 2, 2026-11-28): a `small` button in an APP keeps the 24 px compact size its
    // toolbar or keypad was laid out for (rendered at the apps' own window sizes: at 32 px the
    // Calculator's memory and scientific rows ran out of its 400 px window). Same face, edge, radius
    // and ink as every button; only the size is compact. Inside SETTINGS (an ancestor is a SetRow or a
    // SetPage) every button is the one 32 px size, `small` or not.
    property bool _inSettings: false
    function _findContext() {
        var p = btn.parent, rowKey = "isSetRow", pageKey = "setPageGlyph";
        while (p) {
            if (p[rowKey] === true || p[pageKey] !== undefined) { btn._inSettings = true; return; }
            p = p.parent;
        }
        btn._inSettings = false;
    }
    Component.onCompleted: btn._findContext()
    onParentChanged: btn._findContext()
    readonly property bool _compact: btn.small && !btn._inSettings
    // the compact glyph is the 12 px it was before round 2 (no Theme token for it yet)
    readonly property int _glyphPx: btn._compact ? 12 : Theme.iconMenu
    readonly property real _padX: btn._compact ? Theme.s5 : Theme.s6
    readonly property real _gap: btn._compact ? Theme.s2 : Theme.s4
    readonly property bool _hasGlyph: (btn.icon !== "" || btn.glyph !== "") && !btn.busy
    implicitWidth: Theme.up4(label.implicitWidth + (btn._hasGlyph ? btn._glyphPx + btn._gap : 0)
                             + (btn.busy ? 12 + btn._gap : 0) + 2 * btn._padX)
    implicitHeight: btn._compact ? Theme.instBtnHSm : Theme.instBtnH

    readonly property string _label: btn.busy ? btn.busyText
                                   : btn._done ? btn.doneText
                                   : btn._armed ? btn.confirmText
                                   : btn.text

    function press() {
        if (!btn.enabled || btn.busy)
            return;
        if (btn.danger && !btn._armed) {
            btn._armed = true;
            disarm.restart();
            return;
        }
        btn._armed = false;
        disarm.stop();
        btn.clicked();
        DiagnosticBus.logButton(btn.text, btn.danger);
    }

    // An armed dangerous button that is left alone goes back to safe. Four
    // seconds: long enough to read the confirm label and act, short enough
    // that a button armed by a stray click is not still armed when you come
    // back to the window.
    Timer {
        id: disarm
        interval: 4000
        onTriggered: btn._armed = false
    }

    onBusyChanged: {
        // Rising edge into "not busy" means the action completed. `done` is
        // the acknowledgement; it is not a state anyone needs to keep.
        if (!btn.busy && btn._wasBusy) {
            btn._done = true;
            doneClear.restart();
        }
        btn._wasBusy = btn.busy;
    }
    property bool _wasBusy: false

    Timer {
        id: doneClear
        interval: 1600
        onTriggered: btn._done = false
    }

    // Confirmation snap — Theme.curveSnap's job. Local scale, not a veil.

    // ── THE ETCHED PLATE (instrument family, 2026-11-25) ─────────────────
    // Chamfered (top-left / bottom-right) plate from SetEtch, colours from the
    // FaceKit instrument roles so both looks follow. Variants:
    //   secondary (default)  void ground, accent wash, etched edge
    //   primary              lit accent ground, ink label
    //   ghost                no ground, hairline edge
    //   danger               ember family; arms on the first press (unchanged)
    // ROUND 2 · ONE STYLE (2026-11-28): every variant now has the SAME face (Theme.textLabel at aWash),
    // the same edge (Theme.uiSeam at aStrong), the same 32 px height and the same padding, glyph and
    // type, and differs only in INK: neutral Theme.textValue for default / primary / ghost, the danger ink
    // for danger. The states keep their own paint: armed (the ember fill and edge, DemiBold, the
    // confirm label), focus (the 2 px ring), busy (the dots), done, disabled (face at 0.4).
    // Press / busy / armed / done logic above is untouched; only paint moved.
    // HOVER AND PRESS (polish 2026-11-28): one shared treatment, HoverWash, for every variant: a soft
    // wash and a 1 px sheen on hover, a slight dim under a press. The face no longer changes its own fill,
    // edge or (danger) label colour on hover or press, so a hovered button has exactly one treatment.
    // The fills and edges below are the REST values of the ladder above; armed and focus are unchanged.
    readonly property bool _lit: hov.hovered
    readonly property bool _down: tap.pressed
    readonly property bool _off: !btn.enabled
    readonly property color _dangerInk: Theme.dangerMi
    // ROSE (#97): the button is a plate (rim at rest, the rim wakes on hover, ON = the light from below). A dangerous
    // button is the copper plate (destructive keys are warm all over); ARMED lights it.
    // THEME ROLLOUT: a dangerous key is EMBER at rest (gold means on; a destructive key must never read as on)
    readonly property color _roseInk: btn.danger && !btn._done ? (btn._armed || btn._lit ? Theme.roseHeatHot : (Theme.mx ? Theme.mxHot : Theme.weaveGlow))
                                    : (btn._on || btn._lit ? Theme.roseWhite : Theme.swText)

    // 12-11 BLACK FROM THE GLASS (Theme.mxBleed): secondary = a black pool (hover deepens + spreads, press settles 1 px,
    // focus = a 1.5 px white ring); PRIMARY = the one solid-white object with black text; armed = solid white too (the
    // second click); danger is told by its words and a HOT tag, never a colour; selected = the deepest pool.
    readonly property bool bleed: Theme.mxBleed
    readonly property bool _bSolid: (btn._primaryRest && !btn._off) || btn._armed     // disabled = never the solid white: the normal pool with lower white text
    readonly property color _solidInk: Theme.mbK0       // the ink on that white face: its label, its spinner, and the keyboard's ring when it has to stand inside the face (FocusRing, ROOM)
    readonly property bool _solidRing: btn._bSolid && btn.activeFocus && !btn._off      // the keyboard is on the white face
    // two-tone-1212 (the owner: "this touch with a different color"): RED is "this destroys something", as copper is "this runs
    // hot". A destructive button carries a red point at rest; ARMED (the second click) it is the white light turning red.
    readonly property bool _dangerTwo: btn.bleed && btn.danger && !btn._off && Theme.lmTwoTone

    RoseFace {
        id: face
        bare: btn.bleed
        on: btn._on || btn._armed
        hot: btn._lit || (Theme.mx && btn._primaryRest)     // THEME ROLLOUT: the primary key rests one step up (its lip brighter)
        // THEME ROLLOUT: under the pointer the key's own lip brightens (MxRaised hot) - the light means ON, never hover
        edgeInk: btn._lit && !btn.danger && !btn._on && !btn._off && !Theme.mx ? Theme.soften(Theme.weave, 0.5) : "transparent"      // copper weave: hover edge
        pressed: btn._down
        heat: btn.danger
        small: true
        raised: true                                    // 12-11 three blacks: a button is the RAISED black
        anchors.fill: parent
        radius: Theme.r1
        opacity: btn._off && !btn.bleed ? 0.4 : 1
        color: btn._armed ? Theme.soften(btn._dangerInk, 0.34)
             : btn._on ? Theme.soften(Theme.accent, Theme.aRim)
             : Theme.soften(Theme.swLabel, Theme.aWash)
        border.width: btn.activeFocus && !btn._off ? Theme.focusW : 1
        // FOCUS is one ring for every button, danger too (round 2, KIT.md): focus is not danger.
        border.color: btn.activeFocus && !btn._off
                      ? (btn.danger ? Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) : Theme.threeBlacks ? Theme.tbFocusRim : Theme.soften(Theme.weave, 0.9))     // keyboard ring: cream (12-11), danger as it was
                    : btn._armed ? Theme.soften(btn._dangerInk, 0.95)
                    : btn._on ? Theme.soften(Theme.accent, Theme.aFocus)
                    : (btn._lit && !btn.danger) ? (Theme.mx ? Theme.mxA(Theme.mxWarm, 0.30) : Theme.soften(Theme.weave, 0.5))     // copper weave: hover edge (master: the warm white)
                    : Theme.soften(Theme.uiSeam, Theme.aStrong)

        // (bleed pools)
        Loader { active: btn.bleed; visible: active; z: -1; anchors.fill: parent
            sourceComponent: Item {
                id: bface
                transform: Translate { y: btn._down && !btn._bSolid ? 1 : 0 }
                MbPool { anchors.fill: parent; visible: !btn._bSolid; kind: btn._on ? "deep" : (Theme.glassRich ? "soft" : "tile"); plain: false; radius: Theme.r1; wear: false
                    feather: Theme.mbRow; hover: btn._lit || btn._down; focused: btn.activeFocus && !btn._off }
                // two-tone: an armed destructive button is the white light turning red (never a flat red block); at rest it
                // carries one small red point. Both are built only for a destructive button.
                Loader { active: btn._bSolid && btn._dangerTwo; visible: active; anchors.fill: parent
                    sourceComponent: Rectangle { radius: Theme.r1; antialiasing: true
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.mbW }
                            GradientStop { position: Theme.lmBlendFrom; color: Theme.mbW }
                            GradientStop { position: 1; color: Theme.lmBad } } } }
                Loader { active: btn._dangerTwo && !btn._bSolid; visible: active; x: parent.width - 11; y: 5
                    sourceComponent: MbDot { tone: "bad" } }
                Rectangle { anchors.fill: parent; visible: btn._bSolid && !btn._dangerTwo; radius: Theme.r1; antialiasing: true
                    color: btn._lit && !btn._down ? Theme.mbT1 : Theme.mbW
                    Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } } }
                Loader { active: btn._solidRing; visible: active; anchors.fill: parent
                    sourceComponent: FocusRing { active: true; radius: Theme.r1; gap: 3; faceInk: btn._solidInk } }      // T-0187: the one outline, 3 px clear as round a pool
                Loader { active: btn._on && !btn._bSolid; visible: active; x: parent.width - 11; y: 5
                    sourceComponent: MbDot { } }
            } }
        Loader { active: !Theme.rose && !btn.bleed; visible: active; anchors.fill: parent
            sourceComponent: HoverWash {
                radius: face.radius
                hovered: btn._lit
                pressed: btn._down
            } }

        // .btn.second = control fill + the top sheen + the CONTROL hairline (polish-1207 P1: it was wearing the
        // big-well .07 line and had no sheen, so a Reset / Discard button read as a flat patch)
        Loader { active: !btn.bleed && Theme.rose && btn.second && !btn.primary && !btn.danger && !Theme.threeBlacks; visible: active; anchors.fill: parent
            sourceComponent: SmoothRect { radius: face.radius
                color: Theme.threeBlacks ? (btn._lit ? Theme.tbRaisedHotTop : Theme.tbRaisedTop) : btn._lit ? Theme.matteControlHover : Theme.matteControl; border.width: 1
                border.color: Theme.threeBlacks ? (btn._lit ? Theme.tbEdgeHot : Theme.tbEdgeRaised) : btn._lit ? Qt.rgba(200/255, 220/255, 255/255, 0.20) : Theme.matteHairStrong
                opacity: btn._off ? 0.4 : 1
                Rectangle { x: face.radius; y: 1; width: Math.max(0, parent.width - 2 * face.radius); height: 1
                    color: btn._lit ? Theme.matteSheenHi : Theme.matteSheen } } }
        // 12-11 CRYSTAL (owner ~2:05 AM): a Raised button wears the sapphire crystal over its Raised black base (the label
        // keeps its contrast on the black): the bevelled pearl rim, one specular line, the faint foot; ON = cream light.
        Loader { active: !btn.bleed && Theme.threeBlacks && Theme.rose && !btn.danger && !Theme.mx; visible: active; anchors.fill: parent
            sourceComponent: CrystalCap {
    radius: face.radius
                on: btn._on; hot: btn._lit; pressed: btn._down; solid: false
                opacity: btn._off ? 0.4 : 1
            } }
        // Midnight Ink: the primary button carries the top highlight (a lit 1 px line) and an ice-dim edge
        Rectangle { visible: !btn.bleed && Theme.rose && btn.primary && !btn._off && !btn.danger && !Theme.threeBlacks; x: Theme.r1; y: 1; width: parent.width - 2 * Theme.r1; height: 1
            color: Qt.rgba(1, 1, 1, 0.30) }
        Loader { active: !btn.bleed && Theme.rose && btn.primary && !btn._off && !btn.danger && !Theme.threeBlacks; visible: active; anchors.fill: parent
            sourceComponent: SmoothRect { radius: face.radius; color: "transparent"
                border.width: 1; border.color: Qt.rgba(Theme.accentIceDim.r, Theme.accentIceDim.g, Theme.accentIceDim.b, 0.55) } }

        Row {
            anchors.centerIn: parent
            spacing: btn._gap
            // the shared glyph (SetGlyph: the same drawing, weight and ink as the menus and the rows;
            // it was NyxIcon's pixel-snapped painter, a second rendering of the same glyphs)
            Loader { active: btn.icon !== "" && !btn.busy; visible: active; anchors.verticalCenter: parent.verticalCenter
                sourceComponent: SetGlyph { mx: Theme.mx
                    name: btn.icon !== "" ? btn.icon : "gear"
                    size: btn._glyphPx
                    color: label.color
                } }
            // a legacy Font Awesome glyph is drawn as its house-glyph twin, never as the font
            Loader { active: btn.glyph !== "" && btn.icon === "" && !btn.busy && SetIcons.faGlyph(btn.glyph) !== ""; visible: active; anchors.verticalCenter: parent.verticalCenter
                sourceComponent: SetGlyph { mx: Theme.mx
                    name: SetIcons.faGlyph(btn.glyph) || "gear"
                    size: btn._glyphPx
                    color: label.color
                } }
            Loader { active: btn.busy; visible: active; anchors.verticalCenter: parent.verticalCenter
                sourceComponent: Row {
                    id: spinner
                    spacing: Theme.s1
                    property int step: 0
                    Timer {
                        interval: 160; repeat: true
                        running: spinner.visible && btn.Window.window !== null && btn.Window.window.visible
                        onTriggered: spinner.step = (spinner.step + 1) % 3
                    }
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: 4; height: 4; radius: 2
                            color: btn.bleed ? (index === spinner.step ? (btn._bSolid ? btn._solidInk : Theme.mbW) : Theme.mbT3) : index === spinner.step ? (Theme.rose ? Theme.roseBlush : Theme.textValue) : Theme.soften(Theme.washDim, Theme.aRule)
                        }
                    }
                } }
            Text {
                renderType: Theme.textCrisp
                id: label
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: btn._label
                // focus does not hide danger (round 2): only the armed state (its ember fill) turns the label to text
                color: btn.bleed ? (btn._bSolid ? btn._solidInk : btn._off ? Theme.mbT3 : Theme.mbW)
                     : Theme.rose ? btn._roseInk
                     : btn.danger && !btn._done ? (btn._armed ? Theme.textValue : btn._dangerInk)
                                                : Theme.swText
                style: Theme.rose && face.on ? Text.Raised : Text.Normal
                styleColor: Theme.roseShadowInk
                font.family: Theme.fUi
                font.pixelSize: btn._compact ? Theme.tLabel : Theme.tBody
                font.weight: btn._armed ? Font.DemiBold : Font.Medium
            }
        }
    }

    RoseRing { shown: Theme.rose && btn.activeFocus && !btn._off && !btn.bleed }     // off: the face draws its own ring
    HoverHandler {
        id: hov
        enabled: btn.enabled && !btn.busy
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: btn.enabled && !btn.busy
        // The press belongs to the button alone. The default policy only watches it, so it went on to whatever
        // lies under the button: the row it sits in, or a list behind a question.
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: {
            btn.press();
        }
    }

    KitTip { mx: Theme.mx; hovered: hov.hovered; text: btn._tipText; kbd: btn.keys; alignEnd: btn.tipEnd }

    activeFocusOnTab: btn.enabled
    // B7: the visible label, else (icon-only) the title of the row it sits in
    Accessible.role: Accessible.Button
    Accessible.name: btn._label.length > 0 ? btn._label : Theme.a11yLabel(btn)
    Accessible.focusable: true
    Accessible.checkable: btn.checked
    Accessible.checked: btn._on
    Accessible.onPressAction: btn.press()
    // One press is one press: a key held down repeats, and the second one was the yes of a dangerous button (PRP-0333).
    Keys.onSpacePressed: function (ev) { if (!ev.isAutoRepeat) btn.press(); }
    Keys.onReturnPressed: function (ev) { if (!ev.isAutoRepeat) btn.press(); }
    Keys.onEnterPressed: function (ev) { if (!ev.isAutoRepeat) btn.press(); }          // the keypad's Enter too (lane 1, KitTest)
}
