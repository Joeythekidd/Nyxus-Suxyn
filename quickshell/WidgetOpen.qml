pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// THE WIDGET STYLE "OPEN" (T-0259): no cards. Large quiet type straight on the wallpaper, beside a thin wine line. Every
// widget brings its own piece of the line, with a short tick at its first words, so each stands alone. The note is a note
// drawn in that line. The column, its scrolling, menus and drags are WidgetPile.qml; the words come from WidgetData.qml.
// The words are white, or dark in the wallpaper's own colour where it is bright: `pk` (WidgetInk.qml), one for each piece.
WidgetPile {
    id: col
    bleed: 72
    gap: 38
    topY: Theme.s9
    onWall: true
    faces: ({ clock: cClock, weather: cWeather, sticky: cSticky, photos: cPhotos, calendar: cCalendar, vitals: cVitals, nowplaying: cMedia })
    readonly property int cw: Theme.wWidget - Theme.s8               // the words stand 24 px from their line
    function inkOf(it) { var p = it.parent; while (p && p.pk === undefined) p = p.parent; return p ? p.pk : col.plainInk; }
    readonly property WidgetInk plainInk: WidgetInk { }

    component T: Text {
        property real by: -1                             // the baseline, from the top of the piece
        property int tone: 1                             // 0 the large words, 1 words, 2 quiet ones
        readonly property WidgetInk pk: col.inkOf(this)
        textFormat: Text.PlainText
        renderType: Theme.textCrisp
        color: pk.c1
        font.family: Theme.fUi
        font.features: ({ "tnum": 1 })
        font.pixelSize: col.px(13)
        elide: Text.ElideRight
        y: by >= 0 ? Math.round(by - baselineOffset) : 0
    }
    component Big: T { font.family: Theme.fUiTitle; font.weight: Font.Light; tone: 0; color: pk.c0; elide: Text.ElideNone }
    component Head: T { font.family: Theme.fUiTitle; font.pixelSize: col.px(19); tone: 0; color: pk.c0 }
    component Quiet: T { tone: 2; color: pk.c2; font.pixelSize: col.px(12) }
    component Sig: WidgetSign { readonly property WidgetInk pk: col.inkOf(this); ink: pk.c0; edge: pk.mix; edgeInk: pk.own0 }
    component Line: Item {
        id: ln
        property real v: 0
        readonly property WidgetInk pk: col.inkOf(this)
        width: col.cw; height: 2
        Rectangle { y: 1; width: parent.width; height: 1; color: ln.pk.a(0.26) }
        Rectangle { width: Math.round(parent.width * Math.max(0, Math.min(1, ln.v))); height: 2; color: ln.pk.c0 }
    }
    component Curve: Shape {
        id: cu
        property var pts: []
        readonly property WidgetInk pk: col.inkOf(this)
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: cu.pk.c0; strokeWidth: 1.4; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
            PathPolyline { path: cu.pts.map(function (v, i) { return Qt.point(i * cu.width / Math.max(1, cu.pts.length - 1), cu.height - 1 - v * (cu.height - 2)); }) }
        }
    }
    component Tap: T {
        id: tp
        signal tapped()
        color: tpHov.hovered ? pk.c0 : pk.c2
        tone: 2
        font.pixelSize: col.px(12); font.underline: tpHov.hovered
        HoverHandler { id: tpHov; cursorShape: Qt.PointingHandCursor; margin: 4 }
        TapHandler { margin: 4; onTapped: tp.tapped() }
    }
    component Keys3: Row {
        id: ks
        property int px: 14
        readonly property WidgetInk pk: col.inkOf(this)
        spacing: Theme.s7
        Repeater {
            model: col.d.keys
            SetGlyph {
                id: gl
                required property var modelData
                name: modelData.name; size: ks.px; color: ks.pk.c0
                opacity: modelData.can ? 1 : 0.35
                Accessible.role: Accessible.Button; Accessible.name: modelData.say
                MouseArea { enabled: gl.modelData.can; anchors.fill: parent; anchors.margins: -9; cursorShape: Qt.PointingHandCursor; onClicked: col.call(gl.modelData.act) }
            }
        }
    }
    component Piece: Item {
        id: pi
        property int lead: 10                            // where the tick stands: the middle of the first words
        property int len: height
        readonly property var slot: parent               // the column's place for it: its size, its ink, whether it is carried
        readonly property WidgetInk pk: slot ? slot.pk : col.plainInk
        readonly property int sz: slot ? slot.sz : 1
        readonly property bool lit: hv.hovered || (slot ? slot.dragging : false)
        default property alias words: inner.data
        HoverHandler { id: hv }
        Rectangle { width: 1; height: pi.len; color: pi.lit ? pi.pk.c0 : Theme.wineLine }
        Rectangle { y: pi.lead; width: 9; height: 1; color: pi.lit ? pi.pk.c0 : pi.pk.wine }
        Item { id: inner; x: Theme.s8; width: col.cw; height: parent.height }
    }
    // a piece that has nothing to show says why, in two lines
    component Say: Item {
        property var say: ["", ""]
        width: col.cw; height: say[1] === "" ? 22 : 42
        T { width: parent.width; by: 17; tone: 0; color: pk.c0; text: parent.say[0]; font.pixelSize: col.px(18); font.family: Theme.fUiTitle; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14 }
        Quiet { visible: text !== ""; width: parent.width; by: 38; text: parent.say[1] }
    }

    // ── Clock ── Small: the time and the date. Medium: the week and what is left of the year. Large: the other clocks
    Component {
        id: cClock
        Piece {
            id: ck
            readonly property int px: ck.sz === 0 ? 60 : 94
            readonly property int base: ck.sz === 0 ? 45 : 71
            readonly property var zones: ck.sz === 2 ? col.d.zones : []
            readonly property bool ringing: col.d.ring !== ""
            lead: Math.round(ck.base * 0.55)
            implicitHeight: ck.sz === 0 ? 74 : 138 + (ck.zones.length ? 16 + 28 * ck.zones.length : 0)
            Big { id: tm; x: -4; by: ck.base; text: col.d.time; font.pixelSize: ck.px; font.letterSpacing: -2.5 }
            T { x: tm.x + tm.width + 8; by: ck.base; tone: 2; text: col.d.ap; font.pixelSize: col.px(ck.sz === 0 ? 13 : 17); color: pk.c2 }
            T { visible: !ck.ringing; width: col.cw; by: ck.base + (ck.sz === 0 ? 27 : 39); text: col.d.day + ", " + col.d.date; font.pixelSize: col.px(ck.sz === 0 ? 15 : 19); font.family: Theme.fUiTitle; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
            Quiet { visible: ck.sz > 0 && !ck.ringing; width: col.cw; by: 133; text: col.d.week + "   " + col.d.toGo }
            // an alarm or a timer, until it is answered
            NyxIcon { id: bell; visible: ck.ringing; y: ck.base + (ck.sz === 0 ? 14 : 24); name: "bell"; size: ck.sz === 0 ? 15 : 18; color: ck.pk.c0 }
            Head { visible: ck.ringing; x: bell.size + 8; width: ck.sz === 0 ? acts.x - x - 10 : col.cw - x; by: ck.base + (ck.sz === 0 ? 27 : 39); text: col.d.ring; font.pixelSize: col.px(ck.sz === 0 ? 15 : 19) }
            Row { id: acts; visible: ck.ringing; x: ck.sz === 0 ? col.cw - width : 0; y: ck.sz === 0 ? ck.base + 13 : 120; spacing: Theme.s7
                Tap { text: qsTr("Dismiss"); onTapped: col.call("clockDismiss") }
                Tap { text: qsTr("Snooze"); onTapped: col.call("clockSnooze") } }
            Repeater {
                model: ck.zones
                Item { id: zr; required property var modelData; required property int index; y: 154 + zr.index * 28; width: parent.width; height: 28
                    T { by: 18; width: zo.x - 10; text: zr.modelData.city; font.pixelSize: col.px(15) }
                    Quiet { id: zo; anchors { right: zt.left; rightMargin: Theme.s5 } by: 18; text: zr.modelData.off }
                    T { id: zt; anchors.right: parent.right; width: Math.max(76, implicitWidth); horizontalAlignment: Text.AlignRight; by: 18; tone: 0; text: zr.modelData.time; font.pixelSize: col.px(15); color: pk.c0 }
                }
            }
        }
    }

    // ── Weather ── Small: now. Medium: the next hours. Large: the next days
    Component {
        id: cWeather
        Piece {
            id: wx
            readonly property bool has: col.d.wxHas
            lead: wx.has ? 27 : 11
            implicitHeight: !wx.has ? nay.height : wx.sz === 0 ? 56 : wx.sz === 2 ? 142 + (col.d.wxDays.length ? 14 + col.d.wxDays.length * 30 : 0) : 142
            Say { id: nay; visible: !wx.has; say: col.d.wxSay }
            Big { id: tp; visible: wx.has; x: -2; by: 48; text: col.d.wxTemp; font.pixelSize: col.px(56); font.letterSpacing: -1 }
            T { visible: wx.has; x: tp.width + 14; by: 24; width: col.cw - x - 56; text: col.d.wxText; font.pixelSize: col.px(15); fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12 }
            Quiet { visible: wx.has; x: tp.width + 14; by: 45; width: col.cw - x - 56; text: col.d.wxLine; font.weight: col.d.wxAlert !== "" ? Font.DemiBold : Font.Normal; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 10 }
            Sig { visible: wx.has; anchors.right: parent.right; y: 4; name: col.d.wxIcon; box: 48 }
            Repeater {
                model: wx.sz > 0 ? col.d.wxHours : []
                Item {
                    id: hr
                    required property var modelData
                    required property int index
                    readonly property int al: hr.index === 0 ? Text.AlignLeft : hr.index === 5 ? Text.AlignRight : Text.AlignHCenter
                    x: Math.round(hr.index * (col.cw - 38) / 5); y: 76; width: 38; height: 66
                    Quiet { width: parent.width; horizontalAlignment: hr.al; elide: Text.ElideNone; by: 12; text: hr.modelData.label; font.pixelSize: col.px(11) }
                    Sig { y: 19; x: hr.index === 0 ? -1 : hr.index === 5 ? 15 : 7; name: hr.modelData.icon; box: 24 }
                    T { width: parent.width; horizontalAlignment: hr.al; by: 62; text: hr.modelData.temp; font.pixelSize: col.px(14) }
                }
            }
            Repeater {
                model: wx.sz === 2 ? col.d.wxDays : []
                Item { id: dy; required property var modelData; required property int index; y: 156 + dy.index * 30; width: parent.width; height: 30
                    T { by: 20; width: 54; text: dy.modelData.label }
                    Sig { x: 58; y: 4; name: col.d.sky(dy.modelData.icon); box: 22 }
                    T { x: 90; width: 34; horizontalAlignment: Text.AlignRight; by: 20; tone: 2; text: dy.modelData.lo; color: pk.c2 }
                    Rectangle { x: 138; y: 15; width: 140; height: 1; color: wx.pk.a(0.26) }
                    Rectangle { x: 138 + Math.round(140 * dy.modelData.f0); y: 14; width: Math.max(6, Math.round(140 * (dy.modelData.f1 - dy.modelData.f0))); height: 2; color: wx.pk.c0 }
                    T { anchors.right: parent.right; by: 20; tone: 0; text: dy.modelData.hi; color: pk.c0 }
                }
            }
        }
    }

    // ── Sticky ── a note, drawn in one line, held by a strip of tape, with its corner turned up
    Component {
        id: cSticky
        Item {
            id: st
            readonly property var slot: parent
            readonly property int sz: slot ? slot.sz : 1
            readonly property WidgetInk pk: slot ? slot.pk : col.plainInk
            readonly property int rows: st.sz === 0 ? 2 : st.sz === 2 ? 7 : 4
            readonly property int f: 34
            readonly property int rowH: 34
            readonly property real w: width
            readonly property real b: height - 0.5
            readonly property bool can: col.d.noteFace === "read" || col.d.noteFace === "empty"
            readonly property var note: st.can ? nt : null
            implicitHeight: 12 + 56 + st.rows * st.rowH + (st.sz === 0 ? 16 : st.rowH + 14)
            Shape {
                anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: st.pk.wine; strokeWidth: 1.2; fillColor: Qt.rgba(0, 0, 0, 0.30 * (1 - st.pk.mix)); joinStyle: ShapePath.RoundJoin
                    startX: 0.5; startY: 12.5
                    PathLine { x: st.w - 0.5; y: 12.5 } PathLine { x: st.w - 0.5; y: st.b - st.f } PathLine { x: st.w - st.f; y: st.b } PathLine { x: 0.5; y: st.b } PathLine { x: 0.5; y: 12.5 } }
                ShapePath { strokeColor: st.pk.a(0.75); strokeWidth: 1.2; fillColor: st.pk.a(0.14); joinStyle: ShapePath.RoundJoin
                    startX: st.w - 0.5; startY: st.b - st.f
                    PathQuad { x: st.w - st.f; y: st.b; controlX: st.w - st.f + 7; controlY: st.b - 9 }
                    PathQuad { x: st.w - st.f - 1; y: st.b - st.f - 1; controlX: st.w - st.f + 1; controlY: st.b - st.f * 0.5 }
                    PathQuad { x: st.w - 0.5; y: st.b - st.f; controlX: st.w - st.f * 0.5; controlY: st.b - st.f + 1 } }
            }
            Rectangle { x: Math.round((st.w - width) / 2); y: 1; width: 104; height: 22; rotation: -1.6; antialiasing: true; color: st.pk.a(0.17); border.width: 1; border.color: st.pk.a(0.12) }
            Head { x: Theme.s7; width: opn.x - x - 12; by: 50; text: col.d.noteName; font.weight: Font.Medium }
            Quiet { id: opn; visible: st.can && !undo.visible; anchors { right: parent.right; rightMargin: Theme.s7 } by: 50; text: qsTr("%1 open").arg(col.d.noteOpen) }
            Tap { id: undo; visible: st.can && col.h("noteCanUndo", false); anchors { right: parent.right; rightMargin: Theme.s7 } by: 50; text: qsTr("%1 · Undo").arg(col.h("noteUndoWhat", "")); onTapped: col.call("noteUndo") }
            Say { visible: !st.can; x: Theme.s7; y: 84; width: st.w - 2 * Theme.s7; say: col.d.noteSay }
            WidgetNote {
                id: nt
                visible: st.can
                x: Theme.s7; y: 64; width: st.w - 2 * Theme.s7
                pile: col; words: col.d
                rows: st.rows; adds: st.sz > 0; rowH: st.rowH; fold: st.f - Theme.s7 + 8
                px: col.px(14); ruled: true; lastRule: st.sz > 0; strike: true
                ink: st.pk.c0; inkSoft: st.pk.c2; inkDone: st.pk.c2; rule: Theme.soften(st.pk.wine, 0.55); boxInk: st.pk.c1; boxDoneLine: st.pk.c1; boxFill: st.pk.a(0.85); mark: st.pk.onFill; dot: st.pk.c1
            }
        }
    }

    // ── Photos ── the picture, and two small words under it. The piece keeps its height whatever the picture's shape: a
    // tall one stands on the left with its words beside it, any other fills the width and is cut. Without words the
    // picture takes the whole place
    Component {
        id: cPhotos
        Piece {
            id: ph
            readonly property bool has: col.d.phFace === "read"
            readonly property real ratio: col.d.phRatio > 0 ? col.d.phRatio : pic.ratio > 0 ? pic.ratio : 1.5
            readonly property bool tall: ph.has && col.d.phWords && ph.ratio < 1
            readonly property int ih: !ph.has ? ph.implicitHeight - 46 : ph.tall || !col.d.phWords ? ph.implicitHeight : ph.implicitHeight - 38
            readonly property int iw: ph.tall ? Math.min(col.cw - Theme.s7 - 128, Math.round(ph.ih * Math.max(0.6, ph.ratio))) : col.cw     // its words keep 128 px
            lead: Math.round(ph.ih / 2)
            implicitHeight: ph.sz === 0 ? 160 : ph.sz === 2 ? 320 : 230
            WidgetPicture { id: pic; visible: ph.has; width: ph.iw; height: ph.ih; path: col.d.phPath; onBroken: if (col.d.photo) col.d.photo.broken(pic.path) }
            T { visible: ph.has && !ph.tall; width: phm.x - 12; by: ph.ih + 26; tone: 0; text: col.d.phWord; font.pixelSize: col.px(15); color: pk.c0 }
            Quiet { id: phm; visible: ph.has && !ph.tall; anchors.right: parent.right; by: ph.ih + 26; text: col.d.phMore }
            Head { visible: ph.tall; x: ph.iw + Theme.s7; width: parent.width - x; by: ph.ih - (col.d.phMore !== "" ? 28 : 6); text: col.d.phWord; fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14 }
            Quiet { visible: ph.tall; x: ph.iw + Theme.s7; width: parent.width - x; by: ph.ih - 6; text: col.d.phMore }
            // no picture: its place, drawn in line, and why
            Shape {
                visible: !ph.has; width: parent.width; height: ph.ih; preferredRendererType: Shape.CurveRenderer
                ShapePath { strokeColor: ph.pk.wine; strokeWidth: 1.2; fillColor: "transparent"; PathRectangle { x: 0.6; y: 0.6; width: col.cw - 1.2; height: ph.ih - 1.2; radius: Theme.r1 } }
                ShapePath { strokeColor: ph.pk.c1; strokeWidth: 1.4; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                    PathPolyline { path: [[-84, 34], [-34, -16], [-4, 14], [22, -8], [84, 34]].map(function (q) { return Qt.point(col.cw / 2 + q[0], ph.ih / 2 + 6 + q[1]); }) } }
                ShapePath { strokeColor: ph.pk.c1; strokeWidth: 1.4; fillColor: "transparent"; PathAngleArc { centerX: col.cw / 2 + 34; centerY: ph.ih / 2 - 30; radiusX: 9; radiusY: 9; startAngle: 0; sweepAngle: 360 } }
            }
            T { visible: !ph.has; width: parent.width; by: ph.implicitHeight - 20; tone: 0; text: col.d.phSay[0]; font.pixelSize: col.px(15); color: pk.c0 }
            Quiet { visible: !ph.has; width: parent.width; by: ph.implicitHeight - 1; text: col.d.phSay[1] }
        }
    }

    // ── Calendar ── what comes next: one, two or five of them
    Component {
        id: cCalendar
        Piece {
            id: cal
            readonly property bool has: col.d.calFace === "read" || (col.d.calFace === "old" && col.d.next.length > 0)
            readonly property var rows: cal.has ? col.d.next.slice(0, [1, 2, 5][cal.sz]) : []
            readonly property int end: cal.has ? 42 + 58 * (cal.rows.length - 1) : calSay.height
            lead: 11
            implicitHeight: cal.end + (calOld.text !== "" ? 24 : 0)
            Repeater {
                model: cal.rows
                Item {
                    id: nx
                    required property var modelData
                    required property int index
                    y: nx.index * 58; width: parent.width; height: 42
                    T { width: parent.width - 80; by: 17; tone: nx.index === 0 ? 0 : 1; text: nx.modelData.title; font.pixelSize: col.px(nx.index === 0 ? 18 : 15); font.family: Theme.fUiTitle; color: nx.index === 0 ? pk.c0 : pk.c1 }
                    T { anchors.right: parent.right; by: 17; text: nx.modelData.time; font.pixelSize: col.px(13) }
                    Quiet { width: parent.width; by: 38; text: nx.modelData.soon }
                }
            }
            Say { id: calSay; visible: !cal.has; say: col.d.calSay }
            Quiet { id: calOld; visible: text !== ""; by: cal.end + 20; text: col.d.calOld }
        }
    }

    // ── Vitals ── Small: the readings. Medium: with their lines. Large: with the last minute
    Component {
        id: cVitals
        Piece {
            id: vi
            readonly property int step: [26, 40, 68][vi.sz]
            readonly property int n: col.d.cells.length
            readonly property int end: vi.n ? (vi.n - 1) * vi.step + [16, 25, 53][vi.sz] : viSay.height
            lead: vi.n ? 8 : 11
            implicitHeight: vi.end + (viOld.text !== "" ? 24 : 0)
            Repeater {
                model: vi.n
                Item { id: vt; required property int index; readonly property var m: col.d.cells[vt.index] || ({ name: "", value: "", more: "", v: 0, hist: [] })
                    y: vt.index * vi.step; width: parent.width; height: 25
                    T { by: 13; text: vt.m.name }
                    Quiet { id: vm; anchors.right: parent.right; width: Math.max(48, implicitWidth); horizontalAlignment: Text.AlignRight; by: 13; text: vt.m.more }
                    T { anchors { right: vm.left; rightMargin: Theme.s3 } by: 13; tone: 0; text: vt.m.value; color: pk.c0 }
                    Line { visible: vi.sz === 1 || (vi.sz === 2 && vt.m.hist.length === 0); y: vi.sz === 2 ? 38 : 23; v: vt.m.v }
                    Curve { visible: vi.sz === 2 && vt.m.hist.length > 0; y: 21; width: col.cw; height: 32; pts: vt.m.hist } }
            }
            Say { id: viSay; visible: vi.n === 0; say: col.d.vitSay }
            Quiet { id: viOld; visible: text !== ""; by: vi.end + 20; text: col.d.vitOld }
        }
    }

    // ── Media ── Small: what plays. Medium: how far it is. Large: with its cover and what comes next
    Component {
        id: cMedia
        Piece {
            id: me
            readonly property int x0: me.sz === 2 ? 96 + Theme.s7 : 0
            readonly property var nxt: me.sz === 2 && col.d.mpNext.length ? col.d.mpNext[0].title : ""
            readonly property int lineY: me.sz === 2 ? 116 : 55
            readonly property int end: !col.d.mpTimed || me.sz === 0 ? (me.sz === 2 ? 98 : 42) : me.lineY + 25
            lead: 11
            implicitHeight: me.end + (me.nxt !== "" ? 26 : 0)
            MediaArt { visible: me.sz === 2; width: 96; height: 96; mx: true; bleed: true; radius: Theme.r1; art: me.sz === 2 ? col.d.mpArt : ""; seed: col.d.mpTitle }
            Head { x: me.x0; width: parent.width - x - (me.sz === 2 ? 0 : 96); by: 18; text: col.d.mpTitle; font.pixelSize: col.px(18) }
            Quiet { x: me.x0; width: parent.width - x - (me.sz === 2 ? 0 : 96); by: 37; text: col.d.mpArtist }
            Quiet { visible: me.sz === 2; x: me.x0; width: parent.width - x; by: 55; text: col.d.mpAlbum }
            Keys3 { x: me.sz === 2 ? me.x0 : col.cw - width; y: me.sz === 2 ? 78 : 10 }
            Line {
                id: ml
                visible: col.d.mpTimed && me.sz > 0; y: me.lineY; v: col.d.mpFrac
                MouseArea { enabled: col.h("mpCanSeek", false); anchors { fill: parent; topMargin: -8; bottomMargin: -8 } cursorShape: Qt.PointingHandCursor; onClicked: function (m) { col.call("mpSeek", Math.max(0, Math.min(1, m.x / ml.width))); } }
            }
            Quiet { visible: ml.visible; by: me.lineY + 22; text: col.d.mpAt; font.pixelSize: col.px(11) }
            Quiet { visible: ml.visible; anchors.right: parent.right; by: me.lineY + 22; text: col.d.mpOf; font.pixelSize: col.px(11) }
            Quiet { visible: me.nxt !== ""; width: parent.width; by: me.end + 20; text: qsTr("Next: %1").arg(me.nxt) }
        }
    }
}
