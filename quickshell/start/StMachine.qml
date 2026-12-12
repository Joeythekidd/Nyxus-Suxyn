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

// ── right: the machine, at a glance ──────────────────────
// TRK-3370 — side column card onto the widgets' stack.
// TRK-4145 — was `visible: !Theme.lookMagma` here too. Same
// lift as Daily's; see the long note at that site.
SeptSlab {
    id: stRoot
    required property var root
    required property var clock
    required property var gemCap
    required property var card
    visible: true
    Layout.fillHeight: true
    Layout.preferredWidth: 284
    level: 1
    cornerRadius: Theme.r2

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.s6
        spacing: Theme.s5

        // The clock, big, because it is the thing you look
        // at most and the panel has the room.
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            Text {
                renderType: Theme.textCrisp
                // ⚠ WAS the bare literal `"h:mm"`, which does
                // not honour the 12/24-hour setting AT ALL and
                // is not even 12-hour: Qt's `h` means 0-23
                // unless an AM/PM marker shares the string, so
                // this drew "13:47" all afternoon on a machine
                // set to 12-hour. TRK-3728 removed nine copies
                // of this mistake; this call site was missed
                // because it hardcoded the format instead of
                // branching on the pref, so a stSearch.search for the
                // branch did not find it.
                text: Qt.formatDateTime(clock.date, Prefs.timeFmt)
                color: Theme.swTx
                // The build's one time face — same change and
                // same reasoning as the Daily masthead clock.
                font.family: Theme.fTech
                font.pixelSize: Theme.tDisplay
                font.weight: Theme.wLabel
                font.letterSpacing: Theme.trackTech
                font.features: ({ "tnum": 1 })
            }
            Text {
                renderType: Theme.textCrisp
                text: Qt.formatDateTime(clock.date, "dddd d MMMM").toUpperCase()
                color: Theme.swDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Font.Medium
                font.letterSpacing: Theme.trackMicro
            }
        }

        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

        Text {
            renderType: Theme.textCrisp
            text: qsTr("THIS MACHINE")
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }

        StSystemMeters { root: card.root; card: stRoot.card; gemCap: card.gemCap; compact: false }

        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

        Text {
            renderType: Theme.textCrisp
            text: qsTr("QUICK")
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }

        // Same TogglePill as the flyout. Quiet is gone.
        StQuickToggles { root: card.root;}

        Rail { Layout.fillWidth: true; tone: 0.85; strength: 0.20; waist: 0.9 }

        // ── places ───────────────────────────────────────
        Text {
            renderType: Theme.textCrisp
            text: qsTr("PLACES")
            visible: root.places.length > 0
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: Font.Medium
            font.letterSpacing: Theme.trackMicro
        }
        GridLayout {
            Layout.fillWidth: true
            visible: root.places.length > 0
            columns: 2
            rowSpacing: Theme.s2
            columnSpacing: Theme.s3

            Repeater {
                model: root.places
                delegate: RoseFace {
                    plain: true; asRow: true; pressed: rfTap1.pressed; hot: placeHover.hovered
                    id: place
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.preferredHeight: 32
                    radius: Theme.r1
                    color: placeHover.hovered ? Theme.elevated : "transparent"
                    Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s3
                        spacing: Theme.s4
                        NyxIcon {
                            // 9d SMALL tier: glyph only, no ring, no disc
                            Layout.preferredWidth: 16; Layout.preferredHeight: 16
                            name: root.placeGlyph(place.modelData.name)
                            size: 16
                            color: placeHover.hovered ? Theme.swTx : Theme.swMuted
                            Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: place.modelData.name
                            color: placeHover.hovered ? Theme.swTx : Theme.swMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                            clip: true
                        }
                    }
                    HoverHandler { id: placeHover; cursorShape: Qt.PointingHandCursor }
                    Accessible.role: Accessible.Button
                    Accessible.name: place.modelData.name || place.modelData.path
                    Accessible.focusable: true
                    Accessible.onPressAction: root.openPath(place.modelData.path)
                    TapHandler { id: rfTap1; onTapped: root.openPath(place.modelData.path) }
                }
            }
        }

        Rail {
            Layout.fillWidth: true
            visible: root.places.length > 0
            tone: 0.85; strength: 0.20; waist: 0.9
        }

        // ── recents ──────────────────────────────────────
        // Still honest: on a machine with no XDG recents
        // this says so in one quiet line instead of hiding
        // and leaving a hole, which is what the old panel
        // did — and the hole was most of what "bla" meant.
        RowLayout {
            Layout.fillWidth: true
            Text {
                renderType: Theme.textCrisp
                text: qsTr("RECENT")
                color: Theme.swDim
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Font.Medium
                font.letterSpacing: Theme.trackMicro
            }
            Item { Layout.fillWidth: true }
            Text {
                renderType: Theme.textCrisp
                visible: root.recentFiles.length > 0
                text: qsTr("More  ›")
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("More files")
                Accessible.focusable: true
                Accessible.onPressAction: root.launch("nyxus-files")
                color: root.iceInteractive
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                TapHandler {
                    cursorShape: Qt.PointingHandCursor
                    onTapped: root.launch("nyxus-files")
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            visible: root.recentFiles.length === 0
            wrapMode: Text.WordWrap
            text: qsTr("Nothing opened yet. Files you work on will show up here.")
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
        Repeater {
            model: root.recentFiles
            delegate: RoseFace {
                plain: true; asRow: true; pressed: rfTap2.pressed; hot: recHover.hovered
                id: rec
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                radius: Theme.r1
                color: recHover.hovered ? Theme.elevated : "transparent"
                Behavior on color { ColorAnimation { duration: Theme.durQuick } }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s4
                    anchors.rightMargin: Theme.s4
                    spacing: Theme.s5
                    CrystalGem {
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        hot: recHover.hovered
                        iconName: root.iconFor(rec.modelData.name)
                    }
                    ColumnLayout {
                        spacing: 0
                        Text {
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: rec.modelData.name; color: Theme.swTx
                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                            elide: Text.ElideRight; clip: true; Layout.fillWidth: true
                        }
                        Text {
                            renderType: Theme.textCrisp
                            textFormat: Text.PlainText
                            text: rec.modelData.sub; color: Theme.swDim
                            font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                            elide: Text.ElideRight; clip: true; Layout.fillWidth: true
                        }
                    }
                }
                HoverHandler { id: recHover; cursorShape: Qt.PointingHandCursor }
                Accessible.role: Accessible.Button
                Accessible.name: rec.modelData.name || rec.modelData.path
                Accessible.focusable: true
                Accessible.onPressAction: root.openPath(rec.modelData.path)
                TapHandler { id: rfTap2; onTapped: root.openPath(rec.modelData.path) }
            }
        }

        Item { Layout.fillHeight: true }

        // The build stamp. HANDOFF § Branding: the desktop
        // says NYXUS; "Suxyn" is the edition name and lives
        // in About and the build stamp only. This is one of
        // those two places.
        Text {
            renderType: Theme.textCrisp
            text: qsTr("NYXUS  ·  SUXYN EDITION")
            color: Theme.swDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.letterSpacing: Theme.trackMicro
        }
    }
}
