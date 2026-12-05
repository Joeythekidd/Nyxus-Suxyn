#!/usr/bin/env python3
"""python3 -I tests/test_q031_igpu_env.py — Q-031 r1 (D3): the integrated-GPU variables stay with the desktop layer.

bin/nyxus-igpu-env hides NVIDIA's EGL vendor and Vulkan driver from the desktop layer (nyxus_desktop.py) on a hybrid
laptop. An app launched FROM the desktop (an icon's Exec line, or a file through xdg-open) must not inherit that:
it has to reach the NVIDIA card, `prime-run` included.

Everything runs on a fake /sys and a fake EGL vendor folder, with a SEALED PATH (a stub folder only: sh, cat,
python3, env, and stand-ins for xdg-open and prime-run). The real `_child_env` / `_spawn` are taken out of
nyxus_desktop.py by AST, so the test needs no GTK.
"""
import ast
import json
import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WRAP = ROOT / "bin" / "nyxus-igpu-env"
DESK = ROOT / "opt" / "nyxus" / "desktop" / "nyxus_desktop.py"
VARS = ("__EGL_VENDOR_LIBRARY_FILENAMES", "VK_LOADER_DRIVERS_DISABLE")
fails = 0


def check(cond, msg):
    global fails
    print(("ok   " if cond else "FAIL ") + msg)
    if not cond:
        fails += 1


def pci(root, slot, vendor, boot_vga=None):
    d = root / slot
    d.mkdir(parents=True)
    (d / "class").write_text("0x030000\n")
    (d / "vendor").write_text(vendor + "\n")
    if boot_vga is not None:
        (d / "boot_vga").write_text(boot_vga + "\n")


def extract_launcher_code() -> str:
    """The real _IGPU_VARS, _child_env and _spawn from nyxus_desktop.py, nothing else."""
    tree = ast.parse(DESK.read_text())
    keep = []
    for node in tree.body:
        if isinstance(node, ast.FunctionDef) and node.name in ("_child_env", "_spawn"):
            keep.append(ast.get_source_segment(DESK.read_text(), node))
        elif isinstance(node, ast.Assign) and any(getattr(t, "id", "") == "_IGPU_VARS" for t in node.targets):
            keep.append(ast.get_source_segment(DESK.read_text(), node))
    assert len(keep) == 3, f"expected _IGPU_VARS, _child_env, _spawn; found {len(keep)}"
    return "import os, subprocess, threading\n\n" + "\n\n".join(keep) + "\n"


with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as td:
    td = Path(td)
    sysfs, sysfs_plain, egl, stub, out = td / "pci", td / "pci-plain", td / "egl", td / "stub", td / "out"
    for d in (egl, stub, out):
        d.mkdir()
    pci(sysfs, "0000:01:00.0", "0x10de")                 # NVIDIA, not the panel
    pci(sysfs, "0000:05:00.0", "0x1002", boot_vga="1")    # AMD iGPU drives the panel
    pci(sysfs_plain, "0000:05:00.0", "0x1002", boot_vga="1")
    (egl / "50_mesa.json").write_text('{"ICD":{"library_path":"libEGL_mesa.so.0"}}\n')
    mesa = str(egl / "50_mesa.json")

    # sealed PATH: only these
    for tool in ("sh", "cat", "env", "python3"):
        real = shutil.which(tool)
        assert real, tool
        (stub / tool).symlink_to(real)
    # xdg-open stand-in: "opens" the file by starting an app (a grandchild of the desktop) that records its env
    (stub / "xdg-open").write_text('#!/bin/sh\nexec sh -c \'env > "$0.env"\' "$1"\n')
    # prime-run stand-in: the same three variables nvidia-prime's prime-run sets, then the command
    (stub / "prime-run").write_text('#!/bin/sh\n__NV_PRIME_RENDER_OFFLOAD=1 __VK_LAYER_NV_optimus=NVIDIA_only '
                                    '__GLX_VENDOR_LIBRARY_NAME=nvidia exec "$@"\n')
    for f in ("xdg-open", "prime-run"):
        (stub / f).chmod(0o755)

    (td / "launcher.py").write_text(extract_launcher_code() + textwrap.dedent('''
        import json, sys, time
        outd = sys.argv[1]
        me = {k: os.environ.get(k) for k in ("__EGL_VENDOR_LIBRARY_FILENAMES", "VK_LOADER_DRIVERS_DISABLE",
                                             "NYXUS_IGPU_ENV")}
        open(outd + "/self.json", "w").write(json.dumps(me))
        # 1. a desktop icon's Exec line (DesktopEntry._spawn_exec): a shell that starts the app = a grandchild
        p1 = _spawn(["sh", "-c", 'sh -c "env > $0/icon.env; prime-run env > $0/prime.env"', outd],
                    start_new_session=True, env=_child_env())
        # 2. a file opened through xdg-open (_open_path)
        open(outd + "/doc.txt", "w").write("x")
        p2 = _spawn(["xdg-open", outd + "/doc.txt"], start_new_session=True)
        # 3. control: what a plain Popen (the round-0 code) handed on
        p3 = subprocess.Popen(["sh", "-c", 'sh -c "env > $0/leak.env"', outd], env=os.environ.copy())
        for p in (p1, p2, p3):
            p.wait(timeout=10)
    '''))

    def envfile(p: Path) -> dict:
        d = {}
        for line in p.read_text().splitlines():
            k, _, v = line.partition("=")
            d[k] = v
        return d

    def launch(case: str, extra: dict, sysdir: Path) -> Path:
        o = out / case
        o.mkdir()
        env = {"PATH": str(stub), "HOME": str(td), "NYXUS_IGPU_SYSFS": str(sysdir), "NYXUS_IGPU_EGL_DIRS": str(egl)}
        env.update(extra)
        r = subprocess.run([str(stub / "sh"), str(WRAP), "python3", "-I", str(td / "launcher.py"), str(o)],
                           env=env, capture_output=True, text=True, timeout=30)
        check(r.returncode == 0, f"{case}: wrapper + launcher ran (rc {r.returncode}) {r.stderr.strip()[:200]}")
        return o

    # ── A. hybrid laptop, neither variable set before ──
    o = launch("hybrid", {}, sysfs)
    me = json.loads((o / "self.json").read_text())
    check(me["__EGL_VENDOR_LIBRARY_FILENAMES"] == mesa and me["VK_LOADER_DRIVERS_DISABLE"] == "*nvidia*",
          f"A: the desktop layer itself is on the integrated GPU: {me}")
    for name in ("icon.env", "doc.txt.env"):
        e = envfile(o / name)
        check(not any(v in e for v in VARS), f"A: desktop-launched grandchild ({name}) has neither variable")
        check(not any(k in ("NYXUS_IGPU_ENV", "NYXUS_IGPU_SAVED") or k.startswith("NYXUS_IGPU_ORIG") for k in e),
              f"A: {name} carries no marker or saved copy")
    pe = envfile(o / "prime.env")
    check(not any(v in pe for v in VARS) and pe.get("__NV_PRIME_RENDER_OFFLOAD") == "1"
          and pe.get("__GLX_VENDOR_LIBRARY_NAME") == "nvidia",
          "A: prime-run from a desktop launch: offload on, NVIDIA EGL vendor and Vulkan ICD not hidden")
    leak = envfile(o / "leak.env")
    check(leak.get("__EGL_VENDOR_LIBRARY_FILENAMES") == mesa and leak.get("VK_LOADER_DRIVERS_DISABLE") == "*nvidia*",
          "A: control: a plain Popen (round-0 code) DID leak both variables, so this test sees the defect")

    # ── B. hybrid laptop, the user had set one of them himself: restored exactly, the other removed ──
    o = launch("orig", {"__EGL_VENDOR_LIBRARY_FILENAMES": "/custom/10_nvidia.json"}, sysfs)
    for name in ("icon.env", "doc.txt.env"):
        e = envfile(o / name)
        check(e.get("__EGL_VENDOR_LIBRARY_FILENAMES") == "/custom/10_nvidia.json"
              and "VK_LOADER_DRIVERS_DISABLE" not in e, f"B: {name} gets the user's own value back, nothing else")
    o = launch("orig-empty", {"VK_LOADER_DRIVERS_DISABLE": ""}, sysfs)
    e = envfile(o / "icon.env")
    check(e.get("VK_LOADER_DRIVERS_DISABLE") == "" and "__EGL_VENDOR_LIBRARY_FILENAMES" not in e,
          "B: a variable that was set but empty comes back set and empty")

    # ── C. nested wrapper: the originals are not overwritten with the wrapper's own values ──
    oc = out / "nested"
    oc.mkdir()
    env = {"PATH": str(stub), "HOME": str(td), "NYXUS_IGPU_SYSFS": str(sysfs), "NYXUS_IGPU_EGL_DIRS": str(egl)}
    r = subprocess.run([str(stub / "sh"), str(WRAP), "sh", str(WRAP), "python3", "-I", str(td / "launcher.py"),
                        str(oc)], env=env, capture_output=True, text=True, timeout=30)
    e = envfile(oc / "icon.env")
    check(r.returncode == 0 and not any(v in e for v in VARS), "C: wrapper inside wrapper: grandchild still clean")

    # ── D. not a hybrid laptop: nothing set, no marker ──
    o = launch("plain", {}, sysfs_plain)
    me = json.loads((o / "self.json").read_text())
    check(me == {"__EGL_VENDOR_LIBRARY_FILENAMES": None, "VK_LOADER_DRIVERS_DISABLE": None, "NYXUS_IGPU_ENV": None},
          f"D: no NVIDIA card: the wrapper changes nothing: {me}")

    # ── E. opt-out for one run ──
    o = launch("optout", {"NYXUS_DGPU_OK": "1"}, sysfs)
    me = json.loads((o / "self.json").read_text())
    check(me["NYXUS_IGPU_ENV"] is None and me["VK_LOADER_DRIVERS_DISABLE"] is None, "E: NYXUS_DGPU_OK=1 opts out")

print(f"q031_igpu_env: {'FAILED ' + str(fails) if fails else 'all checks OK'}")
sys.exit(1 if fails else 0)
