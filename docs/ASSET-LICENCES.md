# Asset licence audit (read-only), 2026-12-05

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
| `cava/shaders/eye_of_phi.frag` | Header line 3: "stolen from shadertoy user ChunderFPV" | Shadertoy default CC BY-NC-SA 3.0 (non-commercial, share-alike); no grant in the file | **HOLD**. Replace/drop, or get the author's written terms. |
| `opt/hyprland-0.56.2/` (3 executables, 10 shared libs, README, SHA256SUMS; no licence files in the dir) | Pinned upstream Hyprland 0.56.2 stack: Hyprland, aquamarine, hyprutils, hyprcursor, hyprgraphics, hyprlang, libjxl | Upstream: BSD-3-Clause (notice must travel with binaries); libhyprlang LGPL-3.0 (source offer); libjxl BSD-3-Clause. No texts in the tree. | **OK+ / HOLD for a public tree**. Add upstream licence texts and a source offer, or ship them only via the package. |
| `quickshell/companion-{front,back,side,threequarter}.png` | `Companion.qml` says a 2D turnaround plus a Meshy (AI service) 3D model; the tool/account that made the original is not recorded | **unknown** (if AI-generated: not copyrightable, plus the service's terms) | **UNKNOWN**. Owner to confirm origin. |
| `quickshell/greeter/sigil-mark-alien.png`, `quickshell/sigil-mark.png`, `quickshell/sigil-moon.png` | Own drawing; code calls it "the Alienware-shaped head" | Own work (MIT), but resembles a Dell trademark | **HOLD** for public/commercial release until the owner decides. |
| `.preview-home/` (2,297 files) | Test-harness homes: screenshots, logs, mesa shader caches, shell copies, before/after icon sheets that inherit Papirus/Adwaita | Mixed; includes GL driver cache blobs and logs; unknown per file | **Must not ship** (harness data, not product). Exclude from any public tree. |
| `REDESIGN/` images (about 510 files: wireframes, acceptance parts) | Screenshots/mock-ups of this shell | First-party captures, but they may show third-party content (wallpapers, apps) | **OK+**: review before publishing; not product assets. |
| `quickshell/shaders/.qsb-backup-20261106-102506/` (33 compiled `.qsb`) | Compiled copies of the shell's own shaders (backup) | First-party build output | **OK** legally, but a stale backup directory; recommend not shipping. |

## B. Fonts

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `fonts/nyxus/Orbitron.ttf` | The League of Moveable Type, theleagueof/orbitron, (c) 2018 Orbitron Project Authors (name table) | SIL OFL 1.1, Reserved Font Name | OK unmodified under that name. Do not subset/restyle without renaming. OFL text not shipped beside it (OK+). |
| `fonts/nyxus/Caveat.ttf` | googlefonts/caveat, (c) 2014 Caveat Project Authors | SIL OFL 1.1 | OK (OFL text not beside it: OK+). |
| `fonts/nyxus/PermanentMarker-Regular.ttf` | Font Diner, Inc., (c) 2010 | Apache-2.0 | OK+ (Apache text should accompany it; not in the tree). |
| `quickshell/fonts/Michroma-Regular.ttf` + `OFL.txt` | googlefonts/Michroma-font, (c) 2011 Michroma Project Authors | SIL OFL 1.1, text shipped | OK. Not in the 12-02 manifest or check-assets rules. |
| `boot/fonts/Michroma-Regular.ttf` + `OFL.txt` | Byte-identical copy of the above (same sha1) | SIL OFL 1.1, text shipped | OK. Not in the 12-02 manifest. |
| Inter, Inter Display, JetBrainsMono Nerd Font, Adwaita Sans/Mono | Referenced by name, not bundled; pulled in as packages | Package licences (OFL / similar) | OK (nothing redistributed by the repo). |

## C. Icons and cursors

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `icons/NYXUS-Dark/` (197 SVG) | Hand-written SVG, no editor metadata (manifest) | MIT (own) | OK |
| `icons/NYXUS-Magma/` (96 SVG) | Recoloured overlay of NYXUS-Dark using Theme tokens | MIT (own) | OK |
| `icons/NYXUS-Aurora/` (29 SVG + descriptors) | hyprcursor shape sources recovered from this machine's tree in the 2026-09 audit; original tool not recorded | MIT claimed; origin of the original shapes **unknown** beyond the manifest | OK+ (owner to confirm authorship). |
| `quickshell/st-icons/` (96 SVG) | Machine-written SVG used as source for the house icon set; no generator in the tree | **unknown** (looks first-party) | OK+ pending owner confirmation; not covered by `check-assets.py`. |
| Papirus-Dark, Adwaita, hicolor | Inherited at runtime through `index.theme` `Inherits=`; no files copied | GPL-3.0 (Papirus), LGPL/CC (Adwaita) | OK (not redistributed). |
| `.preview-home/icons/*-before/after.png` (75) | Harness screenshots that render Papirus/Adwaita glyphs | GPL-3.0 content visible | Do not ship (see A). |

## D. Sounds

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `sounds/nyxus/stereo/` (106 wav/oga) + `index.theme` | Synthesised by `sounds/nyxus/compose_nyxus.py` (numpy; ffmpeg for .oga) | MIT (own, generated) | OK |
| `quickshell/audio/` (15 wav) | Synthesised by `tools/gen-system-stingers.py` | MIT (own, generated) | OK |

No sampled or third-party audio found in the tracked tree (searched wav/oga/ogg/mp3/flac).

## E. Wallpapers, boot and login art

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `hypr/walls/` (65 png) | Rendered by `tools/wallgen/` from the build's own shaders | MIT (own, generated) | OK |
| `ghostty/nyxus-material.png` | Baked from the build's own material layers | MIT (own) | OK |
| `boot/plymouth/nyxus-earth/` (100 files: strips, bg, dot, meteor, grub-splash) | Rendered by `boot/render-earth-v6.py` / `render-earth-frames.py` from `quickshell/greeter/login-still.png` (NASA Earth texture + Nyxus wordmark in Michroma) | Own render of public-domain NASA imagery and an OFL font | OK. Missing from the 12-02 manifest. Renderer default paths should not carry a personal home (see q-paths). |
| `quickshell/greeter/` (login-still, earth.webp, stars-earth-still, marks, shader) | Own captures/renders (marks: own drawing) | MIT (own); embeds NASA Earth | OK (sigil-mark-alien: see A). |
| `quickshell/lock-still.png`, `quickshell/star-glow.png` | Own renders (no generator in the tree) | MIT claimed; generator **unknown** | OK+ |

## F. Textures and imagery

| File | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/textures/earth-day.jpg`, `earth-night.jpg`, `moon-color.jpg`, `moon-height.jpg` | Owner 2026-09-16: NASA public domain (Visible Earth / Blue Marble); not provable from the files (no metadata) | NASA imagery, public domain per owner | OK (owner statement is the only evidence). |
| `quickshell/textures/moon-color-4k.jpg`, `moon-normal-4k.jpg` | NASA SVS "CGI Moon Kit" (svs.gsfc.nasa.gov/4720); `NOTICE-moon.txt` records source and credit | NASA, public domain, credit requested (given) | OK |
| `quickshell/textures/ocular-*.png`, `crystal-well.png` | Made for this build (`ocular-sdf` generated) | MIT (own) | OK |
| `quickshell/textures/cloud-puff.png` | `swirl_view.frag` says `tools/mk-puff.py` made it; that script is **not in the tree** | **unknown** (probably generated) | OK+ pending confirmation. |
| `quickshell/floor-art/door-{games,movies,music}.jpg`, `music-doodle.jpg` | AI image generation (SDXL portrait size), per manifest | Machine output, not copyrightable in the US; MIT acts only as a permission | OK, described honestly as AI-generated. |
| `quickshell/floor-art/*.png` (19 platform plates) | Platform names in a generic face; no logos | MIT (own); names are third-party trademarks, nominative use | OK+ : keep to names only. |
| `quickshell/floor-art/controllers/*.svg` (15) | Generated by `tools/gen-controller-art.py` | MIT (own, generated) | OK. Check the shapes do not copy a maker's controller design. |
| `quickshell/thumbs/` (12), `docs/assets` (30), `docs/from-msi` (3), `docs/*.png` | Screen captures of this build | MIT (own) | OK |
| `opt/nyxus/swirl-chips/` (8 png) | Sprite sheets; the baker script named in the code is not in the tree | MIT claimed; generator **unknown** | OK+ |
| `quickshell/companion-*.png` | see A | unknown | UNKNOWN |
| `installer/calamares/branding/nyxus/*.png` (2) | Project artwork | MIT (own) | OK |
| `tools/house/` (1 svg) | Hand-written SVG, machine-local | MIT (own) | OK |

## G. Shaders

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `quickshell/shaders/*.frag/.vert` (about 70 sources) and `engine/.../shaders` | First-party GLSL; no foreign attribution headers found (searched shadertoy, inigo, CC BY, (c)) | MIT (own) | OK |
| `cava/shaders/orion_{circle,circle_rotate,saturn_core,saturn_subring}.frag` | SPDX header: MIT, author rezky_nightky | MIT; author's contact in header must stay | OK |
| `cava/shaders/{bar_spectrum,northern_lights,spectrogram,winamp_line_style_spectrum}.frag`, `pass_through.vert` | Filenames are karlstav/cava upstream; no headers | MIT (cava) by upstream, not stated in the files | OK+ : add an attribution note. |
| `cava/shaders/eye_of_phi.frag` | see A | NC-SA | HOLD |

## H. Other

| Path | Origin | Licence | OK to ship? |
|---|---|---|---|
| `LICENSE` | MIT, (c) 2026 the project owner | n/a | OK |
| Headers "All Rights Reserved" in `iso-builder/packages.x86_64`, `iso-builder/profile/packages.x86_64`, `opt/nyxus/nyxus_doctor_drift.py`, `opt/nyxus/nyxus_doctor_settings.py` | Contradict the MIT `LICENSE` | Contradictory | OK+ : owner picks one. |
| Git history | Earlier commits contain 55 removed floor reference photos (see manifest) | Photos of unknown ownership | Not in the tip; still in history. Owner decision. |

## I. What changed since the 12-02 audit

- Resolved: moon textures now have a source note (`NOTICE-moon.txt`).
- Still open from 12-02: eye_of_phi, Hyprland licence texts, companion art, alien-mark, cloud-puff, st-icons, All-Rights-Reserved headers, `.preview-home` and `REDESIGN` tracked.
- New since 12-02, not in `ASSET-MANIFEST.md` or `scripts/check-assets.py`: both Michroma copies, `moon-*-4k.jpg`, `boot/plymouth/nyxus-earth`, `quickshell/st-icons`. `check-assets.py` currently reports 944 uncovered files (nearly all `.preview-home` and `REDESIGN`). Teaching the check about the new groups is a follow-up for the head.
