// ENGINEERING DECK · System vitals (widget themes, 2026-11-20). Mockup
// drawDeck(): the NOMINAL / ADVISORY / ALERT chevron band, segment load bars
// with their red zones printed, a thermal stack with peak-hold markers, twin
// fan tachometers, reserves (disk + a cell battery) and a dot-leader comms
// table. The chevrons move only in ALERT; nothing moves while in band
// except the tach needles' hair of jitter and a charging cell's pulse.
//
// Every reading is host.sys; thresholds are FaceKit's (the shell's numbers).
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 648

    readonly property var sy: host ? host.sys : null
    readonly property bool motion: host ? host.motionOn === true : false
    readonly property bool ok: sy !== null

    FaceAmbient { id: amb; active: face.motion }

    // FaceKit.issues() sorts with V4's Array.sort, which is not stable, so
    // a fan could outrank the processor at the same level. Re-rank stably:
    // level first, then the mockup's reading order.
    readonly property var order: [qsTr("PROCESSOR"), qsTr("GRAPHICS"), qsTr("MEMORY"), qsTr("STORAGE"),
        qsTr("CPU TEMP"), qsTr("GPU TEMP"), qsTr("RAM TEMP"), qsTr("CASE"), qsTr("CPU FAN"), qsTr("GPU FAN"), qsTr("BATTERY")]
    readonly property var iss: {
        if (!ok) return [];
        var L = FaceKit.issues(sy).slice();
        var o = face.order;
        L.sort(function (a, b) { return (b[2] - a[2]) || (o.indexOf(a[0]) - o.indexOf(b[0])); });
        return L;
    }
    readonly property bool inBand: ok ? FaceKit.inBand(sy) : true
    readonly property int state: !inBand ? 2 : iss.length ? 1 : 0

    DeckCard { cut: 16; len: 12; full: true }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // head
        Rectangle {
            x: 22; y: 23; width: 7; height: 7; radius: 3.5
            color: face.inBand ? FaceKit.ok : FaceKit.pipHot
        }
        FaceLabel { bx: 35; by: 30; text: qsTr("SYSTEM · ENG"); fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4 }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.ok && face.sy.uptimeText.length > 0 ? qsTr("Up %1").arg(face.sy.uptimeText) : ""
            fam: "num"; px: 10; color: FaceKit.muted
        }

        // ── the chevron band ───────────────────────────────────────
        Item {
            x: 22; y: 40; width: 304; height: 22
            clip: true
            Rectangle { anchors.fill: parent; color: FaceKit.a(FaceKit.void_, 0.6) }
            Shape {
                x: face.state === 2 && face.motion ? -((amb.t * 28) % 18) : 0
                y: 0
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"
                    fillColor: face.state === 2 ? FaceKit.a(FaceKit.hot, 0.85)
                             : face.state === 1 ? FaceKit.a(FaceKit.warn, 0.45) : FaceKit.a(FaceKit.l4, 0.22)
                    PathSvg {
                        path: {
                            var p = "";
                            for (var x = -30; x < 304 + 38; x += 18)
                                p += "M " + x + " 0 L " + (x + 9) + " 0 L " + (x + 18) + " 11 L " + (x + 9) + " 22 L "
                                   + x + " 22 L " + (x + 9) + " 11 Z ";
                            return p;
                        }
                    }
                }
            }
            FaceLabel {
                id: msg
                visible: false
                text: face.state === 0 ? qsTr("ALL SYSTEMS NOMINAL")
                      : (face.state === 2 ? qsTr("ALERT") : qsTr("ADVISORY")) + " · " + face.iss[0][0] + " " + face.iss[0][1]
                fam: "tech"; px: 8; w: 700; track: 1.6
            }
            Rectangle {
                readonly property real mw: msg.implicitWidth + 20
                x: Theme.px(152 - mw / 2); y: 3; width: mw; height: 16
                color: FaceKit.a(FaceKit.elev, 0.96)
                border.width: 1
                border.color: face.state === 0 ? FaceKit.a(FaceKit.ok, 0.6) : face.state === 1 ? FaceKit.a(FaceKit.warn, 0.8) : FaceKit.hot
            }
            FaceLabel {
                bx: 152; by: 14.5; align: "center"
                text: msg.text; fam: "tech"; px: 8; w: 700; track: 1.6
                color: face.state === 0 ? FaceKit.ok : face.state === 1 ? FaceKit.warn : FaceKit.hot
            }
        }

        // LOAD + THERMAL: one cached texture, re-rendered when a value changes
        Item {
            width: 348; height: m.height
            layer.enabled: true
            layer.textureSize: Theme.texSize(width, height)
            layer.smooth: true
            // ── 01 · LOAD ──────────────────────────────────────────────
            SectionLabel { ly: 80; text: qsTr("01 · LOAD") }
            Repeater {
                model: {
                    if (!face.ok) return [];
                    var L = [[qsTr("CPU"), face.sy.cpuPercent, face.sy.cpuPercent + "%"]];
                    if (face.sy.hasGpu) L.push([qsTr("GPU"), face.sy.gpuPercent, face.sy.gpuPercent + "%"]);
                    L.push([qsTr("MEM"), face.sy.memPercent, face.sy.memText ? String(face.sy.memText).replace(/\s+/g, "").replace(/GB$/i, "G") : (face.sy.memPercent + "%")]);
                    return L;
                }
                Item {
                    id: lrow
                    required property int index
                    required property var modelData
                    readonly property real ry: 90 + index * 22
                    readonly property int lv: FaceKit.lvLoad(modelData[1])
                    FaceLabel { bx: 22; by: lrow.ry + 9; text: lrow.modelData[0]; fam: "num"; px: 9; w: 600; color: FaceKit.muted }
                    Repeater {
                        model: 24
                        Rectangle {
                            required property int index
                            readonly property real pos: (index + 0.5) / 24
                            readonly property int zone: pos >= 0.9 ? 2 : pos >= 0.75 ? 1 : 0
                            readonly property bool on: pos <= lrow.modelData[1] / 100
                            x: Theme.px(56 + index * 8.5); y: lrow.ry
                            width: Theme.px(6.5); height: 11
                            color: on ? FaceKit.tone(zone ? zone : lrow.lv) : FaceKit.zoneOff(zone, 0.16)
                        }
                    }
                    FaceLabel {
                        bx: 326; by: lrow.ry + 9; align: "right"
                        text: lrow.modelData[2]; fam: "num"; px: 9.5; w: 600
                        color: lrow.lv ? FaceKit.peak(lrow.lv) : FaceKit.text
                    }
                }
            }

            // ── 02 · THERMAL ───────────────────────────────────────────
            SectionLabel { ly: 172; text: qsTr("02 · THERMAL") }
            Repeater {
                model: [40, 60, 80, 100]
                Item {
                    required property int modelData
                    readonly property real yy: 184 + 96 - (modelData - 30) / 70 * 96
                    FaceLabel { bx: 40; by: parent.yy + 3; align: "right"; text: String(parent.modelData); fam: "num"; px: 7; color: FaceKit.dim }
                    Rectangle { x: 43; y: parent.yy; width: 4; height: 1; color: FaceKit.a(FaceKit.seam, 0.35) }
                }
            }
            Repeater {
                model: {
                    if (!face.ok) return [];
                    var L = [];
                    if (face.sy.cpuTempC > 0) L.push([qsTr("CPU"), "cpuTempC", false]);
                    if (face.sy.gpuTempC > 0) L.push([qsTr("GPU"), "gpuTempC", false]);
                    if (face.sy.memTempC > 0) L.push([qsTr("RAM"), "memTempC", false]);
                    if (face.sy.caseTempC > 0) L.push([qsTr("CASE"), "caseTempC", true]);
                    return L;
                }
                Item {
                    id: stack
                    required property int index
                    required property var modelData
                    readonly property real c: face.sy[modelData[1]]
                    readonly property bool isCase: modelData[2]
                    readonly property int lv: isCase ? FaceKit.lvCase(c) : FaceKit.lvTemp(c)
                    readonly property real warnAt: isCase ? 65 : 75
                    readonly property real hotAt: isCase ? 75 : 85
                    readonly property real sx: 56 + index * 70
                    // peak hold: decays 1.5 °C/s back down to the reading
                    property real peak: 0
                    property real stamp: 0
                    function settle() {
                        var nowS = Date.now() / 1000;
                        var dt = stamp > 0 ? nowS - stamp : 0;
                        stamp = nowS;
                        peak = Math.max(c, peak - dt * 1.5);
                    }
                    onCChanged: settle()
                    Component.onCompleted: settle()
                    Connections {
                        target: amb
                        enabled: face.motion
                        function onTChanged() { stack.settle(); }
                    }
                    Repeater {
                        model: 16
                        Rectangle {
                            required property int index
                            readonly property real cMid: 30 + (index + 0.5) / 16 * 70
                            readonly property int zone: cMid >= stack.hotAt ? 2 : cMid >= stack.warnAt ? 1 : 0
                            readonly property bool on: cMid <= stack.c
                            x: stack.sx; y: 184 + 96 - (index + 1) * 6 + 1
                            width: 44; height: Theme.px(6 - 1.8)
                            color: on ? (zone ? FaceKit.tone(zone) : FaceKit.mix(FaceKit.l4, FaceKit.l5, index / 16))
                                      : FaceKit.zoneOff(zone, 0.14)
                        }
                    }
                    Rectangle {
                        x: stack.sx - 3
                        y: Math.round(184 + 96 - FaceKit.clamp((stack.peak - 30) / 70) * 96)
                        width: 50; height: Theme.px(1.5)
                        color: FaceKit.l6
                    }
                    FaceLabel { bx: stack.sx + 22; by: 294; align: "center"; text: stack.modelData[0]; fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.2 }
                    FaceLabel {
                        bx: stack.sx + 22; by: 308; align: "center"
                        text: Math.round(stack.c) + "°C"; fam: "num"; px: 11.5; w: 600
                        color: stack.lv ? FaceKit.peak(stack.lv) : FaceKit.text
                    }
                }
            }
        }
        // ── 03 · COOLING ───────────────────────────────────────────
        SectionLabel { ly: 330; text: qsTr("03 · COOLING") }
        Repeater {
            model: {
                if (!face.ok) return [];
                var L = [];
                if (face.sy.cpuFanRpm > 0) L.push([qsTr("CPU FAN"), "cpuFanRpm"]);
                if (face.sy.gpuFanRpm > 0) L.push([qsTr("GPU FAN"), "gpuFanRpm"]);
                return L;
            }
            Tach {
                required property int index
                required property var modelData
                cx: index === 0 ? 96 : 252; cy: 392
                rpm: face.sy[modelData[1]]
                fanMax: face.sy.fanMax
                lv: FaceKit.lvFan(rpm, face.sy)
                label: modelData[0]
                t: amb.t; motion: face.motion
            }
        }
        FaceLabel {
            visible: face.ok && face.sy.cpuFanRpm <= 0 && face.sy.gpuFanRpm <= 0
            bx: 174; by: 396; align: "center"
            text: qsTr("NO FAN TELEMETRY"); fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.6
        }

        // ── 04 · RESERVES ──────────────────────────────────────────
        SectionLabel { ly: 482; text: qsTr("04 · RESERVES") }
        Item {
            id: disk
            readonly property int lv: face.ok ? FaceKit.lvLoad(face.sy.diskPercent) : 0
            FaceLabel { bx: 22; by: 501; text: qsTr("DISK"); fam: "num"; px: 9; w: 600; color: FaceKit.muted }
            Repeater {
                model: 30
                Rectangle {
                    required property int index
                    readonly property real pos: (index + 0.5) / 30
                    readonly property int zone: pos >= 0.9 ? 2 : pos >= 0.75 ? 1 : 0
                    readonly property bool on: face.ok && pos <= face.sy.diskPercent / 100
                    x: Theme.px(56 + index * 6.2); y: 492; width: Theme.px(4.4); height: 11
                    color: on ? (zone ? FaceKit.tone(zone) : FaceKit.l5) : FaceKit.zoneOff(zone, 0.16)
                }
            }
            FaceLabel {
                bx: 326; by: 501; align: "right"
                text: face.ok ? (face.sy.diskText || face.sy.diskPercent + "%") : ""
                fam: "num"; px: 9.5; w: 600; color: disk.lv ? FaceKit.peak(disk.lv) : FaceKit.text
            }
        }
        Item {
            id: batt
            visible: face.ok && face.sy.hasBattery
            readonly property real p: face.ok ? face.sy.batteryPercent : 0
            readonly property bool chg: face.ok && face.sy.batteryCharging
            readonly property int lv: FaceKit.lvBat(p, chg)
            readonly property color col: lv ? FaceKit.tone(lv) : FaceKit.l5
            readonly property real by: 516
            FaceLabel { bx: 22; by: batt.by + 10; text: qsTr("BATT"); fam: "num"; px: 9; w: 600; color: FaceKit.muted }
            Rectangle {
                x: Theme.px(56.5); y: Theme.px(batt.by + 0.5); width: 180; height: 14
                color: "transparent"; border.width: 1; border.color: FaceKit.a(FaceKit.l5, 0.8)
            }
            Rectangle { x: 237; y: batt.by + 4; width: 3; height: 7; color: FaceKit.a(FaceKit.l5, 0.8) }
            Repeater {
                model: 10
                Rectangle {
                    required property int index
                    readonly property real a: FaceKit.clamp(batt.p / 10 - index)
                    readonly property bool pulsing: batt.chg && face.motion && batt.p < 99.5
                                                    && index === Math.min(9, Math.floor(batt.p / 10))
                    readonly property real aa: pulsing ? Math.max(a, 0.35 + 0.35 * Math.sin(amb.t * 5)) : a
                    x: Theme.px(59 + index * 17.6); y: batt.by + 3; width: Theme.px(15.6); height: 9
                    color: FaceKit.a(batt.col, aa > 0 ? (aa >= 1 ? 1 : 0.35 + 0.6 * aa) : 0.08)
                }
            }
            Shape {
                visible: batt.chg
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: "transparent"; fillColor: FaceKit.ok
                    PathSvg {
                        path: "M 250 " + (batt.by + 1) + " L 245 " + (batt.by + 8) + " L 249 " + (batt.by + 8)
                              + " L 247 " + (batt.by + 14) + " L 253 " + (batt.by + 6) + " L 249 " + (batt.by + 6) + " Z"
                    }
                }
            }
            FaceLabel {
                bx: 326; by: batt.by + 10; align: "right"
                text: face.ok ? FaceKit.batShort(face.sy).replace(qsTr("charging"), qsTr("CHG")).toUpperCase() : ""
                fam: "num"; px: 9.5; w: 600; color: batt.lv ? FaceKit.peak(batt.lv) : FaceKit.text
            }
        }

        // COMMS: one cached texture
        Item {
            width: 348; height: m.height
            layer.enabled: true
            layer.textureSize: Theme.texSize(width, height)
            layer.smooth: true
            // ── 05 · COMMS ─────────────────────────────────────────────
            SectionLabel { ly: 548; text: qsTr("05 · COMMS") }
            Repeater {
                model: {
                    if (!face.ok) return [];
                    var S = face.sy, L = [];
                    if (S.hasNet) L.push([qsTr("NET"), FaceKit.netDetail(S), S.netText, FaceKit.netOk(S)]);
                    var snd = FaceKit.soundName(S);
                    if (snd.length > 0) L.push([qsTr("AUDIO"), S.muted ? qsTr("MUTED") : "", snd, false]);
                    var bt = FaceKit.btNames(S);
                    if (bt.length > 0) L.push([qsTr("BT"), "", bt, false]);
                    if (S.uptimeText.length > 0) L.push([qsTr("SCREEN"), qsTr("since boot"), S.uptimeText, false]);
                    return L;
                }
                Item {
                    id: crow
                    required property int index
                    required property var modelData
                    readonly property real ry: 566 + index * 19
                    FaceLabel { id: ctag; bx: 22; by: crow.ry; text: crow.modelData[0]; fam: "num"; px: 9; w: 600; color: FaceKit.muted }
                    FaceLabel {
                        id: cval
                        bx: 326; by: crow.ry; align: "right"; maxW: 170
                        text: crow.modelData[2]; fam: "num"; px: 9.5; w: 600; color: FaceKit.text
                    }
                    FaceLabel {
                        id: cdet
                        visible: text.length > 0
                        bx: cval.x - 7; by: crow.ry; align: "right"; maxW: 110
                        text: crow.modelData[1]; px: 9.5
                        color: crow.modelData[3] ? FaceKit.okDim : FaceKit.dim
                    }
                    Leaders { x0: 22 + ctag.width + 6; x1: (cdet.visible ? cdet.x : cval.x) - 2; ly: crow.ry }
                }
            }
            FaceLabel {
                bx: 174; by: 644; align: "center"
                text: "NYX-SYS // HW TELEMETRY // 2 S"; fam: "tech"; px: 6; w: 500
                color: FaceKit.a(FaceKit.dim, 0.7); track: 2
            }
        }

    }
}
