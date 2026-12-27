#!/usr/bin/env python3
"""T-0136 (PRP-0288): Settings > Keyboard shortcuts names only real clashes.

The shipped Hyprland config is read as the compositor reads it (source=, unbind, $variables) into the `binds -j` shape,
and the real settings-io.py lists it through a stand-in hyprctl. Nothing talks to the live session.
Run: python3 tests/test_t0136_shortcut_clashes.py   (exit 0 = PASS)
"""
import json, pathlib, re, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
MASK = {"SHIFT": 1, "CAPS": 2, "CTRL": 4, "CONTROL": 4, "ALT": 8, "MOD2": 16, "MOD3": 32, "SUPER": 64, "MOD5": 128}
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


def shipped_binds():
    env, binds = {}, []

    def walk(path):
        for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
            line = re.sub(r"(?<!#)#(?!#).*$", "", line).strip() if not line.lstrip().startswith("$nyxKeysUp") else line.strip()
            if "=" not in line:
                continue
            key, value = (x.strip() for x in line.split("=", 1))
            if key.startswith("$"):
                env[key] = value
                continue
            for name in sorted(env, key=len, reverse=True):
                value = value.replace(name, env[name])
            if key == "source":
                target = REPO / "hypr" / value.replace("~/.config/hypr/", "")
                if target.is_file():
                    walk(target)
            elif key == "submap":
                env["submap"] = "" if value == "reset" else value
            elif key == "unbind" or re.fullmatch(r"bind[a-z]*", key):
                flags = key[4:] if key.startswith("bind") else ""
                parts = [p.strip() for p in value.split(",", 3 if "d" in flags else 2)]
                mask = sum(MASK[m] for m in set(parts[0].upper().split()))
                chord = (mask, parts[1].lower())
                if key == "unbind":
                    binds[:] = [b for b in binds if (b["modmask"], b["key"].lower()) != chord]
                    continue
                rest = parts[3:] if "d" in flags else parts[2:]
                if "d" in flags:
                    action = [p.strip() for p in (rest[0] if rest else "").split(",", 1)]
                else:
                    action = [p.strip() for p in ",".join(rest).split(",", 1)]
                binds.append({"modmask": mask, "key": parts[1], "submap": env.get("submap", ""),
                              "dispatcher": action[0], "arg": action[1] if len(action) > 1 else "",
                              "description": parts[2] if "d" in flags else "",
                              "mouse": "m" in flags, "release": "r" in flags, "locked": "l" in flags,
                              "repeat": "e" in flags, "non_consuming": "n" in flags})

    walk(REPO / "hypr/hyprland.conf")
    return binds


def listed(binds):
    with tempfile.TemporaryDirectory() as tmp:
        tmp = pathlib.Path(tmp)
        (tmp / "bin").mkdir()
        (tmp / "binds.json").write_text(json.dumps(binds))
        (tmp / "bin/hyprctl").write_text(
            '#!/bin/sh\ncase "$1" in version) echo \'{"version":"0.56.2"}\' ;; binds) cat "%s" ;; *) exit 1 ;; esac\n'
            % (tmp / "binds.json"))
        (tmp / "bin/hyprctl").chmod(0o755)
        env = {"HOME": str(tmp), "XDG_CONFIG_HOME": str(tmp / ".config"), "XDG_RUNTIME_DIR": str(tmp),
               "PATH": "%s:/usr/bin:/bin" % (tmp / "bin"), "PYTHONDONTWRITEBYTECODE": "1"}
        r = subprocess.run([sys.executable, str(REPO / "quickshell/settings-io.py"), "binds-list"],
                           env=env, capture_output=True, text=True, timeout=60)
        if r.returncode:
            raise SystemExit("binds-list failed: %s" % r.stderr)
        return json.loads(r.stdout)


def bind(mask, key, dispatcher, arg, **flags):
    return dict({"modmask": mask, "key": key, "dispatcher": dispatcher, "arg": arg, "submap": "", "description": ""}, **flags)


shipped = shipped_binds()
pairs = [b for b in shipped if b["dispatcher"] == "global" and b["arg"].startswith("nyxus:")]
got = listed(shipped)
ok(len(shipped) > 100 and len(pairs) > 20, "the shipped config was read (%d binds, %d of them told to the shell)" % (len(shipped), len(pairs)))
ok(len(got["binds"]) == len(shipped), "every one of them is listed")
ok(got["conflicts"] == [], "the shipped shortcuts have no clash (%s)" % [(c["chord"], c["rows"]) for c in got["conflicts"]][:6])

up = "read -r nyxpid < x && kill -0 $nyxpid || nyxus-snap-window left"
glob = bind(64, "left", "global", "nyxus:snap-left")
line = bind(64, "left", "exec", up.replace("< x", '< "$XDG_RUNTIME_DIR/hypr/x/nyxus-keys"'))
mine = bind(64, "left", "exec", "firefox", description="Browser")
c = listed([glob, line, mine])["conflicts"]
ok(len(c) == 1 and len(c[0]["rows"]) == 2, "your own command on a shell shortcut's keys is still a clash, counted as two (%s)" % c)
c = listed([line, mine])["conflicts"]
ok(len(c) == 1, "without the shell bind the fallback line is an ordinary command: a clash")
c = listed([bind(64, "q", "killactive", ""), bind(64, "q", "exec", "x")])["conflicts"]
ok(len(c) == 1, "two real binds on one chord are a clash")
c = listed([bind(64, "a", "exec", "x"), bind(64, "a", "exec", "y", release=True)])["conflicts"]
ok(c == [], "press and release on one chord are not")
c = listed([bind(65, "c", "centerwindow", ""), bind(65, "c", "global", "nyxus:winpoke", non_consuming=True)])["conflicts"]
ok(c == [], "a watcher that passes the key on is not")

print("\ntest_t0136_shortcut_clashes: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
