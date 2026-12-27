// SwaPlate.qml - BLACK FROM THE GLASS in the apps (sw-apps-1211): the face of an app's RoseFace plate / key / chip under
// Theme.mxBleed. The call site says `RoseFace { bare: Theme.mxBleed; SwaPlate {} ... }`: RoseFace then draws nothing itself and
// this reads its words: rest = a pool (Jet), `hot` = the pool deepens and spreads, `on` = the deepest pool (and, on a wide
// plate, the 5 px white point), `edgeInk` = a 1.5 px white ring. The 1 px press settle is RoseFace's own.
// theme_bleed false: nothing is made and RoseFace wears its own face, as before.
import QtQuick

Loader {
    id: pl
    property Item face: null
    property bool solid: false                // the one solid-white object of its surface (play, save): white, black mark
    property bool point: true                 // the chosen plate's white point (off where the caller marks the choice itself)
    property bool flat: false                 // one-surface-1212: a CELL of a grid (a calendar day), not a key: nothing at rest whatever its size
    Component.onCompleted: {
        var p = pl.parent, i = 0;
        while (p && i++ < 4) { if (p.asWell !== undefined && p.roseRadius !== undefined) { pl.face = p; return; } p = p.parent; }
    }
    anchors.fill: parent
    z: -1
    active: Theme.mxBleed && pl.face !== null && pl.face._made
    sourceComponent: MbPool {
        id: pool
        readonly property bool big: width >= 120 && height >= 64
        kind: pl.solid ? "none" : pl.face.on ? "deep" : pl.face.still && !big ? "soft" : "tile"
        radius: Math.min(pl.face.roseRadius > 0 ? pl.face.roseRadius : 8, height / 2)
        hover: pl.face.hot && !pl.face.still && !pl.solid
        focused: pl.face.edgeInk.a > 0.5
        plain: (big || pl.flat) && !pl.face.on      // one-surface-1212: a big plate is a card (a surface): nothing at rest; a key / chip / button keeps its body, a chosen plate its pool
        reading: false
        wear: big
        feather: big ? null : Theme.mbRow
        readonly property bool row: width >= 140 && height < 64
        MbDot { visible: pl.point && !pl.solid && pl.face.on && pool.width >= 28; x: pool.row ? 6 : pool.width - 11; y: pool.row ? (pool.height - 5) / 2 : 6 }
        Rectangle { visible: pl.solid; anchors.fill: parent; radius: pool.radius; antialiasing: true
            color: pl.face.pressed ? Theme.swaT15 : pl.face.hot ? Theme.swaT1 : Theme.swaW
            Behavior on color { enabled: Theme.mbHoverMs > 0; ColorAnimation { duration: Theme.mbHoverMs; easing.type: Easing.InOutQuad } } }
    }
}
