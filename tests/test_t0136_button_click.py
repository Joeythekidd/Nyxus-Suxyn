#!/usr/bin/env python3
"""T-0136 (PRP-0195): a click on a button does not also click what lies under it.

The real SetButton, loaded headless over a clickable area and over a row that takes taps (the way a question's
buttons lie over a list), is clicked with synthesized mouse events. Run: python3 tests/test_t0136_button_click.py
"""
import pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker  # noqa: E402

ENTRY = r'''
import Quickshell
import QtQuick
import QtTest
ShellRoot {
    id: root
    property int under: 0
    property int tapped: 0
    property int clicked: 0
    FloatingWindow {
        id: win
        implicitWidth: 500
        implicitHeight: 200
        // what lies under a question: a list that takes taps, and a clickable area
        MouseArea { anchors.fill: parent; onClicked: root.under++ }
        Item { x: 0; y: 0; width: 300; height: 90; TapHandler { onTapped: root.tapped++ } }
        SetButton { id: button; x: 40; y: 40; text: "Delete"; onClicked: root.clicked++ }
        // and the row the button sits IN, which opens something when tapped (SetRow, a list card)
        Item {
            id: row
            y: 100; width: 300; height: 60
            TapHandler { onTapped: root.tapped++ }
            SetButton { id: sure; x: 40; y: 10; text: "Delete"; danger: true; onClicked: root.clicked++ }
        }
        TestCase { id: hand; name: "hand"; when: false }
    }
    function counts(step) {
        console.log("T0136 " + JSON.stringify({ step: step, clicked: root.clicked, under: root.under, tapped: root.tapped, w: button.width }));
        root.clicked = 0; root.under = 0; root.tapped = 0;
    }
    Timer {
        interval: 2500; running: true
        onTriggered: {
            hand.mouseClick(button, button.width / 2, button.height / 2);
            root.counts("button");
            hand.mouseClick(sure, sure.width / 2, sure.height / 2);
            root.counts("danger-first");
            hand.mouseClick(row, 250, 30);
            root.counts("beside");
            hand.mousePress(button, 10, 10);
            hand.mouseRelease(button, button.width + 60, 10);
            root.counts("slid-off");
            Qt.quit();
        }
    }
}
'''

ok, finish = checker("test_t0136_button_click")
out, errs, log = run(ENTRY)
if out is None:
    ok(False, "the real run could not start: %s" % errs)
    finish()
ok(errs == "", "no QML error %s" % errs)
g = lambda step: out.get(step) or {}
ok(g("button").get("clicked") == 1, "the click reaches the button (%s)" % g("button"))
ok((g("button").get("under"), g("button").get("tapped")) == (0, 0), "and nothing under it (%s)" % g("button"))
ok((g("danger-first").get("under"), g("danger-first").get("tapped")) == (0, 0), "the first click of a delete question hits nothing under it (%s)" % g("danger-first"))
ok(g("beside").get("tapped") == 1 and g("beside").get("clicked") == 0, "beside the button the row still takes its tap (%s)" % g("beside"))
ok(g("slid-off").get("clicked") == 0, "a press that slides off the button does not click it (%s)" % g("slid-off"))
finish()
