import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// ═════════════════════════════════════════════════════════════════
// ── components ────────────────────────────────────────────────────
AppNav {
    id: chip
    required property var win
    property string tid: ""
    property string label2: ""
    property string glyph: ""
    label: chip.label2
    count: ""
    current: win.tab === chip.tid
    icon: chip.glyph
    onTapped: win.tab = chip.tid
}
