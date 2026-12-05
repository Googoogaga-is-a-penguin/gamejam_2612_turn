"""Prepare, import, and run the unified TURN project from a source checkout."""

import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from prepare_game import MAIN, OUTPUT, build


def _is_windows_arm64() -> bool:
    if os.name != "nt":
        return False
    arch = (
        os.environ.get("PROCESSOR_ARCHITEW6432")
        or os.environ.get("PROCESSOR_ARCHITECTURE")
        or platform.machine()
    )
    return arch.strip().lower() in {"arm64", "aarch64"}


def find_godot(explicit=None):
    local = Path(os.environ.get("LOCALAPPDATA", Path.home()))
    turn_home = local / "TurnGameJam"
    saved = turn_home / "godot-path.txt"
    configured = explicit or os.environ.get("GODOT_BIN") or os.environ.get("GODOT")
    if configured:
        candidates = [configured]
    else:
        candidates = []
        if os.name == "nt":
            if saved.is_file():
                candidates.append(saved.read_text(encoding="utf-8-sig").strip())
            if _is_windows_arm64():
                candidates.append(turn_home / "Godot-4.7.2" / "Godot_v4.7.2-stable_windows_arm64.exe")
            candidates.append(turn_home / "Godot-4.7.2" / "Godot_v4.7.2-stable_win64.exe")
        candidates.extend(("godot4", "godot"))
        if os.name != "nt":
            candidates.append(Path.home() / ".local" / "bin" / "godot")
        if sys.platform == "darwin":
            candidates.extend(("/Applications/Godot.app", Path.home() / "Applications/Godot.app"))

    for candidate in candidates:
        value = os.path.expandvars(str(candidate)).strip('"')
        if not value:
            continue
        command = shutil.which(value)
        path = Path(command or value).expanduser()
        if path.suffix == ".app":
            path /= "Contents/MacOS/Godot"
        if path.is_file():
            return path.resolve()
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Path to the Godot executable or the macOS Godot.app")
    parser.add_argument("--editor", action="store_true", help="Open the unified Godot editor after import")
    parser.add_argument("--import-only", action="store_true", help="Prepare and import without opening a window")
    parser.add_argument("--cook", action="store_true", help="Force re-cooking all 3D scenes, characters, enemies & audio")
    parser.add_argument("--find-godot", action="store_true", help=argparse.SUPPRESS)
    options, launch_args = parser.parse_known_args()
    godot = find_godot(options.godot)
    if options.find_godot:
        if godot:
            print(json.dumps({"path": str(godot)}))
        return 0
    if not godot:
        parser.error("Godot was not found. Set GODOT_BIN or pass --godot /path/to/Godot.")

    build()
    base = [str(godot), "--path", str(MAIN)]
    result = subprocess.run([*base, "--headless", "--editor", "--import"],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            encoding="utf-8", errors="replace")
    print(result.stdout, end="")
    import_error = result.returncode or any(line.startswith(("SCRIPT ERROR:", "ERROR: Failed to load"))
                                            for line in result.stdout.splitlines())
    if import_error:
        return int(import_error)
    cooked_manifest = OUTPUT / "cooked" / "manifest.json"
    cook_args = [*base, "--headless", "--script", "res://tools/cook_assets.gd", "--", "--no-cooked"]
    if not (options.cook or not cooked_manifest.is_file()):
        cook_args.append("--refresh-rooftop")
    cook_proc = subprocess.run(cook_args)
    if cook_proc.returncode != 0:
        return cook_proc.returncode
    if options.import_only:
        return 0
    if options.editor:
        base.append("--editor")
    return subprocess.run([*base, *launch_args]).returncode


if __name__ == "__main__":
    sys.exit(main())
