#!/usr/bin/env python3
# NYXUS · Suxyn — welcome-note RETIRED (WIP-36 / 2026-08-05)
#
# The old security-build terminal poem is gone. First-run setup is the GTK
# wizard (`nyxus-welcome`). This stub only stamps the done marker so any
# leftover caller exits quietly.
from pathlib import Path
import os
marker = Path(os.environ.get("HOME", "/tmp")) / ".config/nyxus/welcome-note.done"
marker.parent.mkdir(parents=True, exist_ok=True)
marker.write_text("retired\n")
raise SystemExit(0)
