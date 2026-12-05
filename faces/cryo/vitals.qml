// CRYO BANK · System vitals (widget themes, 2026-11-20). Five fluid vessels
// (CPU, GPU, MEM, DISK, BAT), capillary thermometers, impellers for the fans
// and a network flow pipe. Mockup drawCryo(); coordinates are the mockup's
// (layer space) in `m` at -6,-6.
//
// Host: the vitals chip — sys (every Sys read goes through it), motionOn.
// A missing capability drops its vessel / row and the rest re-space.
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 648

    readonly property var sy: host ? host.sys : null
    readonly property bool ready: sy !== null && sy !== undefined
    readonly property bool motion: host ? host.motionOn === true : false

    FaceAmbient { id: amb; active: face.motion }

    // fan + flow phases accumulate so an rpm / rate change never jumps
    property real lastT: 0
    property real cpuFanPh: 0
    property real gpuFanPh: 0
    property real flowPh: 0
    readonly property real netKB: ready ? FaceKit.netKBps(sy.netText) : 0
    Connections {
        target: amb
        function onTChanged() {
            var dt = Math.max(0, Math.min(0.1, amb.t - face.lastT));
            face.lastT = amb.t;
            if (!face.ready) return;
            face.cpuFanPh = (face.cpuFanPh + dt * (face.sy.cpuFanRpm / 60) * 360 / 30) % 360;
            face.gpuFanPh = (face.gpuFanPh - dt * (face.sy.gpuFanRpm / 60) * 360 / 30) % 360;
            face.flowPh = (face.flowPh + dt * (14 + Math.log(face.netKB + 1) / Math.LN10 * 34)) % 100000;
        }
    }

    function firstPart(txt) {
        var p = String(txt || "").split("/");
        return p.length > 1 ? p[0].trim() : "";
    }
    readonly property var vessels: {
        if (!ready) return [];
        var v = [];
        v.push({ lab: "CPU", val: sy.cpuPercent, lv: FaceKit.lvLoad(sy.cpuPercent), sub: "",
                 bub: sy.cpuTempC >= 75, warn: true });
        if (sy.hasGpu)
            v.push({ lab: "GPU", val: sy.gpuPercent, lv: FaceKit.lvLoad(sy.gpuPercent), sub: "", bub: false, warn: true });
        var mp = face.firstPart(sy.memText);
        v.push({ lab: "MEM", val: sy.memPercent, lv: FaceKit.lvLoad(sy.memPercent),
                 sub: mp ? mp + " GB" : "", bub: false, warn: true });
        var dp = face.firstPart(sy.diskText);
        v.push({ lab: "DISK", val: sy.diskPercent, lv: FaceKit.lvLoad(sy.diskPercent),
                 sub: dp ? dp.replace(/\s*GB$/, "") + " GB" : "", bub: false, warn: true });
        if (sy.hasBattery) {
            var bs = FaceKit.batShort(sy).split(" ").slice(1).join(" ");
            v.push({ lab: "BAT", val: sy.batteryPercent, lv: FaceKit.lvBat(sy.batteryPercent, sy.batteryCharging),
                     sub: bs, bub: sy.batteryCharging, warn: false });
        }
        return v;
    }
    readonly property real vStep: vessels.length > 1 ? (296 - 48) / (vessels.length - 1) : 0
    readonly property real vX0: vessels.length > 1 ? 23 : 23 + (296 - 48) / 2

    readonly property var temps: {
        if (!ready) return [];
        var t = [];
        if (sy.cpuTempC > 0) t.push(["CPU", sy.cpuTempC, FaceKit.lvTemp(sy.cpuTempC), 75]);
        if (sy.gpuTempC > 0) t.push(["GPU", sy.gpuTempC, FaceKit.lvTemp(sy.gpuTempC), 75]);
        if (sy.memTempC > 0) t.push(["RAM", sy.memTempC, FaceKit.lvTemp(sy.memTempC), 75]);
        if (sy.caseTempC > 0) t.push(["CASE", sy.caseTempC, FaceKit.lvCase(sy.caseTempC), 65]);
        return t;
    }
    readonly property var fans: {
        if (!ready) return [];
        var f = [];
        if (sy.cpuFanRpm > 0) f.push(["CPU FAN", sy.cpuFanRpm, 0]);
        if (sy.gpuFanRpm > 0) f.push(["GPU FAN", sy.gpuFanRpm, 1]);
        return f;
    }
    readonly property var rows: {
        if (!ready) return [];
        var r = [];
        var snd = FaceKit.soundName(sy);
        if (snd.length > 0) r.push([qsTr("Sound"), sy.muted ? qsTr("muted") : "", snd]);
        var bt = FaceKit.btNames(sy);
        if (bt.length > 0) r.push([qsTr("Bluetooth"), "", bt]);
        if (sy.uptimeText.length > 0) r.push([qsTr("Screen time"), qsTr("since boot"), sy.uptimeText]);
        return r;
    }

    FaceSlab { r: 12 }

    component SectionLabel: Item {
        id: sl
        property real by: 0
        property string label: ""
        FaceLabel {
            id: slt
            bx: 22; by: sl.by
            text: sl.label; fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
        }
        Rectangle { x: 22 + slt.width + 8; y: sl.by - 3; width: Math.max(0, 304 - slt.width - 8); height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }
        Rectangle { x: 325; y: sl.by - 6; width: 1; height: 6; color: FaceKit.a(FaceKit.seam, 0.45) }
    }
    // A right-aligned readout with an optional detail before it (rowR).
    component Pair: Item {
        id: pr
        property real by: 0
        property string detail: ""
        property color detailColor: FaceKit.dim
        property string value: ""
        property real valuePx: 10
        FaceLabel {
            id: pv
            bx: 326; by: pr.by; align: "right"; maxW: 200
            text: pr.value; fam: "num"; px: pr.valuePx; color: FaceKit.text
        }
        FaceLabel {
            visible: pr.detail.length > 0
            bx: pv.x - 7; by: pr.by; align: "right"; maxW: 110
            text: pr.detail; px: 10; color: pr.detailColor
        }
    }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // ── head ────────────────────────────────────────────────────
        Rectangle {
            x: 22; y: 23; width: 7; height: 7; radius: 3.5
            color: face.ready && FaceKit.inBand(face.sy) ? FaceKit.ok : FaceKit.pipHot
        }
        FaceLabel {
            bx: 35; by: 30
            text: qsTr("SYSTEM · CRYO"); fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.ready && face.sy.uptimeText.length > 0 ? qsTr("Up %1").arg(face.sy.uptimeText) : ""
            fam: "num"; px: 10; color: FaceKit.muted
        }

        // ── the vessels ─────────────────────────────────────────────
        Repeater {
            model: face.vessels
            Item {
                id: vs
                required property var modelData
                required property int index
                readonly property real vx: face.vX0 + index * face.vStep
                readonly property real vTop: 82
                readonly property real vBot: 290
                readonly property real vh: 208
                readonly property real vw: 48
                readonly property int lv: modelData.lv

                FaceLabel {
                    id: num
                    bx: vs.vx + vs.vw / 2 - 4; by: 60; align: "center"
                    text: String(Math.round(vs.modelData.val))
                    fam: "tech"; px: 14; w: 900
                    color: vs.lv ? FaceKit.peak(vs.lv) : FaceKit.l6
                }
                FaceLabel {
                    bx: num.x + num.width + 1; by: 60
                    text: "%"; fam: "tech"; px: 8; w: 700; color: FaceKit.dim
                }
                // the cap
                Rectangle { x: vs.vx - 2; y: vs.vTop - 11; width: vs.vw + 4; height: 8; color: FaceKit.a(FaceKit.l4, 0.45) }
                Rectangle { x: vs.vx - 2; y: vs.vTop - 11; width: vs.vw + 4; height: 1; color: FaceKit.a(FaceKit.l5, 0.5) }
                Rectangle { x: vs.vx + 4; y: vs.vTop - 8; width: 2; height: 2; color: FaceKit.a(FaceKit.void_, 0.8) }
                Rectangle { x: vs.vx + vs.vw - 6; y: vs.vTop - 8; width: 2; height: 2; color: FaceKit.a(FaceKit.void_, 0.8) }
                FaceFluid {
                    x: vs.vx; y: vs.vTop; width: vs.vw; height: vs.vh
                    radius: 12; level: vs.modelData.val / 100; lv: vs.lv
                    t: amb.t; seed: vs.index * 1.7
                    bubbles: vs.modelData.bub ? 7 : 0
                }
                // graduations
                Repeater {
                    model: 9
                    Rectangle {
                        required property int index
                        readonly property int g: index + 1
                        x: vs.vx + vs.vw - (g === 5 ? 12 : 8)
                        y: Math.round(vs.vBot - g / 10 * vs.vh)
                        width: g === 5 ? 9 : 5; height: 1
                        color: FaceKit.a(FaceKit.l6, g === 5 ? 0.55 : 0.28)
                    }
                }
                Rectangle {
                    visible: vs.modelData.warn
                    x: vs.vx + vs.vw - 3; y: Math.round(vs.vBot - 0.75 * vs.vh)
                    width: 3; height: Theme.px(1.5); color: FaceKit.a(FaceKit.warn, 0.7)
                }
                FaceLabel {
                    bx: vs.vx + vs.vw / 2; by: vs.vBot + 16; align: "center"
                    text: vs.modelData.lab; fam: "tech"; px: 8; w: 700; color: FaceKit.muted; track: 1.4
                }
                FaceLabel {
                    visible: text.length > 0
                    bx: vs.vx + vs.vw / 2; by: vs.vBot + 29; align: "center"; maxW: 58
                    text: vs.modelData.sub; fam: "num"; px: 8; color: FaceKit.dim
                }
            }
        }

        // ── thermal capillaries ─────────────────────────────────────
        SectionLabel { by: 344; label: qsTr("THERMAL"); visible: face.temps.length > 0 }
        Repeater {
            model: face.temps
            Item {
                id: cap
                required property var modelData
                required property int index
                readonly property real ry: 362 + index * 20
                readonly property real c: modelData[1]
                readonly property int lv: modelData[2]
                readonly property color hcol: FaceKit.heat(c)
                readonly property real f: FaceKit.clamp((c - 20) / 90)
                readonly property real tx: 70
                readonly property real tw: 196
                FaceLabel {
                    bx: 22; by: cap.ry + 4
                    text: cap.modelData[0]; fam: "num"; px: 8.5; w: 600; color: FaceKit.muted
                }
                Rectangle {
                    x: cap.tx; y: cap.ry - 3; width: cap.tw; height: 7; radius: 3.5
                    color: FaceKit.a(FaceKit.l4, 0.18)
                }
                Rectangle {
                    x: cap.tx; y: cap.ry - 3; width: Math.max(7, cap.tw * cap.f); height: 7; radius: 3.5
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: FaceKit.heat(35) }
                        GradientStop { position: 1; color: cap.hcol }
                    }
                }
                Rectangle {
                    x: Theme.px(cap.tx - 2 - 6.5); y: Theme.px(cap.ry + 0.5 - 6.5); width: 13; height: 13; radius: 6.5
                    color: FaceKit.heat(35); border.width: 1; border.color: FaceKit.a(FaceKit.l5, 0.4)
                    antialiasing: true
                }
                Rectangle {
                    x: Theme.px(cap.tx + cap.tw * (cap.modelData[3] - 20) / 90); y: cap.ry - 6
                    width: Theme.px(1.2); height: 13; color: FaceKit.a(FaceKit.warn, 0.8)
                }
                FaceLabel {
                    bx: 326; by: cap.ry + 4.5; align: "right"
                    text: Math.round(cap.c) + "°C"; fam: "num"; px: 11; w: 600
                    color: cap.lv ? FaceKit.peak(cap.lv) : cap.hcol
                }
            }
        }

        // ── impellers ───────────────────────────────────────────────
        SectionLabel { by: 452; label: qsTr("COOLANT FLOW"); visible: face.fans.length > 0 }
        Repeater {
            model: face.fans
            Item {
                id: imp
                required property var modelData
                required property int index
                readonly property real ix: 42 + index * 156
                readonly property real iy: 484
                readonly property int lv: FaceKit.lvFan(modelData[1], face.sy)
                FaceDisc {
                    cx: imp.ix; cy: imp.iy; radius: 19; mid: 0.5
                    c0: FaceKit.a(FaceKit.l0, 0.2); c1: FaceKit.a(FaceKit.l0, 0.1); c2: FaceKit.a(FaceKit.l0, 0.02)
                    stroke: FaceKit.a(FaceKit.l5, 0.55)
                }
                Item {
                    x: imp.ix; y: imp.iy
                    rotation: imp.modelData[2] === 0 ? face.cpuFanPh : face.gpuFanPh
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: imp.lv ? FaceKit.tone(imp.lv) : FaceKit.l5
                            strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                            PathSvg {
                                path: {
                                    var p = "";
                                    for (var b = 1; b <= 6; b++) {
                                        var a = b * Math.PI / 3, c = Math.cos(a), s = Math.sin(a);
                                        function px(x, y) { return (x * c - y * s).toFixed(2) + " " + (x * s + y * c).toFixed(2); }
                                        p += "M " + px(4, 0) + " Q " + px(10, 6) + " " + px(15, 3) + " ";
                                    }
                                    return p;
                                }
                            }
                        }
                    }
                }
                Rectangle { x: imp.ix - 3; y: imp.iy - 3; width: 6; height: 6; radius: 3; color: FaceKit.l6; antialiasing: true }
                FaceLabel {
                    bx: imp.ix + 28; by: imp.iy - 4
                    text: imp.modelData[0]; fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 1.4
                }
                FaceLabel {
                    id: rpmT
                    bx: imp.ix + 28; by: imp.iy + 12
                    text: String(imp.modelData[1]); fam: "num"; px: 14; w: 600
                    color: imp.lv ? FaceKit.peak(imp.lv) : FaceKit.text
                }
                FaceLabel {
                    bx: rpmT.x + rpmT.width + 4; by: imp.iy + 12
                    text: "rpm"; fam: "num"; px: 9; color: FaceKit.dim
                }
            }
        }

        // ── network flow pipe ───────────────────────────────────────
        Item {
            visible: face.ready && face.sy.hasNet
            FaceLabel { bx: 22; by: 532; text: qsTr("Network"); px: 11; color: FaceKit.muted }
            Pair {
                by: 532
                value: face.ready ? face.sy.netText : ""
                detail: face.ready ? FaceKit.netDetail(face.sy) : ""
                detailColor: face.ready && FaceKit.netOk(face.sy) ? FaceKit.okDim : FaceKit.dim
            }
            Rectangle {
                x: 22; y: 540; width: 304; height: 10; radius: 5
                color: FaceKit.a(FaceKit.void_, 0.6)
                border.width: 1; border.color: FaceKit.a(FaceKit.l4, 0.5)
                clip: true
                Repeater {
                    model: 18
                    Rectangle {
                        required property int index
                        readonly property real pr: 1.2 + (index % 2) * 0.6
                        width: 2 * pr; height: width; radius: pr
                        x: Theme.px(((index * 17.3 + face.flowPh * (0.8 + (index % 3) * 0.15)) % 304) - pr)
                        y: 5 + Math.sin(index * 1.3 + amb.t * 2) * 2 - pr   // pixel-lint: motion — a mote that bobs without rest: sub-pixel steps keep the motion smooth
                        color: FaceKit.a(index % 3 ? FaceKit.l0 : FaceKit.l6, 0.85)
                        antialiasing: true
                    }
                }
            }
        }

        // ── text rows ───────────────────────────────────────────────
        Repeater {
            model: face.rows
            Item {
                id: row
                required property var modelData
                required property int index
                readonly property real ry: 572 + index * 21
                FaceLabel { bx: 22; by: row.ry; text: row.modelData[0]; px: 11; color: FaceKit.muted }
                Pair { by: row.ry; detail: row.modelData[1]; value: row.modelData[2] }
            }
        }
    }
}
