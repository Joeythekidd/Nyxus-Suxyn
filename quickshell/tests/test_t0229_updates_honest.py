#!/usr/bin/env python3
"""T-0229: the Updates page never calls "could not check" up to date.

The page's own check command is pulled out of SetPageUpdates.qml and run against stub
checkers in every exit state the real ones have (nyxus-update: 0 quiet, 10 lines, 2 missing,
1 could-not-refresh; checkupdates: 1 error). Exit 1 must come back as the __NOREACH__ marker,
never as silence, because silence reads as "Everything is up to date". The source must then
turn that marker into words (checkNote) and stop before UpdateWatch.publish, and the firmware
tile must check with the page and wear its own could-not-read face instead of "nothing offered".
"""
import pathlib, re, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
SRC = (QS / "SetPageUpdates.qml").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:300]))
    if not cond: BAD.append(what)

# ── the page's command, as the page runs it ─────────────────────────────────────────────
m = re.search(r'id:\s*checker.*?command:\s*page\.within\(\d+, \["sh",\s*"-c",\n(.*?)\]\)\n', SRC, re.S)
ok(bool(m), "the checker's command is found in the page")
cmd = "".join(re.findall(r"'([^']*)'", m.group(1))) if m else ""

def run_with(stubs):
    with tempfile.TemporaryDirectory(prefix="t0229-upd-") as td:
        b = pathlib.Path(td, "bin"); b.mkdir()
        for name, body in stubs.items():
            f = b / name; f.write_text("#!/bin/sh\n" + body + "\n"); f.chmod(0o755)
        env = {"PATH": str(b) + ":/usr/bin", "NYXUS_BIN_DIR": str(b), "HOME": td, "LANG": "C.UTF-8"}
        r = subprocess.run(["sh", "-c", cmd], env=env, capture_output=True, text=True, timeout=30)
        return r.stdout.strip()

print("the check command against every answer a checker gives")
ok(run_with({"nyxus-update": "exit 1"}) == "__NOREACH__",
   "exit 1 (could not refresh) answers __NOREACH__, never silence", run_with({"nyxus-update": "exit 1"}))
ok(run_with({"nyxus-update": "printf 'a 1 -> 2\\n'; exit 10"}) == "a 1 -> 2",
   "exit 10 hands the waiting lines through")
ok(run_with({"nyxus-update": "exit 0"}) == "",
   "exit 0 with nothing waiting stays quiet (that is the one honest empty)")
ok(run_with({"nyxus-update": "exit 2"}) == "__NOCHECK__",
   "exit 2 (no checker) answers __NOCHECK__")
for how in ("exit 137", "exit 3", "exit 10"):
    ok(run_with({"nyxus-update": how}) == "__NOCHECK__", how + " without a line answers __NOCHECK__, never silence", run_with({"nyxus-update": how}))
ok(run_with({"checkupdates": "exit 1"}) == "__NOREACH__",
   "the checkupdates fallback's exit 1 answers __NOREACH__ too")

print("the page turns the marker into words, not a count")
chk0 = SRC.index("id: checker")
coll = SRC[chk0:SRC.index("readonly property var updateJob")]
coll = coll[coll.index("onAnswered"):]         # past the command string, into what the page does with the answer
reach = coll.find('"__NOREACH__"')
ok(reach >= 0, "the collector knows __NOREACH__")
branch = coll[reach:reach + 1200] if reach >= 0 else ""
ok("checkNote" in branch and "return;" in branch and "UpdateWatch.publish" not in branch[:branch.find("return;")],
   "the __NOREACH__ branch speaks (checkNote) and returns without a count")
ok('page.pkgState = "failed"' in branch[:branch.find("return;")] and "lines.length > 0 && out.length === 0" in branch, "lines without one package among them take that branch too, and the reading is marked failed")
ok(reach < coll.find("UpdateWatch.publish"),
   "the branch stands before the count is published, so no false 0 goes to the bar")

print("the firmware tile")
chk = SRC[SRC.index("function check()"):SRC.index("function check()") + 400]
ok("readFirmware()" in chk and "fw.fresh();" in SRC[SRC.index("function readFirmware()"):][:300], "check() starts the firmware check with the page")
ok(re.search(r'property string fwState: "unread"', SRC) is not None, "the firmware reading has a state, and starts unread")
tile = re.search(r'\{ label: qsTr\("Firmware"\)[^\n]*', SRC)
ok(bool(tile) and re.search(r'fwState === "failed" \? qsTr\("could not be read"\)', tile.group(0)) is not None,
   'an unreadable answer reads "could not be read", never "nothing offered"', tile.group(0)[:200] if tile else "")

print("test_t0229_updates_honest: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
