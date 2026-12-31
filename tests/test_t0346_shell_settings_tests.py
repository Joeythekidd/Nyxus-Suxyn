#!/usr/bin/env python3
"""T-0346 regression suite — covers all 7 proposals in TK-1201:

  1. PRP-0276  quickshell/shell.qml — LiveWall's HeadlinerSky sets restWhenAway: true and
               gates active with !liveWall.coveredByViewport && !PowerState.screenCovered(liveWall.screen)
  2. PRP-0293  quickshell/shell.qml — onShellKey yields Snap Assist / layouts picker keys before
               other shell actions (Super+M, Super+A, Start, Task View, Power, etc.) without breaking
               lmb/rmb/winpoke/alttab-release/snap-* or altStep's 45 ms grab-release wait
  3. PRP-0234  quickshell/SetPageBackup.qml & SetPageUpdates.qml — local-time snapper CSV dates
               are parsed as local time (no bogus +"Z" UTC shift) while still honouring explicit Z
               or ±HH:MM offsets; SetPageUpdates rollback copy honestly reflects T-0096 kept groups
  4. PRP-0383  quickshell/SetPageLanguage.qml — writeLayouts / moveLayout / add / remove / start-with
               preserve each kept layout's positional variant in kb_variant (including the installer's
               kbDefaultVariant when kb_variant was unset)
  5. PRP-0224  tests/test_t0050_static.py — passes TMPDIR=t to scripts/install-greeter.sh so mktemp -d
               stays inside the temporary test dir instead of leaking into /tmp
  6. PRP-0285  tests/qs-loadtest.sh — provides a harmless scanimage PATH stub and empty SANE_CONFIG_DIR
               inside the headless cage so libsane-hpaio cannot SIGABRT on the nonexistent system bus
  7. PRP-0352  quickshell/tests/test_clip_private.py — never leaves quickshell/__pycache__ behind,
               even when invoked without -B or parent PYTHONDONTWRITEBYTECODE

Run: python3 -B tests/test_t0346_shell_settings_tests.py   (exit 0 = PASS)
"""
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"), flush=True)
    if not cond:
        bad += 1


def run_qs(tree, qml_name, qml_body, extra_env=None, timeout=45):
    """Run a scratch QML entry against a temp copy of quickshell/ on QT_QPA_PLATFORM=offscreen."""
    qs_bin = shutil.which("qs")
    if not qs_bin:
        return None, "qs not installed"
    entry = tree / qml_name
    entry.write_text(qml_body, encoding="utf-8")
    with tempfile.TemporaryDirectory(prefix="t0346-run-") as d:
        dp = pathlib.Path(d)
        home = dp / "h"
        rdir = dp / "r"
        sane = dp / "sane"
        (home / ".config/nyxus").mkdir(parents=True)
        rdir.mkdir(mode=0o700)
        sane.mkdir()
        (dp / "bin").mkdir()
        for tool in ("hyprctl", "loginctl", "systemctl", "localectl", "pkexec", "sudo",
                     "udevadm", "scanimage", "nyxus-install-keymap", "nyxus-publish-look",
                     "nyxus-qt-look", "nyxus-brightness", "nyxus-set-wallpaper", "nyxus-undo"):
            p = dp / "bin" / tool
            p.write_text("#!/bin/sh\necho '[]'\n" if tool == "hyprctl" else "#!/bin/sh\nexit 0\n", encoding="utf-8")
            p.chmod(0o755)
        none_bus = f"unix:path={d}/no-bus"
        env = {
            "PATH": f"{dp}/bin:/usr/bin:/bin",
            "HOME": str(home),
            "TMPDIR": d,
            "XDG_RUNTIME_DIR": str(rdir),
            "LANG": "C.UTF-8",
            "PYTHONDONTWRITEBYTECODE": "1",
            "DBUS_SESSION_BUS_ADDRESS": none_bus,
            "DBUS_SYSTEM_BUS_ADDRESS": none_bus,
            "SANE_CONFIG_DIR": str(sane),
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "NYXUS_LOOK_SOCK": f"{d}/no.sock",
            "NYXUS_LOOK_FILE": f"{d}/no-look/look",
        }
        if extra_env:
            if "__settings__" in extra_env:
                (home / ".config/nyxus/settings.json").write_text(extra_env["__settings__"], encoding="utf-8")
            for k, v in extra_env.items():
                if not k.startswith("__"):
                    env[k] = str(v)
        r = subprocess.run(["timeout", "-k", "5", str(timeout), qs_bin, "-p", str(entry)],
                           env=env, cwd=d, capture_output=True, text=True, errors="replace")
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        m = re.search(r"T0346_JSON (\{.*\})", log)
        return (json.loads(m.group(1)) if m else None), log


def make_qs_tree(tmp, patch_login_kb=False, offscreen_snap=False):
    tree = pathlib.Path(tmp) / "qs"
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("tests", "scripts", "__pycache__"))
    if patch_login_kb:
        ap = tree / "HyprApply.qml"
        src = ap.read_text(encoding="utf-8")
        assert src.count('"/etc/nyxus/login-keyboard.conf"') == 1
        ap.write_text(src.replace('"/etc/nyxus/login-keyboard.conf"', 'Quickshell.env("T0346_LOGIN_KB")'), encoding="utf-8")
    if offscreen_snap:
        for fn in ("SnapLayouts.qml", "AltTab.qml"):
            p = tree / fn
            t = p.read_text(encoding="utf-8")
            t = re.sub(r"^ {4,8}(?:WlrLayershell\.|exclusiveZone|exclusionMode|anchors \{ left: true|mask: ).*\n", "", t, flags=re.M)
            t = re.sub(r"^    HyprlandFocusGrab \{.*?^    \}\n", "", t, flags=re.M | re.S)
            t = re.sub(r"^( *)PanelWindow \{", r"\1FloatingWindow {", t, flags=re.M)
            p.write_text(t, encoding="utf-8")
    return tree


# ── 1. PRP-0276: LiveWall's HeadlinerSky rests when locked, away, or covered ───────────────────
def part_prp0276():
    print("1. PRP-0276: LiveWall HeadlinerSky restWhenAway + screenCovered")
    shell_src = (QS / "shell.qml").read_text(encoding="utf-8")
    m = re.search(r"LiveWall\s*\{(.*?)HeadlinerSky\s*\{(.*?)\}", shell_src, re.S)
    ok(m is not None, "shell.qml contains HeadlinerSky inside LiveWall delegate")
    if not m:
        return
    lw_head, sky_block = m.group(1), m.group(2)
    ok("id: liveWall" in lw_head, "LiveWall delegate has id: liveWall")
    ok("restWhenAway: true" in sky_block, "LiveWall's HeadlinerSky sets restWhenAway: true")
    m_act = re.search(r"active:\s*([^\n]+)", sky_block)
    act_expr = m_act.group(1).strip() if m_act else ""
    ok("PowerState.screenCovered(liveWall.screen)" in act_expr and "!liveWall.coveredByViewport" in act_expr,
       "LiveWall's HeadlinerSky gates active with !liveWall.coveredByViewport && !PowerState.screenCovered(liveWall.screen)",
       act_expr)

    # Runtime QML check using real HeadlinerSky.qml + PowerState.qml + shell.qml's exact active expression
    with tempfile.TemporaryDirectory(prefix="t0346-276-") as tmp:
        tree = make_qs_tree(tmp)
        qml = f"""import Quickshell
import QtQuick
ShellRoot {{
    id: root
    Item {{
        id: liveWall
        property var screen: ({{ name: "DP-1" }})
        property bool coveredByViewport: false
        width: 400; height: 300
        HeadlinerSky {{
            id: sky
            anchors.fill: parent
            visible: true
            active: {act_expr}
            restWhenAway: true
            batterySaver: false
        }}
    }}
    Timer {{
        interval: 400; running: true
        onTriggered: {{
            WinCtl.mons = [{{ id: 0, name: "DP-1", x: 0, y: 0, w: 1920, h: 1080, wx: 0, wy: 0, ww: 1920, wh: 1030, focused: true, wsId: 1, special: "" }}];
            WinCtl.wins = [];
            PowerState.locked = false;
            var res = {{}};
            res.plain = {{ active: sky.active, stepping: sky.stepping }};
            PowerState.locked = true;
            res.locked = {{ active: sky.active, stepping: sky.stepping, level: PowerState.level }};
            PowerState.locked = false;
            WinCtl.wins = [{{ address: "0x1", mon: 0, vis: true, mini: false, pinned: false, special: false, wsId: 1, wsName: "1", fs: 0, x: 10, y: 10, w: 1900, h: 1010 }}];
            res.covered = {{ active: sky.active, stepping: sky.stepping, screenCovered: PowerState.screenCovered(liveWall.screen) }};
            WinCtl.wins = [];
            liveWall.coveredByViewport = true;
            res.viewport = {{ active: sky.active, stepping: sky.stepping }};
            liveWall.coveredByViewport = false;
            res.restored = {{ active: sky.active, stepping: sky.stepping }};
            console.log("T0346_JSON " + JSON.stringify(res));
            Qt.quit();
        }}
    }}
}}
"""
        got, log = run_qs(tree, "zz_t0346_276.qml", qml)
        ok(got is not None, "headless HeadlinerSky + PowerState ran cleanly", log[-800:])
        if got:
            ok(got["plain"]["active"] is True and got["plain"]["stepping"] is True,
               "uncovered and unlocked: LiveWall stars step", got["plain"])
            ok(got["locked"]["level"] == "rest" and got["locked"]["stepping"] is False,
               "locked (PowerState rest): LiveWall stars stop stepping", got["locked"])
            ok(got["covered"]["screenCovered"] is True and got["covered"]["active"] is False and got["covered"]["stepping"] is False,
               "covered by windows (PowerState.screenCovered): LiveWall stars stop stepping", got["covered"])
            ok(got["viewport"]["active"] is False and got["viewport"]["stepping"] is False,
               "covered by viewport: LiveWall stars stop stepping", got["viewport"])
            ok(got["restored"]["active"] is True and got["restored"]["stepping"] is True,
               "uncovered again: LiveWall stars resume stepping", got["restored"])


# ── 2. PRP-0293: Close Snap Assist before other shell key actions ──────────────────────────────
def part_prp0293():
    print("2. PRP-0293: shell.qml onShellKey yields Snap Assist before other shell keys")
    shell_src = (QS / "shell.qml").read_text(encoding="utf-8")
    keep_m = re.search(r"^    readonly property var _keepSnapKeys:\s*\(\{(.*?)\}\)", shell_src, re.M | re.S)
    conn_m = re.search(r"^    Connections\s*\{\s*target:\s*WinCtl\s*function onShellKey\(name, down\)\s*\{(.*?)^    \}", shell_src, re.M | re.S)
    key_m = re.search(r"^    readonly property var keyActions:\s*\(\{(.*?)\}\)\n", shell_src, re.M | re.S)
    ok(keep_m is not None and conn_m is not None and key_m is not None,
       "shell.qml defines keyActions, _keepSnapKeys, and onShellKey")
    if not (keep_m and conn_m and key_m):
        return
    all_keys = set(re.findall(r'^        "([a-z-]+)":', key_m.group(1), re.M))
    keep_keys = set(re.findall(r'"([a-z-]+)"\s*:\s*true', keep_m.group(1)))
    snap_keys = {f"snap-{d}" for d in ("left", "right", "up", "down", "tl", "tr", "bl", "br")}
    alttab_keys = {"alttab-next", "alttab-prev", "alttab-next-app", "alttab-prev-app", "alttab-sticky"}
    passive_keys = {"lmb", "rmb", "winpoke", "alttab-release"}
    expected_yield = {"minimise", "flyout", "start", "taskview", "power", "clipboard", "pulldown", "window-menu", "snap-layouts"}
    ok(keep_keys == (snap_keys | alttab_keys | passive_keys),
       "_keepSnapKeys excludes exactly lmb/rmb/winpoke/alttab-release, snap-*, and alttab-* (handled by altStep)",
       keep_keys ^ (snap_keys | alttab_keys | passive_keys))
    ok((all_keys - keep_keys) == expected_yield,
       "every non-excluded shell key (Super+M, Super+A, Start, Task View, Power, Clipboard, PullDown, Window menu, Snap layouts) triggers yieldKeys()",
       (all_keys - keep_keys) ^ expected_yield)

    # Runtime QML check executing shell.qml's ACTUAL onShellKey, _keepSnapKeys, altOpen, altStep, altCycle
    # alongside the real SnapLayouts.qml!
    alt_fns = re.findall(r"^    function alt(?:Open|Step)\(.*?^    \}\n", shell_src, re.M | re.S)
    alt_timer = re.findall(r"^    Timer \{\n        id: altCycle\n.*?^    \}\n", shell_src, re.M | re.S)
    keep_decl = shell_src[keep_m.start():keep_m.end()]
    conn_decl = shell_src[conn_m.start():conn_m.end()]
    with tempfile.TemporaryDirectory(prefix="t0346-293-") as tmp:
        tree = make_qs_tree(tmp, offscreen_snap=True)
        qml = f"""import Quickshell
import QtQuick
ShellRoot {{
    id: shellRoot
    SnapLayouts {{ id: snapLayouts }}
    QtObject {{
        id: altTab
        property var calls: []
        function step(dir, kind) {{ calls.push([dir, kind]); return "off"; }}
        function release(how) {{ calls.push(["release", how]); }}
    }}
    property var fired: []
    function rec(name) {{ fired.push([name, snapLayouts.open, snapLayouts.assist, snapLayouts.keyMode, WinCtl._ask !== null]); }}
    readonly property var keyActions: ({{
        "alttab-next":     {{ down: function () {{ shellRoot.altStep(1, ""); }} }},
        "alttab-prev":     {{ down: function () {{ shellRoot.altStep(-1, ""); }} }},
        "alttab-next-app": {{ down: function () {{ shellRoot.altStep(1, "app"); }} }},
        "alttab-prev-app": {{ down: function () {{ shellRoot.altStep(-1, "app"); }} }},
        "alttab-sticky":   {{ down: function () {{ shellRoot.altStep(1, "sticky"); }} }},
        "alttab-release":  {{ up:   function () {{ shellRoot.rec("alttab-release"); }} }},
        "snap-left":       {{ down: function () {{ shellRoot.rec("snap-left"); }} }},
        "snap-right":      {{ down: function () {{ shellRoot.rec("snap-right"); }} }},
        "snap-up":         {{ down: function () {{ shellRoot.rec("snap-up"); }} }},
        "snap-down":       {{ down: function () {{ shellRoot.rec("snap-down"); }} }},
        "snap-tl":         {{ down: function () {{ shellRoot.rec("snap-tl"); }} }},
        "snap-tr":         {{ down: function () {{ shellRoot.rec("snap-tr"); }} }},
        "snap-bl":         {{ down: function () {{ shellRoot.rec("snap-bl"); }} }},
        "snap-br":         {{ down: function () {{ shellRoot.rec("snap-br"); }} }},
        "snap-layouts":    {{ down: function () {{ shellRoot.rec("snap-layouts"); }} }},
        "window-menu":     {{ down: function () {{ shellRoot.rec("window-menu"); }} }},
        "minimise":        {{ down: function () {{ shellRoot.rec("minimise"); }} }},
        "start":           {{ down: function () {{ shellRoot.rec("start"); }} }},
        "taskview":        {{ down: function () {{ shellRoot.rec("taskview"); }} }},
        "flyout":          {{ down: function () {{ shellRoot.rec("flyout"); }} }},
        "clipboard":       {{ down: function () {{ shellRoot.rec("clipboard"); }} }},
        "pulldown":        {{ down: function () {{ shellRoot.rec("pulldown"); }} }},
        "power":           {{ down: function () {{ shellRoot.rec("power"); }} }},
        "lmb":             {{ down: function () {{ shellRoot.rec("lmb-down"); }}, up: function () {{ shellRoot.rec("lmb-up"); }} }},
        "rmb":             {{ down: function () {{ shellRoot.rec("rmb-down"); }}, up: function () {{ shellRoot.rec("rmb-up"); }} }},
        "winpoke":         {{ down: function () {{ shellRoot.rec("winpoke"); }} }}
    }})
{"".join(alt_fns + alt_timer)}
{keep_decl}
{conn_decl}
    function armAssist() {{
        snapLayouts.open = true;
        snapLayouts.assist = true;
        snapLayouts.keyMode = true;
        WinCtl._ask = ({{ a: "0x1" }});
    }}
    Timer {{
        interval: 400; running: true
        onTriggered: {{
            var out = {{ yielded: {{}}, kept: {{}}, alttab: {{}} }};
            var yieldNames = ["minimise", "flyout", "start", "taskview", "power", "clipboard", "pulldown", "window-menu", "snap-layouts"];
            for (var i = 0; i < yieldNames.length; ++i) {{
                var nm = yieldNames[i];
                shellRoot.fired = [];
                shellRoot.armAssist();
                WinCtl.shellKey(nm, true);
                out.yielded[nm] = {{
                    atAction: shellRoot.fired,
                    stillOpen: snapLayouts.open,
                    stillAssist: snapLayouts.assist,
                    stillKey: snapLayouts.keyMode,
                    askLeft: WinCtl._ask !== null
                }};
            }}
            var keepCases = [["lmb", true], ["lmb", false], ["rmb", true], ["winpoke", true], ["alttab-release", false], ["snap-left", true]];
            for (var j = 0; j < keepCases.length; ++j) {{
                var k = keepCases[j][0], dn = keepCases[j][1];
                shellRoot.fired = [];
                shellRoot.armAssist();
                WinCtl.shellKey(k, dn);
                out.kept[k + (dn ? ":down" : ":up")] = {{
                    atAction: shellRoot.fired,
                    stillOpen: snapLayouts.open,
                    stillAssist: snapLayouts.assist
                }};
            }}
            // alttab-next with switcher off: altStep must still observe held=true and arm altCycle!
            altCycle.stop(); altCycle.dirs = [];
            shellRoot.armAssist();
            WinCtl.shellKey("alttab-next", true);
            out.alttab = {{ stillOpen: snapLayouts.open, stillKey: snapLayouts.keyMode, waits: altCycle.running, dirs: altCycle.dirs.slice() }};
            console.log("T0346_JSON " + JSON.stringify(out));
            Qt.quit();
        }}
    }}
}}
"""
        got, log = run_qs(tree, "zz_t0346_293.qml", qml)
        ok(got is not None, "headless onShellKey + real SnapLayouts ran cleanly", log[-800:])
        if got:
            for nm in sorted(expected_yield):
                r = got["yielded"][nm]
                # atAction is [[nm, open, assist, keyMode, askNonNull]]: all four must already be false BEFORE action runs!
                closed_before = (len(r["atAction"]) == 1 and r["atAction"][0] == [nm, False, False, False, False])
                ok(closed_before and not r["stillOpen"] and not r["stillAssist"] and not r["stillKey"] and not r["askLeft"],
                   f"onShellKey({nm!r}, true) yields Snap Assist and clears _ask before running action", r)
            for label in ("lmb:down", "lmb:up", "rmb:down", "winpoke:down", "alttab-release:up", "snap-left:down"):
                r = got["kept"][label]
                ok(r["stillOpen"] and r["stillAssist"], f"onShellKey({label}) does not pre-dismiss Snap Assist", r)
            ok(not got["alttab"]["stillOpen"] and not got["alttab"]["stillKey"] and got["alttab"]["waits"] and got["alttab"]["dirs"] == [1],
               "alttab-next still closes Snap Assist AND preserves held=true so altCycle waits 45 ms", got["alttab"])


# ── 3. PRP-0234: Local-time snapper parsing + honest T-0096 rollback copy ──────────────────────
def part_prp0234():
    print("3. PRP-0234: SetPageBackup/SetPageUpdates local-time parsing + honest rollback copy")
    undo_src = (REPO / "bin/nyxus-undo").read_text(encoding="utf-8")
    ok("--utc" not in undo_src and "--csvout" in undo_src,
       "bin/nyxus-undo calls snapper --csvout without --utc (emits local time)")
    bk_src = (QS / "SetPageBackup.qml").read_text(encoding="utf-8")
    up_src = (QS / "SetPageUpdates.qml").read_text(encoding="utf-8")
    ok('+ "Z"' not in bk_src and '+ "Z"' not in up_src,
       "neither SetPageBackup.qml nor SetPageUpdates.qml appends a bogus 'Z' to snapper timestamps")
    ok("Every system file goes back" not in up_src,
       "SetPageUpdates.qml no longer claims 'Every system file goes back'")
    ok("passwords, accounts, saved networks and program data stay" in up_src,
       "SetPageUpdates.qml states that passwords, accounts, saved networks and program data stay (T-0096)")
    for lang in ("es", "fr"):
        tsv = (QS / "i18n" / f"{lang}.tsv").read_text(encoding="utf-8")
        ok("System files changed by this update go back to #%1, added packages included\t" in tsv
           and "passwords, accounts, saved networks and program data stay\t" in tsv,
           f"quickshell/i18n/{lang}.tsv carries translations for updated rollback copy")

    # Runtime QML check in TWO non-UTC timezones (EST UTC-5 and JST UTC+9) using the REAL pages!
    with tempfile.TemporaryDirectory(prefix="t0346-234-") as tmp:
        tree = make_qs_tree(tmp)
        qml = """import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        implicitWidth: 900; implicitHeight: 600
        SetPageBackup { id: bk; anchors.fill: parent }
        SetPageUpdates { id: up; anchors.fill: parent }
    }
    Timer {
        interval: 800; running: true
        onTriggered: {
            var res = {
                bkLocal: bk.planLine({ when: "2026-12-29 13:45:00", pre: 41, post: 42, package_count: 2, files: 5 }),
                upLocal: up.snapTime("2026-12-29 13:45:00"),
                upLocalIso: up.snapTime("2026-12-29T13:45:00"),
                upLocalNoSec: up.snapTime("2026-12-29 13:45"),
                bkUtc: bk.snapTime("2026-12-29 18:45:00Z"),
                upUtc: up.snapTime("2026-12-29T18:45:00Z"),
                bkOff: bk.snapTime("2026-12-29 15:45:00-0300"),
                upOff: up.snapTime("2026-12-29T15:45:00-03:00"),
                bkBad: bk.snapTime("not-a-date"),
                upBad: up.snapTime("not-a-date")
            };
            console.log("T0346_JSON " + JSON.stringify(res));
            Qt.quit();
        }
    }
}
"""
        settings_24h = json.dumps({"schema_version": 5, "clock_24h": True})
        est, log_est = run_qs(tree, "zz_t0346_234.qml", qml, extra_env={"TZ": "America/New_York", "__settings__": settings_24h})
        ok(est is not None, "real SetPageBackup + SetPageUpdates ran in TZ=America/New_York", log_est[-800:])
        if est:
            ok("13:45" in est["bkLocal"] and "08:45" not in est["bkLocal"],
               "EST: SetPageBackup.planLine keeps local snapper time 13:45 (not shifted to 08:45)", est["bkLocal"])
            ok("13:45" in est["upLocal"] and "08:45" not in est["upLocal"],
               "EST: SetPageUpdates.snapTime keeps local snapper time 13:45 (not shifted to 08:45)", est["upLocal"])
            ok("13:45" in est["upLocalIso"] and "13:45" in est["upLocalNoSec"],
               "EST: ISO-T and HH:MM local strings stay 13:45", (est["upLocalIso"], est["upLocalNoSec"]))
            ok("13:45" in est["bkUtc"] and "13:45" in est["upUtc"],
               "EST: explicit trailing Z (18:45Z) converts to 13:45 EST", (est["bkUtc"], est["upUtc"]))
            ok("13:45" in est["bkOff"] and "13:45" in est["upOff"],
               "EST: explicit offset (15:45-03:00 / -0300) converts to 13:45 EST", (est["bkOff"], est["upOff"]))
            ok(est["bkBad"] == "not-a-date" and est["upBad"] == "not-a-date",
               "invalid timestamp falls back to raw string", (est["bkBad"], est["upBad"]))

        jst, log_jst = run_qs(tree, "zz_t0346_234.qml", qml, extra_env={"TZ": "Asia/Tokyo", "__settings__": settings_24h})
        ok(jst is not None, "real SetPageBackup + SetPageUpdates ran in TZ=Asia/Tokyo", log_jst[-800:])
        if jst:
            ok("13:45" in jst["bkLocal"] and "22:45" not in jst["bkLocal"] and "13:45" in jst["upLocal"],
               "JST (UTC+9): local snapper time stays 13:45 (not shifted to 22:45)", (jst["bkLocal"], jst["upLocal"]))
            ok("03:45" in jst["upUtc"] and "30 Dec" in jst["upUtc"],
               "JST (UTC+9): explicit 18:45Z on Dec 29 converts to 03:45 Dec 30 JST", jst["upUtc"])


# ── 4. PRP-0383: SetPageLanguage preserves positional keyboard variants ────────────────────────
def part_prp0383():
    print("4. PRP-0383: SetPageLanguage preserves positional kb_variant across add/reorder/remove")
    with tempfile.TemporaryDirectory(prefix="t0346-383-") as tmp:
        tree = make_qs_tree(tmp, patch_login_kb=True)
        kb_conf = pathlib.Path(tmp) / "login-keyboard.conf"

        def run_case(name, login_text, settings_obj, ops_js):
            kb_conf.write_text(login_text, encoding="utf-8")
            qml = f"""import Quickshell
import QtQuick
ShellRoot {{
    FloatingWindow {{
        implicitWidth: 900; implicitHeight: 600
        SetPageLanguage {{ id: page; anchors.fill: parent }}
    }}
    function snap() {{
        return {{
            storedLayout: SettingsStore.stringValue("kb_layout", "<unset>"),
            storedVariant: SettingsStore.stringValue("kb_variant", "<unset>"),
            hyprLayout: HyprApply.kbLayout,
            hyprVariant: HyprApply.kbVariant,
            list: page.kbList,
            vars: page.kbVariants
        }};
    }}
    Timer {{
        interval: 600; running: true
        onTriggered: {{
            var out = {{}};
            out.init = snap();
            {ops_js}
            console.log("T0346_JSON " + JSON.stringify(out));
            Qt.quit();
        }}
    }}
}}
"""
            return run_qs(tree, f"zz_t0346_383_{name}.qml", qml,
                          extra_env={"T0346_LOGIN_KB": str(kb_conf), "__settings__": json.dumps(settings_obj)})

        # Case A: installer de + nodeadkeys, nothing stored
        ops_a = """
            page.writeLayouts(page.kbList.concat(["pl"]));
            out.afterAdd = snap();
            page.moveLayout(1, -1);
            out.afterMoveUp = snap();
            page.moveLayout(0, 1);
            out.afterMoveDown = snap();
            // simulate Remove on index 1 ("pl")
            var l1 = page.kbList.slice(), v1 = page.kbVariants.slice();
            l1.splice(1, 1); v1.splice(1, 1);
            page.writeLayouts(l1, v1);
            out.afterRemovePl = snap();
            // add pl again, then remove de (index 0)
            page.writeLayouts(page.kbList.concat(["pl"]), page.kbVariants.concat([""]));
            var l2 = page.kbList.slice(), v2 = page.kbVariants.slice();
            l2.splice(0, 1); v2.splice(0, 1);
            page.writeLayouts(l2, v2);
            out.afterRemoveDe = snap();
        """
        a, log_a = run_case("de", "XKB_DEFAULT_LAYOUT=de\nXKB_DEFAULT_VARIANT=nodeadkeys\nXKB_DEFAULT_OPTIONS=\n",
                            {"schema_version": 5}, ops_a)
        ok(a is not None, "Case A (installer de + nodeadkeys) ran cleanly", log_a[-800:])
        if a:
            ok(a["init"]["hyprLayout"] == "de" and a["init"]["hyprVariant"] == "nodeadkeys",
               "Case A init: installer default de + nodeadkeys active", a["init"])
            ok(a["afterAdd"]["storedLayout"] == "de,pl" and a["afterAdd"]["storedVariant"] == "nodeadkeys,"
               and a["afterAdd"]["hyprVariant"] == "nodeadkeys,",
               "Case A add pl: kb_layout='de,pl', kb_variant='nodeadkeys,'", a["afterAdd"])
            ok(a["afterMoveUp"]["storedLayout"] == "pl,de" and a["afterMoveUp"]["storedVariant"] == ",nodeadkeys"
               and a["afterMoveUp"]["hyprVariant"] == ",nodeadkeys",
               "Case A move pl first: kb_layout='pl,de', kb_variant=',nodeadkeys'", a["afterMoveUp"])
            ok(a["afterMoveDown"]["storedLayout"] == "de,pl" and a["afterMoveDown"]["storedVariant"] == "nodeadkeys,",
               "Case A move pl back down: kb_layout='de,pl', kb_variant='nodeadkeys,'", a["afterMoveDown"])
            ok(a["afterRemovePl"]["storedLayout"] == "de" and a["afterRemovePl"]["storedVariant"] == "nodeadkeys",
               "Case A remove pl: kb_layout='de', kb_variant='nodeadkeys'", a["afterRemovePl"])
            ok(a["afterRemoveDe"]["storedLayout"] == "pl" and a["afterRemoveDe"]["storedVariant"] == "",
               "Case A remove de: kb_layout='pl', kb_variant=''", a["afterRemoveDe"])

        # Case B: installer us,ru + ,phonetic, nothing stored -> add de -> reorder ru first -> remove ru
        ops_b = """
            page.writeLayouts(page.kbList.concat(["de"]));
            out.afterAdd = snap();
            // 1-arg reorder: ru first
            page.writeLayouts(["ru", "us", "de"]);
            out.afterRuFirst = snap();
            // 1-arg remove ru
            page.writeLayouts(["us", "de"]);
            out.afterRemoveRu = snap();
        """
        b, log_b = run_case("ru", "XKB_DEFAULT_LAYOUT=us,ru\nXKB_DEFAULT_VARIANT=,phonetic\nXKB_DEFAULT_OPTIONS=grp:alt_shift_toggle\n",
                            {"schema_version": 5}, ops_b)
        ok(b is not None, "Case B (installer us,ru + ,phonetic) ran cleanly", log_b[-800:])
        if b:
            ok(b["afterAdd"]["storedLayout"] == "us,ru,de" and b["afterAdd"]["storedVariant"] == ",phonetic,",
               "Case B add de: kb_layout='us,ru,de', kb_variant=',phonetic,'", b["afterAdd"])
            ok(b["afterRuFirst"]["storedLayout"] == "ru,us,de" and b["afterRuFirst"]["storedVariant"] == "phonetic,,",
               "Case B reorder ru first (1-arg writeLayouts): kb_layout='ru,us,de', kb_variant='phonetic,,'", b["afterRuFirst"])
            ok(b["afterRemoveRu"]["storedLayout"] == "us,de" and b["afterRemoveRu"]["storedVariant"] == "",
               "Case B remove ru: kb_layout='us,de', kb_variant=''", b["afterRemoveRu"])

        # Case C: duplicate layout us,us with ,dvorak -> moveLayout swaps variants cleanly
        ops_c = """
            page.moveLayout(0, 1);
            out.afterSwap = snap();
            var l = page.kbList.slice(), v = page.kbVariants.slice();
            l.splice(1, 1); v.splice(1, 1);
            page.writeLayouts(l, v);
            out.afterDropSecond = snap();
        """
        c, log_c = run_case("dup", "XKB_DEFAULT_LAYOUT=us\nXKB_DEFAULT_VARIANT=\nXKB_DEFAULT_OPTIONS=\n",
                            {"schema_version": 5, "kb_layout": "us,us", "kb_variant": ",dvorak"}, ops_c)
        ok(c is not None, "Case C (duplicate us,us + ,dvorak) ran cleanly", log_c[-800:])
        if c:
            ok(c["afterSwap"]["storedLayout"] == "us,us" and c["afterSwap"]["storedVariant"] == "dvorak,",
               "Case C moveLayout swaps variants even for duplicate layout codes", c["afterSwap"])
            ok(c["afterDropSecond"]["storedLayout"] == "us" and c["afterDropSecond"]["storedVariant"] == "dvorak",
               "Case C removing second us preserves dvorak on remaining us", c["afterDropSecond"])


# ── 5. PRP-0224: test_t0050_static.py passes TMPDIR=t to install-greeter.sh ────────────────────
def part_prp0224():
    print("5. PRP-0224: test_t0050_static.py passes TMPDIR to scripts/install-greeter.sh")
    src = (REPO / "tests/test_t0050_static.py").read_text(encoding="utf-8")
    m = re.search(r'install-greeter\.sh.*?\n\s*env=(\{[^\n]+\})', src, re.S)
    ok(m is not None and '"TMPDIR": t' in m.group(1),
       'tests/test_t0050_static.py passes "TMPDIR": t to install-greeter.sh', m.group(1) if m else "not found")

    # Functional proof: run install-greeter.sh with a mktemp wrapper recording created paths
    with tempfile.TemporaryDirectory(prefix="t0346-224-") as t:
        spy_bin = pathlib.Path(t) / "spy"
        spy_bin.mkdir()
        log_file = pathlib.Path(t) / "mktemp.log"
        real_mktemp = shutil.which("mktemp")
        wrapper = spy_bin / "mktemp"
        wrapper.write_text(
            f'#!/bin/sh\nout=$("{real_mktemp}" "$@")\nprintf "%s\\n" "$out" >> "{log_file}"\nprintf "%s\\n" "$out"\n',
            encoding="utf-8",
        )
        wrapper.chmod(0o755)
        r = subprocess.run(
            ["bash", str(REPO / "scripts/install-greeter.sh"), "--install"],
            capture_output=True, text=True,
            env={"PATH": f"{spy_bin}:{os.environ.get('PATH', '/usr/bin')}", "HOME": t, "TMPDIR": t, "NYXUS_GREETER_DEST": t + "/g"},
        )
        paths = [ln.strip() for ln in log_file.read_text(encoding="utf-8").splitlines() if ln.strip()] if log_file.is_file() else []
        ok(r.returncode == 0 and len(paths) >= 1 and all(p.startswith(t + "/") for p in paths),
           "install-greeter.sh with TMPDIR=t creates all mktemp dirs inside t (none leaked into /tmp)", (r.returncode, paths))


# ── 6. PRP-0285: qs-loadtest.sh scanimage guard ────────────────────────────────────────────────
def part_prp0285():
    print("6. PRP-0285: tests/qs-loadtest.sh scanimage PATH stub + empty SANE_CONFIG_DIR")
    script = REPO / "tests/qs-loadtest.sh"
    chk = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
    ok(chk.returncode == 0, "tests/qs-loadtest.sh passes bash -n", chk.stderr)

    # End-to-end execution with a fake cage + fake qs verifying the REAL qs-loadtest.sh environment!
    with tempfile.TemporaryDirectory(prefix="t0346-285-") as t:
        tp = pathlib.Path(t)
        fake_bin = tp / "bin"
        fake_bin.mkdir()
        probe_out = tp / "probe.json"

        # Fake cage passes through to its command after `--`
        fake_cage = fake_bin / "cage"
        fake_cage.write_text('#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = "--" ] && { shift; break; }; shift; done\nexec "$@"\n', encoding="utf-8")
        fake_cage.chmod(0o755)

        # Fake qs records command -v scanimage, runs scanimage, inspects SANE_CONFIG_DIR, and exits 124 (staying up)
        fake_qs = fake_bin / "fake-qs"
        fake_qs.write_text(f"""#!/bin/sh
if [ "$1" = "--version" ]; then echo "quickshell 0.0-stub"; exit 0; fi
sc=$(command -v scanimage)
scanimage -L >/dev/null 2>&1; sc_rc=$?
sane_cnt=$(ls -A "$SANE_CONFIG_DIR" | wc -l)
printf '{{"scanimage":"%s","scanimage_rc":%d,"sane_dir":"%s","sane_entries":%d,"dbus":"%s"}}\\n' \
  "$sc" "$sc_rc" "$SANE_CONFIG_DIR" "$sane_cnt" "$DBUS_SYSTEM_BUS_ADDRESS" > "{probe_out}"
echo "Launching config"
exit 124
""", encoding="utf-8")
        fake_qs.chmod(0o755)

        work = tp / "work"
        env = dict(os.environ)
        env["PATH"] = f"{fake_bin}:{env.get('PATH', '/usr/bin:/bin')}"
        env["QS_BIN"] = str(fake_qs)
        env["QS_LOADTEST_WORK"] = str(work)
        env["QS_SHELL_SECONDS"] = "5"
        r = subprocess.run(["bash", str(script), str(QS), "--mode", "shell", "--looks", "glacier"],
                           env=env, capture_output=True, text=True, timeout=30)
        ok(r.returncode == 0, "qs-loadtest.sh runs cleanly with scanimage guard", (r.stdout + r.stderr)[-600:])
        data = json.loads(probe_out.read_text(encoding="utf-8")) if probe_out.is_file() else {}
        ok(data.get("scanimage", "").startswith(str(work) + "/") and data.get("scanimage", "").endswith("/scanimage")
           and data.get("scanimage_rc") == 0,
           "inside cage PATH resolves scanimage to qs-loadtest's harmless stub (exit 0)", data)
        ok(data.get("sane_dir", "").startswith(str(work) + "/") and data.get("sane_entries") == 0,
           "inside cage SANE_CONFIG_DIR points to an empty directory", data)
        ok(data.get("dbus") == "unix:path=/nonexistent/qs-loadtest-system-bus",
           "isolated nonexistent D-Bus address is preserved", data)

        # If real /usr/bin/scanimage is installed, also prove empty SANE_CONFIG_DIR stops SIGABRT on nonexistent D-Bus
        real_scan = shutil.which("scanimage", path="/usr/bin:/bin")
        if real_scan:
            empty_sane = tp / "sane-empty"
            empty_sane.mkdir()
            rs = subprocess.run(
                ["bash", "-c", f'ulimit -c 0; exec "{real_scan}" -L'],
                env={"PATH": "/usr/bin:/bin", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/qs-loadtest-system-bus",
                     "SANE_CONFIG_DIR": str(empty_sane)},
                capture_output=True, text=True, timeout=20,
            )
            ok(rs.returncode == 0, "real /usr/bin/scanimage with empty SANE_CONFIG_DIR exits 0 (no SIGABRT)", (rs.returncode, rs.stderr[-300:]))


# ── 7. PRP-0352: test_clip_private.py leaves zero __pycache__ behind ───────────────────────────
def part_prp0352():
    print("7. PRP-0352: quickshell/tests/test_clip_private.py leaves zero __pycache__")
    test_file = QS / "tests/test_clip_private.py"
    src = test_file.read_text(encoding="utf-8")
    ok('"PYTHONDONTWRITEBYTECODE": "1"' in src,
       'test_clip_private.py passes "PYTHONDONTWRITEBYTECODE": "1" in subprocess env')
    qs_cache = QS / "__pycache__"
    tests_cache = QS / "tests/__pycache__"
    ok(not qs_cache.exists(), "quickshell/__pycache__ absent before running test_clip_private.py")

    clean_env = {k: v for k, v in os.environ.items() if k != "PYTHONDONTWRITEBYTECODE"}
    r1 = subprocess.run([sys.executable, "-B", str(test_file)], env=clean_env, capture_output=True, text=True, timeout=30)
    ok(r1.returncode == 0 and not qs_cache.exists() and not tests_cache.exists(),
       "python3 -B quickshell/tests/test_clip_private.py passes and creates no __pycache__", (r1.returncode, r1.stdout + r1.stderr))

    r2 = subprocess.run([sys.executable, str(test_file)], env=clean_env, capture_output=True, text=True, timeout=30)
    ok(r2.returncode == 0 and not qs_cache.exists() and not tests_cache.exists(),
       "python3 (without -B or parent PYTHONDONTWRITEBYTECODE) passes and creates no __pycache__", (r2.returncode, r2.stdout + r2.stderr))


if __name__ == "__main__":
    part_prp0276()
    part_prp0293()
    part_prp0234()
    part_prp0383()
    part_prp0224()
    part_prp0285()
    part_prp0352()
    print("\ntest_t0346_shell_settings_tests: %s" % ("PASS" if bad == 0 else f"FAIL ({bad})"))
    sys.exit(1 if bad else 0)
