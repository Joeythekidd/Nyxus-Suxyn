#!/bin/sh
# The shell ships a copy of opt/nyxus/nyxus_agenda.py (quickshell/nyxus_agenda.py) so Calendar
# works on machines without /opt/nyxus. There must be ONE implementation: this fails if they differ.
# Fix with:  cp opt/nyxus/nyxus_agenda.py quickshell/nyxus_agenda.py
cd "$(dirname "$0")/.." || exit 2
if cmp -s opt/nyxus/nyxus_agenda.py quickshell/nyxus_agenda.py; then
  echo "agenda copies in sync"
else
  echo "quickshell/nyxus_agenda.py differs from opt/nyxus/nyxus_agenda.py (canonical)" >&2
  exit 1
fi
