// OverlapCompare - HARNESS ONLY (lane 1). Lane 1's shared pieces beside the parallel ones another
// session committed to redesign/rollout (4f0b95b), rendered in the same harness, same look:
//   SetGlyph vs GlyphIcon (small 16, disc 32, the flyout's state names), SetAppIcon vs AppPlate (app
//   tier), StartSlab vs SurfaceFloor + panelMid + CanonEdge (the glass and its edge).
// Their files are copied read-only into the harness as Ref* (RefGlyphIcon, RefAppPlate, RefCanonEdge,
// RefSurfaceFloor); their Theme tokens that Lane 1's Theme lacks are written in as their values.
import QtQuick

PreviewKit {
    id: kit
    name: "OverlapCompare - Lane 1 (left of each pair) | 4f0b95b parallel pieces (right)"
    component H: Text { renderType: Theme.textCrisp; color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tLabel; font.letterSpacing: Theme.trackLabel }
    // their flyout's name table (FlyCard.qml @ 4f0b95b glyphMap), for the state names
    readonly property var theirMap: ({ "wifi-0": "wifi", "wifi-2": "wifi", "wifi-off": "wifi", "bt-off": "bt", "dnd": "bell",
        "vol-muted": "sound", "vol-low": "sound", "mic": "sound", "mic-off": "sound", "headphones": "sound", "speaker": "sound",
        "airplane": "net", "record": "cam", "stop": "x", "pad": "grid", "eject": "up", "picker": "brush", "screen": "display",
        "profile-power-saver": "battery", "profile-balanced": "chip", "profile-performance": "bolt", "vpn": "shield", "night": "moon" })
    property var probes: []
    Rectangle { x: 0; y: 0; width: kit.sceneW; height: 560; color: Theme.surfaceBase }
    Column {
        x: 24; y: 16; spacing: 14
        H { text: "SMALL 16  ·  pairs: SetGlyph (ink textBase) | GlyphIcon default (tealGlow) | GlyphIcon in textBase" }
        Row { spacing: 22
            Repeater { model: ["minus", "wifi", "bell", "folder", "gear", "home", "lock", "search", "power", "sound", "clip", "kb"]
                Row { required property string modelData; required property int index; spacing: 6
                    SetGlyph { name: modelData; size: 16
                        Component.onCompleted: if (index === 0) kit.probes.push({ it: this, k: "A", id: "minus16", s: 16 }) }
                    RefGlyphIcon { name: modelData; size: 16 }
                    RefGlyphIcon { name: modelData; size: 16; color: Theme.textBase
                        Component.onCompleted: if (index === 0) kit.probes.push({ it: this, k: "T", id: "minus16", s: 16 }) } } } }
        H { text: "DISC 32  ·  pairs: SetGlyph (hand-drawn disc where one exists) | GlyphIcon" }
        Row { spacing: 22
            Repeater { model: ["minus", "home", "gear", "shield", "wifi", "disk", "refresh", "bt", "user", "info"]
                Row { required property string modelData; required property int index; spacing: 6
                    SetGlyph { name: modelData; size: 32
                        Component.onCompleted: if (index === 0) kit.probes.push({ it: this, k: "A", id: "minus32", s: 32 }) }
                    RefGlyphIcon { name: modelData; size: 32
                        Component.onCompleted: if (index === 0) kit.probes.push({ it: this, k: "T", id: "minus32", s: 32 }) } } } }
        H { text: "FLYOUT STATE NAMES at 16  ·  pairs: SetGlyph(name) | GlyphIcon(their glyphMap[name])" }
        Row { spacing: 18
            Repeater { model: ["wifi-0", "wifi-2", "wifi-off", "bt-off", "dnd", "vol-muted", "vol-low", "mic", "mic-off", "headphones", "speaker",
                               "airplane", "record", "stop", "pad", "eject", "picker", "screen", "profile-power-saver", "profile-balanced"]
                Row { required property string modelData; spacing: 4
                    SetGlyph { name: modelData; size: 16 }
                    RefGlyphIcon { name: kit.theirMap[modelData] || modelData; size: 16; color: Theme.textBase } } } }
        H { text: "APP TIER 40  ·  pairs: SetAppIcon (the look's icon on the look's plate) | AppPlate (teal in both looks, house glyph for known apps)" }
        Row { spacing: 22
            Repeater { model: ["nyxus-files", "nyxus-settings", "nyxus-calendar", "chromium", "thunderbird", "firefox", "audacious", "no-such-app"]
                Row { required property string modelData; spacing: 6
                    SetAppIcon { icon: modelData; name: modelData.replace("nyxus-", ""); size: 40 }
                    RefAppPlate { name: modelData; size: 40 } } } }
    }
    // the glass, over the wallpaper
    Column {
        x: 24; y: 590; spacing: 10
        H { text: "GLASS  ·  StartSlab level 1 + floor 0.90 (approved, *Fine)  |  SurfaceFloor 0.95 + panelMid 0.34 + CanonEdge (GlassEdge/MirrorEdge)" }
        Row { spacing: 40
            StartSlab { width: 420; height: 160; cornerRadius: Theme.r3; level: 1; floorOn: true; ground: Theme.elevated }
            Item { width: 420; height: 160
                RefSurfaceFloor { cornerRadius: Theme.r3 }
                Rectangle { anchors.fill: parent; radius: Theme.r3; color: Theme.soften(Theme.panelMid, 0.34) }
                RefCanonEdge { anchors.fill: parent; radius: Theme.r3 } }
            StartSlab { width: 260; height: 160; cornerRadius: Theme.r2; level: 1; floorOn: true; ground: Theme.elevated }
            Item { width: 260; height: 160
                RefSurfaceFloor { cornerRadius: Theme.r2 }
                Rectangle { anchors.fill: parent; radius: Theme.r2; color: Theme.soften(Theme.panelMid, 0.34) }
                RefCanonEdge { anchors.fill: parent; radius: Theme.r2 } }
        }
    }
    Timer { interval: 1400; running: true; onTriggered: { for (var i = 0; i < kit.probes.length; i++) { var q = kit.probes[i], p = q.it.mapToItem(kit, 0, 0);
        console.log("PV-PROBE " + q.k + " " + q.id + " " + Math.round(p.x) + " " + Math.round(p.y) + " " + q.s); } } }
    Timer { interval: 1500; running: true; onTriggered: console.log("PV-TOKEN textBase " + Theme.textBase + " surfaceBase " + Theme.surfaceBase
        + " tealGlow " + Theme.tealGlow + " plum " + Theme.plum + " look " + (Theme.lookMagma ? "magma" : "ice")) }
}
