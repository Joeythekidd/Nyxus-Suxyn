#!/usr/bin/env python3
"""T-0182: every window and card stands on the glass planet's glass (no extra plum body unless glass_rich is on)."""
import pathlib
import re
import unittest

QS = pathlib.Path(__file__).resolve().parent.parent / "quickshell"


def default_of_rich(name):
    return re.findall(r"^\s*property bool rich:\s*(\S+)", (QS / name).read_text(encoding="utf-8"), re.M)


class SphereGlass(unittest.TestCase):
    def test_the_body_waits_for_glass_rich(self):
        for name in ("StartSlab.qml", "SeptGlassEdge.qml"):
            self.assertEqual(default_of_rich(name), ["Theme.glassRich"], name)

    def test_the_switches_keep_their_tone(self):
        for name in ("MbSwitch.qml", "SetSwitch.qml"):
            self.assertIn("glassTone", (QS / name).read_text(encoding="utf-8"), name)
        self.assertRegex((QS / "Prefs.qml").read_text(encoding="utf-8"), r"property bool glass_tone: true")


if __name__ == "__main__":
    unittest.main()
