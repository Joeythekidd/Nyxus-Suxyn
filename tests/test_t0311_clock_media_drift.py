#!/usr/bin/env python3
"""T-0311: Regression tests for 4 fixes across ClockApp, Media, media-io, and check-ship-drift.

Covers:
  1. PRP-0492 (quickshell/ClockApp.qml): World Clock city Repeater uses steady count model
     (win.cities.length) so dragging Compare slider updates bindings in place without
     destroying/recreating delegates (and preserves reorder/add/remove).
  2. PRP-0514 Part 2 (quickshell/Media.qml): win.ctl(...) caps concurrent helper processes
     (max 3 in flight) and coalesces queued seek/volume/next/prev commands so a held key or
     blocked lock never spawns unbounded python3 helpers while guaranteeing the latest
     pressed command runs when a slot frees.
  3. PRP-0484 Part 2 (quickshell/media-io.py): cmd_history_clear clears play counts and last
     played timestamps (and invalidates cached mixes-today.json) so Top artists (all time)
     and On repeat clear after 'History cleared', while preserving hearts/ratings/edits/
     __taken and keeping cmd_genre_write intact.
  4. PRP-0495 (scripts/check-ship-drift.py): QML scanner skips comments and JS regex literals
     (including lone backticks like /[*_`]/g) without opening bogus template strings, while
     still passing on the whole repo and catching real missing types/files/commands.
"""
import importlib.util
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import wave

ROOT = pathlib.Path(__file__).resolve().parents[1]
QS = ROOT / "quickshell"
sys.path.insert(0, str(QS / "tests"))
from t0265_room import REAL, Room  # noqa: E402

BAD = []


def ok(cond, what, detail=""):
    tag = "  ok   " if cond else "  FAIL "
    msg = tag + what + ("" if cond or not detail else "\n         " + str(detail)[:700])
    print(msg, flush=True)
    if not cond:
        BAD.append(what)


def make_wav(path, secs=60):
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(1000)
        w.writeframes(bytes(128 + (i * 5 % 7) for i in range(int(1000 * secs))))
    return str(path)


def test_static_guards():
    print("== 1. Static guards", flush=True)

    clock = (QS / "ClockApp.qml").read_text(encoding="utf-8")
    ok("model: win.cities.length" in clock and "model: win.cities\n" not in clock,
       "PRP-0492: ClockApp city Repeater uses steady win.cities.length model")
    ok("readonly property var c: (cy.index >= 0 && cy.index < win.cities.length) ? win.cities[cy.index] : null" in clock,
       "PRP-0492: ClockApp city delegate binds cy.c with null guard")

    media = (QS / "Media.qml").read_text(encoding="utf-8")
    ok("readonly property int ctlMaxInFlight: 3" in media and "function _ctlPump()" in media and "function _ctlKey(args)" in media,
       "PRP-0514: Media.qml defines ctlMaxInFlight=3, _ctlKey, and _ctlPump")

    mio = (QS / "media-io.py").read_text(encoding="utf-8")
    ok("def cmd_genre_write()" in mio,
       "Rule 5: cmd_genre_write was NOT deleted from quickshell/media-io.py")


def test_history_clear_play_counts():
    print("== 2. PRP-0484 Part 2: cmd_history_clear clears play counts, Top artists & On repeat", flush=True)
    base = os.environ.get("TMPDIR") or tempfile.gettempdir()
    os.makedirs(base, exist_ok=True)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="t311-hist-", dir=base))
    try:
        home = tmp / "h"
        music = home / "Music"
        data = home / ".local/share/nyxus/media"
        for d in (home / ".cache/nyxus", home / ".config/nyxus", data, music):
            d.mkdir(parents=True, exist_ok=True)
        env = {
            "HOME": str(home),
            "PATH": "/usr/bin:/bin",
            "LANG": "C.UTF-8",
            "TZ": "UTC",
            "PYTHONDONTWRITEBYTECODE": "1",
        }

        def io(*args):
            r = subprocess.run(
                [sys.executable, "-I", "-B", str(QS / "media-io.py"), *args],
                capture_output=True, text=True, env=env, timeout=60,
            )
            if r.returncode != 0 or "Traceback" in r.stderr:
                raise AssertionError(f"media-io {args} failed rc={r.returncode} err={r.stderr}")
            return json.loads(r.stdout)

        # Create 10 proper songs across 5 named artists (2 each so media-names marks artists sure,
        # satisfying TOP_NEEDS=(5,3), LEAST=5, and APART=5 for both Top artists and On repeat)
        artists = ("Kora Lin", "Maren Voss", "Taro Sato", "Dario Neri", "Sora Hale")
        songs = []
        for a_idx, art in enumerate(artists):
            for s_idx in range(2):
                p = make_wav(music / art / f"{art} - Song {a_idx}_{s_idx}.wav", secs=60)
                songs.append(p)

        listed = io("list")
        ok(listed.get("trackCount") == 10, "PRP-0484: test library indexed 10 songs", listed.get("trackCount"))

        # Record 2 plays per song (12 total plays -> populates history, stats.json plays/last, Top artists, On repeat)
        for p in songs:
            for _ in range(2):
                res = io("played", p, "120", "eof")
                assert res.get("counted") is True, res

        # Also add heart, rating, edit, and __taken watermark (all must survive history-clear!)
        io("love", "on", songs[0])
        io("rate", "5", songs[0])
        io("edit", songs[0], json.dumps({"title": "Custom Title"}))
        stats_path = data / "stats.json"
        st_before = json.loads(stats_path.read_text(encoding="utf-8"))
        st_before["__taken"] = {"rhythmbox": {"plays": 1700000000, "loved": []}}
        stats_path.write_text(json.dumps(st_before), encoding="utf-8")

        # Build index & today's mixes cleanly after recording plays
        (data / "mixes-today.json").unlink(missing_ok=True)
        ref = io("refresh", "quick")
        ok(ref.get("ok") is True, "PRP-0484: refresh quick succeeded", ref)

        top_before = io("top", "all")
        ok(top_before.get("basis") == "plays" and top_before.get("total", 0) >= 12,
           "PRP-0484: Top artists (all) populated by plays before clear", top_before)

        mixes_before = io("mixes")
        has_onrepeat_before = any(m.get("id") == "onrepeat" for m in mixes_before.get("rows") or [])
        ok(has_onrepeat_before, "PRP-0484: On repeat mix present before clear", mixes_before)

        list_before = io("list")
        ok(list_before.get("playsTotal", 0) >= 12 and len(list_before.get("history") or []) >= 12,
           "PRP-0484: list shows non-zero playsTotal and history before clear",
           (list_before.get("playsTotal"), len(list_before.get("history") or [])))

        # Now run history-clear!
        cleared = io("history-clear")
        ok(cleared.get("ok") is True, "PRP-0484: history-clear returned ok", cleared)

        # Verify history backed up and removed
        hist_backups = list(data.glob("history.jsonl.*"))
        ok(not (data / "history.jsonl").exists() and len(hist_backups) == 1,
           "PRP-0484: history.jsonl rotated to timestamped backup",
           [p.name for p in data.iterdir()])

        # Verify stats.json cleared plays & last, kept loved/rating/edit/__taken
        st_after = json.loads(stats_path.read_text(encoding="utf-8"))
        any_plays = any(isinstance(v, dict) and (v.get("plays") or v.get("last"))
                        for k, v in st_after.items() if k != "__taken")
        ok(not any_plays, "PRP-0484: stats.json has no plays or last timestamps remaining", st_after)
        s0 = st_after.get(songs[0]) or {}
        ok(s0.get("loved") is True and s0.get("rating") == 5 and (s0.get("edit") or {}).get("title") == "Custom Title",
           "PRP-0484: heart, rating, and tag edit preserved in stats.json", s0)
        ok(st_after.get("__taken") == {"rhythmbox": {"plays": 1700000000, "loved": []}},
           "PRP-0484: __taken import watermark preserved in stats.json", st_after.get("__taken"))
        ok(songs[1] not in st_after,
           "PRP-0484: tracks with only plays/last are pruned from stats.json", list(st_after.keys()))

        # Verify cached mixes-today.json invalidated
        ok(not (data / "mixes-today.json").exists(),
           "PRP-0484: mixes-today.json invalidated so stale On repeat is not served")

        # Verify Top artists (all), mostplayed, and list/On repeat are all cleared!
        top_after = io("top", "all")
        ok(top_after.get("basis") != "plays" and top_after.get("have", top_after.get("total", 0)) == 0,
           "PRP-0484: Top artists (all) cleared after history-clear", top_after)

        most_after = io("songs", "mostplayed")
        ok(most_after.get("state") == "none" and not (most_after.get("rows") or []),
           "PRP-0484: mostplayed list empty after history-clear", most_after)

        list_after = io("list")
        auto_after = [p.get("name") for p in (list_after.get("playlists") or []) if p.get("auto")]
        ok(list_after.get("playsTotal") == 0 and len(list_after.get("history") or []) == 0,
           "PRP-0484: list shows playsTotal=0 and empty history after clear",
           (list_after.get("playsTotal"), list_after.get("history")))
        ok("Auto · On repeat" not in auto_after,
           "PRP-0484: Auto · On repeat absent after history-clear + list", auto_after)

        mixes_after = io("mixes")
        has_onrepeat_after = any(m.get("id") == "onrepeat" for m in mixes_after.get("rows") or [])
        ok(not has_onrepeat_after,
           "PRP-0484: mixes no longer contains On repeat after history-clear", mixes_after)

        # Verify unreadable stats.json refuses history-clear cleanly without dropping history.jsonl
        if os.getuid() != 0:
            (data / "history.jsonl").write_text(json.dumps({"t": 1700000100, "path": songs[0], "secs": 120}) + "\n")
            stats_path.chmod(0)
            try:
                refused = io("history-clear")
            finally:
                stats_path.chmod(0o600)
            ok(refused.get("ok") is False and bool(refused.get("error")),
               "PRP-0484: unreadable stats.json refuses history-clear cleanly", refused)
            ok((data / "history.jsonl").exists(),
               "PRP-0484: history.jsonl untouched when stats.json is unreadable")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def test_ship_drift_scanner():
    print("== 3. PRP-0495: check-ship-drift.py comments & regex backtick scanner", flush=True)
    spec = importlib.util.spec_from_file_location("csd", str(ROOT / "scripts/check-ship-drift.py"))
    csd = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(csd)

    # Unit checks on strip_qml
    sample = "\n".join([
        "Item {",
        "    // comment with lone ` backtick and /* not block",
        "    /* block comment with ` backtick */",
        "    property real ratio: width / 2 + height / 2",
        "    property var r1: /[*_`]/g",
        "    property var r2: /^\\s*(```|~~~)/",
        '    property var r3: /([\\\\"`$])/g',
        "    property var r4: /[a/b`]/g",
        "    MissingType { id: bad }",
        "    property string s: MissingRef.value",
        '    property string f: "missing_asset.qml"',
        '    property var cmd: ["nyxus-nonexistent-tool"]',
        "    // trailing comment with ` backtick that used to close fake template!",
        "    property string realTpl: `hello ${StillChecked.prop} world`",
        "    property real divChain: (a + b) / c / d",
        "}",
    ])
    no_s, with_s = csd.strip_qml(sample)
    ok("MissingType {" in no_s, "PRP-0495: MissingType after lone-backtick regex survives strip_qml", no_s)
    ok("MissingRef.value" in no_s, "PRP-0495: MissingRef.value after regexes survives strip_qml", no_s)
    ok('"missing_asset.qml"' in with_s, "PRP-0495: file literal after regexes survives strip_qml", with_s)
    ok('"nyxus-nonexistent-tool"' in with_s, "PRP-0495: command literal after regexes survives strip_qml", with_s)
    ok("StillChecked.prop" in no_s, "PRP-0495: expression inside real template literal ${...} survives strip_qml", no_s)
    ok("width / 2 + height / 2" in no_s and "(a + b) / c / d" in no_s,
       "PRP-0495: division operators are not mistaken for regex literals", no_s)
    ok("`" not in no_s, "PRP-0495: comments and regex backticks stripped cleanly from code_without_strings", no_s)

    # End-to-end check on a temporary mini repo with lone backtick in regex + real drift findings
    base = os.environ.get("TMPDIR") or tempfile.gettempdir()
    os.makedirs(base, exist_ok=True)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="t311-drift-", dir=base))
    try:
        (tmp / "quickshell").mkdir(parents=True)
        (tmp / "scripts").mkdir(parents=True)
        shutil.copy(ROOT / "scripts/ship-drift-builtins.txt", tmp / "scripts/ship-drift-builtins.txt")
        (tmp / "scripts/ship-drift-allow.txt").write_text("", encoding="utf-8")
        (tmp / "scripts/ship-drift-local-types.txt").write_text("", encoding="utf-8")
        (tmp / "quickshell/shell.qml").write_text(
            "import QtQuick\n"
            "Item {\n"
            "    function clean(s) { return s.replace(/[*_`]/g, ''); }\n"
            "    BogusMissingType {}\n"
            "    property string p: 'missing_view.qml'\n"
            "    property var c: ['nyxus-ghost-cmd']\n"
            "    // later comment with ` backtick\n"
            "}\n",
            encoding="utf-8",
        )
        r = subprocess.run(
            [sys.executable, "-B", str(ROOT / "scripts/check-ship-drift.py"), "--root", str(tmp)],
            capture_output=True, text=True, timeout=30,
        )
        out = r.stdout + r.stderr
        ok(r.returncode == 1
           and "BogusMissingType" in out
           and "missing_view.qml" in out
           and "nyxus-ghost-cmd" in out,
           "PRP-0495: check-ship-drift catches missing type, file & command after lone-backtick regex",
           (r.returncode, out))

        # Full repo scan still passes cleanly
        r_repo = subprocess.run(
            [sys.executable, "-B", str(ROOT / "scripts/check-ship-drift.py"), "--root", str(ROOT)],
            capture_output=True, text=True, timeout=60,
        )
        ok(r_repo.returncode == 0 and "check-ship-drift: ok" in r_repo.stdout,
           "PRP-0495: check-ship-drift passes cleanly on full repo",
           (r_repo.returncode, r_repo.stdout + r_repo.stderr))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def runtime_clock_world_slider():
    print("== 4. Runtime: ClockApp World Clock slider keeps Repeater delegates alive (PRP-0492)", flush=True)
    room = Room(QS, "ClockApp", "Bus.clockAppOpen = true")
    find_rows = """(function () {
        var rows = [];
        root.walk(function (it) {
            if (it && it.c !== undefined && it.dragging !== undefined && it.index !== undefined) rows.push(it);
        });
        rows.sort(function (a, b) { return a.index - b.index; });
        return rows;
    })()"""
    steps = [
        {"n": "ready", "size": "1100x760", "hold": 300,
         "until": "win.cities.length >= 3", "most": 10000,
         "js": "root.steps._savedRows = " + find_rows + "; for (var k = 0; k < root.steps._savedRows.length; k++) root.steps._savedRows[k].objectName = 't311-row-' + k;",
         "get": "({ count: win.cities.length, saved: root.steps._savedRows.length, zones: win.zones.slice(), times: root.steps._savedRows.map(function (r) { return r.c ? r.c.time : ''; }) })"},
        {"n": "drag_slider", "hold": 250,
         "js": "(function () { var ticks = [-360, -240, -120, -60, 15, 45, 90, 180, 300, 420]; for (var k = 0; k < ticks.length; k++) win.compareMin = ticks[k]; })()",
         "get": """(function () {
             var now = """ + find_rows + """;
             var sameObj = now.length === root.steps._savedRows.length;
             var sameTags = [];
             for (var k = 0; k < now.length; k++) {
                 if (now[k] !== root.steps._savedRows[k]) sameObj = false;
                 sameTags.push(now[k].objectName || null);
             }
             return { sameObj: sameObj, tags: sameTags, compareMin: win.compareMin,
                      times: now.map(function (r) { return r.c ? r.c.time : ''; }) };
         })()"""},
        {"n": "reorder_add_remove", "hold": 250,
         "js": "(function () { win.compareMin = 0; win.moveZone(0, 2); root.steps._afterMove = win.zones.slice(); win.addZone('Europe/Berlin'); })()",
         "until": "win.cities.length === root.steps._savedRows.length + 1", "most": 8000,
         "get": "({ afterMove: root.steps._afterMove, afterAddZones: win.zones.slice(), afterAddCount: win.cities.length })"},
        {"n": "after_remove", "hold": 250,
         "js": "win.removeZone('Europe/Berlin')",
         "until": "win.cities.length === root.steps._savedRows.length", "most": 8000,
         "get": "({ afterRemoveZones: win.zones.slice(), afterRemoveCount: win.cities.length })"},
    ]
    try:
        said = room.run(steps, 90)
        ok(room.done() and len(said) == 4,
           "PRP-0492: ClockApp room completed all 4 steps",
           (list(said.keys()), room.log[-700:]))
        r0 = (said.get("ready") or {}).get("got") or {}
        r1 = (said.get("drag_slider") or {}).get("got") or {}
        r2 = (said.get("reorder_add_remove") or {}).get("got") or {}
        r3 = (said.get("after_remove") or {}).get("got") or {}

        ok(r0.get("count", 0) >= 3 and r0.get("saved") == r0.get("count"),
           "PRP-0492: found all initial World Clock city delegates", r0)
        ok(r1.get("sameObj") is True and r1.get("tags") == [f"t311-row-{k}" for k in range(r0.get("count", 0))],
           "PRP-0492: dragging Compare slider across 10 ticks destroyed ZERO city delegates", r1)
        ok(r1.get("compareMin") == 420 and r1.get("times") != r0.get("times"),
           "PRP-0492: city row times updated live in place as Compare slider moved",
           {"before": r0.get("times"), "after": r1.get("times")})
        z0 = r0.get("zones") or []
        expected_move = z0[1:3] + [z0[0]] + z0[3:] if len(z0) >= 3 else []
        ok(r2.get("afterMove") == expected_move and "Europe/Berlin" in (r2.get("afterAddZones") or [])
           and r2.get("afterAddCount") == len(z0) + 1,
           "PRP-0492: moveZone (reorder) and addZone work properly", r2)
        ok("Europe/Berlin" not in (r3.get("afterRemoveZones") or []) and r3.get("afterRemoveCount") == len(z0),
           "PRP-0492: removeZone works properly", r3)
        ok(not [e for e in room.errors() if "ClockApp" in e or "JSERR" in e or "TypeError" in e],
           "PRP-0492: zero ClockApp QML/JS errors", room.errors()[:6])
    finally:
        room.close()


def runtime_media_ctl_cap():
    print("== 5. Runtime: Media.qml ctl() concurrency cap & coalescing (PRP-0514 Part 2)", flush=True)
    room = Room(QS, "Media", "Bus.mediaOpen = true")
    # Intercept `media-io.py ctl ...` in python3 wrapper so we can block ctl slots and measure exact concurrency + order.
    ctl_wrapper = r"""#!/bin/bash
if [[ "$*" == *"media-io.py ctl "* ]]; then
  mkdir -p "$ST/inflight"
  me="$ST/inflight/$$"
  touch "$me"
  (
    flock 9
    c=$(ls -1 "$ST/inflight" 2>/dev/null | wc -l)
    m=$(cat "$ST/max_conc" 2>/dev/null || echo 0)
    [ "$c" -gt "$m" ] && printf '%s\n' "$c" > "$ST/max_conc"
    printf '%s\n' "${*#*media-io.py ctl }" >> "$ST/ctl_log"
  ) 9>"$ST/stat.lock"
  n=0
  while [ -f "$ST/hold_ctl" ] && [ "$n" -lt 200 ]; do
    sleep 0.05
    n=$((n+1))
  done
  rm -f "$me"
  printf '{"ok": true}\n'
  exit 0
fi
exec /usr/bin/python3 "$@"
"""
    (room.bin / "python3").write_text(ctl_wrapper, encoding="utf-8")
    (room.bin / "python3").chmod(0o755)
    (room.st / "hold_ctl").write_text("1", encoding="utf-8")

    steps = [
        {"n": "burst_while_blocked", "hold": 400,
         "js": """(function () {
             win.ctl(["seek-abs", "10"]);
             win.ctl(["seek-abs", "20"]);
             win.ctl(["seek-abs", "30"]);
             win.ctl(["seek-abs", "40"]);
             win.ctl(["seek-abs", "50"]);
             win.ctl(["volume", "40"]);
             win.ctl(["volume", "50"]);
             win.ctl(["volume", "60"]);
             win.ctl(["next"]);
             win.ctl(["next"]);
             win.ctl(["prev"]);
             win.ctl(["prev"]);
         })()""",
         "until": "win.ctlInFlight === 3", "most": 8000,
         "get": "({ inFlight: win.ctlInFlight, maxInFlight: win.ctlMaxInFlight, queueLen: win.ctlQueue.length, queue: win.ctlQueue.map(function (x) { return x.key + ':' + x.args.join(' '); }) })"},
        {"n": "drain_after_unblock", "sh": "rm -f \"$ST/hold_ctl\"", "hold": 200,
         "until": "win.ctlInFlight === 0 && win.ctlQueue.length === 0", "most": 10000,
         "get": "({ inFlight: win.ctlInFlight, queueLen: win.ctlQueue.length })"},
    ]
    try:
        said = room.run(steps, 90)
        ok(room.done() and len(said) == 2,
           "PRP-0514: Media room completed burst + drain steps",
           (list(said.keys()), room.log[-700:]))
        b = (said.get("burst_while_blocked") or {}).get("got") or {}
        d = (said.get("drain_after_unblock") or {}).get("got") or {}
        max_conc = int((room.st / "max_conc").read_text().strip()) if (room.st / "max_conc").exists() else -1
        ctl_log = (room.st / "ctl_log").read_text().splitlines() if (room.st / "ctl_log").exists() else []

        ok(b.get("inFlight") == 3 and b.get("maxInFlight") == 3,
           "PRP-0514: ctlInFlight capped at 3 while helper processes are blocked", b)
        ok(b.get("queueLen") == 4 and b.get("queue") == [
            "seek:seek-abs 50", "volume:volume 60", "next:next", "prev:prev",
        ], "PRP-0514: queued commands coalesced to latest seek/volume/next/prev", b)
        ok(d.get("inFlight") == 0 and d.get("queueLen") == 0,
           "PRP-0514: queue drained cleanly once lock/helpers unblocked", d)
        ok(1 <= max_conc <= 3,
           "PRP-0514: real OS-level concurrent ctl processes never exceeded 3",
           {"max_conc": max_conc, "ctl_log": ctl_log})
        ctl_cmds = [ln.split("media-io.py ctl ", 1)[-1] for ln in ctl_log]
        ok(len(ctl_cmds) == 7
           and "seek-abs 50" in ctl_cmds
           and "volume 60" in ctl_cmds
           and "next" in ctl_cmds
           and "prev" in ctl_cmds,
           "PRP-0514: exactly 7 ctl helpers ran (3 initial + 4 coalesced latest) including latest seek/volume/next/prev",
           ctl_cmds)
        ok(not [e for e in room.errors() if "Media.qml" in e or "JSERR" in e or "TypeError" in e],
           "PRP-0514: zero Media.qml QML/JS errors", room.errors()[:6])
    finally:
        room.close()


def main():
    test_static_guards()
    test_history_clear_play_counts()
    test_ship_drift_scanner()
    lacks = [t for t in ("qs", "cage", "wlr-randr") if not REAL.get(t)]
    if lacks:
        print("SKIP runtime checks: needs " + ", ".join(lacks), flush=True)
    else:
        runtime_clock_world_slider()
        runtime_media_ctl_cap()
    print("test_t0311_clock_media_drift: " + ("PASS" if not BAD else f"FAIL {len(BAD)}"), flush=True)
    return 1 if BAD else 0


if __name__ == "__main__":
    sys.exit(main())
