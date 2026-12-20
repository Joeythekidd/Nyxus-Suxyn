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
    id: tone
    property var app
    readonly property var a: tone.app
    readonly property var freqs: [31, 50, 80, 125, 250, 500, 2000, 4000, 8000, 16000]
    readonly property var mainPresets: ["Deep Bass", "Bass Max", "Club / Trap", "Balanced", "Vocal Clarity", "Podcast / Speech", "Late Night", "Flat"]

    component Card: Item {
        id: card
        property string title: ""
        property string note: ""
        default property alias body: cardCol.data
        implicitHeight: cardCol.implicitHeight + 2 * Theme.s5
        SwaSlab { anchors.fill: parent; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.swaElevated }
        ColumnLayout {
            id: cardCol
            x: Theme.s5; y: Theme.s5
            width: card.width - 2 * Theme.s5
            height: card.height - 2 * Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: card.title.length > 0
                AppCap { label: card.title }
                Item { Layout.fillWidth: true }
                Text { visible: card.note.length > 0; textFormat: Text.PlainText; text: card.note; color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Theme.s6

        // ══ EQ ══
        Card {
            Layout.fillWidth: true
            Layout.fillHeight: true
            title: qsTr("Equaliser")
            note: tone.a.eqBusy ? qsTr("Applying…") : (tone.a.eeActive.length ? qsTr("Easy Effects preset “%1” is loaded instead").arg(tone.a.eeActive)
                                                                              : (tone.a.eqApplied ? qsTr("Live on the system output") : qsTr("Saved — applies when Easy Effects runs")))
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s4
                SetSwitch {
                    checked: tone.a.eqEnabled
                    onToggled: function (v) { tone.a.eqEnabled = v; tone.a.writeEq(false); }
                }
                Text { text: tone.a.eqEnabled ? qsTr("On") : qsTr("Off — music plays untouched"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                Item { Layout.fillWidth: true }
                Text { text: qsTr("Preset"); color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                Text { text: tone.a.eqPreset; color: Theme.swaTealInk; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                AppGhost { compact: true; icon: "restart"; mark: qsTr("Flat"); onTapped: tone.a.applyPreset("Flat") }
            }

            // the curve
            Item {
                id: curve
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 190
                opacity: tone.a.eqEnabled ? 1 : 0.45
                readonly property real padL: 34
                readonly property real padB: 22
                readonly property real pw: width - padL - 8
                readonly property real ph: height - padB - 8
                function xOf(f) { return padL + pw * Math.log(f / 20) / Math.log(20000 / 20); }
                function yOf(db) { return 8 + ph * (1 - (db + 12) / 24); }
                function dbAt(f) {
                    var g = 0, b = tone.a.eqBands;
                    for (var i = 0; i < 10; i++) {
                        var oct = Math.log(f / tone.freqs[i]) / Math.LN2;
                        g += Number(b[i] || 0) * Math.exp(-(oct * oct) / (2 * 0.42));
                    }
                    var bass = tone.a.eqBass / 100 * 8, w = [0.25, 1, 1, 0.5];
                    for (var k = 0; k < 4; k++) {
                        var o2 = Math.log(f / tone.freqs[k]) / Math.LN2;
                        g += bass * w[k] * Math.exp(-(o2 * o2) / (2 * 0.42));
                    }
                    return Math.max(-14, Math.min(14, g));
                }
                Canvas {
                    id: cv
                    anchors.fill: parent
                    renderStrategy: Canvas.Cooperative
                    property var bands: tone.a.eqBands
                    property real bass: tone.a.eqBass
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
                        var dbs = [12, 6, 0, -6, -12];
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
                        var grad = c.createLinearGradient(0, curve.yOf(12), 0, curve.yOf(-12));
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
                    model: [12, 6, 0, -6, -12]
                    Text {
                        required property int modelData
                        x: 0; y: curve.yOf(modelData) - height / 2
                        width: curve.padL - 6; horizontalAlignment: Text.AlignRight
                        text: (modelData > 0 ? "+" : "") + modelData
                        color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                    }
                }
                Repeater {
                    model: 10
                    Item {
                        id: h
                        required property int index
                        readonly property real db: Number(tone.a.eqBands[h.index] || 0)
                        x: curve.xOf(tone.freqs[h.index]) - 14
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
                            text: (h.db > 0 ? "+" : "") + h.db.toFixed(1) + " dB"
                            color: Theme.swaTextValue; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            text: tone.a.eqLabels[h.index] || ""
                            color: hHov.hovered ? Theme.swaTextValue : Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp
                        }
                        HoverHandler { id: hHov; cursorShape: Qt.SizeVerCursor }
                        MouseArea {
                            id: hMouse
                            anchors.fill: parent
                            preventStealing: true
                            enabled: tone.a.eqEnabled
                            function dbFromY(py) { return Math.max(-12, Math.min(12, 12 - 24 * (py - 8) / Math.max(1, curve.ph))); }
                            onPressed: function (m) { tone.a.setBand(h.index, dbFromY(m.y)); }
                            onPositionChanged: function (m) { if (pressed) tone.a.setBand(h.index, dbFromY(m.y)); }
                            onDoubleClicked: tone.a.setBand(h.index, 0)
                            onWheel: function (w) { tone.a.setBand(h.index, h.db + (w.angleDelta.y > 0 ? 0.5 : -0.5)); }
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
                    value: tone.a.eqBass
                    format: function (v) { return Math.round(v) + "%"; }
                    onMoved: function (v) { tone.a.setBass(v); }
                }
                Text {
                    text: qsTr("Protected · headroom −%1 dB · limiter at −1 dBFS").arg(tone.a.eqHeadroom.toFixed(1))
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp
                    Layout.fillWidth: Theme.mxBleed; Layout.maximumWidth: Theme.mxBleed ? implicitWidth + 1 : Number.POSITIVE_INFINITY      // at 200 % it takes a second line instead of the slider's room
                    wrapMode: Theme.mxBleed ? Text.WordWrap : Text.NoWrap
                }
            }
            AppCap { label: qsTr("Presets") }
            Flow {
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: tone.mainPresets
                    delegate: AppGhost {
                        required property string modelData
                        compact: true
                        mark: modelData
                        on: tone.a.eqPreset === modelData
                        onTapped: tone.a.applyPreset(modelData)
                    }
                }
                AppGhost {
                    id: morePre
                    compact: true
                    mark: qsTr("More…")
                    on: tone.mainPresets.indexOf(tone.a.eqPreset) < 0 && tone.a.eqPreset !== "Custom"
                    onTapped: {
                        var rows = [];
                        for (var i = 0; i < tone.a.eqPresets.length; i++) {
                            var n = tone.a.eqPresets[i];
                            if (tone.mainPresets.indexOf(n) >= 0) continue;
                            (function (nm) { rows.push({ label: nm, check: tone.a.eqPreset === nm, action: function () { tone.a.applyPreset(nm); } }); })(n);
                        }
                        var g = morePre.mapToItem(null, 0, morePre.height);
                        tone.a.menuAt(g.x, g.y, qsTr("More presets"), rows);
                    }
                }
            }
        }

        // ══ right column ══
        ColumnLayout {
            Layout.preferredWidth: Math.round(360 * tone.a.ui)
            Layout.maximumWidth: Math.round(360 * tone.a.ui)
            Layout.fillHeight: true
            spacing: Theme.s5

            Card {
                Layout.fillWidth: true
                title: qsTr("Playback")
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Text { text: qsTr("Output"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppGhost {
                        id: outPick
                        Layout.fillWidth: true
                        compact: true
                        icon: "headphones"
                        mark: {
                            if (tone.a.device === "auto" || !tone.a.device) return qsTr("System output (keeps EQ)");
                            for (var i = 0; i < tone.a.devices.length; i++) if (tone.a.devices[i].name === tone.a.device) return tone.a.devices[i].description || tone.a.device;
                            return tone.a.device;
                        }
                        onTapped: { var g = outPick.mapToItem(null, 0, outPick.height); tone.a.deviceMenu(g.x, g.y); }
                    }
                    Text { text: qsTr("Volume levelling"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppSeg {
                        small: true
                        options: [{ value: "no", label: qsTr("Off") }, { value: "track", label: qsTr("Track") }, { value: "album", label: qsTr("Album") }]
                        value: tone.a.viaIpc ? (tone.a.ipc.replaygain || "no") : (tone.a.prefs.replaygain || "no")
                        onSelected: function (v) { tone.a.ctl(["replaygain", v]); tone.a.prefs = Object.assign({}, tone.a.prefs, { replaygain: v }); }
                    }
                    Text { text: qsTr("Gapless"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    RowLayout {
                        SetSwitch {
                            checked: tone.a.viaIpc ? (tone.a.ipc.gapless !== "no") : (tone.a.prefs.gapless !== false)
                            onToggled: function (v) { tone.a.ctl(["gapless", v ? "on" : "off"]); tone.a.prefs = Object.assign({}, tone.a.prefs, { gapless: v }); }
                        }
                        Text { text: qsTr("no pause between songs"); color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                    }
                    Text { Layout.columnSpan: 2; text: qsTr("Speed"); color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    AppSeg {
                        Layout.columnSpan: 2
                        small: true
                        readonly property real cur: tone.a.viaIpc ? Number(tone.a.ipc.speed || 1) : Number(tone.a.prefs.speed || 1)
                        options: [{ value: 0.75, label: "0.75×" }, { value: 1, label: "1×" }, { value: 1.25, label: "1.25×" }, { value: 1.5, label: "1.5×" }, { value: 2, label: "2×" }]
                        value: cur
                        onSelected: function (v) { tone.a.setSpeed(v); tone.a.prefs = Object.assign({}, tone.a.prefs, { speed: v }); }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Volume levelling uses the ReplayGain tags in your files. A device other than the system output skips Easy Effects, so the EQ above does not reach it.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
            }

            Card {
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: qsTr("Easy Effects presets")
                note: tone.a.eeRunning ? qsTr("running") : qsTr("not running")
                Text {
                    Layout.fillWidth: true
                    text: qsTr("The system-wide sound presets. Loading one replaces this page's EQ until you change a band or pick a preset above.")
                    color: Theme.swaTextLabel; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 90
                    clip: true
                    spacing: 2
                    model: tone.a.eePresets
                    delegate: Item {
                        id: pr
                        required property var modelData
                        width: ListView.view.width
                        height: 40
                        readonly property bool active: tone.a.eeActive === pr.modelData.name
                        HoverWash { rose: Theme.rose; anchors.fill: parent; radius: Theme.r1; hovered: prHov.hovered }
                        SetGlyph { mx: Theme.mx; x: Theme.s2; anchors.verticalCenter: parent.verticalCenter; name: pr.modelData.locked ? "lock" : (pr.modelData.ours ? "sound" : "doc"); size: 14; color: pr.modelData.locked ? Theme.swaWeaveGlow : Theme.swaTextSoft }
                        Column {
                            x: Theme.s2 + 22
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - loadBtn.width - Theme.s3
                            Text { width: parent.width; textFormat: Text.PlainText; text: pr.modelData.name; color: pr.active ? Theme.swaTealInk : Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                            Text {
                                visible: text.length > 0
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
                            visible: tone.a.eeRunning
                            mark: pr.active ? qsTr("Loaded") : qsTr("Load")
                            on: pr.active
                            onTapped: pr.modelData.ours ? tone.a.writeEq(false) : tone.a.loadSystemPreset(pr.modelData.name)
                        }
                        HoverHandler { id: prHov }
                    }
                }
                Text {
                    visible: tone.a.eePresets.length === 0
                    Layout.fillWidth: true
                    text: qsTr("No Easy Effects presets found in ~/.local/share/easyeffects/output.")
                    color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; wrapMode: Text.WordWrap; renderType: Theme.textCrisp
                }
            }
        }
    }
}
