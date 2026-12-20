// The equalizer page.
//
// Every control here is bound to EqController, which drives the Easy Effects
// service that is already processing this machine's output. There is no
// decorative slider on this page: moving a band changes the audio coming out
// of the speakers, for every application, immediately.
//
// If the service is not running the page says so plainly instead of showing
// controls that would silently do nothing.

import QtQuick
import Nyxus.Media
import Nyxus.UI

Item {
    id: root

    property EqController eq
    // Asks the window for its pop-up menu: (title, [{id,label,checked}], x, y, callback).
    signal askName(var fn)
    signal askDelete(string name, var fn)
    signal notice(string title, string detail)
    signal choices(string title, var acts, real x, real y, var pick)
    readonly property real span: 12.0      // the service clamps at +/-12 dB
    readonly property bool live: eq && eq.available && eq.enabled

    // ── header ───────────────────────────────────────────────────────────
    Column {
        id: head
        x: 30
        y: 22
        width: parent.width - 60
        spacing: 6

        Row {
            spacing: 14
            width: parent.width

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: "Equalizer"
                color: Theme.white
                font.family: Theme.fUiTitle
                font.pixelSize: 26
                font.weight: Font.DemiBold
            }

            // Power switch.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 62
                height: 28
                radius: 14
                opacity: root.eq && root.eq.available ? 1 : 0.4
                color: root.eq && root.eq.enabled ? Theme.soften(Theme.accent, 0.30)
                                                  : Qt.rgba(1, 1, 1, 0.07)
                border.width: 1
                border.color: root.eq && root.eq.enabled ? Theme.soften(Theme.accent, 0.75)
                                                         : Qt.rgba(1, 1, 1, 0.12)
                Behavior on color { ColorAnimation { duration: 140 } }

                Rectangle {
                    y: 3
                    x: root.eq && root.eq.enabled ? parent.width - width - 3 : 3
                    width: 22
                    height: 22
                    radius: 11
                    color: root.eq && root.eq.enabled ? Theme.accent : Theme.look("#6b6260")
                    Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                    Behavior on color { ColorAnimation { duration: 140 } }
                }

                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    enabled: root.eq && root.eq.available
                    onTapped: root.eq.setEnabled(!root.eq.enabled)
                }
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: !root.eq ? ""
                      : !root.eq.available ? "Easy Effects is not running"
                      : (root.eq.enabled ? "On \u00b7 " + root.eq.preset : "Bypassed")
                color: root.eq && root.eq.available
                       ? Theme.soften(Theme.accent, 0.9) : Theme.look("#e0776a")
                font.family: Theme.fUiTitle
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }

            Item { width: 1; height: 1 }

            // Flatten: one click back to neutral without hunting for the preset.
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: resetText.width + 24
                height: 28
                radius: 14
                visible: root.eq && root.eq.available && root.eq.preset !== "Flat"
                color: resetHov.hovered ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(1, 1, 1, 0.06)
                Behavior on color { ColorAnimation { duration: 110 } }
                Text {
                    id: resetText
                    anchors.centerIn: parent
                    text: "Reset"
                    color: Theme.look("#d9cac5")
                    font.family: Theme.fUiTitle
                    font.pixelSize: 12
                }
                HoverHandler { id: resetHov; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.eq.applyPreset("Flat") }
            }
        }

        Text {
            width: parent.width
            text: root.eq && root.eq.available
                  ? "Ten bands on the system output. Changes apply live to everything you play."
                  : "Start Easy Effects to use the equalizer. Nothing here is faked, so the controls stay disabled until the service is up."
            color: Qt.rgba(1, 1, 1, 0.38)
            font.family: Theme.fUiTitle
            font.pixelSize: 12
            wrapMode: Text.WordWrap
        }
    }

    // ── presets (measured first so the deck can take the rest) ───────────
    Column {
        id: presetBlock
        x: 30
        width: parent.width - 60
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 26
        spacing: 10

        Text {
            text: "PRESETS"
            color: Theme.soften(Theme.accent, 0.6)
            font.family: Theme.fUiTitle
            font.pixelSize: 10
            font.letterSpacing: 1.6
            font.weight: Font.DemiBold
        }

        Flow {
            width: parent.width
            spacing: 8

            Repeater {
                model: root.eq ? root.eq.presetNames : []

                Rectangle {
                    id: chip
                    required property string modelData
                    readonly property bool active: root.eq && root.eq.preset === modelData
                    readonly property bool locked: root.eq && root.eq.isLocked(modelData)
                    readonly property bool mine: root.eq && root.eq.isUser(modelData)
                    height: 32
                    width: chipText.width + 28 + (locked ? 14 : 0) + (mine ? 18 : 0)
                    radius: 16
                    opacity: root.eq && root.eq.available ? 1 : 0.4
                    color: active ? Theme.soften(Theme.accent, 0.26)
                                  : (chipHov.hovered ? Qt.rgba(1, 1, 1, 0.09)
                                                     : Qt.rgba(1, 1, 1, 0.05))
                    border.width: 1
                    border.color: active ? Theme.soften(Theme.accent, 0.75) : "transparent"
                    Behavior on color { ColorAnimation { duration: 110 } }
                    objectName: "chip-" + modelData.replace(/ /g, "_")

                    Text {
                        id: chipText
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        text: chip.modelData
                        color: chip.active ? Theme.white : Theme.look("#c9bab5")
                        font.family: Theme.fUiTitle
                        font.pixelSize: 12
                        font.weight: chip.active ? Font.DemiBold : Font.Normal
                    }
                    // Locked presets (Deep Bass) are never rewritten: a small padlock says so.
                    Canvas {
                        visible: chip.locked
                        x: chipText.x + chipText.width + 5
                        anchors.verticalCenter: parent.verticalCenter
                        width: 9; height: 11
                        onPaint: {
                            const c = getContext("2d");
                            c.clearRect(0, 0, width, height);
                            c.strokeStyle = chip.active ? Theme.white : Theme.look("#c9bab5");
                            c.fillStyle = c.strokeStyle;
                            c.lineWidth = 1.3;
                            c.beginPath(); c.arc(4.5, 4, 2.6, Math.PI, 0); c.stroke();
                            c.fillRect(0.5, 5, 8, 5.5);
                        }
                    }
                    // Own presets can be deleted: a small x.
                    Text {
                        id: chipDel
                        objectName: "chip-del-" + chip.modelData.replace(/ /g, "_")
                        visible: chip.mine
                        x: chipText.x + chipText.width + 6
                        anchors.verticalCenter: parent.verticalCenter
                        text: "\u00d7"
                        color: delHov.hovered ? Theme.white : Qt.rgba(1, 1, 1, 0.5)
                        font.pixelSize: 15
                        HoverHandler { id: delHov; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: root.askDelete(chip.modelData, function () { root.eq.deleteUserPreset(chip.modelData); }) }
                    }

                    HoverHandler { id: chipHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        enabled: root.eq && root.eq.available
                        onTapped: {
                            if (!root.eq.enabled) root.eq.setEnabled(true);
                            root.eq.applyPreset(chip.modelData);
                        }
                    }
                }
            }

            // After any edit the state is "Custom": keep it as your own preset.
            Rectangle {
                id: saveChip
                objectName: "chip-save"
                visible: root.eq && root.eq.available && root.eq.preset === "Custom"
                height: 32
                width: saveText.width + 28
                radius: 16
                color: saveHov.hovered ? Theme.soften(Theme.accent, 0.4) : Theme.soften(Theme.accent, 0.2)
                border.width: 1
                border.color: Theme.soften(Theme.accent, 0.6)
                Behavior on color { ColorAnimation { duration: 110 } }
                Text {
                    id: saveText
                    anchors.centerIn: parent
                    text: "Save as new\u2026"
                    color: Theme.white
                    font.family: Theme.fUiTitle
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
                HoverHandler { id: saveHov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: root.askName(function (t) {
                        const why = root.eq.saveUserPreset(t);
                        if (why !== "") root.notice("Not saved", why);
                    })
                }
            }
        }

        Text {
            visible: root.eq && root.eq.baseLabel !== ""
            text: "Edited from " + (root.eq ? root.eq.baseLabel : "")
                  + (root.eq && root.eq.isLocked(root.eq.baseLabel) ? " \u2014 the original stays locked and unchanged." : ".")
            color: Qt.rgba(1, 1, 1, 0.38)
            font.family: Theme.fUiTitle
            font.pixelSize: 11
        }
    }

    // ── playback engine (sound engine v2) ────────────────────────────────
    // What the player itself does before the system chain: which output it
    // plays on, volume levelling (ReplayGain), crossfade and automix. Unlike
    // the bands below, these affect only this player.
    Column {
        id: soundBlock
        x: 30
        width: parent.width - 60
        anchors.bottom: presetBlock.top
        anchors.bottomMargin: 18
        spacing: 10

        Row {
            spacing: 10
            Text {
                text: "PLAYBACK"
                color: Theme.soften(Theme.accent, 0.6)
                font.family: Theme.fUiTitle
                font.pixelSize: 10
                font.letterSpacing: 1.6
                font.weight: Font.DemiBold
            }
            Text {
                // Honest about why it is idle: paused by the user shows "paused"; switched off from
                // outside (environment) says "off"; and a finished scan just reads as done.
                text: Playback.loudnessTotal > 0
                      ? "Loudness analysed " + Playback.loudnessMeasured.toLocaleString(Qt.locale(), "f", 0)
                        + " / " + Playback.loudnessTotal.toLocaleString(Qt.locale(), "f", 0)
                        + (!Playback.loudnessScanAvailable ? " \u00b7 off"
                           : (Playback.loudnessScan ? "" : " \u00b7 paused"))
                      : ""
                color: Qt.rgba(1, 1, 1, 0.32)
                font.family: Theme.fUiTitle
                font.pixelSize: 10
            }
        }

        Flow {
            width: parent.width
            spacing: 8

            // Output device.
            SoundChip {
                id: outChip
                label: "Output"
                value: {
                    const list = Playback.outputDevices;
                    for (let i = 0; i < list.length; i++)
                        if (list[i].id === Playback.outputDevice) return list[i].name;
                    return "System default";
                }
                onPicked: {
                    const list = Playback.outputDevices;
                    const acts = list.map(function (d) {
                        return { id: d.id, label: d.name, checked: d.id === Playback.outputDevice };
                    });
                    const g = outChip.mapToItem(root, 0, 0);
                    root.choices("Play on", acts, g.x, g.y, function (id) { Playback.outputDevice = id; });
                }
            }

            // ReplayGain.
            SoundChip {
                id: rgChip
                label: "Volume leveling"
                value: (Playback.replayGain === "off" ? "Off"
                        : Playback.replayGain === "album" ? "Album" : "Track")
                       + (Playback.replayGain !== "off" && Playback.hasTrack && Playback.currentGainSource !== "tags"
                          ? "  " + (Playback.currentGain > 0 ? "+" : "") + Playback.currentGain.toFixed(1) + " dB"
                          : (Playback.currentGainSource === "tags" ? "  (file tags)" : ""))
                onPicked: {
                    const g = rgChip.mapToItem(root, 0, 0);
                    root.choices("Volume leveling", [
                        { id: "off", label: "Off", checked: Playback.replayGain === "off" },
                        { id: "track", label: "Track \u2014 every song at the same loudness", checked: Playback.replayGain === "track" },
                        { id: "album", label: "Album \u2014 keeps an album's own dynamics", checked: Playback.replayGain === "album" },
                        { id: "-", label: "" },
                        { id: "scan", label: Playback.loudnessScan ? "Pause library analysis" : "Resume library analysis" }
                    ], g.x, g.y, function (id) {
                        if (id === "scan") Playback.loudnessScan = !Playback.loudnessScan;
                        else Playback.replayGain = id;
                    });
                }
            }

            // Crossfade: 0 = gapless.
            Rectangle {
                height: 32
                width: 250
                radius: 16
                color: Qt.rgba(1, 1, 1, 0.05)
                Text {
                    id: xfText
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 104
                    text: Playback.crossfade > 0 ? "Crossfade " + Playback.crossfade.toFixed(Playback.crossfade % 1 ? 1 : 0) + " s"
                                                 : "Gapless"
                    color: Playback.crossfade > 0 ? Theme.white : Theme.look("#c9bab5")
                    font.family: Theme.fUiTitle
                    font.pixelSize: 12
                }
                Item {
                    id: xfTrack
                    x: xfText.x + xfText.width + 4
                    width: parent.width - x - 16
                    height: parent.height
                    readonly property real frac: Playback.crossfade / 12
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width; height: 4; radius: 2
                        color: Qt.rgba(1, 1, 1, 0.10)
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width * xfTrack.frac; height: 4; radius: 2
                        color: Theme.accent
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: xfTrack.width * xfTrack.frac - width / 2
                        width: xfDrag.active || xfHov.hovered ? 16 : 13
                        height: width; radius: width / 2
                        color: xfDrag.active || xfHov.hovered ? Theme.accentGlow : Theme.accent
                        border.width: 2
                        border.color: Qt.rgba(0, 0, 0, 0.5)
                        Behavior on width { NumberAnimation { duration: 110 } }
                    }
                    function setFromX(px) { Playback.crossfade = Math.max(0, Math.min(1, px / width)) * 12; }
                    HoverHandler { id: xfHov; cursorShape: Qt.PointingHandCursor }
                    DragHandler {
                        id: xfDrag
                        target: null
                        onCentroidChanged: if (active) xfTrack.setFromX(centroid.position.x)
                    }
                    TapHandler {
                        onTapped: function (pt) { xfTrack.setFromX(pt.position.x) }
                        onDoubleTapped: Playback.crossfade = 0
                    }
                    WheelHandler {
                        onWheel: function (ev) { Playback.crossfade = Playback.crossfade + (ev.angleDelta.y > 0 ? 0.5 : -0.5) }
                    }
                }
            }

            // Automix: transitions on the music, not the file edges.
            SoundChip {
                label: "Automix"
                value: Playback.automix ? "On" : "Off"
                on: Playback.automix
                onPicked: Playback.automix = !Playback.automix
            }

            // Crossfade inside an album too (off = albums stay gapless).
            SoundChip {
                visible: Playback.crossfade > 0 || Playback.automix
                label: "Albums"
                value: Playback.crossfadeAlbums ? "Crossfade" : "Gapless"
                on: !Playback.crossfadeAlbums
                onPicked: Playback.crossfadeAlbums = !Playback.crossfadeAlbums
            }
        }
    }

    component SoundChip: Rectangle {
        id: sc
        property string label
        property string value
        property bool on: false
        signal picked()
        height: 32
        width: scRow.width + 28
        radius: 16
        color: on ? Theme.soften(Theme.accent, 0.26)
                  : (scHov.hovered ? Qt.rgba(1, 1, 1, 0.09) : Qt.rgba(1, 1, 1, 0.05))
        border.width: 1
        border.color: on ? Theme.soften(Theme.accent, 0.75) : "transparent"
        Behavior on color { ColorAnimation { duration: 110 } }
        Row {
            id: scRow
            anchors.centerIn: parent
            spacing: 7
            Text {
                text: sc.label
                color: Qt.rgba(1, 1, 1, 0.5)
                font.family: Theme.fUiTitle
                font.pixelSize: 12
            }
            Text {
                text: sc.value
                color: Theme.white
                font.family: Theme.fUiTitle
                font.pixelSize: 12
                font.weight: Font.DemiBold
            }
        }
        HoverHandler { id: scHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { onTapped: sc.picked() }
    }

    // ── the deck ─────────────────────────────────────────────────────────
    // Takes every pixel between the header and the presets. An EQ with a band
    // of dead space under it looks unfinished, so nothing here is a fixed
    // height.
    Rectangle {
        id: deck
        x: 30
        y: head.y + head.height + 18
        width: parent.width - 60
        height: Math.max(220, soundBlock.y - y - 22)
        radius: 18
        color: Qt.rgba(1, 1, 1, 0.03)
        border.width: 1
        border.color: Theme.soften(Theme.lookSeam, 0.5)
        opacity: root.live ? 1 : 0.45
        Behavior on opacity { NumberAnimation { duration: 160 } }

        readonly property int labelGutter: 42
        readonly property int laneTop: 26
        readonly property int laneBottom: 42

        // ── grid ─────────────────────────────────────────────────────────
        Repeater {
            model: [12, 6, 0, -6, -12]

            Item {
                required property int modelData
                readonly property real usable: lanes.height / 2 - 12
                x: 0
                y: lanes.y + lanes.height / 2 - (modelData / root.span) * usable
                width: deck.width
                height: 1

                Rectangle {
                    x: deck.labelGutter
                    width: deck.width - deck.labelGutter - 16
                    height: 1
                    color: parent.modelData === 0 ? Qt.rgba(1, 1, 1, 0.16)
                                                  : Qt.rgba(1, 1, 1, 0.055)
                }

                Text {
                    x: 12
                    y: -7
                    text: (parent.modelData > 0 ? "+" : "") + parent.modelData
                    color: Qt.rgba(1, 1, 1, parent.modelData === 0 ? 0.42 : 0.25)
                    font.family: Theme.fUiTitle
                    font.pixelSize: 10
                }
            }
        }

        // ── response curve ───────────────────────────────────────────────
        // A smooth line through the ten gains, with the area between it and
        // 0 dB filled. This is what the bands add up to, which the sliders
        // alone do not show.
        Canvas {
            id: curve
            x: deck.labelGutter
            y: lanes.y
            width: deck.width - deck.labelGutter - 16
            height: lanes.height
            opacity: 0.85

            Connections {
                target: root.eq
                function onChanged() { curve.requestPaint() }
            }
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                if (!root.eq) return;

                const n = root.eq.bandCount;
                const usable = height / 2 - 12;
                const mid = height / 2;
                const step = width / n;

                const pts = [];
                for (let i = 0; i < n; i++) {
                    const g = Number(root.eq.bands[i]);
                    pts.push({ x: step * (i + 0.5),
                               y: mid - (g / root.span) * usable });
                }

                // Catmull-Rom through the points, converted to beziers. A
                // straight polyline would put a visible kink at every band.
                function trace() {
                    ctx.beginPath();
                    ctx.moveTo(0, pts[0].y);
                    ctx.lineTo(pts[0].x, pts[0].y);
                    for (let i = 0; i < pts.length - 1; i++) {
                        const p0 = pts[Math.max(0, i - 1)];
                        const p1 = pts[i];
                        const p2 = pts[i + 1];
                        const p3 = pts[Math.min(pts.length - 1, i + 2)];
                        ctx.bezierCurveTo(
                            p1.x + (p2.x - p0.x) / 6, p1.y + (p2.y - p0.y) / 6,
                            p2.x - (p3.x - p1.x) / 6, p2.y - (p3.y - p1.y) / 6,
                            p2.x, p2.y);
                    }
                    ctx.lineTo(width, pts[pts.length - 1].y);
                }

                const fill = ctx.createLinearGradient(0, 0, 0, height);
                fill.addColorStop(0.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.30));
                fill.addColorStop(0.5, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.10));
                fill.addColorStop(1.0, Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.30));

                trace();
                ctx.lineTo(width, mid);
                ctx.lineTo(0, mid);
                ctx.closePath();
                ctx.fillStyle = fill;
                ctx.fill();

                trace();
                ctx.strokeStyle = Theme.accentGlow;
                ctx.lineWidth = 2;
                ctx.lineJoin = "round";
                ctx.stroke();
            }
        }

        // ── bands ────────────────────────────────────────────────────────
        Row {
            id: lanes
            x: deck.labelGutter
            y: deck.laneTop
            width: deck.width - deck.labelGutter - 16
            height: deck.height - deck.laneTop - deck.laneBottom
            spacing: 0

            Repeater {
                model: root.eq ? root.eq.bandCount : 0

                Item {
                    id: lane
                    required property int index
                    width: lanes.width / (root.eq ? root.eq.bandCount : 1)
                    height: lanes.height

                    readonly property real gain: root.eq ? Number(root.eq.bands[index]) : 0
                    readonly property real mid: height / 2
                    // Where the handle sits: +span at the top, -span at the bottom.
                    readonly property real handleY:
                        mid - (gain / root.span) * (height / 2 - 12)

                    function setFromY(py) {
                        const usable = height / 2 - 12;
                        let db = ((mid - py) / usable) * root.span;
                        db = Math.max(-root.span, Math.min(root.span, db));
                        // Quarter-dB steps: fine enough to be useful, coarse
                        // enough that the number stops jittering.
                        root.eq.setBand(index, Math.round(db * 4) / 4);
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 4
                        height: parent.height
                        radius: 2
                        color: Qt.rgba(1, 1, 1, 0.06)
                    }

                    // Fill from 0 dB to the handle, so a cut reads downward and
                    // a boost upward instead of both looking like "more".
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 4
                        radius: 2
                        y: Math.min(lane.mid, lane.handleY)
                        height: Math.abs(lane.mid - lane.handleY)
                        color: lane.gain >= 0 ? Theme.accent : "#4f7fa6"
                    }

                    Rectangle {
                        id: knob
                        x: (lane.width - width) / 2
                        y: lane.handleY - height / 2
                        width: laneDrag.active || laneHov.hovered ? 22 : 18
                        height: width
                        radius: width / 2
                        color: laneDrag.active || laneHov.hovered
                               ? Theme.accentGlow : Theme.accent
                        border.width: 2
                        border.color: Qt.rgba(0, 0, 0, 0.5)
                        Behavior on color { ColorAnimation { duration: 110 } }
                        Behavior on width { NumberAnimation { duration: 110 } }

                        Rectangle {
                            anchors.centerIn: parent
                            width: 5; height: 5; radius: 3
                            color: Qt.rgba(0, 0, 0, 0.4)
                        }
                    }

                    // Live value, shown while touched so the deck is not
                    // cluttered with ten numbers at rest.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Math.max(0, knob.y - 26)
                        width: gainText.width + 14
                        height: 20
                        radius: 10
                        color: Qt.rgba(0, 0, 0, 0.65)
                        opacity: laneDrag.active || laneHov.hovered ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 120 } }

                        Text {
                            id: gainText
                            anchors.centerIn: parent
                            text: (lane.gain > 0 ? "+" : "") + lane.gain.toFixed(1)
                            color: Theme.white
                            font.family: Theme.fUiTitle
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }

                    HoverHandler {
                        id: laneHov
                        cursorShape: root.live ? Qt.SizeVerCursor : Qt.ArrowCursor
                    }

                    // Drag anywhere in the lane, not just on the knob -- an
                    // 18 px target is not something to hunt for.
                    DragHandler {
                        id: laneDrag
                        enabled: root.live
                        target: null
                        onCentroidChanged: if (active) lane.setFromY(centroid.position.y)
                    }

                    TapHandler {
                        enabled: root.live
                        onTapped: function(pt) { lane.setFromY(pt.position.y) }
                        onDoubleTapped: root.eq.setBand(lane.index, 0)
                    }
                }
            }
        }

        // Frequency labels.
        Row {
            x: lanes.x
            y: lanes.y + lanes.height + 9
            width: lanes.width

            Repeater {
                model: root.eq ? root.eq.bandCount : 0
                Item {
                    required property int index
                    width: lanes.width / (root.eq ? root.eq.bandCount : 1)
                    height: 16
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.eq ? root.eq.freqLabel(index) : ""
                        color: Qt.rgba(1, 1, 1, 0.45)
                        font.family: Theme.fUiTitle
                        font.pixelSize: 11
                    }
                }
            }
        }

        Text {
            x: lanes.x
            y: deck.height - 21
            text: "Drag a band \u00b7 double-click to zero it"
            color: Qt.rgba(1, 1, 1, 0.25)
            font.family: Theme.fUiTitle
            font.pixelSize: 10
        }

        Text {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: deck.height - 21
            text: "Hz \u00b7 \u00b1" + root.span + " dB"
            color: Qt.rgba(1, 1, 1, 0.25)
            font.family: Theme.fUiTitle
            font.pixelSize: 10
        }
    }
}
