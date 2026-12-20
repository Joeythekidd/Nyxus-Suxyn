// SetHero.qml - settings-hub-1211: what a Settings page OPENS with, to the Phone hub's bar (the owner 12-11: "all pages
// need to be that good looking and in depth ... settings and all its pages as well"). One card, black from the glass:
//   the plinth (the thing itself, drawn: SetHeroArt, or the page's own item) · its name set large · a status chip ·
//   one line of facts · a row of live readings (SetRead) · what the page wants to say · the actions.
// While something runs the card BECOMES the job: one big number, one line of light, the steps and what is happening.
// Every state has a face: loading (a chip that says so, dashes, never a made-up figure), off, problem, busy, done.
//   art / artState      the drawing and its live state        artItem   a Component instead (a real picture, the avatar)
//   reads               [{ label, value, unit, corner, note, frac, dial, spark, sparkMax, pips, pipsOn, hot, hotText, go }]
//                       plain objects; a tile with `go` (a function) opens something
//   live                a slot under the readings for a control that belongs up here (the volume)
//   default slot        the actions (SetButton), wrapped onto a second line when they do not fit
// It exists only under Theme.mxBleed: with theme_bleed off it is not there and the page is as it was.
import QtQuick
import QtQuick.Layouts

Item {
    id: hero
    property string art: ""
    property var artState: ({})
    property Component artItem: null
    property int plinthW: hero.width >= 900 ? 168 : 124      // the drawing grows with the card
    property string title: ""
    property string status: ""
    property string statusTone: "ok"             // ok (a point) | dim (a ring) | hot (the white tag)
    property string sub: ""
    property var reads: []
    property var menu: []                        // rows for the "..." button
    property string menuTitle: hero.title
    // the job
    property bool busy: false
    property real pct: -1                        // 0..100; -1 = no figure to show, and none is invented
    property string busyTitle: ""
    property string busySub: ""
    property var steps: []
    property int stepAt: 0
    property string foot: ""
    // what it has to say: a problem is told in full white with the mark, a note in the label white
    property string note: ""
    property string problem: ""
    property alias live: liveCol.data
    default property alias actions: acts.data
    property Component actionsItem: null         // the same line handed in as one Component (SetInstGeneric)
    readonly property bool isSetHero: true

    visible: Theme.mxBleed
    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: Math.max(lay.implicitHeight, 124) + 2 * hero.padV
    readonly property int padV: 18
    readonly property int padH: 18

    MbPool { anchors.fill: parent; kind: "tile"; radius: Theme.r2 }

    RowLayout {
        id: lay
        x: hero.padH; y: hero.padV
        width: hero.width - 2 * hero.padH
        spacing: Theme.s6
        Item {
            visible: hero.art !== "" || hero.artItem !== null
            Layout.preferredWidth: hero.plinthW
            Layout.fillHeight: true
            Layout.minimumHeight: 148
            Layout.maximumHeight: 236
            Layout.alignment: Qt.AlignTop
            MbPool { anchors.fill: parent; kind: "deep"; plain: true; radius: Theme.r1; feather: Theme.mbRow; wear: false }
            SetHeroArt {
                visible: hero.artItem === null && hero.art !== ""
                anchors.centerIn: parent
                width: Math.min(parent.width - 16, 136, (parent.height - 12) / 1.2); height: width * 1.2
                kind: hero.art !== "" ? hero.art : "laptop"; state_: hero.artState
            }
            Loader { anchors.fill: parent; anchors.margins: 8; active: hero.artItem !== null && hero.visible; sourceComponent: hero.artItem }
        }
        ColumnLayout {
            id: main
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignTop
            spacing: 12
            // the name, its state, more. When the two do not fit on one line (large text, a long device name) the state goes
            // under the name and the name may take two lines: a name is never cut to make room for a chip
            RowLayout {
                id: head
                readonly property bool stacked: hero.status !== "" && ttl.implicitWidth + 40 + chip.width + (hero.menu.length > 0 ? 48 : 0) > main.width
                Layout.fillWidth: true
                spacing: 12
                Text {
                    id: ttl
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.minimumWidth: 60
                    textFormat: Text.PlainText
                    text: hero.title
                    color: Theme.mbW
                    font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(26); font.weight: Font.Light
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    renderType: Theme.textCrisp
                    Accessible.role: Accessible.Heading
                    Accessible.name: hero.title
                }
                SetChip { id: chip; visible: hero.status !== "" && !head.stacked; Layout.alignment: Qt.AlignVCenter; Layout.minimumWidth: width; Layout.preferredWidth: width
                    text: hero.status; tone: hero.statusTone }
                Item { Layout.fillWidth: true; Layout.preferredWidth: 1 }
                SetButton {
                    visible: hero.menu.length > 0
                    icon: "more"
                    tip: qsTr("More")
                    onClicked: Menu.openAtPointer(hero.menu, null, hero.menuTitle, 0, 0)
                }
            }
            SetChip { visible: head.stacked; Layout.topMargin: -4; Layout.minimumWidth: width; Layout.preferredWidth: width; Layout.preferredHeight: height; text: hero.status; tone: hero.statusTone }
            MbT {
                visible: hero.sub !== ""
                Layout.fillWidth: true
                Layout.topMargin: head.stacked ? -2 : -6
                px: 12; tone: 2
                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                text: hero.sub
            }
            // ── at rest: the readings ──
            GridLayout {
                id: grid
                visible: !hero.busy && hero.reads.length > 0
                Layout.fillWidth: true
                readonly property int fit: Math.max(1, Math.floor((main.width + 10) / (116 * Theme.typeScale + 10)))
                columns: Math.min(hero.reads.length, grid.fit)
                columnSpacing: Theme.s4; rowSpacing: Theme.s4
                Repeater {
                    model: hero.reads.length
                    delegate: SetRead {
                        required property int index
                        readonly property var d: hero.reads[index] || ({})
                        Layout.columnSpan: index === hero.reads.length - 1 && grid.columns > 1 ? grid.columns - index % grid.columns : 1
                        label: d.label || ""
                        value: d.value === undefined || d.value === null ? "" : String(d.value)
                        words: d.words === true || !/^[<~≈+\-−]?[0-9][0-9.,:×x\/ ]*$/.test(value)
                        unit: d.unit || ""
                        corner: d.corner || ""
                        note: d.note || ""
                        frac: d.frac === undefined ? -1 : d.frac
                        dial: d.dial === true
                        spark: d.spark || []
                        sparkMax: d.sparkMax || 0
                        pips: d.pips || 0
                        pipsOn: d.pipsOn || 0
                        hot: d.hot === true
                        hotText: d.hotText || qsTr("CHECK")
                        links: typeof d.go === "function"
                        onTapped: d.go()
                    }
                }
            }
            // ── a job running ──
            ColumnLayout {
                visible: hero.busy
                Layout.fillWidth: true
                spacing: Theme.s4
                RowLayout {
                    spacing: Theme.s5
                    Row {
                        visible: hero.pct >= 0
                        spacing: Theme.s1
                        Text { id: big; textFormat: Text.PlainText; text: String(Math.round(Math.max(0, Math.min(100, hero.pct)))); color: Theme.mbW
                            font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(44); font.weight: Font.Light; font.features: ({ "tnum": 1 }); renderType: Theme.textCrisp }
                        MbT { anchors.baseline: big.baseline; px: 16; tone: 2; text: "%" }
                    }
                    ColumnLayout {
                        spacing: 2
                        MbT { px: 13; tone: 0; font.weight: Font.DemiBold; text: hero.busyTitle; Layout.maximumWidth: main.width - 110; elide: Text.ElideRight }
                        MbT { visible: text !== ""; px: 11; tone: 2; text: hero.busySub; Layout.maximumWidth: main.width - 110; wrapMode: Text.WordWrap }
                    }
                }
                Item {
                    Layout.fillWidth: true; implicitHeight: 10
                    MbBar { visible: hero.pct >= 0; width: parent.width; height: 10; trackH: 4; value: hero.pct / 100; knob: true }
                    // no figure from the tool: a short light that travels, not a guessed percentage (still under Reduce motion)
                    Item {
                        visible: hero.pct < 0; anchors.fill: parent; clip: true
                        Rectangle { y: 3; width: parent.width; height: 4; radius: 2; color: Theme.mbTrk }
                        Rectangle {
                            id: run
                            y: 3; width: parent.width * 0.28; height: 4; radius: 2
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.mbA(0) } GradientStop { position: 1; color: Theme.mbW } }
                            x: Theme.stillMotion ? parent.width * 0.36 : -width
                            property int at: 0
                            // 20 steps a second, only while it shows: a full-rate animation would keep the whole window painting
                            Timer { interval: 50; repeat: true; running: hero.busy && hero.pct < 0 && hero.visible && !Theme.stillMotion
                                onTriggered: { run.at = (run.at + 1) % 48; run.x = -run.width + (run.parent.width + run.width) * run.at / 47; } }
                        }
                    }
                }
                Flow {
                    visible: hero.steps.length > 0
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: hero.steps
                        delegate: Row {
                            id: st
                            required property var modelData
                            required property int index
                            spacing: 8
                            Rectangle { visible: st.index > 0; width: 16; height: 1; color: Theme.mbA(0.16); anchors.verticalCenter: parent.verticalCenter }
                            NyxIcon { visible: st.index < hero.stepAt; name: "check"; size: 11; color: Theme.mbT2; anchors.verticalCenter: parent.verticalCenter }
                            MbT { px: 11; tone: st.index === hero.stepAt ? 0 : 2; font.weight: st.index === hero.stepAt ? Font.DemiBold : Font.Normal; text: String(st.modelData) }
                        }
                    }
                }
                MbT { visible: hero.foot !== ""; Layout.fillWidth: true; px: 11; tone: 3; elide: Text.ElideMiddle; text: hero.foot }
            }
            ColumnLayout { id: liveCol; Layout.fillWidth: true; spacing: Theme.s4; visible: children.length > 0 }
            RowLayout {
                visible: hero.problem !== "" || hero.note !== ""
                Layout.fillWidth: true
                spacing: 8
                NyxIcon { visible: hero.problem !== ""; name: "warn"; size: 14; color: Theme.mbW; Layout.alignment: Qt.AlignTop }
                MbT {
                    Layout.fillWidth: true
                    px: 12; tone: hero.problem !== "" ? 0 : 2; wrapMode: Text.WordWrap
                    text: hero.problem !== "" ? hero.problem : hero.note
                    Accessible.role: hero.problem !== "" ? Accessible.AlertMessage : Accessible.StaticText
                    Accessible.name: text
                }
            }
            Flow { id: acts; Layout.fillWidth: true; spacing: 8; visible: children.length > 0 }
            Loader { Layout.fillWidth: true; active: hero.actionsItem !== null; visible: active; sourceComponent: hero.actionsItem }
        }
    }
}
