// SwaSlab.qml - BLACK FROM THE GLASS in the apps (sw-apps-1211): a card or a bar INSIDE an app window. The window (and every
// sheet that floats over it) stays the one glass recipe, StartSlab; what lies IN it has no edge of its own:
//   Theme.mxBleed      a feathered pool ("tile" = Jet body, "deep" = Onyx reading bed, "none" = nothing: its controls are the pools)
//   theme_bleed false  the same StartSlab as before, pixel for pixel
import QtQuick

Item {
    id: sl
    property int cornerRadius: Theme.r2
    property int level: 1
    property bool lifted: false
    property bool floorOn: false
    property real floorAlpha: 0.98
    property color ground: Theme.keepElevated
    property string kind: "tile"
    property bool hover: false
    Loader {
        anchors.fill: parent
        active: !Theme.mxBleed
        sourceComponent: StartSlab { cornerRadius: sl.cornerRadius; level: sl.level; lifted: sl.lifted; floorOn: sl.floorOn; floorAlpha: sl.floorAlpha; ground: sl.ground }
    }
    Loader {
        anchors.fill: parent
        active: Theme.mxBleed && sl.kind !== "none"
        // one-surface-1212: a card or a bar INSIDE an app window is a surface inside a panel: on the one-surface glass it is not
        // drawn at rest (`plain`), so the app window is ONE sheet with its content printed on it; hover / lifted still answer.
        sourceComponent: MbPool { kind: sl.kind; plain: true; radius: sl.cornerRadius; reading: false; hover: sl.hover || sl.lifted }
    }
}
