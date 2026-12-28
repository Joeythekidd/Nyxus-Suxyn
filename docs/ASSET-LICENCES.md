# Asset licence audit (read-only), 2026-12-05

> Updated 2026-12-20 (T-0060). `LICENSE` changed from MIT to `GPL-3.0-or-later` in T-0059, so every row that said
> "MIT (own)" for this project's own work now says `GPL-3.0-or-later (own)`. Rows about other people's work keep the
> licence those people chose.
>
> Updated 2026-12-21 (T-0084). Every row was checked against the tree again: rows about folders that have left it say so,
> the cava shaders (section G) and the pinned Hyprland libraries (section J) are now proven instead of assumed, and the
> licence tag of every package file is listed. What changed on each date is at the end of section I.
>
> Updated 2026-12-22 (T-0084). Rows for what landed since: the Nyxus 4K icon theme (section C), twelve 4K wallpapers
> (section E), the pictures of the craft pages (section F) and three screensaver shaders (section G).
>
> Updated 2026-12-28 (T-0325). This project's own code, and its artwork released with version 2.0.0, are `GPL-3.0-or-later`.
> First-party artwork new since 2.0.0 is all rights reserved (`LicenseRef-Nyxus-Artwork`): `LICENSE` names the files, and their rows here
> say so. The names and logos are not licensed. Rows about other people's work are as they were.

Scope: fonts, icons, sounds, wallpapers, textures, images, shaders and bundled
binaries in the build source (`nyxus/main-1204`, da732c3). Nothing was changed,
moved or removed; this file is the only addition. Method: file headers, font
`name` tables, generator scripts in the tree, `git log`, and the earlier
`docs/ASSET-MANIFEST.md` (2026-12-02), which this re-checks against the current tree. Where provenance cannot be proven from the
tree the row says **unknown**; nothing is guessed. This is an engineering
inventory, not legal advice.

Verdicts: **OK** ship as is. **OK+** ship, but a condition (notice, text) is not yet met.
**HOLD** do not ship until the owner decides. **UNKNOWN** provenance not provable.

## A. Must not ship as-is (flagged)

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `archive/hold-licences/cava-shaders/eye_of_phi.frag` (was `cava/shaders/eye_of_phi.frag` until 2026-12-20) | Header line 3: "stolen from shadertoy user ChunderFPV". That line is upstream's: the file is byte-identical to the one in cava's own 1.0.0 release (sha256 `6c8cdc5f…a50ab`) | cava is MIT, but cava's author can't license someone else's shader. Shadertoy's default is CC BY-NC-SA 3.0 (non-commercial, share-alike) and the file holds no other grant | **HOLD, and no longer shipped** (T-0060): archived out of `cava/shaders/`, so the image and the packages do not carry it. It comes back only with the author's written terms. |
| `opt/hyprland-0.56.2/` (3 executables, 9 shared libs, README, SHA256SUMS; no licence files in the dir) | Pinned upstream Hyprland 0.56.2 stack, as Arch Linux built it: Hyprland, aquamarine, hyprutils, hyprcursor, hyprgraphics, hyprlang, libjxl, libdisplay-info | BSD-3-Clause, except hyprlang (**LGPL-3.0-only**) and libdisplay-info (MIT, notice in `LICENSE`). File by file in section J | **OK+**. The notices and the way to hyprlang's source are in section J since 2026-12-21. Still open: the package names one licence of the four and installs no text (section J). |
| `archive/alien-1224/companion-{front,back,side,threequarter}.png` (was `quickshell/` until 2026-12-24; not shipped) | `Companion.qml` says a 2D turnaround plus a Meshy (AI service) 3D model; the tool/account that made the original is not recorded | **unknown** (if AI-generated: not copyrightable, plus the service's terms) | **UNKNOWN**. Owner to confirm origin. |
| `quickshell/greeter/sigil-mark-alien.png`, `quickshell/sigil-mark.png`, `quickshell/sigil-moon.png` | Own drawing of an alien head | Own work (GPL-3.0-or-later), but it resembles a hardware maker's trademark | **HOLD** for public/commercial release until the owner decides. |
| `.preview-home/` (2,297 files) | Test-harness homes: screenshots, logs, mesa shader caches, shell copies, before/after icon sheets that inherit Papirus/Adwaita | Mixed; includes GL driver cache blobs and logs; unknown per file | **Gone from the tree** since 2026-12-11 (`101dab94`), and `.gitignore` keeps it out. Still in git history. Must not come back (harness data, not product). |
| `REDESIGN/` images (about 510 files: wireframes, acceptance parts) | Screenshots/mock-ups of this shell | First-party captures, but they may show third-party content (wallpapers, apps) | **Gone from the tree** since 2026-12-11 (`101dab94`), and `.gitignore` keeps it out. Still in git history. |
| `quickshell/shaders/.qsb-backup-20261106-102506/` (33 compiled `.qsb`) | Compiled copies of the shell's own shaders (backup) | First-party build output | **Gone from the tree** since 2026-12-11 (`7545b550`). |

## B. Fonts

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `fonts/nyxus/Orbitron.ttf` | The League of Moveable Type, theleagueof/orbitron, (c) 2018 Orbitron Project Authors (name table) | SIL OFL 1.1, Reserved Font Name | OK unmodified under that name. Do not subset/restyle without renaming. The `nyxus-look` package ships the OFL text and the notice (`OFL-1.1-fonts.txt`); the image, which stages the font without the package, does not yet (OK+). |
| `fonts/nyxus/Caveat.ttf` | googlefonts/caveat, (c) 2014 Caveat Project Authors | SIL OFL 1.1 | OK, with the text in the `nyxus-look` package; the image: as Orbitron (OK+). |
| `fonts/nyxus/PermanentMarker-Regular.ttf` | Font Diner, Inc., (c) 2010 | Apache-2.0 | OK in the `nyxus-look` package since 2026-12-23 (T-0138): it ships the licence text, `packaging/nyxus-look/Apache-2.0.txt`, with the notice as `Apache-2.0-fonts.txt`. The image: OK+, it stages the font without the text. |
| `quickshell/fonts/Michroma-Regular.ttf` + `OFL.txt` | googlefonts/Michroma-font, (c) 2011 Michroma Project Authors | SIL OFL 1.1, text shipped | OK. In the manifest and the check since 2026-12-19 (T-0050). |
| `boot/fonts/Michroma-Regular.ttf` + `OFL.txt` | Byte-identical copy of the above (same sha1) | SIL OFL 1.1, text shipped | OK. In the manifest and the check since 2026-12-19 (T-0050). |
| Inter, Inter Display, JetBrainsMono Nerd Font, Adwaita Sans/Mono | Referenced by name by the desktop, not bundled with it; pulled in as packages | Package licences (OFL / similar) | OK (the web page brings its own cut-down Inter: next row). |
| `docs/fonts/inter-latin.woff2`, `inter-digits.woff2` + `Inter-LICENSE.txt` (new on 2026-12-26, T-0271) | rsms/inter, (c) 2016 The Inter Project Authors; cut down for the web page | SIL OFL 1.1, text shipped; no Reserved Font Name | OK |
| `docs/fonts/orbitron-clock.woff2` + `Orbitron-LICENSE.txt` (new on 2026-12-26, T-0271) | theleagueof/orbitron, (c) 2018 The Orbitron Project Authors; the characters of a clock, for the web page | SIL OFL 1.1, text shipped; "Orbitron" is a Reserved Font Name, so the cut-down font is named "Page Clock" | OK |
| `docs/live/earth-day.webp`, `earth-night.webp`, `earth-cloud.webp`, `earth.webp` (new on 2026-12-26, T-0271) | The web page's turning Earth: ground and city lights NASA Blue Marble / Black Marble, clouds a composite from NASA's Global Imagery Browse Services (GIBS: Himawari, GOES-West, GOES-East), made small for the web; `earth.webp` is a still drawn from them | Ground and lights: NASA, public domain. Clouds: GOES (NOAA/NASA) public domain, Himawari (Japan Meteorological Agency) free to use with the source named; the page names GIBS and the satellites | OK |
| `docs/live/` everything else: `horizon.*`, `bar-*`, `clock-*`, `photos-*`, `sticky-*` (new on 2026-12-26, T-0271) | Own pictures of the running system: the start-up planet, the bar and the widgets, with made-up content | GPL-3.0-or-later (own); the planet embeds NASA Earth | OK |

## C. Icons and cursors

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `icons/NYXUS-Dark/` (198 SVG) | Hand-written SVG, no editor metadata (manifest) | GPL-3.0-or-later (own) | OK |
| `icons/NYXUS-Magma/` (96 SVG) | Recoloured overlay of NYXUS-Dark using Theme tokens | GPL-3.0-or-later (own) | OK |
| `icons/nyxus-4k/` (223 SVG and 161 alias links; new on 2026-12-22, T-0094) | Hand-written SVG drawn for this theme, no editor metadata ([`ICONS-4K.md`](ICONS-4K.md)) | GPL-3.0-or-later (own). The Bluetooth rune in four of the files (`bluetooth-active`, `bluetooth-disabled` and their symbolic twins) is a trademark of Bluetooth SIG, Inc., and stands there only as the usual sign for Bluetooth | OK |
| `icons/NYXUS-Aurora/` (29 SVG + descriptors, and since 2026-12-02 the same cursors in XCursor format: 13 files and 59 links in `cursors/`) | hyprcursor shape sources recovered from this machine's tree in the 2026-09 audit; original tool not recorded, nor the one that wrote `cursors/` | GPL-3.0-or-later claimed; origin of the original shapes **unknown** beyond the manifest | OK+ (owner to confirm authorship). |
| `archive/icons-unused-1219/st-icons/` (96 SVG; was `quickshell/st-icons/`) | Machine-written SVG used as source for the house icon set; no generator in the tree | **unknown** (looks first-party) | Still unknown after the 2026-12-19 trace. Used by nothing, so archived to `archive/icons-unused-1219/st-icons/` (T-0050) and listed UNRESOLVED in `check-assets.py`. |
| Papirus-Dark, Adwaita, hicolor | Inherited at runtime through `index.theme` `Inherits=`; no files copied | GPL-3.0 (Papirus), LGPL/CC (Adwaita) | OK (not redistributed). |
| `.preview-home/icons/*-before/after.png` (75) | Harness screenshots that render Papirus/Adwaita glyphs | GPL-3.0 content visible | Gone from the tree since 2026-12-11 (see A). |

## D. Sounds

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `sounds/nyxus/stereo/` (106 wav/oga) + `index.theme` | Synthesised by `sounds/nyxus/compose_nyxus.py` (numpy; ffmpeg for .oga) | GPL-3.0-or-later (own, generated) | OK |
| `quickshell/audio/` (15 wav) | Synthesised by `tools/gen-system-stingers.py`, which is still here | GPL-3.0-or-later (own, generated) | Gone from the tree since 2026-12-18 (T-0017) |

No sampled or third-party audio found in the tracked tree (searched wav/oga/ogg/mp3/flac).

## E. Wallpapers, boot and login art

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `hypr/walls/` (21 of its 42 png) | Rendered by `tools/wallgen/` from the build's own shaders | GPL-3.0-or-later (own, generated) | OK |
| `archive/wallpapers-1219/` (44 png, moved there from `hypr/walls/` on 2026-12-19) | The same | LicenseRef-Nyxus-Artwork (own, generated): not in version 2.0.0, all rights reserved | OK, in no package |
| `hypr/walls/nyxus-ascii-*-4k-16x9.png` (6; new on 2026-12-28, T-0324) | Rendered for this build: pictures of the night sky in characters (manifest, *The 4K wallpapers*) | LicenseRef-Nyxus-Artwork (own, generated): new since version 2.0.0, all rights reserved | OK |
| `hypr/walls/nyxus-*-4k.png` (12) and `hypr/walls/nyxus-{signature,pillars,cosmos-v2}-1920x1200.png` (3), new on 2026-12-21 and 2026-12-22 | Rendered for this build by its own programs, which are not in this repository; nothing downloaded, no photograph (manifest, *The 4K wallpapers*) | GPL-3.0-or-later (own, generated) | OK |
| `ghostty/nyxus-material-black.png`, and the older `archive/terminal-1224/nyxus-material.png` | Baked from the build's own material layers | GPL-3.0-or-later (own) | OK |
| `boot/plymouth/nyxus-earth/` (100 files: strips, bg, dot, meteor, grub-splash) | Rendered by `boot/render-earth-v6.py` / `render-earth-frames.py` from `quickshell/greeter/login-still.png` (NASA Earth texture + Nyxus wordmark in Michroma) | Own render of public-domain NASA imagery and an OFL font | OK. In the manifest since 2026-12-19 (T-0050): the renderer was run again and gave byte-identical files. Renderer default paths should not carry a personal home (see q-paths). |
| `quickshell/greeter/` (login-still, earth.webp, stars-earth-still, marks, shader) | Own captures/renders (marks: own drawing) | GPL-3.0-or-later (own); embeds NASA Earth | OK (sigil-mark-alien: see A). |
| `quickshell/lock-still.png`, `quickshell/star-glow.png` | Own renders (no generator in the tree) | GPL-3.0-or-later claimed; generator **unknown** | OK+ |

## F. Textures and imagery

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/textures/earth-day.jpg`, `earth-night.jpg`, `moon-color.jpg`, `moon-height.jpg` | Owner 2026-09-16: NASA public domain (Visible Earth / Blue Marble); not provable from the files (no metadata). `NOTICE-earth.txt` beside them names the source. The two moon files are the previous textures, kept but no longer loaded | NASA imagery, public domain per owner | OK (the owner's statement is the only evidence). |
| `quickshell/textures/moon-color-4k.jpg`, `moon-normal-4k.jpg` | NASA SVS "CGI Moon Kit" (svs.gsfc.nasa.gov/4720); `NOTICE-moon.txt` records source and credit. The colour file still carries NASA's own metadata, with the kit's file name in it (`lroc_color_16bit_srgb_8k`) | NASA, public domain, credit requested (given) | OK |
| `quickshell/textures/ocular-tile-*.png`, `crystal-well.png`, `archive/alien-1224/ocular-*.png` | Made for this build (the `-sdf` files generated) | GPL-3.0-or-later (own) | OK |
| `quickshell/textures/cloud-puff.png` | `swirl_view.frag` says `tools/mk-puff.py` made it; that script is **not in the tree** | **unknown** (probably generated) | Still unknown after the 2026-12-19 trace; in use; listed UNRESOLVED in `check-assets.py` (T-0050). |
| `quickshell/textures/matte-grain.png`, `mbwear-noise.png` and its copy in `quickshell/greeter/greetbleed/textures/` | Look like computed noise; no generator in any commit | **unknown** (probably generated) | Same as `cloud-puff.png`: in use, listed UNRESOLVED. |
| `docs/assets/clip-real-idle.mp4` and its still `clip-real-idle.jpg` (new on 2026-12-27, T-0298) | A recording of this build on a real laptop | LicenseRef-Nyxus-Artwork (own): new since version 2.0.0, all rights reserved | OK |
| `docs/assets/` (the rest: 67 pictures, 18 clips, the three films with their stills), `docs/from-msi/` (3) | Screen captures of this build; 12 of the pictures are small copies of the 4K wallpapers | GPL-3.0-or-later (own) | OK |
| `archive/alien-1224/companion-*.png` | see A | unknown | UNKNOWN |
| `installer/calamares/branding/nyxus/*.png` (2) | Project artwork | GPL-3.0-or-later (own) | OK |
| `tools/house/` (1 svg) | Hand-written SVG, machine-local | GPL-3.0-or-later (own) | OK |

## G. Shaders

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/shaders/` (57 `.frag` sources), `quickshell/greeter/shaders/` (1) and `engine/standalone/qml/Nyxus/UI/shaders/` (1) | First-party GLSL. The 12-05 search (shadertoy, inigo, CC BY, (c)) found no foreign headers; T-0059 (2026-12-19) compared the code itself and found two sources: the ten swirl solver files are a port of Pavel Dobryakov's WebGL-Fluid-Simulation, and some small hash functions are David Hoskins' "Hash without Sine" (both MIT). Those files now name them in their headers and `LICENSE` carries both notices. Three more, `saver_meteors`, `saver_aurora` and `saver_eclipse` (T-0095), use neither; they are in `archive/screensavers-1224/` since 2026-12-24 (T-0199) | GPL-3.0-or-later (own); the files that name Dobryakov or Hoskins are `GPL-3.0-or-later AND MIT` | OK |
| `quickshell/shaders/weather_atmos.frag` (new on 2026-12-21, T-0072) | First-party GLSL, but its `hash11`, `hash21` and `hash22` are Hoskins' "Hash without Sine" functions; the header names him since 2026-12-26 | GPL-3.0-or-later AND MIT, like the other files that use them; `LICENSE` carries his notice | OK |
| `cava/shaders/orion_{circle,circle_rotate,saturn_core,saturn_subring}.frag` | SPDX header: MIT, author rezky_nightky | MIT; author's contact in header must stay. `nyxus-desktop-defaults` carries the text (`packaging/nyxus-desktop-defaults/MIT-cava-shaders.txt`) | OK |
| `cava/shaders/{bar_spectrum,northern_lights,spectrogram,winamp_line_style_spectrum}.frag`, `pass_through.vert` | Filenames are karlstav/cava upstream; no headers | MIT (cava) by upstream, not stated in the files | OK: the text and cava's notice are in `packaging/nyxus-desktop-defaults/MIT-cava-shaders.txt`, shipped with `nyxus-desktop-defaults`. |
| `archive/hold-licences/cava-shaders/eye_of_phi.frag` | see A | CC BY-NC-SA 3.0 unless its author says otherwise | HOLD; archived 2026-12-20, not shipped |

## H. Other

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `LICENSE` | GPL-3.0-or-later, (C) 2026 Joseph Anthony, with a scope note, the list of the reserved artwork (`LicenseRef-Nyxus-Artwork`), a trademark notice and the MIT notices of the code it builds on (T-0059, T-0060, T-0325) | n/a | OK |
| Headers "All Rights Reserved" in `iso-builder/packages.x86_64`, `opt/nyxus/nyxus_doctor_drift.py`, `opt/nyxus/nyxus_doctor_settings.py` | Contradicted `LICENSE` | Resolved 2026-12-20 (T-0060): the three headers now say `SPDX-License-Identifier: GPL-3.0-or-later` | OK |
| Git history | Earlier commits contain 55 removed floor reference photos (see manifest) | Photos of unknown ownership | Not in the tip; still in history. Owner decision. |

## I. What changed since the 12-02 audit

- Resolved: moon textures now have a source note (`NOTICE-moon.txt`).
- Still open from 12-02: eye_of_phi, Hyprland licence texts, companion art, alien-mark, cloud-puff, st-icons, All-Rights-Reserved headers, `.preview-home` and `REDESIGN` tracked.
- New since 12-02, not in `ASSET-MANIFEST.md` or `scripts/check-assets.py`: both Michroma copies, `moon-*-4k.jpg`, `boot/plymouth/nyxus-earth`, `quickshell/st-icons`. `check-assets.py` currently reports 944 uncovered files (nearly all `.preview-home` and `REDESIGN`). Teaching the check about the new groups is a follow-up for the head.
- 2026-12-19 (T-0050): `scripts/check-assets.py` is green and `scripts/check-all.sh` runs it. Michroma, `boot/plymouth/nyxus-earth` and `earth.webp` have rules with their proof in `ASSET-MANIFEST.md` ("Traced on 2026-12-19"). 103 files have no shown origin and are listed there under "Unresolved": 5 in use (`cloud-puff`, `matte-grain`, `mbwear-noise` and its login-screen copy, an icon of the owner's overlay) and 98 used by nothing (the 96 `st-icons` and `nyxus-mail.svg`, archived; its recolour). Companion art, alien-mark, eye_of_phi and the All-Rights-Reserved headers are as they were.
- 2026-12-20 (T-0060): closed from the list above: eye_of_phi (archived to `archive/hold-licences/cava-shaders/`, out of the image and the packages) and the All-Rights-Reserved headers (now `GPL-3.0-or-later`). The project's own work is labelled `GPL-3.0-or-later` throughout, after `LICENSE`; `CONTRIBUTING.md` and the six `packaging/nyxus-*/PKGBUILD` files say the same. Images released before the change (2026.12.19 and earlier) were released under MIT and stay usable under MIT.
- 2026-12-21 (T-0084): checked every row against the tree. Closed: `.preview-home`, `REDESIGN` and the shader backup (out of the tree since 2026-12-11), the missing attribution for the cava shaders (all nine are the files of cava 1.0.0), and the missing notices for the Hyprland pin in this repository (section J). New: hyprlang is LGPL-3.0-only, not BSD; `weather_atmos.frag` does not credit its hash functions yet; the licence tag of `nyxus-hyprland056` is incomplete. Still open from 12-02: companion art, the alien mark, cloud-puff, the archived st-icons, and the licence texts of the three character fonts (section B).
- 2026-12-22 (T-0084): added what landed since: `icons/nyxus-4k/` (with the Bluetooth trademark), the fifteen files of the twelve 4K wallpapers, the seventeen pictures of the craft pages, and the three screensaver shaders. Nothing else in the tables changed; `weather_atmos.frag` still does not credit its hash functions.
- 2026-12-24 (T-0199): the three screensaver shaders and their three craft-page pictures moved to `archive/screensavers-1224/`; same origin, same licence.
- 2026-12-24 (T-0207): the alien came out of what ships: the four `companion-*` pictures, the two `ocular-*` fields of the old mark and the code that drew them moved to `archive/alien-1224/`; same origin, same open question. `quickshell/greeter/sigil-mark-alien.png` is still in the tree, drawn by nothing.
- 2026-12-24 (T-0210): the terminal's picture is `ghostty/nyxus-material-black.png`; the older one moved to `archive/terminal-1224/`; same origin, same licence.
- 2026-12-26 (T-0262): `weather_atmos.frag` credits its hash functions. The September show page is out of the tree.
- 2026-12-28 (T-0325): the project's own code, and its artwork released with version 2.0.0, are `GPL-3.0-or-later` in `LICENSE`, `CONTRIBUTING.md` and the nine `packaging/nyxus-*/PKGBUILD` files of this project. A private licence stood in the tree for a few hours that day (T-0320); no release was made under it. First-party artwork new since 2.0.0 is `LicenseRef-Nyxus-Artwork`, all rights reserved, found by comparing this tree with the tag `v2.0.0`. No licence of anybody else changed.
- 2026-12-28 (T-0325): `nyxus-media` is linked with mpv's library, which Arch builds as `GPL-2.0-or-later AND LGPL-2.1-or-later`. The player is `GPL-3.0-or-later`, which goes together with it, so the question T-0320 left open is closed.

## J. Packages and the pinned Hyprland folder (checked 2026-12-21)

### What each package file says

| Package file | Its licence tag | Right? |
|---|---|---|
| `packaging/nyxus-apps`, `nyxus-keyring`, `nyxus-media`, `nyxus-settings-defaults`, `nyxus-shell`, `nyxus-tools` | `GPL-3.0-or-later` | Yes. The same as `LICENSE`, and each package installs that file. Three newer ones do too: `nyxus-wallpapers` (also `LicenseRef-Nyxus-Artwork`, for the six `nyxus-ascii-*` pictures), `nyxus-look` (also `OFL-1.1` and `Apache-2.0`, for its fonts) and `nyxus-desktop-defaults` (also `MIT`, for cava's shaders); they install those texts as well. |
| `packaging/quickshell` | `LGPL-3.0-only` | Yes. Quickshell is someone else's program; this is its own licence, and the package installs its text. |
| `packaging/nyxus-hyprland056` | `BSD-3-Clause` | **Incomplete.** True for most of what is inside, but the package also carries an LGPL library, an MIT library and this project's own start scripts, and it installs no licence text. It should name `BSD-3-Clause`, `LGPL-3.0-only`, `MIT` and `GPL-3.0-or-later` and install the texts. Not changed yet: package files are changed only with the owner's OK. |

No package file says MIT for this project's own work.

The cava shaders are those of cava's release 1.0.0 (`output/shaders/`), byte for byte (checked 2026-12-21): MIT, (c) 2015 Karl
Stavestrand, from the licence file of that release. The notice is in `LICENSE`.

### What is in `opt/hyprland-0.56.2/`

Every file matches `SHA256SUMS`. They are Arch Linux's builds, unmodified. The licences below were read from each
project's own repository at the tag of the version that is here, not from package metadata.

| File | From | Licence | Copyright |
|---|---|---|---|
| `bin/Hyprland`, `bin/hyprctl`, `bin/start-hyprland` | [hyprwm/Hyprland](https://github.com/hyprwm/Hyprland) 0.56.2 | BSD-3-Clause | 2022-2026, vaxerski |
| `lib/libaquamarine.so.14` | [hyprwm/aquamarine](https://github.com/hyprwm/aquamarine) 0.15.1 | BSD-3-Clause | 2024, Hypr Development |
| `lib/libhyprgraphics.so.4` | [hyprwm/hyprgraphics](https://github.com/hyprwm/hyprgraphics) 0.5.1 | BSD-3-Clause | 2024, Hypr Development |
| `lib/libhyprutils.so.13` | [hyprwm/hyprutils](https://github.com/hyprwm/hyprutils) 0.14.3 | BSD-3-Clause | 2024, Hypr Development |
| `lib/libhyprcursor.so.0` | [hyprwm/hyprcursor](https://github.com/hyprwm/hyprcursor), 0.1.13 or 0.1.14 (the file does not say; both have the same licence) | BSD-3-Clause | 2024, Hypr Development |
| `lib/libhyprlang.so.2` | [hyprwm/hyprlang](https://github.com/hyprwm/hyprlang) 0.6.8 | **LGPL-3.0-only** | 2023-2024, Hypr Development |
| `lib/libjxl.so.0.12.0`, `libjxl_threads.so.0.12.0`, `libjxl_cms.so.0.12.0` | [libjxl/libjxl](https://github.com/libjxl/libjxl) 0.12.0 | BSD-3-Clause | the JPEG XL Project Authors |
| `lib/libdisplay-info.so.0.3.0` | [emersion/libdisplay-info](https://gitlab.freedesktop.org/emersion/libdisplay-info) 0.3.0 | MIT | 2022, the libdisplay-info Contributors; the notice is in `LICENSE` |
| `wrappers/` | this project | GPL-3.0-or-later | 2026, Joseph Anthony |

**hyprlang is not BSD.** Arch's package metadata and the README in that folder both say BSD-3-Clause for it. Upstream's
`LICENSE` is the text of the GNU Lesser General Public License, version 3, and its `COPYRIGHT` file says
"LGPL-3.0-Only", so that is what counts here. The library is unmodified and loaded as a separate file, so you may replace
it with your own build. Its source is <https://github.com/hyprwm/hyprlang>, tag `v0.6.8`. The LGPL adds to the GNU GPL,
version 3, whose text is in this repository's `LICENSE` and in `docs/licences/GPL-3.0.txt`; the LGPL text itself is upstream's `LICENSE` at that tag.

On an installed system the texts are there as well: the package needs Arch's `hyprland`, and Arch's packages for these
projects each put their licence in `/usr/share/licenses/`.

### The BSD-3-Clause notice

For Hyprland:

    Copyright (c) 2022-2026, vaxerski
    All rights reserved.

For aquamarine, hyprgraphics, hyprutils and hyprcursor:

    Copyright (c) 2024, Hypr Development

For libjxl:

    Copyright (c) the JPEG XL Project Authors.
    All rights reserved.

The same terms apply to each of them:

    Redistribution and use in source and binary forms, with or without
    modification, are permitted provided that the following conditions are met:

    1. Redistributions of source code must retain the above copyright notice, this
       list of conditions and the following disclaimer.

    2. Redistributions in binary form must reproduce the above copyright notice,
       this list of conditions and the following disclaimer in the documentation
       and/or other materials provided with the distribution.

    3. Neither the name of the copyright holder nor the names of its
       contributors may be used to endorse or promote products derived from
       this software without specific prior written permission.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
    AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
    IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
    DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
    FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
    DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
    SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
    CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
    OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
    OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
