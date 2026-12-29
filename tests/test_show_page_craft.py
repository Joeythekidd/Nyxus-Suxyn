#!/usr/bin/env python3
"""T-0113: the four "Behind the glass" pages under docs/craft/ exist, lead somewhere, load nothing from outside, and say only what the tree says.

  1. PAGES     the four pages are there, their tags are balanced, and the show page links each of them from its card strip
  2. LINKS     every local link, picture and clip resolves to a file, and every #anchor to an id, also on another page
  3. NETWORK   a policy that forbids other sites, no outside picture, font, style or frame; the only outside link is the
               project's GitHub page. Three pages run no script at all. The glass page runs one script, its own, written into
               the page (T-0201: it draws the live fluid, the glass and the fade); that script may not reach the network, and it
               must stop off screen, in a hidden tab and under Reduce motion
  4. PICTURES  every craft-* picture in docs/assets/ is shown by a craft page at its true size, with words for people who cannot
               see it, and carries no metadata, account, machine or home path
  5. FACTS     the numbers are read from the shaders, the QML, the policy files and the helpers on every run
  6. WORDS     nothing personal, no name of the old looks, and what is newer than the published image is said to be

It reads files only. It starts no shell and needs no display.
"""
from __future__ import annotations

import html as html_mod
import re
import sys
import zlib
from html.parser import HTMLParser
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import test_show_page as show  # noqa: E402  (its readers: image sizes, visible words, the Settings catalog, private words)

REPO = show.REPO
DOCS = REPO / "docs"
QS = REPO / "quickshell"
NAMES = ("glass-and-swirls", "living-sky-and-4k", "window-craft-and-settings", "safety-and-architecture")
check = show.check
VOID = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"}


class Page(HTMLParser):
    """The tags of one page: what is open, the ids, the links, what it loads."""

    def __init__(self, path: Path) -> None:
        super().__init__(convert_charrefs=True)
        self.path, self.html = path, path.read_text(encoding="utf-8")
        self.stack: list[str] = []
        self.wrong: list[str] = []
        self.ids: list[str] = []
        self.links: list[str] = []
        self.loads: list[str] = []
        self.images: list[dict[str, str]] = []
        self.tags: list[str] = []
        self.handlers: list[str] = []
        self.feed(self.html)
        self.close()
        self.text = show.visible_text(self.html)

    def note(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        a = {k: v or "" for k, v in attrs}
        self.tags.append(tag)
        if "id" in a:
            self.ids.append(a["id"])
        self.handlers += [k for k in a if k.startswith("on")]
        if tag == "a":
            self.links.append(a.get("href", ""))
        elif "href" in a and tag != "link":
            self.loads.append(a["href"])
        if tag == "link":
            self.loads.append(a.get("href", ""))
        self.loads += [a[k] for k in ("src", "poster", "srcset", "data") if k in a]
        if tag == "img":
            self.images.append(a)

    def handle_startendtag(self, tag, attrs):
        self.note(tag, attrs)

    def handle_starttag(self, tag, attrs):
        self.note(tag, attrs)
        if tag not in VOID:
            self.stack.append(tag)

    def handle_endtag(self, tag):
        if tag in VOID:
            return
        if self.stack and self.stack[-1] == tag:
            self.stack.pop()
        else:
            self.wrong.append(f"line {self.getpos()[0]}: </{tag}>")


def read(*parts: str) -> str:
    return REPO.joinpath(*parts).read_text(encoding="utf-8")


def number(pattern: str, text: str) -> float:
    m = re.search(pattern, text)
    return float(m.group(1)) if m else -1.0


def dead_links(page: Page, pages: dict[Path, Page]) -> list[str]:
    """Local links and files that lead nowhere, and anchors without an element."""
    bad = []
    for ref in page.links + page.loads:
        if ref.startswith(("https:", "http:", "data:", "mailto:")):
            continue
        name, _, anchor = ref.partition("#")
        target = (page.path.parent / name).resolve() if name else page.path
        if target.is_dir():
            target = target / "index.html"
        if not ref or not target.is_file() or REPO not in target.parents:
            bad.append(f"{ref or '(empty)'}: no such file")
        elif anchor:
            if target not in pages:
                pages[target] = Page(target)
            if anchor not in pages[target].ids:
                bad.append(f"{ref}: no element with that id")
    return bad


def png_extras(path: Path) -> list[str]:
    """Chunks a drawing has no use for (text, time, camera data, a colour profile), and a broken checksum."""
    data, i, found = path.read_bytes(), 8, []
    while i + 12 <= len(data):
        size, kind = int.from_bytes(data[i:i + 4], "big"), data[i + 4:i + 8]
        if kind not in (b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"gAMA", b"cHRM", b"sRGB", b"bKGD", b"sBIT"):
            found.append(kind.decode("latin-1"))
        if zlib.crc32(data[i + 4:i + 8 + size]) != int.from_bytes(data[i + 8 + size:i + 12 + size], "big"):
            found.append("bad checksum")
        i += 12 + size
    return found


def main() -> int:
    paths = [DOCS / "craft" / f"{n}.html" for n in NAMES]
    if not check(all(p.is_file() for p in paths) and {p.name for p in (DOCS / "craft").iterdir()} == {p.name for p in paths},
                 "docs/craft/ holds the four pages and nothing else", str([p.name for p in paths if not p.is_file()])):
        return 1
    home = Page(show.PAGE)
    pages = {p: Page(p) for p in paths}
    pages[show.PAGE] = home
    glass, sky, windows, safety = (pages[p] for p in paths)

    # ── 1 to 4, page by page ──────────────────────────────────────────────────────────────────────────────────────────
    # T-0271: "How it's built" leads to the four; the front page and Every detail lead there
    built = (DOCS / "built" / "index.html").read_text(encoding="utf-8")
    links = list(dict.fromkeys(re.findall(r'<a [^>]*href="\.\./(craft/[^"#]+)"', built)))
    check(links == [f"craft/{n}.html" for n in NAMES], "How it's built links the four pages, in order", str(links))
    front = re.search(r'<section id="craft">(.*?)</section>', show.FRONT.read_text(encoding="utf-8"), flags=re.S)
    check(bool(front) and 'href="built/"' in front.group(1) and 'href="../built/"' in home.html, "the front page and Every detail lead to How it's built")
    check(not dead_links(home, pages), "every local link and anchor on the show page resolves", str(dead_links(home, pages)))
    private = [w.decode("utf-8", "replace").lower() for w in show.private_words()]
    shown: set[str] = set()
    for p in paths:
        page, n = pages[p], p.name
        check(page.html.startswith("<!DOCTYPE html>") and not page.wrong and not page.stack, f"{n}: its tags are balanced", str(page.wrong + page.stack))
        check(len(page.ids) == len(set(page.ids)) and page.tags.count("h1") == 1 and '<html lang="en">' in page.html and "main" in page.ids,
              f"{n}: one heading, a language, and no id used twice")
        check(not dead_links(page, pages), f"{n}: every local link, picture, clip and anchor resolves", str(dead_links(page, pages)))
        others = {f"{o}.html" for o in NAMES if o != p.stem}
        check({"../", "../#craft"} <= set(page.links) and others <= set(page.links), f"{n}: leads back to the showcase and on to the other three")
        policy = re.search(r'http-equiv="Content-Security-Policy" content="([^"]+)"', page.html)
        live = p.stem == "glass-and-swirls"   # T-0201: the one page with live pieces, drawn by its own inline script
        rule = policy.group(1) if policy else ""
        if live:
            check("script-src 'unsafe-inline';" in rule and "connect-src" not in rule, f"{n}: its policy allows only the page's own inline script, and no connection", rule)
            rule = rule.replace("script-src 'unsafe-inline';", "")
        check(bool(policy) and "default-src 'none'" in rule and not re.search(r"https?:|script-src|\*", rule),
              f"{n}: its policy lets it load its own pictures and clips, and nothing else", str(policy and policy.group(1)))
        css = "".join(re.findall(r"<style>(.*?)</style>", page.html, flags=re.S))
        outside = [x[:80] for x in page.loads if re.match(r"(?:https?:)?//", x)]
        own = re.findall(r"<script>(.*?)</script>", page.html, flags=re.S) if live else []
        check(not outside and page.tags.count("script") == len(own) and "iframe" not in page.tags and not page.handlers and not re.search(r"@import|@font-face|url\(", css),
              f"{n}: no script but its own, no frame, and nothing loaded from another site" if live else f"{n}: no script, no frame, and nothing loaded from another site",
              str(outside + page.handlers))
        if live:
            reach = re.findall(r"fetch\s*\(|XMLHttpRequest|WebSocket|EventSource|sendBeacon|importScripts|\bimport\s*\(|\beval\s*\(|new Function|Worker\s*\(|https?:|//[a-z0-9.-]+\.[a-z]{2,}/|\.src\s*=|localStorage|sessionStorage|indexedDB|\.cookie|navigator\.(?!hardwareConcurrency)", "".join(own))
            check(len(own) == 1 and not reach, f"{n}: its one script loads nothing, sends nothing and stores nothing", str(reach[:5]))
            check("prefers-reduced-motion" in own[0] and "doc.hidden" in own[0] and "visibilitychange" in own[0] and "IntersectionObserver" in own[0],
                  f"{n}: its script stops in a hidden tab and off screen, and holds a still under Reduce motion")
            check("browser version" in page.text.lower() and "loads nothing from another site" in page.text,
                  f"{n}: it says its live pieces are browser versions of the desktop's shaders")
        hosts = {x for x in page.links if x.startswith(("http:", "https:"))}
        check(hosts == {"https://github.com/Joeythekidd/Nyxus-Suxyn"}, f"{n}: its only outside link is the project's GitHub page", str(hosts))
        bad = []
        for img in page.images:
            f = p.parent / img.get("src", "")
            size = show.image_size(f) if f.is_file() else None
            if size is None or size != (int(img.get("width", 0)), int(img.get("height", 0))):
                bad.append(f"{img.get('src')}: the page says {img.get('width')}x{img.get('height')}, the file is {size}")
            if len(img.get("alt", "").split()) < 6:
                bad.append(f"{img.get('src')}: the words for it do not describe it")
            shown.add(f.name)
        check(not bad, f"{n}: every picture has its true size and a description", str(bad))
        low = page.html.lower()
        check(not [w for w in private if w in low] and not re.search(r"\b(?:192\.168|10\.\d+|172\.(?:1[6-9]|2\d|3[01])|100\.\d+)\.\d+\.\d+", low),
              f"{n}: no account, machine, home path or private address")
        check(not re.search(r"magma|\bice\b", page.html, flags=re.I) and not re.findall(r"joseph(?! Anthony\b)", page.text, flags=re.I)
              and "GPL-3.0-or-later" in page.text, f"{n}: no name of the old looks, the author's public name only, and the licence")
        check("What this page describes. Nyxus Suxyn 2.0. Version 1.0 is older." in page.text and "came with 2.0" in page.text,
              f"{n}: says which version it is about, and what 1.0 does not have")
    mine = sorted((DOCS / "assets").glob("craft-*"))
    check(len(mine) == 14 and {f.name for f in mine} == {x for x in shown if x.startswith("craft-")}, "every craft-* picture is shown by a craft page",
          str({f.name for f in mine} ^ {x for x in shown if x.startswith("craft-")}))
    for f in mine:
        extra = show.jpeg_extras(f) if f.suffix == ".jpg" else png_extras(f)
        check(not extra and not [w for w in show.private_words() if w in f.read_bytes()] and f.stat().st_size < 120_000,
              f"{f.name}: small, no metadata, and no account, machine or home path in its bytes", f"{extra}, {f.stat().st_size} bytes")

    # ── 5. glass and swirls ───────────────────────────────────────────────────────────────────────────────────────────
    theme, mb, plum, swirl = read("quickshell", "Theme.qml"), read("quickshell", "shaders", "mbglass.frag"), read("quickshell", "shaders", "plumkey.frag"), read("quickshell", "Swirl.qml")
    lip, thick = number(r"real\s+mbGlassLip:\s+(\d+)", theme), number(r"real\s+mbGlassThick:\s+(\d+)", theme)
    check(f"{lip:.0f} px, the darkest line of sight" in glass.text and f"{thick:.0f} px of glass, 0.58 of the light" in glass.text and "mix(1., .58, wall)" in mb
          and 'glassTone ? "#080207" : mbJet' in theme and "property bool glass_tone: true" in read("quickshell", "Prefs.qml") and "#080207" in glass.text,
          "the cut through a pool has the lip, the wall and the face Theme.qml and mbglass.frag give it", f"lip {lip}, wall {thick}")
    block = re.search(r"uniform buf \{(.*?)\n\};", mb, flags=re.S)
    check(bool(block) and not re.search(r"float\s+u?time", block.group(1), flags=re.I) and "The shader has no time in it" in glass.text, "mbglass.frag has no clock, as the page says")
    scale = ["#%02x%02x%02x" % tuple(map(int, m)) for m in re.findall(r"mix\(hx\((\d+),(\d+),(\d+)\)", plum)]
    listed = re.findall(r"</i>(#[0-9a-f]{6})</li>", glass.html)
    check(len(scale) == 9 and listed == ["#000000", *scale, "#ffffff"], "the plum scale on the page is plumkey.frag's own, stop for stop", f"{listed} / {scale}")
    check("layer.format: ShaderEffectSource.RGBA16F" in read("quickshell", "Headliner.qml") and "ditherTri(" in plum and "16 bits a channel" in glass.text,
          "the glass under the stars is kept at 16 bits and leaves through triangular noise")
    marks = [int(x) for x in re.findall(r"^    // (\d+) ── ", swirl, flags=re.M)]
    listed_stages = re.findall(r"<li(?: class=\"heavy\")?><b>", re.search(r'<ol class="steps">(.*?)</ol>', glass.html, flags=re.S).group(1))
    check(marks == list(range(12)) and len(listed_stages) == 10 and "Ten stages, 15 passes, plus the one that draws" in glass.text,
          "Swirl.qml marks ten solver stages and a display pass, and the page lists the ten", f"{marks}; {len(listed_stages)} on the page")
    rounds = int(number(r"property int\s+pressureIterations: (\d+)", swirl))
    plan, left = [], rounds
    while left > 0:
        plan.append(4 if left >= 4 else 2 if left >= 2 else 1)
        left -= plan[-1]
    check("left >= 4 ? 4 : left >= 2 ? 2 : 1" in swirl and f"{rounds} Jacobi rounds, packed into {len(plan)} passes" in glass.text
          and " + ".join(map(str, plan)) in glass.text and 9 + len(plan) == 15 and (QS / "tests" / "swirl_pressure_bits.py").is_file(),
          "the pressure rounds and how they are packed are what Swirl.qml works out", f"{rounds}: {plan}")
    hz = {n: int(v) for n, v in re.findall(r'"(full|balanced|light)":\s+\(\{ "swirl": "[a-z]+",\s+"bar_hz": (\d+)', theme)}
    rows = {int(a): (int(b), float(c)) for a, b, c in re.findall(r"<th>(\d+) Hz</th><td class=\"n\">(\d+) frames?</td><td class=\"n\">([0-9.]+)</td>", glass.html)}
    want = {s: (max(1, int(s / hz["full"] + 0.5)), s / max(1, int(s / hz["full"] + 0.5))) for s in (60, 120, 144, 165)} if "full" in hz else {}
    check(bool(want) and rows == want and f"aims for {hz['full']} steps a second" in glass.text and f"aim for {hz['balanced']} and {hz['light']}" in glass.text
          and "maxStepHz: Theme.qualityCfg.bar_hz" in read("quickshell", "BarSeam.qml") and "Math.max(1, Math.round(fps / hz))" in swirl,
          "the timing table is what the bar's own rule gives for each screen", f"page {rows}; rule {want}")
    # T-0201: the page's deeper claims, each read from the source it names
    vort, seam_qml, away = read("quickshell", "shaders", "swirl_vorticity.frag"), read("quickshell", "BarSeam.qml"), read("quickshell", "AwayRule.js")
    tiers = dict(re.findall(r'"(full|medium|low)":\s+\(\{ "step_hz": \d+, "dye_short": (\d+)', theme))
    check("property int simShort: 96" in swirl and "96 cells on the short side" in glass.text and tiers.get("full") == "224" and '"dye_cap": 2304' in theme
          and "224 cells on the short side and up to 2,304 along the bar" in glass.text and f"({tiers.get('medium')} or {tiers.get('low')} cells)" in glass.text,
          "the two grids on the page are Swirl.qml's flow grid and Theme.qml's smoke grids", f"{tiers}")
    quoted = [re.sub(r"<[^>]+>", "", l).strip() for l in re.findall(r'<pre class="glsl"[^>]*>(.*?)</pre>', glass.html, flags=re.S)]
    lines = [html_mod.unescape(l).split("   //")[0].rstrip() for q in quoted for l in q.splitlines() if l.strip() and not l.strip().startswith("//") and l.strip() != "..."]
    sources = "\n".join((mb, plum, vort, read("quickshell", "shaders", "swirl_view.frag")))
    missing = [l for l in lines if l.strip() not in sources]
    check(len(quoted) == 4 and len(lines) >= 17 and not missing, "every line of GLSL the page quotes is a line of the shader it names", f"{missing[:3]}")
    check("0.405 ms" in swirl and "0.008 ms" in swirl and "0.405 ms" in glass.text and "0.008 ms" in glass.text and "3060" in swirl,
          "the measured cost of one step is the one written down in Swirl.qml")
    check("return !!locked || !!fullscreenOver || !!musicFaded || (!!awayPause && !!isAway);" in away and "opacity: Bus.barMusicUp ? 0 : seam.paintRest" in seam_qml
          and ": 300" in read("quickshell", "AwayWatch.qml") and "After five minutes" in glass.text and "Held when it is out of sight" in glass.text,
          "the bar's smoke is held when locked, covered, replaced by the spectrum or left alone for five minutes, as the page says")
    check("readonly property int swirlTierBatteryStepDown: 1" in theme and "One level down on battery" in glass.text
          and "readonly property bool _frozen: _rm ||" in swirl and "Reduce motion means a still" in glass.text,
          "one level down on battery, and a still frame under Reduce motion, are Theme.qml's and Swirl.qml's own rules")
    check("contourColor2: Theme.sbThreadWine" in seam_qml and "contourTint2" in read("quickshell", "shaders", "swirl_view.frag") and "ditherFlat(lit * mask * qt_Opacity)" in read("quickshell", "shaders", "swirl_view.frag")
          and "Matte smoke, not silk" in glass.text and "thread" not in glass.text and (REPO / "tests" / "test_bar_swirl_t0057.py").is_file() and (QS / "tests" / "test_fable_swirls_4k.py").is_file(),
          "the matte smoke is the display pass's two bands, and the tests the page names are in the tree")
    lv = {k: number(rf"readonly property real\s+sbThread{k}:\s+([0-9.]+)", theme) for k in ("WineLv", "WineT", "WineW", "PlumLv")}
    check(f"{lv['WineLv']:.0f}of 255" in glass.text.replace(" of 255", "of 255") and f"{lv['PlumLv']:.0f}of 255" in glass.text.replace(" of 255", "of 255")
          and f"a = {lv['WineLv']:.0f} * Math.pow(smooth({lv['WineW']:.2f}, T - {lv['WineT']:.2f}), 3); b = {lv['PlumLv']:.0f} * Math.pow(smooth(0.22, T - 0.60), 2);" in glass.html
          and "abs(T - 0.6)" in read("quickshell", "shaders", "swirl_view.frag") and "three times as bright as on the bar" in glass.text and "var BRIGHT = 3" in glass.html,
          "the page's own smoke is lit with the bar's numbers (Theme.qml, sbThread*), and says how much brighter it is shown", str(lv))
    frags = sorted((QS / "shaders").glob("swirl_*.frag"))
    lines_n = sum(len(f.read_text(encoding="utf-8").splitlines()) for f in frags)
    view = read("quickshell", "shaders", "swirl_view.frag")
    check(f"{len(frags)}shaders for the swirl alone" in glass.text.replace(" shaders for", "shaders for") and f"over {lines_n // 100 * 100:,} lines" in glass.text
          and "13-treatment" in view and "Thirteen kinds of smoke" in glass.text and "52.9% of one core" in swirl and "52.9 % of one" in glass.text.replace("\u00a0", " ")
          and "contrast 16.81" in seam_qml and "contrast 16.74" in seam_qml and "from 16.81 to 16.74" in glass.text and "aw-swirl-lag, owner 2026-12-01" in swirl,
          "the swirl's history on the page is the one its source keeps: the counts, the dates and the measurements", f"{len(frags)} shaders, {lines_n} lines")
    qml = "\n".join(f.read_text(encoding="utf-8") for f in QS.rglob("*.qml") if not {"tests", "archive"} & set(f.relative_to(QS).parts))
    ocular = read("quickshell", "shaders", "ocular_crystal.frag")
    check("gem_crystal" not in qml and "The desktop never loads that one" in glass.text and "i < 128" in ocular and "up to 128 steps" in glass.text
          and "CrystalGem" not in read("quickshell", "StartCard.qml") and 'launcher_style: "daily"' in read("quickshell", "Prefs.qml"),
          "the page says which crystal shader the desktop does not load, and that the default Start menu uses neither")

    # ── the sky ───────────────────────────────────────────────────────────────────────────────────────────────────────
    head = read("quickshell", "shaders", "headliner.frag")
    check("exactly 0/0/0" in head and "no dither" in head and "Two more strata behind the five" in head and "Five layers of stars" in sky.text and "Two dim layers" in sky.text
          and "it has no noise either" in sky.text, "the starfield's black, its five layers and two behind them, and its lack of noise are the shader's own")
    check(int(number(r"readonly property int skyHz: (\d+)", read("quickshell", "PowerState.qml"))) == 15 and "at most 15 times a second" in sky.text, "the sky redraws at most as often as PowerState.qml allows")
    saver = read("quickshell", "Screensaver.qml")
    styles = re.findall(r'^  "([a-z-]+)\|([^|]+)\|', read("bin", "nyxus-screensaver"), flags=re.M)
    section = re.search(r'<section id="savers">.*?</section>', sky.html, flags=re.S).group(0)
    check([n for _, n in styles] == re.findall(r"<li><b>([^<]+)\.</b>", section) and "2 screensavers" in sky.text, "the page names the screensavers there are, and no other", str(styles))
    check("master: 0.85" in saver and "SkyConstellations {" in saver and "a little quieter than on the desktop, with three real constellations" in sky.text
          and "precision: SystemClock.Minutes" in saver and "moves a little every minute" in sky.text, "what it says of the two is what Screensaver.qml does")
    check("TRIANGULAR noise" in read("quickshell", "shaders", "plumkey.frag") and "triangular noise" in sky.text, "the noise it explains is the layered glass's own")
    names = [ln.strip() for ln in read("quickshell", "wallpaper-set.list").splitlines() if ln.strip() and not ln.startswith("#")]
    big = {n[len("nyxus-"):-len("-4k")] for n in names if show.image_size(REPO / "hypr" / "walls" / f"{n}.png") == (3840, 2400)}
    gallery = set(re.findall(r"craft-wall-([a-z0-9-]+)\.jpg", sky.html))
    check(len(names) == 23 and len(big) == 12 and gallery == big and "Twenty-three wallpapers come with the source. Twelve of them are 4K pictures, 3840 by 2400" in sky.text,
          "the gallery shows each 4K wallpaper of the set, and the page counts the set right", f"{len(names)} in the set; {sorted(gallery ^ big)}")
    manifest = re.sub(r"\s+", " ", read("docs", "ASSET-MANIFEST.md"))
    check("no photograph or stock art was used" in manifest and "their scene harnesses are not committed" in manifest and "cannot be rebuilt from the source alone" in sky.text,
          "how the 4K wallpapers were made, and that they cannot be rebuilt from the tree, is what the manifest records")

    # ── windows and Settings ──────────────────────────────────────────────────────────────────────────────────────────
    shell, conf, snap, ctl = read("quickshell", "shell.qml"), read("hypr", "conf.d", "nyxus-window-mode.conf"), read("quickshell", "SnapLayouts.qml"), read("quickshell", "WinCtl.qml")
    check("GlobalShortcut {" in shell and "bindd = ALT, Tab, Switch windows, global, nyxus:alttab-next" in conf and "$nyxKeysUp || nyxus-alttab next" in conf and "GlobalShortcut" in windows.text,
          "Alt+Tab goes straight to the running shell, with the old command behind it")
    cells = re.search(r"readonly property var layouts: \[(.*?)\n    \]", snap, flags=re.S)
    want_cells = [len(re.findall(r"\[[0-9., ]+\]", row)) for row in cells.group(1).strip().split("\n")] if cells else []
    drawn = re.search(r'aria-label="The six snap layouts.*?</svg>', windows.html, flags=re.S)
    check(want_cells == [2, 2, 3, 3, 4, 3] and [g.count("<rect") for g in drawn.group(0).split("<g ")[1:]] == want_cells and "choose from six layouts" in windows.text,
          "the six snap layouts drawn on the page are the six in SnapLayouts.qml", str(want_cells))
    check(all(k in ctl for k in ("win_snap_assist", "win_snap_groups", "win_snap_layouts", "win_snap_drag")) and "each have their own setting" in windows.text, "each snap feature has its own setting")
    find, look = read("quickshell", "startfind.py"), read("quickshell", "QuickLook.qml")
    check("inotify" in find and "trigrams" in find and "`start_learns`, off by default" in find and "pdftoppm in a process of its own" in look and "off until you turn it on" in windows.text,
          "search listens for new files, forgives a typing mistake and learns only when asked; a PDF page is drawn outside the shell")
    pages_shown, _dev = show.catalog_pages()
    check(f"Settings has {pages_shown} pages" in windows.text and f"{pages_shown} Settings pages" in windows.text and "36 of them were corrected" in windows.text
          and (REPO / "tests" / "test_settings_truth_audit.py").is_file(), "the Settings page count is the catalog's, and the audit's test is in the tree")
    wall = read("quickshell", "SetPageWallpaper.qml")
    check('heading: qsTr("Desktop sky")' in wall and "saver_on" in wall and "All twenty-three are on one page" in sky.text, "the sky, the picture and the screensaver are set on the Wallpaper page")

    # ── safety ────────────────────────────────────────────────────────────────────────────────────────────────────────
    rules = {}
    for f in sorted((REPO / "polkit" / "actions").glob("*.policy")):
        for name, rule in re.findall(r'<action id="([^"]+)">(.*?)</action>', f.read_text(encoding="utf-8"), flags=re.S):
            rules[name] = re.search(r"<allow_active>([a-z_]+)<", rule).group(1)
    free = sorted(n for n, v in rules.items() if v == "yes")
    own = [n for n, v in rules.items() if v == "auth_self"]
    check(free == [f"com.nyxus.hwcaps.{v}" for v in ("backlight", "fan", "kbd-led", "platform-profile")] + [f"com.nyxus.pin.{v}" for v in ("account", "remove", "status", "verify")]
          and own == ["com.nyxus.pin.set"] and set(rules.values()) == {"yes", "auth_self", "auth_admin"}
          and "Lock screen PIN: set it Your own password Refused" in re.sub(r"\s+", " ", safety.text)
          and f"There are {len(rules)} such jobs" in safety.text and f"Eight jobs of {len(rules)} need no password" in safety.text and f"The other {len(rules) - len(free)} ask every time" in safety.text
          and f"{len(rules)} jobs, {len(rules)} permission rules" in safety.text, "the permission table is what polkit/actions/ says: eight free at the screen, setting a PIN asks for your own password, the rest ask", f"{len(rules)} rules, free {free}")
    held = [w for line in re.findall(r"^HoldPkg\s*=\s*(.+)$", read("iso-builder", "profile", "airootfs", "etc", "pacman.conf"), flags=re.M) for w in line.split()]
    check(len(held) == 18 and {"linux", "grub", "greetd", "hyprland", "networkmanager"} <= set(held) and f"and {len(held) - 5} other entries are protected" in safety.text,
          "the protected packages are the HoldPkg list", f"{len(held)}: {held}")
    hooks = REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "pacman.d" / "hooks"
    check(all("When = PreTransaction" in t and "AbortOnFail" in t for t in ((hooks / f"00-nyxus-guard-{k}.hook").read_text(encoding="utf-8") for k in ("upgrade", "remove"))),
          "both package guards run before a transaction and can stop it")
    undo = read("libexec", "nyxus-update-helper")
    check("UNDO ONE TRANSACTION" in undo and "REFUSED unless the recorded self-check verdict says" in undo and "systemd-inhibit" in read("libexec", "nyxus-updater-helper")
          and "refused unless the self-check found" in safety.text, "one update can be undone, the full way back is refused without cause, and sleep is held off during an update")
    store, cond = read("quickshell", "SettingsStore.qml"), read("quickshell", "condition-io.py")
    check("0600, 90 days, at most 2 MB" in store and "function undoChange" in store and "for 90 days" in safety.text and "BEFORE = timedelta(hours=72)" in cond and "three days before" in safety.text
          and "a hint, not proof" in read("quickshell", "Condition.qml") and "a hint, not proof" in safety.text, "Settings History and Time Bisect keep the days, and give the warning, that the page gives")

    print(f"test_show_page_craft: {'PASS' if not show.FAIL else f'FAIL ({show.FAIL})'} ({show.PASS} ok)")
    return 1 if show.FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
