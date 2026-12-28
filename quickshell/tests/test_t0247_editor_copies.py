#!/usr/bin/env python3
"""T-0247 / T-0310: a part of test_t0246_editor_keeps_text.py, on its own because all of it takes longer than one test may.
Cases T to Y: damaged sessions, helpers that hang, and what each tab says about its crash copy.
Cases Z1–Z2 (T-0310 / PRP-0503, PRP-0504):
  Z1) While a crash copy is still on its way, the status bar must NOT say "kept safe" — only once the copy
      for the current text has actually landed.
  Z2) With autosave on and a slow save (4 s), typing on while the first save is in flight must not trip a
      false "Another program changed this file" conflict; both edits land cleanly on disk.

    python3 test_t0247_editor_copies.py [TREE]     TREE: the quickshell folder to test
"""
import json
import os
import shutil
import subprocess
import sys

here = os.path.dirname(os.path.abspath(__file__))
tree = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(here)
base_script = os.path.join(here, "test_t0246_editor_keeps_text.py")


def run_t0310_cases():
    saved_argv = sys.argv[:]
    sys.argv = [base_script, tree]
    src = open(base_script, encoding="utf-8").read()
    assert src.rstrip().endswith("\nmain()"), "expected trailing main() in test_t0246_editor_keeps_text.py"
    src = src.rstrip()[:-len("\nmain()")] + "\n"
    mod = type(sys)("_t0246_mod")
    mod.__file__ = base_script
    exec(compile(src, base_script, "exec"), mod.__dict__)
    sys.argv = saved_argv
    try:
        # Z1 (PRP-0503): while backup is pending/slow, status bar must say "keeping a copy…" and NOT "kept safe".
        # Once the copy lands, status bar says "kept safe". Typing again withdraws "kept safe" until that copy lands.
        log1, _, ed1 = mod.boot(
            "copypending",
            "",
            mod.seeder([mod.row("tz1")]),
            wrap_io=True,
            slow="backup|tz1|4",
            steps=[
                (3000, mod.FIRST),
                (1200, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("first draft");'),
                (300, 'w.dump("inflight1");'),
                (4500, 'void 0;'),
                (300, 'w.dump("landed1");'),
                (1200, 'ld.item.cur.insertAtCaret(" more");'),
                (300, 'w.dump("inflight2");'),
                (4500, 'void 0;'),
            ],
        )
        st1 = mod.states(log1)
        s_in1 = mod.at(st1.get("inflight1", {}), 0).get("status", "")
        s_ok1 = mod.at(st1.get("landed1", {}), 0).get("status", "")
        s_in2 = mod.at(st1.get("inflight2", {}), 0).get("status", "")
        s_end = mod.at(st1.get("end", {}), 0).get("status", "")
        mod.ok(
            "kept safe" not in s_in1 and "keeping a copy" in s_in1,
            "Z1: while the first crash copy is pending, status says keeping a copy and NOT kept safe",
            repr(s_in1),
        )
        mod.ok(
            s_ok1 == mod.SAFE,
            "Z1: once the first crash copy lands, status says kept safe",
            repr(s_ok1),
        )
        mod.ok(
            "kept safe" not in s_in2 and "keeping a copy" in s_in2,
            "Z1: typing again withdraws kept safe until the newer copy lands",
            repr(s_in2),
        )
        mod.ok(
            s_end == mod.SAFE and mod.bufs(ed1).get("tz1") == "first draft more",
            "Z1: once the newer crash copy lands, status says kept safe and buffer matches",
            repr(s_end) + " " + repr(mod.bufs(ed1)),
        )

        # Z2 (PRP-0504): autosave ON + slow save (4 s): typing on while Save #1 is in flight must not
        # trigger a false conflict dialog or "changed" banner; the coalesced Save #2 uses the fresh mtime.
        fz = mod.doc_("z2_auto.txt", "start\n")

        def seed_z2(h, ed):
            mod.seeder([mod.row("tz2", fz)])(h, ed)
            (h / ".config" / "nyxus" / "editor.json").write_text(
                json.dumps({"prefs": {"autosave": True}, "recent": []})
            )

        log2, _, _ = mod.boot(
            "autoslow",
            "",
            seed_z2,
            wrap_io=True,
            slow="save|z2_auto.txt|4",
            steps=[
                (3000, mod.FIRST),
                (2800, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("first ");'),
                # Save #1 is now in flight (takes 4 s). Type again; autoSaveT fires 2 s later while Save #1 is still running.
                (2600, 'ld.item.cur.insertAtCaret("second ");'),
                (300, 'w.dump("mid");'),
                # Wait for Save #1 to land and Save #2 (coalesced) to run with the fresh mtime and finish.
                (7500, 'void 0;'),
            ],
        )
        st2 = mod.states(log2)
        end2 = st2.get("end", {})
        notices2 = " ".join(end2.get("notices", []))
        mod.ok(
            end2.get("sheet") is False,
            "Z2: slow autosave with continued typing does not open a conflict dialog",
            json.dumps(end2)[:300],
        )
        mod.ok(
            mod.at(end2, 0).get("banner") == "" and "Another program" not in notices2,
            "Z2: no 'changed' banner or conflict notice after slow autosave",
            json.dumps(mod.at(end2, 0)) + " notices=" + repr(notices2),
        )
        mod.ok(
            mod.disk(fz) == "first second start\n" and mod.at(end2, 0).get("dirty") is False,
            "Z2: both edits landed cleanly on disk and tab is clean",
            "disk=" + repr(mod.disk(fz)) + " tab=" + json.dumps(mod.at(end2, 0)),
        )
        print("test_t0310_editor_z: " + ("PASS" if not mod.BAD else "FAIL %d" % len(mod.BAD)))
        return 1 if mod.BAD else 0
    finally:
        shutil.rmtree(mod.RUN, ignore_errors=True)


def main():
    r = subprocess.run(
        [sys.executable, "-I", "-B", base_script, tree] + "T U V W X Y".split()
    )
    rc_z = run_t0310_cases()
    sys.exit(1 if (r.returncode != 0 or rc_z != 0) else 0)


if __name__ == "__main__":
    main()
