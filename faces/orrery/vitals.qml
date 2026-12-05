// ORRERY · System vitals (widget themes, 2026-11-20). Mockup drawOrrery().
// Planets whose orbits tighten with load (100% hugs the star, idle drifts
// out), coronas for temperature, fan rings, a battery moon whose phase is
// the charge, a network comet whose tail is the throughput, the case
// temperature as the star's own corona and the state pip as its ring, and
// underneath a ten-row catalogue of every reading.
//
// Host: the SYSTEM chip — sys (Sys), histBat, motionOn. Values change at
// Sys's own cadence; the orbits advance off the ambient clock (five angles
// and a comet anomaly per tick — the mockup's "about 10 property writes").
import QtQuick
import QtQuick.Shapes
import "../.."

Item {
    id: face
    property var host: null
    implicitHeight: 648

    readonly property var sy: host ? host.sys : null
    readonly property bool motion: host ? host.motionOn === true : false
    FaceAmbient { id: amb; active: face.motion }

    readonly property real cx: 174
    readonly property real cy: 196
    readonly property real tilt: 0.62
    readonly property real rMin: 34
    readonly property real rMax: 150

    // ── readings (all through host.sys) ─────────────────────────────
    readonly property int cpu: sy ? sy.cpuPercent : 0
    readonly property int gpu: sy ? sy.gpuPercent : 0
    readonly property int mem: sy ? sy.memPercent : 0
    readonly property int disk: sy ? sy.diskPercent : 0
    readonly property int bat: sy && sy.hasBattery ? sy.batteryPercent : 0
    readonly property bool charging: sy ? sy.batteryCharging === true : false
    readonly property real netK: sy ? FaceKit.netKBps(sy.netText) : 0
    readonly property bool band: sy ? FaceKit.inBand(sy) : true

    // ── the orbits: angles accumulate so a load change never jumps ──
    property real ang0: 0.3
    property real ang1: 2.2
    property real ang2: 4.0
    property real ang3: 5.3
    property real ang4: 1.2
    property real comet: 0.5
    property real fanCpu: 0
    property real fanGpu: 0
    property real lastT: 0
    function rOf(load, i) { return face.rMin + (1 - FaceKit.clamp(load / 100)) * (face.rMax - face.rMin) + i * 1.5; }
    function w(R) { return 0.55 * Math.pow(60 / (R || 100), 1.5); }
    Connections {
        target: amb
        function onTChanged() {
            var dt = Math.min(0.1, amb.t - face.lastT);
            face.lastT = amb.t;
            if (dt <= 0) return;
            face.ang0 += dt * face.w(b0.orbitR);
            face.ang1 += dt * face.w(b1.orbitR);
            face.ang2 += dt * face.w(b2.orbitR);
            face.ang3 += dt * face.w(b3.orbitR);
            face.ang4 += dt * face.w(b4.orbitR);
            face.comet += dt * 0.32;
            if (face.sy) {
                face.fanCpu += dt * (face.sy.cpuFanRpm / 60) * 360 / 30;
                face.fanGpu += dt * (face.sy.gpuFanRpm / 60) * 360 / 30;
            }
        }
    }

    FaceSlab {}

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // ── head ────────────────────────────────────────────────────
        Rectangle {
            x: 22; y: 23; width: 7; height: 7; radius: 3.5
            color: face.band ? FaceKit.ok : FaceKit.pipHot
            antialiasing: true
        }
        FaceLabel {
            bx: 35; by: 30
            text: qsTr("SYSTEM · ORRERY")
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.sy && face.sy.uptimeText.length > 0 ? qsTr("Up %1").arg(face.sy.uptimeText) : ""
            fam: "num"; px: 10; color: FaceKit.muted
        }

        // ── the planetarium (clipped to its window) ─────────────────
        Item {
            id: sky
            x: 8; y: 40; width: 332; height: 324
            clip: true

            Item {
                // back into the parent's coordinates so the mockup's numbers hold
                x: -8; y: -40
                width: 348; height: 400

                FaceStars {
                    x: 10; y: 42; width: 328; height: 318
                    seed: 1984; count: 95; hardN: 7
                    t: amb.t; twinkle: face.motion
                }

                // the load ruler: orbit radius = load
                Rectangle { x: face.cx + face.rMin; y: 340; width: face.rMax - face.rMin; height: 1; color: FaceKit.a(FaceKit.l5, 0.3) }
                Repeater {
                    model: [0, 25, 50, 75, 100]
                    Item {
                        required property int modelData
                        readonly property real r: face.rMin + (1 - modelData / 100) * (face.rMax - face.rMin)
                        Rectangle { x: face.cx + parent.r; y: 337; width: 1; height: 7; color: FaceKit.a(FaceKit.l5, 0.5) }
                        FaceLabel {
                            bx: face.cx + parent.r; by: 353; align: "center"
                            text: parent.modelData + "%"
                            fam: "num"; px: 6.5; color: FaceKit.dim
                        }
                    }
                }
                FaceLabel {
                    bx: face.cx + face.rMin - 10; by: 343; align: "right"
                    text: qsTr("ORBIT RADIUS = LOAD")
                    fam: "tech"; px: 6.5; w: 700; color: FaceKit.dim; track: 1.2
                }

                // ── orbits (rebuilt only when a load moves an orbit) ──
                Shape {
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.a(b0.lvl ? FaceKit.tone(b0.lvl) : FaceKit.l4, b0.lvl ? 0.45 : 0.35)
                        strokeWidth: 1; fillColor: "transparent"
                        PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: b0.orbitR; radiusY: b0.orbitR * face.tilt; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: b1.visible ? FaceKit.a(b1.lvl ? FaceKit.tone(b1.lvl) : FaceKit.l4, b1.lvl ? 0.45 : 0.35) : "transparent"
                        strokeWidth: 1; fillColor: "transparent"
                        PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: b1.orbitR; radiusY: b1.orbitR * face.tilt; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: FaceKit.a(b2.lvl ? FaceKit.tone(b2.lvl) : FaceKit.l4, b2.lvl ? 0.45 : 0.35)
                        strokeWidth: 1; fillColor: "transparent"
                        PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: b2.orbitR; radiusY: b2.orbitR * face.tilt; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: FaceKit.a(b3.lvl ? FaceKit.tone(b3.lvl) : FaceKit.l4, b3.lvl ? 0.45 : 0.35)
                        strokeWidth: 1; fillColor: "transparent"
                        strokeStyle: ShapePath.DashLine; dashPattern: [2, 3]
                        PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: b3.orbitR; radiusY: b3.orbitR * face.tilt; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: b4.visible ? FaceKit.a(b4.lvl ? FaceKit.tone(b4.lvl) : FaceKit.l4, b4.lvl ? 0.45 : 0.35) : "transparent"
                        strokeWidth: 1; fillColor: "transparent"
                        PathAngleArc { centerX: face.cx; centerY: face.cy; radiusX: b4.orbitR; radiusY: b4.orbitR * face.tilt; startAngle: 0; sweepAngle: 360 }
                    }
                }

                // ── constellation lines between the bodies (4 segments) ──
                component Link: Rectangle {
                    id: lk
                    property var a: null
                    property var b: null
                    readonly property real dx: b && a ? b.x - a.x : 0
                    readonly property real dy: b && a ? b.y - a.y : 0
                    visible: !!a && !!b && a.visible && b.visible
                    x: a ? a.x : 0
                    y: Theme.px(a ? a.y - 0.4 : 0)
                    width: Math.hypot(dx, dy)
                    height: Theme.px(0.8)
                    transformOrigin: Item.Left
                    rotation: Math.atan2(dy, dx) * 180 / Math.PI
                    color: FaceKit.a(FaceKit.l5, 0.16)
                    antialiasing: true
                }
                Link { a: b0; b: b1.visible ? b1 : b2 }
                Link { a: b1; b: b2 }
                Link { a: b2; b: b3 }
                Link { a: b3; b: b4 }

                // ── a planet ──────────────────────────────────────────
                component Planet: Item {
                    id: pl
                    property string tag: ""
                    property real load: 0
                    property int lvl: 0
                    property real temp: 0           // > 0 draws a corona
                    property real rpm: 0            // > 0 draws a fan ring
                    property real fanRot: 0
                    property real br: 6
                    property int idx: 0
                    property real angle: 0
                    property bool moon: false
                    property string val: ""
                    readonly property real orbitR: face.rOf(load, idx)
                    readonly property bool back: Math.sin(angle) < 0
                    readonly property real sc: back ? 0.85 : 1
                    readonly property real r: br * sc
                    x: face.cx + Math.cos(angle) * orbitR
                    y: face.cy + Math.sin(angle) * orbitR * face.tilt
                    z: back ? 1 : 3
                    readonly property color col: FaceKit.tone(lvl)
                    // corona = temperature
                    FaceDisc {
                        visible: pl.temp > 0
                        readonly property real cr: pl.r + 4 + FaceKit.clamp((pl.temp - 35) / 50) * 16
                        cx: 0; cy: 0; radius: cr; mid: pl.r * 0.6 / cr
                        c0: FaceKit.a(FaceKit.heat(pl.temp), 0.55)
                        c1: FaceKit.a(FaceKit.heat(pl.temp), 0.55)
                        c2: FaceKit.a(FaceKit.heat(pl.temp), 0)
                    }
                    // the sphere, lit from the star
                    FaceDisc {
                        readonly property real dl: Math.max(1, Math.hypot(face.cx - pl.x, face.cy - pl.y))
                        cx: 0; cy: 0; radius: pl.r; mid: 0.45
                        fx: (face.cx - pl.x) / dl * pl.r * 0.45
                        fy: (face.cy - pl.y) / dl * pl.r * 0.45
                        c0: FaceKit.l6; c1: pl.col; c2: FaceKit.magma ? FaceKit.l4 : FaceKit.l1
                    }
                    // battery moon: the dark limb covers (1 - charge)
                    Shape {
                        visible: pl.moon
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            id: limb
                            readonly property real k: 1 - FaceKit.clamp(pl.load / 100)
                            readonly property real x0: pl.r - 2 * pl.r * k
                            readonly property real hh: Math.sqrt(Math.max(0, pl.r * pl.r - x0 * x0))
                            strokeColor: "transparent"
                            fillColor: k > 0.001 ? FaceKit.a(FaceKit.void_, 0.85) : "transparent"
                            PathSvg {
                                path: "M " + limb.x0 + " " + (-limb.hh) + " A " + pl.r + " " + pl.r + " 0 "
                                      + (limb.x0 < 0 ? 1 : 0) + " 1 " + limb.x0 + " " + limb.hh + " Z"
                            }
                        }
                    }
                    Rectangle {
                        visible: pl.moon && face.charging
                        x: Theme.px(-pl.r - 2.5); y: Theme.px(-pl.r - 2.5)
                        width: Theme.px(2 * (pl.r + 2.5)); height: width; radius: width / 2
                        color: "transparent"; border.width: Theme.strokeW(0.8); border.color: FaceKit.a(FaceKit.ok, 0.6)
                        antialiasing: true
                    }
                    // fan ring: a dashed ring in a tilted, squashed plane; the
                    // dash turns by rotating the ring (a transform, not a path)
                    Item {
                        visible: pl.rpm > 0
                        rotation: -20
                        Item {
                            transform: Scale { yScale: 0.34 }
                            Shape {
                                rotation: pl.fanRot
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: FaceKit.a(FaceKit.lvFan(pl.rpm, face.sy) ? FaceKit.tone(FaceKit.lvFan(pl.rpm, face.sy)) : FaceKit.l0, 0.85)
                                    strokeWidth: 1.3; fillColor: "transparent"   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                                    strokeStyle: ShapePath.DashLine; dashPattern: [3 / 1.3, 2.5 / 1.3]
                                    PathAngleArc { centerX: 0; centerY: 0; radiusX: pl.r + 6; radiusY: pl.r + 6; startAngle: 0; sweepAngle: 360 }
                                }
                            }
                        }
                    }
                    FaceLabel {
                        readonly property bool onRight: pl.x < 268
                        bx: onRight ? pl.r + 6 : -pl.r - 6
                        by: -pl.r - 1
                        align: onRight ? "left" : "right"
                        text: pl.tag + " " + pl.val
                        fam: "num"; px: 8.5; w: 600
                        color: pl.lvl ? FaceKit.peak(pl.lvl) : FaceKit.text
                    }
                }

                // the star: case temperature is its corona, the ring is the state pip
                Item {
                    z: 2
                    readonly property color hcS: FaceKit.heat((face.sy ? face.sy.caseTempC : 40) + 10)
                    FaceDisc {
                        cx: face.cx; cy: face.cy
                        radius: 34 + FaceKit.clamp(((face.sy ? face.sy.caseTempC : 40) - 40) / 35) * 14
                        mid: 0.25
                        c0: FaceKit.a(FaceKit.l6, 0.95); c1: FaceKit.a(parent.hcS, 0.55); c2: FaceKit.a(parent.hcS, 0)
                    }
                    Rectangle { x: face.cx - 30; y: Theme.px(face.cy - 0.5); width: 60; height: 1; color: FaceKit.a(FaceKit.l6, 0.55) }
                    Rectangle { x: Theme.px(face.cx - 0.5); y: face.cy - 24; width: 1; height: 48; color: FaceKit.a(FaceKit.l6, 0.55) }
                    Rectangle { x: face.cx - 6; y: face.cy - 6; width: 12; height: 12; radius: 6; color: FaceKit.l6; antialiasing: true }
                    Rectangle {
                        x: face.cx - 13; y: face.cy - 13; width: 26; height: 26; radius: 13
                        color: "transparent"; border.width: 1
                        border.color: FaceKit.a(face.band ? FaceKit.ok : FaceKit.pipHot, 0.75)
                        antialiasing: true
                    }
                }

                Planet {
                    id: b0; idx: 0; tag: "CPU"; br: 7
                    load: face.cpu; lvl: FaceKit.lvLoad(face.cpu)
                    temp: face.sy ? face.sy.cpuTempC : 0
                    rpm: face.sy ? face.sy.cpuFanRpm : 0; fanRot: face.fanCpu
                    angle: face.ang0; val: face.cpu + "%"
                }
                Planet {
                    id: b1; idx: 1; tag: "GPU"; br: 6.5
                    visible: face.sy ? face.sy.hasGpu : false
                    load: face.gpu; lvl: FaceKit.lvLoad(face.gpu)
                    temp: face.sy ? face.sy.gpuTempC : 0
                    rpm: face.sy ? face.sy.gpuFanRpm : 0; fanRot: -face.fanGpu
                    angle: face.ang1; val: face.gpu + "%"
                }
                Planet {
                    id: b2; idx: 2; tag: "MEM"; br: 6
                    load: face.mem; lvl: FaceKit.lvLoad(face.mem)
                    temp: face.sy ? face.sy.memTempC : 0
                    angle: face.ang2
                    val: {
                        var t = face.sy ? String(face.sy.memText) : "";
                        var mm = t.match(/([0-9.]+)/);
                        return mm ? parseFloat(mm[1]).toFixed(1) + "G" : face.mem + "%";
                    }
                }
                Planet {
                    id: b3; idx: 3; tag: "DSK"; br: 5
                    load: face.disk; lvl: FaceKit.lvLoad(face.disk)
                    angle: face.ang3; val: face.disk + "%"
                }
                Planet {
                    id: b4; idx: 4; tag: "BAT"; br: 5.5; moon: true
                    visible: face.sy ? face.sy.hasBattery : false
                    load: face.bat; lvl: FaceKit.lvBat(face.bat, face.charging)
                    angle: face.ang4; val: face.bat + "%"
                }

                // the comet: network. Tail points away from the star, length = throughput.
                Item {
                    id: cometItem
                    z: 4
                    visible: face.sy ? face.sy.hasNet : false
                    readonly property real ecc: 0.62
                    readonly property real cr: 140 * (1 - ecc * ecc) / (1 + ecc * Math.cos(face.comet))
                    readonly property real hx: face.cx + Math.cos(face.comet + 2.4) * cr - 40
                    readonly property real hy: face.cy + Math.sin(face.comet + 2.4) * cr * face.tilt * 1.4
                    readonly property real tl: 10 + Math.log(face.netK + 1) / Math.LN10 * 16
                    readonly property real ta: Math.atan2(hy - face.cy, hx - face.cx)
                    Rectangle {
                        x: cometItem.hx; y: Theme.px(cometItem.hy - 1.2)
                        width: cometItem.tl; height: Theme.px(2.4); radius: 1.2
                        transformOrigin: Item.Left
                        rotation: cometItem.ta * 180 / Math.PI
                        antialiasing: true
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: FaceKit.a(FaceKit.l0, 0.9) }
                            GradientStop { position: 1; color: FaceKit.a(FaceKit.l0, 0) }
                        }
                    }
                    Rectangle {
                        x: Theme.px(cometItem.hx - 2.2); y: Theme.px(cometItem.hy - 2.2); width: Theme.px(4.4); height: Theme.px(4.4); radius: 2.2
                        color: FaceKit.l6; antialiasing: true
                    }
                    FaceLabel {
                        readonly property bool onLeft: cometItem.hx < 250
                        bx: cometItem.hx + (onLeft ? 6 : -6); by: cometItem.hy + 12
                        align: onLeft ? "left" : "right"
                        text: "NET " + (face.sy ? face.sy.netText : "")
                        fam: "num"; px: 8; color: FaceKit.l0
                    }
                }
            }
        }

        // ── the catalogue ───────────────────────────────────────────
        FaceLabel {
            id: catLab
            bx: 22; by: 380
            text: qsTr("CATALOGUE · %1 BODIES").arg(catalogue.rows.length)
            fam: "tech"; px: 7.5; w: 700; color: FaceKit.dim; track: 2
        }
        Rectangle { x: 22 + catLab.width + 8; y: 377; width: 304 - catLab.width - 8; height: 1; color: FaceKit.a(FaceKit.seam, 0.45) }
        Rectangle { x: 325; y: 374; width: 1; height: 6; color: FaceKit.a(FaceKit.seam, 0.45) }

        Item {
            id: catalogue
            readonly property var sysRef: face.sy
            // [id, code, name, [[text, level], ...]]   level -1 = the in-band green
            readonly property var rows: {
                var S = catalogue.sysRef;
                if (!S) return [];
                var out = [];
                var cpuV = [[S.cpuPercent + "%", FaceKit.lvLoad(S.cpuPercent)]];
                if (S.cpuTempC > 0) cpuV.push([S.cpuTempC + "°C", FaceKit.lvTemp(S.cpuTempC)]);
                if (S.cpuFanRpm > 0) cpuV.push([S.cpuFanRpm + " rpm", FaceKit.lvFan(S.cpuFanRpm, S)]);
                out.push(["cpu", "CPU", qsTr("Processor"), cpuV]);
                if (S.hasGpu) {
                    var g = [[S.gpuText, FaceKit.lvLoad(S.gpuPercent)]];
                    if (S.gpuTempC > 0) g.push([S.gpuTempC + "°C", FaceKit.lvTemp(S.gpuTempC)]);
                    if (S.gpuFanRpm > 0) g.push([S.gpuFanRpm + " rpm", FaceKit.lvFan(S.gpuFanRpm, S)]);
                    out.push(["gpu", "GPU", qsTr("Graphics"), g]);
                }
                var mv = [[S.memText || (S.memPercent + "%"), FaceKit.lvLoad(S.memPercent)]];
                if (S.memTempC > 0) mv.push([S.memTempC + "°C", FaceKit.lvTemp(S.memTempC)]);
                out.push(["mem", "MEM", qsTr("Memory"), mv]);
                out.push(["dsk", "DSK", qsTr("Storage"), [[S.diskText || (S.diskPercent + "%"), FaceKit.lvLoad(S.diskPercent)]]]);
                if (S.hasBattery)
                    out.push(["bat", "BAT", qsTr("Battery"), [[FaceKit.batShort(S), FaceKit.lvBat(S.batteryPercent, S.batteryCharging)]]]);
                if (S.hasNet)
                    out.push(["net", "NET", FaceKit.netDetail(S), [[S.netText, 0]]]);
                var core = [];
                if (S.caseTempC > 0) core.push([S.caseTempC + "°C", FaceKit.lvCase(S.caseTempC)]);
                core.push(FaceKit.inBand(S) ? [qsTr("in band"), -1] : [qsTr("OUT OF BAND"), 2]);
                out.push(["core", "STAR", qsTr("Case"), core]);
                var snd = FaceKit.soundName(S);
                if (snd.length > 0)
                    out.push(["snd", "SND", qsTr("Sound"), [[S.muted ? qsTr("muted") : snd, 0]]]);
                var bt = FaceKit.btNames(S);
                if (bt.length > 0)
                    out.push(["bt", "BT", qsTr("Bluetooth"), [[bt, 0]]]);
                if (S.uptimeText.length > 0)
                    out.push(["scr", "SCR", qsTr("Screen time"), [[qsTr("%1 since boot").arg(S.uptimeText), 0]]]);
                return out;
            }
            Repeater {
                model: catalogue.rows
                Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property real by: 404 + index * 24.5
                    readonly property string rid: modelData[0]
                    readonly property int firstLv: modelData[3][0][1] > 0 ? modelData[3][0][1] : 0
                    // glyph
                    Item {
                        visible: row.rid === "net"
                        Rectangle {
                            x: 23; y: Theme.px(row.by - 1 - 0.8); width: Math.hypot(8, 5); height: Theme.px(1.6)
                            transformOrigin: Item.Left; rotation: -32
                            color: FaceKit.a(FaceKit.l0, 0.9); antialiasing: true
                        }
                        Rectangle { x: 21; y: row.by - 3; width: 4; height: 4; radius: 2; color: FaceKit.l6 }
                    }
                    Item {
                        visible: row.rid === "snd" || row.rid === "bt" || row.rid === "scr"
                        Rectangle { x: 25; y: row.by - 5; width: Theme.px(1.5); height: Theme.px(1.5); color: FaceKit.a(FaceKit.l6, 0.7) }
                        Rectangle { x: 22; y: Theme.px(row.by - 4.4); width: Theme.px(7.5); height: Theme.px(0.6); color: FaceKit.a(FaceKit.l6, 0.7) }
                        Rectangle { x: Theme.px(25.5); y: row.by - 8; width: Theme.px(0.6); height: Theme.px(7.5); color: FaceKit.a(FaceKit.l6, 0.7) }
                    }
                    Rectangle {
                        visible: ["net", "snd", "bt", "scr"].indexOf(row.rid) < 0
                        readonly property real rr: row.rid === "core" ? 4.5 : 3.8
                        x: 26 - rr; y: row.by - 4 - rr; width: 2 * rr; height: width; radius: rr
                        color: row.rid === "core" ? FaceKit.l6 : FaceKit.tone(row.firstLv)
                        antialiasing: true
                    }
                    FaceLabel {
                        bx: 38; by: row.by
                        text: row.modelData[1]
                        fam: "num"; px: 8; w: 600; color: FaceKit.dim
                    }
                    FaceLabel {
                        bx: 70; by: row.by
                        text: row.modelData[2]
                        px: 11
                        color: row.rid === "net" ? FaceKit.okDim : FaceKit.muted
                        maxW: row.rid === "net" ? 90 : 120
                    }
                    Row {
                        id: vals
                        layoutDirection: Qt.RightToLeft
                        spacing: 10
                        x: 326 - width
                        Repeater {
                            model: row.modelData[3].slice().reverse()
                            Text {
                                renderType: Theme.textCrisp
                                required property var modelData
                                y: row.by - baselineOffset
                                text: modelData[0]
                                textFormat: Text.PlainText
                                font.family: FaceKit.fNum
                                font.pixelSize: Theme.typePx(11)
                                font.weight: 600
                                font.features: { "tnum": 1 }
                                color: modelData[1] === -1 ? FaceKit.okDim
                                     : modelData[1] > 0 ? FaceKit.peak(modelData[1]) : FaceKit.text
                            }
                        }
                    }
                }
            }
        }
    }
}
