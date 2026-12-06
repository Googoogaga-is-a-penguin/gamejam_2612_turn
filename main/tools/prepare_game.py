"""Prepare the independently authored TURN scenes for a single Godot project."""

from pathlib import Path
import json
import re

from encounter_roster import AUDIO_EXTENSIONS, adapt_duelist, adapt_host, adapt_wheel, adapters, dependencies, design_path, pack_designs

MAIN = Path(__file__).resolve().parents[1]
REPO = MAIN.parent
OUTPUT = MAIN / "runtime"
ENEMIES = MAIN / "content/enemies"
AUDIO = MAIN / "content/audio"
VESPER = MAIN / "content/characters/vesper"
VESPER_RUNTIME = Path("characters/vesper/design")
MODULES = {
    "act": ("main/content/levels/actdemo", "Act"),
    "cargo": ("main/content/levels/cargo_hold2", "Cargo"),
    "galleria": ("main/content/levels/galleria", "Galleria"),
    "shadow_chamber": ("main/content/levels/shadow_chamber", "Fold"),
    "room_shared": ("main/content/levels/shared", "Room"),
}
ROOM_LEVELS = ("warehouse", "panopticon", "hangar", "space_hull", "rooftop_parkour", "city_street", "roof_entry")
ROOM_AUTOLOADS = {
    "P": "src/core/params.gd",
    "B": "src/core/binds.gd",
    "Fx": "src/fx/vfx.gd",
    "Snd": "src/audio/audio.gd",
}
TEXT = {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}
ASSETS = {".ttf", ".otf", ".wav", ".ogg", ".png", ".jpg", ".webp", ".svg", ".obj", ".glb", ".json"}
FOLDERS = ("src", "assets", "gfx", "scripts", "shaders")
ENEMY_PACKAGES = {
    "encounter_unit.gd": "shared",
    "arc_encounter.gd": "mobs/arc_sentinel",
    "duelist_encounter.gd": "mobs/mech_duelist",
    "wheel_encounter.gd": "mobs/wheel_sentry",
    "shard_encounter.gd": "mobs/shard_phantom",
    "enemy_phase_boss.gd": "bosses/phase_boss",
    "leviathan_encounter.gd": "bosses/leviathan",
    "enemy_base.gd": "shared",
    "enemy_mob.gd": "mobs",
    "basic_enemy.gd": "mobs",
    "enemy_archer.gd": "mobs",
    "archer_enemy.gd": "mobs",
    "phase_enemy.gd": "mobs",
    "enemy_boss.gd": "bosses",
}
PLAYER_FILES = {"camera.gd", "player.gd"}
SHARED_LEVEL_ROOT = REPO / "main/content/levels/shared"
SHARED_PLAYER_FILES = (
    "src/game/player.gd",
    "src/game/intercept.gd",
    "src/game/camera.gd",
    "src/core/params.gd",
    "src/core/binds.gd",
)
RESOURCE_PATH = re.compile(r'''(?<=["'])res://([^"'\s]+)(?=["'])''')
CLASS = re.compile(r"(?m)^class_name\s+(\w+)")
AUTOLOADS = re.compile(r'(?m)^(\w+)="\*res://([^"]+)"')
TOKEN = re.compile(r'#[^\n]*|""".*?"""|' + "'''.*?'''" +
                   r'|"(?:\\.|[^"\\])*"|' + r"'(?:\\.|[^'\\])*'|\b[A-Za-z_]\w*\b",
                   re.DOTALL)


def source_files(root, entry=None):
    paths = {root / entry} if entry is not None else set()
    if (root / "main.tscn").is_file():
        paths.add(root / "main.tscn")
    for subdir in FOLDERS:
        paths.update(path for path in (root / subdir).rglob("*") if
                     path.is_file() and path.suffix.lower() in TEXT | ASSETS)
    pending = list(paths)
    for path in pending:
        if path.suffix in TEXT:
            text = path.read_text(encoding="utf-8-sig")
            for relative in re.findall(r'res://([^"\s]+\.(?:tscn|tres|gd))(?=")', text):
                candidate = root / relative
                if candidate.is_file() and candidate not in paths:
                    paths.add(candidate)
                    pending.append(candidate)
    yield from sorted(paths)


def content_path(episode, relative):
    """Keep each original implementation in its own folder within its category."""
    parts = relative.parts
    name = relative.name
    if parts[:2] == ("assets", "fonts"):
        if relative.suffix in {".ttf", ".otf"}:
            return Path("fonts/shared") / name
        return Path("fonts") / episode / name
    if parts[0] in {"gfx", "shaders"}:
        return Path("shaders") / episode / Path(*parts[1:])
    if relative.suffix.lower() in {".wav", ".ogg"}:
        return Path("audio") / episode / Path(*parts[1:])
    if parts[0] == "assets":
        return Path("media") / episode / Path(*parts[1:])
    if parts[0] != "src" or len(parts) == 2:
        return Path("levels") / episode / name

    folder = parts[1]
    remainder = Path(*parts[2:])
    if name in ENEMY_PACKAGES:
        return Path("enemies") / ENEMY_PACKAGES[name] / "encounters" / episode / remainder
    if folder == "fx" or name == "phase_fx.gd":
        return Path("vfx") / episode / remainder
    if folder == "ui" or name in {"hud.gd", "fp_mask.gd"}:
        return Path("ui") / episode / remainder
    if folder == "audio":
        return Path("audio") / episode / remainder
    if folder == "vesper":
        return Path("characters/vesper") / episode / remainder
    if folder == "game" and name in PLAYER_FILES:
        return Path("characters/player") / episode / remainder
    if folder == "core" or (folder == "game" and name != "level.gd"):
        return Path("systems") / episode / folder / remainder
    if folder == "game":
        return Path("levels") / episode / remainder
    return Path("levels") / episode / folder / remainder


def relocate_resources(text, episode, relative, destinations):
    def relocate(match):
        original = match[1]
        if original == "src/game/hud.gd" and relative.as_posix() == "src/main.gd":
            return "res://ui/hud/combat_hud.gd"
        if original.startswith("team/vesper/"):
            return "res://runtime/" + (VESPER_RUNTIME / original.removeprefix("team/vesper/")).as_posix()
        if original.startswith("team/"):
            design, path = original.removeprefix("team/").split("/", 1)
            return "res://runtime/" + design_path(design, path).as_posix()
        destination = destinations.get(original)
        if destination is None and original.startswith("content/levels/"):
            destination = destinations.get(original.removeprefix("content/levels/"))
        if destination is not None:
            return "res://runtime/" + destination.as_posix()
        if original == "content/levels/city_street/src/arena/street_set.gd":
            return "res://runtime/" + content_path("city_street", Path("src/arena/street_set.gd")).as_posix()
        if original.startswith("rooftop_parkour/"):
            local = Path(original.removeprefix("rooftop_parkour/"))
            if (MAIN / "content/levels/rooftop_parkour" / local).is_file():
                return "res://runtime/" + content_path("rooftop_parkour", local).as_posix()
        if original.startswith(("core/", "ui/", "assets/")) and (MAIN / original).is_file():
            # Shared project files resolve at the root after checking the module's own assets.
            return "res://" + original
        # The map builders select a shader at runtime from these directories.
        if original.endswith("/") and original.startswith("gfx/"):
            generated = content_path(episode, Path(original) / "_")
            return "res://runtime/" + generated.parent.as_posix() + "/"
        if original.endswith("/") and original.startswith("content/levels/"):
            stripped = Path(original.removeprefix("content/levels/"))
            first, *rest = stripped.parts
            generated = content_path(first, Path(*rest) / "_")
            return "res://runtime/" + generated.parent.as_posix() + "/"
        raise ValueError(f"Unresolved resource in {episode}/{relative}: {original}")

    text = RESOURCE_PATH.sub(relocate, text)
    if relative.suffix == ".gd":
        import posixpath
        rel_dir = relative.parent.as_posix()
        def relocate_rel_preload(m):
            quote, rel_target = m[1], m[2]
            joined = posixpath.normpath(posixpath.join(rel_dir, rel_target))
            dest = destinations.get(joined)
            if dest is not None:
                return f'load({quote}res://runtime/{dest.as_posix()}{quote}' if m[0].startswith("load(") else f'preload({quote}res://runtime/{dest.as_posix()}{quote}'
            return m[0]
        text = re.sub(r'(?:preload|load)\((["\'])(\.\.?/[^"\']+)\1', relocate_rel_preload, text)
    return text


def campaign_pause(text, binds):
    # The integrated game handles pause before sending input to the level.
    text = text.replace(
        '\telif event is InputEventKey and event.pressed and not event.echo:\n'
        '\t\tif event.keycode == KEY_ESCAPE:\n\t\t\t_open_pause()\n', "",
    )
    text = text.replace(f'\t\tif {binds}.just("pause"):\n\t\t\t_open_pause()\n', "")
    text, count = re.subn(r"(?m)^func _open_pause\(\) -> void:\n(?:\t[^\n]*\n)+\n\n", "", text)
    assert count == 1 and "_open_pause()" not in text
    if "func _capture_mouse()" in text:
        return text

    # Keep the module's hint and capture flag identical in both click and resume paths.
    capture = re.search(
        r'(?m)^\t\t\tInput.mouse_mode = Input.MOUSE_MODE_CAPTURED\n'
        r'\t\t\t_owns_mouse_capture = true\n\t\t\thud.set_hint\([^\n]*\)\n',
        text,
    )
    assert capture is not None
    capture_body = capture[0].replace("\t\t\t", "\t")
    text = text.replace(capture[0], "\t\t\t_capture_mouse()\n", 1)
    return text.replace(
        "func _menus_open() -> bool:",
        "func _capture_mouse() -> void:\n"
        "\tif not _mouse_capture_enabled or not get_window().has_focus():\n\t\treturn\n"
        + capture_body + "\n\nfunc _menus_open() -> bool:",
        1,
    )


def campaign_hud(text, episode, binds):
    text = re.sub(r'(?m)^\thud\.set_hint\("左键攻击[^\n]*\)\n', '', text)
    text = re.sub(r'(?m)^(\s*)hud\.set_hint\("左键攻击[^\n]*\)', r'\1hud.set_hint("")', text)
    # 残余的「点击…控制视角」文案统一清空（source 里已删，这里兜底）。
    text = text.replace('点击游戏画面控制视角 · Esc 暂停', '')
    text = text.replace('点击游戏画面继续 · Esc 暂停', '')
    text = text.replace('点击画面控制视角', '')
    text = text.replace('hud.set_hint(_level_hint)', 'hud.set_hint("")')
    text, count = re.subn(
        r'(?m)^\tlevel\.on_level_changed = func\([^\n]*\) -> void:\n'
        r'(?:\t{2}[^\n]*\n)*?\t\thud\.set_level\([^\n]*\)\n',
        '\tlevel.on_level_changed = func(_i: int, _name: String, _hint: String) -> void:\n'
        '\t\thud.set_level(TurnSession.active_level_index())\n',
        text, count=1,
    )
    assert count == 1, episode
    text = re.sub(r'(?m)^\t+hud\.show_banner\((?:"第 %d 关"|"CARGO HOLD 02"|level\.arena\[)[^\n]*\n', '', text)
    text = text.replace('\n\t\telse:\n\t\thud.clear_death()', '\n\t\thud.clear_death()')
    text = text.replace('hud.show_banner("第一人称视野黑幕", "你已经就在第一人称画面里 —— 按 V 切第三人称再看", 1.8)',
                        'hud.show_banner("视野遮罩仅用于第三人称", "", 1.4)')
    text = re.sub(r'(?m)^\telif level\.state == "finished" and _last_state != "finished":\n\t\thud\.show_banner\([^\n]*\)\n', '', text)
    clear = '\telif level.state == "clear" and _last_state != "clear":\n'
    assert clear in text, episode
    text = text.replace(clear, clear + '\t\tTurnSession.record_level_clear()\n', 1)
    text = re.sub(r'(?m)^var _block_banner_cd := [^\n]*\n|\t_block_banner_cd = [^\n]*\n', '', text)
    text, count = re.subn(r'(?ms)^\t\t\tif _block_banner_cd <= 0.0:\n.*?(?=^\t\t"\w)',
                          '', text, count=1)
    assert count == 1, episode
    text, count = re.subn(r'(?ms)^\tvar blocking := 0\n.*?^\t\thud\.set_state\(""\)\n',
                          '\thud.set_state("")\n', text, count=1)
    assert count == 1, episode
    hud_enemies = 'level.enemies if level.state == "fight" else []' if episode == "cargo" else "level.enemies"
    text = text.replace('hud.set_markers(level.build_markers())',
                        f'hud.update_threats({hud_enemies}, proj.items, cam.camera, player)')
    if episode == "room_shared":
        marker = '\thud.update_threats(level.enemies, proj.items, cam.camera, player)\n'
        text = text.replace(marker, marker + f'\thud.set_room_key({binds}.event_text("next_level") if level.can_advance() else "")\n', 1)
    text = text.replace('hud.set_state("弹反成功！")', 'hud.flash_reflect()')
    text = text.replace('\n\t\t"counter":\n\t\t\thud.set_state("它补射了一箭拦截！")', '')
    text = text.replace('\t\t"phase_immune":\n', '\t\t"phase_immune":\n\t\t\thud.flash_immune()\n')
    return text


def manual_retry(text, params):
    delay = f'{params}.getf("rules.death_delay")'
    text = re.sub(r'\telif state == "dead" and state_t > ' + re.escape(delay) + r':\n\t\tstart_level\(0\)\n', '', text)
    return re.sub(r'(\t\t"dead":\n)\t\t\tif state_t > ' + re.escape(delay) + r':\n\t\t\t\tstart_level\([^\n]*\)\n',
                  r'\1\t\t\tpass\n', text)



def inject_cooked_hooks(text, episode, relative):
    rel = relative.as_posix()
    # 1) Pre-cooked audio waveform banks (skips 4.4s GDScript synth & loading screen block)
    if rel == "src/audio/audio.gd":
        needle = "func _start_prewarm() -> void:\n"
        if needle in text and "TurnCookedAssets.load_audio_bank" not in text:
            if "func _normalize_bank_worker" in text:
                inject = (
                    f'\tvar _cooked_waves := TurnCookedAssets.load_audio_bank("{episode}")\n'
                    f'\tif not _cooked_waves.is_empty():\n'
                    f'\t\t_cache = _cooked_waves\n'
                    f'\t\t_prewarm_thread = Thread.new()\n'
                    f'\t\t_prewarm_thread.start(_normalize_bank_worker.bind(_cache.duplicate()))\n'
                    f'\t\treturn\n'
                )
            else:
                inject = (
                    f'\tvar _cooked_waves := TurnCookedAssets.load_audio_bank("{episode}")\n'
                    f'\tif not _cooked_waves.is_empty():\n'
                    f'\t\t_cache = _cooked_waves\n'
                    f'\t\treturn\n'
                )
            text = text.replace(needle, needle + inject, 1)

    # 2) Pre-cooked & pre-batched 3D level arenas
    arena_hooks = {
        ("cargo", "src/cargo_hold2/arena.gd"): (
            "static func build() -> Dictionary:\n",
            '\tvar _cooked := TurnCookedAssets.load_arena("cargo_hold_02")\n'
            '\tif _cooked.get("printer", {}).has("exit_shutter"):\n'
            '\t\treturn _cooked\n',
        ),
        ("galleria", "src/encounter/arena.gd"): (
            "static func build(height_test := false) -> Dictionary:\n",
            '\tvar _cooked := TurnCookedAssets.load_arena("galleria_height_test" if height_test else "galleria")\n'
            '\tif not _cooked.is_empty():\n'
            '\t\treturn _cooked\n',
        ),
        ("city", "src/encounter/arena.gd"): (
            "static func build() -> Dictionary:\n",
            '\tvar _cooked := TurnCookedAssets.load_arena("neon_district")\n'
            '\tif not _cooked.is_empty():\n'
            '\t\treturn _cooked\n',
        ),
        ("act", "src/arena/arena.gd"): (
            "static func build(kind: String, origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cid := "neon_alley" if kind == "alley" else ("rain_plaza" if kind == "plaza" else "")\n'
            '\t\tif not _cid.is_empty():\n'
            '\t\t\tvar _cooked := TurnCookedAssets.load_arena(_cid)\n'
            '\t\t\tif not _cooked.is_empty():\n'
            '\t\t\t\treturn _cooked\n',
        ),
        ("shadow_chamber", "src/arena/arena.gd"): (
            "static func build(kind: String, origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx() and kind == "chamber":\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("shadow_chamber")\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\treturn _cooked\n',
        ),
        ("room_shared", "panopticon/src/arena/panopticon_arena.gd"): (
            "static func build(origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("panopticon")\n'
            '\t\tif _cooked.get("control", {}).has("warnings"):\n'
            '\t\t\treturn _cooked\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\t_cooked["node"].free()\n',
        ),
        ("room_shared", "warehouse/src/arena/warehouse_arena.gd"): (
            "static func build(origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("black_market_freight_salvage")\n'
            '\t\tif _cooked.get("compact_street_preview", false):\n'
            '\t\t\tFreight.restore_parked_rendering(_cooked)\n'
            '\t\t\treturn _cooked\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\t_cooked["node"].free()\n',
        ),
        ("room_shared", "ward/src/arena/ward_arena.gd"): (
            "static func build(origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("night_ward")\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\treturn _cooked\n',
        ),
        ("room_shared", "hangar/src/arena/hangar_arena.gd"): (
            "static func build(origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("hangar")\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\treturn _cooked\n',
        ),
        ("room_shared", "space_hull/src/arena/space_hull_arena.gd"): (
            "static func build(origin := Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("space_hull")\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\treturn _cooked\n',
        ),
        ("room_shared", "rooftop_parkour/src/route/route_builder.gd"): (
            "static func build(origin: Vector3 = Vector3.ZERO) -> Dictionary:\n",
            '\tif origin.is_zero_approx():\n'
            '\t\tvar _cooked := TurnCookedAssets.load_arena("rooftop_route")\n'
            '\t\tif _cooked.get("route_geometry_revision") == ROUTE_GEOMETRY_REVISION:\n'
            '\t\t\tif "--rooftop-capture" in TurnSession.level_arguments():\n'
            '\t\t\t\tvar _rn: Node3D = _cooked["node"]\n'
            '\t\t\t\t_rn.tree_entered.connect(func() -> void:\n'
            '\t\t\t\t\tvar _cs := _rn.get_tree().current_scene\n'
            '\t\t\t\t\tif _cs != null:\n'
            '\t\t\t\t\t\t_cs.set_meta(&"skip_shader_warmup", true), CONNECT_ONE_SHOT)\n'
            '\t\t\treturn _cooked\n'
            '\t\tif not _cooked.is_empty():\n'
            '\t\t\t_cooked["node"].free()\n',
        ),
    }
    for module, owner, script in [
        ("city_street", "room_shared", "city_street/src/arena/street_arena.gd"),
        ("roof_entry", "room_shared", "roof_entry/src/arena/roof_arena.gd"),
        ("antenna_plaza", "shadow_chamber", "src/arena/antenna_arena.gd"),
    ]:
        signature = "static func build() -> Dictionary:" if module == "antenna_plaza" else (
            "static func build(_origin := Vector3.ZERO) -> Dictionary:"
        )
        line_end = chr(10)
        indent = chr(9)
        accept_cooked = 'if not _cooked.is_empty()'
        discard_old = ()
        if module in ("city_street", "roof_entry", "antenna_plaza"):
            marker = {"city_street": "response_gate", "roof_entry": "stable_rooftop_lights",
                      "antenna_plaza": "stable_rooftop_surface"}[module]
            fixture_buttons = ' and _cooked.get("fixture_buttons", false)' if module != "antenna_plaza" else ""
            accept_cooked = f'if _cooked.has("{marker}"){fixture_buttons}'
            discard_old = (indent + 'if not _cooked.is_empty():', indent * 2 + '_cooked["node"].free()')
        if module == "roof_entry":
            accept_cooked += ' and _cooked.get("route_geometry_revision") == Route.ROUTE_GEOMETRY_REVISION'
        restore_visuals = ()
        if module == "antenna_plaza":
            restore_visuals = (indent * 2 + 'Central.restore_antenna_cloud_textures(_cooked["node"])',)
        arena_hooks[owner, script] = (
            signature + line_end,
            line_end.join((
                indent + f'var _cooked := TurnCookedAssets.load_arena("{module}")',
                indent + accept_cooked + ":",
                *restore_visuals,
                indent * 2 + 'return _cooked',
                *discard_old,
                '',
            )),
        )
    hook = arena_hooks.get((episode, rel))
    if hook is not None:
        needle, inject = hook
        if needle in text and "TurnCookedAssets.load_arena" not in text:
            text = text.replace(needle, needle + inject, 1)

    # 3) Rooftop Parkour Tier 1 cooked assets & Tier 2 runtime local cache hooks
    if episode == "room_shared":
        if rel == "rooftop_parkour/src/vehicles/vehicle_textures.gd":
            needle = "static func get_texture_set(kind: String) -> Dictionary:\n\tif _cache.has(kind):\n\t\treturn _cache[kind]\n"
            if needle in text and "TurnCookedAssets.load_bundle_data" not in text:
                inject = (
                    '\tvar _cb := TurnCookedAssets.load_bundle_data("rooftop/vehicle_textures.res")\n'
                    '\tvar _csets: Variant = _cb.get("sets", {})\n'
                    '\tif _csets is Dictionary and (_csets as Dictionary).has(kind):\n'
                    '\t\tvar _src: Dictionary = _csets[kind]\n'
                    '\t\tvar _out := {}\n'
                    '\t\tfor _slot in ["albedo", "normal", "roughness"]:\n'
                    '\t\t\tvar _im: Variant = _src.get(_slot)\n'
                    '\t\t\tif _im is Image:\n'
                    '\t\t\t\t_out[_slot] = ImageTexture.create_from_image(_im as Image)\n'
                    '\t\tif _out.size() == 3:\n'
                    '\t\t\t_cache[kind] = _out\n'
                    '\t\t\treturn _out\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/vehicles/truck/truck.gd":
            needle = "func _ready() -> void:\n"
            if needle in text and "TurnCookedAssets.instantiate_cooked_subtree" not in text:
                inject = (
                    '\tif TurnCookedAssets.enabled():\n'
                    '\t\tvar _scn_p := TurnCookedAssets.bundle_path("rooftop/vehicle_truck.scn")\n'
                    '\t\tvar _meta_p := TurnCookedAssets.bundle_path("rooftop/vehicle_truck_meta.res")\n'
                    '\t\tif ResourceLoader.exists(_scn_p) and ResourceLoader.exists(_meta_p):\n'
                    '\t\t\tfor _oc in get_children():\n'
                    '\t\t\t\tremove_child(_oc)\n'
                    '\t\t\t\t_oc.free()\n'
                    '\t\t\tvar _cr := TurnCookedAssets.instantiate_cooked_subtree(_scn_p, _meta_p, self)\n'
                    '\t\t\tif _cr.get("__ok__", false):\n'
                    '\t\t\t\t_built = true\n'
                    '\t\t\t\tset_engine(engine_power)\n'
                    '\t\t\t\tset_lod(0)\n'
                    '\t\t\t\treturn\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/vehicles/police/police.gd":
            needle = "func _ready() -> void:\n"
            if needle in text and "TurnCookedAssets.instantiate_cooked_subtree" not in text:
                inject = (
                    '\tif TurnCookedAssets.enabled():\n'
                    '\t\tvar _scn_p := TurnCookedAssets.bundle_path("rooftop/vehicle_police.scn")\n'
                    '\t\tvar _meta_p := TurnCookedAssets.bundle_path("rooftop/vehicle_police_meta.res")\n'
                    '\t\tif ResourceLoader.exists(_scn_p) and ResourceLoader.exists(_meta_p):\n'
                    '\t\t\tfor _oc in get_children():\n'
                    '\t\t\t\tremove_child(_oc)\n'
                    '\t\t\t\t_oc.free()\n'
                    '\t\t\tvar _cr := TurnCookedAssets.instantiate_cooked_subtree(_scn_p, _meta_p, self)\n'
                    '\t\t\tif _cr.get("__ok__", false):\n'
                    '\t\t\t\tif _engine < 0.0:\n'
                    '\t\t\t\t\t_engine = engine_power\n'
                    '\t\t\t\t_built = true\n'
                    '\t\t\t\tset_lod(_lod)\n'
                    '\t\t\t\tset_engine(_engine)\n'
                    '\t\t\t\tset_alert_color(alert_color)\n'
                    '\t\t\t\tset_alert(alert_on)\n'
                    '\t\t\t\treturn\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/vehicles/sedan/sedan.gd":
            needle = "func _ready() -> void:\n"
            if needle in text and "TurnCookedAssets.instantiate_cooked_subtree" not in text:
                inject = (
                    '\tif TurnCookedAssets.enabled():\n'
                    '\t\tvar _scn_p := TurnCookedAssets.bundle_path("rooftop/vehicle_sedan.scn")\n'
                    '\t\tvar _meta_p := TurnCookedAssets.bundle_path("rooftop/vehicle_sedan_meta.res")\n'
                    '\t\tif ResourceLoader.exists(_scn_p) and ResourceLoader.exists(_meta_p):\n'
                    '\t\t\tfor _oc in get_children():\n'
                    '\t\t\t\tremove_child(_oc)\n'
                    '\t\t\t\t_oc.free()\n'
                    '\t\t\tvar _cr := TurnCookedAssets.instantiate_cooked_subtree(_scn_p, _meta_p, self)\n'
                    '\t\t\tif _cr.get("__ok__", false):\n'
                    '\t\t\t\tdeck = get_node_or_null("Deck") as Marker3D\n'
                    '\t\t\t\tflames_root = get_node_or_null("Flames") as Node3D\n'
                    '\t\t\t\tif _hover_light != null and _cr.get("hover_spot") != null:\n'
                    '\t\t\t\t\t_hover_light.set_meta("spot", _cr["hover_spot"])\n'
                    '\t\t\t\tif not _engine_set:\n'
                    '\t\t\t\t\t_power = engine_start\n'
                    '\t\t\t\t\t_target_power = engine_start\n'
                    '\t\t\t\tset_lod(_lod)\n'
                    '\t\t\t\tif deck != null:\n'
                    '\t\t\t\t\tdeck.position = Vector3.ZERO\n'
                    '\t\t\t\t_built = true\n'
                    '\t\t\t\t_update_flames(0.0)\n'
                    '\t\t\t\treturn\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/vehicles/luxury/luxury.gd":
            needle = "func _build() -> void:\n\tif _built:\n\t\treturn\n\t_built = true\n"
            if needle in text and "TurnCookedAssets.instantiate_cooked_subtree" not in text:
                inject = (
                    '\t_dir = get_script().resource_path.get_base_dir()\n'
                    '\t_engine = clampf(engine_power, 0.0, 1.0)\n'
                    '\tif TurnCookedAssets.enabled():\n'
                    '\t\tvar _scn_p := TurnCookedAssets.bundle_path("rooftop/vehicle_luxury.scn")\n'
                    '\t\tvar _meta_p := TurnCookedAssets.bundle_path("rooftop/vehicle_luxury_meta.res")\n'
                    '\t\tif ResourceLoader.exists(_scn_p) and ResourceLoader.exists(_meta_p):\n'
                    '\t\t\tfor _oc in get_children():\n'
                    '\t\t\t\tremove_child(_oc)\n'
                    '\t\t\t\t_oc.free()\n'
                    '\t\t\tvar _cr := TurnCookedAssets.instantiate_cooked_subtree(_scn_p, _meta_p, self)\n'
                    '\t\t\tif _cr.get("__ok__", false):\n'
                    '\t\t\t\tset_engine(_engine)\n'
                    '\t\t\t\tset_lod(_lod)\n'
                    '\t\t\t\treturn\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/city/city_materials.gd":
            old_block = (
                "\t_gen_concrete()\n"
                "\t_gen_metal()\n"
                "\t_gen_roof()\n"
                "\t_gen_glass()\n"
            )
            if old_block in text and "_try_load_cooked_city_textures" not in text:
                helper = (
                    "static func _try_load_cooked_city_textures() -> bool:\n"
                    '\tvar _cb := TurnCookedAssets.load_bundle_data("rooftop/city_textures.res")\n'
                    '\tvar _imgs: Variant = _cb.get("images", {})\n'
                    '\tif not (_imgs is Dictionary) or (_imgs as Dictionary).size() < 12:\n'
                    '\t\treturn false\n'
                    '\tfor _k in (_imgs as Dictionary).keys():\n'
                    '\t\tvar _im: Variant = _imgs[_k]\n'
                    '\t\tif _im is Image:\n'
                    '\t\t\t_textures[String(_k)] = ImageTexture.create_from_image(_im as Image)\n'
                    '\treturn _textures.has("concrete_a")\n\n\n'
                )
                text = text.replace("static func build() -> Dictionary:\n", helper + "static func build() -> Dictionary:\n", 1)
                text = text.replace(
                    "\t_gen_concrete()\n\t_gen_metal()\n\t_gen_roof()\n\t_gen_glass()\n",
                    "\tif not _try_load_cooked_city_textures():\n\t\t_gen_concrete()\n\t\t_gen_metal()\n\t\t_gen_roof()\n\t\t_gen_glass()\n",
                    1,
                )
                text = text.replace(
                    "\tif not _textures.has(\"concrete_a\"):\n\t\t_gen_concrete()\n\t\t_gen_metal()\n\t\t_gen_roof()\n\t\t_gen_glass()\n",
                    "\tif not _textures.has(\"concrete_a\") and not _try_load_cooked_city_textures():\n\t\t_gen_concrete()\n\t\t_gen_metal()\n\t\t_gen_roof()\n\t\t_gen_glass()\n",
                    1,
                )
        elif rel == "rooftop_parkour/src/city/city_media.gd":
            needle = "static func _build_screen_atlas() -> Texture2D:\n\tif _screen_atlas_cache != null:\n\t\treturn _screen_atlas_cache\n"
            if needle in text and "city_screen_atlas.res" not in text:
                inject = (
                    '\tvar _cb := TurnCookedAssets.load_bundle_data("rooftop/city_screen_atlas.res")\n'
                    '\tvar _im: Variant = _cb.get("image")\n'
                    '\tif _im is Image and not (_im as Image).is_empty():\n'
                    '\t\t_screen_atlas_cache = ImageTexture.create_from_image(_im as Image)\n'
                    '\t\treturn _screen_atlas_cache\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/city/lower/lower_archetypes.gd":
            needle = "static func _make_templates() -> Dictionary:\n"
            if needle in text and "lower_archetypes.res" not in text:
                inject = (
                    '\tvar _cb := TurnCookedAssets.load_bundle_data("rooftop/lower_archetypes.res")\n'
                    '\tvar _ct: Variant = _cb.get("templates")\n'
                    '\tif _ct is Dictionary and not (_ct as Dictionary).is_empty():\n'
                    '\t\treturn _ct as Dictionary\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/city/city_backdrop.gd":
            needle = "\tvar upper_root := Node3D.new()\n"
            if needle in text and "city_backdrop_no_central.scn" not in text:
                inject = (
                    '\tif not include_central_tower:\n'
                    '\t\tif not include_upper:\n'
                    '\t\t\tvar _lr_only := TurnCookedAssets.instantiate_cooked_scene("rooftop/city_backdrop_lower.scn") as Node3D\n'
                    '\t\t\tif _lr_only != null:\n'
                    '\t\t\t\tvar _ur_empty := Node3D.new()\n'
                    '\t\t\t\t_ur_empty.name = "UpperBackdrop"\n'
                    '\t\t\t\t_ur_empty.visible = false\n'
                    '\t\t\t\tvar _lbands_only: Array = []\n'
                    '\t\t\t\tvar _lcuts_only := [0.0, 250.0, 500.0, 750.0, 1000.0, 1250.0, 1500.0, 1750.0, 2000.0]\n'
                    '\t\t\t\tfor _j in _lcuts_only.size() - 1:\n'
                    '\t\t\t\t\tvar _lmi := _lr_only.get_node_or_null("LowerBand%d" % _j) as MeshInstance3D\n'
                    '\t\t\t\t\tif _lmi != null:\n'
                    '\t\t\t\t\t\tif _lmi.mesh != null and _lmi.mesh.get_surface_count() > 0:\n'
                    '\t\t\t\t\t\t\t_lmi.set_surface_override_material(0, lower_material)\n'
                    '\t\t\t\t\t\t_lbands_only.append({"node": _lmi, "z0": _lcuts_only[_j], "z1": _lcuts_only[_j + 1]})\n'
                    '\t\t\t\treturn {"upper_root": _ur_empty, "upper_bands": [], "lower_root": _lr_only, "lower_bands": _lbands_only}\n'
                    '\t\telse:\n'
                    '\t\t\tvar _cbd := TurnCookedAssets.instantiate_cooked_scene("rooftop/city_backdrop_no_central.scn")\n'
                    '\t\t\tif _cbd != null:\n'
                    '\t\t\t\tvar _ur := _cbd.get_node_or_null("UpperBackdrop") as Node3D\n'
                    '\t\t\t\tvar _lr := _cbd.get_node_or_null("LowerBackdrop") as Node3D\n'
                    '\t\t\t\tif _ur != null and _lr != null:\n'
                    '\t\t\t\t\t_cbd.remove_child(_ur)\n'
                    '\t\t\t\t\t_cbd.remove_child(_lr)\n'
                    '\t\t\t\t\t_cbd.free()\n'
                    '\t\t\t\t\tvar _ubands: Array = []\n'
                    '\t\t\t\t\tvar _ucuts := [3000.0, 3250.0, 3500.0, 3750.0, 4000.0, 4250.0, 4500.0, 4750.0, 5000.0, 5250.0, 5500.0, 5750.0, 6000.0]\n'
                    '\t\t\t\t\tfor _i in _ucuts.size() - 1:\n'
                    '\t\t\t\t\t\tvar _umi := _ur.get_node_or_null("UpperBand%d" % _i) as MeshInstance3D\n'
                    '\t\t\t\t\t\tif _umi != null:\n'
                    '\t\t\t\t\t\t\tif _umi.mesh != null and _umi.mesh.get_surface_count() > 0:\n'
                    '\t\t\t\t\t\t\t\t_umi.set_surface_override_material(0, upper_material)\n'
                    '\t\t\t\t\t\t\tif stream_mask != null:\n'
                    '\t\t\t\t\t\t\t\tvar _bs := _umi.get_node_or_null("BackdropScreens")\n'
                    '\t\t\t\t\t\t\t\tif _bs != null:\n'
                    '\t\t\t\t\t\t\t\t\tfor _sc in _bs.get_children():\n'
                    '\t\t\t\t\t\t\t\t\t\tif _sc is MeshInstance3D and (_sc as MeshInstance3D).material_override is ShaderMaterial:\n'
                    '\t\t\t\t\t\t\t\t\t\t\tvar _sm := ((_sc as MeshInstance3D).material_override as ShaderMaterial).duplicate() as ShaderMaterial\n'
                    '\t\t\t\t\t\t\t\t\t\t\t_sm.set_shader_parameter("use_stream_mask", true)\n'
                    '\t\t\t\t\t\t\t\t\t\t\t_sm.set_shader_parameter("stream_mask", stream_mask)\n'
                    '\t\t\t\t\t\t\t\t\t\t\t(_sc as MeshInstance3D).material_override = _sm\n'
                    '\t\t\t\t\t\t\t_ubands.append({"node": _umi, "z0": _ucuts[_i], "z1": _ucuts[_i + 1]})\n'
                    '\t\t\t\t\tvar _lbands: Array = []\n'
                    '\t\t\t\t\tvar _lcuts := [0.0, 250.0, 500.0, 750.0, 1000.0, 1250.0, 1500.0, 1750.0, 2000.0]\n'
                    '\t\t\t\t\tfor _j in _lcuts.size() - 1:\n'
                    '\t\t\t\t\t\tvar _lmi := _lr.get_node_or_null("LowerBand%d" % _j) as MeshInstance3D\n'
                    '\t\t\t\t\t\tif _lmi != null:\n'
                    '\t\t\t\t\t\t\tif _lmi.mesh != null and _lmi.mesh.get_surface_count() > 0:\n'
                    '\t\t\t\t\t\t\t\t_lmi.set_surface_override_material(0, lower_material)\n'
                    '\t\t\t\t\t\t\t_lbands.append({"node": _lmi, "z0": _lcuts[_j], "z1": _lcuts[_j + 1]})\n'
                    '\t\t\t\t\treturn {"upper_root": _ur, "upper_bands": _ubands, "lower_root": _lr, "lower_bands": _lbands}\n'
                    '\t\t\t\t_cbd.free()\n'
                )
                text = text.replace(needle, inject + needle, 1)
        elif rel == "rooftop_parkour/src/city/far_skyline.gd":
            needle = "static func build() -> MeshInstance3D:\n"
            if needle in text and "city_far_skyline.scn" not in text:
                inject = (
                    '\tvar _cf := TurnCookedAssets.instantiate_cooked_scene("rooftop/city_far_skyline.scn")\n'
                    '\tif _cf is MeshInstance3D:\n'
                    '\t\treturn _cf as MeshInstance3D\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/city/city_landmarks.gd":
            needle = "static func build(material: Material) -> Node3D:\n"
            if needle in text and "city_landmarks.scn" not in text:
                inject = (
                    '\tvar _cl := TurnCookedAssets.instantiate_cooked_scene("rooftop/city_landmarks.scn")\n'
                    '\tif _cl is Node3D:\n'
                    '\t\tvar _lmi := _cl.get_node_or_null("LandmarkMesh") as MeshInstance3D\n'
                    '\t\tif _lmi != null and _lmi.mesh != null and _lmi.mesh.get_surface_count() > 0 and material != null:\n'
                    '\t\t\t_lmi.set_surface_override_material(0, material)\n'
                    '\t\treturn _cl as Node3D\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/central/central.gd":
            old_nrm = (
                "\t_normal_fine = _make_normal_texture(96, 10, 4, 3.0, 1.0, 17)\n"
                "\t_normal_coarse = _make_normal_texture(96, 5, 4, 1.0, 1.0, 91)\n"
            )
            if old_nrm in text and "central_textures.res" not in text:
                new_nrm = (
                    '\tvar _ctex := TurnCookedAssets.load_bundle_data("rooftop/central_textures.res")\n'
                    '\tif _ctex.get("normal_fine") is Image and _ctex.get("normal_coarse") is Image:\n'
                    '\t\t_normal_fine = ImageTexture.create_from_image(_ctex["normal_fine"] as Image)\n'
                    '\t\t_normal_coarse = ImageTexture.create_from_image(_ctex["normal_coarse"] as Image)\n'
                    '\telse:\n'
                    '\t\t_normal_fine = _make_normal_texture(96, 10, 4, 3.0, 1.0, 17)\n'
                    '\t\t_normal_coarse = _make_normal_texture(96, 5, 4, 1.0, 1.0, 91)\n'
                )
                text = text.replace(old_nrm, new_nrm, 1)
            old_vol = "static func _ensure_volumetric_cloud_textures() -> void:\n\tif _vol_shape_tex != null and _vol_detail_tex != null and _vol_weather_tex != null:\n\t\treturn\n"
            if old_vol in text and "vol_shape_slices" not in text:
                new_vol = (
                    '\tvar _cv := TurnCookedAssets.load_bundle_data("rooftop/central_textures.res")\n'
                    '\tvar _ss: Variant = _cv.get("vol_shape_slices")\n'
                    '\tvar _ds: Variant = _cv.get("vol_detail_slices")\n'
                    '\tvar _wi: Variant = _cv.get("vol_weather_img")\n'
                    '\tif _ss is Array and not (_ss as Array).is_empty() and _ds is Array and not (_ds as Array).is_empty() and _wi is Image:\n'
                    '\t\tvar _ss_typed: Array[Image] = []\n'
                    '\t\tfor _im in (_ss as Array):\n'
                    '\t\t\t_ss_typed.append(_im as Image)\n'
                    '\t\tvar _ds_typed: Array[Image] = []\n'
                    '\t\tfor _im2 in (_ds as Array):\n'
                    '\t\t\t_ds_typed.append(_im2 as Image)\n'
                    '\t\t_vol_shape_tex = ImageTexture3D.new()\n'
                    '\t\t_vol_shape_tex.create(_ss_typed[0].get_format(), 48, 24, 48, false, _ss_typed)\n'
                    '\t\t_vol_detail_tex = ImageTexture3D.new()\n'
                    '\t\t_vol_detail_tex.create(_ds_typed[0].get_format(), 32, 24, 32, false, _ds_typed)\n'
                    '\t\t_vol_weather_tex = ImageTexture.create_from_image(_wi as Image)\n'
                    '\t\treturn\n'
                )
                text = text.replace(old_vol, old_vol + new_vol, 1)
        elif rel == "rooftop_parkour/src/central/antenna_deck.gd":
            needle = "static func build() -> Dictionary:\n"
            if needle in text and "central_deck.scn" not in text:
                inject = (
                    '\tvar _cd := TurnCookedAssets.load_cooked_dict("rooftop/central_deck.scn", "rooftop/central_deck_meta.res")\n'
                    '\tif not _cd.is_empty():\n'
                    '\t\treturn _cd\n'
                )
                text = text.replace(needle, needle + inject, 1)
        elif rel == "rooftop_parkour/src/billboards/poster_atlas.gd":
            needle = "\tvar is_sw := RenderingServer.get_video_adapter_name().to_lower().find(\"llvmpipe\") >= 0\n\tvar vp_scale := 0.25 if is_sw else 1.0\n"
            if needle in text and "load_local_image_texture" not in text:
                inject_hit = (
                    '\tvar _rc = load("res://core/runtime_cache.gd")\n'
                    '\tvar _atlas_hash: String = _rc.compute_files_hash([\n'
                    '\t\t"res://runtime/levels/rooftop_parkour/billboards/poster_art.gd",\n'
                    '\t\t"res://runtime/levels/rooftop_parkour/billboards/poster_atlas.gd",\n'
                    '\t\t"res://runtime/levels/rooftop_parkour/billboards/poster_art.gdc",\n'
                    '\t\t"res://runtime/levels/rooftop_parkour/billboards/poster_atlas.gdc",\n'
                    '\t], "scale=%.2f|fp=%s" % [vp_scale, _rc.fingerprint()])\n'
                    '\tvar _cached_atlas: Texture2D = _rc.load_local_image_texture("poster_atlas", _atlas_hash, true)\n'
                    '\tif _cached_atlas != null:\n'
                    '\t\t_tex = _cached_atlas\n'
                    '\t\t_building = false\n'
                    '\t\tvar _pending_hit := _waiters\n'
                    '\t\t_waiters = []\n'
                    '\t\tfor _cb in _pending_hit:\n'
                    '\t\t\tif _cb.is_valid():\n'
                    '\t\t\t\t_cb.call(_tex)\n'
                    '\t\tprint("[billboards] poster atlas Tier 2 cache HIT in %d ms" % (Time.get_ticks_msec() - t0))\n'
                    '\t\treturn\n'
                )
                text = text.replace(needle, needle + inject_hit, 1)
                save_needle = "\timg.generate_mipmaps()\n\t_tex = ImageTexture.create_from_image(img)\n"
                if save_needle in text:
                    text = text.replace(
                        save_needle,
                        '\t_rc.save_local_image_texture("poster_atlas", _atlas_hash, img)\n' + save_needle,
                        1,
                    )
    return text


def scene_text(text, episode, names, autoloads, relative, destinations):
    if episode == "galleria" and relative.as_posix() == "src/encounter/neon_gi.gd":
        # Galleria inherited the city cache list, but contains no vehicle.
        text = text.replace('"res://src/encounter/vehicle.gd",', "")
    text = relocate_resources(text, episode, relative, destinations)
    if relative.suffix in {".tscn", ".tres"}:
        return re.sub(r'\s+uid="uid://[^"]+"', "", text)
    if relative.suffix != ".gd":
        return text

    singleton_names = {key: f"Turn{MODULES[episode][1]}Services.{key.lower()}" for key in autoloads}
    for key in tuple(singleton_names):
        # The geometry builder also has an array named P and the camera uses B in an equation.
        if re.search(rf"\b(?:var|const|func)\s+{key}\b", text):
            if re.search(rf"\b{key}\.", text) and key not in ("P", "B"):
                raise ValueError(f"Conflicting singleton in {relative}: {key}")
            if key == "B":
                text = re.sub(r"\bB\.(?=pressed\()", singleton_names[key] + ".", text)
            singleton_names.pop(key)
    identifiers = {**names, **singleton_names}
    text = TOKEN.sub(lambda match: identifiers.get(match[0], match[0]), text)
    text = text.replace("OS.get_cmdline_user_args()", "TurnSession.level_arguments()")
    text = text.replace("get_tree().quit()", "TurnSession.return_to_menu()")
    text = text.replace("退出游戏", "返回关卡选择")
    save_id = {"shadow_chamber": "fold", "room_shared": "lab"}.get(episode, episode)
    text = text.replace("user://actdemo_params.json", f"user://turn_{save_id}_params.json")
    if autoloads and relative.as_posix() == "src/main.gd":
        text = campaign_pause(text, singleton_names["B"])
        text = campaign_hud(text, episode, singleton_names["B"])
        text, count = re.subn(
            r"(?m)^func next_level\(\) -> void:\n(?:\t[^\n]*(?:\n|$))+",
            "func next_level() -> void:\n\tTurnSession.advance_level()\n",
            text, count=1,
        )
        assert count == 1, (episode, relative)
    if relative.name == "level.gd":
        text = manual_retry(text, singleton_names["P"])
    if episode == "act" and relative.as_posix() == "src/game/level.gd":
        local_transition = (
            "\t\t\t\tif index + 1 < LEVELS.size():\n"
            "\t\t\t\t\tstart_level(index + 1)\n"
            "\t\t\t\telse:\n"
            "\t\t\t\t\tstate = \"finished\"\n"
            "\t\t\t\t\tstate_t = 0.0"
        )
        assert local_transition in text
        text = text.replace(local_transition, '\t\t\t\tstate = "finished"\n\t\t\t\tstate_t = 0.0', 1)
    text = inject_cooked_hooks(text, episode, relative)
    if relative.as_posix() in autoloads.values():
        key = next(key for key, value in autoloads.items() if value == relative.as_posix())
        text = f"class_name Turn{MODULES[episode][1]}{key}Service\n" + text
    return text


def services(prefix, autoloads):
    declarations, init, dispose = [], [], []
    for key in autoloads:
        field = key.lower()
        service_type = f"Turn{prefix}{key}Service"
        declarations.append(f"static var {field}: {service_type}")
        implementation = "RecordingSoundService" if key == "Snd" else service_type
        init.extend((f"\t{field} = {implementation}.new()", f"\troot.add_child({field})"))
        # Detaching runs _exit_tree, allowing audio services to join their
        # prewarm thread before Godot destroys the node.
        dispose.append((f"\t{field}.get_parent().remove_child({field})",
                        f"\t{field}.queue_free()", f"\t{field} = null"))
    disposal = [line for block in reversed(dispose) for line in block]
    recording_service = (
        f"class RecordingSoundService extends Turn{prefix}SndService:",
        "\tfunc _wave(kind: String, variant: int) -> PackedFloat32Array:",
        "\t\tvar recording := TurnEnemyAudio.wave(kind, SR)",
        "\t\treturn super._wave(kind, variant) if recording.is_empty() else recording",
    )
    return "\n".join((f"class_name Turn{prefix}Services", "extends RefCounted", "",
                     *recording_service, "", "", *declarations, "", "",
                     "static func start(root: Node) -> void:", *init,
                     "", "", "static func stop() -> void:", *disposal, ""))


def _inject_arc_sentinel_cooked_hooks(generated: dict[Path, bytes]) -> None:
    anim_key = Path("enemies/mobs/arc_sentinel/design/scripts/ch/arc_anim.gd")
    if anim_key in generated:
        text = generated[anim_key].decode("utf-8")
        needle = "func build() -> void:\n"
        if needle in text and "func apply_cooked_cache" not in text:
            inject = (
                "func apply_cooked_cache(c: Dictionary) -> bool:\n"
                '\tif c.is_empty() or not c.has("trajs") or not c.has("idle_key"):\n'
                "\t\treturn false\n"
                '\tidle_key = c["idle_key"]\n'
                '\tidle_body = c["idle_body"]\n'
                '\tidle_swivel = float(c["idle_swivel"])\n'
                '\ttrajs = c["trajs"]\n'
                '\tclip_dur = c["clip_dur"]\n'
                '\tclip_swivel = c["clip_swivel"]\n'
                '\tattack1_keys = c["attack1_keys"]\n'
                '\tattack2_keys = c["attack2_keys"]\n'
                '\tblock_keys = c["block_keys"]\n'
                '\tblock_stats = c["block_stats"]\n'
                '\tkey_stats = (c["key_stats"] as Array).duplicate(false)\n'
                '\t_block_cache = (c["_block_cache"] as Dictionary).duplicate(false)\n'
                '\tlast_worst = float(c["last_worst"])\n'
                '\tlast_worst_pair = (c["last_worst_pair"] as Array).duplicate(false)\n'
                "\tplan_ms.clear()\n"
                "\tbuild_ms = 0\n"
                "\treturn true\n\n\n"
            )
            generated[anim_key] = text.replace(needle, inject + needle, 1).encode("utf-8")

    sent_key = Path("enemies/mobs/arc_sentinel/design/scripts/ch/arc_sentinel.gd")
    if sent_key in generated:
        text = generated[sent_key].decode("utf-8")
        old_ready = (
            "\tanim = ANIM.new(kin, P)\n"
            "\tanim.build()\n"
            "\t_pose = anim.idle(0.0)\n"
            "\t_apply_now(0.0)\n"
            "\t_radius_cache = rig.measure_radius()\n"
        )
        if old_ready in text and "TurnCookedAssets.load_static_extra" not in text:
            new_ready = (
                "\tanim = ANIM.new(kin, P)\n"
                '\tvar _arc_extra := TurnCookedAssets.load_static_extra(TurnCookedAssets.enemy_meta_path("arc_sentinel"))\n'
                '\tif not (_arc_extra.has("anim_cache") and anim.apply_cooked_cache(_arc_extra["anim_cache"])):\n'
                "\t\tanim.build()\n"
                "\t_pose = anim.idle(0.0)\n"
                "\t_apply_now(0.0)\n"
                '\tif _arc_extra.has("radius_cache") and float(_arc_extra["radius_cache"]) > 0.01:\n'
                '\t\t_radius_cache = float(_arc_extra["radius_cache"])\n'
                "\telse:\n"
                "\t\t_radius_cache = rig.measure_radius()\n"
            )
            generated[sent_key] = text.replace(old_ready, new_ready, 1).encode("utf-8")


def build():
    from build_native import ensure_native_binaries
    ensure_native_binaries()
    generated: dict[Path, bytes] = pack_designs(ENEMIES, MAIN)
    _inject_arc_sentinel_cooked_hooks(generated)
    for clip in sorted(AUDIO.rglob("*")):
        if clip.is_file() and clip.suffix in AUDIO_EXTENSIONS:
            generated[Path("audio/recordings") / clip.relative_to(AUDIO)] = clip.read_bytes()
    for relative, data in dependencies(VESPER, ["integration/campaign_rig.gd"], MAIN):
        if isinstance(data, str):
            data = RESOURCE_PATH.sub(
                lambda match: "res://runtime/" + (VESPER_RUNTIME / match[1]).as_posix(),
                data,
            ).encode("utf-8")
        generated[VESPER_RUNTIME / relative] = data
    for episode, (directory, prefix) in MODULES.items():
        root = REPO / directory
        if episode == "room_shared":
            autoloads = ROOM_AUTOLOADS
            sources = {path.relative_to(root): path for path in source_files(root)}
            for room in ROOM_LEVELS:
                room_root = root.parent / room
                for path in source_files(room_root, "main.tscn"):
                    sources[Path(room) / path.relative_to(room_root)] = path
        else:
            module_config = root / "module.cfg"
            if not module_config.is_file():
                module_config = root / "project.godot"
            project = module_config.read_text(encoding="utf-8-sig")
            entry = re.search(r'(?m)^run/main_scene="res://([^"]+)"', project)[1]
            autoloads = dict(AUTOLOADS.findall(project))
            sources = {path.relative_to(root): path for path in source_files(root, entry)}
            for rel in SHARED_PLAYER_FILES:
                sources[Path(rel)] = SHARED_LEVEL_ROOT / rel
        supplied = adapters(episode, ENEMIES)
        sources.update((Path(path), root / path) for path in supplied)
        assert set(autoloads) == {"P", "B", "Fx", "Snd"}, (episode, autoloads)
        def read(relative):
            if relative.as_posix() in supplied:
                value = supplied[relative.as_posix()]
                if relative.name == "wheel_encounter.gd":
                    return adapt_wheel(value)
                if relative.name == "duelist_encounter.gd":
                    return adapt_duelist(value)
                return value
            return sources[relative].read_text(encoding="utf-8-sig")

        names = {}
        for relative in sources:
            if relative.suffix == ".gd":
                for name in CLASS.findall(read(relative)):
                    if name in names:
                        raise ValueError(f"Duplicate class in {episode}: {name}")
                    names[name] = f"Turn{prefix}{name}"
        destinations = {}
        for relative in sources:
            first, *rest = relative.parts
            if episode == "room_shared" and first in ROOM_LEVELS:
                destinations[relative.as_posix()] = content_path(first, Path(*rest))
            else:
                destinations[relative.as_posix()] = content_path(episode, relative)
        for relative, path in sources.items():
            destination = destinations[relative.as_posix()]
            if path.suffix in TEXT:
                source = adapt_host(episode, relative, read(relative), ENEMIES)
                transformed = scene_text(source, episode,
                                         names, autoloads, relative, destinations)
                data = transformed.encode("utf-8")
            else:
                data = path.read_bytes()
            if destination in generated and generated[destination] != data:
                raise ValueError(f"Different bytes for shared asset {destination}")
            generated[destination] = data
        destination = Path("systems") / episode / "services.gd"
        generated[destination] = services(prefix, autoloads).encode("utf-8")

    manifest = OUTPUT / ".files.json"
    old_paths = {Path(name) for name in json.loads(manifest.read_text())} if manifest.is_file() else set()
    for relative in old_paths - generated.keys():
        target = (OUTPUT / relative).resolve()
        if OUTPUT.resolve() in target.parents and target.is_file():
            target.unlink()
            for suffix in (".uid", ".import"):
                sidecar = target.with_name(target.name + suffix)
                if sidecar.is_file():
                    sidecar.unlink()
    for relative, raw in generated.items():
        target = OUTPUT / relative
        if not target.is_file() or target.read_bytes() != raw:
            target.parent.mkdir(parents=True, exist_ok=True)
            try:
                target.write_bytes(raw)
            except PermissionError:
                target.unlink()
                target.write_bytes(raw)
    manifest_text = json.dumps(sorted(path.as_posix() for path in generated))
    try:
        manifest.write_text(manifest_text, encoding="utf-8")
    except PermissionError:
        manifest.unlink()
        manifest.write_text(manifest_text, encoding="utf-8")
    print(f"Prepared {len(MODULES) - 1 + len(ROOM_LEVELS)} scene modules and {len(generated)} resources.")




def ensure_intro_video() -> None:
    import shutil, subprocess
    dst = MAIN / "assets" / "ui" / "intro" / "startup_intro.ogv"
    candidates = [
        Path("/share/gamejam/3D_printer_printing_neon_text_8c60e813_1080p.mp4"),
        MAIN / "assets" / "ui" / "intro" / "3D_printer_printing_neon_text_8c60e813_1080p.mp4",
    ]
    src = next((c for c in candidates if c.is_file()), None)
    if src is None:
        return
    if dst.is_file() and dst.stat().st_mtime >= src.stat().st_mtime:
        return
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [ffmpeg, "-y", "-i", str(src), "-c:v", "libtheora", "-q:v", "8", "-c:a", "libvorbis", "-q:a", "6", str(dst)],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )

if __name__ == "__main__":
    build()
