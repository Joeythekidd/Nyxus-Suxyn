#!/bin/sh
# mk-discart.sh — regenerate SetDiscArt.js from st/ (redrawn st-icons) and house/ (NYXUS-Dark discs).
# The exact command that reproduces the committed SetDiscArt.js byte for byte (checked 2026-11-28, lane 1).
# DRAWN must match SetIcons.js DRAWN; house.list is the NYXUS-Dark disc list. Output: ./SetDiscArt.js
# Then copy SetDiscArt.js into the lane 1 worktree (it is GENERATED: never edit it by hand).
cd "$(dirname "$0")" || exit 1
# every drawn disc in st/ (the first 15 since 2026-11-27; the 17 *-symbolic / st-netusage discs added 2026-11-28,
# lane 1 round 2, so each of those names has the SAME drawing as a disc and as a small glyph)
DRAWN="accessibility,airplane-mode,applications-all,computer-laptop,go-home,network-vpn,network-wired-disconnected,network-wireless,network-wireless-encrypted,nyxus-netusage,preferences-system-bluetooth,st-scale,system-lock-screen,view-refresh,weather-clear-night,dialog-password-symbolic,document-open-symbolic,document-open-with-symbolic,edit-paste-symbolic,folder-documents-symbolic,folder-download-symbolic,folder-pictures-symbolic,folder-projects-symbolic,list-add-symbolic,st-netusage-a,st-netusage-b,st-netusage-c,system-file-manager-symbolic,user-desktop-symbolic,user-home-symbolic,utilities-terminal-symbolic,view-pin-symbolic"
python3 -I mk-discart.py st house "$DRAWN" "$(paste -sd, house.list)" "${1:-SetDiscArt.js}"
