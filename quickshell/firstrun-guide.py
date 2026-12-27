#!/usr/bin/env python3
"""firstrun-guide.py -- make firstrun-user-guide.pdf from docs/USER-GUIDE.md (T-0040).

    python3 quickshell/firstrun-guide.py            write the PDF (needs python-reportlab and the Inter font)

A build-tree tool: the desktop never runs it, it only ships the PDF. The PDF is the part of the guide someone who has
Nyxus installed needs: it starts at "First run". Its "Subject" holds the sha256 of the text it was made from, and
tests/test_p1_wow1.py fails when docs/USER-GUIDE.md has moved on, so the two cannot drift apart.
"""
from __future__ import annotations

import hashlib
import html
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SRC = HERE.parent / "docs" / "USER-GUIDE.md"
OUT = HERE / "firstrun-user-guide.pdf"
FONTS = Path("/usr/share/fonts/inter-split")
START = "## First run"


def body() -> str:
    t = SRC.read_text(encoding="utf-8")
    return t[t.index(START):]


def stamp() -> str:
    return "docs/USER-GUIDE.md sha256 " + hashlib.sha256(body().encode()).hexdigest()


def inline(t: str) -> str:
    t = html.escape(t, quote=False)
    t = re.sub(r"\(see \[[^\]]+\]\(#[^)]*\)\) ", "", t)                                   # "(see Updates)" inside this document
    t = re.sub(r"\[([^\]]+)\]\([^)]*\)", lambda m: m.group(1), t)                        # a repo path means nothing on paper
    t = re.sub(r"`([^`]+)`", r'<font name="Courier" size="9">\1</font>', t)
    t = re.sub(r"\*\*([^*]+)\*\*", r"<b>\1</b>", t)
    t = re.sub(r"(?<!\*)\*([^*]+)\*(?!\*)", r"<i>\1</i>", t)
    return t.replace("&lt;https://", "https://").replace("Nyxus-Suxyn&gt;", "Nyxus-Suxyn").replace("▸", "&gt;")


def blocks(text: str):
    """(kind, level, text): h | p | li | n"""
    cur = None
    for ln in text.split("\n"):
        m = re.match(r"^(\s*)(- |\d+\. )(.*)$", ln)
        if ln.startswith("## "):
            if cur: yield cur
            cur = None
            yield ("h", 0, ln[3:])
        elif m:
            if cur: yield cur
            cur = ("li" if m.group(2) == "- " else "n", len(m.group(1)) // 2, m.group(3))
        elif not ln.strip():
            if cur: yield cur
            cur = None
        elif cur:
            cur = (cur[0], cur[1], cur[2] + " " + ln.strip())
        else:
            cur = ("p", 0, ln.strip())
    if cur: yield cur


def build(out: Path) -> None:
    from reportlab.lib.colors import HexColor
    from reportlab.lib.pagesizes import A4
    from reportlab.lib.styles import ParagraphStyle
    from reportlab.lib.units import mm
    from reportlab.pdfbase import pdfmetrics
    from reportlab.pdfbase.ttfonts import TTFont
    from reportlab.platypus import BaseDocTemplate, Frame, PageTemplate, Paragraph, Spacer

    for name, f in (("Inter", "Inter-Regular"), ("Inter-B", "Inter-SemiBold"), ("Inter-I", "Inter-Italic")):
        pdfmetrics.registerFont(TTFont(name, str(FONTS / (f + ".ttf"))))
    pdfmetrics.registerFontFamily("Inter", normal="Inter", bold="Inter-B", italic="Inter-I", boldItalic="Inter-B")
    ink, wine, soft = HexColor("#161416"), HexColor("#701848"), HexColor("#666264")
    w, h = A4
    p = ParagraphStyle("p", fontName="Inter", fontSize=10.5, leading=16, textColor=ink, spaceAfter=7)
    h1 = ParagraphStyle("h", parent=p, fontName="Inter-B", fontSize=17, leading=22, textColor=wine, spaceBefore=16, spaceAfter=8, keepWithNext=1)
    li = [ParagraphStyle(f"l{i}", parent=p, leftIndent=16 + 16 * i, bulletIndent=3 + 16 * i, spaceAfter=5) for i in range(3)]

    def first(c, _d):
        c.setFillColor(HexColor("#070608")); c.rect(0, h - 78 * mm, w, 78 * mm, stroke=0, fill=1)
        dark = HexColor("#070608")
        for i in range(60):                     # the wine corner, as in the desktop's glass: solid mixes (60 thin see-through layers round to red)
            k = 0.55 * (i + 1) / 60
            c.setFillColorRGB(*(a + (b - a) * k for a, b in zip(dark.rgb(), wine.rgb()))); c.circle(w, h - 78 * mm, (62 - i) * 1.5 * mm, stroke=0, fill=1)
        c.setFillColor(HexColor("#FFFFFF")); c.rect(0, 0, w + 10, h - 78 * mm, stroke=0, fill=1)
        c.setFillColor(HexColor("#FFFFFF")); c.setFont("Inter-B", 30); c.drawString(22 * mm, h - 44 * mm, "Nyxus Suxyn")
        c.setFillColor(HexColor("#CFCBCD")); c.setFont("Inter", 14); c.drawString(22 * mm, h - 54 * mm, "User guide")
        foot(c, _d)

    def foot(c, d):
        c.setFillColor(soft); c.setFont("Inter", 8.5)
        c.drawString(22 * mm, 12 * mm, "Nyxus Suxyn user guide"); c.drawRightString(w - 22 * mm, 12 * mm, str(d.page))

    doc = BaseDocTemplate(str(out), pagesize=A4, title="Nyxus Suxyn user guide", author="Nyxus Suxyn", subject=stamp(), invariant=1)
    frame = lambda top: [Frame(22 * mm, 20 * mm, w - 44 * mm, h - 20 * mm - top, leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0)]
    doc.addPageTemplates([PageTemplate("first", frame(90 * mm), onPage=first, autoNextPageTemplate="rest"),
                          PageTemplate("rest", frame(22 * mm), onPage=foot)])
    story = [Paragraph("The short version, for a desktop that is already installed. The full manual is the <b>Help</b> app: press <b>F1</b> in any app.", p), Spacer(1, 4)]
    n = 0
    for kind, lv, t in blocks(body()):
        n = n + 1 if kind == "n" else (n if kind == "li" and lv else 0)
        if kind == "h": story.append(Paragraph(inline(t), h1))
        elif kind == "p": story.append(Paragraph(inline(t), p))
        else: story.append(Paragraph(inline(t), li[min(lv, 2)], bulletText=f"{n}." if kind == "n" else "•"))
    out.parent.mkdir(parents=True, exist_ok=True)
    doc.build(story)


if __name__ == "__main__":
    build(OUT)
    print(OUT, OUT.stat().st_size, "bytes")
    sys.exit(0)
