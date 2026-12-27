#!/usr/bin/env bash
# NYXUS firstboot · the folders of each home (Downloads, Music, Documents …): nothing to do here (T-0157).
#
# This ran `xdg-user-dirs-update --force` for every account. Over a user-dirs.dirs that was there already that makes
# only the folders whose entry changes, so on a fresh install it made Projects and nothing else, and the first sign-in
# pointed the other seven at the bare home. In a home kept from an older install, --force would also have put back the
# places its owner had chosen.
#
# The folders are made at the first sign-in, as the person and in their language: /etc/skel/.config/user-dirs.dirs
# names none, so xdg-user-dirs-update makes them all, and nyxus-session-start puts right an account that lost them.
exit 0
