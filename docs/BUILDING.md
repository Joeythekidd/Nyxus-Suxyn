# Reproducing the Nyxus-Suxyn build (start here if you are new to the repo)

This is the short, tested path from a fresh clone to "every gate is green and
I can bake the ISO". It does not need any maintainer machine, key or server.
The deeper developer notes are in [`dev/BUILDING.md`](dev/BUILDING.md) (tree
layout, how the shell runs) and [`../MAINTAINING.md`](../MAINTAINING.md)
(the maintainers' own live-first workflow, which a stranger can ignore).

Everything below runs as an ordinary user, offline, and never touches the
running desktop: no `sudo`, no `systemctl`, no window opens. Only step 6
(baking the image) needs root.

## 1. What you need

Any current Arch-family system (or an Arch container). Tested on Arch with
Python 3.14, bash 5.3, Node 24, Qt 6.12.

| Needed for | Packages (`pacman -S`) |
|---|---|
| everything | `git` `python` `bash` `coreutils` `findutils` `gawk` |
| the test runner | `nodejs` (JS tests), `openssl` (calendar test certificates), `bubblewrap` (one sandboxed test; skipped if absent) |
| the QML gate | `qt6-declarative` (provides `/usr/lib/qt6/bin/qmllint`; note `/usr/bin/qmllint` is Qt 5 and is refused on purpose) |
| the shell gate | `shellcheck` |
| the Python gate | `python-pyflakes` |
| baking the ISO (step 6) | `archiso`, plus what `iso-builder/packages.x86_64` lists |

The shell and Python gates use **pinned** tool versions (the baselines were
counted with them): `scripts/lint-requirements.txt` (pyflakes 4.1.0,
shellcheck-py 0.11.0.1 = ShellCheck 0.11.0, hash-checked). Make them once per
account, nothing is installed system-wide and no sudo is needed:

```sh
scripts/lint-bootstrap.sh            # venv in ~/.cache/nyxus-lint/<pin hash>/ (or $NYX_LINT_VENV)
scripts/lint-bootstrap.sh --check    # is it there, with exactly the pinned versions?
```

`scripts/lint_gates.py` finds that venv by itself (same path rule), so
`NYX_LINT_STRICT=1 scripts/check-all.sh` needs no extra variables, also on a
`git archive` of the tree. `NYX_LINT_BIN=<dir>` still overrides it, and a
distro `shellcheck` / `python-pyflakes` on PATH is used when no venv exists
(the gate prints the versions it ran).

A missing tool is a loud `SKIP` in the gates, never a silent pass. Set
`NYX_LINT_STRICT=1` (as CI should) and it becomes a `FAIL`.

## 2. Get the source

```sh
git clone <this repository's URL> nyxus-suxyn && cd nyxus-suxyn
```

(No git history? A `git archive` or release tarball of the same tree works
identically; nothing below reads `.git`, except the optional
`NYX_LINT_CHANGED` shortcut.)

## 3. The one command: every gate

```sh
bash scripts/check-all.sh          # one to two minutes
```

It runs, in order, and prints `CHECK-ALL: PASS` (exit 0) or the failures
(exit 1):

1. `python -m py_compile` on every `*.py`
2. `bash -n` on every shell script
3. the repository linters in `scripts/check-*.py` that are green today
   (dependency manifest, GTK CSS, resolver, **the drift gate**, ...)
4. the QML manifest and IPC checks (`scripts/check_qml.py`)
5. the **lint gates** (`scripts/lint_gates.py`): Qt 6 `qmllint`, `shellcheck`
   (warning and up) and `pyflakes`, compared with the baselines in
   `scripts/lint-baseline/`. Only a **new** finding fails; the existing ones
   are recorded, not hidden. Fixed some? Refresh with
   `python3 scripts/lint_gates.py --update-baseline` so they cannot return.
   A `qmllint` *error* (syntax, duplicate id) always fails, baseline or not.

`bash scripts/check-all.sh --tests` also runs the test runner (section 4) as a sixth step.

### The drift gate (why a clean clone can be trusted)

The shell was historically built on a live desktop and copied into the
repository by hand, which lets a repo fall behind what actually runs.
`scripts/check-ship-drift.py` closes that hole: it fails if anything the
shell *names* (a `qmldir` entry, a QML type, a helper script, an image or
shader, a `nyxus-*` command it launches) is not shipped by this tree.
`iso-builder/build-iso.sh` runs it first and refuses to bake on any finding.
By hand: `python3 -I scripts/check-ship-drift.py` (use `--quiet` for CI).

## 4. The test runner

```sh
scripts/run-tests.sh               # all of it, about 3 to 5 minutes with -j 3
scripts/run-tests.sh -j 3 -k calendar     # a subset, three at a time
scripts/run-tests.sh --list        # what it would run
```

It discovers every test in the tree (Python `test_*.py`, JavaScript
`test_*.js` via node, the `scripts/test-*` / `tests/test-*.sh` shell tests,
the shell's own `quickshell/tests/test-*.sh` (given a fresh work dir),
the machine-step tests, the C++ engine tests), runs each in its own scratch
`HOME` with no desktop session, no D-Bus and a tripwire `PATH` (stand-ins for
`sudo`, `pkexec`, `systemctl`, ... that fail the test loudly if anything
reaches them), and prints one `PASS` / `FAIL` / `XFAIL` / `SKIP` line per
test and a summary. Exit 0 means no test failed.

- `XFAIL` = a test that is red today for a written reason, listed in
  `scripts/run-tests.known-failures.txt`. It is reported, not fatal. When it
  starts passing the runner says `XPASS`: delete its line.
- `SKIP` = the test could not run here (engine C++ tests need a compiler and
  Qt headers; `--qml` is the opt-in cold load of the whole shell in a
  headless compositor, see below).
- Where the scratch lives: the runner picks ONE short sandbox root itself,
  `~/.nyx-test/` of the running account (made 0700, emptied and removed at
  the end), and ignores your `TMPDIR`, so a run gives the same result
  wherever your `TMPDIR` / `HOME` point. Each test gets `HOME` =
  `~/.nyx-test/XXXXXX/scratch/hNNNNN`, `TMPDIR` = `~/.nyx-test/XXXXXX/tNNNNN`
  and `XDG_RUNTIME_DIR` = `~/.nyx-test/XXXXXX/xNNNNN`. Override
  with `NYX_TEST_ROOT=/short/dir`; the runner refuses a root longer than 30
  characters (Unix socket paths stop at 108 bytes), one under `/run`, `/var`,
  `/dev`, `/usr`, ... (the Store refuses system folders as stand-ins), or one
  under `~/.cache`, `~/.config`, `~/.local`, `~/.ssh`, `~/.gnupg` or
  `~/.nyxus/agent-state`. `scripts/run-tests.sh --print-root` shows the one
  it would use.
- Tests that build a fake `/home` + `/opt` in a user namespace use
  `tests/lib/fake-root-mounts.sh`, which keeps the test's own temp dir
  reachable even when it lies under `/home`.
- The restic backup test wants 16 GB of free disk. If the sandbox root's
  disk has less, the runner puts that one test's scratch under `~/.cache`
  (override: `NYX_TEST_BIG_BASE=/some/big/dir`).
- A test that exits 77 (the usual "skipped" code) counts as `SKIP`.

`scripts/run-tests.sh --qml` additionally runs `tests/qs-loadtest.sh`, which
loads the whole shell (and every Settings page and app) in a headless
compositor and fails on any QML type or load error. It needs `quickshell`
and `cage` installed and takes several minutes. It is the check that catches
a missing type that a plain lint cannot.

## 5. Dependencies, assets, shaders

```sh
python3 scripts/check-deps.py       # every command the shell spawns is declared in
                                    # iso-builder/required-commands.txt and packaged: "ok"
python3 scripts/check-assets.py     # asset and licence manifest (needs a git clone, not a tarball;
                                    # see docs/ASSET-MANIFEST.md)
PATH=/usr/lib/qt6/bin:$PATH bash scripts/build-shaders.sh --check    # needs qt6-shadertools; writes nothing
```

`build-shaders.sh --check` is **not green on the current ship tree**: it
reports 12 `.qsb` files that no longer match their `.frag` source and 5
compiled swirl `.qsb` files with no source (`swirl_*.open.frag.qsb`). Run it
without `--check` to rebuild the stale ones. It is listed here so a
stranger is not surprised; it is not part of `check-all` until the tree is
made clean.

## 6. Bake the ISO (needs root and about 10 GB of disk)

```sh
sudo pacman -S archiso
sudo iso-builder/build-iso.sh       # runs the drift gate first; output under iso-builder/ (see iso-builder/README.md)
```

The script refuses to bake a tree that fails the drift gate and refuses to
write anything personal (user name, host name, location, network secrets)
into the image; it greps the staged image for them before it finishes.

What a stranger cannot reproduce, on purpose: the signing key and the
package repository of the maintainers (`tools/nyxus-release`, the `[nyxus]`
pacman channel is disabled in the ISO profile), and a prebuilt Hyprland binary
is committed under `opt/hyprland-0.56.2/`; build your own Hyprland if you do
not want to trust it.

## 7. Checking a change of your own

```sh
bash scripts/check-all.sh                          # before you commit
NYX_LINT_CHANGED=origin/main bash scripts/check-all.sh   # lint only what you changed (faster)
scripts/run-tests.sh -k <area>                     # the tests next to your change
```

For a visual change you also need a render in the sealed fence described in
[`dev/BUILDING.md`](dev/BUILDING.md); the gates above cannot see pixels.
