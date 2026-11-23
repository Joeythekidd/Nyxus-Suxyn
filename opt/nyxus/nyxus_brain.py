#!/usr/bin/env python3
"""
NYXUS Brain — the chat box that knows this machine.

TRK-3752 / TRK-3753. Owner, 2026-09-06: *"i was suppose to have an AI that
knew my system and i could ask it whatever with a chat box that needs to be
complete as well asap"*.

The window. Everything that produces an answer — the corpus index, the
retrieval, the read-only fact gatherers and the local model — is in
`nyxus_brain_core.py`, which imports no GTK and can be run from a terminal.
That split is not tidiness: it is what let this app be PROVEN before it had
a window, and it is what lets a gate exercise retrieval without a
compositor.

    nyxus-brain                     the chat box
    nyxus-brain --ask "question"    one answer on stdout, no window
    nyxus-brain --reindex           rebuild the corpus index and exit

━━ IT RUNS ON THIS MACHINE ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

Ollama at 127.0.0.1, a model already on disk, and the build's own
documentation in `~/nyxus-brain-corpus`. No API key, no account, nothing
leaves the laptop. See `nyxus_brain_core`'s header for why that is stated
rather than assumed.

━━ WHAT IT WEARS, AND WHY NONE OF IT IS PAINTED HERE ━━━━━━━━━━━━━━━━━━━

`docs/DESIGN_DEPTH_2026-09-06.md` rule 0: **do not hand-paint a card, call
`widget_face()`**. Every surface below does. The three named in that
document as the flat ones — Monitor before today, Help, Screenshot — are
flat precisely because they draw rectangles with a fill and a border, and
this app was written after that was measured, so it has no excuse.

Depth, as the document orders it:

    window        void       the compositor's ground, via apply_glass
    .deck         surface    the panel the conversation sits on
    .card         elevated   every message, via widget_face
    .chip         elevated + an accent wash, its own top edge (rule 7)

Rule 6 — **paired opposites are not the same colour** — is what separates
the two speakers. A transcript is the purest pair in the build: every row
is either the person or the machine, alternating, forever. So the person's
name is the app accent (coral) and the machine's is glacier, and the two
cards carry those same two seams. Nothing else on the page is coloured,
which is rule 3: the answer itself is the text ladder, top rung.

Coral is this app's accent (`nyxus_palette.APP_ACCENTS["brain"]`). It is
the one warm family with no visible neighbour — Settings is teal, Hardware
and Monitor are indigo, Store violet, Media plum — so Brain does not read
as another cold system panel in a Start menu full of them, and it does not
take magma, which Capture owns and which means "this matters" everywhere.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import html
import logging
import os
import sys
import threading

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, GLib, Gtk, Gdk  # noqa: E402

# The app layer ships beside this file on the ISO (/opt/nyxus) and is on
# sys.path already when run from a checkout. Both are tried, in that order.
for _d in (os.path.dirname(os.path.abspath(__file__)), "/opt/nyxus"):
    if _d not in sys.path:
        sys.path.insert(0, _d)

log = logging.getLogger("nyxus_brain")

import nyxus_brain_core as CORE  # noqa: E402

from nyxus_glass import (  # noqa: E402
    apply_glass, head_rule, widget_face, glass_stack,
)

# ── the two preferences, read through the one hook ──────────────────────
# `nyxus_appkit.pref` is the ONLY store either settings surface writes
# (~/.config/nyxus/app-prefs.json, keyed by app). Reading a key of the same
# name out of a config file of this app's own is the exact defect
# nyxus_app_specs' header records eight instances of: one preference, two
# stores, and the control in Settings silently changes nothing.
try:
    from nyxus_appkit import pref, save_prefs, load_prefs  # noqa: E402
except Exception:                                     # pragma: no cover
    def pref(app_key: str, name: str, default=None):
        return default

    def load_prefs(app_key: str) -> dict:
        return {}

    def save_prefs(app_key: str, values: dict) -> None:
        return None

try:
    from nyxus_palette import (
        WHITE_OFF, GREY_LIGHT, GREY_TERTIARY, SURFACE, VOID,
        FONT_UI, FONT_MONO, rgba_str, assert_no_forbidden, install_hud_css,
        app_accent,
    )
except Exception:                                     # pragma: no cover
    WHITE_OFF = "#edf1ff"
    GREY_LIGHT = "#c9d0e8"
    GREY_TERTIARY = "#a8aecc"
    SURFACE = "#040b0e"
    VOID = "#020506"
    FONT_UI = "Inter"
    FONT_MONO = "JetBrains Mono"

    def rgba_str(h: str, a: float = 1.0) -> str:
        h = h.lstrip("#")
        return ("rgba(%d, %d, %d, %s)"
                % (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a))

    def assert_no_forbidden(text: str, source: str = "<inline>") -> None:
        return None

    def install_hud_css(css: str) -> bool:
        return False

    def app_accent(app_id: str) -> dict:  # noqa: E301
        return {"family": "coral", "deep": "#a03028", "base": "#cd5e56",
                "glow": "#e0ada9", "floor": "rgba(160, 48, 40, 0.18)",
                "wash": "rgba(205, 94, 86, 0.10)",
                "edge": "rgba(224, 173, 169, 0.55)"}

# Glacier — the build's chrome ladder, and here also the MACHINE half of
# the speaker pair. These rungs live in theme/accent.json `_paint_layers
# .glacier`, so gate 13q11 accepts them.
ICE_FOCUS = "#7fe8ff"     # glacier[0]
ICE_DEEP = "#274b7a"      # glacier[3]
ICE_SEAM = "#4f7fa6"      # glacier[4]
ICE_HOVER = "#b7e6f2"     # glacier[5]

ACCENT = app_accent("brain")

GLib.set_application_name("Nyxus Brain")
GLib.set_prgname("nyxus-brain")

# ── the markdown renderer, borrowed rather than rebuilt ─────────────────
# Same choice Help made and for the same reason: a second renderer here is
# a second set of rules for what `**bold**` means. Everything below
# nyxus_notepad's `__main__` guard is definitions, so importing it defines
# functions and does not open a window.
try:
    from nyxus_notepad import md_to_pango as _md_to_pango
    _RENDERER = "nyxus_notepad.md_to_pango"
except Exception as _e:                               # pragma: no cover
    log.warning("md_to_pango unavailable (%s) — answers render as plain text",
                _e)
    _RENDERER = "plain"

    def _md_to_pango(src: str) -> str:
        return html.escape(src)


# ════════════════════════════════════════════════════════════════════════
# THE SHEET
# ════════════════════════════════════════════════════════════════════════
#
# ⚠ Every surface here is `widget_face()` or `glass_stack()`. There is not
# one `background: <colour>` on a card in this file, and there must not be
# one: `nyxus_media.py` carried a hand-rolled `_glass_edge` recipe once and
# TRK-3275/TRK-3371 removed it because one material defined twice becomes
# two materials that drift. Radius, padding and seam vary; the recipe does
# not.

def _sheet() -> str:
    face_card = widget_face(radius="16px", padding="14px 18px", glow=False)
    face_you = widget_face(radius="16px", padding="14px 18px",
                           seam=ACCENT["edge"], glow=False)
    face_entry = widget_face(radius="14px", padding="10px 14px",
                             seam=rgba_str(ICE_SEAM, 0.45), glow=False)
    # Rule 7 — a pill is an object. Its own ground (the accent floor laid
    # OVER the material, which is what `over=` is for), its own top-edge
    # light from the same stack, and its text on the ladder.
    chip = glass_stack(over=("linear-gradient(to bottom, %s, %s)"
                             % (ACCENT["floor"], ACCENT["floor"]),))
    return f"""
/* ── rule 1 · three grounds. window = void (apply_glass), deck =
 * surface, card = elevated. Never paint a card the value it sits on. */
.deck {{
    background-color: {SURFACE};
    background-image: linear-gradient(to bottom,
        {rgba_str(ICE_DEEP, 0.06)} 0%,
        rgba(2, 5, 6, 0.00) 42%);
    border: none;
    border-radius: 18px;
}}
scrolledwindow.deck > viewport {{ background: transparent; }}

.brain-head {{ padding: 14px 20px 6px 20px; }}
.brain-title {{
    font-family: {FONT_UI};
    font-size: 20px;
    font-weight: 700;
    color: {WHITE_OFF};
}}
/* rule 3 · the ladder. The status line names the model and the corpus;
 * it is the smallest, dimmest thing on the page and it gets out of the
 * way, because the answer is what you came to read. */
.brain-status {{
    font-family: {FONT_MONO};
    font-size: 10px;
    color: {GREY_TERTIARY};
}}

.card {{ {face_card} }}
.card-you {{ {face_you} }}

/* rule 6 · the pair. Person = the app accent, machine = glacier. These
 * two labels are the ONLY coloured text in the transcript. */
.who {{
    font-family: {FONT_MONO};
    font-size: 10px;
    font-weight: 700;
    letter-spacing: 1.4px;
    margin-bottom: 4px;
}}
.who-you   {{ color: {ACCENT['glow']}; }}
.who-brain {{ color: {ICE_HOVER}; }}

.body {{
    font-family: {FONT_UI};
    font-size: 14px;
    color: {WHITE_OFF};
}}
textview.body, textview.body text {{
    background: transparent;
    background-color: transparent;
    background-image: none;
    color: {WHITE_OFF};
    font-family: {FONT_UI};
    font-size: 14px;
    padding: 0;
    caret-color: transparent;
}}
.meta {{
    font-family: {FONT_MONO};
    font-size: 10px;
    color: {GREY_TERTIARY};
}}
.chip {{
    {chip}
    border: 1px solid {rgba_str(ACCENT['glow'], 0.30)};
    border-radius: 999px;
    padding: 3px 10px;
    font-family: {FONT_MONO};
    font-size: 10px;
    color: {GREY_LIGHT};
}}

entry.ask {{ {face_entry} font-family: {FONT_UI}; font-size: 14px;
             color: {WHITE_OFF}; caret-color: {ACCENT['glow']}; }}
entry.ask:focus {{ border-color: {ACCENT['edge']}; }}
entry.ask > text {{ background: transparent; color: {WHITE_OFF}; }}
entry.ask > text > placeholder {{ color: {GREY_TERTIARY}; }}

/* One bright thing per view (rule 3, and rule 4's "colour means
 * something"): the send control is the only lit object, and it goes
 * quiet the moment there is nothing to send. */
button.send {{
    {widget_face(radius="14px", padding="10px 18px",
                 seam=ACCENT['edge'], glow=False)}
    font-family: {FONT_UI};
    font-size: 13px;
    font-weight: 600;
    color: {WHITE_OFF};
}}
button.send:hover {{ border-color: {rgba_str(ACCENT['glow'], 0.80)}; }}
button.send:disabled {{
    border-color: {rgba_str(ICE_SEAM, 0.28)};
    color: {GREY_TERTIARY};
}}
button.quiet {{
    {widget_face(radius="12px", padding="6px 12px",
                 seam=rgba_str(ICE_SEAM, 0.40), glow=False)}
    font-family: {FONT_MONO};
    font-size: 10px;
    color: {GREY_LIGHT};
}}
button.quiet:hover {{ border-color: {rgba_str(ICE_FOCUS, 0.55)}; }}

.working {{
    font-family: {FONT_MONO};
    font-size: 11px;
    color: {ACCENT['glow']};
}}
.composer {{ padding: 10px 20px 16px 20px; }}
"""


EXTRA_CSS = _sheet()
assert_no_forbidden(EXTRA_CSS, "nyxus_brain.EXTRA_CSS")


# ════════════════════════════════════════════════════════════════════════
# ONE MESSAGE
# ════════════════════════════════════════════════════════════════════════

class Message(Gtk.Box):
    """A card carrying one turn. `you=True` swaps the seam and the label.

    The two variants differ by the two things rule 6 asks them to differ
    by and by nothing else — same material, same radius, same padding.
    """

    def __init__(self, who: str, text: str = "", you: bool = False) -> None:
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        self.add_css_class("card-you" if you else "card")
        self.set_halign(Gtk.Align.FILL)

        lbl = Gtk.Label(label=who, xalign=0.0)
        lbl.add_css_class("who")
        lbl.add_css_class("who-you" if you else "who-brain")
        self.append(lbl)

        # TextView, not Label: GTK4 selectable Labels do not copy (Ctrl+C
        # hits the composer, markup answers copy as empty). A read-only
        # view lets him drag-select a script and copy it like a terminal.
        self.body = Gtk.TextView()
        self.body.add_css_class("body")
        self.body.set_editable(False)
        self.body.set_cursor_visible(False)
        self.body.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.body.set_accepts_tab(False)
        self.body.set_left_margin(0)
        self.body.set_right_margin(0)
        self.body.get_buffer().set_text(text)
        self.append(self.body)

        self._sources = None
        self._raw = text
        self._copy_btn = None
        if not you:
            row = Gtk.Box(spacing=8)
            row.set_margin_top(8)
            btn = Gtk.Button(label="Copy")
            btn.add_css_class("quiet")
            btn.set_halign(Gtk.Align.START)
            btn.set_tooltip_text("Copy this answer (Ctrl+C)")
            btn.connect("clicked", self._copy)
            row.append(btn)
            self.append(row)
            self._copy_btn = btn

    # -- streaming ------------------------------------------------------
    def append_token(self, tok: str) -> None:
        """Plain text while it streams.

        ⚠ Markup is applied ONLY when the answer is finished. A half-typed
        `**bold` is unbalanced Pango, and `set_markup` on unbalanced markup
        raises and prints the error INSTEAD of the answer — which is a
        failure that only ever shows up mid-stream, i.e. never in a static
        check. Streaming plain and swapping once at the end cannot hit it.
        """
        self._raw += tok
        self.body.get_buffer().set_text(self._raw)

    def finish(self) -> None:
        # Keep the answer as the typed text so a fenced script copies as
        # a script, not as Pango markup.
        self.body.get_buffer().set_text(self._raw)

    def _copy(self, *_a) -> None:
        text = self._raw or ""
        try:
            self.get_display().get_clipboard().set(text)
        except Exception:
            return
        if self._copy_btn is not None:
            self._copy_btn.set_label("Copied")
            GLib.timeout_add(1200, self._copy_reset)

    def _copy_reset(self) -> bool:
        if self._copy_btn is not None:
            self._copy_btn.set_label("Copy")
        return False

    @property
    def raw(self) -> str:
        return self._raw

    # -- rule 7 · the source pills --------------------------------------
    def show_sources(self, passages, names, method: str,
                     kind: str = "new", turns: int = 0) -> None:
        if self._sources is not None:
            self.remove(self._sources)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        box.set_margin_top(10)

        line = Gtk.Label(xalign=0.0, wrap=True)
        line.add_css_class("meta")
        # ⚠ THE THREAD IS SHOWN, NOT ASSUMED (TRK-3801). The resolver is
        # deliberately generous — it would rather read a short new question
        # as a follow-up than lose a real one — and a person who cannot see
        # which way it went has no way to tell a good answer from one that
        # silently inherited the wrong subject. Same argument as round 1
        # printing `lexical` vs `lexical+embedding`.
        thread = {"new": "new question",
                  "followup": "follow-up · read with the %d turn%s above",
                  "correction": "correction · re-read against the %d turn%s above"}
        t = thread.get(kind, "new question")
        if "%d" in t:
            t = t % (turns, "" if turns == 1 else "s")
        line.set_text("%s · grounded in %d passage%s (%s) · live facts: %s"
                      % (t, len(passages), "" if len(passages) == 1 else "s",
                         method, ", ".join(names) or "none"))
        box.append(line)

        if passages:
            flow = Gtk.FlowBox(selection_mode=Gtk.SelectionMode.NONE,
                               max_children_per_line=4, row_spacing=6,
                               column_spacing=6, homogeneous=False)
            for p in passages:
                chip = Gtk.Label(label="%s:%d" % (p["source"], p["line"]))
                chip.add_css_class("chip")
                chip.set_ellipsize(3)       # Pango.EllipsizeMode.END
                chip.set_max_width_chars(34)
                chip.set_tooltip_text(
                    (p["heading"] or p["source"]) + "\n\n" + p["text"][:600])
                flow.append(chip)
            box.append(flow)

        self.append(box)
        self._sources = box


# ════════════════════════════════════════════════════════════════════════
# THE WINDOW
# ════════════════════════════════════════════════════════════════════════

GREETING = (
    "Ask me about this machine the way you actually talk. "
    "Miss a word, trail off, say \"the eq\" or \"that thing on the bar\" "
    "— I will still try to get it.\n\n"
    "I can walk you through doing things on THIS desktop, and write short "
    "code for this stack (Python, GTK, Hyprland, QML). I cannot press the "
    "keys for you.\n\n"
    "Sharp (14B) is better at messy chat and code. Fast (7B) answers quicker. "
    "I will tap you if something is worth a warning, the way a car does "
    "for oil and tires. Nothing you type leaves this laptop."
)


class BrainWindow(Adw.ApplicationWindow):

    def __init__(self, app: Adw.Application) -> None:
        super().__init__(application=app, title="Nyxus Brain")
        self.set_default_size(920, 680)
        self.set_modal(False)
        self.set_resizable(True)
        try:
            self.set_focus_on_click(True)
        except Exception:
            pass
        self.connect("map", self._on_map)
        self.brain = None
        self._busy = False
        self._stop = False
        self._last_brain_raw = ""

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
        root.append(head_rule())

        # ── head ───────────────────────────────────────────────────────
        head = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        head.add_css_class("brain-head")
        names = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        title = Gtk.Label(label="Brain", xalign=0.0)
        title.add_css_class("brain-title")
        names.append(title)
        self.status = Gtk.Label(label="waking up…", xalign=0.0)
        self.status.add_css_class("brain-status")
        self.status.set_ellipsize(3)
        names.append(self.status)
        names.set_hexpand(True)
        head.append(names)

        # ⚠ THE WAY OUT OF A THREAD (TRK-3801). The follow-up resolver errs
        # towards continuity, which is only safe if changing the subject is
        # one click. Without this the only way to stop a stale thread
        # colouring a new question is to close the app.
        self.newtopic_btn = Gtk.Button(label="New topic")
        self.newtopic_btn.add_css_class("quiet")
        self.newtopic_btn.set_valign(Gtk.Align.CENTER)
        self.newtopic_btn.set_tooltip_text(
            "Forget the conversation so far. The next question is read on "
            "its own, not as a follow-up. What is on screen stays.")
        self.newtopic_btn.connect("clicked", self._on_new_topic)
        head.append(self.newtopic_btn)

        self.reindex_btn = Gtk.Button(label="Re-read docs")
        self.reindex_btn.add_css_class("quiet")
        self.reindex_btn.set_valign(Gtk.Align.CENTER)
        self.reindex_btn.set_tooltip_text(
            "Rebuild the index over ~/nyxus-brain-corpus. Only needed if the "
            "documents changed while Brain was open.")
        self.reindex_btn.connect("clicked", self._on_reindex)
        head.append(self.reindex_btn)

        self.model_dd = Gtk.DropDown.new_from_strings(
            ["Sharp · 14B", "Fast · 7B"])
        self.model_dd.set_valign(Gtk.Align.CENTER)
        self.model_dd.set_tooltip_text(
            "Sharp is qwen2.5:14b — better at messy talk and code, slower "
            "on this 8 GB GPU. Fast is qwen2.5:7b — quicker, a bit dumber.")
        want = pref("brain", "model", "qwen2.5:14b")
        self.model_dd.set_selected(1 if want == "qwen2.5:7b" else 0)
        self.model_dd.connect("notify::selected", self._on_model)
        head.append(self.model_dd)
        # The CSD headerbar is a thin strip; people grab THIS "Brain" row.
        # WindowHandle makes empty space in it drag the window (buttons
        # still click). Without it the window looks stuck.
        handle = Gtk.WindowHandle()
        handle.set_child(head)
        root.append(handle)

        # ── the deck ───────────────────────────────────────────────────
        self.thread_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                  spacing=12)
        self.thread_box.set_margin_start(16)
        self.thread_box.set_margin_end(16)
        self.thread_box.set_margin_top(16)
        self.thread_box.set_margin_bottom(16)

        self.scroll = Gtk.ScrolledWindow()
        self.scroll.add_css_class("deck")
        self.scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self.scroll.set_child(self.thread_box)
        self.scroll.set_vexpand(True)
        self.scroll.set_margin_start(16)
        self.scroll.set_margin_end(16)
        wrap = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        wrap.append(self.scroll)
        wrap.set_vexpand(True)
        root.append(wrap)

        hello = Message("BRAIN", GREETING)
        hello.finish()
        self.thread_box.append(hello)

        # ── composer ───────────────────────────────────────────────────
        comp = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        comp.add_css_class("composer")
        self.entry = Gtk.Entry()
        self.entry.add_css_class("ask")
        self.entry.set_placeholder_text(
            "Talk like you normally do — miss a word, I’ll still try…")
        self.entry.set_hexpand(True)
        self.entry.connect("activate", lambda *_a: self._send())
        comp.append(self.entry)

        self.send_btn = Gtk.Button(label="Ask")
        self.send_btn.add_css_class("send")
        self.send_btn.connect("clicked", lambda *_a: self._send())
        comp.append(self.send_btn)

        self.working = Gtk.Label(label="", xalign=0.0)
        self.working.add_css_class("working")

        foot = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        foot.append(comp)
        root.append(foot)

        # ── THE WINDOW HAD NO TITLE BAR AND THEREFORE NO WAY OUT ─────────
        # `Adw.ApplicationWindow.set_content()` REPLACES the titlebar; it
        # does not sit under one the way `Gtk.ApplicationWindow` does. So
        # calling it with a bare box — which this did — mapped a window with
        # no header, no window controls and no drag handle: with the app
        # floating there was no visible way to close or move it, and the
        # "Brain" masthead below is an app heading, not chrome.
        # The fix is the route every other Adw window here already takes
        # (Files 4992, Help 989, Battery 831): an Adw.ToolbarView whose top
        # bar is an Adw.HeaderBar. The bar takes its label from the window
        # title set in __init__ ("Nyxus Brain"), so there is no second
        # spelling of the name to drift.
        shell = Adw.ToolbarView()
        shell.add_top_bar(Adw.HeaderBar())
        shell.set_content(root)
        self.set_content(shell)
        self._set_busy(True, "loading the corpus…")
        threading.Thread(target=self._boot, daemon=True).start()

        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", self._on_key)
        self.add_controller(keys)

    # -- lifecycle ------------------------------------------------------
    def _boot(self) -> None:
        def say(msg: str) -> None:
            GLib.idle_add(self.status.set_text, msg)
        want = pref("brain", "model", "qwen2.5:14b")
        many = pref("brain", "passages", CORE.TOP_K)
        try:
            brain = CORE.Brain(model=want, top_k=int(many), progress=say)
        except Exception as e:                          # never a blank window
            GLib.idle_add(self.status.set_text, "Brain failed to start: %s" % e)
            GLib.idle_add(self._set_busy, False, "")
            return
        self.brain = brain
        GLib.idle_add(self.status.set_text, brain.status())
        GLib.idle_add(self._set_busy, False, "")
        GLib.idle_add(self.entry.grab_focus)
        GLib.idle_add(self._arm_watch)

    def _on_model(self, dd, *_a) -> None:
        names = ("qwen2.5:14b", "qwen2.5:7b")
        idx = dd.get_selected()
        if not (0 <= idx < len(names)):
            return
        name = names[idx]
        cur = load_prefs("brain")
        cur["model"] = name
        save_prefs("brain", cur)
        if self.brain is not None:
            self.brain.model = CORE.pick_model(name) or name
            self.status.set_text(self.brain.status())

    def _on_new_topic(self, *_a) -> None:
        if self._busy or self.brain is None:
            return
        if not len(self.brain.convo):
            return
        n = len(self.brain.convo)
        self.brain.new_topic()
        rule = Message("BRAIN", "New topic. I have forgotten the %d turn%s "
                                "before this; what is on screen stays."
                       % (n, "" if n == 1 else "s"))
        rule.finish()
        self.thread_box.append(rule)
        GLib.idle_add(self._scroll_down)

    def _on_reindex(self, *_a) -> None:
        if self._busy:
            return
        self._set_busy(True, "re-reading the documents…")

        def work() -> None:
            try:
                idx = CORE.load_index(
                    lambda m: GLib.idle_add(self.status.set_text, m),
                    force=True)
                if idx and self.brain:
                    self.brain.index = idx
                    self.brain.retriever = CORE.Retriever(idx)
            except Exception as e:
                GLib.idle_add(self.status.set_text, "re-read failed: %s" % e)
            if self.brain:
                GLib.idle_add(self.status.set_text, self.brain.status())
            GLib.idle_add(self._set_busy, False, "")

        threading.Thread(target=work, daemon=True).start()

    def _on_map(self, *_a) -> None:
        try:
            self.unmaximize()
        except Exception:
            pass
        try:
            self.unfullscreen()
        except Exception:
            pass

    def _on_key(self, _c, keyval, _code, state) -> bool:
        if keyval == Gdk.KEY_Escape and self._busy:
            self._stop = True
            return True
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        if ctrl and keyval in (Gdk.KEY_c, Gdk.KEY_C):
            # Composer empty → copy the last Brain answer, not nothing.
            try:
                bounds = self.entry.get_selection_bounds()
            except Exception:
                bounds = ()
            if bounds:
                if len(bounds) == 3:
                    ok, start, end = bounds
                else:
                    start, end = bounds[0], bounds[1]
                    ok = True
                if ok and end > start:
                    return False
            if self._last_brain_raw:
                try:
                    self.get_display().get_clipboard().set(self._last_brain_raw)
                except Exception:
                    return False
                return True
        return False

    def _set_busy(self, busy: bool, note: str) -> None:
        self._busy = busy
        self.entry.set_sensitive(not busy)
        self.send_btn.set_sensitive(not busy)
        self.reindex_btn.set_sensitive(not busy)
        self.newtopic_btn.set_sensitive(not busy)
        self.send_btn.set_label("Thinking…" if busy else "Ask")
        self.working.set_text(note)

    def _scroll_down(self) -> bool:
        adj = self.scroll.get_vadjustment()
        adj.set_value(adj.get_upper() - adj.get_page_size())
        return False

    # -- car-like watch -------------------------------------------------
    # Core owns the sensors, the thresholds and the cooldown. This is
    # only the poll and the way it reaches the person in this window.
    def _arm_watch(self) -> bool:
        GLib.timeout_add_seconds(8, self._watch_once)
        GLib.timeout_add_seconds(CORE.WATCH_INTERVAL, self._watch_tick)
        return False

    def _watch_once(self) -> bool:
        self._watch_tick()
        return False

    def _watch_tick(self) -> bool:
        if self.brain is None:
            return True

        def work() -> None:
            try:
                alerts = CORE.watch_cycle(notify=True, persist=True)
            except Exception as e:
                log.warning("watch: %s", e)
                return
            if alerts:
                GLib.idle_add(self._show_alerts, alerts)

        threading.Thread(target=work, daemon=True).start()
        return True

    def _show_alerts(self, alerts) -> bool:
        if not alerts:
            return False
        if self.brain is not None:
            self.brain.note_watch(alerts)
        # In-window: nyxus_toast if it imported, else a Brain card. The
        # desktop notification already left from watch_cycle.
        toasted = False
        try:
            from nyxus_toast import attach_toaster, toast as _toast
            attach_toaster(self)
            for a in alerts[:CORE.MAX_ALERTS_PER_CYCLE]:
                tone = "danger" if a.get("level") == "fail" else "warn"
                _toast(self, "%s — %s" % (a.get("title", "Alert"),
                                          (a.get("body") or "")[:140]),
                       tone=tone, timeout=8)
            toasted = True
        except Exception as e:
            log.warning("brain toast: %s", e)
        lines = ["⚠ %s: %s" % (a.get("title", "Alert"), a.get("body", ""))
                 for a in alerts[:3]]
        if not toasted:
            card = Message("BRAIN", "\n".join(lines))
            card.finish()
            self.thread_box.append(card)
            GLib.idle_add(self._scroll_down)
        try:
            self.status.set_text(" · ".join(a.get("title", "") for a in alerts
                                            if a.get("title"))[:120])
        except Exception:
            pass
        return False

    # -- the one thing this app does ------------------------------------
    def _send(self) -> None:
        if self._busy:
            return
        q = self.entry.get_text().strip()
        if not q:
            return
        self.entry.set_text("")

        mine = Message("YOU", q, you=True)
        mine.finish()
        self.thread_box.append(mine)

        reply = Message("BRAIN", "")
        self.thread_box.append(reply)
        GLib.idle_add(self._scroll_down)

        self._stop = False
        self._set_busy(True, "reading the docs and the machine…")

        def on_token(tok: str) -> None:
            GLib.idle_add(reply.append_token, tok)
            GLib.idle_add(self._scroll_down)

        def on_context(passages, names, method, kind="new", turns=0) -> None:
            GLib.idle_add(reply.show_sources, passages, names, method,
                          kind, turns)
            GLib.idle_add(self.working.set_text,
                          "%d passages, %s" % (len(passages), method))
            GLib.idle_add(self._scroll_down)

        def work() -> None:
            err = None
            try:
                err = self.brain.answer(q, on_token, on_context,
                                        lambda: self._stop)
            except Exception as e:                      # never a dead window
                err = "something went wrong: %s" % e
            if err:
                GLib.idle_add(reply.append_token,
                              ("\n\n" if reply.raw else "") + err)
            elif self.brain:
                self.brain.remember(q, reply.raw)
            GLib.idle_add(reply.finish)
            GLib.idle_add(self._set_busy, False, "")
            GLib.idle_add(self._scroll_down)
            self._last_brain_raw = reply.raw
            # Do not steal focus back to the composer — that is why Ctrl+C
            # copied nothing (the entry was empty and had the focus).

        if self.brain is None:
            reply.append_token("Brain is still loading the corpus — one moment.")
            reply.finish()
            self._set_busy(False, "")
            return
        threading.Thread(target=work, daemon=True).start()


class BrainApp(Adw.Application):

    def __init__(self, opening_question: str = "") -> None:
        super().__init__(application_id="io.nyxus.Brain")
        self._win = None
        # ⚠ THE SEAM BETWEEN THE TWO HALVES (TRK-3802). A Sentry alert's
        # button lands here: the notification says WHAT happened, and this
        # opens the chat box with the question already asked so the person
        # never has to retype what the machine just told them. It is the
        # difference between an alert and an assistant.
        self._opening = opening_question

    def do_activate(self) -> None:
        if self._win is not None:
            self._win.present()
            return
        win = BrainWindow(self)
        apply_glass(win, EXTRA_CSS)
        try:
            from nyxus_toast import attach_toaster
            attach_toaster(win)
        except Exception as e:
            log.warning("attach_toaster: %s", e)
        try:
            from nyxus_chrome import install_chrome
            install_chrome(win, page_key="brain")
        except Exception as e:
            log.warning("install_chrome: %s", e)    # chrome is polish
        # apply_glass is USER+1; install_chrome is USER and would flatten
        # this sheet, so install_hud_css re-lays it one rung above chrome.
        # Same order Media (TRK-937), Files (TRK-939) and Help settled on.
        install_hud_css(EXTRA_CSS)
        self._win = win
        win.present()
        if self._opening:
            q, self._opening = self._opening, ""
            # Wait for the corpus, then ask exactly as the Ask button does.
            def go() -> bool:
                if win.brain is None or win._busy:
                    return True
                win.entry.set_text(q)
                win._send()
                return False
            GLib.timeout_add(400, go)


def main(argv) -> int:
    args = [a for a in argv[1:] if a]
    # The headless faces are the SAME code the window runs, not a second
    # implementation — they hand straight to nyxus_brain_core.
    if args and args[0] in ("--ask", "--reindex", "--facts", "--selftest",
                            "--watch"):
        return CORE.main(args)
    if args and args[0] == "--chat":
        return CORE.main(args)
    if args and args[0] in ("-h", "--help"):
        print("nyxus-brain                       the chat box")
        print("nyxus-brain --ask QUESTION        one answer on stdout")
        print("nyxus-brain --ask-window QUESTION open the window and ask it")
        print("nyxus-brain --chat                a multi-turn terminal thread")
        print("nyxus-brain --reindex             rebuild the corpus index")
        print("nyxus-brain --facts NAME...       print one live-fact gatherer")
        print("nyxus-brain --watch [--dry-run]   one car-like watch cycle")
        return 0
    opening = ""
    if args and args[0] == "--ask-window":
        opening = " ".join(args[1:]).strip()
    return BrainApp(opening).run([argv[0]])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
