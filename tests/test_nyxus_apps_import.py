#!/usr/bin/env python3
"""Hermetic import smoke tests for opt/nyxus Python apps (PRP-0017 / T-0022).

Verifies that:
  1. `nyxus_battery` and `nyxus_netusage` import cleanly in a fresh temporary
     HOME (no `~/.config/nyxus/accent.json`) without crashing on rule-8
     mixability checks, and resolve a hue-safe `A_SEAM` / `MASTHEAD_SEAM` used
     in `EXTRA_CSS`.
  2. Both apps import cleanly across every accent family in
     `nyxus_palette.ACCENT_FAMILIES`, with a per-family temp `accent.json` AND
     with both the current glacier seam and the neutral T-0011 hairline seam.
  3. Every `opt/nyxus/nyxus_*.py` module imports cleanly in a fresh temporary
     HOME via `importlib`.

Run:
    python3 tests/test_nyxus_apps_import.py
    python3 -m unittest tests.test_nyxus_apps_import
"""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
APP_DIR = REPO / "opt" / "nyxus"

# Neutral hairline seam introduced by theme refresh (T-0011); tested alongside
# the shipped palette seam so both remain compatible.
NEUTRAL_HAIRLINE_HEX = "#8b7a8a"


def _clean_env(home: Path) -> dict[str, str]:
    """Minimal headless environment pointed at a fresh scratch HOME."""
    env = {
        "HOME": str(home),
        "XDG_CONFIG_HOME": str(home / ".config"),
        "XDG_CACHE_HOME": str(home / ".cache"),
        "XDG_DATA_HOME": str(home / ".local" / "share"),
        "NYXUS_APP_DIR": str(APP_DIR),
        "PYTHONDONTWRITEBYTECODE": "1",
        "PATH": os.environ.get("PATH", "/usr/bin:/bin"),
        "LC_ALL": "C.UTF-8",
    }
    for key in ("TMPDIR", "XDG_RUNTIME_DIR"):
        if key in os.environ:
            env[key] = os.environ[key]
    return env


def _has_gtk4_adw() -> bool:
    code = (
        "import gi; gi.require_version('Gtk', '4.0'); "
        "gi.require_version('Adw', '1'); "
        "from gi.repository import Gtk, Adw"
    )
    r = subprocess.run(
        [sys.executable, "-I", "-B", "-c", code],
        capture_output=True,
        text=True,
        timeout=15,
    )
    return r.returncode == 0


def _load_accent_families() -> dict[str, tuple[str, str, str]]:
    code = (
        "import json, sys; "
        f"sys.path.insert(0, {str(APP_DIR)!r}); "
        "import nyxus_palette as p; "
        "print(json.dumps(p.ACCENT_FAMILIES))"
    )
    with tempfile.TemporaryDirectory() as tmp:
        r = subprocess.run(
            [sys.executable, "-I", "-B", "-c", code],
            env=_clean_env(Path(tmp)),
            capture_output=True,
            text=True,
            timeout=15,
        )
    if r.returncode != 0:
        raise RuntimeError(
            f"failed to load ACCENT_FAMILIES: {r.stderr or r.stdout}"
        )
    raw = json.loads(r.stdout)
    return {k: tuple(v) for k, v in raw.items()}


def _write_accent_json(home: Path, family: str, stops: tuple[str, str, str]) -> None:
    deep, base, _glow = stops
    conf = home / ".config" / "nyxus" / "accent.json"
    conf.parent.mkdir(parents=True, exist_ok=True)
    payload = {
        "active": family,
        "presets": {
            family: {
                "primary": base,
                "secondary": deep,
                "warn": "#9b621b",
                "ok": "#2cf597",
            }
        },
    }
    conf.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")


_APP_PROBE_SCRIPT = """
import importlib, json, sys
from pathlib import Path

app_dir, mod_name, app_id, family_override, seam_override = sys.argv[1:6]
sys.path.insert(0, app_dir)
import nyxus_palette as pal

if family_override:
    pal.APP_ACCENTS[app_id] = family_override

if seam_override:
    glacier = list(pal.GLACIER)
    glacier[4] = seam_override
    pal.GLACIER = tuple(glacier)
    pal.GLACIER_HAIRLINE = seam_override

mod = importlib.import_module(mod_name)
assert Path(mod.__file__).resolve().parent == Path(app_dir).resolve(), (
    f"shadowed import: {mod.__file__} not under {app_dir}"
)

# The resolved masthead seam must always pass rule-8 mixability over A_PANEL.
pal.assert_mixable(mod.A_PANEL, mod.A_SEAM, f"{mod_name} resolved A_SEAM")

# Confirm EXTRA_CSS parses cleanly through GTK4's real CssProvider.
import gi
gi.require_version("Gtk", "4.0")
from gi.repository import Gtk
css_errors = []
prov = Gtk.CssProvider()
prov.connect(
    "parsing-error",
    lambda _p, sec, err: css_errors.append(
        f"line {sec.get_start_location().lines + 1}: {err.message}"
    ),
)
prov.load_from_data(mod.EXTRA_CSS.encode("utf-8"))

out = {
    "family": mod.DEPTH["family"],
    "panel": mod.A_PANEL,
    "lit": mod.A_LIT,
    "ice_seam": mod.ICE_SEAM,
    "a_seam": mod.A_SEAM,
    "masthead_seam": mod.MASTHEAD_SEAM,
    "in_css": mod.MASTHEAD_SEAM in mod.EXTRA_CSS,
    "css_errors": css_errors,
    "delta_ice": pal.hue_delta(mod.A_PANEL, mod.ICE_SEAM),
    "delta_resolved": pal.hue_delta(mod.A_PANEL, mod.A_SEAM),
    "max_deg": pal.HUE_MIX_MAX_DEG,
}
print(json.dumps(out))
"""


class NyxusAppsImportTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.has_gtk = _has_gtk4_adw()
        cls.families = _load_accent_families()

    def _probe_app(
        self,
        home: Path,
        mod_name: str,
        app_id: str,
        family_override: str = "",
        seam_override: str = "",
    ) -> tuple[dict, str]:
        r = subprocess.run(
            [
                sys.executable,
                "-I",
                "-B",
                "-c",
                _APP_PROBE_SCRIPT,
                str(APP_DIR),
                mod_name,
                app_id,
                family_override,
                seam_override,
            ],
            env=_clean_env(home),
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(
            r.returncode,
            0,
            f"{mod_name} import failed (family={family_override or 'default'}, "
            f"seam={seam_override or 'default'}):\n{r.stderr or r.stdout}",
        )
        data = json.loads(r.stdout.strip().splitlines()[-1])
        self.assertTrue(
            data["in_css"],
            f"{mod_name}: MASTHEAD_SEAM {data['masthead_seam']!r} missing from EXTRA_CSS",
        )
        self.assertEqual(
            data["css_errors"],
            [],
            f"{mod_name}: GTK4 CSS parse errors: {data['css_errors']}",
        )
        self.assertLessEqual(
            data["delta_resolved"],
            data["max_deg"],
            f"{mod_name}: resolved seam delta {data['delta_resolved']:.1f} > {data['max_deg']}",
        )
        if data["delta_ice"] > data["max_deg"]:
            self.assertEqual(data["a_seam"], data["lit"])
            self.assertIn("warning:", r.stderr.lower())
        else:
            self.assertEqual(data["a_seam"], data["ice_seam"])
        return data, r.stderr

    def test_fresh_home_import_battery_and_netusage(self) -> None:
        if not self.has_gtk:
            self.skipTest("GTK4 / libadwaita GI typelibs not available")
        for mod_name, app_id in (
            ("nyxus_battery", "battery"),
            ("nyxus_netusage", "netusage"),
        ):
            with self.subTest(module=mod_name):
                with tempfile.TemporaryDirectory() as tmp:
                    home = Path(tmp) / "fresh_home"
                    home.mkdir()
                    self.assertFalse(
                        (home / ".config" / "nyxus" / "accent.json").exists()
                    )
                    self._probe_app(home, mod_name, app_id)

    def test_all_accent_families_with_accent_json(self) -> None:
        if not self.has_gtk:
            self.skipTest("GTK4 / libadwaita GI typelibs not available")
        self.assertGreaterEqual(len(self.families), 10)
        for mod_name, app_id in (
            ("nyxus_battery", "battery"),
            ("nyxus_netusage", "netusage"),
        ):
            for fam, stops in sorted(self.families.items()):
                with self.subTest(module=mod_name, family=fam):
                    with tempfile.TemporaryDirectory() as tmp:
                        home = Path(tmp) / f"home_{fam}"
                        home.mkdir()
                        _write_accent_json(home, fam, stops)
                        data, _ = self._probe_app(
                            home, mod_name, app_id, family_override=fam
                        )
                        self.assertEqual(data["family"], fam)

    def test_neutral_t0011_hairline_all_families(self) -> None:
        if not self.has_gtk:
            self.skipTest("GTK4 / libadwaita GI typelibs not available")
        for mod_name, app_id in (
            ("nyxus_battery", "battery"),
            ("nyxus_netusage", "netusage"),
        ):
            # Fresh install (no accent.json) with neutral T-0011 hairline seam.
            with self.subTest(module=mod_name, family="fresh-default"):
                with tempfile.TemporaryDirectory() as tmp:
                    home = Path(tmp) / "fresh_t0011"
                    home.mkdir()
                    data, _ = self._probe_app(
                        home,
                        mod_name,
                        app_id,
                        seam_override=NEUTRAL_HAIRLINE_HEX,
                    )
                    self.assertEqual(data["ice_seam"], NEUTRAL_HAIRLINE_HEX)
            # Every accent family with neutral T-0011 hairline seam.
            for fam, stops in sorted(self.families.items()):
                with self.subTest(module=mod_name, family=fam, seam="t0011"):
                    with tempfile.TemporaryDirectory() as tmp:
                        home = Path(tmp) / f"home_{fam}_t0011"
                        home.mkdir()
                        _write_accent_json(home, fam, stops)
                        data, _ = self._probe_app(
                            home,
                            mod_name,
                            app_id,
                            family_override=fam,
                            seam_override=NEUTRAL_HAIRLINE_HEX,
                        )
                        self.assertEqual(data["ice_seam"], NEUTRAL_HAIRLINE_HEX)

    def test_all_nyxus_modules_fresh_home_import_smoke(self) -> None:
        modules = sorted(p.stem for p in APP_DIR.glob("nyxus_*.py"))
        # a floor so an empty glob cannot pass; T-0037 archived 9 retired apps out (45 -> 36), hence 30
        self.assertGreaterEqual(
            len(modules), 30, f"expected >=30 nyxus_*.py modules, found {len(modules)}"
        )
        failures: list[str] = []
        skipped: list[str] = []
        import_code = (
            "import importlib, sys; "
            "from pathlib import Path; "
            "sys.path.insert(0, sys.argv[1]); "
            "mod = importlib.import_module(sys.argv[2]); "
            "assert Path(mod.__file__).resolve().parent == Path(sys.argv[1]).resolve(), "
            "f'shadowed import: {mod.__file__}'"
        )
        with tempfile.TemporaryDirectory() as tmp:
            for mod_name in modules:
                home = Path(tmp) / mod_name
                home.mkdir()
                r = subprocess.run(
                    [
                        sys.executable,
                        "-I",
                        "-B",
                        "-c",
                        import_code,
                        str(APP_DIR),
                        mod_name,
                    ],
                    env=_clean_env(home),
                    capture_output=True,
                    text=True,
                    timeout=20,
                )
                if r.returncode != 0:
                    tail = (r.stderr or r.stdout).strip().splitlines()
                    msg = tail[-1] if tail else f"exit {r.returncode}"
                    if not self.has_gtk and (
                        "gi" in msg or "Namespace" in msg or "Gtk" in msg
                    ):
                        skipped.append(f"{mod_name}: {msg}")
                    else:
                        failures.append(f"{mod_name}: {msg}")
        self.assertEqual(
            failures,
            [],
            f"fresh-HOME import failures ({len(failures)}/{len(modules)}):\n"
            + "\n".join(failures),
        )
        if skipped and len(skipped) == len(modules):
            self.skipTest("all modules require GTK bindings unavailable here")


if __name__ == "__main__":
    unittest.main(verbosity=2)
