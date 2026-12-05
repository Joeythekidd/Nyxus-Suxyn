// Nyxus Suxyn — the Gauge's vitals, drawn rather than borrowed.
//
// These were Font Awesome codepoints. Two of the three rendered as empty
// boxes the moment the preview machine had a different Font Awesome major
// than the ISO, which is a broken-looking taskbar caused by a packaging
// detail — exactly the class of defect this build keeps paying for. So the
// three indicators that are always on screen are ours: vector shapes on the
// Theme's colours, with no font dependency at all.
//
// They also say more than a glyph can. The battery is a real gauge: the fill
// IS the charge. The Wi-Fi arcs light up to signal strength. A glyph can only
// pick from five states somebody else drew.
import QtQuick
import QtQuick.Shapes
import Quickshell.Io

Row {
    id: vitals

    property real iconSize: 16
    property color tone: Theme.textMuted
    property color toneDim: Theme.textDim

    spacing: Theme.s5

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
            text: "\uf186"
            font.family: Theme.fIcon
            font.pixelSize: Theme.typePx(13)
            color: Theme.lookHot
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Do not disturb is on"), dnd) }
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

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: sun.c
                strokeWidth: 1.5   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                fillColor: "transparent"
                // DRAWN FOR 16 px, ON THE PIXEL GRID (owner 12-04, decision 42). A 1.5 px stroke is crisp when its
                // centre line runs through pixel centres, so the sun's centre is (7.5, 7.5), the disc's radius
                // is 3 (its four tangent points at 4.5 / 10.5) and the upright and level rays run on x = 7.5
                // and y = 7.5. It was centred on (8, 8) with r 3.2: every one of those lines fell between pixels.
                PathAngleArc {
                    centerX: 7.5; centerY: 7.5
                    radiusX: 3; radiusY: 3
                    startAngle: 0; sweepAngle: 360
                }
            }
            ShapePath {
                strokeColor: sun.c
                strokeWidth: 1.5   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                // eight rays, r 5.5 → 7 from the centre (7.5, 7.5); the diagonal ones end on pixel centres too
                startX: 7.5;   startY: 2;    PathLine { x: 7.5;   y: 0.5 }
                PathMove { x: 7.5;   y: 13 }   PathLine { x: 7.5;   y: 14.5 }
                PathMove { x: 2;     y: 7.5 }  PathLine { x: 0.5;   y: 7.5 }
                PathMove { x: 13;    y: 7.5 }  PathLine { x: 14.5;  y: 7.5 }
                PathMove { x: 3.5;   y: 3.5 }  PathLine { x: 2.5;   y: 2.5 }
                PathMove { x: 11.5;  y: 11.5 } PathLine { x: 12.5;  y: 12.5 }
                PathMove { x: 11.5;  y: 3.5 }  PathLine { x: 12.5;  y: 2.5 }
                PathMove { x: 3.5;   y: 11.5 } PathLine { x: 2.5;   y: 12.5 }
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
        readonly property color c: Sys.wifiOn ? vitals.tone : vitals.toneDim

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            // three arcs over a dot, centred on the bottom of the box
            ShapePath {
                strokeColor: wifi.c
                strokeWidth: 1.6   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                // drawn for 16 px on the pixel grid: the fan's centre is (7.5, 13.5), so the crown of each arc
                // (6.5 and 9.5) runs through pixel centres, and the dot below sits centred on the same column
                PathAngleArc {
                    centerX: 7.5
                    centerY: 13.5
                    radiusX: 7
                    radiusY: 7
                    startAngle: -145
                    sweepAngle: 110
                }
            }
            ShapePath {
                strokeColor: wifi.c
                strokeWidth: 1.6   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                PathAngleArc {
                    centerX: 7.5
                    centerY: 13.5
                    radiusX: 4
                    radiusY: 4
                    startAngle: -140
                    sweepAngle: 100
                }
            }
        }
        Rectangle {
            width: 3
            height: 3
            radius: 1.5
            color: wifi.c
            x: 6
            y: 12
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Wi-Fi"), wifi) }
        TapHandler { onTapped: Bus.openFlyoutAt("wifi") }

        // Off is a slash, not a different picture: the same shape, struck out.
        Rectangle {
            visible: !Sys.wifiOn
            width: Theme.px(parent.width * 1.15)
            height: Theme.px(1.4)
            radius: 0.7
            color: Theme.textDim
            x: -1
            y: Theme.px(parent.height / 2)
            transformOrigin: Item.Center
            rotation: -38
        }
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
        readonly property color c: Sys.btOn ? vitals.tone : vitals.toneDim

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: bt.c
                strokeWidth: 1.5   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                fillColor: "transparent"
                // drawn for 16 px on the pixel grid: the spine runs on x = 7.5 and every corner is a pixel centre
                startX: 7.5; startY: 1.5
                PathLine { x: 11.5; y: 4.5 }
                PathLine { x: 7.5; y: 7.5 }
                PathLine { x: 11.5; y: 10.5 }
                PathLine { x: 7.5; y: 13.5 }
                PathMove { x: 7.5; y: 1.5 }
                PathLine { x: 7.5; y: 13.5 }
                PathMove { x: 3.5; y: 4.5 }
                PathLine { x: 7.5; y: 7.5 }
                PathLine { x: 3.5; y: 10.5 }
            }
        }
        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Bluetooth"), bt) }
        TapHandler { onTapped: Bus.openFlyoutAt("bluetooth") }
        Rectangle {
            visible: !Sys.btOn
            width: Theme.px(parent.width * 1.15)
            height: Theme.px(1.4)
            radius: 0.7
            color: Theme.textDim
            x: -1
            y: Theme.px(parent.height / 2)
            transformOrigin: Item.Center
            rotation: -38
        }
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
        font.family: Theme.fNum
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        color: Sys.btBarBatteryPercent <= 15 ? Theme.danger : vitals.tone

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
        readonly property color c: Sys.muted ? vitals.toneDim : vitals.tone

        Shape {
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer

            // the cone
            ShapePath {
                fillColor: vol.c
                strokeColor: "transparent"
                // drawn for 16 px on the pixel grid: the filled body's upright and level edges are pixel
                // boundaries (x 1 / 4 / 8, y 6 / 10), and the two waves are centred on (8, 8) with radii 3.5
                // and 6.5, so the outermost point of each wave is a pixel centre (11.5 and 14.5)
                startX: 1; startY: 6
                PathLine { x: 4;  y: 6 }
                PathLine { x: 8;  y: 2.5 }
                PathLine { x: 8;  y: 13.5 }
                PathLine { x: 4;  y: 10 }
                PathLine { x: 1;  y: 10 }
                PathLine { x: 1;  y: 6 }
            }
            // one wave per half of the level, so the icon is a readout
            ShapePath {
                strokeColor: vol.c
                strokeWidth: 1.5   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                PathAngleArc {
                    centerX: 8
                    centerY: 8
                    radiusX: 3.5
                    radiusY: 3.5
                    startAngle: -52
                    sweepAngle: 104
                }
            }
            ShapePath {
                strokeColor: Sys.volume > 0.5 ? vol.c : "transparent"
                strokeWidth: 1.5   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                capStyle: ShapePath.RoundCap
                fillColor: "transparent"
                PathAngleArc {
                    centerX: 8
                    centerY: 8
                    radiusX: 6.5
                    radiusY: 6.5
                    startAngle: -48
                    sweepAngle: 96
                }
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

        Rectangle {
            visible: Sys.muted
            width: Theme.px(parent.width * 1.15)
            height: Theme.px(1.4)
            radius: 0.7
            color: Theme.danger
            x: -1
            y: Theme.px(parent.height / 2)
            transformOrigin: Item.Center
            rotation: -38
        }
    }

    // ── battery · a real gauge, not a picture of one ─────────────────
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
        readonly property bool low: Sys.batteryPercent <= BatteryWatch.lowPercent && !Sys.batteryCharging
        readonly property color c: low ? Theme.danger
                                 : (Sys.batteryCharging ? Theme.ok : vitals.tone)

        Rectangle {
            id: shell_
            width: 21
            height: 11
            radius: 3.5
            y: Theme.px((batt.height - height) / 2)
            color: "transparent"
            border.width: Theme.strokeW(1.2)
            border.color: Theme.soften(batt.c, 0.55)

            Rectangle {
                x: 2
                y: 2
                height: parent.height - 4
                width: Theme.px(Math.max(1.5, (parent.width - 4) * Math.min(1, Sys.batteryPercent / 100)))
                radius: 1.8
                color: batt.c
                Behavior on width {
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
            y: Theme.px((batt.height - height) / 2)
            width: 2
            height: Theme.px(4.5)
            radius: 1
            color: Theme.soften(batt.c, 0.55)
        }

        HoverHandler { cursorShape: Qt.PointingHandCursor
            onHoveredChanged: if (hovered) vitals.hint(qsTr("Battery"), batt) }
        TapHandler { onTapped: Bus.openFlyoutAt("battery") }

        // Charging is a bolt over the gauge, so charge level stays readable.
        Shape {
            visible: Sys.batteryCharging
            anchors.fill: parent
            antialiasing: true
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: Theme.void_
                strokeColor: Theme.ok
                strokeWidth: 0.8   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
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
        color: Sys.batteryPercent <= BatteryWatch.lowPercent ? Theme.danger : vitals.tone

        TextMetrics {
            id: pctMetrics
            font: batteryPct.font
            text: batteryPct.text
        }
    }
}
