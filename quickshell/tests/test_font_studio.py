#!/usr/bin/env python3
"""test_font_studio.py -- T-0081: bin/nyxus-fonts and Settings > Fonts & text size (SetPageFonts.qml).

  1. list: the three shelves, the curated fonts and the pairings, held against what fc-list says
  2. status: the defaults on a new account, and which preset suits which screen (made-up EDIDs)
  3. the four presets: well-formed XML, the right values, and fontconfig itself answers with them
  4. bad and hostile input: exit 2 and nothing written; a font whose NAME is XML stays a name
  5. --dry-run writes nothing and starts nothing; --apps is the only way to GTK and Qt
  6. backups, a save that fails half way, reset, and files that are not ours
  7. the order of the rules: an older fonts.conf neither beats the choice nor loses the shell's own rule
  8. the sample pictures: grey presets have no colour, subpixel presets do
  9. the page: qmllint, the same four presets as the tool, no shell script; then the REAL page, headless:
     adopt a terminal's change, two presets pressed in one breath, a pairing, reset (needs qs and cage)
 10. nothing personal in any of the four files

Everything happens in a scratch folder with its own HOME and XDG_CONFIG_HOME. `gsettings` is ALWAYS a stand-in:
the real one talks to the running desktop whatever folder it is given. Exit 0 pass, 1 fail, 77 no fontconfig.
(c) 2026 JOSEPH ANTHONY - NYX-J5W-2026-ANTHONY-LOCKED
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import pathlib
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zlib
from importlib.machinery import SourceFileLoader

sys.dont_write_bytecode = True
QS = pathlib.Path(__file__).resolve().parent.parent
REPO = QS.parent
TOOL, PAGE = REPO / "bin/nyxus-fonts", QS / "SetPageFonts.qml"
MINE = (TOOL, PAGE, REPO / "docs/FONT-STUDIO.md", pathlib.Path(__file__).resolve())
SYSTEM_PATH = "/usr/local/bin:/usr/bin:/bin"
PRESETS = {"retina4k": ("4K Retina Crisp", "hintslight", "none", "lcddefault"),
           "tv32": ("32-Inch TV High-Contrast", "hintfull", "none", "lcddefault"),
           "balanced": ("Balanced Default", "hintslight", "rgb", "lcddefault"),
           "smooth": ("Smooth Apple-Style", "none", "rgb", "lcdlight")}
bad = 0


def ok(cond: object, msg: str) -> bool:
    global bad
    if not cond:
        bad += 1
    print("  %s %s" % ("ok  " if cond else "FAIL", msg))
    return bool(cond)


if not all(shutil.which(t, path=SYSTEM_PATH) for t in ("fc-list", "fc-match", "fc-cache")):
    print("SKIP fontconfig is not installed")
    sys.exit(77)

loader = SourceFileLoader("nyxus_fonts", str(TOOL))
spec = importlib.util.spec_from_loader("nyxus_fonts", loader)
F = importlib.util.module_from_spec(spec)
sys.modules["nyxus_fonts"] = F
loader.exec_module(F)

work = pathlib.Path(tempfile.mkdtemp(prefix="t81-"))
stand, log = work / "stand", work / "called"
stand.mkdir()
(work / "run").mkdir(mode=0o700)
(work / "home").mkdir()
(stand / "gsettings").write_text('#!/bin/sh\nprintf \'gsettings|%s|%s|%s|%s\\n\' "$1" "$2" "$3" "$4" >> "$STAND_LOG"\n')
(stand / "gsettings").chmod(0o755)
taken = 0


def folder() -> pathlib.Path:
    """A new, empty XDG_CONFIG_HOME."""
    global taken
    taken += 1
    p = work / ("cfg%d" % taken)
    p.mkdir()
    return p


def environ(cfg: pathlib.Path, extra_path: pathlib.Path | None = None, **more: str) -> dict[str, str]:
    path = ":".join([str(p) for p in (extra_path, stand) if p] + [SYSTEM_PATH])
    return {"PATH": path, "HOME": str(work / "home"), "XDG_CONFIG_HOME": str(cfg), "XDG_CACHE_HOME": str(work / "cache"),
            "XDG_RUNTIME_DIR": str(work / "run"), "TMPDIR": str(work), "LANG": "C.UTF-8", "STAND_LOG": str(log),
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", **more}


def cli(cfg: pathlib.Path, *args: str, **kw) -> tuple[int, str, str]:
    r = subprocess.run([str(TOOL), *args], env=environ(cfg, **kw), capture_output=True, text=True, timeout=180)
    return r.returncode, r.stdout, r.stderr


def ask(cfg: pathlib.Path, *args: str, **kw) -> dict:
    """The JSON answer, with the exit code in it."""
    code, out, err = cli(cfg, *args, "--json", **kw)
    try:
        return {**json.loads(out), "code": code, "stderr": err}
    except ValueError:
        return {"ok": None, "code": code, "stderr": err, "stdout": out}


def files(root: pathlib.Path) -> dict[str, bytes]:
    return {str(p.relative_to(root)): p.read_bytes() for p in sorted(root.rglob("*")) if p.is_file()}


def fc(cfg: pathlib.Path, pattern: str) -> dict[str, str]:
    """What fontconfig itself answers, asked without the tool."""
    names = ("family", "hinting", "hintstyle", "autohint", "rgba", "lcdfilter", "dpi")
    fmt = "|".join("%%{%s}" % (n if n != "family" else "family[0]") for n in names)
    r = subprocess.run(["fc-match", "-f", fmt, pattern], env=environ(cfg), capture_output=True, text=True)
    return {**dict(zip(names, r.stdout.split("|"))), "stderr": r.stderr}


CONF, STATE, OLD = "fontconfig/conf.d/65-nyxus-fonts.conf", "nyxus/fonts.json", "fontconfig/fonts.conf"
HINT = {"none": "0", "hintslight": "1", "hintmedium": "2", "hintfull": "3"}
RGBA, LCD = {"rgb": "1", "bgr": "2", "none": "5"}, {"lcddefault": "1", "lcdlight": "2"}


# ── 1 · list ─────────────────────────────────────────────────────────────────────────────────────────────────
def face(*names: str, style: str = "Regular", spacing: str = "", scalable: str = "True", color: str = "False",
         lang: str = "de|en|pl", file: str = "/nonexistent.ttf") -> str:
    C = F.Catalogue
    return C._FACE + C._FIELD.join(["".join(n + C._NAME + "en" + C._ENTRY for n in names), style, "0", spacing, "False", scalable, color,
                          lang, file])


C_BROKEN = F.Catalogue._FACE + "half an answer"


def made_up(*faces: str) -> dict:
    """Keywords for cli/ask that put an fc-list with exactly these fonts in front of the real one."""
    d = work / ("fonts%d" % len(list(work.glob("fonts*"))))
    d.mkdir()
    (d / "faces").write_text("".join(faces), encoding="utf-8")
    (d / "fc-list").write_text('#!/bin/sh\nexec cat "%s/faces"\n' % d)
    (d / "fc-list").chmod(0o755)
    return {"extra_path": d}


def test_list() -> dict:
    print("1. list")
    cfg = folder()
    r = ask(cfg, "list")
    ok(r["code"] == 0 and r["ok"] and r["labels"] == {"ui": "UI Sans", "mono": "Monospace / Code", "display": "Display / Clock"},
       "fonts are sorted into UI Sans, Monospace / Code and Display / Clock")
    out = subprocess.run(["fc-list", "--format", "%{family}\n", ":"], env=environ(cfg), capture_output=True, text=True).stdout
    known = {F.fold(n) for line in out.splitlines() for n in line.split(",")}
    named = {c["name"]: c for c in r["curated"]}
    wanted = {"Inter", "Inter Display", "JetBrains Mono", "Space Grotesk", "Fira Code", "Noto Sans", "Cantarell", "Roboto", "Liberation Sans"}
    ok(wanted <= set(named), "every crisp font the brief names is on the curated list")
    wrong = [c.name for c in F.CURATED if named[c.name]["installed"] != any(F.fold(n) in known for n in (c.name, *c.also))]
    ok(not wrong, "installed or available agrees with fc-list for all %d curated fonts%s" % (len(named), wrong or ""))
    ok(all(c["installed"] or c["get"] for c in r["curated"]), "one that is not installed says where it comes from")
    ok(all(p["installed"] == (not p["missing"]) for p in r["pairings"]) and r["pairings"], "a pairing with a font missing says which")
    listed = [f["name"] for f in r["families"]]
    ok(len(listed) == len(set(listed)) == sum(len(g) for g in r["groups"].values()), "every family is on exactly one shelf")
    code, text, _ = cli(cfg, "list")
    ok(code == 0 and all(h in text for h in r["labels"].values()) and "Pairings" in text, "and it reads as plain text too")
    ok(files(cfg) == {}, "listing writes nothing")

    m = ask(cfg, "list", **made_up(
        face("Plain Text"), face("Grid Nine", spacing="100"), face("Dual Width", spacing="90"), face("Some Nerd Font Propo", "Some Mono Propo"),
        face("Old Serif"), face("Weather Icons"), face("Signs Only", lang="und-zsye"), face("Bitmap", scalable="False"),
        face("Paint", color="True"), face("Regular One", "Regular One Heavy", style="Heavy"), C_BROKEN, face("Split\nName")))
    g = m["groups"]
    ok(g["mono"] == ["Dual Width", "Grid Nine"], "fixed width is measured (spacing 90 and 100), not guessed: %s" % g["mono"])
    ok(g["ui"] == ["Plain Text", "Regular One", "Some Nerd Font Propo"] and g["display"] == ["Old Serif"], "a proportional Nerd Font is not code, a serif is not UI Sans")
    ok(m["counts"] == {"installed": 10, "usable": 6, "left_out": 4}, "icons, signs, bitmaps and colour pictures are left out; a broken answer or name makes no font: %s" % m["counts"])
    return r


# ── 2 · status ───────────────────────────────────────────────────────────────────────────────────────────────
def edid(wide: int, high: int, mm_w: int, mm_h: int) -> bytes:
    e = bytearray(128)
    e[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
    e[21], e[22] = mm_w // 10, mm_h // 10
    e[56], e[58], e[59], e[61] = wide & 255, (wide >> 8) << 4, high & 255, (high >> 8) << 4
    e[66], e[67], e[68] = mm_w & 255, mm_h & 255, (mm_w >> 8) << 4 | mm_h >> 8
    return bytes(e)


def test_status() -> None:
    print("2. status")
    cfg = folder()
    s = ask(cfg, "status")
    want = dict(ui="Inter", mono="JetBrainsMono Nerd Font", display="Inter Display", size=11, scale=1, hinting="hintslight",
                subpixel="rgb", lcdfilter="lcddefault", preset="balanced", preset_name="Balanced Default", source="defaults", managed=False)
    ok(s["code"] == 0 and {k: s[k] for k in want} == want, "a new account: the Nyxus defaults, Balanced Default, nothing applied yet")
    ok(set(s["effective"]) == {"ui", "mono", "display", "hinting", "subpixel", "lcdfilter"}, "and what programs really get, next to it")
    code, text, _ = cli(cfg, "status")
    ok(code == 0 and "Balanced Default" in text and "Nothing has been applied" in text and files(cfg) == {}, "as text it says so, and writes nothing")
    (cfg / "nyxus").mkdir()
    (cfg / "nyxus/settings.json").write_text(json.dumps({"font_hinting": False, "font_rgba": "bgr", "ui_font_size": 13, "font_scale": 9, "ui_font_mono": 5}))
    s = ask(cfg, "status")
    ok((s["source"], s["hinting"], s["subpixel"], s["size"], s["scale"], s["mono"]) == ("settings", "none", "bgr", 13, 1, "JetBrainsMono Nerd Font")
       and len(s["warnings"]) == 2, "choices from the older page are read; impossible values are named and skipped")
    drm = work / "drm"
    for name, state, data in (("card1-DP-1", "connected", edid(3840, 2160, 600, 340)), ("card1-HDMI-A-1", "connected", edid(1920, 1080, 700, 390)),
                              ("card1-eDP-1", "connected", edid(1920, 1080, 344, 194)), ("card1-DP-2", "disconnected", b""),
                              ("card1-DP-3", "connected", b"nonsense"), ("card1-DP-4", "connected", edid(1920, 1080, 0, 0))):
        (drm / name).mkdir(parents=True)
        (drm / name / "status").write_text(state + "\n")
        (drm / name / "edid").write_bytes(data)
    got = {x["name"]: (x["preset"], round(x["inches"])) for x in F.screens(str(drm))}
    ok(got == {"DP-1": ("retina4k", 27), "HDMI-A-1": ("tv32", 32), "eDP-1": ("balanced", 16)}, "a 27-inch 4K monitor, a 32-inch TV and a laptop each get their own preset: %s" % got)


# ── 3 · the presets ──────────────────────────────────────────────────────────────────────────────────────────
def drawn(match: ET.Element) -> dict[str, str]:
    return {e.get("name"): e[0].text for e in match.findall("edit")}


def test_presets() -> None:
    print("3. the four presets")
    cfg = folder()
    ok({p.id: (p.name, p.hinting, p.subpixel, p.lcdfilter) for p in F.PRESETS} == PRESETS, "four presets, by the names and values of the brief")
    for key, (name, hint, sub, lcd) in PRESETS.items():
        r = ask(cfg, "apply", "--preset", key)
        root = ET.fromstring((cfg / CONF).read_bytes())
        apps = [m for m in root.findall("match") if m.get("target") == "font" and all(t.get("compare") == "not_eq" for t in m.findall("test"))]
        rules = drawn(apps[0]) if len(apps) == 1 else {}
        want = dict(antialias="true", hinting="false" if hint == "none" else "true", hintstyle="hintnone" if hint == "none" else hint,
                    rgba=sub, lcdfilter=lcd, autohint="true" if key == "tv32" else "false", embeddedbitmap="false")
        ok(r["code"] == 0 and root.tag == "fontconfig" and rules == want, "%s: well-formed XML with the right values" % name)
        saved = json.loads((cfg / STATE).read_text())
        s = ask(cfg, "status")
        ok(saved["preset"] == s["preset"] == key and s["preset_name"] == name and s["source"] == "studio", "%s: saved, and status names it" % name)
        m = fc(cfg, "sans-serif")
        real = (m["hinting"] == ("False" if hint == "none" else "True"), hint == "none" or m["hintstyle"] == HINT[hint], m["rgba"] == RGBA[sub], m["lcdfilter"] == LCD[lcd])
        ok(all(real) and not m["stderr"], "%s: fontconfig answers with it, and has nothing to complain about%s" % (name, m["stderr"][:200]))
        ok(r["matches"] is s["matches"], "%s: apply and status agree on whether it is in use" % name)
    ask(cfg, "apply", "--hinting", "medium", "--subpixel", "bgr", "--size", "12.5", "--scale", "1.1")
    s = ask(cfg, "status")
    ok((s["preset"], s["hinting"], s["subpixel"], s["size"], s["scale"]) == ("custom", "hintmedium", "bgr", 12.5, 1.1), "values of your own are kept, and called Custom")
    r = ask(cfg, "apply", "--preset", "tv32", "--subpixel", "rgb")
    ok(r["choice"]["hinting"] == "hintfull" and r["choice"]["subpixel"] == "rgb" and r["choice"]["size"] == 12.5, "a flag beats the preset, and what is not named stays")


# ── 4 · bad and hostile input ────────────────────────────────────────────────────────────────────────────────
def test_input(shelves: dict) -> None:
    print("4. bad and hostile input")
    cfg = folder()
    proportional = shelves["ui"][0]
    for args, part in ((["--ui", "No Such Font 77"], "is not installed"), (["--ui", ""], "is empty"), (["--ui", "Inter\n<evil/>"], "control character"),
                       (["--ui", "Inter\x1b[2J"], "control character"), (["--ui", "x" * 200], "longer than"),
                       (["--display", "</family></prefer></alias><dir>/tmp</dir>"], "is not installed"), (["--mono", proportional], "fixed-width"),
                       (["--preset", "ultra"], "must be one of"), (["--hinting", "extreme"], "must be one of"), (["--subpixel", "xyz"], "must be one of"),
                       (["--lcdfilter", "heavy"], "must be one of"), (["--size", "400"], "from 8 to 20"), (["--size", "nan"], "from 8 to 20"),
                       (["--scale", "0"], "from 0.85 to 1.4"), (["--sise", "9"], "nrecognized"), (["--pre", "tv32"], "nrecognized")):
        r = ask(cfg, "apply", *args)
        ok(r["code"] == 2 and r["ok"] is False and part in r["error"], "%s: refused, exit 2" % (" ".join(args)[:40].encode("unicode_escape").decode()))
    ok(files(cfg) == {} and list(cfg.iterdir()) == [], "none of them left a file or a folder behind")
    code, out, err = cli(cfg, "apply", "--ui", "\x1b[2Jx")
    ok(code == 2 and out == "" and "\x1b" not in err, "as text, the reason goes to stderr and never carries an escape sequence")
    near = ask(cfg, "apply", "--ui", "Plan Text", **made_up(face("Plain Text")))
    ok(near["code"] == 2 and near["suggestions"] == ["Plain Text"], "a misspelt name is answered with the nearest one")

    hostile = ["Evil</family></prefer></alias><dir>/tmp</dir><alias>", 'A & B <"quoted"> \'x\'', "]]> --> <!-- &amp; %s", "--dash", "Ünïcode 字体"]
    fonts = made_up(*[face(n) for n in hostile], face("Mono One", spacing="100"))
    for name in hostile:
        cfg = folder()
        r = ask(cfg, "apply", "--ui=" + name, "--display=" + name, "--mono", "Mono One", **fonts)
        root = ET.fromstring((cfg / CONF).read_bytes()) if (cfg / CONF).exists() else ET.Element("none")
        inside = {a.findtext("family"): [f.text for f in a.findall("prefer/family")] for a in root.findall("alias")}
        kinds = {e.tag for e in root.iter()} - {"fontconfig", "description", "alias", "family", "prefer", "accept", "include", "match", "test", "edit", "string", "bool", "const", "double"}
        ok(r["code"] == 0 and inside.get("sans-serif") == [name] and inside.get("fantasy") == [name] and not kinds
           and json.loads((cfg / STATE).read_text())["ui"] == name, "an installed font called %s stays a name in the XML and the JSON" % ascii(name))
    try:
        F.check_conf(F.build_conf(F.Choice()).replace("<family>Inter</family>", "<family>Inter</family><family>Other</family>", 1), F.Choice())
        ok(False, "rules that do not read back as written are refused")
    except F.Failed:
        ok(True, "rules that do not read back as written are refused")


# ── 5 · --dry-run and --apps ─────────────────────────────────────────────────────────────────────────────────
def test_dry_and_apps(shelves: dict) -> None:
    print("5. --dry-run and --apps")
    cfg = folder()
    seen = work / "seen"
    spy = work / "spy"
    spy.mkdir()
    (spy / "fc-cache").write_text('#!/bin/sh\necho fc-cache >> "%s"\n' % seen)
    (spy / "fc-cache").chmod(0o755)
    log.unlink(missing_ok=True)
    r = ask(cfg, "apply", "--preset", "tv32", "--apps", "--dry-run", extra_path=spy)
    ok(r["code"] == 0 and r["dry_run"] and r["changed"] and ET.fromstring(r["conf"].encode()).tag == "fontconfig", "a dry run shows the whole file it would write")
    ok(list(cfg.iterdir()) == [] and not seen.exists() and not log.exists(), "and writes nothing, makes no folder, starts neither fc-cache nor gsettings")
    code, text, _ = cli(cfg, "apply", "--preset", "tv32", "--dry-run")
    ok(code == 0 and "Nothing was changed" in text and "<fontconfig>" in text, "as text it says so")
    r = ask(cfg, "apply", "--preset", "tv32", extra_path=spy)
    ok(seen.read_text().split() == ["fc-cache"] and r["cache"] is True, "a real apply refreshes the font list, once")
    ok(not log.exists() and r["apps"] is None, "without --apps nothing talks to the running desktop")

    six = "[Appearance]\nstyle=Fusion\n\n[Fonts]\nfixed=\"Old Mono,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\"\ngeneral=\"Old,9,-1,5,700,1,0,0,0,0,0,0,0,0,0,1\"\n\n[Interface]\ngeneral=keep me\n"
    five = "[Fonts]\ngeneral=\"Old,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1\"\nfixed=@Variant(\\0\\0)\n"
    for major, text in ((6, six), (5, five)):
        (cfg / ("qt%dct" % major)).mkdir()
        (cfg / ("qt%dct/qt%dct.conf" % (major, major))).write_text(text)
    ui, mono = shelves["ui"][0], next(m for m in shelves["mono"])
    r = ask(cfg, "apply", "--apps", "--ui", ui, "--mono", mono, "--size", "12", "--scale", "1.1", "--preset", "balanced")
    told = dict(line.split("|", 3)[3].split("|", 1) for line in log.read_text().splitlines())
    ok(r["code"] == 0 and told["font-name"] == "'%s'" % F.pango_font(ui, 12) and told["monospace-font-name"] == "'%s'" % F.pango_font(mono, 12)
       and told["text-scaling-factor"] == "1.10" and told["font-hinting"] == "'slight'" and told["font-antialiasing"] == "'rgba'" and told["font-rgba-order"] == "'rgb'",
       "--apps tells GTK the font, size, scale, hinting and stripes")
    now6, now5 = (cfg / "qt6ct/qt6ct.conf").read_text(), (cfg / "qt5ct/qt5ct.conf").read_text()
    ok(now6 == six.replace('"Old Mono,9', '"%s,12' % mono).replace('"Old,9', '"%s,12' % ui), "Qt 6: only the two names and sizes change, every other line and field stays")
    ok(now5 == '[Fonts]\ngeneral="%s,12,-1,5,50,0,0,0,0,0"\nfixed="%s,12,-1,5,50,0,0,0,0,0"\n' % (ui, mono), "Qt 5 gets the short form, the only one it can read")
    ok((cfg / "qt6ct/qt6ct.conf.bak").read_text() == six, "and the file it had is kept")
    ask(cfg, "apply", "--apps", "--preset", "retina4k")
    ok("font-antialiasing|'grayscale'" in log.read_text(), "subpixels off is grey smoothing for GTK, not jagged letters")
    ok([F.pango_font(n, 11) for n in ("Inter", "Arial Black", "Source Sans 3", "Noto Sans Display")] ==
       ["Inter 11", "Arial Black, 11", "Source Sans 3, 11", "Noto Sans Display 11"], "a name that ends like a style keeps its last word")
    r = ask(folder(), "apply", "--apps", "--ui", "It's, two", **made_up(face("It's, two"), face("Mono One", spacing="100")))
    ok(r["code"] == 0 and "It\\'s, two" in log.read_text(), "a quote in a name is escaped for GTK")


# ── 6 · backups, failures, reset ─────────────────────────────────────────────────────────────────────────────
def test_reversible() -> None:
    print("6. backups, failures and reset")
    cfg = folder()
    (cfg / "fontconfig/conf.d").mkdir(parents=True)
    (cfg / "fontconfig/conf.d/10-mine.conf").write_text("<fontconfig/>\n")
    own = '<?xml version="1.0"?>\n<fontconfig><!-- made by hand --></fontconfig>\n'
    (cfg / OLD).write_text(own)
    before = files(cfg)
    ask(cfg, "apply", "--preset", "tv32")
    first = files(cfg)
    ok(CONF + ".bak" not in first and set(first) - set(before) == {CONF, STATE}, "the first apply writes exactly the two files")
    r = ask(cfg, "apply", "--preset", "tv32")
    ok(r["changed"] is False and files(cfg) == first, "applying the same thing again changes nothing")
    ask(cfg, "apply", "--preset", "smooth")
    now = files(cfg)
    ok(now[CONF + ".bak"] == first[CONF] and now[STATE + ".bak"] == first[STATE], "the next one keeps both files as they were, in .bak")
    ok(not [n for n in now if pathlib.PurePath(n).name.startswith(".")], "no half-written file is left beside them")

    real = os.replace
    def second_fails(a, b, **k):
        if str(b).endswith("fonts.json"):
            raise OSError(28, "No space left on device")
        return real(a, b, **k)
    F.os.replace = second_fails
    try:
        F.save_together({cfg / CONF: b"new", cfg / STATE: b"new"})
        failed = ""
    except F.Failed as e:
        failed = str(e)
    finally:
        F.os.replace = real
    left = files(cfg)
    ok("Nothing was changed" in failed and left[CONF] == now[CONF] and left[STATE] == now[STATE] and set(left) == set(now), "if the second file cannot be saved, the first is put back")

    r = ask(cfg, "reset", "--dry-run")
    ok(r["changed"] and files(cfg) == left, "reset --dry-run only says what it would do")
    r = ask(cfg, "reset")
    after = files(cfg)
    ok(r["code"] == 0 and CONF not in after and STATE not in after, "reset takes both files away")
    ok(after[CONF + ".bak"] == now[CONF] and after[STATE + ".bak"] == now[STATE], "what they held is in .bak, so even a reset can be undone")
    ok({k: after[k] for k in before} == before, "your own fonts.conf and conf.d files are byte for byte what they were")
    ok(ask(cfg, "status")["source"] == "defaults" and ask(cfg, "reset")["changed"] is False, "status is back at the defaults, and a second reset has nothing to do")
    ask(cfg, "apply", "--preset", "smooth")
    ok(files(cfg)[CONF] == now[CONF], "and the same choice makes the same file again")

    link = folder()
    (link / "dotfiles").mkdir()
    (link / "nyxus").mkdir()
    (link / "dotfiles/fonts.json").write_text("{}")
    os.symlink("../dotfiles/fonts.json", link / STATE)
    ask(link, "apply", "--preset", "tv32")
    ok((link / STATE).is_symlink() and json.loads((link / "dotfiles/fonts.json").read_text())["preset"] == "tv32", "a link into a dotfiles folder stays a link")

    page_made = ('<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "fonts.dtd">\n<!-- %s -->\n<fontconfig><match target="font"><edit name="rgba" mode="assign"><const>rgb</const></edit>%%s</match>'
                 '<alias><family>sans-serif</family><prefer><family>%%s</family></prefer></alias></fontconfig>\n' % F.OLD_PAGE_MARK)
    shell_rule = '<test name="prgname" target="pattern"><string>quickshell</string></test>'
    for text, stays, what in ((page_made % ("", "Inter"), True, "the older page's fonts.conf with the default fonts stays"),
                              (page_made % ("", "Other Sans"), False, "one with a stale choice in it is put aside as .bak, not deleted"),
                              (page_made % (shell_rule, "Other Sans"), True, "one that also holds the shell's rule is left alone, and reset says so")):
        cfg = folder()
        (cfg / "fontconfig").mkdir()
        (cfg / OLD).write_text(text)
        r = ask(cfg, "reset")
        held = files(cfg)
        ok((held.get(OLD) == text.encode()) if stays else (OLD not in held and held[OLD + ".bak"] == text.encode()), what)
    ok(any("left alone" in w for w in r["warnings"]), "(it is in the answer's warnings)")


# ── 7 · the order of the rules ───────────────────────────────────────────────────────────────────────────────
def test_order(shelves: dict) -> None:
    print("7. an older fonts.conf")
    ui, mono, display = shelves["ui"][0], shelves["mono"][0], shelves["display"][0]
    others = [n for n in shelves["ui"] if n != ui]
    if not others:
        print("  SKIP this needs two UI fonts")
        return
    shell = "".join('<match target="font"><test name="prgname" target="pattern"><string>%s</string></test><edit name="hintstyle" mode="assign"><const>hintfull</const></edit>'
                    '<edit name="autohint" mode="assign"><bool>true</bool></edit><edit name="rgba" mode="assign"><const>none</const></edit></match>' % p for p in ("quickshell", "qs"))
    old = ('<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "fonts.dtd">\n<fontconfig><match target="font"><edit name="hinting" mode="assign"><bool>true</bool></edit>'
           '<edit name="hintstyle" mode="assign"><const>hintslight</const></edit><edit name="rgba" mode="assign"><const>rgb</const></edit><edit name="lcdfilter" mode="assign"><const>lcddefault</const></edit></match>'
           '<alias binding="same"><family>sans-serif</family><prefer><family>%s</family></prefer></alias>%s</fontconfig>\n' % (others[0], shell))
    cfg = folder()
    (cfg / "fontconfig").mkdir()
    (cfg / OLD).write_text(old)
    ok(fc(cfg, "sans-serif")["family"] == others[0], "(before: its font and its drawing rules are in force)")
    r = ask(cfg, "apply", "--preset", "smooth", "--ui", ui, "--mono", mono, "--display", display)
    got = [fc(cfg, g) for g in ("sans-serif", "monospace", "fantasy", "Nyxus Display")]
    ok([F.fold(g["family"]) for g in got] == [F.fold(n) for n in (ui, mono, display, display)], "the chosen fonts win over its fonts")
    ok(got[0]["hinting"] == "False" and got[0]["lcdfilter"] == "2" and r["matches"] and not r["warnings"], "the chosen sharpness wins over its rules, and apply has checked that")
    for prog in ("quickshell", "qs"):
        m = fc(cfg, "sans-serif:prgname=" + prog)
        ok(m["hinting"] == "False" and m["rgba"] == "5", "%s follows the hinting and never gets coloured edges" % prog)
    ask(cfg, "apply", "--preset", "balanced")
    for prog in ("quickshell", "qs"):
        m = fc(cfg, "sans-serif:prgname=" + prog)
        ok((m["hintstyle"], m["autohint"], m["rgba"]) == ("3", "True", "5"), "Balanced leaves the shell's own crisp-text rule exactly as it was (%s)" % prog)
    ok((cfg / OLD).read_text() == old, "and that file has not been touched")
    ok(fc(cfg, others[0])["family"] == others[0] and fc(cfg, others[0] + ",sans-serif")["family"] == others[0], "a program that asks for a font by name still gets that font")
    ok(fc(cfg, "sans-serif:dpi=192")["dpi"] == "192" and fc(cfg, "sans-serif")["dpi"] == "96", "a program that knows its screen's density keeps it")


def test_every_font(r: dict) -> None:
    """Newer fontconfig hands a program that asks for sans-serif only fonts it knows as one, unless the rule binds hard."""
    code = set(r["monospace"])
    if not code:
        print("  SKIP no fixed-width font is installed")
        return
    cfg, missed = folder(), []
    (cfg / CONF).parent.mkdir(parents=True)
    names = [f["name"] for f in r["families"]]
    for n in names:
        c = F.Choice(ui=n, mono=n if n in code else min(code), display=n)
        (cfg / CONF).write_text(F.build_conf(c), encoding="utf-8")
        missed += [n + " as " + role for role, g in F.GENERIC.items() if F.fold(fc(cfg, g)["family"]) != F.fold(getattr(c, role))]
    ok(not missed, "all %d fonts on the list are really delivered once they are chosen%s" % (len(names), ": not " + ", ".join(missed[:5]) if missed else ""))


# ── 8 · the pictures ─────────────────────────────────────────────────────────────────────────────────────────
def coloured(png: bytes) -> tuple[int, int]:
    """(pixels of a PNG that are not the paper, how many of those are coloured). 8 bits, no interlace, as cairo writes it."""
    at, data, wide, high, bpp = 8, b"", 0, 0, 3
    while at < len(png):
        size, kind = struct.unpack(">I4s", png[at:at + 8])
        body = png[at + 8:at + 8 + size]
        if kind == b"IHDR":
            wide, high, depth, ctype = struct.unpack(">IIBB", body[:10])
            assert depth == 8 and ctype in (2, 6), (depth, ctype)
            bpp = 3 if ctype == 2 else 4
        elif kind == b"IDAT":
            data += body
        at += 12 + size
    raw, prev, ink, colour = zlib.decompress(data), bytearray(wide * bpp), 0, 0
    paper = None
    for y in range(high):
        kind, row = raw[y * (wide * bpp + 1)], bytearray(raw[y * (wide * bpp + 1) + 1:(y + 1) * (wide * bpp + 1)])
        for i in range(len(row)):
            a, b, c = row[i - bpp] if i >= bpp else 0, prev[i], prev[i - bpp] if i >= bpp else 0
            if kind == 4:
                p = a + b - c
                add = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            else:
                add = (0, a, b, (a + b) // 2)[kind]
            row[i] = (row[i] + add) & 255
        prev = row
        for x in range(0, len(row), bpp):
            px = tuple(row[x:x + 3])
            paper = paper or px
            if px != paper:
                ink += 1
                colour += max(px) - min(px) > 24
    return ink, colour


def test_pictures() -> bool:
    print("8. the sample pictures")
    if not shutil.which("pango-view", path=SYSTEM_PATH):
        print("  SKIP pango-view is not installed")
        r = ask(folder(), "preview")
        ok(r["code"] == 1 and "pango" in r["error"], "without pango-view it says which package it needs")
        return False
    cfg, out = folder(), work / "pictures"
    r = ask(cfg, "preview", "--all", "--out", str(out), "--text", "Rag 0123", "--paper", "#000000")
    got = {s["id"]: pathlib.Path(s["file"]).read_bytes() for s in r.get("samples", [])}
    ok(r["code"] == 0 and set(got) == set(PRESETS) and all(struct.unpack(">II", got[s["id"]][16:24]) == (s["width"], s["height"]) for s in r["samples"]), "one PNG for each preset, with its size")
    ok(len(set(got.values())) == 4, "no two presets draw the same picture")
    for key, png in got.items():
        ink, colour = coloured(png)
        ok(ink > 100 and ((colour > 20) == (PRESETS[key][2] == "rgb")), "%s: %d pixels of ink, %d of them coloured" % (PRESETS[key][0], ink, colour))
    ok(files(cfg) == {}, "drawing a sample saves nothing")
    r = ask(cfg, "preview", "--preset", "tv32", "--out", str(out))
    ok(r["code"] == 0 and [s["id"] for s in r["samples"]] == ["choice"] and r["choice"]["preset"] == "tv32", "one choice, one picture")
    ok(all(ask(cfg, "preview", *a)["code"] == 2 for a in (["--paper", "red"], ["--px", "9000"], ["--text", "two\nlines"], ["--ui", "No Such Font 77"])), "bad colours, sizes, text and fonts are refused")
    return True


# ── 9 · the page ─────────────────────────────────────────────────────────────────────────────────────────────
def test_page_text() -> None:
    print("9. the page")
    text = PAGE.read_text(encoding="utf-8")
    code = "\n".join(re.sub(r"(^|\s)//.*", "", line) for line in text.splitlines())
    lint = next((p for p in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint") if os.access(p, os.X_OK)), None)
    if lint:
        r = subprocess.run([lint, "--max-warnings", "-1", "-I", str(QS), str(PAGE)], capture_output=True, text=True)
        ok(r.returncode == 0 and not re.search(r"(?m)^(Error|Warning)", r.stdout + r.stderr), "qmllint: no error and no warning")
    else:
        print("  SKIP Qt 6 qmllint is not installed: the syntax is held by the live page below")
    table = {m[0]: m[1:] for m in re.findall(r'\{ id: "(\w+)", hint: "(\w+)", rgba: "(\w+)", lcd: "(\w+)"', text)}
    ok(table == {k: v[1:] for k, v in PRESETS.items()}, "its four presets are the tool's four presets")
    ok(all('qsTr("%s")' % n in text for n in ("4K Retina Crisp", '32\\" TV Sharp', "Balanced", "Smooth", "Live preview", "Hinting", "Subpixel antialiasing", "to Nyxus defaults")), "presets, live preview, hinting, subpixels and the reset are on it")
    ok({"ui_font_family", "ui_font_mono", "ui_font_display", "ui_font_size", "font_scale", "font_hintstyle", "font_rgba", "font_lcdfilter"} <= set(re.findall(r'key: "(\w+)"', text)), "every choice has a control")
    ok(not re.search(r'"-c"|\bsh\b|gsettings|\bawk\b|fonts\.conf|sudo|pkexec', code), "no shell script, no gsettings and no fontconfig file of its own any more: the tool does it")
    ok('"--ui=" + page.family' in code, "a font name goes to the tool as one argument, so it can never be read as an option")


def real(tool: str) -> str | None:
    """Past the test runner's TRIPWIRE stand-ins: these runs are sealed (own HOME, no bus, headless screen)."""
    for d in SYSTEM_PATH.split(":"):
        p = os.path.join(d, tool)
        if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
            return p
    return None


PROBE = r"""import Quickshell
import QtQuick
ShellRoot {
  id: root
  property int step: 0
  property int waited: 0
  readonly property var p: pg.item
  function say(k, o) { o.step = k; console.log("T81 " + JSON.stringify(o)); root.step += 1; root.waited = 0; }
  function find(o, text, d) { if (!o || d > 90) return null; if (o.text === text && typeof o.clicked === "function") return o;
    var k = o.children || []; for (var i = 0; i < k.length; i++) { var r = root.find(k[i], text, d + 1); if (r) return r; } return null; }
  function now() { var l = p.live; return { preset: p.presetId, family: p.family, mono: p.mono, display: p.display, foreign: p.foreign, note: p.applyNote, untouched: p.untouched,
    live: l ? { ui: l.ui, mono: l.mono, display: l.display, preset: l.preset, managed: l.managed } : null, samples: Object.keys(p.samples).length, doc: SettingsStore.doc }; }
  function quiet() { return p && p.probed && p.live !== null && p.sampleTake > 0 && !p.saving; }
  FloatingWindow { visible: true; implicitWidth: 1100; implicitHeight: 900
    Loader { id: pg; width: 1060; height: 900; source: "SetPageFonts.qml" } }
  Timer { interval: 200; running: true; repeat: true; onTriggered: {
    root.waited += 1;
    if (root.waited > 150) { root.say("late", { at: root.step, status: pg.status }); Qt.quit(); return; }
    if (!root.quiet()) return;
    if (root.step === 0) { var o = root.now(); o.status = pg.status; o.fonts = p.families.length; o.code = p.monoFamilies.length; o.pairs = p.pairings.length;
      var b = root.find(pg.item, "Use them here", 0); o.button = b !== null; root.say("load", o); if (b) b.clicked(); }
    else if (root.step === 1 && !p.foreign && p.live.preset === p.presetId && !p.untouched) { root.say("adopted", root.now()); p.choosePreset(p.presets[1]); p.apply(); p.choosePreset(p.presets[3]); p.apply(); }
    else if (root.step === 2 && p.live.preset === "smooth") { root.say("preset", root.now()); p.choosePair(p.pairings[0]); }
    else if (root.step === 3 && p.live.ui === p.pairings[0].ui && p.live.mono === p.pairings[0].mono && p.live.display === p.pairings[0].display) {
      root.say("pair", root.now()); SettingsStore.clearValues(p.fontKeys); p.send("reset"); }
    else if (root.step === 4 && !p.live.managed && p.untouched) { root.say("reset", root.now()); Qt.quit(); } } }
}
"""


def test_live_page(shelves: dict, pictures: bool) -> None:
    qs, cage = real("qs"), real("cage")
    if not qs or not cage:
        print("  SKIP qs or cage is not installed: the page was not built")
        return
    box = work / "live"
    tree, home, b, called = box / "tree", box / "home", box / "bin", box / "called"
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", ".git"))
    (tree / "zz.qml").write_text(PROBE, encoding="utf-8")
    cfg = home / ".config"
    (cfg / "nyxus").mkdir(parents=True)
    (box / "run").mkdir(mode=0o700)
    b.mkdir()
    (cfg / "nyxus/settings.json").write_text('{"schema_version": 5}')
    shutil.copy(TOOL, b / "nyxus-fonts")
    for t in ("gsettings", "hyprctl", "udevadm", "nyxus-brightness", "nyxus-secure", "nyxus-hemera", "nyxus-shell-restart", "sudo", "pkexec", "wl-copy"):
        (b / t).write_text('#!/bin/sh\nprintf \'%s\\n\' "' + t + ' $*" >> "' + str(called) + '"\n')
        (b / t).chmod(0o755)
    ui = next((n for n in shelves["ui"] if n != "Inter"), shelves["ui"][0])
    ask(cfg, "apply", "--ui", ui, "--preset", "tv32")               # somebody used a terminal first
    env = {"PATH": "%s:%s" % (b, SYSTEM_PATH), "NYXUS_BIN_DIR": str(b), "LANG": "C.UTF-8", "HOME": str(home), "XDG_RUNTIME_DIR": str(box / "run"), "TMPDIR": str(box / "run"), "XDG_CACHE_HOME": str(work / "cache"),
           "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LOOK_SOCK": str(box / "no.sock"), "NYXUS_LOOK_FILE": str(box / "no/look"), "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus",
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless",
           "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"}
    r = subprocess.run(["timeout", "-k", "5", "170", cage, "--", qs, "-p", str(tree / "zz.qml")], env=env, capture_output=True, text=True)
    out = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    rows = {d["step"]: d for d in (json.loads(m) for m in re.findall(r"T81 (\{.*\})", out))}
    if not {"load", "adopted", "preset", "pair", "reset"} <= set(rows):
        ok(False, "the live page did not get through its steps, only %s:\n%s" % (sorted(rows), out[-2500:]))
        return
    errors = [line for line in out.splitlines() if "SetPageFonts.qml" in line and re.search(r"Error|Unable|loop|undefined|Cannot", line)]
    ok(not errors, "the live page has no binding error%s" % ("" if not errors else ": " + errors[0]))
    a, d, p, q, z = (rows[k] for k in ("load", "adopted", "preset", "pair", "reset"))
    ok(a["status"] == 1 and a["fonts"] > 0 and a["code"] > 0 and a["pairs"] == len(F.PAIRINGS), "it builds, with %d fonts, %d for code and the pairings" % (a["fonts"], a["code"]))
    ok(not pictures or a["samples"] == 4, "each preset tile has its real picture")
    ok(a["foreign"] and a["button"] and a["family"] == "Inter" and a["doc"] == {"schema_version": 5}, "opening it changes nothing; it says the fonts were changed in a terminal")
    ok(d["family"] == ui and d["preset"] == "tv32" and d["doc"].get("ui_font_family") == ui and d["doc"].get("font_hintstyle") == "hintfull", "Use them here takes them over into the settings")
    ok(p["preset"] == "smooth" and p["doc"]["font_hinting"] is False and p["note"] == "", "two presets pressed in one breath: the last one is the one in force")
    ok((q["live"]["ui"], q["live"]["mono"], q["live"]["display"]) == (q["family"], q["mono"], q["display"]) and q["live"]["preset"] == "smooth", "a pairing sets three fonts and leaves the sharpness alone")
    ok(z["doc"] == {"schema_version": 5} and z["preset"] == "balanced" and not (cfg / CONF).exists() and not (cfg / STATE).exists(), "Reset clears the settings and takes both files away")
    told = called.read_text() if called.exists() else ""
    ok("font-name 'Inter 11'" in told.rsplit("font-name '%s" % ui, 1)[-1], "and tells GTK the default font again")
    ok(not re.search(r"(?m)^(sudo|pkexec|nyxus-secure|nyxus-shell-restart)", told), "nothing asked for a password or restarted the shell")


# ── 10 · nothing personal ────────────────────────────────────────────────────────────────────────────────────
def test_leaks() -> None:
    print("10. nothing personal")
    # Fingerprints and lengths of the words that must not be here: this file does not hold them in any form.
    marks = {"d16bd74e03a0c59a0d71": 6,
             "6ffeca8635224eb55c67": 8,
             "1b9fbbbfd8e7713b46dc": 5,
             "a005037806e04c4fc2be": 6,
             "78d6ae2eb1e17ffb8631": 6}

    def named(text: str) -> bool:
        return any(marks.get(hashlib.sha256(b"T-0081:" + text[i:i + n].encode()).hexdigest()[:20]) == n
                   for n in sorted(set(marks.values())) for i in range(len(text) - n + 1))

    planted = "".join(map(chr, (106, 111, 115, 101, 112, 104)))
    ok(named("xx" + planted + "yy") and not named("nothing to see here"), "the check finds a planted name, wherever it stands")
    for path in MINE:
        text = path.read_text(encoding="utf-8")
        rest = "\n".join(line for line in text.lower().splitlines() if "nyx-j5w" not in line)
        ok(not named(rest) and not re.search(r"/home/[a-z]", rest) and not re.search(r"[\w.]+@[\w-]+\.\w", rest), "%s: no name, no home folder, no address" % path.name)
    ok(os.access(TOOL, os.X_OK) and TOOL.read_text().startswith("#!/usr/bin/python3 -I\n"), "the tool is executable and runs isolated")
    names = set(re.findall(r'\["([a-z-]+)"', TOOL.read_text())) & {"sudo", "pkexec", "systemctl", "sh", "bash"}
    ok(set(F.ALLOWED) == {"fc-list", "fc-match", "fc-cache", "pango-view", "gsettings"} and not names, "it can start five programs, and none of them can become root")


def main() -> int:
    try:
        r = test_list()
        shelves = {k: [n for n in v] for k, v in r["groups"].items()}
        test_status()
        test_presets()
        test_input(shelves)
        test_dry_and_apps(shelves)
        test_reversible()
        test_order(shelves)
        test_every_font(r)
        pictures = test_pictures()
        test_page_text()
        test_live_page(shelves, pictures)
        test_leaks()
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    rc = main()
    print("\ntest_font_studio: %s" % ("PASS" if rc == 0 else "FAIL (%d)" % bad))
    sys.exit(rc)
