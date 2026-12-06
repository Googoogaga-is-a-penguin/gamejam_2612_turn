#!/usr/bin/env bash
# One-command cross-platform packager for TURN (Linux, Windows x86_64 + ARM64, macOS).
# Mirrors ./start.sh so exported binaries launch directly into the "How Much" intro video and main menu.
set -euo pipefail
cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")"

PYTHON="$(command -v python3 || command -v python)"
exec "$PYTHON" -X utf8 main/tools/package_game.py "$@"
