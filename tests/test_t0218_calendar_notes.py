#!/usr/bin/env python3
"""T-0218: Calendar and Notes, told by the Control Board's wine line.

  1. The sheets. Calendar's sheet with room for a form (CalSheet.qml), its event editor and Notes' table sheet stand
     what they are about in the Board's frame, with the answers under it. The answer Enter gives is the white one.
  2. Calendar. The view on screen and the chosen day are two framed cards on one level; every day of the agenda is an
     open section with the Board's rule; plain rows draw nothing at rest; today's number in the week can be read.
     The Day card leads with what is next, large, and ends with the hours booked on each day of the week.
  3. Notes. The page a person writes on has the line round it and nothing laid under the words. Over it stand cards
     with one large reading each (NotesLead.qml), also over the Tasks board; the older looks keep the strip of tiles.
  4. Nothing here runs a clock, and no colour is written by hand.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_calendar_notes.py     (exit 0 = PASS)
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
def code(text): return re.sub(r"(?<!:)//[^\n]*", "", text)
def block(s, start):
    """From `start` to the brace that closes the first one opened after it."""
    i = s.index(start); j = s.index("{", i); n = 0
    for k in range(j, len(s)):
        n += {"{": 1, "}": -1}.get(s[k], 0)
        if n == 0: return s[i:k + 1]
    return s[i:]

cal, notes = code(read("CalendarApp.qml")), code(read("Notes.qml"))
sheet, zone, ed = code(read("CalSheet.qml")), code(read("CalZoneSheet.qml")), code(read("CalEditor.qml"))
agenda, grid = code(read("CalAgenda.qml")), code(read("CalTimeGrid.qml"))
tasks, table, lead = code(read("NotesTasks.qml")), code(read("NoteTableSheet.qml")), code(read("NotesLead.qml"))

# ---------------------------------------------------------------- 1. the sheets
ok("AskFrame {" in sheet and "question: sh.title" in sheet and "property Item foot: null" in sheet
   and "height: sh.foot ? Math.max(0, body.y + sh.foot.y - Theme.s4) : col.height" in sheet,
   "Calendar's sheet: its name stands in the line, and the frame ends above the answers")
ok("visible: !asked.inLine" in sheet, "a name the line cannot hold (and every other look) is printed inside, as before")
feet = re.findall(r"\n        foot: (\w+)\n", cal)
ok(len(feet) == 7 and all(len(re.findall(r"RowLayout \{\n            id: %s\n" % f, cal)) == 1 for f in feet) and "foot: zoneFoot" in zone,
   "each of Calendar's eight sheets names its row of answers (%s)" % ", ".join(feet))
ok(not re.search(r"\n\s+on: true\n\s+enabled: !win\.(exBusy|imPrev)|on: true\s+enabled: !!win\.imPrev", cal)
   and cal.count("primary: Theme.mxBleed") >= 8, "Export and Import wear the white answer the other sheets have")
ok("BoardFrame {\n                id: whole" in ed and "height: Math.max(0, foot.y - Theme.s4)" in ed and "gapRight: kindSeg.visible ? Math.ceil(kindSeg.width) : 0" in ed
   and ed.count("AppCap { ruled: true;") == 3, "the event editor: one frame, Event / Reminder in its line, three ruled sections")
ok("AskFrame {" in table and "height: Math.max(0, btnRow.y - Theme.s4)" in table and 'qsTr("Insert"); primary: Theme.mxBleed' in table,
   "Notes' table sheet asks in the same frame")

# ---------------------------------------------------------------- 2. Calendar
stage, day = block(cal, "BoardFrame {\n                    id: stage"), block(cal, "BoardFrame {\n                    id: dayFrame")
ok("pool: false" in stage and "note: win.stageNote" in stage and "pool: false" in day and "capH" not in stage + day,
   "the view and the day beside it are framed on one level, with nothing laid under them")
ok(cal.count("anchors.topMargin: midHost.padTop") == 3 and "x: midHost.padX; y: midHost.padTop" in cal, "every view stands inside the line")
ok("? stage.inset + Theme.s2 : 0" in cal and "stage.on ? Theme.s3 : 0" in cal, "the other looks keep the whole centre")
row = block(cal, "component DayRow: Item")
ok("visible: !Theme.mxBleed || rowHov.hovered ||" in row and "SmoothRect { visible: !Theme.mxBleed" in agenda, "a plain row of the day or the agenda draws nothing at rest")
ok("BoardRule {" in agenda and "EmptyArt { visible: Theme.mxBleed;" in agenda, "a day of the agenda carries the Board's rule, an empty one the picture family")
ok("visible: Theme.mxBleed && hd.today" in grid and "swaInk: hd.today && !Theme.mxBleed ?" in grid, "today's number in the week wears the month's rings (it was white on white)")
ok("Math.abs(hr.index * 60 - tg.nowMin)" in grid, "the hour under the clock's label steps aside")
nxt = cal[cal.index("id: heroWhen\n"):cal.index("id: heroWhat\n")]
ok("Theme.mxBleed ? Theme.tTitle : Theme.tCaption" in nxt and "fontSizeMode" in nxt, "what is next is the day card's large reading")
bar = block(cal, "MbBar {")
ok("meter: true" in bar and "win.nextEvent.frac" in bar, "over the system's one meter")
week = block(cal, "Item {\n                        id: weekCard")
ok("win.weekHours" in week and "Theme.meterWine" in week and "Theme.meterCopper" in week and "Behavior" not in week, "the week's booked hours close the card, and hold still")
ok("win.bookedHours(d.y, d.m, d.d)" in cal[cal.index("property var weekHours"):][:200], "they are read from the events the window already has")

# ---------------------------------------------------------------- 3. Notes
page = notes[notes.index("BoardFrame { anchors.fill: parent; pool: false }"):][:200]
ok("visible: !Theme.mxBleed" in page, "the page has the line round it and nothing under the words")
ok("level: Qt.colorEqual(recBanner.tone, Theme.swaDangerMi) ? 2 : 1" in notes, "the rescue banner's line takes the state's colour")
ok("BoardFrame { anchors.fill: parent; lit: startHov.hovered || start.activeFocus }" in notes, "a start tile is a line, lit under the hand and the keys")
ok("cards: win.leadCards" in notes and re.search(r"AppInst \{\s+visible: !Theme\.mxBleed", notes) is not None
   and re.search(r"id: strip\s+visible: !Theme\.mxBleed", tasks) is not None and "NotesLead {" in tasks,
   "cards on the glass, the strip of tiles in the other looks")
facts = notes[notes.index("readonly property var leadCards"):notes.index("readonly property var taskGroups")]
ok(all(w in facts for w in ("win.wordCount", "win.charCount", "NM.readText", "win.liveProgress", "win.backlinks", "win.outLinks", "win.liveTags", "win.liveStats.lines", "n.mtime", "size", "win.saveError")),
   "the cards say everything the strip said")
ok('card.c.big || "–"' in lead and "frame.fits(" in lead and "meter: true" in lead, "a reading that is not there is a dash, a note is whole or left out")
ok("ruled: true" in tasks and "EmptyArt { visible: Theme.mxBleed;" in tasks, "the task groups are ruled, and a clear board has its picture")

# ---------------------------------------------------------------- 4. still, and in the theme's colours
ok("Timer" not in lead and "Animation" not in lead and "Process" not in lead, "the lead cards have no clock, no motion of their own and ask for nothing")
hexes = [f for f, s in (("NotesLead", lead), ("CalSheet", sheet), ("CalEditor", ed), ("CalAgenda", agenda), ("CalTimeGrid", grid), ("CalendarApp", cal), ("Notes", notes), ("NotesTasks", tasks), ("NoteTableSheet", table))
         if re.search(r'"#[0-9A-Fa-f]{6,8}"', s)]
ok(hexes == [], "no colour is written by hand (%s)" % hexes)

print("test_t0218_calendar_notes: %s" % ("PASS" if bad == 0 else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
