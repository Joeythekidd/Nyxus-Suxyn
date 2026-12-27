// Nyxus Suxyn — the Gauge's vitals, drawn rather than borrowed.
//
// These were Font Awesome codepoints. Two of the three rendered as empty
// boxes the moment the preview machine had a different Font Awesome major
// than the ISO, which is a broken-looking taskbar caused by a packaging
// detail — exactly the class of defect this build keeps paying for. So the
// three indicators that are always on screen are ours: vector shapes on the
// Theme's colours, with no font dependency at all.
//
// 2026-12-23 (T-0133): on the ice look Wi-Fi, Bluetooth, volume, brightness and the battery are the nyxus-4k theme's
// one-colour twins, filled in this bar's own ink (`tone`, the danger and charging colours it already had), so no new
// colour comes onto the glass. They are drawn by the same kind of node as before (a Shape), in the same boxes: the row
// is as wide as it was and nothing beside it moves. What each sign shows:
//   Wi-Fi      switched off: the fan dimmed under a slash. On with nothing joined (so also a computer on a cable, or one
//              with no adapter): the fan dimmed and a cross. Joined: the dot and one arc per step of strength (four
//              steps: under 30 %, 30, 55, 78), the arcs not reached dimmed.
//   Bluetooth  the rune; off, the rune dimmed under a slash.
//   volume     the speaker with one, two or three waves lit (under 34 %, under 67 %, above); muted, the speaker dimmed
//              under a slash.
//   battery    the level bar in ten steps of 10 %, always the step AT OR UNDER the charge: 99 % is drawn as 90, 39 % as
//              30, and under 10 % the body is empty with its mark. It is a picture of the level in steps, not a gauge of
//              it: the exact number is in the Control Center, and beside the sign at 30 % and under. While it charges
//              the bar stays at full strength and a bolt joins it, never on the bar's end: from 50 % it is cut out of
//              the middle of the bar, under that it stands in ink beside the bar. All in the charging colour; red at
//              15 % and under when off the cable.
// 2026-12-23 (T-0165): the same five signs now come in the theme's own colours, made stronger, from the one table and
// the one painter in LookIcons (`LookIcons.Sign`, also what the Control Center and the volume pop-up draw). Which
// drawing stands for which state is as written above; the state is still told by the drawing (slash, cross, arcs,
// level, bolt), never by the colour alone. With "White app icons" on they are the one-colour twins in the bar's ink,
// as T-0133 left them. `lit` is the bar's hover: the tones a step toward white, no effect and no extra node.
// The crescent of Do not disturb keeps its own sign: the theme draws a struck bell for that, a different picture.
// On the Magma look LookIcons hands out no twin (Magma is as it was before T-0133): each sign's house drawing, the
// line glyphs this row always had, is still in its box below and is the one shown there. The two are switched by
// opacity, never by `visible` and never by a Loader, so the bar's mirror (a hidden capture) follows a change of look.
import QtQuick
import QtQuick.Shapes
import Quickshell.Io

Row {
    id: vitals

    property real iconSize: 16
    property color tone: Theme.swBody
    property color toneDim: Theme.keepTextLabel      // the house drawings' ink for a part that is off (Magma)
    readonly property bool house: Theme.lookMagma     // the house line glyphs, as before T-0133; else the nyxus-4k signs
    property bool lit: false                          // the pointer is on the gauge: a sign in colour answers by its tones

    spacing: Theme.s5

    // the network this machine is on now (null when none): its strength is the Wi-Fi sign's picture
    readonly property var wifiNow: {
        const a = Sys.wifiNetworks || [];
        for (let i = 0; i < a.length; i++) if (a[i] && a[i].connected) return a[i];
        return null;
    }

    // Short tooltip request: the bar shows it with the dock caption.
    signal hint(string text, var item)

    // Do-not-disturb is on: a small crescent, so a silent laptop is never a
    // mystery. Zero width while it is off (never `visible`, see TRK-4152).
    Item {
        id: dnd
        readonly property bool on: Sys.dnd
        opacity: on ? 1 : 0
        width: on ? vitals.iconSize : 0
        height: vitals.iconSize
        Behavior on opacity { NumberAnimation { duration: Theme.durQuick } }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            text: Sys.gameMode ? "\uf11b" : "\uf186"      // gamepad while Game mode holds it, else the crescent
            font.family: Theme.fIcon
            font.pixelSize: Theme.typePx(13)
            color: Theme.keepLookHot
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(Sys.modeHold ? qsTr("%1 is on · notifications wait").arg(Sys.modeLabel) : qsTr("Do not disturb is on"), dnd) }
        TapHandler { onTapped: Bus.openFlyoutAt("notifications") }
    }

    // ── Wi-Fi ────────────────────────────────────────────────────────
    // ── 2026-11-20 · BRIGHTNESS, IN THE GAUGE ────────────────────────────
    // Owner: "can we add something ... where those small icons are on my
    // taskbar on the bottom right for screen dimming." A sun in the same
    // 1.5 px line language as Wi-Fi/Bluetooth. Scroll = ±5 % through
    // `nyxus-brightness` (the one writer the OSD and SidePanel already use,
    // so the OSD meter answers by itself via its udev watch). Tap = the
    // flyout at its brightness slider. Hidden on a machine with no
    // controllable backlight (probe fails), so it never offers a dead control.
    Item {
        id: sun
        property bool present: false
        opacity: present ? 1 : 0
        width: present ? vitals.iconSize : 0
        height: vitals.iconSize
        readonly property color c: vitals.tone

        Process {
            id: sunProbe
            command: ["nyxus-brightness", "get"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: sun.present = !isNaN(parseInt(this.text.trim()))
            }
        }
        Process {
            id: sunStep
            property int delta: 0
            command: ["sh", "-c",
                "v=$(nyxus-brightness get) || exit 0; n=$((v + " + sunStep.delta + "));"
                + " [ $n -lt 1 ] && n=1; [ $n -gt 100 ] && n=100; nyxus-brightness set $n"]
        }

        LookIcons.Sign { box: vitals.iconSize; name: "display-brightness"; ink: sun.c; lit: vitals.lit }
        Shape {      // Magma: the house sun
            anchors.fill: parent
            opacity: vitals.house ? 1 : 0
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: sun.c
                strokeWidth: 1.5
                fillColor: "transparent"
                PathAngleArc {
                    centerX: vitals.iconSize / 2; centerY: vitals.iconSize / 2
                    radiusX: 3.2; radiusY: 3.2
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                strokeColor: sun.c
                strokeWidth: 1.5
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                startX: 8;     startY: 2.6;  PathLine { x: 8;     y: 0.8 }
                PathMove { x: 8;     y: 13.4 } PathLine { x: 8;     y: 15.2 }
                PathMove { x: 2.6;   y: 8 }    PathLine { x: 0.8;   y: 8 }
                PathMove { x: 13.4;  y: 8 }    PathLine { x: 15.2;  y: 8 }
                PathMove { x: 4.18;  y: 4.18 } PathLine { x: 2.91;  y: 2.91 }
                PathMove { x: 11.82; y: 11.82 } PathLine { x: 13.09; y: 13.09 }
                PathMove { x: 11.82; y: 4.18 } PathLine { x: 13.09; y: 2.91 }
                PathMove { x: 4.18;  y: 11.82 } PathLine { x: 2.91;  y: 13.09 }
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Brightness (scroll to change)"), sun) }
        TapHandler { onTapped: Bus.openFlyoutAt("brightness") }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => {
                if (!sun.present || sunStep.running) return;
                sunStep.delta = event.angleDelta.y > 0 ? 5 : -5;
                sunStep.running = true;
            }
        }
    }

    Item {
        id: wifi
        width: vitals.iconSize
        height: vitals.iconSize
        // T-0133: full ink in every state. The twin itself dims what is off (the arcs, the rune) and strikes it at full
        // strength; the dim ink on top of that made "off" too faint to read at this size (rendered 2026-12-23).
        readonly property color c: vitals.tone
        readonly property color cHouse: Sys.wifiOn ? vitals.tone : vitals.toneDim

        // off (struck) / on with nothing joined (a cross) / the strength of the network it is on
        LookIcons.Sign { box: vitals.iconSize; name: LookIcons.wifiName(Sys.wifiOn, vitals.wifiNow !== null, Sys.wifiPct(vitals.wifiNow)); ink: wifi.c; lit: vitals.lit }
        Item {      // Magma: the house fan (two arcs and the dot, struck when off)
            anchors.fill: parent
            opacity: vitals.house ? 1 : 0
            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: wifi.cHouse
                    strokeWidth: 1.6
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: vitals.iconSize / 2
                        centerY: vitals.iconSize - 2
                        radiusX: 7
                        radiusY: 7
                        startAngle: -145
                        sweepAngle: 110
                    }
                }
                ShapePath {
                    strokeColor: wifi.cHouse
                    strokeWidth: 1.6
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: vitals.iconSize / 2
                        centerY: vitals.iconSize - 2
                        radiusX: 4.2
                        radiusY: 4.2
                        startAngle: -140
                        sweepAngle: 100
                    }
                }
            }
            Rectangle {
                width: 2.6
                height: 2.6
                radius: 1.3
                color: wifi.cHouse
                x: (parent.width - width) / 2
                y: parent.height - 3.2
            }
            Rectangle {
                visible: !Sys.wifiOn
                width: parent.width * 1.15
                height: 1.4
                radius: 0.7
                color: Theme.keepTextLabel
                x: -1
                y: parent.height / 2
                transformOrigin: Item.Center
                rotation: -38
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Wi-Fi"), wifi) }
        TapHandler { onTapped: Bus.openFlyoutAt("wifi") }
    }

    // ── Bluetooth ────────────────────────────────────────────────────
    Item {
        id: bt
        // ⚠ PRESENCE IS WIDTH AND OPACITY HERE, NEVER `visible` — TRK-4152.
        // See the note above `batt` for the whole finding; the short version
        // is that a `visible` binding on a child of a Row survives in the bar
        // and collapses inside a Reflection's hidden layer, so gating on it
        // silently deletes this icon from its own mirror.
        readonly property bool present: Sys.btAdapter !== null
        opacity: present ? 1 : 0
        width: present ? vitals.iconSize : 0
        height: vitals.iconSize
        readonly property color c: vitals.tone      // as Wi-Fi: the twin dims the rune and strikes it
        readonly property color cHouse: Sys.btOn ? vitals.tone : vitals.toneDim

        // the rune; off is the same rune dimmed under a slash on its own falling stroke (the twin draws both)
        LookIcons.Sign { box: vitals.iconSize; name: Sys.btOn ? "bluetooth-active" : "bluetooth-disabled"; ink: bt.c; lit: vitals.lit }
        Item {      // Magma: the house rune, struck when off
            anchors.fill: parent
            opacity: vitals.house ? 1 : 0
            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: bt.cHouse
                    strokeWidth: 1.5
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    fillColor: "transparent"
                    startX: 8; startY: 1.8
                    PathLine { x: 12.4; y: 5.4 }
                    PathLine { x: 8; y: 8 }
                    PathLine { x: 12.4; y: 10.6 }
                    PathLine { x: 8; y: 14.2 }
                    PathMove { x: 8; y: 1.8 }
                    PathLine { x: 8; y: 14.2 }
                    PathMove { x: 3.8; y: 5.4 }
                    PathLine { x: 8; y: 8 }
                    PathLine { x: 3.8; y: 10.6 }
                }
            }
            Rectangle {
                visible: !Sys.btOn
                width: parent.width * 1.15
                height: 1.4
                radius: 0.7
                color: Theme.keepTextLabel
                x: -1
                y: parent.height / 2
                transformOrigin: Item.Center
                rotation: -38
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Bluetooth"), bt) }
        TapHandler { onTapped: Bus.openFlyoutAt("bluetooth") }
    }

    // REL-49: BlueZ battery was already visible in Settings, but the bar only
    // said whether Bluetooth existed. Keep the TRK-4152 Row contract: the
    // text collapses by width/opacity so the Reflection copy lays out the
    // same children as the live bar.
    Text {
        renderType: Theme.textCrisp
        id: btPct
        readonly property bool present: Sys.btBarBatteryText !== ""
        opacity: present ? 1 : 0
        width: present ? Math.ceil(btPctMetrics.advanceWidth) : 0
        clip: true
        text: Sys.btBarBatteryText
        height: vitals.iconSize
        verticalAlignment: Text.AlignVCenter
        font.family: Theme.fUi; font.features: ({ "tnum": 1 })
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        color: Sys.btBarBatteryPercent <= 15 ? Theme.dangerMi : vitals.tone

        TextMetrics {
            id: btPctMetrics
            font: btPct.font
            text: btPct.text
        }
    }

    // ── volume ───────────────────────────────────────────────────────
    Item {
        id: vol
        property real acc: 0
        // a touchpad sends many small deltas: 120 = one 5 % step
        function wheelStep(dy) {
            vol.acc += dy;
            while (Math.abs(vol.acc) >= 120) {
                const up = vol.acc > 0;
                vol.acc += up ? -120 : 120;
                Sys.setVolume(Math.round((Sys.volume + (up ? 0.05 : -0.05)) * 100) / 100);
            }
        }
        width: vitals.iconSize
        height: vitals.iconSize
        readonly property color c: vitals.tone      // muted: the twin dims the speaker and strikes it at full ink
        readonly property color cHouse: Sys.muted ? vitals.toneDim : vitals.tone

        // the speaker with one, two or three waves lit (the rest stay, dimmed); muted is the speaker dimmed under a slash
        LookIcons.Sign { box: vitals.iconSize; name: LookIcons.volumeName(Sys.volume, Sys.muted); ink: vol.c; lit: vitals.lit }
        Item {      // Magma: the house speaker (one wave, a second above half volume, a red slash when muted)
            anchors.fill: parent
            opacity: vitals.house ? 1 : 0
            Shape {
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: vol.cHouse
                    strokeColor: "transparent"
                    startX: 2; startY: 6
                    PathLine { x: 5;  y: 6 }
                    PathLine { x: 9;  y: 2.5 }
                    PathLine { x: 9;  y: 13.5 }
                    PathLine { x: 5;  y: 10 }
                    PathLine { x: 2;  y: 10 }
                    PathLine { x: 2;  y: 6 }
                }
                ShapePath {
                    strokeColor: vol.cHouse
                    strokeWidth: 1.5
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: 9
                        centerY: 8
                        radiusX: 3.4
                        radiusY: 3.4
                        startAngle: -52
                        sweepAngle: 104
                    }
                }
                ShapePath {
                    strokeColor: Sys.volume > 0.5 ? vol.cHouse : "transparent"
                    strokeWidth: 1.5
                    capStyle: ShapePath.RoundCap
                    fillColor: "transparent"
                    PathAngleArc {
                        centerX: 9
                        centerY: 8
                        radiusX: 6
                        radiusY: 6
                        startAngle: -48
                        sweepAngle: 96
                    }
                }
            }
            Rectangle {
                visible: Sys.muted
                width: parent.width * 1.15
                height: 1.4
                radius: 0.7
                color: Theme.dangerMi
                x: -1
                y: parent.height / 2
                transformOrigin: Item.Center
                rotation: -38
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(Sys.muted ? qsTr("Sound (muted)") : qsTr("Sound (scroll for volume, middle-click mutes)"), vol) }
        TapHandler { onTapped: Bus.openFlyoutAt("sound") }
        // Middle-click = mute, wheel = volume in 5 % steps. The OSD answers
        // by itself: it watches Sys.volume / Sys.muted.
        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: Sys.toggleMute()
        }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: (event) => vol.wheelStep(event.angleDelta.y)
        }
    }

    // ── battery · on ice the theme's sign in ten steps; on Magma the house gauge ──
    //
    // ══ WHY PRESENCE IS NOT `visible` ════════════════════ TRK-4152 · 09-15 ══
    // Owner, with a photograph of the bar: "the two at the end do not have a
    // reflection so we need to fix that please".
    //
    // The two at the end were Bluetooth and this battery, and the reason was
    // not the reflection recipe — it was this Row. Measured on his bar before
    // the fix: the icon band held four glyphs at x = 18, 46, 72, 105, and the
    // mirror band held TWO, at 18 and 46. Not two faint ones. Two, and the
    // second was the SPEAKER — the volume icon sitting under the Bluetooth
    // rune, one whole slot to the left of where it belongs.
    //
    // A reflection that was merely too dark would land in the right column.
    // One that has PACKED has lost items from the layout, and the pattern of
    // which ones it lost is exact: `wifi` and `vol` declare no `visible` at
    // all and both mirrored correctly; `bt` and this battery were the only
    // two children that bound `visible` to a condition, and they were the
    // only two missing. Four for four.
    //
    // `Reflection` draws its copy inside `srcBox`, an Item that is
    // `visible: false` with `layer.enabled: true` — that combination is the
    // whole trick, it renders to a texture while never appearing on screen.
    // But `visible` READS effective visibility, which inside that hidden
    // parent is false, so a child gating itself on `visible` gates itself
    // off, the Row skips it, and everything to its right slides left. The
    // bar was right and its mirror was a different row of icons.
    //
    // So presence is expressed as WIDTH AND OPACITY, and `visible` is never
    // bound. The positioner always sees four children, both copies lay out
    // identically, and a machine with no battery still collapses this to
    // zero width exactly as before.
    Item {
        id: batt
        readonly property bool present: Sys.hasBattery
        opacity: present ? 1 : 0
        width: present ? 25 : 0
        height: vitals.iconSize
        readonly property bool low: Sys.batteryPercent <= 15 && !Sys.batteryCharging
        readonly property color c: low ? Theme.dangerMi
                                 : (Sys.batteryCharging ? Theme.keepOkMi : vitals.tone)

        // The theme's battery is 58 of its 64 units wide: in a 24 px box it is the 22 px gauge that stood here, on the
        // same middle line. The item keeps its 25 px, so the row is as wide as it was.
        LookIcons.Sign { y: (batt.height - height) / 2; box: 24; name: LookIcons.batteryName(Sys.batteryPercent, Sys.batteryCharging); ink: batt.c; lit: vitals.lit }
        Item {      // Magma: the house gauge (its fill is the charge itself, the bolt dark with a lit edge)
            anchors.fill: parent
            opacity: vitals.house ? 1 : 0
            Rectangle {
                id: shell_
                width: 21
                height: 11
                radius: 3.5
                y: (batt.height - height) / 2
                color: "transparent"
                border.width: 1.2
                border.color: Theme.soften(batt.c, 0.55)
                Rectangle {
                    x: 2
                    y: 2
                    height: parent.height - 4
                    width: Math.max(1.5, (parent.width - 4) * Math.min(1, Sys.batteryPercent / 100))
                    radius: 1.8
                    color: batt.c
                    Behavior on width {
                        enabled: vitals.house
                        NumberAnimation {
                            duration: Theme.durBase
                            easing.type: Easing.Bezier
                            easing.bezierCurve: Theme.curveMove
                        }
                    }
                }
            }
            Rectangle {
                x: shell_.width + 1
                y: (batt.height - height) / 2
                width: 2
                height: 4.5
                radius: 1
                color: Theme.soften(batt.c, 0.55)
            }
            Shape {
                visible: Sys.batteryCharging
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: Theme.keepVoid_
                    strokeColor: Theme.keepOkMi
                    strokeWidth: 0.8
                    startX: 11.5; startY: 2.5
                    PathLine { x: 8.0;  y: 8.4 }
                    PathLine { x: 10.4; y: 8.4 }
                    PathLine { x: 9.2;  y: 13.5 }
                    PathLine { x: 13.0; y: 7.2 }
                    PathLine { x: 10.6; y: 7.2 }
                    PathLine { x: 11.5; y: 2.5 }
                }
            }
        }

        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Battery"), batt) }
        TapHandler { onTapped: Bus.openFlyoutAt("battery") }
    }

    // The number only when the number matters. A percentage on screen all day
    // is noise; a percentage under 30 is information.
    //
    // Width and opacity, not `visible`, for the same reason as the two icons
    // above (TRK-4152) — this one appears and disappears with the charge, so
    // if it gated on `visible` the mirror would shift by the width of "29%"
    // at exactly the moment the owner is most likely to be looking at it.
    //
    // TRK-4214: shell.log still caught two loops on `width` because a Text's
    // implicitWidth is part of the same layout pass that consumes width. The
    // Row contract stays width+opacity; the measurement moves to TextMetrics,
    // which has no dependency on this Text item's own width.
    Text {
        renderType: Theme.textCrisp
        id: batteryPct
        readonly property bool present: Sys.hasBattery && Sys.batteryPercent <= 30 && !Sys.batteryCharging
        opacity: present ? 1 : 0
        width: present ? Math.ceil(pctMetrics.advanceWidth) : 0
        clip: true
        text: Sys.batteryPercent + "%"
        height: vitals.iconSize
        verticalAlignment: Text.AlignVCenter
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        color: Sys.batteryPercent <= 15 ? Theme.dangerMi : vitals.tone

        TextMetrics {
            id: pctMetrics
            font: batteryPct.font
            text: batteryPct.text
        }
    }
}
