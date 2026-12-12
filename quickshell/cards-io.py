#!/usr/bin/env python3
"""Cards.qml backend — a READ-ONLY view of the owner's card binder.

The binder (default ~/.local/share/nyxus/cards/cards.json, or $NYXUS_CARDS_JSON) is the source of truth and has its own rules
(pricing/PRICING_METHOD.md): prices are real sold listings only, and a tier with
no sales is null — shown as "No sales", never an estimate. This script reads
data/cards.json and never writes to the binder. The only file it can create is
the CSV the person asks for, in Downloads.

    cards-io.py list            everything Cards.qml draws
    cards-io.py export          CSV to Downloads (never overwrites)
"""
from __future__ import annotations

import csv
import datetime as dt
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

TIERS = ["raw", "psa8", "psa9", "psa10", "cgc8", "cgc9", "cgc10"]
TIER_NAMES = {"raw": "Raw", "psa8": "PSA 8", "psa9": "PSA 9", "psa10": "PSA 10",
              "cgc8": "CGC 8", "cgc9": "CGC 9", "cgc10": "CGC 10"}


def source() -> Path:
    return Path(os.environ.get("NYXUS_CARDS_JSON") or (Path.home() / ".local" / "share" / "nyxus" / "cards" / "cards.json"))


def load() -> tuple[list[dict], str]:
    p = source()
    if not p.is_file():
        return [], "The card binder's list was not found (%s)." % str(p).replace(str(Path.home()), "~")
    try:
        raw = json.loads(p.read_text(encoding="utf-8"))
    except Exception:
        return [], "The card binder's list could not be read (it is not valid JSON right now)."
    cards = raw if isinstance(raw, list) else raw.get("cards", [])
    out = []
    for i, c in enumerate(cards):
        if not isinstance(c, dict):
            continue
        name = str(c.get("name") or "").strip()
        code = str(c.get("code") or "").strip()
        variant = str(c.get("variant") or "").strip()
        m = c.get("m") if isinstance(c.get("m"), dict) else {}
        row = {
            "key": hashlib.sha1(("%s|%s|%s" % (name, code, variant)).encode()).hexdigest()[:10],
            "i": i, "name": name, "set": str(c.get("set") or "").strip(), "code": code, "variant": variant,
            "status": str(c.get("status") or "ok"), "statusText": str(c.get("statusText") or ""),
            "qty": int(c.get("qty") or 1), "note": str(c.get("note") or ""),
            "src": [s for s in (c.get("src") or []) if isinstance(s, str)],
            "kind": str(c.get("itemType") or "card"),
            "m": {},
        }
        for t in TIERS:
            v = c.get(t)
            row[t] = float(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else None
            mm = m.get(t) if isinstance(m.get(t), dict) else {}
            row["m"][t] = {"n": mm.get("n"), "last": mm.get("last")}
        out.append(row)
    return out, ""


def cmd_list() -> None:
    cards, err = load()
    if err:
        json.dump({"ok": False, "error": err, "cards": []}, sys.stdout)
        return
    sets: dict[str, dict] = {}
    newest = ""
    tot = {"rows": len(cards), "qty": 0, "needs": 0}
    for t in TIERS:
        tot[t] = 0.0
        tot[t + "_n"] = 0
    for c in cards:
        tot["qty"] += c["qty"]
        if c["status"] != "ok":
            tot["needs"] += 1
        s = sets.setdefault(c["set"] or "No set", {"name": c["set"] or "No set", "count": 0, "qty": 0, "raw": 0.0})
        s["count"] += 1
        s["qty"] += c["qty"]
        for t in TIERS:
            if c[t] is not None:
                tot[t] += c[t] * c["qty"]
                tot[t + "_n"] += 1
                if t == "raw":
                    s["raw"] += c[t] * c["qty"]
            last = c["m"][t].get("last")
            if isinstance(last, str) and last > newest:
                newest = last
    p = source()
    json.dump({
        "ok": True, "cards": cards, "totals": tot,
        "sets": sorted(sets.values(), key=lambda s: (-s["count"], s["name"].lower())),
        "updated": dt.datetime.fromtimestamp(p.stat().st_mtime).isoformat(timespec="minutes"),
        "newest_sale": newest, "source": str(p).replace(str(Path.home()), "~"),
    }, sys.stdout)


def cmd_export() -> None:
    cards, err = load()
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
        return
    try:
        d = Path(subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True, timeout=3).stdout.strip() or "")
    except Exception:
        d = Path("")
    if not str(d) or not d.is_dir():
        d = Path.home() / "Downloads"
    d.mkdir(parents=True, exist_ok=True)
    base = "Card binder - %s" % dt.date.today().isoformat()
    path, n = d / (base + ".csv"), 2
    while path.exists():
        path = d / ("%s (%d).csv" % (base, n))
        n += 1
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["Name", "Set", "Code", "Variant", "Qty"] + [TIER_NAMES[t] for t in TIERS]
                   + ["Raw sales counted", "Last raw sale", "Status", "Note", "Source"])
        for c in cards:
            w.writerow([c["name"], c["set"], c["code"], c["variant"], c["qty"]]
                       + ["" if c[t] is None else ("%.2f" % c[t]) for t in TIERS]
                       + [c["m"]["raw"].get("n") or "", c["m"]["raw"].get("last") or "", c["statusText"] or c["status"],
                          c["note"], c["src"][0] if c["src"] else ""])
    json.dump({"ok": True, "path": str(path), "rows": len(cards)}, sys.stdout)


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else "list"
    if op == "export":
        cmd_export()
    else:
        cmd_list()
