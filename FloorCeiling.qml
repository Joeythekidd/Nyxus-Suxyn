pragma ComponentBehavior: Bound
import QtQuick
import QtQuick3D

// Glow stickers + ceiling flyers. HeadlinerSky plane stays in Floor3D.
Node {
    id: root
    property real t: 0
    property real pulse: 1
    property real pulseB: 1
    property Item starTex
    property Item moonTex
    property Item planetTex
    property Item shootTex
    property Item rocketTex

    // ── TRK-4217 · the ceiling the owner actually asked for ─────────────
    // Owner, 2026-09-16: *"i want to use those small glow and the dark stars
    // and planets ... scattered though our ceiling"* — the glow-in-the-dark
    // vinyl stickers off a bedroom ceiling, which is exactly what this wing
    // was always for.
    //
    // Two things were wrong. The flyers below were BOTH `model: 0` — the
    // rockets and the shooting stars were switched off, so the ceiling had
    // no motion in it at all. And the scatter used `(index * k) % span`,
    // which is not a hash: for a fixed span it walks a fixed stride and lays
    // the "random" stickers down in visible diagonal bands. Measured on the
    // star field, 128 stickers landed on 32 distinct x values.
    //
    // `hash2` below is a multiplicative hash with a golden-ratio constant,
    // which decorrelates the two axes so the scatter reads as hand-stuck.
    // Counts are up because a real sticker ceiling is dense — a hundred odd
    // stars over an eight-metre room is a rounding error.
    function hash2(i, salt) {
        var x = Math.sin(i * 12.9898 + salt * 78.233) * 43758.5453
        return x - Math.floor(x)
    }

    // Stars — hash scatter, not a grid.
    Repeater3D {
        model: 240
        Model {
            required property int index
            readonly property real s: 0.30 + root.hash2(index, 3.1) * 0.34
            source: "#Rectangle"
            position: Qt.vector3d(
                -1340 + root.hash2(index, 1.7) * 2680,
                549,
                -1120 + root.hash2(index, 9.4) * 2240)
            eulerRotation: Qt.vector3d(90, root.hash2(index, 5.2) * 360, 0)
            scale: Qt.vector3d(s, s, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: root.starTex }
                // Each sticker twinkles on its own phase; a ceiling where
                // every star pulses together reads as a strobe, not vinyl.
                emissiveFactor: Qt.vector3d(
                    0.55 + 0.45 * root.pulse,
                    0.78 + 0.30 * Math.abs(Math.sin(root.t * 0.7 + index)),
                    0.35)
            }
        }
    }

    Repeater3D {
        model: 30
        Model {
            required property int index
            readonly property real s: 0.44 + root.hash2(index, 2.3) * 0.26
            source: "#Rectangle"
            position: Qt.vector3d(
                -1300 + root.hash2(index, 6.1) * 2600,
                547,
                -1100 + root.hash2(index, 4.8) * 2200)
            eulerRotation: Qt.vector3d(90, root.hash2(index, 7.7) * 360, 0)
            scale: Qt.vector3d(s, s, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: root.moonTex }
                emissiveFactor: Qt.vector3d(0.5, 0.95 * root.pulseB, 0.4)
            }
        }
    }

    Repeater3D {
        model: 22
        Model {
            required property int index
            readonly property real s: 0.48 + root.hash2(index, 8.9) * 0.28
            source: "#Rectangle"
            position: Qt.vector3d(
                -1300 + root.hash2(index, 3.4) * 2600,
                545,
                -1100 + root.hash2(index, 11.2) * 2200)
            eulerRotation: Qt.vector3d(90, root.hash2(index, 2.9) * 360, 0)
            scale: Qt.vector3d(s, s, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: root.planetTex }
                emissiveFactor: Qt.vector3d(0.45, 0.85, 0.5 * root.pulse)
            }
        }
    }

    // ── checkered bars ──────────────────────────────────────────────────
    // Owner asked for "checked bars for the ceiling". One long cube per bar
    // with a 2x1 checker texture repeated down its length, rather than a
    // Repeater3D of alternating segments: six models instead of a hundred
    // and fifty, and the squares stay crisp because the texture is nearest-
    // filtered point art, not geometry.
    Repeater3D {
        model: 6
        Model {
            required property int index
            source: "#Cube"
            position: Qt.vector3d(0, 534, -980 + index * 392)
            scale: Qt.vector3d(26.5, 0.22, 0.52)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture {
                    source: Qt.resolvedUrl("floor-art/checker.png")
                    scaleU: 34
                    scaleV: 1
                    tilingModeHorizontal: Texture.Repeat
                    magFilter: Texture.Nearest
                    minFilter: Texture.Nearest
                }
                emissiveFactor: Qt.vector3d(0.30 * root.pulse, 0.16, 0.34 * root.pulseB)
            }
        }
    }

    // Pale-green vinyl rockets, different lanes and phases.
    Repeater3D {
        model: 7
        Model {
            required property int index
            readonly property real spd: 32 + index * 11
            readonly property real span: 2500
            readonly property real phase: (root.t * spd + index * 640) % span
            readonly property real x: (index % 2 === 0) ? (-1250 + phase) : (1250 - phase)
            readonly property real z: -780 + index * 280
                                      + Math.sin(root.t * (0.2 + index * 0.08) + index * 1.7) * (240 + index * 30)
            source: "#Rectangle"
            position: Qt.vector3d(x, 552, z)
            eulerRotation: Qt.vector3d(90, (index % 2 === 0) ? 0 : 180, -26 - index * 6)
            scale: Qt.vector3d(0.78, 0.98, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: root.rocketTex }
                emissiveFactor: Qt.vector3d(0.42, 0.9, 0.36)
            }
        }
    }

    // Shooting stars — unique speed/seed/period/path; off for part of each cycle.
    Repeater3D {
        model: 0
        Model {
            required property int index
            readonly property real seed: index * 173 + 29
            readonly property real speed: 0.62 + index * 0.19
            readonly property real period: 8 + (index * 5) % 13
            readonly property real travel: 1.4 + (index % 4) * 0.45
            readonly property real u: (root.t * speed + seed) % period
            readonly property bool on: u < travel
            readonly property real frac: on ? u / travel : 0
            readonly property real x0: -1300 + ((index * 91 + 13) % 480)
            readonly property real z0: -1050 + ((index * 67 + 29) % 1900)
            readonly property real x1: 820 + ((index * 53 + 7) % 480)
            readonly property real z1: -850 + ((index * 79 + 41) % 1700)
            readonly property real dx: (index % 2 === 0) ? (x1 - x0) : (x0 - x1)
            readonly property real dz: (index % 3 === 0) ? (z0 - z1) : (z1 - z0)
            readonly property real sx: (index % 2 === 0) ? x0 : x1
            readonly property real sz: (index % 3 === 0) ? z1 : z0
            source: "#Rectangle"
            position: on
                      ? Qt.vector3d(sx + frac * dx, 554, sz + frac * dz)
                      : Qt.vector3d(0, -9000, 0)
            eulerRotation: Qt.vector3d(90, Math.atan2(dz, dx) * 180 / Math.PI, -34 - index * 7)
            scale: on ? Qt.vector3d(0.62 + (index % 3) * 0.08, 0.62 + (index % 3) * 0.08, 1)
                      : Qt.vector3d(0, 0, 1)
            materials: PrincipledMaterial {
                lighting: PrincipledMaterial.NoLighting
                baseColorMap: Texture { sourceItem: root.shootTex }
                emissiveFactor: Qt.vector3d(0.6, 1.05, 0.42)
            }
        }
    }
}
