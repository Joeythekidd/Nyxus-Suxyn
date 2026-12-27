pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "PhotosWorld.js" as World

// The top of the Info panel in Photos: when the picture was taken (in words), where (the town, the country
// and a small offline map with the spot), a caption you can write, the favourite heart, the albums it is in,
// and how it relates to its edits (an edited copy links back to its original and the other way round).
// Below it the window puts ViewerInfo: the file, the camera, the exposure and the histogram.
// T-0218: on the black glass the spot is drawn in the wine of the Places map and edged like it; the map, the albums and the
// way to add one are buttons (Tab, Enter or Space).
Item {
    id: pi

    required property var lib
    property var info: ({})                // photos-io.py info
    property string path: ""
    property string fallbackTaken: ""      // EXIF text when the picture is not in the library index
    signal openOriginal(string path)
    signal openAlbum(int id, string name)
    signal favouriteToggled()
    signal addToAlbum(var item)

    implicitHeight: col.implicitHeight
    readonly property bool located: pi.info.lat !== undefined && pi.info.lat !== null
    readonly property var dn: [qsTr("Sunday"), qsTr("Monday"), qsTr("Tuesday"), qsTr("Wednesday"), qsTr("Thursday"), qsTr("Friday"), qsTr("Saturday")]
    readonly property var mn: [qsTr("January"), qsTr("February"), qsTr("March"), qsTr("April"), qsTr("May"), qsTr("June"),
                               qsTr("July"), qsTr("August"), qsTr("September"), qsTr("October"), qsTr("November"), qsTr("December")]
    readonly property string dayText: {
        if (!pi.info.taken) return pi.fallbackTaken;
        var d = new Date(pi.info.taken * 1000);
        return pi.dn[d.getDay()] + ", " + d.getDate() + " " + pi.mn[d.getMonth()] + " " + d.getFullYear();
    }
    readonly property string timeText: {
        if (!pi.info.taken) return "";
        var d = new Date(pi.info.taken * 1000);
        return Qt.formatTime(d, Prefs.timeFmt);   // follows the 12/24-hour setting (m-43)
    }

    ColumnLayout {
        id: col
        width: parent.width
        spacing: Theme.s3

        // ── when ──
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    textFormat: Text.PlainText
                    text: pi.dayText
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    visible: text.length > 0
                    textFormat: Text.PlainText
                    text: pi.timeText + (pi.info.cam ? "  ·  " + pi.info.cam : "")
                    color: Theme.swaTextSoft
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
            PhotosBtn {
                visible: pi.info.indexed === true
                icon: "heart"
                warm: true
                on: !!pi.info.fav
                tip: pi.info.fav ? qsTr("Remove from Favourites (.)") : qsTr("Add to Favourites (.)")
                onTapped: pi.favouriteToggled()
            }
        }

        // ── where ──
        Item {
            id: spot
            visible: pi.located
            Layout.fillWidth: true
            Layout.preferredHeight: 118
            // `section`: photos-io.py knows a place as a part of "places" (asked for "place" it answered with the whole library)
            function act() { pi.lib.open("place", { section: "places", place: pi.info.place, country: pi.info.country }); }
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: spotName.text
            Accessible.focusable: true
            Accessible.onPressAction: spot.act()
            Keys.onPressed: function (e) {
                if (e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter && e.key !== Qt.Key_Space) return;
                spot.act();
                e.accepted = true;
            }
            clip: true
            RoseFace {
                bare: Theme.mxBleed          // the line round the spot is its one outline
                asWell: true; roseRadius: Theme.rPlate
                anchors.fill: parent
                radius: Theme.r2
                color: Theme.soften(Theme.swaVoid, 0.6)
                border.width: Theme.hair
                border.color: Theme.soften(Theme.swaSeamInk, Theme.aRule)
            }
            Item {
                id: mini
                readonly property real zm: 1.6
                readonly property real px: (pi.info.lon + 180) * 10
                readonly property real py: (90 - pi.info.lat) * 10
                x: parent.width / 2 - mini.px * mini.zm
                y: parent.height / 2 - mini.py * mini.zm
                width: World.W; height: World.H
                transformOrigin: Item.TopLeft
                scale: mini.zm
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Theme.mxBleed ? Theme.soften(Theme.meterWine, 0.34) : Theme.soften(Theme.swaAccFill, 0.18)
                        strokeColor: Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.boardLineA) : Theme.soften(Theme.swaAccFill, 0.45)
                        strokeWidth: 0.8
                        fillRule: ShapePath.WindingFill
                        PathSvg { path: World.LAND }
                    }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 14; height: 14; radius: 7
                color: Theme.swaAccInk
                border.width: 2
                border.color: Theme.mxBleed ? "transparent" : Theme.swaTextValue
            }
            Rectangle {
                anchors.centerIn: parent
                width: 34; height: 34; radius: 17
                color: "transparent"
                border.width: 1
                border.color: Theme.mxBleed ? Theme.swaRing(Theme.soften(Theme.swaAccFill, 0.5)) : Theme.soften(Theme.swaAccFill, 0.5)
            }
            // the picture of a place, edged by the frame's own line
            Rectangle {
                visible: Theme.mxBleed
                anchors.fill: parent
                color: "transparent"
                border.width: Theme.hair
                border.color: Theme.soften(spotH.hovered || spot.activeFocus ? Theme.wineGraph : Theme.wineLine, Theme.boardLineA)
            }
            FocusRing { anchors.fill: parent; anchors.margins: Theme.focusRingGap; active: spot.activeFocus; radius: 0 }
            TapHandler { onTapped: spot.act() }
            HoverHandler { id: spotH; cursorShape: Qt.PointingHandCursor }
        }
        Text {
            id: spotName
            visible: pi.located
            Layout.fillWidth: true
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: (pi.info.place || "") + (pi.info.country ? ", " + pi.info.country : "")
                  + "   " + Number(pi.info.lat).toFixed(4) + ", " + Number(pi.info.lon).toFixed(4)
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }

        // ── caption ──
        AppField {
            id: cap
            visible: pi.info.indexed === true
            Layout.fillWidth: true
            hint: qsTr("Add a caption")
            text: pi.info.descr || ""
            onAccepted: { pi.lib.describe(pi.path, cap.text); }
        }

        // ── albums ──
        Flow {
            visible: pi.info.indexed === true
            Layout.fillWidth: true
            spacing: Theme.s2
            Repeater {
                model: pi.info.albums || []
                delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                    plain: true; roseRadius: height / 2; small: true; pressed: rfTap1.pressed; hot: chipH.hovered
                    id: chip
                    required property var modelData
                    activeFocusOnTab: true
                    Accessible.role: Accessible.Button
                    Accessible.name: chip.modelData.name
                    Accessible.focusable: true
                    Accessible.onPressAction: pi.openAlbum(chip.modelData.id, chip.modelData.name)
                    Keys.onPressed: function (e) {
                        if (e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter && e.key !== Qt.Key_Space) return;
                        pi.openAlbum(chip.modelData.id, chip.modelData.name);
                        e.accepted = true;
                    }
                    FocusRing { anchors.fill: parent; active: chip.activeFocus; radius: height / 2 }
                    width: chipRow.implicitWidth + 2 * Theme.s3
                    height: 26; radius: 13
                    color: chipH.hovered ? Theme.soften(Theme.swaAccFill, 0.22) : Theme.soften(Theme.swaWashInk, 0.07)
                    Row {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: Theme.s2
                        SetGlyph { mx: Theme.mx; name: "layers"; size: 12; color: Theme.swaTextSoft; anchors.verticalCenter: parent.verticalCenter }
                        Text { textFormat: Text.PlainText; text: chip.modelData.name; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                    }
                    HoverHandler { id: chipH; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap1; onTapped: pi.openAlbum(chip.modelData.id, chip.modelData.name) }
                }
            }
            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                plain: true; roseRadius: height / 2; small: true; pressed: rfTap2.pressed; hot: addH.hovered
                id: addChip
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Add to album")
                Accessible.focusable: true
                Accessible.onPressAction: pi.addToAlbum(addChip)
                Keys.onPressed: function (e) {
                    if (e.key !== Qt.Key_Return && e.key !== Qt.Key_Enter && e.key !== Qt.Key_Space) return;
                    pi.addToAlbum(addChip);
                    e.accepted = true;
                }
                FocusRing { anchors.fill: parent; active: addChip.activeFocus; radius: height / 2 }
                width: addRow.implicitWidth + 2 * Theme.s3
                height: 26; radius: 13
                color: "transparent"
                border.width: 1
                border.color: Theme.soften(Theme.swaAccFill, addH.hovered ? 0.9 : 0.45)
                Row {
                    id: addRow
                    anchors.centerIn: parent
                    spacing: Theme.s2
                    SetGlyph { mx: Theme.mx; name: "plus"; size: 12; color: Theme.swaAccInk; anchors.verticalCenter: parent.verticalCenter }
                    Text { text: qsTr("Add to album"); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp }
                }
                HoverHandler { id: addH; cursorShape: Qt.PointingHandCursor }
                TapHandler { id: rfTap2; onTapped: pi.addToAlbum(addChip) }
            }
        }

        // ── edits ──
        Text {
            visible: (pi.info.orig || "").length > 0
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.StyledText
            text: qsTr("An edited copy of <b>%1</b>").arg(String(pi.info.orig || "").split("/").pop().replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;"))   // plaintext-ok: the file name is escaped (Q-039f D1)
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }
        AppGhost {
            visible: (pi.info.orig || "").length > 0
            icon: "undo"
            mark: qsTr("Open the original")
            onTapped: pi.openOriginal(pi.info.orig)
        }
        Text {
            visible: (pi.info.copies || []).length > 0
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: (pi.info.copies || []).length === 1 ? qsTr("1 edited copy was made from this picture.")
                                                     : qsTr("%1 edited copies were made from this picture.").arg((pi.info.copies || []).length)
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }
        Rectangle { visible: !Theme.mxBleed; Layout.fillWidth: true; Layout.topMargin: Theme.s2; height: 1; color: Theme.swaSeam(Theme.aRule) }     // black glass: the next name brings its own rule
    }
}
