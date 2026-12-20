#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Joseph Anthony — Nyxus Suxyn
#
# bake-refuse.sh: whose machine is this, and is any of it in the image?
#
# Sourced by build-iso.sh and by tests/test_t0061_bake_refuse.py. It defines functions and runs nothing.
#
# An image must not carry the account, the home folder or the host name of the person who baked it. Until
# 2026-12-20 the build compared the image against one account name and one host name written in the script, which
# published both. Nothing is written down any more. At bake time this file works out:
#
#   accounts   who is baking: $SUDO_USER, the owner of the source tree, the login session's user, $USER and
#              $LOGNAME. Never root, and never an account the image creates itself (nyx, greeter).
#   homes      /home/<account> for each of them, and the home folder the account database gives.
#   hosts      this machine's host name as the kernel has it, whole and up to the first dot, and $NYX_BAKE_HOST if
#              it is set (in a container the kernel's answer is the container's name, not the machine's).
#   words      an optional private list, for whatever else must never be in an image (a family name, a town, a
#              network name, the latitude and longitude of a weather location). One word, phrase or decimal number
#              per line, '#' starts a comment. Read from $NYX_BAKE_REFUSE_FILE,
#              or else from ~/.config/nyxus/bake-refuse.list of each baking account. The '|'-separated words of
#              $NYX_PERSONAL_WORDS (the variable scripts/check-personal.py reads) are added. Keep the list out of git.
#
# nyx_bake_refuse_scan ROOT then reads the staged image root and reports:
#   - etc/hostname that is this machine's host name, or that holds an account name;
#   - an account of the baker in passwd, shadow, group, gshadow, subuid, subgid or sysusers.d, or as a `user =`
#     value under etc/ (greetd's autologin, a display manager, a unit);
#   - /home/<account>, or the account's real home folder, in any file of the root (compiled ones too) or as the
#     target of a link, and a folder home/<account>;
#   - an entry of the private list in any text file of the root: a word as a whole word in any letter case, a decimal
#     number with or without its sign, where more decimals follow, and written as a search pattern (12.345 finds
#     -12.3456 and 12\.345: the pattern of an earlier guard is how one place got into an image).
#
# A guard that looks for nothing passes everything, so these are errors and not silence: no baking account could be
# worked out (set NYX_BAKE_ANONYMOUS=1 to say that is intended, e.g. a root-only build container); an account name
# this file cannot search for; a list that was named but cannot be read, or holds a line that is not a plain word;
# and a part of the staged root that could not be read.

# Accounts that are never "the baker": the superuser, and the ones the image makes for itself.
_NYX_REFUSE_NEVER=" root nyx greeter nobody UNKNOWN "
# The image's own host name. A build machine with the same name has nothing to leak.
_NYX_IMAGE_HOST="suxyn"

# An account name this file can search for: letters, digits, '.', '_', '-'.
nyx_refuse_valid_account() { [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]]; }
# A listed word or phrase: two characters or more of the same, and spaces inside it.
nyx_refuse_valid_word() { [[ "$1" =~ ^[A-Za-z0-9_][A-Za-z0-9\ ._-]*[A-Za-z0-9_]$ ]]; }
# A listed decimal number, such as a coordinate.
nyx_refuse_valid_number() { [[ "$1" =~ ^-?[0-9]+\.[0-9]+$ ]]; }
# A literal string as an extended regular expression.
nyx_refuse_ere() { printf '%s' "$1" | sed -e 's/[][\.^$*+?(){}|]/\\&/g'; }

# nyx_refuse_accounts [TREE]: one account name per line. Returns 1, with the reason on stderr, when one of the names
# cannot be searched for.
nyx_refuse_accounts() {
    local tree="${1:-${NYX_BAKE_TREE:-}}" n uid bad=0
    local -a names=("${SUDO_USER:-}" "${USER:-}" "${LOGNAME:-}" "$(id -un 2>/dev/null || true)")
    if [[ -n "${tree}" ]]; then names+=("$(stat -c %U -- "${tree}" 2>/dev/null || true)"); fi
    uid="$(cat /proc/self/loginuid 2>/dev/null || true)"
    if [[ "${uid}" =~ ^[0-9]+$ && "${uid}" != 4294967295 ]]; then
        names+=("$(getent passwd "${uid}" 2>/dev/null | cut -d: -f1 || true)")
    fi
    while IFS= read -r n; do
        [[ -n "${n}" && "${_NYX_REFUSE_NEVER}" != *" ${n} "* ]] || continue
        if nyx_refuse_valid_account "${n}"; then printf '%s\n' "${n}"
        else printf 'bake-refuse: the name of a baking account has a character this check cannot search for\n' >&2; bad=1; fi
    done < <(printf '%s\n' "${names[@]}" | sort -u)
    return "${bad}"
}

# nyx_refuse_homes [TREE]: one home folder per line, no slash at the end.
nyx_refuse_homes() {
    local n h
    while IFS= read -r n; do
        printf '/home/%s\n' "${n}"
        h="$(getent passwd "${n}" 2>/dev/null | cut -d: -f6 || true)"
        h="${h%/}"
        if [[ "${h}" == /*/* && "${h}" != /root && "${h}" != /root/* ]]; then printf '%s\n' "${h}"; fi
    done < <(nyx_refuse_accounts "$@") | sort -u
    return 0
}

# nyx_refuse_hosts: this machine's host name(s), lower case, whole and short.
nyx_refuse_hosts() {
    local h
    while IFS= read -r h; do
        h="${h,,}"
        [[ -n "${h}" && "${h}" != localhost && "${h}" != "(none)" && "${h}" != "${_NYX_IMAGE_HOST}" ]] || continue
        printf '%s\n' "${h}"
        if [[ "${h}" == *.* && "${h%%.*}" != "${_NYX_IMAGE_HOST}" && "${h%%.*}" != localhost ]]; then printf '%s\n' "${h%%.*}"; fi
    done < <(printf '%s\n' "${NYX_BAKE_HOST:-}"; cat /proc/sys/kernel/hostname 2>/dev/null || uname -n 2>/dev/null || true) | sort -u
    return 0
}

# nyx_refuse_list_files [TREE]: the private list files that will be read (they need not exist, unless named).
nyx_refuse_list_files() {
    local n h
    if [[ -n "${NYX_BAKE_REFUSE_FILE:-}" ]]; then printf '%s\n' "${NYX_BAKE_REFUSE_FILE}"; return 0; fi
    while IFS= read -r n; do
        h="$(getent passwd "${n}" 2>/dev/null | cut -d: -f6 || true)"
        if [[ -n "${h}" ]]; then printf '%s\n' "${h%/}/.config/nyxus/bake-refuse.list"; fi
    done < <(nyx_refuse_accounts "$@") | sort -u
    return 0
}

# nyx_refuse_words [TREE]: one listed word per line. Returns 1, with the reason on stderr, when the list cannot be
# trusted: a named file that is not readable, or a line that is not a plain word.
nyx_refuse_words() {
    local f w n bad=0 lines
    if [[ -n "${NYX_BAKE_REFUSE_FILE:-}" && ! -r "${NYX_BAKE_REFUSE_FILE}" ]]; then
        printf 'bake-refuse: NYX_BAKE_REFUSE_FILE names %s, which cannot be read\n' "${NYX_BAKE_REFUSE_FILE}" >&2
        return 1
    fi
    lines="$(
        while IFS= read -r f; do
            [[ -r "${f}" ]] || continue
            n=0
            while IFS= read -r w || [[ -n "${w}" ]]; do
                n=$((n + 1))
                w="${w%%#*}"; w="${w#"${w%%[![:space:]]*}"}"; w="${w%"${w##*[![:space:]]}"}"
                [[ -n "${w}" ]] || continue
                if nyx_refuse_valid_number "${w}" || nyx_refuse_valid_word "${w}"; then printf 'W\t%s\n' "${w}"
                else printf 'E\t%s line %d is not a plain word, phrase or decimal number (letters, digits, space, . _ -; two characters or more)\n' "${f}" "${n}"; fi
            done < "${f}"
        done < <(nyx_refuse_list_files "$@")
        # NYX_PERSONAL_WORDS is a regular expression for check-personal.py; here only its plain words are used, and
        # a part that is a pattern is reported instead of being dropped in silence.
        if [[ -n "${NYX_PERSONAL_WORDS:-}" ]]; then
            while IFS= read -r w; do
                [[ -n "${w}" ]] || continue
                if nyx_refuse_valid_number "${w}" || nyx_refuse_valid_word "${w}"; then printf 'W\t%s\n' "${w}"; else printf 'N\t-\n'; fi
            done < <(printf '%s\n' "${NYX_PERSONAL_WORDS}" | tr '|' '\n')
        fi
    )"
    while IFS=$'\t' read -r f w; do
        if [[ "${f}" == E ]]; then printf 'bake-refuse: %s\n' "${w}" >&2; bad=1; fi
        if [[ "${f}" == N ]]; then printf 'bake-refuse: note: a part of NYX_PERSONAL_WORDS is a pattern, not a plain word; this check does not use it\n' >&2; fi
    done <<< "${lines}"
    (( bad == 0 )) || return 1
    printf '%s\n' "${lines}" | sed -n 's/^W\t//p' | sort -u
    return 0
}

# nyx_bake_refuse_summary [TREE]: one line saying how much the scan will look for. Counts only: the bake log is
# the kind of file that gets pasted into a bug report, and the names are the thing being kept out.
nyx_bake_refuse_summary() {
    local a h w
    a="$(nyx_refuse_accounts "$@" 2>/dev/null | grep -c . || true)"
    h="$(nyx_refuse_hosts | grep -c . || true)"
    w="$(nyx_refuse_words "$@" 2>/dev/null | grep -c . || true)"
    printf 'bake-refuse: looking for %s baking account(s), %s host name(s) of this machine, %s entry(ies) of the private list\n' "${a}" "${h}" "${w}"
}

# _nyx_refuse_files ROOT GREP-ARGUMENT...: the files under ROOT that grep names, relative to it, 20 at the most. Links
# are not followed (they would lead out of the staged root). Returns 2 when grep could not read everything.
_nyx_refuse_files() {
    local root="$1" out rc=0; shift
    out="$(LC_ALL=C grep -rl "$@" -- "${root}")" || rc=$?
    if [[ -n "${out}" ]]; then printf '%s\n' "${out}" | sed -n '1,20p' | while IFS= read -r f; do printf '%s\n' "${f#"${root}/"}"; done; fi
    (( rc < 2 )) || return 2
    return 0
}

# nyx_bake_refuse_scan ROOT [TREE]: prints one line per thing found. Returns 0 when the root is clean, 1 when
# something was found, 2 when the scan could not be trusted (see the error cases at the top).
nyx_bake_refuse_scan() {
    local root="${1:?nyx_bake_refuse_scan ROOT}" tree="${2:-${NYX_BAKE_TREE:-}}"
    local accounts homes hosts words numbers plain a h f e hn files target found=0 broken=0 tmp
    root="${root%/}"
    [[ -d "${root}" ]] || { printf 'bake-refuse: %s is not a folder\n' "${root}"; return 2; }
    if ! accounts="$(nyx_refuse_accounts "${tree}")"; then
        printf 'bake-refuse: an account name cannot be searched for, so nothing was checked\n'
        return 2
    fi
    homes="$(nyx_refuse_homes "${tree}")"
    hosts="$(nyx_refuse_hosts)"
    if ! words="$(nyx_refuse_words "${tree}")"; then
        printf 'bake-refuse: the private list cannot be used as it is, so nothing was checked\n'
        return 2
    fi
    if [[ -z "${accounts}" && "${NYX_BAKE_ANONYMOUS:-0}" != 1 ]]; then
        printf 'bake-refuse: could not work out who is baking (no SUDO_USER, the tree belongs to root, no login session), so the account checks would look for nothing. Bake from your own checkout with sudo, name the account in SUDO_USER, or set NYX_BAKE_ANONYMOUS=1 if there really is no person behind this build.\n'
        return 2
    fi

    # 1. the host name
    if [[ -f "${root}/etc/hostname" ]]; then
        hn="$(tr -d '[:space:]' < "${root}/etc/hostname")"; hn="${hn,,}"
        while IFS= read -r h; do
            [[ -n "${h}" ]] || continue
            if [[ "${hn}" == "${h}" ]]; then printf 'etc/hostname is the host name of the machine doing the bake\n'; found=1; fi
        done <<< "${hosts}"
        while IFS= read -r a; do
            [[ -n "${a}" ]] || continue
            e="$(nyx_refuse_ere "${a,,}")"
            if printf '%s\n' "${hn}" | grep -qE "(^|[^a-z0-9])${e}([^a-z0-9]|$)"; then
                printf 'etc/hostname holds the name of a baking account\n'; found=1
            fi
        done <<< "${accounts}"
    fi

    # 2. the account databases and the files that make accounts
    while IFS= read -r a; do
        [[ -n "${a}" ]] || continue
        e="$(nyx_refuse_ere "${a}")"
        for f in passwd shadow group gshadow subuid subgid; do
            [[ -f "${root}/etc/${f}" ]] || continue
            if grep -qE "^${e}:" "${root}/etc/${f}"; then
                printf 'etc/%s has an entry for a baking account\n' "${f}"; found=1
            fi
        done
        for f in group gshadow; do
            [[ -f "${root}/etc/${f}" ]] || continue
            if grep -qE "^[^:]*:[^:]*:[^:]*:([^:]*,)?${e}(,[^:]*)?$" "${root}/etc/${f}"; then
                printf 'etc/%s lists a baking account as a member\n' "${f}"; found=1
            fi
        done
        for f in "${root}"/etc/sysusers.d/*.conf "${root}"/usr/lib/sysusers.d/*.conf; do
            [[ -f "${f}" ]] || continue
            if grep -qE "^[[:space:]]*[ugmr]!?[[:space:]]+${e}([[:space:]]|$)" "${f}"; then
                printf '%s creates or names a baking account\n' "${f#"${root}/"}"; found=1
            fi
        done
        if [[ -d "${root}/etc" ]]; then
            files="$(_nyx_refuse_files "${root}/etc" -IE -e "^[[:space:]]*[Uu]ser[[:space:]]*=[[:space:]]*[\"']?${e}[\"']?[[:space:]]*(#.*)?$")" || broken=1
            while IFS= read -r f; do
                [[ -n "${f}" ]] || continue
                printf 'etc/%s sets a baking account as its user\n' "${f}"; found=1
            done <<< "${files}"
        fi
        if [[ -e "${root}/home/${a}" || -L "${root}/home/${a}" ]]; then printf 'home/<account> exists for a baking account\n'; found=1; fi
    done <<< "${accounts}"

    # 3. the home folder: in any file, compiled ones too (a build path), and as the target of a link
    while IFS= read -r h; do
        [[ -n "${h}" ]] || continue
        e="$(nyx_refuse_ere "${h}")"
        files="$(_nyx_refuse_files "${root}" -aE -e "${e}([^A-Za-z0-9._-]|$)")" || broken=1
        while IFS= read -r f; do
            [[ -n "${f}" ]] || continue
            printf '%s holds a path into the home folder of a baking account\n' "${f}"; found=1
        done <<< "${files}"
        while IFS=$'\t' read -r f target; do
            if [[ "${target}" == "${h}" || "${target}" == "${h}"/* ]]; then
                printf '%s is a link into the home folder of a baking account\n' "${f}"; found=1
            fi
        done < <(find "${root}" -type l -printf '%P\t%l\n')
    done <<< "${homes}"

    # 4. the private list, anywhere in a text file
    plain="$(while IFS= read -r a; do [[ -z "${a}" ]] || nyx_refuse_valid_number "${a}" || printf '%s\n' "${a}"; done <<< "${words}")"
    numbers="$(while IFS= read -r a; do if nyx_refuse_valid_number "${a}"; then a="${a#-}"; printf '%s\\\\?\\.%s|' "${a%.*}" "${a#*.}"; fi; done <<< "${words}")"
    if [[ -n "${numbers}" ]]; then
        files="$(_nyx_refuse_files "${root}" -IE -e "(^|[^0-9.])(${numbers%|})")" || broken=1
        while IFS= read -r f; do
            [[ -n "${f}" ]] || continue
            printf '%s holds a number of the private list\n' "${f}"; found=1
        done <<< "${files}"
    fi
    if [[ -n "${plain}" ]]; then
        if ! tmp="$(mktemp "${TMPDIR:-/tmp}/nyx-bake-refuse.XXXXXX")"; then printf 'bake-refuse: no temporary file\n'; return 2; fi
        printf '%s\n' "${plain}" > "${tmp}"
        files="$(_nyx_refuse_files "${root}" -IiwF -f "${tmp}")" || broken=1
        rm -f "${tmp}"
        while IFS= read -r f; do
            [[ -n "${f}" ]] || continue
            printf '%s holds a word of the private list\n' "${f}"; found=1
        done <<< "${files}"
    fi

    if (( broken )); then
        printf 'bake-refuse: part of the staged root could not be read, so the answer cannot be trusted\n'
        return 2
    fi
    return "${found}"
}
