pragma ComponentBehavior: Bound
// MediaCover: one cover in the Media app (T-0258), whole and with square corners, as a sleeve lies on a table. Light falls on
// it from the upper left, so its shadow falls to the lower right. A song without a cover gets a drawn sleeve with its own
// title on it (ML.sleeveSvg). An artist's picture is round.
//
// A wall holds some fifty of these and moves: so there is no mask, no layer and no blur in a square one. MediaArt stays what
// the widgets and the dialogs use.
import QtQuick
import QtQuick.Effects
import "MediaLib.js" as ML

Item {
    id: cov
    property string art: ""
    property string title: ""
    property string artist: ""
    property var four: []                     // a playlist or a mix: the first four different covers in it, as one sleeve
    readonly property bool quarters: cov.four.length >= 4
    property bool round: false
    property real shade: 0                    // 0..1: how far back it stands
    property real lift: 1                     // the shadow under it; 0 = none
    property bool words: cov.width >= 84      // is there room for a title on a drawn sleeve?
    property bool hold: false                 // the old cover stays up until the new one is there (one cover that changes, not a wall)
    readonly property bool ready: img.implicitWidth > 0 && (img.status === Image.Ready || (cov.hold && img.status === Image.Loading && !cov._late))
    readonly property bool bare: cov.art === "" || img.status === Image.Error || (cov._late && !cov.ready)
    property bool _late: false
    Timer { interval: 400; running: img.status === Image.Loading; onTriggered: cov._late = true; onRunningChanged: if (running) cov._late = false }

    SoftShadow {
        visible: cov.lift > 0
        x: Math.round(cov.width * 0.018 * cov.lift); y: Math.round(cov.width * 0.036 * cov.lift)
        width: cov.width; height: cov.height
        radius: cov.round ? cov.width / 2 : 2
        blur: Math.min(46, 6 + cov.width * 0.07) * cov.lift
        color: Theme.soften(Theme.swaOnyx, 0.85)
    }
    Item {
        id: face
        anchors.fill: parent
        visible: !cov.round
        Rectangle { anchors.fill: parent; color: Theme.swaOnyx }
        Image {                               // the drawn sleeve: also behind a cover that is not square, so no bare strips stand beside it
            anchors.fill: parent
            visible: !cov.quarters && cov.bare || (cov.ready && Math.abs(img.implicitWidth - img.implicitHeight) > 2)
            source: visible ? ML.sleeveUrl(cov.title + "\u2022" + cov.artist) : ""
            sourceSize: Qt.size(cov._px, cov._px)
            asynchronous: true
        }
        Image {
            id: img
            anchors.fill: parent
            visible: cov.ready
            source: cov.quarters ? "" : ML.coverUrl(cov.art)
            sourceSize: Qt.size(cov._px, cov._px)
            fillMode: cov.round ? Image.PreserveAspectCrop : Image.PreserveAspectFit
            asynchronous: true
            retainWhileLoading: cov.hold
        }
        Grid {
            anchors.fill: parent
            visible: cov.quarters
            columns: 2
            Repeater {
                model: cov.quarters ? cov.four.slice(0, 4) : []
                Image {
                    required property var modelData
                    width: cov.width / 2; height: cov.height / 2
                    source: ML.coverUrl(modelData)
                    sourceSize: Qt.size(Math.ceil(cov._px / 2), Math.ceil(cov._px / 2))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }
        }
        Item {
            anchors.fill: parent
            visible: cov.bare && cov.words && !cov.round && !cov.quarters
            Rectangle {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                height: parent.height * 0.66
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.soften(Theme.swaOnyx, 0) }
                    GradientStop { position: 1; color: Theme.soften(Theme.swaOnyx, 0.88) }
                }
            }
            Column {
                anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                anchors.margins: Math.round(cov.width * 0.075)
                spacing: Math.round(cov.width * 0.02)
                Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: cov.title
                    color: Theme.swaW
                    font.family: Theme.fUiTitle; font.weight: Font.Light; font.pixelSize: Math.max(12, Math.round(cov.width * 0.108))
                    wrapMode: Text.Wrap; maximumLineCount: 3; elide: Text.ElideRight; lineHeight: 0.98
                    renderType: Theme.textCrisp
                }
                Text {
                    width: parent.width
                    visible: cov.artist.length > 0
                    textFormat: Text.PlainText
                    text: cov.artist
                    color: Theme.swaT2
                    font.family: Theme.fUi; font.pixelSize: Math.max(10, Math.round(cov.width * 0.056))
                    elide: Text.ElideRight
                    renderType: Theme.textCrisp
                }
            }
        }
        // the light on the board: one bright edge at the left and the top, a little dark at the right
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.soften(Theme.swaW, 0.16) }
                GradientStop { position: 0.014; color: Theme.soften(Theme.swaW, 0.03) }
                GradientStop { position: 0.5; color: Theme.soften(Theme.swaW, 0) }
                GradientStop { position: 1; color: Theme.soften(Theme.swaOnyx, 0.18) }
            }
        }
        Rectangle { width: parent.width; height: 1; color: Theme.soften(Theme.swaW, 0.28) }
    }
    readonly property int _px: Math.max(64, Math.ceil(Math.max(cov.width, cov.height) * Theme.dpr))

    // round: the one case that needs a mask (a texture from the start, so the effect never keeps "no mask": MediaArt, PRP-0141)
    Loader {
        anchors.fill: parent
        active: cov.round
        sourceComponent: Item {
            id: rnd
            Rectangle { id: plate; anchors.fill: parent; radius: width / 2; visible: false }
            ShaderEffectSource { id: plateTex; sourceItem: plate; visible: false }
            MultiEffect { anchors.fill: parent; visible: cov.ready; source: img; maskEnabled: true; maskSource: plateTex; maskThresholdMin: 0.5; maskSpreadAtMin: 0.4 }
            // no picture: the first letter on the glass, as a name badge
            Rectangle {
                anchors.fill: parent
                visible: !cov.ready
                radius: width / 2
                antialiasing: true
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.rdArtFace }
                    GradientStop { position: 1; color: Theme.rdArtFloor }
                }
                Text {
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: cov.bare ? cov.initial : ""
                    color: Theme.swaT2
                    font.family: Theme.fUiTitle; font.weight: Font.Light; font.pixelSize: Math.round(cov.width * 0.36)
                    renderType: Theme.textCrisp
                }
            }
            Rectangle { anchors.fill: parent; radius: width / 2; antialiasing: true; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.swaW, 0.26) }
        }
    }
    readonly property string initial: {
        var t = String(cov.title).replace(/^[\d\s._\-–—()\[\]]+/, "");
        return (t.length ? t : String(cov.title)).charAt(0).toUpperCase();
    }
    Rectangle { anchors.fill: parent; visible: cov.shade > 0; radius: cov.round ? width / 2 : 0; color: Theme.swaOnyx; opacity: cov.shade }
}
