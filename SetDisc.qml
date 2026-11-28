// Nyxus Suxyn — SetDisc: the Settings icon (redesign build phase, 2026-11-28).
//
// One 32 px (rows) or 22 px (the index) DISC of the house family: dark ground, the rose-to-cyan
// ring, a white outline glyph. Grammar 9b ("one family, no exceptions") and 9d (above 20 px the
// full disc). Where the approved renders name a drawn disc - one of the redrawn icons in
// st-icons/ or one of the NYXUS-Dark discs - that file is used. Everything else gets the same disc
// generated around the house glyph (SetIcons.js), so no row is ever left with a letter, a bare
// glyph or an icon from another family.
//   disc   a drawn disc by name ("network-wireless", "security-high")  - optional
//   glyph  the house glyph it is drawn around when there is no drawn disc ("wifi", "shield")
import QtQuick
import Quickshell
import "SetIcons.js" as SetIcons

Item {
    id: d
    property string disc: ""
    property string glyph: "gear"
    property int size: 32
    width: size; height: size
    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
    readonly property string drawnName: d.disc !== "" ? d.disc : (SetIcons.GLYPH_DISC[d.glyph] || "")
    readonly property string src: {
        if (d.drawnName !== "") {
            if (SetIcons.isDrawn(d.drawnName))
                return Qt.resolvedUrl("st-icons/" + d.drawnName + ".svg");
            // only a disc the house theme draws itself: a name it does not have would be answered
            // by an inherited theme with an icon from another family (SetIcons.HOUSE)
            if (SetIcons.isHouse(d.drawnName) && !d.houseMissing)
                return SetIcons.houseFile(d.drawnName);
        }
        return SetIcons.discUrl(d.glyph);
    }
    // a machine whose theme lacks the file falls back to the generated disc, once
    property bool houseMissing: false
    Image {
        anchors.fill: parent
        source: d.src
        onStatusChanged: if (status === Image.Error && !d.houseMissing) d.houseMissing = true
        sourceSize: Qt.size(Math.round(d.size * d.dpr), Math.round(d.size * d.dpr))
        fillMode: Image.PreserveAspectFit
        smooth: true; mipmap: true
        asynchronous: false
    }
}
