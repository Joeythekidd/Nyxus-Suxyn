// copied unchanged from the round-2 verifier (verify2-work/scenes), to re-run its cases at the new head
// V2FA - VERIFIER L1 ROUND 2 HARNESS ONLY. Every Font Awesome code point the FA table maps or a page passes: the
// font's own glyph (Theme.fIcon, from the font file, for comparison only) beside SetGlyph of SetIcons.faGlyph() at 16
// and 32, the cmap name under it. "(unmapped)" = the table has no entry (a SetButton then draws no icon).
import QtQuick
import "SetIcons.js" as SetIcons
Item {
    id: k
    width: 1600; height: 1040
    readonly property var cps: [["002b","plus"],["f002","magnifying-glass"],["f009","table-cells-large"],["f00c","check"],["f00d","xmark"],["f011","power-off"],["f013","gear"],["f015","house"],["f017","clock"],["f01e","arrow-rotate-right"],["f021","arrows-rotate"],["f028","volume-high"],["f02e","bookmark"],["f030","camera"],["f031","font"],["f03d","video"],["f03e","image"],["f040","pencil"],["f04b","play"],["f04d","stop"],["f052","eject"],["f05a","circle-info"],["f05e","ban"],["f062","arrow-up"],["f063","arrow-down"],["f067","plus"],["f06e","eye"],["f070","eye-slash"],["f071","triangle-exclamation"],["f072","plane"],["f07b","folder"],["f07c","folder-open"],["f084","key"],["f0a0","hard-drive"],["f0ac","globe"],["f0b0","filter"],["f0c3","flask"],["f0c5","copy"],["f0c7","floppy-disk"],["f0e7","bolt"],["f0e8","sitemap"],["f108","desktop"],["f109","laptop"],["f119","face-frown"],["f11c","keyboard"],["f120","terminal"],["f130","microphone"],["f133","calendar"],["f135","rocket"],["f15b","file"],["f15c","file-lines"],["f17c","linux (brands)"],["f186","moon"],["f1ab","language"],["f1b2","cube"],["f1b3","cubes"],["f1c0","database"],["f1da","clock-rotate-left"],["f1e6","plug"],["f1eb","wifi"],["f1f6","bell-slash"],["f1f8","trash"],["f1fc","paintbrush"],["f200","chart-pie"],["f21e","heart-pulse"],["f233","server"],["f234","user-plus"],["f240","battery-full"],["f26c","tv"],["f2db","microchip"],["f2dc","snowflake"],["f2ea","rotate-left"],["f2ed","trash-can"],["f2f1","rotate"],["f2f9","rotate-right"],["f3c5","location-dot"],["f3ed","shield-halved"],["f3fd","gauge-high"],["f466","box"],["f503","user-minus"],["f505","user-shield"],["f519","tower-broadcast"],["f538","memory"],["f53f","palette"],["f56d","file-arrow-down"],["f56f","file-import"],["f624","gauge"],["f6ff","network-wired"],["f796","ethernet"]]
    Rectangle { anchors.fill: parent; color: Theme.surfaceBase }
    Grid {
        x: 8; y: 8; columns: 9; columnSpacing: 4; rowSpacing: 4
        Repeater {
            model: k.cps
            Item {
                id: c
                required property var modelData
                readonly property string ch: String.fromCharCode(parseInt(modelData[0], 16))
                readonly property string g: SetIcons.faGlyph(ch)
                width: 172; height: 98
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.textDim, Theme.aRim) }
                Text { renderType: Theme.textCrisp; x: 8; y: 8; text: c.ch; color: Theme.textMuted; font.family: c.modelData[1].indexOf("brands") >= 0 ? "Font Awesome 7 Brands" : Theme.fIcon; font.pixelSize: 30 }
                SetGlyph { x: 60; y: 16; visible: c.g !== ""; name: c.g !== "" ? c.g : "gear"; size: 16 }
                SetGlyph { x: 90; y: 8; visible: c.g !== ""; name: c.g !== "" ? c.g : "gear"; size: 32 }
                Text { renderType: Theme.textCrisp; x: 6; y: 50; width: 160; text: c.modelData[0] + " " + c.modelData[1]; color: Theme.textBase; font.pixelSize: Theme.typePx(11); elide: Text.ElideRight }
                Text { renderType: Theme.textCrisp; x: 6; y: 68; width: 160; text: "→ " + (c.g !== "" ? c.g : "(unmapped)"); color: c.g !== "" ? Theme.textMuted : Theme.danger; font.pixelSize: Theme.typePx(11); elide: Text.ElideRight }
            }
        }
    }
}
