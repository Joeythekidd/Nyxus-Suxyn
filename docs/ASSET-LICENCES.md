# Asset licence audit (read-only), 2026-12-05

> Updated 2026-12-20 (T-0060). `LICENSE` changed from MIT to `GPL-3.0-or-later` in T-0059, so every row that said
> "GPL-3.0-or-later (own)" for this project's own work now says `GPL-3.0-or-later`. Rows about other people's work keep the
> licence those people chose. What else changed that day is listed at the end of section I.

Scope: fonts, icons, sounds, wallpapers, textures, images, shaders and bundled
binaries in the build source (`nyxus/main-1204`, da732c3). Nothing was changed,
moved or removed; this file is the only addition. Method: file headers, font
`name` tables, generator scripts in the tree, `git log`, and the earlier
`docs/ASSET-MANIFEST.md` and `docs/LICENSES-AUDIT.md` (2026-12-02), which this
re-checks against the current tree. Where provenance cannot be proven from the
tree the row says **unknown**; nothing is guessed. This is an engineering
inventory, not legal advice.

Verdicts: **OK** ship as is. **OK+** ship, but a condition (notice, text) is not yet met.
**HOLD** do not ship until the owner decides. **UNKNOWN** provenance not provable.

## A. Must not ship as-is (flagged)

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `archive/hold-licences/cava-shaders/eye_of_phi.frag` (was `cava/shaders/eye_of_phi.frag` until 2026-12-20) | Header line 3: "stolen from shadertoy user ChunderFPV" | Shadertoy default CC BY-NC-SA 3.0 (non-commercial, share-alike); no grant in the file | **HOLD, and no longer shipped** (T-0060): archived out of `cava/shaders/`, so the image and the packages do not carry it. It comes back only with the author's written terms. |
| `opt/hyprland-0.56.2/` (3 executables, 9 shared libs, README, SHA256SUMS; no licence files in the dir) | Pinned upstream Hyprland 0.56.2 stack: Hyprland, aquamarine, hyprutils, hyprcursor, hyprgraphics, hyprlang, libjxl, libdisplay-info | Upstream: BSD-3-Clause (notice must travel with binaries); libhyprlang LGPL-3.0 (source offer); libjxl BSD-3-Clause; libdisplay-info MIT (its notice is in `LICENSE`). No texts in the tree for the others. | **OK+ / HOLD for a public tree**. Add upstream licence texts and a source offer, or ship them only via the package. |
| `quickshell/companion-{front,back,side,threequarter}.png` | `Companion.qml` says a 2D turnaround plus a Meshy (AI service) 3D model; the tool/account that made the original is not recorded | **unknown** (if AI-generated: not copyrightable, plus the service's terms) | **UNKNOWN**. Owner to confirm origin. |
| `quickshell/greeter/sigil-mark-alien.png`, `quickshell/sigil-mark.png`, `quickshell/sigil-moon.png` | Own drawing; code calls it "the Alienware-shaped head" | Own work (GPL-3.0-or-later), but resembles a Dell trademark | **HOLD** for public/commercial release until the owner decides. |
| `.preview-home/` (2,297 files) | Test-harness homes: screenshots, logs, mesa shader caches, shell copies, before/after icon sheets that inherit Papirus/Adwaita | Mixed; includes GL driver cache blobs and logs; unknown per file | **Must not ship** (harness data, not product). Exclude from any public tree. |
| `REDESIGN/` images (about 510 files: wireframes, acceptance parts) | Screenshots/mock-ups of this shell | First-party captures, but they may show third-party content (wallpapers, apps) | **OK+**: review before publishing; not product assets. |
| `quickshell/shaders/.qsb-backup-20261106-102506/` (33 compiled `.qsb`) | Compiled copies of the shell's own shaders (backup) | First-party build output | **OK** legally, but a stale backup directory; recommend not shipping. |

## B. Fonts

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `fonts/nyxus/Orbitron.ttf` | The League of Moveable Type, theleagueof/orbitron, (c) 2018 Orbitron Project Authors (name table) | SIL OFL 1.1, Reserved Font Name | OK unmodified under that name. Do not subset/restyle without renaming. OFL text not shipped beside it (OK+). |
| `fonts/nyxus/Caveat.ttf` | googlefonts/caveat, (c) 2014 Caveat Project Authors | SIL OFL 1.1 | OK (OFL text not beside it: OK+). |
| `fonts/nyxus/PermanentMarker-Regular.ttf` | Font Diner, Inc., (c) 2010 | Apache-2.0 | OK+ (Apache text should accompany it; not in the tree). |
| `quickshell/fonts/Michroma-Regular.ttf` + `OFL.txt` | googlefonts/Michroma-font, (c) 2011 Michroma Project Authors | SIL OFL 1.1, text shipped | OK. In the manifest and the check since 2026-12-19 (T-0050). |
| `boot/fonts/Michroma-Regular.ttf` + `OFL.txt` | Byte-identical copy of the above (same sha1) | SIL OFL 1.1, text shipped | OK. In the manifest and the check since 2026-12-19 (T-0050). |
| Inter, Inter Display, JetBrainsMono Nerd Font, Adwaita Sans/Mono | Referenced by name, not bundled; pulled in as packages | Package licences (OFL / similar) | OK (nothing redistributed by the repo). |

## C. Icons and cursors

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `icons/NYXUS-Dark/` (197 SVG) | Hand-written SVG, no editor metadata (manifest) | GPL-3.0-or-later (own) | OK |
| `icons/NYXUS-Magma/` (96 SVG) | Recoloured overlay of NYXUS-Dark using Theme tokens | GPL-3.0-or-later (own) | OK |
| `icons/NYXUS-Aurora/` (29 SVG + descriptors) | hyprcursor shape sources recovered from this machine's tree in the 2026-09 audit; original tool not recorded | GPL-3.0-or-later claimed; origin of the original shapes **unknown** beyond the manifest | OK+ (owner to confirm authorship). |
| `quickshell/st-icons/` (96 SVG) | Machine-written SVG used as source for the house icon set; no generator in the tree | **unknown** (looks first-party) | Still unknown after the 2026-12-19 trace. Used by nothing, so archived to `archive/icons-unused-1219/st-icons/` (T-0050) and listed UNRESOLVED in `check-assets.py`. |
| Papirus-Dark, Adwaita, hicolor | Inherited at runtime through `index.theme` `Inherits=`; no files copied | GPL-3.0 (Papirus), LGPL/CC (Adwaita) | OK (not redistributed). |
| `.preview-home/icons/*-before/after.png` (75) | Harness screenshots that render Papirus/Adwaita glyphs | GPL-3.0 content visible | Do not ship (see A). |

## D. Sounds

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `sounds/nyxus/stereo/` (106 wav/oga) + `index.theme` | Synthesised by `sounds/nyxus/compose_nyxus.py` (numpy; ffmpeg for .oga) | GPL-3.0-or-later (own, generated) | OK |
| `quickshell/audio/` (15 wav) | Synthesised by `tools/gen-system-stingers.py` | GPL-3.0-or-later (own, generated) | OK |

No sampled or third-party audio found in the tracked tree (searched wav/oga/ogg/mp3/flac).

## E. Wallpapers, boot and login art

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `hypr/walls/` (65 png) | Rendered by `tools/wallgen/` from the build's own shaders | GPL-3.0-or-later (own, generated) | OK |
| `ghostty/nyxus-material.png` | Baked from the build's own material layers | GPL-3.0-or-later (own) | OK |
| `boot/plymouth/nyxus-earth/` (100 files: strips, bg, dot, meteor, grub-splash) | Rendered by `boot/render-earth-v6.py` / `render-earth-frames.py` from `quickshell/greeter/login-still.png` (NASA Earth texture + Nyxus wordmark in Michroma) | Own render of public-domain NASA imagery and an OFL font | OK. In the manifest since 2026-12-19 (T-0050): the renderer was run again and gave byte-identical files. Renderer default paths should not carry a personal home (see q-paths). |
| `quickshell/greeter/` (login-still, earth.webp, stars-earth-still, marks, shader) | Own captures/renders (marks: own drawing) | GPL-3.0-or-later (own); embeds NASA Earth | OK (sigil-mark-alien: see A). |
| `quickshell/lock-still.png`, `quickshell/star-glow.png` | Own renders (no generator in the tree) | GPL-3.0-or-later claimed; generator **unknown** | OK+ |

## F. Textures and imagery

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/textures/earth-day.jpg`, `earth-night.jpg`, `moon-color.jpg`, `moon-height.jpg` | Owner 2026-09-16: NASA public domain (Visible Earth / Blue Marble); not provable from the files (no metadata) | NASA imagery, public domain per owner | OK (owner statement is the only evidence). |
| `quickshell/textures/moon-color-4k.jpg`, `moon-normal-4k.jpg` | NASA SVS "CGI Moon Kit" (svs.gsfc.nasa.gov/4720); `NOTICE-moon.txt` records source and credit | NASA, public domain, credit requested (given) | OK |
| `quickshell/textures/ocular-*.png`, `crystal-well.png` | Made for this build (`ocular-sdf` generated) | GPL-3.0-or-later (own) | OK |
| `quickshell/textures/cloud-puff.png` | `swirl_view.frag` says `tools/mk-puff.py` made it; that script is **not in the tree** | **unknown** (probably generated) | Still unknown after the 2026-12-19 trace; in use; listed UNRESOLVED in `check-assets.py` (T-0050). |
| `quickshell/thumbs/` (12), `docs/assets` (30), `docs/from-msi` (3), `docs/*.png` | Screen captures of this build | GPL-3.0-or-later (own) | OK |
| `quickshell/companion-*.png` | see A | unknown | UNKNOWN |
| `installer/calamares/branding/nyxus/*.png` (2) | Project artwork | GPL-3.0-or-later (own) | OK |
| `tools/house/` (1 svg) | Hand-written SVG, machine-local | GPL-3.0-or-later (own) | OK |

## G. Shaders

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/shaders/*.frag/.vert` (about 70 sources) and `engine/.../shaders` | First-party GLSL. The 12-05 search (shadertoy, inigo, CC BY, (c)) found no foreign headers; T-0059 (2026-12-19) compared the code itself and found two sources: the ten swirl solver files are a port of Pavel Dobryakov's WebGL-Fluid-Simulation, and some small hash functions are David Hoskins' "Hash without Sine" (both MIT). Those files now name them in their headers and `LICENSE` carries both notices | GPL-3.0-or-later (own); the files that name Dobryakov or Hoskins are `GPL-3.0-or-later AND MIT` | OK |
| `cava/shaders/orion_{circle,circle_rotate,saturn_core,saturn_subring}.frag` | SPDX header: MIT, author rezky_nightky | MIT; author's contact in header must stay | OK |
| `cava/shaders/{bar_spectrum,northern_lights,spectrogram,winamp_line_style_spectrum}.frag`, `pass_through.vert` | Filenames are karlstav/cava upstream; no headers | MIT (cava) by upstream, not stated in the files | OK+ : add an attribution note. |
| `archive/hold-licences/cava-shaders/eye_of_phi.frag` | see A | NC-SA | HOLD; archived 2026-12-20, not shipped |

## H. Other

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `LICENSE` | GPL-3.0-or-later, (C) 2026 Joseph Anthony, with a scope note, a trademark notice and the MIT notices of the code it builds on (T-0059, T-0060) | n/a | OK |
| Headers "All Rights Reserved" in `iso-builder/packages.x86_64`, `opt/nyxus/nyxus_doctor_drift.py`, `opt/nyxus/nyxus_doctor_settings.py` | Contradicted `LICENSE` | Resolved 2026-12-20 (T-0060): the three headers now say `SPDX-License-Identifier: GPL-3.0-or-later` | OK |
| Git history | Earlier commits contain 55 removed floor reference photos (see manifest) | Photos of unknown ownership | Not in the tip; still in history. Owner decision. |

## I. What changed since the 12-02 audit

- Resolved: moon textures now have a source note (`NOTICE-moon.txt`).
- Still open from 12-02: eye_of_phi, Hyprland licence texts, companion art, alien-mark, cloud-puff, st-icons, All-Rights-Reserved headers, `.preview-home` and `REDESIGN` tracked.
- New since 12-02, not in `ASSET-MANIFEST.md` or `scripts/check-assets.py`: both Michroma copies, `moon-*-4k.jpg`, `boot/plymouth/nyxus-earth`, `quickshell/st-icons`. `check-assets.py` currently reports 944 uncovered files (nearly all `.preview-home` and `REDESIGN`). Teaching the check about the new groups is a follow-up for the head.
- 2026-12-19 (T-0050): `scripts/check-assets.py` is green and `scripts/check-all.sh` runs it. Michroma, `boot/plymouth/nyxus-earth` and `earth.webp` have rules with their proof in `ASSET-MANIFEST.md` ("Traced on 2026-12-19"). 103 files have no shown origin and are listed there under "Unresolved": 5 in use (`cloud-puff`, `matte-grain`, `mbwear-noise` and its login-screen copy, the owner's `nyxus-helm-dark.svg`) and 98 used by nothing (the 96 `st-icons` and `nyxus-mail.svg`, archived; `nyxus-helm-magma.svg`). Companion art, alien-mark, eye_of_phi and the All-Rights-Reserved headers are as they were.
- 2026-12-20 (T-0060): closed from the list above: eye_of_phi (archived to `archive/hold-licences/cava-shaders/`, out of the image and the packages) and the All-Rights-Reserved headers (now `GPL-3.0-or-later`). The project's own work is labelled `GPL-3.0-or-later` throughout, after `LICENSE`; `CONTRIBUTING.md` and the six `packaging/nyxus-*/PKGBUILD` files say the same. Images released before the change (2026.12.19 and earlier) were released under MIT and stay usable under MIT.
