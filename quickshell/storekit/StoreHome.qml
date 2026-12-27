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

    // ── parts (the Updates page wears the same two) ──────────────────────
    // who vouches for a package (Store.trustOf): its mark and two words, and the sentence behind them under the pointer
    component TrustBadge: Item {
        id: tb
        property var trust: null
        property bool mark: false              // the mark alone, where a row has no room for the words
        readonly property bool some: !!tb.trust && tb.trust.label.length > 0
        visible: tb.some
        implicitWidth: tb.mark ? 20 : tbRow.implicitWidth + 2 * Theme.s4
        implicitHeight: 20
        Accessible.role: Accessible.StaticText
        Accessible.name: tb.some ? tb.trust.label : ""
        Accessible.description: tb.some ? tb.trust.note : ""
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccInk, tbHov.hovered ? 0.22 : 0.12); SwaPool {}
            visible: !tb.mark
            anchors.fill: parent
            radius: Theme.rFull
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccInk, tbHov.hovered ? 0.22 : 0.12)
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccInk, 0.45)
        }
        Row {
            id: tbRow
            anchors.centerIn: parent
            spacing: Theme.s2
            SetGlyph { mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: tb.some ? tb.trust.icon : "shieldok"; size: 12; color: tb.some ? tb.trust.tone : Theme.swaTextMuted }
            Text {
                renderType: Theme.textCrisp
                visible: !tb.mark
                textFormat: Text.PlainText
                text: tb.some ? tb.trust.label : ""
                color: tbHov.hovered ? Theme.swaText : Theme.swaTextMuted
                Behavior on color { ColorAnimation { duration: Theme.durHover } }
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        HoverHandler { id: tbHov }
        KitTip { mx: Theme.mx; hovered: tbHov.hovered; text: tb.some ? (tb.mark ? tb.trust.label + ". " : "") + tb.trust.note : "" }
    }
    // a figure that is being kept up to date: a mark and a number. When it changes, its light lifts and settles once.
    component FigurePill: Item {
        id: fp
        property string icon: ""
        property string text: ""
        property color ink: Theme.swaTextMuted
        property string tip: ""
        visible: fp.text.length > 0
        implicitWidth: fpRow.implicitWidth + 2 * Theme.s4
        implicitHeight: 20
        Accessible.role: Accessible.StaticText
        Accessible.name: fp.tip.length ? fp.tip : fp.text
        property string _was: ""
        onTextChanged: { if (fp._was.length && fp.text.length && !Theme.stillMotion) fpLift.restart(); fp._was = fp.text; }
        SmoothRect { property color swaInk: Theme.swaFill(Theme.swaAccInk, 0.12); SwaPool {}
            anchors.fill: parent
            radius: Theme.rFull
            color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccInk, 0.12)
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaAccInk, 0.45)
        }
        Rectangle { id: fpWash; anchors.fill: parent; radius: height / 2; antialiasing: true; color: Theme.swaAccInk; opacity: 0 }
        NumberAnimation { id: fpLift; target: fpWash; property: "opacity"; from: 0.42; to: 0; duration: Theme.durSettle; easing.type: Easing.OutCubic }
        Row {
            id: fpRow
            anchors.centerIn: parent
            spacing: Theme.s2
            SetGlyph { visible: fp.icon.length > 0; mx: Theme.mx; anchors.verticalCenter: parent.verticalCenter; name: fp.icon.length ? fp.icon : "box"; size: 11; color: fp.ink }
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: fp.text
                color: Theme.swaText
                font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        HoverHandler { id: fpHov }
        KitTip { mx: Theme.mx; hovered: fpHov.hovered && fp.tip.length > 0; text: fp.tip }
    }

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
            Layout.preferredHeight: 236 + heroPlate.inset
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
                FocusRing { anchors.fill: parent; anchors.margins: -2; radius: Theme.r3 + 2; active: heroBox.activeFocus; z: 5 }      // T-0187: the one outline
                Layout.fillHeight: true
                HoverHandler { id: heroHov }
                AppStage.Plate { id: heroPlate; visible: Theme.mxBleed; anchors.fill: parent; lit: heroHov.hovered; title: qsTr("Featured") }          // T-0218
                RoseFace {
                    visible: !Theme.mxBleed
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
                    anchors.topMargin: Theme.hair + heroPlate.inset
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
                        Behavior on opacity { NumberAnimation { duration: Theme.durSettle; easing.type: Easing.OutCubic } }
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
                    // THE WINDOW (T-0145): with no screenshot to show, the featured app itself stands in the window: its icon large,
                    // its OWN colour as a light in the glass behind it (read from the icon, the same colour it has on every
                    // other page; an icon with no colour in it stands in the white light) and a glass shelf under it. Still.
                    Item {
                        id: showcase
                        readonly property int size: heroBox.width < 460 ? 96 : 120
                        visible: heroImg.status !== Image.Ready
                        x: Math.round(parent.width * 0.76 - width / 2)
                        y: Math.round((parent.height - showcase.size) / 2) - Theme.s3
                        width: showcase.size; height: showcase.size
                        StoreIcon {
                            id: bigIcon
                            size: showcase.size
                            path: home.hero ? home.s.iconOf(home.hero) : ""
                            glyph: home.hero ? home.s.glyphFor(home.hero) : "box"
                            glow: heroHov.hovered ? 0.50 : 0.40
                            restGlow: heroHov.hovered ? 0.24 : 0.18
                            reach: 2.9
                        }
                        // the shelf: one line of the white light, gone before it reaches the words
                        Rectangle {
                            id: shelfLine
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: showcase.size + Theme.s2
                            width: Math.round(showcase.size * 2.4); height: 1
                            opacity: heroHov.hovered ? 0.9 : 0.6
                            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0.0; color: Theme.mbA(0) }
                                GradientStop { position: 0.5; color: Theme.mbA(0.55) }
                                GradientStop { position: 1.0; color: Theme.mbA(0) }
                            }
                        }
                    }
                }
                AppStage.Hairline { visible: !Theme.mxBleed; lit: heroHov.hovered || heroBox.activeFocus; inset: Theme.r3 }
                ColumnLayout {
                    id: heroText
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.s7
                    anchors.topMargin: Theme.s7 + heroPlate.inset
                    width: Math.min(parent.width * 0.5, 380)
                    spacing: Theme.s3
                    AppCap { visible: !Theme.mxBleed; ruled: true; Layout.fillWidth: true; label: qsTr("Featured") }
                    RowLayout {
                        spacing: Theme.s5
                        // beside its name the app wears its own light only when a screenshot has the window (else the big icon does)
                        StoreIcon { size: 44; path: home.hero ? home.s.iconOf(home.hero) : ""; glyph: home.hero ? home.s.glyphFor(home.hero) : "box"
                                    glow: heroImg.status === Image.Ready ? 0.36 : 0 }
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
                        TrustBadge { trust: home.hero ? home.s.trustOf(home.hero) : null; mark: heroBox.width < 460 }
                        StoreChip { visible: heroBox.width >= 620 && !!home.hero && !!home.hero.category; text: home.hero ? (home.hero.category || "") : ""; tone: Theme.swaTextMuted }
                        FigurePill { icon: "dl"; text: home.hero && home.hero.instSize ? home.s.fmtBytes(home.hero.instSize) : ""; tip: text.length ? qsTr("%1 on disk").arg(text) : "" }
                    }
                    Item { Layout.fillHeight: true }
                    RowLayout {
                        id: heroActs
                        spacing: Theme.s4
                        StoreAction { store: home.s; app: home.hero; compact: false }
                        SetButton { id: heroDetails; ghost: true; text: qsTr("Details"); icon: "info"; onClicked: home.s.openDetail(home.hero) }
                    }
                }
                // THE SHELF (T-0145): every featured app, each a small mark in its own light; the one in the window stands
                // forward over a point of the white light. A mark is a button (it brings that app into the window); the arrow
                // keys on the banner do the same. On its own pill so it reads over any screenshot.
                // The shelf NEVER lies on the banner's buttons: it has the room from where they end (measured, so in any
                // language and any state of Install) to the banner's edge. Marks when they fit there, small marks in a
                // narrower banner, the plain dots in a narrower one still, and nothing when even those would touch a button.
                SmoothRect { property color swaInk: Theme.swaFill(Theme.swaVoid, 0.72); SwaPool {}
                    visible: dots.visible
                    anchors.fill: dots
                    anchors.margins: -Theme.s3
                    radius: Theme.rFull
                    color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaVoid, 0.72)
                    border.width: Theme.hair
                    border.color: Theme.mxBleed ? "transparent" : Theme.soften(Theme.swaSeamInk, 0.5)
                }
                Row {
                    id: dots
                    readonly property int n: home.s ? home.s.featured.length : 0
                    // from the end of the last button (and a gap) to the shelf's own margin
                    readonly property real room: heroBox.width - Theme.s6 - (heroText.x + heroActs.x + heroDetails.x + heroDetails.width) - Theme.s7
                    function span(slot, gap) { return dots.n * slot + Math.max(0, dots.n - 1) * gap; }
                    // 2 marks · 1 small marks · 0 dots · -1 no room
                    readonly property int kind: dots.span(28, Theme.s4) <= dots.room ? 2 : dots.span(20, Theme.s2) <= dots.room ? 1 : dots.span(6, Theme.s3) + 12 <= dots.room ? 0 : -1
                    visible: dots.kind >= 0
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.s6
                    spacing: dots.kind === 2 ? Theme.s4 : dots.kind === 1 ? Theme.s2 : Theme.s3
                    Repeater {
                        model: home.s ? home.s.featured : []
                        delegate: Item {
                            id: dot
                            required property int index
                            required property var modelData
                            readonly property var page: home
                            readonly property bool on: dot.page !== null && dot.index === dot.page.heroAt
                            readonly property int kind: dots.kind
                            width: dot.kind === 2 ? 28 : dot.kind === 1 ? 20 : (dot.on ? 18 : 6)
                            height: dot.kind === 2 ? 34 : dot.kind === 1 ? 26 : 6
                            Accessible.role: Accessible.Button
                            Accessible.name: String(dot.modelData.name || "")
                            Accessible.onPressAction: dot.page.heroAt = dot.index
                            StoreIcon {
                                visible: dot.kind >= 1
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: dot.on ? 0 : (dot.kind === 2 ? 3 : 2)
                                size: dot.kind === 2 ? (dot.on ? 28 : 22) : (dot.on ? 20 : 16)
                                path: dot.page?.s ? dot.page.s.iconOf(dot.modelData) : ""; glyph: dot.page?.s ? dot.page.s.glyphFor(dot.modelData) : "box"
                                glow: dot.on ? 0.40 : (dotHov.hovered ? 0.30 : 0.18)
                                opacity: dot.on || dotHov.hovered ? 1 : 0.72
                                Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                            }
                            Rectangle {
                                visible: dot.kind >= 1
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                width: dot.on ? 12 : 3; height: 2; radius: 1
                                color: dot.on ? Theme.swaW : Theme.soften(Theme.swaText, 0.35)
                                Behavior on width { NumberAnimation { duration: Theme.durQuick } }
                            }
                            // the plain dot of a narrow banner (as the banner had before the marks)
                            Rectangle {
                                visible: dot.kind === 0
                                anchors.fill: parent; radius: 3
                                color: dot.on ? Theme.swaW : Theme.soften(Theme.swaText, 0.35)
                            }
                            HoverHandler { id: dotHov; cursorShape: Qt.PointingHandCursor }
                            TapHandler { onTapped: dot.page.heroAt = dot.index }
                            KitTip { mx: Theme.mx; hovered: dotHov.hovered; text: String(dot.modelData.name || "") }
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
                AppStage.Plate { id: pcPlate; visible: Theme.mxBleed; anchors.fill: parent; lit: pcHov.hovered; title: qsTr("This computer") }
                RoseFace {
                    visible: !Theme.mxBleed
                    asWell: true; roseRadius: Theme.rPlate
                    anchors.fill: parent
                    radius: Theme.r3
                    color: Theme.soften(Theme.swaVoid, 0.34)
                    border.width: Theme.hair
                    border.color: Theme.soften(Theme.swaWashInk, Theme.aWash)
                }
                HoverHandler { id: pcHov }
                AppStage.Hairline { visible: !Theme.mxBleed; lit: pcHov.hovered; inset: Theme.r3 }
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Theme.s6
                    anchors.topMargin: Theme.s6 + pcPlate.inset
                    spacing: Theme.s4
                    AppCap { visible: !Theme.mxBleed; ruled: true; Layout.fillWidth: true; label: qsTr("This computer") }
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
                                      : home.s.shownUpdates.length ? qsTr("Updates ready")
                                      : qsTr("Up to date")
                                color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                text: !home.s ? "" : home.s.updError ? qsTr("last good check: %1").arg(home.s.updChecked ? home.s.fmtAgo(home.s.updChecked) : qsTr("never")) : qsTr("checked %1").arg(home.s.fmtAgo(home.s.updChecked))
                                color: Theme.swaTextMuted; font.family: Theme.fUi; font.pixelSize: Theme.tCaption
                                elide: Text.ElideRight
                            }
                        }
                    }
                    // how many, how much, and what it will ask for afterwards: kept up to date while the page is open
                    RowLayout {
                        visible: home.s && home.s.shownUpdates.length > 0
                        spacing: Theme.s3
                        FigurePill { icon: "refresh"; text: home.s && home.s.shownUpdates.length ? String(home.s.shownUpdates.length) : ""; ink: Theme.swaAccInk
                                     tip: home.s ? home.s.fmtCount(home.s.shownUpdates.length, qsTr("1 update ready"), qsTr("%1 updates ready")) : "" }
                        FigurePill { icon: "dl"; text: home.s && home.s.shownUpdates.length ? home.s.fmtBytes(home.s.updDownload) : ""; ink: Theme.swaAccInk; tip: text.length ? qsTr("%1 to download").arg(text) : "" }
                        FigurePill { icon: "warn"; ink: Theme.swaWarnMi; text: home.s && home.s.updRestart > 0 ? qsTr("restart needed") : "" }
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
        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Collections"); visible: home.s && home.s.collections.length > 0 }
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
                    Layout.preferredHeight: Theme.mxBleed ? 132 : 116          // the frame's own room (T-0218)
                    activeFocusOnTab: true
                    // arrows move to the nearest card in that direction; a focused card is scrolled into view
                    Keys.onPressed: function (e) { e.accepted = home.s.spatialMove(cc, e.key, col, e.modifiers); }
                    onActiveFocusChanged: if (activeFocus) home.s.ensureVisible(cc)
                    Keys.onReturnPressed: home.s.browse("collection", cc.modelData.id, cc.modelData.name)
                    CardLoader { anchors.fill: parent; pace: cardPace; sourceComponent: Item {
                    id: ccBody
                    readonly property bool awake: ccHov.hovered || cc.activeFocus
                    BoardFrame { anchors.fill: parent; lit: ccBody.awake }
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap1.pressed; hot: ccBody.awake; edgeInk: cc.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, ccHov.hovered ? 0.50 : 0.34)
                        border.width: Theme.hair
                        border.color: ccBody.awake ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: ccHov.hovered }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Theme.s5
                        spacing: Theme.s2
                        Row {
                            spacing: -2
                            Repeater {
                                model: cc.modelData.apps.slice(0, 4)
                                delegate: StoreIcon {
                                    id: ci
                                    required property var modelData
                                    readonly property var a: home?.s?.appIndex[ci.modelData] || null       // `home` goes first when the page closes
                                    size: 30
                                    glow: 0.26
                                    path: ci.a ? home.s.iconOf(ci.a) : ""
                                    glyph: ci.a ? home.s.glyphFor(ci.a) : "box"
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
            AppCap { ruled: true; label: qsTr("Recommended for this computer"); Layout.fillWidth: true }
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
                    id: rcIn
                    readonly property bool lit: rcHov.hovered || rc.activeFocus
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap2.pressed; hot: rcIn.lit; edgeInk: rc.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, rcHov.hovered ? 0.48 : 0.30)
                        border.width: Theme.hair
                        border.color: rcIn.lit ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    HoverWash { visible: !Theme.rose; anchors.fill: parent; radius: Theme.r2; hovered: rcHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        StoreIcon { size: 40; glow: rcIn.lit ? 0.40 : 0.30; reach: 2.6; path: home.s.iconOf(rc.modelData); glyph: home.s.glyphFor(rc.modelData) }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Text {
                                    renderType: Theme.textCrisp
                                    textFormat: Text.PlainText
                                    text: rc.modelData.name
                                    color: Theme.swaText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                    Layout.maximumWidth: implicitWidth + 1
                                    Layout.fillWidth: true
                                }
                                TrustBadge { trust: home.s.trustOf(rc.modelData); mark: true }
                                Item { Layout.fillWidth: true }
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
        AppCap { ruled: true; Layout.fillWidth: true; label: qsTr("Browse by category") }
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
                    id: ctIn
                    readonly property bool lit: ctHov.hovered || ct.activeFocus
                    RoseFace { bare: Theme.mxBleed; SwaPlate {}
                        roseRadius: Theme.rPlate; pressed: rfTap3.pressed; hot: ctIn.lit; edgeInk: ct.activeFocus ? Theme.swaRingInk : "transparent"; edgeInkW: Theme.focusW
                        anchors.fill: parent; radius: Theme.r2
                        color: Theme.soften(Theme.swaVoid, ctHov.hovered ? 0.48 : 0.30)
                        border.width: Theme.hair
                        border.color: ctIn.lit ? Theme.soften(Theme.swaSeamInk, Theme.aFocus) : Theme.soften(Theme.swaWashInk, Theme.aWash)
                    }
                    // the light comes up from the icon's side and runs out before the count; it rises and sinks, it never jumps
                    Rectangle {
                        anchors.fill: parent; anchors.margins: Theme.s2
                        radius: height / 2; antialiasing: true
                        opacity: ctIn.lit ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.InOutQuad } }
                        gradient: Gradient { orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.soften(Theme.swaAccInk, 0.16) }
                            GradientStop { position: 0.75; color: Theme.soften(Theme.swaAccInk, 0) } }
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        scale: rfTap3.pressed ? 0.98 : 1
                        Behavior on scale { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                        SetGlyph { mx: Theme.mx; name: ct.modelData.icon || "apps"; size: 16; color: Theme.swaAccInk
                            scale: ctIn.lit ? 1.15 : 1
                            Behavior on scale { NumberAnimation { duration: Theme.durQuick; easing.type: Easing.OutCubic } } }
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
                            color: ctIn.lit ? Theme.swaText : Theme.swaTextDim
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                            font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption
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
            AppCap { ruled: true; ruleFade: false; label: qsTr("Arch Linux news"); Layout.fillWidth: true }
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
