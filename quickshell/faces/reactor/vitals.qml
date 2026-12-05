// REACTOR CORE · System vitals (widget themes, 2026-11-20). Load rings round
// a hot core, a crown of four temperatures, counter-rotating fan rotor rings
// and a heat bloom whose colour is the hottest reading. Below: fan rotors,
// Storage / Battery segment bars, the network trace and three text rows.
// Mockup drawReactor(); `m` holds the mockup's layer coordinates verbatim.
//
// Every Sys read goes through host.sys. Rows gate on capability: no GPU, no
// fans, no battery, no Bluetooth — that ring / rotor / bar / row is absent.
import QtQuick
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 648

    readonly property var sys: host ? host.sys : null
    readonly property bool motion: host ? host.motionOn === true : false

    FaceAmbient { id: amb; active: face.motion }

    // Fan phases accumulate (degrees) so an rpm change never jumps the rotor.
    property real cpuPh: 0
    property real gpuPh: 0
    property real _lastT: 0
    Connections {
        target: amb
        function onTChanged() {
            var dt = Math.min(0.2, Math.max(0, amb.t - face._lastT));
            face._lastT = amb.t;
            if (!face.sys) return;
            // rpm / 60 rev/s, slowed 30x so a rotor reads as turning, not a blur
            face.cpuPh = (face.cpuPh + dt * face.sys.cpuFanRpm / 60 / 30 * 360) % 360;
            face.gpuPh = (face.gpuPh + dt * face.sys.gpuFanRpm / 60 / 30 * 360) % 360;
        }
    }

    FaceSlab {}

    Loader {
        anchors.fill: parent
        active: face.sys !== null
        sourceComponent: body
    }

    Component {
        id: body
        Item {
            id: m
            x: -6; y: -6
            width: 348; height: face.height + 12

            readonly property var sys: face.sys
            readonly property real cx: 174
            readonly property real cy: 214
            readonly property int maxT: FaceKit.maxTemp(m.sys)
            readonly property color hc: FaceKit.heat(maxT)
            readonly property real k: FaceKit.clamp((maxT - 40) / 45)
            readonly property bool inBand: FaceKit.inBand(m.sys)
            readonly property int lvCpu: FaceKit.lvLoad(m.sys.cpuPercent)
            readonly property real memUsedGb: {
                var v = parseFloat(String(m.sys.memText || ""));
                return isNaN(v) ? -1 : v;
            }

            // ── head ────────────────────────────────────────────────
            Rectangle {
                x: 22; y: 23; width: 7; height: 7; radius: 3.5
                color: m.inBand ? FaceKit.ok : FaceKit.pipHot
            }
            FaceLabel { bx: 35; by: 30; text: qsTr("SYSTEM"); fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4 }
            FaceLabel {
                bx: 326; by: 30; align: "right"
                text: m.sys.uptimeText.length > 0 ? qsTr("CORE · Up %1").arg(m.sys.uptimeText) : qsTr("CORE")
                fam: "num"; px: 10; color: FaceKit.muted
            }

            // ── heat bloom (clipped to the instrument well) ─────────
            Item {
                x: 10; y: 40; width: 328; height: 340
                clip: true
                FaceDisc {
                    cx: m.cx - 10; cy: m.cy - 40; radius: 168; mid: 0.55
                    c0: FaceKit.a(m.hc, 0.12 + 0.30 * m.k)
                    c1: FaceKit.a(m.hc, 0.04 + 0.12 * m.k)
                    c2: FaceKit.a(m.hc, 0)
                    opacity: face.motion ? 0.86 + 0.14 * Math.sin(amb.t * 1.3) : 1
                }
            }

            // STATIC CROWN: drawn once into a texture, re-rendered only when a value
            // changes, so the 30 fps ambient frames composite one quad here.
            Item {
                width: 348; height: 400
                layer.enabled: true
                layer.textureSize: Theme.texSize(width, height)
                layer.smooth: true
                // ── thermal crown: CPU · GPU · RAM · CASE ───────────────
                Repeater {
                    model: 4
                    Item {
                        id: sec
                        required property int index
                        readonly property var labs: [qsTr("CPU"), qsTr("GPU"), qsTr("RAM"), qsTr("CASE")]
                        readonly property var a0s: [-172, -82, 8, 98]
                        readonly property real a0: a0s[index]
                        readonly property real a1: a0 + 74
                        readonly property bool isCase: index === 3
                        readonly property int temp: index === 0 ? m.sys.cpuTempC : index === 1 ? m.sys.gpuTempC
                                                  : index === 2 ? m.sys.memTempC : m.sys.caseTempC
                        readonly property bool has: temp > 0
                        readonly property real f: FaceKit.clamp((temp - 30) / 70)
                        readonly property color hcol: FaceKit.heat(temp)
                        readonly property int lv: isCase ? FaceKit.lvCase(temp) : FaceKit.lvTemp(temp)
                        readonly property real warnAt: isCase ? 65 : 75
                        readonly property real aw: a0 + 74 * FaceKit.clamp((warnAt - 30) / 70)
                        readonly property real am: (a0 + a1) / 2 * Math.PI / 180
                        readonly property real lx: m.cx + Math.cos(am) * 156
                        readonly property real ly: m.cy + Math.sin(am) * 156 * 0.93

                        FaceArc {
                            cx: m.cx; cy: m.cy; r: 130; lw: 12; a0: sec.a0; sweep: 74; n: 0; frac: 0
                            off: FaceKit.a(FaceKit.l4, 0.2)
                        }
                        FaceArc {
                            visible: sec.has
                            cx: m.cx; cy: m.cy; r: 130; lw: 12; a0: sec.a0; sweep: 74
                            n: 30; gapDeg: 0.705; frac: sec.f
                            on: sec.hcol; off: "transparent"
                            glow: 0.18 + 0.2 * FaceKit.clamp((sec.temp - 50) / 35)
                        }
                        RxSpin {
                            cx: m.cx; cy: m.cy
                            rotation: sec.aw
                            Rectangle { x: 122; y: Theme.px(-0.6); width: 17; height: Theme.px(1.2); color: FaceKit.a(FaceKit.warn, 0.8) }
                        }
                        FaceLabel {
                            bx: sec.lx; by: sec.ly - 5; align: "center"
                            text: sec.labs[sec.index]
                            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.5
                        }
                        FaceLabel {
                            bx: sec.lx; by: sec.ly + 9; align: "center"
                            text: sec.has ? sec.temp + "°C" : "—"
                            fam: "num"; px: 12; w: 600
                            color: !sec.has ? FaceKit.dim : sec.lv ? FaceKit.peak(sec.lv) : sec.hcol
                        }
                    }
                }

            }
            // ── fan rotor rings, counter-rotating ───────────────────
            RxSpin {
                visible: m.sys.cpuFanRpm > 0
                cx: m.cx; cy: m.cy
                rotation: face.cpuPh
                Item {
                    x: -120; y: -120; width: 240; height: 240
                    layer.enabled: true
                    layer.textureSize: Theme.texSize(width, height)
                    layer.smooth: true
                RxTicks {
                    x: 120; y: 120
                    r: 114; n: 30; len: 7
                    readonly property int lv: FaceKit.lvFan(m.sys.cpuFanRpm, m.sys)
                    color: FaceKit.a(lv ? FaceKit.tone(lv) : FaceKit.l5, 0.75)
                }
                }
            }
            RxSpin {
                visible: m.sys.gpuFanRpm > 0
                cx: m.cx; cy: m.cy
                rotation: -face.gpuPh
                Item {
                    x: -120; y: -120; width: 240; height: 240
                    layer.enabled: true
                    layer.textureSize: Theme.texSize(width, height)
                    layer.smooth: true
                RxTicks {
                    x: 120; y: 120
                    r: 101; n: 22; len: 6
                    readonly property int lv: FaceKit.lvFan(m.sys.gpuFanRpm, m.sys)
                    color: FaceKit.a(lv ? FaceKit.tone(lv) : FaceKit.l5, 0.75)
                }
                }
            }

            // STATIC RINGS + CORE: drawn once into a texture, re-rendered only when a value
            // changes, so the 30 fps ambient frames composite one quad here.
            Item {
                width: 348; height: 400
                layer.enabled: true
                layer.textureSize: Theme.texSize(width, height)
                layer.smooth: true
                // ── load rings, 270° from 135° ─────────────────────────
                RxLoadRing { cx: m.cx; cy: m.cy; r: 84; lw: 10; frac: m.sys.cpuPercent / 100; lvl: m.lvCpu }
                RxLoadRing { visible: m.sys.hasGpu; cx: m.cx; cy: m.cy; r: 70; lw: 8; frac: m.sys.gpuPercent / 100; lvl: FaceKit.lvLoad(m.sys.gpuPercent) }
                RxLoadRing { cx: m.cx; cy: m.cy; r: 57; lw: 8; frac: m.sys.memPercent / 100; lvl: FaceKit.lvLoad(m.sys.memPercent) }

                // legend, outer → inner, in the wedge under the core
                Repeater {
                    model: m.sys.hasGpu ? [0, 1, 2] : [0, 2]
                    Item {
                        id: lg
                        required property int modelData
                        required property int index
                        readonly property real yy: m.cy + 60 + index * 12
                        readonly property int lv: modelData === 0 ? m.lvCpu
                                                : modelData === 1 ? FaceKit.lvLoad(m.sys.gpuPercent)
                                                : FaceKit.lvLoad(m.sys.memPercent)
                        FaceLabel {
                            bx: m.cx - 5; by: lg.yy; align: "right"
                            text: [qsTr("CPU"), qsTr("GPU"), qsTr("MEM")][lg.modelData]
                            fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 1
                        }
                        FaceLabel {
                            bx: m.cx + 1; by: lg.yy
                            text: lg.modelData === 0 ? m.sys.cpuPercent + "%"
                                : lg.modelData === 1 ? m.sys.gpuPercent + "%"
                                : (m.memUsedGb >= 0 ? m.memUsedGb.toFixed(1) + " GB" : m.sys.memPercent + "%")
                            fam: "num"; px: 9; w: 600; color: lg.lv ? FaceKit.peak(lg.lv) : FaceKit.l5
                        }
                    }
                }

                // ── the core ────────────────────────────────────────────
                FaceDisc {
                    cx: m.cx; cy: m.cy; fy: m.cy - 6; radius: 46; mid: 0.7
                    c0: FaceKit.a(m.hc, 0.18 + 0.3 * m.k)
                    c1: FaceKit.a(FaceKit.void_, 0.7)
                    c2: FaceKit.a(FaceKit.void_, 0.95)
                    stroke: FaceKit.a(FaceKit.l5, 0.35)
                }
}
                        RxSpin {
                cx: m.cx; cy: m.cy
                rotation: amb.t * 0.7 * 180 / Math.PI
                FaceArc { cx: 0; cy: 0; r: 41; lw: 1.4; a0: 0; sweep: 80.2; n: 0; frac: 1; on: FaceKit.a(FaceKit.l0, 0.45); off: "transparent" }
            }
            RxSpin {
                cx: m.cx; cy: m.cy
                rotation: -amb.t * 1.1 * 180 / Math.PI
                FaceArc { cx: 0; cy: 0; r: 38; lw: 1.4; a0: 0; sweep: 51.6; n: 0; frac: 1; on: FaceKit.a(FaceKit.l6, 0.35); off: "transparent" }
            }
            FaceLabel {
                bx: m.cx; by: m.cy - 16; align: "center"
                text: qsTr("PROCESSOR"); fam: "tech"; px: 6.5; w: 700; color: FaceKit.dim; track: 1.6
            }
            FaceLabel {
                id: cpuNum
                bx: m.cx - 4; by: m.cy + 16; align: "center"
                text: String(m.sys.cpuPercent)
                fam: "tech"; px: 30; w: 900; color: m.lvCpu ? FaceKit.peak(m.lvCpu) : FaceKit.l6
            }
            FaceLabel {
                bx: m.cx - 4 + cpuNum.width / 2 + 1; by: m.cy + 16
                text: "%"; fam: "tech"; px: 11; w: 700; color: FaceKit.dim
            }

            // ── lower readout ───────────────────────────────────────
            Rectangle { x: 22; y: 382; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }

            Repeater {
                model: 2
                Item {
                    id: fan
                    required property int index
                    readonly property int rpm: index === 0 ? m.sys.cpuFanRpm : m.sys.gpuFanRpm
                    readonly property int lv: FaceKit.lvFan(rpm, m.sys)
                    readonly property real fx: 22 + index * 156
                    readonly property real fy: 396
                    visible: rpm > 0
                    Rectangle {
                        x: fan.fx; y: fan.fy + 2; width: 30; height: 30; radius: 15
                        color: "transparent"; border.width: 1; border.color: FaceKit.a(FaceKit.l4, 0.5)
                        antialiasing: true
                    }
                    RxSpin {
                        cx: fan.fx + 15; cy: fan.fy + 17
                        rotation: fan.index === 0 ? face.cpuPh : face.gpuPh
                        RxRotor { r: 12; blades: 5; color: FaceKit.a(fan.lv ? FaceKit.tone(fan.lv) : FaceKit.l5, 0.9) }
                    }
                    FaceLabel {
                        bx: fan.fx + 38; by: fan.fy + 9
                        text: fan.index === 0 ? qsTr("CPU FAN") : qsTr("GPU FAN")
                        fam: "tech"; px: 7; w: 700; color: FaceKit.dim; track: 1.5
                    }
                    FaceLabel {
                        id: rpmT
                        bx: fan.fx + 38; by: fan.fy + 27
                        text: String(fan.rpm)
                        fam: "num"; px: 16; w: 600; color: fan.lv ? FaceKit.peak(fan.lv) : FaceKit.text
                    }
                    FaceLabel {
                        bx: fan.fx + 38 + rpmT.width + 4; by: fan.fy + 27
                        text: "rpm"; fam: "num"; px: 9; color: FaceKit.dim
                    }
                    Rectangle { x: fan.fx + 38; y: fan.fy + 33; width: 100; height: 2; color: FaceKit.a(FaceKit.l4, 0.25) }
                    Rectangle {
                        x: fan.fx + 38; y: fan.fy + 33; height: 2
                        width: 100 * FaceKit.fanFrac(fan.rpm, m.sys)
                        color: FaceKit.tone(fan.lv)
                    }
                }
            }

            RxBarRow {
                by: 450
                label: qsTr("STORAGE")
                readout: m.sys.diskText || (m.sys.diskPercent + "%")
                frac: m.sys.diskPercent / 100
                lvl: FaceKit.lvLoad(m.sys.diskPercent)
            }
            RxBarRow {
                visible: m.sys.hasBattery
                by: 484
                label: qsTr("BATTERY")
                readout: {
                    var p = m.sys.batteryPercent + "% remaining";
                    if (m.sys.batteryCharging) return p + " · " + qsTr("charging");
                    var t = m.sys.battery ? Number(m.sys.battery.timeToEmpty) : 0;
                    if (t > 0) {
                        var mn = Math.round(t / 60);
                        return p + " · " + (mn >= 60 ? qsTr("%1 h %2 m").arg(Math.floor(mn / 60)).arg(mn % 60) : qsTr("%1 m").arg(mn));
                    }
                    return p;
                }
                frac: m.sys.batteryPercent / 100
                lvl: FaceKit.lvBat(m.sys.batteryPercent, m.sys.batteryCharging)
                shimmer: m.sys.batteryCharging && face.motion
                t: amb.t
            }
            Rectangle { x: 22; y: 514; width: 304; height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }

            // network
            Item {
                visible: m.sys.hasNet
                FaceLabel { bx: 22; by: 534; text: qsTr("Network"); px: 11; color: FaceKit.muted }
                RxRowR {
                    rightX: 326; by: 534
                    segs: [{ t: FaceKit.netDetail(m.sys), fam: "ui", px: 10, c: FaceKit.netOk(m.sys) ? FaceKit.okDim : FaceKit.dim },
                           { t: m.sys.netText, fam: "num", px: 10, c: FaceKit.text }]
                }
                RxSpark {
                    x: 22; y: 540; width: 304; height: 24
                    samples: m.sys.histNet
                    stroke: FaceKit.l5; fill: FaceKit.l0
                }
            }

            // sound · bluetooth · screen time
            Item {
                id: textRows
                readonly property var rows: {
                    var r = [];
                    var snd = FaceKit.soundName(m.sys);
                    if (snd.length > 0) r.push([qsTr("Sound"), m.sys.muted ? qsTr("muted") : "", snd]);
                    var bt = FaceKit.btNames(m.sys);
                    if (bt.length > 0) r.push([qsTr("Bluetooth"), "", bt]);
                    if (m.sys.uptimeText.length > 0) r.push([qsTr("Screen time"), qsTr("since boot"), m.sys.uptimeText]);
                    return r;
                }
                Repeater {
                    model: textRows.rows
                    Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property real by: 586 + index * 22
                        FaceLabel { bx: 22; by: row.by; text: row.modelData[0]; px: 11; color: FaceKit.muted }
                        RxRowR {
                            rightX: 326; by: row.by
                            segs: row.modelData[1] !== ""
                                  ? [{ t: row.modelData[1], fam: "ui", px: 10, c: FaceKit.dim },
                                     { t: row.modelData[2], fam: "num", px: 10, c: FaceKit.text }]
                                  : [{ t: row.modelData[2], fam: "num", px: 10, c: FaceKit.text }]
                        }
                    }
                }
            }
        }
    }
}
