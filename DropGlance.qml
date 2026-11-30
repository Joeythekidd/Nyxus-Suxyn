// Nyxus Suxyn — DROP-GLANCE: the top drop-down's content. The day at a glance.
//
// Owner §ruling (2026-11-29): the three pull-out surfaces each own ONE job and
// never repeat each other.
//   · Start menu (Super+Space) LAUNCHES apps.
//   · Side flyout (Super+A) CONTROLS: toggles, sliders, media transport,
//     connectivity, notifications, power.
//   · THE TOP DROP-DOWN (this) is the GLANCE / DASHBOARD. It is pull-down-to-
//     see-your-day: rich, read-only, beautiful like the widgets. It carries NO
//     toggles and launches NO apps — those live in the other two.
//
// So this file is content only, in the widgets' own grammar: four glass columns
// on the hanging sheet —
//   AGENDA        now + next — the clock, today's date, the next few things due,
//                 and how many notices wait.
//   WEATHER       the live Nyxus sky, the temperature now, what it feels like,
//                 the next turn of the light, and a short day-by-day strip.
//   NOW PLAYING   the cover, the track, and where the song is — a glance, not a
//                 transport (the flyout keeps the buttons).
//   PEEKS         the last thing copied, the top line of the scratch note, and
//                 the machine at a glance: uptime and the vitals line.
//
// HOST CONTRACT. Like WidgetColumn, this file draws and routes nothing of its
// own: every value comes from `host` (PullGlance.qml live; MockDropHost in the
// harness). It reads only Theme + Prefs, starts no process, owns no window.
// This keeps the glance testable off-screen and impossible to drift from the
// data the rest of the shell already has.
//
//   clock     now(date) clockTime clockDate
//   agenda    agenda:[{when,rel,text,kind,hot}]  noticeCount  noticeTop:[{app,text}]
//   weather   wxHas wxPlace wxTemp wxCond wxFeels wxSun wxHiLo wxKind wxDay
//             wxDays:[{label,kind,day,hi,lo}]  skyLive skyX skyY skyW skyH
//   media     mpHas mpTitle mpSub mpSource mpArt mpSeed mpPlaying mpFrac mpTimes
//   peeks     clipText noteLine noteCount
//   status    uptime vitals:[{label,val,v,tone}]
//
// © 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts

Item {
    id: g

    // The host object (see the contract above). The harness and the live Scope
    // both hand one in.
    property var host: null

    // Column widths. The sheet is sized from these so its grip, glass and
    // outline always wrap the content exactly.
    readonly property int wAgenda: 300
    readonly property int wWeather: 290
    readonly property int wMedia: 272
    readonly property int wPeeks: 252
    readonly property int padX: Theme.s8          // 24
    readonly property int padTop: Theme.s7        // 20
    readonly property int padFoot: Theme.s8       // 24, holds the grip
    readonly property int colGap: Theme.s9        // 32

    readonly property int sheetW: g.padX * 2 + g.wAgenda + g.wWeather + g.wMedia + g.wPeeks + g.colGap * 3
    readonly property int sheetH: cols.implicitHeight + g.padTop + g.padFoot

    width: g.sheetW
    height: g.sheetH

    // ── small shared parts ───────────────────────────────────────────────

    // A section heading, exactly as the side panel and the old sheet write one:
    // a tracked micro-label with a thin lit rail running off to the right.
    component Head: RowLayout {
        id: head
        property string text: ""
        property real tone: 0.3
        property string tail: ""
        spacing: Theme.s4
        Text {
            renderType: Theme.textCrisp
            text: head.text
            color: Theme.textDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        Rail { Layout.fillWidth: true; tone: head.tone; strength: 0.22; waist: 0.9 }
        Text {
            renderType: Theme.textCrisp
            visible: head.tail !== ""
            text: head.tail
            color: Theme.textMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
    }

    // A weather mark drawn as a little vector, so the sheet never waits on an
    // icon theme (the fenced harness has only NYXUS-Dark). kind matches the
    // forecast's own kinds; `day` dims it to a moon's cool at night.
    component WeatherMark: Item {
        id: wm
        property string kind: "clouds"
        property bool day: true
        property real sz: 26
        property color ink: Theme.text
        property color sub: Theme.textMuted
        width: sz; height: sz
        Canvas {
            id: wmCanvas
            anchors.fill: parent
            Connections {
                target: wm
                function onKindChanged() { wmCanvas.requestPaint(); }
                function onDayChanged() { wmCanvas.requestPaint(); }
            }
            onPaint: {
                var ctx = getContext("2d");
                ctx.reset();
                var w = width, h = height, cx = w * 0.5, cy = h * 0.5, r = w * 0.26;
                ctx.lineWidth = Math.max(1.4, w * 0.065);
                ctx.lineCap = "round"; ctx.lineJoin = "round";
                var sunC = wm.day ? wm.ink : wm.sub;
                function sun(ox, oy, rr) {
                    ctx.strokeStyle = sunC; ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.stroke();
                    for (var i = 0; i < 8; i++) {
                        var a = i * Math.PI / 4;
                        ctx.beginPath();
                        ctx.moveTo(ox + Math.cos(a) * rr * 1.5, oy + Math.sin(a) * rr * 1.5);
                        ctx.lineTo(ox + Math.cos(a) * rr * 2.1, oy + Math.sin(a) * rr * 2.1);
                        ctx.stroke();
                    }
                }
                function moon(ox, oy, rr) {
                    ctx.fillStyle = sunC;
                    ctx.beginPath(); ctx.arc(ox, oy, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = Qt.rgba(0, 0, 0, 1);
                    ctx.globalCompositeOperation = "destination-out";
                    ctx.beginPath(); ctx.arc(ox + rr * 0.6, oy - rr * 0.35, rr, 0, Math.PI * 2); ctx.fill();
                    ctx.globalCompositeOperation = "source-over";
                }
                function cloud(ox, oy, s) {
                    ctx.fillStyle = wm.ink;
                    ctx.beginPath();
                    ctx.arc(ox - s * 0.6, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.1, oy - s * 0.25, s * 0.7, 0, Math.PI * 2);
                    ctx.arc(ox + s * 0.8, oy, s * 0.55, 0, Math.PI * 2);
                    ctx.rect(ox - s * 1.1, oy, s * 2.0, s * 0.7);
                    ctx.fill();
                }
                function drops(ox, oy, n, col) {
                    ctx.strokeStyle = col;
                    for (var i = 0; i < n; i++) {
                        var x = ox - w * 0.18 + i * (w * 0.36 / Math.max(1, n - 1));
                        ctx.beginPath(); ctx.moveTo(x, oy); ctx.lineTo(x - w * 0.04, oy + h * 0.16); ctx.stroke();
                    }
                }
                var k = wm.kind;
                if (k === "clear") { wm.day ? sun(cx, cy, r) : moon(cx, cy, r * 1.25); }
                else if (k === "partly") { (wm.day ? sun : moon)(cx - w * 0.16, cy - h * 0.14, r * 0.8); cloud(cx + w * 0.06, cy + h * 0.08, w * 0.17); }
                else if (k === "fog") {
                    cloud(cx, cy - h * 0.08, w * 0.19); ctx.strokeStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var yy = cy + h * 0.18 + i * h * 0.12; ctx.beginPath(); ctx.moveTo(cx - w * 0.22, yy); ctx.lineTo(cx + w * 0.22, yy); ctx.stroke(); }
                }
                else if (k === "rain" || k === "heavyrain" || k === "drizzle" || k === "sleet") { cloud(cx, cy - h * 0.1, w * 0.18); drops(cx, cy + h * 0.24, k === "drizzle" ? 2 : 4, Theme.soften(Theme.tokenAccentPrimary, 0.9)); }
                else if (k === "snow") {
                    cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = wm.sub;
                    for (var i = 0; i < 3; i++) { var x = cx - w * 0.16 + i * w * 0.16; ctx.beginPath(); ctx.arc(x, cy + h * 0.26, w * 0.03, 0, Math.PI * 2); ctx.fill(); }
                }
                else if (k === "storm") { cloud(cx, cy - h * 0.1, w * 0.18); ctx.fillStyle = Theme.goldGlow; ctx.beginPath(); ctx.moveTo(cx, cy + h * 0.08); ctx.lineTo(cx - w * 0.08, cy + h * 0.28); ctx.lineTo(cx + w * 0.01, cy + h * 0.28); ctx.lineTo(cx - w * 0.06, cy + h * 0.46); ctx.lineTo(cx + w * 0.12, cy + h * 0.2); ctx.lineTo(cx + w * 0.02, cy + h * 0.2); ctx.closePath(); ctx.fill(); }
                else if (k === "wind") { ctx.strokeStyle = wm.ink; for (var i = 0; i < 3; i++) { var yy = cy - h * 0.14 + i * h * 0.16; ctx.beginPath(); ctx.moveTo(cx - w * 0.24, yy); ctx.lineTo(cx + w * 0.12, yy); ctx.arc(cx + w * 0.12, yy + w * 0.06, w * 0.06, -Math.PI / 2, Math.PI / 2, false); ctx.lineTo(cx - w * 0.06, yy + w * 0.12); ctx.stroke(); } }
                else { cloud(cx, cy, w * 0.2); }           // clouds / overcast
            }
            Component.onCompleted: requestPaint()
        }
    }

    // A thin progress rail — where the song is. Read-only; no handle.
    component ProgressRail: Item {
        id: pr
        property real frac: -1
        implicitHeight: 4
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: 3; radius: 1.5
            color: Theme.soften(Theme.text, 0.1)
        }
        Rectangle {
            visible: pr.frac >= 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(parent.width * Math.max(0, Math.min(1, pr.frac))); height: 3; radius: 1.5
            color: Theme.tokenAccentPrimary
        }
    }

    // ── the hanging glass: the widget chip's own stack, square at the top so
    // the sheet reads as hung from the edge, not floating under it ──────────
    Pane {
        x: 0
        y: -Theme.s8
        width: parent.width
        height: parent.height + Theme.s8
        elevation: 2
        fill: Theme.panelMid
        radius: Theme.r3
        radiusTL: 0; radiusTR: 0

        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            gradTop:  Theme.swellGroundTop
            gradMid:  Theme.swellGroundMid
            gradFoot: Theme.swellGroundFoot
        }
        GlassEdge {
            anchors.fill: parent
            radiusTL: 0; radiusTR: 0
            radiusBR: Theme.r3; radiusBL: Theme.r3
            body: 0; wash: 0; edging: 0.85
        }
        MirrorEdge {
            radiusTL: 0; radiusTR: 0
            radiusBR: Theme.r3; radiusBL: Theme.r3
            depth: 10; strength: 0.58
        }
        CutRect {
            anchors.fill: parent
            radius: Theme.r3
            color: "transparent"
            borderWidth: Theme.lookOutlineW
            borderColor: Theme.soften(Theme.lookSeam, Theme.lookMagma ? 0.62 : 0.45)
        }
    }

    // ── the four glance columns ──────────────────────────────────────────
    RowLayout {
        id: cols
        x: g.padX
        y: g.padTop
        width: g.sheetW - g.padX * 2
        spacing: g.colGap

        // ══ AGENDA ══════════════════════════════════════════════════════
        ColumnLayout {
            Layout.preferredWidth: g.wAgenda
            Layout.maximumWidth: g.wAgenda
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s5
            Head { Layout.fillWidth: true; text: qsTr("AGENDA"); tone: 0.1 }

            // the clock + today
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s1
                Text {
                    renderType: Theme.textCrisp
                    text: g.host ? g.host.clockTime : "—"
                    font.family: Theme.fTech
                    font.pixelSize: Theme.tDisplay
                    font.weight: Theme.wLabel
                    font.letterSpacing: Theme.trackTech
                    font.features: ({ "tnum": 1 })
                    color: Theme.text
                }
                Text {
                    renderType: Theme.textCrisp
                    text: g.host ? g.host.clockDate : ""
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    color: Theme.textMuted
                }
            }

            Item { Layout.preferredHeight: Theme.s2; Layout.fillWidth: true }
            Head {
                Layout.fillWidth: true
                text: qsTr("NEXT UP"); tone: 0.35
                tail: (g.host && g.host.agenda && g.host.agenda.length > 3) ? ("+" + (g.host.agenda.length - 3)) : ""
            }

            Text {
                renderType: Theme.textCrisp
                visible: !g.host || !g.host.agenda || g.host.agenda.length === 0
                text: qsTr("Nothing on the calendar")
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: Theme.textMuted
            }
            Repeater {
                model: g.host && g.host.agenda ? g.host.agenda.slice(0, 3) : []
                delegate: RowLayout {
                    id: ag
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    // a lit tick: hot (soon) catches the accent
                    Rectangle {
                        Layout.alignment: Qt.AlignVCenter
                        width: 3; height: 30; radius: 1.5
                        color: ag.modelData.hot ? Theme.tokenAccentPrimary : Theme.soften(Theme.lookSeam, 0.55)
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: String(ag.modelData.text || "")
                            elide: Text.ElideRight
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tLabel
                            font.weight: Font.Medium
                            color: Theme.text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: String(ag.modelData.when || "") + (ag.modelData.rel ? "  ·  " + ag.modelData.rel : "")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            color: ag.modelData.hot ? Theme.soften(Theme.tokenAccentPrimary, 1.0) : Theme.textMuted
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 1
                color: Theme.soften(Theme.lookSeam, 0.4)
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                readonly property int n: g.host ? (g.host.noticeCount || 0) : 0
                text: n > 0 ? qsTr("%1 notices waiting").arg(n) : qsTr("No notices waiting")
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                color: n > 0 ? Theme.text : Theme.textMuted
            }
        }

        // ══ WEATHER ═════════════════════════════════════════════════════
        ColumnLayout {
            Layout.preferredWidth: g.wWeather
            Layout.maximumWidth: g.wWeather
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s5
            Head { Layout.fillWidth: true; text: qsTr("WEATHER"); tone: 0.45; tail: g.host ? (g.host.wxPlace || "") : "" }

            // the hero: the live Nyxus sky with the reading over it
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 108
                Loader {
                    id: skyLd
                    anchors.fill: parent
                    active: !!g.host && g.host.skyLive === true
                    sourceComponent: SkyBehind {
                        radius: Theme.r2
                        paneScreenX: g.host ? (g.host.skyX || 0) : 0
                        paneScreenY: g.host ? (g.host.skyY || 0) : 0
                        screenW: g.host ? (g.host.skyW || 1920) : 1920
                        screenH: g.host ? (g.host.skyH || 1080) : 1080
                    }
                }
                // a floor under the sky so the reading is legible in both looks
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.r2
                    visible: !skyLd.active
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.soften(Theme.tokenAccentPrimary, 0.22) }
                        GradientStop { position: 1; color: Theme.soften(Theme.lookSeam, 0.5) }
                    }
                }
                Rectangle {
                    anchors.fill: parent; radius: Theme.r2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.soften(Theme.lookSeam, 0.5)
                }
                // scrim for text legibility over the sky
                Rectangle {
                    anchors.fill: parent; radius: Theme.r2
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.0) }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.45) }
                    }
                }
                WeatherMark {
                    anchors { top: parent.top; right: parent.right; margins: Theme.s5 }
                    sz: 30
                    kind: g.host ? (g.host.wxKind || "clouds") : "clouds"
                    day: g.host ? (g.host.wxDay !== false) : true
                }
                ColumnLayout {
                    anchors { left: parent.left; bottom: parent.bottom; margins: Theme.s5 }
                    spacing: 0
                    Text {
                        renderType: Theme.textCrisp
                        text: g.host ? (g.host.wxTemp || "—") : "—"
                        font.family: Theme.fTech
                        font.pixelSize: Theme.tDisplay + 6
                        font.weight: Theme.wLabel
                        font.features: ({ "tnum": 1 })
                        color: "#ffffff"
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: g.host ? (g.host.wxCond || "") : ""
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        color: "#e6e6e6"
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: g.host ? (g.host.wxFeels || "") : ""
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: Theme.textMuted
                }
                Text {
                    renderType: Theme.textCrisp
                    text: g.host ? (g.host.wxSun || "") : ""
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: Theme.textMuted
                }
            }

            // the short strip, day by day
            Head { Layout.fillWidth: true; text: qsTr("THE WEEK"); tone: 0.6 }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s3
                Repeater {
                    model: g.host && g.host.wxDays ? g.host.wxDays.slice(0, 4) : []
                    delegate: ColumnLayout {
                        id: fc
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: Theme.s1
                        Text {
                            renderType: Theme.textCrisp
                            Layout.alignment: Qt.AlignHCenter
                            text: String(fc.modelData.label || "")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tMicro
                            font.weight: Font.Medium
                            font.letterSpacing: Theme.trackMicro
                            color: Theme.textMuted
                        }
                        WeatherMark {
                            Layout.alignment: Qt.AlignHCenter
                            sz: 22
                            kind: String(fc.modelData.kind || "clouds")
                            day: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.alignment: Qt.AlignHCenter
                            text: String(fc.modelData.hi || "")
                            font.family: Theme.fTech
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            color: Theme.text
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.alignment: Qt.AlignHCenter
                            text: String(fc.modelData.lo || "")
                            font.family: Theme.fTech
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            color: Theme.textMuted
                        }
                    }
                }
            }
        }

        // ══ NOW PLAYING ═════════════════════════════════════════════════
        ColumnLayout {
            Layout.preferredWidth: g.wMedia
            Layout.maximumWidth: g.wMedia
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s5
            Head { Layout.fillWidth: true; text: qsTr("NOW PLAYING"); tone: 0.65 }

            // nothing playing
            ColumnLayout {
                Layout.fillWidth: true
                visible: !g.host || g.host.mpHas !== true
                spacing: Theme.s2
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("Nothing playing")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    font.weight: Font.Medium
                    color: Theme.textMuted
                }
                Text {
                    renderType: Theme.textCrisp
                    text: qsTr("A song will show its cover here.")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: Theme.textMuted
                }
            }

            // the cover
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: g.wMedia - g.padX * 0 - 132
                visible: g.host && g.host.mpHas === true
                MediaArt {
                    id: cover
                    anchors.fill: parent
                    radius: Theme.r2
                    glow: true
                    art: g.host ? (g.host.mpArt || "") : ""
                    seed: g.host ? (g.host.mpSeed || g.host.mpTitle || "") : ""
                }
            }
            ColumnLayout {
                Layout.fillWidth: true
                visible: g.host && g.host.mpHas === true
                spacing: Theme.s1
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: g.host ? (g.host.mpTitle || "") : ""
                    elide: Text.ElideRight
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    font.weight: Font.DemiBold
                    color: Theme.text
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: g.host ? (g.host.mpSub || "") : ""
                    elide: Text.ElideRight
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: Theme.textMuted
                }
                Item { Layout.preferredHeight: Theme.s2 }
                ProgressRail {
                    Layout.fillWidth: true
                    frac: g.host ? (g.host.mpFrac !== undefined ? g.host.mpFrac : -1) : -1
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: g.host ? (g.host.mpTimes || "") : ""
                        font.family: Theme.fTech
                        font.pixelSize: Theme.tCaption
                        font.features: ({ "tnum": 1 })
                        color: Theme.textMuted
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: g.host ? (g.host.mpSource || "") : ""
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Font.Medium
                        font.letterSpacing: Theme.trackMicro
                        color: Theme.textMuted
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }

        // ══ PEEKS ═══════════════════════════════════════════════════════
        ColumnLayout {
            Layout.preferredWidth: g.wPeeks
            Layout.maximumWidth: g.wPeeks
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s5
            Head { Layout.fillWidth: true; text: qsTr("CLIPBOARD"); tone: 0.75 }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: g.host && g.host.clipText ? g.host.clipText : qsTr("Nothing copied yet")
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: g.host && g.host.clipText ? Theme.text : Theme.textMuted
            }

            Item { Layout.preferredHeight: Theme.s1 }
            Head { Layout.fillWidth: true; text: qsTr("SCRATCH NOTE"); tone: 0.82 }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                text: g.host && g.host.noteLine ? g.host.noteLine : qsTr("The note is empty")
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                font.family: Theme.fUi
                font.pixelSize: Theme.tLabel
                color: g.host && g.host.noteLine ? Theme.text : Theme.textMuted
            }

            Item { Layout.fillHeight: true }
            Head { Layout.fillWidth: true; text: qsTr("MACHINE"); tone: 0.9 }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: qsTr("Up")
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    color: Theme.textMuted
                }
                Text {
                    renderType: Theme.textCrisp
                    text: g.host ? (g.host.uptime || "") : ""
                    font.family: Theme.fTech
                    font.pixelSize: Theme.tCaption
                    font.features: ({ "tnum": 1 })
                    color: Theme.text
                }
            }
            Repeater {
                model: g.host && g.host.vitals ? g.host.vitals : []
                delegate: ColumnLayout {
                    id: vt
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            text: String(vt.modelData.label || "")
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            color: Theme.textMuted
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: String(vt.modelData.val || "")
                            font.family: Theme.fTech
                            font.pixelSize: Theme.tCaption
                            font.features: ({ "tnum": 1 })
                            color: Theme.text
                        }
                    }
                    Rectangle {
                        Layout.fillWidth: true; height: 3; radius: 1.5
                        color: Theme.soften(Theme.text, 0.1)
                        Rectangle {
                            width: Math.round(parent.width * Math.max(0, Math.min(1, vt.modelData.v || 0)))
                            height: 3; radius: 1.5
                            color: vt.modelData.tone === "hot" ? Theme.goldGlow : Theme.tokenAccentPrimary
                        }
                    }
                }
            }
        }
    }

    // the grip the sheet hangs by (mirrors the edge grip)
    Rectangle {
        x: Math.round((parent.width - 64) / 2)
        y: parent.height - Theme.s5
        width: 64; height: 2; radius: 1
        color: Theme.soften(Theme.lookSeam, 0.72)
    }
}
