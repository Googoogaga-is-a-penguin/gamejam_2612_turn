"""Reusable enemy dependencies for the campaign."""

from pathlib import Path
import re

ROOTS = {
    "fold": ("bosses/phase_boss", ["src/enemies/phase_boss/phase_boss_combat.gd"]),
    "leviathan": (
        "bosses/leviathan",
        [
            "scripts/boss/boss.gd",
            "shaders/boss_lens.gdshader",
            "materials/maxwell_eye.tres",
            "scripts/kit/mesh_kit.gd",
        ],
    ),
    "arc": ("mobs/arc_sentinel", ["scripts/ch/arc_sentinel.gd"]),
    "duelist": ("mobs/mech_duelist", [
        "src/enemies/duelist/duelist_combat_rig.gd",
        "src/enemies/duelist/duelist_knockdown.gd",
        "src/enemies/duelist/duelist_wreckage.gd",
    ]),
    "shard": ("mobs/shard_phantom", ["scripts/character.gd", "scripts/phantom/energy_shuriken.gd"]),
    "wheel": ("mobs/wheel_sentry", [
        "scenes/ranged/wheel_sentry_model.tscn",
        "src/enemies/ranged/wheel_sentry_beam.gd",
        "src/enemies/ranged/wheel_sentry_knockdown.gd",
    ]),
}
AUDIO_EXTENSIONS = {".wav", ".ogg", ".mp3"}
AUDIO_DESIGNS = {"duelist", "wheel", "fold"}
PATHS = re.compile(r'''(?<=["'])res://([^"'\s]+)(?=["'])''')
CAMPAIGN_ASSET_ROOT = "content/enemies/"


def dependencies(directory, roots, main=None):
    pending = list(roots)
    seen = set()
    while pending:
        item = pending.pop()
        if item in seen:
            continue
        seen.add(item)
        if item.startswith(CAMPAIGN_ASSET_ROOT) and main is not None:
            shared = main / item
            if not shared.is_file():
                raise FileNotFoundError(shared)
            continue
        # res://core/... is global project code, not package-local — it ships
        # unchanged inside the design bundle so the reference keeps resolving.
        if item.startswith("core/") and main is not None:
            file = main / item
        else:
            file = directory / item
        if not file.exists():
            raise FileNotFoundError(file)
        if file.suffix in {".gd", ".tscn", ".tres", ".gdshader", ".gdshaderinc"}:
            text = file.read_text(encoding="utf-8-sig")
            if item.endswith("wheel_sentry_beam.gd"):
                text = re.sub(r"(?m)^const ArenaKit = preload\(.+\)\n", "", text)
                text = text.replace("ArenaKit.BALL", "1.2")
            pending.extend(PATHS.findall(text))
        else:
            text = None
        yield item, text if text is not None else file.read_bytes()


def _resolve_campaign_asset(path: str) -> tuple[str, str]:
    sub = path.removeprefix(CAMPAIGN_ASSET_ROOT)
    for target_design, (directory, _) in ROOTS.items():
        prefix = directory + "/"
        if sub.startswith(prefix):
            return target_design, sub.removeprefix(prefix)
    raise ValueError(f"Unknown campaign enemy asset reference: res://{path}")


def design_path(design, relative):
    return Path("enemies") / ROOTS[design][0] / "design" / relative


def design_reference(design, path):
    if path.startswith(CAMPAIGN_ASSET_ROOT):
        target_design, relative = _resolve_campaign_asset(path)
        return "res://runtime/" + design_path(target_design, relative).as_posix()
    return "res://runtime/" + design_path(design, path).as_posix()


def pack_designs(enemies, main=None):
    generated = {}
    extra_roots: dict[str, list[str]] = {}
    for design, (directory, roots) in ROOTS.items():
        for path, value in dependencies(enemies / directory, roots, main):
            dest = design_path(design, path)
            if isinstance(value, str):
                for m in PATHS.finditer(value):
                    ref = m[1]
                    if ref.startswith(CAMPAIGN_ASSET_ROOT):
                        target_design, rel = _resolve_campaign_asset(ref)
                        extra_roots.setdefault(target_design, []).append(rel)
                value = PATHS.sub(lambda m: design_reference(design, m[1]), value)
                if design == "duelist" and dest.suffix == ".gd":
                    value = re.sub(r"(?m)^class_name \w+\n", "", value)
                if dest.suffix in {".tscn", ".tres"}:
                    value = re.sub(r'\s+uid="uid://[^"]+"', "", value)
                value = value.encode("utf-8")
            generated[dest] = value
        if design in AUDIO_DESIGNS:
            folder = enemies / directory
            for clip in sorted((folder / "assets" / "audio").glob("*")):
                if clip.is_file() and clip.suffix.lower() in AUDIO_EXTENSIONS:
                    generated[design_path(design, clip.relative_to(folder))] = clip.read_bytes()
    while extra_roots:
        pending_extra = extra_roots
        extra_roots = {}
        for design, roots in pending_extra.items():
            directory = ROOTS[design][0]
            for path, value in dependencies(enemies / directory, roots, main):
                dest = design_path(design, path)
                if dest in generated:
                    continue
                if isinstance(value, str):
                    for m in PATHS.finditer(value):
                        ref = m[1]
                        if ref.startswith(CAMPAIGN_ASSET_ROOT):
                            target_design, rel = _resolve_campaign_asset(ref)
                            extra_roots.setdefault(target_design, []).append(rel)
                    value = PATHS.sub(lambda m: design_reference(design, m[1]), value)
                    if design == "duelist" and dest.suffix == ".gd":
                        value = re.sub(r"(?m)^class_name \w+\n", "", value)
                    if dest.suffix in {".tscn", ".tres"}:
                        value = re.sub(r'\s+uid="uid://[^"]+"', "", value)
                    value = value.encode("utf-8")
                generated[dest] = value
    return generated


def adapters(episode, enemies):
    if episode == "room_shared":
        return {
            path: (enemies / source).read_text(encoding="utf-8-sig")
            for path, source in {
                "src/game/encounter_unit.gd": "shared/encounter_unit.gd",
                "src/game/arc_encounter.gd": "mobs/arc_sentinel/integration/arc_encounter.gd",
                "src/game/wheel_encounter.gd": "mobs/wheel_sentry/src/enemies/ranged/wheel_sentry_enemy.gd",
                "src/game/duelist_encounter.gd": "mobs/mech_duelist/src/game/enemy_duelist.gd",
                "src/game/shard_encounter.gd": "mobs/shard_phantom/integration/shard_encounter.gd",
                "src/game/leviathan_encounter.gd": "bosses/leviathan/integration/leviathan_encounter.gd",
            }.items()
        }
    if episode not in {"act", "cargo", "city", "galleria", "shadow_chamber"}:
        return {}
    bindings = {
        "src/game/encounter_unit.gd": "shared/encounter_unit.gd",
        "src/game/arc_encounter.gd": "mobs/arc_sentinel/integration/arc_encounter.gd",
        "src/game/wheel_encounter.gd": "mobs/wheel_sentry/src/enemies/ranged/wheel_sentry_enemy.gd",
    }
    if episode in {"cargo", "city", "galleria", "shadow_chamber"}:
        bindings["src/game/shard_encounter.gd"] = "mobs/shard_phantom/integration/shard_encounter.gd"
        bindings["src/game/duelist_encounter.gd"] = "mobs/mech_duelist/src/game/enemy_duelist.gd"
    return {path: (enemies / source).read_text(encoding="utf-8-sig") for path, source in bindings.items()}


def adapt_wheel(text):
    text = text.replace("extends EnemyUnit", 'extends "res://src/game/encounter_unit.gd"')
    for path in ROOTS["wheel"][1]:
        text = text.replace("res://" + path, "res://team/wheel/" + path)
    text = text.replace('kind = "archer"', 'kind = "archer"\n\tenemy_id = "wheel_sentry"')
    return text


def adapt_duelist(text):
    text = text.replace('extends "res://src/game/enemy_base.gd"', 'extends "res://src/game/encounter_unit.gd"')
    text = text.replace("res://src/enemies/duelist/", "res://team/duelist/src/enemies/duelist/")
    text = text.replace("res://src/core/hitgd.gd", "res://team/duelist/src/core/hitgd.gd")
    return text.replace('kind = "duelist"', 'kind = "duelist"\n\tenemy_id = "mech_duelist"')


def adapt_host(episode, relative, text, enemies):
    if relative.as_posix() == "src/game/projectiles.gd" and episode in {"cargo", "city", "galleria", "shadow_chamber", "room_shared"}:
        if not re.search(r"(?m)^func spawn_shard\(", text):
            text += """

static var _cached_shuriken_mesh: Mesh = null


func _ensure_shuriken_assets() -> Dictionary:
    if _cached_shuriken_mesh == null:
        _cached_shuriken_mesh = preload("res://team/shard/scripts/phantom/phantom_kit.gd").shuriken_mesh(4, 0.48, 0.21, 0.06)
    var cache: Dictionary = get_meta(&"_proj_materials", {})
    var material: StandardMaterial3D = cache.get("shuriken_mat")
    if material == null:
        material = StandardMaterial3D.new()
        material.albedo_color = Color("#ffae62")
        material.emission = Color("#ff751f")
        material.emission_enabled = true
        material.emission_energy_multiplier = 3.0
        cache["shuriken_mat"] = material
        set_meta(&"_proj_materials", cache)
    return {"mesh": _cached_shuriken_mesh, "mat": material}


func spawn_shard(pos: Vector3, direction: Vector3, speed: float, damage: float, shooter = null) -> Dictionary:
    var assets := _ensure_shuriken_assets()
    var node := MeshInstance3D.new()
    node.mesh = assets["mesh"]
    node.material_override = assets["mat"]
    var it := _add(node, pos, direction * speed, 0.32, damage, "qi", "enemy")
    var d := direction.normalized() if direction.length_squared() > 1e-6 else Vector3.FORWARD
    var az := randf_range(0.0, TAU)
    var cz := randf_range(-1.0, 1.0)
    var sz := sqrt(maxf(0.0, 1.0 - cz * cz))
    var spin_axis := Vector3(sz * cos(az), cz, sz * sin(az)).normalized()
    var ref_v := d if absf(spin_axis.dot(d)) < 0.92 else (Vector3.UP if absf(spin_axis.dot(Vector3.UP)) < 0.92 else Vector3.RIGHT)
    var x_axis := ref_v.cross(spin_axis).normalized()
    var y_axis := spin_axis.cross(x_axis).normalized()
    var phase := randf_range(0.0, TAU)
    node.global_basis = Basis(x_axis, y_axis, spin_axis).rotated(spin_axis, phase)
    it["shuriken"] = true
    it["spin_dir"] = 1.0 if randf() < 0.5 else -1.0
    it["cause"] = "死于 MX-04 的能量手里剑"
    it["shooter"] = shooter
    it["snd"] = Snd.loop_on("shuriken_fly", node, {"gain": 0.85, "prio": 3})
    return it
""".replace("    ", "\t")
    if episode not in {"act", "cargo", "city", "galleria", "shadow_chamber", "room_shared"}:
        return text
    wheel = enemies / "mobs/wheel_sentry"
    relative = relative.as_posix()
    additions = {
        "src/fx/vfx.gd": ["sentry_bolt_flash"],
        "src/audio/audio.gd": ["set_loop_mix"],
    }
    if relative in additions:
        source = (wheel / relative).read_text(encoding="utf-8-sig")
        for name in additions[relative]:
            if not re.search(rf"(?m)^func {name}\(", text):
                chunk = function(source, name)
                if name == "set_loop_mix" and "var base_rate" not in text:
                    text = text.replace("\tvar rate := 1.0", "\tvar base_rate := 1.0\n\tvar rate := 1.0", 1)
                    text = text.replace('v.rate = float(opts.get("rate", 1.0))', 'v.base_rate = float(opts.get("rate", 1.0))\n\tv.rate = v.base_rate')
                    text = text.replace("v.rate = clampf(lerpf(", "v.rate = v.base_rate * clampf(lerpf(")
                    chunk = chunk.replace("v.base_rate = rate", "v.base_rate = rate\n\tv.rate = rate")
                text += "\n\n" + chunk + "\n"
    if relative == "src/audio/synth.gd" and '"sentry_charge":' not in text:
        source = (wheel / relative).read_text(encoding="utf-8-sig")
        begin = source.index('\t\t"sentry_charge":')
        end = source.index('\t\t"laser":', begin)
        text = text.replace('\t\t"laser":', source[begin:end] + '\t\t"laser":', 1)
    if relative == "src/audio/audio.gd":
        if '"sentry_break"' not in text:
            text = text.replace('"qi_loop", "sentry_charge",', '"qi_loop", "sentry_charge", "sentry_break",', 1)
            text = text.replace('"swing_light", "hit", "clang"', '"swing_light", "hit", "clang", "sentry_break"', 1)
    if relative == "src/core/params.gd":
        source = (wheel / relative).read_text(encoding="utf-8-sig")
        specs = [line for line in source.splitlines()
                 if re.match(r'\s*_f\("sentry\.', line) and line.strip() not in text]
        if specs:
            point = next(line for line in text.splitlines() if re.match(r'\s*_f\("archer\.hp"', line))
            text = text.replace(point, "\n".join(specs + [point]), 1)
    if relative == "src/game/projectiles.gd":
        source = (wheel / relative).read_text(encoding="utf-8-sig")
        for name in ("spawn_arrow", "spawn_interceptor", "_reflect"):
            text = text.replace(function(text, name), function(source, name))
        # The imported reflection handler uses the wheel sentry's intercept solver.
        helper = "_predict_intercept_dir"
        if not re.search(rf"(?m)^func {helper}\(", text):
            text = text.rstrip() + "\n\n\n" + function(source, helper) + "\n"
        text = text.replace('"被箭射穿" if String(it["kind"]) == "arrow" else "被刀气切开"',
            'String(it.get("cause", "死于敌方单位"))')
    return text


def function(text, name):
    match = re.search(rf"(?ms)^(?:static )?func {name}\(.*?(?=^\S|\Z)", text)
    if not match:
        raise ValueError(f"Missing function: {name}")
    return match[0].rstrip()
