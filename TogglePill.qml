// Nyxus Suxyn — a quick-settings toggle.
//
// HORIZON §4.3/§4.4: on is not "filled with the accent colour", it is LIT —
// the Pane's rim goes to full sweep intensity and the body warms slightly.
// Off is the same object with the light turned down. One state, one physical
// difference, no second design.
//
// 2026-08-05: that rule was right and the execution was too quiet to read.
// A lit pill differed from a dark one by a rim and a slightly bluer fill, so
// a grid of six of them looked like six identical dark rectangles and you had
// to read the word "On" under each label to know the state of your own
// machine. Now an active toggle also POOLS LIGHT under itself and carries a
// wash in the body — the same treatment the dock icons and the pinned tiles
// get, so "this thing is live" looks the same everywhere in the build. Still
// no flat accent fill anywhere.
//
// 2026-08-19 · KEY PLACES ONLY (owner). Chrome is glacier/ice, not rose:
// glacier[0] `#7fe8ff` on focus/hover, glacier[5] `#b7e6f2` on active.
// Owner 19:10: drop rose — magenta+teal on the same chip mixed muddy olive.
// Swirls stay on their own layer. `tone` stays on the API; it does not paint.
import QtQuick
import QtQuick.Layouts

Item {
    id: pill
    property string label: ""
    property string sub: ""
    property string icon: ""
    property bool active: false
    // Kept for callers (SidePanel still passes a sweep position). Chrome
    // no longer follows it — owner 2026-08-19: colour in key places only,
    // glacier/ice, not a different hue per pill.
    property real tone: 0.35
    signal toggled
    // r2 2026-11-27 · three opt-in extras; with all three left at their defaults the pill
    // is exactly what it was.
    //   more     a chevron zone on the right: tapping it emits moreTapped (open the list)
    //            while the rest of the pill still toggles. Wi-Fi and Bluetooth use it.
    //   bare     no icon cell, so a short pill has room for its whole word (power profile).
    //   editMark "" | "shown" | "hidden": the Quick section's edit mode. The pill stops
    //            toggling and shows whether it is on the panel.
    property bool more: false
    signal moreTapped
    property bool bare: false
    property string editMark: ""
    readonly property int moreW: 30

    // TRK-2401 · the 2026-08-22 mockup draws `.tpill` at h56 / r14, two lines
    // of 12 + 10 on a 12 px inset. It was 62 with 10 + 9 type, which is why a
    // grid of them read as captions rather than as controls. The Pool sits in
    // the bottom 4, so the Pane is 52 and the two text lines (12 * 1.2 +
    // 10 * 1.2 = 27) clear it with room on both sides.
    Layout.fillWidth: true
    Layout.preferredHeight: 56
    opacity: pill.enabled ? 1.0 : 0.4

    readonly property color markOn: Theme.stateLayer[5]
    readonly property color markFocus: Theme.stateLayer[0]
    // TRK-3045 — 4 px sheen only: glacier peak toward swirl teal glow.
    // Mix at the call site. Both args are already `property color`.
    readonly property color swirlPeak: Theme.mix(Theme.tokenAccentPeak, Theme.tealGlow, 0.30)

    Pool {
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width
        height: 22
        tone: pill.active ? pill.markOn : pill.markFocus
        focusRatio: 0.55
        strength: !pill.enabled ? 0
                : (tap.pressed ? 1.0
                : (pill.active ? 0.8 : (hov.hovered ? 0.3 : 0)))
    }

    // the pill is a flat inset (decision #96): it sits inside the glass flyout. The Pool below stays (state glow).
    FlatInset {
        anchors.fill: parent
        anchors.bottomMargin: 4
        radius: Theme.r2
        shadow: false
        checked: pill.active
        hot: hov.hovered && pill.enabled
        pressed: tap.pressed

        // Settings Home tiles: lift the chip, never Item.scale.
        transform: Translate {
            y: hov.hovered && pill.enabled ? -2 : 0
            Behavior on y {
                NumberAnimation {
                    duration: Theme.durQuick
                    easing.type: Easing.Bezier
                    easing.bezierCurve: Theme.curveRise
                }
            }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s5
            anchors.rightMargin: Theme.s5
            spacing: Theme.s4

            // TRK-2407 — the mockup is explicit: `.tpill .ic{flex:0 0 auto}`.
            // The icon never gives up width; the LABEL is what elides. This
            // had no width hint at all, so it took its implicit size and the
            // layout was free to squeeze it once the label went from 10 to
            // the mockup's 12 (TRK-2401) and "Do Not Disturb" stopped fitting
            // a 148 px half-pill. A floor plus a centred alignment is the
            // 20 px column the mockup draws.
            Text {
                renderType: Theme.textCrisp
                Layout.preferredWidth: Theme.s7
                Layout.minimumWidth: Theme.s7
                visible: !pill.bare
                horizontalAlignment: Text.AlignHCenter
                text: pill.icon
                font.family: Theme.fIcon
                font.weight: Font.Black
                font.pixelSize: Theme.tHead
                color: pill.active || hov.hovered || tap.pressed ? pill.markFocus : Theme.textMuted
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: pill.label
                    color: pill.active ? Theme.text : Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel      // TRK-2401 — mockup `.tt` 12
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: pill.sub
                    visible: pill.sub.length > 0
                    color: Theme.textDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption    // TRK-2401 — mockup `.ss` 10
                    elide: Text.ElideRight
                }
            }
            // The chevron zone: a hairline and a small arrow. Its own tap, below.
            Item {
                visible: pill.more && pill.editMark === ""
                Layout.preferredWidth: pill.moreW - Theme.s5
                Layout.fillHeight: true
                Rectangle {
                    x: -Theme.s3
                    anchors.verticalCenter: parent.verticalCenter
                    width: 1
                    height: 22
                    color: Theme.soften(pill.markFocus, moreHov.hovered ? 0.55 : 0.22)
                }
                Text {
                    renderType: Theme.textCrisp
                    anchors.centerIn: parent
                    text: "\uf054"
                    font.family: Theme.fIcon
                    font.weight: Font.Black
                    font.pixelSize: Theme.tCaption
                    color: moreHov.hovered || moreTap.pressed ? pill.markFocus : Theme.textDim
                    opacity: moreTap.pressed ? 0.6 : 1.0
                }
            }
            Text {
                renderType: Theme.textCrisp
                visible: pill.editMark !== ""
                text: pill.editMark === "hidden" ? "\uf070" : "\uf06e"
                font.family: Theme.fIcon
                font.weight: Font.Black
                font.pixelSize: Theme.tLabel
                color: pill.editMark === "hidden" ? Theme.textDim : pill.markFocus
            }
        }
    }
    // Right-hand zone of a `more` pill. Declared after the Pane so it sits above the
    // pill's own TapHandler in the event order and takes the tap first.
    Item {
        visible: pill.more && pill.enabled && pill.editMark === ""
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        anchors.bottomMargin: 4
        width: pill.moreW
        HoverHandler { id: moreHov; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: moreTap
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: pill.moreTapped()
        }
    }

    HoverHandler { id: hov; enabled: pill.enabled; cursorShape: Qt.PointingHandCursor }
    // The press IGNITES the paint, which is the owner's original ask read
    // literally: "so when you press it the swirls activate". `ignite()`
    // replays the intro and drops paint in the middle — a chip that has been
    // asleep has nothing in it for a lone drop to fold against.
    TapHandler {
        id: tap
        enabled: pill.enabled
        onTapped: function (pt) {
            // the chevron zone has its own handler; do not also toggle
            if (pill.more && pill.editMark === "" && pt.position.x >= pill.width - pill.moreW)
                return;
            pill.toggled();
        }
    }

    activeFocusOnTab: pill.enabled
    Accessible.role: Accessible.Button
    Accessible.name: pill.label
    Accessible.description: pill.sub
    Accessible.checkable: true
    Accessible.checked: pill.active
    Accessible.focusable: true
    Accessible.onPressAction: pill.toggled()
    Keys.onSpacePressed: pill.toggled()
    Keys.onReturnPressed: pill.toggled()

    // Focus-visible contour hugs the Pane (bottomMargin 4), not the Pool.
    // Interactive rung, 1 px, no area — never glacier[4] as a fill.
    Rectangle {
        anchors.fill: parent
        anchors.bottomMargin: 4
        color: "transparent"
        visible: pill.activeFocus && pill.enabled
        border.width: 1
        border.color: Theme.soften(pill.markFocus, 0.55)
        radius: Theme.r2
    }
}
