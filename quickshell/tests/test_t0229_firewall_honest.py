#!/usr/bin/env python3
"""T-0229: the Firewall page never calls a failed read "off".

nyxus-secure is the only voice that knows whether the firewall is set on. When it is missing,
dies, or answers without a firewall= line, the page must stand on "unknown" — its own face,
dim, with Try again — and never offer Turn on against a state nobody read. Unreadable zone
rules must not become "Let in 0" either. All of it is pinned in the page's source.
"""
import pathlib, re, sys

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1])
SRC = (QS / "SetPageFirewall.qml").read_text(encoding="utf-8")
BAD = []

def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:240]))
    if not cond: BAD.append(what)

print("the state is three-valued, not two")
m = re.search(r'readonly property string fwState:(.*?)\n\n', SRC, re.S)
expr = m.group(1) if m else ""
ok('"unknown"' in expr, "fwState knows unknown")
ok(0 <= expr.find('"unknown"') < expr.find('"off"'), "unknown is decided before off, so a dead reader cannot read as off")
ok("page.waits(page.secState) || page.waits(page.probeState)" in expr, "checking waits for nyxus-secure and for the systemd probe, not for one alone")
ok('page.secState === "failed" || page.probeState === "failed" ? "unknown"' in expr, "and one of them failing is not knowing")

print("every way the reader fails is caught")
st = SRC[SRC.index("id: st"):SRC.index("id: apply")]
ok("good = code === 0 && !!m" in st and 'page.secState = good ? "good" : "failed"' in st, "a reader that exits badly, or an answer without firewall=on or off, sets the failure")
jd = SRC[SRC.index("function judge()"):][:260]
ok('page.secState = "reading"; page.probeState = "reading";' in jd and "st.fresh(); backendProbe.fresh();" in jd,
   "both answers the firewall is judged from go to reading together and are taken from runs that begin now (VER-0561)")
rel = SRC[SRC.index("function reload()"):][:400]
ok("page.judge();" in rel and 'page.lisState = "reading"' in rel and 'page.listsFor = "";' in rel and "page.again(page.secState)" not in SRC and "page.again(page.probeState)" not in SRC,
   "shown again, Try again and a change made here: no answer from before stands, not a failed one (VER-0554) and not a good one (VER-0561)", rel)
rs = SRC[SRC.index("onReshown: {"):][:400]
ok("page.reload();" in rs, "and it is what happens when Settings is shown again", rs)
rd = SRC[SRC.index("component Reading: Process"):][:1200]
ok("onRunningChanged" in rd and "property int _code: -1" in rd, "a reader that is not there at all answers too (Quickshell sends no exited then)")

print("the faces under unknown")
ok('qsTr("The firewall could not be read")' in SRC, "the hero says could not be read")
pt = SRC[SRC.index("readonly property string pressText:"):][:300]
ok(0 <= pt.find('"unknown" ? qsTr("Try again")') < pt.find('qsTr("Turn on")'), "the button's word answers unknown before it ever says Turn on", pt)
ok(len(re.findall(r"\btext: page\.pressText\b", SRC)) == 2 and SRC.count("onClicked: page.press()") == 2, "both buttons say that word and make that press")
pr = SRC[SRC.index("function press()"):][:200]
ok(re.search(r'function press\(\) \{\s*if \(page\.fwState === "unknown"\) \{ page\.reload\(\); return; \}', pr) is not None,
   "a press under unknown rereads and changes nothing", pr)

print("rules that cannot be read")
ok('page.listsState = good ? "good" : "failed"' in SRC, "a failed zone read is marked")
lin = re.search(r'\{ label: qsTr\("Let in"\).*?\}', SRC, re.S)
ok(bool(lin) and "page.listsGood ? String(" in lin.group(0) and 'qsTr("could not be read")' in lin.group(0),
   'the hero shows no number for unreadable rules, and says "could not be read"', lin.group(0)[:200] if lin else "")

print("test_t0229_firewall_honest: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
