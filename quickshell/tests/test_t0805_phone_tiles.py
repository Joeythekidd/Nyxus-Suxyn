#!/usr/bin/env python3
"""T-0229 repair: the phone page's tiles tell the truth.

Four faults from VER-0529: with the cable watch off the page still said "Backs up"; a house
of only Android phones read "Never, DUE" though Android backup is not offered; one phone
trusted by cable and paired over Wi-Fi counted as two; and "every time" read "over 0 days old".
"""
import pathlib, re, sys

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
SRC = (QS / "SetPagePhone.qml").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:220]))
    if not cond: BAD.append(what)

print("one phone, two roads, one count")
ok("countBoth" in SRC, "the page can tell a phone it knows both ways")
pc = re.search(r'readonly property int phoneCount:[^\n]*', SRC)
ok(bool(pc) and "bothCount" in pc.group(0), "the count subtracts phones seen both ways", pc.group(0) if pc else "")

print("backups are an iPhone matter")
ok("countBackable" in SRC and '!== "android"' in SRC, "the page counts phones that can actually back up")
lb = re.search(r'\{ label: qsTr\("Last backup"\),(.*?)\},\n', SRC, re.S)
ok(bool(lb) and "backableCount" in lb.group(1), "Never and DUE stand only when a backable phone is known", (lb.group(1)[:200] if lb else ""))
ok('qsTr("Android backup is not offered")' in SRC, "an Android-only house is told so, in the tile too")

print("the cable watch and the zero day")
wp = re.search(r'\{ label: qsTr\("When plugged in"\),(.*?)\},\n', SRC, re.S)
ok(bool(wp) and "!page.hub" in wp.group(1), 'with the watch off the tile does not say "Backs up"', (wp.group(1)[:200] if wp else ""))
ok(bool(wp) and 'qsTr("every time it is plugged in")' in (wp.group(1) if wp else ""), "backupDays of 0 reads as every time, not over 0 days old")

print("small spots from the same verdict")
ok("kdeReadFail" in SRC and 'qsTr("the phone list could not be read")' in SRC,
   "a failed phone read is not an empty network")
ok('PhoneHub.helperMissing ? qsTr("Cable helper missing")' in SRC, "a missing cable helper is not a watching one")
ok('!page.hub || PhoneHub.helperMissing ? qsTr("Off")' in SRC, "a missing helper cannot back up either")
RD = (QS / "ReaderShelf.qml").read_text(encoding="utf-8")
ok("getFullYear" in RD and 'd === 1 ? qsTr("Yesterday")' in RD, "the Reader goes by the calendar day")
WL = (QS / "Welcome.qml").read_text(encoding="utf-8")
ok("WrapAtWordBoundaryOrAnywhere" in WL, "a very wide name wraps instead of being cut")

print("test_t0805_phone_tiles: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
