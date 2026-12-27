#!/usr/bin/env python3
"""Tests for the 3-page Nyxus showcase ecosystem under docs/.

    python3 -m unittest -v tests/test_ecosystem_pages.py

Verifies:
  - docs/control-hub/index.html and docs/pocket/index.html exist with balanced
    HTML/SVG structure, strict default-src 'none' CSP, zero external resource
    URLs, and valid inline JavaScript syntax (via node --check when available).
  - Zero privacy leaks (generic /home/ and account/host/refuse-list checks,
    never hardcoding personal words) and zero mentions of the forbidden tunnel
    word across all three showcase pages and README.md.
  - All three showcase pages (docs/index.html, docs/control-hub/index.html,
    docs/pocket/index.html) cross-link cleanly, resolve via docs/check-assets.sh,
    and include plain YouTube (qmyNnICf97c, duV3TDRZ49k, @NyxusSuxyn), GitHub,
    and Install (#get) links with zero embedded iframes.
"""

from __future__ import annotations

from html.parser import HTMLParser
import os
from pathlib import Path
import pwd
import re
import shutil
import socket
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parent.parent
SUXYN_PAGE = REPO / "docs" / "index.html"
CONTROL_HUB_PAGE = REPO / "docs" / "control-hub" / "index.html"
POCKET_PAGE = REPO / "docs" / "pocket" / "index.html"
README = REPO / "README.md"

VOID_ELEMENTS = frozenset({
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
})


class _PageInspector(HTMLParser):
    """Lightweight HTML/SVG structure, CSP, resource, script, and link inspector."""

    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.stack: list[tuple[str, int]] = []
        self.mismatches: list[str] = []
        self.meta_csp: list[str] = []
        self.external_resources: list[str] = []
        self.iframes: list[str] = []
        self.style_blocks: list[str] = []
        self.script_blocks: list[str] = []
        self.hrefs: list[str] = []
        self.ids: set[str] = set()
        self._in_style = False
        self._in_script = False
        self._cur_script: list[str] = []

    @staticmethod
    def _is_external(value: str | None) -> bool:
        if not value:
            return False
        v = value.strip().lower()
        return v.startswith(("http://", "https://", "//"))

    def handle_startendtag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        self._inspect_attrs(tag.lower(), dict(attrs))

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        t = tag.lower()
        attr_map = dict(attrs)
        self._inspect_attrs(t, attr_map)

        if t not in VOID_ELEMENTS:
            self.stack.append((t, self.getpos()[0]))

        if t == "style":
            self._in_style = True
        elif t == "script":
            self._in_script = True
            self._cur_script = []

    def handle_endtag(self, tag: str) -> None:
        t = tag.lower()
        if t in VOID_ELEMENTS:
            return
        if not self.stack or self.stack[-1][0] != t:
            top = self.stack[-1] if self.stack else None
            self.mismatches.append(f"line {self.getpos()[0]}: unexpected </{t}> (stack top: {top})")
        else:
            self.stack.pop()

        if t == "style":
            self._in_style = False
        elif t == "script":
            self._in_script = False
            self.script_blocks.append("".join(self._cur_script))
            self._cur_script = []

    def handle_data(self, data: str) -> None:
        if self._in_style:
            self.style_blocks.append(data)
        if self._in_script:
            self._cur_script.append(data)

    def _inspect_attrs(self, tag: str, attr_map: dict[str, str | None]) -> None:
        if attr_map.get("id"):
            self.ids.add(attr_map["id"])
        if tag == "a" and attr_map.get("href") is not None:
            self.hrefs.append(attr_map["href"] or "")
        if tag == "iframe":
            self.iframes.append(f"<iframe src={attr_map.get('src')!r}>")
        if tag == "meta" and (attr_map.get("http-equiv") or "").lower() == "content-security-policy":
            self.meta_csp.append(attr_map.get("content") or "")
        elif tag == "script" and attr_map.get("src"):
            self.external_resources.append(f"<script src={attr_map['src']!r}>")
        elif tag == "link":
            rel = (attr_map.get("rel") or "").lower()
            href = attr_map.get("href") or ""
            if "stylesheet" in rel or "preload" in rel or "preconnect" in rel or self._is_external(href):
                self.external_resources.append(f"<link rel={rel!r} href={href!r}>")
        elif tag in ("img", "iframe", "audio", "video", "source", "embed") and self._is_external(attr_map.get("src")):
            self.external_resources.append(f"<{tag} src={attr_map['src']!r}>")
        elif tag == "object" and self._is_external(attr_map.get("data")):
            self.external_resources.append(f"<object data={attr_map['data']!r}>")


def _privacy_refuse_tokens() -> list[str]:
    """Build generic privacy refuse tokens without hardcoding personal words."""
    tokens = {"/home/", "/users/", "@gmail.", "@icloud.", "@proton"}
    generic_hosts = {"localhost", "sandbox", "runner", "builder", "container"}
    for candidate in (
        pwd.getpwuid(os.getuid()).pw_name,
        socket.gethostname().split(".")[0],
        os.environ.get("USER", ""),
    ):
        low = candidate.lower()
        if len(low) >= 5 and low not in generic_hosts:
            tokens.add(low)

    refuse_paths = []
    env_file = os.environ.get("NYXUS_PRIVACY_REFUSE_FILE")
    if env_file:
        refuse_paths.append(Path(env_file))
    locked_list = Path.home() / ".config" / "nyxus-board-32" / "locked-words.list"
    if locked_list.is_file():
        refuse_paths.append(locked_list)

    for path in refuse_paths:
        try:
            for line in path.read_text(encoding="utf-8").splitlines():
                word = line.strip().lower()
                if len(word) >= 4 and not word.startswith("#"):
                    tokens.add(word)
        except OSError:
            pass

    return sorted(tokens)


class EcosystemPagesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.pages: dict[str, tuple[Path, str, _PageInspector]] = {}
        for key, path in (
            ("suxyn", SUXYN_PAGE),
            ("control-hub", CONTROL_HUB_PAGE),
            ("pocket", POCKET_PAGE),
        ):
            text = path.read_text(encoding="utf-8")
            parser = _PageInspector()
            parser.feed(text)
            parser.close()
            cls.pages[key] = (path, text, parser)
        cls.readme_text = README.read_text(encoding="utf-8")

    def test_new_pages_exist_and_have_balanced_structure(self) -> None:
        for key in ("control-hub", "pocket"):
            path, html, parser = self.pages[key]
            with self.subTest(page=key):
                self.assertTrue(path.is_file(), f"Missing page: {path}")
                self.assertTrue(html.lstrip().startswith("<!DOCTYPE html>"))
                self.assertEqual(parser.mismatches, [], f"HTML/SVG mismatches in {key}: {parser.mismatches}")
                self.assertEqual(parser.stack, [], f"Unclosed tags in {key}: {parser.stack}")

    def test_strict_csp_and_zero_external_resources(self) -> None:
        for key in ("control-hub", "pocket"):
            _path, _html, parser = self.pages[key]
            with self.subTest(page=key):
                self.assertTrue(
                    any("default-src 'none'" in csp for csp in parser.meta_csp),
                    f"{key}: expected strict Content-Security-Policy with default-src 'none'",
                )
                self.assertEqual(
                    parser.external_resources,
                    [],
                    f"{key}: unexpected external resources: {parser.external_resources}",
                )
                css = "\n".join(parser.style_blocks)
                self.assertIsNone(re.search(r"@import\b", css, re.IGNORECASE))
                self.assertIsNone(re.search(r"url\(\s*['\"]?(?:https?:)?//", css, re.IGNORECASE))
                self.assertIsNone(re.search(r"@font-face\b", css, re.IGNORECASE))

        for key, (_path, _html, parser) in self.pages.items():
            with self.subTest(no_iframes=key):
                self.assertEqual(parser.iframes, [], f"{key}: iframes are forbidden: {parser.iframes}")

    def test_inline_js_syntax_valid(self) -> None:
        node = shutil.which("node")
        if not node:
            self.skipTest("node not installed")

        self.assertEqual(self.pages["control-hub"][2].script_blocks, [], "the short Control Hub page runs no script, as it says")
        for key in ("pocket",):
            _path, _html, parser = self.pages[key]
            self.assertGreaterEqual(len(parser.script_blocks), 1, f"{key}: expected inline <script>")
            for idx, js in enumerate(parser.script_blocks):
                with self.subTest(page=key, script_index=idx):
                    with tempfile.NamedTemporaryFile("w", suffix=".js", encoding="utf-8", delete=False) as tf:
                        tf.write(js)
                        tmp_path = tf.name
                    try:
                        proc = subprocess.run([node, "--check", tmp_path], capture_output=True, text=True)
                        self.assertEqual(proc.returncode, 0, f"{key} script[{idx}] JS error:\n{proc.stderr}")
                    finally:
                        os.unlink(tmp_path)

    def test_zero_privacy_leaks_and_zero_forbidden_tunnel_word(self) -> None:
        refuse = _privacy_refuse_tokens()
        targets = [(key, text) for key, (_p, text, _i) in self.pages.items()] + [("README.md", self.readme_text)]
        for label, body in targets:
            lower = body.lower()
            with self.subTest(target=label):
                for token in refuse:
                    self.assertNotIn(token, lower, f"{label}: leaked private token {token!r}")
                self.assertNotIn("funnel", lower, f"{label}: forbidden word found")

    def test_cross_links_and_required_external_links(self) -> None:
        expected_cross = {
            "suxyn": {"control-hub/", "pocket/"},
            "control-hub": {"../", "./", "../pocket/"},
            "pocket": {"../", "../control-hub/", "./"},
        }
        required_youtube = (
            "https://youtu.be/qmyNnICf97c",
            "https://youtu.be/duV3TDRZ49k",
            "https://www.youtube.com/@NyxusSuxyn",
        )
        for key, (_path, _html, parser) in self.pages.items():
            href_set = set(parser.hrefs)
            with self.subTest(page=key):
                for rel in expected_cross[key]:
                    self.assertIn(rel, href_set, f"{key}: missing ecosystem cross-link {rel!r}")
                # The front page shows, docs/details/ explains: the two older films are linked there (T-0271).
                films = href_set | set(re.findall(r'href="([^"]+)"', (REPO / "docs/details/index.html").read_text(encoding="utf-8"))) if key == "suxyn" else href_set
                for yt in required_youtube:
                    self.assertIn(yt, films, f"{key}: missing plain YouTube link {yt!r}")
                self.assertIn("#get", href_set, f"{key}: missing #get Install link")
                self.assertIn("get", parser.ids, f"{key}: missing id='get' section")
                self.assertTrue(
                    any(h.startswith("https://github.com/Joeythekidd/") for h in href_set),
                    f"{key}: missing GitHub link",
                )

        # Control Hub and Pocket link to both repos.
        for key in ("control-hub", "pocket"):
            href_set = set(self.pages[key][2].hrefs)
            self.assertIn("https://github.com/Joeythekidd/Nyxus-Control-Hub", href_set)
            self.assertIn("https://github.com/Joeythekidd/Nyxus-Suxyn", href_set)

        # README includes Watch it section + showcase URLs.
        for needle in (
            "## Watch it",
            "https://youtu.be/qmyNnICf97c",
            "https://youtu.be/duV3TDRZ49k",
            "https://www.youtube.com/@NyxusSuxyn",
            "https://nyxussuxyn.com/control-hub/",
            "https://nyxussuxyn.com/pocket/",
        ):
            self.assertIn(needle, self.readme_text, f"README.md missing {needle!r}")

    def test_interactive_sections_present(self) -> None:
        # T-0084: the Hub has a page of its own, kept in its own repository. The one here is short and leads to it.
        ch_html, ch_parser = self.pages["control-hub"][1], self.pages["control-hub"][2]
        self.assertIn("https://joeythekidd.github.io/Nyxus-Control-Hub/", ch_parser.hrefs)
        self.assertLess(len(ch_html), 12_000, "a second copy of the Hub's page would go stale here")
        for key in ("control-hub", "pocket"):
            self.assertNotRegex(self.pages[key][1], re.compile(r"\b(?:gemini|codex|copilot|chatgpt|grok|antigravity|opus|sonnet)\b", re.I))

        pk_html, pk_parser = self.pages["pocket"][1], self.pages["pocket"][2]
        for sec in ("demo", "security", "autostart", "get"):
            self.assertIn(sec, pk_parser.ids, f"pocket: missing section #{sec}")
        for tab in ("now", "agents", "messages", "queue"):
            self.assertIn(f'data-pocket-tab="{tab}"', pk_html)
        for detail in (
            "127.0.0.1:8377",
            "tailscale serve",
            "scrypt",
            "pocket-audit.log",
            "--pocket-setup",
            "nyxus-pocket.service",
            "ConditionPathExists",
            "NoNewPrivileges=yes",
            "UMask=0077",
            "install-pocket-service.sh",
            "Add to Home Screen",
        ):
            self.assertIn(detail, pk_html, f"pocket: missing expected technical detail {detail!r}")

    def test_check_assets_passes_all_three_pages(self) -> None:
        proc = subprocess.run(
            [
                "bash",
                str(REPO / "docs" / "check-assets.sh"),
                "docs/index.html",
                "docs/control-hub/index.html",
                "docs/pocket/index.html",
            ],
            capture_output=True,
            text=True,
            cwd=REPO,
        )
        self.assertEqual(proc.returncode, 0, f"check-assets.sh failed:\n{proc.stdout}\n{proc.stderr}")
        self.assertIn("RESULT: PASS", proc.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
