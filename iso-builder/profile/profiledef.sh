#!/usr/bin/env bash
# shellcheck disable=SC2034
# Nyxus Suxyn — NEW image profile. Not a recover of nyxus-suxyn-2026.09.02.

iso_name="nyxus-suxyn"
iso_label="NYXUS_SUXYN"
iso_publisher="Nyxus Suxyn <https://github.com/Joeythekidd/Nyxus-Suxyn>"
iso_application="Nyxus Suxyn Live"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="suxyn"
buildmodes=('iso')
bootmodes=('bios.syslinux'
           'uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
# Compression: zstd, and no -mem bound.
#
# This was xz with '-mem' '2G'. The -mem bound was added to stop mksquashfs
# taking the MSI down mid-bake, on the theory that it sizes its cache off
# physical RAM and pushes the host into swap. That theory was wrong, and it
# has since been disproved: the MSI died because WORKDIR defaulted to /tmp,
# which is tmpfs, so the entire airootfs was being unpacked into RAM. tmpfs
# pages are charged to the cgroup, which is indistinguishable from a memory
# leak. That is fixed at the source now (build-iso.sh uses /var/tmp and
# refuses to run on tmpfs), so the bound is treating a cause that is gone.
#
# It was not free, either. Squeezing the fragment cache to 2G across 12
# compressor threads is the condition under which mksquashfs can read a
# fragment back out of the output file before the writer has flushed it, and
# a bake died at 51% with "xz uncompress failed with error code 9" --
# LZMA_DATA_ERROR, raised by the read-back-and-compare path that duplicate
# detection uses, not by anything wrong with the source tree. No I/O errors
# on the build device and no machine checks in the log, so it was not the
# disk and not the RAM.
#
# Two things changed here, so be clear about which did what: dropping -mem is
# what I believe fixes the failure, and it restores the upstream archiso
# settings rather than inventing new ones. zstd is an independent choice --
# it cuts the squashfs stage from ~40 minutes to a few, which is what makes
# it possible to verify a change rather than guess at it, and it decompresses
# far faster at boot, which is the user-visible half. If anyone needs to know
# whether -mem alone was the culprit, that experiment is still available.
#
# -processors leaves cores free so the machine driving the build stays usable.
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '19' '-b' '1M' '-processors' '12')
file_permissions=(
  # The password files. mkarchiso drops every staged mode (see the libexec note
  # below), so without these two lines they ship 0644: any account could read
  # the password hashes, on the stick and on every system installed from it,
  # because the installer and the account tools all keep the mode they find.
  # 0400 is enough: only root opens them, and the tools that change them write
  # a new file and rename it. etc/tmpfiles.d/nyxus-shadow.conf sets 0600, the
  # mode Arch ships, at boot. scripts/check-posture.py fails the bake if this
  # drifts.
  ["/etc/shadow"]="0:0:400"
  ["/etc/gshadow"]="0:0:400"
  ["/etc/sudoers.d/99-nyxus-live"]="0:0:440"
  ["/etc/sudoers.d/10-wheel"]="0:0:440"
  ["/etc/polkit-1/rules.d/49-nyxus-calamares.rules"]="0:0:644"
  ["/etc/polkit-1/rules.d/50-nyxus-udisks.rules"]="0:0:644"
  ["/root"]="0:0:750"
  ["/usr/local/bin/"]="0:0:755"
  ["/usr/local/sbin/"]="0:0:755"
  # mkarchiso copies airootfs with `cp --no-preserve=ownership,mode` and then
  # restores modes ONLY for the paths listed here. Anything staged with an
  # exec bit and not listed arrives as 644. This entry was missing, so all 11
  # privileged helpers shipped non-executable: the greeter's Process spawn
  # failed with EACCES, produced no stdout, and the greeter hung on
  # "Checking..." until its 90s watchdog dropped it to the ReGreet fallback.
  # The Store, the updater and every other helper were dead the same way.
  # scripts/check-exec-bits.py now fails the build if this drifts again.
  ["/usr/local/libexec/"]="0:0:755"
  # The Nyxus applications. Same mechanism as libexec: staged 0755 from
  # repo/opt, flattened to 0644 by mkarchiso, so the Store, the updater, the
  # settings app, the terminal, the viewer and every other app shipped
  # non-executable. Recursive, which also lifts any data file under it
  # and opt/nyxus/desktop/nyxus_desktop.py to 0755 — archiso's
  # file_permissions cannot express "restore what was staged", and an
  # executable PNG is cosmetic where a non-executable Store is not.
  ["/opt/nyxus/"]="0:0:755"
  # Interim Hyprland 0.56.2 pin (binaries + private libs). Same flattening
  # problem as /opt/nyxus: without this entry Hyprland ships 0644 and the
  # session wrapper falls through to the system 0.57. Remove with the pin.
  ["/opt/hyprland-0.56.2/"]="0:0:755"
  # Exact path, not the directory: /usr/share/nyxus-greeter is mostly QML and
  # images that have no business carrying an exec bit, and this is the only
  # script in it.
  ["/usr/share/nyxus-greeter/nyxus-beat-tap.sh"]="0:0:755"
  # The shell's backends. Quickshell calls these directly, so 0644 meant every
  # *-io.py returned nothing — which is what the storage widget reading
  # "0 / 0 GB" looks like from the outside. build-iso.sh writes one entry for
  # each program under /usr/share/nyxus/quickshell below the next line, in the
  # staged copy of this file: the modes are then the nyxus-shell package's.
  # @SHELL_PROGRAMS@
  ["/etc/skel/.config/hypr/scripts/"]="0:0:755"
  ["/etc/skel/.config/rofi/"]="0:0:755"
  # Named despite looking like a data file: nyxus-ghostty-theme is a python
  # script with a shebang that the Settings pages run to regenerate Ghostty's
  # look override, and check-theme-switch.py asserts it is executable. It was
  # chmod 644 here on the assumption the name implied a static theme; the
  # theme gate caught that on the next bake. Exact path, because the rest of
  # /etc/skel/.config/ghostty/ is configuration.
  ["/etc/skel/.config/ghostty/nyxus-ghostty-theme"]="0:0:755"
  ["/etc/nyxus-firstboot.d/"]="0:0:755"
  # grub-mkconfig only runs executable /etc/grub.d scripts: without this the
  # installed system has no "Nyxus Suxyn (recovery)" boot-menu entries.
  ["/etc/grub.d/41_nyxus_recovery"]="0:0:755"
  # The same for the part that passes over a cut-off kernel, and for the copy of it that the guard compares with.
  ["/etc/grub.d/42_nyxus_kernel_guard"]="0:0:755"
  ["/usr/lib/nyxus/42_nyxus_kernel_guard"]="0:0:755"
)
