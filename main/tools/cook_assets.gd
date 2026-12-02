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

const AUDIO_EPISODES := {
	"act": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"sentry_break", "laser", "slam", "death", "player_death", "chime", "ping", "gaze_alert"],
	"cargo": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"laser", "slam", "death", "player_death", "chime", "ping",
		"fabricator_servo", "fabricator_contact", "fabricator_transfer",
		"cargo_alarm", "cargo_radio"],
	"city": ["step", "swing_light", "swing_heavy", "arrow_whistle", "arrow_hit",
		"clang", "parry", "hit", "qi", "qi_loop", "shuriken_fly", "sentry_charge",
		"sentry_break", "laser", "slam", "death", "player_death", "chime", "ping"],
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
	{"id": "galleria_height_test", "script": "res://runtime/levels/galleria/encounter/arena.gd", "args": [true], "batch": true},
	{"id": "neon_district", "script": "res://runtime/levels/city/encounter/arena.gd", "args": [], "batch": true},
	{"id": "panopticon", "script": "res://runtime/levels/panopticon/arena/panopticon_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "black_market_freight_salvage", "script": "res://runtime/levels/warehouse/arena/warehouse_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "night_ward", "script": "res://runtime/levels/ward/arena/ward_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "hangar", "script": "res://runtime/levels/hangar/arena/hangar_arena.gd", "args": [Vector3.ZERO], "batch": true},
	{"id": "neon_alley", "script": "res://runtime/levels/act/arena/arena.gd", "args": ["alley", Vector3.ZERO], "batch": true},
	{"id": "rain_plaza", "script": "res://runtime/levels/act/arena/arena.gd", "args": ["plaza", Vector3.ZERO], "batch": true},
	{"id": "city_street", "script": "res://runtime/levels/city_street/arena/street_arena.gd", "args": [], "batch": true},
	{"id": "roof_entry", "script": "res://runtime/levels/roof_entry/arena/roof_arena.gd", "args": [], "batch": true},
	{"id": "antenna_plaza", "script": "res://runtime/levels/shadow_chamber/arena/antenna_arena.gd", "args": [], "batch": true},
	{"id": "shadow_chamber", "script": "res://runtime/levels/shadow_chamber/arena/arena.gd", "args": ["chamber", Vector3.ZERO], "batch": true},
]

const VARIANTS := 4


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var t_total := Time.get_ticks_usec()
	_ensure_dirs()
	var only := ""
	for arg in OS.get_cmdline_user_args():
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
		print("[cook] === 1/4 Cooking audio banks ===")
		summary["audio"] = {}
		for ep in AUDIO_EPISODES.keys():
			summary["audio"][ep] = _cook_audio(ep, AUDIO_EPISODES[ep])

		print("[cook] === 2/4 Cooking player character (Vesper) ===")
		summary["characters"] = {"vesper": _cook_vesper()}

		print("[cook] === 3/4 Cooking enemy rigs ===")
		summary["enemies"] = {
			"arc_sentinel": _cook_arc_sentinel(),
			"wheel_sentry": _cook_wheel_sentry(),
			"phase_boss": _cook_phase_boss(),
			"mech_duelist": _cook_mech_duelist(),
		}

	print("[cook] === 4/6 Cooking level scenes%s ===" % ("" if only.is_empty() else " (only: %s)" % only))
	for spec in ARENA_SPECS:
		if only.is_empty() or spec["id"] == only:
			summary["scenes"][spec["id"]] = _cook_arena(spec)

	if only.is_empty():
		print("[cook] === 5/6 Cooking enemy death-fracture geometry cache ===")
		summary["death_fracture"] = _cook_death_fracture()

		print("[cook] === 6/6 Collecting unique materials for startup shader precompilation ===")
		summary["shaders"] = _cook_shader_materials()

	var total_ms := (Time.get_ticks_usec() - t_total) / 1000.0
	summary["total_cook_ms"] = snappedf(total_ms, 0.1)

	var mf := FileAccess.open(manifest_path, FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(summary, "  "))
		mf.close()
	print("[cook] DONE in %.1f ms -> %s" % [total_ms, manifest_path])
	quit(0)


func _ensure_dirs() -> void:
	for sub in ["audio", "characters", "enemies", "scenes", "shaders"]:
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

	var err_s := _save_packed(holder, Cooked.enemy_scene_path("arc_sentinel"))
	var script_nodes := Cooked.capture_script_nodes(holder, mat_index)
	var err_m := _save_bundle("arc_sentinel", {"fields": fields, "extra": {}, "script_nodes": script_nodes}, Cooked.enemy_meta_path("arc_sentinel"))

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

func _cook_arena(spec: Dictionary) -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var lid: String = String(spec["id"])
	var sc = load(String(spec["script"]))
	if sc == null:
		printerr("[cook] Missing arena script: %s" % spec["script"])
		return {"ok": false}
	var arena: Dictionary = sc.callv("build", spec["args"])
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
	var script_nodes := Cooked.capture_script_nodes(arena_node, mat_index)
	var err_m := _save_bundle("arena", {"id": lid, "meta": encoded_meta, "script_nodes": script_nodes}, Cooked.scene_meta_path(lid))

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


# ===================================================== 6. Shader Materials

func _cook_shader_materials() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var by_key := {}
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

	var cap_mat: Material = DeathFracture._cap_material()
	if cap_mat != null:
		by_key[ShaderPrewarmer.material_key(cap_mat)] = cap_mat
	var bs = load("res://core/blade_scorch.gd")
	if bs != null:
		var smat: Material = bs.call("ensure_material")
		if smat != null:
			by_key[ShaderPrewarmer.material_key(smat)] = smat

	var unique_mats: Array = []
	for k in by_key.keys():
		unique_mats.append(by_key[k])
	var out_path := ShaderPrewarmer.SHADERS_PATH
	var err := _save_bundle("shader_materials", {"materials": unique_mats}, out_path)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("[cook][shdr]  collected %d unique shader pipelines in %.1f ms -> %s" % [
		unique_mats.size(), ms, "OK" if err == OK else error_string(err)])
	return {"ok": err == OK, "pipelines": unique_mats.size(), "ms": snappedf(ms, 0.1)}


func _collect_unique_mats(node: Node, by_key: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override != null:
			var k := ShaderPrewarmer.material_key(mi.material_override)
			if not k.is_empty() and not by_key.has(k):
				by_key[k] = mi.material_override
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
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
	for child in node.get_children():
		_collect_unique_mats(child, by_key)
