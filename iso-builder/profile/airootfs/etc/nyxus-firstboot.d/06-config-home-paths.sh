#!/usr/bin/env bash
# NYXUS firstboot · resolve @NYXUS_HOME@ in the copied config files.
#
# dunst, qt5ct and qt6ct do not expand ~ or $HOME inside their config files.
# Those three formats only allow a literal absolute path, so the committed
# copies carry @NYXUS_HOME@ and something has to rewrite it per account.
# tools/apply-shell.sh does that for a live apply; /etc/skel cannot, because
# skel is copied verbatim into a home whose path is not known at bake time.
#
# Carrying the BAKER's literal path instead is precisely how this broke once
# already -- see the note at tools/apply-shell.sh:249. A placeholder that
# never gets resolved is the quieter version of the same bug: dunst reads an
# unusable path, falls back to its own defaults, and reports nothing.
set -u

_rewrote=0

for _home in /home/*; do
  [[ -d "${_home}" ]] || continue
  _user="$(basename "${_home}")"
  id -u "${_user}" >/dev/null 2>&1 || continue

  while IFS= read -r _f; do
    [[ -n "${_f}" ]] || continue
    # Rewrite in place and keep the file's own owner: this runs as root (the
    # service has no User=), so a careless write would hand root-owned config
    # to a human account.
    sed -i "s#@NYXUS_HOME@#${_home}#g" "${_f}" || continue
    chown "${_user}:${_user}" "${_f}" 2>/dev/null || true
    _rewrote=$((_rewrote + 1))
  done < <(grep -rl '@NYXUS_HOME@' \
             "${_home}/.config/dunst" \
             "${_home}/.config/qt5ct" \
             "${_home}/.config/qt6ct" 2>/dev/null || true)
done

if [[ "${_rewrote}" -gt 0 ]]; then
  printf 'nyxus-firstboot: resolved @NYXUS_HOME@ in %d config file(s)\n' "${_rewrote}"
fi
