// Nyxus Suxyn — WHITE APP ICONS (one-surface-1212; the owner 12-12). Other programs ship icons in their own colours
// (orange, blue, green), the one thing on the black glass the look does not own. With the Appearance switch
// "White app icons" on (settings `icons_white`, Theme.whiteIcons; OFF by default) every such icon is drawn through
// this one effect: its colour is taken out and it is lifted towards white, shape and detail kept.
// Use: Image { ...; layer.enabled: Theme.whiteIcons; layer.effect: IconWhiten {} }
// The NYXUS apps' own icons are already in the look and are not passed through it.
import QtQuick
import QtQuick.Effects

MultiEffect {
    saturation: -1.0
    brightness: Theme.iconWhitenLift
    contrast: Theme.iconWhitenContrast
}
