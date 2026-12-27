#!/usr/bin/env python3
"""T-0136 (PRP-0297): with the default settings the focus timer gives its long break.

The real Clock window, loaded headless, is taken through whole sessions phase by phase.
Run: python3 tests/test_t0136_focus_long_break.py   (exit 0 = PASS)
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker  # noqa: E402

ENTRY = r'''
import Quickshell
import QtQuick
ShellRoot {
    id: root
    ClockApp { id: clock }
    property var said: []
    Connections {
        target: Sys
        function onNotified(summary, body, appName) { if (appName === "Focus") root.said.push(summary); }
    }
    // one whole session: every phase as it comes, ended the way the timer ends it
    function session(cfg) {
        clock.focus = Object.assign({ work: 25, short: 5, long: 15, every: 4, rounds: 4, dnd: false, auto: true, chime: false }, cfg);
        root.said = [];
        clock.focusStart();
        var seen = [];
        for (var i = 0; i < 40 && clock.focusRun; i++) {
            var r = clock.focusRun;
            seen.push(r.phase.charAt(0) + r.round);
            clock.advance(r);
            clock.phaseToast(r);
        }
        return { phases: seen.join(" "), last: root.said.length ? root.said[root.said.length - 1] : "", open: clock.focusRun !== null };
    }
    Timer {
        interval: 2500; running: true
        onTriggered: {
            var plans = { def: {}, two: { rounds: 2 }, five: { rounds: 5 }, eight: { rounds: 8 } };
            for (var name in plans)
                console.log("T0136 " + JSON.stringify(Object.assign({ step: name }, root.session(plans[name]))));
            Qt.quit();
        }
    }
}
'''

ok, finish = checker("test_t0136_focus_long_break")
out, errs, log = run(ENTRY)
if out is None:
    ok(False, "the real run could not start: %s" % errs)
    finish()
ok(errs == "", "the Clock runs with no QML error %s" % errs)
g = lambda step, key="phases": (out.get(step) or {}).get(key)
ok(g("def") == "w1 s1 w2 s2 w3 s3 w4 l4", "default session: the long break follows the fourth block (%s)" % g("def"))
ok(g("def", "open") is False and g("def", "last") == "Focus session complete", "and the session ends, and says so (%s)" % out.get("def"))
ok(g("two") == "w1 s1 w2" and g("two", "last") == "Focus session complete", "two blocks: no long break, it ends at the last block (%s)" % out.get("two"))
ok(g("five") == "w1 s1 w2 s2 w3 s3 w4 l4 w5", "five blocks: the long break is in the middle, as before (%s)" % g("five"))
ok(g("eight") == "w1 s1 w2 s2 w3 s3 w4 l4 w5 s5 w6 s6 w7 s7 w8 l8", "eight blocks: a long break after each four (%s)" % g("eight"))
finish()
