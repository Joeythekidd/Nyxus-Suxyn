pragma ComponentBehavior: Bound
// Nyxus Suxyn — THE PASSWORD TRACK. Random letters instead of dots.
//
// ── THE SECURITY PROPERTY, WHICH IS THE WHOLE POINT ──────────────────────────
// Each keystroke lands as its own glyph, and the glyph is drawn AT RANDOM. It is
// NEVER derived from the character typed. That is not a detail — deriving it
// would paint a substitution cipher of the owner's password on a screen that is,
// by definition, visible to whoever is standing in the room, and stable across
// attempts. Random glyphs leak exactly what dots leak: the LENGTH. Nothing else.
//
// Three ways to get this wrong, all avoided here:
//   1. Mapping glyph <- character. A monoalphabetic cipher, in public.
//   2. Seeding the generator from the text. Same thing, one step removed.
//   3. Reusing the head of the array when the length grows — a PASTE of N
//      characters must mint N NEW glyphs. Otherwise the leading glyphs stay
//      stable across attempts, and stable means informative.
//
// ── WHY THE REAL FIELD STAYS ─────────────────────────────────────────────────
// This draws only. The value lives in a real TextInput at `echoMode: Password`
// with its own text rendered invisible. Switching that field to Normal to make
// drawing easier would put the plaintext into the accessibility tree and into
// screen captures — the exact exposure the glyphs exist to prevent.
import QtQuick

Item {
    id: track

    // Driven by the real field's length. Never by its text.
    property int count: 0
    // Theme.lookPale, not a literal: the track follows Settings ▸ Appearance
    // ▸ Theme like every other chrome surface.
    property color glyphColor: Theme.lookPale
    property real glyphSize: 20
    property bool alarmed: false

    implicitHeight: Theme.px(glyphSize * 1.4)
    implicitWidth: row.width

    // Random Latin letters — never derived from the key that was typed.
    // Owner 2026-09-19: drop the Greek/Cyrillic "alien" mask; show junk
    // letters instead of dots or Greek. Length still leaks; content does not.
    readonly property var _alphabet: [
        "A","B","C","D","E","F","G","H","J","K","L","M",
        "N","P","Q","R","T","U","V","W","X","Y","Z",
        "a","b","c","d","e","f","g","h","j","k","m",
        "n","p","q","r","s","t","u","v","w","x","y"
    ]

    property var _glyphs: []

    // Mint glyphs on GROWTH, drop them on shrink. Growth of N always mints N —
    // never reuses what is already there — so a paste cannot leave a stable
    // prefix behind.
    onCountChanged: {
        var g = track._glyphs.slice();
        if (track.count > g.length) {
            var n = track.count - g.length;
            for (var i = 0; i < n; ++i)
                g.push(track._alphabet[Math.floor(Math.random() * track._alphabet.length)]);
        } else if (track.count < g.length) {
            g.length = Math.max(0, track.count);
        }
        track._glyphs = g;          // reassign: QML only re-renders on a new ref
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.px(track.glyphSize * 0.42)

        Repeater {
            model: track._glyphs
            delegate: Text {
                renderType: Theme.textCrisp
                required property var modelData
                required property int index
                text: modelData
                // Alarm = the lock's error state, so Theme.danger (errors
                // ONLY) — and it can never collide with glyphColor the way a
                // fixed #ff7847 did once glyphColor followed the look.
                color: track.alarmed ? Theme.danger : track.glyphColor
                // ⚠ STATED, NEVER INHERITED. The field this sits over uses
                // Theme.fUi, and a display face anywhere in the chain (Orbitron
                // covers none of these) turns the whole track into boxes. The
                // fallbacks are ordered by how complete their coverage measured,
                // and every glyph above survives all of them.
                font.family: "JetBrainsMono Nerd Font, DejaVu Sans Mono, "
                             + "Noto Sans Mono, monospace"
                font.pixelSize: track.glyphSize
                opacity: 0.92

                // Each glyph settles as it lands, so typing has a pulse. The
                // animation is per-glyph and fires on creation only.
                scale: 1.0
                Component.onCompleted: settle.start()
                SequentialAnimation {
                    id: settle
                    // pixel-lint: motion — the overshoot inside one arrival sequence; the next step ends at exactly 1.0 and the glyph rests there
                    NumberAnimation { target: parent; property: "scale"; from: 0.4; to: 1.14; duration: 90;  easing.type: Easing.OutQuad }
                    NumberAnimation { target: parent; property: "scale"; to: 1.0;             duration: 130; easing.type: Easing.OutCubic }
                }
                Behavior on color { ColorAnimation { duration: 160 } }
            }
        }
    }
}
