#!/bin/bash
# pixel-lint.sh [ROOT] — the device-pixel guard (Q-042). Fails (exit 1) on:
#   non-integer geometry or stroke widths · layer.enabled / ShaderEffectSource without Theme.texSize ·
#   Inter Display under 20 px (and Inter at 20 px or over) · Text without the shell text pipeline ·
#   a hex colour outside the token module · anything that can rest under a scale transform other than 1.
# Exemptions live in the source as `// pixel-lint: <code> — <reason>` and are all printed. See tools/pixel_lint.py.
# Env: PIXEL_LINT_MAX=N hits shown per kind (default 40) · PIXEL_LINT_ALL=1 show all · PIXEL_LINT_EXEMPT=0 hide the exemption list
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="${1:-$HERE/..}"
exec python3 -I "$HERE/pixel_lint.py" "$ROOT"
