#!/usr/bin/env python3
"""Print backend for the shared Print sheet (appkit/PrintSheet.qml).

Every command prints ONE JSON object on stdout. Nothing here waits on a keyboard.

  printers            every CUPS destination (state, default, accepting) + the last choices made
  caps <printer>      what that printer offers: paper sizes, colour model, two-sided
  render <spec-json>  make the printable file for a document (text / note / calendar -> PDF at the chosen
                      paper size), count its pages and draw page N as a small preview sheet (PNG)
  print <spec-json>   run `lp` with the options the sheet chose ("dry": true only reports the command)

The spec is the same for render and print:
  { "src": {kind: file|text|note|calendar|photos, path|text|blocks|paths|...}, "printer", "copies", "range",
    "orient": auto|portrait|landscape, "paper": "<PPD/IPP size name>", "colour": colour|grey,
    "sides": one|long|short, "fit": true, "page": N, "dry": false, "layout": full|8x10|5x7|4x6|3.5x5|wallet|contact }

Photos (kind "photos", one picture or many): "layout" is the photo size. A size puts as many prints of that size
on each sheet as fit (turned to fill the sheet best), with faint cut lines; "full" is one picture a page; "contact"
is a contact sheet (small pictures with their names). "fit" true shows the whole picture in its frame, false
fills the frame (the edges are trimmed). Pictures are turned upright from their EXIF first.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import textwrap
import time
from pathlib import Path

HOME = Path.home()
STATE = HOME / ".config/nyxus/print.json"
SPOOL = Path(os.environ.get("XDG_RUNTIME_DIR") or (HOME / ".cache")) / "nyxus-print"
IMG_EXT = {".png", ".jpg", ".jpeg", ".gif", ".bmp", ".webp", ".tif", ".tiff", ".heic", ".avif"}
TXT_EXT = {".txt", ".text", ".md", ".markdown", ".log", ".csv", ".json", ".ini", ".conf", ".cfg", ".yml", ".yaml",
           ".xml", ".html", ".htm", ".py", ".js", ".qml", ".sh", ".c", ".h", ".cpp", ".rs", ".go", ".java", ".css",
           ".toml", ".tsv", ".rst", ".tex", ".sql", ".lua", ".rb", ".php", ".service", ".desktop"}
CODE_EXT = TXT_EXT - {".txt", ".text", ".md", ".markdown", ".rst", ".tex"}


def out(o: dict) -> None:
    print(json.dumps(o), flush=True)


def run(cmd: list[str], timeout: int = 30) -> tuple[int, str, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL, errors="replace")
        return r.returncode, r.stdout or "", r.stderr or ""
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:  # noqa: BLE001
        return 1, "", str(e)


# ── printers ────────────────────────────────────────────────────────────────────────────────────

def _cups_words(err: str) -> str:
    low = (err or "").lower()
    if "unable to connect" in low or "bad file descriptor" in low or "connection refused" in low or "scheduler" in low:
        return "The print service is not running."
    if "forbidden" in low or "not authorized" in low:
        return "You are not allowed to print on this printer."
    return ""


def cmd_printers() -> None:
    if not shutil.which("lp") or not shutil.which("lpstat"):
        return out({"ok": True, "printers": [], "default": "", "state": "missing",
                    "message": "Printing is not set up on this computer."})
    rc, o, e = run(["lpstat", "-d"], 10)
    default = ""
    m = re.search(r"destination:\s*(\S+)", o)
    if m:
        default = m.group(1)
    elif rc != 0:
        w = _cups_words(e)
        if w:
            return out({"ok": True, "printers": [], "default": "", "state": "service", "message": w})
    rc, o, e = run(["lpstat", "-l", "-p"], 10)
    if rc != 0 and not o.strip():
        w = _cups_words(e)
        if w:
            return out({"ok": True, "printers": [], "default": "", "state": "service", "message": w})
        return out({"ok": True, "printers": [], "default": "", "state": "none",
                    "message": "No printer is installed on this computer."})
    rc2, a, _e2 = run(["lpstat", "-a"], 10)
    accepting = {}
    for ln in a.splitlines():
        p = ln.split()
        if p:
            accepting[p[0]] = "not accepting" not in ln
    printers: list[dict] = []
    cur: dict | None = None
    for ln in o.splitlines():
        m = re.match(r"printer (\S+) (.*)", ln)
        if m:
            rest = m.group(2)
            low = rest.lower()
            if "disabled" in low:
                st = "paused"
            elif "now printing" in low:
                st = "busy"
            elif "idle" in low:
                st = "ready"
            else:
                st = "ready"
            cur = {"name": m.group(1), "desc": "", "where": "", "state": st,
                   "accepting": accepting.get(m.group(1), True), "default": m.group(1) == default}
            printers.append(cur)
            continue
        if cur is not None:
            s = ln.strip()
            if s.startswith("Description:"):
                cur["desc"] = s.split(":", 1)[1].strip()
            elif s.startswith("Location:"):
                cur["where"] = s.split(":", 1)[1].strip()
    for p in printers:
        if not p["desc"]:
            p["desc"] = p["name"].replace("_", " ")
    if not printers:
        return out({"ok": True, "printers": [], "default": "", "state": "none",
                    "message": "No printer is installed on this computer."})
    out({"ok": True, "printers": printers, "default": default or printers[0]["name"], "state": "ok",
         "last": _load_state()})


PAPER_NAMES = {
    "letter": ("Letter", "8.5 × 11 in"), "legal": ("Legal", "8.5 × 14 in"), "a4": ("A4", "210 × 297 mm"),
    "a5": ("A5", "148 × 210 mm"), "a6": ("A6", "105 × 148 mm"), "a3": ("A3", "297 × 420 mm"),
    "executive": ("Executive", "7.25 × 10.5 in"), "statement": ("Statement", "5.5 × 8.5 in"),
    "isob5": ("B5", "176 × 250 mm"), "b5": ("B5", "176 × 250 mm"), "tabloid": ("Tabloid", "11 × 17 in"),
    "postcard": ("Postcard", "100 × 148 mm"), "env10": ("Envelope #10", "4.1 × 9.5 in"),
    "envdl": ("Envelope DL", "110 × 220 mm"), "envc5": ("Envelope C5", "162 × 229 mm"),
    "envc6": ("Envelope C6", "114 × 162 mm"), "envmonarch": ("Envelope Monarch", "3.9 × 7.5 in"),
}
PAPER_ORDER = ["letter", "a4", "legal", "a5", "executive", "statement", "a3", "tabloid", "a6", "isob5", "b5"]


def paper_label(name: str) -> tuple[str, str]:
    k = name.lower()
    if k in PAPER_NAMES:
        return PAPER_NAMES[k]
    m = re.match(r"^(?:\w+_)?([a-z0-9\-]+?)_(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)(in|mm)$", k)
    if m:
        base = m.group(1)
        for key in (base, base.replace("-", "")):
            if key in PAPER_NAMES:
                return PAPER_NAMES[key]
        return (base.upper(), "%s × %s %s" % (m.group(2), m.group(3), m.group(4)))
    m = re.match(r"^(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)(in|mm)?$", k)
    if m:
        return ("%s × %s %s" % (m.group(1), m.group(2), m.group(3) or "in"), "")
    return (name, "")


def paper_points(name: str) -> tuple[float, float]:
    """(width, height) in PostScript points for a paper-size name; Letter when it cannot be told."""
    k = name.lower()
    table = {"letter": (612, 792), "legal": (612, 1008), "a4": (595.28, 841.89), "a5": (419.53, 595.28),
             "a6": (297.64, 419.53), "a3": (841.89, 1190.55), "executive": (522, 756), "statement": (396, 612),
             "isob5": (498.9, 708.66), "b5": (498.9, 708.66), "tabloid": (792, 1224), "postcard": (283.46, 419.53),
             "env10": (297, 684), "envdl": (311.81, 623.62), "envc5": (459.2, 649.13), "envc6": (323.15, 459.2),
             "envmonarch": (279, 540)}
    base = re.sub(r"\.borderless$", "", k)
    if base in table:
        return table[base]
    m = re.search(r"(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)(in|mm)?$", base)
    if m:
        w, h = float(m.group(1)), float(m.group(2))
        return (w / 25.4 * 72, h / 25.4 * 72) if m.group(3) == "mm" else (w * 72, h * 72)
    m = re.match(r"^\w+_([a-z0-9\-]+)_", base)
    if m and m.group(1).replace("-", "") in table:
        return table[m.group(1).replace("-", "")]
    return table["letter"]


def cmd_caps(printer: str) -> None:
    rc, o, e = run(["lpoptions", "-p", printer, "-l"], 15)
    if rc != 0 and not o.strip():
        return out({"ok": False, "error": _cups_words(e) or "That printer did not answer."})
    opts: dict[str, tuple[list[str], str]] = {}
    for ln in o.splitlines():
        m = re.match(r"^([^/:\s]+)(?:/[^:]*)?:\s*(.*)$", ln)
        if not m:
            continue
        vals, dflt = [], ""
        for v in m.group(2).split():
            if v.startswith("*"):
                v = v[1:]
                dflt = v
            vals.append(v)
        opts[m.group(1)] = (vals, dflt)
    paper_key = "PageSize" if "PageSize" in opts else ("media" if "media" in opts else "")
    sizes = []
    dflt_paper = ""
    if paper_key:
        vals, dflt_paper = opts[paper_key]
        seen = set()
        for v in vals:
            if v.lower().endswith(".borderless") or v.lower().startswith("custom") or v in seen:
                continue
            lab, sub = paper_label(v)
            if lab in seen:
                continue
            seen.add(lab)
            sizes.append({"value": v, "label": lab, "sub": sub})

        def rank(s: dict) -> int:
            k = s["value"].lower()
            for i, n in enumerate(PAPER_ORDER):
                if k == n or ("_%s_" % n) in k:
                    return i
            return 99
        sizes.sort(key=rank)
    # colour: PPD ColorModel, or IPP print-color-mode / ColorMode
    colour = {"key": "", "colour": "", "grey": ""}
    for key, cval, gval in (("ColorModel", ("RGB", "CMYK", "Color"), ("Gray", "Grayscale", "KGray", "Mono")),
                            ("print-color-mode", ("color",), ("monochrome",)),
                            ("ColorMode", ("Color", "Colour"), ("Mono", "Gray", "Grayscale"))):
        if key in opts:
            vals = opts[key][0]
            c = next((v for v in cval if v in vals), "")
            g = next((v for v in gval if v in vals), "")
            if c or g:
                colour = {"key": key, "colour": c, "grey": g}
                break
    # two-sided
    sides = {"key": "", "long": "", "short": "", "one": ""}
    if "Duplex" in opts:
        v = opts["Duplex"][0]
        sides = {"key": "Duplex", "one": "None" if "None" in v else "",
                 "long": "DuplexNoTumble" if "DuplexNoTumble" in v else "",
                 "short": "DuplexTumble" if "DuplexTumble" in v else ""}
    elif "sides" in opts:
        v = opts["sides"][0]
        sides = {"key": "sides", "one": "one-sided" if "one-sided" in v else "",
                 "long": "two-sided-long-edge" if "two-sided-long-edge" in v else "",
                 "short": "two-sided-short-edge" if "two-sided-short-edge" in v else ""}
    if not (sides["long"] or sides["short"]):
        sides = {"key": "", "long": "", "short": "", "one": ""}
    out({"ok": True, "printer": printer, "paper": sizes, "paperDefault": dflt_paper,
         "colourKey": colour["key"], "canColour": bool(colour["colour"]), "canGrey": bool(colour["grey"]),
         "duplex": bool(sides["key"]), "sides": sides, "colourVals": colour})


# ── remembered choices ──────────────────────────────────────────────────────────────────────────

def _load_state() -> dict:
    try:
        return json.loads(STATE.read_text())
    except Exception:  # noqa: BLE001
        return {}


def _save_state(d: dict) -> None:
    try:
        STATE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STATE.with_suffix(".tmp")
        tmp.write_text(json.dumps(d))
        os.replace(tmp, STATE)
    except Exception:  # noqa: BLE001  — remembering is a convenience; never block a print on it
        pass


# ── making the printable file ───────────────────────────────────────────────────────────────────

def _fonts():
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    out_ = {"sans": "Helvetica", "bold": "Helvetica-Bold", "mono": "Courier"}
    for tag, cands in (("sans", ["DejaVuSans.ttf", "NotoSans-Regular.ttf"]),
                       ("bold", ["DejaVuSans-Bold.ttf", "NotoSans-Bold.ttf"]),
                       ("mono", ["DejaVuSansMono.ttf", "NotoSansMono-Regular.ttf"])):
        for d in ("/usr/share/fonts/TTF", "/usr/share/fonts/noto", "/usr/share/fonts/dejavu"):
            for c in cands:
                p = Path(d) / c
                if p.exists():
                    try:
                        name = "nx-" + tag
                        pdfmetrics.registerFont(TTFont(name, str(p)))
                        out_[tag] = name
                        break
                    except Exception:  # noqa: BLE001
                        continue
            if out_[tag].startswith("nx-"):
                break
    try:
        from reportlab.pdfbase.pdfmetrics import registerFontFamily
        registerFontFamily(out_["sans"], normal=out_["sans"], bold=out_["bold"], italic=out_["sans"],
                           boldItalic=out_["bold"])
    except Exception:  # noqa: BLE001
        pass
    return out_


def _esc(s: str) -> str:
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _inline(s: str) -> str:
    s = _esc(s)
    s = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", s)
    s = re.sub(r"`([^`]+)`", r"<font face='Courier'>\1</font>", s)
    return s


def _page_geom(paper: str, orient: str, default_orient: str = "portrait"):
    w, h = paper_points(paper)
    o = default_orient if orient in ("", "auto") else orient
    if o == "landscape":
        w, h = max(w, h), min(w, h)
    else:
        w, h = min(w, h), max(w, h)
    return w, h


def _build_pdf(src: dict, paper: str, orient: str, dest: Path) -> int:
    from reportlab.lib import colors
    from reportlab.lib.styles import ParagraphStyle
    from reportlab.platypus import (Image, KeepTogether, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle,
                                    Preformatted)
    kind = src.get("kind")
    f = _fonts()
    default_orient = "portrait"
    if kind == "calendar" and src.get("mode") in ("week", "month"):
        default_orient = "landscape"
    w, h = _page_geom(paper, orient, default_orient)
    margin = 54 if w > 500 else 36
    title = src.get("title") or ""
    doc = SimpleDocTemplate(str(dest), pagesize=(w, h), leftMargin=margin, rightMargin=margin, topMargin=margin,
                            bottomMargin=margin, title=title or "Nyxus")
    avail_w = w - 2 * margin
    avail_h = h - 2 * margin
    base = ParagraphStyle("b", fontName=f["sans"], fontSize=11, leading=15, spaceAfter=2)
    h1 = ParagraphStyle("h1", parent=base, fontName=f["bold"], fontSize=20, leading=25, spaceAfter=10)
    h2 = ParagraphStyle("h2", parent=base, fontName=f["bold"], fontSize=15, leading=19, spaceBefore=8, spaceAfter=4)
    h3 = ParagraphStyle("h3", parent=base, fontName=f["bold"], fontSize=12.5, leading=16, spaceBefore=6)
    mono = ParagraphStyle("m", fontName=f["mono"], fontSize=8.5, leading=11)
    flow: list = []

    def text_flow(text: str, code: bool, markdown: bool) -> None:
        if code:
            cols = max(20, int(avail_w / (8.5 * 0.6)))
            lines = []
            for ln in text.expandtabs(4).split("\n"):
                lines.extend(textwrap.wrap(ln, cols, drop_whitespace=False, replace_whitespace=False) or [""])
            flow.append(Preformatted("\n".join(lines), mono))
            return
        for ln in text.split("\n"):
            if not ln.strip():
                flow.append(Spacer(1, 7))
                continue
            if markdown:
                m = re.match(r"^(#{1,6})\s+(.*)$", ln)
                if m:
                    flow.append(Paragraph(_inline(m.group(2)), {1: h1, 2: h2}.get(len(m.group(1)), h3)))
                    continue
                m = re.match(r"^(\s*)[-*+]\s+(.*)$", ln)
                if m:
                    ind = 12 + 12 * (len(m.group(1)) // 2)
                    st = ParagraphStyle("li", parent=base, leftIndent=ind + 10, bulletIndent=ind)
                    flow.append(Paragraph(_inline(m.group(2)), st, bulletText="•"))
                    continue
                m = re.match(r"^(\s*)(\d+)[.)]\s+(.*)$", ln)
                if m:
                    st = ParagraphStyle("ol", parent=base, leftIndent=26, bulletIndent=8)
                    flow.append(Paragraph(_inline(m.group(3)), st, bulletText=m.group(2) + "."))
                    continue
                flow.append(Paragraph(_inline(ln), base))
            else:
                flow.append(Paragraph(_esc(ln).replace("  ", "&nbsp; "), base))

    def add_image(path: str) -> None:
        try:
            from reportlab.lib.utils import ImageReader
            ir = ImageReader(path)
            iw, ih = ir.getSize()
            s = min(avail_w / iw, (avail_h * 0.6) / ih)
            flow.append(Spacer(1, 4))
            flow.append(Image(path, width=iw * s, height=ih * s))
            flow.append(Spacer(1, 6))
        except Exception:  # noqa: BLE001
            flow.append(Paragraph(_esc("[picture could not be read: %s]" % os.path.basename(path)), base))

    def struct_block(b: dict) -> None:
        """A note block already parsed by Notes (notes-io): heading, paragraph, list item, task, quote, code, rule, table."""
        from reportlab.platypus import HRFlowable
        t = b.get("t")
        if t == "gap":
            flow.append(Spacer(1, 5))
        elif t == "h":
            flow.append(Paragraph(_esc(b.get("text") or ""), {1: h1, 2: h2}.get(int(b.get("level") or 3), h3)))
        elif t == "p":
            flow.append(Paragraph(_esc(b.get("text") or ""), base))
        elif t == "li":
            ind = 12 + 14 * int(b.get("indent") or 0)
            st = ParagraphStyle("li", parent=base, leftIndent=ind + 12, bulletIndent=ind, bulletFontName=f["sans"])
            flow.append(Paragraph(_esc(b.get("text") or ""), st, bulletText=(str(b["num"]) + ".") if b.get("num") else "\u2022"))
        elif t == "task":
            ind = 12 + 14 * int(b.get("indent") or 0)
            st = ParagraphStyle("tk", parent=base, leftIndent=ind + 16, bulletIndent=ind, bulletFontName=f["sans"], bulletFontSize=12,
                                textColor=colors.HexColor("#777777") if b.get("done") else colors.black)
            body = _esc(b.get("text") or "")
            if b.get("done"):
                body = "<strike>" + body + "</strike>"
            if b.get("due"):
                body += "  <font color='#9a6a00' size='9'>due %s</font>" % _esc(str(b["due"]))
            flow.append(Paragraph(body, st, bulletText="\u2611" if b.get("done") else "\u2610"))
        elif t == "quote":
            st = ParagraphStyle("q", parent=base, leftIndent=14, textColor=colors.HexColor("#555555"), borderPadding=(0, 0, 0, 6))
            flow.append(Paragraph(_esc(b.get("text") or ""), st))
        elif t == "code":
            cols = max(20, int(avail_w / (8.5 * 0.6)))
            lines = []
            for ln in (b.get("text") or "").expandtabs(4).split("\n"):
                lines.extend(textwrap.wrap(ln, cols, drop_whitespace=False, replace_whitespace=False) or [""])
            flow.append(Preformatted("\n".join(lines), ParagraphStyle("cb", parent=mono, backColor=colors.HexColor("#f1f1f1"),
                                                                       borderPadding=4, spaceBefore=4, spaceAfter=6)))
        elif t == "hr":
            flow.append(Spacer(1, 4))
            flow.append(HRFlowable(width="100%", thickness=0.6, color=colors.HexColor("#999999")))
            flow.append(Spacer(1, 4))
        elif t == "table":
            head = [str(c) for c in (b.get("head") or [])]
            n = max(1, len(head))
            aligns = (list(b.get("align") or []) + ["left"] * n)[:n]
            ali = {"left": 0, "center": 1, "right": 2}
            cell = ParagraphStyle("tc", parent=base, fontSize=9.5, leading=12.5, spaceAfter=0)
            cellh = ParagraphStyle("th", parent=cell, fontName=f["bold"])

            def para(txt: str, i: int, header: bool) -> "Paragraph":
                st = ParagraphStyle("c%d%d" % (i, header), parent=cellh if header else cell, alignment=ali.get(aligns[i], 0))
                return Paragraph(_esc(txt).replace("\n", "<br/>"), st)
            rows = [[para(head[i], i, True) for i in range(n)]]
            for r in b.get("rows") or []:
                r = (list(r) + [""] * n)[:n]
                rows.append([para(str(r[i]), i, False) for i in range(n)])
            # column widths from the longest word and the longest cell, shared out over the page
            lens = [max([len(head[i])] + [len(str((r + [""] * n)[i])) for r in (b.get("rows") or [])] + [3]) for i in range(n)]
            tot = float(sum(min(max(l_, 4), 40) for l_ in lens))
            cw = [avail_w * min(max(l_, 4), 40) / tot for l_ in lens]
            tbl = Table(rows, colWidths=cw, repeatRows=1)
            style = [("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#b8b8c4")),
                     ("BACKGROUND", (0, 0), (-1, 0), colors.HexColor("#e6e3f2")),
                     ("VALIGN", (0, 0), (-1, -1), "TOP"),
                     ("LEFTPADDING", (0, 0), (-1, -1), 6), ("RIGHTPADDING", (0, 0), (-1, -1), 6),
                     ("TOPPADDING", (0, 0), (-1, -1), 4), ("BOTTOMPADDING", (0, 0), (-1, -1), 4)]
            for ri in range(2, len(rows), 2):
                style.append(("BACKGROUND", (0, ri), (-1, ri), colors.HexColor("#f6f5fa")))
            tbl.setStyle(TableStyle(style))
            flow.append(Spacer(1, 3))
            flow.append(tbl)
            flow.append(Spacer(1, 8))

    if kind == "file":
        p = Path(src["path"])
        ext = p.suffix.lower()
        try:
            text = p.read_text(errors="replace")
        except Exception:  # noqa: BLE001
            raise ValueError("That file could not be read.")
        if len(text) > 4_000_000:
            raise ValueError("That file is too large to print as text.")
        flow.append(Paragraph(_esc(p.name), ParagraphStyle("t", parent=h3, textColor=colors.HexColor("#555555"),
                                                            fontSize=9, spaceAfter=8)))
        text_flow(text, ext in CODE_EXT, ext in (".md", ".markdown"))
    elif kind == "text":
        if title:
            flow.append(Paragraph(_esc(title), h1))
        text_flow(src.get("text") or "", False, bool(src.get("markdown")))
    elif kind == "note":
        if title:
            flow.append(Paragraph(_esc(title), h1))
        for b in src.get("blocks") or []:
            t = b.get("t")
            if t == "image":
                add_image(b.get("path", ""))
            elif t in ("h", "p", "li", "task", "quote", "code", "hr", "table", "gap"):
                struct_block(b)
            else:
                text_flow(b.get("text") or "", False, True)
    elif kind == "calendar":
        _calendar_flow(src, flow, f, avail_w, avail_h, colors, ParagraphStyle, Paragraph, Table, TableStyle, Spacer,
                       KeepTogether, base, h1, h2)
    else:
        raise ValueError("That cannot be printed.")
    if not flow:
        flow.append(Paragraph(" ", base))
    doc.build(flow)
    rc, o, _e = run(["pdfinfo", str(dest)], 10)
    m = re.search(r"Pages:\s+(\d+)", o)
    return int(m.group(1)) if m else 1


def _calendar_flow(src, flow, f, aw, ah, colors, ParagraphStyle, Paragraph, Table, TableStyle, Spacer, KeepTogether,
                   base, h1, h2) -> None:
    mode = src.get("mode", "agenda")
    days = src.get("days") or []
    grey = colors.HexColor("#888888")
    small = ParagraphStyle("s", parent=base, fontSize=8.5, leading=10.5, spaceAfter=1)
    cell_h = ParagraphStyle("ch", parent=base, fontName=f["bold"], fontSize=9, leading=11)
    ev_style = ParagraphStyle("ev", parent=base, fontSize=8, leading=9.5, spaceAfter=1.5)
    flow.append(Paragraph(_esc(src.get("title") or "Calendar"), h1))

    def ev_par(e: dict, size_style) -> "Paragraph":
        t = (_esc(e.get("time") or "") + " ") if e.get("time") else ""
        w = (" <font color='#777777'>%s</font>" % _esc(e["where"])) if e.get("where") else ""
        return Paragraph("<b>%s</b>%s%s" % (t, _esc(e.get("title") or ""), w), size_style)

    if mode == "month":
        head = [Paragraph("<b>%s</b>" % _esc(n), small) for n in (src.get("weekdays") or [])]
        rows = [head] if head else []
        wk = []
        for d in days:
            cell = [Paragraph(("<font color='%s'>%s</font>" % ("#aaaaaa" if not d.get("inMonth", True) else "#000000",
                                                              _esc(str(d.get("label", ""))))), cell_h)]
            for e in (d.get("events") or [])[:5]:
                cell.append(ev_par(e, ev_style))
            more = len(d.get("events") or []) - 5
            if more > 0:
                cell.append(Paragraph("<font color='#777777'>+%d more</font>" % more, ev_style))
            wk.append(cell)
            if len(wk) == 7:
                rows.append(wk)
                wk = []
        if wk:
            rows.append(wk + [""] * (7 - len(wk)))
        nweeks = max(1, len(rows) - (1 if head else 0))
        rh = max(50, (ah - 70) / (nweeks + (0.4 if head else 0)))
        t = Table(rows, colWidths=[aw / 7] * 7, rowHeights=([18] if head else []) + [rh] * nweeks)
        t.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), 0.5, grey), ("VALIGN", (0, 0), (-1, -1), "TOP"),
                               ("LEFTPADDING", (0, 0), (-1, -1), 3), ("RIGHTPADDING", (0, 0), (-1, -1), 3),
                               ("TOPPADDING", (0, 0), (-1, -1), 2), ("BOTTOMPADDING", (0, 0), (-1, -1), 2)]))
        flow.append(t)
    elif mode == "week":
        n = max(1, len(days))
        cells = []
        for d in days:
            col = [Paragraph(_esc(str(d.get("label", ""))), cell_h), Spacer(1, 3)]
            for e in d.get("events") or []:
                col.append(ev_par(e, ev_style))
            cells.append(col)
        t = Table([cells], colWidths=[aw / n] * n, rowHeights=[ah - 70])
        t.setStyle(TableStyle([("GRID", (0, 0), (-1, -1), 0.5, grey), ("VALIGN", (0, 0), (-1, -1), "TOP"),
                               ("LEFTPADDING", (0, 0), (-1, -1), 4), ("RIGHTPADDING", (0, 0), (-1, -1), 4)]))
        flow.append(t)
    else:  # day / agenda: a list
        any_ev = False
        for d in days:
            evs = d.get("events") or []
            if mode == "agenda" and not evs:
                continue
            block = [Paragraph(_esc(str(d.get("label", ""))), h2)]
            if not evs:
                block.append(Paragraph("<font color='#777777'>Nothing planned.</font>", base))
            for e in evs:
                any_ev = True
                block.append(ev_par(e, base))
                if e.get("note"):
                    block.append(Paragraph("<font color='#777777'>%s</font>" % _esc(e["note"]), small))
            flow.append(KeepTogether(block))
        if mode == "agenda" and not any_ev:
            flow.append(Paragraph("<font color='#777777'>Nothing planned in this period.</font>", base))


# ── Photos: print sizes, several to a sheet, contact sheets ──────────────────────────────────────

PHOTO_SIZES = {"8x10": (8, 10), "5x7": (5, 7), "4x6": (4, 6), "3.5x5": (3.5, 5), "wallet": (2.5, 3.5)}
PHOTO_LAYOUTS = ("full",) + tuple(PHOTO_SIZES) + ("contact",)


def _photo_image(path: str, max_px: int):
    """the picture upright (EXIF), RGB, no bigger than max_px on its long edge; None when it cannot be read"""
    from PIL import Image, ImageOps
    im = None
    try:
        im = Image.open(path)
        im = ImageOps.exif_transpose(im)
        im.load()
    except Exception:  # noqa: BLE001
        im = None
    if im is None:
        # HEIC / AVIF / camera files: ImageMagick turns them into a JPEG in the spool first
        try:
            st = os.stat(path)
        except OSError:
            return None
        tmp = SPOOL / ("ph-%s.jpg" % hashlib.sha1(("%s|%s|%s" % (path, st.st_mtime, st.st_size)).encode()).hexdigest()[:16])
        if not tmp.exists():
            rc, _o, _e = run(["convert", path + "[0]", "-auto-orient", "-resize", "%dx%d>" % (max_px, max_px), str(tmp)], 60)
            if rc != 0 or not tmp.exists():
                return None
        try:
            im = Image.open(tmp)
            im.load()
        except Exception:  # noqa: BLE001
            return None
    if im.mode not in ("RGB", "L"):
        im = im.convert("RGB")
    if max(im.size) > max_px:
        im.thumbnail((max_px, max_px))
    return im


def _photo_cells(pw: float, ph: float, layout: str, margin: float = 18.0) -> list:
    """frames (x, y, w, h) in points, y from the bottom, for one sheet of pw × ph"""
    aw, ah = pw - 2 * margin, ph - 2 * margin
    if layout not in PHOTO_SIZES:
        return [(margin, margin, aw, ah)]
    a, b = PHOTO_SIZES[layout]
    best: list = []
    for w, h in ((a * 72, b * 72), (b * 72, a * 72)):
        cols, rows = int((aw + 0.5) // w), int((ah + 0.5) // h)
        if cols * rows > len(best):
            gx = max(0.0, (aw - cols * w) / (cols + 1))
            gy = max(0.0, (ah - rows * h) / (rows + 1))
            best = [(margin + gx + c * (w + gx), ph - margin - (r + 1) * (h + gy), w, h)
                    for r in range(rows) for c in range(cols)]
    if not best:
        # the size is bigger than the sheet: as big as the sheet allows
        best = [(margin, margin, aw, ah)]
    return best


def _build_photos_pdf(src: dict, paper: str, orient: str, layout: str, fit: bool, dest: Path) -> int:
    from reportlab.lib import colors
    from reportlab.lib.utils import ImageReader
    from reportlab.pdfgen import canvas
    paths = [p for p in (src.get("paths") or ([src["path"]] if src.get("path") else [])) if p]
    if not paths:
        raise ValueError("There is no picture to print.")
    f = _fonts()
    layout = layout if layout in PHOTO_LAYOUTS else "full"
    c = canvas.Canvas(str(dest), pagesize=_page_geom(paper, orient), pageCompression=1)
    c.setTitle(src.get("title") or "Photos")
    pages = 0

    def missing(x, y, w, h, path):
        c.setStrokeColor(colors.lightgrey)
        c.setLineWidth(0.6)
        c.rect(x, y, w, h)
        c.setFillColor(colors.grey)
        c.setFont(f["sans"], 8)
        c.drawCentredString(x + w / 2, y + h / 2, "Cannot be read: %s" % os.path.basename(path)[:40])

    def place(im, x, y, w, h, path, turn: bool, cover: bool):
        if im is None:
            return missing(x, y, w, h, path)
        iw, ih = im.size
        if turn and (iw > ih) != (w > h) and iw != ih:
            im = im.rotate(90, expand=True)
            iw, ih = im.size
        s = max(w / iw, h / ih) if cover else min(w / iw, h / ih)
        dw, dh = iw * s, ih * s
        c.saveState()
        if cover:
            p = c.beginPath()
            p.rect(x, y, w, h)
            c.clipPath(p, stroke=0, fill=0)
        c.drawImage(ImageReader(im), x + (w - dw) / 2, y + (h - dh) / 2, dw, dh)
        c.restoreState()

    if layout == "contact":
        pw, ph = _page_geom(paper, orient)
        c.setPageSize((pw, ph))
        m, head, cap = 36.0, 30.0, 14.0
        cols = 6 if pw > ph else 4
        cw = (pw - 2 * m) / cols
        tw, th = cw - 10, (cw - 10) * 0.75
        rows = max(1, int((ph - 2 * m - head) // (th + cap + 8)))
        per = cols * rows
        total = (len(paths) + per - 1) // per
        for start in range(0, len(paths), per):
            pages += 1
            c.setFillColor(colors.black)
            c.setFont(f["bold"], 12)
            c.drawString(m, ph - m - 12, (src.get("title") or "Contact sheet")[:80])
            c.setFont(f["sans"], 8)
            c.drawRightString(pw - m, ph - m - 12, "%d pictures · page %d of %d" % (len(paths), pages, total))
            for k, path in enumerate(paths[start:start + per]):
                r, col = divmod(k, cols)
                x = m + col * cw + 5
                y = ph - m - head - (r + 1) * (th + cap + 8) + cap
                place(_photo_image(path, 600), x, y, tw, th, path, False, False)
                c.setFillColor(colors.black)
                c.setFont(f["sans"], 6.5)
                nm = os.path.basename(path)
                c.drawCentredString(x + tw / 2, y - 9, nm if len(nm) <= 34 else nm[:16] + "…" + nm[-16:])
            c.showPage()
        c.save()
        return pages

    if layout == "full":
        for path in paths:
            im = _photo_image(path, 3600)
            o = orient
            if orient in ("", "auto"):
                o = "landscape" if im is not None and im.size[0] > im.size[1] else "portrait"
            pw, ph = _page_geom(paper, o)
            c.setPageSize((pw, ph))
            (x, y, w, h), = _photo_cells(pw, ph, "full")
            place(im, x, y, w, h, path, False, not fit)
            pages += 1
            c.showPage()
        c.save()
        return pages

    pw, ph = _page_geom(paper, orient)
    cells = _photo_cells(pw, ph, layout)
    many = len(cells) > 1
    px = int(max(cells[0][2], cells[0][3]) / 72 * 300) + 1          # 300 dpi at the print size
    for start in range(0, len(paths), len(cells)):
        c.setPageSize((pw, ph))
        for (x, y, w, h), path in zip(cells, paths[start:start + len(cells)]):
            place(_photo_image(path, px), x, y, w, h, path, True, not fit)
            if many:          # faint cut lines round each print
                c.setStrokeColor(colors.lightgrey)
                c.setLineWidth(0.3)
                c.rect(x, y, w, h)
        pages += 1
        c.showPage()
    c.save()
    return pages


# ── render (printable file + preview) and print ─────────────────────────────────────────────────

def _prepare(spec: dict) -> dict:
    """Make the file that goes to `lp`. Returns {file, kind, pages}."""
    src = spec.get("src") or {}
    paper = spec.get("paper") or "Letter"
    orient = spec.get("orient") or "auto"
    SPOOL.mkdir(parents=True, exist_ok=True)
    kind = src.get("kind")
    if kind == "photos":
        layout = spec.get("layout") or "full"
        fit = bool(spec.get("fit", True))
        key = hashlib.sha1(json.dumps(["photos", src.get("paths") or [], paper, orient, layout, fit, _mtime(src)],
                                      sort_keys=True).encode()).hexdigest()[:16]
        dest = SPOOL / ("photos-%s.pdf" % key)
        if dest.exists():
            rc, o, _e = run(["pdfinfo", str(dest)], 10)
            m = re.search(r"Pages:\s+(\d+)", o)
            if m:
                return {"file": str(dest), "kind": "pdf", "pages": int(m.group(1)), "photos": True}
        pages = _build_photos_pdf(src, paper, orient, layout, fit, dest)
        return {"file": str(dest), "kind": "pdf", "pages": pages, "photos": True}
    if kind == "file":
        p = Path(src.get("path", ""))
        if not p.is_file():
            raise ValueError("That file is no longer there.")
        ext = p.suffix.lower()
        if ext == ".pdf":
            rc, o, e = run(["pdfinfo", str(p)], 15)
            m = re.search(r"Pages:\s+(\d+)", o)
            if rc != 0 or not m:
                raise ValueError("That PDF could not be read.")
            return {"file": str(p), "kind": "pdf", "pages": int(m.group(1))}
        if ext in IMG_EXT:
            return {"file": str(p), "kind": "image", "pages": 1}
        if ext not in TXT_EXT:
            rc, o, _e = run(["file", "--mime-type", "-b", str(p)], 10)
            if not o.strip().startswith("text/"):
                raise ValueError("Nyxus cannot print this kind of file yet. Open it in an app that can, then print from there.")
    key = hashlib.sha1(json.dumps([src, paper, orient, _mtime(src)], sort_keys=True).encode()).hexdigest()[:16]
    dest = SPOOL / ("doc-%s.pdf" % key)
    pages = 0
    if not dest.exists():
        pages = _build_pdf(src, paper, orient, dest)
    else:
        rc, o, _e = run(["pdfinfo", str(dest)], 10)
        m = re.search(r"Pages:\s+(\d+)", o)
        pages = int(m.group(1)) if m else 1
    return {"file": str(dest), "kind": "pdf", "pages": pages}


def _mtime(src: dict) -> float:
    try:
        ps = ([src.get("path", "")] + list(src.get("paths") or [])
              + [b.get("path", "") for b in (src.get("blocks") or []) if b.get("t") == "image"])
        return sum(os.stat(p).st_mtime for p in ps if p)
    except Exception:  # noqa: BLE001
        return 0.0


def cmd_render(spec: dict) -> None:
    try:
        prep = _prepare(spec)
    except Exception as e:  # noqa: BLE001
        return out({"ok": False, "error": str(e) or "This could not be prepared for printing."})
    page = max(1, min(int(spec.get("page") or 1), prep["pages"]))
    paper = spec.get("paper") or "Letter"
    orient = spec.get("orient") or "auto"
    grey = spec.get("colour") == "grey"
    W = 440
    f_ = prep["file"]
    key = hashlib.sha1(json.dumps([f_, os.stat(f_).st_mtime, page, paper, orient, grey, spec.get("fit", True)]).encode()
                       ).hexdigest()[:16]
    png = SPOOL / ("pv-%s.png" % key)
    pw, ph = 0.0, 0.0
    content = SPOOL / ("pc-%s.png" % key)
    try:
        if prep["kind"] == "pdf":
            rc, o, e = run(["pdftoppm", "-png", "-r", "110", "-f", str(page), "-l", str(page), "-singlefile",
                            f_, str(content)[:-4]], 30)
            if rc != 0:
                return out({"ok": False, "error": "The preview could not be drawn."})
            # a PDF page carries its own aspect; follow it unless the sheet forces an orientation
            pw, ph = _png_size(content)
        else:
            rc, o, e = run(["convert", f_ + "[0]", "-auto-orient", "-background", "white", "-alpha", "remove",
                            "-resize", "1400x1400>", str(content)], 30)
            if rc != 0:
                return out({"ok": False, "error": "That picture could not be read."})
            pw, ph = _png_size(content)
        sw, sh = paper_points(paper)
        land = (pw > ph) if orient in ("", "auto") else (orient == "landscape")
        if prep["kind"] == "pdf" and orient in ("", "auto"):
            land = pw > ph
        if land:
            sw, sh = max(sw, sh), min(sw, sh)
        else:
            sw, sh = min(sw, sh), max(sw, sh)
        # long edge of the sheet = 520 px
        sc = 520.0 / max(sw, sh)
        SW, SH = int(sw * sc), int(sh * sc)
        inner = "%dx%d" % (SW, SH)
        cmd = ["convert", str(content)]
        if grey:
            cmd += ["-colorspace", "Gray"]
        if prep["kind"] == "image":
            m = int(min(SW, SH) * 0.03) if spec.get("fit", True) else 0
            cmd += ["-resize", "%dx%d" % (SW - 2 * m, SH - 2 * m), "-background", "white", "-gravity", "center",
                    "-extent", inner]
        else:
            cmd += ["-resize", inner, "-background", "white", "-gravity", "center", "-extent", inner]
        cmd += [str(png)]
        rc, o, e = run(cmd, 30)
        if rc != 0:
            return out({"ok": False, "error": "The preview could not be drawn."})
    finally:
        try:
            content.unlink()
        except OSError:
            pass
    out({"ok": True, "pages": prep["pages"], "page": page, "preview": str(png), "kind": prep["kind"],
         "sheetW": SW, "sheetH": SH, "land": land})


def _png_size(p: Path) -> tuple[int, int]:
    rc, o, _e = run(["identify", "-format", "%w %h", str(p)], 10)
    try:
        a, b = o.split()
        return int(a), int(b)
    except Exception:  # noqa: BLE001
        return 1, 1


def build_lp(spec: dict, prep: dict, caps: dict) -> list[str]:
    cmd = ["lp", "-d", spec["printer"], "-n", str(max(1, min(int(spec.get("copies") or 1), 99)))]
    t = (spec.get("src") or {}).get("title") or os.path.basename((spec.get("src") or {}).get("path", "")) or "Nyxus"
    cmd += ["-t", t[:80]]
    rng = (spec.get("range") or "").strip().replace(" ", "")
    if rng:
        cmd += ["-P", rng]
    if spec.get("paper"):
        cmd += ["-o", "media=%s" % spec["paper"]]
    o = spec.get("orient") or "auto"
    if prep.get("photos"):
        o = "auto"          # the sheets are already laid out the right way up, at their true print size
    if o == "portrait":
        cmd += ["-o", "orientation-requested=3"]
    elif o == "landscape":
        cmd += ["-o", "orientation-requested=4"]
    if prep["kind"] == "image":
        cmd += ["-o", "fit-to-page" if spec.get("fit", True) else "scaling=100"]
    elif prep["kind"] == "pdf" and prep.get("photos"):
        pass                # true size: a 4 × 6 print comes out 4 × 6 inches
    elif prep["kind"] == "pdf" and spec.get("fit", True):
        cmd += ["-o", "fit-to-page"]
    ck = caps.get("colourKey")
    if ck:
        v = caps["colourVals"].get("grey" if spec.get("colour") == "grey" else "colour")
        if v:
            cmd += ["-o", "%s=%s" % (ck, v)]
    elif spec.get("colour") == "grey":
        cmd += ["-o", "print-color-mode=monochrome"]
    sd = spec.get("sides") or "one"
    sk = caps.get("sides", {})
    if sd != "one" and caps.get("duplex") and sk.get(sd):
        cmd += ["-o", "%s=%s" % (sk["key"], sk[sd])]
    cmd += ["--", prep["file"]]
    return cmd


def cmd_print(spec: dict) -> None:
    if not spec.get("printer"):
        return out({"ok": False, "error": "Choose a printer first."})
    rng = (spec.get("range") or "").strip()
    if rng and not re.match(r"^\d+(-\d+)?(\s*,\s*\d+(-\d+)?)*$", rng):
        return out({"ok": False, "error": "The page range is not valid. Write it like 1-3, 5."})
    try:
        prep = _prepare(spec)
    except Exception as e:  # noqa: BLE001
        return out({"ok": False, "error": str(e) or "This could not be prepared for printing."})
    cp = subprocess.run(["python3", os.path.abspath(__file__), "caps", spec["printer"]], capture_output=True,
                        text=True, stdin=subprocess.DEVNULL)
    try:
        caps = json.loads(cp.stdout)
    except Exception:  # noqa: BLE001
        caps = {}
    if not caps.get("ok"):
        caps = {"colourKey": "", "sides": {}, "duplex": False, "colourVals": {}}
    cmd = build_lp(spec, prep, caps)
    if spec.get("dry"):
        return out({"ok": True, "dry": True, "cmd": cmd})
    rc, o, e = run(cmd, 60)
    if rc != 0:
        low = (e or "").lower()
        msg = _cups_words(e)
        if not msg:
            if "not accepting" in low:
                msg = "That printer is not accepting jobs right now."
            elif "does not exist" in low or "unknown destination" in low or "not exist" in low:
                msg = "That printer is no longer installed."
            elif "range" in low or "page-ranges" in low:
                msg = "The page range is not valid for this document."
            else:
                msg = "The printer did not take the job."
        return out({"ok": False, "error": msg, "detail": (e or "").strip()[:300], "cmd": cmd})
    _save_state({"printer": spec["printer"], "paper": spec.get("paper", ""), "colour": spec.get("colour", "colour"),
                 "orient": spec.get("orient", "auto"), "sides": spec.get("sides", "one"),
                 "time": int(time.time())})
    m = re.search(r"request id is (\S+)", o)
    out({"ok": True, "job": m.group(1) if m else "", "cmd": cmd})


def main() -> None:
    a = sys.argv[1:]
    if not a:
        return out({"ok": False, "error": "no command"})
    try:
        if a[0] == "printers":
            cmd_printers()
        elif a[0] == "caps" and len(a) > 1:
            cmd_caps(a[1])
        elif a[0] == "render" and len(a) > 1:
            cmd_render(json.loads(a[1]))
        elif a[0] == "print" and len(a) > 1:
            cmd_print(json.loads(a[1]))
        else:
            out({"ok": False, "error": "unknown command"})
    except Exception as e:  # noqa: BLE001
        out({"ok": False, "error": "Printing failed: %s" % e})


if __name__ == "__main__":
    main()
