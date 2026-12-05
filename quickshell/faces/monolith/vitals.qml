// MONOLITH · System vitals (widget themes, 2026-11-20). One headline
// reading carved out of a live trace display, with a micro-grid of the
// rest. Tap the display to cycle the headline (cpu → gpu → cpu temp → gpu
// temp → memory → network); anything out of band (level 2) takes the slab
// by itself. Mockup drawMonolith(); mockup coordinates via `m`.
//
// The traces are paths rebuilt when Sys publishes a sample (every 2 s while
// the card is shown); between samples they slide left by a transform off
// the ambient clock, so the display scrolls without re-tessellating.
import QtQuick
import QtQuick.Shapes
import "../.."
import "."

Item {
    id: face
    property var host: null
    implicitHeight: 648

    readonly property var sys: host && host.sys ? host.sys : null
    readonly property bool motion: host ? host.motionOn === true : false

    FaceAmbient { id: amb; active: face.motion }

    // ── the headline ────────────────────────────────────────────────
    readonly property var keys: ["cpu", "gpu", "cpuT", "gpuT", "mem", "net"]
    property int pin: 0
    function cycle() {
        var k = (face.pin + 1) % face.keys.length;
        // skip what this machine cannot report
        for (var i = 0; i < face.keys.length; i++) {
            if (face.available(face.keys[k])) break;
            k = (k + 1) % face.keys.length;
        }
        face.pin = k;
    }
    function available(k) {
        if (!face.sys) return false;
        if (k === "gpu") return face.sys.hasGpu;
        if (k === "cpuT") return face.sys.cpuTempC > 0;
        if (k === "gpuT") return face.sys.gpuTempC > 0;
        if (k === "net") return face.sys.hasNet;
        return true;
    }
    readonly property string autoKey: {
        if (!face.sys) return "";
        var hot = [["cpuT", face.sys.cpuTempC > 0 ? FaceKit.lvTemp(face.sys.cpuTempC) : 0],
                   ["gpuT", face.sys.gpuTempC > 0 ? FaceKit.lvTemp(face.sys.gpuTempC) : 0],
                   ["ramT", face.sys.memTempC > 0 ? FaceKit.lvTemp(face.sys.memTempC) : 0],
                   ["cpu", FaceKit.lvLoad(face.sys.cpuPercent)],
                   ["gpu", face.sys.hasGpu ? FaceKit.lvLoad(face.sys.gpuPercent) : 0],
                   ["bat", face.sys.hasBattery ? FaceKit.lvBat(face.sys.batteryPercent, face.sys.batteryCharging) : 0]];
        for (var i = 0; i < hot.length; i++)
            if (hot[i][1] === 2) return hot[i][0];
        return "";
    }
    readonly property bool auto: autoKey !== ""
    readonly property string key: auto ? autoKey : keys[pin]

    // A short GPU history kept by the view (Sys keeps none): one sample per
    // published gpuPercent, the same cap Sys uses.
    property var histGpu: []
    Connections {
        target: face.sys
        ignoreUnknownSignals: true
        function onGpuPercentChanged() {
            var a = face.histGpu.slice();
            a.push(face.sys.gpuPercent);
            if (a.length > 36) a.splice(0, a.length - 36);
            face.histGpu = a;
        }
        function onHistCpuChanged() {
            var now = amb.t;
            face.sampleGap = face.lastSampleT >= 0 && now > face.lastSampleT
                             ? Math.max(0.5, Math.min(10, now - face.lastSampleT)) : face.sampleGap;
            face.lastSampleT = now;
        }
    }
    property real lastSampleT: -1
    property real sampleGap: 2
    // 0..1 of the way to the next sample (scrolls the traces between samples)
    readonly property real phase: motion && lastSampleT >= 0
                                  ? Math.max(0, Math.min(1, (amb.t - lastSampleT) / sampleGap)) : 0

    function netMap(v) { return Math.max(0, Math.min(1, v / 100)); }   // histNet is netPercent

    readonly property var mt: {
        var s = face.sys;
        if (!s) return { label: "", num: "—", unit: "", lvl: 0, hist: [], fmt: function (v) { return ""; }, map: function (v) { return 0; } };
        var pct = function (v) { return Math.round(v) + "%"; };
        var deg = function (v) { return Math.round(v) + "°C"; };
        var lin = function (v) { return v / 100; };
        var tmap = function (v) { return FaceKit.clamp((v - 30) / 70); };
        switch (key) {
        case "cpu": return { label: qsTr("PROCESSOR · LOAD"), num: String(s.cpuPercent), unit: "%", lvl: FaceKit.lvLoad(s.cpuPercent), hist: s.histCpu, fmt: pct, map: lin };
        case "gpu": return { label: qsTr("GRAPHICS · LOAD"), num: String(s.gpuPercent), unit: "%", lvl: FaceKit.lvLoad(s.gpuPercent), hist: face.histGpu, fmt: pct, map: lin };
        case "cpuT": return { label: qsTr("CPU · TEMPERATURE"), num: String(s.cpuTempC), unit: "°C", lvl: FaceKit.lvTemp(s.cpuTempC), hist: s.histTemp, fmt: deg, map: tmap };
        case "gpuT": return { label: qsTr("GPU · TEMPERATURE"), num: String(s.gpuTempC), unit: "°C", lvl: FaceKit.lvTemp(s.gpuTempC), hist: s.histTemp, fmt: deg, map: tmap };
        case "ramT": return { label: qsTr("RAM · TEMPERATURE"), num: String(s.memTempC), unit: "°C", lvl: FaceKit.lvTemp(s.memTempC), hist: s.histTemp, fmt: deg, map: tmap };
        case "mem": return { label: qsTr("MEMORY · IN USE"), num: (function () { var m = String(s.memText || "").match(/[0-9.]+/); return m ? m[0] : String(s.memPercent); })(), unit: String(s.memText || "").match(/[0-9.]+/) ? "GB" : "%", lvl: FaceKit.lvLoad(s.memPercent), hist: s.histMem, fmt: pct, map: lin };
        case "bat": return { label: qsTr("BATTERY · RESERVE"), num: String(s.batteryPercent), unit: "%", lvl: FaceKit.lvBat(s.batteryPercent, s.batteryCharging), hist: face.host ? face.host.histBat || [] : [], fmt: pct, map: lin };
        default: {
            var mt = String(s.netText || "—").match(/^\s*([0-9.]+)\s*(\S+)/);
            return { label: qsTr("NETWORK · THROUGHPUT"), num: mt ? mt[1] : "—", unit: mt ? mt[2] : "", lvl: 0, hist: s.histNet, fmt: function (v) { return Math.round(v) + "% of peak"; }, map: face.netMap };
        }
        }
    }

    // display geometry (mockup)
    readonly property real gx: 14
    readonly property real gy: 44
    readonly property real gw: 320
    readonly property real gh: 262
    readonly property real step: gw / 56

    function traceXY(arr, map) {
        var pts = [], n = arr ? arr.length : 0;
        for (var j = 0; j < n; j++) {
            var age = n - 1 - j;
            pts.push(Qt.point(face.gx + face.gw - 10 - age * face.step,
                              face.gy + face.gh - 12 - map(Number(arr[j])) * (face.gh - 30)));
        }
        return pts;
    }

    FaceSlab { r: 4 }

    Item {
        id: m
        x: -6; y: -6
        width: 348; height: face.height + 12

        // head
        Rectangle {
            x: 22; y: 23; width: 7; height: 7; radius: 3.5; antialiasing: true
            color: face.sys && FaceKit.inBand(face.sys) ? FaceKit.ok : FaceKit.pipHot
        }
        FaceLabel {
            bx: 35; by: 30; text: qsTr("SYSTEM")
            fam: "tech"; px: 9; w: 700; color: FaceKit.dim; track: 2.4
        }
        FaceLabel {
            bx: 326; by: 30; align: "right"
            text: face.sys && face.sys.uptimeText ? qsTr("Up %1").arg(face.sys.uptimeText) : ""
            fam: "num"; px: 10; color: FaceKit.muted
        }

        // ── the seismograph ─────────────────────────────────────────
        Item {
            id: graph
            x: face.gx; y: face.gy; width: face.gw; height: face.gh
            clip: true
            Rectangle { anchors.fill: parent; color: FaceKit.a(FaceKit.void_, 0.55) }
            Repeater {
                model: Math.ceil(face.gw / 16)
                Rectangle { required property int index; x: index * 16; width: 1; height: face.gh; color: FaceKit.a(FaceKit.l4, 0.10) }
            }
            Repeater {
                model: Math.ceil(face.gh / 16)
                Rectangle { required property int index; y: index * 16; width: face.gw; height: 1; color: FaceKit.a(FaceKit.l4, 0.10) }
            }
            Rectangle { y: Theme.px(face.gh / 2); width: face.gw; height: 1; color: FaceKit.a(FaceKit.l4, 0.22) }

            // traces, in mockup coordinates, sliding left between samples
            Item {
                x: -face.gx - face.phase * face.step; y: -face.gy
                width: 348; height: 660
                component Trace: Shape {
                    id: tr
                    property var pts: []
                    property color col: FaceKit.l5
                    property real lw: 1.2
                    property real alpha: 1
                    property bool dashed: false
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: FaceKit.a(tr.col, tr.alpha * 0.25); strokeWidth: tr.lw * 4
                        fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                        strokeStyle: tr.dashed ? ShapePath.DashLine : ShapePath.SolidLine
                        dashPattern: [3 / (tr.lw * 4), 3 / (tr.lw * 4)]
                        PathPolyline { path: tr.pts }
                    }
                    ShapePath {
                        strokeColor: FaceKit.a(tr.col, tr.alpha); strokeWidth: tr.lw
                        fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
                        strokeStyle: tr.dashed ? ShapePath.DashLine : ShapePath.SolidLine
                        dashPattern: [3 / tr.lw, 3 / tr.lw]
                        PathPolyline { path: tr.pts }
                    }
                }
                Trace {
                    visible: face.sys && face.sys.hasNet
                    pts: face.sys ? face.traceXY(face.sys.histNet, face.netMap) : []
                    col: FaceKit.l4; lw: 1; alpha: 0.8; dashed: true
                }
                Trace {
                    visible: face.sys && face.sys.hasGpu
                    pts: face.traceXY(face.histGpu, function (v) { return v / 100; })
                    col: FaceKit.l0; lw: 1.2; alpha: 0.7
                }
                Trace {
                    id: cpuTrace
                    pts: face.sys ? face.traceXY(face.sys.histCpu, function (v) { return v / 100; }) : []
                    col: FaceKit.l5; lw: 1.6; alpha: 1
                }
                Rectangle {
                    readonly property var last: cpuTrace.pts.length ? cpuTrace.pts[cpuTrace.pts.length - 1] : Qt.point(-20, -20)
                    x: Theme.px(last.x - 2.6); y: Theme.px(last.y - 2.6); width: Theme.px(5.2); height: Theme.px(5.2); radius: 2.6
                    color: FaceKit.l6; antialiasing: true
                }
            }

            // tap the display to cycle the headline (consumes the tap so the
            // chip does not also open the hardware panel)
            MouseArea { anchors.fill: parent; onClicked: face.cycle() }
        }
        Rectangle {
            x: face.gx; y: face.gy; width: face.gw; height: face.gh
            color: "transparent"; border.width: 1; border.color: FaceKit.a(FaceKit.seam, 0.5)
        }

        // ── the slab number, the headline's own trace etched across it ──
        SlabText {
            id: slab
            text: face.mt.num
            px: 132; maxW: 250; minPx: 60
            readonly property real uW: unitM.advanceWidth
            bx: face.gx + (face.gw - (slab.textW + uW + 6)) / 2
            by: face.gy + 188
            lvl: face.mt.lvl
            t: amb.t; motion: face.motion; scan: 40
            Item {
                x: -face.phase * face.step
                width: 348; height: 660
                Shape {
                    id: etchShape
                    preferredRendererType: Shape.CurveRenderer
                    readonly property var pts: face.traceXY(face.mt.hist, face.mt.map)
                    ShapePath {
                        strokeColor: FaceKit.a(FaceKit.void_, 0.7); strokeWidth: 2.4   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                        fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: etchShape.pts }
                    }
                    ShapePath {
                        strokeColor: FaceKit.a(FaceKit.l6, 0.5); strokeWidth: 0.8   // pixel-lint: vector — curved or diagonal stroke: the width is a weight, not a grid edge
                        fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: etchShape.pts }
                    }
                }
            }
        }
        TextMetrics { id: unitM; font.family: FaceKit.fTech; font.weight: 700; font.pixelSize: Theme.typePx(18); text: face.mt.unit }
        FaceLabel {
            bx: slab.bx + slab.textW + 6; by: face.gy + 188 - slab.fitPx * 0.52
            text: face.mt.unit
            fam: "tech"; px: 18; w: 700
            color: face.mt.lvl ? FaceKit.peak(face.mt.lvl) : FaceKit.l5
        }

        FaceLabel {
            bx: 174; by: 70; align: "center"
            text: face.mt.label
            fam: "tech"; px: 9; w: 700; track: 3
            color: face.mt.lvl ? FaceKit.peak(face.mt.lvl) : FaceKit.dim
        }
        FaceLabel {
            visible: face.auto && (!face.motion || Math.sin(amb.t * 6) > -0.3)
            bx: 174; by: 84; align: "center"
            text: qsTr("OUT OF BAND · TOOK THE SLAB")
            fam: "tech"; px: 7; w: 700; color: FaceKit.hot; track: 1.6
        }
        FaceLabel {
            bx: 174; by: 258; align: "center"
            text: {
                var h = face.mt.hist || [], pk = 0;
                for (var i = 0; i < h.length; i++) pk = Math.max(pk, Number(h[i]));
                return qsTr("peak %1 · last %2 s").arg(face.mt.fmt(pk)).arg(Math.round(h.length * face.sampleGap));
            }
            fam: "num"; px: 9.5; color: FaceKit.dim
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 348 - 322
            y: 296 - legendCpu.baselineOffset
            spacing: 0
            component Leg: Text {
                renderType: Theme.textCrisp
                property real gapR: 0
                font.family: FaceKit.fNum; font.pixelSize: Theme.typePx(9); font.features: { "tnum": 1 }
                rightPadding: gapR
            }
            Leg { id: legendCpu; text: "━ CPU"; font.weight: 600; color: FaceKit.l5; gapR: 4 }
            Leg { text: face.sys ? face.sys.cpuPercent + "%" : ""; color: FaceKit.text; gapR: 14 }
            Leg { visible: face.sys && face.sys.hasGpu; text: "━ GPU"; font.weight: 600; color: FaceKit.l0; gapR: 4 }
            Leg { visible: face.sys && face.sys.hasGpu; text: face.sys ? face.sys.gpuPercent + "%" : ""; color: FaceKit.text; gapR: 14 }
            Leg { visible: face.sys && face.sys.hasNet; text: "┅ NET"; font.weight: 600; color: FaceKit.l4; gapR: 4 }
            Leg { visible: face.sys && face.sys.hasNet; text: face.sys ? face.sys.netText : ""; color: FaceKit.text }
        }

        // left rail: the machined ruler
        RailRuler { y0: 320; y1: 640 }

        // ── the micro grid ──────────────────────────────────────────
        readonly property var cells: {
            var s = face.sys, out = [];
            if (!s) return out;
            out.push([qsTr("PROCESSOR"), s.cpuPercent + "%", s.cpuPercent / 100, FaceKit.lvLoad(s.cpuPercent)]);
            if (s.hasGpu) out.push([qsTr("GRAPHICS"), s.gpuText || (s.gpuPercent + "%"), s.gpuPercent / 100, FaceKit.lvLoad(s.gpuPercent)]);
            out.push([qsTr("MEMORY"), s.memText || (s.memPercent + "%"), s.memPercent / 100, FaceKit.lvLoad(s.memPercent)]);
            out.push([qsTr("STORAGE"), s.diskText || (s.diskPercent + "%"), s.diskPercent / 100, FaceKit.lvLoad(s.diskPercent)]);
            if (s.cpuTempC > 0) out.push([qsTr("CPU TEMP"), s.cpuTempC + "°C", s.cpuTempC / 100, FaceKit.lvTemp(s.cpuTempC)]);
            if (s.gpuTempC > 0) out.push([qsTr("GPU TEMP"), s.gpuTempC + "°C", s.gpuTempC / 100, FaceKit.lvTemp(s.gpuTempC)]);
            if (s.memTempC > 0) out.push([qsTr("RAM TEMP"), s.memTempC + "°C", s.memTempC / 100, FaceKit.lvTemp(s.memTempC)]);
            if (s.caseTempC > 0) out.push([qsTr("CASE TEMP"), s.caseTempC + "°C", s.caseTempC / 100, FaceKit.lvCase(s.caseTempC)]);
            if (s.cpuFanRpm > 0) out.push([qsTr("CPU FAN"), s.cpuFanRpm + " rpm", FaceKit.fanFrac(s.cpuFanRpm, s), FaceKit.lvFan(s.cpuFanRpm, s)]);
            if (s.gpuFanRpm > 0) out.push([qsTr("GPU FAN"), s.gpuFanRpm + " rpm", FaceKit.fanFrac(s.gpuFanRpm, s), FaceKit.lvFan(s.gpuFanRpm, s)]);
            if (s.hasBattery) out.push([qsTr("BATTERY"), FaceKit.batShort(s), s.batteryPercent / 100, FaceKit.lvBat(s.batteryPercent, s.batteryCharging)]);
            if (s.hasNet) out.push([qsTr("NETWORK"), s.netText, s.netPercent / 100, 0]);
            return out;
        }
        Repeater {
            model: m.cells
            Item {
                required property var modelData
                required property int index
                readonly property int c: index % 2
                readonly property real cxp: 26 + c * 152
                readonly property real cyp: 318 + Math.floor(index / 2) * 36
                MonoCell {
                    x: parent.cxp; y: parent.cyp; w: 144; valSize: 12.5
                    tag: modelData[0]; val: modelData[1]
                    frac: modelData[2]; lv: modelData[3]
                }
                FaceLabel {
                    visible: modelData[0] === qsTr("NETWORK")
                    bx: parent.cxp + 144; by: parent.cyp + 10; align: "right"; maxW: 70
                    text: face.sys ? FaceKit.netDetail(face.sys) : ""
                    px: 8; color: face.sys && FaceKit.netOk(face.sys) ? FaceKit.okDim : FaceKit.dim
                }
                // charging bolt
                Shape {
                    visible: modelData[0] === qsTr("BATTERY") && face.sys && face.sys.batteryCharging
                    x: parent.cxp + 144 - 6; y: parent.cyp + 1
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"; fillColor: FaceKit.ok
                        startX: 5; startY: 0
                        PathLine { x: 0; y: 7 }
                        PathLine { x: 4; y: 7 }
                        PathLine { x: 2; y: 13 }
                        PathLine { x: 8; y: 5 }
                        PathLine { x: 4; y: 5 }
                        PathLine { x: 5; y: 0 }
                    }
                }
                Rectangle {
                    visible: parent.c === 0
                    x: parent.cxp + 148; y: parent.cyp + 2; width: 1; height: 30
                    color: FaceKit.a(FaceKit.seam, 0.3)
                }
            }
        }

        // ── the text rows ───────────────────────────────────────────
        Rectangle { x: 26; y: 536; width: 300; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        readonly property var rows: {
            var s = face.sys, out = [];
            if (!s) return out;
            var snd = FaceKit.soundName(s);
            if (snd) out.push([qsTr("SOUND"), s.muted ? qsTr("muted") : "", snd]);
            var bt = FaceKit.btNames(s);
            if (bt) out.push([qsTr("BLUETOOTH"), "", bt]);
            if (s.uptimeText) out.push([qsTr("SCREEN TIME"), qsTr("since boot"), s.uptimeText]);
            return out;
        }
        Repeater {
            model: m.rows
            Item {
                required property var modelData
                required property int index
                readonly property real ry: 548 + index * 21
                FaceLabel {
                    bx: 26; by: parent.ry; text: modelData[0]
                    fam: "tech"; px: 6.8; w: 700; color: FaceKit.dim; track: 1.5
                }
                FaceLabel {
                    id: rv
                    bx: 326; by: parent.ry + 1; align: "right"; maxW: 180
                    text: modelData[2]
                    fam: "num"; px: 10.5; w: 600; color: FaceKit.text
                }
                FaceLabel {
                    visible: modelData[1] !== ""
                    bx: 326 - rv.width - 7; by: parent.ry + 1; align: "right"
                    text: modelData[1]
                    px: 9.5; color: FaceKit.dim
                }
            }
        }
        Rectangle { x: 26; y: 618; width: 300; height: 1; color: FaceKit.a(FaceKit.seam, 0.4) }
        Barcode { x: 26; y: 626; seed: 77; span: 94 }
        FaceLabel {
            bx: 326; by: 636; align: "right"
            text: qsTr("NX-SYS · %1 CH · HEADLINE %2").arg(m.cells.length + m.rows.length)
                  .arg(face.auto ? qsTr("AUTO") : face.keys[face.pin].toUpperCase())
            fam: "tech"; px: 6.5; w: 500; color: FaceKit.dim; track: 1.2
        }
    }
}
