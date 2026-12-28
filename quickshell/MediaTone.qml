pragma ComponentBehavior: Bound
// MediaTone — Sound & EQ (app/media 2026-11-30).
//
// THE EQ CHAIN IS UNCHANGED IN BEHAVIOUR: media-io.py writes equalizer ->
// bass_enhancer -> limiter with auto-headroom, the limiter is never removed,
// and "Deep Bass" stays the approved default (memory deep-bass-sound). This
// page draws it better: the response curve the bands make, each band a handle
// you drag up or down on that curve.
//
// Easy Effects SYSTEM presets are shown and can be switched (load by name).
// the owner's approved nyxus-deep-bass preset is marked locked: Media loads it,
// never writes it. Output device, ReplayGain, gapless and speed are the
// player's own (mpv) settings and are remembered for the next session.
import Quickshell
import QtQuick
import QtQuick.Layouts
import "MediaLib.js" as ML

Item {
    id: tonePage
    property var app
    readonly property var a: tonePage.app
    readonly property var freqs: [31, 50, 80, 125, 250, 500, 2000, 4000, 8000, 16000]
    readonly property var system: tonePage.a.eePresets.filter(function (p) { return !p.ours; })      // this page's own is the curve itself
    readonly property var mainPresets: ["Deep Bass", "Bass Max", "Club / Trap", "Balanced", "Vocal Clarity", "Podcast / Speech", "Late Night", "Flat"]

    component Card: Item {
        id: card
        property string title: ""
        property string note: ""
        default property alias body: cardCol.data
        readonly property int head: cardFrame.on ? cardFrame.inset + Theme.s4 : Theme.s5
        implicitHeight: cardCol.implicitHeight + card.head + Theme.s5
        BoardFrame { id: cardFrame; anchors.fill: parent; pool: false; title: card.title; note: card.note }          // T-0218
        SwaSlab { visible: !cardFrame.on; anchors.fill: parent; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.swaElevated }
        ColumnLayout {
            id: cardCol
            x: Theme.s5; y: card.head
            width: card.width - 2 * Theme.s5
            height: card.height - card.head - Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: card.title.length > 0 && !cardFrame.on
                AppCap { label: card.title }
                Item { Layout.fillWidth: true }
                Text { visible: card.note.length > 0; textFormat: Text.PlainText; text: card.note; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            }
        }
    }

    component Preset: AppGhost {
        required property string modelData
        compact: true
        mark: modelData
        on: !!tonePage.a && tonePage.a.eqPreset === modelData
        onTapped: tonePage.a.applyPreset(modelData)
    }

    // half a screen: the curve keeps the whole width, and the two cards stand side by side under it
    readonly property bool slim: tonePage.width < 860 && tonePage.height >= 680
    GridLayout {
        anchors.fill: parent
        columns: tonePage.slim ? 1 : 2
        columnSpacing: Theme.s6; rowSpacing: Theme.s5

        // ══ EQ ══
        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: qsTr("Equalizer")
            note: tonePage.a.eqSays
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetSwitch {
                    checked: tonePage.a.eqEnabled
                    onToggled: function (v) { tonePage.a.eqEnabled = v; tonePage.a.writeEq(false); }
                }
                Text { textFormat: Text.PlainText; text: tonePage.a.eqEnabled ? qsTr("On") : qsTr("Off — music plays untouched"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                Item { Layout.fillWidth: true }
                Text { text: qsTr("Preset"); color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                Text { textFormat: Text.PlainText; text: tonePage.a.eqPreset; color: Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                AppGhost { compact: true; icon: "restart"; mark: qsTr("Flat"); onTapped: tonePage.a.applyPreset("Flat") }
            }

            // the curve
            Item {
                id: curve
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 190
                opacity: tonePage.a.eqEnabled ? 1 : 0.45
                readonly property real padL: 34
                readonly property real padB: 22
                readonly property real pw: width - padL - 8
                readonly property real ph: height - padB - 8
                function xOf(f) { return padL + pw * Math.log(f / 20) / Math.log(20000 / 20); }
                function yOf(db) { return 8 + ph * (1 - (db + span) / (2 * span)); }
                function dbAt(f) {
                    var g = 0, b = tonePage.a.eqBands;
                    for (var i = 0; i < 10; i++) {
                        var oct = Math.log(f / tonePage.freqs[i]) / Math.LN2;
                        g += Number(b[i] || 0) * Math.exp(-(oct * oct) / (2 * 0.42));
                    }
                    var bass = tonePage.a.eqBass / 100 * 8, w = [0.25, 1, 1, 0.5];
                    for (var k = 0; k < 4; k++) {
                        var o2 = Math.log(f / tonePage.freqs[k]) / Math.LN2;
                        g += bass * w[k] * Math.exp(-(o2 * o2) / (2 * 0.42));
                    }
                    return Math.max(-24, Math.min(24, g));
                }
                // the scale holds the whole curve: bands side by side add up to more than one of them alone. It rests while a band is held
                readonly property real reach: {
                    var top = 0;
                    for (var i = 0; i <= 60; i++) top = Math.max(top, Math.abs(curve.dbAt(20 * Math.pow(1000, i / 60))));
                    return top <= 12 ? 12 : top <= 18 ? 18 : 24;
                }
                property bool held: false
                property real span: 12
                Binding on span { when: !curve.held; value: curve.reach; restoreMode: Binding.RestoreNone }
                onSpanChanged: cv.requestPaint()
                readonly property var marks: curve.span > 18 ? [24, 12, 0, -12, -24] : curve.span > 12 ? [18, 12, 6, 0, -6, -12, -18] : [12, 6, 0, -6, -12]
                Canvas {
                    id: cv
                    anchors.fill: parent
                    renderStrategy: Canvas.Cooperative
                    property var bands: tonePage.a.eqBands
                    property real bass: tonePage.a.eqBass
                    onBandsChanged: requestPaint()
                    onBassChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onHeightChanged: requestPaint()
                    property bool lookRose: Theme.rose; onLookRoseChanged: requestPaint()     // the Settings switch flips it live
                    onPaint: {
                        var c = getContext("2d");
                        c.reset();
                        var x0 = curve.padL, x1 = curve.padL + curve.pw;
                        // grid
                        c.lineWidth = 1;
                        var dbs = curve.marks;
                        for (var i = 0; i < dbs.length; i++) {
                            var y = Math.round(curve.yOf(dbs[i])) + 0.5;
                            c.strokeStyle = Theme.mxBleed ? Theme.soften(Theme.swaT2, dbs[i] === 0 ? 0.22 : 0.08) : dbs[i] === 0 ? Qt.rgba(Theme.swaSeamInk.r, Theme.swaSeamInk.g, Theme.swaSeamInk.b, 0.9)
                                                         : Qt.rgba(Theme.swaSeamInk.r, Theme.swaSeamInk.g, Theme.swaSeamInk.b, 0.35);
                            c.beginPath(); c.moveTo(x0, y); c.lineTo(x1, y); c.stroke();
                        }
                        // curve
                        var pts = [];
                        for (var px = 0; px <= curve.pw; px += 3) {
                            var f = 20 * Math.pow(1000, px / curve.pw);
                            pts.push([x0 + px, curve.yOf(curve.dbAt(f))]);
                        }
                        var zero = curve.yOf(0);
                        var grad = c.createLinearGradient(0, curve.yOf(curve.span), 0, curve.yOf(-curve.span));
                        grad.addColorStop(0, Qt.rgba(Theme.swaTealInk.r, Theme.swaTealInk.g, Theme.swaTealInk.b, 0.34));
                        grad.addColorStop(0.5, Qt.rgba(Theme.swaIcePrime.r, Theme.swaIcePrime.g, Theme.swaIcePrime.b, 0.06));
                        grad.addColorStop(1, Qt.rgba(Theme.swaPlumFill.r, Theme.swaPlumFill.g, Theme.swaPlumFill.b, 0.30));
                        c.beginPath();
                        c.moveTo(pts[0][0], zero);
                        for (var k = 0; k < pts.length; k++) c.lineTo(pts[k][0], pts[k][1]);
                        c.lineTo(pts[pts.length - 1][0], zero);
                        c.closePath();
                        c.fillStyle = grad;
                        c.fill();
                        c.beginPath();
                        for (var m = 0; m < pts.length; m++) { if (m === 0) c.moveTo(pts[m][0], pts[m][1]); else c.lineTo(pts[m][0], pts[m][1]); }
                        c.lineWidth = 2.2;
                        c.strokeStyle = Theme.swaTealInk;
                        c.stroke();
                    }
                }
                Repeater {
                    model: curve.marks
                    Text {
                        required property int modelData
                        x: 0; y: curve.yOf(modelData) - height / 2
                        width: curve.padL - 6; horizontalAlignment: Text.AlignRight
                        textFormat: Text.PlainText
                        text: (modelData > 0 ? "+" : "") + modelData
                        color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                    }
                }
                Repeater {
                    model: 10
                    Item {
                        id: h
                        required property int index
                        readonly property real db: Number(tonePage.a.eqBands[h.index] || 0)
                        x: curve.xOf(tonePage.freqs[h.index]) - 14
                        y: 0
                        width: 28; height: curve.height
                        Rectangle {
                            x: 13.5; y: 8; width: 1; height: curve.ph
                            color: Theme.swaSeam(hHov.hovered || hMouse.pressed ? 0.8 : 0.25)
                        }
                        Rectangle {
                            id: knob
                            x: 14 - width / 2
                            y: curve.yOf(h.db) - height / 2
                            width: hMouse.pressed || hHov.hovered ? 18 : 14; height: width; radius: width / 2
                            color: hMouse.pressed ? Theme.swaWeaveGlow : Theme.swaTextValue
                            border.width: 2
                            border.color: Theme.mxBleed ? "transparent" : h.db > 0.25 ? Theme.swaTealInk : (h.db < -0.25 ? Theme.swaPlumFill : Theme.swaSeamInk)
                            Behavior on width { NumberAnimation { duration: Theme.durHover } }
                        }
                        Text {
                            visible: hHov.hovered || hMouse.pressed
                            anchors.horizontalCenter: knob.horizontalCenter
                            y: knob.y - 20
                            textFormat: Text.PlainText
                            text: (h.db > 0 ? "+" : "") + h.db.toFixed(1) + " dB"
                            color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            textFormat: Text.PlainText
                            visible: h.index !== 2 || curve.width >= 420           // 80 and 125 would touch
                            text: tonePage.a.eqLabels[h.index] || ""
                            color: hHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        HoverHandler { id: hHov; cursorShape: Qt.SizeVerCursor }
                        MouseArea {
                            id: hMouse
                            anchors.fill: parent
                            preventStealing: true
                            enabled: tonePage.a.eqEnabled
                            function dbFromY(py) { return Math.max(-12, Math.min(12, curve.span - 2 * curve.span * (py - 8) / Math.max(1, curve.ph))); }
                            onPressedChanged: curve.held = pressed
                            onPressed: function (m) { tonePage.a.setBand(h.index, dbFromY(m.y)); }
                            onPositionChanged: function (m) { if (pressed) tonePage.a.setBand(h.index, dbFromY(m.y)); }
                            onDoubleClicked: tonePage.a.setBand(h.index, 0)
                            onWheel: function (w) { tonePage.a.setBand(h.index, h.db + (w.angleDelta.y > 0 ? 0.5 : -0.5)); }
                        }
                    }
                }
            }

            // bass
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                Text { text: qsTr("Bass"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                SetSlider {
                    Layout.fillWidth: true; Layout.minimumWidth: Theme.mxBleed ? 120 : -1
                    from: 0; to: 100; snap: 1
                    value: tonePage.a.eqBass
                    format: function (v) { return Math.round(v) + "%"; }
                    onMoved: function (v) { tonePage.a.setBass(v); }
                }
                Text {
                    textFormat: Text.PlainText
                    text: qsTr("Protected · headroom −%1 dB · limiter at −1 dBFS").arg(tonePage.a.eqHeadroom.toFixed(1))
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                    Layout.fillWidth: Theme.mxBleed; Layout.maximumWidth: Theme.mxBleed ? implicitWidth + 1 : Number.POSITIVE_INFINITY      // at 200 % it takes a second line instead of the slider's room
                    wrapMode: Theme.mxBleed ? Text.WordWrap : Text.NoWrap
                }
            }
        }

        // ══ right column ══
        GridLayout {
            Layout.preferredWidth: tonePage.slim ? tonePage.width : Math.round(360 * tonePage.a.ui)
            Layout.maximumWidth: tonePage.slim ? tonePage.width : Math.round(360 * tonePage.a.ui)
            Layout.fillHeight: !tonePage.slim
            columns: tonePage.slim ? 2 : 1
            columnSpacing: Theme.s5; rowSpacing: Theme.s5

            Card {
                Layout.fillWidth: true
                Layout.fillHeight: tonePage.slim
                Layout.preferredWidth: 1
                title: qsTr("Playback")
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Theme.s7
                    rowSpacing: Theme.s4
                    Text { text: qsTr("Output"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppGhost {
                        id: outPick
                        Layout.fillWidth: true
                        compact: true
                        icon: "headphones"
                        mark: {
                            if (tonePage.a.device === "auto" || !tonePage.a.device) return qsTr("System output (keeps EQ)");
                            for (var i = 0; i < tonePage.a.devices.length; i++) if (tonePage.a.devices[i].name === tonePage.a.device) return tonePage.a.devices[i].description || tonePage.a.device;
                            return tonePage.a.device;
                        }
                        onTapped: { var g = outPick.mapToItem(null, 0, outPick.height); tonePage.a.deviceMenu(g.x, g.y); }
                    }
                    Text { text: qsTr("Volume levelling"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppSeg {
                        small: true
                        options: [{ value: "no", label: qsTr("Off") }, { value: "track", label: qsTr("Track") }, { value: "album", label: qsTr("Album") }]
                        value: tonePage.a.viaIpc ? (tonePage.a.ipc.replaygain || "no") : (tonePage.a.prefs.replaygain || "no")
                        onSelected: function (v) { tonePage.a.ctl(["replaygain", v]); tonePage.a.prefs = Object.assign({}, tonePage.a.prefs, { replaygain: v }); }
                    }
                    Text { text: qsTr("Gapless"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    RowLayout {
                        SetSwitch {
                            checked: tonePage.a.viaIpc ? (tonePage.a.ipc.gapless !== "no") : (tonePage.a.prefs.gapless !== false)
                            onToggled: function (v) { tonePage.a.ctl(["gapless", v ? "on" : "off"]); tonePage.a.prefs = Object.assign({}, tonePage.a.prefs, { gapless: v }); }
                        }
                        Text { text: qsTr("no pause between songs"); color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                    }
                    Text { Layout.columnSpan: 2; text: qsTr("Speed"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppSeg {
                        Layout.columnSpan: 2
                        small: true
                        readonly property real cur: tonePage.a.viaIpc ? Number(tonePage.a.ipc.speed || 1) : Number(tonePage.a.prefs.speed || 1)
                        options: [{ value: 0.75, label: "0.75×" }, { value: 1, label: "1×" }, { value: 1.25, label: "1.25×" }, { value: 1.5, label: "1.5×" }, { value: 2, label: "2×" }]
                        value: cur
                        onSelected: function (v) { tonePage.a.setSpeed(v); tonePage.a.prefs = Object.assign({}, tonePage.a.prefs, { speed: v }); }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Volume levelling uses the ReplayGain tags in your files. A device other than the system output skips Easy Effects, so the EQ above does not reach it.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
            }

            Card {
                id: presetCard
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                title: qsTr("Presets")
                note: tonePage.a.eqPreset === "Custom" ? qsTr("Own setting") : tonePage.a.eqPreset
                readonly property var all: tonePage.mainPresets.concat(tonePage.a.eqPresets.filter(function (n) { return tonePage.mainPresets.indexOf(n) < 0; }))
                // two in a row where the card is tall enough for that, else as many as go into the width; the rows share the card evenly
                readonly property bool pairs: !tonePage.slim && presetCard.height - presetCard.head - Theme.s5 - (tonePage.system.length ? 150 : 0) >= Math.ceil(presetCard.all.length / 2) * 32
                readonly property var rows: {
                    var out = [], row = [], w = 0, room = presetCard.width - 2 * Theme.s5;
                    for (var i = 0; i < presetCard.all.length; i++) {
                        var n = presetCard.all[i], need = letters.advanceWidth(n) + 26 + Theme.s3;
                        if (row.length && (presetCard.pairs ? row.length === 2 : w + need > room)) { out.push(row); row = []; w = 0; }
                        row.push(n); w += need;
                    }
                    if (row.length) out.push(row);
                    return out;
                }
                FontMetrics { id: letters; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold }
                // more than fits (a low window, many presets of Easy Effects): it scrolls, nothing is squeezed
                Item {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    Flickable {
                        id: roll
                        readonly property bool more: inner.height > height + 1
                        anchors.fill: parent
                        clip: roll.more; interactive: roll.more
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: width; contentHeight: inner.height
                        ColumnLayout {
                            id: inner
                            width: roll.width; height: Math.max(roll.height, implicitHeight)
                            spacing: Theme.s3
                            Repeater {
                                model: presetCard.rows
                                RowLayout {
                                    id: line
                                    required property var modelData
                                    Layout.fillWidth: true; Layout.fillHeight: true
                                    Layout.maximumHeight: 46
                                    spacing: Theme.s3
                                    Repeater {
                                        model: line.modelData
                                        delegate: Preset { Layout.fillWidth: true; Layout.fillHeight: true; Layout.preferredWidth: presetCard.pairs ? 1 : implicitWidth }
                                    }
                                }
                            }
                            AppCap { visible: tonePage.system.length > 0; ruled: true; Layout.fillWidth: true; label: qsTr("Easy Effects") }
                            Text {
                                visible: tonePage.system.length > 0
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: tonePage.a.eeRunning ? qsTr("Presets for all sound. Loading one takes the place of this page's equalizer until you change it here.") : qsTr("Presets for all sound. Easy Effects is not running.")
                                color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                            }
                            ListView {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                visible: tonePage.system.length > 0
                                Layout.minimumHeight: contentHeight
                                interactive: false
                                clip: true
                                spacing: 2
                                model: tonePage.system
                                delegate: Item {
                                    id: pr
                                    required property var modelData
                                    width: ListView.view.width
                                    height: 40
                                    readonly property bool active: tonePage.a.eeActive === pr.modelData.name
                                    HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: prHov.hovered }
                                    SetGlyph { mx: Theme.mx; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: pr.modelData.locked ? "lock" : (pr.modelData.ours ? "sound" : "doc"); size: 14; color: pr.modelData.locked ? Theme.swaWeaveGlow : Theme.swaTextSoft }
                                    Column {
                                        x: Theme.s2 + 22
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - x - loadBtn.width - Theme.s3
                                        Text { width: parent.width; textFormat: Text.PlainText; text: pr.modelData.name; color: pr.active ? Theme.swaTealInk : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                                        Text {
                                            visible: text.length > 0
                                            textFormat: Text.PlainText
                                            text: pr.modelData.locked ? qsTr("Your approved Deep Bass · locked, Media never edits it")
                                                : (pr.modelData.ours ? qsTr("This page's EQ") : (pr.active ? qsTr("Loaded") : ""))
                                            color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                                        }
                                    }
                                    AppGhost {
                                        id: loadBtn
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        compact: true
                                        visible: tonePage.a.eeRunning
                                        mark: pr.active ? qsTr("Loaded") : qsTr("Load")
                                        on: pr.active
                                        onTapped: pr.modelData.ours ? tonePage.a.writeEq(false) : tonePage.a.loadSystemPreset(pr.modelData.name)
                                    }
                                    HoverHandler { id: prHov }
                                }
                            }
                        }
                    }
                    MediaBar { anchors.rightMargin: -Theme.s5; visible: roll.more; view: roll }
                }
            }
        }
    }
}
