#!/usr/bin/env python3
"""T-0034 / PRP-0032: a fresh install has every nyxus tool in /usr/local/bin (build-iso stages repo/bin there)
and NO ~/.local/bin. Guard every place that used to look only in ~/.local/bin:

  1. user/system units: no Exec* from %h/.local/bin or %h/.nyxus; a bare nyxus-* ExecStart is found through
     ExecSearchPath whose first absolute dir is /usr/local/bin, and repo/bin ships the tool
  2. 80-nyxus.preset: minimize-guard + portal-filechooser enabled; every enabled unit resolves (.timer/.path via
     Unit=, as build-iso's gate now does) to a service whose tool repo/bin ships
  3. portals/: nyxus.portal + {hyprland-,}portals.conf prefer the nyxus FileChooser; build-iso stages and gates them
  4. NyxOpen.js and files-io.py find nyxus-open in /usr/local/bin, then ~/.local/bin, then PATH, else xdg-open
     (run for real: the JS shell snippet and `files-io.py open` with stub helpers in a throwaway HOME)
  5. repo-wide: no code line in the shell (QML / JS / Python) names ~/.local/bin/<tool> without the
     /usr/local/bin/<tool> fallback in the same file

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p0_fresh_install_paths.py
"""
from __future__ import annotations

import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
PASS = 0
FAIL = 0


def ok(msg: str) -> None:
    global PASS
    PASS += 1
    print(f"ok    {msg}")


def bad(msg: str) -> None:
    global FAIL
    FAIL += 1
    print(f"FAIL  {msg}")


def check(cond: bool, msg: str, detail: str = "") -> None:
    ok(msg) if cond else bad(msg + (f": {detail}" if detail else ""))


# ── units ────────────────────────────────────────────────────────────────────────────────────────────
UNIT_DIRS = ["systemd/user", "systemd/system", "share/systemd-user"]
# units kept on purpose although repo/bin has no tool for them: never enabled, never in the preset
ORPHANS = {"nyxus-window-cover.service": "nyxus-window-cover"}
HOME_EXEC = re.compile(r"^Exec[A-Za-z]*=[-@:+!]*(%h|\$HOME|/home/[^/]+)/\.(local/bin|nyxus)/", re.M)


def unit_files() -> list[Path]:
    out = []
    for d in UNIT_DIRS:
        p = REPO / d
        if p.is_dir():
            out += sorted(f for f in p.iterdir() if f.is_file() and f.suffix in (".service", ".path", ".timer"))
    return out


def keyvals(text: str, key: str) -> list[str]:
    return [m.group(1).strip() for m in re.finditer(rf"^{key}=(.*)$", text, re.M)]


def exec_cmd(text: str) -> str:
    v = keyvals(text, "ExecStart")
    return re.sub(r"^[-@:+!]+", "", v[0]).split()[0] if v and v[0] else ""


def search_path(text: str) -> list[str]:
    dirs: list[str] = []
    for v in keyvals(text, "ExecSearchPath"):
        dirs = [] if v == "" else dirs + v.split(":")
    return dirs or ["/usr/local/sbin", "/usr/local/bin", "/usr/sbin", "/usr/bin"]


def sets_path(text: str) -> bool:
    return any(re.search(r'(^|\s)"?PATH=', v) for v in keyvals(text, "Environment"))


def service_path(text: str, home: str) -> str:
    """The PATH the service's process gets: ExecSearchPath= becomes it when no Environment=PATH= is set
    (systemd.exec(5); VER-0073), else systemd's default."""
    if keyvals(text, "ExecSearchPath") and not sets_path(text):
        return ":".join(d.replace("%h", home) for d in search_path(text))
    return "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin"


def tool_ok(unit: str, text: str) -> tuple[bool, str]:
    """(fine on a fresh install?, why not)"""
    if keyvals(text, "ExecSearchPath") and not sets_path(text) and "/usr/bin" not in search_path(text):
        return False, "ExecSearchPath without /usr/bin and no Environment=PATH: the service's PATH has no /usr/bin"
    if HOME_EXEC.search(text):
        return False, "an Exec* line runs from ~/.local/bin or ~/.nyxus"
    cmd = exec_cmd(text)
    if cmd.startswith("/usr/local/bin/"):
        return (REPO / "bin" / cmd.rsplit("/", 1)[1]).is_file(), f"{cmd} is not in repo/bin"
    if cmd.startswith("nyxus-"):
        first = next((d for d in search_path(text) if d.startswith("/")), "")
        if first != "/usr/local/bin":
            return False, f"bare {cmd}: first absolute ExecSearchPath dir is {first or 'none'}, not /usr/local/bin"
        if unit in ORPHANS:
            return True, ""
        return (REPO / "bin" / cmd).is_file(), f"bare {cmd} is not in repo/bin"
    return True, ""


def test_units() -> None:
    files = unit_files()
    check(len(files) > 20, f"units: {len(files)} unit files scanned in {', '.join(UNIT_DIRS)}")
    for f in files:
        t = f.read_text()
        fine, why = tool_ok(f.name, t)
        check(fine, f"unit {f.relative_to(REPO)} runs from a place a new user has", why)
    for name in ("nyxus-minimize-guard", "nyxus-portal-filechooser", "nyxus-sound-refresh", "nyxus-media-index",
                 "nyxus-window-cover"):
        f = next((x for x in files if x.name == f"{name}.service"), None)
        if f is None:
            bad(f"{name}.service missing")
            continue
        t = f.read_text()
        check(exec_cmd(t) == name and search_path(t) == ["/usr/local/bin", "%h/.local/bin", "/usr/bin"],
              f"{name}.service: ExecStart={name} through ExecSearchPath=/usr/local/bin:%h/.local/bin:/usr/bin",
              f"ExecStart={exec_cmd(t)} ExecSearchPath={search_path(t)}")
        check("%h/.local/bin" not in "".join(keyvals(t, "Documentation")),
              f"{name}.service: no Documentation= link into ~/.local/bin")
    mg = (REPO / "systemd/user/nyxus-minimize-guard.service").read_text()
    check(".nyxus/agent-state" not in mg, "nyxus-minimize-guard.service: no Documentation= link into ~/.nyxus/agent-state")
    wc = (REPO / "systemd/user/nyxus-window-cover.service").read_text()
    check("ORPHAN" in wc and not (REPO / "bin/nyxus-window-cover").exists(),
          "nyxus-window-cover.service is marked as an orphan (no repo/bin tool), kept, not deleted")


def test_env_shebang() -> None:
    """VER-0073: run an `#!/usr/bin/env python3` and an `#!/usr/bin/env bash` tool with the PATH each unit's
    process really gets (ExecSearchPath when the unit sets no PATH): both must start, and find pactl-style tools."""
    sh = shutil.which("sh") or "/bin/sh"
    with tempfile.TemporaryDirectory(prefix="t0034-env-") as td:
        T = Path(td)
        tools = T / "bin"
        tools.mkdir()
        (tools / "probe-py").write_text("#!/usr/bin/env python3\nprint('py-ok')\n")
        (tools / "probe-sh").write_text("#!/usr/bin/env bash\necho sh-ok; command -v sh >/dev/null && echo has-sh\n")
        for f in tools.iterdir():
            f.chmod(0o755)
        n = 0
        for f in unit_files():
            t = f.read_text()
            if not keyvals(t, "ExecSearchPath"):
                continue
            n += 1
            env = {"PATH": service_path(t, str(T / "home")), "HOME": str(T / "home")}
            outs = []
            for probe in ("probe-py", "probe-sh"):
                r = subprocess.run([sh, "-c", f'exec "{tools / probe}"'], env=env, capture_output=True, text=True, timeout=20)
                outs.append(r.stdout.strip() + r.stderr.strip())
            check(outs[0] == "py-ok" and outs[1] == "sh-ok\nhas-sh",
                  f"{f.name}: an env-shebang tool starts with the PATH the service gets ({env['PATH']})", " | ".join(outs))
        check(n >= 5, f"env-shebang: {n} units with ExecSearchPath probed")


# ── preset (emulates build-iso's gate) ────────────────────────────────────────────────────────────────
def preset_units() -> list[str]:
    return re.findall(r"^enable\s+(\S+)", (REPO / "systemd/user-preset/80-nyxus.preset").read_text(), re.M)


def started_service(unit: str) -> str:
    if unit.endswith((".timer", ".path")):
        t = (REPO / "systemd/user" / unit).read_text()
        u = keyvals(t, "Unit")
        return u[-1] if u else unit.rsplit(".", 1)[0] + ".service"
    return unit


def test_preset() -> None:
    units = preset_units()
    for must in ("nyxus-minimize-guard.service", "nyxus-portal-filechooser.service"):
        check(must in units, f"preset enables {must}")
    for u in units:
        fu = REPO / "systemd/user" / u
        if not fu.is_file():
            bad(f"preset enables {u}, which systemd/user does not ship")
            continue
        svc = started_service(u)
        fs = REPO / "systemd/user" / svc
        if not fs.is_file():
            bad(f"preset {u} starts {svc}, which systemd/user does not ship")
            continue
        fine, why = tool_ok(svc, fs.read_text())
        check(fine and svc not in ORPHANS, f"preset {u} → {svc}: runs on a fresh install", why or "an orphan")
    check(started_service("nyxus-sound-refresh.path") == "nyxus-sound-refresh.service",
          "nyxus-sound-refresh.path resolves to nyxus-sound-refresh.service (the unit the old gate never checked)")


# ── build-iso ─────────────────────────────────────────────────────────────────────────────────────────
def test_build_iso() -> None:
    s = (REPO / "iso-builder/build-iso.sh").read_text()
    check("*.timer|*.path)" in s and "s/^Unit=[[:space:]]*//p" in s,
          "build-iso: the preset gate follows Unit= of a .timer AND a .path")
    check('[[ -f "${_svcf}" ]] || die' in s and "%h/\\.(nyxus|local/bin)/" in s,
          "build-iso: the started service must ship and must not run from %h/.local/bin or %h/.nyxus")
    check("a new user's first match must be /usr/local/bin" in s and 'airootfs/usr/local/bin/${_cmd}' in s,
          "build-iso: a bare nyxus-* ExecStart must resolve to a staged /usr/local/bin tool")
    i_bin = s.find('staged $(find "${REPO_ROOT}/bin"')
    i_preset = s.find("enabled ${#_uunits[@]} nyxus user units globally")
    i_portal = s.find("THE OPEN/SAVE DIALOG")
    check(0 < i_bin < i_preset < i_portal, "build-iso: portals are staged after repo/bin and after the global enable")
    blk = s[i_portal:i_portal + 2500]
    for needle, what in (("usr/share/xdg-desktop-portal/portals/nyxus.portal", "installs nyxus.portal"),
                         ("etc/xdg-desktop-portal", "installs the portals.conf files to /etc/xdg-desktop-portal"),
                         ("usr/local/bin/nyxus-portal-filechooser", "refuses without the backend's tool"),
                         ("*.wants/nyxus-portal-filechooser.service", "refuses unless the backend's unit is enabled"),
                         ("contains a home path", "refuses a home path")):
        check(needle in blk, f"build-iso portal block {what}")
    sh = shutil.which("bash") or "/usr/bin/bash"
    r = subprocess.run([sh, "-n", str(REPO / "iso-builder/build-iso.sh")], capture_output=True, text=True)
    check(r.returncode == 0, "build-iso.sh parses (bash -n)", r.stderr.strip())


# ── build-iso's real gate + portal block, run on a throwaway STAGE ──────────────────────────────────────
def gate_slice() -> str:
    s = (REPO / "iso-builder/build-iso.sh").read_text()
    a = s.index('if [[ -d "${REPO_ROOT}/systemd/user" ]]; then')
    b = s.index('die "portals/nyxus.portal is missing')
    b = s.index("\nfi\n", b) + 4
    return s[a:b]


def run_gate(mutate=None) -> tuple[int, str]:
    with tempfile.TemporaryDirectory(prefix="t0034-gate-") as td:
        T = Path(td)
        src, stage = T / "repo", T / "stage"
        for d in ("systemd", "portals"):
            shutil.copytree(REPO / d, src / d, symlinks=True)
        (stage / "airootfs/usr/local/bin").mkdir(parents=True)
        for f in (REPO / "bin").iterdir():
            if f.is_file():
                shutil.copy2(f, stage / "airootfs/usr/local/bin" / f.name)
        if mutate:
            mutate(src, stage)
        script = ('set -euo pipefail\ndie() { echo "DIE: $*"; exit 1; }\nlog() { echo "LOG: $*"; }\n'
                  + SYSTEMCTL_STANDIN +
                  f'REPO_ROOT={str(src)!r}\nSTAGE={str(stage)!r}\n' + gate_slice() +
                  '\nls "${STAGE}/airootfs/usr/share/xdg-desktop-portal/portals" "${STAGE}/airootfs/etc/xdg-desktop-portal"'
                  '\nls "${STAGE}/airootfs/etc/systemd/user/default.target.wants"\n')
        r = subprocess.run(["bash", "-c", script], capture_output=True, text=True, timeout=120)
        return r.returncode, r.stdout + r.stderr


# `systemctl --root=R --global enable U...` stand-in (a shell function, so the test never reaches the real
# systemctl — run-tests' tripwire PATH refuses it): what that call does here, one WantedBy= link per unit.
SYSTEMCTL_STANDIN = r'''systemctl() {
  local root="" u w d
  while [ $# -gt 0 ]; do case "$1" in --root=*) root="${1#--root=}" ;; --global|enable) ;; *) break ;; esac; shift; done
  d="$root/etc/systemd/user"
  for u in "$@"; do
    [ -f "$d/$u" ] || { echo "systemctl stand-in: no $u" >&2; return 1; }
    for w in $(sed -n 's/^WantedBy=//p' "$d/$u"); do mkdir -p "$d/$w.wants"; ln -sfn "/etc/systemd/user/$u" "$d/$w.wants/$u"; done
  done
}
'''


def test_gate_functional() -> None:
    rc, out = run_gate()
    real = subprocess.run(["bash", "-c", "declare -f systemctl >/dev/null && echo fn"], capture_output=True, text=True)
    check("fn" not in real.stdout, "gate harness: systemctl is the stand-in function only inside the harness")
    check(rc == 0 and "nyxus-minimize-guard.service" in out and "nyxus-portal-filechooser.service" in out
          and "nyxus.portal" in out and "hyprland-portals.conf" in out,
          "build-iso gate (real code, fake STAGE): the repo passes; guard + portal enabled, portal files staged",
          out[-600:])

    def home_exec(src: Path, _stage: Path) -> None:
        f = src / "systemd/user/nyxus-sound-refresh.service"
        f.write_text(re.sub(r"^ExecStart=.*$", "ExecStart=%h/.local/bin/nyxus-sound-refresh", f.read_text(), flags=re.M))
    rc, out = run_gate(home_exec)
    check(rc != 0 and "DIE: nyxus-sound-refresh.service (started by nyxus-sound-refresh.path) runs from %h" in out,
          "build-iso gate: a .path whose service runs from %h/.local/bin is refused (the old gate let it through)",
          out[-300:])

    def home_first(src: Path, _stage: Path) -> None:
        f = src / "systemd/user/nyxus-minimize-guard.service"
        f.write_text(f.read_text().replace("ExecSearchPath=/usr/local/bin:%h/.local/bin", "ExecSearchPath=%h/.local/bin:/opt/x"))
    rc, out = run_gate(home_first)
    check(rc != 0 and "first match must be /usr/local/bin" in out,
          "build-iso gate: a bare ExecStart searched in %h first / not in /usr/local/bin is refused", out[-300:])

    def no_usr_bin(src: Path, _stage: Path) -> None:
        f = src / "systemd/user/nyxus-sound-refresh.service"
        f.write_text(f.read_text().replace("ExecSearchPath=/usr/local/bin:%h/.local/bin:/usr/bin",
                                           "ExecSearchPath=/usr/local/bin:%h/.local/bin"))
    rc, out = run_gate(no_usr_bin)
    check(rc != 0 and "ExecSearchPath without /usr/bin" in out,
          "build-iso gate: ExecSearchPath without /usr/bin (and no Environment=PATH) is refused (VER-0073)", out[-300:])

    def unstaged(_src: Path, stage: Path) -> None:
        (stage / "airootfs/usr/local/bin/nyxus-minimize-guard").unlink()
    rc, out = run_gate(unstaged)
    check(rc != 0 and "runs 'nyxus-minimize-guard', which is not staged" in out,
          "build-iso gate: an enabled unit whose tool is not staged is refused", out[-300:])

    def no_backend(_src: Path, stage: Path) -> None:
        (stage / "airootfs/usr/local/bin/nyxus-portal-filechooser").unlink()
    rc, out = run_gate(no_backend)
    check(rc != 0 and "DIE:" in out and "nyxus-portal-filechooser" in out,
          "build-iso gate: the portal is refused when its backend tool is not staged", out[-300:])

    def portal_not_enabled(src: Path, _stage: Path) -> None:
        f = src / "systemd/user-preset/80-nyxus.preset"
        f.write_text(f.read_text().replace("enable nyxus-portal-filechooser.service\n", ""))
    rc, out = run_gate(portal_not_enabled)
    check(rc != 0 and "needs nyxus-portal-filechooser.service enabled" in out,
          "build-iso gate: the portal is refused when its unit is not enabled", out[-300:])


# ── portals ───────────────────────────────────────────────────────────────────────────────────────────
def test_portals() -> None:
    p = REPO / "portals/nyxus.portal"
    t = p.read_text() if p.is_file() else ""
    bus = keyvals(t, "DBusName")
    tool = (REPO / "bin/nyxus-portal-filechooser").read_text()
    check(bool(bus) and f'BUS_NAME = "{bus[0]}"' in tool,
          "nyxus.portal DBusName = the name bin/nyxus-portal-filechooser claims", str(bus))
    check("org.freedesktop.impl.portal.FileChooser" in "".join(keyvals(t, "Interfaces")),
          "nyxus.portal offers the FileChooser interface")
    for name in ("portals.conf", "hyprland-portals.conf"):
        c = (REPO / "portals" / name)
        ct = c.read_text() if c.is_file() else ""
        check("[preferred]" in ct and re.search(r"^org\.freedesktop\.impl\.portal\.FileChooser=nyxus;gtk$", ct, re.M)
              and re.search(r"^default=hyprland;gtk$", ct, re.M) and "/home/" not in ct,
              f"portals/{name}: FileChooser=nyxus;gtk, default=hyprland;gtk, no home path")


# ── nyxus-open lookups, run for real ──────────────────────────────────────────────────────────────────
def stub(path: Path, tag: str, log: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(f'#!/bin/sh\necho "{tag} $*" >> "{log}"\n')
    path.chmod(0o755)


def js_snippet() -> str:
    js = (REPO / "quickshell/NyxOpen.js").read_text()
    m = re.search(r"var SH = (.*?);\n", js, re.S)
    if not m:
        return ""
    return "".join(re.findall(r"'((?:[^'\\]|\\.)*)'", m.group(1)))


def test_nyxus_open() -> None:
    py = (REPO / "quickshell/files-io.py").read_text()
    sh_src = js_snippet()
    a, b, c = (sh_src.find("/usr/local/bin/nyxus-open"), sh_src.find('"$HOME/.local/bin/nyxus-open"'),
               sh_src.find("command -v nyxus-open"))
    check(-1 < a < b < c, "NyxOpen.js tries /usr/local/bin, then ~/.local/bin, then PATH", sh_src)
    pa, pb, pc = (py.find('"/usr/local/bin/nyxus-open"'), py.find('"~/.local/bin/nyxus-open"'),
                  py.find('shutil.which("nyxus-open")'))
    check(-1 < pa < pb < pc and "helper = _nyxus_open()" in py,
          "files-io.py tries /usr/local/bin, then ~/.local/bin, then PATH")
    sys_helper = Path("/usr/local/bin/nyxus-open")
    if sys_helper.exists():
        print("skip  functional nyxus-open cases: this machine has /usr/local/bin/nyxus-open (it would win)")
        return
    sh = shutil.which("sh") or "/bin/sh"
    py3 = sys.executable
    with tempfile.TemporaryDirectory(prefix="t0034-") as td:
        T = Path(td)
        log = T / "log"
        home, pathdir = T / "home", T / "path"
        (home / ".local").mkdir(parents=True)
        pathdir.mkdir()
        stub(pathdir / "xdg-open", "xdg-open", log)
        doc = T / "note.txt"
        doc.write_text("x")
        env = {"HOME": str(home), "PATH": f"{pathdir}:/usr/bin:/bin", "LANG": "C.UTF-8"}

        def run_js(*args: str) -> str:
            log.write_text("")
            subprocess.run([sh, "-c", sh_src, "nyxus-open", *args], env=env, timeout=20, check=False)
            return log.read_text().strip()

        def run_py() -> str:
            log.write_text("")
            subprocess.run([py3, "-I", "-B", str(REPO / "quickshell/files-io.py"), "open", str(doc)], env=env,
                           timeout=60, check=False, capture_output=True)
            for _ in range(100):
                if log.read_text().strip():
                    break
                time.sleep(0.05)
            return log.read_text().strip()

        # nothing installed: open falls back to xdg-open, note does nothing
        check(run_js(str(doc)) == f"xdg-open {doc}", "NyxOpen.open: no nyxus-open anywhere → xdg-open")
        check(run_js("--register-only", str(doc)) == "", "NyxOpen.note: no nyxus-open anywhere → nothing runs")
        check(run_py() == f"xdg-open {doc}", "files-io open: no nyxus-open anywhere → xdg-open")
        # only on PATH (e.g. an install that put it elsewhere): found through PATH
        stub(pathdir / "nyxus-open", "path", log)
        check(run_js(str(doc)) == f"path {doc}", "NyxOpen.open: nyxus-open only on PATH → that one")
        check(run_py() == f"path {doc}", "files-io open: nyxus-open only on PATH → that one")
        # ~/.local/bin (dev machine) comes before PATH
        stub(home / ".local/bin/nyxus-open", "home", log)
        check(run_js("--register-only", str(doc)) == f"home --register-only {doc}",
              "NyxOpen.note: ~/.local/bin/nyxus-open comes before PATH")
        check(run_py() == f"home {doc}", "files-io open: ~/.local/bin/nyxus-open comes before PATH")
        # a non-executable candidate is skipped
        (home / ".local/bin/nyxus-open").chmod(0o644)
        check(run_js(str(doc)) == f"path {doc}", "NyxOpen.open: a non-executable ~/.local/bin copy is skipped")


# ── repo-wide: no ~/.local/bin/<tool> without the /usr/local/bin/<tool> fallback ──────────────────────
CODE_EXT = (".qml", ".js", ".py")
LOCAL_TOOL = re.compile(r"\.local/bin/([A-Za-z0-9_.-]+)")


def is_comment(line: str) -> bool:
    s = line.lstrip()
    return s.startswith(("//", "#", "*", "/*"))


def test_repo_wide() -> None:
    hits = []
    scanned = 0
    for f in sorted((REPO / "quickshell").rglob("*")):
        if f.suffix not in CODE_EXT or not f.is_file() or "/tests/" in str(f) or "__pycache__" in str(f):
            continue
        scanned += 1
        text = f.read_text(errors="replace")
        for n, line in enumerate(text.splitlines(), 1):
            if is_comment(line):
                continue
            for tool in LOCAL_TOOL.findall(line):
                if f"/usr/local/bin/{tool}" not in text:
                    hits.append(f"{f.relative_to(REPO)}:{n} ~/.local/bin/{tool}")
    check(scanned > 100, f"repo-wide: {scanned} shell QML/JS/Python files scanned")
    check(not hits, "repo-wide: every ~/.local/bin/<tool> in shell code has its /usr/local/bin/<tool> fallback",
          "; ".join(hits))


def main() -> int:
    for t in (test_units, test_env_shebang, test_preset, test_build_iso, test_gate_functional, test_portals, test_nyxus_open,
              test_repo_wide):
        t()
    print(f"---- {PASS} passed, {FAIL} failed")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
