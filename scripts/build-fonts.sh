#!/usr/bin/env bash
# Thin wrapper around scripts/build-fonts.py (canonical IBM Plex Sans pipeline).
set -euo pipefail

SG_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=scripts/lib-python.sh
. "$SG_ROOT/scripts/lib-python.sh"
sg_resolve_python || { echo "build-fonts: no working python3 — set SG_PYTHON" >&2; exit 1; }

exec "$SG_PY" "$SG_ROOT/scripts/build-fonts.py" "$@"
