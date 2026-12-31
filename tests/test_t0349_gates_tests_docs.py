#!/usr/bin/env python3
"""T-0349 (TK-1209): gates, tests and docs cleanup across 12 proposals.

Covers:
  1. PRP-0380  quickshell/scripts/check_qml.py rejects unlisted sibling .qml types in qmldir-governed dirs
  2. PRP-0128  docs/check-assets.sh splits only srcset on commas and supports single- and double-quoted attrs
  3. PRP-0153  scripts/check-assets.py labels Nyxus-owned assets to match LICENSE (no stale MIT), third-party intact
  4. PRP-0364  scripts/ship-drift-allow.txt allows nyxus-wallpapers, nyxus-look, nyxus-desktop-defaults
  5. PRP-0218 / PRP-0318 / PRP-0339 / PRP-0432  scripts/run-tests.load-sensitive.txt entries & format
  6. PRP-0353  tests/test_t0135_mail.py waits on job completion instead of a fixed 250 ms timer before Qt.quit()
  7. PRP-0466  opt/nyxus/nyxus_appkit.py has .nyx-error-copy:active; test_t0222 exits 77 when render tools lack
  8. PRP-0469 / PRP-0146  MAINTAINING.md package table, docs/PHONE-ORGANIZER.md, and SettingsIndex.qml readings
     cross-checked against bin/nyxus-shield LAYERS & lockdown_steps/lockdown_status titles.

Run: python3 -B tests/test_t0349_gates_tests_docs.py -v
"""
from __future__ import annotations

import importlib.machinery
import importlib.util
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.dont_write_bytecode = True

REPO = Path(__file__).resolve().parent.parent


def load_module(name: str, path: Path):
    loader = importlib.machinery.SourceFileLoader(name, str(path))
    spec = importlib.util.spec_from_loader(name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


def run_cmd(cmd: list[str], cwd: Path = REPO, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True, timeout=60)


class TestT0349GatesTestsDocs(unittest.TestCase):
    # ── 1. PRP-0380: check_qml.py ─────────────────────────────────────────────
    def test_prp0380_check_qml_real_tree_clean(self):
        r = run_cmd([sys.executable, "-B", str(REPO / "quickshell/scripts/check_qml.py"), str(REPO / "quickshell")])
        self.assertEqual(r.returncode, 0, f"check_qml.py failed on real tree:\n{r.stdout}\n{r.stderr}")

    def test_prp0380_check_qml_rejects_unlisted_sibling_in_qmldir_dir(self):
        script = str(REPO / "quickshell/scripts/check_qml.py")
        with tempfile.TemporaryDirectory(prefix="t0349-qml-") as tmp:
            root = Path(tmp)
            (root / "qmldir").write_text("module testmod\nMain 1.0 Main.qml\n", encoding="utf-8")
            (root / "Unlisted.qml").write_text("import QtQuick\nItem { component Part: Item {} }\n", encoding="utf-8")
            (root / "Main.qml").write_text("import QtQuick\nItem { Unlisted {} }\n", encoding="utf-8")

            r = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r.returncode, 1, f"expected FAIL for unlisted sibling type:\n{r.stdout}\n{r.stderr}")
            self.assertIn("Unlisted", r.stdout)

            # Qualified inline component from an unlisted sibling must fail too.
            (root / "Main.qml").write_text("import QtQuick\nItem { Unlisted.Part {} }\n", encoding="utf-8")
            r_qual = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r_qual.returncode, 1, f"expected FAIL for unlisted qualified type:\n{r_qual.stdout}")
            self.assertIn("Unlisted", r_qual.stdout)

            # URL-based Loader source stays valid even when not listed in qmldir.
            (root / "Main.qml").write_text('import QtQuick\nItem { Loader { source: "Unlisted.qml" } }\n', encoding="utf-8")
            r_url = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r_url.returncode, 0, f"Loader URL should pass:\n{r_url.stdout}\n{r_url.stderr}")

            # Declaring the type in qmldir makes by-name instantiation pass.
            (root / "qmldir").write_text("module testmod\nMain 1.0 Main.qml\nUnlisted 1.0 Unlisted.qml\n", encoding="utf-8")
            (root / "Main.qml").write_text("import QtQuick\nItem { Unlisted {} }\n", encoding="utf-8")
            r_listed = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r_listed.returncode, 0, f"listed sibling should pass:\n{r_listed.stdout}\n{r_listed.stderr}")

    def test_prp0380_check_qml_subdir_qmldir_vs_no_qmldir(self):
        script = str(REPO / "quickshell/scripts/check_qml.py")
        with tempfile.TemporaryDirectory(prefix="t0349-qmlsub-") as tmp:
            root = Path(tmp)
            (root / "qmldir").write_text("module testmod\nMain 1.0 Main.qml\n", encoding="utf-8")

            # Subdir WITH qmldir: unlisted component must fail when imported and instantiated by name.
            sub_q = root / "sub_q"
            sub_q.mkdir()
            (sub_q / "qmldir").write_text("ListedSub 1.0 ListedSub.qml\n", encoding="utf-8")
            (sub_q / "ListedSub.qml").write_text("import QtQuick\nItem {}\n", encoding="utf-8")
            (sub_q / "HiddenSub.qml").write_text("import QtQuick\nItem {}\n", encoding="utf-8")
            (root / "Main.qml").write_text('import QtQuick\nimport "sub_q"\nItem { HiddenSub {} }\n', encoding="utf-8")
            r_fail = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r_fail.returncode, 1, f"unlisted subdir qmldir type should fail:\n{r_fail.stdout}")
            self.assertIn("HiddenSub", r_fail.stdout)

            # Subdir WITHOUT qmldir: implicit sibling registration still resolves.
            sub_free = root / "sub_free"
            sub_free.mkdir()
            (sub_free / "ImplicitPart.qml").write_text("import QtQuick\nItem {}\n", encoding="utf-8")
            (root / "Main.qml").write_text(
                'import QtQuick\nimport "sub_q"\nimport "sub_free"\nItem { ListedSub {} ImplicitPart {} }\n',
                encoding="utf-8",
            )
            r_ok = run_cmd([sys.executable, "-B", script, str(root)])
            self.assertEqual(r_ok.returncode, 0, f"listed subdir + qmldir-free subdir should pass:\n{r_ok.stdout}")

    # ── 2. PRP-0128: docs/check-assets.sh ─────────────────────────────────────
    def test_prp0128_check_assets_sh_real_page(self):
        r = run_cmd(["bash", str(REPO / "docs/check-assets.sh")])
        self.assertEqual(r.returncode, 0, f"docs/check-assets.sh failed:\n{r.stdout}\n{r.stderr}")
        self.assertIn("RESULT: PASS", r.stdout)

    def test_prp0128_check_assets_sh_quotes_and_commas(self):
        script = str(REPO / "docs/check-assets.sh")
        with tempfile.TemporaryDirectory(prefix="t0349-html-") as tmp:
            d = Path(tmp)
            (d / "ok.png").write_bytes(b"png")
            (d / "ok2.png").write_bytes(b"png")
            (d / "comma,name.png").write_bytes(b"png")
            html = d / "good.html"
            html.write_text(
                '<link rel="icon" href="data:image/svg+xml,%3Csvg%20xmlns=%27http://www.w3.org/2000/svg%27/%3E">\n'
                "<link rel='icon' href='data:image/svg+xml,%3Csvg%20viewBox=%220%200%201%201%22/%3E'>\n"
                "<img src='ok.png' srcset='ok.png 1x, ok2.png 2x'>\n"
                '<video src="comma,name.png" poster=\'ok.png\'></video>\n'
                '<img srcset="ok.png 400w, ok2.png 800w">\n',
                encoding="utf-8",
            )
            r = run_cmd(["bash", script, str(html)])
            self.assertEqual(r.returncode, 0, f"valid single/double quotes and data: URIs failed:\n{r.stdout}\n{r.stderr}")
            self.assertIn("MISSING          0", r.stdout)

            # Single-quoted missing src and single-quoted missing srcset entry must be caught.
            bad_html = d / "bad.html"
            bad_html.write_text(
                "<img src='missing-single.png'>\n"
                "<img srcset='ok.png 1x, missing-srcset.png 2x'>\n",
                encoding="utf-8",
            )
            r_bad = run_cmd(["bash", script, str(bad_html)])
            self.assertEqual(r_bad.returncode, 1, f"missing single-quoted assets should fail:\n{r_bad.stdout}")
            self.assertIn("missing-single.png", r_bad.stdout)
            self.assertIn("missing-srcset.png", r_bad.stdout)

    # ── 3. PRP-0153: scripts/check-assets.py ──────────────────────────────────
    def test_prp0153_check_assets_py_licences(self):
        r = run_cmd([sys.executable, "-B", str(REPO / "scripts/check-assets.py"), "--list"])
        self.assertEqual(r.returncode, 0, f"scripts/check-assets.py failed:\n{r.stdout}\n{r.stderr}")

        mod = load_module("check_assets_mod", REPO / "scripts/check-assets.py")
        own_rules = [row for row in mod.RULES if row[2] in ("generated", "authored")]
        self.assertGreater(len(own_rules), 20)
        stale_mit = [row for row in own_rules if row[3] == "MIT"]
        self.assertEqual(stale_mit, [], f"Nyxus-owned rules still labelled MIT: {stale_mit}")

        # Parse every Reserved artwork file/glob directly from LICENSE so any drift is caught.
        lic_text = (REPO / "LICENSE").read_text(encoding="utf-8")
        res_m = re.search(
            r"Reserved artwork \(LicenseRef-Nyxus-Artwork\)(.*?)First-party artwork that was released",
            lic_text,
            re.S,
        )
        self.assertIsNotNone(res_m, "Reserved artwork section not found in LICENSE")
        reserved_pats = re.findall(r"(?m)^\s+((?:hypr|docs|archive)/\S+)", res_m.group(1))
        self.assertGreaterEqual(len(reserved_pats), 10, f"expected reserved artwork entries in LICENSE, got: {reserved_pats}")

        tracked_assets = [p for p in mod.tracked_files() if p and mod.is_asset(p)]
        reserved_files: set[str] = set()
        for pat in reserved_pats:
            rx = mod.glob_re(pat)
            matched = [p for p in tracked_assets if rx.match(p)]
            self.assertTrue(matched, f"LICENSE reserved pattern matched no tracked asset: {pat}")
            reserved_files.update(matched)

        # Every Reserved artwork file must resolve via match_rule() to LicenseRef-Nyxus-Artwork.
        for path in sorted(reserved_files):
            hit = mod.match_rule(path)
            self.assertIsNotNone(hit, f"reserved asset uncovered: {path}")
            self.assertEqual(
                hit[2],
                "LicenseRef-Nyxus-Artwork",
                f"reserved asset {path} matched {hit} instead of LicenseRef-Nyxus-Artwork",
            )

        # Every non-reserved Nyxus-owned (generated/authored) tracked asset must resolve to GPL-3.0-or-later.
        non_reserved_own = 0
        for path in tracked_assets:
            if path in reserved_files:
                continue
            hit = mod.match_rule(path)
            self.assertIsNotNone(hit, f"tracked asset uncovered: {path}")
            if hit[1] in ("generated", "authored"):
                non_reserved_own += 1
                self.assertEqual(
                    hit[2],
                    "GPL-3.0-or-later",
                    f"non-reserved own asset {path} matched {hit} instead of GPL-3.0-or-later",
                )
        self.assertGreater(non_reserved_own, 500)

        # Every rule ID must still be documented in docs/ASSET-MANIFEST.md.
        manifest_text = (REPO / "docs/ASSET-MANIFEST.md").read_text(encoding="utf-8")
        undocumented = [rid for rid, *_ in mod.RULES if rid not in manifest_text]
        self.assertEqual(undocumented, [], f"undocumented rules in check-assets.py: {undocumented}")

        # Third-party and public-domain rules remain untouched.
        third_party = {rid: lic for rid, _g, orig, lic in mod.RULES if orig in ("third-party", "public-domain")}
        self.assertEqual(third_party.get("quickshell/textures/earth-*"), "NASA")
        self.assertEqual(third_party.get("fonts/nyxus/Orbitron.ttf"), "OFL-1.1")
        self.assertEqual(third_party.get("fonts/nyxus/PermanentMarker-Regular.ttf"), "Apache-2.0")

    # ── 4. PRP-0364: scripts/ship-drift-allow.txt ─────────────────────────────
    def test_prp0364_ship_drift_allow_packages(self):
        txt = (REPO / "scripts/ship-drift-allow.txt").read_text(encoding="utf-8")
        for pkg in ("nyxus-wallpapers", "nyxus-look", "nyxus-desktop-defaults"):
            self.assertRegex(txt, rf"(?m)^command:{re.escape(pkg)}\s+\S", f"missing allow entry for {pkg}")
        r = run_cmd([sys.executable, "-B", str(REPO / "scripts/check-ship-drift.py"), "--root", str(REPO)])
        self.assertEqual(r.returncode, 0, f"check-ship-drift.py failed:\n{r.stdout}\n{r.stderr}")

    # ── 5. PRP-0218 / PRP-0318 / PRP-0339 / PRP-0432: load-sensitive list ─────
    def test_load_sensitive_list_entries_and_format(self):
        p = REPO / "scripts/run-tests.load-sensitive.txt"
        entries: dict[str, str] = {}
        for ln, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if not raw.strip() or raw.lstrip().startswith("#"):
                continue
            self.assertIn("\t", raw, f"line {ln} must be tab-separated: {raw!r}")
            path, reason = raw.split("\t", 1)
            self.assertTrue(path and reason.strip(), f"line {ln} missing path or reason: {raw!r}")
            entries[path] = reason.strip()

        self.assertNotIn("tests/test_nyxus_restic_backup.py", entries, "PRP-0339: fixed restic test must be removed")
        for expected in (
            "quickshell/tests/test_files_undo.py",
            "quickshell/tests/test_phone_organizer.py",
            "tests/test_bar_swirl_t0057.py",
            "quickshell/tests/test_fable_4k_swirl_engine.py",
        ):
            self.assertIn(expected, entries, f"missing load-sensitive entry: {expected}")

        # Every listed path must exist and match run-tests.sh discovery so retry actually triggers.
        listed = run_cmd(["bash", str(REPO / "scripts/run-tests.sh"), "--list"])
        self.assertEqual(listed.returncode, 0, listed.stderr)
        discovered = {
            line.split(None, 1)[1]
            for line in listed.stdout.splitlines()
            if line.startswith(("py ", "js ", "sh ", "cpp ", "qml "))
        }
        for path in entries:
            self.assertTrue((REPO / path).is_file(), f"listed path does not exist: {path}")
            self.assertIn(path, discovered, f"listed path not discovered by run-tests.sh: {path}")

    # ── 6. PRP-0353: tests/test_t0135_mail.py ─────────────────────────────────
    def test_prp0353_mail_test_waits_for_jobs_not_fixed_250ms(self):
        src = (REPO / "tests/test_t0135_mail.py").read_text(encoding="utf-8")
        m = re.search(r"def part_folders\(P\):(.*?)\nQUESTIONS\s*=", src, re.S)
        self.assertIsNotNone(m, "part_folders() not found in tests/test_t0135_mail.py")
        body = m.group(1)
        self.assertNotRegex(body, r"\[\s*250\s*,[^\n]*Qt\.quit\(\)", "fixed 250 ms wait before Qt.quit() still present")
        self.assertIn("m.net.active", body, "part_folders should poll Mail's network lane completion")
        self.assertIn("moveUndo", body, "part_folders should check moveUndo.waiting before proceeding/quitting")

    # ── 7. PRP-0466: nyxus_appkit.py :active + test_t0222 exit 77 on SKIP ─────
    def test_prp0466_error_copy_active_and_skip_exit_77(self):
        appkit = (REPO / "opt/nyxus/nyxus_appkit.py").read_text(encoding="utf-8")
        m = re.search(r'_BUTTON_CSS\s*=\s*"""(.*?)"""', appkit, re.S)
        self.assertIsNotNone(m, "_BUTTON_CSS not found in opt/nyxus/nyxus_appkit.py")
        btn_css = m.group(1)
        active_m = re.search(r"\.nyx-error-dialog\s+button\.nyx-error-copy:active\s*\{([^}]+)\}", btn_css)
        self.assertIsNotNone(active_m, "missing .nyx-error-dialog button.nyx-error-copy:active CSS rule")
        self.assertIn("background-color", active_m.group(1))
        self.assertIn("box-shadow", active_m.group(1))

        # Run test_t0222_empty_action_wins.py with a PATH lacking cage and grim -> must exit 77 (SKIP).
        with tempfile.TemporaryDirectory(prefix="t0349-t0222-") as tmp:
            stub_bin = Path(tmp) / "bin"
            stub_bin.mkdir()
            py_real = shutil.which("python3") or sys.executable
            (stub_bin / "python3").symlink_to(py_real)
            env = {
                "PATH": str(stub_bin),
                "HOME": tmp,
                "LANG": "C.UTF-8",
                "PYTHONDONTWRITEBYTECODE": "1",
            }
            r = run_cmd([sys.executable, "-B", str(REPO / "tests/test_t0222_empty_action_wins.py"), str(REPO)], env=env)
            self.assertEqual(
                r.returncode,
                77,
                f"expected exit 77 (SKIP) without cage/grim, got {r.returncode}:\n{r.stdout}\n{r.stderr}",
            )
            self.assertIn("SKIP", r.stdout)

    # ── 8. PRP-0469 & PRP-0146: docs + SettingsIndex <-> nyxus-shield sync ────
    def test_prp0469_maintaining_package_table(self):
        maint = (REPO / "MAINTAINING.md").read_text(encoding="utf-8")
        shell_row = next((ln for ln in maint.splitlines() if ln.startswith("| `nyxus-shell` |")), "")
        tools_row = next((ln for ln in maint.splitlines() if ln.startswith("| `nyxus-tools` |")), "")
        self.assertTrue(shell_row, "nyxus-shell row missing in MAINTAINING.md")
        self.assertTrue(tools_row, "nyxus-tools row missing in MAINTAINING.md")

        for path in ("/usr/share/nyxus/signin", "/usr/share/nyxus/startup"):
            self.assertIn(path, shell_row, f"nyxus-shell row missing {path}")
        for tok in ("nyxus-signin-files", "80-nyxus-signin.hook", "90-nyxus-startup.hook"):
            self.assertIn(tok, tools_row, f"nyxus-tools row missing {tok}")

        # Cross-check against the actual PKGBUILDs so docs and packaging stay aligned.
        shell_pkg = (REPO / "packaging/nyxus-shell/PKGBUILD").read_text(encoding="utf-8")
        tools_pkg = (REPO / "packaging/nyxus-tools/PKGBUILD").read_text(encoding="utf-8")
        self.assertIn("${to}/signin", shell_pkg)
        self.assertIn("${to}/startup", shell_pkg)
        self.assertIn("nyxus-signin-files", tools_pkg)
        self.assertIn("80-nyxus-signin", tools_pkg)
        self.assertIn("90-nyxus-startup", tools_pkg)

    def test_prp0146_phone_organizer_doc_in_settings(self):
        doc = (REPO / "docs/PHONE-ORGANIZER.md").read_text(encoding="utf-8")
        m = re.search(r"## In Settings\s*(.*?)\n## ", doc, re.S)
        self.assertIsNotNone(m, "## In Settings section missing in docs/PHONE-ORGANIZER.md")
        sec = m.group(1)
        self.assertNotIn("pick your iPhone and press **Browse files**", sec)
        self.assertIn("Organize", sec)
        self.assertIn("every phone", sec.lower())

    def test_prp0146_settings_index_readings_matches_nyxus_shield(self):
        shield = load_module("nyxus_shield_mod", REPO / "bin/nyxus-shield")

        # Dummy read-only System so lockdown_status / lockdown_steps never shells out.
        class StubSystem(shield.System):
            def read(self, path: str) -> str | None:
                return None

            def exists(self, path: str) -> bool:
                return False

            def listdir(self, path: str) -> list[str]:
                return []

            def glob(self, pattern: str) -> list[str]:
                return []

            def run(self, cmd: list[str], timeout: float = 6.0) -> tuple[int, str]:
                return 127, ""

        layer_titles = {row[1] for row in shield.LAYERS}
        ld_status = shield.lockdown_status(StubSystem())
        lockdown_title = ld_status["title"]
        lockdown_step_titles = {step["title"] for step in ld_status["steps"]}
        self.assertEqual(len(layer_titles), 12)
        self.assertEqual(len(lockdown_step_titles), 5)

        idx_src = (REPO / "quickshell/SettingsIndex.qml").read_text(encoding="utf-8")

        def parse_entries(prop_name: str) -> list[tuple[str, str]]:
            bm = re.search(rf"readonly property var {prop_name}:\s*\[(.*?)\n    \]", idx_src, re.S)
            self.assertIsNotNone(bm, f"{prop_name} block not found in quickshell/SettingsIndex.qml")
            out: list[tuple[str, str]] = []
            for em in re.finditer(r"\{([^}]+)\}", bm.group(1)):
                block = em.group(1)
                km = re.search(r'key:\s*"([^"]+)"', block)
                lm = re.search(r'label:\s*qsTranslate\("[^"]+",\s*"([^"]+)"\)', block)
                if km and lm:
                    out.append((km.group(1), lm.group(1)))
            return out

        readings = parse_entries("readings")
        controls = parse_entries("controls")

        sec_readings = {lbl for k, lbl in readings if k == "security"}
        sec_controls = {lbl for k, lbl in controls if k == "security"}
        priv_readings = {lbl for k, lbl in readings if k == "privacy"}

        # Every nyxus-shield layer title must be searchable under Settings > Security (readings or controls).
        missing_layers = layer_titles - (sec_readings | sec_controls)
        self.assertEqual(missing_layers, set(), f"nyxus-shield LAYERS missing from SettingsIndex.qml: {missing_layers}")

        # Every security layer in readings (apart from the overall "Security score") must exist in nyxus-shield LAYERS.
        stale_sec_readings = (sec_readings - {"Security score"}) - layer_titles
        self.assertEqual(stale_sec_readings, set(), f"stale security readings not in nyxus-shield LAYERS: {stale_sec_readings}")

        # Lockdown plan title + all 5 step titles must match privacy readings (apart from the Wi-Fi / Bluetooth radio tiles).
        expected_lockdown = {lockdown_title} | lockdown_step_titles
        actual_lockdown = priv_readings - {"Wi-Fi", "Bluetooth"}
        self.assertEqual(
            actual_lockdown,
            expected_lockdown,
            f"SettingsIndex.qml privacy lockdown readings drifted from bin/nyxus-shield: "
            f"missing={expected_lockdown - actual_lockdown}, extra={actual_lockdown - expected_lockdown}",
        )


if __name__ == "__main__":
    unittest.main()
