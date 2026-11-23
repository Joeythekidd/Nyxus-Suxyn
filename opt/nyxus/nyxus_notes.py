#!/usr/bin/env python3
"""
Nyxus Suxyn Notes — a note-taking workstation.

Rebuilt 2026-08-11 against SPEC_NYXUS_APP_SUITE §2, which asks for "an
advanced note-taking workstation, Notepad++ class: sidebar for
notebooks/folders, rich-text or Markdown editing, code syntax highlighting,
quick-search indexing".

⚠ THIS SUPERSEDES THE 2026-05 HEADER, ON THE OWNER'S EXPLICIT RULING.
That header read "Philosophy: ONE textarea. Cream paper. Charcoal pencil.
No toolbar. No sidebar. No menus. No tags. No formatting." Agent S added a
note list in an earlier round and flagged the contradiction rather than
resolve it; the owner ruled on 2026-08-11 to build it out. The old
philosophy is recorded here because the record should say what changed and
why, not quietly disagree with itself.

WHAT IS KEPT FROM THE OLD APP, deliberately:
  · Notes are REAL FILES on disk, one per note, in
    ~/.config/nyxus/notes. Not a database, not a blob. You can cat them.
  · The title is the first line of the file, so it changes as you type it.
  · Autosave is debounced, and writes are atomic (temp + rename).

WHAT IS NEW:
  · Notebooks are SUBDIRECTORIES of that same folder, so the flat .txt
    files an older build wrote keep working exactly where they are, in a
    notebook called "Notes". There is no migration step and nothing is
    moved -- the safest migration is the one that does not run.
  · GtkSourceView editing: syntax highlighting for 180 languages picked
    from the file extension, line numbers, current-line highlight, bracket
    matching, auto-indent.
  · Find and replace, go-to-line, a Markdown preview, and a search that
    reads note BODIES, not just titles.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import base64
import json
import math
import os
import re
import shutil
import sys
import uuid
from pathlib import Path
from urllib.parse import unquote

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gtk, Gio, GLib, Gdk, Pango, PangoCairo  # noqa: E402

HAVE_SOURCE = True
try:
    gi.require_version("GtkSource", "5")
    from gi.repository import GtkSource  # noqa: E402
except (ValueError, ImportError):        # pragma: no cover
    HAVE_SOURCE = False

HAVE_CRYPTO = True
try:
    from cryptography.fernet import Fernet, InvalidToken
    from cryptography.hazmat.primitives.kdf.pbkdf2 import PBKDF2HMAC
    from cryptography.hazmat.primitives import hashes
except ImportError:                      # pragma: no cover
    HAVE_CRYPTO = False

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

from nyxus_glass import (apply_glass, head_rule, widget_face,  # noqa: E402
                         glass_stack)

# ── DEPTH — docs/DESIGN_DEPTH_2026-09-06.md ──────────────────────────────
# ⚠ RULE 0. `widget_face` is THE material and it is imported, never copied.
# There is deliberately no local definition of the face in this file: a
# second copy of one material becomes two materials that drift, which is
# exactly what TRK-3275 / TRK-3371 had to remove from `nyxus_media.py`.
# Vary it with its PARAMETERS — radius, padding, seam, glow — never by
# restating the recipe.

# Glacier ice chrome (owner 2026-08-20). Copied from nyxus_media.py —
# READ that file, do not edit it. These rungs live in theme/accent.json
# `_paint_layers.glacier`, so 13q11 accepts them. Hover glacier[5],
# focus glacier[0]. Magma is reserved for deleting a note.
#
# ⚠ RESOLVED, NOT RETYPED — 2026-09-07. Every name below used to be a hex
# literal with its palette name in the comment beside it. That made this
# app's twelve chrome rungs a SECOND COPY of the ramps: moving
# `GLACIER_PRIMARY` in `nyxus_palette.py` moved nothing here, and the only
# way to find out was a screenshot. A name is the wrong property for a
# colour (gate 13ua) and a comment cannot drift-check itself. They are
# aliases now, so the palette is load-bearing in this file.
#
# ⚠ THE LITERALS SURVIVE IN THE FALLBACK BELOW, AND THAT IS NOT THE SAME
# THING. That branch runs only when `nyxus_palette` cannot be imported at
# all — there is nothing to resolve against, so there is no second source
# of truth, only a last one.
try:
    from nyxus_palette import (
        GLACIER as _GLACIER, RAMP_GOLD as _RAMP_GOLD,
        MAGMA_DEEP as _MAGMA_DEEP, MAGMA_BASE as _MAGMA_BASE,
        MAGMA_GLOW as _MAGMA_GLOW,
    )
    ICE_FOCUS = _GLACIER[0]
    ICE_NAV = _GLACIER[1]
    ICE_DEEP = _GLACIER[3]
    ICE_SEAM = _GLACIER[4]
    ICE_HOVER = _GLACIER[5]
    ICE_PEAK = _GLACIER[6]
    GOLD_DEEP, GOLD_FILL, GOLD_LIT = _RAMP_GOLD
    # ⚠ THE SEMANTIC MAGMA, NOT `ACCENT_FAMILIES["magma"]`. The palette
    # names these three precisely so a call site never reaches into the
    # family tuple — reaching in is the retyping one indirection later.
    MAGMA_DEEP, MAGMA_FILL, MAGMA_HOT = (
        _MAGMA_DEEP, _MAGMA_BASE, _MAGMA_GLOW)
except Exception:                                     # pragma: no cover
    # ⚠ THE LITERALS LIVE HERE AND NOWHERE ELSE, which is a structural
    # claim and not a stylistic one: a hex at module level is a value the
    # app PAINTS, a hex in this branch is a value the app falls back to
    # when there is nothing to resolve against. The first draft of this
    # change put them in a module-level `_ICE_LITERALS` dict — tidier to
    # read, and it made every one of them live again by any measure that
    # walks the file. Twelve of them, in the app the owner named.
    ICE_FOCUS = "#7fe8ff"   # glacier[0]
    ICE_NAV = "#123a5e"     # glacier[1]
    ICE_DEEP = "#274b7a"    # glacier[3]
    ICE_SEAM = "#4f7fa6"    # glacier[4]
    ICE_HOVER = "#b7e6f2"   # glacier[5]
    ICE_PEAK = "#eefcff"    # glacier[6]
    GOLD_DEEP, GOLD_FILL, GOLD_LIT = "#50310b", "#9b621b", "#d8a464"
    MAGMA_DEEP, MAGMA_FILL, MAGMA_HOT = "#58100f", "#a33214", "#ff7847"
# GOLD_LIT is rule 4's "worth a glance" rung. Gold and magma sit 17 deg
# apart (rule 8's own table), so the two warm states here are one family.
ICE_SWEEP = (ICE_FOCUS, ICE_SEAM, ICE_HOVER, ICE_PEAK)


def ice_rgba(h: str, a: float = 1.0) -> tuple[float, float, float, float]:
    h = h.lstrip("#")
    return (int(h[0:2], 16) / 255.0,
            int(h[2:4], 16) / 255.0,
            int(h[4:6], 16) / 255.0, a)


def _bind_path(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    r = min(r, w / 2.0, h / 2.0)
    cr.new_path()
    cr.move_to(x + r, y)
    cr.line_to(x + w - r, y)
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.line_to(x + w, y + h - r)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.line_to(x + r, y + h)
    cr.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    cr.line_to(x, y + r)
    cr.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    cr.close_path()


def _tab_path(cr, x: float, y: float, w: float, h: float, r: float) -> None:
    """Index-tab ear: square on the bound edge, rounded on the page side."""
    r = min(r, w / 2.0, h / 2.0)
    cr.new_path()
    cr.move_to(x, y)
    cr.line_to(x + w - r, y)
    cr.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    cr.line_to(x + w, y + h - r)
    cr.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    cr.line_to(x, y + h)
    cr.close_path()

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, VOID, SURFACE, ELEVATED,
        GREEN_OK, rgba_str, assert_no_forbidden, install_hud_css,
        app_accent, accent_depth, GOLD_IDENT,
    )
except Exception:                                     # pragma: no cover
    # Pin ice, not leftover plum / orchid / gold / cyan.
    WHITE_OFF = ICE_PEAK
    GREY_LIGHT = ICE_HOVER
    GREY_TERTIARY = "#a8aecc"
    VOID = "#020506"
    # RULE 1 — three grounds. The window is void, the notebook side and the
    # desk chrome are surface, a note row is elevated. Never two the same.
    SURFACE = "#040b0e"
    ELEVATED = "#071318"
    GREEN_OK = "#2cf597"
    def app_accent(app_id: str) -> dict:
        return {"family": "gold", "deep": "#50310b", "base": "#9b621b",
                "glow": "#d8a464",
                "floor": "rgba(80, 49, 11, 0.18)",
                "wash": "rgba(155, 98, 27, 0.1)",
                "edge": "rgba(216, 164, 100, 0.55)"}

    def accent_depth(app_id: str) -> dict:
        # ⚠ THE FALLBACK DEGRADES TO THE FAMILY'S THREE STOPS, and does not
        # restate the derived rungs as literals. A derived rung is COMPUTED
        # (nyxus_palette.derive, hue held); a hex copy of its output here
        # would be a second source of truth for it AND a colour
        # theme/accent.json does not name, which is gate 13q11's subject.
        # This branch runs only if nyxus_palette cannot be imported at all.
        return {"family": "gold", "ground": "#50310b", "panel": "#50310b",
                "card": "#50310b", "chosen": "#9b621b", "lit": "#d8a464",
                "floor": "rgba(80, 49, 11, 0.18)",
                "wash": "rgba(155, 98, 27, 0.1)",
                "edge": "rgba(216, 164, 100, 0.55)"}

    # The state rung; the derived identity rung is computed.
    GOLD_IDENT = "#50310b"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return (f"rgba({int(h[0:2], 16)}, "
                f"{int(h[2:4], 16)}, "
                f"{int(h[4:6], 16)}, {a})")

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

# ⚠ NO DRAWN GROUND HERE, AND NOT BY OVERSIGHT.
# The appkit field painter used to lay a Cairo "paper" field UNDER this
# window's content. Removed 2026-09-07 per
# docs/BRIEF_MATERIAL_AND_DETAIL_2026-09-07.md §3 / §7.1: `glass_stack()`
# already reproduces the desktop-widget ground exactly — same layers, same
# alphas, same hexes — so a painted field was a SECOND material over the
# shared one, which is the defect the owner named ("change the matrial back
# to the same as widgets"). The colour comes from the small controls
# sitting ON the material, never from the material.


def face(radius="12px", padding="11px 13px", seam=None, over=(),
         shadow=None) -> str:
    """`widget_face()` with the `over` parameter it does not expose.

    ⚠ THIS IS NOT A SECOND MATERIAL, and the distinction is the one
    TRK-3275 was opened over. Every layer here comes from
    `nyxus_glass.glass_stack()` — the single definition Store, Media,
    Files, Clock, Launcher and Monitor all wear. All this adds is the
    `over` tint that `glass_stack` was GIVEN for exactly this purpose:
    *"state LAYERS ON the material, it never replaces it"*.

    ⚠ Why it is needed. `widget_face()` closes over `over=()`, so every
    surface that calls it lands on the material's own value and nothing
    else. A note row and the panel under it therefore differed by the
    material's constant 9 points of RGB no matter how it was called — which
    is precisely the defect the owner is still looking at: *"i didnt see a
    good or big change"*. The tint is what buys a step you can SEE, and it
    is a glacier rung at alpha, so the palette gains nothing.
    """
    edge = seam or ICE_SEAM
    sh = shadow if shadow is not None else (
        "box-shadow: "
        "inset 0 1px 0 %s;" % rgba_str(ICE_HOVER, 0.16))
    return f"""{glass_stack(over=over)}
    border: 1px solid {edge};
    border-radius: {radius};
    padding: {padding};
    {sh}"""


def tint(hexv: str, top: float, foot: float) -> str:
    """One `over` layer: a rung of the ladder, lit at the head, fading to
    its foot — the ramp rule 1 asks for, never a flat wash."""
    return (f"linear-gradient(to bottom, {rgba_str(hexv, top)} 0%, "
            f"{rgba_str(hexv, foot)} 100%)")


# RULE 2 — one pixel of light along the TOP inner edge, and nowhere else.
# Glacier[5] at 0.12, inside the doc's 0.10–0.16 window; a box outlined
# evenly on four sides reads as a table cell, because light comes from above.
LIT_TOP = "rgba(237, 241, 255, 0.055)"  # widget sheen (audit 2026-09-08)

GLib.set_application_name("Nyxus Notes")
GLib.set_prgname("nyxus-notes")

NOTES_DIR = Path(os.path.expanduser("~/.config/nyxus/notes"))
SETTINGS = Path(os.path.expanduser("~/.config/nyxus/notes.json"))
DEFAULT_BOOK = "Notes"

DEFAULTS = {
    "font_size": 14,
    "tab_width": 4,
    "insert_spaces": True,
    "wrap": True,
    "line_numbers": False,
    "highlight_line": True,
    "auto_indent": True,
    "scheme": "Adwaita-dark",
    "autosave_ms": 800,
    "show_preview": False,
    "pinned": [],
    "session_lock": None,
}

LOCK_MARK = "NYXUS-NOTE-LOCK-v1\n"
MEDIA_BOOK = "_media"
TRASH_FILES = Path.home() / ".local/share/Trash/files"
TRASH_INFO = Path.home() / ".local/share/Trash/info"
KDF_ROUNDS = 480_000

#: Extension -> GtkSourceView language id. Anything not here falls back to
#: the language manager guessing from the filename, then to plain text.
EXT_LANG = {
    # ".py" -> "python3", NOT "python". In gtksourceview5 the language whose
    # id is "python" is literally named "Python 2" and highlights the Python 2
    # grammar; "python3" is the current one. Opening a .py showed "Python 2" in
    # the status bar (seen on screen 2026-08-12, WIP-450) -- wrong for every
    # file this build will ever open, since the ISO ships no python2 at all.
    ".md": "markdown", ".markdown": "markdown", ".py": "python3",
    ".sh": "sh", ".bash": "sh", ".json": "json", ".yaml": "yaml",
    ".yml": "yaml", ".toml": "toml", ".c": "c", ".h": "c", ".cpp": "cpp",
    ".rs": "rust", ".go": "go", ".js": "js", ".ts": "js", ".html": "html",
    ".css": "css", ".xml": "xml", ".sql": "sql", ".conf": "ini",
    ".ini": "ini", ".txt": None,
}


def load_settings() -> dict:
    cfg = dict(DEFAULTS)
    try:
        raw = json.loads(SETTINGS.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            for k in DEFAULTS:
                if k in raw:
                    cfg[k] = raw[k]
            if not isinstance(cfg.get("pinned"), list):
                cfg["pinned"] = []
    except (FileNotFoundError, json.JSONDecodeError, OSError):
        pass
    return cfg


def save_settings(cfg: dict) -> None:
    try:
        SETTINGS.parent.mkdir(parents=True, exist_ok=True)
        tmp = SETTINGS.with_suffix(".json.tmp")
        tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
        os.replace(tmp, SETTINGS)
    except OSError as e:
        print(f"nyxus-notes: could not save settings: {e}", file=sys.stderr)


def note_title(path: Path) -> str:
    """The first non-empty line, which is what the user typed as a title."""
    try:
        with path.open(encoding="utf-8", errors="replace") as fh:
            for _ in range(40):
                line = fh.readline()
                if not line:
                    break
                s = line.strip().lstrip("#").strip()
                if s:
                    return s[:70]
    except OSError:
        pass
    return path.stem


def note_digest(path: Path) -> tuple[str, str, int, bool]:
    """(title, body snippet, word count, locked) for one note, read once.

    ⚠ THE UPGRADE, and it is why the previous depth pass was invisible: the
    rows were already correctly LAYERED and still identical, because every
    one of them said the same three things — a title, a byte count and a
    filename. A row that carries no content is a bullet, not an object. The
    snippet is the note's own second paragraph, so no two rows read alike.
    One stat() and one read per row, capped at 4 KB; the list is the only
    caller and it is already doing a stat() per row for the sort."""
    title, snippet, words, locked = path.stem, "", 0, False
    try:
        with path.open(encoding="utf-8", errors="replace") as fh:
            head = fh.read(4096)
    except OSError:
        return title, snippet, words, locked
    if head.startswith(LOCK_MARK):
        # ⚠ NOT note_title(): the first line of a locked note is the literal
        # `NYXUS-NOTE-LOCK-v1` marker, which is how the seeded capture came
        # out reading "NYXUS-N...". The filename is the only title a locked
        # note has, and revealing more would defeat the lock.
        return path.stem, "", 0, True
    lines = [ln.strip() for ln in head.split("\n")]
    body: list[str] = []
    got_title = False
    for ln in lines:
        s = ln.lstrip("#").strip()
        if not s:
            continue
        if not got_title:
            title, got_title = s[:70], True
            continue
        if s.startswith("```") or set(s) <= set("-*_= "):
            continue
        body.append(s.lstrip(">-*+ ").strip())
        if len(" ".join(body)) > 120:
            break
    snippet = " ".join(body)[:120]
    words = len(head.split())
    return title, snippet, words, locked


def note_age(mtime: float) -> tuple[str, str]:
    """(short age, band). RULE 4 — colour carries the fact.

    An age column where every entry is the same colour is a date printed
    twice. `fresh` is today, `week` is the last seven days, `cold` is older,
    and the row's stamp takes the band's rung so the list sorts itself
    visually before it is read."""
    import datetime as _dt
    now = _dt.datetime.now()
    then = _dt.datetime.fromtimestamp(mtime)
    secs = max(0.0, (now - then).total_seconds())
    if secs < 60:
        return "now", "fresh"
    if secs < 3600:
        return f"{int(secs // 60)}m", "fresh"
    if secs < 86400:
        return f"{int(secs // 3600)}h", "fresh"
    days = int(secs // 86400)
    if days < 7:
        return f"{days}d", "week"
    if then.year == now.year:
        return then.strftime("%d %b"), "cold"
    return then.strftime("%b %Y"), "cold"


def notebooks() -> list[str]:
    """DEFAULT_BOOK first (the flat files), then real subdirectories."""
    NOTES_DIR.mkdir(parents=True, exist_ok=True)
    subs = sorted(p.name for p in NOTES_DIR.iterdir()
                  if p.is_dir() and not p.name.startswith(".")
                  and p.name != MEDIA_BOOK)
    return [DEFAULT_BOOK] + subs


def book_dir(book: str) -> Path:
    return NOTES_DIR if book == DEFAULT_BOOK else NOTES_DIR / book


def notes_in(book: str) -> list[Path]:
    d = book_dir(book)
    if not d.is_dir():
        return []
    out = [p for p in d.iterdir()
           if p.is_file() and not p.name.startswith(".")
           and p.suffix != ".tmp" and not p.name.endswith(".migrated")]
    return sorted(out, key=lambda p: p.stat().st_mtime, reverse=True)


def _rel_note(path: Path) -> str:
    try:
        return str(path.resolve().relative_to(NOTES_DIR.resolve()))
    except ValueError:
        return path.name


def _fernet_key(password: str, salt: bytes):
    kdf = PBKDF2HMAC(algorithm=hashes.SHA256(), length=32,
                     salt=salt, iterations=KDF_ROUNDS)
    return base64.urlsafe_b64encode(kdf.derive(password.encode("utf-8")))


def is_locked_text(text: str) -> bool:
    return text.startswith(LOCK_MARK)


def lock_text(plain: str, password: str) -> str:
    salt = os.urandom(16)
    token = Fernet(_fernet_key(password, salt)).encrypt(plain.encode("utf-8"))
    body = json.dumps({
        "salt": base64.b64encode(salt).decode("ascii"),
        "ct": token.decode("ascii"),
    })
    return LOCK_MARK + body + "\n"


def unlock_text(blob: str, password: str) -> str:
    raw = json.loads(blob[len(LOCK_MARK):])
    salt = base64.b64decode(raw["salt"])
    return Fernet(_fernet_key(password, salt)).decrypt(
        raw["ct"].encode("ascii")).decode("utf-8")


def list_trashed_notes() -> list[tuple[Path, Path, Path]]:
    """XDG trash items whose original path lived under NOTES_DIR."""
    out: list[tuple[Path, Path, Path]] = []
    if not TRASH_INFO.is_dir():
        return out
    root = str(NOTES_DIR.resolve())
    for info in TRASH_INFO.glob("*.trashinfo"):
        try:
            text = info.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        orig = ""
        for line in text.splitlines():
            if line.startswith("Path="):
                orig = unquote(line[5:].strip())
                break
        if not orig:
            continue
        try:
            op = Path(orig).resolve()
        except OSError:
            continue
        if not str(op).startswith(root + os.sep) and op != NOTES_DIR.resolve():
            continue
        body = TRASH_FILES / info.stem
        if body.is_file():
            out.append((body, op, info))
    return sorted(out, key=lambda t: t[2].stat().st_mtime, reverse=True)



# ══ THIS APP'S IDENTITY, AND THE GOLD-ON-GOLD RULING ══════════════════
# Notes' assigned accent family is GOLD — Terminal's family, "text you made,
# on a page". So is Notepad's, Stickies' and Calculator's: a keypad and three
# writing tools are one shelf.
#
# ⚠ AND IN THIS FILE GOLD WAS ALREADY TAKEN. Rule 4 above spends the warm
# rungs on the two facts that change what the app will DO:
#       PINNED  -> a solid GOLD_DEEP plate, GOLD_LIT border and type
#       LOCKED  -> solid magma
#       `.dirty` (unsaved work) -> GOLD_LIT type
# and the comment on `.statepill` says why it reads at all: "Nothing else in
# this app is allowed to be warm." Handing the app a gold IDENTITY on top of
# that is the collision, and it is a real one — GOLD_LIT and the gold
# family's `glow` stop are the same hex, #d8a464.
#
# ⚠ THE RULING, IN THREE PARTS. MEANING WINS; IDENTITY MOVES.
#
#   1. THEY DIFFER IN KIND, NOT MERELY IN RUNG. The identity gold is worn
#      ONLY as a GROUND AT ALPHA. It is never type and never a solid fill.
#      The states keep the solid plate and the lit type they already had.
#      This is the build's own discriminator — audit item 23's "alpha means
#      seam, solid means state" — applied to a hue instead of to an edge,
#      and it is what makes the two golds impossible to confuse in a
#      capture: one is a thing you can point at, the other is the colour of
#      the room it is in.
#
#   2. THEY DIFFER IN RUNG AS WELL, AND THE RUNG IS A NAMED DERIVED COLOUR.
#      `GOLD_IDENT` (nyxus_palette) is derived from RAMP_GOLD[0] with the
#      HUE HELD FIXED and a third of the saturation removed: same family,
#      demonstrably (0.25 deg apart, computed by
#      `assert_derived_hue_locked`), but well below every rung PINNED uses.
#      A second HUE for Notes was the obvious alternative and is exactly
#      what rule 8 and TRK-3271 exist to prevent.
#
#   3. THEY DIFFER IN PLACE. The identity lives on the DESK CHROME — the
#      tool band and the notebook spine's head. The states live in the note
#      LIST and the status strip. They are never adjacent, so even at a
#      glance there is no band where both appear.
#
# ⚠ AND THE CONSEQUENCE, STATED PLAINLY BECAUSE IT IS A DEVIATION FROM THE
# PATTERN nyxus_sysmon_gtk.py AND nyxus_store.py SET: `.notes-wordmark`
# STAYS WHITE_OFF. Monitor and Store both put their accent on the wordmark,
# and this file does not, because in neither of those apps does any STATE
# wear the accent hue. Here one does. Meaning wins.
#
# ⚠ `.noterow.current` ALSO STAYS ICE. The selected row sits in the same
# 20 px band as the PINNED and LOCKED pills; a gold selection there would
# put identity, state and selection in one hue inside one row.
ACCENT = app_accent("notes")
DEPTH = accent_depth("notes")
A_GROUND, A_PANEL, A_LIT = DEPTH["ground"], DEPTH["panel"], DEPTH["lit"]

# Class-only selectors (and descendant selectors with a space) on purpose.
# Item 22 ratchets NEW `button.*` / `window` / `headerbar` APPLICATION
# rules against gtk.css — Media learned this on TRK-937.
EXTRA_CSS = f"""
.notes-kicker {{
    font-size: 10px; font-weight: 700;
    letter-spacing: 0.22em; color: {ICE_HOVER};
}}
.notes-wordmark {{
    font-size: 18px; font-weight: 800;
    letter-spacing: 0.04em; color: {WHITE_OFF};
}}
/* "The chrome around it should recede so the writing is the bright thing."
 * The band is glazed like the panel and its labels are moved DOWN the
 * ladder in `.notes-tool`; the brightest thing on the desk is now the
 * document title, not seven controls. */
.notes-tools {{
    background: transparent;
    background-image: none;
    border: none;
    border-bottom: 1px solid rgba(255, 255, 255, 0.07);
    padding: 8px 16px;
}}
.notes-lockcover {{
    background-color: {rgba_str(VOID, 0.92)};
}}
/* ⚠ RULE 1, THE MEASURED DEFECT. This was `rgba(2, 5, 6, 0.48)` — VOID at
 * half strength, over a window whose own ground is VOID. Compositing void
 * onto void returns void, so the notebook side measured EXACTLY the value
 * of the window behind it: a panel and its ground differing by ΔRGB
 * (0,0,0), the same arithmetic that made all 38 Settings pages read as one
 * sheet. Surface is the rung between void and elevated and it is already
 * shipped; nothing here is a new colour. */
/* A 760px panel painted one flat `SURFACE` value is the "one solid colour"
 * the depth doc opens with. Glazed toward VOID so it has a lit head and a
 * seated foot, which is also what makes the cards above it read as lifted
 * rather than merely lighter. */
/* ⚠ ROUND THREE, AND THE MEASUREMENT THAT FORCED IT: the glaze's own FOOT
 * was putting the bottom of this panel back into the void it was supposed
 * to have climbed out of. `VOID at 0.55` over `SURFACE` composites to
 * roughly (3,7,9) — 4 from VOID by the near-void ruler — so the band below
 * the last card measured 55-57% near-void even after the panel was glazed.
 * A ramp whose dark end lands on the thing you were escaping has spent its
 * contrast going nowhere.
 *
 * Two changes, and neither is a brighter flat fill:
 *   · the panel is TRANSLUCENT now, so THE WINDOW'S OWN MATERIAL reads
 *     THROUGH it. The panel is still the SURFACE rung — it is the same
 *     colour — but it is a layer on the ground instead of a plate over
 *     it. (This used to say "the paper field reads through it"; there was
 *     a drawn Cairo field behind the window then, removed 2026-09-07.
 *     What shows through now is `glass_stack()` — the same two-layer
 *     ground the desktop widgets are made of, which is the point.)
 *   · the foot stops at 0.30 rather than 0.55, which is still a seated
 *     foot and no longer a return to void. */
.sidebar {{
    background-color: #020506;
    background-image: none;
    border-top: none;
    border-right: 1px solid rgba(255, 255, 255, 0.07);
}}
/* ⚠ THE FAR-LEFT RAIL MEASURED (6,12,14) ON HIS SCREEN — a strip of void
 * with dots on it. It was `background: transparent` twice over, so it had
 * no ground at all and read as whatever happened to be behind. It is
 * CHROME and it should read as chrome: the panel rung, glazed down, lit on
 * the top edge and seamed on the edge it presents to the notebook. Not a
 * card — a rail is a fixed edge of the window, so it takes the recess
 * vocabulary (quiet seam, shade at the lip) and never a crown on four
 * sides. */
.spine-rail {{
    background-color: #020506;
    background-image: none;
    border-right: 1px solid {rgba_str(ICE_SEAM, 0.34)};
    box-shadow: inset 0 1px 0 rgba(237, 241, 255, 0.050);
    min-width: 22px;
}}
.spine-tabs {{
    background: transparent;
    background-color: transparent;
}}
.spine-tab {{
    background: transparent;
    background-color: transparent;
    border: none;
    box-shadow: none;
    padding: 0;
    min-height: 0;
    min-width: 0;
    color: {ICE_HOVER};
}}
.spine-tab:hover {{
    background: transparent;
    background-color: transparent;
    border: none;
    color: {ICE_HOVER};
}}
.spine-tab:focus, .spine-tab:focus-visible {{
    box-shadow: none;
    outline: none;
    border: none;
}}
.spine-tab.current {{
    color: {ICE_PEAK};
}}
/* ⚠ RULE 0 + RULE 1 — THE NOTE ROW IS THE APP, and at rest it had no
 * ground at all: no `background` in this rule, so a row painted at exactly
 * the sidebar's value and the list read as text on a sheet rather than as a
 * column of objects. It is a card, so it takes the shared material — the
 * same `widget_face()` Store, Media, Files, Clock, Launcher and Monitor
 * wear — varied ONLY by its parameters: a tighter radius because it is a
 * row, the padding it already had, and `glow=False` because it sits inside
 * a panel the compositor is not shadowing (two shadows on one object is
 * what made these apps look like stickers). The margin is what lets the
 * surface ground read BETWEEN the rows; without it a column of cards is a
 * single slab again. */
/* ⚠ ROUND TWO, AND THE OWNER'S VERDICT ON ROUND ONE IS THE SPEC:
 * *"i didnt see a good or big change in notes"*, *"all apps need to be
 * pushed way harder different layers colors on key places"*.
 *
 * Round one called `widget_face()` and got what every caller of it gets:
 * `ELEVATED #071318` on a `SURFACE #040b0e` panel — a card separated from
 * its ground by NINE POINTS OF RGB. That is a correct application of rule
 * 1 and it is invisible across a room, which is the whole complaint. The
 * material was never the problem; the AMOUNT was.
 *
 * So the tint layer does the work `glass_stack(over=...)` exists to do:
 * glacier[1] at 0.62 over the material's floor composites to about
 * (14, 43, 68) at the head — a step of ~(10, 32, 54) off the panel instead
 * of (3, 8, 10). Same material, same palette, no new colour, a card you
 * can see from the doorway.
 *
 * The margin is doubled with it: a column of cards with 3px of air is a
 * slab with lines in it. */
.noterow {{
    background: transparent;
    background-image: none;
    border: none;
    border-radius: 10px;
    padding: 10px 12px;
    margin: 2px 6px;
    box-shadow: none;
}}
/* RULE 4, ON THE ELEMENT THE OWNER READS FIRST. The left spine is the
 * row's recency, as a VALUE LADDER inside one hue — glacier[0] for a note
 * touched today, glacier[4] this week, glacier[3] beyond. A list sorted by
 * mtime therefore shows its own gradient down the left edge before a word
 * of it is read, which is Monitor's trick applied to the fact a notes app
 * actually has. Gold and magma are deliberately NOT spent here: they are
 * reserved below for the two states that change what the app will DO. */
.noterow.age-fresh {{ border-left-color: #b7e6f2; }}
.noterow.age-week {{ border-left-color: rgba(79, 127, 166, 0.70); }}
.noterow.age-cold {{ border-left-color: rgba(79, 127, 166, 0.45); }}
/* State moves the SEAM up the glacier ladder and layers ON the material.
 * It never redeclares `background-image` alone, which is how
 * `.card.selected` used to delete four of its own layers by forgetting to
 * restate them — every state below restates the WHOLE stack through
 * `face()`, so no layer can be dropped by omission. */
.noterow:hover {{
    background-color: rgba(183, 230, 242, 0.06);
    border: none;
}}
/* ⚠ "THE SELECTED NOTE MUST BE UNMISTAKABLE ACROSS THE ROOM." It was a
 * border-colour swap on an identical fill — one rung of edge and zero
 * rungs of ground. It now takes glacier[1] at full strength, a 5px
 * glacier[0] spine, a peak crown and an outward glacier bloom: three
 * independent cues, so it survives being looked at from an angle, at a
 * glance, or by someone who is not looking for it. */
.noterow.current {{
    background-color: rgba(183, 230, 242, 0.10);
    background-image: none;
    border: none;
    box-shadow: inset 3px 0 0 #b7e6f2;
    border-radius: 10px;
    padding: 10px 12px;
    margin: 2px 6px;
}}
/* ⚠ THE EMPTINESS UNDER THE CARDS, WHICH IS MOST OF THIS COLUMN MOST OF
 * THE TIME. He has ONE note. So the region this app actually shows him is
 * not the list, it is the 600px of nothing below it — measured (4,10,13)
 * on his own screen, i.e. the panel value with no cards on it, which is
 * indistinguishable from the window.
 *
 * The fix is not a brighter panel: it is that the cards must sit ON
 * something, so the container gets its own ground and the ground is a
 * WELL, not a shelf. `nyxus_sysmon_gtk.py` is the ratified surface and it
 * answers this the same way — cards standing on the window with RECESSES
 * cut into them, never shelves stacked under them — and `_DEPTH_CSS`'s
 * `.nyx-panel-ground` in nyxus_appkit is the same object in the same
 * vocabulary. A card raised onto a lit shelf can never out-lighten it,
 * because the widget material composites near the void by design; a card
 * standing in a well can, and does.
 *
 * So: shade along the top lip instead of a crown, a quiet seam on all four
 * sides (four even sides is what a recess is allowed to have and a card is
 * not), and the rows keep their 6px margin so the well reads BETWEEN
 * them. */
.noteswell {{
    background: transparent;
    background-color: transparent;
    border: none;
    box-shadow: none;
    margin: 0 4px 6px 4px;
}}
.noteswell > viewport,
.noteswell list {{
    background: transparent;
    background-color: transparent;
}}
/* And what belongs IN the emptiness. A well with nothing in it is still a
 * well and still better than void, but it should say what would go there.
 * Quiet on purpose — this is a hint, not a headline, and rule 3 says one
 * bright thing per region. */
.notes-wellhint {{
    font-size: 11px;
    letter-spacing: 0.16em;
    color: {rgba_str(GREY_TERTIARY, 0.42)};
    padding: 22px 14px;
}}
/* The list box's own row node would otherwise paint ELEVATED on hover
 * (nyxus_glass GLASS_CSS `row:hover`) in the gaps BETWEEN these cards,
 * filling in the very ground the margin exists to show. */
.notebook-side row,
.notebook-side row:hover,
.notebook-side row:selected {{
    background: transparent;
    background-color: transparent;
}}
/* RULE 3 — the ladder, and it was already right, so it is not touched:
 * title bright ({WHITE_OFF}), meta dim ({GREY_TERTIARY}), one bright thing
 * per card. `.hit` KEEPS the accent on purpose and that is rule 4 rather
 * than a breach of rule 3: the snippet is the only element in the row whose
 * presence depends on the query, so its colour is carrying information —
 * "this is why this row matched" — exactly as Monitor's load bands do. */
.notemeta {{ font-size: 9px; letter-spacing: 0.04em; color: {ICE_DEEP}; }}
.hit {{ font-size: 10px; color: {ICE_HOVER}; }}
/* ── THE UPGRADE ─────────────────────────────────────────────────────
 * The depth pass before this one was correct and INVISIBLE, and the
 * capture says why: every row said "title / N B / filename", every tool
 * was the same outlined box, and the desk carried no statement of what
 * you had open. Depth without difference still reads as one sheet. What
 * follows adds the DIFFERENCE — content in the row, a ladder across the
 * row, state as an object, and one bright thing per band.
 *
 * RULE 3 — the ladder INSIDE the row. Title bright, snippet quieter,
 * stamp dimmest. It was title-bright / meta-dim with nothing in between,
 * which is a two-rung ladder and reads as a caption under a heading. */
/* One bright thing per card, and it has to be BRIGHT against surroundings
 * that are genuinely QUIET — round one had the title at 13px/600 and the
 * snippet at 11px, which is not a hierarchy, it is two similar labels. */
.notetitle {{
    font-size: 14px; font-weight: 800; letter-spacing: 0.01em;
    color: {WHITE_OFF};
}}
.noterow.current .notetitle {{ color: {ICE_PEAK}; }}
.notesnip {{
    font-size: 11px; color: {GREY_LIGHT};
    /* GREY_LIGHT, not GREY_TERTIARY: the snippet is the rung BETWEEN the
     * title and the stamp, and collapsing it onto the stamp's rung is
     * how a three-rung ladder becomes the two-rung one this replaces. */
}}
.noteempty {{ font-size: 11px; font-style: italic; color: {GREY_TERTIARY}; }}
/* RULE 7 — the stamp is an OBJECT: its own ground one step off the row,
 * its own lit top edge, and RULE 4 colour that moves with the fact it
 * carries. A date in the same dim grey as the filename beside it is a
 * string; a date whose rung says "today" is information. */
/* RULE 7 — the stamp is an OBJECT: a recess milled into the card, so its
 * ground goes DOWN to void while the card's went up, its catch-shadow sits
 * under its own lip, and rule 4's band drives its type. Round one made it
 * a pill and left it dim; the fresh rung is now the brightest small thing
 * in the row after the title. */
.agepill {{
    font-size: 9px; font-weight: 700; letter-spacing: 0.08em;
    padding: 2px 8px; border-radius: 999px;
    background-color: rgba(2, 5, 6, 0.50);
    border: 1px solid rgba(183, 230, 242, 0.45);
    box-shadow: none;
    color: #c9d0e8;
}}
.agepill.fresh {{
    color: #020506; font-weight: 800;
    background-color: #b7e6f2;
    border-color: #b7e6f2;
    box-shadow: none;
}}
.agepill.week {{
    color: #020506;
    background-color: rgba(183, 230, 242, 0.72);
    border-color: #b7e6f2;
}}
.agepill.cold {{ color: {GREY_TERTIARY}; }}
/* State pills. Magma is the build's "this matters" and a locked note is
 * the only state in this list that changes what the app will DO, so it is
 * the only thing here allowed to be warm. Pinned stays in the family. */
/* RULE 4, SPENT ON THE TWO FACTS THAT CHANGE WHAT THE APP WILL DO.
 * Recency is a glacier ladder because it is only ever "how old"; these two
 * are different in kind, so they get the warm rungs the build reserves:
 *   PINNED — gold, "worth a glance", you put it there on purpose
 *   LOCKED — magma, "this matters", the app will refuse to open it
 * Nothing else in this app is allowed to be warm, which is the only reason
 * either of them reads at all. */
.statepill {{
    font-size: 9px; font-weight: 800; letter-spacing: 0.12em;
    padding: 2px 8px; border-radius: 999px;
    background-color: {GOLD_DEEP};
    border: 1px solid {rgba_str(GOLD_LIT, 0.65)};
    box-shadow: inset 0 1px 0 {rgba_str(GOLD_LIT, 0.30)};
    color: {GOLD_LIT};
}}
.statepill.locked {{
    background-color: {MAGMA_DEEP};
    border-color: {rgba_str(MAGMA_HOT, 0.70)};
    box-shadow: inset 0 1px 0 {rgba_str(MAGMA_HOT, 0.30)},
                0 0 12px {rgba_str(MAGMA_HOT, 0.22)};
    color: {MAGMA_HOT};
}}
/* RULE 1 + "the selected note unmistakable". The old selected state was a
 * border-colour swap on an identical ground — one rung of edge, zero rungs
 * of ground, which is why the current row was findable only by looking for
 * it. It now takes a ground of its own ABOVE elevated plus the bar. */
.noterow.current .notetitle {{ color: #edf1ff; }}
/* The list gets a header band so the column starts somewhere, and the
 * count is a pill rather than a parenthesis. */
.listhead {{
    font-size: 9px; font-weight: 700; letter-spacing: 0.20em;
    color: {GREY_TERTIARY};
}}
.countpill {{
    font-size: 9px; font-weight: 700;
    padding: 1px 8px; border-radius: 999px;
    background-color: #b7e6f2;
    border: 1px solid #b7e6f2;
    color: #020506;
}}
.notemeter trough {{
    min-height: 8px;
    border-radius: 999px;
    background-color: rgba(3, 8, 10, 0.34);
    border: none;
}}
.notemeter block.filled {{
    border-radius: 999px;
    background-color: #b7e6f2;
    background-image: linear-gradient(to bottom,
        rgba(238, 252, 255, 0.90) 0px, rgba(238, 252, 255, 0) 4px);
    border: none;
}}
/* RULE 2 + the "wireframe of identical outlines" defect, which the capture
 * shows at its worst in this band: SEVEN equally-weighted outlined boxes
 * across the top, so nothing is primary and the eye reads a table header.
 * A tool at rest has NO box — it is a label on the band; the box appears
 * on hover, where it means "this one". */
.notes-tool {{
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    border-radius: 8px; padding: 6px 12px;
    font-size: 12px; color: #c9d0e8;
    box-shadow: none;
    transition: color 120ms ease, background-color 120ms ease,
                border-color 120ms ease;
}}
.notes-tool:hover {{
    background-color: rgba(183, 230, 242, 0.08);
    border: 1px solid transparent;
    color: #edf1ff;
}}
.notes-tool:active {{ background-color: rgba(3, 7, 9, 0.34); color: {ICE_PEAK}; }}
.notes-tool.warm:hover {{
    border-color: {rgba_str(MAGMA_HOT, 0.55)};
    color: {MAGMA_HOT};
}}
/* ⚠ THE TWO STATES THIS BAND DID NOT HAVE, AND BOTH WERE NAMED IN THE
 * BRIEF (sec.4, "the control states that are missing everywhere").
 *
 * 1 · LATCHED. `Pin` toggles a real property of the open note, and the
 *     band said nothing about it — the only way to find out whether the
 *     note you are looking at is pinned was to look at the OTHER column
 *     for its position. A toggle whose state is invisible is a button
 *     that lies. This is the shared vocabulary's selected state, in this
 *     app's family: a fill of the app's identity rung with dark type on
 *     it, so it reads at a glance from across the band.
 *     ⚠ GOLD, NOT GLACIER, AND THAT IS RULE 4. Everywhere else in this
 *     build a selected control is glacier — but in THIS file gold already
 *     MEANS something (`PINNED`, `.dirty`), and this control is literally
 *     the pin. Meaning outranks consistency; the state and its colour
 *     agree instead of competing.
 * 2 · KEYBOARD. A tool at rest has no box on purpose (rule 2), which
 *     means a keyboard user had NOTHING — no ground, no seam, no ring.
 *     Two-pixel peak ring, the same one the shared sheet uses. */
.notes-tool.on {{
    background-color: rgba(183, 230, 242, 0.12);
    background-image: none;
    border: 1px solid transparent;
    color: #edf1ff;
    font-weight: 700;
}}
.notes-tool.on label {{ color: #edf1ff; }}
/* Hover on a latched tool is MORE LIGHT, never another colour (sec.8.1). */
.notes-tool.on:hover {{ filter: brightness(1.06); }}
.notes-tool:focus-visible {{
    outline: 2px solid {ICE_PEAK};
    outline-offset: 2px;
}}
/* THE GLYPH IS NOT THE LABEL. Both wore `.docsub` — one weight, one
 * colour, so the band read as eight identical grey words with a mark in
 * front of each. sec.7.3's ladder is that a label is UI type at the mid
 * rung and the thing that identifies a row sits at the glacier rung. */
.toolglyph {{
    font-size: 12px;
    color: {rgba_str(ICE_HOVER, 0.72)};
}}
.notes-tool:hover .toolglyph {{ color: {ICE_PEAK}; }}
.notes-tool.on .toolglyph {{ color: {ICE_HOVER}; }}
/* ⚠ THE WARM TOOL IS NOT MAGMA AT REST, AND I PUT IT THERE AND TOOK IT
 * BACK OUT THE SAME HOUR — recorded because the mistake is the tempting
 * one. Magma is destroy-and-record, in every app, whatever its accent
 * (nyxus_palette's standing ruling). This control OPENS THE TRASH so you
 * can RESTORE something; it destroys nothing. Resting magma on it spends
 * the build's one danger colour on a control that does not mean it, which
 * is the `#891955` shape: a legal palette member in a role its own token
 * forbids. It stays hover-only, where it reads as "the trash lives here"
 * rather than as a warning. Photographed at 15:19 with the resting tint
 * on and it is exactly as loud as the real `Move to trash` button. */
.notes-tool.warm:hover .toolglyph {{ color: {MAGMA_HOT}; }}
.toolsep {{
    background-color: {rgba_str(ICE_SEAM, 0.28)};
    min-width: 1px; margin: 6px 6px;
}}
/* The desk had no statement of WHAT IS OPEN — the filename lived only in
 * the 11px status strip at the very bottom of a 760px window. One bright
 * thing per band, on the ladder. */
/* RULE 1 — the band is `surface`, between the void window and the
 * `elevated` page below it, with the lit top edge that says it is raised
 * off the tab strip. */
.dochead {{
    padding: 9px 26px 8px 26px;
    background: transparent;
    background-image: none;
    /* The SECOND and LAST identity site, and it is on the DESK side of the
     * window on purpose. The note list opposite is where PINNED and LOCKED
     * live; keeping the warm ground out of that column is the third part of
     * this file's gold-on-gold ruling ("they differ in PLACE"). Still
     * one rung lighter than the tool band above it, so the two bands are a
     * ladder rather than one warm slab.
     *
     * ⚠ 0.30, DOWN FROM 0.46 — 2026-09-07, and it moved because the TOOL
     * BAND moved. That band came down 0.72 -> 0.26 to stop being a brown
     * plate; leaving this one at 0.46 would have inverted the ladder and
     * made the SECOND identity site the loudest warm thing in the window.
     * Photographed on the owner's machine at 15:37 with his real widgets
     * in frame: this band was visibly browner than the band above it.
     * The two are 0.26 / 0.30 now — the ladder is intact, in the direction
     * the file always intended, at the material's own lightness. */
    border-top: none;
    border-bottom: 1px solid rgba(255, 255, 255, 0.07);
}}
.doctitle {{
    font-size: 16px; font-weight: 700; letter-spacing: 0.01em;
    color: {WHITE_OFF};
}}
.docsub {{
    font-size: 10px; letter-spacing: 0.06em; color: {GREY_TERTIARY};
}}
/* ⚠ THE BAND, NOT THE TABS. Two tabs occupy 190px of a 930px-wide band
 * and the other 740px was one flat `SURFACE` value — the same "chrome that
 * is only a colour change at a seam" the toolbar had before it was glazed.
 * A band with a head and a seated foot reads as a rail the tabs are
 * standing in; a flat one reads as nothing at all. Same three lines as
 * `.notes-tools` and `.sidebar`, one rung quieter, because this band sits
 * BETWEEN two that are already glazed and must not compete with either. */
.tabbar {{
    background: transparent;
    background-image: none;
    border: none;
    border-bottom: 1px solid rgba(255, 255, 255, 0.07);
    padding: 2px 8px;
}}
.notetab {{
    border-radius: 9px 9px 0 0; padding: 4px 10px;
    border-bottom: 2px solid transparent; font-size: 12px;
    color: {GREY_LIGHT};
}}
/* RULE 7 — the active tab is an OBJECT, not a text style: its own ground
 * one step off the bar, its own top-edge light, and the accent spent on
 * the underline that says WHICH ONE rather than on the whole plate. */
.notetab.active {{
    background-color: rgba(2, 5, 6, 0.50);
    background-image: none;
    border-top: 1px solid rgba(79, 127, 166, 0.70);
    border-bottom-color: #b7e6f2;
    color: #edf1ff;
}}
/* The strip along the whole bottom edge: 1280px of chrome that was one
 * flat `SURFACE` value. It is CHROME and gets the chrome treatment — a lit
 * top edge where it meets the desk, a seated foot — and it is translucent
 * so the ground field reads through it, exactly like the sidebar. */
.statusbar {{
    font-family: "JetBrainsMono Nerd Font"; font-size: 11px;
    color: {GREY_TERTIARY}; padding: 3px 10px;
    background-color: {rgba_str(SURFACE, 0.70)};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_NAV, 0.20)} 0%,
        {rgba_str(VOID, 0.22)} 100%);
    border-top: 1px solid rgba(79, 127, 166, 0.45);
    box-shadow: inset 0 1px 0 rgba(237, 241, 255, 0.045);
}}
/* Unsaved work is the one thing in the status strip that can cost him
 * something, so it is the one thing there allowed to be warm. */
.dirty {{ color: {GOLD_LIT}; font-weight: 700; }}
.savedok {{ color: {GREEN_OK}; }}
.savefail {{ color: {MAGMA_HOT}; }}
.findbar {{
    background-color: rgba(3, 7, 9, 0.34);
    border-top: 1px solid {LIT_TOP};
    border-bottom: 1px solid rgba(79, 127, 166, 0.45);
    padding: 6px 10px;
}}
/* ⚠ THE WRITING SURFACE IS LEFT ALONE, and that is a finding rather than an
 * omission. It was measured first, on the owner's machine: the editor sheet
 * already renders at (7, 19, 24) — `elevated` — against a `void` window, so
 * the page you type on was ALREADY a rung above its ground and rule 1 was
 * already satisfied there. A first pass set it to `surface` for symmetry
 * with the chrome bands and the capture showed exactly what that costs: the
 * sheet, the tab bar and the notebook side all landed on (4, 11, 14), i.e.
 * three surfaces at one value — the defect this pass exists to remove,
 * introduced by the pass itself. Reverted. Do not "fix" this rule.
 * It is deliberately not the widget face either: a card is an object you
 * look AT, a page is a field you look INTO, and seven layers of glass under
 * body text is a legibility cost carrying no information. */
.previewpane {{ padding: 14px 18px; }}
/* ⚠ THE EDITOR WAS A FLAT TEXT BOX ON A FLAT GROUND, edge to edge, and
 * that is where he spends his time. It is a PAGE now: the well under it is
 * `VOID`, the page floats on it with a real gutter, a lit crown, a quiet
 * seam and a shadow, so the writing surface is an object lying on a desk
 * instead of a colour change at a seam.
 *
 * ⚠ AND THE GROUND ITSELF IS STILL NOT REPAINTED, which is the finding the
 * previous lane committed and it survives this round: the sheet already
 * measures `elevated` against a `void` window, and a pass that "fixed" it
 * to `surface` put the sheet, the tab bar and the notebook side on one
 * value. What was missing was never the sheet's colour — it was the
 * EDGE, the gutter and the shadow that say where the page stops. */
/* ⚠ THE WELL IS NOW TRANSPARENT, AND THAT IS THE OPPOSITE OF A REGRESSION.
 * It was `background-color: {VOID}` — a deliberate choice when the window
 * behind it was also void, because then the well WAS the desk. It is not
 * any more: `apply_glass` puts the shared widget material — `glass_stack()`,
 * two translucent layers ramping darker downward — on this whole window,
 * and an opaque void rectangle over it is exactly the 2026-08-17
 * "full-surface element that makes the defect unobservable" shape: a
 * legitimate layer that would hide the ground it stands on across the
 * largest region of the app. Transparent, so the page lies on the
 * MATERIAL and the gutter around it is a surface rather than a hole.
 * (Until 2026-09-07 this named a drawn Cairo field instead. The field is
 * gone; the argument is unchanged and now points at the right layer.) */
.editorwell {{
    background: transparent;
    background-color: transparent;
    background-image: none;
}}
textview.editor {{
    font-family: "JetBrainsMono Nerd Font";
    border-radius: 12px;
    border: none;
    box-shadow: none;
}}
/* ⚠ ROUND THREE ON THE PAGE, AND IT DOES NOT TOUCH THE FILL. Read the
 * comment above `.editorwell` before editing this: a previous lane
 * MEASURED that repainting the sheet's colour flattened the sheet, the tab
 * bar and the notebook side onto one value, and reverted it. That ruling
 * is about the FILL. It is not a ruling that the largest region in the
 * window may be featureless, which is what it had become — the owner
 * sampled the editor body at (7,19,24) and called it "no structure".
 *
 * A page can have a head, a foot and a margin without being repainted, and
 * that is all this is: the `text` node keeps `.editorframe`'s ELEVATED
 * ground and gains
 *   · a HEAD GLAZE — light entering at the top edge, gone by a third of
 *     the way down, the same shape as `draw_face`'s glaze;
 *   · a FOOT — the page seating into its own shadow at the bottom, so it
 *     has a bottom rather than simply stopping;
 *   · nothing in the middle, deliberately: body text lives there and a
 *     gradient under a paragraph is a legibility cost carrying no
 *     information.
 * Both stops are VOID and the app's own glacier, i.e. rungs already in
 * this file. No new colour, and the fill is exactly what it was.
 *
 * ⚠ THE HEAD NUMBERS ARE MEASURED, AND THE FIRST TRY LOST GROUND. Sampled
 * down the page's own column, 40px steps, before this pass:
 *     y236 (54,66,71) · y276 (33,46,50) · y316 (16,28,33) · then (7,19,24)
 *     from y436 to the bottom edge — 240px of ONE value, no foot at all.
 * A first version of this rule used a 0.055 head stop and measured
 *     y236 (25,41,47) · y276 (20,34,40)
 * — a foot gained and a HEAD LOST, which is the WIP-618 shape exactly: an
 * improvement on the property being named while regressing another. The
 * stops below are set so the head lands at or above where it started and
 * the foot is the part that is new. */
textview.editor,
textview.editor text {{
    background-image: linear-gradient(to bottom,
        rgba(237, 241, 255, 0.032) 0%,
        rgba(237, 241, 255, 0.012) 12%,
        {rgba_str(VOID, 0.00)} 32%,
        {rgba_str(VOID, 0.00)} 72%,
        {rgba_str(VOID, 0.34)} 100%);
}}
/* THE GUTTER, WHICH IS THE OTHER HALF OF "WHERE DOES THE PAGE START".
 * GtkSourceView's line-number margin was painted at the sheet's own value,
 * so a 30px column of the page was doing a job with no visible boundary.
 * It becomes a lit gutter: one rung down from the sheet, a hairline of
 * glacier where it meets the text, and the numbers stepped down the ladder
 * so the brightest thing on the page stays the writing. */
textview.editor gutter {{
    background-color: {rgba_str(VOID, 0.34)};
    border-right: 1px solid {rgba_str(ICE_SEAM, 0.30)};
    color: {rgba_str(GREY_TERTIARY, 0.55)};
}}
.editorframe {{
    background-color: #030709;
    background-image: none;
    border: none;
    border-radius: 14px;
    margin: 8px 16px 16px 16px;
    box-shadow: none;
    padding: 0;
}}
/* RULE 7 — a search field is RECESSED, the inverse of a card: its ground
 * one step BELOW the panel, a catch-shadow under its own lip instead of a
 * lit crown, and a QUIET seam. It wore the same full-strength {ICE_SEAM}
 * box as every other object here, which is how a screen ends up reading as
 * a wireframe of identical outlines. `nyxus_sysmon_gtk.py`'s `.search-e`
 * vocabulary, copied because Monitor is the approved surface — not a second
 * invention of the same idea. */
.notebook-side entry, .notebook-side searchentry {{
    background-color: rgba(2, 5, 6, 0.62);
    border: 1px solid rgba(255, 255, 255, 0.07);
    box-shadow: none;
    border-radius: 12px; color: {WHITE_OFF};
    caret-color: #b7e6f2;
    min-height: 32px;
}}
.notebook-side entry:hover, .notebook-side searchentry:hover {{
    border-color: rgba(255, 255, 255, 0.14);
}}
.notebook-side entry:focus, .notebook-side searchentry:focus {{
    border-color: rgba(255, 255, 255, 0.22);
    box-shadow: none;
}}
/* TRK-2997 — never css_class("primary"). Libadwaita maps that to
 * accent_bg_color (purple on the live ISO). Class-only, not button.*,
 * so item 22 does not see a new APPLICATION button rule against gtk.css.
 * TRK-3373 — rest and hover were full BRIGHT ICE plates ({ICE_FOCUS} /
 * {ICE_HOVER} fills with void text) — the "New note" plate the owner
 * photographed, the exact vocabulary TRK-3366 retired. The plate is stone,
 * the ring is glacier, the text is peak-ice; press keeps glacier[1]. */
/* ⚠ THE STONE PLATE IS A WASH ON THE MATERIAL, NOT A COLOUR — MEASURED
 * 2026-09-07. It was the literal `#1a353d`, with `#234650` for hover and a
 * hand-typed `rgba(127, 232, 255, 0.55)` inside it. Sampled against the
 * ramp, `#1a353d` is EXACTLY glacier[0] at alpha 0.160 over `ELEVATED`
 * (7,19,24 + 0.160 x (127,232,255) = 26,53,61 = #1a353d, all three
 * channels), and `#234650` is the SAME RUNG at 0.238. So the plate was
 * never a third colour: it was the material with the app's own accent laid
 * over it, and the hover was the same rung at more alpha — which is
 * precisely the widgets' rule (`Widgets.qml`: the seam's alpha moves,
 * the hue does not) written out by hand and then frozen into two hexes.
 * Written as what it is, it tracks the palette and the hover reads as a
 * state instead of as a second plate. No value changes. */
.ice-cta {{
    background-color: #030709;
    background-image: none;
    border: 1px solid rgba(255, 255, 255, 0.07);
    border-radius: 12px;
    padding: 8px 16px;
    color: #edf1ff; font-weight: 600;
    box-shadow: none;
}}
.ice-cta:hover {{
    background-image: none;
    background-color: #05080a;
    border-color: rgba(255, 255, 255, 0.14);
    color: {ICE_PEAK};
}}
/* The keyboard gets the state too. Offset 2px so the ring clears the
 * plate's own 1px glacier border instead of merging with it. */
.ice-cta:focus-visible {{
    outline: 2px solid {ICE_PEAK};
    outline-offset: 2px;
}}
.ice-cta:active {{
    background-color: rgba(3, 7, 9, 0.34); border-color: {ICE_FOCUS};
    color: {ICE_PEAK};
}}
.notebook-side .ghost:hover, .notes-desk .ghost:hover,
.notes-find .ghost:hover {{
    border-color: {ICE_HOVER};
    background-color: rgba(3, 7, 9, 0.34);
    color: {ICE_HOVER};
}}
.notes-set .card:hover {{ border-color: {ICE_HOVER}; }}
.magma {{
    background-color: {MAGMA_FILL};
    border: 1px solid {MAGMA_HOT};
    color: {ICE_PEAK};
}}
.magma:hover {{
    background-color: {MAGMA_HOT};
    color: {VOID};
}}
"""

assert_no_forbidden(EXTRA_CSS, "nyxus_notes.py EXTRA_CSS")


# ══════════════════════════════════════════════════════════════════════
# Notebook spine — bound edge + section tabs (TRK-958)
# ══════════════════════════════════════════════════════════════════════

class SpineRail(Gtk.DrawingArea):
    """The bound cylinder. Opaque object, not a veil over the page."""

    def __init__(self) -> None:
        super().__init__()
        self.set_content_width(22)
        self.set_hexpand(False)
        self.set_vexpand(True)
        self.set_can_target(False)
        self.add_css_class("spine-rail")
        self.set_draw_func(self._draw)

    def _draw(self, _area, cr, width: int, height: int) -> None:
        if width <= 0 or height <= 0:
            return
        pad = 2.0
        x, w = pad, max(8.0, width - 2 * pad)
        y, h = 8.0, max(16.0, height - 16.0)
        r = min(7.0, w / 2.0)
        cr.save()
        _bind_path(cr, x, y, w, h, r)
        cr.clip()
        # Binding body — void, not glacier[0] (that rung is a ring, not a fill).
        _bind_path(cr, x, y, w, h, r)
        cr.set_source_rgba(*ice_rgba(VOID, 1.0))
        cr.fill()
        # Ice ridge on the bound edge (light hitting the cylinder).
        cr.rectangle(x + 1.0, y + r, 2.2, max(0.0, h - 2 * r))
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.28))
        cr.fill()
        cr.rectangle(x + 3.2, y + r, 1.0, max(0.0, h - 2 * r))
        cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.12))
        cr.fill()
        # Headbands — the binding's caps.
        cap = min(11.0, h * 0.08)
        for cy in (y, y + h - cap):
            cr.rectangle(x, cy, w, cap)
            cr.set_source_rgba(*ice_rgba(ICE_NAV, 0.92))
            cr.fill()
            cr.move_to(x + 0.6, cy + 0.6)
            cr.line_to(x + w - 0.6, cy + 0.6)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.35))
            cr.stroke()
        # Thread holes down the bind.
        cx = x + w * 0.42
        hole_y = y + cap + 8.0
        while hole_y < y + h - cap - 6.0:
            cr.arc(cx, hole_y, 1.7, 0, 2 * math.pi)
            cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.88))
            cr.fill()
            cr.arc(cx, hole_y, 0.7, 0, 2 * math.pi)
            cr.set_source_rgba(*ice_rgba(VOID, 1.0))
            cr.fill()
            hole_y += 13.0
        cr.restore()
        _bind_path(cr, x, y, w, h, r)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_SEAM, 0.90))
        cr.stroke()
        # Stacked leaves — two hairlines, not a second sidebar border.
        leaf_x = x + w + 0.4
        for i, a in enumerate((0.55, 0.32)):
            cr.move_to(leaf_x + i * 1.4, y + 4)
            cr.line_to(leaf_x + i * 1.4, y + h - 4)
            cr.set_line_width(1.0)
            cr.set_source_rgba(*ice_rgba(ICE_SEAM, a))
            cr.stroke()


class SpineTab(Gtk.Button):
    """One section tab on the bound edge. Notes' signature object, with the rail."""

    def __init__(self, name: str, *, current: bool, on_click) -> None:
        super().__init__()
        self._name = name
        self._current = current
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.set_valign(Gtk.Align.START)
        self.add_css_class("spine-tab")
        if current:
            self.add_css_class("current")
        self.set_tooltip_text(name)
        self.set_focus_on_click(True)
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_height(30)
        area.set_content_width(self._guess_width())
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda *_: on_click())
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _guess_width(self) -> int:
        extra = 8 if self._current else 0
        return max(64, 14 + int(len(self._name) * 7.6) + 12 + extra)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, area, cr, width: int, height: int) -> None:
        layout = PangoCairo.create_layout(cr)
        desc = Pango.FontDescription()
        desc.set_family("sans-serif")
        desc.set_weight(Pango.Weight.BOLD if self._current else Pango.Weight.SEMIBOLD)
        desc.set_size(int(11.0 * Pango.SCALE))
        layout.set_font_description(desc)
        layout.set_text(self._name, -1)
        tw, th = layout.get_pixel_size()
        need = int(12 + tw + 14 + (8 if self._current else 0))
        need = max(64, min(need, 112))
        if abs(need - width) > 3:
            area.set_content_width(need)
            return
        pad = 1.2
        r = 8.0 if self._current else 7.0
        if self._current:
            edge, ea = ICE_FOCUS, 0.95
            type_h = ICE_PEAK
            wash, wa = ICE_NAV, 0.55
        elif self._hover:
            edge, ea = ICE_HOVER, 0.95
            type_h = ICE_HOVER
            wash, wa = VOID, 1.0
        else:
            edge, ea = ICE_SEAM, 0.90
            type_h = ICE_HOVER
            wash, wa = VOID, 1.0
        if self._kbd:
            edge, ea = ICE_FOCUS, 1.0
        _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_source_rgba(*ice_rgba(wash, wa))
        cr.fill()
        if self._hover and not self._current:
            _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
            cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.10))
            cr.fill()
        elif self._current:
            _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
            cr.set_source_rgba(*ice_rgba(ICE_FOCUS, 0.16))
            cr.fill()
        _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_line_width(1.6 if (self._current or self._kbd) else 1.0)
        cr.set_source_rgba(*ice_rgba(edge, ea))
        cr.stroke()
        # Crown on the tab ear — peak hairline, not a fill.
        cr.move_to(pad + 4, pad + 1.0)
        cr.line_to(width - pad - r, pad + 1.0)
        cr.set_line_width(1.0)
        cr.set_source_rgba(*ice_rgba(ICE_PEAK, 0.40 if self._current else 0.22))
        cr.stroke()
        layout.set_width(int((width - 20) * Pango.SCALE))
        layout.set_ellipsize(Pango.EllipsizeMode.END)
        tw, th = layout.get_pixel_size()
        cr.set_source_rgba(*ice_rgba(type_h, 1.0))
        cr.move_to(10, max(2, (height - th) / 2.0))
        PangoCairo.show_layout(cr, layout)


class SpinePlus(Gtk.Button):
    """Ice chip to add a notebook. Not magma — that stays on trash."""

    def __init__(self, on_click) -> None:
        super().__init__()
        self._hover = False
        self._kbd = False
        self.set_has_frame(False)
        self.set_valign(Gtk.Align.START)
        self.add_css_class("spine-tab")
        self.set_tooltip_text("New notebook")
        area = Gtk.DrawingArea()
        area.set_can_target(False)
        area.set_content_width(36)
        area.set_content_height(24)
        area.set_draw_func(self._draw)
        self._area = area
        self.set_child(area)
        self.connect("clicked", lambda *_: on_click())
        motion = Gtk.EventControllerMotion()
        motion.connect("enter", self._on_enter)
        motion.connect("leave", self._on_leave)
        self.add_controller(motion)
        focus = Gtk.EventControllerFocus()
        focus.connect("enter", self._on_focus_in)
        focus.connect("leave", self._on_focus_out)
        self.add_controller(focus)

    def _on_enter(self, *_a) -> None:
        self._hover = True
        self._area.queue_draw()

    def _on_leave(self, *_a) -> None:
        self._hover = False
        self._area.queue_draw()

    def _on_focus_in(self, *_a) -> None:
        self._kbd = True
        self._area.queue_draw()

    def _on_focus_out(self, *_a) -> None:
        self._kbd = False
        self._area.queue_draw()

    def _draw(self, _area, cr, width: int, height: int) -> None:
        pad, r = 1.2, 7.0
        edge = ICE_FOCUS if self._kbd else (ICE_HOVER if self._hover else ICE_SEAM)
        _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_source_rgba(*ice_rgba(VOID, 1.0))
        cr.fill()
        if self._hover:
            _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
            cr.set_source_rgba(*ice_rgba(ICE_HOVER, 0.10))
            cr.fill()
        _tab_path(cr, pad, pad, width - 2 * pad, height - 2 * pad, r)
        cr.set_line_width(1.6 if self._kbd else 1.0)
        cr.set_source_rgba(*ice_rgba(edge, 0.95))
        cr.stroke()
        cr.set_source_rgba(*ice_rgba(ICE_HOVER if not self._kbd else ICE_FOCUS, 1.0))
        cr.set_line_width(1.6)
        cx, cy = width / 2.0, height / 2.0
        cr.move_to(cx - 5, cy)
        cr.line_to(cx + 5, cy)
        cr.move_to(cx, cy - 5)
        cr.line_to(cx, cy + 5)
        cr.stroke()


class NotebookSpine(Gtk.Box):
    """Bound edge / section tabs. One object — not a DropDown spreadsheet."""

    def __init__(self, on_select, on_new) -> None:
        super().__init__(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        self.add_css_class("notes-spine")
        self.set_vexpand(True)
        self.set_hexpand(False)
        self.on_select = on_select
        self.on_new = on_new
        self.current = DEFAULT_BOOK
        self.rail = SpineRail()
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        col.set_valign(Gtk.Align.FILL)
        col.set_margin_top(10)
        col.set_margin_end(2)
        col.add_css_class("spine-tabs")
        self.tab_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        col.append(self.tab_box)
        col.append(SpinePlus(on_new))
        self.append(col)

    def set_books(self, books: list[str], current: str) -> None:
        self.current = current
        child = self.tab_box.get_first_child()
        while child:
            nxt = child.get_next_sibling()
            self.tab_box.remove(child)
            child = nxt
        for name in books:
            self.tab_box.append(
                SpineTab(name, current=(name == current),
                         on_click=lambda n=name: self.on_select(n)))
        self.rail.queue_draw()


# ══════════════════════════════════════════════════════════════════════
# Markdown preview — a small renderer, not a dependency
# ══════════════════════════════════════════════════════════════════════

class MarkdownView(Gtk.TextView):
    """Renders a useful subset of Markdown into tagged text.

    Deliberately NOT a full CommonMark implementation and does not pretend
    to be: it covers headings, bold, italic, inline code, fenced code,
    list items, block quotes and horizontal rules, which is what a notes
    app's preview is actually asked for. Anything it does not understand
    is shown as written rather than swallowed."""

    def __init__(self):
        super().__init__(editable=False, cursor_visible=False)
        self.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.add_css_class("previewpane")
        b = self.get_buffer()
        self.tags = {
            "h1": b.create_tag("h1", weight=Pango.Weight.BOLD, scale=1.9,
                               pixels_above_lines=14, pixels_below_lines=6),
            "h2": b.create_tag("h2", weight=Pango.Weight.BOLD, scale=1.5,
                               pixels_above_lines=12, pixels_below_lines=5),
            "h3": b.create_tag("h3", weight=Pango.Weight.BOLD, scale=1.22,
                               pixels_above_lines=10, pixels_below_lines=4),
            "bold": b.create_tag("bold", weight=Pango.Weight.BOLD),
            "ital": b.create_tag("ital", style=Pango.Style.ITALIC),
            "code": b.create_tag("code", family="monospace",
                                 foreground=ICE_HOVER),
            "block": b.create_tag("block", family="monospace",
                                  left_margin=26, foreground=GREY_TERTIARY),
            "quote": b.create_tag("quote", left_margin=22,
                                  style=Pango.Style.ITALIC,
                                  foreground=GREY_TERTIARY),
            "rule": b.create_tag("rule", foreground=GREY_TERTIARY),
            "bullet": b.create_tag("bullet", left_margin=18),
        }

    _INLINE = re.compile(r"(\*\*[^*]+\*\*|(?<!\*)\*[^*]+\*(?!\*)|`[^`]+`)")

    def render(self, text: str):
        b = self.get_buffer()
        b.set_text("")
        in_fence = False
        for raw in text.split("\n"):
            line = raw.rstrip("\r")
            if line.strip().startswith("```"):
                in_fence = not in_fence
                continue
            it = b.get_end_iter()
            if in_fence:
                b.insert_with_tags(it, line + "\n", self.tags["block"])
                continue
            stripped = line.strip()
            if re.fullmatch(r"(-\s*){3,}|(\*\s*){3,}|(_\s*){3,}", stripped):
                b.insert_with_tags(b.get_end_iter(), "─" * 32 + "\n",
                                   self.tags["rule"])
                continue
            for n, tag in ((3, "h3"), (2, "h2"), (1, "h1")):
                if stripped.startswith("#" * n + " "):
                    b.insert_with_tags(b.get_end_iter(),
                                       stripped[n + 1:] + "\n", self.tags[tag])
                    break
            else:
                if stripped.startswith(">"):
                    b.insert_with_tags(b.get_end_iter(),
                                       stripped.lstrip("> ") + "\n",
                                       self.tags["quote"])
                    continue
                prefix, body = "", line
                m = re.match(r"^(\s*)([-*+]|\d+\.)\s+(.*)$", line)
                if m:
                    prefix, body = "  • ", m.group(3)
                self._inline(b, prefix + body + "\n",
                             self.tags["bullet"] if m else None)

    def _inline(self, b, text, base):
        """Split a line on **bold**, *italic* and `code` and tag each run."""
        for part in self._INLINE.split(text):
            if not part:
                continue
            it = b.get_end_iter()
            tags = [base] if base else []
            if part.startswith("**") and part.endswith("**") and len(part) > 4:
                b.insert_with_tags(it, part[2:-2], self.tags["bold"], *tags)
            elif part.startswith("`") and part.endswith("`") and len(part) > 2:
                b.insert_with_tags(it, part[1:-1], self.tags["code"], *tags)
            elif (part.startswith("*") and part.endswith("*")
                  and len(part) > 2):
                b.insert_with_tags(it, part[1:-1], self.tags["ital"], *tags)
            elif tags:
                b.insert_with_tags(it, part, *tags)
            else:
                b.insert(it, part)


# ══════════════════════════════════════════════════════════════════════
# Settings (SPEC §3.1)
# ══════════════════════════════════════════════════════════════════════

class SettingsDialog(Gtk.Window):
    def __init__(self, parent, cfg, on_changed):
        super().__init__(transient_for=parent, modal=True,
                         title="Nyxus Notes — Settings")
        self.set_default_size(430, -1)
        self.cfg, self.on_changed = cfg, on_changed
        apply_glass(self, EXTRA_CSS)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        root.add_css_class("notes-set")
        self.set_child(root)
        root.append(head_rule())
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=5)
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(22); box.set_margin_end(22)
        root.append(box)

        def section(name):
            l = Gtk.Label(label=name.upper(), xalign=0)
            l.add_css_class("subtle"); l.set_margin_top(10)
            box.append(l)

        def row(text, w):
            r = Gtk.Box(spacing=12)
            lb = Gtk.Label(label=text, xalign=0); lb.set_hexpand(True)
            w.set_valign(Gtk.Align.CENTER)
            r.append(lb); r.append(w)
            r.add_css_class("card"); r.set_margin_top(2)
            box.append(r)

        section("Editor")
        self.fs = Gtk.SpinButton.new_with_range(9, 32, 1)
        self.fs.set_value(cfg["font_size"]); self.fs.connect("value-changed", self._c)
        row("Font size", self.fs)

        self.tw = Gtk.SpinButton.new_with_range(1, 16, 1)
        self.tw.set_value(cfg["tab_width"]); self.tw.connect("value-changed", self._c)
        row("Tab width", self.tw)

        self.sp = Gtk.Switch(active=bool(cfg["insert_spaces"]))
        self.sp.connect("notify::active", self._c)
        row("Insert spaces instead of tabs", self.sp)

        self.wr = Gtk.Switch(active=bool(cfg["wrap"]))
        self.wr.connect("notify::active", self._c)
        row("Wrap long lines", self.wr)

        section("Display")
        self.ln = Gtk.Switch(active=bool(cfg["line_numbers"]))
        self.ln.connect("notify::active", self._c)
        row("Line numbers", self.ln)

        self.hl = Gtk.Switch(active=bool(cfg["highlight_line"]))
        self.hl.connect("notify::active", self._c)
        row("Highlight the current line", self.hl)

        self.ai = Gtk.Switch(active=bool(cfg["auto_indent"]))
        self.ai.connect("notify::active", self._c)
        row("Auto-indent", self.ai)

        schemes = ["Adwaita-dark", "classic-dark", "oblivion", "solarized-dark"]
        if HAVE_SOURCE:
            try:
                got = list(GtkSource.StyleSchemeManager.get_default()
                           .get_scheme_ids() or ())
                if got:
                    schemes = got
            except Exception:
                pass
        self._schemes = schemes
        self.sc = Gtk.DropDown.new_from_strings(schemes)
        if cfg["scheme"] in schemes:
            self.sc.set_selected(schemes.index(cfg["scheme"]))
        self.sc.connect("notify::selected", self._c)
        row("Colour scheme", self.sc)

        section("Saving")
        self.au = Gtk.SpinButton.new_with_range(200, 5000, 100)
        self.au.set_value(cfg["autosave_ms"]); self.au.connect("value-changed", self._c)
        row("Autosave delay (ms)", self.au)

        done = Gtk.Button(label="Done"); done.add_css_class("ice-cta")
        done.set_halign(Gtk.Align.END); done.set_margin_top(14)
        done.connect("clicked", lambda *_: self.close())
        box.append(done)

    def _c(self, *_a):
        c = self.cfg
        c["font_size"] = int(self.fs.get_value())
        c["tab_width"] = int(self.tw.get_value())
        c["insert_spaces"] = self.sp.get_active()
        c["wrap"] = self.wr.get_active()
        c["line_numbers"] = self.ln.get_active()
        c["highlight_line"] = self.hl.get_active()
        c["auto_indent"] = self.ai.get_active()
        c["scheme"] = self._schemes[self.sc.get_selected()]
        c["autosave_ms"] = int(self.au.get_value())
        save_settings(c)
        self.on_changed()


# ══════════════════════════════════════════════════════════════════════
# Main window
# ══════════════════════════════════════════════════════════════════════

class Notes(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app, title="Nyxus Notes")
        # A workstation, per SPEC §1: wide enough for a sidebar, an editor
        # at a readable measure, and a preview beside it.
        self.set_default_size(1180, 760)

        self.cfg = load_settings()
        self.book = DEFAULT_BOOK
        self.current: Path | None = None
        self.open_tabs: list[Path] = []
        self._save_id = 0
        self._loading = False
        self.query = ""
        self._session_open = self.cfg.get("session_lock") is None
        self._note_pw = None

        NOTES_DIR.mkdir(parents=True, exist_ok=True)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        # ⚠ THE GROUND, AND IT IS THE 45% NOBODY HAD TREATED. The owner
        # opened this window and said "apps still only got small areas done
        # it needs to be fully complete". Sampled off his screen: the editor
        # body (7,19,24), the empty sidebar below the cards (4,10,13), the
        # far-left rail (6,12,14) — the three largest regions in the window,
        # each flat, together most of what he was looking at.
        #
        # ⚠ AND THE ANSWER IS NOT A PAINTED FIELD. This used to wrap `root`
        # in a Gtk.Overlay carrying a Cairo `paper` field, to drive down a
        # "near-void %" metric that has since been RETIRED — it treated a
        # dark ground as a defect while the vitals widget, the reference
        # design, is flat dark ground. The overlay is gone; `apply_glass`
        # puts `glass_stack()` on the window and that IS the widget ground.
        # What breaks the three large flat regions up is the sidebar cards,
        # the tool band and the rail's own controls — the small things ON
        # the material — which is where this file's colour now lives.
        _content = root
        self.set_child(_content)
        root.append(head_rule())

        paned = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        paned.set_vexpand(True)
        paned.set_start_child(self._build_sidebar())
        paned.set_resize_start_child(False)
        paned.set_position(348)
        paned.set_end_child(self._build_main())

        wrap = Gtk.Overlay()
        wrap.set_vexpand(True)
        wrap.set_child(paned)
        self._lock_cover = self._build_lock_cover()
        wrap.add_overlay(self._lock_cover)
        root.append(wrap)
        root.append(self._build_status())

        self._install_keys()
        self._reload_books()
        self._reload_list()
        if self._session_open:
            first = notes_in(self.book)
            if first:
                self.open_note(first[0])
            else:
                self.new_note()

    # ── sidebar ───────────────────────────────────────────────────────
    def _build_sidebar(self):
        wrap = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
        wrap.add_css_class("sidebar")
        wrap.add_css_class("notebook-side")
        # Cards need a measure. At 272 the seeded capture truncated every
        # title to about eight characters ("Shell reb..."), which is a card
        # you cannot pick up. 330 fits the titles this app actually makes
        # and still leaves the desk the larger half of a 1180 window.
        wrap.set_size_request(330, -1)
        wrap.set_vexpand(True)

        self.spine = NotebookSpine(self._select_book, self._new_book)

        side = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        side.set_hexpand(True)
        side.set_vexpand(True)

        kicker = Gtk.Label(label="NYXUS SUXYN", xalign=0)
        kicker.add_css_class("notes-kicker")
        kicker.set_margin_top(12)
        kicker.set_margin_start(8)
        kicker.set_margin_end(12)
        word = Gtk.Label(label="Notes", xalign=0)
        word.add_css_class("notes-wordmark")
        word.set_margin_start(8)
        word.set_margin_end(12)
        word.set_margin_bottom(2)
        side.append(kicker)
        side.append(word)

        self.search = Gtk.SearchEntry()
        self.search.set_placeholder_text("Search all notes")
        self.search.set_margin_start(6); self.search.set_margin_end(10)
        self.search.connect("search-changed", self._on_search)
        side.append(self.search)

        # The column began nowhere: a search field, then rows. A band that
        # names what the column IS and how many are in it is the cheapest
        # rhythm available, and the count is a pill (rule 7) rather than a
        # parenthesis.
        lh = Gtk.Box(spacing=8)
        lh.set_margin_start(10); lh.set_margin_end(12)
        lh.set_margin_top(8)
        self.list_kicker = Gtk.Label(label="ALL NOTES", xalign=0)
        self.list_kicker.add_css_class("listhead")
        self.list_kicker.set_hexpand(True)
        self.list_count = Gtk.Label(label="0")
        self.list_count.add_css_class("countpill")
        self.list_count.set_valign(Gtk.Align.CENTER)
        lh.append(self.list_kicker); lh.append(self.list_count)
        side.append(lh)

        self.listbox = Gtk.ListBox(selection_mode=Gtk.SelectionMode.NONE)
        self.listbox.set_margin_start(4); self.listbox.set_margin_end(6)
        sc = Gtk.ScrolledWindow(vexpand=True)
        sc.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        sc.set_child(self.listbox)
        # ⚠ THE WELL. Without this the cards sit on the sidebar itself and
        # the space below the last one is the panel value with nothing on
        # it — the region the owner spends most of his time looking at,
        # because he has one note. See `.noteswell`.
        sc.add_css_class("noteswell")
        side.append(sc)

        foot = Gtk.Box(spacing=6)
        foot.set_margin_start(6); foot.set_margin_end(10)
        foot.set_margin_bottom(10)
        nn = Gtk.Button(label="＋ New note"); nn.add_css_class("ice-cta")
        nn.set_hexpand(True)
        nn.set_tooltip_text("New note (Ctrl+N)")
        nn.connect("clicked", lambda *_: self.new_note())
        gear = Gtk.Button(label="⚙"); gear.add_css_class("ghost")
        gear.set_tooltip_text("Notes settings (Ctrl+,)")
        gear.connect("clicked", lambda *_: self._settings())
        foot.append(nn); foot.append(gear)
        side.append(foot)
        wrap.append(side)
        return wrap

    # ── editor side ───────────────────────────────────────────────────
    def _build_main(self):
        col = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        col.add_css_class("notes-desk")
        col.append(self._build_toolbar())

        self.tabbar = Gtk.Box(spacing=2)
        self.tabbar.add_css_class("tabbar")
        tabsc = Gtk.ScrolledWindow()
        tabsc.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER)
        tabsc.set_child(self.tabbar)
        col.append(tabsc)

        col.append(self._build_findbar())
        col.append(self._build_dochead())

        if HAVE_SOURCE:
            self.buffer = GtkSource.Buffer()
            self.view = GtkSource.View.new_with_buffer(self.buffer)
            self.view.set_show_line_marks(False)
        else:
            self.buffer = Gtk.TextBuffer()
            self.view = Gtk.TextView.new_with_buffer(self.buffer)
        self.view.add_css_class("editor")
        self.view.set_monospace(True)
        # The page is a field you look INTO, so it gets a real gutter and
        # leading instead of a 14px hairline of padding: the BEFORE capture
        # has body text starting 14px from a 1px seam, which is what makes
        # the editor read as a text box rather than a page.
        self.view.set_left_margin(30); self.view.set_right_margin(30)
        self.view.set_top_margin(24); self.view.set_bottom_margin(28)
        self.view.set_pixels_above_lines(2)
        self.view.set_pixels_below_lines(3)
        self.buffer.connect("changed", self._on_changed)
        self.buffer.connect("notify::cursor-position", self._update_status)

        # ⚠ THE PAGE. The view used to be the direct child of a scroller
        # that filled the desk edge to edge, so there was no moment at
        # which the writing surface began — the only thing marking it was a
        # colour change at a seam. It is now wrapped in a frame that has
        # the gutter, the crown, the seam and the shadow, and the well
        # under it is painted VOID so the page has something to lie on.
        editsc = Gtk.ScrolledWindow(vexpand=True, hexpand=True)
        editsc.set_child(self.view)
        editframe = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        editframe.add_css_class("editorframe")
        editframe.append(editsc)
        editwell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        editwell.add_css_class("editorwell")
        editwell.append(editframe)

        self.preview = MarkdownView()
        prevsc = Gtk.ScrolledWindow(vexpand=True)
        prevsc.set_child(self.preview)
        prevframe = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        prevframe.add_css_class("editorframe")
        prevframe.append(prevsc)
        prevwell = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        prevwell.add_css_class("editorwell")
        prevwell.append(prevframe)

        self.split = Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self.split.set_start_child(editwell)
        self.split.set_end_child(prevwell)
        self.split.set_vexpand(True)
        self._prevsc = prevwell
        col.append(self.split)

        self._apply_prefs()
        if HAVE_SOURCE:
            self.view.set_show_line_numbers(False)
        return col

    def _ghost(self, label, tip, cb):
        b = Gtk.Button(label=label)
        b.add_css_class("ghost")
        b.set_tooltip_text(tip)
        b.connect("clicked", lambda *_: cb())
        return b

    def _tool(self, glyph, label, tip, cb, warm=False, key=None):
        """One item in the tool band.

        `key` names the tool so `_sync_tool_states()` can latch it. A tool
        with no `key` is an action and has no latched state — which is the
        honest distinction: `Pin` is a property of the open note, `Export`
        is something you do once.
        """
        b = Gtk.Button()
        row = Gtk.Box(spacing=6)
        g = Gtk.Label(label=glyph)
        # ⚠ `.toolglyph`, not `.docsub`. Both the mark and the word used to
        # be `.docsub` — one colour at one weight, which is the "three
        # identical greys" defect (sec.6 item 3) inside a single control.
        g.add_css_class("toolglyph")
        row.append(g)
        row.append(Gtk.Label(label=label))
        b.set_child(row)
        b.add_css_class("notes-tool")
        if warm:
            b.add_css_class("warm")
        b.set_tooltip_text(tip)
        b.connect("clicked", lambda *_: cb())
        if key:
            self._tools[key] = b
        return b

    def _sync_tool_states(self) -> None:
        """Latch the tool band to the open note.

        ⚠ CALLED WHENEVER THE NOTE OR ITS PIN CHANGES, and that is the part
        that is easy to get wrong: a latched state that is set once at
        build time is worse than no latched state at all, because it is
        confidently wrong instead of merely silent.
        """
        pin = getattr(self, "_tools", {}).get("pin")
        if pin is None:
            return
        try:
            on = bool(self.current is not None
                      and _rel_note(self.current)
                      in (self.cfg.get("pinned") or []))
        except Exception:                              # pragma: no cover
            on = False
        if on:
            pin.add_css_class("on")
        else:
            pin.remove_css_class("on")

    def _build_toolbar(self):
        """The tool band, and the doc statement that was missing from it.

        ⚠ It was seven `.ghost` buttons — seven identically-weighted outlined
        boxes in a row, which is the "wireframe of identical outlines" the
        depth doc names and the single loudest thing in the BEFORE capture.
        Grouped, glyphed, and unboxed at rest (rule 2: the box is a state,
        not a decoration), with the destructive/lock pair separated and the
        open document stated on the right where the band's one bright thing
        belongs (rule 3)."""
        bar = Gtk.Box(spacing=8)
        bar.add_css_class("notes-tools")
        bar.add_css_class("notes-desk")
        # `key` is the latch handle — see `_tool` / `_sync_tool_states`.
        # Only `Pin` has one, because only `Pin` is a STATE of the open
        # note; the rest are actions and a latched action is a lie.
        self._tools = {}
        groups = (
            (("◉", "Pin", "Pin this note to the top of the list",
              self._toggle_pin, False, "pin"),
             ("▣", "Image",
              "Copy an image into this notebook and insert Markdown",
              self._insert_image, False, None)),
            (("↧", "Export", "Save a Markdown or plain-text copy",
              self._export_note, False, None),
             ("↗", "Transfer", "Save a copy somewhere else (USB, folder, share)",
              self._export_note, False, None)),
            (("⌫", "Trash", "Restore a note from the system trash",
              self._show_trash, True, None),),
            (("⬤", "Lock", "Passphrase-lock this note (Fernet + PBKDF2)",
              self._lock_note_dialog, False, None),
             ("◫", "Session", "Lock the Notes window until the passphrase",
              self._session_lock_dialog, False, None)),
        )
        for i, grp in enumerate(groups):
            if i:
                sep = Gtk.Separator(orientation=Gtk.Orientation.VERTICAL)
                sep.add_css_class("toolsep")
                bar.append(sep)
            for glyph, lbl, tip, cb, warm, key in grp:
                bar.append(self._tool(glyph, lbl, tip, cb, warm, key))

        return bar

    def _build_dochead(self):
        """The document header — the page says what it is BEFORE you read it.

        ⚠ Placed here, not in the tool band, and that is a measured decision
        rather than a preference: in the tool band it shared its row with
        seven controls and GTK gave it ~150px, so it rendered as
        "NOTES . 0 words . ..." in the capture. A statement that has to be
        truncated is not a statement. On its own full-width band it has the
        whole desk, and it puts the ONE BRIGHT THING (rule 3) at the top of
        the page instead of in an 11px strip at the bottom of a 760px
        window, which is where the open filename used to live."""
        bar = Gtk.Box(spacing=12)
        bar.add_css_class("dochead")
        self.doc_title = Gtk.Label(label="No note open", xalign=0)
        self.doc_title.add_css_class("doctitle")
        self.doc_title.set_ellipsize(Pango.EllipsizeMode.END)
        self.doc_title.set_hexpand(True)
        bar.append(self.doc_title)
        self.doc_sub = Gtk.Label(label="", xalign=1)
        self.doc_sub.add_css_class("docsub")
        self.doc_sub.set_valign(Gtk.Align.CENTER)
        bar.append(self.doc_sub)
        return bar

    def _build_lock_cover(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-lockcover")
        box.add_css_class("notes-set")
        box.set_halign(Gtk.Align.FILL)
        box.set_valign(Gtk.Align.FILL)
        inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        inner.set_halign(Gtk.Align.CENTER)
        inner.set_valign(Gtk.Align.CENTER)
        inner.set_margin_start(28)
        inner.set_margin_end(28)
        t = Gtk.Label(label="Notes are locked")
        t.add_css_class("notes-wordmark")
        inner.append(t)
        cap = Gtk.Label(
            label="Enter the passphrase for this account’s Notes lock.")
        cap.add_css_class("notemeta")
        inner.append(cap)
        self._unlock_e = Gtk.PasswordEntry()
        self._unlock_e.set_show_peek_icon(True)
        inner.append(self._unlock_e)
        self._unlock_err = Gtk.Label(xalign=0)
        self._unlock_err.add_css_class("dangerfg")
        inner.append(self._unlock_err)
        go = Gtk.Button(label="Unlock")
        go.add_css_class("ice-cta")
        go.connect("clicked", lambda *_: self._try_session_unlock())
        self._unlock_e.connect("activate", lambda *_: self._try_session_unlock())
        inner.append(go)
        box.append(inner)
        box.set_visible(not self._session_open)
        return box

    def _build_findbar(self):
        bar = Gtk.Box(spacing=6)
        bar.add_css_class("findbar")
        bar.add_css_class("notes-find")
        self.find_e = Gtk.SearchEntry()
        self.find_e.set_placeholder_text("Find")
        self.find_e.set_hexpand(True)
        self.find_e.connect("activate", lambda *_: self._find(1))
        self.repl_e = Gtk.Entry(placeholder_text="Replace with")
        self.repl_e.set_hexpand(True)
        bar.append(self.find_e)
        bar.append(self.repl_e)
        for lbl, tip, cb in (
                ("‹", "Previous match", lambda *_: self._find(-1)),
                ("›", "Next match", lambda *_: self._find(1)),
                ("Replace", "Replace this match", lambda *_: self._replace()),
                ("All", "Replace every match", lambda *_: self._replace_all())):
            b = Gtk.Button(label=lbl)
            b.add_css_class("ghost")
            b.set_tooltip_text(tip)
            b.connect("clicked", cb)
            bar.append(b)
        close = Gtk.Button(label="✕"); close.add_css_class("ghost")
        close.set_tooltip_text("Close find bar (Esc)")
        close.connect("clicked", lambda *_: self.findbar.set_visible(False))
        bar.append(close)
        self.findbar = bar
        bar.set_visible(False)
        return bar

    def _build_status(self):
        bar = Gtk.Box(spacing=14)
        bar.add_css_class("statusbar")
        self.st_pos = Gtk.Label(label="Ln 1, Col 1")
        self.st_words = Gtk.Label(label="0 words")
        self.st_lang = Gtk.Label(label="Plain text")
        self.st_save = Gtk.Label(label="saved")
        self.st_save.add_css_class("savedok")
        self.st_path = Gtk.Label(label="")
        self.st_path.set_hexpand(True)
        self.st_path.set_xalign(0)
        self.st_path.set_ellipsize(Pango.EllipsizeMode.START)
        for w in (self.st_path, self.st_pos, self.st_words, self.st_lang,
                  self.st_save):
            bar.append(w)
        return bar

    # ── prefs ─────────────────────────────────────────────────────────
    def _apply_prefs(self):
        c = self.cfg
        self.view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR if c["wrap"]
                                else Gtk.WrapMode.NONE)
        prov = Gtk.CssProvider()
        prov.load_from_data(
            ("textview.editor { font-size: %dpx; }" % c["font_size"]).encode())
        self.view.get_style_context().add_provider(
            prov, Gtk.STYLE_PROVIDER_PRIORITY_USER + 2)
        if HAVE_SOURCE:
            self.view.set_show_line_numbers(bool(c["line_numbers"]))
            self.view.set_highlight_current_line(bool(c["highlight_line"]))
            self.view.set_auto_indent(bool(c["auto_indent"]))
            self.view.set_tab_width(int(c["tab_width"]))
            self.view.set_insert_spaces_instead_of_tabs(bool(c["insert_spaces"]))
            self.buffer.set_highlight_matching_brackets(True)
            try:
                sm = GtkSource.StyleSchemeManager.get_default()
                sch = sm.get_scheme(c["scheme"])
                if sch:
                    self.buffer.set_style_scheme(sch)
            except Exception:
                pass
        self._prevsc.set_visible(bool(c.get("show_preview")))

    def _settings(self):
        SettingsDialog(self, self.cfg, self._prefs_changed).present()

    def _prefs_changed(self):
        self._apply_prefs()
        if self.cfg.get("show_preview"):
            self._refresh_preview()

    # ── notebooks and list ────────────────────────────────────────────
    def _reload_books(self):
        books = notebooks()
        self._books = books
        if self.book not in books:
            self.book = books[0] if books else DEFAULT_BOOK
        self.spine.set_books(books, self.book)

    def _select_book(self, name: str):
        if name == self.book:
            return
        self.book = name
        self.spine.set_books(self._books, self.book)
        self._reload_list()

    def _new_book(self):
        dlg = Gtk.Window(transient_for=self, modal=True, title="New notebook")
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        e = Gtk.Entry(placeholder_text="Notebook name")
        box.append(e)
        err = Gtk.Label(xalign=0); err.add_css_class("dangerfg")
        box.append(err)
        row = Gtk.Box(spacing=8); row.set_halign(Gtk.Align.END)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: dlg.close())
        ok = Gtk.Button(label="Create"); ok.add_css_class("ice-cta")

        def create(*_a):
            name = e.get_text().strip()
            # A notebook is a real directory, so the name has to survive
            # being one. Refuse path separators rather than silently
            # creating a tree somewhere unexpected.
            if not name or "/" in name or name.startswith("."):
                err.set_text("Use a plain name, with no '/' and no leading dot.")
                return
            try:
                (NOTES_DIR / name).mkdir(parents=True, exist_ok=True)
            except OSError as ex:
                err.set_text(f"Could not create it: {ex}")
                return
            self.book = name
            self._reload_books(); self._reload_list()
            dlg.close()

        ok.connect("clicked", create)
        e.connect("activate", create)
        row.append(cancel); row.append(ok)
        box.append(row)
        dlg.set_child(box)
        dlg.present()

    def _on_search(self, entry):
        self.query = entry.get_text().strip().lower()
        self._reload_list()

    def _matches(self, path: Path):
        """Search titles AND bodies. Returns (ok, snippet)."""
        if not self.query:
            return True, ""
        if self.query in path.name.lower():
            return True, ""
        try:
            text = path.read_text(encoding="utf-8", errors="replace")
        except OSError:
            return False, ""
        if is_locked_text(text):
            return False, ""
        low = text.lower()
        i = low.find(self.query)
        if i < 0:
            return False, ""
        start = max(0, i - 24)
        snip = text[start:i + len(self.query) + 34].replace("\n", " ")
        return True, ("…" if start else "") + snip.strip()

    def _reload_list(self):
        # ⚠ THE LATCH IS HOOKED HERE AND NOWHERE ELSE, ON PURPOSE. Every
        # path that changes which note is open, or whether it is pinned,
        # already ends in `_reload_list()` — `_pin_path`, `_open`, the tab
        # switch, the delete. Hooking each of those separately is how one
        # of them gets missed and the band starts lying about a state.
        self._sync_tool_states()
        while (c := self.listbox.get_first_child()):
            self.listbox.remove(c)
        shown = 0
        pinned = set(self.cfg.get("pinned") or [])
        paths = notes_in(self.book)
        paths.sort(key=lambda p: (0 if _rel_note(p) in pinned else 1,
                                  -p.stat().st_mtime if p.exists() else 0))
        for p in paths:
            ok, snip = self._matches(p)
            if not ok:
                continue
            shown += 1
            # ── THE ROW, REBUILT AS AN OBJECT ────────────────────────
            # Was: title / "01 Sep 07:46 · 0 B · notes.txt". Three facts,
            # two of which (the byte count and the filename) are the same
            # shape on every note, so every row read identically no matter
            # how well it was layered. Now: the note's own first line, its
            # own second line, its age on the rule-4 band, and its state as
            # pills. Content is what makes rows differ from each other; the
            # material only makes them differ from the ground.
            is_pinned = _rel_note(p) in pinned
            title, body, words, locked = note_digest(p)
            try:
                age, band = note_age(p.stat().st_mtime)
            except OSError:
                age, band = "—", "cold"
            row = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
            row.add_css_class("noterow")
            # RULE 4 on the left spine: the list shows its own recency
            # gradient down the edge before a word of it is read.
            row.add_css_class("age-" + band)
            if self.current and p == self.current:
                row.add_css_class("current")

            head = Gtk.Box(spacing=8)
            t = Gtk.Label(label=title, xalign=0)
            t.add_css_class("notetitle")
            t.set_ellipsize(Pango.EllipsizeMode.END)
            t.set_hexpand(True)
            head.append(t)
            stamp = Gtk.Label(label=age)
            stamp.add_css_class("agepill")
            stamp.add_css_class(band)
            stamp.set_valign(Gtk.Align.CENTER)
            head.append(stamp)
            row.append(head)

            if locked:
                sn = Gtk.Label(label="Locked — passphrase required", xalign=0)
                sn.add_css_class("noteempty")
            elif body:
                sn = Gtk.Label(label=body, xalign=0)
                sn.add_css_class("notesnip")
                sn.set_wrap(True)
                sn.set_lines(2)
                sn.set_max_width_chars(34)
            else:
                sn = Gtk.Label(label="Empty note", xalign=0)
                sn.add_css_class("noteempty")
            sn.set_ellipsize(Pango.EllipsizeMode.END)
            row.append(sn)

            meter = Gtk.LevelBar()
            meter.add_css_class("notemeter")
            meter.set_min_value(0.0)
            meter.set_max_value(1.0)
            meter.set_value({"fresh": 0.88, "week": 0.46}.get(band, 0.18))
            meter.set_hexpand(True)
            meter.set_margin_top(6)
            row.append(meter)

            foot = Gtk.Box(spacing=5)
            if is_pinned:
                pin = Gtk.Label(label="PINNED")
                pin.add_css_class("statepill")
                foot.append(pin)
            if locked:
                lk = Gtk.Label(label="LOCKED")
                lk.add_css_class("statepill")
                lk.add_css_class("locked")
                foot.append(lk)
            meta = Gtk.Label(
                label=("—" if locked else f"{words:,} words") + f" · {p.suffix.lstrip('.') or 'txt'}",
                xalign=0)
            meta.add_css_class("notemeta")
            meta.set_hexpand(True)
            meta.set_ellipsize(Pango.EllipsizeMode.END)
            foot.append(meta)
            row.append(foot)
            if snip:
                s = Gtk.Label(label=snip, xalign=0)
                s.add_css_class("hit")
                s.set_ellipsize(Pango.EllipsizeMode.END)
                row.append(s)
            click = Gtk.GestureClick()
            click.connect("released", lambda *_a, q=p: self.open_note(q))
            row.add_controller(click)

            menu = Gtk.GestureClick()
            menu.set_button(3)
            menu.connect("released", lambda *_a, q=p: self._note_menu(q))
            row.add_controller(menu)
            self.listbox.append(row)
        if getattr(self, "list_count", None) is not None:
            self.list_count.set_text(str(shown))
            self.list_kicker.set_text(
                "MATCHES" if self.query else self.book.upper())
        if shown == 0:
            # WIP-186 was an empty sticky-note WIDGET that read as broken —
            # the fix there added a placeholder and settled on one voice for
            # "deliberately nothing here". This sidebar was still its own
            # plain, iconless label; moved onto the shared component
            # (nyxus_appkit.empty_state) so a search with no matches and a
            # genuinely empty notebook read the same everywhere else in the
            # build, with a real action instead of a dead end.
            try:
                from nyxus_appkit import empty_state
                if self.query:
                    e = empty_state(icon="◇", title="No notes match.")
                else:
                    e = empty_state(icon="◇", title="No notes in this notebook yet.",
                                     action_label="New note",
                                     on_action=self.new_note)
            except Exception:
                e = Gtk.Label(label="No notes match." if self.query
                              else "No notes in this notebook yet.", xalign=0)
                e.add_css_class("notemeta"); e.set_margin_top(10)
            self.listbox.append(e)

    def _note_menu(self, path: Path):
        """Right-click a note: rename or delete. Delete goes to the trash
        via Gio, never unlink -- the same rule Viewer follows."""
        dlg = Gtk.Window(transient_for=self, modal=True, title=note_title(path))
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        e = Gtk.Entry(text=path.name)
        box.append(Gtk.Label(label="File name", xalign=0))
        box.append(e)
        err = Gtk.Label(xalign=0); err.add_css_class("dangerfg")
        box.append(err)
        row = Gtk.Box(spacing=8)

        def do_rename(*_a):
            name = e.get_text().strip()
            if not name or "/" in name:
                err.set_text("Use a plain file name with no '/'.")
                return
            try:
                new = path.with_name(name)
                os.replace(path, new)
            except OSError as ex:
                err.set_text(str(ex)); return
            if self.current == path:
                self.current = new
            self.open_tabs = [new if t == path else t for t in self.open_tabs]
            self._reload_list(); self._rebuild_tabs(); self._update_status()
            dlg.close()

        def do_delete(*_a):
            try:
                Gio.File.new_for_path(str(path)).trash(None)
            except Exception as ex:
                err.set_text(f"Could not move to trash: {ex}"); return
            rel = _rel_note(path)
            self.cfg["pinned"] = [x for x in (self.cfg.get("pinned") or [])
                                  if x != rel]
            save_settings(self.cfg)
            self.open_tabs = [t for t in self.open_tabs if t != path]
            if self.current == path:
                self.current = None
                self.buffer.set_text("")
            self._reload_list(); self._rebuild_tabs()
            dlg.close()

        pin_b = Gtk.Button(
            label="Unpin" if _rel_note(path) in (self.cfg.get("pinned") or [])
            else "Pin")
        pin_b.add_css_class("ghost")
        pin_b.connect("clicked", lambda *_: (self._pin_path(path), dlg.close()))

        dele = Gtk.Button(label="Move to trash"); dele.add_css_class("magma")
        dele.connect("clicked", do_delete)
        dele.set_hexpand(True); dele.set_halign(Gtk.Align.START)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: dlg.close())
        ok = Gtk.Button(label="Rename"); ok.add_css_class("ice-cta")
        ok.connect("clicked", do_rename)
        e.connect("activate", do_rename)
        row.append(pin_b); row.append(dele); row.append(cancel); row.append(ok)
        box.append(row)
        dlg.set_child(box)
        dlg.present()

    # ── tabs ──────────────────────────────────────────────────────────
    def _rebuild_tabs(self):
        while (c := self.tabbar.get_first_child()):
            self.tabbar.remove(c)
        for p in self.open_tabs:
            tab = Gtk.Box(spacing=6)
            tab.add_css_class("notetab")
            if p == self.current:
                tab.add_css_class("active")
            l = Gtk.Label(label=note_title(p))
            l.set_ellipsize(Pango.EllipsizeMode.END)
            l.set_max_width_chars(22)
            tab.append(l)
            x = Gtk.Button(label="✕"); x.add_css_class("ghost")
            x.set_tooltip_text("Close this tab")
            x.connect("clicked", lambda _b, q=p: self._close_tab(q))
            tab.append(x)
            g = Gtk.GestureClick()
            g.connect("released", lambda *_a, q=p: self.open_note(q))
            tab.add_controller(g)
            self.tabbar.append(tab)

    def _close_tab(self, path):
        self.open_tabs = [t for t in self.open_tabs if t != path]
        if self.current == path:
            self.save()
            if self.open_tabs:
                self.open_note(self.open_tabs[-1])
            else:
                self.current = None
                self._loading = True
                self.buffer.set_text("")
                self._loading = False
        self._rebuild_tabs()

    # ── notes ─────────────────────────────────────────────────────────
    def new_note(self):
        d = book_dir(self.book)
        d.mkdir(parents=True, exist_ok=True)
        n = 1
        while (d / f"note-{n:03d}.md").exists():
            n += 1
        p = d / f"note-{n:03d}.md"
        try:
            p.write_text("", encoding="utf-8")
        except OSError as e:
            print(f"nyxus-notes: could not create note: {e}", file=sys.stderr)
            return
        self._reload_list()
        self.open_note(p)
        self.view.grab_focus()

    def open_note(self, path: Path):
        if self.current and self.current != path:
            self.save()
        if not path.exists():
            self._reload_list()
            return
        self._loading = True
        self._note_pw = None
        try:
            raw = path.read_text(encoding="utf-8", errors="replace")
        except OSError as e:
            print(f"nyxus-notes: load error: {e}", file=sys.stderr)
            self._loading = False
            return
        if is_locked_text(raw):
            self.buffer.set_text("")
            self.current = path
            if path not in self.open_tabs:
                self.open_tabs.append(path)
            self._loading = False
            self._set_language(path)
            self._rebuild_tabs()
            self._reload_list()
            self._mark_saved()
            self._prompt_unlock_note(path, raw)
            return
        self.buffer.set_text(raw)
        self._loading = False
        self.current = path
        if path not in self.open_tabs:
            self.open_tabs.append(path)
        self._set_language(path)
        self._rebuild_tabs()
        self._reload_list()
        self._mark_saved()
        self._update_status()
        if self.cfg.get("show_preview"):
            self._refresh_preview()

    def _set_language(self, path: Path):
        self.lang_name = "Plain text"
        if not HAVE_SOURCE:
            return
        try:
            lm = GtkSource.LanguageManager.get_default()
            lang_id = EXT_LANG.get(path.suffix.lower(), "unset")
            lang = None
            if lang_id and lang_id != "unset":
                lang = lm.get_language(lang_id)
            elif lang_id == "unset":
                lang = lm.guess_language(path.name, None)
            self.buffer.set_language(lang)
            self.buffer.set_highlight_syntax(lang is not None)
            if lang is not None:
                self.lang_name = lang.get_name()
        except Exception:
            pass

    def _on_changed(self, *_a):
        if self._loading:
            return
        self.st_save.set_text("•")
        self.st_save.remove_css_class("savedok")
        self.st_save.add_css_class("dirty")
        if self._save_id:
            GLib.source_remove(self._save_id)
        self._save_id = GLib.timeout_add(int(self.cfg["autosave_ms"]),
                                         self._save_now)
        self._update_status()
        if self.cfg.get("show_preview"):
            self._refresh_preview()

    def _save_now(self):
        self._save_id = 0
        self.save()
        return False

    def _text(self):
        s, e = self.buffer.get_bounds()
        return self.buffer.get_text(s, e, True)

    def save(self):
        if self._loading or self.current is None:
            return
        try:
            tmp = self.current.with_suffix(self.current.suffix + ".tmp")
            body = self._text()
            if getattr(self, "_note_pw", None):
                if not HAVE_CRYPTO:
                    print("nyxus-notes: cryptography missing; not rewriting lock",
                          file=sys.stderr)
                    return
                body = lock_text(body, self._note_pw)
            tmp.write_text(body, encoding="utf-8")
            os.replace(tmp, self.current)      # atomic
            self._mark_saved()
            self._reload_list()
        except OSError as e:
            print(f"nyxus-notes: save error: {e}", file=sys.stderr)
            self.st_save.set_text("save failed")
            self.st_save.remove_css_class("dirty")
            self.st_save.add_css_class("savefail")

    def _mark_saved(self):
        self.st_save.set_text("saved")
        self.st_save.remove_css_class("dirty")
        self.st_save.remove_css_class("savefail")
        self.st_save.add_css_class("savedok")

    def _update_status(self, *_a):
        it = self.buffer.get_iter_at_mark(self.buffer.get_insert())
        self.st_pos.set_text(f"Ln {it.get_line() + 1}, Col "
                             f"{it.get_line_offset() + 1}")
        txt = self._text()
        self.st_words.set_text(f"{len(txt.split()):,} words · {len(txt):,} ch")
        self.st_lang.set_text(getattr(self, "lang_name", "Plain text"))
        self.st_path.set_text(str(self.current) if self.current else "")
        if getattr(self, "doc_title", None) is not None:
            if self.current:
                head = txt.strip().split("\n", 1)[0].lstrip("#").strip()
                self.doc_title.set_text(head[:60] or self.current.stem)
                try:
                    age, _band = note_age(self.current.stat().st_mtime)
                except OSError:
                    age = "—"
                self.doc_sub.set_text(
                    f"{self.book.upper()} · {len(txt.split()):,} words · {age}")
            else:
                self.doc_title.set_text("No note open")
                self.doc_sub.set_text("")

    def _refresh_preview(self):
        self.preview.render(self._text())

    def _honest(self, title: str, body: str):
        dlg = Gtk.Window(transient_for=self, modal=True, title=title)
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        box.append(Gtk.Label(label=body, wrap=True, xalign=0))
        ok = Gtk.Button(label="OK"); ok.add_css_class("ice-cta")
        ok.connect("clicked", lambda *_: dlg.close())
        box.append(ok)
        dlg.set_child(box)
        dlg.present()

    def _pin_path(self, path: Path):
        rel = _rel_note(path)
        pins = list(self.cfg.get("pinned") or [])
        if rel in pins:
            pins.remove(rel)
        else:
            pins.insert(0, rel)
        self.cfg["pinned"] = pins
        save_settings(self.cfg)
        self._reload_list()

    def _toggle_pin(self):
        if self.current is None:
            return
        self._pin_path(self.current)

    def _insert_image(self):
        dlg = Gtk.FileDialog(title="Attach image")
        filt = Gtk.FileFilter()
        filt.set_name("Images")
        for pat in ("*.png", "*.jpg", "*.jpeg", "*.webp", "*.gif"):
            filt.add_pattern(pat)
        dlg.set_default_filter(filt)

        def done(dialog, res):
            try:
                gfile = dialog.open_finish(res)
            except Exception:
                return
            src = Path(gfile.get_path() or "")
            if not src.is_file():
                return
            dest_dir = book_dir(self.book) / MEDIA_BOOK
            dest_dir.mkdir(parents=True, exist_ok=True)
            dest = dest_dir / f"{uuid.uuid4().hex[:10]}{src.suffix.lower()}"
            try:
                shutil.copy2(src, dest)
            except OSError as ex:
                self._honest("Could not attach image", str(ex))
                return
            self.buffer.insert_at_cursor(f"![](_media/{dest.name})\n")

        dlg.open(self, None, done)

    def _export_note(self):
        if self.current is None:
            return
        dlg = Gtk.FileDialog(title="Export note")
        dlg.set_initial_name(self.current.stem + ".md")

        def done(dialog, res):
            try:
                gfile = dialog.save_finish(res)
            except Exception:
                return
            dest = Path(gfile.get_path())
            text = self._text()
            if dest.suffix.lower() in (".txt", ".text"):
                lines = text.splitlines()
                if lines and lines[0].lstrip().startswith("#"):
                    lines[0] = lines[0].lstrip("#").strip()
                text = "\n".join(lines)
                if not text.endswith("\n"):
                    text += "\n"
            try:
                dest.write_text(text, encoding="utf-8")
            except OSError as ex:
                self._honest("Could not export", str(ex))

        dlg.save(self, None, done)

    def _show_trash(self):
        items = list_trashed_notes()
        dlg = Gtk.Window(transient_for=self, modal=True, title="Notes trash")
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        box.set_size_request(420, -1)
        if not items:
            try:
                from nyxus_appkit import empty_state
                box.append(empty_state(
                    icon="◇",
                    title="Nothing to restore.",
                    action_label="OK",
                    on_action=dlg.close))
            except Exception:
                box.append(Gtk.Label(label="Nothing to restore.", xalign=0))
            dlg.set_child(box)
            dlg.present()
            return
        sc = Gtk.ScrolledWindow()
        sc.set_min_content_height(220)
        lst = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        sc.set_child(lst)
        box.append(sc)

        def restore(body: Path, orig: Path, info: Path):
            try:
                orig.parent.mkdir(parents=True, exist_ok=True)
                if orig.exists():
                    orig = orig.with_name(orig.stem + "-restored" + orig.suffix)
                shutil.move(str(body), str(orig))
                info.unlink(missing_ok=True)
            except OSError as ex:
                self._honest("Could not restore", str(ex))
                return
            self._reload_list()
            self.open_note(orig)
            dlg.close()

        for body, orig, info in items:
            row = Gtk.Box(spacing=8)
            lab = Gtk.Label(label=orig.name, xalign=0)
            lab.set_hexpand(True)
            lab.set_ellipsize(Pango.EllipsizeMode.MIDDLE)
            btn = Gtk.Button(label="Restore")
            btn.add_css_class("ice-cta")
            btn.connect("clicked",
                        lambda _b, bb=body, oo=orig, ii=info: restore(bb, oo, ii))
            row.append(lab); row.append(btn)
            lst.append(row)
        close = Gtk.Button(label="Close"); close.add_css_class("ghost")
        close.connect("clicked", lambda *_: dlg.close())
        box.append(close)
        dlg.set_child(box)
        dlg.present()

    def _pw_dialog(self, title, on_ok):
        dlg = Gtk.Window(transient_for=self, modal=True, title=title)
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        e = Gtk.PasswordEntry(); e.set_show_peek_icon(True)
        e2 = Gtk.PasswordEntry(); e2.set_show_peek_icon(True)
        box.append(Gtk.Label(label="Passphrase", xalign=0))
        box.append(e)
        box.append(Gtk.Label(label="Again", xalign=0))
        box.append(e2)
        err = Gtk.Label(xalign=0); err.add_css_class("dangerfg")
        box.append(err)
        row = Gtk.Box(spacing=8); row.set_halign(Gtk.Align.END)
        cancel = Gtk.Button(label="Cancel"); cancel.add_css_class("ghost")
        cancel.connect("clicked", lambda *_: dlg.close())
        ok = Gtk.Button(label="Lock"); ok.add_css_class("ice-cta")

        def go(*_a):
            a, b = e.get_text(), e2.get_text()
            if len(a) < 8:
                err.set_text("Use at least 8 characters.")
                return
            if a != b:
                err.set_text("Those did not match.")
                return
            on_ok(a)
            dlg.close()

        ok.connect("clicked", go)
        row.append(cancel); row.append(ok)
        box.append(row)
        dlg.set_child(box)
        dlg.present()

    def _lock_note_dialog(self):
        if not HAVE_CRYPTO:
            self._honest(
                "Lock is not available",
                "python-cryptography is missing. Notes will not invent a "
                "weak cipher. The ISO already lists that package.")
            return
        if self.current is None:
            return
        if getattr(self, "_note_pw", None):
            self._note_pw = None
            self.save()
            self._honest("Note unlocked",
                         "This file is stored as ordinary text again.")
            return

        def apply_pw(pw):
            self._note_pw = pw
            self.save()

        self._pw_dialog("Lock this note", apply_pw)

    def _session_lock_dialog(self):
        if not HAVE_CRYPTO:
            self._honest(
                "Session lock is not available",
                "python-cryptography is missing on this machine.")
            return

        def apply_pw(pw):
            salt = os.urandom(16)
            check = Fernet(_fernet_key(pw, salt)).encrypt(b"nyxus-notes-ok")
            self.cfg["session_lock"] = {
                "salt": base64.b64encode(salt).decode("ascii"),
                "check": check.decode("ascii"),
            }
            save_settings(self.cfg)
            self._session_open = False
            self.save()
            self.buffer.set_text("")
            self._lock_cover.set_visible(True)

        self._pw_dialog("Lock Notes for this account", apply_pw)

    def _try_session_unlock(self):
        blob = self.cfg.get("session_lock") or {}
        pw = self._unlock_e.get_text()
        if not HAVE_CRYPTO or not blob:
            self._session_open = True
            self._lock_cover.set_visible(False)
            return
        try:
            salt = base64.b64decode(blob["salt"])
            Fernet(_fernet_key(pw, salt)).decrypt(blob["check"].encode("ascii"))
        except Exception:
            self._unlock_err.set_text("Not recognised.")
            return
        self._session_open = True
        self._lock_cover.set_visible(False)
        self._unlock_e.set_text("")
        first = notes_in(self.book)
        if first:
            self.open_note(first[0])
        else:
            self.new_note()

    def _prompt_unlock_note(self, path: Path, raw: str):
        if not HAVE_CRYPTO:
            self._honest(
                "Locked note",
                "This file is encrypted and cryptography is missing.")
            return
        dlg = Gtk.Window(transient_for=self, modal=True, title="Unlock note")
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(18); box.set_margin_bottom(18)
        box.set_margin_start(20); box.set_margin_end(20)
        e = Gtk.PasswordEntry(); e.set_show_peek_icon(True)
        box.append(Gtk.Label(label=path.name, xalign=0))
        box.append(e)
        err = Gtk.Label(xalign=0); err.add_css_class("dangerfg")
        box.append(err)

        def go(*_a):
            try:
                plain = unlock_text(raw, e.get_text())
            except Exception:
                err.set_text("Not recognised.")
                return
            self._loading = True
            self.buffer.set_text(plain)
            self._loading = False
            self._note_pw = e.get_text()
            self._mark_saved()
            self._update_status()
            dlg.close()

        ok = Gtk.Button(label="Unlock"); ok.add_css_class("ice-cta")
        ok.connect("clicked", go)
        e.connect("activate", go)
        box.append(ok)
        dlg.set_child(box)
        dlg.present()

    # ── find / replace ────────────────────────────────────────────────
    def _show_find(self, replace=False):
        self.findbar.set_visible(True)
        self.repl_e.set_visible(replace)
        self.find_e.grab_focus()

    def _find(self, direction=1):
        needle = self.find_e.get_text()
        if not needle:
            return
        text = self._text()
        low, nlow = text.lower(), needle.lower()
        it = self.buffer.get_iter_at_mark(self.buffer.get_insert())
        pos = it.get_offset()
        if direction > 0:
            i = low.find(nlow, pos)
            if i < 0:
                i = low.find(nlow)               # wrap
        else:
            i = low.rfind(nlow, 0, max(0, pos - len(needle)))
            if i < 0:
                i = low.rfind(nlow)
        if i < 0:
            return
        s = self.buffer.get_iter_at_offset(i)
        e = self.buffer.get_iter_at_offset(i + len(needle))
        self.buffer.select_range(s, e)
        self.view.scroll_to_iter(s, 0.2, False, 0, 0)

    def _replace(self):
        if not self.buffer.get_has_selection():
            self._find(1)
            return
        s, e = self.buffer.get_selection_bounds()
        self.buffer.begin_user_action()
        self.buffer.delete(s, e)
        self.buffer.insert(s, self.repl_e.get_text())
        self.buffer.end_user_action()
        self._find(1)

    def _replace_all(self):
        needle = self.find_e.get_text()
        if not needle:
            return
        text = self._text()
        new = text.replace(needle, self.repl_e.get_text())
        if new != text:
            self.buffer.begin_user_action()
            self.buffer.set_text(new)
            self.buffer.end_user_action()

    def _goto_line(self):
        dlg = Gtk.Window(transient_for=self, modal=True, title="Go to line")
        apply_glass(dlg, EXTRA_CSS)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.add_css_class("notes-set")
        box.set_margin_top(16); box.set_margin_bottom(16)
        box.set_margin_start(20); box.set_margin_end(20)
        sp = Gtk.SpinButton.new_with_range(1, max(1, self.buffer.get_line_count()), 1)
        box.append(sp)

        def go(*_a):
            it = self.buffer.get_iter_at_line(int(sp.get_value()) - 1)
            if isinstance(it, tuple):
                it = it[1]
            self.buffer.place_cursor(it)
            self.view.scroll_to_iter(it, 0.25, False, 0, 0)
            self.view.grab_focus()
            dlg.close()

        sp.connect("activate", go)
        b = Gtk.Button(label="Go"); b.add_css_class("ice-cta")
        b.connect("clicked", go); b.set_halign(Gtk.Align.END)
        box.append(b)
        dlg.set_child(box)
        dlg.present()

    def _toggle_preview(self):
        self.cfg["show_preview"] = not self.cfg.get("show_preview")
        save_settings(self.cfg)
        self._prevsc.set_visible(bool(self.cfg["show_preview"]))
        if self.cfg["show_preview"]:
            self._refresh_preview()

    # ── keys ──────────────────────────────────────────────────────────
    def _install_keys(self):
        k = Gtk.EventControllerKey()
        k.connect("key-pressed", self._key)
        self.add_controller(k)

    def _key(self, _c, keyval, _kc, state):
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        if keyval == Gdk.KEY_Escape and self.findbar.get_visible():
            self.findbar.set_visible(False)
            self.view.grab_focus()
            return True
        if not ctrl:
            return False
        if keyval in (Gdk.KEY_s, Gdk.KEY_S):
            self.save(); return True
        if keyval in (Gdk.KEY_n, Gdk.KEY_N):
            self.new_note(); return True
        if keyval in (Gdk.KEY_f, Gdk.KEY_F):
            self._show_find(False); return True
        if keyval in (Gdk.KEY_h, Gdk.KEY_H):
            self._show_find(True); return True
        if keyval in (Gdk.KEY_g, Gdk.KEY_G):
            self._goto_line(); return True
        if keyval in (Gdk.KEY_p, Gdk.KEY_P):
            self._toggle_preview(); return True
        if keyval in (Gdk.KEY_l, Gdk.KEY_L):
            self.search.grab_focus(); return True
        if keyval == Gdk.KEY_comma:
            self._settings(); return True
        return False


class App(Gtk.Application):
    # HANDLES_OPEN, not FLAGS_NONE (WIP-450, 2026-08-12). Notes took over the
    # text/* and source-code file associations from Notepad when it became the
    # visible "Notes" app, and its .desktop Exec carries %F. Under FLAGS_NONE
    # GApplication REFUSES to start when handed file arguments -- it errors
    # with "Application does not open files" and exits non-zero -- so
    # double-clicking a .txt would have opened nothing at all. This is the same
    # defect nyxus_notepad.py had until 2026-08-01, when it called run(None)
    # and silently ignored argv; the note in its .desktop calling %F
    # "load-bearing" is the record of it.
    #
    # open_note() already accepts an arbitrary Path -- it read_text()s whatever
    # it is given, picks a GtkSource language from the suffix, and save()
    # writes atomically back to that same path -- so a file from anywhere on
    # disk is a first-class document here, not just one inside ~/.config/nyxus/
    # notes. Nothing in the app needed changing but the flags and this handler.
    def __init__(self):
        super().__init__(application_id="io.nyxus.Notes",
                         flags=Gio.ApplicationFlags.HANDLES_OPEN)
        self._win = None

    # One window, whichever entry point ran first. GApplication is single
    # instance by application_id, so a second `nyxus notes file.txt` routes
    # here rather than spawning a twin; without the cached reference each
    # do_open would have built a whole new Notes() over the top of the old one.
    def _ensure_window(self):
        if self._win is not None:
            return self._win
        self._win = self._build_window()
        return self._win

    def do_open(self, files, _n_files, _hint):
        win = self._ensure_window()
        for f in files:
            p = f.get_path()          # None for non-local URIs (trash:, smb:)
            if p:
                win.open_note(Path(p))
        win.present()

    def do_activate(self):
        self._ensure_window().present()

    def _build_window(self):
        win = Notes(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="notes")
        except Exception:
            pass
        # apply_glass is APPLICATION; install_chrome is USER and would
        # flatten ice, so install_hud_css re-lays the same sheet one
        # rung above chrome (Media TRK-937 / Files TRK-939).
        install_hud_css(EXTRA_CSS)
        try:
            from nyxus_appkit import install_appkit, Keys
            install_appkit(win, "Notes", shortcuts=[
                ("Notes", [
                    Keys("Ctrl+N", "New note"),
                    Keys("Ctrl+S", "Save now"),
                    Keys("Ctrl+L", "Search all notes"),
                    Keys("Right-click", "Rename, pin or trash a note"),
                    Keys("Toolbar", "Pin, image, export, trash, lock"),
                ]),
                ("Editing", [
                    Keys("Ctrl+F", "Find"),
                    Keys("Ctrl+H", "Find and replace"),
                    Keys("Ctrl+G", "Go to line"),
                    Keys("Ctrl+P", "Toggle Markdown preview"),
                ]),
                ("App", [Keys("Ctrl+,", "Notes settings")]),
            ], comments="Notebooks, pin, lock, export, trash restore, images.")
        except Exception:
            pass
        return win


if __name__ == "__main__":
    sys.exit(App().run(sys.argv))
