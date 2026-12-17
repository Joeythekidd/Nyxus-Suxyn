#!/usr/bin/env python3
"""Dry-run checks for release checklist Part 6 Store/session/portal work."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
SCRATCH = REPO / "scripts" / ".part6-check"
STORE = REPO / "quickshell" / "store-io.py"
STORE_INSTALL = REPO / "bin" / "nyxus-store-install"
SESSION = REPO / "bin" / "nyxus-session-layout"
PORTAL = REPO / "bin" / "nyxus-share-portal-status"
PKGS = (REPO / "iso-builder" / "packages.x86_64").read_text(encoding="utf-8")
PROFILE_PKGS = (REPO / "iso-builder" / "profile" / "packages.x86_64").read_text(encoding="utf-8")


def run(cmd: list[str], env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    merged = os.environ.copy()
    if env:
        merged.update(env)
    return subprocess.run(cmd, cwd=REPO, env=merged, text=True, capture_output=True, timeout=10)


def expect(name: str, ok: bool, detail: str = "") -> None:
    print(("ok" if ok else "FAIL") + f"  {name}" + (f" — {detail}" if detail else ""))
    if not ok:
        raise SystemExit(1)


def load(cmd: list[str], env: dict[str, str] | None = None) -> dict:
    r = run(cmd, env)
    expect("command exited", r.returncode == 0, " ".join(cmd) + (" :: " + r.stderr.strip() if r.stderr.strip() else ""))
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError as exc:
        raise SystemExit(f"FAIL  JSON parse — {cmd}: {exc}: {r.stdout!r}")


def write(path: Path, data: str, mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(data, encoding="utf-8")
    path.chmod(mode)


def check_store() -> None:
    expect("flatpak packaged", "\nflatpak\n" in f"\n{PKGS}\n" and "\nflatpak\n" in f"\n{PROFILE_PKGS}\n")
    plan = load(["python3", str(STORE), "plan", "install", "flatpak", "org.gimp.GIMP"])
    expect("flatpak install plan", plan.get("command") == ["flatpak", "install", "-y", "--noninteractive", "flathub", "org.gimp.GIMP"], str(plan))
    plan = load(["python3", str(STORE), "plan", "remove", "flatpak", "org.gimp.GIMP"])
    expect("flatpak uninstall plan", plan.get("command") == ["flatpak", "uninstall", "-y", "--noninteractive", "org.gimp.GIMP"], str(plan))
    dry = run([str(STORE_INSTALL), "--dry-run", "remove", "flatpak", "org.gimp.GIMP"])
    expect("store-install flatpak dry-run", dry.returncode == 0 and "flatpak uninstall org.gimp.GIMP" in dry.stdout, dry.stdout + dry.stderr)

    stubbin = SCRATCH / "store-stub"
    stubhome = SCRATCH / "store-home"
    stubhome.mkdir(parents=True, exist_ok=True)
    write(
        stubbin / "flatpak",
        "#!/bin/sh\nif [ \"$1\" = \"info\" ]; then exit 0; fi\necho 'Installing org.test.App'\necho 'Done'\n",
        0o755,
    )
    # store-io.py overrides PATH to ROOT_PATH for unstubbed transactions; use its
    # sealed stub mode so the test flatpak binary runs without weakening PATH.
    env = {
        "HOME": str(stubhome),
        "STORE_MODE": "stub",
        "STORE_STUB_DIR": str(stubbin),
        "PATH": str(stubbin) + os.pathsep + os.environ.get("PATH", ""),
    }
    r = run(["python3", str(STORE), "transaction", "install", "flatpak", "org.test.App"], env)
    expect("flatpak transaction exited", r.returncode == 0, r.stderr.strip())
    events = [json.loads(line) for line in r.stdout.splitlines() if line.strip()]
    expect("transaction streams backend output", any(e.get("event") == "line" and "Installing" in e.get("text", "") for e in events), r.stdout)
    expect("transaction is honest indeterminate", any(e.get("event") == "start" and e.get("indeterminate") for e in events), r.stdout)
    expect("flatpak transaction verified", any(e.get("event") == "done" and e.get("ok") is True and e.get("verified") is True for e in events), r.stdout)


def check_session() -> None:
    layout_dir = SCRATCH / "layouts"
    data_home = SCRATCH / "data"
    write(data_home / "applications" / "kitty.desktop", "[Desktop Entry]\nName=Kitty\nStartupWMClass=kitty\nExec=kitty\n")
    clients = SCRATCH / "clients.json"
    workspaces = SCRATCH / "workspaces.json"
    write(clients, json.dumps([
        {"mapped": True, "class": "kitty", "initialClass": "kitty", "title": "shell", "workspace": {"id": 2, "name": "2"}, "monitor": "eDP-1", "floating": True, "fullscreen": 0, "at": [80, 90], "size": [900, 600]},
        {"mapped": True, "class": "firefox", "initialClass": "firefox", "title": "Docs", "workspace": {"id": 3, "name": "3"}, "monitor": "HDMI-A-1", "floating": False, "fullscreen": 0, "at": [1920, 0], "size": [1200, 900]},
    ]))
    write(workspaces, json.dumps([{"id": 2, "name": "2", "monitor": "eDP-1"}, {"id": 3, "name": "3", "monitor": "HDMI-A-1"}]))
    env = {"NYXUS_SESSION_LAYOUT_DIR": str(layout_dir), "XDG_DATA_HOME": str(data_home)}
    saved = load(["python3", str(SESSION), "save", "work", "--clients", str(clients), "--workspaces", str(workspaces)], env)
    expect("session layout saved", saved.get("ok") and saved.get("windows") == 2, str(saved))
    plan = load(["python3", str(SESSION), "restore", "work", "--dry-run"], env)
    commands = plan.get("commands", [])
    expect("session restore places workspaces on monitors", ["hyprctl", "dispatch", "moveworkspacetomonitor", "2 eDP-1"] in commands, str(commands))
    expect("session restore launches known app with its own geometry", ["hyprctl", "dispatch", "exec", "[workspace 2 silent;float;size 900 600;move 80 90] kitty"] in commands, str(commands))
    # Regression guard: a class selector cannot separate two windows of the same
    # app, so placement for launched windows must ride on per-window exec rules.
    dup_clients = SCRATCH / "clients-dup.json"
    write(dup_clients, json.dumps([
        {"mapped": True, "class": "kitty", "initialClass": "kitty", "title": "one", "workspace": {"id": 2, "name": "2"}, "monitor": "eDP-1", "floating": True, "fullscreen": 0, "at": [10, 10], "size": [800, 600]},
        {"mapped": True, "class": "kitty", "initialClass": "kitty", "title": "two", "workspace": {"id": 3, "name": "3"}, "monitor": "HDMI-A-1", "floating": True, "fullscreen": 0, "at": [50, 60], "size": [400, 300]},
    ]))
    load(["python3", str(SESSION), "save", "dup", "--clients", str(dup_clients), "--workspaces", str(workspaces)], env)
    dup_plan = load(["python3", str(SESSION), "restore", "dup", "--dry-run"], env)
    dup_cmds = dup_plan.get("commands", [])
    expect("duplicate windows each get their own placement",
           ["hyprctl", "dispatch", "exec", "[workspace 2 silent;float;size 800 600;move 10 10] kitty"] in dup_cmds
           and ["hyprctl", "dispatch", "exec", "[workspace 3 silent;float;size 400 300;move 50 60] kitty"] in dup_cmds,
           str(dup_cmds))
    expect("duplicate windows are not placed by an ambiguous class selector",
           not any("class:^(kitty)$" in str(c) for c in dup_cmds), str(dup_cmds))
    expect("session restore places floating geometry", any(c[:3] == ["hyprctl", "dispatch", "exec"] and "float" in c[3] and "move 80 90" in c[3] and "size 900 600" in c[3] for c in commands), str(commands))
    expect("session restore still places geometry for windows it cannot launch", any(c[:3] == ["hyprctl", "dispatch", "movetoworkspacesilent"] and "class:^(firefox)$" in c[3] for c in commands), str(commands))
    expect("session restore states app-content limit", "App" in plan.get("limit", "") or "app" in plan.get("limit", ""), plan.get("limit", ""))


def check_portal() -> None:
    expect("xdg-desktop-portal-hyprland packaged",
           "\nxdg-desktop-portal-hyprland\n" in f"\n{PKGS}\n"
           and "\nxdg-desktop-portal-hyprland\n" in f"\n{PROFILE_PKGS}\n")
    portal_file = SCRATCH / "hyprland.portal"
    write(portal_file, "[portal]\nInterfaces=org.freedesktop.impl.portal.ScreenCast;org.freedesktop.impl.portal.Screenshot;\n")
    picker = SCRATCH / "bin" / "hyprland-share-picker"
    write(picker, "#!/bin/sh\nexit 0\n", 0o755)
    j = load(["python3", str(PORTAL)], {"NYXUS_PORTAL_FILE": str(portal_file), "NYXUS_SHARE_PICKER": str(picker)})
    expect("portal chooser detected", j.get("ok") and j.get("screencast") and j.get("picker") == str(picker), str(j))


def main() -> int:
    if SCRATCH.exists():
        shutil.rmtree(SCRATCH)
    try:
        SCRATCH.mkdir(parents=True)
        check_store()
        check_session()
        check_portal()
    finally:
        if SCRATCH.exists():
            shutil.rmtree(SCRATCH)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
