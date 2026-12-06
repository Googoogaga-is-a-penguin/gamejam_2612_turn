"""One-command asset cooking pipeline for TURN.

Rebuilds main/runtime/ from the latest main/content/ sources, runs Godot's
headless resource importer, and cooks all 3D scenes, characters (Vesper +
BladeProxy), enemies, and synthesized audio banks into main/runtime/cooked/.

Whenever characters, enemies, scenes, or audio in main/content/ are modified,
run this single command so the game immediately uses the latest cooked builds:

    python3 main/tools/cook_all.py
"""

import argparse
import json
from pathlib import Path
import subprocess
import sys
import time

from prepare_game import MAIN, OUTPUT, build
from run_turn import find_godot


def cook(godot_path=None, skip_import=False) -> int:
    t0 = time.perf_counter()
    godot = find_godot(godot_path)
    if not godot:
        print(
            "ERROR: Godot executable not found. Set GODOT_BIN / GODOT or pass --godot /path/to/godot.",
            file=sys.stderr,
        )
        return 1

    print("[cook_all] Step 1/3: Preparing unified runtime scripts & assets...")
    build()

    base = [str(godot), "--headless", "--path", str(MAIN)]

    if not skip_import:
        print("[cook_all] Step 2/3: Importing resources & updating class cache...")
        imp = subprocess.run(
            [*base, "--editor", "--import"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            encoding="utf-8",
            errors="replace",
        )
        if imp.returncode != 0:
            print(imp.stdout, file=sys.stderr)
            print(f"[cook_all] Import failed with exit code {imp.returncode}", file=sys.stderr)
            return imp.returncode

    print("[cook_all] Step 3/3: Cooking 3D scenes, characters, enemies & audio banks...")
    proc = subprocess.run(
        [*base, "--script", "res://tools/cook_assets.gd", "--", "--no-cooked"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        errors="replace",
    )
    for line in proc.stdout.splitlines():
        if line.startswith(("[cook]", "SCRIPT ERROR:", "ERROR:")):
            print(line)

    if proc.returncode != 0:
        print(f"[cook_all] Cooking failed with exit code {proc.returncode}", file=sys.stderr)
        return proc.returncode

    manifest_path = OUTPUT / "cooked" / "manifest.json"
    if not manifest_path.is_file():
        print(f"[cook_all] Missing cooked manifest: {manifest_path}", file=sys.stderr)
        return 1

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    failed = []
    for section in ("audio", "characters", "enemies", "scenes", "rooftop"):
        for name, info in manifest.get(section, {}).items():
            if not info.get("ok", False):
                failed.append(f"{section}/{name}")
    for key in ("death_fracture", "rig_caches", "shaders"):
        if key in manifest and not manifest[key].get("ok", False):
            failed.append(key)
    if failed:
        print(f"[cook_all] Some assets failed to cook: {', '.join(failed)}", file=sys.stderr)
        return 1

    elapsed = time.perf_counter() - t0
    print(
        f"[cook_all] SUCCESS in {elapsed:.1f}s — cooked "
        f"{len(manifest.get('audio', {}))} audio banks, "
        f"{len(manifest.get('characters', {}))} character(s), "
        f"{len(manifest.get('enemies', {}))} enemies, "
        f"{len(manifest.get('scenes', {}))} level scenes, "
        f"{len(manifest.get('rooftop', {}))} rooftop packs."
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Path to the Godot 4.7.2 executable")
    parser.add_argument(
        "--skip-import",
        action="store_true",
        help="Skip the Godot --editor --import step if no new raw assets were added",
    )
    args = parser.parse_args()
    return cook(godot_path=args.godot, skip_import=args.skip_import)


if __name__ == "__main__":
    sys.exit(main())
