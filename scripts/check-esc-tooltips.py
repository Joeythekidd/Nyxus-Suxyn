#!/usr/bin/env python3
"""check-esc-tooltips.py -- master-esc-tooltips static check (Q-039c).

Two rules, both from the master list (Phase 2):
  1. ESC      every popup / sheet / modal / dialog / picker / menu file must handle Escape
              (Keys.onEscapePressed, Qt.Key_Escape, Shortcut "Esc", closePolicy, or it is
              built on AppSheet/ContextMenu/FieldMenu which do).
  2. TOOLTIP  every ICON-ONLY control (an item with a TapHandler/MouseArea whose only content
              is an icon / symbol glyph and no word) must carry a tooltip: KitTip, ToolTip,
              SetTooltip, a `tip:` property, or Accessible.name.
              SetButton / AppGhost / Ghost with an `icon:` get a name from SetButton._tipText; one with a
              symbol-only label ("+", "x") must set `tip:` (a symbol is ambiguous: a keypad key is not "Add").
Files in PENDING belong to lanes that were in flight when this check was written; they are
reported as follow-ups and do not fail the check. Remove a file from PENDING once fixed.
Exit 0 = clean, 1 = violations.
"""
import re, sys, pathlib

ROOT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parent.parent)
PENDING = {  # follow-ups: lanes Q-017 Files, Q-019 Photos, Q-020 Notes/Calendar, Q-039a, Q-039b, Q-018 Media, Q-021 Store, Q-022 Terminal/Browser
}
PENDING_PREFIX = ("Files", "Photos", "Notes", "Note", "Cal", "Mail", "TextEditor", "Reader", "Sysmon",
                  "Hardware", "Vitals", "Clipboard", "Help", "Media", "Store", "Terminal", "Browser",
                  "Viewer")  # Viewer is the Photos viewer
ESC_NAME = re.compile(r"(Sheet|Modal|Dialog|Picker|Popup|Menu)", re.I)
ESC_BODY = re.compile(r"\b(PopupWindow|Popup)\s*\{")
ESC_OK = re.compile(r"Keys\.onEscapePressed|Key_Escape|\"Esc(ape)?\"|closePolicy|AppSheet\s*\{|ContextMenu\s*\{|FieldMenu\s*\{|PolkitSheet\s*\{")
TIP_OK = re.compile(r"KitTip|ToolTip|SetTooltip|\btip\s*:|Accessible\.name")
ICON_ITEM = re.compile(r"\b(NyxIcon|GlyphIcon|SetGlyph|OsdGlyph|MediaGlyph|ChipGlyph)\s*\{")
TAP = re.compile(r"\b(TapHandler|MouseArea)\s*\{")
SYMS = set("×✕✖+−-⌕⟳↻⋯…⚙‹›«»✓✔⎘⧉⌫⏎↩↪▶⏸⏹⏵⏭⏮↑↓←→▲▼◀▷")
TEXT = re.compile(r"\btext\s*:\s*\"([^\"]*)\"")
# symbols that are decorative separators / chevrons in rows, not buttons
SKIP_SYMS = set("›⌄—:-")
TABLE = None


def blocks(src):
    """yield (start, end) of every `Type {` object block, innermost-aware via a brace stack."""
    st, out = [], []
    for m in re.finditer(r"[{}]", src):
        if m.group() == "{":
            pre = src[max(0, m.start() - 80):m.start()]
            t = re.search(r"([A-Z]\w*(?:\.\w+)*)\s*$", pre)
            st.append((m.start(), t.group(1) if t else None))
        elif st:
            s, t = st.pop()
            if t:
                out.append((s, m.end(), t))
    return out


def own_text(src, s, e, kids):
    """source of a block with its child blocks removed (only direct content)."""
    cuts = sorted((a, b) for a, b, _ in kids if s < a and b < e)
    res, pos = [], s
    for a, b in cuts:
        if a >= pos:
            res.append(src[pos:a]); pos = b
    res.append(src[pos:e])
    return "".join(res)


def main():
    bad, pend = [], []
    for f in sorted(ROOT.glob("*.qml")):
        n = f.name
        if n.startswith("Lock") or n.startswith("Greeter"):
            continue   # lock screen / greeter are never read by build agents
        src = f.read_text()
        pending = n.startswith(PENDING_PREFIX) or n in PENDING
        sink = pend if pending else bad
        # 1 ESC
        if (ESC_NAME.search(n) or ESC_BODY.search(src)) and not ESC_OK.search(src):
            if not re.search(r"pragma Singleton", src):
                sink.append(f"{n}: popup/sheet/menu without any Escape handling")
        # 2 TOOLTIP -- custom icon-only tap targets
        bl = blocks(src)
        for s, e, t in bl:
            if t in ("TapHandler", "MouseArea", "Text", "Item", "Rectangle", "SetButton", "AppGhost", "Ghost") and t not in ("Item", "Rectangle"):
                continue
            body = src[s:e]
            if not TAP.search(body):
                continue
            kids = [k for k in bl if k[0] > s and k[1] <= e and (k[0], k[1]) != (s, e)]
            # the control must own the tap handler directly (not via a nested control)
            direct = own_text(src, s, e, kids)
            if not re.search(r"\b(TapHandler|MouseArea)\b", direct):
                continue
            # nested controls with their own tap -> let the inner one be judged
            inner_ctl = [k for k in kids if k[2] in ("Rectangle", "Item") and TAP.search(src[k[0]:k[1]])]
            if inner_ctl:
                continue
            texts = [x for x in TEXT.findall(body)]
            has_icon = bool(ICON_ITEM.search(body))
            dyn = re.search(r"\b(text|title|label|sub)\s*:\s*[^\"\s{]", re.sub(r"KitTip\s*\{[^}]*\}", "", body)) \
                or re.search(r"\bproperty string (title|label|sub|text)\b", body)
            only_disc = ICON_ITEM.search(body) and all(
                re.match(r"chev|caret|dot|drag|grip", x) for x in re.findall(r"\bname\s*:\s*(?:[^\"\n]*\?\s*)?\"(\w*)\"", body))
            if dyn or only_disc:
                continue
            word = any(re.search(r"[A-Za-z0-9]{2,}", x) for x in texts) or "qsTr(" in re.sub(r"KitTip[^}]*", "", body)
            symonly = [x for x in texts if x.strip() and all((c in SYMS or c.isspace()) for c in x)]
            sym_btn = [x for x in symonly if not set(x.strip()) <= SKIP_SYMS]
            if word:
                continue
            if not (has_icon or sym_btn):
                continue
            if TIP_OK.search(body):
                continue
            line = src.count("\n", 0, s) + 1
            sink.append(f"{n}:{line}: icon-only control ({t}) with no tooltip (KitTip / tip: / Accessible.name)")
        # SetButton family: a symbol-only label ("+", "x", ...) is not a word -> needs tip:
        for m in re.finditer(r"\b(SetButton|AppGhost|Ghost)\s*\{[^\n]*", src):
            ln = m.group(0)
            t = re.search(r"\b(?:mark|text)\s*:\s*\"([^\"]+)\"", ln)
            if t and t.group(1).strip() and all(c in SYMS for c in t.group(1).strip()) and not re.search(r"\btip\s*:", ln):
                line = src.count("\n", 0, m.start()) + 1
                sink.append(f"{n}:{line}: symbol button \"{t.group(1)}\" has no tip:")
    for p in pend:
        print("  follow-up (lane in flight): " + p)
    for b in bad:
        print("FAIL  " + b)
    print(f"check-esc-tooltips: {len(bad)} violation(s), {len(pend)} follow-up(s) in in-flight lanes")
    return 1 if bad else 0


sys.exit(main())
