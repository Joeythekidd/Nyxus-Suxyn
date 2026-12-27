# Releasing Nyxus Suxyn

The steps from a finished source tree to a published release. The details of each tool are in the pages linked
here; this page is the order and what must be true at each step.

## Version numbers

- The release has a number, `MAJOR.MINOR.PATCH`. It is used for the git tag `v<number>` and in
  [`CHANGELOG.md`](../CHANGELOG.md). The image file has a date in its name instead,
  `nyxus-suxyn-YYYY.MM.DD-x86_64.iso`: the UTC date of the commit being baked (`SOURCE_DATE_EPOCH`, which
  `build-iso.sh` sets from that commit unless you set it yourself). A second image with the same date gets `.2` after it.
- Packages have their own versions, stamped from git by `tools/nyxus-release`.

## 1. Check the tree

Release only from a clean, committed tree.

```sh
bash scripts/check-all.sh --tests
bash quickshell/scripts/check-all.sh
tools/check-public-pages.py
```

All three must end with exit code 0.

## 2. Write down what changed

Update [`CHANGELOG.md`](../CHANGELOG.md). List only what is in the tree being released, in words a user knows.
The file is public: no names, account names, machine names or home paths. Write `iso-builder/RELEASE-NOTES.md` for the
image, without the facts that only the finished image has: step 5 fills them in. The user guide, `docs/USER-GUIDE.md`, goes into
the image as a PDF. After a change to it, run `python3 quickshell/firstrun-guide.py` before the bake.

For a new version, add it at the top of `releases` in [`docs/release.json`](release.json) with `"image": null`, and set `version`.

## 3. Bake the image

```sh
iso-builder/build-iso.sh
```

- It asks for root when it needs it. Read [`iso-builder/README.md`](../iso-builder/README.md) first.
- Set `NYXUS_SIGN_KEY=<key id>` to get a `.sig`. Without it the image is unsigned. A release is signed.
- Set `NYXUS_CHANNEL_SERVER='https://<host>/<folder>/$arch'` to switch the `[nyxus]` package repository on in the image, so that installed computers
  get updates. The address must be public, and hold the signed packages before the image goes out. Without it the image
  gets Arch's updates only, as 1.0.0 did.
- The image, `.sha256`, `.b2`, `.buildinfo` and `.sig` land in `iso-builder/out/` (or `NYXUS_OUTDIR`).

## 4. Test that exact image

A result for an earlier image does not count.

```sh
bin/nyxus-iso-verify <image>.iso
bin/nyxus-iso-boottest <image>.iso --firmware uefi --seconds 180
bin/nyxus-iso-boottest <image>.iso --firmware bios --seconds 180
```

`nyxus-iso-boottest` saves screenshots; a person has to look at them. Then install to a disk, restart and sign in.
Record the results in [`docs/TEST-MATRIX.md`](TEST-MATRIX.md).

## 5. Fill in the pages

What is known only now (name, date, size, checksum, commit, package count, addresses) stands in one place,
[`docs/release.json`](release.json). A script reads it from the image and writes it into every page:

```sh
tools/check-public-pages.py --fill <image>.iso --url https://<host>/<folder> --channel 'https://<host>/<folder>/$arch'
```

Keep the single quotes. In double quotes the shell takes `$arch` away, and the address leads nowhere. The script refuses an address that does
not end in `/$arch` or `/x86_64`.

It reads the whole image and stops if a checksum beside it is wrong. Never type one of these facts into a page: what stands
between two `release:` marks (comments in the page) is written by the script, and it fails when it finds one anywhere else.

Take the pictures and clips again from the finished image. [`docs/PICTURES.md`](PICTURES.md) says what each must show, and
`tools/check-public-pages.py --pictures` which ones are old. Commit, and then:

```sh
tools/check-public-pages.py --release
```

This must end with exit code 0. It fails while a fact is open, a link is dead, a number is wrong or a picture is older than what it
shows. It does not go online: open the download links yourself.

## 6. Publish

Publishing is the maintainer's decision.

1. Upload the packages to the update channel, and the image and its four files to the download host.
2. Download what you uploaded and run `bin/nyxus-iso-verify` on it again.
3. Tag the commit that was baked (`git_commit` in `.buildinfo`): `git tag -a v<number> -m "Nyxus Suxyn <number>"`.
   Never move a published tag.
4. Publish the pages.

## Updates to installed machines

Installed computers get new versions of Nyxus from the `[nyxus]` package repository, the update channel. In the 1.0.0 image it was
switched off; [`docs/UPGRADING.md`](UPGRADING.md) is for people who have that one. A change reaches people when its package is built,
signed and published:

```sh
tools/nyxus-release --dry-run     # versions and changelogs, builds nothing
tools/nyxus-release               # build and sign the changed packages
```

`--publish` copies them to the host named in `NYXUS_REPO_HOST`. Try them on a test computer first.

The signing key is kept outside the repository. See [`docs/dev/PACKAGING.md`](dev/PACKAGING.md).
