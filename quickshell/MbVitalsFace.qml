// MbVitalsFace.qml - BLACK FROM THE GLASS: the Vitals card's face (the owner's locked look, 12-11; the spec is the page
// scratch/lux-theme-1211/page/index.html, lane "Polished": every size, gap and tone below is that page's CSS).
//   the gauges       each in a TILE pool; the dial is a round DEEP pool inside it: a 2.4 px track, the reading as a
//                    white arc that builds from faint to solid, a white point at the reading. Hot = the whole arc at
//                    full white and a small white HOT tag by the label (never a colour)
//   the live graphs  each on a DEEP bed: a smooth white line that builds from the oldest sample to the newest and
//                    ends in a white point; a second series is dotted; the scale sits in a gutter at the left
//   the cores        solid dark columns in their own deep bed
//   top consumers    two tile pools; each share is a 2 px bar of the same building white
//   machine, system  tile pools, the same bar, the small facts
// Every number is drawn from the host's `vitView` (VitalsModel.js), exactly what MxVitalsFace reads; a host with no
// `vitView` keeps the old card's content (the machine meters and the CPU trace) in the same look.
// Nothing animates on its own: a reading steps to its new value when it changes (MxEase) and is static again.
pragma ComponentBehavior: Bound
import QtQuick
import "MbPaint.js" as MbPaint

Item {
    id: vf
    required property var wc                      // the WidgetColumn
    readonly property int minH: vf.sz === 0 ? 0 : 320
    readonly property var view: vf.wc.h("vitView", null)
    readonly property bool hasView: vf.view !== null
    readonly property int sz: vf.wc.sz("vitals")
    readonly property bool sec: vf.hasView && vf.sz > 0
    readonly property var graphs: vf.hasView ? vf.view.graphs : []
    readonly property var statsList: vf.hasView ? vf.view.stats : []
    readonly property var rowsList: vf.hasView ? vf.view.rows : []
    readonly property var topCpu: vf.hasView ? vf.view.topCpu : []
    readonly property var topMem: vf.hasView ? vf.view.topMem : []
    readonly property int padX: 15
    readonly property int padT: 4                  // T-0218: the head row stands on the card's wine line (WidgetColumn's `framed`)
    readonly property string headName: qsTr("Vitals")
    readonly property real headR: vf.hasView ? stateR.width : 0
    readonly property int padB: 17
    readonly property real colW: Math.floor((vCol.width - 12) / 2)
    implicitHeight: vCol.implicitHeight + vf.padT + vf.padB
    property bool statsAll: vf.sz === 2
    readonly property int statsShown: vf.statsAll ? vf.statsList.length : Math.min(6, vf.statsList.length)
    // the painters' tokens
    readonly property var bag: ({ trk: Theme.mbTrk, core: Theme.mbCore, stem: Theme.glassRich, meter: Theme.glassTone && !Theme.glassRich, t2: Theme.mbT2, arc: Theme.mbArcFade, line: Theme.mbLineFade, at: Theme.mbFadeAt, hot: Theme.lmHot, blend: Theme.lmTwoTone ? [Theme.lmBlendFrom, Theme.lmBlendTo] : null, coreHot: Theme.lmTwoTone ? Theme.mxHotAt : 0 })

    function axisOf(top) {
        var m = /([0-9.]+)\s*[–-]\s*([0-9.]+)/.exec(top || "");
        return m ? [m[2], m[1]] : [qsTr("pk"), "0"];
    }
    // two-tone-1212: one signal per fact. A gauge that runs hot carries the tag itself (and its arc turns the colour), so
    // the card's own tag and the tag on that reading's graph title would only say it again.
    readonly property bool gaugeHot: {
        var r = vf.wc.h("vitRings", []);
        for (var i = 0; i < r.length; i++) if ((Number(r[i] && r[i].p) || 0) >= Theme.mxHotAt) return true;
        return false;
    }
    function hotLegend(g) {
        if (!g || !g.legend) return false;
        for (var i = 0; i < g.legend.length; i++) if (g.legend[i].tone === 0 && (g.legend[i].band || 0) >= 1) return true;
        return false;
    }

    component Sub: Item {
        id: sb
        property string text: ""
        property string note: ""
        default property alias extra: sbExtra.data
        width: parent ? parent.width : 0; height: 12
        MbT { x: 4; y: 1 + dy; text: sb.text; px: 9; tone: 3; track: 0.3; caps: true; font.weight: Font.Medium }
        MbT { visible: sb.note !== ""; x: parent.width - 4 - width; y: dy; text: sb.note; px: 10; tone: 3; track: 0.02 }
        Row { id: sbExtra; x: parent.width - 4 - width; height: 12 }
    }
    component Gap: Item { property int h: 8; width: 1; height: h }
    // one reading as a row: its name, its value, its bar of building white
    component BarRow: Item {
        id: br
        property string name: ""
        property string val: ""
        property real v: 0
        property bool hot: false
        width: parent ? parent.width : 0; height: 14 + 5 + 2
        MbT { x: 0; y: dy; width: Math.min(Math.ceil(implicitWidth), parent.width - brV.width - 8); elide: Text.ElideRight; text: br.name; px: 11.5; tone: 0; font.weight: Font.Light }
        MbT { id: brV; x: parent.width - width; y: dy; text: br.val; px: 11.5; tone: 0 }
        MbBar { x: 0; y: 19; width: parent.width; full: br.hot; meter: true
            value: brE.value
            MxEase { id: brE; to: br.v; steps: 5; eps: 0.01 } }
    }

    Column {
        id: vCol
        x: vf.padX; y: vf.padT
        width: parent.width - 2 * vf.padX
        spacing: 0
        Item {
            width: parent.width; height: 14
            Row {
                id: stateR
                x: parent.width - (vf.wc.headIn - vf.padX) - width; y: 1; height: 13
                spacing: 7
                MbDot { visible: vf.hasView && vf.view.inBand; y: 4; tone: "plain" }
                MbHot { visible: vf.hasView && !vf.view.inBand && !(Theme.lmTwoTone && vf.gaugeHot); y: 0 }
                MbT { y: dy; visible: vf.hasView && vf.view.up !== ""; text: vf.hasView ? qsTr("Up %1").arg(vf.view.up) : ""; px: 10.5; tone: 3; track: 0.04 }
            }
        }
        Gap { h: 14 }
        // the gauges
        Row {
            id: rings
            spacing: 12
            width: parent.width
            Repeater {
                // a COUNT, not the array (perf-diag 12-06): the delegates live on, only their bindings update
                model: vf.wc.h("vitRings", []).length
                delegate: MbPool {
                    id: rgw
                    required property int index
                    readonly property var md: vf.wc.h("vitRings", [])[rgw.index] || ({})
                    readonly property int n: Math.max(1, vf.wc.h("vitRings", []).length)
                    readonly property real pv: Math.max(0, Math.min(1, Number(rgw.md.p) || 0))
                    readonly property bool hot: rgw.pv >= Theme.mxHotAt
                    width: Math.floor((rings.width - (rgw.n - 1) * rings.spacing) / rgw.n)
                    height: 136
                    // the owner 12-11: "just the round, not the black box around it" - no tile behind a gauge: the round dish, its
                    // arc and its labels stand straight on the card (this item only lays them out and takes the pointer)
                    kind: "none"; radius: 14
                    HoverHandler { id: rgHov }
                    // the dish: a 76 px round pool of pure black; under the pointer its feather deepens
                    MbPool {
                        id: dish
                        x: vf.wc.mid(rgw.width, 76); y: 12; width: 76; height: 76; radius: 38; kind: "dish"; hover: rgHov.hovered
                        Canvas {
                            id: rgRing
                            x: -4; y: -4; width: 84; height: 84
                            readonly property real p: rgE.value
                            MxEase { id: rgE; to: rgw.pv }
                            readonly property bool hot: rgw.hot
                            readonly property var bag: vf.bag
                            readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                            canvasSize: Qt.size(width, height)
                            renderTarget: Canvas.Image
                            onDprChanged: requestPaint()      // canvasSize is in item units: the Canvas applies the screen's scale itself (times dpr tore it on a live change)
                            onPChanged: requestPaint()
                            onHotChanged: requestPaint()
                            onBagChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: { var g = getContext("2d"); g.reset(); MbPaint.ring(g, rgRing.width, rgRing.p, rgRing.hot, rgRing.bag); }
                            // the figure: 200 weight, 19 px, on the dial's own baseline (48 of 84), its % small beside it
                            Item {
                                readonly property int nw: Math.ceil(rgNum.implicitWidth)
                                readonly property int pw: Math.ceil(rgPct.implicitWidth)
                                width: nw + 1 + pw
                                x: Math.round((84 - width) / 2); y: 48
                                MbT { id: rgNum; x: 0; y: -asc + dy; text: Math.round(rgw.pv * 100); px: 19; tone: 0; track: -0.01; font.weight: Font.ExtraLight }
                                MbT { id: rgPct; x: parent.nw + 1; y: -asc + dy; text: "%"; px: 9; tone: 2 }
                            }
                        }
                    }
                    // the label (and the HOT tag beside it), then the reading under it
                    Row {
                        x: vf.wc.mid(rgw.width, width); y: 97; spacing: 6
                        MbT { y: (rgw.hot ? 1 : 0) + dy; text: rgw.md.n || ""; px: 8.5; tone: 2; track: 0.26; caps: true; font.weight: Font.Medium }
                        MbHot { visible: rgw.hot }
                    }
                    MbT { x: vf.wc.mid(rgw.width, width); y: (rgw.hot ? 111 : 109) + dy; text: rgw.md.t || ""; px: 11; tone: 0; track: 0.02; font.weight: Font.Light }
                }
            }
        }

        // ── the live graphs ──
        Gap { visible: vf.sec; h: 18 }
        Sub { visible: vf.sec; text: qsTr("Live"); note: qsTr("last 72 s") }
        Column {
            visible: vf.sec
            width: parent.width
            spacing: 0
            Repeater {
                model: vf.graphs.length
                delegate: Item {
                    id: gd
                    required property int index
                    readonly property var g: vf.graphs[gd.index]
                    readonly property bool hasCores: !!(gd.g && gd.g.cores)
                    readonly property bool hasNote: !!(gd.g && gd.g.note)
                    readonly property int headH: gd.hasNote ? 14 : 13
                    readonly property int o: gd.hasNote ? 1 : 0
                    readonly property var axis: vf.axisOf(gd.g ? gd.g.top : "")
                    readonly property bool hot: vf.hotLegend(gd.g)
                    width: parent.width
                    height: 16 + gd.headH + 8 + 46 + (gd.hasCores ? 10 + 32 : 0)
                    Item {
                        id: gdHead
                        x: 4; y: 16; width: parent.width - 8; height: gd.headH
                        MbT { id: gdTitle; y: gd.o + dy; text: gd.g ? gd.g.title : ""; px: 9; tone: 2; track: 0.28; caps: true; font.weight: Font.Medium }
                        MbHot { id: gdHot; visible: gd.hot && !(Theme.lmTwoTone && vf.gaugeHot); x: gdTitle.width + 4; y: gd.o }
                        // a long network name gives way to the readings, it never runs under them
                        MbT { visible: gd.hasNote && width >= 24; x: gdTitle.width + 8 + (gdHot.visible ? gdHot.width + 6 : 0); y: dy
                            text: gd.g && gd.g.note ? gd.g.note : ""; px: 10; tone: 3; track: 0.02
                            elide: Text.ElideRight; width: Math.max(0, Math.min(Math.ceil(implicitWidth), gdHead.width - x - gdLegend.width - 8)) }
                        Row {
                            id: gdLegend
                            x: parent.width - width; y: gd.o; height: 13; spacing: 13
                            Repeater {
                                model: gd.g ? gd.g.legend.length : 0
                                delegate: Row {
                                    id: lg
                                    required property int index
                                    readonly property var it: gd.g.legend[lg.index]
                                    spacing: 6; height: 13
                                    MbDot { y: 4; hollow: lg.it.tone !== 0; tone: "plain" }      // a graph legend is a reading, not a state
                                    MbT { y: dy; text: lg.it.text; px: 10.5; tone: lg.it.tone === 0 ? 0 : 2 }
                                }
                            }
                        }
                    }
                    // the bed: a deep pool; the scale right-aligned in a 20 px gutter, so a line never crosses it
                    MbPool {
                        id: bed
                        x: 0; y: 16 + gd.headH + 8; width: parent.width; height: 46; radius: 14; kind: "deep"; plain: true
                        MbT { x: 6 + 20 - width; y: 4 + dy; text: gd.axis[0]; px: 8; tone: 3 }
                        MbT { x: 6 + 20 - width; y: 32 + dy; text: gd.axis[1]; px: 8; tone: 3 }
                        Canvas {
                            id: ch
                            anchors.fill: parent
                            readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                            canvasSize: Qt.size(width, height)
                            renderTarget: Canvas.Image
                            onDprChanged: requestPaint()
                            property var gs: gd.g
                            readonly property var bag: vf.bag
                            readonly property var tip: {
                                var s0 = null, ss = ch.gs && ch.gs.series ? ch.gs.series : [];
                                for (var i = 0; i < ss.length; i++) if (ss[i].tone === 0) s0 = ss[i];
                                return MbPaint.tipOf(ch.width, ch.height, s0);
                            }
                            onGsChanged: requestPaint()
                            onBagChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: MbPaint.graph(getContext("2d"), width, height, ch.gs, ch.bag, 30)
                        }
                        // the end point at the newest value: 5 px of white with a 2 px ring of black
                        Item {
                            visible: ch.tip !== null
                            x: ch.tip ? ch.tip.x : 0; y: ch.tip ? ch.tip.y : 0
                            Rectangle { x: -4.5; y: -4.5; width: 9; height: 9; radius: 4.5; antialiasing: true; color: Theme.mbK0 }
                            Rectangle { x: -2.5; y: -2.5; width: 5; height: 5; radius: 2.5; antialiasing: true; color: Theme.mbW }
                        }
                    }
                    // the cores: their own deep bed, a solid column each
                    MbPool {
                        visible: gd.hasCores
                        x: 0; y: bed.y + 46 + 10; width: parent.width; height: 32; radius: 14; kind: "deep"; plain: true
                        Canvas {
                            id: cr
                            x: 9; y: 7; width: parent.width - 18; height: 18
                            readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                            canvasSize: Qt.size(width, height)
                            renderTarget: Canvas.Image
                            onDprChanged: requestPaint()
                            property var cs: gd.g && gd.g.cores ? gd.g.cores : []
                            readonly property var bag: vf.bag
                            onCsChanged: requestPaint()
                            onBagChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: MbPaint.cores(getContext("2d"), width, height, cr.cs, cr.bag)
                        }
                    }
                }
            }
        }

        // ── who is using it: the top three by processor and by memory ──
        Gap { visible: vf.sec; h: 18 }
        Sub { visible: vf.sec; text: qsTr("Top consumers"); height: 11 }
        Gap { visible: vf.sec; h: 9 }
        Row {
            visible: vf.sec
            width: parent.width
            spacing: 12
            Repeater {
                model: 2
                delegate: MbPool {
                    id: tc
                    required property int index
                    readonly property var list: tc.index === 0 ? vf.topCpu : vf.topMem
                    width: tc.index === 0 ? vf.colW : parent.width - vf.colW - 12
                    height: 9 + tcCol.implicitHeight + 10
                    kind: "tile"; radius: 14; hover: tcHov.hovered
                    HoverHandler { id: tcHov }
                    Column {
                        id: tcCol
                        x: 11; y: 9; width: parent.width - 22
                        spacing: 0
                        Item { width: parent.width; height: 10
                            MbT { y: dy; text: tc.index === 0 ? qsTr("Processor") : qsTr("Memory"); px: 8.5; tone: 2; track: 0.24; caps: true; font.weight: Font.Medium } }
                        Item { visible: tc.list.length === 0; width: parent.width; height: 5 + 14
                            MbT { y: 5 + dy; text: qsTr("Reading processes…"); px: 11.5; tone: 3 } }
                        Repeater {
                            model: tc.list.length
                            delegate: Item {
                                id: tr
                                required property int index
                                readonly property var it: tc.list[tr.index]
                                readonly property real f: Math.max(0, Math.min(1, tr.it ? Number(tr.it.frac) || 0 : 0))
                                width: tcCol.width; height: (tr.index === 0 ? 5 : 9) + 21
                                BarRow { y: tr.index === 0 ? 5 : 9; name: tr.it ? tr.it.name : ""; val: tr.it ? tr.it.val : ""; v: tr.f; hot: tr.f >= Theme.mxHotAt }
                            }
                        }
                    }
                }
            }
        }

        // ── the machine: storage, fans, battery ──
        Gap { visible: mHead.visible; h: 18 }
        Sub { id: mHead; visible: vf.sec && vf.rowsList.length > 0; text: qsTr("Machine"); height: 11 }
        Gap { visible: mHead.visible; h: 9 }
        Grid {
            visible: mHead.visible
            width: parent.width
            columns: 2
            columnSpacing: 12; rowSpacing: 12
            Repeater {
                model: vf.rowsList.length
                delegate: MbPool {
                    id: mr
                    required property int index
                    readonly property var it: vf.rowsList[mr.index]
                    width: (mr.index % 2) === 0 ? vf.colW : vCol.width - vf.colW - 12
                    height: 10 + 21 + 11
                    kind: "tile"; radius: 14; hover: mrHov.hovered
                    HoverHandler { id: mrHov }
                    BarRow { x: 11; y: 10; width: parent.width - 22
                        name: mr.it ? mr.it.label : ""; val: mr.it ? mr.it.val : ""
                        v: Math.max(0, Math.min(1, mr.it ? Number(mr.it.v) || 0 : 0)); hot: !!(mr.it && mr.it.band >= 1) }
                }
            }
        }

        // ── the small facts: load, tasks, swap, VRAM, named temperatures, sound, Bluetooth ──
        Gap { visible: sHead.visible; h: 18 }
        Sub { id: sHead; visible: vf.sec && vf.statsList.length > 0; text: qsTr("System"); height: 11
            MbLink { visible: vf.statsList.length > 6; y: dy; px: 10
                text: vf.statsAll ? qsTr("Fewer") : qsTr("+%1 more").arg(vf.statsList.length - 6)
                onTapped: vf.statsAll = !vf.statsAll } }
        Gap { visible: sHead.visible; h: 9 }
        MbPool {
            visible: sHead.visible
            width: parent.width; height: 9 + stGrid.implicitHeight + 10
            kind: "tile"; radius: 14
            Grid {
                id: stGrid
                x: 11; y: 9; width: parent.width - 22
                columns: 2
                columnSpacing: 22; rowSpacing: 0
                readonly property real cw: Math.floor((width - columnSpacing) / 2)
                Repeater {
                    model: vf.statsShown
                    delegate: Item {
                        id: st
                        required property int index
                        readonly property var it: vf.statsList[st.index]
                        width: stGrid.cw; height: 18
                        MbT { id: stK; y: 2 + dy; text: st.it ? st.it.k : ""; px: 10.5; tone: 3 }
                        MbT { x: parent.width - width; y: 2 + dy; width: Math.min(Math.ceil(implicitWidth), parent.width - stK.width - 8); elide: Text.ElideRight
                            text: st.it ? st.it.v : ""; px: 10.5
                            tone: st.it && st.it.band >= 1 ? 0 : 1; font.weight: st.it && st.it.band >= 2 ? Font.DemiBold : Font.Normal }
                    }
                }
            }
        }

        // ── the old card, for a host with no `vitView` ──
        Gap { visible: !vf.hasView; h: 18 }
        Sub { visible: !vf.hasView; text: qsTr("Machine"); height: 11 }
        Gap { visible: !vf.hasView; h: 9 }
        MbPool {
            visible: !vf.hasView && oldCol.implicitHeight > 0
            width: parent.width; height: 10 + oldCol.implicitHeight + 11
            kind: "tile"; radius: 14
            Column {
                id: oldCol
                x: 11; y: 10; width: parent.width - 22; spacing: 9
                Repeater {
                    model: vf.hasView ? [] : vf.wc.h("vitMeters", [])
                    delegate: BarRow {
                        required property var modelData
                        name: modelData.label; val: modelData.val; v: Math.max(0, Math.min(1, Number(modelData.v) || 0)); hot: v >= Theme.mxHotAt
                    }
                }
            }
        }
        Gap { visible: !vf.hasView; h: 18 }
        Sub { visible: !vf.hasView; text: vf.wc.h("vitTraceLabel", ""); height: 11 }
        Gap { visible: !vf.hasView; h: 9 }
        MbPool {
            visible: !vf.hasView
            width: parent.width; height: 60; radius: 14; kind: "deep"; plain: true
            Canvas {
                id: trace
                anchors.fill: parent
                property var samples: vf.hasView ? [] : vf.wc.h("vitTrace", [])
                readonly property var bag: vf.bag
                readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                canvasSize: Qt.size(width, height)
                renderTarget: Canvas.Image
                onDprChanged: requestPaint()
                onSamplesChanged: requestPaint()
                onBagChanged: requestPaint()
                onWidthChanged: requestPaint()
                onAvailableChanged: if (available) requestPaint()
                Component.onCompleted: requestPaint()
                onPaint: {
                    var s = trace.samples || [], pts = [];
                    for (var i = 0; i < s.length; i++) pts.push(Math.max(0, Math.min(1, Number(s[i]) || 0)));
                    MbPaint.graph(getContext("2d"), width, height, { series: [{ tone: 0, pts: pts, cap: pts.length }] }, trace.bag, 8);
                }
            }
        }
    }
}
