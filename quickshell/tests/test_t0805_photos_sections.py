#!/usr/bin/env python3
"""T-0229 repair: a failed section call in Photos is never an empty section.

VER-0529: a failed Folders, Places or People call read as "No folders yet", and one failed
main list stuck to listFailed so an empty Recently Deleted claimed it could not be read.
"""
import pathlib, re, sys

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
LIB = (QS / "PhotosLib.qml").read_text(encoding="utf-8")
CARDS = (QS / "PhotosCards.qml").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:220]))
    if not cond: BAD.append(what)

print("every section call owns its failure")
def fn(name):
    f = LIB[LIB.index("function " + name):]
    return f[:f.index("\n    }")]

# r5: a failure stands until a good answer of the same call, so reload() leaves it alone (a second try still under way has
# proved nothing). What must never happen is that it follows the reader to another section: turning to one forgets it
# before that section is asked. test_t0229_photos_states.py walks both in the real page.
ok("listFailed = false" not in fn("reload()"), "asking again does not take the failure back before an answer", fn("reload()")[:300])
ok("listFailed" in fn("forget()") and "trashFailed = false" in fn("forget()"), "forgetting a section forgets its failure", fn("forget()"))
turn = fn("open(section")
ok(0 < turn.find("lib.forget()") < turn.find("lib.reload()"), "another section starts without the last one's failure", turn)
for name in ("albums", "folders", "places", "people", "trash"):
    f = LIB[LIB.index("function load" + name.capitalize() + "()"):]
    f = f[:f.index("\n    function ", 1)]
    ok("lib.%sFailed = !(j && j.ok)" % name in f, "the %s call marks its own failure, and a good answer takes it back" % name, f[:200])

print("the cards never dress a failure as emptiness")
for m in re.finditer(r'SetEmpty \{\n(\s+visible:[^\n]*)', CARDS):
    # r4 renamed the gate per-section (secFailed); either name proves the gate
    ok("listFailed" in m.group(1) or "secFailed" in m.group(1) or "could not" in m.group(1),
       "an empty card stands only without a failure", m.group(1)[:200])
ok('qsTr("These could not be read")' in CARDS, "a failed section says so, with its own card")
ok(re.search(r'These could not be read.*?Try again', CARDS, re.S) is not None, "and offers to try again")

print("test_t0805_photos_sections: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
