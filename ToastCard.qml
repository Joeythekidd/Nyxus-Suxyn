pragma ComponentBehavior: Bound
// Nyxus Suxyn — ONE TOAST CARD (redesign build phase, 2026-11-28).
//
// Ported from the approved mockup `.preview-home/shell/StToastProbe.qml` (render
// `shots/StToastProbe-magma.png`): one card on the canonical floating glass
// (StartSlab, floorOn, the one 0.90 floor), rounded r3 on all four corners, a
// coloured accent bar on its LEFT EDGE for urgency, a title in the UI face, one
// muted body line. No etched plate, no cut corners, no icon-font characters.
//
// This file is the VISUAL and the INPUT of one card and nothing else. It takes
// plain properties and says what happened through signals; it never touches a
// notification server object, a settings key or a window. ToastStack.qml hosts
// it (the stack, the collapse, the cap, the menu, Esc) and Toasts.qml hosts that
// (the layer-shell window, the settings, the server-object lookups). The harness
// renders this same file with mock data.
//
// What the owner keeps from the old card (Toasts.qml before the port), each still here:
//   click            runs the sender's default action        -> activated()
//   the close mark   on hover, a drawn NyxIcon "x"            -> closeRequested("close")
//   hover            pauses the dwell (the stack pauses all)  -> `paused`
//   action buttons   the notification's own actions          -> actionTriggered(i)
//   right-click      the menu every notification area has    -> menuRequested(x, y)
//   urgency          critical: full-height ember bar + inset rule, waits for a tap;
//                    routine: a short tick beside the title, the dwell runs
//   the dwell line   a hairline draining along the foot (Settings > Notifications > toast_dwell)
// And what INTERACTION_GAPS.md §16 said was missing, built here:
//   middle-click     dismisses                                -> closeRequested("middle")
//   swipe            a drag TOWARD the screen edge the stack hugs, past `swipeAt` (35 % of the
//                    width), throws the card off; a shorter one springs back; a drag the other
//                    way only gives a little and always springs back -> closeRequested("swipe")
//   (Esc dismisses the newest card: that is the STACK's key, see ToastStack.qml.)
//
// INPUT, and why it is MouseAreas and not pointer handlers. The old card put a TapHandler on the
// card AND on each action chip. Pointer handlers in a parent and a child both take a passive grab on
// press, so one click on a chip could fire the chip AND the card's default action. Here the card's
// own area sits UNDER the content, and every control on top of it is a MouseArea that accepts its
// press, so a press on a control never reaches the card. Middle and right presses are not accepted by
// the controls and fall through to the card, which is what you want for "middle-click anywhere".
// Hover is a HoverHandler on the card root, so it stays true while the pointer is over a control.
// CutRectFine: the approved render's own anti-aliased shape (see CutRectFine.qml). The shared
// CutRect has hard, stepped edges, which showed as a dotted outline round the app plates.
import QtQuick

Item {
    id: card

    // ── what the card shows (plain data; the host resolves it) ─────────────────────────────
    property string summary: ""
    property string body: ""
    property string urgency: "normal"   // normal | critical
    property string iconSrc: ""         // the sender's own icon or image; "" = no plate (approved card has none)
    property var actions: []            // [{ text }] at most three, filtered by the host; [] = no button row

    // ── the dwell ──────────────────────────────────────────────────────────────────────────
    property int stayMs: 6000
    property bool running: false        // the countdown runs (host: shown, not critical, not closing)
    property bool paused: false         // the whole stack is under the pointer
    property bool showDwell: true       // toast_dwell, and not reduced motion
    property bool still: false          // Prefs.reducedMotion: every move here is instant
    property bool atLeft: false         // the stack hugs the left screen edge (swipe-out default side)

    signal activated()
    signal closeRequested(string how)   // "close" | "middle" | "swipe"
    signal actionTriggered(int index)
    signal menuRequested(real x, real y) // window coordinates, for Menu.openAtPointer
    signal expired()

    readonly property bool lit: card.urgency === "critical"
    readonly property bool hovered: hov.hovered
    readonly property real dwell: card._dwell
    readonly property bool dwellRunning: dwellRun.running
    readonly property bool dwellPaused: dwellRun.paused
    readonly property real swipeX: face.x
    readonly property bool plateUp: plateImg.status === Image.Ready && card.iconSrc !== ""

    // ── geometry. Tokens where the grammar has one; the rest are the approved render's own
    // numbers (StToastProbe.qml) and have NO token — listed in REPORT.md.
    readonly property int rad: Theme.r3
    readonly property int padL: 22                  // approved: text column x (no token)
    readonly property int padT: Theme.s6            // approved: text column y 16
    readonly property int padR: Theme.s6
    readonly property int padB: Theme.s6
    readonly property int hMin: 96                  // approved: card height for title + one line (no token)
    readonly property int plateSize: Theme.s9       // 32: the sender plate
    readonly property int closeSize: Theme.s8       // 24: the close mark's hit area
    readonly property real swipeAt: Math.round(card.width * 0.35)   // past this a release dismisses
    readonly property int edgeSign: card.atLeft ? -1 : 1            // +1: the stack hugs the right edge
    readonly property color iceMark: Theme.stateLayer[0]
    readonly property color iceSoft: Theme.stateLayer[5]
    // The critical mark is `magmaEmber` (#ff7847), the colour the approved render draws and the 08-20
    // ruling named. The old card read `paintLayers.magma[5]`, which the 09-15 planet ladder moved to
    // #d84e22, so the live mark had drifted darker than the ruling; this puts it back.
    readonly property color markCritical: Theme.magmaEmber

    function ms(v) { return card.still ? 0 : v }

    implicitWidth: 380
    implicitHeight: Math.max(card.hMin, textCol.y + textCol.implicitHeight + card.padB)

    // ── the dwell countdown ────────────────────────────────────────────────────────────────
    // An animation rather than a repeating Timer, as before: it drives the hairline for free and pauses
    // natively. `paused` is pushed from the stack's hover; it cannot be a binding on the animation
    // because setPaused() warns while the animation is not running.
    property real _dwell: 1.0
    NumberAnimation on _dwell {
        id: dwellRun
        from: 1.0
        to: 0.0
        duration: card.stayMs
        running: card.running
        onRunningChanged: if (running && card.paused) paused = true
        onFinished: card.expired()
    }
    onPausedChanged: if (dwellRun.running) dwellRun.paused = card.paused

    // ── input on the card itself: left click, middle click, right click, swipe ──────────────
    HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }

    property bool _dragging: false
    property real _pressX: 0
    property real _swipe: 0
    MouseArea {
        id: cardArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        preventStealing: true
        onPressed: function (m) {
            card._pressX = m.x;
            card._dragging = false;
            card._swipe = 0;
        }
        onPositionChanged: function (m) {
            if (!(m.buttons & Qt.LeftButton))
                return;
            var dx = m.x - card._pressX;
            if (!card._dragging && Math.abs(dx) >= Qt.styleHints.startDragDistance)
                card._dragging = true;
            if (!card._dragging)
                return;
            // Toward the screen edge the stack hugs, the card follows the pointer and can be thrown
            // off. Away from it (into the screen) it only gives a little and always springs back:
            // the window ends a bloom pad past the card on that side.
            var toward = dx * card.edgeSign;
            card._swipe = toward >= 0 ? dx : card.edgeSign * -Math.min(Theme.s6, -toward * 0.3);
        }
        onReleased: function (m) {
            if (m.button === Qt.LeftButton && card._dragging) {
                card._dragging = false;
                if (card._swipe * card.edgeSign >= card.swipeAt) {
                    card._flyTo = card.edgeSign * (card.width + Theme.s8);
                    card._flying = true;
                } else {
                    card._swipe = 0;          // springs back on the Behavior below
                }
                return;
            }
            if (m.button === Qt.LeftButton) {
                card.activated();
            } else if (m.button === Qt.MiddleButton) {
                card.closeRequested("middle");
            } else if (m.button === Qt.RightButton) {
                var gp = card.mapToItem(null, m.x, m.y);
                card.menuRequested(gp.x, gp.y);
            }
        }
        onCanceled: { card._dragging = false; card._swipe = 0; }
    }

    // A swipe past the threshold finishes the slide off the card's own width and fades, then asks
    // to close. Below the threshold the card springs back.
    property bool _flying: false
    property real _flyTo: 0
    Timer {
        interval: card.ms(Theme.durSink) + 10
        running: card._flying
        onTriggered: card.closeRequested("swipe")
    }

    // ── the card, everything that moves with a swipe ───────────────────────────────────────
    // Direction A floor mode "token": the one shared floor at
    // Theme.floorAlpha. Restored after a stale push reverted this file.
    SurfaceFloor { cornerRadius: Theme.r3 }

    Item {
        id: face
        width: card.width
        height: card.height
        x: card._flying ? card._flyTo : card._swipe
        opacity: card._flying ? 0 : 1 - Math.min(1, Math.abs(card._swipe) / card.width) * 0.6
        Behavior on x {
            enabled: !card._dragging
            NumberAnimation { duration: card.ms(card._flying ? Theme.durSink : Theme.durBase)
                              easing.type: Easing.BezierSpline
                              easing.bezierCurve: card._flying ? Theme.curveSink : Theme.curveMove }
        }
        Behavior on opacity {
            enabled: !card._dragging
            NumberAnimation { duration: card.ms(Theme.durSink) }
        }

        // ── THE MATERIAL: the canonical floating slab (approved: SetSlab floorOn, seam, inset 1) ──
        StartSlab {
            anchors.fill: parent
            anchors.margins: 1
            cornerRadius: card.rad
            floorOn: true
            seam: true
            lifted: card.hovered
        }

        // Critical wears a second, inset rule: the form cue that survives peripheral vision.
        SmoothRect {
            visible: card.lit
            anchors.fill: parent
            anchors.margins: 4
            radius: card.rad - 3
            color: "transparent"
            border.width: 1
            // 0.34 is the approved Magma value, where the rule sits inside a warm rim. On Glacier the
            // same faint ember read as a copper rim left over from Magma inside the cool one (the
            // both-looks verifier's FAIL, 2026-11-28); there is no approved Glacier toast, so on
            // Glacier the rule is drawn strongly enough to be plainly the urgency colour of the bar.
            border.color: Theme.soften(card.markCritical, Theme.lookMagma ? 0.34 : 0.70)
        }

        // The lip only (`body` 0 — the slab under it has one), quiet at rest, a step up on hover.
        GlassEdge {
            anchors.fill: parent
            radiusTL: card.rad
            radiusTR: card.rad
            radiusBR: card.rad
            radiusBL: card.rad
            edging: card.hovered ? 0.34 : 0.22
            body: 0
            wash: 0
            glaze: 0
            bleed: 0
            Behavior on edging { NumberAnimation { duration: card.ms(Theme.durQuick) } }
        }

        // The outer rule, as the approved render draws it, brightening on hover.
        SmoothRect {
            anchors.fill: parent
            radius: card.rad
            color: "transparent"
            border.width: 1
            border.color: Theme.soften(Theme.lookLayer[5], card.hovered ? Theme.aFocus : 0.72)
        }

        // ── the urgency mark, on the LEFT EDGE ───────────────────────────────────────────
        // critical: the approved full-height 3 px ember bar. routine: a 2 px tick the height of the
        // title line, in the look's mark colour. The silhouette differs before the colour is read.
        Rectangle {
            x: 1
            y: card.lit ? Theme.s4 : textCol.y + Theme.s1
            width: card.lit ? 3 : 2
            height: card.lit ? card.height - 2 * Theme.s4 : Math.max(Theme.s5, title.implicitHeight - Theme.s2)
            radius: width / 2
            antialiasing: true
            color: card.lit ? card.markCritical : card.iceMark
        }

        // ── the dwell hairline: along the foot, draining from the right ───────────────────
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            x: Theme.s6
            height: 2
            radius: 1
            antialiasing: true
            visible: card.showDwell && !card.lit
            width: Math.max(0, (parent.width - Theme.s6 * 2) * card._dwell)
            color: Theme.soften(card.iceSoft, card.paused ? Theme.aStrong : 0.38)
            Behavior on color { ColorAnimation { duration: card.ms(Theme.durQuick) } }
        }

        // ── the sender plate: only when the sender sent an icon or image ─────────────────
        Item {
            id: plate
            visible: card.plateUp
            x: card.padL
            y: card.padT
            width: card.plateSize
            height: card.plateSize
            CutRectFine {
                anchors.fill: parent
                radius: Theme.rPlate
                gradTop: Theme.plateTop
                gradMid: Theme.plateMid
                gradFoot: Theme.plateFoot
                borderWidth: 1
                borderColor: Theme.plateEdge
            }
            Image {
                id: plateImg
                anchors.centerIn: parent
                width: Theme.s7
                height: Theme.s7
                source: card.iconSrc
                sourceSize: Qt.size(Math.round(Theme.s7 * Theme.dpr), Math.round(Theme.s7 * Theme.dpr))
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
            }
        }

        // ── title, body, buttons ─────────────────────────────────────────────────────────
        Column {
            id: textCol
            x: card.plateUp ? card.padL + card.plateSize + Theme.s4 : card.padL
            y: card.padT
            // the close mark's column is kept clear on every line, so nothing jumps when it appears
            width: card.width - x - card.padR - card.closeSize + Theme.s2
            spacing: Theme.s2

            Text {
                id: title
                width: parent.width
                text: card.summary
                color: Theme.text
                font.family: Theme.fUi
                font.pixelSize: Theme.tHead
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text {
                width: parent.width
                visible: card.body !== ""
                text: card.body
                color: Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            // the notification's own actions, in the approved pill-button family (SetButton, small)
            Item {
                width: parent.width
                height: card.actions.length > 0 ? Theme.s2 + Theme.instBtnHSm : 0
                visible: card.actions.length > 0
                Row {
                    id: btnRow
                    y: Theme.s2
                    spacing: Theme.s4
                    Repeater {
                        id: btnRep
                        model: card.actions
                        delegate: Item {
                            id: btn
                            required property var modelData
                            required property int index
                            readonly property real maxW: (textCol.width - Theme.s4 * 2) / 3
                            width: Math.min(btn.maxW, Math.ceil(lbl.implicitWidth) + Theme.s5 * 2)
                            height: Theme.instBtnHSm
                            SmoothRect {
                                anchors.fill: parent
                                radius: Theme.r1
                                color: Theme.soften(Theme.textDim, btnArea.pressed ? 0.30
                                                                 : btnArea.containsMouse ? Theme.aRim : Theme.aWash)
                                border.width: 1
                                border.color: Theme.soften(Theme.lookSeam, btnArea.containsMouse ? Theme.aFocus : Theme.aStrong)
                            }
                            Text {
                                id: lbl
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, btn.width - Theme.s5 * 2)
                                text: String(btn.modelData && btn.modelData.text ? btn.modelData.text : "")
                                color: Theme.text
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            MouseArea {
                                id: btnArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                acceptedButtons: Qt.LeftButton
                                onClicked: card.actionTriggered(btn.index)
                            }
                        }
                    }
                }
            }
        }

        // ── the close mark: on hover only. A card that leaves on its own needs no permanent × ──
        Item {
            id: closeMark
            x: card.width - card.closeSize - Theme.s4
            y: Theme.s4
            width: card.closeSize
            height: card.closeSize
            opacity: card.hovered ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: card.ms(Theme.durQuick) } }
            SmoothRect {
                anchors.fill: parent
                radius: width / 2
                color: Theme.soften(Theme.textDim, closeArea.containsMouse ? Theme.aRim : 0)
            }
            NyxIcon {
                anchors.centerIn: parent
                name: "x"
                size: 12
                color: closeArea.containsMouse ? Theme.text : Theme.textDim
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton
                onClicked: card.closeRequested("close")
            }
        }
    }

    // for the harness test: the button and close items, by index
    function buttonAt(i) { return btnRep.itemAt(i) }
    readonly property Item closeItem: closeMark
}
