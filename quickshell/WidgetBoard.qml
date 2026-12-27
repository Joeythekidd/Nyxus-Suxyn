pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects

// THE WIDGET STYLE "BOARD" (T-0259): the system's glass in a thin wine frame, parted by wine hairlines, on one grid of
// margins and baselines. Every widget is a card of its own; the clock and the weather take the whole width and are the two
// largest, the sticky is a pad of notes. The column, its scrolling, menus and drags are WidgetPile.qml; the words come from
// WidgetData.qml.
WidgetPile {
    id: col
    bleed: Theme.s8
    gap: Theme.s6
    topY: Theme.s8
    faces: ({ clock: cClock, weather: cWeather, sticky: cSticky, photos: cPhotos, calendar: cCalendar, vitals: cVitals, nowplaying: cMedia })
    // the grid: a frame 5 px in, a margin of 24, two halves with a gutter in the middle
    readonly property int edge: 5
    readonly property int pad: Theme.s8
    readonly property int mid: Math.round(Theme.wWidget / 2)
    readonly property int half: col.mid - col.pad - Theme.s6
    readonly property int cw: Theme.wWidget - 2 * col.pad

    component T: Text {
        property real by: -1                             // the baseline, from the top of the card
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: Theme.mbT1
        font.family: Theme.fUi
        font.features: ({ "tnum": 1 })
        font.pixelSize: col.px(13)
        elide: Text.ElideRight
        y: by >= 0 ? Math.round(by - baselineOffset) : 0
    }
    component Big: T { font.family: Theme.fUiTitle; font.weight: Font.Light; color: Theme.mbW; elide: Text.ElideNone }
    component Quiet: T { color: Theme.swaT2; font.pixelSize: col.px(12) }
    component Head: T { font.pixelSize: col.px(15); font.family: Theme.fUiTitle; font.weight: Font.Medium; color: Theme.mbW }
    component Hair: Rectangle { x: col.edge; width: Theme.wWidget - 2 * col.edge; height: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
    component Vair: Rectangle { x: col.mid; width: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
    component Slab: StartSlab { cornerRadius: Theme.r2; level: 1; seam: false; floorOn: true; floorAlpha: 0.98; ground: Theme.elevated; bloomAtRest: true }
    component Card: Item {
        id: cd
        readonly property var slot: parent               // the column's place for it: its size, whether it is carried
        readonly property int sz: slot ? slot.sz : 1
        readonly property bool carried: slot ? slot.dragging : false
        Slab { anchors.fill: parent; lifted: cd.carried }
        BoardFrame { anchors { fill: parent; margins: col.edge } radius: Theme.r2 - col.edge; pool: false; lit: cd.carried }
    }
    component Curve: Shape {
        id: cu
        property var pts: []
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: Theme.mbW; strokeWidth: 1.4; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: cu.pts.map(function (v, i) { return Qt.point(i * cu.width / Math.max(1, cu.pts.length - 1), cu.height - 1 - v * (cu.height - 2)); }) }
        }
    }
    component Tap: T {
        id: tp
        signal tapped()
        color: tpHov.hovered ? Theme.mbW : Theme.swaT2
        font.pixelSize: col.px(12); font.underline: tpHov.hovered
        HoverHandler { id: tpHov; cursorShape: Qt.PointingHandCursor; margin: 4 }
        TapHandler { margin: 4; onTapped: tp.tapped() }
    }
    component Keys3: Row {
        id: ks
        spacing: Theme.s5
        Repeater {
            model: col.d.keys
            SetGlyph {
                id: gl
                required property var modelData
                name: modelData.name; size: 14; color: Theme.mbT1
                opacity: modelData.can ? 1 : 0.35
                Accessible.role: Accessible.Button; Accessible.name: modelData.say
                MouseArea { enabled: gl.modelData.can; anchors.fill: parent; anchors.margins: -6; cursorShape: Qt.PointingHandCursor; onClicked: col.call(gl.modelData.act) }
            }
        }
    }
    // a card that has nothing to show says why, in two lines
    readonly property int sayH: 84
    component Say: Item {
        property var say: ["", ""]
        x: col.pad; width: col.cw; height: col.sayH
        Head { width: parent.width; by: parent.say[1] === "" ? 47 : 38; text: parent.say[0]; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 13 }
        Quiet { width: parent.width; by: 58; text: parent.say[1] }
    }

    // ── Clock ── Small: the time and the date. Medium: larger, with the week and what is left of the year. Large: the other clocks
    Component {
        id: cClock
        Card {
            id: ck
            readonly property bool four: col.d.time.length < 5
            readonly property bool ringing: col.d.ring !== ""
            readonly property var zones: ck.sz === 2 ? col.d.zones : []
            readonly property int px: ck.sz === 0 ? 60 : ck.four ? 124 : 100
            readonly property int y1: ck.sz === 0 ? 80 : 134
            implicitHeight: ck.y1 + 60 + (ck.zones.length ? ck.zones.length * 32 + 12 : 0)
            Big { id: tm; x: col.pad - Math.round(ck.px * 0.05); by: ck.y1 - (ck.sz === 0 ? 20 : ck.four ? 24 : 31); text: col.d.time; font.pixelSize: ck.px; font.letterSpacing: -ck.px * 0.025 }
            Quiet { x: tm.x + tm.width + 6; by: tm.by; text: col.d.ap; font.pixelSize: col.px(ck.sz === 0 ? 13 : 17) }
            Hair { y: ck.y1 }
            Item {
                visible: !ck.ringing; y: ck.y1; width: parent.width; height: 60
                Vair { height: 60 - (ck.zones.length ? 0 : col.edge) }
                T { x: col.pad; width: col.half + 12; by: 25; text: col.d.day; font.pixelSize: col.px(15) }
                Quiet { x: col.pad; width: col.half + 12; by: 43; text: col.d.date }
                T { x: col.mid + Theme.s6; width: col.half; by: 25; text: col.d.week; font.pixelSize: col.px(15) }
                Quiet { x: col.mid + Theme.s6; width: col.half + 12; by: 43; text: col.d.toGo }
            }
            // an alarm or a timer, until it is answered
            Item {
                visible: ck.ringing; x: col.pad; y: ck.y1; width: col.cw; height: 60
                NyxIcon { id: bell; y: 12; name: "bell"; size: 16; color: Theme.mbW }
                Head { x: 24; width: parent.width - x; by: 25; text: col.d.ring }
                Row { x: 24; y: 32; spacing: Theme.s7
                    Tap { text: qsTr("Dismiss"); onTapped: col.call("clockDismiss") }
                    Tap { text: qsTr("Snooze"); onTapped: col.call("clockSnooze") } }
            }
            Hair { visible: ck.zones.length > 0; y: ck.y1 + 60 }
            Repeater {
                model: ck.zones
                Item { id: zr; required property var modelData; required property int index; x: col.pad; y: ck.y1 + 65 + zr.index * 32; width: col.cw; height: 32
                    T { by: 21; width: zo.x - 10; text: zr.modelData.city; font.pixelSize: col.px(14) }
                    Quiet { id: zo; anchors { right: zt.left; rightMargin: 12 } by: 21; text: zr.modelData.off }
                    T { id: zt; anchors.right: parent.right; width: Math.max(72, implicitWidth); horizontalAlignment: Text.AlignRight; by: 21; text: zr.modelData.time; font.pixelSize: col.px(14); color: Theme.mbW } }
            }
        }
    }

    // ── Weather ── Small: now. Medium: the next hours. Large: the next days
    Component {
        id: cWeather
        Card {
            id: wx
            readonly property bool has: col.d.wxHas
            readonly property int y1: 146
            implicitHeight: !wx.has ? col.sayH : wx.sz === 0 ? 92 : wx.y1 + 96 + (wx.sz === 2 && col.d.wxDays.length ? col.d.wxDays.length * 30 + 12 : 0)
            Say { visible: !wx.has; say: col.d.wxSay }
            Item {
                visible: wx.has; anchors.fill: parent
                Big { id: tp; x: col.pad - (wx.sz === 0 ? 2 : 5); by: wx.sz === 0 ? 63 : 88; text: col.d.wxTemp; font.pixelSize: col.px(wx.sz === 0 ? 54 : 92); font.letterSpacing: wx.sz === 0 ? -1 : -2.5 }
                WidgetSign { x: Theme.wWidget - col.pad - width + (wx.sz === 0 ? 2 : 4); y: wx.sz === 0 ? 20 : 22; name: col.d.wxIcon; box: wx.sz === 0 ? 50 : 80; ink: Theme.mbW }
                // a warning takes the line under the word (Small), or the place of the word itself: the symbol says that too
                Item { visible: wx.sz === 0; x: tp.x + tp.width + 14; width: 272 - x
                    T { by: 42; width: parent.width; text: col.d.wxText; font.pixelSize: col.px(15); font.family: Theme.fUiTitle; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
                    Quiet { by: 62; width: parent.width; text: col.d.wxLine; font.weight: col.d.wxAlert !== "" ? Font.DemiBold : Font.Normal; color: col.d.wxAlert !== "" ? Theme.mbW : Theme.swaT2; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10 } }
                T { visible: wx.sz > 0; x: col.pad; by: 122; width: wl.x - x - 12; text: col.d.wxAlert !== "" ? col.d.wxAlert : col.d.wxText; font.pixelSize: col.px(17); font.family: Theme.fUiTitle; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
                Quiet { id: wl; visible: wx.sz > 0; x: Theme.wWidget - col.pad - width; by: 122; text: col.d.wxDay; font.pixelSize: col.px(13) }
                Hair { visible: wx.sz > 0; y: wx.y1 }
                Repeater {
                    model: wx.sz > 0 ? col.d.wxHours : []
                    Item { id: hr; required property var modelData; required property int index
                        readonly property real w1: (Theme.wWidget - 2 * 14) / 6
                        x: 14 + Math.round(hr.index * hr.w1); y: wx.y1; width: Math.round(hr.w1); height: 96
                        Quiet { width: parent.width; horizontalAlignment: Text.AlignHCenter; by: 25; text: hr.modelData.label; elide: Text.ElideNone; font.pixelSize: col.px(11) }
                        WidgetSign { x: Math.round((parent.width - 24) / 2); y: 33; name: hr.modelData.icon; box: 24; ink: Theme.mbW }
                        T { width: parent.width; horizontalAlignment: Text.AlignHCenter; by: 78; text: hr.modelData.temp; font.pixelSize: col.px(14); color: Theme.mbW } }
                }
                Hair { visible: wx.sz === 2 && col.d.wxDays.length > 0; y: wx.y1 + 96 }
                Repeater {
                    model: wx.sz === 2 ? col.d.wxDays : []
                    Item { id: dy; required property var modelData; required property int index; x: col.pad; y: wx.y1 + 101 + dy.index * 30; width: col.cw; height: 30
                        T { by: 20; width: 52; text: dy.modelData.label }
                        WidgetSign { x: 56; y: 5; name: col.d.sky(dy.modelData.icon); box: 20; ink: Theme.mbW }
                        T { x: 84; width: 34; horizontalAlignment: Text.AlignRight; by: 20; text: dy.modelData.lo; color: Theme.swaT2 }
                        Rectangle { x: 132; y: 15; width: 122; height: 1; color: Theme.mbA(0.22) }
                        Rectangle { x: 132 + Math.round(122 * dy.modelData.f0); y: 14; width: Math.max(6, Math.round(122 * (dy.modelData.f1 - dy.modelData.f0))); height: 2; color: Theme.mbW }
                        T { anchors.right: parent.right; by: 20; text: dy.modelData.hi; color: Theme.mbW } }
                }
            }
        }
    }

    // ── Sticky ── a pad of notes in the same glass and line: the sheet under it lies askew, the top one turns up a corner
    Component {
        id: cSticky
        Item {
            id: st
            readonly property var slot: parent
            readonly property int sz: slot ? slot.sz : 1
            readonly property int rows: st.sz === 0 ? 2 : st.sz === 2 ? 7 : 4
            readonly property int f: 38
            readonly property int rowH: 34
            readonly property int cap: 46
            readonly property int nw: Theme.wWidget - 12
            readonly property int nh: st.cap + st.rows * st.rowH + (st.sz === 0 ? 14 : st.rowH + 14)
            readonly property bool can: col.d.noteFace === "read" || col.d.noteFace === "empty"
            readonly property var note: st.can ? nt : null
            implicitHeight: st.nh + 16
            Item {
                x: 6; y: 6; width: st.nw; height: st.nh; rotation: -1.8; antialiasing: true
                Slab { anchors.fill: parent; cornerRadius: 5 }
                Rectangle { anchors.fill: parent; radius: 5; color: "transparent"; antialiasing: true; border.width: 1; border.color: Theme.soften(Theme.wineGraph, 0.85) }
                layer.enabled: true; layer.smooth: true; layer.samples: 4
            }
            Item {
                x: 6; y: 6; width: st.nw; height: st.nh
                layer.enabled: true
                layer.effect: MultiEffect { maskEnabled: true; maskSource: lm; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
                Slab { anchors.fill: parent; cornerRadius: 5 }
                Rectangle { y: st.cap - 6; width: parent.width; height: 1; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
            }
            Shape {
                id: lm; x: 6; y: 6; width: st.nw; height: st.nh; visible: false; layer.enabled: true; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: "transparent"; fillColor: "white"; startX: 0; startY: 0
                    PathLine { x: st.nw; y: 0 } PathLine { x: st.nw; y: st.nh - st.f } PathLine { x: st.nw - st.f; y: st.nh } PathLine { x: 0; y: st.nh } PathLine { x: 0; y: 0 } }
            }
            Shape {
                x: 6; y: 6; width: st.nw; height: st.nh; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: Theme.wineGraph; strokeWidth: 1; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; startX: 0.5; startY: 0.5
                    PathLine { x: st.nw - 0.5; y: 0.5 } PathLine { x: st.nw - 0.5; y: st.nh - st.f } PathLine { x: st.nw - st.f; y: st.nh - 0.5 } PathLine { x: 0.5; y: st.nh - 0.5 } PathLine { x: 0.5; y: 0.5 } }
                ShapePath { strokeColor: Theme.mbA(0.6); strokeWidth: 1; joinStyle: ShapePath.RoundJoin
                    fillGradient: LinearGradient { x1: st.nw - st.f; y1: st.nh - st.f; x2: st.nw - 10; y2: st.nh - 10; GradientStop { position: 0; color: "#1B1219" } GradientStop { position: 1; color: "#5A4B57" } }
                    startX: st.nw - 0.5; startY: st.nh - st.f
                    PathQuad { x: st.nw - st.f; y: st.nh - 0.5; controlX: st.nw - st.f + 9; controlY: st.nh - 11 }
                    PathQuad { x: st.nw - st.f - 2; y: st.nh - st.f - 2; controlX: st.nw - st.f + 1; controlY: st.nh - st.f * 0.5 }
                    PathQuad { x: st.nw - 0.5; y: st.nh - st.f; controlX: st.nw - st.f * 0.5; controlY: st.nh - st.f + 1 } }
            }
            Head { x: col.pad; width: opn.x - x - 12; by: 32; text: col.d.noteName }
            Quiet { id: opn; visible: st.can && !undo.visible; x: Theme.wWidget - col.pad - width; by: 32; text: qsTr("%1 open").arg(col.d.noteOpen) }
            Tap { id: undo; visible: st.can && col.h("noteCanUndo", false); x: Theme.wWidget - col.pad - width; by: 32; text: qsTr("%1 · Undo").arg(col.h("noteUndoWhat", "")); onTapped: col.call("noteUndo") }
            Say { visible: !st.can; y: 52; say: col.d.noteSay }
            WidgetNote {
                id: nt
                visible: st.can
                x: col.pad; y: 6 + st.cap; width: col.cw
                pile: col; words: col.d
                rows: st.rows; adds: st.sz > 0; rowH: st.rowH; fold: st.f + 6 - col.pad + 8
                textX: 24; textBy: 21; px: col.px(13); box: 14; boxLine: 1; dotX: 5; plusX: 1; markPx: 10
                ink: Theme.mbT1; inkSoft: Theme.swaT2; inkDone: Theme.swaT3; boxInk: Theme.mbT2; boxDoneLine: Theme.swaT2; boxFill: Theme.swaT2; mark: "#0A070A"; dot: Theme.mbT1
            }
        }
    }

    // ── Photos ── the picture fills the frame, its two words in the row under it. The card keeps its height whatever the
    // picture's shape: a tall one stands on the left with its words beside it. Without words the picture takes the whole card
    Component {
        id: cPhotos
        Card {
            id: ph
            readonly property bool has: col.d.phFace === "read"
            readonly property real ratio: col.d.phRatio > 0 ? col.d.phRatio : pic.ratio > 0 ? pic.ratio : 1.5
            readonly property bool tall: ph.has && col.d.phWords && ph.ratio < 1
            readonly property bool bare: ph.has && !col.d.phWords
            readonly property int m: col.edge + 1
            readonly property int y1: ph.sz === 0 ? 124 : ph.sz === 2 ? 336 : 204
            readonly property int ih: ph.tall || ph.bare ? ph.implicitHeight - 2 * ph.m : ph.y1 - ph.m
            readonly property int iw: ph.tall ? Math.min(Theme.wWidget - ph.m - 2 * Theme.s6 - 128, Math.round(ph.ih * Math.max(0.6, ph.ratio))) : Theme.wWidget - 2 * ph.m     // its words keep 128 px
            implicitHeight: ph.y1 + 44
            WidgetPicture { id: pic; visible: ph.has; x: ph.m; y: ph.m; width: ph.iw; height: ph.ih; path: col.d.phPath; tl: 8; tr: ph.tall ? 0 : 8; bl: ph.tall || ph.bare ? 8 : 0; br: ph.bare ? 8 : 0; onBroken: if (col.d.photo) col.d.photo.broken(pic.path) }
            Hair { visible: !ph.tall && !ph.bare; y: ph.y1 }
            T { visible: ph.has && !ph.tall; x: col.pad; width: phm.x - x - 12; by: ph.y1 + 25; text: col.d.phWord; font.pixelSize: col.px(15); color: Theme.mbW }
            Quiet { id: phm; visible: ph.has && !ph.tall; x: Theme.wWidget - col.pad - width; by: ph.y1 + 25; text: col.d.phMore }
            Rectangle { visible: ph.tall; x: ph.m + ph.iw; y: col.edge; width: 1; height: parent.height - 2 * col.edge; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
            Head { visible: ph.tall; x: ph.m + ph.iw + Theme.s6; width: parent.width - x - Theme.s6; by: parent.height - (col.d.phMore !== "" ? 46 : 26); text: col.d.phWord; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
            Quiet { visible: ph.tall; x: ph.m + ph.iw + Theme.s6; width: parent.width - x - Theme.s6; by: parent.height - 26; text: col.d.phMore }
            // no picture: its place, drawn in line, and why
            Shape {
                visible: !ph.has; anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: Theme.mbT1; strokeWidth: 1.4; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                    PathPolyline { path: [[-84, 34], [-34, -16], [-4, 14], [22, -8], [84, 34]].map(function (q) { return Qt.point(Theme.wWidget / 2 + q[0], ph.y1 / 2 - 14 + q[1]); }) } }
                ShapePath { strokeColor: Theme.mbT1; strokeWidth: 1.4; fillColor: "transparent"; PathAngleArc { centerX: Theme.wWidget / 2 + 34; centerY: ph.y1 / 2 - 50; radiusX: 9; radiusY: 9; startAngle: 0; sweepAngle: 360 } }
            }
            T { visible: !ph.has; x: col.pad; width: col.cw; horizontalAlignment: Text.AlignHCenter; by: ph.y1 - (ph.sz === 0 ? 12 : 34); text: col.d.phSay[0]; font.pixelSize: col.px(15); color: Theme.mbW; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
            T { visible: !ph.has; x: col.pad; width: col.cw; by: ph.y1 + 25; text: col.d.phSay[1]; color: Theme.mbW }
        }
    }

    // ── Calendar ── Small: the next two. Medium: the month, with today on its white disc, and the next two. Large: the next five
    Component {
        id: cCalendar
        Card {
            id: cal
            readonly property int before: new Date(col.d.year, col.d.month, 1).getDay()             // Sunday first, as in Classic
            readonly property int days: new Date(col.d.year, col.d.month + 1, 0).getDate()
            readonly property int weeks: Math.ceil((cal.before + cal.days) / 7)
            readonly property real dw: col.cw / 7
            readonly property int ch: 36
            readonly property bool grid: cal.sz > 0
            readonly property int y1: cal.grid ? 78 + cal.weeks * cal.ch + 8 : 50
            readonly property bool has: col.d.calFace === "read" || (col.d.calFace === "old" && col.d.next.length > 0)
            readonly property var rows: cal.has ? col.d.next.slice(0, cal.sz === 2 ? 5 : 2) : []
            readonly property int end: cal.y1 + 14 + Math.max(1, cal.rows.length) * 45
            implicitHeight: cal.end + (calOld.text !== "" ? 20 : 0)
            Head { x: col.pad; width: wk.x - x - 12; by: 34; text: cal.grid ? col.d.monthName : col.d.day + ", " + col.d.date }
            Quiet { id: wk; x: Theme.wWidget - col.pad - width; by: 34; text: col.d.week }
            Repeater { model: cal.grid ? 7 : 0
                Quiet { required property int index; x: col.pad + Math.round(index * cal.dw); width: Math.round(cal.dw); horizontalAlignment: Text.AlignHCenter; by: 66; text: Qt.locale().dayName(index, Locale.ShortFormat).charAt(0); font.pixelSize: col.px(11) } }
            Repeater { model: cal.grid ? cal.days : 0
                Item { id: dc; required property int index
                    readonly property int n: dc.index + 1
                    readonly property int slot: cal.before + dc.index
                    readonly property bool today: dc.n === col.d.today
                    readonly property bool picked: dc.n === col.d.picked
                    x: col.pad + Math.round((dc.slot % 7) * cal.dw); y: 76 + Math.floor(dc.slot / 7) * cal.ch; width: Math.round(cal.dw); height: cal.ch
                    Rectangle { visible: dc.today || dc.picked || dayHov.hovered; anchors.centerIn: parent; width: 30; height: 30; radius: 15; color: dc.today ? Theme.mbW : "transparent"; border.width: dc.today ? 0 : 1; border.color: dc.picked ? Theme.mbW : Theme.soften(Theme.wineGraph, 0.85) }
                    T { width: parent.width; horizontalAlignment: Text.AlignHCenter; by: 23; text: dc.n; font.pixelSize: col.px(14); font.weight: dc.today ? Font.DemiBold : Font.Normal; color: dc.today ? "#0A070A" : dc.n < col.d.today && !dc.picked ? Theme.swaT3 : Theme.mbT1; elide: Text.ElideNone }
                    Rectangle { visible: !dc.today && col.d.marked(dc.n); anchors.horizontalCenter: parent.horizontalCenter; y: 29; width: 10; height: 1; color: Theme.mbT2 }
                    HoverHandler { id: dayHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: col.call("calDayTapped", col.d.year, col.d.month, dc.n) } }
            }
            Hair { y: cal.y1 }
            Repeater { model: cal.rows
                Item { id: nx; required property var modelData; required property int index; x: col.pad; y: cal.y1 + 9 + nx.index * 45; width: col.cw; height: 40
                    T { width: parent.width - 80; by: 16; text: nx.modelData.title; font.pixelSize: col.px(14); color: Theme.mbW }
                    T { anchors.right: parent.right; by: 16; text: nx.modelData.time }
                    Quiet { width: parent.width; by: 34; text: nx.modelData.soon } } }
            T { visible: !cal.has; x: col.pad; width: col.cw; by: cal.y1 + (calNay.visible ? 27 : 34); text: col.d.calSay[0]; font.pixelSize: col.px(14) }
            Quiet { id: calNay; visible: !cal.has && text !== ""; x: col.pad; width: col.cw; by: cal.y1 + 45; text: col.d.calFace === "failed" || col.d.calPicked ? col.d.calSay[1] : "" }
            Quiet { id: calOld; visible: text !== ""; x: col.pad; by: cal.end + 6; text: col.d.calOld }
        }
    }

    // ── Vitals ── two by two, a last odd one over the whole width. Small: the readings. Medium: with the last minute. Large:
    // a taller minute. Storage and a battery have no minute to draw: their line shows how full they are
    Component {
        id: cVitals
        Card {
            id: vi
            readonly property int n: col.d.cells.length
            readonly property int rowH: [64, 100, 140][vi.sz]
            readonly property int lines: Math.ceil(vi.n / 2)
            readonly property int end: vi.n ? vi.lines * vi.rowH : col.sayH
            implicitHeight: vi.end + (viOld.text !== "" ? 30 : 0)
            Repeater { model: Math.max(0, vi.lines - 1); Hair { required property int index; y: (index + 1) * vi.rowH } }
            Vair { visible: vi.n > 1; y: col.edge; height: Math.floor(vi.n / 2) * vi.rowH - col.edge - (vi.n % 2 || viOld.text !== "" ? 0 : col.edge) }
            Repeater { model: vi.n
                Item { id: vt; required property int index; readonly property var m: col.d.cells[vt.index] || ({ name: "", value: "", more: "", v: 0, hist: [] })
                    readonly property bool alone: vt.index === vi.n - 1 && vi.n % 2 === 1
                    readonly property bool drawn: vt.m.hist.length > 0
                    x: vt.index % 2 === 0 ? col.pad : col.mid + Theme.s6; y: Math.floor(vt.index / 2) * vi.rowH; width: vt.alone ? col.cw : col.half; height: vi.rowH
                    Quiet { width: parent.width; by: vi.sz === 0 ? 25 : 28; text: vt.m.name }
                    T { width: vm.x - 6; by: vi.sz === 0 ? 46 : 50; text: vt.m.value; font.pixelSize: col.px(17); font.family: Theme.fUiTitle; color: Theme.mbW; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
                    Quiet { id: vm; anchors.right: parent.right; by: vi.sz === 0 ? 46 : 50; text: vt.m.more }
                    Curve { visible: vi.sz > 0 && vt.drawn; y: 56; width: parent.width; height: vi.rowH - 66; pts: vt.m.hist }
                    Rectangle { visible: vi.sz > 0 && !vt.drawn; y: vi.rowH - 24; width: parent.width; height: 1; color: Theme.mbA(0.22) }
                    Rectangle { visible: vi.sz > 0 && !vt.drawn; y: vi.rowH - 25; width: Math.round(parent.width * Math.max(0, Math.min(1, vt.m.v))); height: 2; color: Theme.mbW } }
            }
            Say { visible: vi.n === 0; say: col.d.vitSay }
            Hair { visible: viOld.text !== ""; y: vi.end }
            Quiet { id: viOld; visible: text !== ""; x: col.pad; by: vi.end + 19; text: col.d.vitOld }
        }
    }

    // ── Media ── Small: what plays. Medium: with its cover and how far it is. Large: a larger cover and what comes next
    Component {
        id: cMedia
        Card {
            id: me
            readonly property int art: [0, 74, 116][me.sz]
            readonly property int x0: me.art ? col.pad + me.art + Theme.s6 : col.pad
            readonly property string nxt: me.sz === 2 && col.d.mpNext.length ? col.d.mpNext[0].title : ""
            implicitHeight: me.sz === 0 ? 76 : 44 + me.art
            MediaArt { visible: me.art > 0; x: col.pad; y: 22; width: me.art; height: me.art; mx: true; bleed: true; radius: Theme.r1; art: me.art ? col.d.mpArt : ""; seed: col.d.mpTitle }
            Item {
                x: me.x0; y: me.sz === 2 ? 22 : me.sz === 0 ? 20 : 22; width: Theme.wWidget - col.pad - x; height: Math.max(36, me.art)
                Head { width: parent.width - (me.sz === 0 ? ks.width + 16 : 0); by: 13; text: col.d.mpTitle }
                Quiet { width: parent.width - (me.sz === 2 ? 0 : ks.width + 12); by: 33; text: col.d.mpArtist }
                Quiet { visible: me.sz === 2; width: parent.width; by: 50; text: col.d.mpAlbum }
                Keys3 { id: ks; x: me.sz === 2 ? Math.round((parent.width - width) / 2) : parent.width - width; y: [10, 24, 82][me.sz] }        // Large: between the two times
                Item {
                    id: bar
                    visible: me.sz > 0 && col.d.mpTimed; y: me.sz === 2 ? 62 : 0; width: parent.width; height: 74
                    Rectangle { y: 50 - (me.sz === 2 ? 40 : 0); width: parent.width; height: 1; color: Theme.mbA(0.22) }
                    Rectangle { y: 49 - (me.sz === 2 ? 40 : 0); width: Math.round(parent.width * col.d.mpFrac); height: 2; color: Theme.mbW }
                    MouseArea { enabled: col.h("mpCanSeek", false); y: 42 - (me.sz === 2 ? 40 : 0); width: parent.width; height: 16; cursorShape: Qt.PointingHandCursor; onClicked: function (m) { col.call("mpSeek", Math.max(0, Math.min(1, m.x / bar.width))); } }
                    Quiet { by: 73 - (me.sz === 2 ? 42 : 0); text: col.d.mpAt; font.pixelSize: col.px(11) }
                    Quiet { anchors.right: parent.right; by: 73 - (me.sz === 2 ? 42 : 0); text: col.d.mpOf; font.pixelSize: col.px(11) }
                }
                Quiet { visible: me.nxt !== ""; width: parent.width; by: me.art - 1; text: qsTr("Next: %1").arg(me.nxt) }
            }
        }
    }
}
