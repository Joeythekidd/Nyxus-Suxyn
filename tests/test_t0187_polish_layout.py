#!/usr/bin/env python3
"""T-0187: the layout half of the polish pass.

  1. Calendar: a day's names (a holiday, a day of note) stand on lines of their own under the date number and use
     the room the day has, instead of being cut beside the number; the mini month keeps its name clear of the arrows;
     a count in the rail (a calendar's, a category's) is easy to read at 0.

  2. Calendar: the grid is the centre. No strip of stat tiles stands over the month; what it said is in the rail on
     the right, with the holidays ahead. A list longer than the window fades at its foot instead of being cut.

  3. The window's own buttons, top right: Settings has the same four as every app window (help, minimise, maximise,
     close), the same size, order and spacing, and each one acts. The page counter of a Settings page stands with
     the breadcrumb, not against the buttons.

  4. The white corner dot of an active tab (Calculator, Weather, Calendar) also marks the active row of the Settings
     list, as the same part; the row's count keeps its column.

  5. One keyboard focus outline: FocusRing.qml is the only part that draws one, the pool and the copper ring load
     it, no control makes a ring of its own, and the Settings search box is quiet at rest.

The geometry is pure JavaScript (CalendarLayout.js) and is RUN here under node; the QML is read for its wiring.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0187_polish_layout.py"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def read(rel):
    return (QS / rel).read_text(encoding="utf-8")


def block(src, head):
    """The braces block that starts at the first `{` after `head`."""
    i = src.index(head)
    j = src.index("{", i)
    depth = 0
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[i:k + 1]
    raise AssertionError("unclosed block after " + head)


def obj(src, ident):
    """The whole object whose own id is `ident`: from its opening brace to the matching close."""
    i = src.index("id: %s\n" % ident)
    depth, j = 0, i
    while True:
        j -= 1
        if src[j] == "}":
            depth += 1
        elif src[j] == "{":
            if depth == 0:
                break
            depth -= 1
    depth = 0
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[j:k + 1]
    raise AssertionError("unclosed object " + ident)


def node(js):
    r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise AssertionError(r.stderr[-800:])
    return json.loads(r.stdout)


@unittest.skipUnless(shutil.which("node"), "needs node")
class CalendarDayNames(unittest.TestCase):
    """The lines a day's names may take, and where the event rows go under them."""

    LIB = "(function () {%s\nreturn { CELL: CELL, noteBudget: noteBudget, pillTop: pillTop, pillRoom: pillRoom }; })()"

    def run_js(self, body):
        lib = self.LIB % re.sub(r"^\.(pragma|import)\b.*$", "", read("CalendarLayout.js"), flags=re.M)
        return node("var CL = " + lib + ";\n" + body)

    def test_an_empty_day_gives_its_names_every_line_it_has(self):
        # 90 px cell, number ends at 22, 14 px lines: (90 - 22 - 2) / 14 = 4 lines, enough for the longest name wrapped
        self.assertEqual(self.run_js("console.log(JSON.stringify(CL.noteBudget(90, 22, 14, 0)))"), 4)
        self.assertEqual(self.run_js("console.log(JSON.stringify(CL.noteBudget(55, 22, 14, 0)))"), 2)

    def test_a_day_with_events_keeps_one_line_and_takes_what_costs_no_event_row(self):
        got = self.run_js("console.log(JSON.stringify([CL.noteBudget(90, 22, 14, 1), CL.noteBudget(90, 22, 14, 2),"
                          " CL.noteBudget(90, 22, 14, 3), CL.noteBudget(90, 22, 14, 9)]))")
        self.assertEqual(got, [3, 2, 2, 2])
        # today's name starts 3 px lower (under the rings round the number): the second line would cost a row there
        self.assertEqual(self.run_js("console.log(JSON.stringify(CL.noteBudget(90, 25, 14, 3)))"), 1)

    def test_nothing_ever_leaves_the_cell_and_no_event_row_is_lost_to_a_second_line(self):
        js = r"""
        var bad = [], n = 0;
        for (var h = 20; h <= 220; h++) for (var lineH = 12; lineH <= 24; lineH += 2) for (var top = 18; top <= 34; top += 4)
            for (var ev = 0; ev <= 6; ev++) for (var want = 1; want <= 5; want++) {
                n++;
                var b = CL.noteBudget(h, top, lineH, ev), used = Math.min(want, b);
                var bottom = used > 0 ? top + used * lineH : 0;
                var y = CL.pillTop(bottom), room = CL.pillRoom(h, y);
                var one = CL.pillRoom(h, CL.pillTop(top + lineH));           // the rows under a one-line name
                var why = "";
                if (b < 0 || b !== Math.floor(b)) why = "budget";
                else if (used > 0 && bottom > h - CL.CELL.foot) why = "the names run out of the cell";
                else if (room > 0 && y + room * CL.CELL.pillH > h - CL.CELL.foot) why = "the rows run out of the cell";
                else if (used > 0 && y < bottom + CL.CELL.gap) why = "a row on the names";
                else if (ev > 0 && used > 1 && room < Math.min(ev, one)) why = "a second line cost an event row";
                else if (ev > 0 && used > 0 && room === 0 && bottom > h - CL.CELL.foot - CL.CELL.dotsH) why = "the names on the dots";
                else if (ev === 0 && used < want && top + (used + 1) * lineH <= h - CL.CELL.foot) why = "cut beside free room";
                if (why !== "") bad.push([h, top, lineH, ev, want, why]);
            }
        console.log(JSON.stringify({ n: n, bad: bad.slice(0, 5) }));
        """
        got = self.run_js(js)
        self.assertGreater(got["n"], 30000)
        self.assertEqual(got["bad"], [])

    def test_a_day_without_a_name_is_laid_out_as_before(self):
        js = "var d = []; for (var h = 10; h < 300; h++) if (CL.pillRoom(h, CL.pillTop(0)) !== Math.max(0, Math.floor((h - 26) / 18))) d.push(h);" \
             "console.log(JSON.stringify([CL.pillTop(0), d]))"
        self.assertEqual(self.run_js(js), [24, []])

    def test_a_low_cell_shows_its_events_first(self):
        # 44 px: one event row fits (as before), a name beside it does not; the row stays
        self.assertEqual(self.run_js("console.log(JSON.stringify([CL.noteBudget(44, 22, 14, 2), CL.pillRoom(44, CL.pillTop(0))]))"), [0, 1])


class CalendarMonthCell(unittest.TestCase):
    def setUp(self):
        self.src = read("CalendarApp.qml")
        i = self.src.index("id: dayNote")
        self.note = self.src[self.src.rfind("Text {", 0, i):self.src.index("}", i) + 1]

    def test_the_name_is_under_the_number_not_beside_it(self):
        n = self.note
        self.assertIn("x: dnum.x; y: cell.noteTop", n)
        self.assertIn("readonly property real noteTop: dnum.y + dnum.height", self.src)
        self.assertNotIn("anchors.baseline: dnum.baseline", self.src, "the name stood on the number's line and was cut there")
        self.assertNotIn("anchors.left: dnum.right", n)

    def test_it_takes_the_cells_width_wraps_and_is_cut_only_at_its_last_line(self):
        n = self.note
        self.assertIn("width: cell.width - dnum.x - Theme.s3", n)
        self.assertIn("wrapMode: Text.Wrap", n)
        self.assertIn("maximumLineCount: Math.max(1, cell.noteMax)", n)
        self.assertIn("elide: Text.ElideRight", n)
        self.assertIn('text: cell.notes.join("  ·  ")', n, "every name of the day, not only the first")
        self.assertIn("textFormat: Text.PlainText", n)

    def test_the_lines_and_the_rows_come_from_the_one_geometry(self):
        s = self.src
        self.assertIn("? CL.noteBudget(cell.height, cell.noteTop, monthGrid.noteLineH, cell.dayEv.length) : 0", s)
        self.assertIn("readonly property int pillY: CL.pillTop(cell.noteMax > 0 ? cell.noteTop + dayNote.height : 0)", s)
        self.assertIn("readonly property int room: cell.width < CL.CELL.minW ? 0 : CL.pillRoom(cell.height, cell.pillY)", s)
        self.assertIn("x: 0; y: cell.pillY", s)
        self.assertIn("height: parent.height - cell.pillY", s)
        self.assertIn("readonly property int noteLineH: Math.ceil(noteFm.lineSpacing)", s)
        self.assertRegex(s, r"FontMetrics \{ id: noteFm; font\.family: Theme\.fUi; font\.pixelSize: Theme\.tCaption \}")
        self.assertRegex(self.note, r"font\.family: Theme\.fUi\s+font\.pixelSize: Theme\.tCaption", "measured in the font it is drawn in")


class CalendarCounts(unittest.TestCase):
    def test_a_count_in_the_rail_is_as_bright_as_body_text_also_at_zero(self):
        s = read("CalendarApp.qml")
        for text in ("text: win.countText(cr.modelData.count)", 'text: win.unread ? "–" : String(win.categoryCount(kr.modelData))'):
            i = s.index(text)
            self.assertRegex(s[i:i + 200], r"\n\s+color: Theme\.swaTextSoft\b", text + ": the count stood in the label's fainter tier")


class CalendarMiniMonth(unittest.TestCase):
    def setUp(self):
        self.src = read("CalMiniMonth.qml")

    def test_the_name_keeps_clear_of_the_arrows(self):
        s = self.src
        self.assertIn("readonly property int navGap: Theme.s5", s)
        self.assertIn("readonly property int navW: mm.showNav ? 2 * mm.navBtn + 2 : 0", s)
        self.assertIn("readonly property real titleRoom: Math.max(0, mm.width - mm.titleX - (mm.showNav ? mm.navW + mm.navGap : 0))", s)
        ttl = s[s.rfind("Text {", 0, s.index("id: ttl\n")):s.index("HoverHandler { id: ttlHov")]
        self.assertIn("width: Math.min(implicitWidth, mm.titleRoom)", ttl)
        self.assertIn("elide: Text.ElideRight", ttl)
        arrows = s[s.index("model: [-1, 1]"):]
        self.assertIn("width: mm.navBtn; height: mm.navBtn", arrows, "the arrows are the size the room was worked out with")

    def test_every_month_is_written_the_same_way(self):
        s = self.src
        self.assertIn("readonly property bool titleShort: mm.titleWidest > mm.titleRoom", s)
        self.assertIn("for (var i = 0; i < mm.names.length; i++) w = Math.max(w, ttlFm.advanceWidth(mm.names[i] + mm.titleTail));", s)
        self.assertIn("text: (mm.titleShort ? mm.names[mm.viewMonth].slice(0, 3) : mm.names[mm.viewMonth]) + mm.titleTail", s)
        self.assertIn("FontMetrics { id: ttlFm; font: ttl.font }", s)


class CalendarRail(unittest.TestCase):
    """The owner, 12-24: the grid clean and spacious in the centre; today's timeline, the countdown to the next event,
    quick add and the upcoming holidays in the right rail, instead of stat cards stacked over the calendar."""

    def setUp(self):
        self.src = read("CalendarApp.qml")
        s = self.src
        self.rail = s[s.index("id: dayHost"):s.index("// the event being dragged, under the pointer")]

    def test_no_stat_strip_stands_over_the_grid(self):
        s = self.src
        self.assertNotRegex(s, r"\bAppInst\s*\{", "the summary strip is back over the month")
        self.assertNotIn("function statList()", s)
        body = s[s.index("// ── APP KIT · the toolbar"):]
        self.assertNotRegex(body, r"\bAppStats?\s*\{")

    def test_the_rail_carries_the_days_line_the_clock_quick_add_and_the_holidays_in_that_order(self):
        r = self.rail
        marks = ["id: heroDate", "id: strip", "id: dayLine", "id: hero\n", "id: draftField", "model: win.selEvents()",
                 'label: qsTr("Upcoming holidays")', "model: win.notesAhead", 'label: qsTr("Upcoming")', "model: win.upcomingElse"]
        at = [r.index(m) for m in marks]
        self.assertEqual(at, sorted(at), "the rail's order changed")
        line = r[r.index("id: dayLine"):r.index("id: hero\n")]
        self.assertIn("text: win.daySummary()", line)
        self.assertIn("visible: win.selEvents().length > 0", line, "an empty day already says so in the list")

    def test_what_the_strip_said_is_still_said(self):
        s, r = self.src, self.rail
        summary = block(s, "function daySummary()")
        self.assertIn('qsTr("%1 events on this day")', summary)                 # Selected
        self.assertIn('qsTr("%1 h booked")', summary)                           # Booked
        self.assertIn("qsTr(\"Next in %1\").arg(win.spanWords(win.nextEvent.mins))", r)   # Next up
        ahead = s[s.index("readonly property string aheadLine"):s.index("// ── craft v2: what is next")]
        self.assertIn('if (a > 0) bits.push(qsTr("%1 in 7 days").arg(a));', ahead)          # Next 7 days
        self.assertIn('if (m > 0) bits.push(qsTr("%1 this month").arg(m));', ahead)         # This month
        self.assertIn("text: win.aheadLine", r)
        self.assertIn('text: qsTr("W%1").arg(win.isoWeek(win.selYear, win.selMonth, win.selDay))', s)        # Week: the chip in the toolbar
        self.assertIn('weekLabel: qsTr("W%1").arg(win.isoWeek(win.selYear, win.selMonth, win.selDay))', s)   # ... and the week grid's corner

    def test_the_counts_beside_upcoming_are_never_dropped_for_want_of_room(self):
        head = self.rail[self.rail.index("id: upHead"):self.rail.index("model: win.upcomingElse")]
        self.assertIn("readonly property bool beside: width - upCap.width - Theme.s4 >= upCount.implicitWidth", head)
        self.assertIn("y: upHead.beside ? upCap.y + upCap.baselineOffset - baselineOffset : upCap.y + upCap.height", head)
        self.assertIn('visible: text !== ""', head)

    def test_upcoming_does_not_repeat_the_chosen_day(self):
        self.assertIn("readonly property var upcomingElse: win.upcoming.filter(function (e) { return e.iso !== win.selIso; })", self.src)

    def test_a_holiday_row_names_the_day_whole_and_goes_to_it(self):
        r = self.rail
        row = r[r.index("model: win.notesAhead"):r.index('label: qsTr("Upcoming")')]
        self.assertIn('text: noteRow.modelData.names.join("  ·  ")', row)
        self.assertIn("wrapMode: Text.Wrap", row)
        self.assertIn("width: parent.width - 2 * Theme.s3 - noteDay.width - Theme.s4", row, "the name stops before the date")
        self.assertIn("TapHandler { onTapped: { win.pickIso(noteRow.modelData.iso); win.takeKeys(); } }", row)
        self.assertIn("Accessible.onPressAction: win.pickIso(noteRow.modelData.iso)", row)
        self.assertIn("return win.prefs.holidays ? CA.notesAhead(", self.src, "switched off, the rail lists none")


class CalendarListFoot(unittest.TestCase):
    """A list that runs on below the window (the rail on the left, the day's list on the right) fades out at its foot
    instead of being cut there, and only while there is more below."""

    def setUp(self):
        self.src = read("CalendarApp.qml")

    def test_a_list_that_runs_on_fades_at_its_foot_and_only_then(self):
        s = self.src
        mask = block(s, "component FootMask: Item")
        self.assertIn("visible: false", mask)
        self.assertIn("layer.enabled: true", mask)
        self.assertIn("GradientStop { position: 1; color: Theme.soften(Theme.swaW, 0) }", mask)
        self.assertIn("import QtQuick.Effects", s)
        for who, m in (("rail", "railMask"), ("dayFlick", "dayMask")):
            self.assertIn("layer.enabled: %s.more" % who, s)
            self.assertIn("layer.effect: MultiEffect { maskEnabled: true; maskSource: %s; maskThresholdMin: 0.5; maskSpreadAtMin: 1.0 }" % m, s)
        self.assertIn("readonly property bool more: dayFlick.contentHeight - dayFlick.contentY - dayFlick.height > 1", s)
        self.assertIn("readonly property bool more: rail.flick !== null && rail.flick.contentHeight - rail.flick.contentY - rail.flick.height > 1", s)
        self.assertIn("readonly property Flickable flick: rail.children.length > 0 ? rail.children[0] as Flickable : null", s)
        # the two masks are written outside every layout (a layout would size them itself), after the window's content,
        # and each is a child of the list it masks: list and mask wait on FirstFrame's shelf and enter the window
        # together. A mask left in the window while its list was on the shelf was at times never drawn, and then the
        # whole list was not either (the left rail came up empty in about one small window in four, off-screen)
        tail = s[s.rindex("FirstFrame { slot: midHost") - 400:]
        self.assertIn("    FootMask { id: railMask; parent: rail; width: rail.width; height: rail.height }\n", tail)
        self.assertIn("    FootMask { id: dayMask; parent: dayFlick; width: dayFlick.width; height: dayFlick.height }\n", tail)
        self.assertEqual(s.count("FootMask {"), 2)

    def test_the_kits_rail_still_has_its_scroller_first(self):
        # Calendar reads the rail's scroller as the rail's first child
        kit = read("AppRail.qml")
        self.assertRegex(kit[kit.index("Item {"):], r"implicitHeight: col\.implicitHeight\s+Flickable \{")

    def test_the_grid_keeps_its_width(self):
        s = self.src
        day = s[s.index("id: dayHost"):s.index("id: heroDate")]
        self.assertIn("readonly property int w: win.width < 1100 ? 222 : win.width < 1500 ? 272 : win.width < 1800 ? 320 : 372", day)          # T-0265: it grows with the window
        self.assertIn("Layout.preferredWidth: dayHost.w", day)
        self.assertNotIn("panelPad", s, "the panel slots were dropped (the owner keeps the layered glass as it is)")


@unittest.skipUnless(shutil.which("node"), "needs node")
class CalendarDayLoadLine(unittest.TestCase):
    def test_the_line_starts_in_the_control_boards_wine_not_in_the_today_pools_dark(self):
        s = read("CalendarApp.qml")
        bar = obj(s, "loadBar")
        self.assertIn("width: Math.round((cell.width - 12) * lv / 4); height: 2; radius: 1", bar)
        self.assertIn("GradientStop { position: 0; color: Theme.wineLine }", bar)
        self.assertNotIn("calTodayPool", bar)                   # too dark for a 2 px line
        self.assertIn("GradientStop { position: 1; color: Theme.soften(Theme.swaIcePrime, 0.14 + 0.14 * loadBar.lv) }", bar)
        self.assertRegex(read("Theme.qml"), r"readonly property color wineLine:")


class CalendarHolidaysAhead(unittest.TestCase):
    def test_the_next_named_days_after_today_in_order_one_row_a_day(self):
        lib = "(function () {%s\nreturn { notesAhead: notesAhead }; })()" % re.sub(r"^\.(pragma|import)\b.*$", "", read("CalendarAgenda.js"), flags=re.M)
        js = "var CA = " + lib + r""";
        var table = { "2026-12-24": ["Christmas Eve"], "2026-12-25": ["Christmas Day"], "2026-12-31": ["New Year's Eve"],
                      "2027-01-01": ["New Year's Day"], "2027-03-14": ["Daylight saving time begins", "Pi Day"] };
        var p = function (n) { return (n < 10 ? "0" : "") + n; };
        var f = function (y, m, d) { return table[y + "-" + p(m + 1) + "-" + p(d)] || []; };
        var a = CA.notesAhead(2026, 11, 24, 183, 3, f), b = CA.notesAhead(2026, 11, 24, 183, 9, f), c = CA.notesAhead(2026, 11, 24, 5, 9, f);
        console.log(JSON.stringify({ a: a.map(function (r) { return [r.iso, r.inDays, r.names.length, r.m, r.d]; }), b: b.length, last: b[b.length - 1].names,
                                     c: c.map(function (r) { return r.iso; }), none: CA.notesAhead(2026, 11, 24, 183, 3, function () { return null; }) }));
        """
        got = node(js)
        self.assertEqual(got["a"], [["2026-12-25", 1, 1, 11, 25], ["2026-12-31", 7, 1, 11, 31], ["2027-01-01", 8, 1, 0, 1]], "today itself is not ahead")
        self.assertEqual(got["b"], 4)
        self.assertEqual(got["last"], ["Daylight saving time begins", "Pi Day"])
        self.assertEqual(got["c"], ["2026-12-25"])
        self.assertEqual(got["none"], [])


class WindowButtons(unittest.TestCase):
    """One set of window buttons: AppWindow draws its four itself, Settings (its own FloatingWindow) builds the same
    four from WinBtn.qml. The numbers of the two are held in step here."""

    def setUp(self):
        self.app = read("AppWindow.qml")
        self.btn = read("WinBtn.qml")
        self.set = read("Settings.qml")
        self.row = obj(self.set, "winBtns")

    def app_btn(self, ident):
        return obj(self.app, ident)

    def test_the_part_is_a_known_type(self):
        self.assertRegex(read("qmldir"), r"(?m)^WinBtn\s+1\.0 WinBtn\.qml$")

    def test_the_same_four_in_the_same_order(self):
        ids = ["helpBtn", "minBtn", "maxBtn", "closeBtn"]
        at = [self.app.index("id: %s\n" % i) for i in ids]
        self.assertEqual(at, sorted(at), "AppWindow: help, minimise, maximise, close")
        got = re.findall(r"WinBtn \{\s+id: (\w+)\s+kind: \"(\w+)\"", self.row)
        self.assertEqual(got, [("helpBtn", "help"), ("minBtn", "min"), ("maxBtn", "max"), ("closeBtn", "close")])
        self.assertNotIn("RoseFace", obj(self.set, "headStrip"), "the old lone close button is gone")

    def test_the_same_size_plate_glyph_and_focus_outline(self):
        b = self.btn
        self.assertIn("width: 32; height: 32", b)
        for ident in ("helpBtn", "minBtn", "maxBtn", "closeBtn"):
            a = self.app_btn(ident)
            self.assertIn("Layout.preferredWidth: 32", a)
            self.assertIn("Layout.preferredHeight: 32", a)
            for same in ("SetEtch { bleed: Theme.mxBleed; mx: Theme.mx", "cut: Theme.instChamferSm",
                         "HoverHandler {", "cursorShape: Qt.PointingHandCursor", "alignEnd: true }",
                         "Accessible.role: Accessible.Button", "Accessible.focusable: true"):
                self.assertIn(same, a, ident)
                self.assertIn(same, b, same)
            self.assertRegex(a, r"FocusRing \{ anchors\.fill: parent; radius: Theme\.r1; active: %s\.activeFocus \}" % ident)
        self.assertIn("FocusRing { anchors.fill: parent; radius: Theme.r1; active: btn.activeFocus }", b)
        # the glyphs: the same three icons at 16, the same ink at rest and under the pointer
        for ident, name in (("helpBtn", "help"), ("minBtn", "minus"), ("closeBtn", "x")):
            self.assertRegex(self.app_btn(ident), r'name: "%s"; size: 16\s+color: \w+\.hovered \? FaceKit\.text : FaceKit\.instMuted' % name)
        self.assertIn('name: btn.kind === "help" ? "help" : btn.kind === "min" ? "minus" : "x"; size: 16', b)
        self.assertIn("readonly property color ink: hov.hovered ? FaceKit.text : FaceKit.instMuted", b)
        # maximise: one 12 px square, or two 9 px squares offset by 3 for restore
        mx = self.app_btn("maxBtn")
        for same in ("width: 12; height: 12", "x: 3; y: 0; width: 9; height: 9", "x: 0; y: 3; width: 9; height: 9", "color: Theme.swaSurface"):
            self.assertIn(same, mx)
            self.assertIn(same, b)
        self.assertEqual(b.count("visible: btn.maximised"), 2)
        self.assertEqual(b.count("visible: !btn.maximised"), 1)
        # the plate: the same washes, and close alone warms under the pointer
        for same in ("FaceKit.instLineSoft", "FaceKit.instLine", "FaceKit.instWashHot", "FaceKit.instWash",
                     "Theme.soften(Theme.swaDangerMi, 0.56)", "Theme.soften(Theme.swaDangerMi, 0.18)"):
            self.assertIn(same, self.app)
            self.assertIn(same, b)
        self.assertIn('readonly property bool closes: btn.kind === "close"', b)

    def test_the_same_spacing_and_distance_from_the_edge(self):
        bar = self.app[self.app.rindex("RowLayout {", 0, self.app.index("id: helpBtn\n")):self.app.index("id: helpBtn\n")]
        self.assertIn("anchors.rightMargin: Theme.s3", bar)
        self.assertIn("spacing: Theme.s3", bar)
        self.assertRegex(self.row, r"id: winBtns\s+anchors \{ right: parent\.right; rightMargin: Theme\.s3; verticalCenter: parent\.verticalCenter \}\s+spacing: Theme\.s3\n")

    def test_every_button_of_settings_acts(self):
        r = self.row
        self.assertRegex(obj(r, "helpBtn"), r"onAct: win\.openHelp\(\)")
        self.assertRegex(obj(r, "minBtn"), r'onAct: win\.winDo\("min"\)')
        self.assertRegex(obj(r, "maxBtn"), r'maximised: win\.maximised\s+label: win\.maximised \? qsTr\("Restore"\) : qsTr\("Maximise"\)\s+onAct: win\.winDo\("max"\)')
        self.assertRegex(obj(r, "closeBtn"), r"onAct: Bus\.settingsOpen = false")
        s = self.set
        self.assertIn('function openHelp() { Bus.openHelpAt("settings-map"); }', s)
        do = block(s, "function winDo(kind)")
        # by this window's own address, as AppWindow does; the compositor says whether it is maximised
        self.assertIn('if (kind === "min") WinCtl.minimise(a);', do)
        self.assertIn('else if (kind === "max") WinCtl.toggleMax(a);', do)
        self.assertIn("const a = win.hyprAddress;", do)
        # before the address is known the button still acts, on the window it was pressed in
        self.assertIn('if (kind === "min") WinCtl.minimiseActive();', do)
        self.assertIn('else if (kind === "max") HyprCompat.dispatch("fullscreen 1");', do)
        self.assertIn("readonly property bool maximised: win.hyprWin ? win.hyprWin.fs === 1", s)
        self.assertIn("readonly property bool maximised: win.hyprWin ? win.hyprWin.fs === 1", self.app)
        # the part answers the pointer, the keyboard and a screen reader with the one action
        b = self.btn
        self.assertIn("TapHandler { id: tap; onTapped: btn.act() }", b)
        self.assertIn("Accessible.onPressAction: btn.act()", b)
        self.assertIn("if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { btn.act(); ev.accepted = true; }", b)
        self.assertIn("Accessible.name: btn.label", b)

    def test_a_minimised_settings_comes_back_when_asked_for(self):
        s = self.set
        soon = obj(s, "focusSoon")
        self.assertRegex(soon, r'if \(win\.hyprAddress !== "" && win\.hyprWin && win\.hyprWin\.special\)\s+WinCtl\.focus\(win\.hyprAddress\);')
        focus = block(read("WinCtl.qml"), "function focus(a)")
        self.assertIn("if (w && w.special)", focus)
        self.assertIn("movetoworkspacesilent", focus)

    def test_the_maximise_button_offers_the_snap_layouts_as_in_an_app(self):
        s = self.set
        t = obj(s, "layoutsHover")
        self.assertIn("interval: 450", t)
        self.assertIn("WinCtl.layoutsWanted(win.hyprAddress, win.hyprWin.x + p.x, win.hyprWin.y + p.y + 4);", t)
        self.assertIn("WinCtl.layoutsWanted(win.hyprAddress, win.hyprWin.x + p.x, win.hyprWin.y + p.y + 4);", self.app)
        self.assertIn("if (maxBtn.hovered) { if (WinCtl.snapLayoutsOn) layoutsHover.restart(); }", self.row)
        self.assertIn("else { layoutsHover.stop(); WinCtl.layoutsLeft(); }", self.row)

    def test_the_page_counter_stands_with_the_breadcrumb_not_against_the_buttons(self):
        place = obj(self.set, "headPlace")
        self.assertIn("anchors { left: crumbRow.right; leftMargin: Theme.s6; verticalCenter: parent.verticalCenter }", place)
        self.assertNotIn("closeBtn", place)
        # and it steps aside before it could reach them
        self.assertIn('visible: Theme.mxBleed && win.pagePlace !== "" && x + width <= winBtns.x - Theme.s9', place)
        head = obj(self.set, "headStrip")
        self.assertLess(head.index("id: crumbRow"), head.index("id: headPlace"))
        self.assertLess(head.index("id: headPlace"), head.index("id: winBtns"))

    def test_terminal_keeps_the_strip_the_owner_chose_for_it(self):
        # Terminal (a foreign window) wears the shell's bare strip; it is not part of this change
        bars = read("WinBars.qml")
        self.assertNotIn("WinBtn", bars)


class SettingsActiveRow(unittest.TestCase):
    """The active row of the Settings list wears the corner dot the apps' active tab wears."""

    def setUp(self):
        self.row = read("SetIndexRow.qml")
        self.code = "\n".join(l for l in self.row.splitlines() if not l.strip().startswith("//"))

    def test_it_is_the_tabs_own_part_in_the_upper_right_corner(self):
        # the apps' tab strip (AppSeg) and the Settings row use one part, the same way round
        self.assertIn('SwaMark { on: chip.on; side: "top"; inset: seg.tight ? 2 : 4 }', read("AppSeg.qml"))
        self.assertIn('SwaMark { on: nav.current; side: "top"; inset: nav.dotInset }', self.code)
        self.assertEqual(self.code.count("SwaMark {"), 1)
        mark = read("SwaMark.qml")
        self.assertIn("width: 5; height: 5", mark)                                   # the 5 px dot
        self.assertIn("x: mk.side === \"left\" ? mk.inset : (mk.parent ? mk.parent.width : 0) - 5 - mk.inset", mark)   # at the right
        self.assertIn("y: mk.side === \"top\" ? mk.inset :", mark)                     # at the top
        self.assertIn("sourceComponent: MbDot { hollow: !mk.on }", mark)             # solid when chosen

    def test_the_dot_sits_inside_the_rows_rounded_corner_and_above_the_count(self):
        inset = int(re.search(r"readonly property int dotInset: (\d+)\b", self.code).group(1))
        height = int(re.search(r"^    height: (\d+)$", self.code, re.M).group(1))
        radius = int(re.search(r"MbPool \{ visible: Theme\.mxBleed; anchors\.fill: parent; kind: nav\.current \? \"deep\" : \"none\"; radius: (\d+);", self.code).group(1))
        self.assertEqual(inset, 6, "SwaPlate's own distance for its corner dot")
        self.assertIn("x: pool.row ? 6 : pool.width - 11; y: pool.row ? (pool.height - 5) / 2 : 6", read("SwaPlate.qml"))
        # the dot's far corner is inside the arc of the pool's corner
        far = ((radius - inset) ** 2 + (radius - inset) ** 2) ** 0.5
        self.assertLess(far, radius)
        # and it ends above the count's line (12 px figures centred in the row)
        self.assertLessEqual(inset + 5, (height - 12) // 2)

    def test_the_bar_on_the_leading_edge_is_gone_from_this_row(self):
        self.assertNotIn("MbMark", self.code)

    def test_the_count_keeps_its_column_on_the_active_row(self):
        self.assertIn("anchors { right: parent.right; rightMargin: Theme.s6; verticalCenter: parent.verticalCenter }", self.code)
        self.assertNotIn("nav.current ? 14", self.code)

    def test_nothing_else_of_the_row_changed(self):
        c = self.code
        self.assertIn('MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: nav.current ? "deep" : "none"; radius: 12; wear: false', c)
        self.assertIn("feather: nav.current ? [14, 6, 1] : Theme.mbHover; hover: nav.hot && !nav.current }", c)
        self.assertIn("height: 40", c)


def code_of(rel):
    return "\n".join(l for l in read(rel).splitlines() if not l.strip().startswith("//"))


class OneFocusOutline(unittest.TestCase):
    """Owner, 2026-12-24: "use one consistent keyboard focus outline across all inputs, buttons, tabs, and rows instead
    of leaving a bright static outline only on the Settings search box"."""

    # not this ticket's to touch: the lock screen and the greeter (rule 0), and the archive of retired pages
    OFF = ("Lock", "greeter/", "archive/")
    HAND_RING = re.compile(r"\b(?:Rectangle|SmoothRect)\s*\{[^{}]*\}", re.S)

    def files(self):
        out = []
        for p in sorted(QS.glob("*.qml")) + sorted(QS.glob("*/*.qml")):
            rel = p.relative_to(QS).as_posix()
            if not rel.startswith(self.OFF):
                out.append(rel)
        return out

    def test_the_outline_on_black_glass_is_one_white_ring_and_nothing_else(self):
        c = code_of("FocusRing.qml")
        self.assertIn("readonly property real stroke: 1.5", c)
        ring = c[c.index("Loader { active: Theme.mxBleed && fr.visible"):c.index("Loader { active: !Theme.rose && !Theme.mxBleed && fr.visible")]
        self.assertIn("border.width: fr.stroke", ring)
        self.assertIn("border.color: fr.inked ? fr.faceInk : Theme.mbW", ring)     # white: the ink that is easy to see on near-black glass
        self.assertIn("radius: fr.inked ? Math.max(0, fr.radius - 2) : fr.radius + fr.out", ring)
        self.assertIn("anchors.margins: fr.inked ? 2 : -fr.out", ring)
        self.assertIn("readonly property real reach: fr.gap > 0 ? fr.gap + fr.stroke : 0", c)
        self.assertIn("readonly property real out: fr.tight ? 0 : fr.reach", c)
        self.assertIn("property real gap: 0", c)
        # no halo and no second ring under black glass: the older looks' two parts are not even built there
        self.assertEqual(c.count("!Theme.mxBleed && fr.visible"), 2)
        self.assertEqual(c.count("Loader {"), 3)
        self.assertEqual(c.count("Theme.focusRingHalo"), 1)
        self.assertIn("border.color: Theme.rose ? Theme.ringInk : Theme.focusRing", c)      # the older looks keep their ring
        # it shows with the keyboard and fades; nothing is built before
        self.assertIn("property real _a: active ? 1 : 0", c)
        self.assertIn("visible: _a > 0.001", c)

    def test_the_pool_and_the_copper_ring_draw_it_by_loading_the_one_part(self):
        pool = code_of("MbPool.qml")
        self.assertIn("Loader { active: p.focused; visible: active; anchors.fill: parent\n        sourceComponent: FocusRing { active: true; radius: p._r; gap: 3 } }", pool)
        self.assertNotIn("border.color: Theme.mbW", pool)
        rose = code_of("RoseRing.qml")
        self.assertIn("sourceComponent: Theme.mxBleed ? oneRing : ownRing", rose)
        self.assertIn("Component { id: oneRing; FocusRing { active: true; radius: rr.radius } }", rose)
        self.assertNotIn("Theme.mbW", rose)

    def test_no_control_makes_a_focus_ring_of_its_own(self):
        """A rectangle that is nothing but a border and shows only with the keyboard is a focus ring made by hand."""
        allowed = {"SetField.qml": "visible: Theme.rose && (field.invalid || input.activeFocus)"}      # the rose look's refused / focused field
        found = []
        for rel in self.files():
            s = code_of(rel)
            for m in self.HAND_RING.finditer(s):
                b = m.group(0)
                if re.search(r"visible:[^\n;]*activeFocus", b) and "border." in b and 'color: "transparent"' in b:
                    if rel in allowed and allowed[rel] in b:
                        continue
                    found.append("%s:%d" % (rel, s[:m.start()].count("\n") + 1))
        self.assertEqual(found, [], "use FocusRing { active: ... } instead")
        # and the white 1.5 px stroke is written down once
        for rel in self.files():
            if rel == "FocusRing.qml":
                continue
            s = code_of(rel)
            self.assertNotRegex(s, r"border\.width: 1\.5; border\.color: Theme\.mbW", rel)

    def test_the_controls_that_had_their_own_ring_wear_the_one_outline(self):
        want = {
            "AppRow.qml": "FocusRing { anchors.fill: parent; anchors.margins: 1; radius: Theme.rose ? Theme.rIn : 0; active: r.activeFocus }",
            "SetRow.qml": "sourceComponent: FocusRing { active: true; radius: Theme.r2 }",
            "SetIndexRow.qml": "FocusRing { anchors.fill: parent; radius: 12; active: Theme.mxBleed && nav.activeFocus }",
            "SetBalance.qml": "FocusRing { x: Math.round(bl.knobX) - 12; y: bl.midY - 12; width: 24; height: 24; radius: 12; active: bl.activeFocus }",
            "SetSlider.qml": "FocusRing { active: sld.bleed && sld.activeFocus && sld.enabled; width: 26; height: 26; radius: 13",
            "SetDisplayStage.qml": "FocusRing { anchors.fill: parent; anchors.margins: -4; radius: 8; active: tile.activeFocus && !tile.byPointer }",
            "SetPick.qml": "FocusRing { anchors.fill: parent; radius: Theme.r1; active: pick.activeFocus && tile.on }",
            "SetPageAccount.qml": "FocusRing { anchors.fill: parent; radius: Theme.r1; active: thumb.activeFocus; z: 2 }",
            "CalcGraph.qml": "FocusRing { anchors.fill: parent; radius: Theme.r2 - 2; active: plot.activeFocus }",
            "ClockDial.qml": "active: dial.activeFocus && dial.settable && !dial.byPointer }",
            "FlyCard.qml": "FocusRing { active: b.activeFocus; anchors.centerIn: parent; width: 24; height: 24; radius: 12 }",
            "NoteRender.qml": "FocusRing { anchors.fill: parent; anchors.margins: -Theme.focusW - 1; radius: Theme.r1; active: pic.activeFocus }",
            "Notes.qml": "FocusRing { anchors.fill: parent; radius: Theme.r1; active: si.activeFocus; z: 3 }",
            "storekit/StoreTile.qml": "FocusRing { anchors.fill: parent; anchors.margins: -2; radius: Theme.r2 + 2; active: tile.activeFocus }",
            "storekit/StoreBrowse.qml": "active: grid.activeFocus && grid.currentIndex === cell.index }",
            "storekit/StoreDetail.qml": "FocusRing { anchors.fill: parent; anchors.margins: -2; radius: Theme.r2 + 2; active: sh.activeFocus }",
            "storekit/StoreHome.qml": "FocusRing { anchors.fill: parent; anchors.margins: -2; radius: Theme.r3 + 2; active: heroBox.activeFocus; z: 5 }",
        }
        for rel, line in want.items():
            self.assertIn(line, code_of(rel), rel)
        self.assertIn("FocusRing { anchors.fill: parent; radius: 8; gap: 3; faceInk: lbl.color; active: b.primary && b.focused }", code_of("MbButton.qml"))
        self.assertIn("sourceComponent: FocusRing { active: true; radius: Theme.r1; gap: 3; faceInk: btn._solidInk } }", code_of("SetButton.qml"))
        self.assertEqual(code_of("SetPageFonts.qml").count("FocusRing { anchors.fill: parent; radius: Theme.r1; active: p"), 2)
        self.assertEqual(code_of("SetPageWallpaper.qml").count("FocusRing {"), 3)
        self.assertEqual(code_of("WidgetColumn.qml").count("FocusRing { active: col.bleed && "), 2)
        self.assertIn("FocusRing { anchors.fill: parent; z: 9; radius: Theme.r1; active: lv.activeFocus }", code_of("Notes.qml"))
        # a focus look that only made a rim brighter or thicker is gone with it
        self.assertNotIn("activeFocus ? 0.55", code_of("SetPageFonts.qml"))
        self.assertNotIn("thumb.activeFocus ? 2", code_of("SetPageAccount.qml"))
        self.assertNotIn("si.activeFocus ? Theme.focusW", code_of("Notes.qml"))
        self.assertNotIn("pic.activeFocus ? Theme.focusW", code_of("NoteRender.qml"))

    def test_the_ring_is_not_shown_under_the_mouse_where_it_was_not_before(self):
        # the Settings list: a click hands the keyboard to the list (sidebar), and the row is ringed only when the ROW has it
        row = code_of("SetIndexRow.qml")
        self.assertIn("active: Theme.mxBleed && nav.activeFocus }", row)
        self.assertNotIn("nav.focusRing && Theme.mxBleed", row)
        self.assertIn("RoseRing { shown: (nav.focusRing || nav.activeFocus) && !(Theme.rose && nav.current) && !Theme.mxBleed", row)
        # a control that knows the pointer brought the focus still keeps the ring back
        self.assertIn("active: tile.activeFocus && !tile.byPointer", code_of("SetDisplayStage.qml"))
        self.assertIn("!dial.byPointer", code_of("ClockDial.qml"))
        # the window buttons take no focus from a tap (a TapHandler gives none), in the part and in AppWindow
        self.assertNotIn("forceActiveFocus", code_of("WinBtn.qml"))

    def test_the_ring_of_calendars_fields_is_not_cut_by_the_rails(self):
        """The ring stands 3 + 1.5 px outside a field. The search field is the first item of a rail that clips at its
        left, top and right; the quick-add field's rail ends at the window's own clip. Each side gets 6 px."""
        s = code_of("CalendarApp.qml")
        f = obj(s, "searchField")
        self.assertIn("anchors.rightMargin: Theme.s3", f)
        slot = obj(s, "searchSlot")
        self.assertIn("Layout.leftMargin: Theme.s3", slot)
        self.assertIn("Layout.topMargin: Theme.s2", slot)       # 4 px + the 2 px the field has above it in its slot
        self.assertIn("implicitHeight: Theme.instBtnH + Theme.s2", slot)
        self.assertIn("anchors.verticalCenter: parent.verticalCenter", f)
        day = obj(s, "dayHost")
        col = day[day.index("ColumnLayout {"):]
        self.assertLess(col.index("anchors.rightMargin: Theme.s3"), col.index("spacing: Theme.s3"))

    CUT = """
        function item(x, y, w, h, clip, layer, parent) {
            return { x: x, y: y, width: w, height: h, clip: !!clip, layer: { enabled: !!layer }, parent: parent || null };
        }
        function ringOn(body, gap) {             // the ring fills its control
            var fr = item(0, 0, body.width, body.height, false, false, body);
            fr.reach = gap > 0 ? gap + 1.5 : 0;
            fr.cut = %s;
            return fr.reach > 0 && fr.cut();
        }
        var win = item(0, 0, 1280, 800, false, false, null), out = {};
        var plain = item(100, 100, 400, 300, false, false, win);
        var clip = item(100, 100, 400, 300, true, false, win);
        var layer = item(100, 100, 400, 300, false, true, win);
        out.room = ringOn(item(20, 20, 160, 32, false, false, plain), 3);
        out.unclipped_edge = ringOn(item(0, 0, 160, 32, false, false, plain), 3);
        out.five = ringOn(item(5, 5, 160, 32, false, false, clip), 3);
        out.under_five = ringOn(item(4.9, 5, 160, 32, false, false, clip), 3);
        out.top = ringOn(item(20, 0, 160, 32, false, false, clip), 3);
        out.left = ringOn(item(4, 20, 160, 32, false, false, clip), 3);
        out.right = ringOn(item(236, 20, 160, 32, false, false, clip), 3);
        out.right_room = ringOn(item(235, 20, 160, 32, false, false, clip), 3);
        out.bottom = ringOn(item(20, 264, 160, 32, false, false, clip), 3);
        out.layer = ringOn(item(20, 0, 160, 32, false, false, layer), 3);
        out.deep = ringOn(item(0, 0, 160, 32, false, false, item(2, 2, 200, 40, false, false, clip)), 3);
        out.deep_room = ringOn(item(0, 0, 160, 32, false, false, item(6, 6, 200, 40, false, false, clip)), 3);
        out.window = ringOn(item(1118, 20, 160, 32, false, false, win), 3);
        out.window_room = ringOn(item(1100, 20, 160, 32, false, false, win), 3);
        out.scrolled = ringOn(item(20, 40, 160, 32, false, false, item(0, -50, 400, 900, false, false, clip)), 3);
        out.scrolled_room = ringOn(item(20, 60, 160, 32, false, false, item(0, -50, 400, 900, false, false, clip)), 3);
        out.on_the_rim = ringOn(item(20, 0, 160, 32, false, false, clip), 0);
        console.log(JSON.stringify(out));
    """

    @unittest.skipUnless(shutil.which("node"), "needs node")
    def test_a_ring_with_no_room_outside_its_control_stands_on_the_rim(self):
        """A ring outside its control is cut by whatever clips the control. The part looks, at every clipping item up to
        the window, and stands on the rim when less than its reach + half a pixel is clear on any side."""
        c = code_of("FocusRing.qml")
        m = re.search(r"\n    function cut\(\): bool \{\n(.*?)\n    \}\n", c, re.S)
        self.assertIsNotNone(m)
        got = node(self.CUT % ("function () {\n" + m.group(1) + "\n}"))
        self.assertEqual(got, {
            "room": False, "unclipped_edge": False,             # an item that does not clip cuts nothing
            "five": False, "under_five": True,                  # 4.5 px of ring + half a pixel
            "top": True, "left": True, "right": True, "right_room": False, "bottom": True,
            "layer": True,                                      # an item drawn through a layer is cut at its bounds too
            "deep": True, "deep_room": False,                   # the clipping item may be any item above
            "window": True, "window_room": False,               # the window clips
            "scrolled": True, "scrolled_room": False,           # a list's content moves under its clipping edge
            "on_the_rim": False,                                # a ring with no gap is on the rim already
        })
        # a binding, so it follows layout, resize and scroll; held while the ring fades out; nothing while it does not show
        self.assertIn("readonly property bool tight: fr.visible && fr.reach > 0 && fr.cut()", c)
        self.assertIn("readonly property real out: fr.tight ? 0 : fr.reach", c)
        self.assertNotIn("mapToItem", c)                        # (a call a binding would not follow)
        self.assertNotIn("Timer", c)

    def test_on_a_white_button_the_ring_with_no_room_is_drawn_dark_inside(self):
        """A white ring on the rim of a white face would not show: there it takes the ink of the button's own label."""
        c = code_of("FocusRing.qml")
        self.assertIn('property color faceInk: "transparent"', c)
        self.assertIn("readonly property bool inked: fr.tight && fr.faceInk.a > 0", c)
        self.assertNotIn("Theme.mbK", c)                        # no dark of its own: the ink is the button's label ink
        self.assertIn("FocusRing { anchors.fill: parent; radius: 8; gap: 3; faceInk: lbl.color; active: b.primary && b.focused }", code_of("MbButton.qml"))
        sb = code_of("SetButton.qml")
        self.assertIn("sourceComponent: FocusRing { active: true; radius: Theme.r1; gap: 3; faceInk: btn._solidInk } }", sb)
        self.assertIn("readonly property color _solidInk: Theme.mbK0", sb)
        self.assertIn("(btn._bSolid ? btn._solidInk : btn._off ? Theme.mbT3 : Theme.mbW)", sb)     # the label's own ink
        # and they are the only rings that stand outside a control besides the pool's own
        gaps = []
        for rel in self.files():
            for line in code_of(rel).splitlines():
                if "FocusRing {" in line and re.search(r"\bgap: [1-9]", line):
                    gaps.append(rel)
        self.assertEqual(sorted(gaps), ["MbButton.qml", "MbPool.qml", "SetButton.qml"])

    def test_the_settings_search_box_is_quiet_at_rest_and_ringed_with_the_keyboard(self):
        s = code_of("Settings.qml")
        box = obj(s, "searchBox")
        self.assertIn("FieldRim { visible: Theme.mxBleed && !search.activeFocus; radius: 12; hot: searchBoxHov.hovered; focused: search.activeFocus; quiet: true }", box)
        self.assertRegex(box, r"MbPool \{ visible: Theme\.mxBleed; anchors\.fill: parent; kind: \"deep\"; radius: 12;[^}]*focused: search\.activeFocus \}")
        rim = code_of("FieldRim.qml")
        self.assertIn("property bool quiet: false", rim)
        rest = float(re.search(r"readonly property real quietRest: ([0-9.]+)", rim).group(1))
        theme = read("Theme.qml")
        usual = float(re.search(r"readonly property real\s+fieldRimRest:\s+(?:highContrast \? [0-9.]+ : )?([0-9.]+)", theme).group(1))
        self.assertLessEqual(rest, usual / 2, "at rest the search box's line is at most half as bright as a field's")
        self.assertGreaterEqual(rest, 0.10, "and still there: a field shows its shape at rest")
        self.assertIn("border.color: rim.quiet && !rim.hot && !rim.focused ? Theme.mbA(rim.quietRest) : Theme.fieldRimInk(rim.hot, rim.focused)", rim)
        # only the Settings search box asks for it; every other field keeps the rim it had
        users = [rel for rel in self.files() if "quiet: true }" in code_of(rel) and "FieldRim {" in code_of(rel) and re.search(r"FieldRim \{[^}]*quiet: true", code_of(rel))]
        self.assertEqual(users, ["Settings.qml"])


if __name__ == "__main__":
    unittest.main(verbosity=1)
