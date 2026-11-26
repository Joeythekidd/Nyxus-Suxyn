pragma ComponentBehavior: Bound
// Nyxus Suxyn — a Settings FACE: the labelled fact / note / toggle plate that a
// Settings page puts between its rows. v2 instrument look (2026-11-25).
//
// It was an ice-glass stone drawn on a Canvas (14 px round corners, 1.2 px
// seam, swirl on hover). v2 draws it as the family's NOTE / BANNER plate:
//   * SetEtch plate, cut 8 at TL/BR, one device-pixel edge (quiet by default,
//     lit when `selected`, brighter on hover when `interactive`);
//   * a caps mono kicker (fNum 600 10, +0.16 em), the reading as a numeral
//     (SetNum 20) or a status stamp (cut 4, caps), the caption in fUi 14, the
//     detail in fUi 12; `fillPct` is a SetPips bar;
//   * `attention` = a 4 px square lit pip at the leading edge, no ground, no
//     ring; `selected` = the lit edge + hot wash + a lit tick on the left;
//     keyboard focus = a 2-hair ring outside a 2-hair gap (two states, two
//     shapes, as before: area/edge for ON, contour for focus).
//   * full width in its Column (12 px in from the slab edge, 8 px between): it lines up with the rows.
//
// API unchanged: kicker, reading, readingTint, caption, detail, fillPct,
// selected, attention, interactive, compact, hovered, activated(),
// paintIgnite()/paintWake() (kept as no-op signals for old connections).
import QtQuick
import QtQuick.Layouts

Item {
    id: face

    property string kicker: ""
    property string reading: ""
    // optional SEMANTIC ink for the reading only (success / danger); transparent = not set
    property color readingTint: "transparent"
    property string caption: ""
    property string detail: ""
    property real fillPct: -1
    property bool selected: false
    property bool attention: false
    property bool interactive: false
    property bool compact: false
    property bool hovered: false

    signal activated()
    signal paintIgnite()
    signal paintWake()

    Layout.fillWidth: true
    Layout.leftMargin: Theme.s5
    Layout.rightMargin: Theme.s5
    Layout.topMargin: Theme.s4
    Layout.bottomMargin: Theme.s4
    implicitWidth: 160

    readonly property bool grounded: face.selected
    readonly property bool ringed: face.interactive && face.activeFocus
    readonly property bool pipped: face.attention
    readonly property bool _numeric: /^[0-9][0-9.,:%\s\/×x]*$/.test(face.reading)
    readonly property color _tone: face.readingTint.a > 0 ? face.readingTint : FaceKit.instLit

    // the height is the content's, floored to the family's row rhythm (40 / 56) and snapped to 4
    readonly property real _faceH: Theme.up4(Math.max(face.compact ? 40 : 56,
                                                      Math.ceil(col.implicitHeight) + 2 * Theme.s5))
    implicitHeight: face._faceH
    Layout.preferredHeight: face._faceH

    activeFocusOnTab: face.interactive
    Accessible.role: face.interactive ? Accessible.Button : Accessible.StaticText
    Accessible.checkable: face.interactive
    Accessible.checked: face.grounded
    Accessible.name: {
        var bits = [face.kicker, face.reading, face.caption, face.detail]
                    .filter(function (s) { return s && s !== ""; });
        return bits.join(" · ");
    }

    // focus ring: 2-hair gap + 2-hair ring outside the cut
    SetEtch {
        anchors.fill: parent
        anchors.margins: -(Theme.hair * 4)
        cut: 8 + Theme.hair * 4
        visible: face.ringed
        edge: FaceKit.instFocus
        edgeWidth: Theme.hair * 2
        fill: "transparent"
        hi: "transparent"; lip: "transparent"
    }

    SetEtch {
        anchors.fill: parent
        cut: 8
        fill: face.grounded ? FaceKit.instWashHot
              : face.interactive ? (face.hovered ? FaceKit.instWash : Qt.rgba(0, 0, 0, 0.20))
              : FaceKit.instWash
        edge: face.grounded ? FaceKit.instLit
              : face.hovered ? FaceKit.instLine : FaceKit.instLineSoft
        hi: "transparent"; lip: "transparent"
    }

    // selected: the lit tick on the leading edge
    Rectangle {
        visible: face.grounded
        x: 0; y: Theme.px(12)
        width: Theme.hair * 2; height: 16
        color: FaceKit.instLit
    }
    // attention: a 4 px square lit pip
    Rectangle {
        visible: face.pipped && !face.grounded
        x: Theme.s4; y: Theme.s4
        width: Theme.px(4); height: Theme.px(4)
        color: FaceKit.instLit
    }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.leftMargin: Theme.s6
        anchors.rightMargin: Theme.s6
        anchors.topMargin: Theme.s5
        anchors.bottomMargin: Theme.s5
        spacing: Theme.s4

        Text {
            visible: face.kicker !== ""
            Layout.fillWidth: true
            text: face.kicker.toUpperCase()
            color: FaceKit.instDim
            font.family: FaceKit.fNum
            font.pixelSize: Theme.instTLabel
            font.weight: Font.DemiBold
            font.letterSpacing: 0.16 * Theme.instTLabel
            renderType: Theme.textRender
            elide: Text.ElideRight
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.s5

            // the reading: a numeral, or a status stamp for words
            SetNum {
                visible: face.reading !== "" && face._numeric
                Layout.alignment: Qt.AlignVCenter
                text: face.reading
                size: Theme.instTRead
                weight: Font.Bold
                lineHeight: 24
                color: face._tone
            }
            Item {
                visible: face.reading !== "" && !face._numeric
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: Theme.up4(stamp.implicitWidth + 2 * Theme.s4)
                implicitHeight: Theme.instPillH
                SetEtch {
                    anchors.fill: parent
                    cut: 4
                    fill: FaceKit.a(face._tone, 0.09)
                    edge: FaceKit.a(face._tone, 0.46)
                    hi: "transparent"; lip: "transparent"
                }
                Text {
                    id: stamp
                    anchors.centerIn: parent
                    text: face.reading.toUpperCase()
                    color: face._tone
                    font.family: FaceKit.fNum
                    font.pixelSize: Theme.instTLabel
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.12 * Theme.instTLabel
                    renderType: Theme.textRender
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: Theme.s2

                Text {
                    visible: face.caption !== ""
                    Layout.fillWidth: true
                    text: face.caption
                    color: FaceKit.text
                    font.family: Theme.fUi
                    font.pixelSize: Theme.instTBody
                    renderType: Theme.textRender
                    wrapMode: Text.WordWrap
                    maximumLineCount: face.compact ? 2 : 3
                    elide: Text.ElideRight
                }
                Text {
                    visible: face.detail !== ""
                    Layout.fillWidth: true
                    text: face.detail
                    color: face.grounded ? FaceKit.instMuted : FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.instTCap
                    renderType: Theme.textRender
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
        }

        SetPips {
            visible: face.fillPct >= 0
            Layout.fillWidth: true
            frac: Math.max(0, Math.min(100, face.fillPct)) / 100
            hot: face.fillPct >= 80
        }
    }

    HoverHandler {
        enabled: face.interactive
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: {
            face.hovered = hovered;
            if (hovered)
                face.paintWake();
        }
    }

    TapHandler {
        enabled: face.interactive
        onTapped: {
            face.forceActiveFocus();
            face.activated();
            face.paintWake();
            face.paintIgnite();
        }
    }

    Keys.onReturnPressed: function (e) {
        if (face.interactive) {
            face.activated();
            e.accepted = true;
        }
    }
    Keys.onSpacePressed: function (e) {
        if (face.interactive) {
            face.activated();
            e.accepted = true;
        }
    }
}
