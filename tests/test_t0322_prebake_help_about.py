#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""T-0322 (PRP-0565): pre-bake polish for in-app Help, nyxus-recover, GTK About, and CHANGELOG.

Verifies:
  1. quickshell/nyxus_help_content.py accurately reflects disk encryption ON by default
     (untickable during install) and the hidden 1-second GRUB boot menu opened with Esc.
  2. bin/nyxus-recover passes `bash -n` and prints 1-second / Esc boot-menu guidance
     (no stale 5-second wording) when invoked for safe-mode from a root console.
  3. opt/nyxus/nyxus_appkit.py sets Gtk.License.GPL_3_0 ("or later"), as LICENSE says, on
     both Adw and plain GTK4 About dialog paths (T-0325).
  4. CHANGELOG.md leads with a v2.1 entry summarizing the licence, security
     hardening waves, power-cut kernel recovery, 1s hidden GRUB, hardware-only
     initramfs faster boot, and cosmic ASCII terminal/corner art, while preserving the
     2.0.0 release:date block.
"""
from __future__ import annotations

import ast
import importlib.util
import os
import re
import stat
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parent.parent


def flat(text: str) -> str:
    return " ".join(text.split())


class TestHelpContent(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        path = REPO / "quickshell" / "nyxus_help_content.py"
        spec = importlib.util.spec_from_file_location("nyxus_help_content_t0322", path)
        assert spec and spec.loader
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        cls.book = mod

    def test_disk_encryption_on_by_default(self) -> None:
        sec = flat(self.book.BY_SLUG["security"].body)
        inst = flat(self.book.BY_SLUG["install-to-disk"].body)
        everything = flat(" ".join(t.body for t in self.book.BY_SLUG.values()))

        self.assertIn("**Encrypt system** starts ticked", sec)
        self.assertIn("untick it", sec)
        self.assertIn("by default", sec)
        self.assertIn("**Disk encryption is on by default**", inst)
        self.assertIn("**Encrypt system** starts ticked", inst)
        self.assertIn("unticked", inst)
        self.assertNotIn("off unless you tick it", everything.lower())

    def test_grub_hidden_one_second_esc(self) -> None:
        rec = flat(self.book.BY_SLUG["recovery"].body)
        self.assertNotIn("five seconds", rec.lower())
        self.assertNotIn("5 seconds", rec.lower())
        self.assertIn("hidden", rec.lower())
        self.assertIn("1-second", rec.lower())
        self.assertIn("**Esc**", rec)
        self.assertIn("**Nyxus Suxyn (recovery)**", rec)


class TestRecoverBootMenu(unittest.TestCase):
    RECOVER = REPO / "bin" / "nyxus-recover"

    def test_bash_syntax_and_no_stale_five_seconds(self) -> None:
        r = subprocess.run(["bash", "-n", str(self.RECOVER)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        src = self.RECOVER.read_text(encoding="utf-8")
        self.assertNotIn("5 seconds", src)
        self.assertNotIn("five seconds", src.lower())

    def test_safe_mode_root_message_mentions_esc_and_one_second(self) -> None:
        with tempfile.TemporaryDirectory(prefix="t0322-recover-") as td:
            stub_bin = Path(td) / "bin"
            stub_bin.mkdir()
            fake_id = stub_bin / "id"
            fake_id.write_text("#!/bin/sh\necho 0\n", encoding="utf-8")
            fake_id.chmod(fake_id.stat().st_mode | stat.S_IXUSR)
            env = {
                "PATH": f"{stub_bin}:/usr/bin:/bin",
                "HOME": td,
                "LANG": "C.UTF-8",
            }
            r = subprocess.run(
                ["bash", str(self.RECOVER), "safe-mode"],
                capture_output=True,
                text=True,
                env=env,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            out = r.stdout
            self.assertIn("Esc", out)
            self.assertIn("1-second", out)
            self.assertIn("Nyxus Suxyn (recovery)", out)
            self.assertNotIn("5 seconds", out)


class TestAppkitAboutLicense(unittest.TestCase):
    APPKIT = REPO / "opt" / "nyxus" / "nyxus_appkit.py"

    def test_source_uses_the_gpl_as_license_says(self) -> None:
        src = self.APPKIT.read_text(encoding="utf-8")
        ast.parse(src, filename=str(self.APPKIT))

        self.assertIn("LICENSE_TYPE = Gtk.License.GPL_3_0\n", src)
        self.assertNotIn("License.CUSTOM", src)
        self.assertNotIn("LICENSE_TEXT", src)
        self.assertNotIn("Proprietary", src)
        self.assertIn('COPYRIGHT = "© 2026 Joseph Anthony"', src)

        about_match = re.search(r"^def show_about\(.*?(?=^\S)", src, flags=re.M | re.S)
        self.assertIsNotNone(about_match)
        about_body = about_match.group(0)
        self.assertEqual(about_body.count("dlg.set_license_type(LICENSE_TYPE)"), 2)
        # GTK turns the licence into a custom one as soon as a text of its own is set.
        self.assertNotIn("set_license(", about_body)

        lic = (REPO / "LICENSE").read_text(encoding="utf-8")
        self.assertIn("SPDX-License-Identifier: GPL-3.0-or-later\n", lic)
        self.assertNotIn("LicenseRef-Nyxus-Proprietary", lic)

    def test_show_about_names_the_gpl_on_both_adw_and_gtk_paths(self) -> None:
        import gi

        gi.require_version("Gtk", "4.0")
        from gi.repository import Gtk

        self.assertTrue(hasattr(Gtk.AboutDialog, "set_license"))
        self.assertTrue(hasattr(Gtk.AboutDialog, "set_license_type"))

        env_dir = str(REPO / "opt" / "nyxus")
        with mock.patch.dict(os.environ, {"NYXUS_APP_DIR": env_dir}):
            spec = importlib.util.spec_from_file_location("nyxus_appkit_t0322", self.APPKIT)
            assert spec and spec.loader
            mod = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(mod)

        self.assertEqual(mod.LICENSE_TYPE, Gtk.License.GPL_3_0)

        adw_calls: list[tuple[str, object]] = []

        class FakeAdwDialog:
            def __init__(self, **kwargs: object) -> None:
                adw_calls.append(("init", kwargs))

            def set_license_type(self, value: object) -> None:
                adw_calls.append(("set_license_type", value))

            def set_license(self, value: str) -> None:
                adw_calls.append(("set_license", value))

            def present(self, _win: object = None) -> None:
                adw_calls.append(("present", True))

        fake_adw = types.SimpleNamespace(AboutDialog=FakeAdwDialog)
        with mock.patch.object(mod.gi, "require_version"), mock.patch.dict(
            sys.modules, {"gi.repository.Adw": fake_adw}
        ):
            import gi.repository as gi_repo

            with mock.patch.object(gi_repo, "Adw", fake_adw, create=True):
                mod.show_about(None, "TestApp")

        self.assertIn(("set_license_type", Gtk.License.GPL_3_0), adw_calls)
        self.assertNotIn("set_license", [name for name, _ in adw_calls])

        gtk_calls: list[tuple[str, object]] = []

        class FakeGtkAboutDialog:
            def __init__(self, **kwargs: object) -> None:
                gtk_calls.append(("init", kwargs))

            def set_program_name(self, value: str) -> None:
                gtk_calls.append(("set_program_name", value))

            def set_version(self, value: str) -> None:
                gtk_calls.append(("set_version", value))

            def set_copyright(self, value: str) -> None:
                gtk_calls.append(("set_copyright", value))

            def set_website(self, value: str) -> None:
                gtk_calls.append(("set_website", value))

            def set_comments(self, value: str) -> None:
                gtk_calls.append(("set_comments", value))

            def set_license_type(self, value: object) -> None:
                gtk_calls.append(("set_license_type", value))

            def set_license(self, value: str) -> None:
                gtk_calls.append(("set_license", value))

            def present(self) -> None:
                gtk_calls.append(("present", True))

        with mock.patch.object(mod.gi, "require_version", side_effect=ValueError("no Adw")), mock.patch.object(
            mod.Gtk, "AboutDialog", FakeGtkAboutDialog
        ):
            mod.show_about(None, "TestApp")

        self.assertIn(("set_license_type", Gtk.License.GPL_3_0), gtk_calls)
        self.assertNotIn("set_license", [name for name, _ in gtk_calls])


class TestChangelogV21(unittest.TestCase):
    def test_v21_entry_covers_prebake_changes_and_preserves_2_0_0_block(self) -> None:
        text = (REPO / "CHANGELOG.md").read_text(encoding="utf-8")
        pos_21 = text.find("## 2.1.0")
        pos_20 = text.find("## 2.0.0 <!-- release:date -->")
        self.assertGreaterEqual(pos_21, 0, "missing ## 2.1.0 heading")
        self.assertGreater(pos_20, pos_21, "## 2.1.0 must precede ## 2.0.0")

        v21 = flat(text[pos_21:pos_20])
        for needle in (
            "GPL-3.0-or-later",
            "LicenseRef-Nyxus-Artwork",
            "Encrypt system",
            "TPM2 PIN",
            "nyxus-shieldd",
            "99-nyxus-hardening.conf",
            "10-nyxus-keyonly.conf",
            "Power-cut-safe kernel updates",
            "GRUB_TIMEOUT=1",
            "Esc",
            "mkinitcpio",
            "ASCII",
            "corner art",
        ):
            with self.subTest(needle=needle):
                self.assertIn(needle, v21)


if __name__ == "__main__":
    unittest.main(verbosity=1)
