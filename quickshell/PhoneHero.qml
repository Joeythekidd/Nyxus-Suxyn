// PhoneHero.qml — phone-hub-1211, mockup frames 1A / 3A / 3B / 9B: the selected phone's card on Settings ▸ Phone.
// Picture, name, model, OS, battery, storage and the last backup, then the three actions. While a backup runs the
// card BECOMES the backup: one big number, one groove of light, the phase steps and the time left; unplugged
// mid-way it says Paused and keeps its place. Readings only from the helper (status.json / the job file): nothing
// invented, an unknown reading is a dash with the reason.
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

PhoneTile {
    id: hero
    property string udid: ""
    readonly property int tick: PhoneHub.seq
    readonly property var dev: { hero.tick; return PhoneHub.deviceFor(hero.udid); }
    readonly property var rem: { hero.tick; return PhoneHub.rememberedFor(hero.udid); }
    readonly property var job: { hero.tick; return PhoneHub.jobFor(hero.udid); }
    readonly property bool android: PhoneHub.kindOf(hero.udid) === "android"
    readonly property bool cable: hero.dev !== null
    readonly property bool trusted: { hero.tick; return PhoneHub.isTrusted(hero.udid); }
    // a phone Nyxus trusts that is LOCKED: iOS answers nothing until it is unlocked (not the same as untrusted)
    readonly property bool locked: hero.cable && hero.rem !== null && String(hero.dev.pair || "") === "locked"
    readonly property string jst: hero.job ? String(hero.job.state || "") : ""
    readonly property bool running: hero.jst === "running"
    readonly property bool paused: hero.jst === "paused"
    readonly property bool backupView: hero.running || hero.paused
    readonly property int pct: hero.job ? Math.max(0, Math.min(100, Number(hero.job.percent || 0))) : 0
    readonly property string err: { hero.tick; return PhoneHub.errors[hero.udid] || ""; }
    readonly property string note: { hero.tick; return PhoneHub.notes[hero.udid] || ""; }
    radius: Theme.r2
    // T-0229: the one card in Settings that wore no board frame (the audit's single miss): the picked phone's
    // card carries the line with its name riding in it, like every stage and section on the black glass
    readonly property int brow: Theme.mxBleed ? Theme.s5 : 0
    implicitHeight: lay.implicitHeight + 2 * Theme.s5 + hero.brow
    HoverHandler { id: heroHov }
    BoardFrame { anchors.fill: parent; capH: 20; title: qsTr("Your phone"); lit: heroHov.hovered }

    RowLayout {
        id: lay
        anchors.fill: parent
        anchors.margins: Theme.s5
        anchors.topMargin: Theme.s5 + hero.brow
        spacing: Theme.s6
        // ── the plinth ──
        PhoneWell {
            Layout.preferredWidth: 124
            Layout.preferredHeight: 172
            Layout.alignment: Qt.AlignTop
            radius: Theme.r1
            PhoneArt {
                anchors.centerIn: parent
                width: 72; height: 142
                dim: !hero.cable
                android: hero.android
            }
            // the warm floor light under the phone while it is on the cable
            Loader { active: hero.cable && !Theme.mxBleed; visible: active; anchors.horizontalCenter: parent.horizontalCenter; y: parent.height - 26; width: 88; height: 16
                sourceComponent: MxGlow { strength: 0.5 } }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 1            // takes what the plinth leaves, never more (no overflow past the card)
            Layout.minimumWidth: 0
            Layout.alignment: Qt.AlignTop
            spacing: Theme.s5
            // name + state chip + more
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s5
                Text {
                    Layout.maximumWidth: lay.width * 0.45
                    textFormat: Text.PlainText
                    text: PhoneHub.nameOf(hero.udid)
                    color: Theme.phT1
                    font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(26); font.weight: Font.Light
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
                PhoneRaised {
                    Layout.preferredHeight: 22
                    Layout.preferredWidth: chipRow.implicitWidth + 2 * Theme.s4
                    radius: 11
                    on: hero.running
                    RowLayout {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: Theme.s3
                        PhoneLamp { Layout.alignment: Qt.AlignVCenter; quiet: hero.cable ? 0 : 2; hot: hero.jst === "failed" }
                        PhoneT { px: 11; lit: hero.cable && !hero.paused; font.weight: Font.DemiBold; text: hero.chipLead() }
                        PhoneT { visible: text !== ""; px: 11; tone: 1; text: hero.chipTail() }
                    }
                }
                Item { Layout.fillWidth: true }
                SetButton {
                    visible: hero.trusted
                    icon: "more"
                    ghost: true
                    small: true
                    tip: qsTr("More for this phone")
                    onClicked: Menu.openAtPointer([
                        { label: qsTr("Rename…"), action: function () { hero.renameRequested(); } },
                        { label: qsTr("Show backups folder"), action: function () { PhoneHub.openFolder(PhoneHub.backupDir + "/" + hero.udid); } },
                        { label: qsTr("Look again"), action: function () { PhoneHub.refresh(); } },
                        { separator: true },
                        { label: qsTr("Forget this phone…"), action: function () { hero.forgetRequested(); } }
                    ], null, PhoneHub.nameOf(hero.udid), 0, 0)
                }
            }
            PhoneT {
                Layout.fillWidth: true
                px: 12; tone: 2; elide: Text.ElideRight
                text: hero.subline()
            }

            // ── idle: the three readings ──
            RowLayout {
                visible: !hero.backupView
                Layout.fillWidth: true
                spacing: Theme.s5
                PhoneReading {
                    id: batT
                    readonly property real v: hero.dev && hero.dev.battery !== null && hero.dev.battery !== undefined ? Number(hero.dev.battery) : -1
                    label: qsTr("Battery")
                    corner: hero.dev && hero.dev.charging === true ? qsTr("charging") : hero.android && hero.dev && hero.dev.battery === null ? qsTr("needs USB debugging") : ""
                    Item {
                        width: batT.width - 2 * Theme.s5; height: 54
                        Shape {
                            id: ring
                            visible: batT.v >= 0
                            x: 0; y: 4; width: 44; height: 44
                            preferredRendererType: Shape.CurveRenderer
                            ShapePath { strokeColor: Theme.mxA(Theme.phInk, 0.08); strokeWidth: 4; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc { centerX: 22; centerY: 22; radiusX: 19; radiusY: 19; startAngle: 0; sweepAngle: 360 } }
                            // the light: Theme Master one even stroke; under bleed it builds from faint to solid at the reading
                            ShapePath { strokeColor: Theme.mxBleed ? "transparent" : batT.v <= 15 && !(hero.dev && hero.dev.charging) ? Theme.phWarn : Theme.phLight; strokeWidth: 4; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                PathAngleArc { centerX: 22; centerY: 22; radiusX: 19; radiusY: 19; startAngle: -90; sweepAngle: 3.6 * Math.max(1, batT.v) } }
                            ShapePath {
                                id: arcW
                                readonly property real f: Math.max(0.01, Math.min(1, batT.v / 100))
                                strokeColor: "transparent"
                                fillGradient: ConicalGradient { centerX: 22; centerY: 22; angle: 90      // runs anticlockwise: 1 = the top, 1 - f = the reading
                                    GradientStop { position: 0; color: Theme.mbA(Theme.mxBleed ? Theme.mbArcFade[0] : 0) }
                                    GradientStop { position: (1 - arcW.f) * 0.5; color: Theme.mbA(Theme.mxBleed ? 1 : 0) }
                                    GradientStop { position: 1 - arcW.f; color: Theme.mbA(Theme.mxBleed ? 1 : 0) }
                                    GradientStop { position: 1 - arcW.f * Theme.mbFadeAt; color: Theme.mbA(Theme.mxBleed ? Theme.mbArcFade[1] : 0) }
                                    GradientStop { position: 1; color: Theme.mbA(Theme.mxBleed ? Theme.mbArcFade[0] : 0) } }
                                PathAngleArc { centerX: 22; centerY: 22; radiusX: 20; radiusY: 20; startAngle: -90; sweepAngle: 360 * arcW.f }
                                PathAngleArc { centerX: 22; centerY: 22; radiusX: 18; radiusY: 18; startAngle: -90 + 360 * arcW.f; sweepAngle: -360 * arcW.f; moveToStart: false }
                            }
                        }
                        MbDot { visible: Theme.mxBleed && batT.v >= 0
                            x: 22 + 19 * Math.sin(2 * Math.PI * batT.v / 100) - 2.5; y: 26 - 19 * Math.cos(2 * Math.PI * batT.v / 100) - 2.5 }
                        Row {
                            x: batT.v >= 0 ? 56 : 0
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            PhoneDigits { id: batD; text: batT.v >= 0 ? String(batT.v) : "—"; pixelSize: 30; lineHeight: 34 }
                            PhoneT { visible: batT.v >= 0; anchors.baseline: batD.baseline; px: 12; tone: 2; text: "%" }
                        }
                    }
                    PhoneT { visible: !hero.cable; px: 11; tone: 3; text: qsTr("not on the cable") }
                }
                PhoneReading {
                    id: stoT
                    label: qsTr("Storage")
                    corner: hero.dev && hero.dev.storage_total ? PhoneHub.human(hero.dev.storage_total) : ""
                    readonly property real used: hero.dev && hero.dev.storage_total && hero.dev.storage_free !== null ? hero.dev.storage_total - hero.dev.storage_free : -1
                    Row {
                        spacing: Theme.s3
                        PhoneDigits { id: usedD; text: stoT.used >= 0 ? String(Math.round(stoT.used / 1e9)) : "—"; pixelSize: 30; lineHeight: 34 }
                        PhoneT { visible: stoT.used >= 0; anchors.baseline: usedD.baseline; px: 12; tone: 2; text: qsTr("GB used") }
                    }
                    PhoneGroove {
                        visible: stoT.used >= 0
                        width: stoT.width - 2 * Theme.s5; height: 4
                        value: stoT.used >= 0 ? stoT.used / hero.dev.storage_total : 0
                        hot: hero.dev && hero.dev.storage_free !== null && hero.dev.storage_free < 2e9
                    }
                    PhoneT { px: 11; tone: 2; width: stoT.width - 2 * Theme.s5; elide: Text.ElideRight
                          text: stoT.used >= 0 ? qsTr("%1 free").arg(PhoneHub.human(hero.dev.storage_free))
                                : !hero.cable ? qsTr("not on the cable") : hero.locked ? qsTr("unlock it to read this")
                                : hero.android ? qsTr("needs USB debugging") : qsTr("trust it to read this") }
                }
                PhoneReading {
                    id: lbT
                    visible: !hero.android
                    label: qsTr("Last backup")
                    corner: hero.rem && hero.rem.last_backup && hero.rem.last_backup.verify ? qsTr("checked") : ""
                    readonly property var lb: hero.rem ? hero.rem.last_backup : null
                    PhoneT { px: 20; tone: 1; width: lbT.width - 2 * Theme.s5; height: 26; elide: Text.ElideRight
                          fontSizeMode: Text.HorizontalFit; minimumPixelSize: 14      // "Today 6:42 PM" fits a narrow tile
                          text: lbT.lb && lbT.lb.at ? PhoneHub.when(lbT.lb.at) : qsTr("Never") }
                    PhoneT { visible: !!(lbT.lb && lbT.lb.at); px: 11; tone: 2; width: lbT.width - 2 * Theme.s5; wrapMode: Text.WordWrap
                          text: lbT.lb ? [PhoneHub.human(lbT.lb.size), lbT.lb.files ? qsTr("%1 files").arg(PhoneHub.count(lbT.lb.files)) : ""]
                                            .filter(function (x) { return x; }).join(" · ") : "" }
                    PhoneT { px: 11; tone: 3; width: lbT.width - 2 * Theme.s5; wrapMode: Text.WordWrap
                          text: hero.locked ? qsTr("Unlock it to back it up") : !hero.trusted ? qsTr("Trust it to back it up")
                                : PhoneHub.autoBackup ? (PhoneHub.backupDays === 0 ? qsTr("Next: every time it's plugged in")
                                                         : qsTr("Next: when plugged in after %1 days").arg(PhoneHub.backupDays))
                                : qsTr("Automatic backups are off") }
                }
            }

            // ── a backup in progress, or paused (3A / 3B) ──
            ColumnLayout {
                visible: hero.backupView
                Layout.fillWidth: true
                spacing: Theme.s4
                RowLayout {
                    spacing: Theme.s5
                    Row {
                        spacing: 2
                        PhoneDigits { id: bigPct; text: String(hero.pct); pixelSize: 44; lineHeight: 48; glow: hero.running }
                        PhoneT { anchors.baseline: bigPct.baseline; px: 16; tone: 2; text: "%" }
                    }
                    ColumnLayout {
                        spacing: 0
                        PhoneT { px: 13; tone: 1; font.weight: Font.DemiBold
                              text: hero.paused ? qsTr("Waiting for the cable")
                                    : hero.job && hero.job.phase === "verifying" ? qsTr("Checking the backup")
                                    : hero.job && hero.job.phase === "copying" ? qsTr("Copying photos and app data")
                                    : qsTr("Getting ready") }
                        PhoneT { px: 11; tone: 2
                              text: hero.paused ? qsTr("Everything copied so far is kept. Nothing to redo.")
                                    : [hero.job && hero.job.bytes_total ? qsTr("this file %1 of %2").arg(hero.job.bytes_done).arg(hero.job.bytes_total) : "",
                                       PhoneHub.eta(hero.job)].filter(function (x) { return x; }).join(" · ") }
                    }
                }
                PhoneGroove {
                    Layout.fillWidth: true
                    height: 5
                    value: hero.pct / 100
                    tip: hero.running && hero.pct > 0
                    dim: hero.paused
                }
                RowLayout {
                    spacing: Theme.s4
                    Repeater {
                        model: [{ k: "preparing", t: qsTr("Preparing") }, { k: "copying", t: qsTr("Copying") },
                                { k: "verifying", t: qsTr("Verifying") }, { k: "done", t: qsTr("Done") }]
                        delegate: RowLayout {
                            required property var modelData
                            required property int index
                            readonly property int at: ["preparing", "copying", "verifying", "done"].indexOf(hero && hero.job ? String(hero.job.phase || "preparing") : "preparing")
                            spacing: Theme.s3
                            Rectangle { visible: index > 0; Layout.preferredWidth: 18; Layout.preferredHeight: 1; color: Theme.mxA(Theme.phInk, 0.12) }
                            NyxIcon { visible: index < parent.at; name: "check"; size: 11; color: Theme.phT2 }
                            PhoneT { px: 11; tone: index === parent.at ? 1 : 2; font.weight: index === parent.at ? Font.DemiBold : Font.Normal
                                  text: modelData.t + (index === parent.at && hero.paused ? " · " + qsTr("paused") : "") }
                        }
                    }
                }
                PhoneT {
                    Layout.fillWidth: true
                    px: 11; tone: 3; mono: true; elide: Text.ElideMiddle
                    text: [hero.job && hero.job.started ? qsTr("started %1").arg(Qt.formatTime(new Date(hero.job.first_started || hero.job.started), "h:mm AP")) : "",
                           hero.job && hero.job.resumed_from ? qsTr("picked up at %1%").arg(hero.job.resumed_from) : "",
                           hero.job && Number(hero.job.attempts || 1) > 1 ? qsTr("attempt %1").arg(hero.job.attempts) : "",
                           PhoneHub.backupDir.replace(PhoneHub.home, "~")].filter(function (x) { return x; }).join("   ")
                }
            }

            // ── what went wrong / what happened ──
            PhoneT {
                visible: hero.err !== "" || hero.note !== ""
                Layout.fillWidth: true
                px: 12; wrapMode: Text.WordWrap
                color: hero.err !== "" ? Theme.phWarn : Theme.phT2
                text: hero.err !== "" ? hero.err : hero.note
            }

            // ── the actions ──
            // a Flow, so the buttons wrap to a second line in a narrow window instead of running past the card
            Flow {
                visible: !hero.backupView
                Layout.fillWidth: true
                Layout.topMargin: Theme.s2
                spacing: Theme.s4
                SetButton {
                    visible: !hero.trusted && hero.cable && !hero.locked
                    text: qsTr("Trust this phone…")
                    icon: "shieldok"
                    primary: true
                    onClicked: PhoneHub.askTrust(hero.udid)
                }
                SetButton {
                    visible: hero.trusted && !hero.android
                    enabled: hero.cable && !PhoneHub.busy()
                    text: qsTr("Back up now")
                    icon: "refresh"
                    primary: true
                    tip: !hero.cable ? qsTr("Plug the phone in first") : PhoneHub.busy() ? qsTr("Another backup or import is running") : ""
                    onClicked: PhoneHub.backup(hero.udid)
                }
                SetButton {
                    visible: hero.trusted && !hero.android && PhoneHub.canImport   // F-D3-14: only with an organizer
                    enabled: !PhoneHub.busy()
                    text: qsTr("Import photos & messages")
                    icon: "img"
                    tip: qsTr("From the last backup, into your vault, sorted; nothing on the phone is touched")
                    onClicked: PhoneHub.importPlan(hero.udid)
                }
                SetButton {
                    visible: hero.trusted && !hero.android
                    enabled: hero.cable
                    text: qsTr("Browse files")
                    icon: "folder"
                    onClicked: PhoneHub.sheetRequested("files", hero.udid)
                }
                PhoneT {
                    visible: hero.android && hero.trusted
                    width: parent.width
                    px: 11; tone: 2; wrapMode: Text.WordWrap
                    text: PhoneHub.tools["simple-mtpfs"] || PhoneHub.tools.jmtpfs
                          ? qsTr("Full-phone backup isn't offered on Android (Google retired adb backup). Photos and files come over MTP.")
                          : qsTr("Full-phone backup isn't offered on Android (Google retired adb backup). Browsing and importing over MTP need simple-mtpfs, which isn't installed yet.")
                }
            }
        }
    }

    signal renameRequested()
    signal forgetRequested()

    function chipLead() {
        if (hero.running) return qsTr("Backing up");
        if (hero.paused) return qsTr("Paused");
        if (!hero.cable) return hero.trusted ? qsTr("Not on the cable") : qsTr("Forgotten");
        if (!hero.trusted) return hero.dev && hero.dev.pair === "charge-only" ? qsTr("Charging only") : qsTr("Connected");
        return qsTr("Connected");
    }
    function chipTail() {
        if (hero.running) return "";
        if (hero.paused) return qsTr("· unplugged");
        if (!hero.cable) return hero.rem && hero.rem.last_seen ? "· " + qsTr("seen %1").arg(PhoneHub.ago(hero.rem.last_seen)) : "";
        if (hero.locked) return qsTr("· locked, unlock it");
        if (!hero.trusted) return qsTr("· not trusted yet");
        return hero.android ? qsTr("· file transfer") : qsTr("· by cable · trusted");
    }
    function subline() {
        var d = hero.dev || {}, r = hero.rem || {};
        var bits = [];
        if (hero.android) {
            bits.push(String(d.maker || r.model || "Android") + " " + String(d.name || r.name || ""));
            if (d.os_version || r.os_version) bits.push(qsTr("Android %1").arg(d.os_version || r.os_version));
            bits.push(d.pair === "adb" ? qsTr("MTP + USB debugging") : qsTr("MTP"));
        } else {
            bits.push(qsTr("iPhone") + (d.product_type || r.product_type ? " · " + (d.product_type || r.product_type) : ""));
            if (d.os_version || r.os_version) bits.push(qsTr("iOS %1").arg(d.os_version || r.os_version));
        }
        if (r.first_trusted) bits.push(qsTr("Trusted since %1").arg(Qt.formatDate(new Date(r.first_trusted), "MMM d, yyyy")));
        return bits.join("  •  ");
    }
}
