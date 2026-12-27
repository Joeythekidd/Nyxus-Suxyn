#!/usr/bin/env python3
"""T-0139: what Settings > Backup says about the encrypted backup agrees with bin/nyxus-restic-backup.
The two expressions are taken from the page as it is and run with node.

    python3 -I tests/test_t0139_backup_page.py
"""
import json
import re
import shutil
import subprocess
import unittest
from pathlib import Path

PAGE = (Path(__file__).resolve().parent.parent / "quickshell" / "SetPageBackup.qml").read_text()
NODE = shutil.which("node")


@unittest.skipUnless(NODE, "node not installed")
class BackupPage(unittest.TestCase):
    def js(self, body, page):
        src = f"const qsTr = s => s; const page = {json.dumps(page)}; console.log(JSON.stringify((() => {{{body}}})()));"
        p = subprocess.run([NODE, "-e", src], capture_output=True, text=True, timeout=30)
        self.assertEqual(p.returncode, 0, p.stderr)
        return json.loads(p.stdout)

    def test_password_with_outer_spaces_is_refused_while_typing(self):
        body = re.search(r"readonly property string rbPwProblem: \{\n(.*?)\n    \}\n", PAGE, re.S).group(1)
        for pw in (" leading space", "trailing space ", "trailing tab\t", "nbsp at the end\u00a0"):
            self.assertIn("start or end with a space", self.js(body, {"rbPw1": pw, "rbPw2": pw}), repr(pw))
        self.assertEqual(self.js(body, {"rbPw1": "inner spaces are fine", "rbPw2": "inner spaces are fine"}), "")
        self.assertIn("8 characters", self.js(body, {"rbPw1": "short", "rbPw2": "short"}))
        self.assertIn("do not match", self.js(body, {"rbPw1": "long enough", "rbPw2": "long enougj"}))

    def test_no_green_shield_before_the_first_backup(self):
        expr = re.search(r'\n            icon: (page\.rb[^\n]*"shieldok"[^\n]*)\n', PAGE).group(1)
        for last, overdue, icon in ((None, False, "warn"), (None, True, "warn"),
                                    ({"when": "x"}, True, "warn"), ({"when": "x"}, False, "shieldok")):
            self.assertEqual(self.js("return " + expr, {"rbLast": last, "rbStatus": {"overdue": overdue}}), icon)
        self.assertEqual(self.js("return " + expr, {"rbLast": None, "rbStatus": None}), "warn")

    def test_the_full_disk_sentence_is_the_tools_and_translated(self):
        tool = (Path(__file__).resolve().parent.parent / "bin" / "nyxus-restic-backup").read_text()
        said = re.search(r'^HOME_FULL = "(.*)"$', tool, re.M).group(1)
        body = re.search(r"\n    function rbProblem\(st\) \{\n(.*?)\n    \}\n", PAGE, re.S).group(1)
        self.assertEqual(body.count(json.dumps(said)), 2)
        for lang in ("es", "fr"):
            rows = (Path(__file__).resolve().parent.parent / "quickshell/i18n" / f"{lang}.tsv").read_text().splitlines()
            self.assertEqual(len([r for r in rows if r.startswith(said + "\t")]), 1, lang)
        src = (f"const qsTr = s => 'TRANSLATED'; const f = st => {{{body}}};"
               f"console.log(JSON.stringify([null, {{}}, {{problem: 'x'}}, {{problem: 'x ' + {json.dumps(said)}}}].map(f)))")
        p = subprocess.run([NODE, "-e", src], capture_output=True, text=True, timeout=30)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(json.loads(p.stdout), ["", "", "x", "x TRANSLATED"])


if __name__ == "__main__":
    unittest.main()
