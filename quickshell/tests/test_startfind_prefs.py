#!/usr/bin/env python3
"""set-coverage-1205: Start search honours Settings > Search (search_files, search_hidden, search_exclude).

Runs startfind.py in a throwaway HOME (a temp folder under this repo's tests dir is never used: the HOME is
tempfile's), with a fixture settings.json. Never touches the real home, cache or settings.
"""
import json, os, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
SF = os.path.join(os.path.dirname(HERE), "startfind.py")


def run(home, *a):
    env = {"HOME": home, "PATH": "/usr/bin:/bin", "XDG_CACHE_HOME": os.path.join(home, ".cache"),
           "XDG_CONFIG_HOME": os.path.join(home, ".config"), "LANG": "C.UTF-8"}
    r = subprocess.run([sys.executable, "-I", SF, *a], env=env, capture_output=True, text=True, timeout=60)
    return r.stdout.strip()


def settings(home, d):
    os.makedirs(os.path.join(home, ".config", "nyxus"), exist_ok=True)
    with open(os.path.join(home, ".config", "nyxus", "settings.json"), "w") as f:
        json.dump(d, f)


def main():
    fails = 0

    def check(name, ok, got=""):
        nonlocal fails
        print(("PASS  " if ok else "FAIL  ") + name + ("" if ok else "  got: " + str(got)[:300]))
        fails += 0 if ok else 1

    with tempfile.TemporaryDirectory(prefix="sf-prefs-", dir=os.environ.get("TMPDIR") or None) as home:
        for d in ("Documents/taxes", "Documents/plans", "Private/diary", ".secret"):
            os.makedirs(os.path.join(home, d))
        for f in ("Documents/taxes/zephyr-2025.pdf", "Documents/plans/zephyr-trip.txt",
                  "Private/diary/zephyr-notes.txt", ".secret/zephyr-key.txt"):
            open(os.path.join(home, f), "w").write("x")

        settings(home, {"schema_version": 5})                              # defaults
        run(home, "build")
        j = json.loads(run(home, "q", "zephyr"))
        names = sorted(x["name"] for x in j["files"])
        check("defaults: every file found", names == ["zephyr-2025.pdf", "zephyr-notes.txt", "zephyr-trip.txt"], names)
        st = json.loads(run(home, "stat"))
        check("stat: count, files on, no exclude", st["count"] >= 7 and st["files"] is True and st["exclude"] == [], st)

        settings(home, {"schema_version": 5, "search_exclude": ["~/Private"]})   # query filter, old index
        j = json.loads(run(home, "q", "zephyr"))
        names = sorted(x["name"] for x in j["files"])
        check("exclude: dropped from answers before a rebuild", "zephyr-notes.txt" not in names and len(names) == 2, names)
        run(home, "build")
        idx = open(os.path.join(home, ".cache", "nyxus", "startfind", "index.txt")).read()
        check("exclude: never written to the index", "/Private" not in idx and "zephyr-trip" in idx, idx[:200])
        st = json.loads(run(home, "stat"))
        check("stat: exclude expanded", st["exclude"] == [os.path.join(home, "Private")], st)

        j = json.loads(run(home, "q", ".secret"))
        check("hidden on (default): dot query searches hidden", j["state"] == "ok", j)

        settings(home, {"schema_version": 5, "search_hidden": False})
        j = json.loads(run(home, "q", ".secret"))
        check("hidden off: dot query answers nothing", j["files"] == [] and j["dirs"] == [], j)

        settings(home, {"schema_version": 5, "search_files": False})
        j = json.loads(run(home, "q", "zephyr"))
        check("files off: state off, nothing answered", j == {"files": [], "dirs": [], "total": 0, "state": "off"}, j)
        m0 = os.path.getmtime(os.path.join(home, ".cache", "nyxus", "startfind", "index.txt"))
        time.sleep(1.1)
        run(home, "build")
        m1 = os.path.getmtime(os.path.join(home, ".cache", "nyxus", "startfind", "index.txt"))
        check("files off: build does not index", m0 == m1, (m0, m1))

        open(os.path.join(home, ".config", "nyxus", "settings.json"), "w").write("{broken")
        time.sleep(1.1)
        run(home, "build")                                                 # defaults again: Private is back
        j = json.loads(run(home, "q", "zephyr"))
        check("unreadable settings = defaults", j["state"] == "ok" and len(j["files"]) == 3, j)

    print("test_startfind_prefs: %s" % ("PASS" if fails == 0 else "%d FAIL" % fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
