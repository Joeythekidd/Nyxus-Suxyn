#!/usr/bin/env python3
"""T-0342: Power sleep lock + battery/mains idle timers (PRP-0204) & Editor Unicode/notice polish (PRP-0505).

Verifies:
  1. PRP-0204 (quickshell/SetPagePower.qml):
     - `sleeper` uses `Sys.sleepCmd` (lock-first-then-suspend), never bare `["systemctl", "suspend"]`.
     - `parseHypridle` / `hypridleManagedBlock` / `hypridleWriter` cleanly read legacy
       `$battery_screen_off` / `$battery_sleep` listeners, migrate them into `# NYXUS-IDLE-MANAGED`,
       remove legacy battery listeners without touching custom user listeners, support turning
       battery sleep / screen-off Off or picking custom timeouts, and ALWAYS guard battery
       listeners with `[ "$(systemd-ac-power --verbose)" = no ] || exit 0` so desktops or plugged-in
       machines never sleep from a battery listener.
     - Real headless Quickshell (`cage -- qs`) on `SetPagePower.qml`: desktop hides battery rows;
       live `setIdle("battery-suspend", 0)` and `setIdle("battery-dpms", 900)` round-trip through
       real `hypridleWriter` and `hypridleProbe` against a real `hypridle.conf` fixture.
  2. PRP-0505 (quickshell/Editor.qml):
     - Updated start-page notice wording ("new unsaved text may not be kept safe") + ES/FR i18n.
     - `backupFailed` clears back to `false` once a subsequent crash copy succeeds (and stays true
       while another tab is still `notKept`).
     - Real headless Quickshell (`cage -- qs`) on `Editor.qml` + real `editor-io.py`: opening a file
       containing U+00A0 (NBSP), U+2028 (Line Separator), and U+2029 (Paragraph Separator), editing,
       and saving preserves the exact UTF-8 bytes (`\\xc2\\xa0`, `\\xe2\\x80\\xa8`, `\\xe2\\x80\\xa9`)
       while user-typed plain spaces and newlines remain plain ASCII `0x20` and `0x0a`.
     - Offscreen `qmltestrunner` on real `Editor.qml`: real `keyClick` edits before/between/after
       NBSP & LS, replacing selected NBSP with plain ASCII space, backspace + Undo recovery, and
       `indentLines`/`mapLines` preserving NBSP & LS.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B -m unittest -v tests/test_t0342_power_editor.py
"""
from __future__ import annotations

import fcntl
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
QT6 = pathlib.Path("/usr/lib/qt6/bin")
SET_POWER = QS / "SetPagePower.qml"
EDITOR = QS / "Editor.qml"
HYPRIDLE_CONF = REPO / "hypr" / "hypridle.conf"


def strip_comments(src: str) -> str:
    src = re.sub(r"/\*[\s\S]*?\*/", "", src)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", ln) for ln in src.splitlines())


def real_bin(tool: str) -> str | None:
    """Resolve real binary past run-tests.sh TRIPWIRE stand-ins."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK):
                with open(p, "rb") as fh:
                    if b"TRIPWIRE" not in fh.read(256):
                        return p
        except OSError:
            pass
    return None


def extract_qml_func(src: str, name: str) -> str:
    marker = f"    function {name}("
    i = src.index(marker)
    return src[i : src.index("\n    }\n", i) + 6].strip()


def extract_process_script(src: str, proc_id: str) -> str:
    m = re.search(
        rf'id:\s*{re.escape(proc_id)}\b.*?command:\s*\[[^\]]*"sh",\s*"-c",\s*(.*?)\]\s*\n',
        src,
        re.S,
    )
    assert m is not None, f"Could not extract sh -c command for Process {proc_id}"
    body = m.group(1)
    # Concatenate JS single-quoted string fragments (handling \' and \\)
    parts: list[str] = []
    i, n = 0, len(body)
    while i < n:
        if body[i] == "'":
            i += 1
            buf = []
            while i < n:
                ch = body[i]
                if ch == "\\" and i + 1 < n:
                    nxt = body[i + 1]
                    if nxt == "n":
                        buf.append("\n")
                    elif nxt == "t":
                        buf.append("\t")
                    elif nxt in ("'", "\\", '"'):
                        buf.append(nxt)
                    else:
                        buf.append("\\" + nxt)
                    i += 2
                    continue
                if ch == "'":
                    i += 1
                    break
                buf.append(ch)
                i += 1
            parts.append("".join(buf))
        else:
            i += 1
    return "".join(parts)


def parse_hypridle_listeners(text: str) -> list[dict[str, str]]:
    """Parse hypridle.conf listeners the way hypridle reads them (expanding $vars)."""
    names: dict[str, str] = {}
    listeners: list[dict[str, str]] = []
    cur: dict[str, str] | None = None
    in_general = False
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if re.match(r"^\$\w+\s*=", line):
            k, v = line[1:].split("=", 1)
            names[k.strip()] = v.strip()
            continue
        for k in sorted(names, key=len, reverse=True):
            line = line.replace("$" + k, names[k])
        if re.match(r"^listener\s*\{$", line):
            cur = {}
            listeners.append(cur)
        elif re.match(r"^general\s*\{$", line):
            in_general = True
            cur = None
        elif line == "}":
            cur = None
            in_general = False
        elif cur is not None and not in_general and "=" in line:
            k, v = line.split("=", 1)
            cur[k.strip()] = v.strip()
    return listeners


def load_tsv(lang: str) -> dict[str, str]:
    out: dict[str, str] = {}
    for line in (QS / "i18n" / f"{lang}.tsv").read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#! ") or "\t" not in line:
            continue
        a, b = line.split("\t", 1)
        out[a] = b
    return out


def run_cage_probe(tree: pathlib.Path, probe_qml: str, home: pathlib.Path,
                   extra_env: dict[str, str] | None = None, timeout_s: int = 90) -> str:
    cage = real_bin("cage")
    qs = real_bin("qs") or real_bin("quickshell")
    if not cage or not qs:
        raise unittest.SkipTest("cage or qs is not installed")
    probe = tree / "qs-probe-t0342.qml"
    probe.write_text(probe_qml, encoding="utf-8")
    run_dir = pathlib.Path(tempfile.mkdtemp(prefix="x342-", dir="/tmp"))
    run_dir.chmod(0o700)
    try:
        env = {
            "LANG": "C.UTF-8",
            "QML_XHR_ALLOW_FILE_READ": "1",
            "PATH": os.environ["PATH"],
            "HOME": str(home),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_STATE_HOME": str(home / ".local" / "state"),
            "XDG_RUNTIME_DIR": str(run_dir),
            "PYTHONDONTWRITEBYTECODE": "1",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0342-bus",
            "WLR_BACKENDS": "headless",
            "WLR_LIBINPUT_NO_DEVICES": "1",
            "WLR_RENDERER": "pixman",
            "NYXUS_LOOK": "ice",
            "QT_QPA_PLATFORM": "wayland",
        }
        if extra_env:
            env.update(extra_env)
        lockp = pathlib.Path(
            os.environ.get("NYX_APPS_LOCK")
            or os.environ.get("NYX_HEAVY_LOCK")
            or str(pathlib.Path.home() / ".nyx-test" / "apps.lock")
        )
        lockp.parent.mkdir(parents=True, exist_ok=True)
        with open(lockp, "w", encoding="utf-8") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            p = subprocess.run(
                ["timeout", "-k", "5", str(timeout_s), cage, "--", qs, "-p", str(probe)],
                env=env,
                capture_output=True,
                text=True,
            )
        return p.stdout + "\n" + p.stderr
    finally:
        shutil.rmtree(run_dir, ignore_errors=True)


def copy_qs_tree(dst: pathlib.Path) -> None:
    shutil.copytree(
        QS,
        dst,
        ignore=shutil.ignore_patterns(".git", ".claude", "*.bak*", "__pycache__"),
    )


class TestPowerStatic(unittest.TestCase):
    """Static and i18n checks for PRP-0204 (SetPagePower.qml) and PRP-0505 (Editor.qml)."""

    def test_sleeper_uses_sys_sleep_cmd(self):
        code = strip_comments(SET_POWER.read_text(encoding="utf-8"))
        m = re.search(r"Process\s*\{[^}]*id:\s*sleeper\b.*?\n    \}", code, re.S)
        self.assertIsNotNone(m, "sleeper Process not found in SetPagePower.qml")
        block = m.group(0)
        self.assertIn("command: Sys.sleepCmd", block)
        self.assertNotRegex(block, r'"systemctl"\s*,\s*"suspend"')
        self.assertIn("onExited:", block)
        self.assertIn("page.sleepNote", block)

    def test_editor_start_page_copy_and_translations(self):
        ed = EDITOR.read_text(encoding="utf-8")
        want = (
            "Start a new file, open one, or drop files here. "
            "The last crash copy failed, so new unsaved text may not be kept safe."
        )
        old = (
            "Start a new file, open one, or drop files here. "
            "The last crash copy failed, so unsaved text could NOT be kept safe."
        )
        self.assertIn(want, ed)
        self.assertNotIn(old, ed)

        new_strings = [
            want,
            "Screen off (on battery)",
            "Sleep when idle (on battery)",
            "While plugged in, powers the display off after %1 idle · any key or mouse move wakes it",
            "Off while plugged in · the display stays powered on",
            "On battery, powers the display off after %1 idle · any key or mouse move wakes it",
            "Off on battery · the display stays powered on",
            "While plugged in, locks the screen and sleeps after %1 idle",
            "Off while plugged in · stays awake until you close the lid or choose Sleep",
            "On battery, locks the screen and sleeps after %1 idle",
            "Off on battery · stays awake until you close the lid or choose Sleep",
        ]
        for lang in ("es", "fr"):
            tsv = load_tsv(lang)
            for s in new_strings:
                self.assertTrue(tsv.get(s), f"missing {lang}.tsv translation for {s!r}")


class TestPowerHypridleLogic(unittest.TestCase):
    """Test SetPagePower's real parseHypridle, hypridleManagedBlock, and hypridleWriter shell script."""

    def setUp(self):
        self.node = shutil.which("node", path="/usr/bin:/usr/local/bin")
        if not self.node:
            self.skipTest("node is not installed")
        self.tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0342-pwr-"))
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        self.home = self.tmp / "home"
        (self.home / ".config" / "hypr").mkdir(parents=True)
        self.cfg = self.home / ".config" / "hypr" / "hypridle.conf"
        self.src = SET_POWER.read_text(encoding="utf-8")
        self.writer_sh = extract_process_script(self.src, "hypridleWriter")
        self.probe_sh = extract_process_script(self.src, "hypridleProbe")

        for tool in ("awk", "cat", "chmod", "grep", "id", "mkdir", "mktemp", "mv",
                     "pgrep", "pkill", "printf", "rm", "setsid", "sh", "sleep"):
            real = shutil.which(tool, path="/usr/bin:/bin")
            if real:
                (self.bin / tool).symlink_to(real)
        # Stubs for runtime tools
        self._stub("hyprctl", 'echo "hyprctl $*" >> "$W/log"')
        self._stub("systemctl", 'if [ "$1" = "--user" ]; then exit 1; fi; echo "systemctl $*" >> "$W/log"')
        self._stub("brightnessctl", 'echo 500')
        self._stub("hypridle", 'echo "hypridle started" >> "$W/hypridle.log"')
        self._stub(
            "systemd-ac-power",
            '[ "$1" = --verbose ] || exit 3; read -r l < "$W/ac"; echo "$l"; [ "$l" = yes ]',
        )

    def _stub(self, name: str, body: str) -> None:
        p = self.bin / name
        if p.is_symlink() or p.exists():
            p.unlink()
        p.write_text("#!/bin/sh\n" + body + "\n", encoding="utf-8")
        p.chmod(0o755)

    def _env(self) -> dict[str, str]:
        return {
            "PATH": str(self.bin),
            "HOME": str(self.home),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_RUNTIME_DIR": str(self.tmp),
            "W": str(self.tmp),
            "LANG": "C.UTF-8",
        }

    def _eval_qml_js(self, conf_text: str, change: dict | None = None, want: dict | None = None,
                     has_battery: bool = False, running: bool = True) -> dict:
        js = (
            "String.prototype.arg = function (a) { return this.replace(/%\\d/, String(a)); };\n"
            "const qsTr = s => s;\n"
            "const page = { idleWant: null, idleWriteError: false, _hasBattery: false };\n"
            + extract_qml_func(self.src, "parseHypridle")
            + "\n"
            + extract_qml_func(self.src, "hypridleManagedBlock")
            + "\n"
            + "const [text, change, want, hasBat, running] = JSON.parse(require('fs').readFileSync(0, 'utf8'));\n"
            + "if (hasBat !== undefined) page._hasBattery = !!hasBat;\n"
            + "if (want) page.idleWant = want;\n"
            + "parseHypridle((running === false ? '' : 'RUNNING\\n') + 'HASBACKLIGHT\\nFILE\\n' + text);\n"
            + "const state = { dim: page.idleDimSecs, dpms: page.idleDpmsSecs, suspend: page.idleSuspendSecs,\n"
            + "  batteryDpms: page.batteryDpmsSecs, batterySleep: page.batterySleepSecs,\n"
            + "  batteryManaged: page.idleBatteryManaged,\n"
            + "  unmanaged: [page.idleUnmanagedDim, page.idleUnmanagedDpms, page.idleUnmanagedSuspend],\n"
            + "  note: page.idleNote, noteKind: page.idleNoteKind };\n"
            + "const out = { state };\n"
            + "if (change) out.block = hypridleManagedBlock(Object.assign({}, state, change));\n"
            + "console.log(JSON.stringify(out));\n"
        )
        r = subprocess.run(
            [self.node, "-e", js],
            input=json.dumps([conf_text, change, want, has_battery, running]),
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual((r.returncode, r.stderr), (0, ""), r.stderr)
        return json.loads(r.stdout)

    def _run_writer(self, block: str) -> None:
        r = subprocess.run(
            ["/bin/sh", "-c", self.writer_sh],
            input=block,
            env=self._env(),
            capture_output=True,
            text=True,
            timeout=20,
        )
        self.assertEqual(r.returncode, 0, f"hypridleWriter failed:\nSTDOUT:{r.stdout}\nSTDERR:{r.stderr}")

    def _simulate_idle(self, power_state: str, conf_text: str) -> dict[int, str]:
        self.cfg.write_text(conf_text, encoding="utf-8")
        ac_file = self.tmp / "ac"
        ac_file.write_text(power_state + "\n", encoding="utf-8")
        ac_bin = self.bin / "systemd-ac-power"
        had_ac = ac_bin.exists()
        if power_state == "missing" and had_ac:
            ac_bin.unlink()
        try:
            done: dict[int, set[str]] = {}
            log_file = self.tmp / "log"
            for lst in sorted(parse_hypridle_listeners(conf_text), key=lambda x: int(x["timeout"])):
                log_file.write_text("", encoding="utf-8")
                subprocess.run(
                    ["/bin/sh", "-c", lst["on-timeout"]],
                    env=self._env(),
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
                lines = [ln for ln in log_file.read_text(encoding="utf-8").splitlines() if ln]
                what = set()
                for ln in lines:
                    if "hl.dsp" in ln:
                        continue
                    if "dpms off" in ln:
                        what.add("off")
                    elif "suspend" in ln:
                        what.add("sleep")
                    else:
                        what.add(ln)
                if what:
                    done.setdefault(int(lst["timeout"]), set()).update(what)
            return {t: "+".join(sorted(w)) for t, w in done.items()}
        finally:
            if power_state == "missing" and had_ac:
                self._stub(
                    "systemd-ac-power",
                    '[ "$1" = --verbose ] || exit 3; read -r l < "$W/ac"; echo "$l"; [ "$l" = yes ]',
                )

    def test_legacy_read_then_turn_battery_sleep_off_preserves_custom_listener(self):
        custom = textwrap.dedent("""
            # Custom user listener
            listener {
              timeout    = 90
              on-timeout = echo custom-idle >> "$W/log"
            }
        """)
        initial = HYPRIDLE_CONF.read_text(encoding="utf-8") + custom
        self.cfg.write_text(initial, encoding="utf-8")

        parsed = self._eval_qml_js(initial)["state"]
        self.assertEqual(parsed["dim"], 300)
        self.assertEqual(parsed["dpms"], 600)
        self.assertEqual(parsed["suspend"], 0)
        self.assertEqual(parsed["batteryDpms"], 300)
        self.assertEqual(parsed["batterySleep"], 1200)
        self.assertFalse(parsed["batteryManaged"])
        self.assertEqual(parsed["unmanaged"], [False, False, False])

        # Turn battery sleep OFF (0), keeping battery screen off at 300
        block = self._eval_qml_js(initial, {"batteryManaged": True, "batterySleep": 0})["block"]
        self._run_writer(block)
        after = self.cfg.read_text(encoding="utf-8")

        # Legacy $battery_* vars & listeners must be gone; custom listener & general {} preserved
        self.assertNotRegex(after, r"(?m)^\s*\$battery_sleep\s*=")
        self.assertNotRegex(after, r"(?m)^\s*\$battery_screen_off\s*=")
        self.assertNotRegex(after, r"(?m)^\s*timeout\s*=\s*\$battery_")
        self.assertIn("general {", after)
        self.assertIn('on-timeout = echo custom-idle >> "$W/log"', after)
        self.assertIn("# nyxus-stage: battery-dpms", after)
        self.assertIn("# Stage: battery-suspend (off)", after)
        self.assertNotIn("# nyxus-stage: battery-suspend", after)

        # Re-read with parseHypridle + idleWant verification
        want = {"dim": 300, "dpms": 600, "suspend": 0, "batteryManaged": True, "batteryDpms": 300, "batterySleep": 0}
        re_parsed = self._eval_qml_js(after, want=want)["state"]
        self.assertEqual(re_parsed["batteryDpms"], 300)
        self.assertEqual(re_parsed["batterySleep"], 0)
        self.assertTrue(re_parsed["batteryManaged"])
        self.assertEqual(re_parsed["noteKind"], "ok")

        # Verify actual power-source dispatch!
        self.assertEqual(self._simulate_idle("no", after), {90: "custom-idle", 300: "off"})
        self.assertEqual(self._simulate_idle("yes", after), {90: "custom-idle", 600: "off"})
        self.assertEqual(self._simulate_idle("maybe", after), {90: "custom-idle", 600: "off"})
        self.assertEqual(self._simulate_idle("missing", after), {90: "custom-idle", 600: "off"})

    def test_custom_battery_and_mains_timers_and_ac_guard(self):
        initial = HYPRIDLE_CONF.read_text(encoding="utf-8")
        self.cfg.write_text(initial, encoding="utf-8")

        block = self._eval_qml_js(
            initial,
            {"batteryManaged": True, "dpms": 600, "suspend": 3600, "batteryDpms": 900, "batterySleep": 1800},
        )["block"]
        self._run_writer(block)
        after = self.cfg.read_text(encoding="utf-8")

        # Every battery listener MUST carry the systemd-ac-power --verbose = no guard
        bat_listeners = [
            lst for lst in parse_hypridle_listeners(after)
            if int(lst["timeout"]) in (900, 1800)
        ]
        self.assertEqual(len(bat_listeners), 2)
        for lst in bat_listeners:
            self.assertIn('[ "$(systemd-ac-power --verbose)" = no ] || exit 0', lst["on-timeout"])

        # Battery ("no"): only battery 900 (off) and 1800 (sleep) fire — NOT mains 600/3600
        self.assertEqual(self._simulate_idle("no", after), {900: "off", 1800: "sleep"})
        # Mains ("yes"), unknown ("maybe"), and desktop ("missing"): ONLY mains 600/3600 fire
        self.assertEqual(self._simulate_idle("yes", after), {600: "off", 3600: "sleep"})
        self.assertEqual(self._simulate_idle("maybe", after), {600: "off", 3600: "sleep"})
        self.assertEqual(self._simulate_idle("missing", after), {600: "off", 3600: "sleep"})

        # Now set mains sleep Off (0) while keeping battery sleep at 1800: desktop/mains NEVER sleep!
        block2 = self._eval_qml_js(
            after,
            {"batteryManaged": True, "dpms": 600, "suspend": 0, "batteryDpms": 900, "batterySleep": 1800},
        )["block"]
        self._run_writer(block2)
        after2 = self.cfg.read_text(encoding="utf-8")
        self.assertEqual(self._simulate_idle("no", after2), {900: "off", 1800: "sleep"})
        self.assertEqual(self._simulate_idle("yes", after2), {600: "off"})
        self.assertEqual(self._simulate_idle("maybe", after2), {600: "off"})
        self.assertEqual(self._simulate_idle("missing", after2), {600: "off"})

        # Verify paused-hypridle note aligns with _hasBattery (lockstep with SetCard.summary)
        bat_only_block = self._eval_qml_js(
            after2,
            {"batteryManaged": True, "dim": 0, "dpms": 0, "suspend": 0, "batteryDpms": 300, "batterySleep": 0},
        )["block"]
        self._run_writer(bat_only_block)
        bat_only_conf = self.cfg.read_text(encoding="utf-8")
        st_desk = self._eval_qml_js(bat_only_conf, has_battery=False, running=False)["state"]
        st_lap = self._eval_qml_js(bat_only_conf, has_battery=True, running=False)["state"]
        self.assertEqual(st_desk["note"], "", "desktop with only battery timer off-grid must not warn paused")
        self.assertEqual(st_lap["noteKind"], "warn", "laptop with active battery timer and stopped hypridle must warn paused")


class TestPowerQuickshellLive(unittest.TestCase):
    """Real headless Quickshell (`cage -- qs`) verification of SetPagePower.qml."""

    def test_power_page_live_desktop_hides_battery_and_writer_roundtrip(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0342-qspwr-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = tmp / "home"
        (home / ".config" / "nyxus").mkdir(parents=True)
        (home / ".config" / "hypr").mkdir(parents=True)
        (home / ".local" / "share").mkdir(parents=True)
        (home / ".local" / "state" / "nyxus").mkdir(parents=True)
        (home / ".cache").mkdir(parents=True)
        (home / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
        cfg = home / ".config" / "hypr" / "hypridle.conf"
        cfg.write_text(HYPRIDLE_CONF.read_text(encoding="utf-8"), encoding="utf-8")

        stubs = tmp / "bin"
        stubs.mkdir()
        reload_log = tmp / "reloads.log"
        (stubs / "hypridle").write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        (stubs / "hypridle").chmod(0o755)
        (stubs / "systemctl").write_text(
            "#!/bin/sh\n"
            'if [ "$1" = "--user" ] && [ "$2" = "is-active" ]; then exit 0; fi\n'
            f'if [ "$1" = "--user" ] && [ "$2" = "restart" ]; then echo "$*" >> {json.dumps(str(reload_log))}; exit 0; fi\n'
            "exit 1\n",
            encoding="utf-8",
        )
        (stubs / "systemctl").chmod(0o755)

        probe = textwrap.dedent(r"""
            import Quickshell
            import QtQuick
            ShellRoot {
                FloatingWindow {
                    id: w
                    visible: true; implicitWidth: 1000; implicitHeight: 2200
                    property int phase: 0
                    property int ticks: 0
                    Loader { id: ld; width: 1000; height: 2200 }
                    function visibleTitles(it, out) {
                        if (!it || it.visible === false) return out;
                        if (it.isSetRow === true && typeof it.title === "string") out.push(it.title);
                        for (var i = 0; i < it.children.length; ++i) visibleTitles(it.children[i], out);
                        return out;
                    }
                    Timer {
                        id: tm; interval: 500; running: true; repeat: true
                        onTriggered: {
                            w.ticks++;
                            if (w.ticks > 50) { console.log("TIMEOUT phase=" + w.phase); Qt.quit(); return; }
                            if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("SetPagePower.qml"), {}); return; }
                            if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                            if (ld.status !== Loader.Ready) return;
                            var p = ld.item;
                            if (w.phase === 0 && p.hypridleRead) {
                                console.log("PHASE1\u001f" + JSON.stringify({
                                    hasBattery: Sys.hasBattery,
                                    sleepCmd: Sys.sleepCmd,
                                    dim: p.idleDimSecs, dpms: p.idleDpmsSecs, suspend: p.idleSuspendSecs,
                                    batDpms: p.batteryDpmsSecs, batSleep: p.batterySleepSecs,
                                    batManaged: p.idleBatteryManaged,
                                    titles: w.visibleTitles(p, [])
                                }));
                                w.phase = 1;
                                p.setIdle("battery-suspend", 0);
                            } else if (w.phase === 1 && p.idleBatteryManaged && p.batterySleepSecs === 0 && p.idleNote !== "Applying\u2026") {
                                console.log("PHASE2\u001f" + JSON.stringify({
                                    dim: p.idleDimSecs, dpms: p.idleDpmsSecs, suspend: p.idleSuspendSecs,
                                    batDpms: p.batteryDpmsSecs, batSleep: p.batterySleepSecs,
                                    batManaged: p.idleBatteryManaged
                                }));
                                w.phase = 2;
                                p.setIdle("battery-dpms", 900);
                            } else if (w.phase === 2 && p.batteryDpmsSecs === 900 && p.idleNote !== "Applying\u2026") {
                                console.log("PHASE3\u001f" + JSON.stringify({
                                    dim: p.idleDimSecs, dpms: p.idleDpmsSecs, suspend: p.idleSuspendSecs,
                                    batDpms: p.batteryDpmsSecs, batSleep: p.batterySleepSecs,
                                    batManaged: p.idleBatteryManaged
                                }));
                                Qt.quit();
                            }
                        }
                    }
                }
            }
        """)
        log = run_cage_probe(
            tree,
            probe,
            home,
            extra_env={"NYXUS_BIN_DIR": str(stubs), "PATH": f"{stubs}:{os.environ['PATH']}"},
        )
        self.assertNotIn("LOADFAIL", log, log[-1200:])
        self.assertNotIn("TIMEOUT", log, log[-1200:])

        def grab(prefix: str) -> dict:
            for ln in log.splitlines():
                if prefix + "\u001f" in ln:
                    return json.loads(ln.split(prefix + "\u001f", 1)[1])
            self.fail(f"Missing {prefix} in Quickshell output:\n{log[-1500:]}")

        p1 = grab("PHASE1")
        self.assertFalse(p1["hasBattery"], "sealed headless cage has no system battery")
        self.assertNotIn("Screen off (on battery)", p1["titles"])
        self.assertNotIn("Sleep when idle (on battery)", p1["titles"])
        self.assertIn("nyxus-lock-guard", " ".join(p1["sleepCmd"]))
        self.assertEqual((p1["dim"], p1["dpms"], p1["suspend"]), (300, 600, 0))
        self.assertEqual((p1["batDpms"], p1["batSleep"]), (300, 1200))

        p2 = grab("PHASE2")
        self.assertTrue(p2["batManaged"])
        self.assertEqual((p2["batDpms"], p2["batSleep"]), (300, 0))

        p3 = grab("PHASE3")
        self.assertTrue(p3["batManaged"])
        self.assertEqual((p3["batDpms"], p3["batSleep"]), (900, 0))

        reloads = reload_log.read_text(encoding="utf-8").splitlines() if reload_log.exists() else []
        self.assertEqual(len(reloads), 2, f"expected 2 hypridle reloads, got {reloads}")

        final_conf = cfg.read_text(encoding="utf-8")
        self.assertNotIn("$battery_sleep", final_conf)
        self.assertNotIn("$battery_screen_off", final_conf)
        self.assertIn("# nyxus-stage: battery-dpms", final_conf)
        self.assertIn("timeout    = 900", final_conf)
        self.assertIn("# Stage: battery-suspend (off)", final_conf)


class TestEditorUnicodeAndNoticeLive(unittest.TestCase):
    """Real headless Quickshell (`cage -- qs`) + real `editor-io.py` tests for PRP-0505."""

    def test_nbsp_and_line_separator_roundtrip_on_edit_and_save(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0342-ed-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = tmp / "home"
        (home / ".config" / "nyxus").mkdir(parents=True)
        (home / ".local" / "share").mkdir(parents=True)
        (home / ".local" / "state" / "nyxus" / "editor").mkdir(parents=True)
        (home / ".cache").mkdir(parents=True)
        (home / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')

        doc = tmp / "unicode.txt"
        orig = "alpha\u00a0beta\u2028gamma\u2029delta\nepsilon"
        doc.write_bytes(orig.encode("utf-8"))

        probe = textwrap.dedent(f"""
            import Quickshell
            import QtQuick
            ShellRoot {{
                Scope {{
                    id: w
                    property int at: -1
                    Loader {{ id: ld }}
                    property var steps: [
                        [2400, function () {{ Bus.editorOpen = true; ld.item.firstOpen(); }}],
                        [2400, function () {{ ld.item.openPath({json.dumps(str(doc))}); }}],
                        [1200, function () {{
                            var c = ld.item.cur;
                            console.log("OPENED\\u001f" + JSON.stringify({{
                                dirty: c.dirty,
                                text: c.text(),
                                len: c.textLength()
                            }}));
                            // Type a letter at start, then plain ASCII space + plain LF at end
                            c.selectRange(0, 0);
                            c.insertAtCaret("Z");
                            c.selectRange(c.textLength(), c.textLength());
                            c.insertAtCaret(" end\\n");
                        }}],
                        [2000, function () {{
                            // Wait for crash copy to land in buffers/, then save to disk
                            ld.item.cur.save(false, null);
                        }}],
                        [2000, function () {{
                            var c = ld.item.cur;
                            console.log("SAVED\\u001f" + JSON.stringify({{
                                dirty: c.dirty,
                                text: c.text(),
                                len: c.textLength()
                            }}));
                        }}]
                    ]
                    Timer {{
                        id: t; interval: 900; running: true
                        onTriggered: {{
                            if (w.at < 0) {{
                                if (ld.status === Loader.Null) ld.setSource(Qt.resolvedUrl("Editor.qml"));
                                if (ld.status === Loader.Error) {{ console.log("LOADFAIL"); Qt.quit(); return; }}
                                if (ld.status !== Loader.Ready) {{ t.restart(); return; }}
                                w.at = 0;
                            }}
                            if (w.at >= w.steps.length) {{ console.log("DONE"); Qt.quit(); return; }}
                            var s = w.steps[w.at++];
                            try {{ s[1](); }} catch (e) {{ console.log("STEPERR " + e); }}
                            t.interval = s[0]; t.restart();
                        }}
                    }}
                }}
            }}
        """)
        log = run_cage_probe(tree, probe, home)
        self.assertNotIn("LOADFAIL", log, log[-1200:])
        self.assertNotIn("STEPERR", log, log[-1200:])
        self.assertIn("DONE", log, log[-1200:])

        expected = "Z" + orig + " end\n"
        saved_bytes = doc.read_bytes()
        self.assertEqual(saved_bytes, expected.encode("utf-8"))
        self.assertIn(b"\xc2\xa0", saved_bytes, "U+00A0 NBSP was lost on save")
        self.assertIn(b"\xe2\x80\xa8", saved_bytes, "U+2028 Line Separator was lost on save")
        self.assertIn(b"\xe2\x80\xa9", saved_bytes, "U+2029 Paragraph Separator was lost on save")
        self.assertTrue(saved_bytes.endswith(b" end\n"), "User-typed ASCII space and LF were altered")

        # Also check the discarded crash copy captured exact NBSP & LS before save moved it
        disc = list((home / ".local" / "state" / "nyxus" / "editor" / "discarded").glob("*.txt"))
        self.assertTrue(disc, "expected crash copy moved to discarded/ after save")
        self.assertEqual(disc[0].read_bytes(), expected.encode("utf-8"))

    def test_start_page_backup_failed_notice_and_recovery_clearing(self):
        tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0342-ednotice-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        tree = tmp / "qs"
        copy_qs_tree(tree)
        home = tmp / "home"
        (home / ".config" / "nyxus").mkdir(parents=True)
        (home / ".local" / "share").mkdir(parents=True)
        (home / ".local" / "state" / "nyxus" / "editor").mkdir(parents=True)
        (home / ".cache").mkdir(parents=True)
        (home / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')

        # Wrap editor-io.py so `backup` fails while flag file exists, then succeeds once removed.
        (tree / "editor-io-real.py").write_text((tree / "editor-io.py").read_text(encoding="utf-8"), encoding="utf-8")
        fail_flag = tmp / "fail_backup"
        fail_flag.write_text("1", encoding="utf-8")
        (tree / "editor-io.py").write_text(
            textwrap.dedent(f"""\
                #!/usr/bin/env python3
                import os, sys
                D = os.path.dirname(os.path.abspath(__file__))
                if len(sys.argv) > 1 and sys.argv[1] == "backup" and os.path.exists({json.dumps(str(fail_flag))}):
                    sys.exit(1)
                os.execv(sys.executable, [sys.executable, "-I", "-B", os.path.join(D, "editor-io-real.py")] + sys.argv[1:])
            """),
            encoding="utf-8",
        )
        (tree / "editor-io.py").chmod(0o755)

        probe = textwrap.dedent(f"""
            import Quickshell
            import Quickshell.Io
            import QtQuick
            ShellRoot {{
                Scope {{
                    id: w
                    property int at: -1
                    Loader {{ id: ld }}
                    Process {{ id: rmFlag; command: ["rm", "-f", {json.dumps(str(fail_flag))}] }}
                    function texts(it, out) {{
                        if (!it || it.visible === false) return out;
                        if (typeof it.text === "string" && it.text !== "") out.push(it.text);
                        for (var i = 0; i < it.children.length; ++i) texts(it.children[i], out);
                        return out;
                    }}
                    property var steps: [
                        [2400, function () {{ Bus.editorOpen = true; ld.item.firstOpen(); }}],
                        [1200, function () {{ ld.item.newTab(""); }}],
                        [2400, function () {{ ld.item.cur.insertAtCaret("draft"); }}],
                        [1200, function () {{ ld.item.closeTab(0, true); }}],
                        [1200, function () {{
                            console.log("FAILED_START\\u001f" + JSON.stringify({{
                                backupFailed: ld.item.backupFailed,
                                texts: w.texts(ld.item.contentItem, [])
                            }}));
                            rmFlag.running = true;
                        }}],
                        [1200, function () {{ ld.item.newTab(""); }}],
                        [2600, function () {{ ld.item.cur.insertAtCaret("recovered draft"); }}],
                        [1200, function () {{ ld.item.closeTab(0, true); }}],
                        [900, function () {{
                            console.log("RECOVERED_START\\u001f" + JSON.stringify({{
                                backupFailed: ld.item.backupFailed,
                                texts: w.texts(ld.item.contentItem, [])
                            }}));
                        }}]
                    ]
                    Timer {{
                        id: t; interval: 900; running: true
                        onTriggered: {{
                            if (w.at < 0) {{
                                if (ld.status === Loader.Null) ld.setSource(Qt.resolvedUrl("Editor.qml"));
                                if (ld.status === Loader.Error) {{ console.log("LOADFAIL"); Qt.quit(); return; }}
                                if (ld.status !== Loader.Ready) {{ t.restart(); return; }}
                                w.at = 0;
                            }}
                            if (w.at >= w.steps.length) {{ console.log("DONE"); Qt.quit(); return; }}
                            var s = w.steps[w.at++];
                            try {{ s[1](); }} catch (e) {{ console.log("STEPERR " + e); }}
                            t.interval = s[0]; t.restart();
                        }}
                    }}
                }}
            }}
        """)
        log = run_cage_probe(tree, probe, home)
        self.assertNotIn("LOADFAIL", log, log[-1200:])
        self.assertNotIn("STEPERR", log, log[-1200:])
        self.assertIn("DONE", log, log[-1200:])

        def grab(prefix: str) -> dict:
            for ln in log.splitlines():
                if prefix + "\u001f" in ln:
                    return json.loads(ln.split(prefix + "\u001f", 1)[1])
            self.fail(f"Missing {prefix} in log:\n{log[-1500:]}")

        st_fail = grab("FAILED_START")
        self.assertTrue(st_fail["backupFailed"])
        joined_fail = "\n".join(st_fail["texts"])
        self.assertIn("new unsaved text may not be kept safe", joined_fail)
        self.assertNotIn("so unsaved text could NOT be kept safe", joined_fail)

        st_ok = grab("RECOVERED_START")
        self.assertFalse(st_ok["backupFailed"], "backupFailed must clear after a subsequent crash copy succeeds")
        joined_ok = "\n".join(st_ok["texts"])
        self.assertIn("Unsaved text is kept safe even when you close the window.", joined_ok)
        self.assertNotIn("last crash copy failed", joined_ok)
        disc = list((home / ".local" / "state" / "nyxus" / "editor" / "discarded").glob("*.txt"))
        self.assertTrue(
            any(p.read_text(encoding="utf-8") == "recovered draft" for p in disc),
            f"expected recovered draft crash copy in discarded/, got {[p.read_text(encoding='utf-8') for p in disc]}",
        )


class TestEditorUnicodeKeyClicks(unittest.TestCase):
    """Fast deterministic QtTest keyClick/Undo/replace/mapLines verification on real Editor.qml."""

    def test_keyclicks_replace_undo_and_maplines(self):
        runner = QT6 / "qmltestrunner"
        if not runner.exists():
            self.skipTest("Qt 6 qmltestrunner is not installed")
        # Reuse the sealed offscreen QML harness from test_audit_pack_wave1_6
        sys.path.insert(0, str(REPO / "tests"))
        import test_audit_pack_wave1_6 as w6

        test_qml = textwrap.dedent(r"""
            import QtQuick
            import QtTest
            import Quickshell
            import "../shell"
            Item {
                id: root
                width: 900; height: 600
                property var disk: ({})
                property var calls: []
                Editor { id: ed; anchors.fill: parent }
                function answer(p) {
                    var v = p.command[2], a = p.command[3] || "", r = { ok: true, recent: [], files: {} };
                    calls = calls.concat([{ v: v, a: a, input: p.got }]);
                    if (v === "prefs") r = { ok: true, prefs: { autoClose: true }, recent: [] };
                    else if (v === "session") r = { ok: true, session: { tabs: [] }, kept: [] };
                    else if (v === "orphans") r = { ok: true, orphans: [], unread: [] };
                    else if (v === "open") { var t = disk[a] || ""; r = { ok: true, path: a, name: a.split("/").pop(), text: t, encoding: "utf-8", bom: false, eol: "lf", mixedEol: false, mtime: 1, size: t.length, writable: true, lines: t.split("\n").length, large: false }; }
                    else if (v === "save") { disk[a] = p.got; r = { ok: true, path: a, name: a.split("/").pop(), mtime: 2, size: p.got.length }; }
                    p.stdout.text = JSON.stringify(r); p.stdout.streamFinished(); p.running = false; p.exited(0, 0);
                }
                Connections {
                    target: Quickshell
                    function onBegan(p) { if (p.command[0] === "python3") Qt.callLater(function () { root.answer(p); }); }
                }
                TestCase {
                    name: "PRP0505"
                    when: windowShown
                    function initTestCase() { tryCompare(ed, "started", true); wait(50); }
                    function load(name, text) {
                        var path = "/u/" + name;
                        disk[path] = text; calls = [];
                        ed.openPath(path);
                        tryVerify(function () { return ed.cur && ed.cur.path === path && !ed.cur.waiting; }, 4000);
                        ed.cur.takeFocus();
                        return ed.cur;
                    }
                    function test_1_real_keyclicks_preserve_nbsp_and_ls() {
                        var orig = "hello\u00a0world\u2028second\u2029third\nplain";
                        var p = load("u1.txt", orig);
                        compare(p.text(), orig, "loaded text preserves NBSP, LS, PS");
                        // Type before NBSP
                        p.selectRange(0, 0); p.takeFocus();
                        keyClick("A");
                        compare(p.text(), "A" + orig, "keyClick before NBSP");
                        // Type plain ASCII space between NBSP and LS
                        p.selectRange(7, 7); p.takeFocus();
                        keyClick(" ");
                        compare(p.text(), "Ahello\u00a0 world\u2028second\u2029third\nplain", "plain ASCII space stays U+0020 while NBSP stays U+00A0");
                        // Type after LS
                        p.selectRange(14, 14); p.takeFocus();
                        keyClick("B");
                        compare(p.text(), "Ahello\u00a0 world\u2028Bsecond\u2029third\nplain", "keyClick after LS");
                        // Save and verify written disk text
                        p.save(false, null);
                        tryCompare(p, "dirty", false, 3000);
                        compare(disk["/u/u1.txt"], "Ahello\u00a0 world\u2028Bsecond\u2029third\nplain", "saved text keeps NBSP, LS, PS and new ASCII edits");
                    }
                    function test_2_replace_selected_nbsp_with_ascii_space_and_undo() {
                        var orig = "a\u00a0b\u2028c";
                        var p = load("u2.txt", orig);
                        // Select the NBSP at [1, 2) and type a plain ASCII space
                        p.selectRange(1, 2); p.takeFocus();
                        keyClick(" ");
                        compare(p.text(), "a b\u2028c", "replacing selected NBSP with space drops NBSP but keeps LS");
                        wait(400);
                        compare(p.dirty, true, "replacing NBSP with ASCII space must stay dirty");
                        // Undo restores NBSP!
                        p.undo();
                        compare(p.text(), orig, "Undo restores deleted NBSP");
                    }
                    function test_3_backspace_and_indent_lines_preserve_specials() {
                        var orig = "foo\u00a0bar\u2028baz\u00a0qux";
                        var p = load("u3.txt", orig);
                        // Select all and indent -> must preserve BOTH NBSPs and the U+2028 separator!
                        p.selectAll();
                        p.indentLines(1);
                        compare(p.text(), "    foo\u00a0bar\u2028    baz\u00a0qux", "indentLines preserves NBSP and U+2028");
                        // Backspace over first NBSP (now at index 7), then undo
                        p.selectRange(8, 8); p.takeFocus();
                        keyClick(Qt.Key_Backspace);
                        compare(p.text(), "    foobar\u2028    baz\u00a0qux", "backspace deletes NBSP and shifts remaining marks");
                        p.undo();
                        compare(p.text(), "    foo\u00a0bar\u2028    baz\u00a0qux", "undo restores backspaced NBSP");
                    }
                    function codes(s) {
                        var a = [];
                        for (var i = 0; i < s.length; i++) {
                            var c = s.charCodeAt(i);
                            a.push(c >= 32 && c < 127 ? s.charAt(i) : "\\u" + ("0000" + c.toString(16)).slice(-4));
                        }
                        return a.join("");
                    }
                    function test_s1_undo_later_edit_does_not_resurrect_replaced_nbsp() {
                        var p = load("s1.txt", "foo\u00a0bar");
                        p.selectRange(3, 4); p.takeFocus(); keyClick(" ");
                        compare(codes(p.text()), "foo bar");
                        p.selectRange(7, 7); p.takeFocus(); keyClick("!");
                        p.undo();
                        compare(codes(p.text()), "foo bar", "Undoing '!' must NOT resurrect replaced NBSP");
                        p.undo();
                        compare(codes(p.text()), "foo\\u00a0bar", "Second undo restores original NBSP");
                    }
                    function test_s2_saved_ascii_space_survives_later_undo() {
                        var p = load("s2.txt", "foo\u00a0bar");
                        p.selectRange(3, 4); p.takeFocus(); keyClick(" ");
                        p.save(false, null);
                        tryCompare(p, "dirty", false, 3000);
                        p.selectRange(7, 7); p.takeFocus(); keyClick("!");
                        p.undo();
                        wait(400);
                        compare(codes(p.text()), "foo bar", "Undoing '!' after save must keep ASCII space");
                        compare(p.dirty, false, "Undoing '!' back to saved ASCII text must be clean");
                    }
                    function test_s3_redo_after_undo_of_nbsp_replacement() {
                        var p = load("s3.txt", "foo\u00a0bar");
                        p.selectRange(3, 4); p.takeFocus(); keyClick(" ");
                        p.undo();
                        compare(codes(p.text()), "foo\\u00a0bar");
                        p.redo();
                        compare(codes(p.text()), "foo bar", "Redo must re-apply ASCII space replacement");
                    }
                    function test_s4_undo_inserted_nbsp_in_plain_file_never_corrupts_ascii_space() {
                        var p = load("s4.txt", "hello world");
                        p.selectRange(5, 5); p.insertAtCaret("\u00a0");
                        compare(codes(p.text()), "hello\\u00a0 world");
                        p.undo();
                        compare(codes(p.text()), "hello world", "Undo must NOT turn original ASCII space into NBSP");
                        p.redo();
                        compare(codes(p.text()), "hello\\u00a0 world", "Redo re-inserts NBSP cleanly");
                    }
                    function test_s5_autoclose_wrap_preserves_nbsp() {
                        var p = load("s5.txt", "hello\u00a0world");
                        p.selectRange(0, 11); p.takeFocus(); keyClick("(");
                        compare(codes(p.text()), "(hello\\u00a0world)", "Auto-close wrap must preserve NBSP");
                    }
                    function test_s6_duplicate_selection_preserves_nbsp() {
                        var p = load("s6.txt", "hello\u00a0world");
                        p.selectRange(0, 11); p.duplicateLines();
                        compare(codes(p.text()), "hello\\u00a0worldhello\\u00a0world", "duplicateLines must preserve NBSP");
                    }
                    function test_s7_undo_nbsp_replacement_after_prior_edit() {
                        var p = load("s7.txt", "a\u00a0b\u2028c");
                        p.selectRange(0, 0); p.takeFocus(); keyClick("Z");
                        p.selectRange(2, 3); p.takeFocus(); keyClick(" ");
                        compare(codes(p.text()), "Za b\\u2028c");
                        p.undo();
                        compare(codes(p.text()), "Za\\u00a0b\\u2028c", "Undo must restore NBSP even after earlier edit");
                    }
                    function test_s9_movelines_on_u2028_lines() {
                        var p = load("s9.txt", "line1\u2028line2");
                        p.selectRange(0, 0);
                        p.moveLines(1);
                        compare(codes(p.text()), "line2\\u2028line1", "moveLines must swap lines separated by U+2028");
                    }
                    function test_s10_undo_deleted_plain_space_does_not_become_nbsp() {
                        var p = load("s10.txt", "a\u00a0b\u2028c");
                        p.selectRange(2, 2); p.takeFocus(); keyClick(Qt.Key_Backspace);
                        keyClick(" ");
                        compare(codes(p.text()), "a b\\u2028c");
                        keyClick(Qt.Key_Backspace);
                        p.undo();
                        compare(codes(p.text()), "a b\\u2028c", "Undoing deletion of plain ASCII space must NOT turn it into NBSP");
                    }
                    function test_s11_coalesced_typing_and_select_all_delete_undo() {
                        // Coalesced insertion right after replacing NBSP with space + prior edit
                        var p = load("s11.txt", "foo\u00a0bar");
                        p.selectRange(0, 0); p.takeFocus(); keyClick("Z");
                        p.selectRange(4, 5); p.takeFocus(); keyClick(" "); keyClick("a");
                        compare(codes(p.text()), "Zfoo abar");
                        keyClick(Qt.Key_Z, Qt.ControlModifier);
                        compare(codes(p.text()), "Zfoo\\u00a0bar", "Coalesced Ctrl+Z restores NBSP and keeps earlier Z");
                        keyClick(Qt.Key_Z, Qt.ControlModifier | Qt.ShiftModifier);
                        compare(codes(p.text()), "Zfoo abar", "Ctrl+Shift+Z replays coalesced replacement");
                        // Select-all -> Backspace (empty document) -> Undo restores NBSP
                        var q = load("s11b.txt", "a\u00a0b\u2028c");
                        q.selectAll(); q.takeFocus(); keyClick(Qt.Key_Backspace);
                        compare(codes(q.text()), "");
                        keyClick(Qt.Key_Z, Qt.ControlModifier);
                        compare(codes(q.text()), "a\\u00a0b\\u2028c", "Undo from empty doc restores NBSP and U+2028");
                    }
                }
            }
        """)

        lp = w6.lock_power()
        source = EDITOR.read_text(encoding="utf-8")
        modules = {k: dict(v) for k, v in lp.MODULES.items() if k in ("Quickshell", "Quickshell.Io")}
        modules["Quickshell"]["singleton Quickshell"] = (
            'QtObject { signal began(var p); function env(n) { return ""; } '
            'function shellPath(p) { return p; } function execDetached(c) { } }'
        )
        modules["Quickshell.Io"]["Process"] = (
            'QtObject { property bool running: false; property var command: []; property bool stdinEnabled: false; '
            'property var stdout: null; property var stderr: null; property string got: ""\n'
            'signal started(); signal exited(int exitCode, int exitStatus); '
            'function write(s) { got += s; } function signal(n) { }\n'
            'onRunningChanged: if (running) { got = ""; started(); Quickshell.began(this); } }'
        )
        tokens = []
        for n in sorted(set(re.findall(r"\bTheme\.(\w+)", source))):
            if n in ("px", "soften", "typePx", "swaSeam"):
                tokens.append(
                    "function %s(v) { return %s; }"
                    % (n, "Math.round(v)" if n in ("px", "typePx") else '"#888888"' if n == "swaSeam" else "v")
                )
            elif n in ("mx", "mxBleed", "rose"):
                tokens.append("property bool %s: false" % n)
            elif n == "swaLitLook":
                tokens.append('property var swaLitLook: ["#111111", "#222222", "#333333", "#444444", "#555555"]')
            elif n == "swaTnum":
                tokens.append("property var swaTnum: ({})")
            elif n in ("fNum", "fUi", "fUiTitle", "swaNum"):
                tokens.append('property string %s: "%s"' % (n, "monospace" if n == "fNum" else "sans-serif"))
            elif n.startswith("swa"):
                tokens.append('property color %s: "#888888"' % n)
            else:
                tokens.append(
                    "property real %s: %s"
                    % (n, {"aHover": 0.1, "aWash": 0.1, "durQuick": 0, "hair": 1, "textCrisp": 0}.get(n, 8 if n[0] in "sr" else 13))
                )
        singles = {**w6.E8_SINGLES, "Theme": "QtObject { %s }" % "\n".join(tokens)}
        files = {n + ".qml": "import QtQuick\nimport QtQuick.Layouts\n" + body + "\n" for n, body in w6.E8_PARTS.items()}
        copies = {
            "Editor.qml": source,
            "EditorSyntax.js": (QS / "EditorSyntax.js").read_text(encoding="utf-8"),
            "NyxOpen.js": (QS / "NyxOpen.js").read_text(encoding="utf-8"),
        }
        rc, res, out = w6.engine(self, modules, singles, files, copies, test_qml)
        self.assertEqual((rc, [k for k, v in res.items() if v != "PASS"]), (0, []), out[-4000:])
        self.assertEqual(sum(bool(re.match(r"PRP0505::test_", k)) for k in res), 13, res)
        for bad in ("TypeError", "ReferenceError", "Unable to assign", "Binding loop"):
            self.assertNotIn(bad, out)


if __name__ == "__main__":
    unittest.main(verbosity=2)
