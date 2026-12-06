extends SceneTree
## Offline asset cooker for TURN.
##
## Constructs, mesh-fixes, batches, and serializes:
##   1. Synthesized audio waveform banks for all 6 episode modules
##   2. Player character (Vesper) 3D rig + BladeProxy + combat caches
##   3. Enemy 3D rigs (arc_sentinel, wheel_sentry, phase_boss, mech_duelist)
##   4. Level arenas (with offline mesh fixing + StaticBatch)
##
## Run via: python3 main/tools/cook_all.py  (or ./cook.sh)
## Direct:  godot --headless --path main --script res://tools/cook_assets.gd -- --no-cooked

const Cooked = preload("res://core/cooked_assets.gd")
const Bundle = preload("res://core/cooked_bundle.gd")
const MeshFixer = preload("res://core/mesh_fixer.gd")
const StaticBatch = preload("res://core/static_batch.gd")
const DeathFracture = preload("res://core/death_fracture.gd")
const ShaderPrewarmer = preload("res://core/shader_prewarmer.gd")
const ArenaCookInputs = preload("res://tools/arena_cook_inputs.gd")

const AUDIO_EPISODES := {
	"act": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"sentry_break", "laser", "slam", "death", "player_death", "chime", "ping", "gaze_alert"],
	"cargo": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"laser", "slam", "death", "player_death", "chime", "ping",
		"fabricator_servo", "fabricator_contact", "fabricator_transfer",
		"cargo_alarm", "cargo_radio"],
	"galleria": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "armor_snap", "qi", "qi_loop", "shuriken_fly",
		"sentry_charge", "sentry_break", "laser", "slam", "death", "player_death",
		"chime", "ping"],
	"shadow_chamber": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"laser", "slam", "death", "player_death", "chime", "ping"],
	"room_shared": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"laser", "slam", "death", "player_death", "chime", "ping"],
}

const ARENA_SPECS := [
	{"id": "cargo_hold_02", "script": "res://runtime/levels/cargo/cargo_hold2/arena.gd", "args": [], "batch": true},
	{"id": "galleria", "script": "res://runtime/levels/galleria/encounter/arena.gd", "args": [false], "batch": true},
	{"id": "panopticon", "script": "res://runtime/levels/panopticon/arena/panopticon_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "black_market_freight_salvage", "script": "res://runtime/levels/warehouse/arena/warehouse_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "hangar", "script": "res://runtime/levels/hangar/arena/hangar_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "city_street", "script": "res://runtime/levels/city_street/arena/street_arena.gd", "args": [], "batch": true},
	{"id": "roof_entry", "script": "res://runtime/levels/roof_entry/arena/roof_arena.gd", "args": [], "batch": true},
	{"id": "antenna_plaza", "script": "res://runtime/levels/shadow_chamber/arena/antenna_arena.gd", "args": [], "batch": true},
	{"id": "space_hull", "script": "res://runtime/levels/space_hull/arena/space_hull_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "rooftop_route", "script": "res://runtime/levels/rooftop_parkour/route/route_builder.gd", "args": [], "batch": true},
]

const VARIANTS := 4
var _arena_inputs := ArenaCookInputs.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	_ensure_dirs()
	var args := OS.get_cmdline_user_args()
	if "--refresh-arenas" in args:
		quit(_refresh_arenas())
		return

	var t_total := Time.get_ticks_usec()
	var only := ""
	for arg in args:
		if arg.begins_with("--only="):
			only = arg.get_slice("=", 1)
	var manifest_path := Cooked.COOKED_ROOT + "/manifest.json"
	var summary := {}
	if only.is_empty() or not FileAccess.file_exists(manifest_path):
		summary = {
			"audio": {},
			"characters": {},
			"enemies": {},
			"scenes": {},
			"cooked_at_unix": int(Time.get_unix_time_from_system()),
		}
	else:
		summary = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if typeof(summary) != TYPE_DICTIONARY:
			summary = {}
	if not summary.has("scenes") or typeof(summary["scenes"]) != TYPE_DICTIONARY:
		summary["scenes"] = {}

	if only.is_empty():
		print("[cook] === 1/8 Cooking audio banks ===")
		summary["audio"] = {}
		for ep in AUDIO_EPISODES.keys():
			summary["audio"][ep] = _cook_audio(ep, AUDIO_EPISODES[ep])

		print("[cook] === 2/8 Cooking player character (Vesper) ===")
		summary["characters"] = {"vesper": _cook_vesper()}

		print("[cook] === 3/8 Cooking enemy rigs ===")
		summary["enemies"] = {
			"arc_sentinel": _cook_arc_sentinel(),
			"wheel_sentry": _cook_wheel_sentry(),
			"phase_boss": _cook_phase_boss(),
			"mech_duelist": _cook_mech_duelist(),
		}

	print("[cook] === 4/8 Cooking level scenes%s ===" % ("" if only.is_empty() else " (only: %s)" % only))
	for spec in ARENA_SPECS:
		if only.is_empty() or spec["id"] == only:
			summary["scenes"][spec["id"]] = _cook_arena(spec)

	if only.is_empty():
		print("[cook] === 5/8 Cooking enemy death-fracture geometry cache ===")
		summary["death_fracture"] = _cook_death_fracture()

		print("[cook] === 6/8 Cooking rig BodyColliders & BodyVision template caches ===")
		summary["rig_caches"] = _cook_rig_caches()

		print("[cook] === 7/8 Cooking rooftop_parkour procedural assets ===")
		summary["rooftop"] = _cook_rooftop_assets()

		print("[cook] === 8/8 Collecting unique materials & shader source fingerprint ===")
		summary["shaders"] = _cook_shader_materials()
	elif only == "rooftop":
		print("[cook] === Cooking rooftop_parkour procedural assets (only) ===")
		summary["rooftop"] = _cook_rooftop_assets()
		summary["shaders"] = _cook_shader_materials()
	elif only == "rigs":
		print("[cook] === Cooking rig caches (only) ===")
		summary["rig_caches"] = _cook_rig_caches()
	elif only == "vesper":
		if not summary.has("characters") or typeof(summary["characters"]) != TYPE_DICTIONARY:
			summary["characters"] = {}
		summary["characters"]["vesper"] = _cook_vesper()
	elif only == "shaders":
		summary["shaders"] = _cook_shader_materials()
	elif only == "arc_sentinel":
		print("[cook] === Cooking arc_sentinel (only) ===")
		if not summary.has("enemies") or typeof(summary["enemies"]) != TYPE_DICTIONARY:
			summary["enemies"] = {}
		summary["enemies"]["arc_sentinel"] = _cook_arc_sentinel()

	var total_ms := (Time.get_ticks_usec() - t_total) / 1000.0
	summary["total_cook_ms"] = snappedf(total_ms, 0.1)

	var mf := FileAccess.open(manifest_path, FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(summary, "  "))
		mf.close()
	print("[cook] DONE in %.1f ms -> %s" % [total_ms, manifest_path])
	quit(0)


func _ensure_dirs() -> void:
	for sub in ["audio", "characters", "enemies", "scenes", "shaders", "rooftop"]:
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path("%s/%s" % [Cooked.COOKED_ROOT, sub]))


func _save_packed(root_node: Node, path: String) -> Error:
	Cooked.assign_owner_recursive(root_node, root_node)
	var ps := PackedScene.new()
	var err := ps.pack(root_node)
	if err != OK:
		printerr("[cook] PackedScene.pack failed for %s: %s" % [path, error_string(err)])
		return err
	err = ResourceSaver.save(ps, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		printerr("[cook] ResourceSaver.save failed for %s: %s" % [path, error_string(err)])
	return err


func _save_bundle(kind: String, payload: Dictionary, path: String) -> Error:
	var b := Bundle.new()
	b.kind = kind
	b.data = payload
	var err := ResourceSaver.save(b, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		printerr("[cook] ResourceSaver.save failed for %s: %s" % [path, error_string(err)])
	return err


# ================================================================ 1. Audio

func _cook_audio(episode: String, kinds: Array) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var synth_path := "res://runtime/audio/%s/synth.gd" % episode
	var synth = load(synth_path)
	if synth == null:
		printerr("[cook] Missing synth script: %s" % synth_path)
		return {"ok": false}
	var waves := {}
	var total_samples := 0
	for k in kinds:
		for v in VARIANTS:
			var buf: PackedFloat32Array = synth.call("samples", k, v)
			waves["%s#%d" % [k, v]] = buf
			total_samples += buf.size()
	var out_path := Cooked.audio_path(episode)
	var err := _save_bundle("audio", {"episode": episode, "waves": waves}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][audio] %-14s %d waves (%d samples) in %.1f ms -> %s" % [
		episode, waves.size(), total_samples, ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "waves": waves.size(), "samples": total_samples, "ms": snappedf(ms, 0.1)}


# ================================================================ 2. Vesper

func _cook_vesper() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var VesperScript = load("res://runtime/characters/vesper/design/integration/campaign_rig.gd")
	var vesper = VesperScript.new()
	vesper.auto_step = false
	root.add_child(vesper)

	# Precompute _body_colliders so runtime hit_parts() takes 0 ms instead of 484 ms
	vesper.hit_parts()
	# Build a clean holder containing Body + ContactShadow (Hair & FX stay live per-instance)
	var holder := Node3D.new()
	holder.name = "VesperCooked"
	var body_node: Node3D = vesper.body
	var shadow_node: MeshInstance3D = vesper.contact_shadow
	var hair_node: Node = vesper.hair
	# Temporarily detach hair so it is NOT packed into the static body scene
	var hair_parent: Node = hair_node.get_parent() if hair_node != null else null
	if hair_parent != null:
		hair_parent.remove_child(hair_node)

	vesper.remove_child(body_node)
	holder.add_child(body_node)
	if shadow_node != null:
		vesper.remove_child(shadow_node)
		holder.add_child(shadow_node)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var field_names := [
		"body", "lower_body", "torso", "head", "head_camera", "head_green_dot",
		"lens_material", "lens_light", "reactor_ring", "chest_light", "thruster_light",
		"weapon_root", "weapon_spin", "weapon_light", "blade_base", "blade_tip",
		"contact_shadow", "hair_anchor", "legs", "arms", "pauldrons",
		"thruster_nodes", "engine_petals", "left_indicator_meshes", "_body_colliders",
	]
	var fields := {}
	for fn in field_names:
		fields[fn] = Cooked.encode_value(vesper.get(fn), holder, mat_index)

	var extra := {
		"blade_proxy": Cooked.encode_value(vesper.blade_proxy, holder, mat_index),
		"blade_discs": vesper.blade_discs.duplicate(true),
		"front_clip_cache": vesper._front_clip_cache.duplicate(true),
	}

	var err_s := _save_packed(holder, Cooked.character_scene_path("vesper"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("vesper", {"fields": fields, "extra": extra, "script_nodes": script_nodes}, Cooked.character_meta_path("vesper"))

	if hair_node != null:
		hair_node.free()
	holder.free()
	vesper.free()

	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][char]  vesper         cooked in %.1f ms | meshes=%d fixed=%d tris=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


# ================================================================ 3. Enemies

func _cook_arc_sentinel() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var SentinelScript = load("res://runtime/enemies/mobs/arc_sentinel/design/scripts/ch/arc_sentinel.gd")
	var RigScript = load("res://runtime/enemies/mobs/arc_sentinel/design/scripts/ch/arc_rig.gd")
	var rig = RigScript.new()
	rig.name = "Rig"
	root.add_child(rig)
	rig.build(SentinelScript.DEFAULTS)
	if rig.has_method("body_colliders"):
		rig.body_colliders()

	var holder := Node3D.new()
	holder.name = "ArcSentinelCooked"
	for c in rig.get_children():
		rig.remove_child(c)
		holder.add_child(c)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var field_names := [
		"J", "_belts", "_leds", "marker_tip", "marker_base",
		"blade_fx", "blade_light", "eye_light", "_eye_lens", "_body_colliders",
	]
	var fields := {}
	for fn in field_names:
		fields[fn] = Cooked.encode_value(rig.get(fn), holder, mat_index)

	var static_extra := {}
	var sentinel = SentinelScript.new()
	root.add_child(sentinel)
	if sentinel.get("anim") != null:
		var a = sentinel.anim
		static_extra["radius_cache"] = float(sentinel.get("_radius_cache"))
		static_extra["anim_cache"] = {
			"idle_key": a.idle_key.duplicate(true),
			"idle_body": a.idle_body.duplicate(true),
			"idle_swivel": float(a.idle_swivel),
			"trajs": a.trajs.duplicate(true),
			"clip_dur": a.clip_dur.duplicate(true),
			"clip_swivel": a.clip_swivel.duplicate(true),
			"attack1_keys": a.attack1_keys.duplicate(true),
			"attack2_keys": a.attack2_keys.duplicate(true),
			"block_keys": a.block_keys.duplicate(true),
			"block_stats": a.block_stats.duplicate(true),
			"key_stats": a.key_stats.duplicate(true),
			"_block_cache": a._block_cache.duplicate(true),
			"last_worst": float(a.last_worst),
			"last_worst_pair": a.last_worst_pair.duplicate(true),
		}
	sentinel.free()

	var err_s := _save_packed(holder, Cooked.enemy_scene_path("arc_sentinel"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("arc_sentinel", {
		"fields": fields, "extra": {}, "static_extra": static_extra, "script_nodes": script_nodes
	}, Cooked.enemy_meta_path("arc_sentinel"))

	holder.free()
	rig.free()

	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][enemy] arc_sentinel   cooked in %.1f ms | meshes=%d fixed=%d tris=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


func _cook_wheel_sentry() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var ws_scn = load("res://runtime/enemies/mobs/wheel_sentry/design/scenes/ranged/wheel_sentry_model.tscn")
	var ws = ws_scn.instantiate()
	root.add_child(ws)
	if ws.has_method("hit_parts"):
		ws.hit_parts()

	var holder := Node3D.new()
	holder.name = "WheelSentryCooked"
	for c in ws.get_children():
		ws.remove_child(c)
		holder.add_child(c)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var field_names := [
		"wheel_frame", "wheel", "turret", "shot_origin", "intercept_origin",
		"_shutters", "_supports", "_charge", "_launch_light", "_drive_plates",
		"_wheel_lamps", "_side_covers", "_rear_covers", "_side_trim",
		"_optic_bezel", "_turret_column",
		"_armor", "_edge", "_inset", "_accent", "_purple", "_cyan", "_red_eye", "_body_colliders",
	]
	var fields := {}
	for fn in field_names:
		fields[fn] = Cooked.encode_value(ws.get(fn), holder, mat_index)

	var err_s := _save_packed(holder, Cooked.enemy_scene_path("wheel_sentry"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("wheel_sentry", {"fields": fields, "extra": {}, "script_nodes": script_nodes}, Cooked.enemy_meta_path("wheel_sentry"))

	holder.free()
	ws.free()

	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][enemy] wheel_sentry   cooked in %.1f ms | meshes=%d fixed=%d tris=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


func _cook_phase_boss() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var pb_scn = load("res://runtime/enemies/bosses/phase_boss/design/scenes/phase_boss/phase_boss_model.tscn")
	var pb = pb_scn.instantiate()
	root.add_child(pb)

	var holder := Node3D.new()
	holder.name = "PhaseBossCooked"
	for c in pb.get_children():
		pb.remove_child(c)
		holder.add_child(c)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var field_names := [
		"chest", "pelvis", "neck", "head", "jaw", "cannon",
		"legs", "tail", "tail_fin", "emitters", "_actuators",
		"_plate", "_cut", "_dark", "_steel", "_copper", "_joint", "_glass",
		"_motion_lamps", "_amber", "_charge_lights", "_red_eye",
	]
	var fields := {}
	for fn in field_names:
		fields[fn] = Cooked.encode_value(pb.get(fn), holder, mat_index)

	var err_s := _save_packed(holder, Cooked.enemy_scene_path("phase_boss"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("phase_boss", {"fields": fields, "extra": {}, "script_nodes": script_nodes}, Cooked.enemy_meta_path("phase_boss"))

	holder.free()
	pb.free()

	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][enemy] phase_boss     cooked in %.1f ms | meshes=%d fixed=%d tris=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


func _cook_mech_duelist() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var DuelistScript = load("res://runtime/enemies/mobs/mech_duelist/design/src/enemies/duelist/duelist_combat_rig.gd")
	var d = DuelistScript.new()
	root.add_child(d)

	var holder := Node3D.new()
	holder.name = "MechDuelistCooked"
	for c in d.get_children():
		d.remove_child(c)
		holder.add_child(c)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var field_names := [
		"body", "torso", "head", "weapon_root", "weapon_spin",
		"legs", "arms", "blade_discs",
		"_lamp", "_warning_spill", "_core_spill", "_visor_spill", "_blade_spill",
		"_blade_mount", "_thrusters", "_skeleton", "_lumbar", "_neck",
		"_armor", "_dark", "_alloy", "_trim", "_signal", "_blade", "_blade_inlay",
		"_warm", "_edge", "_titanium", "_ceramic", "_hood", "_sensor",
		"_optic", "_temple", "_status", "_core", "_arm_power", "_shoulder_power",
		"_exhaust_glow",
	]
	var fields := {}
	for fn in field_names:
		if d.get(fn) != null or fn in ["legs", "arms", "_thrusters", "_lumbar", "_neck"]:
			fields[fn] = Cooked.encode_value(d.get(fn), holder, mat_index)

	var extra := {
		"metal_proxy": Cooked.encode_value(d._metal_proxy, holder, mat_index),
		"opening_proxy": Cooked.encode_value(d._opening_proxy, holder, mat_index),
		"metal_discs": d._metal_discs.duplicate(true),
		"opening_discs": d._opening_discs.duplicate(true),
	}

	var err_s := _save_packed(holder, Cooked.enemy_scene_path("mech_duelist"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("mech_duelist", {"fields": fields, "extra": extra, "script_nodes": script_nodes}, Cooked.enemy_meta_path("mech_duelist"))

	holder.free()
	d.free()

	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][enemy] mech_duelist   cooked in %.1f ms | meshes=%d fixed=%d tris=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


# ================================================================ 4. Arenas

func _refresh_arenas() -> int:
	# Keep the full-cook manifest timestamp for packaging.
	var failed := false
	for spec: Dictionary in ARENA_SPECS:
		var id: String = spec["id"]
		var fingerprint := _arena_inputs.fingerprint(spec)
		var bundle := Cooked.load_cached(Cooked.scene_meta_path(id)) as Bundle
		if bundle != null and bundle.data is Dictionary and bundle.data.get("input_hash") == fingerprint \
				and ResourceLoader.exists(Cooked.scene_path(id), "PackedScene"):
			print("[cook][scene] %s up to date" % id)
			continue
		print("[cook] Refreshing %s" % id)
		if not _cook_arena(spec, fingerprint)["ok"]:
			failed = true
	return int(failed)


func _cook_arena(spec: Dictionary, fingerprint := "") -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var lid: String = String(spec["id"])
	var sc = load(String(spec["script"]))
	if sc == null or not sc.has_method("build"):
		printerr("[cook] Could not load arena builder: %s" % spec["script"])
		return {"ok": false}
	var arena: Variant = sc.callv("build", spec["args"])
	if not (arena is Dictionary and arena.get("node") is Node3D):
		printerr("[cook] Arena builder returned no scene: %s" % lid)
		return {"ok": false}
	var arena_node: Node3D = arena["node"]
	# Add temporarily to tree so StaticBatch global_transform math is valid.
	root.add_child(arena_node)

	var protected := {}
	Cooked.collect_referenced_nodes(arena, arena_node, protected)

	var fix_stats := MeshFixer.fix_subtree(arena_node, protected)
	var batch_stats := {}
	if bool(spec.get("batch", true)):
		batch_stats = StaticBatch.apply(arena_node, false, protected, true)

	var mat_index := Cooked.index_scene_materials(arena_node)
	var encoded_meta: Dictionary = Cooked.encode_value(arena, arena_node, mat_index)

	root.remove_child(arena_node)
	var err_s := _save_packed(arena_node, Cooked.scene_path(lid))
	var err_m := err_s
	if err_s == OK:
		var script_nodes := Cooked.capture_script_nodes(arena_node, mat_index)
		err_m = _save_bundle("arena", {
			"id": lid, "meta": encoded_meta, "script_nodes": script_nodes,
			"input_hash": _arena_inputs.fingerprint(spec) if fingerprint.is_empty() else fingerprint,
		}, Cooked.scene_meta_path(lid))

	arena_node.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][scene] %-22s cooked in %6.1f ms | meshes=%d fixed=%d batched=%d prot=%d" % [
		lid, ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"],
		int(batch_stats.get("batched_nodes", 0)), protected.size()])
	return {
		"ok": err_s == OK and err_m == OK,
		"ms": snappedf(ms, 0.1),
		"mesh_stats": fix_stats,
		"batched_nodes": int(batch_stats.get("batched_nodes", 0)),
		"protected_nodes": protected.size(),
	}


# ======================================================= 5. Death Fracture

func _cook_death_fracture() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	DeathFracture._geo.clear()
	DeathFracture._templates.clear()
	DeathFracture._cooked_geo_loaded = true

	var rigs := [
		["arc_sentinel", "res://runtime/enemies/mobs/arc_sentinel/design/scripts/ch/arc_sentinel.gd", false],
		["wheel_sentry", "res://runtime/enemies/mobs/wheel_sentry/design/scenes/ranged/wheel_sentry_model.tscn", true],
		["phase_boss", "res://runtime/enemies/bosses/phase_boss/design/scenes/phase_boss/phase_boss_model.tscn", true],
		["mech_duelist", "res://runtime/enemies/mobs/mech_duelist/design/src/enemies/duelist/duelist_combat_rig.gd", false],
		["shard_phantom", "res://runtime/enemies/mobs/shard_phantom/design/scripts/character.gd", false],
		["leviathan", "res://runtime/enemies/bosses/leviathan/design/scripts/boss/boss.gd", false],
	]
	var cooked_geo := {}
	for entry in rigs:
		var name: String = String(entry[0])
		var path: String = String(entry[1])
		var is_scn: bool = bool(entry[2])
		var res = load(path)
		if res == null:
			continue
		var holder := Node3D.new()
		root.add_child(holder)
		var rig: Node3D = res.instantiate() if is_scn else res.new()
		if name == "leviathan":
			rig.set("manual", true)
			rig.set("auto_laser", false)
			rig.set("auto_roles", false)
		holder.add_child(rig)
		var sig := DeathFracture._rig_signature(rig)
		var tpl := DeathFracture._build_template(rig, sig)
		if not sig.is_empty() and DeathFracture._geo.has(sig):
			var src_parts: Array = DeathFracture._geo[sig]
			var clean_parts := []
			for p in src_parts:
				var cp: Dictionary = p.duplicate(false)
				cp["_gkey"] = DeathFracture._geo_key(p)
				for lk in DeathFracture._LIGHT_KEYS:
					cp.erase(lk)
				clean_parts.append(cp)
			cooked_geo[sig] = clean_parts
			print("[cook][frac]  %-15s sig=%s parts=%d" % [name, sig, clean_parts.size()])
		holder.free()

	var out_path := Cooked.COOKED_ROOT + "/enemies/death_fracture_geo.res"
	var err := _save_bundle("death_fracture_geo", {"geo": cooked_geo}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][frac]  saved %d enemy fracture tables in %.1f ms -> %s" % [
		cooked_geo.size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "signatures": cooked_geo.size(), "ms": snappedf(ms, 0.1)}


# ===================================================== 6. Rig Template Caches

func _cook_rig_caches() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var bc_paths := [
		"res://core/body_colliders.gd",
		"res://runtime/characters/vesper/design/core/body_colliders.gd",
		"res://runtime/enemies/mobs/arc_sentinel/design/core/body_colliders.gd",
		"res://runtime/enemies/mobs/wheel_sentry/design/core/body_colliders.gd",
		"res://runtime/enemies/mobs/mech_duelist/design/core/body_colliders.gd",
		"res://runtime/enemies/mobs/shard_phantom/design/core/body_colliders.gd",
		"res://runtime/enemies/bosses/phase_boss/design/core/body_colliders.gd",
		"res://runtime/enemies/bosses/leviathan/design/core/body_colliders.gd",
	]
	var bv_paths := [
		"res://core/body_vision.gd",
		"res://runtime/characters/vesper/design/core/body_vision.gd",
		"res://runtime/enemies/mobs/arc_sentinel/design/core/body_vision.gd",
		"res://runtime/enemies/mobs/wheel_sentry/design/core/body_vision.gd",
		"res://runtime/enemies/mobs/mech_duelist/design/core/body_vision.gd",
		"res://runtime/enemies/mobs/shard_phantom/design/core/body_vision.gd",
		"res://runtime/enemies/bosses/phase_boss/design/core/body_vision.gd",
		"res://runtime/enemies/bosses/leviathan/design/core/body_vision.gd",
	]

	var rigs := [
		["vesper", "res://runtime/characters/vesper/design/integration/campaign_rig.gd", false],
		["arc_sentinel", "res://runtime/enemies/mobs/arc_sentinel/design/scripts/ch/arc_sentinel.gd", false],
		["wheel_sentry", "res://runtime/enemies/mobs/wheel_sentry/design/scenes/ranged/wheel_sentry_model.tscn", true],
		["mech_duelist", "res://runtime/enemies/mobs/mech_duelist/design/src/enemies/duelist/duelist_combat_rig.gd", false],
		["shard_phantom", "res://runtime/enemies/mobs/shard_phantom/design/scripts/character.gd", false],
		["phase_boss", "res://runtime/enemies/bosses/phase_boss/design/src/enemies/phase_boss/phase_boss_combat.gd", false],
	]
	for entry in rigs:
		var rname: String = String(entry[0])
		var path: String = String(entry[1])
		var is_scn: bool = bool(entry[2])
		if not ResourceLoader.exists(path):
			continue
		var res = load(path)
		if res == null:
			continue
		var holder := Node3D.new()
		root.add_child(holder)
		var rig: Node3D = res.instantiate() if is_scn else res.new()
		if rname == "vesper":
			rig.set("auto_step", false)
		holder.add_child(rig)
		if rig.has_method("hit_parts"):
			rig.call("hit_parts")
		if rig.has_method("body_colliders"):
			rig.call("body_colliders")
		if rig.has_method("body_bounding_sphere"):
			rig.call("body_bounding_sphere")
		if rig.has_method("_ensure_body_vision"):
			rig.call("_ensure_body_vision")
		if rname == "arc_sentinel":
			var sub_rig = rig.get("rig")
			if sub_rig != null:
				if sub_rig.has_method("body_colliders"):
					sub_rig.call("body_colliders")
				if sub_rig.has_method("body_bounding_sphere"):
					sub_rig.call("body_bounding_sphere")
		holder.free()

	var bc_all := {}
	for p in bc_paths:
		if not ResourceLoader.exists(p):
			continue
		var sc = load(p)
		if sc == null:
			continue
		var tc: Variant = sc.get("_template_cache")
		if tc is Dictionary:
			for k in (tc as Dictionary).keys():
				if not bc_all.has(k):
					bc_all[k] = tc[k]

	var bv_all := {}
	for p in bv_paths:
		if not ResourceLoader.exists(p):
			continue
		var sc = load(p)
		if sc == null:
			continue
		var tc: Variant = sc.get("_template_cache")
		if tc is Dictionary:
			for k in (tc as Dictionary).keys():
				if not bv_all.has(k):
					bv_all[k] = tc[k]

	var out_path := Cooked.bundle_path("enemies/rig_caches.res")
	var err := _save_bundle("rig_caches", {"body_colliders": bc_all, "body_vision": bv_all}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][rigs]  cached %d BodyColliders + %d BodyVision templates in %.1f ms -> %s" % [
		bc_all.size(), bv_all.size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "body_colliders": bc_all.size(), "body_vision": bv_all.size(), "ms": snappedf(ms, 0.1)}


# ===================================================== 7. Rooftop Parkour Assets

func _cook_rooftop_assets() -> Dictionary:
	var results := {}
	results["vehicle_textures"] = _cook_rooftop_vehicle_textures()
	results["vehicle_truck"] = _cook_rooftop_vehicle(
		"vehicle_truck",
		"res://runtime/levels/rooftop_parkour/vehicles/truck/truck.tscn",
		["_deck", "_flames", "_detail_meshes", "_main_meshes", "_flame_roots",
			"_flame_mats", "_pod_lights", "_headlights", "_tri_count"]
	)
	results["vehicle_police"] = _cook_rooftop_vehicle(
		"vehicle_police",
		"res://runtime/levels/rooftop_parkour/vehicles/police/police.tscn",
		["_mats", "_alert_mats", "_under_mats", "_flame_mats", "_alert_lights",
			"_under_lights", "_spots", "_body", "_detail", "_flames", "_lights",
			"_tail_light", "_tail_glow_mat", "_tri_total"]
	)
	results["vehicle_sedan"] = _cook_rooftop_vehicle(
		"vehicle_sedan",
		"res://runtime/levels/rooftop_parkour/vehicles/sedan/sedan.tscn",
		["_body", "_detail", "_flames", "_flame_lights", "_hover_light",
			"_glow_mats", "_flame_mats", "_tri_count"]
	)
	results["vehicle_luxury"] = _cook_rooftop_vehicle(
		"vehicle_luxury",
		"res://runtime/levels/rooftop_parkour/vehicles/luxury/luxury.tscn",
		["_mats", "_body", "_details", "_interior", "_flames", "_flame_meshes", "_tri_count"]
	)
	results["city_textures"] = _cook_rooftop_city_textures()
	results["city_screen_atlas"] = _cook_rooftop_city_screen_atlas()
	results["lower_archetypes"] = _cook_rooftop_lower_archetypes()
	results["city_backdrop"] = _cook_rooftop_city_backdrop()
	results["city_far_skyline"] = _cook_rooftop_far_skyline()
	results["city_landmarks"] = _cook_rooftop_city_landmarks()
	results["central_textures"] = _cook_rooftop_central_textures()
	results["central_deck"] = _cook_rooftop_central_deck()
	return results


func _cook_rooftop_vehicle_textures() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/vehicles/vehicle_textures.gd")
	if sc == null:
		return {"ok": false}
	var kinds := [
		"metal_armor", "carbon_fiber", "brushed_metal", "antislip_deck",
		"warning_stripe", "corrugated_cargo", "police_armor",
	]
	var sets := {}
	for k in kinds:
		var ts: Dictionary = sc.call("get_texture_set", k)
		var entry := {}
		for slot in ["albedo", "normal", "roughness"]:
			var tex: Variant = ts.get(slot)
			if tex is Texture2D:
				entry[slot] = (tex as Texture2D).get_image()
		sets[k] = entry
	var out_path := Cooked.bundle_path("rooftop/vehicle_textures.res")
	var err := _save_bundle("rooftop_vehicle_textures", {"sets": sets}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  vehicle_textures (%d sets) in %.1f ms -> %s" % [
		sets.size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "sets": sets.size(), "ms": snappedf(ms, 0.1)}


func _cook_rooftop_vehicle(id: String, scn_path: String, field_names: Array) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var ps = load(scn_path)
	if ps == null:
		printerr("[cook][roof] Missing vehicle scene: %s" % scn_path)
		return {"ok": false}
	var v: Node3D = ps.instantiate()
	root.add_child(v)

	var holder := Node3D.new()
	holder.name = id + "_cooked"
	for c in v.get_children():
		v.remove_child(c)
		holder.add_child(c)

	var fix_stats := MeshFixer.fix_subtree(holder)
	var mat_index := Cooked.index_scene_materials(holder)
	var fields := {}
	for fn in field_names:
		fields[fn] = Cooked.encode_value(v.get(fn), holder, mat_index)
	var extra := {}
	if id == "vehicle_sedan":
		var hl: Variant = v.get("_hover_light")
		if hl is Node and (hl as Node).has_meta("spot"):
			extra["hover_spot"] = Cooked.encode_value((hl as Node).get_meta("spot"), holder, mat_index)

	var err_s := _save_packed(holder, Cooked.bundle_path("rooftop/%s.scn" % id))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle(id, {"fields": fields, "extra": extra, "script_nodes": script_nodes},
		Cooked.bundle_path("rooftop/%s_meta.res" % id))

	holder.free()
	v.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  %-18s cooked in %6.1f ms | meshes=%d fixed=%d tris=%d" % [
		id, ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"], fix_stats["total_tris"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


func _cook_rooftop_city_textures() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/city/city_materials.gd")
	if sc == null:
		return {"ok": false}
	sc.call("build")
	var raw_tex: Variant = sc.get("_textures")
	var imgs := {}
	if raw_tex is Dictionary:
		for k in (raw_tex as Dictionary).keys():
			var t: Variant = raw_tex[k]
			if t is Texture2D:
				imgs[String(k)] = (t as Texture2D).get_image()
	var out_path := Cooked.bundle_path("rooftop/city_textures.res")
	var err := _save_bundle("rooftop_city_textures", {"images": imgs}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  city_textures (%d images) in %.1f ms -> %s" % [
		imgs.size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "images": imgs.size(), "ms": snappedf(ms, 0.1)}


func _cook_rooftop_city_screen_atlas() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/city/city_media.gd")
	if sc == null:
		return {"ok": false}
	var tex: Variant = sc.call("_build_screen_atlas")
	var img: Image = (tex as Texture2D).get_image() if tex is Texture2D else null
	if img == null or img.is_empty():
		return {"ok": false}
	var out_path := Cooked.bundle_path("rooftop/city_screen_atlas.res")
	var err := _save_bundle("rooftop_city_screen_atlas", {"image": img}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  city_screen_atlas (%dx%d) in %.1f ms -> %s" % [
		img.get_width(), img.get_height(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "ms": snappedf(ms, 0.1)}


func _cook_rooftop_lower_archetypes() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/city/lower/lower_archetypes.gd")
	if sc == null:
		return {"ok": false}
	var templates: Variant = sc.get("_templates")
	if not (templates is Dictionary) or (templates as Dictionary).is_empty():
		templates = sc.call("_make_templates")
	var out_path := Cooked.bundle_path("rooftop/lower_archetypes.res")
	var err := _save_bundle("rooftop_lower_archetypes", {"templates": templates}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  lower_archetypes (%d variants) in %.1f ms -> %s" % [
		(templates as Dictionary).size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "variants": (templates as Dictionary).size(), "ms": snappedf(ms, 0.1)}


func _cook_rooftop_city_backdrop() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/city/city_backdrop.gd")
	if sc == null:
		return {"ok": false}
	var upper_m: Material = sc.call("make_material", true)
	var lower_m: Material = sc.call("make_material", false)
	var res: Dictionary = sc.call("build", upper_m, lower_m, false, null)
	var holder := Node3D.new()
	holder.name = "CityBackdropNoCentral"
	holder.add_child(res["upper_root"])
	holder.add_child(res["lower_root"])
	var err := _save_packed(holder, Cooked.bundle_path("rooftop/city_backdrop_no_central.scn"))
	var lower_root: Node3D = res["lower_root"]
	holder.remove_child(lower_root)
	lower_root.owner = null
	var err_l := _save_packed(lower_root, Cooked.bundle_path("rooftop/city_backdrop_lower.scn"))
	lower_root.free()
	holder.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	var ok := err == OK and err_l == OK
	print("[cook][roof]  city_backdrop_no_central (+lower) in %.1f ms -> %s" % [
		ms, "OK" if ok else error_string(err if err != OK else err_l)])
	return {"ok": ok, "ms": snappedf(ms, 0.1)}


func _cook_rooftop_far_skyline() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/city/far_skyline.gd")
	if sc == null:
		return {"ok": false}
	var mi: Node = sc.call("build")
	var err := _save_packed(mi, Cooked.bundle_path("rooftop/city_far_skyline.scn"))
	mi.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  city_far_skyline in %.1f ms -> %s" % [
		ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "ms": snappedf(ms, 0.1)}


func _cook_rooftop_city_landmarks() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var bd = load("res://runtime/levels/rooftop_parkour/city/city_backdrop.gd")
	var sc = load("res://runtime/levels/rooftop_parkour/city/city_landmarks.gd")
	if bd == null or sc == null:
		return {"ok": false}
	var node: Node = sc.call("build", bd.call("make_material", true))
	var err := _save_packed(node, Cooked.bundle_path("rooftop/city_landmarks.scn"))
	node.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  city_landmarks in %.1f ms -> %s" % [
		ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "ms": snappedf(ms, 0.1)}


func _cook_rooftop_central_textures() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/central/central.gd")
	if sc == null:
		return {"ok": false}
	var inst = sc.new()
	var n_fine: ImageTexture = inst.call("_make_normal_texture", 96, 10, 4, 3.0, 1.0, 17)
	var n_coarse: ImageTexture = inst.call("_make_normal_texture", 96, 5, 4, 1.0, 1.0, 91)
	inst.free()

	var fn_shape := FastNoiseLite.new()
	fn_shape.seed = 20261204
	fn_shape.noise_type = FastNoiseLite.TYPE_CELLULAR
	fn_shape.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	fn_shape.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	fn_shape.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_shape.fractal_octaves = 3
	fn_shape.fractal_lacunarity = 2.05
	fn_shape.fractal_gain = 0.52
	fn_shape.frequency = 0.125
	var shape_slices: Array = fn_shape.get_seamless_image_3d(48, 24, 48, true)

	var fn_det := FastNoiseLite.new()
	fn_det.seed = 909173
	fn_det.noise_type = FastNoiseLite.TYPE_CELLULAR
	fn_det.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	fn_det.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	fn_det.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_det.fractal_octaves = 3
	fn_det.frequency = 0.21
	var det_slices: Array = fn_det.get_seamless_image_3d(32, 24, 32, true)

	var fn_w := FastNoiseLite.new()
	fn_w.seed = 55119
	fn_w.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fn_w.fractal_type = FastNoiseLite.FRACTAL_FBM
	fn_w.fractal_octaves = 4
	fn_w.frequency = 0.032
	var weather_img: Image = fn_w.get_seamless_image(128, 128, false, false, 0.45)

	var payload := {
		"normal_fine": n_fine.get_image() if n_fine != null else null,
		"normal_coarse": n_coarse.get_image() if n_coarse != null else null,
		"vol_shape_slices": shape_slices,
		"vol_detail_slices": det_slices,
		"vol_weather_img": weather_img,
	}
	var out_path := Cooked.bundle_path("rooftop/central_textures.res")
	var err := _save_bundle("rooftop_central_textures", payload, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  central_textures in %.1f ms -> %s" % [
		ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "ms": snappedf(ms, 0.1)}


func _cook_rooftop_central_deck() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var sc = load("res://runtime/levels/rooftop_parkour/central/antenna_deck.gd")
	if sc == null:
		return {"ok": false}
	var deck: Dictionary = sc.call("build")
	var deck_node: Node3D = deck["node"]
	root.add_child(deck_node)
	var protected := {}
	Cooked.collect_referenced_nodes(deck, deck_node, protected)
	var fix_stats := MeshFixer.fix_subtree(deck_node, protected)
	var mat_index := Cooked.index_scene_materials(deck_node)
	var encoded_meta: Dictionary = Cooked.encode_value(deck, deck_node, mat_index)
	root.remove_child(deck_node)
	var err_s := _save_packed(deck_node, Cooked.bundle_path("rooftop/central_deck.scn"))
	var script_nodes := Cooked.capture_script_nodes(deck_node, mat_index)
	var err_m := _save_bundle("rooftop_central_deck", {
		"meta": encoded_meta, "script_nodes": script_nodes
	}, Cooked.bundle_path("rooftop/central_deck_meta.res"))
	deck_node.free()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][roof]  central_deck cooked in %.1f ms | meshes=%d fixed=%d" % [
		ms, fix_stats["meshes_checked"], fix_stats["surfaces_fixed"]])
	return {"ok": err_s == OK and err_m == OK, "ms": snappedf(ms, 0.1), "mesh_stats": fix_stats}


# ===================================================== 8. Shader Materials

func _cook_shader_materials() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var by_key := {}
	var add_mat := func(m: Material) -> void:
		if m == null:
			return
		var k := ShaderPrewarmer.material_key(m)
		if not k.is_empty() and not by_key.has(k):
			by_key[k] = m
	var scan_scn := func(scn_path: String) -> void:
		if not ResourceLoader.exists(scn_path):
			return
		var ps := ResourceLoader.load(scn_path) as PackedScene
		if ps == null:
			return
		var inst := ps.instantiate()
		if inst == null:
			return
		_collect_unique_mats(inst, by_key)
		inst.free()

	scan_scn.call(Cooked.character_scene_path("vesper"))
	for e in ["arc_sentinel", "wheel_sentry", "phase_boss", "mech_duelist"]:
		scan_scn.call(Cooked.enemy_scene_path(e))
	for spec in ARENA_SPECS:
		scan_scn.call(Cooked.scene_path(String(spec["id"])))
	for roof_scn in [
		"rooftop/vehicle_truck.scn",
		"rooftop/vehicle_police.scn",
		"rooftop/vehicle_sedan.scn",
		"rooftop/vehicle_luxury.scn",
		"rooftop/city_backdrop_no_central.scn",
		"rooftop/city_far_skyline.scn",
		"rooftop/city_landmarks.scn",
		"rooftop/central_deck.scn",
	]:
		scan_scn.call(Cooked.bundle_path(roof_scn))

	# Additional procedural enemy & rooftop_parkour module materials (for Tier 2 startup warmup).
	for extra_rig_path in [
		"res://runtime/enemies/mobs/shard_phantom/design/scripts/character.gd",
		"res://runtime/enemies/bosses/leviathan/design/scripts/boss/boss.gd",
	]:
		if ResourceLoader.exists(extra_rig_path):
			var sc = load(extra_rig_path)
			if sc != null:
				var holder := Node3D.new()
				root.add_child(holder)
				var rig: Node3D = sc.new()
				if extra_rig_path.contains("leviathan"):
					rig.set("manual", true)
					rig.set("auto_laser", false)
					rig.set("auto_roles", false)
				holder.add_child(rig)
				_collect_unique_mats(holder, by_key)
				holder.free()

	var cm_sc = load("res://runtime/levels/rooftop_parkour/city/city_materials.gd")
	if cm_sc != null:
		var cm_dict: Variant = cm_sc.call("build")
		if cm_dict is Dictionary:
			for m in (cm_dict as Dictionary).values():
				if m is Material:
					add_mat.call(m)
		add_mat.call(cm_sc.call("upper_material", false))
		add_mat.call(cm_sc.call("upper_material", true))
		add_mat.call(cm_sc.call("backdrop_material"))
		add_mat.call(cm_sc.call("far_chunk_material"))
	var cmed_sc = load("res://runtime/levels/rooftop_parkour/city/city_media.gd")
	if cmed_sc != null:
		add_mat.call(cmed_sc.call("material"))
	var cen_sc = load("res://runtime/levels/rooftop_parkour/central/central.gd")
	if cen_sc != null:
		var cen = cen_sc.new()
		cen.call("_build_materials")
		var cmats: Variant = cen.get("_mats")
		if cmats is Dictionary:
			for m in (cmats as Dictionary).values():
				if m is Material:
					add_mat.call(m)
		cen.free()
	var riv_sc = load("res://runtime/levels/rooftop_parkour/river/river.gd")
	if riv_sc != null:
		var riv = riv_sc.new()
		if riv.has_method("_build_water_material"):
			var wm = riv.call("_build_water_material")
			if wm is Material:
				add_mat.call(wm)
		riv.free()

	add_mat.call(DeathFracture._cap_material())
	var bs = load("res://core/blade_scorch.gd")
	if bs != null:
		add_mat.call(bs.call("ensure_material"))

	# Compute deterministic SHA-256 fingerprint across all runtime & core shader sources.
	var shader_paths_set := {}
	_scan_shader_sources("res://runtime", shader_paths_set)
	_scan_shader_sources("res://core", shader_paths_set)
	var shader_paths: Array[String] = []
	for p in shader_paths_set.keys():
		shader_paths.append(String(p))
	shader_paths.sort()
	var hctx := HashingContext.new()
	hctx.start(HashingContext.HASH_SHA256)
	for sp in shader_paths:
		hctx.update(sp.to_utf8_buffer())
		hctx.update(PackedByteArray([0]))
		if FileAccess.file_exists(sp):
			hctx.update(FileAccess.get_file_as_bytes(sp))
		hctx.update(PackedByteArray([10]))
	var cooked_shader_hash := hctx.finish().hex_encode()

	var unique_mats: Array = []
	for k in by_key.keys():
		unique_mats.append(by_key[k])
	var out_path := ShaderPrewarmer.SHADERS_PATH
	var err := _save_bundle("shader_materials", {
		"materials": unique_mats,
		"shader_paths": shader_paths,
		"cooked_shader_hash": cooked_shader_hash,
	}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][shdr]  collected %d unique shader pipelines (%d shader files, hash=%s) in %.1f ms -> %s" % [
		unique_mats.size(), shader_paths.size(), cooked_shader_hash.substr(0, 12),
		ms, "OK" if err == OK else error_string(err)])
	return {
		"ok": err == OK,
		"pipelines": unique_mats.size(),
		"shader_files": shader_paths.size(),
		"cooked_shader_hash": cooked_shader_hash,
		"ms": snappedf(ms, 0.1),
	}


func _scan_shader_sources(dir_path: String, out: Dictionary) -> void:
	var da := DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var fname := da.get_next()
	while not fname.is_empty():
		if not fname.begins_with("."):
			var full := dir_path.path_join(fname)
			if da.current_is_dir():
				if full != Cooked.COOKED_ROOT:
					_scan_shader_sources(full, out)
			elif fname.ends_with(".gdshader") or fname.ends_with(".gdshaderinc"):
				out[full] = true
		fname = da.get_next()
	da.list_dir_end()


func _collect_unique_mats(node: Node, by_key: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override != null:
			var k := ShaderPrewarmer.material_key(mi.material_override)
			if not k.is_empty() and not by_key.has(k):
				by_key[k] = mi.material_override
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var sov := mi.get_surface_override_material(s)
				if sov != null:
					var ks := ShaderPrewarmer.material_key(sov)
					if not ks.is_empty() and not by_key.has(ks):
						by_key[ks] = sov
				var sm := mi.mesh.surface_get_material(s)
				if sm != null:
					var k := ShaderPrewarmer.material_key(sm)
					if not k.is_empty() and not by_key.has(k):
						by_key[k] = sm
	elif node is MultiMeshInstance3D:
		var mmi := node as MultiMeshInstance3D
		if mmi.material_override != null:
			var k := ShaderPrewarmer.material_key(mmi.material_override)
			if not k.is_empty() and not by_key.has(k):
				by_key[k] = mmi.material_override
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			for s in mmi.multimesh.mesh.get_surface_count():
				var sm2 := mmi.multimesh.mesh.surface_get_material(s)
				if sm2 != null:
					var k2 := ShaderPrewarmer.material_key(sm2)
					if not k2.is_empty() and not by_key.has(k2):
						by_key[k2] = sm2
	for child in node.get_children():
		_collect_unique_mats(child, by_key)
