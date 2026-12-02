#!/usr/bin/env python3
"""Copy text from a picture: tesseract behind a small, time-boxed helper (OcrSheet.qml, off the UI thread).

  ocr <path> [region]     recognise the text in a picture; region = "x,y wxh" in the picture's own pixels
  copytext <text>         text onto the clipboard (wl-copy)

Prints ONE json object: {ok, text, words, chars, lines, conf, ms, w, h} or {ok:false, error}.
Small pictures are upscaled and greyscaled first (tesseract reads best at ~300 dpi); a hard timeout
kills tesseract so a bad picture can never hang the shell.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TIMEOUT = 45


def out(o) -> None:
    json.dump(o, sys.stdout)


def prepare(src: Path, region: str, tmpdir: Path):
    """Crop to the region, grey, and upscale small pictures. Returns (png path, w, h)."""
    try:
        from PIL import Image, ImageOps
    except ImportError:
        return src, 0, 0
    im = Image.open(src)
    im.load()
    if im.mode in ("RGBA", "LA", "P"):
        bg = Image.new("RGB", im.size, (255, 255, 255))
        im = im.convert("RGBA")
        bg.paste(im, mask=im.split()[3])
        im = bg
    m = re.match(r"^\s*(-?\d+),(-?\d+)\s+(\d+)x(\d+)\s*$", region or "")
    if m:
        x, y, w, h = (int(v) for v in m.groups())
        x, y = max(0, x), max(0, y)
        box = (x, y, min(im.width, x + w), min(im.height, y + h))
        if box[2] - box[0] > 2 and box[3] - box[1] > 2:
            im = im.crop(box)
    g = ImageOps.grayscale(im)
    # light text on a dark ground reads badly; flip when the picture is mostly dark
    hist = g.histogram()
    total = sum(hist) or 1
    mean = sum(i * c for i, c in enumerate(hist)) / total
    if mean < 110:
        g = ImageOps.invert(g)
    short = min(g.size)
    if short < 900:
        k = min(4.0, max(1.0, 1100 / max(1, short)))
        if k > 1.05:
            g = g.resize((int(g.width * k), int(g.height * k)), Image.LANCZOS)
    p = tmpdir / "in.png"
    g.save(p)
    return p, im.width, im.height


def cmd_ocr(path: str, region: str = "") -> None:
    t0 = time.time()
    src = Path(path).expanduser()
    if not src.is_file():
        out({"ok": False, "error": "That picture is not there any more"})
        return
    if not shutil.which("tesseract"):
        out({"ok": False, "error": "Copy text needs tesseract, which is not installed"})
        return
    with tempfile.TemporaryDirectory(prefix="nyxus-ocr-", dir=os.environ.get("XDG_RUNTIME_DIR") or None) as td:
        try:
            img, w, h = prepare(src, region, Path(td))
        except Exception as e:  # noqa: BLE001 - a broken picture is an answer, not a crash
            out({"ok": False, "error": f"Could not read the picture ({e.__class__.__name__})"})
            return
        try:
            r = subprocess.run(["tesseract", str(img), "-", "--psm", "6", "-l", "eng", "tsv"],
                               capture_output=True, text=True, timeout=TIMEOUT)
        except subprocess.TimeoutExpired:
            out({"ok": False, "error": f"Reading the picture took longer than {TIMEOUT} s"})
            return
        if r.returncode != 0:
            out({"ok": False, "error": (r.stderr or "tesseract failed").strip().splitlines()[-1][:160]})
            return
    # rebuild the text from the TSV so we can report confidence and keep line breaks
    lines: dict = {}
    confs = []
    for row in r.stdout.splitlines()[1:]:
        c = row.split("\t")
        if len(c) < 12 or c[0] != "5":
            continue
        word = c[11].strip()
        if not word:
            continue
        try:
            cf = float(c[10])
        except ValueError:
            cf = -1
        if cf >= 0:
            confs.append(cf)
        lines.setdefault((c[2], c[3], c[4]), []).append(word)
    text = "\n".join(" ".join(v) for _, v in sorted(lines.items(), key=lambda kv: tuple(int(x) for x in kv[0])))
    if not text.strip():
        out({"ok": False, "error": "No text found in that picture"})
        return
    words = sum(len(v) for v in lines.values())
    out({"ok": True, "text": text, "words": words, "chars": len(text), "lines": len(lines),
         "conf": int(sum(confs) / len(confs)) if confs else 0, "ms": int((time.time() - t0) * 1000), "w": w, "h": h})


def cmd_copytext(text: str) -> None:
    if not shutil.which("wl-copy"):
        out({"ok": False, "error": "wl-copy is not installed"})
        return
    try:
        subprocess.run(["wl-copy"], input=text, text=True, timeout=5, check=True)
        out({"ok": True})
    except (subprocess.SubprocessError, OSError) as e:
        out({"ok": False, "error": str(e)})


def main() -> None:
    a = sys.argv[1:]
    if not a:
        out({"ok": False, "error": "usage: ocr-io.py ocr <path> [region] | copytext <text>"})
    elif a[0] == "ocr" and len(a) >= 2:
        cmd_ocr(a[1], a[2] if len(a) > 2 else "")
    elif a[0] == "copytext" and len(a) >= 2:
        cmd_copytext(a[1])
    else:
        out({"ok": False, "error": "unknown command"})


if __name__ == "__main__":
    main()
