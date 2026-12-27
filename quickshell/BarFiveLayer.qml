// Nyxus Suxyn - BarFiveLayer: the bar body as EXACTLY the card the desktop widgets (Weather / Calendar / Notes) wear (r3, 2026-12-06).
// It IS WidgetColumn.qml's `Glass` (StartSlab { cornerRadius: Theme.r2; seam: true }, NO floor: "a widget only ever has wallpaper
// behind it"), the same component the Start menu and the flyout stand on: Pane panelMid, swell ramp, GlassEdge body 0 / wash 0 /
// edging 0.85, MirrorEdge 10 / 0.46, the 1 px seam, and PaneFine's own plum bloom along the foot. Nothing is re-drawn here.
// Nothing else: no SkyBehind (the widget cards have none; the bar's glass is in a Bottom-layer window like theirs).
// The bar's living paint (BarSeam's Swirl) is CONTENT: BarSeam re-parents it into `dock` (StartSlab's content layer, above all
// five glass layers, the way a widget's face sits on its card). Used only when `bar_five_layer` = "on".
import QtQuick

StartSlab {
    rich: false   // richglass-1212: the bar keeps its own glass until the owner has seen it in the new tone
    id: slab
    readonly property alias dock: dockItem

    cornerRadius: Theme.r2
    seam: true
    floorOn: false

    // the owner 12-06 3:46 PM: "my swirls need to stay inside the bottom bar". The paint keeps the open-top renderer (the one that
    // shows on this card) but is cut at the card, so nothing rises over the wallpaper.
    Item { id: dockItem; anchors.fill: parent; clip: true }
}
