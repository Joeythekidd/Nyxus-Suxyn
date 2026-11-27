// Nyxus Suxyn — a settings BUTTON. The control for things that HAPPEN rather
// than things that are.
//
// "Clear the print queue", "Forget this network", "Reload the shell", "Roll
// back". Three properties carry the weight, and they exist because an action
// button in a control center has three jobs a toggle does not:
//
//   `danger`    the action destroys something or interrupts the session.
//               Owner 2026-08-19 palette roles: MAGMA, not ice and not
//               Theme.danger (errors). magma[5] `#ff7847` is the armed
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
import QtQuick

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
    property bool primary: false
    // 2026-11-25 instrument family: quiet variant (hairline, no ground) and
    // the compact size. Both default off, so every existing call is unchanged.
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
    readonly property color markFocus: Theme.stateLayer[0]
    readonly property color markSeam: Theme.lookSeam
    // TRK-3060 — 5 px sheen only: glacier peak toward swirl teal glow.
    // Mix at the call site. Both args are already `property color`.
    readonly property color swirlPeak: Theme.mix(Theme.tokenAccentPeak, Theme.tealGlow, 0.30)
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

    // v2: padding 16 (12 small), glyph 16 (12 small) + gap 8 (4 small); width
    // rounded UP to the 4 px grid so the neighbours stay on whole device px.
    property string icon: ""          // NyxIcon name (preferred over `glyph`)
    readonly property real _padX: btn.small ? Theme.s5 : Theme.s6
    readonly property real _gap: btn.small ? Theme.s2 : Theme.s4
    readonly property bool _hasGlyph: (btn.icon !== "" || btn.glyph !== "") && !btn.busy
    implicitWidth: Theme.up4(label.implicitWidth + (btn._hasGlyph ? (btn.small ? 12 : 16) + btn._gap : 0)
                             + (btn.busy ? 12 + btn._gap : 0) + 2 * btn._padX)
    implicitHeight: btn.small ? Theme.instBtnHSm : Theme.instBtnH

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
    scale: btn._armed ? 1.04 : 1.0
    transformOrigin: Item.Center
    Behavior on scale {
        NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic }
    }

    // ── THE ETCHED PLATE (instrument family, 2026-11-25) ─────────────────
    // Chamfered (top-left / bottom-right) plate from SetEtch, colours from the
    // FaceKit instrument roles so both looks follow. Variants:
    //   secondary (default)  void ground, accent wash, etched edge
    //   primary              lit accent ground, ink label
    //   ghost                no ground, hairline edge
    //   danger               ember family; arms on the first press (unchanged)
    // Press / busy / armed / done logic above is untouched; only paint moved.
    Item {
        id: face
        anchors.fill: parent

        readonly property bool lit: hov.hovered
        readonly property bool down: tap.pressed
        readonly property bool off: !btn.enabled
        readonly property color ground: Theme.soften(Theme.void_, 0.82)
        readonly property real cutPx: btn.small ? Theme.instChamferSm : Theme.instChamfer

        // glow under a primary: three stepped low-alpha halos (no blur pass), <= 12 px
        Repeater {
            model: btn._primaryRest && !face.off ? [2, 4, 6, 8, 10, 12] : []
            delegate: SetEtch {
                required property int modelData
                anchors.fill: parent; anchors.margins: -modelData
                cut: face.cutPx + modelData; edgeWidth: 0; snap: false
                fill: FaceKit.a(FaceKit.instGlow, 0.032)
            }
        }

        SetEtch {
            id: plate
            anchors.fill: parent
            cut: face.cutPx
            gradient: btn._primaryRest && !face.off
            fillTop: FaceKit.instLit
            fill: face.off ? "transparent"
                : btn._armed ? Theme.soften(btn.markDanger, 0.34)
                : btn._primaryRest ? (face.lit ? FaceKit.instLit : FaceKit.instAcc)
                : btn._dangerRest ? Theme.mix(face.ground, Theme.soften(btn.markDanger, 1), face.down ? 0.34 : face.lit ? 0.26 : 0.16)
                : btn.ghost ? (face.down ? FaceKit.instWashHot : face.lit ? FaceKit.instWash : "transparent")
                : face.down ? Theme.mix(Theme.void_, FaceKit.instAcc, 0.04)
                : Theme.mix(face.ground, FaceKit.instAcc, face.lit ? 0.22 : 0.09)
            // single-colour overrides; undefined = the lit bevel from FaceKit
            edge: face.off ? FaceKit.instLineSoft
                : btn._armed ? Theme.soften(btn.markDanger, 0.95)
                : btn._dangerRest ? Theme.soften(btn.markDanger, face.lit ? 0.90 : 0.70)
                : btn.ghost && !face.lit ? FaceKit.instLine
                : undefined
            edgeTop: btn._primaryRest ? "#ffffff"
                   : face.down ? FaceKit.instEdgeSide
                   : face.lit ? FaceKit.instLit : FaceKit.instEdgeTop
            edgeSide: face.lit ? FaceKit.l4 : FaceKit.instEdgeSide
            hi: btn._primaryRest ? Qt.rgba(1, 1, 1, 0.55) : face.down || face.off ? "transparent" : FaceKit.instHi
            lip: face.off ? "transparent" : FaceKit.instLip
            Behavior on fill { ColorAnimation { duration: Theme.durQuick } }
        }

        // pressed: inner shadow under the top edge
        Rectangle {
            visible: face.down && !face.off
            x: Theme.hair * 2; y: Theme.hair * 2
            width: parent.width - 4 * Theme.hair; height: Theme.hair * 3
            color: Qt.rgba(0, 0, 0, 0.30)
        }

        // focus: 2 hair gap + 2 hair ring OUTSIDE the cut (follows the chamfer)
        SetEtch {
            visible: btn.activeFocus && !face.off
            anchors.fill: parent
            anchors.margins: -(Theme.instFocusGap + Theme.instFocusRing) * Theme.hair
            cut: face.cutPx + (Theme.instFocusGap + Theme.instFocusRing) * Theme.hair
            fill: "transparent"; edge: btn.danger ? btn.markDangerCap : FaceKit.instFocus
            edgeWidth: Theme.instFocusRing * Theme.hair
            hi: "transparent"; lip: "transparent"; snap: false
        }

        Row {
            z: 3
            anchors.centerIn: parent
            spacing: btn._gap

            NyxIcon {
                visible: btn.icon !== "" && !btn.busy
                anchors.verticalCenter: parent.verticalCenter
                name: btn.icon
                size: btn.small ? 12 : 16
                color: label.color
            }
            Text {
                renderType: Theme.textCrisp
                id: glyphText
                anchors.verticalCenter: parent.verticalCenter
                visible: btn.glyph !== "" && btn.icon === "" && !btn.busy
                text: btn.glyph
                font.family: Theme.fIcon
                font.pixelSize: btn.small ? 12 : 16
                color: label.color
            }

            // busy: a three-pip marching indicator (was a spinning glyph).
            // Gated on the WINDOW being visible (WIP-245).
            Row {
                id: spinner
                anchors.verticalCenter: parent.verticalCenter
                visible: btn.busy
                spacing: Theme.instPipGap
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
                        width: Theme.px(4); height: Theme.px(4)
                        color: index === spinner.step ? FaceKit.instLit : FaceKit.instPipOff
                    }
                }
            }

            Text {
                renderType: Theme.textCrisp
                id: label
                anchors.verticalCenter: parent.verticalCenter
                text: btn._label
                color: face.off ? FaceKit.instFaint
                     : btn._armed ? btn.markDangerCap
                     : btn._done ? Theme.text
                     : btn.danger ? (face.lit || btn.activeFocus ? btn.markDangerCap : btn.markDanger)
                     : btn._primaryRest ? FaceKit.instInk
                     : (face.lit || btn.activeFocus ? FaceKit.instLit : Theme.text)
                font.family: Theme.fUi
                font.pixelSize: btn.small ? Theme.instTCap : Theme.instTBody
                font.weight: btn._armed || btn._primaryRest ? Font.DemiBold : Font.Medium
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
            }
        }
    }

    HoverHandler {
        id: hov
        enabled: btn.enabled && !btn.busy
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        id: tap
        enabled: btn.enabled && !btn.busy
        onTapped: {
            btn.press();
        }
    }

    activeFocusOnTab: btn.enabled
    Keys.onSpacePressed: btn.press()
    Keys.onReturnPressed: btn.press()
}
