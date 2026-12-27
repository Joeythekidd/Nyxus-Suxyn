#!/usr/bin/env python3
"""T-0229: the Storage page never invents an empty disk.

When df answers nothing, the hero must say the disk could not be read — not sit on
"Reading the system disk" forever over a bar that reads as 0% used and 100% free.
And the trim rows must not claim "nothing to trim", "the Trash is empty" or
"nothing cached" before anything was measured.
"""
import pathlib, re, sys

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
SRC = (QS / "SetPageStorage.qml").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:240]))
    if not cond: BAD.append(what)

print("a df that answers nothing")
ok('property string dfState: "unread"' in SRC, "the page knows whether df has answered")
ok(re.search(r'page\.rootLine = good \? line : "";\s*\n\s*page\.dfState = good \? "good" : "failed";', SRC) is not None,
   "the reading's state is set where the answer lands")
ok('qsTr("The disk could not be read")' in SRC, "the hero has a could-not-be-read face")
t = re.search(r'title: !known \? [^\n]*', SRC)
ok(bool(t) and "dead ?" in t.group(0) and 'readonly property bool dead: page.dfState === "failed"' in SRC, "that face stands when df answered and nothing came", t.group(0)[:200] if t else "")
ok('qsTr("df did not answer, so nothing here is measured or guessed")' in SRC, "the sub says why, in plain words")
bar = re.search(r'live: SetStorageBar \{[^\n]*', SRC)
ok(bool(bar) and "visible: stHero.known" in bar.group(0),
   "the bar is not drawn at all until the disk is known, so no 0%-used lie", bar.group(0)[:200] if bar else "")

print("the rows before anything was measured")
for phrase in ('qsTr("Trims the system journal down to its newest 200 MB · not measured yet")',
               'qsTr("Files you deleted · not measured yet")',
               'qsTr("Picture previews · not measured yet")'):
    ok(phrase in SRC, "a resting row says not measured yet: " + phrase[7:45])
# each claim stands at the end of its row's sub, behind "still reading" AND behind "this tool gave no answer"
for row, key in (("nothing to trim now", "JOURNAL"), ("the Trash is empty", "TRASH"), ("nothing cached now", "THUMBS")):
    at = SRC.index(row)
    m = SRC[SRC.rindex("sub:", 0, at):at]
    ok("page.waits(page.measureState) ?" in m and re.search(r"!\w+\.sized \?", m) is not None and m.count("\n") <= 4,
       'the claim "%s" is gated on its own reading' % row, m[:300])
    ok('readonly property bool sized: page.known("%s")' % key in SRC, "and that reading is %s, not the measuring as a whole" % key)

print("test_t0229_storage_honest: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
