// Nyxus Suxyn - BarFiveLayer: the bar body as EXACTLY the card the desktop widgets (Weather / Calendar / Notes) wear (r3, 2026-12-06).
// It IS WidgetColumn.qml's `Glass` (StartSlab { cornerRadius: Theme.r2; seam: true }, NO floor: "a widget only ever has wallpaper
// behind it"), the same component the Start menu and the flyout stand on: Pane panelMid, swell ramp, GlassEdge body 0 / wash 0 /
// edging 0.85, MirrorEdge 10 / 0.46, the 1 px seam, and PaneFine's own plum bloom along the foot. Nothing is re-drawn here.
// Plus ONE layer under it: SkyBehind, exactly as MediaCrest.qml places it (anchors.fill, live, screen-aligned paneScreenX/Y,
// screenW/H, radius = the glass corner radius). It goes in StartSlab's own `floorData` slot (between floor and paint).
// The bar's living paint (BarSeam's Swirl) is CONTENT: BarSeam re-parents it into `dock` (StartSlab's content layer, above all
// five glass layers, the way a widget's face sits on its card). Used only when `bar_five_layer` = "on".
import QtQuick

StartSlab {
    id: slab
    property real paneScreenY: 0
    property int screenW: 1920
    property int screenH: 1080
    readonly property alias dock: dockItem

    cornerRadius: Theme.r2
    seam: true
    floorOn: false

    floorData: [
        SkyBehind {
            anchors.fill: parent
            live: true
            paneScreenX: 0
            paneScreenY: slab.paneScreenY
            screenW: slab.screenW
            screenH: slab.screenH
            radius: Theme.r2
        }
    ]

    Item { id: dockItem; anchors.fill: parent }
}
