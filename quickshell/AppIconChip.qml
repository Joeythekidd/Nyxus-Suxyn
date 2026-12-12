// AppIconChip.qml: an APP's icon on the flat IconChip, resolved by AppIconRule. Used by the Start menu (StartCard
// AppIcon) and the bar tiles (BarInlay), [barart-1206]: the same art, plate and accent in both places.
//   AppIconChip { icon: "nyxus-files"; name: "Files"; size: Theme.s10 }
//   AppIconChip { icon: ""; glyph: "folder" }   // no icon at all: the house glyph (SetIcons name)
// Anything IconChip takes (inset, hot, pressed, ...) is reachable through `chip`.
import QtQuick

Item {
    id: ai
    property bool matte: false
    property string icon: ""
    property string name: ""
    property string glyph: ""        // used only while `icon` is empty
    property int size: Theme.s10
    property int inset: Theme.s2
    property bool hot: false
    readonly property alias rule: rule
    width: size; height: size
    AppIconRule { id: rule; icon: ai.icon }
    IconChip { mx: Theme.mx
        matte: ai.matte
        anchors.fill: parent
        size: ai.size
        inset: ai.inset
        source: rule.src
        ownPlate: rule.ownPlate
        glyph: (ai.icon === "" || rule.src === "") ? ai.glyph : ""   // no art (no icon, or a name no theme draws): the house glyph if the caller gave one, else the initial
        name: ai.name
        tone: rule.tone
        hot: ai.hot
        onLoadFailed: rule.dead = true
    }
}
