#!/usr/bin/env python3
"""stubs-1211 round 2: source-level guards for the checker's findings (D1, HF1, HF2, HF5, HF6).
Run:  python3 -I tests/test_stubs_r2_1211.py <worktree>      (reads only; touches nothing)"""
import re, sys, os
WT = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
rd = lambda f: open(os.path.join(WT, f)).read()
fails = 0
def check(name, cond):
    global fails
    print(("ok   " if cond else "FAIL ") + name); fails += 0 if cond else 1

h = rd("SetPageHealth.qml")
check("D1 stamp is stored with the 12/24-hour format (timeFmt)", "page.doctorStamp = Qt.formatDateTime(new Date(), Prefs.timeFmt)" in h)
check("D1 the 'checked at' row does not cut the stamp", "doctorStamp.substring" not in h and "doctorStamp.slice" not in h)
bad = []
for f in os.listdir(WT):
    if not f.endswith(".qml"): continue
    s = rd(f)
    for m in re.finditer(r"(stampedAt|checkedAt|fwAt|analyseNote|doctorStamp)\s*\.\s*(substring|slice|left|mid|split)\s*\(", s):
        bad.append(f + ":" + m.group(0))
check("D1 no formatted time stamp is cut anywhere (%s)" % (bad or "none"), not bad)

u = rd("SetPageUpdates.qml")
i = u.index('title: qsTr("Update channel")'); blk = u[i:i + 900]
caps = re.findall(r'qsTr\("([^"]+)"\)', blk.split("sub:")[1].split("SetChoice")[0])
check("HF1 channel row caption is ONE sentence (the row shows only the first), reason first", caps and all(not re.search(r"[.!?]\s+\S", c) for c in caps) and all("update source" in c or "testing source" in c for c in caps))
check("HF1 channel row captions fit one line (<= 70 chars)", caps and all(len(c) <= 70 for c in caps))

f = rd("FlyCard.qml"); s = rd("Sys.qml")
check("HF2 DND tile state uses the short mode name", "Sys.modeShort" in f and 'case "dnd"' in f and "Sys.modeLabel).arg(fly.notifCount)" not in f)
check("HF2 full name kept for the accessible description", "stateFull" in f and "Sys.modeLabel" in f)
check("HF2 Sys has modeShort Focus/Game", re.search(r'modeShort[^\n]*qsTr\("Game"\)[^\n]*qsTr\("Focus"\)', s) is not None)

c = rd("ClockApp.qml")
check("HF5 Focus-timer start phase guarded by !Sys.modeHold", re.search(r"if \(win\.focus\.dnd && !Sys\.modeHold\) Sys\.dnd = phase", c) is not None)
check("HF5 Focus-timer stop guarded by !Sys.modeHold", re.search(r"if \(win\.focus\.dnd && !Sys\.modeHold\) Sys\.dnd = !!win\.focusRun\.dndWas", c) is not None)
check("HF5 no unguarded dndWas write left", len(re.findall(r"Sys\.dnd = [^;]*dndWas", c)) == 2 and len(re.findall(r"!Sys\.modeHold\) Sys\.dnd = [^;]*dndWas", c)) == 2)

check("HF6 modes set queues while not hydrated", re.search(r"if \(!sys\._dndReady\) \{ sys\._modeQueue\.push", s) is not None)
hy = s[s.index("function hydrateDnd"):]; hy = hy[:hy.index("onDndChanged")]
check("HF6 hydrateDnd drains the queue AFTER reading the saved modes", hy.find("_modeQueue") > hy.index("sys.focusMode = f") and "applyModeAction" in hy)
check("HF6 hydrateDnd sets _dndReady before applying (so the queued mode is saved)", 0 <= hy.index("_dndReady = true") < hy.find("applyModeAction") )
print("PASS" if not fails else "FAILED"); sys.exit(1 if fails else 0)
