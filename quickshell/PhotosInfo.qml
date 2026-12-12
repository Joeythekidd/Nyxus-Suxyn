pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "PhotosWorld.js" as World

// The top of the Info panel in Photos: when the picture was taken (in words), where (the town, the country
// and a small offline map with the spot), a caption you can write, the favourite heart, the albums it is in,
// and how it relates to its edits (an edited copy links back to its original and the other way round).
// Below it the window puts ViewerInfo: the file, the camera, the exposure and the histogram.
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
                    text: pi.dayText
                    color: Theme.swaTextValue
                    font.family: Theme.fUiTitle
                    font.pixelSize: Theme.tHead
                    font.weight: Font.DemiBold
                    renderType: Theme.textCrisp
                }
                Text {
                    visible: text.length > 0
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
            visible: pi.located
            Layout.fillWidth: true
            Layout.preferredHeight: 118
            clip: true
            RoseFace {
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
                        fillColor: Theme.soften(Theme.swaAccFill, 0.18)
                        strokeColor: Theme.soften(Theme.swaAccFill, 0.45)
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
            TapHandler { onTapped: pi.lib.open("place", { place: pi.info.place, country: pi.info.country }) }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
        Text {
            visible: pi.located
            Layout.fillWidth: true
            elide: Text.ElideRight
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
            text: (pi.info.copies || []).length === 1 ? qsTr("1 edited copy was made from this picture.")
                                                     : qsTr("%1 edited copies were made from this picture.").arg((pi.info.copies || []).length)
            color: Theme.swaTextSoft
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption + 1
            renderType: Theme.textCrisp
        }
        Rectangle { Layout.fillWidth: true; Layout.topMargin: Theme.s2; height: 1; color: Theme.swaSeam(Theme.aRule) }
    }
}
