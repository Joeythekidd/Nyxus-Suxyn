// StoreHome — what the Store opens on.
//   featured carousel (real AppStream screenshots, auto-advances, arrows, dots)
//   | this computer: updates ready, last check + Check now, the daily
//     nyxus-autoupdate.timer (next run, last result), installed apps
//   collections · recommended for this computer · categories · Arch news
import ".."
import "../appkit"
import QtQuick
import QtQuick.Layouts

Flickable {
    id: home
    property var store: null
    readonly property var s: home.store
    clip: true
    contentWidth: width
    contentHeight: col.implicitHeight + Theme.s6
    boundsBehavior: Flickable.StopAtBounds

    property int heroAt: 0
    property var heroShots: ({})
    readonly property var hero: home.s && home.s.featured.length ? home.s.featured[home.heroAt % home.s.featured.length] : null
    readonly property var heroShot: home.hero && home.heroShots[home.hero.id] && home.heroShots[home.hero.id].length ? home.heroShots[home.hero.id][0] : null
    readonly property var au: home.s ? home.s.autoupdate : ({})
    readonly property var lastRun: home.au && home.au.runs && home.au.runs.length ? home.au.runs[0] : null
    readonly property int innerW: home.width - Theme.s5

    function loadShots() {
        if (!home.s) return;
        for (var i = 0; i < home.s.featured.length; i++) {
            (function (a) {
                if (home.heroShots[a.id] !== undefined) return;
                home.s.runJson(["shots", a.source === "flatpak" ? "flatpak" : "pacman", (a.pkgs || [a.id])[0]], function (j) {
                    if (!home) return;                     // the page was closed meanwhile
                    var m = Object.assign({}, home.heroShots);
                    m[a.id] = ((j && j.shots) || []).slice(0, 1);       // the hero shows the first picture only
                    home.heroShots = m;
                    var first = m[a.id][0];
                    if (first && !first.path && first.url)
                        home.s.runJson(["shot", first.url], function (r) {
                            if (!home || !r || !r.ok) return;
                            var m2 = Object.assign({}, home.heroShots);
                            m2[a.id] = [Object.assign({}, first, { path: r.path })];
                            home.heroShots = m2;
                        });
                });
            })(home.s.featured[i]);
        }
    }
    Component.onCompleted: { home.loadShots(); if (home.s && !home.s.instLoaded && !home.s.instLoading) home.s.loadInstalled(); }
    Connections { target: home.s; function onFeaturedChanged() { home.loadShots(); } }
    Timer { interval: 8000; repeat: true; running: home.visible && !!home.s && home.s.open && !heroHov.hovered && !heroBox.activeFocus && home.s && home.s.featured.length > 1
            onTriggered: home.heroAt = (home.heroAt + 1) % home.s.featured.length }

    BuildPace { id: cardPace; on: cardPace.want > 0 }       // the cards fill in a few ms per frame (settings-freeze-1212)
    ScrollRail { flick: home }
    function newsMenu(n) {
        Menu.openAtPointer([{ label: qsTr("Read it on archlinux.org"), icon: "globe", hint: "Enter", action: function () { home.s.openUrl(n.link); } },
                            { label: qsTr("Copy the link"), icon: "clip", action: function () { home.s.copyText(n.link); } }],
                           null, qsTr("Arch news"), 0, 0);
    }
    Connections { target: home.s; function onPvScrollYChanged() { if (home.s.pvScrollY >= 0) home.contentY = Math.min(home.s.pvScrollY, Math.max(0, home.contentHeight - home.height)); } }

    ColumnLayout {
        id: col
        width: home.innerW
        spacing: Theme.s6

        // ── featured + this computer ─────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 236
            spacing: Theme.s5

            Item {
                id: heroBox
                Layout.fillWidth: true
                activeFocusOnTab: true
                Keys.onReturnPressed: home.s.openDetail(home.hero)
                Keys.onEnterPressed: home.s.openDetail(home.hero)
                Keys.onMenuPressed: home.s.appMenu(home.hero, "home")
                Keys.onPressed: function (e) {
                    var n = home.s.featured.length;
                    if ((e.key === Qt.Key_Left || e.key === Qt.Key_Right) && n > 1) { home.heroAt = (home.heroAt + (e.key === Qt.Key_Left ? -1 : 1) + n) % n; e.accepted = true; return; }
                    e.accepted = home.s.spatialMove(heroBox, e.key, col, e.modifiers);
                }
                onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(heroBox)
                Rectangle { anchors.fill: parent; anchors.margins: -2; radius: Theme.r3 + 2; color: "transparent"; visible: heroBox.activeFocus; z: 5
                            border.width: 2; border.color: Theme.soften(Theme.tokenAccentInteractive, Theme.aFocus) }
                Layout.fillHeight: true
                HoverHandler { id: heroHov }
                RoseFace {
                    asWell: true; poolA: heroImg.status === Image.Ready ? 0 : 0.22; roseRadius: Theme.rPlate; edgeInk: heroHov.hovered ? Theme.soften(Theme.swaRoseLavender, 0.55) : "transparent"
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaVoid, 0.55)
                    border.width: Theme.hair
                    border.color: heroHov.hovered ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                Item {
                    id: shotClip
                    anchors.fill: parent
                    anchors.margins: Theme.hair
                    clip: true
                    Image {
                        id: heroImg
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width * 0.64
                        source: home.heroShot && home.heroShot.path ? "file://" + home.heroShot.path : ""
                        fillMode: Image.PreserveAspectCrop
                        horizontalAlignment: Image.AlignLeft
                        verticalAlignment: Image.AlignTop
                        asynchronous: true
                        smooth: true
                        opacity: status === Image.Ready ? 0.92 : 0
                        Behavior on opacity { NumberAnimation { duration: 420 } }
                    }
                    // fade the shot into the card so the text side stays calm
                    Rectangle {
                        visible: !Theme.rose || heroImg.status === Image.Ready      // no shot: no fade, or its edge cuts the pool
                        anchors.fill: heroImg
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: Theme.soften(Theme.swaVoid, 1.0) }
                            GradientStop { position: 0.18; color: Theme.soften(Theme.swaVoid, 0.82) }
                            GradientStop { position: 0.55; color: Theme.soften(Theme.swaVoid, 0.25) }
                            GradientStop { position: 1.0; color: Theme.soften(Theme.swaVoid, 0.05) }
                        }
                    }
                    StoreIcon {
                        visible: heroImg.status !== Image.Ready
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.s10
                        anchors.verticalCenter: parent.verticalCenter
                        size: 120
                        path: home.hero ? home.s.iconOf(home.hero) : ""
                        glyph: home.hero ? home.s.glyphFor(home.hero) : "box"
                        opacity: 0.85
                    }
                }
                ColumnLayout {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.s7
                    width: Math.min(parent.width * 0.48, 340)
                    spacing: Theme.s3
                    AppCap { label: qsTr("Featured") }
                    RowLayout {
                        spacing: Theme.s5
                        StoreIcon { size: 44; path: home.hero ? home.s.iconOf(home.hero) : ""; glyph: home.hero ? home.s.glyphFor(home.hero) : "box" }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: home.hero ? home.hero.name : ""
                            color: Theme.swaText
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tDisplay
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: home.hero ? home.hero.summary : ""
                        color: Theme.swaTextMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        spacing: Theme.s3
                        StoreChip { text: home.hero ? home.s.srcLabel(home.hero) : ""; tone: home.hero ? home.s.srcColor(home.hero) : Theme.swaAccInk }
                        StoreChip { visible: home.hero && home.hero.category; text: home.hero ? (home.hero.category || "") : ""; tone: Theme.swaTextMuted }
                        Text {
                            renderType: Theme.textCrisp
                            text: home.hero && home.hero.instSize ? home.s.fmtBytes(home.hero.instSize) : ""
                            color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        }
                    }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        spacing: Theme.s4
                        StoreAction { store: home.s; app: home.hero; compact: false }
                        SetButton { ghost: true; text: qsTr("Details"); icon: "info"; onClicked: home.s.openDetail(home.hero) }
                    }
                }
                // dots, on their own pill so they read over any screenshot
                SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.72); SwaPool {}
                    anchors.fill: dots
                    anchors.margins: -Theme.s3
                    radius: Theme.rFull
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.72)
                    border.width: Theme.hair
                    border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.5)
                }
                Row {
                    id: dots
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.s6
                    spacing: Theme.s3
                    Repeater {
                        model: home.s ? home.s.featured.length : 0
                        delegate: Rectangle {
                            id: dot
                            required property int index
                            width: dot.index === home.heroAt ? 18 : 6; height: 6; radius: 3
                            color: dot.index === home.heroAt ? Theme.swaAccInk : Theme.soften(Theme.swaText, 0.35)
                            Behavior on width { NumberAnimation { duration: Theme.durQuick } }
                            TapHandler { onTapped: home.heroAt = dot.index }
                        }
                    }
                }
                TapHandler {
                    acceptedButtons: Qt.LeftButton
                    onTapped: function (ev) { if (ev.position.x > heroBox.width * 0.5) home.s.openDetail(home.hero); }
                }
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: home.s.appMenu(home.hero, "home") }
                Repeater {
                    model: [-1, 1]
                    delegate: Item {
                        id: ha
                        required property int modelData
                        visible: heroHov.hovered && home.s && home.s.featured.length > 1
                        width: 32; height: 32
                        y: (heroBox.height - height) / 2
                        x: ha.modelData < 0 ? heroBox.width * 0.5 - 16 : heroBox.width - width - Theme.s4
                        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaElevated, 0.85); SwaPool {} anchors.fill: parent; radius: Theme.rFull; color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaElevated, 0.85); border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.6) }
                        SetGlyph { mx: Theme.mx; anchors.centerIn: parent; name: "chev"; size: 14; color: Theme.swaText; rotation: ha.modelData < 0 ? 180 : 0 }
                        TapHandler { onTapped: { var n = home.s.featured.length; home.heroAt = (home.heroAt + ha.modelData + n) % n; } }
                    }
                }
            }

            // this computer
            Item {
                Layout.preferredWidth: 300
                Layout.fillHeight: true
                RoseFace {
                    asWell: true; roseRadius: Theme.rPlate
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaVoid, 0.34)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s6
                    spacing: Theme.s4
                    AppCap { label: qsTr("This computer") }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        SetGlyph { mx: Theme.mx; name: home.s && home.s.updError ? "warn" : home.s && home.s.shownUpdates.length ? "refresh" : "check"; size: 16
                                   color: home.s && home.s.updError ? Theme.swaWarnMi : home.s && home.s.shownUpdates.length ? Theme.swaAccInk : Theme.swaOkMi }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: !home.s ? "" : home.s.updChecking ? qsTr("Checking for updates…")
                                      : home.s.updError ? qsTr("Couldn't check for updates")
                                      : home.s.shownUpdates.length ? home.s.fmtCount(home.s.shownUpdates.length, qsTr("1 update ready"), qsTr("%1 updates ready"))
                                      : qsTr("Up to date")
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: !home.s ? "" : (home.s.updDownload > 0 ? home.s.fmtBytes(home.s.updDownload) + " · " : "")
                                      + (home.s.updError ? qsTr("last good check: %1").arg(home.s.updChecked ? home.s.fmtAgo(home.s.updChecked) : qsTr("never")) : qsTr("checked %1").arg(home.s.fmtAgo(home.s.updChecked)))
                                      + (home.s.updRestart ? " · " + qsTr("restart needed") : "")
                                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                    }
                    RowLayout {
                        spacing: Theme.s3
                        SetButton { small: true; primary: home.s && home.s.shownUpdates.length > 0; visible: home.s && home.s.shownUpdates.length > 0
                                    text: qsTr("Review"); onClicked: home.s.go("updates") }
                        SetButton { small: true; ghost: true; icon: "refresh"; text: qsTr("Check now"); enabled: home.s && !home.s.updChecking
                                    onClicked: home.s.loadUpdates(true) }
                    }
                    Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: Theme.swaSeam(Theme.aRule) }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s4
                        SetGlyph { mx: Theme.mx; name: "clock"; size: 16; color: Theme.swaTextMuted }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: home.au && home.au.present
                                      ? (home.au.enabled === "enabled" ? qsTr("Automatic updates: daily at %1").arg(home.s.calTime(home.au)) : qsTr("Automatic updates are off"))
                                      : home.au && home.au.unknown ? qsTr("Could not read the update timer")
                                      : home.au && home.au.ok ? qsTr("No automatic updates") : qsTr("Reading the update timer…")
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: !(home.au && home.au.next) ? "" : home.au.next < Date.now() / 1000 ? qsTr("Next run: %1").arg(home.s.fmtIn(home.au.next))
                                      : qsTr("Next run %1 (%2)").arg(home.s.fmtIn(home.au.next)).arg(home.s.fmtTime(home.au.next))
                                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                visible: home.lastRun !== null
                                text: home.lastRun ? qsTr("Last run %1: %2").arg(home.s.fmtAgo(home.lastRun.ts))
                                                       .arg(home.lastRun.kind === "OK" ? (home.lastRun.selfcheck === "failed" ? qsTr("updated, self-check failed") : qsTr("updated"))
                                                            : home.lastRun.kind === "SKIP" ? qsTr("skipped") : home.lastRun.kind.toLowerCase()) : ""
                                color: home.lastRun && home.lastRun.selfcheck === "failed" ? Theme.swaWarnMi : Theme.swaTextMuted
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: home.s && home.s.instLoaded ? qsTr("%1 apps · %2 packages installed").arg(home.s.installedApps).arg(home.s.installed.length) : ""
                        color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        elide: Text.ElideRight
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: home.s.go("installed") }
                    }
                }
            }
        }

        // ── collections ──────────────────────────────────────────────────
        AppCap { label: qsTr("Collections"); visible: home.s && home.s.collections.length > 0 }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            visible: home.s && home.s.collections.length > 0
            Repeater {
                model: home.s ? home.s.collections : []
                delegate: Item {
                    id: cc
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 116
                    activeFocusOnTab: true
                    // arrows move to the nearest card in that direction; a focused card is scrolled into view
                    Keys.onPressed: function (e) { e.accepted = home.s.spatialMove(cc, e.key, col, e.modifiers); }
                    onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(cc)
                    Keys.onReturnPressed: home.s.browse("collection", cc.modelData.id, cc.modelData.name)
                    CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item {
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: ccHov.hovered || cc.activeFocus; edgeInk: cc.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, ccHov.hovered ? 0.50 : 0.34)
                        border.width: Theme.hair
                        border.color: ccHov.hovered || cc.activeFocus ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: ccHov.hovered }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s5
                        spacing: Theme.s2
                        Row {
                            spacing: -6
                            Repeater {
                                model: cc.modelData.apps.slice(0, 4)
                                delegate: StoreIcon {
                                    required property var modelData
                                    size: 26
                                    path: home.s.appIndex[modelData] ? home.s.iconOf(home.s.appIndex[modelData]) : ""
                                    glyph: home.s.appIndex[modelData] ? home.s.glyphFor(home.s.appIndex[modelData]) : "box"
                                }
                            }
                        }
                        Item { Layout.preferredHeight: Theme.s2 }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: cc.modelData.name
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: cc.modelData.blurb
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: qsTr("%1 of %2 installed").arg(cc.modelData.installed).arg(cc.modelData.apps.length)
                            color: cc.modelData.installed ? Theme.swaOkMi : Theme.swaTextDim
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: ccHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: home.s.browse("collection", cc.modelData.id, cc.modelData.name) }
                    } }
                }
            }
        }

        // ── recommended ──────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            visible: home.s && home.s.recommended.length > 0
            AppCap { label: qsTr("Recommended for this computer"); Layout.fillWidth: true }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: Theme.s5
            rowSpacing: Theme.s4
            visible: home.s && home.s.recommended.length > 0
            Repeater {
                model: home.s ? home.s.recommended : []
                delegate: Item {
                    id: rc
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64
                    activeFocusOnTab: true
                    // arrows move to the nearest card in that direction; a focused card is scrolled into view
                    Keys.onPressed: function (e) { e.accepted = home.s.spatialMove(rc, e.key, col, e.modifiers); }
                    onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(rc)
                    Keys.onReturnPressed: home.s.openDetail(rc.modelData)
                    Keys.onMenuPressed: home.s.appMenu(rc.modelData, "home")
                    CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item {
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap2.pressed; hot: rcHov.hovered || rc.activeFocus; edgeInk: rc.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, rcHov.hovered ? 0.48 : 0.30)
                        border.width: Theme.hair
                        border.color: rcHov.hovered || rc.activeFocus ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rcHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        StoreIcon { size: 36; path: home.s.iconOf(rc.modelData); glyph: home.s.glyphFor(rc.modelData) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: rc.modelData.name
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
                                text: rc.modelData.why || rc.modelData.summary || ""
                                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                        StoreAction { store: home.s; app: rc.modelData }
                    }
                    HoverHandler { id: rcHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap2; onTapped: home.s.openDetail(rc.modelData) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: home.s.appMenu(rc.modelData, "home") }
                    } }
                }
            }
        }

        // ── categories ───────────────────────────────────────────────────
        AppCap { label: qsTr("Browse by category") }
        GridLayout {
            Layout.fillWidth: true
            columns: Math.max(3, Math.floor(home.innerW / 220))
            columnSpacing: Theme.s4
            rowSpacing: Theme.s4
            Repeater {
                model: home.s ? home.s.categories : []
                delegate: Item {
                    id: ct
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    activeFocusOnTab: true
                    // arrows move to the nearest card in that direction; a focused card is scrolled into view
                    Keys.onPressed: function (e) { e.accepted = home.s.spatialMove(ct, e.key, col, e.modifiers); }
                    onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(ct)
                    Keys.onReturnPressed: home.s.browse("category", ct.modelData.id, ct.modelData.name)
                    CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item {
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap3.pressed; hot: ctHov.hovered || ct.activeFocus; edgeInk: ct.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, ctHov.hovered ? 0.48 : 0.30)
                        border.width: Theme.hair
                        border.color: ctHov.hovered || ct.activeFocus ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        SetGlyph { mx: Theme.mx; name: ct.modelData.icon || "apps"; size: 16; color: Theme.swaAccInk }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: ct.modelData.name
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            text: String(ct.modelData.apps.length)
                            color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                        }
                    }
                    HoverHandler { id: ctHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap3; onTapped: home.s.browse("category", ct.modelData.id, ct.modelData.name) }
                    } }
                }
            }
        }

        // ── Arch news ────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            visible: home.s && home.s.news.length > 0
            AppCap { label: qsTr("Arch Linux news"); Layout.fillWidth: true }
            Text {
                renderType: Theme.textCrisp
                visible: home.s && home.s.newsStale
                text: qsTr("offline: showing the last copy")
                color: Theme.swaTextDim; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s5
            visible: home.s && home.s.news.length > 0
            Repeater {
                model: home.s ? home.s.news.slice(0, 3) : []
                delegate: Item {
                    id: nw
                    required property var modelData
                    readonly property bool manual: /manual intervention|action required/i.test(nw.modelData.title + " " + nw.modelData.text)
                    readonly property bool sinceUpdate: home.s.lastFullUpgrade > 0 && nw.modelData.ts > home.s.lastFullUpgrade
                    Layout.fillWidth: true
                    Layout.preferredHeight: 112
                    Layout.preferredWidth: 1
                    activeFocusOnTab: true
                    Keys.onReturnPressed: home.s.openUrl(nw.modelData.link)
                    Keys.onEnterPressed: home.s.openUrl(nw.modelData.link)
                    Keys.onMenuPressed: home.newsMenu(nw.modelData)
                    Keys.onPressed: function (e) { e.accepted = home.s.spatialMove(nw, e.key, col, e.modifiers); }
                    onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(nw)
                    CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item {
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap4.pressed; hot: nwHov.hovered; edgeInk: nw.manual ? Theme.soften(Theme.swaWarnMi, 0.6) : "transparent"
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, nwHov.hovered ? 0.48 : 0.30)
                        border.width: Theme.hair
                        border.color: nw.manual ? Theme.soften(Theme.swaWarnMi, 0.6) : (nwHov.hovered || nw.activeFocus) ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s5
                        spacing: Theme.s2
                        RowLayout {
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                text: home.s.fmtDate(nw.modelData.ts)
                                color: Theme.swaTextDim; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
                            }
                            StoreChip { visible: nw.manual; text: qsTr("Action needed"); tone: Theme.swaWarnMi }
                            StoreChip { visible: nw.sinceUpdate && !nw.manual; text: qsTr("New"); tone: Theme.swaAccInk }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: nw.modelData.title
                            color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            textFormat: Text.PlainText
                            text: nw.modelData.text
                            color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap; elide: Text.ElideRight
                            clip: true
                        }
                    }
                    HoverHandler { id: nwHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap4; onTapped: home.s.openUrl(nw.modelData.link) }
                    } }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { nw.forceActiveFocus(); home.newsMenu(nw.modelData); } }
                }
            }
        }
    }
}
