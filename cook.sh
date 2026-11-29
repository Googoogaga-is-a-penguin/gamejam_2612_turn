#!/usr/bin/env bash
# One-command offline asset cooking pipeline for TURN.
# Run this after modifying any scene, character, enemy, or audio in main/content/.
set -euo pipefail
cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")"

PYTHON="$(command -v python3 || command -v python)"
exec "$PYTHON" -X utf8 main/tools/cook_all.py "$@"
