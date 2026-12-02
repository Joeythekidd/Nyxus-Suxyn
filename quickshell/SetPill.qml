// Nyxus Suxyn — SetPill: a status word (redesign build phase, 2026-11-28).
//
// It was a cut-corner etched lozenge with a square dot. It is now the approved status chip
// (SetChip: a rounded pill, a round dot and a word), so "running", "enabled", "Good" read the same
// as "Connected" and "On" do on every other page. Name, `text` and `level` are unchanged:
//   level 0 good · 1 warning · 2 failing · below 0 quiet
import QtQuick

SetChip {
    id: pl
    property int level: 0
    tone: level === 2 ? "hot" : level === 1 ? "warn" : level < 0 ? "dim" : "ok"
    implicitWidth: width
    implicitHeight: height
}
