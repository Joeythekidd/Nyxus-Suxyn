#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0329 / PRP-0575: Calamares QSS passphrase-input bounds + launch-kit docs/templates."""
from __future__ import annotations

import os
import re
import unittest
from pathlib import Path

import yaml

REPO = Path(__file__).resolve().parent.parent
QSS_PATH = REPO / "installer/calamares/branding/nyxus/stylesheet.qss"
ISSUE_DIR = REPO / ".github/ISSUE_TEMPLATE"
SUPPORT_PATH = REPO / "SUPPORT.md"
REPO_URL = "https://github.com/Joeythekidd/Nyxus-Suxyn"


def strip_qss_comments(text: str) -> str:
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def parse_qss_rules(text: str) -> list[tuple[list[str], dict[str, str]]]:
    cleaned = strip_qss_comments(text)
    rules: list[tuple[list[str], dict[str, str]]] = []
    for sel_block, body in re.findall(r"([^{}]+)\{([^{}]*)\}", cleaned):
        selectors = [s.strip() for s in sel_block.split(",") if s.strip()]
        decls: dict[str, str] = {}
        for key, val in re.findall(r"([\w-]+)\s*:\s*([^;]+);", body):
            decls[key.strip().lower()] = val.strip()
        rules.append((selectors, decls))
    return rules


def effective_decls(rules: list[tuple[list[str], dict[str, str]]], selector: str) -> dict[str, str]:
    merged: dict[str, str] = {}
    for selectors, decls in rules:
        if selector in selectors:
            merged.update(decls)
    return merged


def parse_px(value: str) -> int:
    m = re.fullmatch(r"(\d+)\s*(?:px)?", value.strip())
    if not m:
        raise ValueError(f"expected px length, got {value!r}")
    return int(m.group(1))


def parse_vertical_padding(decls: dict[str, str]) -> tuple[int, int]:
    top = bottom = 0
    if "padding" in decls:
        parts = [parse_px(p) for p in decls["padding"].split()]
        if len(parts) == 1:
            top = bottom = parts[0]
        elif len(parts) == 2:
            top = bottom = parts[0]
        elif len(parts) == 3:
            top, bottom = parts[0], parts[2]
        elif len(parts) == 4:
            top, bottom = parts[0], parts[2]
        else:
            raise ValueError(f"unexpected padding value: {decls['padding']!r}")
    if "padding-top" in decls:
        top = parse_px(decls["padding-top"])
    if "padding-bottom" in decls:
        bottom = parse_px(decls["padding-bottom"])
    return top, bottom


def parse_border_width(decls: dict[str, str]) -> int:
    if "border" in decls:
        m = re.search(r"\b(\d+)px\b", decls["border"])
        return int(m.group(1)) if m else 0
    if "border-width" in decls:
        return parse_px(decls["border-width"])
    return 0


class TestCalamaresQss(unittest.TestCase):
    def test_balanced_braces_and_comments(self):
        raw = QSS_PATH.read_text(encoding="utf-8")
        self.assertEqual(raw.count("/*"), raw.count("*/"), "unbalanced QSS block comments")
        cleaned = strip_qss_comments(raw)
        depth = 0
        for ch in cleaned:
            if ch == "{":
                depth += 1
            elif ch == "}":
                depth -= 1
                self.assertGreaterEqual(depth, 0, "closing brace without matching opening brace")
        self.assertEqual(depth, 0, "unclosed QSS rule block")
        rules = parse_qss_rules(raw)
        self.assertGreater(len(rules), 20)

    def test_qlineedit_vertical_bounds_prevent_clipping(self):
        rules = parse_qss_rules(QSS_PATH.read_text(encoding="utf-8"))
        rest = effective_decls(rules, "QLineEdit")
        focus = {**rest, **effective_decls(rules, "QLineEdit:focus")}

        self.assertIn("min-height", rest)
        min_h = parse_px(rest["min-height"])
        pad_top, pad_bot = parse_vertical_padding(rest)
        border_rest = parse_border_width(rest)

        self.assertLessEqual(min_h, 24, f"QLineEdit min-height {min_h}px exceeds safe non-clipping bound")
        self.assertLessEqual(pad_top, 4, f"QLineEdit padding-top {pad_top}px exceeds safe bound")
        self.assertLessEqual(pad_bot, 4, f"QLineEdit padding-bottom {pad_bot}px exceeds safe bound")

        total_rest = min_h + pad_top + pad_bot + 2 * border_rest
        self.assertLessEqual(
            total_rest, 30, f"QLineEdit total box height {total_rest}px would clip in EncryptWidget"
        )

        f_top, f_bot = parse_vertical_padding(focus)
        border_focus = parse_border_width(focus)
        total_focus = parse_px(focus["min-height"]) + f_top + f_bot + 2 * border_focus
        self.assertEqual(
            total_focus,
            total_rest,
            f"QLineEdit:focus height ({total_focus}px) differs from rest height ({total_rest}px)",
        )

    def test_qlineedit_renders_unclipped_in_30px_encrypt_row(self):
        os.environ["QT_QPA_PLATFORM"] = "offscreen"
        for name in (
            "QT_QPA_PLATFORMTHEME",
            "QT_STYLE_OVERRIDE",
            "QT_QPA_GENERIC_PLUGINS",
            "QT_IM_MODULE",
            "QT_SCALE_FACTOR",
            "QT_FONT_DPI",
            "WAYLAND_DISPLAY",
            "DISPLAY",
        ):
            os.environ.pop(name, None)
        try:
            from PySide6.QtCore import Qt, qInstallMessageHandler
            from PySide6.QtGui import QImage
            from PySide6.QtWidgets import QApplication, QCheckBox, QHBoxLayout, QLineEdit, QWidget
        except ImportError:
            self.skipTest("PySide6 not installed")

        warnings: list[str] = []
        prev_handler = qInstallMessageHandler(lambda _k, _w, msg: warnings.append(msg))
        try:
            app = QApplication.instance() or QApplication(["test_calamares_qss"])
            win = QWidget()
            win.setStyleSheet(QSS_PATH.read_text(encoding="utf-8"))
            row = QWidget(win)
            row.setFixedHeight(30)
            lay = QHBoxLayout(row)
            lay.setContentsMargins(0, 0, 0, 0)
            chk = QCheckBox("Encrypt system")
            chk.setChecked(True)
            le1 = QLineEdit("passphrase")
            le1.setEchoMode(QLineEdit.EchoMode.Password)
            le2 = QLineEdit("passphrase")
            le2.setEchoMode(QLineEdit.EchoMode.Password)
            lay.addWidget(chk)
            lay.addWidget(le1)
            lay.addWidget(le2)
            win.resize(700, 60)
            row.setGeometry(10, 10, 680, 30)
            win.show()
            win.activateWindow()
            le2.setFocus(Qt.FocusReason.TabFocusReason)
            app.processEvents()

            parse_warnings = [w for w in warnings if "parse" in w.lower()]
            self.assertEqual(parse_warnings, [], f"Qt QSS parse warnings: {parse_warnings}")
            self.assertLessEqual(le1.sizeHint().height(), 30)
            self.assertLessEqual(le2.geometry().bottom(), 29)

            img = row.grab().toImage().convertToFormat(QImage.Format.Format_RGB32)
            mid_x = le2.geometry().center().x()
            top_border = [
                y for y in range(0, 10) if img.pixelColor(mid_x, y).red() > 220
            ]
            bottom_border = [
                y for y in range(20, img.height()) if img.pixelColor(mid_x, y).red() > 220
            ]
            self.assertTrue(top_border, "focused top border missing inside 30px EncryptWidget row")
            self.assertTrue(bottom_border, "focused bottom border clipped inside 30px EncryptWidget row")
            win.close()
        finally:
            qInstallMessageHandler(prev_handler)


class TestIssueTemplatesAndSupport(unittest.TestCase):
    ALLOWED_TYPES = {"markdown", "textarea", "input", "dropdown", "checkboxes"}

    def _load_yaml(self, filename: str) -> dict:
        path = ISSUE_DIR / filename
        self.assertTrue(path.is_file(), f"missing template {path}")
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
        self.assertIsInstance(data, dict, f"{filename} must parse as a YAML mapping")
        return data

    def _validate_form_body(self, filename: str, body: list) -> dict[str, dict]:
        self.assertIsInstance(body, list, f"{filename}: body must be a list")
        self.assertGreater(len(body), 0, f"{filename}: body must not be empty")
        by_id: dict[str, dict] = {}
        for item in body:
            self.assertIsInstance(item, dict)
            item_type = item.get("type")
            self.assertIn(item_type, self.ALLOWED_TYPES, f"{filename}: unknown field type {item_type!r}")
            attrs = item.get("attributes")
            self.assertIsInstance(attrs, dict, f"{filename}: field missing attributes")
            if item_type == "markdown":
                self.assertTrue(attrs.get("value"))
            else:
                self.assertTrue(attrs.get("label"))
            if "id" in item:
                by_id[item["id"]] = item
        return by_id

    def test_bug_report_template(self):
        doc = self._load_yaml("bug_report.yml")
        self.assertTrue(doc.get("name"))
        self.assertTrue(doc.get("description"))
        self.assertIn("bug", doc.get("labels", []))
        fields = self._validate_form_body("bug_report.yml", doc.get("body"))

        self.assertIn("install_source", fields)
        self.assertEqual(
            fields["install_source"]["attributes"]["options"],
            [
                "v2.1.0 ISO (fresh install)",
                "Upgraded from v2.0.0",
                "Source / developer checkout",
                "Live USB only",
            ],
        )
        self.assertIn("area", fields)
        self.assertEqual(
            fields["area"]["attributes"]["options"],
            [
                "Installer / Boot / Dual-boot",
                "Updates / Pacman",
                "Desktop shell / Bar / Settings",
                "Apps (Files, Media, Notes, etc.)",
                "Graphics / Display / HiDPI",
                "Power / Sleep / Battery",
                "Networking / Bluetooth / Audio",
                "Security / Live Shield / Firewall",
                "Other",
            ],
        )

        raw = (ISSUE_DIR / "bug_report.yml").read_text(encoding="utf-8")
        for token in (
            "/etc/nyxus-build",
            "uname -r",
            "lspci -nn",
            "nyxus-diagnostic-bundle",
            "nyxus-doctor",
            "nyxus-selfcheck",
            "~/.cache/nyxus/shell.log",
        ):
            self.assertIn(token, raw)

    def test_hardware_report_template(self):
        doc = self._load_yaml("hardware_report.yml")
        self.assertEqual(doc.get("name"), "Hardware Compatibility Report")
        self.assertTrue(doc.get("description"))
        self.assertIn("hardware", doc.get("labels", []))
        fields = self._validate_form_body("hardware_report.yml", doc.get("body"))

        self.assertEqual(
            fields["outcome"]["attributes"]["options"],
            [
                "Installed & daily-driving",
                "Booted live USB only",
                "Needed Basic Graphics (nomodeset)",
                "Failed to boot/install",
            ],
        )
        labels = [opt["label"] for opt in fields["working_features"]["attributes"]["options"]]
        for expected in (
            "Wi-Fi",
            "Audio",
            "Brightness / Backlight",
            "Touchpad",
            "Suspend / Resume",
            "External monitor",
            "GPU acceleration",
            "Encryption / LUKS",
        ):
            self.assertIn(expected, labels)

    def test_config_template(self):
        doc = self._load_yaml("config.yml")
        self.assertIs(doc.get("blank_issues_enabled"), False)
        links = doc.get("contact_links")
        self.assertIsInstance(links, list)
        self.assertEqual(len(links), 3)
        urls = [entry["url"] for entry in links]
        for entry in links:
            self.assertTrue(entry.get("name"))
            self.assertTrue(entry.get("about"))
        self.assertEqual(
            urls,
            [
                f"{REPO_URL}/discussions",
                f"{REPO_URL}/blob/main/SECURITY.md",
                f"{REPO_URL}/blob/main/SUPPORT.md",
            ],
        )

    def test_support_md_exists_and_is_clean(self):
        self.assertTrue(SUPPORT_PATH.is_file(), "SUPPORT.md is missing")
        text = SUPPORT_PATH.read_text(encoding="utf-8")
        for needle in (
            "nyxus-diagnostic-bundle --write",
            "nyxus-doctor",
            "nyxus-selfcheck",
            "~/.cache/nyxus/shell.log",
            "nyxus-update",
            "GRUB_TIMEOUT_STYLE=menu",
            "GRUB_TIMEOUT=5",
            "grub-mkconfig -o /boot/grub/grub.cfg",
            "Encrypt system",
            "Reduce motion",
            "Basic Graphics (nomodeset)",
            "nyxus-update --rollback",
            "SECURITY.md",
            f"{REPO_URL}/discussions",
        ):
            self.assertIn(needle, text)

        # Privacy & relative-link hygiene on SUPPORT.md
        self.assertIsNone(
            re.search(r"/home/(?!you\b|user\b|me\b)[a-z_][\w-]*", text, re.I),
            "SUPPORT.md must not contain personal home paths",
        )
        self.assertIsNone(
            re.search(r"\b(?:100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])|192\.168|10\.\d{1,3})\.\d{1,3}\b", text),
            "SUPPORT.md must not contain private IP addresses",
        )
        for target in re.findall(r"\]\(([^)\s]+)\)", text):
            if target.startswith("https://"):
                continue
            dest = (REPO / target.partition("#")[0]).resolve()
            self.assertTrue(dest.is_relative_to(REPO) and dest.exists(), f"broken link in SUPPORT.md: {target}")


if __name__ == "__main__":
    unittest.main()
