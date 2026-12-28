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
//   hover            pauses the dwell (the stack pauses all, and says for how long: `held`)  -> `paused`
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
import QtQuick.Effects

Item {
    id: card

    // ── what the card shows (plain data; the host resolves it) ─────────────────────────────
    property string summary: ""
    property string body: ""
    property string urgency: "normal"   // normal | critical
    // B7: a notification is an alert a screen reader announces when it appears
    Accessible.role: Accessible.AlertMessage
    Accessible.name: card.summary
    Accessible.description: card.body
    property string appName: ""         // sw-shell-1211: the sender's name (bleed look: the line above the title)
    property real at: 0                 // sw-shell-1211: when it arrived, ms (bleed look: shown as a 12-hour time)
    readonly property bool bleed: Theme.mxBleed
    property string iconSrc: ""         // the sender's own icon or image; "" = no plate (approved card has none)
    property var actions: []            // [{ text }] at most three, filtered by the host; [] = no button row
    // a task card (Store install / update): -2 = an ordinary card, -1 = busy with no known share,
    // 0..1 = the backend's own share. The bar sits under the body; the card does not expire while it runs.
    property real progress: -2
    readonly property bool hasProgress: card.progress > -1.5
    readonly property bool counted: card.bleed && card.progress >= 0        // T-0218: a share that is known is the card's large reading

    // ── the dwell ──────────────────────────────────────────────────────────────────────────
    property int stayMs: 6000
    property bool running: false        // the countdown runs (host: shown, not critical, not closing)
    property bool paused: false         // the stack is being used with the pointer
    property bool showDwell: true       // toast_dwell, and not reduced motion
    property bool still: false          // Prefs.reducedMotion: every move here is instant
    property bool atLeft: false         // the stack hugs the left screen edge (swipe-out default side)

    signal activated()
    signal closeRequested(string how)   // "close" | "middle" | "swipe"
    signal actionTriggered(int index)
    // inline reply (audit E1): the sender can take a typed answer (chat, mail, SMS); the card offers a Reply field
    property bool replyable: false
    property string replyHint: ""
    property bool replyOpen: false
    signal replySent(string text)
    signal menuRequested(real x, real y) // window coordinates, for Menu.openAtPointer
    signal expired()

    readonly property bool lit: card.urgency === "critical"
    readonly property bool hovered: hov.hovered
    readonly property real dwell: card._dwell
    readonly property bool dwellRunning: dwellRun.running
    readonly property bool dwellPaused: dwellRun.paused
    readonly property real swipeX: face.x
    // richglass-1212 (the owner 12-12: the screenshot's own picture "is getting covered in black"): a sender's PICTURE (a screenshot, a
    // photo) is shown as a picture, whole and bare. A sender's icon keeps its 18 px glyph size.
    readonly property bool pic: Theme.glassTone && card.bleed && /\.(png|jpe?g|webp)$/i.test(card.iconSrc) && !/\/(icons|pixmaps)\//.test(card.iconSrc)
    readonly property int  picW: 104
    readonly property int  picH: 65
    readonly property bool plateUp: card.bleed ? true : plate.logoStatus === Image.Ready && card.iconSrc !== ""

    // ── geometry. Tokens where the grammar has one; the rest are the approved render's own
    // numbers (StToastProbe.qml) and have NO token — listed in REPORT.md.
    readonly property int rad: Theme.r3
    readonly property int padL: 22                  // approved: text column x (no token)
    readonly property int padT: Theme.s6            // approved: text column y 16
    readonly property int padR: Theme.s6
    readonly property int padB: Theme.s6
    readonly property int hMin: card.bleed ? card.padT + (card.pic ? card.picH : 36) + card.padB : card.plateUp ? card.padT + card.plateSize + card.padB : 0   // content-driven: no reserved empty space
    readonly property int plateSize: Theme.s9       // 32: the sender plate
    readonly property int closeSize: Theme.s8       // 24: the close mark's hit area
    readonly property real swipeAt: Math.round(card.width * 0.35)   // past this a release dismisses
    readonly property int edgeSign: card.atLeft ? -1 : 1            // +1: the stack hugs the right edge
    readonly property color iceMark: Theme.litState[0]
    readonly property color iceSoft: Theme.litState[5]
    // The critical mark is `magmaEmber` (#ff7847), the colour the approved render draws and the 08-20
    // ruling named. The old card read `paintLayers.magma[5]`, which the 09-15 planet ladder moved to
    // #d84e22, so the live mark had drifted darker than the ruling; this puts it back.
    readonly property color markCritical: Theme.dangerMi   // §9c3: colours follow the look; the 08-20 magmaEmber note is superseded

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
        onRunningChanged: if (running && card._hold) paused = true
        onFinished: card.expired()
    }
    // an opened (expanded) card stays until it is closed: the countdown holds like it does under the pointer
    property bool expanded: false
    readonly property bool _hold: card.paused || card.expanded || card.replyOpen
    on_HoldChanged: if (dwellRun.running) dwellRun.paused = card._hold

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
        DeepShadow { anchors.fill: parent; radius: card.rad; crit: card.lit }
        StartSlab {
            anchors.fill: parent
            cornerRadius: card.rad
            floorOn: true
            floorAlpha: Theme.floorAlpha   // floating: 0.95 (owner 2026-11-28)
            seam: true
            lifted: card.hovered
        }

        // Critical wears a second, inset rule: the form cue that survives peripheral vision.
        Loader { active: card.lit && !card.bleed; visible: active; anchors.fill: parent; anchors.margins: 4
            sourceComponent: SmoothRect {
                radius: card.rad - 3
                color: "transparent"
                border.width: 1
                // 0.34 is the approved Magma value, where the rule sits inside a warm rim. On Glacier the
                // same faint ember read as a copper rim left over from Magma inside the cool one (the
                // both-looks verifier's FAIL, 2026-11-28); there is no approved Glacier toast, so on
                // Glacier the rule is drawn strongly enough to be plainly the urgency colour of the bar.
                border.color: Theme.soften(card.markCritical, Theme.lookMagma ? 0.34 : 0.70)
            } }

        // ── the urgency mark, on the LEFT EDGE ───────────────────────────────────────────
        // critical: the approved full-height 3 px ember bar. routine: a 2 px tick the height of the
        // title line, in the look's mark colour. The silhouette differs before the colour is read.
        Rectangle {
            visible: !card.bleed
            x: Theme.s3                  // inset inside the straight left edge, never on or past it
            y: card.lit ? Theme.s5 : textCol.y + Theme.s1
            width: card.lit ? 3 : 2
            height: card.lit ? card.height - 2 * Theme.s5 : Math.max(Theme.s5, title.implicitHeight - Theme.s2)
            radius: width / 2
            antialiasing: true
            color: card.lit ? card.markCritical : (Theme.orchidAccent ? "#4A464E" : Theme.weave)     // 12-10: graphite stripe, no purple · copper weave: the routine tick is the warm 'new' mark
        }

        // ── the dwell hairline: along the foot, draining from the right ───────────────────
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            x: Theme.s6
            height: 2
            radius: 1
            antialiasing: true
            visible: card.showDwell && !card.lit && !card.bleed
            width: Math.max(0, (parent.width - Theme.s6 * 2) * card._dwell)
            color: Theme.soften(Theme.orchidAccent ? "#4A464E" : Theme.weave, card._hold ? 0.85 : 0.45)     // 12-10 graphite · copper weave: the dwell timer is warm
            Behavior on color { ColorAnimation { duration: card.ms(Theme.durQuick) } }
        }

        // ── the sender plate: only when the sender sent an icon or image ─────────────────
        // [iconchip-1206] the flat IconChip (decision #95); the sender's picture keeps its 20 px logo
        // BLACK FROM THE GLASS: the sender's glyph in a deep round pool (spec .toast .ic), a white urgent point, the arrival
        // time, and the dwell as a white line that fades up to solid and runs out toward the right
        MbPool {
            id: disc
            visible: card.bleed && !card.pic
            kind: "deep"; plain: true; radius: width / 2
            x: card.padL - 2; y: card.padT - 1
            width: 34; height: 34
            // T-0171 (the owner, Dec 23: a real thing shows its real icon, big enough to be seen at a glance): the
            // sender's icon was 18 px in this 34 px pool; it is 24 now, the largest square the round pool holds. A
            // notice with no sender icon at all shows the theme's bell in its own colours (LookIcons.Sign), and the
            // white line bell only where the theme draws none (another look, "White app icons").
            Image {
                id: discImg
                anchors.centerIn: parent
                width: 24; height: 24
                sourceSize.width: Math.round(24 * Theme.dpr); sourceSize.height: Math.round(24 * Theme.dpr)
                fillMode: Image.PreserveAspectFit
                source: card.bleed && !card.pic ? card.iconSrc : ""
                visible: status === Image.Ready
                smooth: true
            }
            LookIcons.Sign { id: discBell; visible: !discImg.visible && discBell.drawn; anchors.centerIn: parent; name: "notifications"; box: 20; ink: Theme.mbW }
            SetGlyph { visible: !discImg.visible && !discBell.drawn; anchors.centerIn: parent; mx: Theme.mx; name: "bell"; size: 15; color: Theme.mbW }
        }
        Loader {
            active: card.pic
            x: card.padL - 2; y: card.padT - 1
            sourceComponent: Item {
                width: card.picW; height: card.picH
                // 12-12 ~3:55 AM the owner: the screenshot toast showed "just pink". A layer.effect on an ASYNC, mipmapped Image
                // captured a half-loaded texture (a magenta smear). Same pattern as MediaCrest's cover now: the image hidden,
                // one MultiEffect drawing it masked, and only once it is Ready.
                Image { id: picImg; anchors.fill: parent; source: card.iconSrc; asynchronous: true; smooth: true; visible: false
                    sourceSize.width: card.picW * 2; sourceSize.height: card.picH * 2; fillMode: Image.PreserveAspectCrop }
                Item { id: picMask; anchors.fill: parent; visible: false; layer.enabled: true; layer.smooth: true
                    Rectangle { anchors.fill: parent; radius: 8; antialiasing: true; color: "black" } }
                MultiEffect { anchors.fill: parent; source: picImg; visible: picImg.status === Image.Ready
                    maskEnabled: true; maskSource: picMask; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }
            }
        }
        MbDot { visible: card.bleed && card.lit; tone: "bad"; x: disc.x + disc.width - 6; y: disc.y + 1 }
        // T-0218: a notice is told by the Board's line: who sent it, the wine line, and when. The time the card has left is
        // told ON that line, wine into copper like everything that fills, and runs back towards the name; so the card has
        // one line, and no bright one along its foot. A card that waits (urgent, or a task that runs) shows the line alone.
        Item {
            id: headLine
            visible: card.bleed
            x: textCol.x; y: card.padT
            width: Math.max(0, card.width - x - card.padR); height: Theme.lhLabel
            readonly property int midY: Math.round(height / 2)
            readonly property int from: who.visible ? Math.ceil(who.width) + Theme.s4 : 0
            readonly property int to: Math.max(from, Math.floor(width - Math.max(stamp.text === "" ? 0 : stamp.width, card.closeSize) - Theme.s4))
            MbT { id: who; visible: text !== ""; text: card.appName; px: 10.5; tone: 1; track: 0.13; caps: true; font.weight: Font.DemiBold
                // a name of any usual length stands whole; a very long one gives way, so the line can still tell the time that is left
                width: Math.min(Math.ceil(implicitWidth), Math.round((headLine.width - stamp.width) * 0.6)); elide: Text.ElideRight
                y: Math.round((headLine.height - height) / 2) }
            Rectangle { x: headLine.from; y: headLine.midY; width: headLine.to - headLine.from; height: Theme.hair
                color: card.lit ? Theme.soften(Theme.lmBad, 0.75) : Theme.soften(Theme.wineLine, Theme.boardLineA) }
            Rectangle {
                visible: card.showDwell && !card.lit && !card.hasProgress
                x: headLine.from; y: headLine.midY - 0.5; height: 2; radius: 1; antialiasing: true
                width: Math.max(0, (headLine.to - headLine.from) * card._dwell)
                opacity: card._hold ? 1 : 0.85
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                    GradientStop { position: 0.6; color: Theme.wineGraph }
                    GradientStop { position: 1; color: Theme.meterCopper } }
            }
            MbT {
                id: stamp
                px: 10.5; tone: 3; track: 0.02
                anchors.right: parent.right
                y: Math.round((headLine.height - height) / 2)
                opacity: card.hovered ? 0 : 1
                Behavior on opacity { enabled: Theme.mbHoverMs > 0; NumberAnimation { duration: Theme.mbHoverMs } }
                text: card.at > 0 ? Qt.formatTime(new Date(card.at), "h:mm AP") : ""
            }
        }
        // the share of a running task, as a figure: it keeps the width of "100", so nothing beside it moves as it counts
        Item {
            id: share
            visible: card.counted
            anchors.right: parent.right; anchors.rightMargin: card.padR
            y: textCol.y + 1
            width: card.counted ? Math.ceil(shareWide.advanceWidth) + pct.width + Theme.s2 : 0; height: 34
            TextMetrics { id: shareWide; font: shareN.font; text: "100" }
            MbT { id: shareN; px: 30; tone: 0; track: -0.02; font.weight: Font.ExtraLight; text: String(Math.round(100 * Math.min(1, Math.max(0, card.progress))))
                anchors.right: pct.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter }
            MbT { id: pct; px: 12; tone: 2; text: "%"; anchors.right: parent.right; anchors.baseline: shareN.baseline }
        }
        IconChip { mx: Theme.mx; matte: true;
            id: plate
            visible: card.plateUp && !card.bleed
            x: card.padL
            y: card.padT
            size: card.plateSize
            inset: 0
            source: card.iconSrc
            logoPx: Theme.s7
        }

        // ── title, body, buttons ─────────────────────────────────────────────────────────
        Column {
            id: textCol
            x: card.bleed ? card.padL + (card.pic ? card.picW : 34) + Theme.s5 : card.plateUp ? card.padL + card.plateSize + Theme.s4 : card.padL
            y: card.bleed ? headLine.y + headLine.height + Theme.s2 : card.padT
            // the close mark's column is kept clear on every line, so nothing jumps when it appears. Under the black glass
            // the mark stands in the head line, where the time was, and the words have the whole width
            width: card.width - x - card.padR - (card.bleed ? 0 : card.closeSize - Theme.s2)
            readonly property int wordsW: width - (card.counted ? share.width + Theme.s5 : 0)
            spacing: Theme.s2

            Text { textFormat: Text.PlainText;
                id: title
                width: textCol.wordsW
                text: card.summary
                color: card.bleed ? Theme.mbW : Theme.swText
                font.family: Theme.fUi
                font.pixelSize: card.bleed ? Theme.typePx(14) : Theme.tHead
                font.weight: Font.DemiBold
                wrapMode: card.bleed ? Text.Wrap : Text.NoWrap        // T-0218: a long title takes a second line before it is cut
                maximumLineCount: card.bleed ? 2 : 1
                elide: Text.ElideRight
                renderType: Theme.textCrisp
            }
            Text { textFormat: Text.PlainText;
                width: textCol.wordsW
                visible: card.body !== ""
                text: card.body
                color: Theme.swBody
                font.family: Theme.fUi
                font.pixelSize: Theme.tBody
                // Wrap, not WordWrap: a body with no spaces (a 10 000-character token) breaks anywhere
                // instead of running past the card's edge (Q-039f D1-g)
                wrapMode: Text.Wrap
                maximumLineCount: card.expanded ? 14 : 3
                elide: Text.ElideRight
                renderType: Theme.textCrisp
                // the same text, unclamped and unseen: it says whether a click can show more (E3)
                Text { renderType: Theme.textCrisp; textFormat: Text.PlainText;
                    id: bodyFull
                    visible: false
                    width: parent.width
                    text: card.body
                    wrapMode: Text.Wrap
                    font: parent.font
                }
            }
            Text { textFormat: Text.PlainText;
                id: moreLink
                visible: bodyFull.lineCount > 3
                text: card.expanded ? qsTr("Show less") : qsTr("Show more")
                color: card.bleed ? Theme.mbT2 : Theme.accInk
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                renderType: Theme.textCrisp
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Theme.s2
                    cursorShape: Qt.PointingHandCursor
                    acceptedButtons: Qt.LeftButton
                    onClicked: card.expanded = !card.expanded
                }
            }
            // the progress bar of a task card: the backend's own share, or a sweeping stripe when it has none
            MbBar {
                visible: card.bleed && card.hasProgress
                width: parent.width; height: card.bleed && card.hasProgress ? 6 : 0
                trackH: 4; value: Math.max(0, card.progress); meter: true        // T-0185: a download or an update: the one meter fill
                // T-0218: busy, and nobody knows how far along: a stretch of the same light walks the bar and claims no share.
                // Under Reduce motion it stands in the middle
                Rectangle {
                    id: walk
                    visible: card.bleed && card.hasProgress && card.progress < 0
                    readonly property real room: parent.width - width
                    property real at: 0.5
                    x: Math.round(walk.room * walk.at); y: 1; width: Math.round(parent.width * 0.3); height: 4; radius: 2; antialiasing: true
                    gradient: Gradient { orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.soften(Theme.wineLine, 0) }
                        GradientStop { position: 0.5; color: Theme.meterCopper }
                        GradientStop { position: 1; color: Theme.soften(Theme.wineLine, 0) } }
                    SequentialAnimation on at {
                        running: walk.visible && !card.still
                        loops: Animation.Infinite
                        NumberAnimation { from: 0; to: 1; duration: 1400; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1; to: 0; duration: 1400; easing.type: Easing.InOutSine }
                    }
                }
            }
            Loader { active: card.hasProgress && !card.bleed; visible: active; width: parent.width; height: card.hasProgress && !card.bleed ? 6 : 0
                sourceComponent: Item {
                    id: progBar
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 4; radius: 2
                        color: Theme.rose ? "transparent" : Theme.soften(Theme.washDim, Theme.aWash)
                        RoseGroove { mx: Theme.mx; visible: Theme.rose; anchors.fill: parent; slider: true
                            fillW: card.progress >= 0 && card.progress < 1 ? Math.round(progFill.width) : 0 }
                        Rectangle {
                            id: progFill
                            opacity: Theme.rose && card.progress < 1 ? 0 : 1
                            height: parent.height; radius: 2
                            visible: card.progress >= 0
                            width: parent.width * Math.max(0.02, Math.min(1, card.progress))
                            color: card.progress >= 1 ? Theme.okMi : Theme.weave
                            Behavior on width { NumberAnimation { duration: card.ms(Theme.durQuick) } }
                        }
                        Rectangle {
                            id: progSweep
                            visible: card.progress < 0 && card.progress > -1.5
                            height: parent.height; radius: 2; width: Math.round(parent.width * 0.3)
                            color: Theme.weave
                            gradient: Theme.rose ? sweepRamp : null
                            Gradient { id: sweepRamp; orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.roseCobalt }
                                GradientStop { position: 0.55; color: Theme.roseViolet }
                                GradientStop { position: 1.0; color: Theme.weaveGlow } }
                            SequentialAnimation on x {
                                running: progSweep.visible && !card.still
                                loops: Animation.Infinite
                                NumberAnimation { from: 0; to: progBar.width * 0.7; duration: 900; easing.type: Easing.InOutSine }
                                NumberAnimation { from: progBar.width * 0.7; to: 0; duration: 900; easing.type: Easing.InOutSine }
                            }
                        }
                    }
                } }
            // inline reply: a Reply pill opens a one-line field; Enter or Send answers the sender
            Item {
                width: parent.width
                height: card.replyable ? (card.replyOpen ? Theme.instBtnHSm + Theme.s2 : Theme.instBtnHSm + Theme.s2) : 0
                visible: card.replyable
                MbButton { visible: card.bleed && !card.replyOpen; y: Theme.s2; width: implicitWidth; height: Theme.instBtnHSm; text: qsTr("Reply")
                    onClicked: { card.replyOpen = true; Qt.callLater(function () { replyInput.forceActiveFocus(); }); } }
                RoseFace {
                    hot: replyMa.containsMouse; pressed: replyMa.pressed
                    visible: !card.replyOpen && !card.bleed
                    y: Theme.s2
                    width: replyLbl.implicitWidth + Theme.s5 * 2; height: Theme.instBtnHSm
                    radius: Theme.r1
                    color: Theme.soften(Theme.washDim, Theme.aWash)
                    border.width: 1
                    border.color: Theme.soften(Theme.seamInk, Theme.aStrong)
                    Text { textFormat: Text.PlainText; id: replyLbl; anchors.centerIn: parent; text: qsTr("Reply"); color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                    MouseArea { id: replyMa; hoverEnabled: Theme.rose; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton
                        onClicked: { card.replyOpen = true; Qt.callLater(function () { replyInput.forceActiveFocus(); }); } }
                }
                Row {
                    visible: card.replyOpen
                    y: Theme.s2
                    spacing: card.bleed ? Theme.s5 : Theme.s3        // the field's ring stands outside it
                    // T-0218: the field's two faces stand BEHIND the words. The words used to stand inside the other looks' face,
                    // which is not shown under the black glass, so there the box opened and nothing could be typed into it
                    Item {
                        width: textCol.width - (card.bleed ? sendBtn.width + Theme.s5 : sendPill.width + Theme.s3); height: Theme.instBtnHSm
                        HoverHandler { id: replyHov }
                        MbPool { visible: card.bleed; anchors.fill: parent; kind: "deep"; radius: 8; focused: replyInput.activeFocus; feather: Theme.mbRow
                            FieldRim { visible: !replyInput.activeFocus; radius: 8; hot: replyHov.hovered }   // field-rest-edge-1212
                        }
                        RoseFace {
                            visible: !card.bleed
                            anchors.fill: parent
                            carved: true; small: true; sink: false; spillA: 0; rimFloor: 0.34; litHover: 0; hot: replyInput.activeFocus; edgeInk: replyInput.activeFocus ? Theme.ringInk : "transparent"
                            radius: Theme.r1
                            color: Theme.soften(Theme.void_, 0.6)
                            border.width: 1
                            border.color: Theme.soften(replyInput.activeFocus ? Theme.accInk : Theme.seamInk, replyInput.activeFocus ? 0.85 : 0.5)
                        }
                        TextInput {
                            id: replyInput
                            anchors.fill: parent
                            anchors.leftMargin: Theme.s4; anchors.rightMargin: Theme.s4
                            verticalAlignment: TextInput.AlignVCenter
                            color: card.bleed ? Theme.mbW : Theme.swText
                            font.family: Theme.fUi; font.pixelSize: card.bleed ? Theme.tLabel : Theme.tCaption
                            renderType: Theme.textCrisp
                            clip: true
                            selectByMouse: true
                            Keys.onReturnPressed: { if (text.trim().length) card.replySent(text.trim()); }
                            Keys.onEnterPressed: { if (text.trim().length) card.replySent(text.trim()); }
                            Keys.onEscapePressed: { text = ""; card.replyOpen = false; }
                            Text { textFormat: Text.PlainText; anchors.verticalCenter: parent.verticalCenter; visible: !parent.text.length; text: card.replyHint.length ? card.replyHint : qsTr("Type a reply…"); color: card.bleed ? Theme.mbT3 : Theme.swLabel; font: parent.font; renderType: Theme.textCrisp }
                        }
                    }
                    MbButton { id: sendBtn; visible: card.bleed; primary: replyInput.text.trim().length > 0; enabled2: replyInput.text.trim().length > 0; text: qsTr("Send"); height: Theme.instBtnHSm
                        onClicked: if (replyInput.text.trim().length) card.replySent(replyInput.text.trim()) }
                    RoseFace {
                        id: sendPill
                        visible: !card.bleed
                        on: replyInput.text.trim().length > 0; hot: sendMa.containsMouse; pressed: sendMa.pressed
                        width: sendLbl.implicitWidth + Theme.s5 * 2; height: Theme.instBtnHSm
                        radius: Theme.r1
                        color: Theme.soften(Theme.accFill, replyInput.text.trim().length ? 0.55 : 0.15)
                        border.width: 1
                        border.color: Theme.soften(Theme.seamInk, Theme.aStrong)
                        Text { textFormat: Text.PlainText; id: sendLbl; anchors.centerIn: parent; text: qsTr("Send"); color: Theme.rose && !replyInput.text.trim().length ? Theme.swLabel : Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                        MouseArea { id: sendMa; hoverEnabled: Theme.rose; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; acceptedButtons: Qt.LeftButton
                            onClicked: if (replyInput.text.trim().length) card.replySent(replyInput.text.trim()) }
                    }
                }
            }
            // the notification's own actions, in the approved pill-button family (SetButton, small)
            Item {
                width: parent.width
                height: card.actions.length > 0 ? Theme.s2 + btnRow.height : 0
                visible: card.actions.length > 0
                // T-0218: every button has the width its words need, and one that finds no room stands in a second row. Until
                // now three buttons shared one row and the words were cut ("Dis...")
                Flow {
                    id: btnRow
                    y: Theme.s2
                    width: parent.width
                    spacing: card.bleed ? Theme.s3 : Theme.s4
                    Repeater {
                        id: btnRep
                        model: card.actions
                        delegate: Item {
                            id: btn
                            required property var modelData
                            required property int index
                            width: Math.min(textCol.width, Math.ceil(lbl.implicitWidth) + Theme.s5 * 2)
                            height: Theme.instBtnHSm
                            MbButton {
                                visible: card.bleed
                                anchors.fill: parent
                                text: String(btn.modelData && btn.modelData.text ? btn.modelData.text : "")
                                primary: btn.index === 0 && !card.hasProgress        // T-0218: what stops a running task is not the card's first wish
                                onClicked: card.actionTriggered(btn.index)
                            }
                            Loader { active: !card.bleed; visible: active; anchors.fill: parent
                                sourceComponent: RoseFace {
                                    hot: btnArea.containsMouse; pressed: btnArea.pressed
                                    radius: Theme.r1
                                    color: Theme.soften(Theme.washDim, Theme.aWash)
                                    border.width: 1
                                    border.color: Theme.soften(Theme.seamInk, Theme.aStrong)
                                } }
                            // hover = soft wash + fine sheen over Theme.durHover; press dims (the shared HoverWash)
                            Loader { active: !Theme.rose && !card.bleed; visible: active; anchors.fill: parent
                                sourceComponent: HoverWash {
                                    radius: Theme.r1
                                    hovered: btnArea.containsMouse
                                    pressed: btnArea.pressed
                                } }
                            Text { textFormat: Text.PlainText;
                                id: lbl
                                visible: !card.bleed
                                anchors.centerIn: parent
                                width: Math.min(implicitWidth, btn.width - Theme.s5 * 2)
                                text: String(btn.modelData && btn.modelData.text ? btn.modelData.text : "")
                                color: Theme.swText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                                renderType: Theme.textCrisp
                            }
                            MouseArea {
                                id: btnArea
                                visible: !card.bleed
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
            x: card.width - card.closeSize - (card.bleed ? card.padR - Theme.s2 : Theme.s4)
            // centred on the title line; under the black glass on the head line, in the place of the time
            y: card.bleed ? headLine.y + Math.round((headLine.height - card.closeSize) / 2) : Math.round(textCol.y + title.implicitHeight / 2 - card.closeSize / 2)
            width: card.closeSize
            height: card.closeSize
            opacity: card.hovered ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: card.ms(Theme.durQuick) } }
            MbPool { visible: card.bleed; anchors.fill: parent; kind: "none"; radius: width / 2; hover: closeArea.containsMouse; feather: Theme.mbRow }
            Loader { active: !card.bleed; visible: active; anchors.fill: parent
                sourceComponent: RoseFace {
                    asRow: true; roseRadius: width / 2; hot: closeArea.containsMouse; pressed: closeArea.pressed
                    radius: width / 2
                    color: Theme.soften(Theme.swLabel, closeArea.containsMouse ? Theme.aRim : 0)
                } }
            SetGlyph { mx: Theme.mx
                anchors.centerIn: parent
                name: "x"
                size: 16
                color: card.bleed ? (closeArea.containsMouse ? Theme.mbW : Theme.mbT2) : closeArea.containsMouse ? Theme.swBase : Theme.swLabel
            }
            MouseArea {
                id: closeArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                acceptedButtons: Qt.LeftButton
                onClicked: card.closeRequested("close")
            }
            KitTip { mx: Theme.mx; hovered: closeArea.containsMouse; text: qsTr("Dismiss"); alignEnd: true }
        }
    }

    // for the harness test: the button and close items, by index
    function buttonAt(i) { return btnRep.itemAt(i) }
    readonly property Item closeItem: closeMark
}
