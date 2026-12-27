#!/usr/bin/env python3
"""T-0218: the Board's frame holds in High contrast and in a narrow card.

Stage 1 of the join of 2026-12-24 found four things in the first group of T-0215, all in how the frame
(quickshell/BoardFrame.qml) meets what stands inside or beside it:

  1. High contrast drew two outlines on one card: the frame, and inside it the High contrast edge of the tile the card
     kept under its content, whose top cut across under the name (Settings sections, System Monitor's Overview cards).
     The frame is the card's one outline there; a framed card draws no tile edge of its own, and the frame answers the
     pointer the way every outline of that look does (white, two pixels).
  2. In a narrow card the name was cut ("PROTE…") to make room for what stands at the line's far end, and the state's
     words were held to half the card whatever the name left. The name takes its room first; the state takes all that
     is left; a thing of the caller's own that cannot be cut asks `fits(w)` and stands elsewhere in a card too narrow.
  3. Cards side by side were not level: one whose line carries something taller than a name had its line lower.
     Cards of one row take one band.
  4. Three comments said a caption kept unseen "stays for a screen reader". A plain Text is not handed to one, so
     the comments now say only what is true.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_frame.py     (exit 0 = PASS)
"""
import pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (qs / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

frame = code(read("BoardFrame.qml"))
# ---------------------------------------------------------------- 1. one outline in High contrast
ok("readonly property bool _hcLit: Theme.highContrast && bf.lit" in frame
   and "bf._hcLit ? Theme.mbW :" in frame and "border.width: bf._hcLit ? 2 : Theme.hair" in frame,
   "High contrast: the frame under the pointer is white and two pixels wide")
card = code(read("SetCard.qml"))
pool = re.search(r"MbPool \{ visible: ([^;]+);", card)
ok(pool is not None and "!(card.framed && Theme.highContrast)" in pool.group(1),
   "a framed Settings section draws no pool in High contrast (its edge was the second outline)")
row = code(read("SetRow.qml"))
ok("readonly property bool framed: card.framed" in card
   and "readonly property int inFrame: row.inCard && row.section.framed === true ? Theme.s3 : 0" in row
   and "MbPool { visible: row.bleed; anchors.fill: parent; anchors.margins: row.inFrame;" in row
   and re.search(r"anchors\.fill: parent; anchors\.margins: row\.inFrame\s+sourceComponent: FocusRing", row) is not None,
   "a row's hover light and its keyboard ring stand inside the frame's line, never on it")
tile = code(read("sysmon/SmTile.qml"))
face = re.search(r"RoseFace \{ bare: Theme\.mxBleed; SwaPlate \{\}\s+visible: ([^\n]+)", tile)
ok(face is not None and face.group(1).strip() == "!tl.framed",
   "a framed System Monitor card draws no plate: its hover pool covered the card's name, its High contrast edge was a second outline")

# ---------------------------------------------------------------- 2. the name first
ok("bf.width / 2" not in frame, "the state's words are no longer held to half the card")
ok(re.search(r"function fits\(w: real\): bool \{ return bf\._nameWant \+ bf\.titleIndent \+ \(w > 0 \? w \+ Theme\.s4 : 0\) <= bf\._room; \}", frame) is not None,
   "the frame answers whether a thing of that width stands in the line beside the whole name")
ok(re.search(r"readonly property real _nameW: Math\.min\(bf\._nameWant, Math\.max\(0, bf\._room - bf\.titleIndent - bf\._ownW\)\)", frame) is not None,
   "the name gives way only to the caller's own thing, never to the state's words")
ok(re.search(r"readonly property real _noteW: bf\.note\.length > 0 && bf\._noteRoom >= Theme\.s7 \? Math\.min\(bf\._noteWide, bf\._noteRoom\) : 0", frame) is not None
   and "visible: bf._noteW > 0" in frame,
   "the state takes all the name leaves, and is left out when there is no room to say anything")
cond = code(read("Condition.qml"))
ok("readonly property bool pillInLine: !Theme.mxBleed || boardFrame.fits(boardPill.implicitWidth)" in cond
   and "SetPill { id: boardPill; visible: board.pillShown && board.pillInLine;" in cond
   and "SetPill { visible: board.pillShown && !board.pillInLine; text: boardPill.text; level: boardPill.level }" in cond,
   "Condition: a board too narrow for name and pill keeps the name whole and stands the pill beside the reading")

# ---------------------------------------------------------------- 3. one row, one band
mon = code(read("Sysmon.qml"))
ok(mon.count("VitalTile { win: vitals.app; frameCapH: vitals.capH") == 7 and mon.count("VitalTile {") == 7
   and "readonly property int capH: warmPill.visible ? 20 : Theme.lhLabel" in mon,
   "System Monitor: all seven cards of the first row take the band of the one that carries the warm word")
panel = code(read("sysmon/SmPanel.qml"))
ok("property int capMin: 0" in panel and "readonly property int capNow: Math.max(Theme.lhLabel, head.implicitHeight)" in panel
   and "capH: Math.max(Theme.lhLabel, head.implicitHeight, pnl.capMin)" in panel,
   "a panel can be given its neighbour's band")
ok("readonly property int slack: Math.floor((frame.capH - pnl.capNow) / 2)" in panel and "readonly property int bodyY: frame.inset - (pnl.slack > 4 ? pnl.slack : 0) + Theme.s3" in panel
   and "y: pnl.framed ? pnl.bodyY :" in panel and "implicitHeight: pnl.framed ? pnl.bodyY + inner.implicitHeight + pnl.pad :" in panel,
   "a band made taller to match a neighbour opens no second gap under the name")
over = code(read("sysmon/SmOverview.qml"))
ok("readonly property int botCap: Math.max(tcPanel.visible ? tcPanel.capNow : 0, heatPanel.visible ? heatPanel.capNow : 0, alPanel.capNow, sysPanel.capNow)" in over
   and over.count("capMin: smRoot.botCap") == 4,
   "the Overview's last row (Top consumers or the heat card, Alerts, System) shares one band")
ok("capMin: smRoot.roomy ? leadFrame.capH : 0" in over,
   "Throughput stands level with the list beside it, whose line carries the switch")

# ---------------------------------------------------------------- 4. the comments say what is true
claims = [p for p in ("BoardFrame.qml", "SetCard.qml", "Condition.qml", "sysmon/SmPanel.qml")
          if re.search(r"(stays|reading) for a screen reader|is what a screen reader hears", read(p))]
ok(claims == [], "no comment says an unseen caption is read out (%s)" % claims)

print("test_t0218_frame: %s" % ("PASS" if bad == 0 else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
