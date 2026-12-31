#!/usr/bin/env python3
"""T-0331: shell reliability fixes (PRP-0434, PRP-0478) and T-0260 Drives plan guard regression."""
from __future__ import annotations

import ast
import json
import re
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
DESKTOP_PY = REPO / "opt" / "nyxus" / "desktop" / "nyxus_desktop.py"
FIREWALL_QML = REPO / "quickshell" / "SetPageFirewall.qml"
DRIVES_QML = REPO / "quickshell" / "SetPageDrives.qml"


def _load_desktop_setting_helpers(cfg_dir: Path) -> dict:
    """Load the real _setting_on, glass_rich_on, and glass_tone_on functions from nyxus_desktop.py."""
    src = DESKTOP_PY.read_text(encoding="utf-8")
    tree = ast.parse(src, filename=str(DESKTOP_PY))
    wanted = {"_setting_on", "glass_rich_on", "glass_tone_on"}
    body = [
        node
        for node in tree.body
        if isinstance(node, ast.FunctionDef) and node.name in wanted
    ]
    if {n.name for n in body} != wanted:
        raise AssertionError(f"Expected {wanted}, found {[n.name for n in body]}")
    ns: dict = {"json": json, "CFG_DIR": cfg_dir}
    exec(compile(ast.Module(body=body, type_ignores=[]), str(DESKTOP_PY), "exec"), ns)
    return ns


def _extract_braced(src: str, start: int) -> str:
    """Return the balanced braced block starting at `start` (where src[start] == '{')."""
    depth = 0
    for idx in range(start, len(src)):
        ch = src[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return src[start : idx + 1]
    raise AssertionError(f"Unclosed block starting at {start}")


def _extract_qml_block(src: str, anchor: str) -> str:
    """Return the braced block enclosing `anchor`."""
    pos = src.index(anchor)
    return _extract_braced(src, src.rindex("{", 0, pos))


def _extract_fn_block(src: str, signature: str) -> str:
    """Return the braced body following `signature`."""
    pos = src.index(signature)
    return _extract_braced(src, src.index("{", pos))


class TestGlassRichDefault(unittest.TestCase):
    """PRP-0434: nyxus_desktop.py glass_rich defaults to False while other _setting_on keys keep default True."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.cfg_dir = Path(self._tmp.name)
        self.ns = _load_desktop_setting_helpers(self.cfg_dir)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _write_settings(self, payload: object) -> None:
        (self.cfg_dir / "settings.json").write_text(json.dumps(payload), encoding="utf-8")

    def test_missing_file_defaults(self) -> None:
        self.assertFalse(self.ns["glass_rich_on"]())
        self.assertTrue(self.ns["glass_tone_on"]())
        self.assertTrue(self.ns["_setting_on"]("any_other_key"))
        self.assertFalse(self.ns["_setting_on"]("any_other_key", False))

    def test_missing_key_defaults(self) -> None:
        self._write_settings({"schema_version": 5, "look_set": "ice"})
        self.assertFalse(self.ns["glass_rich_on"]())
        self.assertTrue(self.ns["glass_tone_on"]())

    def test_corrupt_or_non_dict_settings_falls_back_to_default(self) -> None:
        (self.cfg_dir / "settings.json").write_text("{not valid json", encoding="utf-8")
        self.assertFalse(self.ns["glass_rich_on"]())
        self.assertTrue(self.ns["glass_tone_on"]())

        self._write_settings(["not", "a", "dict"])
        self.assertFalse(self.ns["glass_rich_on"]())
        self.assertTrue(self.ns["glass_tone_on"]())

    def test_explicit_glass_rich_values(self) -> None:
        for truthy in (True, "true", "TRUE", "1", "on", "yes"):
            self._write_settings({"glass_rich": truthy})
            self.assertTrue(self.ns["glass_rich_on"](), f"expected True for {truthy!r}")

        for falsy in (False, "false", "FALSE", "0", "off", "no"):
            self._write_settings({"glass_rich": falsy})
            self.assertFalse(self.ns["glass_rich_on"](), f"expected False for {falsy!r}")

    def test_null_and_unknown_values_use_key_default(self) -> None:
        for val in (None, "", "maybe"):
            self._write_settings({"glass_rich": val, "glass_tone": val})
            self.assertFalse(self.ns["glass_rich_on"](), f"expected False for {val!r}")
            self.assertTrue(self.ns["glass_tone_on"](), f"expected True for {val!r}")

    def test_glass_tone_can_be_disabled(self) -> None:
        for falsy in (False, "false", "0", "off", "no"):
            self._write_settings({"glass_tone": falsy})
            self.assertFalse(self.ns["glass_tone_on"](), f"expected False for {falsy!r}")

    def test_rich_css_comment_matches_false_default(self) -> None:
        src = DESKTOP_PY.read_text(encoding="utf-8")
        idx = src.index("DESK_ICON_CSS_RICH =")
        banner = src[max(0, idx - 500) : idx]
        self.assertIn("default false", banner)
        self.assertNotIn("default true", banner)


class TestFirewallApplyTimeout(unittest.TestCase):
    """PRP-0478: SetPageFirewall.qml apply bounds pkexec with timeout -k 5 60 and handles exit 124/137."""

    def test_apply_command_has_timeout_wrapper(self) -> None:
        src = FIREWALL_QML.read_text(encoding="utf-8")
        block = _extract_qml_block(src, "id: apply")
        cmd_match = re.search(r"command:\s*\[([^\]]+)\]", block, re.S)
        self.assertIsNotNone(cmd_match, "apply Reading must declare a command array")
        cmd_body = cmd_match.group(1)
        tokens = re.findall(r'"([^"]+)"|page\.\w+', cmd_match.group(1))
        self.assertIn("timeout", tokens)
        self.assertIn("-k", tokens)
        self.assertIn("5", tokens)
        self.assertIn("60", tokens)
        self.assertIn("/usr/bin/pkexec", tokens)
        # Verify exact sequence: "env", page.rootPath, "timeout", "-k", "5", "60", "/usr/bin/pkexec", "nyxus-secure", "apply"
        self.assertRegex(
            cmd_body,
            r'"env"\s*,\s*page\.rootPath\s*,\s*"timeout"\s*,\s*"-k"\s*,\s*"5"\s*,\s*"60"\s*,(?:\s*//[^\n]*)?\s*"/usr/bin/pkexec"\s*,\s*"nyxus-secure"\s*,\s*"apply"\s*,\s*page\.applySpec',
        )

    def test_apply_handles_timeout_exit_codes_and_reloads(self) -> None:
        src = FIREWALL_QML.read_text(encoding="utf-8")
        block = _extract_qml_block(src, "id: apply")
        self.assertRegex(block, r"code\s*===\s*124\s*\|\|\s*code\s*===\s*137")
        self.assertIn(
            'qsTr("No answer to the password prompt within a minute, so nothing was changed.")',
            block,
        )
        self.assertIn("page.lastOk = code === 0;", block)
        self.assertIn("page.reload();", block)


class TestDrivesFormatPlanGuards(unittest.TestCase):
    """Regression guard confirming T-0260 stale-plan protections stay intact in SetPageDrives.qml."""

    def test_drives_format_plan_tracks_generation_and_path(self) -> None:
        src = DRIVES_QML.read_text(encoding="utf-8")
        self.assertIn("id: planAsk", src)
        self.assertIn("property int askNo:", src)
        self.assertIn("property string fmtPath:", src)

        open_block = _extract_fn_block(src, "function openFormat(disk)")
        self.assertIn("page.fmtPath = disk.path;", open_block)
        self.assertIn("page.plan = null;", open_block)
        self.assertIn("page.askPlan();", open_block)

        drop_block = _extract_fn_block(src, "function dropAsk()")
        self.assertIn("page.askNo++;", drop_block)
        self.assertIn("page.asker.signal(9);", drop_block)

        ask_block = _extract_fn_block(src, "function askPlan()")
        self.assertIn("page.dropAsk();", ask_block)
        self.assertIn("planAsk.createObject(page, { no: page.askNo, path: page.fmtPath })", ask_block)

        take_block = _extract_fn_block(src, "function takePlan(no, path, text)")
        self.assertIn("if (no !== page.askNo || path !== page.fmtPath)", take_block)
        self.assertIn("v.disk.path !== path", take_block)

        self.assertIn("page.plan.disk.path === page.fmtPath", src)


if __name__ == "__main__":
    unittest.main()
