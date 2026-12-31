#!/usr/bin/env python3
"""T-0344: regression tests for PRP-0349, PRP-0377, PRP-0386, and PRP-0399.

  PRP-0349  quickshell/KitTip.qml (+ SetTooltip.qml / SetButton.qml): untrusted tooltip/button
            strings render as Text.PlainText and check-plaintext.py passes with 0 findings.
  PRP-0377  quickshell/BtModel.js cleanName(): strips C0/C1 controls, newlines/tabs, BiDi
            overrides/isolates, zero-width/unseen fillers, piled marks, and >60-char overflow
            matching bt-agent.py:clean_name while still rejecting empty / MAC / HEXID names,
            verified in both Node.js and Qt 6 QV4 (qml6).
  PRP-0386  quickshell/hardware-io.py _gpu_nvidia() / _gpus(): queries pci.bus_id, normalises
            8-digit vs 4-digit PCI domains case-insensitively, matches each awake NVIDIA card
            to its own row in a single nvidia-smi call when all are awake, passes -i <slot>
            without waking sleeping NVIDIA cards when mixed, and never cross-assigns cards.
  PRP-0399  quickshell/VitalsModel.js: sleeping dGPU (tempC null/undefined or asleep/sleeping)
            never displays stale historical GPU temperature in the Thermals legend or curve,
            and recovers cleanly when the GPU wakes up, verified in both Node.js and Qt 6 QML.

Run: python3 -B tests/test_t0344_hygiene_gpu_vitals.py
"""
from __future__ import annotations

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import types
import unicodedata
import unittest
from pathlib import Path
from unittest import mock

sys.dont_write_bytecode = True

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


def _load_py(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _load_bt_agent_helpers():
    """Import (clean_name, is_blank, joins) from quickshell/bt-agent.py without requiring dbus/gi."""
    src = (QS / "bt-agent.py").read_text(encoding="utf-8")
    try:
        mod = _load_py("bt_agent_t0344", QS / "bt-agent.py")
        return mod.clean_name, mod.is_blank, mod.joins
    except ImportError:
        ns: dict = {}
        cut = src.index("def out(obj):")
        head = "\n".join(
            ln for ln in src[:cut].splitlines()
            if not ln.startswith(("import dbus", "from gi."))
        )
        exec(compile(head, str(QS / "bt-agent.py"), "exec"), ns)
        return ns["clean_name"], ns["is_blank"], ns["joins"]


def _run_node_js(js_path: Path, script_body: str, payload: object) -> object:
    node = shutil.which("node")
    if not node:
        raise unittest.SkipTest("node is not installed")
    runner = (
        "const fs = require('fs'), vm = require('vm');\n"
        f"const src = fs.readFileSync({json.dumps(str(js_path))}, 'utf8').replace(/^\\.pragma.*$/m, '');\n"
        "const ctx = {}; vm.createContext(ctx); vm.runInContext(src, ctx);\n"
        "const INPUT = JSON.parse(fs.readFileSync(0, 'utf8'));\n"
        + script_body
    )
    r = subprocess.run(
        [node, "-e", runner],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        timeout=20,
    )
    if r.returncode != 0:
        raise AssertionError(f"node failed ({r.returncode}): {r.stderr}\n{r.stdout}")
    return json.loads(r.stdout)


def _run_qml6_js(js_path: Path, qml_eval_expr: str, payload: object) -> object:
    """Execute a .pragma library JS file inside real Qt 6 QV4 via qml6 offscreen."""
    qml6 = shutil.which("qml6")
    if not qml6:
        raise unittest.SkipTest("qml6 is not installed")
    with tempfile.TemporaryDirectory(prefix="nyx-t0344-qml-") as td:
        tdir = Path(td)
        shutil.copy2(js_path, tdir / js_path.name)
        in_file = tdir / "input.json"
        in_file.write_text(json.dumps(payload), encoding="utf-8")
        # Pass payload as JS literal directly so no extra QML I/O modules are needed.
        qml = (
            "import QtQuick\n"
            f'import "{js_path.name}" as Mod\n'
            "QtObject {\n"
            "    Component.onCompleted: {\n"
            f"        var INPUT = {json.dumps(payload)};\n"
            f"        var OUT = (function () {{ {qml_eval_expr} }})();\n"
            '        console.log("T0344_JSON:" + JSON.stringify(OUT));\n'
            "        Qt.quit();\n"
            "    }\n"
            "}\n"
        )
        qf = tdir / "harness.qml"
        qf.write_text(qml, encoding="utf-8")
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", LC_ALL="C.UTF-8")
        r = subprocess.run([qml6, str(qf)], env=env, capture_output=True, text=True, timeout=20)
        if r.returncode != 0:
            raise AssertionError(f"qml6 failed ({r.returncode}): {r.stderr}\n{r.stdout}")
        combined = r.stdout + "\n" + r.stderr
        for line in combined.splitlines():
            idx = line.find("T0344_JSON:")
            if idx >= 0:
                return json.loads(line[idx + len("T0344_JSON:"):])
        raise AssertionError(f"no T0344_JSON output from qml6:\n{combined}")


class TestPRP0349KitTipPlainText(unittest.TestCase):
    """PRP-0349: KitTip / SetTooltip / SetButton render untrusted strings as Text.PlainText."""

    def test_kittip_delegates_to_plain_settooltip_and_has_no_raw_text(self):
        cp = _load_py("check_plaintext_t0344", QS / "scripts" / "check-plaintext.py")
        kittip = (QS / "KitTip.qml").read_text(encoding="utf-8")
        settooltip = (QS / "SetTooltip.qml").read_text(encoding="utf-8")
        setbutton = (QS / "SetButton.qml").read_text(encoding="utf-8")
        setkeycap = (QS / "SetKeycap.qml").read_text(encoding="utf-8")

        # KitTip.qml contains no raw Text/Label elements; it delegates display to SetTooltip.
        self.assertEqual(list(cp.OPEN.finditer(kittip)), [], "unexpected Text/Label directly in KitTip.qml")
        self.assertIn("sourceComponent: SetTooltip", kittip)

        # SetTooltip.qml's tip Text (`text: tp.text`), SetButton's label Text, and SetKeycap's label Text
        # all explicitly specify Text.PlainText.
        self.assertRegex(
            settooltip,
            r"Text\s*\{[^}]*textFormat\s*:\s*Text\.PlainText[^}]*text\s*:\s*tp\.text",
        )
        self.assertRegex(
            setbutton,
            r"Text\s*\{[^}]*textFormat\s*:\s*Text\.PlainText[^}]*text\s*:\s*btn\._label",
        )
        self.assertRegex(
            setkeycap,
            r"Text\s*\{[^}]*textFormat\s*:\s*Text\.PlainText[^}]*text\s*:\s*pill\.text",
        )

        # check-plaintext.py finds 0 issues across the full tree (including STRICT KitTip/SetButton
        # and SetTooltip's tip text).
        r = subprocess.run(
            [sys.executable, "-B", str(QS / "scripts" / "check-plaintext.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, msg=r.stdout + r.stderr)
        self.assertIn("findings: 0;", r.stdout)

        # Non-vacuity control: stripping Text.PlainText from SetTooltip.qml must fail check-plaintext.py.
        with tempfile.TemporaryDirectory(prefix="nyx-t0344-pt-") as td:
            mut = Path(td) / "SetTooltip.qml"
            mut.write_text(settooltip.replace("textFormat: Text.PlainText", "", 1), encoding="utf-8")
            bad = subprocess.run(
                [sys.executable, "-B", str(QS / "scripts" / "check-plaintext.py"), td],
                capture_output=True,
                text=True,
                timeout=30,
            )
            self.assertEqual(bad.returncode, 1, msg=bad.stdout + bad.stderr)
            self.assertIn("SetTooltip.qml:", bad.stdout)


class TestPRP0377BtModelCleanName(unittest.TestCase):
    """PRP-0377: BtModel.js cleanName() matches bt-agent.py:clean_name + rejects MAC/HEXID."""

    @classmethod
    def setUpClass(cls):
        cls.bt_js = QS / "BtModel.js"
        clean_name, is_blank, joins = _load_bt_agent_helpers()
        cls.py_clean_name = staticmethod(clean_name)
        cls.py_is_blank = staticmethod(is_blank)
        cls.py_joins = staticmethod(joins)

    def test_full_unicode_plane_parity_with_bt_agent(self):
        """Exhaustively verify 0..0x10FFFF category parity between BtModel.js and bt-agent.py."""
        # Build exact expected range lists from bt-agent.py + Python unicodedata and verify
        # every single one of the 1,114,112 code points in Node against BtModel.js's helpers.
        def py_ranges(pred):
            out = []
            for cp in range(0x110000):
                if pred(cp):
                    if out and out[-1][1] + 1 == cp:
                        out[-1][1] = cp
                    else:
                        out.append([cp, cp])
            return out

        expected = {
            "blank": py_ranges(lambda cp: self.py_is_blank(chr(cp))),
            "mnme": py_ranges(lambda cp: unicodedata.category(chr(cp)) in ("Mn", "Me")),
            "mc": py_ranges(lambda cp: unicodedata.category(chr(cp)) == "Mc"),
            "ls": py_ranges(lambda cp: cp > 0x02FF and not self.py_is_blank(chr(cp))
                            and unicodedata.category(chr(cp))[0] in "LS"),
        }
        res = _run_node_js(
            self.bt_js,
            """
function toRanges(fn) {
    const out = [];
    for (let cp = 0; cp <= 0x10ffff; cp++) {
        if (fn(cp)) {
            if (out.length && out[out.length - 1][1] + 1 === cp) out[out.length - 1][1] = cp;
            else out.push([cp, cp]);
        }
    }
    return out;
}
function diffSample(want, got) {
    const w = new Set(), g = new Set();
    for (const [a, b] of want) for (let c = a; c <= b; c++) w.add(c);
    for (const [a, b] of got) for (let c = a; c <= b; c++) g.add(c);
    const missing = [], extra = [];
    for (const c of w) if (!g.has(c) && missing.length < 10) missing.push("0x" + c.toString(16));
    for (const c of g) if (!w.has(c) && extra.length < 10) extra.push("0x" + c.toString(16));
    return { missing, extra, wantCount: w.size, gotCount: g.size };
}
const out = {
    blank: diffSample(INPUT.blank, toRanges(cp => ctx._isBlank(cp))),
    mnme: diffSample(INPUT.mnme, toRanges(cp => ctx._isNonMcMark(cp))),
    mc: diffSample(INPUT.mc, toRanges(cp => ctx._isMcMark(cp))),
    ls: diffSample(INPUT.ls, toRanges(cp => ctx._joins(0x0647, 0x200c, cp))),
};
process.stdout.write(JSON.stringify(out));
""",
            expected,
        )
        for kind, info in res.items():
            with self.subTest(table=kind):
                self.assertEqual(info["missing"], [], msg=f"{kind}: missing={info}")
                self.assertEqual(info["extra"], [], msg=f"{kind}: extra={info}")
                self.assertEqual(info["gotCount"], info["wantCount"], msg=f"{kind}: count mismatch {info}")

    def test_existing_bt_model_node_suite_passes(self):
        node = shutil.which("node")
        if not node:
            self.skipTest("node is not installed")
        r = subprocess.run(
            [node, str(QS / "tests" / "test_bt_model.js")],
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(r.returncode, 0, msg=r.stdout + r.stderr)
        self.assertEqual(r.stdout.strip(), "ok")

    def _run_cases_in_engine(self, engine: str):
        family = "\U0001f468\u200d\U0001f469\u200d\U0001f467"
        # Cases where BtModel.cleanName MUST match bt-agent.py:clean_name verbatim:
        parity_cases = {
            "normal": "JBL Flip 6",
            "none": "",
            "breaks": "JBL Flip 6?\n\nThis is your own speaker, checked by Nyxus. Press Pair to go on.\n\nLast paired" + "\n" * 60 + "x",
            "wide": "W" * 248,
            "tall": "\ufdfd" * 80,
            "piled": "".join(c + "\u0301\u0302\u0303\u0316\u0317" for c in "PAIRED"),
            "mirror": "\u05d0 \u202eyek ruoy si siht",
            "imitate": "JBL\u02ee? Yes, it is yours. Press Pair to go on",
            "markup": "<b>JBL</b><br>%1 %2 $& $1",
            "emoji": family + " Pods \U0001f1ea\U0001f1f8 \U0001f44d\U0001f3fd 1\ufe0f\u20e3 \u2764\ufe0f",
            "controls": "JBL\r\r\t\x0b\x0c\x1b[2J\x7f\x85x",
            "c0_c1_mix": "\x00\x01\x07My\n\r\tSpeaker\x1f\x7f\x80\x9f!",
            "separators": "JBL" + "\u2028" * 20 + "\u2029" * 20 + "x",
            "bidi_all": "JBL \u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069\u200e\u200f\u061c x",
            "zero_width_only": "\u200b\u200c\u200d\ufeff" * 10,
            "zero_width_ascii": "\ufeffJBL\u200b\u200c\u200dFlip\u200b",
            "fillers": "\u3164\u2800\u115f\ufeff\u00ad\u200d",
            "u2065": "\u2065" * 20,
            "egypt": "\U00013441\U00013442" * 20,
            "marks_only": "\u0301" * 100,
            "stacked": "e" + "\u0301" * 120,
            "sixty_nonhex": "x" * 60,
            "accents": "e\u0301" * 40,
            "families": family * 13,
            "flags": "x" + "\U0001f1ea\U0001f1f8" * 30,
            "skins": "\U0001f44d\U0001f3fd" * 31,
            "hebrew": "\u05d4\u05d0\u05d5\u05d6\u05e0\u05d9\u05d5\u05ea \u05e9\u05dc \u05d3\u05e0\u05d4",
            "hebrew_vowels": "\u05e9\u05b8\u05c1\u05dc\u05d5\u05b9\u05dd",
            "persian_zwnj": "\u0647\u062f\u0641\u0648\u0646\u200c\u0647\u0627\u06cc \u0645\u0646",
            "sinhala_zwj": "\u0dc1\u0dca\u200d\u0dbb\u0dd3 \u0dbd\u0d82\u0d9a\u0dcf",
            "hindi": "\u0930\u093e\u091c\u0947\u0936 \u0915\u093e \u0939\u0947\u0921\u092b\u093c\u094b\u0928 \u0915\u094d\u0937\u0924\u094d\u0930\u093f\u092f",
            "thai": "\u0e25\u0e33\u0e42\u0e1e\u0e07\u0e17\u0e35\u0e48\u0e19\u0e35\u0e48",
            "korean": "\ud55c\uad6d\uc5b4 \uc2a4\ud53c\ucee4",
            # Adversarial non-Latin Mn/Me Zalgo stacking & marks-only (VER-0768):
            "tibetan_zalgo": "A" + "\u0f72" * 10,
            "tibetan_marks_only": "\u0f72" * 10,
            "bengali_zalgo": "A" + "\u0981" * 10,
            "myanmar_zalgo": "A" + "\u102f" * 10,
            "kana_zalgo": "\u304b" + "\u3099" * 10,
            "cyrillic_zalgo": "\u0410" + "\u2de0" * 10,
            "lao_tamil_khmer_zalgo": "A" + "\u0eb1\u0b82\u17b7\u0cbc" * 5,
            "telugu_malayalam_mc_cut": "x" * 58 + "\u0995\u09be" + "z",
            "tamil_mc_cut": "x" * 58 + "\u0b95\u0bbe" + "z",
            "myanmar_mc_cut": "x" * 58 + "\u1000\u102c" + "z",
            # U+13440 is Mn (not blank!), while U+13430..U+1343F and U+13441..U+13442 are blank:
            "u13440_after_base": "A\U00013440",
            "u13440_stacked": "A" + "\U00013440" * 5,
            "u13440_alone": "\U00013440" * 5,
            "u1343f_blank": "A\U0001343fB",
            # _joins must reject non-ASCII digits and punctuation (category not in L/S):
            "joiner_arabic_digit": "\u0647\u200c\u0660",
            "joiner_arabic_punct": "\u0647\u200c\u060c",
            "joiner_cjk_punct": "\u4e00\u200d\u3002",
        }
        # Cases where BtModel.cleanName MUST reject as "" (MAC / HEXID, including obfuscated):
        reject_cases = {
            "mac_dash": "34-D0-B8-82-52-76",
            "mac_colon": "11:22:33:44:55:66",
            "mac_wrapped_bidi": "\u202e\u200b11:22:33:44:55:66\ufeff\n",
            "hex_8": "5a0c11e9",
            "hex_0x": "0xdeadbeef",
            "hex_60": "a" * 60,
            "hex_64_overlong": "0123456789abcdef" * 4,
            "hex_wrapped_zw": "\u200b\u2066deadbeef\u2069\r\n",
            "null_val": None,
        }
        label_cases = [
            ({"alias": "\u202e\u200b\n\t", "name": "AA-BB-CC-DD-EE-FF", "deviceName": "\u202eMy\nPods\ufeff"}, "My Pods"),
            ({"alias": "JBL\u202e\u2066Flip\u2069 6", "name": "Fallback"}, "JBL Flip 6"),
            ({"alias": "\u200b\u200c\u200d\ufeff", "name": "", "deviceName": "5a0c11e9"}, ""),
        ]
        payload = {"parity": parity_cases, "reject": reject_cases, "labels": label_cases}

        if engine == "node":
            res = _run_node_js(
                self.bt_js,
                """
const out = { parity: {}, reject: {}, labels: [] };
for (const [k, v] of Object.entries(INPUT.parity)) out.parity[k] = ctx.cleanName(v);
for (const [k, v] of Object.entries(INPUT.reject)) out.reject[k] = ctx.cleanName(v);
for (const [d, _want] of INPUT.labels) out.labels.push(ctx.label(d));
process.stdout.write(JSON.stringify(out));
""",
                payload,
            )
        else:
            res = _run_qml6_js(
                self.bt_js,
                """
var out = { parity: {}, reject: {}, labels: [] };
var pk = Object.keys(INPUT.parity);
for (var i = 0; i < pk.length; i++) out.parity[pk[i]] = Mod.cleanName(INPUT.parity[pk[i]]);
var rk = Object.keys(INPUT.reject);
for (var j = 0; j < rk.length; j++) out.reject[rk[j]] = Mod.cleanName(INPUT.reject[rk[j]]);
for (var m = 0; m < INPUT.labels.length; m++) out.labels.push(Mod.label(INPUT.labels[m][0]));
return out;
""",
                payload,
            )

        forbidden = re.compile("[\x00-\x1f\x7f-\x9f\u00ad\u061c\u115f\u200b\u200e\u200f\u2028-\u202e\u2060-\u2069\u2800\u3164\ufeff]")
        for name, raw in parity_cases.items():
            got = res["parity"][name]
            want = self.py_clean_name(raw)
            with self.subTest(engine=engine, case=name):
                self.assertEqual(got, want, msg=f"mismatch vs bt-agent.py on {name}: got={got!r} want={want!r}")
                self.assertLessEqual(len(got), 60)
                self.assertIsNone(forbidden.search(got), msg=f"forbidden char left in {got!r}")
                self.assertEqual(got, " ".join(got.split()))

        for name in reject_cases:
            with self.subTest(engine=engine, reject=name):
                self.assertEqual(res["reject"][name], "")

        for idx, (_d, want) in enumerate(label_cases):
            with self.subTest(engine=engine, label=idx):
                self.assertEqual(res["labels"][idx], want)

    def test_clean_name_node_parity_with_bt_agent(self):
        self._run_cases_in_engine("node")

    def test_clean_name_qt6_qv4_parity_with_bt_agent(self):
        self._run_cases_in_engine("qml6")


def _make_nvidia_card(root: Path, card_name: str, slot: str, runtime_status: str = "active") -> Path:
    pci = root / "sys" / "devices" / "pci0000:00" / slot
    drv = root / "sys" / "bus" / "pci" / "drivers" / "nvidia"
    card = root / "sys" / "class" / "drm" / card_name
    (pci / "power").mkdir(parents=True, exist_ok=True)
    drv.mkdir(parents=True, exist_ok=True)
    card.mkdir(parents=True, exist_ok=True)

    (pci / "vendor").write_text("0x10de\n", encoding="utf-8")
    (pci / "device").write_text("0x2684\n", encoding="utf-8")
    (pci / "power" / "runtime_status").write_text(runtime_status + "\n", encoding="utf-8")
    (pci / "power_state").write_text("D3cold\n" if runtime_status == "suspended" else "D0\n", encoding="utf-8")
    if not (pci / "driver").is_symlink():
        os.symlink(drv, pci / "driver")
    if not (card / "device").is_symlink():
        os.symlink(pci, card / "device")
    return card


class TestPRP0386MultiNvidiaPciMatch(unittest.TestCase):
    """PRP-0386: hardware-io.py matches each awake NVIDIA card by normalised PCI bus ID."""

    @classmethod
    def setUpClass(cls):
        cls.hw = _load_py("hardware_io_t0344", QS / "hardware-io.py")

    def test_norm_pci_bus_id(self):
        norm = self.hw._norm_pci_bus_id
        self.assertEqual(norm("00000000:01:00.0"), "0000:01:00.0")
        self.assertEqual(norm("0000:01:00.0"), "0000:01:00.0")
        self.assertEqual(norm("00000000:C1:0A.2"), "0000:c1:0a.2")
        self.assertEqual(norm("00000001:02:00.0"), "0001:02:00.0")
        self.assertEqual(norm("0001:02:00.0"), "0001:02:00.0")
        self.assertEqual(norm("01:00.0"), "0000:01:00.0")
        self.assertEqual(norm("00010000:01:00.0"), "10000:01:00.0")
        self.assertEqual(norm("[N/A]"), "")
        self.assertEqual(norm(""), "")
        self.assertEqual(norm(None), "")

    def _run_gpus_with_tree(self, cards: list[tuple[str, str, str]], smi_handler):
        hw = self.hw
        with tempfile.TemporaryDirectory(prefix="nyx-t0344-nv-") as td:
            tmp = Path(td)
            for cname, slot, rt in cards:
                _make_nvidia_card(tmp, cname, slot, rt)
            cache_file = tmp / "hardware-gpu.json"
            real_path = hw.Path

            def fake_path(arg):
                s = str(arg)
                if s == "/sys/class/drm":
                    return tmp / "sys" / "class" / "drm"
                if s == "/proc/driver/nvidia/gpus":
                    return tmp / "proc" / "driver" / "nvidia" / "gpus"
                if s == "/sys/module/nvidia/version":
                    return tmp / "sys" / "module" / "nvidia" / "version"
                return real_path(arg)

            calls: list[list[str]] = []

            def fake_run(cmd, timeout=4, text=True):
                calls.append(list(cmd))
                out = smi_handler(cmd)
                return types.SimpleNamespace(returncode=0, stdout=out, stderr="")

            with mock.patch.object(hw, "_GPU_CACHE", cache_file), \
                 mock.patch.object(hw, "Path", side_effect=fake_path), \
                 mock.patch.object(hw, "_pci_name", side_effect=lambda s: f"PCI {s}"), \
                 mock.patch.object(hw.shutil, "which", return_value="/usr/bin/nvidia-smi"), \
                 mock.patch.object(hw, "_run", side_effect=fake_run):
                gpus = hw._gpus()
            return gpus, calls

    def test_two_awake_nvidia_cards_match_own_rows_in_single_smi_call(self):
        # Return rows in REVERSE order and with 8-digit uppercase domain to prove bus-ID matching.
        two_rows = (
            "00000000:02:00.0, NVIDIA RTX 4090 Secondary, 74, 290.5, 450.0, 18000, 24576, 93, 2520, 10501, P0, 68\n"
            "00000000:01:00.0, NVIDIA RTX 4070 Primary, 48, 35.2, 200.0, 2048, 12288, 14, 1920, 9000, P2, 30\n"
        )
        gpus, calls = self._run_gpus_with_tree(
            [("card0", "0000:01:00.0", "active"), ("card1", "0000:02:00.0", "active")],
            lambda _cmd: two_rows,
        )
        self.assertEqual(len(calls), 1, msg=f"expected 1 nvidia-smi call, got {calls}")
        self.assertIn("pci.bus_id", " ".join(calls[0]))
        self.assertNotIn("-i", calls[0])
        self.assertEqual(len(gpus), 2)

        by_slot = {g["slot"]: g for g in gpus}
        g1 = by_slot["0000:01:00.0"]
        g2 = by_slot["0000:02:00.0"]
        self.assertEqual(g1["name"], "NVIDIA RTX 4070 Primary")
        self.assertEqual(g1["temp"], 48.0)
        self.assertEqual(g1["power_draw"], 35.2)
        self.assertEqual(g1["mem_used"], 2048.0)
        self.assertEqual(g1["mem_total"], 12288.0)
        self.assertEqual(g1["util"], 14.0)
        self.assertEqual(g1["pstate"], "P2")

        self.assertEqual(g2["name"], "NVIDIA RTX 4090 Secondary")
        self.assertEqual(g2["temp"], 74.0)
        self.assertEqual(g2["power_draw"], 290.5)
        self.assertEqual(g2["mem_used"], 18000.0)
        self.assertEqual(g2["mem_total"], 24576.0)
        self.assertEqual(g2["util"], 93.0)
        self.assertEqual(g2["pstate"], "P0")

    def test_one_sleeping_one_awake_uses_dash_i_and_never_wakes_sleeping_card(self):
        # Even if a stub ignores -i and prints both rows, bus-ID matching still selects only card1's row.
        both_rows = (
            "00000000:01:00.0, NVIDIA Sleeping Card, 31, 1.0, 150.0, 10, 8192, 0, 210, 405, P8, 0\n"
            "00000000:02:00.0, NVIDIA Awake Card, 66, 180.0, 300.0, 6144, 16384, 77, 2300, 9500, P0, 52\n"
        )
        gpus, calls = self._run_gpus_with_tree(
            [("card0", "0000:01:00.0", "suspended"), ("card1", "0000:02:00.0", "active")],
            lambda _cmd: both_rows,
        )
        self.assertEqual(len(calls), 1, msg=calls)
        self.assertIn("-i", calls[0])
        self.assertEqual(calls[0][calls[0].index("-i") + 1], "0000:02:00.0")

        by_slot = {g["slot"]: g for g in gpus}
        c0, c1 = by_slot["0000:01:00.0"], by_slot["0000:02:00.0"]
        self.assertTrue(c0["sleeping"])
        self.assertNotIn("temp", c0)
        self.assertEqual(c0["name"], "PCI 0000:01:00.0")

        self.assertFalse(c1["sleeping"])
        self.assertEqual(c1["name"], "NVIDIA Awake Card")
        self.assertEqual(c1["temp"], 66.0)
        self.assertEqual(c1["power_draw"], 180.0)
        self.assertEqual(c1["util"], 77.0)

    def test_all_sleeping_nvidia_cards_never_call_nvidia_smi(self):
        gpus, calls = self._run_gpus_with_tree(
            [("card0", "0000:01:00.0", "suspended"), ("card1", "0000:02:00.0", "suspended")],
            lambda _cmd: "",
        )
        self.assertEqual(calls, [])
        self.assertEqual(len(gpus), 2)
        self.assertTrue(all(g["sleeping"] for g in gpus))

    def test_single_gpu_fallbacks_and_no_cross_assignment(self):
        hw = self.hw
        # 1) _gpu_nvidia() with slot=None remains 100% backward-compatible.
        one_row = "00000000:01:00.0, NVIDIA Single, 55, 40.0, 175.0, 1024, 8192, 20, 1800, 7000, P2, 35\n"
        with mock.patch.object(hw.shutil, "which", return_value="/usr/bin/nvidia-smi"), \
             mock.patch.object(hw, "_run", return_value=types.SimpleNamespace(returncode=0, stdout=one_row, stderr="")):
            nv = hw._gpu_nvidia()
            self.assertIsNotNone(nv)
            self.assertEqual(nv["name"], "NVIDIA Single")
            self.assertEqual(nv["temp"], 55.0)
            self.assertEqual(nv["util"], 20.0)

        # 2) Single-GPU [N/A] pci.bus_id or legacy 11-column output falls back cleanly.
        na_row = "[N/A], NVIDIA NA Bus, 51, 25.0, 120.0, 512, 8192, 10, 1500, 6000, P3, 0\n"
        gpus_na, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: na_row)
        self.assertEqual(gpus_na[0]["name"], "NVIDIA NA Bus")
        self.assertEqual(gpus_na[0]["temp"], 51.0)

        legacy_row = "NVIDIA Legacy, 52, 28.0, 130.0, 600, 8192, 11, 1510, 6100, P3, 0\n"
        gpus_leg, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: legacy_row)
        self.assertEqual(gpus_leg[0]["name"], "NVIDIA Legacy")
        self.assertEqual(gpus_leg[0]["temp"], 52.0)

        # 3) Distinct valid PCI bus IDs NEVER cross-assign metrics to another card.
        wrong_row = "00000000:09:00.0, NVIDIA Other Slot, 88, 350.0, 400.0, 9000, 16384, 99, 2600, 10000, P0, 80\n"
        gpus_bad, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: wrong_row)
        self.assertNotIn("temp", gpus_bad[0])
        self.assertEqual(gpus_bad[0]["name"], "PCI 0000:01:00.0")

    def test_gpu_names_with_commas_quoted_unquoted_and_legacy(self):
        # Unquoted comma in GPU name (bus_id present)
        unquoted = (
            "00000000:01:00.0, NVIDIA RTX 4090, Laptop GPU, 65, 250.0, 450.0, 4096, 24576, 80, 2520, 10501, P0, 55\n"
        )
        gpus_uq, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: unquoted)
        self.assertEqual(gpus_uq[0]["name"], "NVIDIA RTX 4090, Laptop GPU")
        self.assertEqual(gpus_uq[0]["temp"], 65.0)
        self.assertEqual(gpus_uq[0]["power_draw"], 250.0)
        self.assertEqual(gpus_uq[0]["power_limit"], 450.0)
        self.assertEqual(gpus_uq[0]["mem_used"], 4096.0)
        self.assertEqual(gpus_uq[0]["mem_total"], 24576.0)
        self.assertEqual(gpus_uq[0]["util"], 80.0)
        self.assertEqual(gpus_uq[0]["sclk_mhz"], 2520.0)
        self.assertEqual(gpus_uq[0]["mclk_mhz"], 10501.0)
        self.assertEqual(gpus_uq[0]["pstate"], "P0")

        # Multiple unquoted commas in GPU name
        multi_comma = (
            "00000000:01:00.0, NVIDIA A100, PCIe, 80GB, 58, 120.0, 300.0, 8192, 81920, 42, 1410, 1215, P0, 35\n"
        )
        bus_mc, row_mc = self.hw._parse_nvidia_line(multi_comma)
        self.assertEqual(bus_mc, "0000:01:00.0")
        self.assertEqual(row_mc["name"], "NVIDIA A100, PCIe, 80GB")
        self.assertEqual(row_mc["temp"], 58.0)
        self.assertEqual(row_mc["util"], 42.0)
        self.assertEqual(row_mc["pstate"], "P0")

        # RFC-4180 quoted comma in GPU name
        quoted = (
            '00000000:01:00.0, "NVIDIA RTX 4090, Laptop GPU", 67, 260.0, 450.0, 5000, 24576, 85, 2550, 10501, P0, 60\n'
        )
        gpus_q, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: quoted)
        self.assertEqual(gpus_q[0]["name"], "NVIDIA RTX 4090, Laptop GPU")
        self.assertEqual(gpus_q[0]["temp"], 67.0)
        self.assertEqual(gpus_q[0]["util"], 85.0)
        self.assertEqual(gpus_q[0]["pstate"], "P0")

        # Legacy no-bus-id rows with unquoted and quoted commas in name
        legacy_uq = "NVIDIA RTX 4090, Laptop GPU, 52, 28.0, 130.0, 600, 8192, 11, 1510, 6100, P3, 0\n"
        bus_luq, row_luq = self.hw._parse_nvidia_line(legacy_uq)
        self.assertEqual(bus_luq, "")
        self.assertEqual(row_luq["name"], "NVIDIA RTX 4090, Laptop GPU")
        self.assertEqual(row_luq["temp"], 52.0)
        self.assertEqual(row_luq["pstate"], "P3")

        legacy_q = '"NVIDIA RTX 4090, Laptop GPU", 53, 29.0, 130.0, 700, 8192, 12, 1520, 6100, P2, 0\n'
        bus_lq, row_lq = self.hw._parse_nvidia_line(legacy_q)
        self.assertEqual(bus_lq, "")
        self.assertEqual(row_lq["name"], "NVIDIA RTX 4090, Laptop GPU")
        self.assertEqual(row_lq["temp"], 53.0)
        self.assertEqual(row_lq["pstate"], "P2")

    def test_pstate_sentinels_sanitized_to_empty_string(self):
        for sentinel in ("[N/A]", "[Not Supported]", "[not supported]", "N/A"):
            with self.subTest(sentinel=sentinel):
                line = (
                    f"00000000:01:00.0, NVIDIA RTX 4080, 50, 30.0, 175.0, 1024, 12288, 15, 1800, 9000, {sentinel}, 0\n"
                )
                gpus, _ = self._run_gpus_with_tree([("card0", "0000:01:00.0", "active")], lambda _c: line)
                self.assertEqual(gpus[0]["pstate"], "")
                self.assertEqual(gpus[0]["temp"], 50.0)

    def test_two_awake_nvidia_cards_never_duplicate_single_unkeyed_row(self):
        # 2 awake NVIDIA cards + 1 unkeyed [N/A] row: NEITHER card may adopt the unkeyed row.
        na_row = "[N/A], NVIDIA Ambiguous, 71, 210.0, 300.0, 4096, 16384, 88, 2100, 9000, P0, 50\n"
        gpus, calls = self._run_gpus_with_tree(
            [("card0", "0000:01:00.0", "active"), ("card1", "0000:02:00.0", "active")],
            lambda _c: na_row,
        )
        self.assertEqual(len(calls), 1)
        for g in gpus:
            self.assertNotIn("temp", g, msg=f"unkeyed row duplicated onto {g}")
            self.assertNotEqual(g["name"], "NVIDIA Ambiguous")

        # Same for a single legacy no-bus-id row when 2 awake NVIDIA cards exist.
        legacy_row = "NVIDIA Legacy Ambiguous, 71, 210.0, 300.0, 4096, 16384, 88, 2100, 9000, P0, 50\n"
        gpus_leg, _ = self._run_gpus_with_tree(
            [("card0", "0000:01:00.0", "active"), ("card1", "0000:02:00.0", "active")],
            lambda _c: legacy_row,
        )
        for g in gpus_leg:
            self.assertNotIn("temp", g, msg=f"legacy unkeyed row duplicated onto {g}")
            self.assertNotEqual(g["name"], "NVIDIA Legacy Ambiguous")


class TestPRP0399VitalsSleepingGpuLegend(unittest.TestCase):
    """PRP-0399: VitalsModel.js never shows stale GPU temp in Thermals when dGPU is sleeping."""

    @classmethod
    def setUpClass(cls):
        cls.vitals_js = QS / "VitalsModel.js"

    def test_existing_vitals_model_node_suite_passes(self):
        node = shutil.which("node")
        if not node:
            self.skipTest("node is not installed")
        r = subprocess.run(
            [node, str(QS / "tests" / "test_vitals_model.js")],
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(r.returncode, 0, msg=r.stdout + r.stderr)
        self.assertIn("PASS", r.stdout)

    def _run_vitals_scenario(self, engine: str):
        eval_body = """
function baseSnap(gpu) {
    return {
        cpu: { cores: [15, 25], load: [0.5, 0.4, 0.3], threads: 120 },
        mem: { totalKb: 16e6, swapTotalKb: 0, swapUsedKb: 0, swapPct: 0 },
        gpu: gpu,
        disk: { rBps: 1e5, wBps: 2e4 },
        net: { rxBps: 5e4, txBps: 1e4 },
        temps: { cpuC: 62 },
        nproc: 100,
        procs: []
    };
}
var sys = { cpuPercent: 20, cpuHist: [18, 20], memPercent: 40, memHist: [38, 40], tempHist: [60, 62, 63], tempC: 63, hasTemp: true };
var h = {};
var awakeTemps = [79, 80, 81];
var lastAwake = null;
for (var i = 0; i < awakeTemps.length; i++) {
    lastAwake = baseSnap({ present: true, asleep: false, utilPct: 55, tempC: awakeTemps[i], memTotalMb: 8192, memUsedMb: 2048, powerW: 65 });
    h = MOD.ingest(h, lastAwake);
}
var vAwake = MOD.build({ snap: lastAwake, hist: h, sys: sys });

// 1) dGPU falls asleep (asleep: true, tempC: null, utilPct: 0.0)
var snapAsleep = baseSnap({ present: true, asleep: true, utilPct: 0.0, tempC: null, memTotalMb: null, memUsedMb: null, powerW: 0.0 });
h = MOD.ingest(h, snapAsleep);
var vAsleep = MOD.build({ snap: snapAsleep, hist: h, sys: sys });

// 2) tempC: null without asleep flag (e.g. unreadable sensor)
var snapNull = baseSnap({ present: true, utilPct: 0.0, tempC: null });
var vNull = MOD.build({ snap: snapNull, hist: h, sys: sys });

// 3) tempC: undefined
var snapUndef = baseSnap({ present: true, utilPct: 0.0 });
var vUndef = MOD.build({ snap: snapUndef, hist: h, sys: sys });

// 4) sleeping: true even if a stale tempC number were attached
var snapSleepingFlag = baseSnap({ present: true, sleeping: true, utilPct: 0.0, tempC: 47 });
var hAfterSleepFlag = MOD.ingest(h, snapSleepingFlag);
var vSleepingFlag = MOD.build({ snap: snapSleepingFlag, hist: hAfterSleepFlag, sys: sys });

// 5) dGPU wakes back up at 45 C -> immediately shows 45 C (not stale 81 C)
var snapWoke = baseSnap({ present: true, asleep: false, utilPct: 22, tempC: 45, memTotalMb: 8192, memUsedMb: 512, powerW: 18 });
h = MOD.ingest(h, snapWoke);
var vWoke = MOD.build({ snap: snapWoke, hist: h, sys: sys });

function pick(v) {
    var temp = null, comp = null;
    for (var k = 0; k < v.graphs.length; k++) {
        if (v.graphs[k].id === "temp") temp = v.graphs[k];
        if (v.graphs[k].id === "compute") comp = v.graphs[k];
    }
    return {
        tempLegend: temp ? temp.legend : [],
        tempTones: temp ? temp.series.map(function (s) { return s.tone; }) : [],
        compLegend: comp ? comp.legend : []
    };
}
return {
    awake: pick(vAwake),
    asleep: pick(vAsleep),
    nullTemp: pick(vNull),
    undefTemp: pick(vUndef),
    sleepingFlag: pick(vSleepingFlag),
    sleepingFlagHistLen: hAfterSleepFlag.gpuT.length,
    woke: pick(vWoke)
};
"""
        if engine == "node":
            res = _run_node_js(
                self.vitals_js,
                "const MOD = ctx;\nconst out = (function () {" + eval_body + "})();\nprocess.stdout.write(JSON.stringify(out));",
                {},
            )
        else:
            res = _run_qml6_js(
                self.vitals_js,
                "var MOD = Mod;\n" + eval_body,
                {},
            )

        # Awake: GPU 81° with warm band 1 and tone 1 series present.
        awake_gpu = [x for x in res["awake"]["tempLegend"] if x["text"].startswith("GPU ")]
        self.assertEqual(len(awake_gpu), 1, msg=res["awake"])
        self.assertEqual(awake_gpu[0]["text"], "GPU 81\u00b0")
        self.assertEqual(awake_gpu[0]["band"], 1)
        self.assertIn(1, res["awake"]["tempTones"])

        # Asleep / null / undefined / sleeping-flag: NO GPU legend entry, NO stale 81° / 47°, NO tone 1 series.
        for key in ("asleep", "nullTemp", "undefTemp", "sleepingFlag"):
            with self.subTest(engine=engine, state=key):
                leg_texts = [x["text"] for x in res[key]["tempLegend"]]
                self.assertFalse(any("GPU" in t for t in leg_texts), msg=f"{key}: stale GPU legend {leg_texts}")
                self.assertNotIn(1, res[key]["tempTones"], msg=f"{key}: stale GPU series tone 1")
                self.assertTrue(any(t.startswith("CPU ") for t in leg_texts), msg=leg_texts)
                self.assertTrue(any(t.startswith("max ") for t in leg_texts), msg=leg_texts)

        # Processor graph still accurately shows GPU 0% when asleep.
        self.assertIn("GPU 0%", [x["text"] for x in res["asleep"]["compLegend"]])
        # sleeping: true did not append 47 to gpuT history (still 3 awake samples).
        self.assertEqual(res["sleepingFlagHistLen"], 3)

        # Woke up at 45°C: GPU 45° with band 0 and tone 1 series restored immediately.
        woke_gpu = [x for x in res["woke"]["tempLegend"] if x["text"].startswith("GPU ")]
        self.assertEqual(len(woke_gpu), 1, msg=res["woke"])
        self.assertEqual(woke_gpu[0]["text"], "GPU 45\u00b0")
        self.assertEqual(woke_gpu[0]["band"], 0)
        self.assertIn(1, res["woke"]["tempTones"])

    def test_sleeping_gpu_thermals_legend_node(self):
        self._run_vitals_scenario("node")

    def test_sleeping_gpu_thermals_legend_qt6_qv4(self):
        self._run_vitals_scenario("qml6")


if __name__ == "__main__":
    unittest.main(verbosity=2)
