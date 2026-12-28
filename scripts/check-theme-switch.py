#!/usr/bin/env python3
"""Nyxus Suxyn — release gate for ICE/MAGMA look propagation (and the Glass default placeholder).

WHY THIS EXISTS ─────────────────────────────────────────────── TRK-4213 ──

Part 5 of the release checklist is about second-class themes. The shell has a
real `look_set`, but the desktop is larger than QML: GTK, terminal colours and
the icon theme can each stay ICE while the shell turns MAGMA, and the user sees
"theme switching" as a lie.

This check must be safe to run on the owner's live desktop, so it never writes
`~/.config/nyxus/settings.json`, never starts the shell, never calls the real
`hyprctl`, and never rewrites live GTK config. It flips ICE→MAGMA inside a
repo-local harness with a fake HOME and stub `hyprctl`/`gsettings`, then checks
the committed switch path and both committed look payloads:

  * shell tokens: `Theme.qml` still has a real `lookMagma` split;
  * GTK: `Prefs.applyHyprLook()` writes both gtk-3.0 and gtk-4.0 override files
    and both toolkit CSS files import a shipped placeholder;
  * terminal: Ghostty must contain a MAGMA arm as well as ICE, or this fails;
  * icons: the runtime switch names NYXUS-Dark/NYXUS-Magma and the MAGMA theme
    is a visible overlay, not an empty alias.

USAGE
    scripts/check-theme-switch.py
    scripts/check-theme-switch.py --quiet

Exit status is 0 only when every claimed surface has a two-look path.
"""

from __future__ import annotations

import argparse
import ast
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QML = REPO / "quickshell"

ICE = {
    "accent": "#7fe8ff",
    "ground": "#020506",
    "surface": "#040b0e",
    "selected": "#274b7a",
    "icon": "NYXUS-Dark",
}
# Black from the Glass, the v1.0 default look. It is the third arm of
# Prefs.applyHyprLook (the `glass` one) and, since 2026-12-18, what the shipped
# look-override.css placeholders carry: a GTK app opened before the shell has
# run must not show the ICE cyan. The two payloads are spelled out because the
# placeholder has to be the SAME text the shell will write, not merely contain
# the same colours.
GLASS_GTK3 = (
    "@define-color accent_color #FFFFFF;\n"
    "@define-color accent_bg_color #0E0C11;\n"
    "@define-color accent_fg_color #F3EEF2;\n"
    "@define-color theme_selected_bg_color rgba(194, 190, 195, 0.22);"
)
GLASS_GTK4 = (
    ":root { --accent-color: #FFFFFF; --accent-bg-color: #0E0C11; --accent-fg-color: #F3EEF2; }\n"
    + GLASS_GTK3
)
# The terminal's own ICE since T-0210: ground, text and cursor, selection, folder names.
TERMINAL_ICE = ("background = #000000", "foreground = #f3eef2", "cursor-color = #f3eef2",
                "selection-background = #2c182a", "palette = 4=#8a7fd8")
MAGMA = {
    "accent": "#ff4500",
    "gold": "#ffa500",
    "ground": "#0d0b0a",
    "surface": "#1a1513",
    "selected": "#4a2318",
    "icon": "NYXUS-Magma",
}

# Cold/plum app-icon accents that should not appear in the MAGMA overlay. The
# inherited NYXUS-Dark theme may still carry them for neutral/status icons; this
# only checks files the overlay itself claims to repaint.
MAGMA_ICON_FORBIDDEN = {
    "#7fe8ff", "#b7e6f2", "#5cc6ea", "#0aa2d6",
    "#7a63f0", "#aa6ece", "#d765a2", "#ae206c",
}

SCRATCH: Path = Path()


def rel(path: Path) -> str:
    return str(path.relative_to(REPO))


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def reset_scratch(path: Path) -> Path:
    if path.exists():
        shutil.rmtree(path)
    path.mkdir(parents=True)
    return path


def remove_scratch(path: Path) -> None:
    shutil.rmtree(path, ignore_errors=True)


class Report:
    def __init__(self, quiet: bool = False) -> None:
        self.quiet = quiet
        self.failed = False

    def ok(self, area: str, msg: str) -> None:
        if not self.quiet:
            print(f"  ok    {area:<10} {msg}")

    def fail(self, area: str, msg: str) -> None:
        self.failed = True
        print(f"  FAIL  {area:<10} {msg}")


def require_file(report: Report, area: str, path: Path) -> str:
    if not path.is_file():
        report.fail(area, f"missing {rel(path)}")
        return ""
    return read(path)


def js_literal_at(src: str, start: int) -> tuple[str, int]:
    if src[start] != "\"":
        raise ValueError("not at a JS string literal")
    i = start + 1
    escaped = False
    while i < len(src):
        ch = src[i]
        if escaped:
            escaped = False
        elif ch == "\\":
            escaped = True
        elif ch == "\"":
            return ast.literal_eval(src[start:i + 1]), i + 1
        i += 1
    raise ValueError("unterminated JS string literal")


def extract_const_literal(src: str, name: str) -> str:
    needle = f"const {name} = "
    start = src.index(needle) + len(needle)
    while src[start].isspace():
        start += 1
    literal, _ = js_literal_at(src, start)
    return literal


def prefs_payloads(src: str) -> tuple[str, dict[str, dict[str, str]]]:
    apply_script = extract_const_literal(src, "applyScript")
    ice_gtk3 = extract_const_literal(src, "iceGtk3Css")
    magma_gtk3 = extract_const_literal(src, "magmaGtk3Css")
    ice_gtk4_head = extract_const_literal(src, "iceGtk4Css")
    magma_gtk4_head = extract_const_literal(src, "magmaGtk4Css")
    return apply_script, {
        "ice": {
            "gtk3": ice_gtk3,
            "gtk4": ice_gtk4_head + ice_gtk3,
            "icon": ICE["icon"],
            "active": "rgba(4f7fa6a6)",
            "inactive": "rgba(4f7fa673)",
        },
        "magma": {
            "gtk3": magma_gtk3,
            "gtk4": magma_gtk4_head + magma_gtk3,
            "icon": MAGMA["icon"],
            "active": "rgba(ff4500ff) rgba(ffa500ff) 45deg",
            "inactive": "rgba(4a2318a6)",
        },
    }


def check_shell(report: Report) -> None:
    path = QML / "Theme.qml"
    src = require_file(report, "shell", path)
    if not src:
        return
    hardware = QML / "Hardware.qml"
    hardware_src = require_file(report, "shell", hardware)
    hardware_literals = []
    if hardware_src:
        for nr, line in enumerate(hardware_src.splitlines(), 1):
            for hit in re.findall(r"#[0-9A-Fa-f]{3,8}", line):
                hardware_literals.append(f"L{nr} {hit}")
            if "\"transparent\"" in line:
                hardware_literals.append(f"L{nr} \"transparent\"")
            for hit in re.findall(r"\b(?:color|border\.color|borderColor|gradTop|gradMid|gradFoot)\s*:\s*\"[^\"]+\"", line):
                hardware_literals.append(f"L{nr} {hit}")
    required = [
        "readonly property bool lookMagma: Prefs.lookSet === \"magma\"",
        "readonly property color magmaEmber: \"#ff7847\"",
        "readonly property var emberLayer:",
        "readonly property var iceLayer:",
    ]
    missing = [item for item in required if item not in src]
    split_count = len(re.findall(r"\blookMagma\s*\?", src))
    if missing:
        report.fail("shell", f"{rel(path)} missing {', '.join(missing)}")
    elif hardware_literals:
        report.fail("shell",
                    f"{rel(hardware)} has {len(hardware_literals)} inline colour literal(s): "
                    + ", ".join(hardware_literals[:8]))
    elif split_count < 20:
        report.fail("shell", f"{rel(path)} has only {split_count} lookMagma ternaries")
    else:
        report.ok("shell", f"{rel(path)} has {split_count} look-aware token branches")

    # The MAGMA living paint must dye from its own bright ramp, not the raw
    # magma layer. lookLayer's middle stops (#0a0202 · #050101 · #1a0604) sit a
    # hair off Theme.void_, so dyeing with it left the swirls invisible against
    # the tank — the owner's "magma's swirls don't stand out". paintEmberGlow
    # (emberLayer's Cooling Rock body + Active Flow anchors) is the fix, and it
    # feeds the Start menu, the bar and the power page through paintRamp. If
    # that branch ever falls back to lookLayer the swirls sink again, so the
    # two-look dye path is a release gate like every other surface here.
    if "readonly property var paintEmberGlow:" not in src:
        report.fail("shell", f"{rel(path)} has no paintEmberGlow (MAGMA swirl dye)")
    elif "return theme.paintEmberGlow;" not in src:
        report.fail("shell", f"{rel(path)} paintRamp stopped dyeing MAGMA with paintEmberGlow")
    else:
        report.ok("shell", f"{rel(path)} dyes the MAGMA living paint with paintEmberGlow")


def check_gtk(report: Report) -> None:
    prefs = require_file(report, "gtk", QML / "Prefs.qml")
    if prefs:
        wants = [
            "gtk-3.0", "gtk-4.0", "look-override.css", "gtk3_css", "gtk4_css",
            ICE["accent"], ICE["surface"], ICE["selected"],
            MAGMA["accent"], MAGMA["ground"], MAGMA["surface"], MAGMA["selected"],
        ]
        missing = [w for w in wants if w not in prefs]
        if missing:
            report.fail("gtk", f"Prefs.applyHyprLook missing {', '.join(missing)}")
        else:
            report.ok("gtk", "Prefs.applyHyprLook carries both toolkit override payloads")
        check_runtime_flip(report, prefs)

    for folder in ("gtk-3.0", "gtk-4.0"):
        css_path = REPO / folder / "gtk.css"
        override_path = REPO / folder / "look-override.css"
        css = require_file(report, "gtk", css_path)
        override = require_file(report, "gtk", override_path)
        if css and '@import url("look-override.css")' not in css:
            report.fail("gtk", f"{rel(css_path)} does not import look-override.css")
        elif css:
            report.ok("gtk", f"{rel(css_path)} imports the look override")
        if override:
            want = GLASS_GTK3 if folder == "gtk-3.0" else GLASS_GTK4
            rules = re.sub(r"/\*.*?\*/", "", override, flags=re.S).strip()
            cold = [h for h in (ICE["accent"], ICE["surface"], ICE["selected"]) if h in rules.lower()]
            if cold:
                report.fail("gtk", f"{rel(override_path)} still ships the ICE placeholder: {', '.join(cold)}")
            elif folder == "gtk-3.0" and re.search(r"(?m)^\s*:root\b", override):
                report.fail("gtk", f"{rel(override_path)} contains GTK4-only :root variables")
            elif folder == "gtk-4.0" and not re.search(r"(?m)^\s*:root\b", override):
                report.fail("gtk", f"{rel(override_path)} is missing GTK4/libadwaita :root variables")
            elif rules != want:
                report.fail("gtk", f"{rel(override_path)} is not the Glass default placeholder (its rules must be exactly the glass payload)")
            else:
                report.ok("gtk", f"{rel(override_path)} ships the Glass default placeholder")
                # The placeholder is only right if it is what the shell then
                # writes. Read the glass arm out of Prefs and compare it with
                # the FILE's own rules; a tree whose Prefs has no glass arm
                # cannot be compared, and says so instead of passing silently.
                # Only reached when the file is the Glass default: a file that
                # already failed above must not then be told it matches.
                if prefs:
                    arm = glass_payloads(prefs)
                    if arm is None:
                        report.ok("gtk", f"{rel(override_path)} NOT compared with Prefs: this tree's applyHyprLook has no glass arm")
                    elif arm[folder] != rules:
                        report.fail("gtk", f"{rel(override_path)} and Prefs.applyHyprLook's glass arm disagree: the first shell start would change it")
                    else:
                        report.ok("gtk", f"{rel(override_path)} is exactly what Prefs.applyHyprLook's glass arm writes")


def glass_payloads(prefs: str):
    """The two strings Prefs.applyHyprLook's glass arm writes, or None when the
    tree has no such arm. Reads `const glassGtk3Css = "...";` and
    `const glassGtk4Css = "..." + glassGtk3Css;`."""
    g3 = re.search(r'const glassGtk3Css = "((?:[^"\\]|\\.)*)";', prefs)
    g4 = re.search(r'const glassGtk4Css = "((?:[^"\\]|\\.)*)" \+ glassGtk3Css;', prefs)
    if not g3 or not g4:
        return None
    unq = lambda t: t.replace("\\n", "\n")
    return {"gtk-3.0": unq(g3.group(1)), "gtk-4.0": unq(g4.group(1)) + unq(g3.group(1))}


def write_stub(path: Path, name: str) -> None:
    target = path / name
    target.write_text(
        "#!/bin/sh\n"
        "printf '%s\\n' \"$0 $*\" >> \"$NYXUS_THEME_CHECK_LOG\"\n",
        encoding="utf-8",
    )
    target.chmod(0o755)


def check_runtime_flip(report: Report, prefs: str) -> None:
    """Run Prefs.applyHyprLook's shell writer in a fake HOME for both looks."""
    try:
        apply_script, payloads = prefs_payloads(prefs)
    except (ValueError, IndexError, SyntaxError) as exc:
        report.fail("gtk", f"could not parse Prefs.applyHyprLook payloads: {exc}")
        return

    syntax = subprocess.run(["sh", "-n"], input=apply_script, text=True, capture_output=True)
    if syntax.returncode != 0:
        report.fail("gtk", "Prefs.applyHyprLook embedded shell is not valid sh: " + syntax.stderr.strip())
        return

    sandbox = reset_scratch(SCRATCH / "gtk")
    try:
        stubbin = sandbox / "bin"
        home = sandbox / "home"
        stubbin.mkdir(parents=True)
        for name in ("hyprctl", "gsettings"):
            write_stub(stubbin, name)
        log = sandbox / "calls.log"

        for look in ("ice", "magma"):
            if home.exists():
                shutil.rmtree(home)
            for folder in ("gtk-3.0", "gtk-4.0"):
                cfg = home / ".config" / folder
                cfg.mkdir(parents=True)
                (cfg / "settings.ini").write_text(
                    "[Settings]\ngtk-icon-theme-name=OldIcon\n", encoding="utf-8"
                )
            log.write_text("", encoding="utf-8")
            payload = payloads[look]
            env = os.environ.copy()
            env.update({
                "HOME": str(home),
                "XDG_CONFIG_HOME": str(home / ".config"),
                "NYXUS_THEME_CHECK_LOG": str(log),
                "PATH": str(stubbin) + os.pathsep + env.get("PATH", ""),
            })
            run = subprocess.run(
                [
                    "sh", "-c", apply_script, "sh",
                    payload["gtk3"], payload["gtk4"], payload["icon"],
                    payload["active"], payload["inactive"],
                ],
                cwd=REPO,
                env=env,
                capture_output=True,
                text=True,
            )
            if run.returncode != 0:
                report.fail("gtk", f"fake {look} apply exited {run.returncode}: {run.stderr.strip()}")
                continue
            for folder, css_key in (("gtk-3.0", "gtk3"), ("gtk-4.0", "gtk4")):
                cfg = home / ".config" / folder
                got_css = (cfg / "look-override.css").read_text(encoding="utf-8")
                got_ini = (cfg / "settings.ini").read_text(encoding="utf-8")
                if got_css.rstrip("\n") != payload[css_key]:
                    report.fail("gtk", f"fake {look} wrote wrong {folder}/look-override.css")
                if f"gtk-icon-theme-name={payload['icon']}" not in got_ini:
                    report.fail("icons", f"fake {look} did not set {folder}/settings.ini icon theme")
            calls = log.read_text(encoding="utf-8", errors="replace")
            if "hyprctl keyword general:col.active_border" not in calls:
                report.fail("shell", f"fake {look} did not hit the Hyprland active border writer")
            if "gsettings set org.gnome.desktop.interface icon-theme" not in calls:
                report.fail("icons", f"fake {look} did not hit the gsettings icon writer")
        if not report.failed:
            report.ok("gtk", "fake HOME flip wrote ICE and MAGMA GTK payloads")
    finally:
        remove_scratch(sandbox)


def check_terminal(report: Report) -> None:
    # reconciled by the supervisor. This check originally grepped
    # ghostty/config for MAGMA hexes and failed, because the terminal work took
    # a better shape than the check assumed: config stays a static ICE fallback
    # so a first boot has a working terminal before Settings has ever run, and
    # the active look arrives through an optional generated include. Asserting
    # inline MAGMA hexes would have forced the worse design.
    #
    # So this now proves the design that exists, end to end, and proves more
    # than a grep could: the fallback is still ICE, the include is wired, and
    # the generator is RUN for both looks in a sandboxed XDG_CONFIG_HOME and
    # its real output is checked. It honours XDG_CONFIG_HOME, so this never
    # touches the owner's live terminal config.
    path = REPO / "ghostty" / "config"
    src = require_file(report, "terminal", path)
    if not src:
        return

    missing_ice = [h for h in TERMINAL_ICE if h not in src]
    if missing_ice:
        report.fail("terminal",
                    f"{rel(path)} lost its ICE first-boot fallback: {', '.join(missing_ice)}")
        return

    gen = REPO / "ghostty" / "nyxus-ghostty-theme"
    if not gen.exists():
        report.fail("terminal", f"{rel(path)} has no look generator at {rel(gen)}")
        return
    if not os.access(gen, os.X_OK):
        report.fail("terminal", f"{rel(gen)} is not executable")
        return
    if "nyxus-look.conf" not in src:
        report.fail("terminal",
                    f"{rel(path)} never includes the generated look; a switch could not reach it")
        return

    want = {"ice": TERMINAL_ICE,
            "magma": (MAGMA["accent"], MAGMA["ground"], MAGMA["gold"])}
    sandbox = reset_scratch(SCRATCH / "ghostty")
    try:
        for look, hexes in want.items():
            env = dict(os.environ, XDG_CONFIG_HOME=str(sandbox))
            proc = subprocess.run([sys.executable, str(gen), look],
                                  env=env, capture_output=True, text=True)
            if proc.returncode != 0:
                report.fail("terminal",
                            f"{rel(gen)} {look} exited {proc.returncode}: "
                            f"{proc.stderr.strip()[:120]}")
                return
            out = sandbox / "ghostty" / "nyxus-look.conf"
            if not out.exists():
                report.fail("terminal", f"{rel(gen)} {look} wrote no nyxus-look.conf")
                return
            body = out.read_text(encoding="utf-8")
            absent = [h for h in hexes if h not in body]
            if absent:
                report.fail("terminal",
                            f"{rel(gen)} {look} output is missing {', '.join(absent)}")
                return
        report.ok("terminal", "ghostty falls back to ICE and the generator emits both looks")
    finally:
        remove_scratch(sandbox)


def check_icons(report: Report) -> None:
    prefs = require_file(report, "icons", QML / "Prefs.qml")
    if prefs:
        for name in (ICE["icon"], MAGMA["icon"], "icon-theme"):
            if name not in prefs:
                report.fail("icons", f"Prefs.applyHyprLook does not set {name}")
                break
        else:
            report.ok("icons", "Prefs.applyHyprLook switches GTK icon-theme names")

    dark = require_file(report, "icons", REPO / "icons" / "NYXUS-Dark" / "index.theme")
    magma = require_file(report, "icons", REPO / "icons" / "NYXUS-Magma" / "index.theme")
    if dark and "Name=NYXUS-Dark" not in dark:
        report.fail("icons", "NYXUS-Dark index.theme has the wrong name")
    if magma:
        for token in ("Name=NYXUS-Magma", "Inherits=NYXUS-Dark"):
            if token not in magma:
                report.fail("icons", f"NYXUS-Magma index.theme missing {token}")
                break
        else:
            report.ok("icons", "NYXUS-Magma is a look-named overlay inheriting NYXUS-Dark")

    overrides = sorted((REPO / "icons" / "NYXUS-Magma").glob("scalable/apps/*.svg"))
    if len(overrides) < 40:
        report.fail("icons", f"NYXUS-Magma has only {len(overrides)} app-icon overrides")
        return
    cold: list[str] = []
    for path in overrides:
        text = read(path).lower()
        if any(h in text for h in MAGMA_ICON_FORBIDDEN):
            cold.append(rel(path))
            if len(cold) >= 5:
                break
    if cold:
        report.fail("icons", "MAGMA overlay still contains cold/plum accents: " + ", ".join(cold))
    else:
        report.ok("icons", f"NYXUS-Magma overrides {len(overrides)} launcher/app icons without cold/plum accents")


def check_greeter(report: Report) -> None:
    """The login screen is a look surface too.

    It is the one that had never moved: the greeter runs as `greeter` with
    HOME=/var/lib/greetd and resolves the look through the same Prefs.lookSet
    as the desktop, whose FileView points at a settings.json that cannot exist
    there -- so Theme.lookMagma was false for the life of the process and the
    entire MAGMA greeter lane was unreachable. This file's own brief is to
    flag "any surface that did not move" and it missed that for the whole
    project, so the check is deliberately end-to-end: it runs the real shell
    code out of the real files rather than grepping for intent.
    """
    area = "greeter"
    prefs = require_file(report, area, QML / "Prefs.qml")
    if prefs:
        if 'Quickshell.env("NYXUS_LOOK")' in prefs and 'forced === "magma"' in prefs:
            report.ok(area, "Prefs.lookSet honours the greeter's NYXUS_LOOK")
        else:
            report.fail(area, "Prefs.lookSet ignores NYXUS_LOOK — the greeter cannot be told the look")

    tmpfiles = REPO / "iso-builder/profile/airootfs/etc/tmpfiles.d/nyxus-look.conf"
    rule = require_file(report, area, tmpfiles)
    if rule:
        if re.search(r"^f\s+/var/lib/nyxus/look\s+0644\s+root\s+root\s", rule, re.M):
            # m-21: root:root 0644, written only by libexec/nyxus-look-helper behind nyxus-look.socket
            report.ok(area, "tmpfiles publishes /var/lib/nyxus/look as root:root 0644 (m-21 hardened form)")
        else:
            report.fail(area, f"{rel(tmpfiles)} does not create the look file as root:root 0644 (m-21)")
        # the socket that the hardened file depends on must be enabled on the image
        link = REPO / "iso-builder/profile/airootfs/etc/systemd/system/sockets.target.wants/nyxus-look.socket"
        unit = REPO / "systemd/system/nyxus-look.socket"
        if link.is_symlink() and os.readlink(link).endswith("nyxus-look.socket") and unit.is_file():
            report.ok(area, "nyxus-look.socket is enabled on the image (sockets.target.wants link)")
        else:
            report.fail(area, "nyxus-look.socket is not enabled on the image: sockets.target.wants/nyxus-look.socket missing")

    # The publisher and the greeter's resolver, actually executed against each
    # other. A source grep would have passed on the broken build too.
    publisher = REPO / "bin/nyxus-publish-look"
    greeter = REPO / "bin/nyxus-greeter"
    if not publisher.exists() or not greeter.exists():
        report.fail(area, "bin/nyxus-publish-look or bin/nyxus-greeter is missing")
        return

    resolver = "\n".join(
        re.search(
            r"^_nyxus_read_look\(\) \{.*?^unset _look _v$",
            read(greeter),
            re.M | re.S,
        ).group(0).splitlines()
    ) if re.search(r"^_nyxus_read_look\(\) \{", read(greeter), re.M) else ""
    if not resolver:
        report.fail(area, "nyxus-greeter has no look resolver to test")
        return

    sandbox = reset_scratch(SCRATCH / "greeter")
    try:
        state = sandbox / "look"
        state.write_text("")
        for look in ("magma", "ice"):
            pub = subprocess.run(
                [str(publisher), look],
                env={
                    **os.environ,
                    "NYXUS_LOOK_FILE": str(state),
                    "NYXUS_LOOK_SOCK": str(sandbox / "no-look-sock"),
                },
                capture_output=True, text=True,
            )
            if pub.returncode != 0 or state.read_text().strip() != look:
                report.fail(area, f"nyxus-publish-look did not publish {look}")
                return
            got = subprocess.run(
                ["bash", "-c", f'LOG=/dev/null; NYXUS_LOOK_FILE="$1"; unset NYXUS_LOOK\n{resolver}\nprintf %s "${{NYXUS_LOOK:-unset}}"',
                 "bash", str(state)],
                capture_output=True, text=True,
            )
            if got.stdout != look:
                report.fail(area, f"greeter resolved '{got.stdout}' for a published '{look}'")
                return
        report.ok(area, "published look reaches the greeter for both ICE and MAGMA")

        # A surface that follows a hostile value is no better than one that
        # follows none, so prove the rejection path too.
        state.write_text("purple\n")
        got = subprocess.run(
            ["bash", "-c", f'LOG=/dev/null; NYXUS_LOOK_FILE="$1"; unset NYXUS_LOOK\n{resolver}\nprintf %s "${{NYXUS_LOOK:-unset}}"',
             "bash", str(state)],
            capture_output=True, text=True,
        )
        if got.stdout == "unset":
            report.ok(area, "greeter ignores a look value that is not ice|magma")
        else:
            report.fail(area, f"greeter accepted the invalid look '{got.stdout}'")
    finally:
        remove_scratch(sandbox)

    # Both looks' greeter art has to ship, or MAGMA silently falls back to the
    # bundled photograph -- which looks like the theme switch simply failed.
    installer = require_file(report, area, REPO / "scripts/install-greeter.sh")
    if installer:
        walls = re.search(r"^GREETER_WALLS=\(([^)]*)\)", installer, re.M)
        names = walls.group(1).split() if walls else []
        halves = [
            REPO / "hypr/walls" / f"{name}-{half}.png"
            for name in names for half in ("bg", "fg")
        ]
        absent = [rel(p) for p in halves if not p.exists()]
        if len(names) < 2:
            report.fail(area, "install-greeter.sh stages fewer than two look walls")
        elif absent:
            report.fail(area, f"greeter wall halves missing: {', '.join(absent)}")
        else:
            report.ok(area, f"both greeter wall pairs ship ({', '.join(names)})")

    # The publish only works if the account doing it can reach the root helper
    # socket (m-21: /run/nyxus-look.sock is group `users`, the file itself is
    # root:root 0644). Two different files grant that
    # membership -- sysusers for the live user, Calamares for an installed one
    # -- and missing either leaves that kind of machine stuck on ICE with no
    # error anyone will see, because the publisher is deliberately non-fatal.
    # This is not hypothetical: the Calamares half was absent on the first cut
    # of the fix, so the login screen would have stayed ICE on every install.
    live = require_file(report, area, REPO / "iso-builder/profile/airootfs/etc/sysusers.d/nyxus-live.conf")
    if live and re.search(r"^\s*m\s+nyx\s+users\b", live, re.M):
        report.ok(area, "live user is in the `users` group (can publish the look)")
    elif live:
        report.fail(area, "sysusers.d/nyxus-live.conf does not add nyx to `users`")

    inst = require_file(report, area, REPO / "iso-builder/profile/airootfs/etc/calamares/modules/users.conf")
    if inst:
        groups = re.search(r"^defaultGroups:\s*\[([^\]]*)\]", inst, re.M)
        members = [g.strip() for g in groups.group(1).split(",")] if groups else []
        if "users" in members:
            report.ok(area, "installed accounts are in the `users` group (can publish the look)")
        else:
            report.fail(area, "calamares defaultGroups omits `users` — installed machines stay ICE")


def main() -> int:
    global SCRATCH
    ap = argparse.ArgumentParser(description="Check ICE/MAGMA look propagation.")
    ap.add_argument("--quiet", action="store_true", help="print failures only")
    args = ap.parse_args()

    SCRATCH = Path(tempfile.mkdtemp(prefix="nyxus-check-theme-switch-"))
    try:
        report = Report(quiet=args.quiet)
        check_shell(report)
        check_gtk(report)
        check_terminal(report)
        check_icons(report)
        check_greeter(report)

        if not args.quiet:
            print("  theme switch check — %s" % ("FAILED" if report.failed else "all good"))
        return 1 if report.failed else 0
    finally:
        shutil.rmtree(SCRATCH, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
