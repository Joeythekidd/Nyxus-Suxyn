// MxVitalsFace.qml - THEME MASTER: the Vitals card's face on the three blacks (the head's pixel target, 12-11).
//   the gauges     each in a BODY tile: a deep groove, the reading as an arc of the ONE light with a bright tip
//   the live graphs  each on a DEEP bed: a soft-white line over a faint area of the light, ending in a glowing tip
//   top consumers  two BODY tiles; each share a bar of the light in a deep groove (ember when it runs hot)
//   machine        a BODY tile per reading, same bar
//   system         the small facts, in one BODY tile
// Every number is drawn from the host's `vitView` (VitalsModel.js), exactly what the old face read; a host with no
// `vitView` keeps the old card's content (the machine meters and the CPU trace) in the same materials.
// Nothing animates on its own: a reading eases to its new value when it changes (Theme durations, so Reduce motion
// zeroes it) and is static again.
pragma ComponentBehavior: Bound
import QtQuick
import "MxPaint.js" as MxPaint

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
    readonly property int pad: vf.wc.padCard
    readonly property real colW: Math.floor((vCol.width - 7) / 2)
    implicitHeight: vCol.implicitHeight + 2 * vf.pad
    property bool statsAll: vf.sz === 2
    readonly property int statsShown: vf.statsAll ? vf.statsList.length : Math.min(6, vf.statsList.length)
    // the painters' token bag: rebuilt when the light changes (Gold / Cream, Reduce transparency), which repaints
    readonly property var bag: Theme.mxBag(false)
    readonly property var bagHot: Theme.mxBag(true)
    readonly property real ringHotAt: 0.90

    function axisOf(top) {
        var m = /([0-9.]+)\s*[–-]\s*([0-9.]+)/.exec(top || "");
        return m ? [m[2], m[1]] : [qsTr("pk"), "0"];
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
        width: parent ? parent.width : 0; height: 16
        MxLabel { x: 2; text: sb.text }
        MxT { visible: sb.note !== ""; anchors.right: parent.right; anchors.rightMargin: 2; text: sb.note; px: 10; tone: 3; font.letterSpacing: 0.4; lineHeight: 16 }
        Row { id: sbExtra; anchors.right: parent.right; anchors.rightMargin: 2; height: 16 }
    }
    component Gap: Item { property int h: 8; width: 1; height: h }
    // one reading as a row: its name, its value, its bar of light
    component BarRow: Item {
        id: br
        property string name: ""
        property string val: ""
        property real v: 0
        property bool hot: false
        width: parent ? parent.width : 0; height: 15 + 3 + 3
        MxT { x: 0; y: 0; width: parent.width - brV.width - Theme.s4; elide: Text.ElideRight; text: br.name; px: 11; tone: 1; lineHeight: 15 }
        MxT { id: brV; anchors.right: parent.right; y: 0; text: br.val; mono: true; px: 11; tone: 2; font.weight: Font.Medium; lineHeight: 15 }
        MxGroove { id: brG; x: 0; y: 18; width: parent.width; height: 3; hot: br.hot
            value: brE.value
            MxEase { id: brE; to: br.v; steps: 5; eps: 0.01 } }
    }

    Column {
        id: vCol
        x: vf.pad; y: vf.pad
        width: parent.width - 2 * vf.pad
        spacing: 0
        Item {
            width: parent.width; height: 16
            MxLabel { x: 2; head: true; text: qsTr("Vitals") }
            Row {
                anchors.right: parent.right; anchors.rightMargin: 2; height: 16
                spacing: 6
                MxLamp { visible: vf.hasView; anchors.verticalCenter: parent.verticalCenter; hot: vf.hasView && !vf.view.inBand }
                MxT { visible: vf.hasView && vf.view.up !== ""; text: vf.hasView ? qsTr("Up %1").arg(vf.view.up) : ""; px: 11; tone: 3
                    font.letterSpacing: 0.6; lineHeight: 16 }
            }
        }
        Gap { h: 9 }
        // the gauges
        Row {
            id: rings
            spacing: 7
            width: parent.width
            Repeater {
                // a COUNT, not the array (perf-diag 12-06): the delegates live on, only their bindings update
                model: vf.wc.h("vitRings", []).length
                delegate: MxTile {
                    id: rgw
                    required property int index
                    readonly property var md: vf.wc.h("vitRings", [])[rgw.index] || ({})
                    readonly property int n: Math.max(1, vf.wc.h("vitRings", []).length)
                    readonly property int dia: vf.sz === 2 && rgw.n < 3 ? 88 : 74
                    readonly property real pv: Math.max(0, Math.min(1, Number(rgw.md.p) || 0))
                    width: Math.floor((rings.width - (rgw.n - 1) * rings.spacing) / rgw.n)
                    height: 10 + rgw.dia + 5 + 14 + 9
                    Canvas {
                        id: rgRing
                        x: vf.wc.mid(rgw.width, rgw.dia); y: 10
                        width: rgw.dia; height: rgw.dia
                        readonly property real p: rgE.value
                        MxEase { id: rgE; to: rgw.pv }
                        readonly property bool hot: rgw.pv >= vf.ringHotAt
                        readonly property var bag: rgRing.hot ? vf.bagHot : vf.bag
                        readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                        canvasSize: Qt.size(width, height)
                        renderTarget: Canvas.Image
                        onDprChanged: requestPaint()      // canvasSize is in item units: the Canvas applies the screen's scale itself (times dpr tore it on a live change)
                        onPChanged: requestPaint()
                        onBagChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onAvailableChanged: if (available) requestPaint()
                        Component.onCompleted: requestPaint()
                        onPaint: { var g = getContext("2d"); g.reset(); MxPaint.ring(g, rgRing.width, rgRing.p, rgRing.bag); }
                        Item {
                            readonly property int nw: Math.ceil(rgNum.implicitWidth)
                            readonly property int pw: Math.ceil(rgPct.implicitWidth)
                            width: nw + 1 + pw; height: 22
                            x: vf.wc.mid(parent.width, width) + 1; y: vf.wc.mid(parent.height, height) - 1
                            MxT { id: rgNum; x: 0; y: 0; text: Math.round(rgw.pv * 100); mono: true; px: 17; font.weight: Font.Medium; lineHeight: 22 }
                            MxT { id: rgPct; x: parent.nw + 1; y: vf.wc.onBase(rgNum, rgPct); text: "%"; mono: true; px: 10; tone: 2; font.weight: Font.Medium; lineHeight: 12 }
                        }
                    }
                    Row {
                        x: vf.wc.mid(rgw.width, width); y: 10 + rgw.dia + 5; spacing: 5
                        MxT { text: rgw.md.n || ""; mono: true; px: 10; tone: 2; font.weight: Font.Medium; font.letterSpacing: 0.8; lineHeight: 14 }
                        MxT { text: rgw.md.t || ""; mono: true; px: 10; tone: 1; font.weight: Font.Medium; font.letterSpacing: 0.8; lineHeight: 14 }
                    }
                }
            }
        }

        // ── the live graphs ──
        Gap { visible: vf.sec; h: 12 }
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
                    readonly property int chartH: 44
                    readonly property int wellH: gd.chartH + (gd.hasCores ? 2 + 12 + 4 : 0)
                    readonly property var axis: vf.axisOf(gd.g ? gd.g.top : "")
                    readonly property bool hot: vf.hotLegend(gd.g)
                    width: parent.width
                    height: (gd.index === 0 ? 6 : 10) + 16 + 5 + gd.wellH
                    Item {
                        id: gdHead
                        x: 2; y: gd.index === 0 ? 6 : 10; width: parent.width - 4; height: 16
                        Row {
                            height: 16; spacing: 6
                            MxLabel { id: gdTitle; text: gd.g ? gd.g.title : ""; tone: 2; font.letterSpacing: 1.8 }
                            // a long network name gives way to the readings, it never runs under them
                            MxT { visible: !!(gd.g && gd.g.note) && width >= 24; text: gd.g && gd.g.note ? gd.g.note : ""; px: 10; tone: 3; lineHeight: 16
                                elide: Text.ElideRight; width: Math.max(0, Math.min(Math.ceil(implicitWidth), gdHead.width - gdTitle.width - gdLegend.width - 2 * 6)) }
                        }
                        Row {
                            id: gdLegend
                            anchors.right: parent.right; height: 16; spacing: 8
                            Repeater {
                                model: gd.g ? gd.g.legend.length : 0
                                delegate: Row {
                                    id: lg
                                    required property int index
                                    readonly property var it: gd.g.legend[lg.index]
                                    spacing: 5; height: 16
                                    MxLamp { anchors.verticalCenter: parent.verticalCenter; quiet: lg.it.tone; hot: (lg.it.band || 0) >= 1 }
                                    MxT { text: lg.it.text; mono: true; px: 11; tone: lg.it.tone === 0 ? 1 : 2; font.weight: Font.Medium; lineHeight: 16 }
                                }
                            }
                        }
                    }
                    MxWell {
                        x: 0; y: gdHead.y + 16 + 5; width: parent.width; height: gd.wellH; radius: 8
                        Canvas {
                            id: ch
                            x: 1; y: 0; width: parent.width - 2; height: gd.chartH
                            readonly property real dpr: Theme.dpr      // settings-freeze-1212: the shared ratio, no Screen attachment (its teardown is quadratic)
                            canvasSize: Qt.size(width, height)
                            renderTarget: Canvas.Image
                            onDprChanged: requestPaint()
                            property var gs: gd.g
                            readonly property var bag: gd.hot ? vf.bagHot : vf.bag
                            onGsChanged: requestPaint()
                            onBagChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onAvailableChanged: if (available) requestPaint()
                            Component.onCompleted: requestPaint()
                            onPaint: MxPaint.graph(getContext("2d"), width, height, ch.gs, ch.bag)
                        }
                        MxT { x: 6; y: 4; text: gd.axis[0]; mono: true; px: 9; tone: 3; lineHeight: 10 }
                        MxT { x: 6; y: gd.chartH - 3 - 10; text: gd.axis[1]; mono: true; px: 9; tone: 3; lineHeight: 10 }
                        Canvas {
                            id: cr
                            visible: gd.hasCores
                            x: 6; y: gd.chartH + 2; width: parent.width - 12; height: 12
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
                            onPaint: MxPaint.cores(getContext("2d"), width, height, cr.cs, cr.bag, Theme.mxHotAt)
                        }
                    }
                }
            }
        }

        // ── who is using it: the top three by processor and by memory ──
        Gap { visible: vf.sec; h: 12 }
        Sub { visible: vf.sec; text: qsTr("Top consumers") }
        Gap { visible: vf.sec; h: 7 }
        Row {
            visible: vf.sec
            width: parent.width
            spacing: 7
            Repeater {
                model: 2
                delegate: MxTile {
                    id: tc
                    required property int index
                    readonly property var list: tc.index === 0 ? vf.topCpu : vf.topMem
                    width: tc.index === 0 ? vf.colW : parent.width - vf.colW - 7
                    height: 8 + tcCol.implicitHeight + 9
                    Column {
                        id: tcCol
                        x: 9; y: 8; width: parent.width - 18
                        spacing: 0
                        MxT { text: tc.index === 0 ? qsTr("Processor") : qsTr("Memory"); px: 10; tone: 3; font.weight: Font.Medium; font.letterSpacing: 0.6; lineHeight: 14 }
                        MxT { visible: tc.list.length === 0; text: qsTr("Reading processes…"); px: 11; tone: 3; lineHeight: 26 }
                        Repeater {
                            model: tc.list.length
                            delegate: Item {
                                id: tr
                                required property int index
                                readonly property var it: tc.list[tr.index]
                                readonly property real f: Math.max(0, Math.min(1, tr.it ? Number(tr.it.frac) || 0 : 0))
                                width: tcCol.width; height: 4 + 21
                                BarRow { y: 4; name: tr.it ? tr.it.name : ""; val: tr.it ? tr.it.val : ""; v: tr.f; hot: tr.f >= Theme.mxHotAt }
                            }
                        }
                    }
                }
            }
        }

        // ── the machine: storage, fans, battery ──
        Gap { visible: mHead.visible; h: 12 }
        Sub { id: mHead; visible: vf.sec && vf.rowsList.length > 0; text: qsTr("Machine") }
        Gap { visible: mHead.visible; h: 7 }
        Grid {
            visible: mHead.visible
            width: parent.width
            columns: 2
            columnSpacing: 7; rowSpacing: 7
            Repeater {
                model: vf.rowsList.length
                delegate: MxTile {
                    id: mr
                    required property int index
                    readonly property var it: vf.rowsList[mr.index]
                    width: (mr.index % 2) === 0 ? vf.colW : vCol.width - vf.colW - 7
                    height: 8 + 21 + 9
                    BarRow { x: 9; y: 8; width: parent.width - 18
                        name: mr.it ? mr.it.label : ""; val: mr.it ? mr.it.val : ""
                        v: Math.max(0, Math.min(1, mr.it ? Number(mr.it.v) || 0 : 0)); hot: !!(mr.it && mr.it.band >= 1) }
                }
            }
        }

        // ── the small facts: load, tasks, swap, VRAM, named temperatures, sound, Bluetooth ──
        Gap { visible: sHead.visible; h: 12 }
        Sub { id: sHead; visible: vf.sec && vf.statsList.length > 0; text: qsTr("System")
            MxLink { visible: vf.statsList.length > 6; anchors.verticalCenter: parent.verticalCenter
                text: vf.statsAll ? qsTr("Fewer") : qsTr("+%1 more").arg(vf.statsList.length - 6)
                onTapped: vf.statsAll = !vf.statsAll } }
        Gap { visible: sHead.visible; h: 7 }
        MxTile {
            visible: sHead.visible
            width: parent.width; height: 7 + stGrid.implicitHeight + 8
            Grid {
                id: stGrid
                x: 9; y: 7; width: parent.width - 18
                columns: 2
                columnSpacing: 18; rowSpacing: 0
                readonly property real cw: Math.floor((width - columnSpacing) / 2)
                Repeater {
                    model: vf.statsShown
                    delegate: Item {
                        id: st
                        required property int index
                        readonly property var it: vf.statsList[st.index]
                        width: stGrid.cw; height: 17
                        MxT { id: stK; text: st.it ? st.it.k : ""; px: 11; tone: 3; lineHeight: 17 }
                        MxT { anchors.right: parent.right; width: parent.width - stK.width - Theme.s4; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
                            text: st.it ? st.it.v : ""; mono: true; px: 11; lineHeight: 17
                            color: st.it && st.it.band >= 2 ? Theme.mxEmber : (st.it && st.it.band === 1 ? Theme.mxT1 : Theme.mxT2) }
                    }
                }
            }
        }

        // ── the old card, for a host with no `vitView` ──
        Gap { visible: !vf.hasView; h: 12 }
        Sub { visible: !vf.hasView; text: qsTr("Machine") }
        Gap { visible: !vf.hasView; h: 7 }
        MxTile {
            visible: !vf.hasView && oldCol.implicitHeight > 0
            width: parent.width; height: 8 + oldCol.implicitHeight + 9
            Column {
                id: oldCol
                x: 9; y: 8; width: parent.width - 18; spacing: 5
                Repeater {
                    model: vf.hasView ? [] : vf.wc.h("vitMeters", [])
                    delegate: BarRow {
                        required property var modelData
                        name: modelData.label; val: modelData.val; v: Math.max(0, Math.min(1, Number(modelData.v) || 0)); hot: v >= Theme.mxHotAt
                    }
                }
            }
        }
        Gap { visible: !vf.hasView; h: 12 }
        Sub { visible: !vf.hasView; text: vf.wc.h("vitTraceLabel", "") }
        Gap { visible: !vf.hasView; h: 7 }
        MxWell {
            visible: !vf.hasView
            width: parent.width; height: 60; radius: 8
            Canvas {
                id: trace
                x: 1; width: parent.width - 2; height: parent.height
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
                    MxPaint.graph(getContext("2d"), width, height, { series: [{ tone: 0, pts: pts, cap: pts.length }] }, trace.bag);
                }
            }
        }
    }
}
