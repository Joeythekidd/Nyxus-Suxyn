# Contributing

Thank you for the interest. Before opening an issue or a pull request,
please read the scope below — it decides what can be accepted.

## Scope

**Nyxus Suxyn is a complete desktop distribution** — a Hyprland compositor,
a Quickshell user interface, its supporting programs, a Calamares installer
and an ISO builder. It is built to be installed by people other than its
author.

It is developed on one laptop (its panel is `eDP-1`, 1920×1200 @ 165 Hz),
and that shows up as bugs: a hardcoded monitor name, a username baked into
the greeter, theming that only ever existed on the author's disk. Those are
**defects to fix**, not the intended design. Anything that makes the build
work correctly on hardware it has not met is welcome.

What is *not* open is the design. This is an opinionated desktop with one
look, called **Black from the glass** in Settings, and a deliberate visual
language ([`docs/DESIGN-GUIDE.md`](docs/DESIGN-GUIDE.md) is the short guide).
That part is the work, not an accident of configuration.

> This section used to say the opposite — "a single-machine personal shell…
> not a distribution", with "turning the repository into a full distribution
> or ISO builder" listed as out of scope. The repository has shipped both for
> some time. Two documents describing the same project in incompatible terms
> is worse than either one being wrong, because a contributor cannot tell
> which is current.

### In scope

- Bug reports with logs, reproduction steps, and what you expected instead.
- QML/shell correctness fixes.
- Shader correctness fixes.
- **Portability fixes** — other GPUs, other monitor layouts, other hardware.
  A thing that only works on the author's machine is a bug.
- Installer and ISO-builder correctness.
- Accessibility and legibility fixes.
- Documentation corrections.

### Out of scope

- Changes to the visual identity: new themes, a way to switch the look,
  restyling the bar, replacing the icon set.
- Swapping out core components — a different compositor, bar or shell
  toolkit. Those are forks, and forks are a perfectly good answer.
- Feature requests for applications unrelated to this desktop.

If you want something outside that, **fork it**.
[`DEPENDENCIES.md`](DEPENDENCIES.md) lists the stack it expects, and
`tools/apply-shell.sh --preflight-only` checks a machine against those
expectations before anything is deployed.

## Conventions

These are enforced by the shape of the tree; matching them keeps a change
reviewable:

- **QML** — `pragma ComponentBehavior: Bound`, reactive bindings, singletons
  for shared state (`Theme`, `Prefs`, `Sys`, …). New `.qml` files must be
  declared in `quickshell/qmldir` or they do not exist as types at runtime.
- **Shell scripts** — `#!/usr/bin/env bash`, `set -uo pipefail`, quoted
  expansions.
- **Paths** — no hardcoded user/home paths or real coordinates. Config goes
  to `~/.config`, state to `~/.local/share/nyxus`, caches to
  `~/.cache/nyxus`.
- **Comments** — explain *why*, not what. This repository reads its git
  history and comments as a decision log; open threads carry the existing
  `WIP-`/`TRK-` markers.
- **Shaders** — after editing a `.frag`, rebuild the `.qsb` beside it with
  `quickshell/shaders/build.sh` (requires `qt6-shadertools`).

## Secret scanning

The repository ships a gitleaks config (`.gitleaks.toml`) and an optional
pre-push hook that scans the commits you are about to push. Nothing installs
it for you. To opt in, once per clone:

    sudo pacman -S gitleaks
    ln -s ../../scripts/hooks/pre-push .git/hooks/pre-push

A blocked push means gitleaks found something that looks like a key or token.
Take it out of the commit, and if it was real, rotate it. `git push --no-verify`
skips the hook once. Please do not widen the allowlist in `.gitleaks.toml`
to get a push through; add a narrow entry with a reason instead.

## Reporting bugs

Include: the component (bar / lock / Settings page / shader / script), what
you did, what happened, and the relevant log lines.

The shell log is at `~/.cache/nyxus/shell.log` — written by
`nyxus-shell-supervisor`. Hyprland's log is under `$XDG_RUNTIME_DIR/hypr/`.

When reading the shell log, start from the **last** `Configuration Loaded`
line. Everything above it belongs to a previous run of the shell, and errors
from an earlier session look exactly like current ones.

## Security issues

Do not open a public issue with exploit details. See
[`SECURITY.md`](SECURITY.md).

## License

By contributing you agree that your contributions are licensed under the
repository's license, the [GNU General Public License, version 3 or (at your option) any later version](LICENSE)
(`GPL-3.0-or-later`).

Two things are not under it, and [`LICENSE`](LICENSE) has the details:

- **Artwork new since version 2.0.0** is all rights reserved (`LicenseRef-Nyxus-Artwork`).
  `LICENSE` names the files. A fork leaves them out.
- **The names "Nyxus" and "Nyxus Suxyn" and their logos** are not licensed. A fork
  needs a name and a logo of its own.
