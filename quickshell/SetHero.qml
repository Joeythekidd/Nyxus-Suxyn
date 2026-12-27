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
//
// ONE HERO A PAGE (T-0144, PRP-0272). A page that opens on a stage of its own (SetPage.ownStage) already has its
// picture and its name set large. A hero on such a page does not stand under the stage as a second one: it FOLDS into
// the stage's ledger. Folded, it draws no pool and no plinth, and it does not say again what the stage says: a name or
// a state the stage already prints is left out, one the stage does not print is kept as a quiet caption. The line of
// facts, the readings, the control in `live`, the job, the note and every action stay exactly as they are.
// The kit those stages are built from is at the foot of this file.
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

    // ── the fold ──
    property SetPage hostPage: null              // the page this hero is on (found when the hero is placed)
    // a page that says it brings its own stage, and this hero is not that stage
    readonly property bool folded: hero.hostPage !== null && hero.hostPage.ownStage && hero.hostPage.stageCard !== null
                                   && hero.hostPage.stageCard !== hero && hero.hostPage.stageCard !== hero.parent
    // what the page's stage prints, lower case: read when the hero's own words change (they change with the stage's:
    // both come from the same state), never on a repeating clock
    property var stageSays: []
    readonly property bool titleSaid: hero.folded && hero.stageSays.indexOf(hero.title.trim().toLowerCase()) >= 0
    readonly property bool statusSaid: hero.folded && hero.stageSays.indexOf(hero.status.trim().toLowerCase()) >= 0
    readonly property bool showTitle: hero.title !== "" && !hero.titleSaid
    readonly property bool showStatus: hero.status !== "" && !hero.statusSaid
    function findPage() {
        let p = hero.parent;
        for (let i = 0; p && i < 24; i++) {
            if (p instanceof SetPage)
                return p;
            p = p.parent;
        }
        return null;
    }
    function wordsOf(it, depth, out) {
        if (!it || depth > 16 || it === hero || it.visible === false)
            return;
        if (it.text !== undefined && it.font !== undefined && typeof it.text === "string" && it.text.trim() !== "")
            out.push(it.text.trim().toLowerCase());
        const k = it.children;
        for (let i = 0; k && i < k.length; i++)
            hero.wordsOf(k[i], depth + 1, out);
    }
    function hearStage() {
        const out = [];
        if (hero.folded)
            hero.wordsOf(hero.hostPage.stageCard, 0, out);
        hero.stageSays = out;
    }
    // asked for after the change has settled, by a one-shot that dies with the hero (a deferred call could still arrive
    // while a page that is closing takes its hero apart)
    Timer { id: hear; interval: 0; onTriggered: hero.hearStage() }
    onParentChanged: hero.hostPage = hero.findPage()
    Component.onCompleted: { hero.hostPage = hero.findPage(); hear.restart(); }
    onFoldedChanged: hear.restart()
    onTitleChanged: if (hero.folded) hear.restart()
    onStatusChanged: if (hero.folded) hear.restart()
    onVisibleChanged: if (hero.folded && hero.visible) hear.restart()

    visible: Theme.mxBleed
    Layout.fillWidth: true
    implicitWidth: 480
    implicitHeight: (hero.folded ? lay.implicitHeight : Math.max(lay.implicitHeight, 124)) + hero.padTop + hero.padV
    // T-0218: the page's own top wears the Board's frame like every section under it, and nothing lies behind it
    readonly property int padTop: hero.padV + Theme.s5
    readonly property int padV: 18
    readonly property int padH: 18

    BoardFrame { anchors.fill: parent; capH: 20; title: !hero.folded ? qsTr("Overview") : hero.showTitle ? hero.title : qsTr("Details") }

    RowLayout {
        id: lay
        x: hero.padH; y: hero.padTop
        width: hero.width - 2 * hero.padH
        spacing: Theme.s6
        Item {
            visible: !hero.folded && (hero.art !== "" || hero.artItem !== null)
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
            Loader { anchors.fill: parent; anchors.margins: 8; active: hero.artItem !== null && hero.visible && !hero.folded; sourceComponent: hero.artItem }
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
                readonly property bool stacked: hero.showStatus && hero.showTitle && ttl.implicitWidth + 40 + chip.width + (hero.menu.length > 0 ? 48 : 0) > main.width
                // folded, with its name and state both said by the stage and no menu: the line is not there at all
                visible: (hero.showTitle && !hero.folded) || hero.showStatus || hero.menu.length > 0
                Layout.fillWidth: true
                spacing: 12
                Text {
                    id: ttl
                    visible: hero.showTitle && !hero.folded          // folded, the name stands in the frame's line
                    Layout.fillWidth: true
                    Layout.maximumWidth: Math.ceil(implicitWidth)
                    Layout.minimumWidth: 60
                    textFormat: Text.PlainText
                    text: hero.title
                    color: Theme.mbW
                    font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(32); font.weight: Font.Light
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                    renderType: Theme.textCrisp
                    Accessible.role: Accessible.Heading
                    Accessible.name: hero.title
                }
                SetChip { id: chip; visible: hero.showStatus && !head.stacked; Layout.alignment: Qt.AlignVCenter; Layout.minimumWidth: width; Layout.preferredWidth: width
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
                Layout.topMargin: !head.visible ? 0 : head.stacked ? -2 : -6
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
                        usage: d.usage === true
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

    // ══ THE STAGE KIT (T-0144): the stage a Settings page opens on, and the parts it is built from ══
    //
    // The owner, Dec 23: "all apps and Settings need centerpieces with more character and more depth". Every Settings
    // page used to open on the same card (a small drawing on a plinth, the page's name, three reading tiles). A page now
    // opens on a stage of its OWN: one idea drawn from what the page is for (the field a radio reaches, the wires from a
    // kind of file to the app that opens it, a display that shows a number the way the calculator will). This block is the
    // kit those stages share, so the family is one hand: the same lamp, the same pill, the same plate, the same light.
    //
    //     SetPage {
    //         ownStage: true                                   // the shared page hero steps back
    //         Loader {
    //             Layout.fillWidth: true; active: Theme.mxBleed; visible: active
    //             sourceComponent: SetHero.Stage {
    //                 name: qsTr("Bluetooth"); tone: page.on ? "ok" : "dim"
    //                 SetHero.Words { title: ...; sub: ...; tone: ... }
    //                 ...the page's own scene, drawn with the parts below and plain items...
    //                 Flow { SetHero.Pill { label: ...; value: ... } }
    //             }
    //         }
    //     }
    //
    // THE RULES A STAGE KEEPS (they are the owner's, and the gates check most of them):
    //   * ONE glass. A stage is printed on the window's own glass: it draws no slab, no pool and no dark fill. Depth is
    //     light: a plate is a breath of plum with light on its upper edge, a lamp has a halo, a rule fades before its ends.
    //   * Light is white. The accent light (Theme.swaOkMi) says "live", the warm one (Theme.swaWarnMi) says "look here",
    //     Theme.swaDangerMi says "broken". Nothing else carries a colour, and no literal colour is written anywhere.
    //   * Real or nothing. A part shows a value the page holds, or it is not shown. A missing thing (no adapter, no
    //     printer, no journal) has a face of its own: the scene at rest, hollow, with the words that say why.
    //   * Cheap at rest. Nothing here runs on a clock. A part that moves does so once, on a change, in Theme.dur* time
    //     (so Reduce motion makes it a step). A scene that wants an ambient move asks `awake` first: it is false while
    //     the window is hidden, under Reduce motion and while the computer is saving power.
    //   * Every part that can be pressed is a real control: Tab reaches it, Space and Enter press it, it has a name.
    //
    // THE PARTS (inline components: write SetHero.Pill { }, SetHero.Plate { } ... from any page)
    //   Words    the verdict: a lamp, a kicker in small capitals, the title set large, one line under it
    //   Lamp     a point of light with a halo, in a tone; it beats once when `beat` changes
    //   Pill     a micro-pill: a point of light, a label, a value. With `go` (a function) it is a button
    //   Figure   a figure set large with its unit and a caption
    //   Key      a round key with a glyph
    //   Plate    a body: a breath of plum, a rim, light along its upper edge. Children go inside
    //   Rule     a hairline of light that is gone before its ends (across, or `vertical`)
    //   Tag      a word in small capitals (an annunciator, a lane's name, an axis label)
    //   Meter    a track with a lit part, an optional notch (`mark`) and an optional knob
    //   Bar      one upright of a count: glass lit from above; with a tone it is lit through
    //   Trace    readings drawn as lines over a bed (a history, two histories, a limit line). Painted on change only
    //
    // WHY THEY LIVE IN THIS FILE: Quickshell does not make up a type list for a folder that has a qmldir, so a new
    // file's type is only known by name once qmldir lists it. SetHero is listed; its inline components come with it.
    component Stage: Item {
        id: stage

        property string name: ""                    // what a screen reader calls the stage
        property string tone: "dim"                 // its light: "ok" | "warn" | "bad" | "dim" (no light)
        property int pad: Theme.s6
        property int gap: Theme.s6
        default property alias content: body.data

        readonly property bool isSetStage: true
        // wide enough to stand a scene BESIDE the words; under this a page stacks them
        readonly property bool wide: stage.width >= 600
        readonly property bool lit: stageHov.hovered
        // really on screen: an item stays `visible` while its window is hidden, so the window is asked too
        readonly property bool shown: stage.visible && stage.Window.window !== null && stage.Window.window.visible
        // an ambient move may run: on screen, motion wanted, and the computer is not saving power
        readonly property bool awake: stage.shown && !Theme.stillMotion && !Sys.ambientSaving
        readonly property color light: stage.lightOf(stage.tone)
        function lightOf(t) {
            return t === "ok" ? Theme.swaOkMi : t === "warn" ? Theme.swaWarnMi : t === "bad" ? Theme.swaDangerMi : Theme.swLabel;
        }

        Layout.fillWidth: true
        implicitWidth: 480
        implicitHeight: body.implicitHeight + 2 * stage.pad + stage.brow
        readonly property int brow: Theme.mxBleed ? Theme.s5 : 0          // the frame's line runs above what the stage shows
        Accessible.role: Accessible.Grouping
        Accessible.name: stage.name
        HoverHandler { id: stageHov }
        BoardFrame { anchors.fill: parent; capH: 20; title: qsTr("Overview") }          // T-0218: the Board's line, as every section has it

        ColumnLayout {
            id: body
            x: stage.pad
            y: stage.pad + stage.brow
            width: Math.max(0, stage.width - 2 * stage.pad)
            spacing: stage.gap
        }
    }

    // ══ LAMP ═════════════════════════════════════════════════════════════════════════════════════
    // "dim" is a hollow ring: nothing is lit, and nothing pretends to be.
    component Lamp: Item {
        id: lamp
        property string tone: "dim"
        property var beat: null                 // any value: the halo beats once when it changes
        property int size: Theme.s7
        readonly property color light: lamp.tone === "ok" ? Theme.swaOkMi : lamp.tone === "warn" ? Theme.swaWarnMi
                                     : lamp.tone === "bad" ? Theme.swaDangerMi : Theme.swLabel
        readonly property bool hollow: lamp.tone === "dim"
        implicitWidth: lamp.size
        implicitHeight: lamp.size
        Accessible.ignored: true
        Rectangle {
            id: lampHalo
            anchors.centerIn: parent
            width: lamp.size; height: lamp.size; radius: lamp.size / 2
            visible: !lamp.hollow
            color: Theme.soften(lamp.light, 0.18)
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        Rectangle {
            anchors.centerIn: parent
            width: Math.round(lamp.size * 0.4); height: width; radius: width / 2
            color: Theme.soften(lamp.light, lamp.hollow ? 0 : 1)
            border.width: lamp.hollow ? 1 : 0
            border.color: Theme.soften(lamp.light, 0.7)
            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
        }
        SequentialAnimation {
            id: lampBeat
            NumberAnimation { target: lampHalo; property: "scale"; to: 1.5; duration: Theme.durQuick; easing.type: Easing.OutQuad }
            NumberAnimation { target: lampHalo; property: "scale"; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
        }
        onBeatChanged: if (!lamp.hollow && !Theme.stillMotion) lampBeat.restart()
    }

    // ══ TAG ══════════════════════════════════════════════════════════════════════════════════════
    component Tag: Text {
        id: tag
        property bool on: false                 // lit: the word is the state now
        property color ink: tag.on ? Theme.swText : Theme.swHint
        renderType: Theme.textCrisp
        textFormat: Text.PlainText
        color: tag.ink
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Theme.wStrong
        font.capitalization: Font.AllUppercase
        font.letterSpacing: Theme.trackMicro
        elide: Text.ElideRight
        Behavior on color { ColorAnimation { duration: Theme.durHover } }
    }

    // ══ WORDS ════════════════════════════════════════════════════════════════════════════════════
    // The verdict. `title` may be an outside string (a device, a track, a printer): it is always plain text.
    component Words: RowLayout {
        id: words
        property string kicker: ""
        property string title: ""
        property string sub: ""
        property string tone: "dim"
        property bool lamp: true
        property int titleLines: 2
        Layout.fillWidth: true
        spacing: Theme.s5
        // the lamp stands beside the first line of the words, level with its middle
        Lamp {
            visible: words.lamp
            tone: words.tone
            beat: words.title
            Layout.alignment: Qt.AlignTop
            Layout.topMargin: Math.max(0, Math.round(((wordsKicker.visible ? wordsKicker.implicitHeight : wordsTitle.font.pixelSize * 1.25) - implicitHeight) / 2))
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s2
            Tag { id: wordsKicker; visible: text !== ""; Layout.fillWidth: true; text: words.kicker; ink: Theme.swLabel }
            Text {
                id: wordsTitle
                Layout.fillWidth: true
                visible: text !== ""
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: words.title
                color: Theme.swText
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.typePx(32)
                font.weight: Font.Light
                wrapMode: Text.Wrap
                maximumLineCount: words.titleLines
                elide: Text.ElideRight
                Accessible.role: Accessible.Heading
                Accessible.name: words.title
            }
            Text {
                Layout.fillWidth: true
                visible: text !== ""
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: words.sub
                color: Theme.swLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                wrapMode: Text.WordWrap
                maximumLineCount: 3
                elide: Text.ElideRight
            }
        }
    }

    // ══ PILL ═════════════════════════════════════════════════════════════════════════════════════
    // tone "" = no point of light. `go` makes it a button (it opens the place that fact is set).
    component Pill: Item {
        id: pill
        property string label: ""
        property string value: ""
        property string tone: ""
        property bool hollow: false             // the point is a ring: the thing is there and off
        property var go: null
        readonly property bool links: typeof pill.go === "function"
        readonly property color light: pill.tone === "ok" ? Theme.swaOkMi : pill.tone === "warn" ? Theme.swaWarnMi
                                     : pill.tone === "bad" ? Theme.swaDangerMi : Theme.swLabel
        readonly property bool lit: pillHov.hovered || pill.activeFocus
        // The most it may take. In a Flow that is the Flow's width, so a pill never runs out of its column or under
        // what stands beside it; a page can give another limit. What does not fit is cut with an ellipsis (the value
        // first, the label only when the value is gone), and the whole text stays its name for a screen reader.
        property real limit: pill.parent instanceof Flow && pill.parent.width > 0 ? pill.parent.width : 0
        // what it takes when nothing holds it back
        readonly property real natural: Math.ceil((pillDot.visible ? pillDot.width + pillRow.spacing : 0) + (pillLabel.visible ? pillLabel.implicitWidth : 0)
                                                  + (pillLabel.visible && pillValue.visible ? pillRow.spacing : 0) + (pillValue.visible ? pillValue.implicitWidth : 0)) + 2 * Theme.s5
        // what it is short of that (0 or less: it has its room)
        readonly property real short_: Math.max(0, pill.natural - pill.width)
        implicitWidth: pill.natural
        width: pill.limit > 0 ? Math.min(pill.implicitWidth, pill.limit) : pill.implicitWidth
        implicitHeight: Math.max(Theme.s8, pillRow.implicitHeight + 2 * Theme.s2)
        activeFocusOnTab: pill.links
        Accessible.role: pill.links ? Accessible.Button : Accessible.StaticText
        Accessible.name: pill.label + (pill.value !== "" ? ": " + pill.value : "")
        Accessible.focusable: pill.links
        Accessible.onPressAction: if (pill.links) pill.go()
        Keys.onPressed: function (ev) {
            if (pill.links && (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { pill.go(); ev.accepted = true; }
        }
        scale: pillTap.pressed ? 0.97 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Theme.mbA(pill.links && pill.lit ? 0.10 : 0.04)
            border.width: 1
            border.color: Theme.soften(Theme.swaPlumLit, pill.links && pill.lit ? 0.62 : 0.26)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
            Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
        }
        Row {
            id: pillRow
            anchors.centerIn: parent
            spacing: Theme.s3
            Rectangle {
                id: pillDot
                anchors.verticalCenter: parent.verticalCenter
                visible: pill.tone !== ""
                width: 6; height: 6; radius: 3
                color: Theme.soften(pill.light, pill.hollow ? 0 : 1)
                border.width: pill.hollow ? 1 : 0
                border.color: pill.light
            }
            Text {
                id: pillLabel
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                width: pill.short_ <= pillValue.implicitWidth ? implicitWidth : Math.max(0, implicitWidth - (pill.short_ - pillValue.implicitWidth))
                elide: Text.ElideRight
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: pill.label
                color: Theme.swLabel
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
            }
            Text {
                id: pillValue
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                width: pill.short_ <= 0 ? implicitWidth : Math.max(0, implicitWidth - pill.short_)
                elide: Text.ElideRight
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: pill.value
                color: Theme.swText
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                font.weight: Theme.wStrong
                font.features: ({ "tnum": 1 })
            }
        }
        HoverHandler { id: pillHov; enabled: pill.links; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: pillTap; enabled: pill.links; onTapped: pill.go() }
        FocusRing { anchors.fill: parent; active: pill.activeFocus; radius: pill.height / 2 }
    }

    // ══ FIGURE ═══════════════════════════════════════════════════════════════════════════════════
    // `value` "" = nothing to read: a dash, never a made-up figure.
    component Figure: Column {
        id: fig
        property string value: ""
        property string unit: ""
        property string caption: ""
        property int px: Theme.tJumbo
        property bool hot: false
        spacing: Theme.s1
        Accessible.role: Accessible.StaticText
        Accessible.name: (fig.caption !== "" ? fig.caption + ": " : "") + (fig.value !== "" ? fig.value + " " + fig.unit : "")
        Row {
            spacing: Theme.s1
            Text {
                id: figNumber
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: fig.value !== "" ? fig.value : "\u2013 \u2013"
                color: fig.hot && fig.value !== "" ? Theme.swaWarnMi : Theme.swText      // a missing figure is never hot
                opacity: fig.value !== "" ? 1 : 0.42
                font.family: Theme.fUiTitle
                font.pixelSize: fig.px
                font.weight: Font.Light
                font.features: ({ "tnum": 1 })
                Behavior on color { ColorAnimation { duration: Theme.durBase } }
            }
            Text {
                anchors.baseline: figNumber.baseline
                visible: fig.value !== "" && fig.unit !== ""
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: fig.unit
                color: Theme.swLabel
                font.family: Theme.fUi
                font.pixelSize: Math.max(Theme.tLabel, Math.round(fig.px * 0.3))
            }
        }
        Tag { visible: text !== ""; text: fig.caption; ink: Theme.swLabel }
    }

    // ══ KEY ══════════════════════════════════════════════════════════════════════════════════════
    component Key: Item {
        id: key
        property string glyph: "refresh"
        property string label: ""               // its name (a screen reader, the hover)
        property bool on: false                 // it holds a state that is on
        property bool busy: false
        property int size: Theme.s10
        signal tapped()
        implicitWidth: key.size
        implicitHeight: key.size
        activeFocusOnTab: key.enabled
        opacity: key.enabled ? (key.busy ? 0.6 : 1) : 0.42
        scale: keyTap.pressed ? 0.96 : 1
        Accessible.role: Accessible.Button
        Accessible.name: key.label
        Accessible.focusable: key.enabled
        Accessible.onPressAction: if (key.enabled) key.tapped()
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { key.tapped(); ev.accepted = true; }
        }
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: Theme.mbA(keyTap.pressed ? 0.16 : keyHov.hovered ? 0.10 : key.on ? 0.07 : 0.03)
            border.width: 1
            border.color: Theme.soften(Theme.swaPlumLit, keyHov.hovered || key.on ? 0.62 : 0.30)
            Behavior on color { ColorAnimation { duration: Theme.durHover } }
            Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
        }
        NyxIcon {
            anchors.centerIn: parent
            name: key.glyph
            size: Math.round(key.size * 0.4)
            color: key.on || keyHov.hovered ? Theme.swText : Theme.swLabel
        }
        HoverHandler { id: keyHov; enabled: key.enabled; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: keyTap; enabled: key.enabled; onTapped: key.tapped() }
        FocusRing { anchors.fill: parent; active: key.activeFocus; radius: key.size / 2 }
    }

    // ══ RULE ═════════════════════════════════════════════════════════════════════════════════════
    component Rule: Rectangle {
        id: rule
        property bool vertical: false
        property color ink: Theme.swaPlumLit
        property real strength: 0.5
        property bool half: false               // it starts at full light and fades one way only (a wire from a node)
        implicitWidth: rule.vertical ? 1 : Theme.s10
        implicitHeight: rule.vertical ? Theme.s10 : 1
        color: Theme.swaClear
        gradient: Gradient {
            orientation: rule.vertical ? Gradient.Vertical : Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.soften(rule.ink, rule.half ? rule.strength : 0) }
            GradientStop { position: 0.5; color: Theme.soften(rule.ink, rule.strength) }
            GradientStop { position: 1.0; color: Theme.soften(rule.ink, 0) }
        }
    }

    // ══ PLATE ════════════════════════════════════════════════════════════════════════════════════
    // A body on the glass: the Board's wine line round it and nothing laid on the glass inside (T-0218: matte, no lit edge,
    // no fill). `lift` 0 (a quiet bed) .. 2 (the thing the eye goes to) is the line's strength. `hollow` = the thing is
    // absent: its outline is fainter.
    component Plate: Item {
        id: plate
        property real lift: 1
        property bool hollow: false
        property bool lit: false                // under the hand, or the live one of several
        property real radius: Theme.r1
        property color light: Theme.swaW
        property color edge: Theme.wineLine     // the rim; a drawing of a thing gives it the thing's colour (T-0175)
        default property alias content: plateIn.data
        Rectangle {
            anchors.fill: parent
            radius: plate.radius
            color: Theme.swaClear
            border.width: 1
            border.color: plate.edge !== Theme.wineLine ? Theme.soften(plate.edge, 0.35 + (plate.hollow ? 0.22 : 0.18 + 0.10 * plate.lift) + (plate.lit ? 0.22 : 0))
                        : plate.lit ? Theme.wineGraph : Theme.soften(Theme.wineLine, plate.hollow ? 0.5 : Math.min(1, Theme.boardLineA + 0.1 * plate.lift))
            Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
        }
        Item { id: plateIn; anchors.fill: parent }
    }

    // ══ METER ════════════════════════════════════════════════════════════════════════════════════
    // value < 0 = no reading: the track alone. `from` lets the lit part start somewhere other than the left end
    // (a range). `mark` (0..1, < 0 = none) is a notch: a limit, a threshold.
    component Meter: Item {
        id: meter
        property real value: -1
        property real from: 0
        property real mark: -1
        property bool knob: false
        property bool vertical: false
        property string tone: ""                // "" = white
        property int thick: Theme.s2
        // the lit part's light: a tone, or (set by the page) the own colour of the thing measured
        property color ink: meter.tone === "ok" ? Theme.swaOkMi : meter.tone === "warn" ? Theme.swaWarnMi
                          : meter.tone === "bad" ? Theme.swaDangerMi : Theme.swaW
        // one measure of a thing that holds several (a three-colour cartridge): the lit part is drawn in up to four
        // lights side by side, across the bar. Empty: the one light above.
        property var inks: []
        readonly property int bands: Math.min(4, meter.inks.length)
        function band(i) { return meter.bands > 1 ? meter.inks[Math.min(i, meter.bands - 1)] : meter.ink; }
        function edge(i) { return meter.bands > 1 ? Math.min(i, meter.bands) / meter.bands : i > 0 ? 1 : 0; }
        readonly property real v: Math.max(0, Math.min(1, meter.value))
        readonly property real f: Math.max(0, Math.min(meter.v, meter.from))
        readonly property real run: meter.vertical ? meter.height : meter.width
        implicitWidth: meter.vertical ? Theme.s5 : Theme.s12
        implicitHeight: meter.vertical ? Theme.s12 : Theme.s5
        Accessible.ignored: true
        Rectangle {             // the track
            x: meter.vertical ? Math.round((meter.width - meter.thick) / 2) : 0
            y: meter.vertical ? 0 : Math.round((meter.height - meter.thick) / 2)
            width: meter.vertical ? meter.thick : meter.width
            height: meter.vertical ? meter.height : meter.thick
            radius: meter.thick / 2
            color: Theme.mbA(0.10)
        }
        Rectangle {             // the lit part
            visible: meter.value >= 0
            x: meter.vertical ? Math.round((meter.width - meter.thick) / 2) : Math.round(meter.f * meter.run)
            y: meter.vertical ? Math.round((1 - meter.v) * meter.run) : Math.round((meter.height - meter.thick) / 2)
            width: meter.vertical ? meter.thick : Math.max(meter.thick, Math.round((meter.v - meter.f) * meter.run))
            height: meter.vertical ? Math.max(meter.thick, Math.round((meter.v - meter.f) * meter.run)) : meter.thick
            radius: meter.thick / 2
            color: meter.ink
            gradient: meter.bands > 1 ? bandsLight : null
            Gradient {
                id: bandsLight
                orientation: meter.vertical ? Gradient.Horizontal : Gradient.Vertical
                GradientStop { position: meter.edge(0); color: meter.band(0) }
                GradientStop { position: meter.edge(1) - 0.001; color: meter.band(0) }
                GradientStop { position: meter.edge(1); color: meter.band(1) }
                GradientStop { position: meter.edge(2) - 0.001; color: meter.band(1) }
                GradientStop { position: meter.edge(2); color: meter.band(2) }
                GradientStop { position: meter.edge(3) - 0.001; color: meter.band(2) }
                GradientStop { position: meter.edge(3); color: meter.band(3) }
                GradientStop { position: 1; color: meter.band(3) }
            }
            Behavior on width { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        }
        Rectangle {             // the notch
            visible: meter.mark >= 0
            x: meter.vertical ? 0 : Math.round(Math.min(1, meter.mark) * meter.run) - 1
            y: meter.vertical ? Math.round((1 - Math.min(1, meter.mark)) * meter.run) - 1 : 0
            width: meter.vertical ? meter.width : 2
            height: meter.vertical ? 2 : meter.height
            radius: 1
            color: Theme.swaWarnMi
        }
        Rectangle {             // the knob
            visible: meter.knob && meter.value >= 0
            width: Theme.s5; height: Theme.s5; radius: Theme.s3
            x: meter.vertical ? Math.round((meter.width - width) / 2) : Math.round(meter.v * meter.run - width / 2)
            y: meter.vertical ? Math.round((1 - meter.v) * meter.run - height / 2) : Math.round((meter.height - height) / 2)
            color: Theme.swaW
            border.width: Theme.s1
            border.color: Theme.soften(meter.ink, 0.35)
            Behavior on x { NumberAnimation { duration: Theme.durBase; easing.type: Easing.OutCubic } }
        }
    }

    // ══ BAR ═ one upright of a count (a day's edits, a slice of the journal). At rest it rises from wine into copper, as
    // every count and usage bar of the look does (T-0218); with a tone it takes the state's colour.
    component Bar: Item {
        id: bar
        property string tone: ""                    // "" (glass) | "ok" | "warn" | "bad"
        readonly property color ink: bar.tone === "ok" ? Theme.swaOkMi : bar.tone === "warn" ? Theme.swaWarnMi
                                   : bar.tone === "bad" ? Theme.swaDangerMi : Theme.swaW
        implicitWidth: Theme.s3
        Accessible.ignored: true
        Rectangle {
            anchors.fill: parent
            visible: bar.height > 0
            gradient: Gradient {
                GradientStop { position: 0; color: bar.tone !== "" ? Theme.soften(bar.ink, 0.92) : Theme.meterCopper }
                GradientStop { position: 1; color: bar.tone !== "" ? Theme.soften(bar.ink, 0.46) : Theme.meterWine }
            }
        }
        Rectangle { visible: bar.height > 1 && bar.tone !== ""; width: parent.width; height: 1; color: bar.ink }
    }

    // ══ TRACE ════════════════════════════════════════════════════════════════════════════════════
    // series  [{ data: [numbers, oldest first], max: 100, tone: "ok" | "warn" | "bad" | "" (white) | "low" (the quiet
    //            second line), fill: true (a breath of the line's light under it) }]
    // limits  [{ at: 0..1 of the height, tone }]   a dashed line across: a threshold the page sets
    // grid    how many faint lines divide the bed (0 = none)
    // It paints when what it shows changes, and never on a clock.
    component Trace: Canvas {
        id: trace
        property var series: []
        property var limits: []
        property int grid: 3
        readonly property string key: JSON.stringify(trace.series) + JSON.stringify(trace.limits) + trace.grid + "/" + trace.width + "x" + trace.height
                                      + Theme.swaOkMi + Theme.swaWarnMi + Theme.swaPlumLit
        property bool _done: false
        function inkOf(t) {
            return t === "ok" ? Theme.swaOkMi : t === "warn" ? Theme.swaWarnMi : t === "bad" ? Theme.swaDangerMi
                 : t === "low" ? Theme.swaPlumLit : Theme.swaW;
        }
        onKeyChanged: { trace._done = false; trace.requestPaint(); }
        onAvailableChanged: if (trace.available) trace.requestPaint()
        onPainted: trace._done = true
        // a paint asked for while the page is still being laid out can be lost: ask again until it has happened, then rest
        Timer { repeat: true; running: trace.visible && trace.available && !trace._done; interval: 400; onTriggered: trace.requestPaint() }
        antialiasing: true
        Accessible.ignored: true
        onPaint: {
            var c = trace.getContext("2d"), w = trace.width, h = trace.height, i, s, n, x, y;
            c.reset();
            if (w < 4 || h < 4)
                return;
            c.lineWidth = 1;
            for (i = 1; i <= trace.grid; i++) {
                y = Math.round(h * i / (trace.grid + 1)) + 0.5;
                c.strokeStyle = String(Theme.soften(Theme.swaPlumLit, 0.12));
                c.beginPath(); c.moveTo(0, y); c.lineTo(w, y); c.stroke();
            }
            c.strokeStyle = String(Theme.soften(Theme.swaPlumLit, 0.30));
            c.beginPath(); c.moveTo(0, h - 0.5); c.lineTo(w, h - 0.5); c.stroke();
            for (s = 0; s < trace.series.length; s++) {
                const d = trace.series[s] || {}, a = d.data || [], top = d.max > 0 ? d.max : 1, ink = trace.inkOf(d.tone || "");
                n = a.length;
                if (n < 2)
                    continue;
                const pts = [];
                for (i = 0; i < n; i++) {
                    x = w * i / (n - 1);
                    y = h - 1 - (h - 3) * Math.max(0, Math.min(1, Number(a[i]) / top));
                    pts.push([x, y]);
                }
                if (d.fill === true) {
                    const g = c.createLinearGradient(0, 0, 0, h);
                    const under = d.tone ? ink : Theme.wineGraph;          // T-0218: the wine's light under a white line
                    g.addColorStop(0, String(Theme.soften(under, 0.3)));
                    g.addColorStop(1, String(Theme.soften(under, 0)));
                    c.fillStyle = g;
                    c.beginPath(); c.moveTo(0, h);
                    for (i = 0; i < n; i++) c.lineTo(pts[i][0], pts[i][1]);
                    c.lineTo(w, h); c.closePath(); c.fill();
                }
                c.strokeStyle = String(Theme.soften(ink, d.tone === "low" ? 0.9 : 1));
                c.lineWidth = d.tone === "low" ? 1.2 : 1.6;
                c.lineJoin = "round";
                c.beginPath(); c.moveTo(pts[0][0], pts[0][1]);
                for (i = 1; i < n; i++) c.lineTo(pts[i][0], pts[i][1]);
                c.stroke();
                // the reading now: a point of light at the line's end
                c.fillStyle = String(ink);
                c.beginPath(); c.arc(pts[n - 1][0] - 2, pts[n - 1][1], 2.5, 0, 2 * Math.PI); c.fill();
            }
            for (i = 0; i < trace.limits.length; i++) {
                const l = trace.limits[i] || {};
                y = Math.round(h - 1 - (h - 3) * Math.max(0, Math.min(1, Number(l.at)))) + 0.5;
                c.strokeStyle = String(Theme.soften(trace.inkOf(l.tone || "warn"), 0.85));
                c.lineWidth = 1;
                for (x = 0; x < w; x += 8) { c.beginPath(); c.moveTo(x, y); c.lineTo(Math.min(w, x + 4), y); c.stroke(); }
            }
        }
    }

    // ══ OWN ══════════════════════════════════════════════════════════════════════════════════════
    // The colour a thing carries in its own mark (the owner, Dec 23: "certain things have its own color"). An app, a
    // device, a kind of file, a song's cover: each IS something, and its picture already has a colour. That colour is
    // READ from the picture here and never chosen, so the same thing has the same colour wherever it is shown.
    //   source   the picture (LookIcons.path(name), a cover's address)
    //   given    or the colour the thing reports itself ("#RRGGBB": an ink, a calendar); it wins over the picture
    //   tint     the colour read, lifted to a light that shows on black glass. Until it is read, and for a picture
    //            with no colour in it, this is `rest`: the white light.
    //   known    a colour was read
    // How it reads: the picture is drawn once, 24 dots square, and the dots vote by hue (strong, bright dots near the
    // middle count most). A house icon stands on a plum plate with a violet breath under it; that breath is the
    // plate's, so when the picture holds a second hue of some weight, that one is the thing's own.
    // One small paint per picture, then it rests: no clock, nothing while hidden.
    component Own: Item {
        id: own
        property string source: ""
        property string given: ""
        property color rest: Theme.swaW
        property color tint: own.rest
        property bool known: false
        readonly property int dots: 24
        // lifted to a light: the hue is the thing's, the strength is what reads on black glass
        function lift(hue, sat, val) { return Qt.hsva(hue, Math.min(0.78, Math.max(0.40, sat)), Math.max(0.90, val), 1); }
        width: own.dots
        height: own.dots
        opacity: 0                               // it is a reader, not a picture
        Accessible.ignored: true
        // a colour somebody reports ("#00FFFF"), as the light it is here; black, grey and white have no hue: the white light
        function hasHue(hex) {
            if (!/^#[0-9a-fA-F]{6}$/.test(String(hex))) return false;
            const c = Qt.color(hex);
            return c.hsvSaturation >= 0.12 && c.hsvValue >= 0.12;
        }
        function of(hex) {
            if (!own.hasHue(hex)) return own.rest;
            const c = Qt.color(hex);
            return own.lift(Math.max(0, c.hsvHue), c.hsvSaturation, c.hsvValue);
        }
        function read() {
            own.known = false;
            own.tint = Qt.binding(function () { return own.rest; });
            if (/^#[0-9a-fA-F]{6}$/.test(own.given)) {
                if (own.hasHue(own.given)) {
                    own.tint = own.of(own.given);
                    own.known = true;
                }
                return;
            }
            if (own.source === "" || !ownEye.available)
                return;
            if (ownEye.isImageLoaded(own.source)) ownEye.requestPaint();
            else if (!ownEye.isImageError(own.source)) ownEye.loadImage(own.source);
        }
        onSourceChanged: own.read()
        onGivenChanged: own.read()
        Component.onCompleted: own.read()
        Canvas {
            id: ownEye
            width: own.dots
            height: own.dots
            onAvailableChanged: own.read()
            onImageLoaded: if (own.source !== "" && ownEye.isImageLoaded(own.source)) ownEye.requestPaint()
            onPaint: {
                const src = own.source, n = own.dots, bins = 24;
                if (src === "" || !ownEye.isImageLoaded(src))
                    return;
                const c = ownEye.getContext("2d");
                c.clearRect(0, 0, n, n);
                c.drawImage(src, 0, 0, n, n);
                const d = c.getImageData(0, 0, n, n).data, mid = (n - 1) / 2;
                const w = [], sr = [], sg = [], sb = [];
                let i, x, y, total = 0;
                for (i = 0; i < bins; i++) { w.push(0); sr.push(0); sg.push(0); sb.push(0); }
                for (y = 0; y < n; y++) {
                    for (x = 0; x < n; x++) {
                        const o = 4 * (y * n + x), a = d[o + 3] / 255;
                        if (a < 0.375)
                            continue;
                        const r = d[o] / 255, g = d[o + 1] / 255, b = d[o + 2] / 255;
                        const hi = Math.max(r, g, b), span = hi - Math.min(r, g, b), sat = hi > 0 ? span / hi : 0;
                        if (sat < 0.22 || hi < 0.22)
                            continue;
                        let hue = hi === r ? ((g - b) / span) % 6 : hi === g ? (b - r) / span + 2 : (r - g) / span + 4;
                        if (hue < 0) hue += 6;
                        const k = sat * sat * hi * a * (1.6 - Math.max(Math.abs(x - mid), Math.abs(y - mid)) / mid);
                        const at = Math.floor(hue / 6 * bins) % bins;
                        w[at] += k; sr[at] += k * r; sg[at] += k * g; sb[at] += k * b; total += k;
                    }
                }
                if (total < 0.5)
                    return;                         // a picture with no colour: the white light stays
                const near = function (j) { return w[(j + bins - 1) % bins] + w[j] + w[(j + 1) % bins]; };
                const plate = function (j) { const deg = (j + 0.5) * 360 / bins; return deg >= 248 && deg <= 292; };
                let best = 0, other = -1;
                for (i = 1; i < bins; i++) if (near(i) > near(best)) best = i;
                if (plate(best)) {
                    for (i = 0; i < bins; i++)
                        if (!plate(i) && !plate((i + 1) % bins) && !plate((i + bins - 1) % bins) && (other < 0 || near(i) > near(other))) other = i;
                    if (other >= 0 && near(other) >= 0.035 * near(best)) best = other;
                }
                let r = 0, g = 0, b = 0;
                for (i = -1; i <= 1; i++) { const j = (best + bins + i) % bins; r += sr[j]; g += sg[j]; b += sb[j]; }
                const k = near(best);
                r /= k; g /= k; b /= k;
                const hi = Math.max(r, g, b), span = hi - Math.min(r, g, b);
                if (span <= 0)
                    return;
                let hue = hi === r ? ((g - b) / span) % 6 : hi === g ? (b - r) / span + 2 : (r - g) / span + 4;
                if (hue < 0) hue += 6;
                own.tint = own.lift(hue / 6, span / hi, hi);
                own.known = true;
            }
        }
    }

    // ══ LIGHT ════════════════════════════════════════════════════════════════════════════════════
    // A thing's soft light in the glass: all light at its middle, gone at its edge. `tone` is the thing's own colour
    // (Own.tint). Still, one shape, no shader; under Reduce transparency it is not drawn.
    // T-0218 (the owner, 2026-12-24: the glass exactly as it is, no light laid on it, nothing that shines): not drawn on the
    // black glass. A thing's colour stays in its own picture and in the points and wires that belong to it.
    component Light: MxGlow {
        property real level: 0.30
        peak: Theme.mxGlowA > 0 && !Theme.mxBleed ? level : 0
        Accessible.ignored: true
    }

    // ══ MARK ═════════════════════════════════════════════════════════════════════════════════════
    // A thing in its own colour: its mark from the icon set, as it is drawn there, and its soft light in the glass
    // behind it. `tint` is that colour, for a wire, a node or a line that belongs to the same thing.
    component Mark: Item {
        id: mark
        property string icon: ""                // an icon's name: an app's, a device's, a kind of file's
        property string name: ""                // what a screen reader calls it; its initial stands in for a missing icon
        property int size: 44
        property real reach: 2.6                // how far the light goes, in marks
        property real glow: 0.30
        readonly property color tint: markOwn.tint
        readonly property bool known: markOwn.known
        implicitWidth: mark.size
        implicitHeight: mark.size
        Accessible.role: Accessible.Graphic
        Accessible.name: mark.name
        Own { id: markOwn; source: LookIcons.path(mark.icon) }
        Light {
            visible: markOwn.known
            anchors.centerIn: parent
            width: Math.round(mark.size * mark.reach)
            height: width
            tone: markOwn.tint
            level: mark.glow
        }
        SetAppIcon { anchors.centerIn: parent; size: mark.size; icon: mark.icon; name: mark.name }
    }
}
