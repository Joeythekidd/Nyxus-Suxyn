pragma ComponentBehavior: Bound
// Nyxus Suxyn — the bar seam's frame cache (Q-002d, 2026-12-05): a presented frame that shows nothing new
// costs one quad.
//
// WHY: the bar fog steps on its window's own frames (Swirl § THE VSYNC CADENCE): at 165 Hz one step every two
// frames, so every other frame the seam window presents carries the same picture as the one before it. Qt
// still drew that frame from scratch: every glass layer, tile, glyph and blur in the window, ~100 draws, ~82
// times a second, for a picture that had not changed (fence census + A/B: most of the seam's cost while the
// fog runs).
//
// HOW: this turns the window's content item into an item layer. Qt renders the window's scene into that
// texture only when something in the scene has changed, and the window itself draws the texture as one quad.
// On a frame with nothing new the texture is not re-rendered, so the frame costs the one quad. On a frame
// with a new fog step (or a hover, a reveal, anything) the scene is rendered exactly as before, into the
// texture, with the same draws in the same order with the same blending, and then shown through one
// source-over quad onto the window's cleared, transparent surface, which leaves the same pixels (measured:
// the Q-002d hand-back). No layer of the look is removed, merged or re-ordered (decision #20).
//
// Declared as a child of the BarSeam window where shell.qml creates it, so BarSeam.qml itself is untouched.
// Off when Living paint is off (nothing repeats then) and at a fractional display scale (a texture drawn at a
// fractional scale would be resampled): in both cases the window draws exactly as it did before.
import QtQuick

Item {
    id: fc
    property bool on: true
    readonly property Item host: parent                 // the window's content item
    readonly property bool active: on && host !== null && Prefs.swirlEnabled
                                   && Theme.dpr === Math.round(Theme.dpr)
                                   && host.width > 0 && host.height > 0
    Binding {
        target: fc.host ? fc.host.layer : null
        property: "textureSize"
        value: fc.host ? Theme.texSize(fc.host.width, fc.host.height) : Qt.size(1, 1)
        when: fc.active
    }
    Binding {
        target: fc.host ? fc.host.layer : null
        property: "enabled"
        value: true
        when: fc.active
    }
}
