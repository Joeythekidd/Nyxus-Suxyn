# portals/

xdg-desktop-portal wiring that `iso-builder/build-iso.sh` ships on the image (T-0034 / PRP-0032):

| file | installed to | what |
|---|---|---|
| `nyxus.portal` | `/usr/share/xdg-desktop-portal/portals/` | declares the Nyxus FileChooser backend (`org.freedesktop.impl.portal.desktop.nyxus`, served by `bin/nyxus-portal-filechooser` through `systemd/user/nyxus-portal-filechooser.service`) |
| `portals.conf`, `hyprland-portals.conf` | `/etc/xdg-desktop-portal/` | prefer that backend for Open/Save (`nyxus;gtk`), everything else `hyprland;gtk` |

The build refuses to stage them unless the backend's tool is staged and its unit is enabled in
`systemd/user-preset/80-nyxus.preset`. A user's `~/.config/xdg-desktop-portal/` still overrides them.
