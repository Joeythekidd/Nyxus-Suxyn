pragma Singleton
// greetbleed/Theme.qml - the login screen's OWN copy of the "black from the glass" values (sw-lock-1211). The Mb kit files in
// this folder are byte-for-byte the shell's (MbPool, MbGlass, MbT, MbDot, MbHot, MbBar); they ask `Theme` for these and
// nothing else, so the kit works here whatever age the shell files installed beside the greeter are.
// Values = the shell's Theme.qml mb block. When the shell's kit changes, copy its Mb files and these values here.
import QtQuick

QtObject {
    readonly property color mbK0:          mbOnyx
    readonly property color mbK1:          mbJet
    readonly property color mbK2:          mbJet
    readonly property color mbTrk:         mbJet
    readonly property color mbW:           "#FFFFFF"
    readonly property color mbT1:          "#F5F2F4"
    readonly property color mbT2:          "#E2DCE0"
    readonly property color mbT3:          "#C6BEC3"
    readonly property var   mbTile:        [14, 6, 0.90]
    readonly property var   mbDeepF:       [18, 8, 0.92]
    readonly property var   mbDish:        [12, 5, 1.00]
    readonly property var   mbSoft:        [10, 4, 0.85]
    readonly property var   mbChip:        [6, 2, 1.00]
    readonly property var   mbHover:       [20, 10, 0.95]
    readonly property var   mbRow:         [8, 3, 1.00]
    readonly property var   mbWearDepth:   [0, 0.42, 0.56, 0.70]
    readonly property var   mbWearCut:     [9, 2.05, 1.85, 1.65]
    readonly property var   mbWearBase:    [0, 0.05, 0.15, 0.32]
    readonly property var   mbWearEdge:    [1, 0.50, 0.42, 0.32]
    readonly property int   mbWearPad:     30
    readonly property real  mbBlurK:       1.1
    readonly property real  mbSpreadK:     0.09
    readonly property var   mbBarFade:     [0.08, 0.45]
    readonly property real  mbFadeAt:      0.55
    readonly property bool   mbGlass:   true
    readonly property color mbOnyx:        "#050407"
    readonly property color mbJet:         "#0E0C11"
    readonly property real  mbGlassLip:    16
    readonly property real  mbGlassThick:  13
    readonly property real  mbGlassVeil:   0.40
    readonly property real  mbGlassRecess: 0.40
    readonly property real  mbGlassMelt:   3
    readonly property color mbGlassFloor:  mbOnyx
    readonly property vector2d mbGlassShift: Qt.vector2d(-3, 0)
    readonly property int    mbWear:    2
    readonly property int    mbHoverMs: 300
    readonly property real   typeScale: 1
    readonly property string fUi:       "Inter"
    readonly property int    textCrisp: Text.NativeRendering
    function typePx(px) { return Math.max(1, Math.round(px)); }
    function mbA(a) { return Qt.rgba(1, 1, 1, a); }
}
