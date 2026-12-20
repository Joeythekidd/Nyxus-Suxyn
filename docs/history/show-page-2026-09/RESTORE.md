# The September 2026 show page (archived 2026-12-19)

This folder holds the pictures and clips of the project's first show page, and a copy of that page.
They show the desktop as it looked in September 2026, when it had two colour themes. The desktop has
one look now, so the show page (`docs/index.html`) and `README.md` no longer use them.

Nothing was deleted. Every file was moved here with `git mv`, so `git log --follow` still shows its
history. Task T-0048, 2026-12-19.

## What is here

| File | What it is |
|---|---|
| `index.html` | The show page as it stood at commit `28f96ff4` (git blob `0b160054cace`). Its picture links work from this folder. Its links to other documents (`ISO.md`, `RELEASE-CHECKLIST.md`, `ASSET-MANIFEST.md`) do not: those files are two folders up. |
| `assets/` | The 30 files that were in `docs/assets/`: 22 screenshots, 4 screen recordings (`.webm`) and their 4 poster frames. |
| `ice-vs-magma.png`, `swirl-preview.png` | The two colour charts that were in `docs/`. |

The screenshots were captured from the author's machine on 15 September 2026. `assets/ice-media.jpg` and
`assets/magma-media.jpg` show album art that belongs to its owners (see `docs/LICENSES-AUDIT.md`).

## Putting it back

    docs/history/show-page-2026-09/restore.sh            # shows what it would do, changes nothing
    docs/history/show-page-2026-09/restore.sh --apply    # moves the 32 files back with git mv

`restore.sh` moves the pictures and clips back to where they were. It does not put the old page back
over the new one. To do that as well:

    git show 28f96ff4:docs/index.html > docs/index.html

## The files, with their SHA-256

`restore.sh --check` compares every file with this list.

| Was at | Bytes | SHA-256 |
|---|---:|---|
| `docs/assets/borders.webm` | 1134664 | `c59d1c7df484df5866831db93df85fc5959322a913c4573c92ae9d832a4d9157` |
| `docs/assets/flyout.webm` | 1622898 | `484c3bec2cdc318f774f98613020333b554661eef3bbcdb6f4066ecc18ea9ffc` |
| `docs/assets/ice-appearance.jpg` | 474054 | `19d6edbb3038f99c86a36c30d716443264ab8ad9ed2d3c2c385d9c8315cd3290` |
| `docs/assets/ice-bar.jpg` | 52567 | `b308d8f47375b0071619cfc4c999e83666e8966d5b001ff8b7aa054a03bb6a25` |
| `docs/assets/ice-desktop.jpg` | 206544 | `5a854bd3bafb75ed2020180082d773ed9722aa9ae61cf695c67ae19105e1859d` |
| `docs/assets/ice-flyout.jpg` | 203871 | `f15c0e4e9790890c19a159d26c107d6b305c662aa66380d86dad843869a7f77a` |
| `docs/assets/ice-greeter.jpg` | 256627 | `677a4857d16578ba0ed0198898ce3fe6728fb6492968d4b88ec224672c93e134` |
| `docs/assets/ice-lock.jpg` | 470156 | `40033ba864e7aac1f1fd27fd731e37203d6792ed71427692550aa9a3062fe2ab` |
| `docs/assets/ice-media.jpg` | 349604 | `867a4893e403a4a2ab72a3b7c6f4cfdc566979f3fe1e40e2d173e744f55884ee` |
| `docs/assets/ice-settings.jpg` | 339131 | `9590e9c6fabea9d8718c5386cace1f992927da5083216127818b17b1da8ab1c8` |
| `docs/assets/ice-start.jpg` | 324857 | `d6c46e5174c8e361c3a6af60b8bfb662f4ec46c5fc8cd401b4a5f1889268a7e0` |
| `docs/assets/ice-visualizer.jpg` | 38932 | `35761481d5830b3fb0d5fa89af99c3ff36b7ad9726a414cdff0c36a5e76a7485` |
| `docs/assets/ice-widgets.jpg` | 116605 | `8f5557f111d8b963472ee08e596c02095be4a6d0e6bc69ff3497503d87c1ef05` |
| `docs/assets/magma-appearance.jpg` | 346439 | `4407c24d45acfb10e308aae661f62ece8101b4ea8f6d6c1e3b2707aa42a38d96` |
| `docs/assets/magma-bar.jpg` | 37396 | `1eb35005ab3c97bde5b0f4d0e54adea312fb7b6f102a4d459cff7ecd03d10a23` |
| `docs/assets/magma-desktop.jpg` | 269573 | `0ecc128608c68f0f53b355e825daf747166cae58777ad2d44f667c78c79992d8` |
| `docs/assets/magma-flyout.jpg` | 258998 | `ae2e7ce693bfcaf0a7ea04ccf6c6381aef52eae97709c26bf0664459890b82ce` |
| `docs/assets/magma-greeter.jpg` | 121544 | `1c38404269a50d5ba9de390e21483d57b80bcdd53be29b7a4cbe5aa0ed67f42b` |
| `docs/assets/magma-lock.jpg` | 294742 | `57a4080e8cb01c19a893554d9fc01ed3ec272f58540646bfb870c54733f3b72c` |
| `docs/assets/magma-media.jpg` | 234351 | `1b35698e561366d10273fddde9d5a27047e84ffc71510706d245de29e4e6fc21` |
| `docs/assets/magma-settings.jpg` | 293190 | `422d287b81b1c0212b9cf5a82de701f683b19e4fd568edb8aae1c4f04cc37d64` |
| `docs/assets/magma-start.jpg` | 265447 | `30e97e6cd70c275e0d07c6080f3a98f85325c208cfeebc0b7c5713e067ea1f6f` |
| `docs/assets/magma-visualizer.jpg` | 58373 | `12a8dec58508c8efd87ac44d27fa3a184a4a0257ac871d9a3dd13067982a03b0` |
| `docs/assets/magma-widgets.jpg` | 64896 | `e58489b5148208605c6ddd22a75018b6ad2db3adda987191748b6a32e1790cb8` |
| `docs/assets/poster-borders.jpg` | 109713 | `620bbd25d8b9161c29c8df1fb99e8317db04cfd5cb88281aaaebd7a3cf7fc4ab` |
| `docs/assets/poster-flyout.jpg` | 130429 | `fdccac017235b774790a5aae24327764bc640c621d58fe16cc5345977289cdac` |
| `docs/assets/poster-swirl.jpg` | 17917 | `82e9301ff96a3207c638e45f09987e61360edb6edf6a8c71eb5d9b919293e96a` |
| `docs/assets/poster-themeswitch.jpg` | 103253 | `0913376708cf22e339f2540f724339f858902c532388b7525f56f996ea1ebafe` |
| `docs/assets/swirl.webm` | 585454 | `fca635f202974baa9a7faf3464af73895a34e681889e312fae1618d0f36da4e9` |
| `docs/assets/themeswitch.webm` | 1114178 | `7cfc3b7a5af4212cc71d25e67e85953ee4ac50504c09dc72e126a907c997c0e6` |
| `docs/ice-vs-magma.png` | 34324 | `d50d2d7ed9a4115897384a42756d4b10ebeb2a85ee219d05e9b8bdac43773b2d` |
| `docs/swirl-preview.png` | 29588 | `d774823fea27abde70f0822e3a7b0a8bcb2a471b8b6acc52d84f41078301b152` |
