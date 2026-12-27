#!/usr/bin/env bash
# NYXUS firstboot · the signing key for packages this computer builds (T-0008, T-0042 F-D5-02).
#
# The image ships LocalFileSigLevel = Required: pacman installs a package FILE only when it carries a signature it
# trusts. The Store's reviewed AUR builds are signed with a key of the person's own (bin/nyxus-pkgsign), and pacman
# has to be told to trust that key, which needs root. On the Owner's machine the owner step q032r (`sigs`) did both;
# a fresh install had neither, so the Store could not install a single AUR build. This does the same, once, for every
# account that exists at first boot:
#   as the person:  nyxus-pkgsign init        (a signing-only key in ~/.local/share/nyxus/pkgsign, no passphrase)
#   as root:        pacman-key --add <its public half> ; pacman-key --lsign-key <its fingerprint>
# An account made later sets it up from Settings > Store, which explains how.
# A failure here only leaves that account where it was: the Store says what is missing. It never stops the boot.
set -u
[[ -e /run/archiso ]] && { echo "live USB: nothing to do"; exit 0; }
TOOL=/usr/local/bin/nyxus-pkgsign
[[ -x "${TOOL}" ]] || { echo "no ${TOOL}: nothing to do"; exit 0; }
rc=0
while IFS=: read -r _user _ _uid _ _ _home _shell; do
  (( _uid >= 1000 && _uid < 60000 )) || continue
  [[ -d "${_home}" && "${_shell}" != */nologin && "${_shell}" != */false ]] || continue
  # runuser, not `su -c`: no PAM session and no password prompt; HOME comes from the account.
  _fp="$(runuser -u "${_user}" -- env HOME="${_home}" "${TOOL}" init | tail -1)" \
    && [[ "${_fp}" =~ ^[0-9A-F]{40}$ ]] \
    || { echo "${_user}: nyxus-pkgsign init failed (got: ${_fp:-nothing})"; rc=1; continue; }
  # init may have started a gpg-agent for that folder; it is not needed after this.
  runuser -u "${_user}" -- env HOME="${_home}" GNUPGHOME="${_home}/.local/share/nyxus/pkgsign/gnupg" gpgconf --kill gpg-agent || true
  _pub="$(mktemp)"
  if runuser -u "${_user}" -- env HOME="${_home}" "${TOOL}" export - > "${_pub}" \
     && pacman-key --add "${_pub}" && pacman-key --lsign-key "${_fp}"; then
    echo "${_user}: packages built here are signed with ${_fp}, and pacman trusts it"
  else
    echo "${_user}: pacman could not be told to trust ${_fp}"; rc=1
  fi
  rm -f -- "${_pub}"
done < /etc/passwd
exit "${rc}"
