import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell.Wayland
import Quickshell.Hyprland

// ── left: pinned, chips, grid ────────────────────────────
ColumnLayout {
    id: stRoot
    required property var root
    required property var stSearch
    Layout.fillHeight: true
    // TRK-2910. NEITHER column filled: 668 + s8 (24) + 284 =
    // 976, which was exactly the old inner width, so the row
    // happened to be full — and any change to the frame, or a
    // screen where `swellWidth` clamps to `availW`, left the
    // slack sitting dead at the right edge (a RowLayout hands
    // spare width only to items that ask for it, and nothing
    // here did). The app column asks now, so it absorbs the
    // frame's +24 → **668 → 692** at 1040, and it is what
    // gives way instead of the vitals pane when the card is
    // clamped narrower than 1040.
    Layout.fillWidth: true
    Layout.preferredWidth: 668
    spacing: Theme.s5

    // ── PINNED · the tier the page was missing ───────────
    // Six big tiles. Hidden entirely while searching, because
    // during a stSearch.search the only thing on the page that matters
    // is the result list, and a fixed row above it is noise
    // between you and what you asked for.
    Text {
        renderType: Theme.textCrisp
        text: qsTr("PINNED")
        visible: !root.searching
        color: Theme.textDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tMicro
        font.weight: Font.Medium
        font.letterSpacing: Theme.trackMicro
    }
    RowLayout {
        Layout.fillWidth: true
        visible: !root.searching
        spacing: Theme.s4

        Repeater {
            model: root.pinnedApps
            delegate: Item {
                id: hero
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredHeight: 92

                // Light under the tile, not a shadow behind
                // it (§4.3). This is the Pool doing on a page
                // exactly what it does under a dock icon.
                Pool {
                    anchors.bottom: parent.bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    height: 30
                    tone: root.icePrimary
                    focusRatio: 0.5
                    strength: heroHover.hovered ? 0.85 : 0
                }

                StGlassChip {
                    Accessible.role: Accessible.Button
                    Accessible.name: hero.modelData.name
                    Accessible.focusable: true
                    Accessible.onPressAction: root.launch(hero.modelData.exec)
                    anchors.fill: parent
                    anchors.bottomMargin: 6
                    focusLevel: heroHover.hovered ? 1.0 : 0.22
                    edging: 0.85

                    transform: Translate {
                        y: heroHover.hovered ? -3 : 0
                        Behavior on y {
                            NumberAnimation {
                                duration: Theme.durQuick
                                easing.type: Easing.Bezier
                                easing.bezierCurve: Theme.curveRise
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: Theme.s3

                        Item {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 40
                            Layout.preferredHeight: 40
                            CrystalGem {
                                id: heroIcon
                                anchors.fill: parent
                                hot: heroHover.hovered
                                iconName: hero.modelData.icon
                            }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: hero.width - Theme.s5
                            text: hero.modelData.name
                            color: heroHover.hovered ? Theme.text : Theme.textMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            font.weight: Font.Medium
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideRight
                            clip: true
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                    }

                    HoverHandler { id: heroHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: root.launch(hero.modelData.exec) }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        onTapped: function (eventPoint) {
                            root.openAppContext(hero, hero.modelData, eventPoint.position);
                        }
                    }
                }
            }
        }
    }

    Rail {
        Layout.fillWidth: true
        Layout.topMargin: Theme.s2
        visible: !root.searching
        tone: 0.3
        strength: 0.22
        waist: 0.9
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3

        Repeater {
            model: root.categories
            delegate: Rectangle {
                Accessible.role: Accessible.Button
                Accessible.name: String(chip.modelData.label)
                Accessible.focusable: true
                Accessible.onPressAction: { root.activeCat = chip.modelData.key; root.query = ""; stSearch.search.text = ""; }
                id: chip
                required property var modelData
                readonly property bool on: root.activeCat === chip.modelData.key
                                           && !root.searching
                implicitWidth: chipText.implicitWidth + Theme.s7
                implicitHeight: 26
                radius: Theme.rFull
                // 2026-08-09: the active chip goes SOLID rose
                // (THE RATION — a control in its taken state is
                // chrome, not glass). The washed sweep2 pill
                // read as "nothing changed" on hardware.
                color: chip.on ? Theme.soften(root.icePrimary, 0.28)
                     : (chipHover.hovered ? Theme.elevated : "transparent")
                border.width: 1
                border.color: chip.on ? root.icePrimary
                                      : Theme.soften(Theme.text, 0.09)
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                Behavior on border.color { ColorAnimation { duration: Theme.durQuick } }

                Text {
                    renderType: Theme.textCrisp
                    id: chipText
                    anchors.centerIn: parent
                    text: chip.modelData.label
                    color: chip.on ? Theme.text : Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    font.weight: Font.Medium
                    font.letterSpacing: Theme.trackMicro
                }
                HoverHandler { id: chipHover; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        root.activeCat = chip.modelData.key;
                        root.query = "";
                        stSearch.search.text = "";
                    }
                }
            }
        }
        Item { Layout.fillWidth: true }
        Text {
            Accessible.role: Accessible.Link
            Accessible.name: qsTr("All apps")
            Accessible.focusable: true
            Accessible.onPressAction: { root.activeCat = "all"; root.query = ""; stSearch.search.text = ""; }
            renderType: Theme.textCrisp
            text: qsTr("All apps  ›")
            color: root.iceInteractive
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            TapHandler {
                cursorShape: Qt.PointingHandCursor
                onTapped: {
                    root.activeCat = "all";
                    root.query = "";
                    stSearch.search.text = "";
                }
            }
        }
    }

    // ── the grid ─────────────────────────────────────────
    // One plate per app, icon drawn like the dock: the real
    // theme artwork at Theme.dockIcon, rasterised at the
    // drawn size, with the packaged Reflection under it.
    // Sweep colorization is gone — that made Start a second
    // icon family next to the bar.
    // B-F8: a virtualised GridView (was GridLayout + Repeater: every keystroke rebuilt every tile).
    // Same tiles, same look; only the visible rows (plus a screenful of cache) exist as items.
    GridView {
        id: gridScroll
        ScrollRail { flick: gridScroll }   // WIP-332
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 400
        // seven columns when they fit (92 px tiles), fewer on a narrow card; the cell takes the slack
        readonly property int cols: Math.max(1, Math.min(7, Math.floor((width - Theme.s6) / 92)))
        cellWidth: Math.floor((width - Theme.s6) / cols)
        // a settings page / file result is a taller tile (100) than an app (86)
        readonly property bool tall: {
            const a = root.filteredApps;
            for (var i = 0; i < a.length; i++)
                if (a[i].kind === "settings" || a[i].kind === "file") return true;
            return false;
        }
        cellHeight: (tall ? 100 : 86) + Theme.s5
        // Q-037 D10: only the Classic card shows this grid. Under Daily it is never on screen, but a bound model
        // still built a tile (and loaded an icon) for every match on every keystroke: 300+ ms of nothing on screen
        // when Start opened with a query. Daily gives it no rows.
        model: root.daily ? [] : root.filteredApps

        // Tells you there is more below without a scrollbar,
        // and stops the last visible row being sliced in half
        // by the clip — which is what the panel did before
        // and which reads as a rendering fault rather than as
        // "scroll for more". Fixed to the viewport, not the
        // content, so it stays at the bottom edge while you
        // scroll, and it goes away once you reach the end.
        Rectangle {
            y: gridScroll.contentY + gridScroll.height - height
            width: gridScroll.width
            height: 54
            z: 5
            visible: gridScroll.contentHeight > gridScroll.height + 4
            opacity: Math.min(1, Math.max(0,
                (gridScroll.contentHeight - gridScroll.height - gridScroll.contentY) / 40))
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.shelfNone }
                GradientStop { position: 1.0; color: Theme.soften(Theme.void_, 0.92) }
            }
        }


        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            width: gridScroll.cellWidth
            height: gridScroll.cellHeight
            Item {
            id: tile
            readonly property var modelData: cell.modelData
            readonly property int index: cell.index
            anchors.horizontalCenter: parent.horizontalCenter
            Accessible.role: Accessible.Button
            Accessible.name: tile.modelData.name
            Accessible.description: tile.modelData.kind === "settings" ? qsTr("Settings page") : (tile.modelData.kind === "file" ? qsTr("File") : "")
            Accessible.onPressAction: root.launch(tile.modelData.exec)
            // 92, not 96: the label is the widest thing in a cell, so it, not the 56 px plate,
            // sets the column width.
            width: 92
            height: (tile.modelData.kind === "settings" || tile.modelData.kind === "file") ? 100 : 86

            Pool {
                anchors.bottom: parent.bottom
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width
                height: 22
                tone: root.icePrimary
                focusRatio: 0.6
                strength: appHover.hovered ? 0.7 : 0
            }

            Item {
                id: plate
                anchors.horizontalCenter: parent.horizontalCenter
                y: appHover.hovered ? -2 : 0
                width: 56
                height: 56
                property real lookX: 0
                property real lookY: 0
                Behavior on y {
                    NumberAnimation {
                        duration: Theme.durQuick
                        easing.type: Easing.Bezier
                        easing.bezierCurve: Theme.curveRise
                    }
                }
                HoverHandler {
                    onPointChanged: {
                        if (!hovered || plate.width < 1)
                            return;
                        plate.lookX = (point.position.x / plate.width) * 2 - 1;
                        plate.lookY = (point.position.y / plate.height) * 2 - 1;
                    }
                    onHoveredChanged: {
                        if (!hovered) {
                            plate.lookX = 0;
                            plate.lookY = 0;
                        }
                    }
                }
                CrystalGem {
                    anchors.fill: parent
                    hot: appHover.hovered
                    on: appHover.hovered
                    tint: root.iceHairline
                    lookX: plate.lookX
                    lookY: plate.lookY
                    iconName: tile.modelData.icon
                }
            }

            Text {
                renderType: Theme.textCrisp
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: plate.bottom
                anchors.topMargin: Theme.s3
                width: parent.width - Theme.s2
                text: tile.modelData.name
                color: appHover.hovered ? Theme.text : Theme.textMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                clip: true
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }
            }
            Text {
                renderType: Theme.textCrisp
                visible: tile.modelData.kind === "settings"
                      || tile.modelData.kind === "file"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: plate.bottom
                anchors.topMargin: Theme.s3 + Theme.tCaption + 2
                text: tile.modelData.kind === "settings" ? qsTr("PAGE")
                    : tile.modelData.kind === "file" ? "FILE" : ""
                color: Theme.textDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.letterSpacing: Theme.trackMicro
            }

            HoverHandler { id: appHover; cursorShape: Qt.PointingHandCursor }
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onTapped: root.launch(tile.modelData.exec)
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: function (eventPoint) {
                    if (tile.modelData.kind === "file")
                        root.openFileContext(tile,
                                             root.filePathFromExec(tile.modelData.exec),
                                             eventPoint.position,
                                             tile.modelData.name);
                    else
                        root.openAppContext(tile, tile.modelData, eventPoint.position);
                }
            }
            }
        }
    }

    // Search that finds nothing has to say so. Without this
    // the grid simply emptied and the page looked broken.
    Text {
        renderType: Theme.textCrisp
        Layout.fillWidth: true
        Layout.bottomMargin: Theme.s6
        visible: root.searching && root.filteredApps.length === 0
        text: "Nothing matches “" + root.query.trim() + "”.  Press Enter to stSearch.search everything installed."
        color: Theme.textDim
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
        wrapMode: Text.WordWrap
    }
}
