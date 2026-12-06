"""python3 -I tests/test_pick_close_q001f.py — static guard for Q-001f (2026-12-05 browser freeze).

A Files window closed by the compositor (Super+Q) under a Save dialog left Bus.filesOpen true behind a window
that could never show again, so every later dialog was invisible and the asking app waited for ever.
The behaviour is proven by use in the fence; this test keeps the four load-bearing lines from drifting back.
"""
import re, sys, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def block(text, start, opener="{"):
    """The brace-balanced block that starts at the first `opener` after `start`."""
    i = text.index(start)
    j = text.index(opener, i)
    depth = 0
    for k in range(j, len(text)):
        if text[k] == "{":
            depth += 1
        elif text[k] == "}":
            depth -= 1
            if depth == 0:
                return text[i:k + 1]
    raise AssertionError("unbalanced block after " + start)


class AppWindowClose(unittest.TestCase):
    def setUp(self):
        self.src = (ROOT / "AppWindow.qml").read_text(encoding="utf-8")
        self.h = block(self.src, "onVisibleChanged:")

    def test_binding_restored_in_both_branches(self):
        # consumer cleared `open` -> rebind now; consumer kept it -> rebind on the next turn (shows its question)
        self.assertIn("if (!win.open) win._rebindVisible();", self.h)
        self.assertIn("reshowTimer.restart()", self.h)
        self.assertNotIn("Qt.callLater(win._rebindVisible)", self.src, "Q-001g: re-show only after the close finished")
        rs = block(self.src, "function _reshow()")
        self.assertIn("win.visible = false;", rs)
        self.assertIn("reshowCheck.restart();", rs)
        rb = block(self.src, "function _rebindVisible()")
        self.assertIn("win.visible = Qt.binding(function () { return win.open; });", rb)

    def test_open_never_assigned(self):
        # assigning `open` would cut the consumer's binding to its Bus flag
        self.assertIsNone(re.search(r"\bwin\.open\s*=[^=]", self.src))


class AppSheetKeys(unittest.TestCase):
    def test_question_takes_keys_back_on_reactivation(self):
        # Q-001g: a window re-shown after Super+Q has a new surface; its question must answer Escape / Return
        src = (ROOT / "AppSheet.qml").read_text(encoding="utf-8")
        self.assertIn("Window.onActiveChanged: if (Window.active && sh.shown) Qt.callLater(sh.takeKeysBack)", src)
        tk = block(src, "function takeKeysBack()")
        self.assertIn("if (!sh.shown) return;", tk)
        self.assertIn("sh.forceActiveFocus();", tk)


class FilesPick(unittest.TestCase):
    def setUp(self):
        self.src = (ROOT / "Files.qml").read_text(encoding="utf-8")

    def test_close_during_dialog_is_cancel_and_closed(self):
        d = block(self.src, "onDismissed:")
        self.assertIn("win.finishPick(false)", d)
        self.assertNotIn("return", d, "a close must always end with the window closed")
        self.assertTrue(d.rstrip("} \n").endswith("Bus.filesOpen = false;"))

    def test_dialog_is_raised(self):
        sp = block(self.src, "function startPick(")
        self.assertGreaterEqual(sp.count("win.raisePick()"), 2, "both the new dialog and the 'busy' path raise it")
        rp = block(self.src, "function raisePick()")
        self.assertIn("WinCtl.focus(a)", rp)
        self.assertIn("onHyprAddressChanged: if (win.pickRaise", self.src)

    def test_busy_raises_once_per_request(self):
        # Q-001g HF1: the portal retries every 150 ms; raising on each retry trapped focus
        sp = block(self.src, "function startPick(")
        self.assertIn("if (String(outPath) !== win.pickBusyFrom) { win.pickBusyFrom = String(outPath); win.raisePick(); }", sp)
        fp = block(self.src, "function finishPick(")
        self.assertIn('win.pickBusyFrom = "";', fp)

    def test_pickstate_reports_mapped_and_owner(self):
        ps = block(self.src, "function pickstate()")
        self.assertIn('"mapped": win.pickMode && win.pickMapped', ps)
        self.assertIn('"out": win.pickOut', ps)


if __name__ == "__main__":
    unittest.main()
