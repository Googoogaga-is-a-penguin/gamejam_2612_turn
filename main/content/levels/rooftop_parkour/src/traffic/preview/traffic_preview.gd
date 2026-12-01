extends Node3D
## Traffic-only preview / capture harness.
##
## Run from the built project:
##   DISPLAY=:10 godot --path main \
##     res://runtime/levels/rooftop_parkour/traffic/preview/traffic_preview.tscn -- \
##     --out=/tmp/opencode/rooftop/renders/traffic --bench=6
##
## Headless logic check:
##   godot --headless --path main <same scene> -- --logic

const U := 1.0 / 0.547
const TrafficScene := preload("res://rooftop_parkour/src/traffic/traffic_root.tscn")

const DEFAULT_OUT := "/tmp/opencode/rooftop/renders/traffic"

const VEHICLE_SCENES := {
	"sedan": "res://rooftop_parkour/src/vehicles/sedan/sedan.tscn",
	"luxury": "res://rooftop_parkour/src/vehicles/luxury/luxury.tscn",
	"truck": "res://rooftop_parkour/src/vehicles/truck/truck.tscn",
	"police": "res://rooftop_parkour/src/vehicles/police/police.tscn",
}

var _traffic: Node3D
var _cam: Camera3D
var _out := DEFAULT_OUT
var _bench_seconds := 6.0
var _bench_scaling := 1.0
var _do_shots := true
var _logic_only := false
var _captured: Array = []
var _frame_times: Array = []
var _last_usec := 0
var _bench_t := 0.0
var _bench_on := false
var _bench_started := false


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.trim_prefix("--out=")
		elif a.begins_with("--bench="):
			_bench_seconds = float(a.trim_prefix("--bench="))
		elif a.begins_with("--bench-scaling="):
			_bench_scaling = clampf(float(a.trim_prefix("--bench-scaling=")), 0.5, 1.0)
		elif a == "--no-shots":
			_do_shots = false
		elif a == "--logic":
			_logic_only = true
	DirAccess.make_dir_recursive_absolute(_out)
	if "--skip-warmup" in OS.get_cmdline_user_args():
		var ts := get_node_or_null("/root/TurnSession")
		if ts != null and ts.get("shader_prewarmer") != null:
			ts.shader_prewarmer.pause_startup()
	if DisplayServer.get_name() != "headless":
		var win := get_window()
		if win.mode == Window.MODE_FULLSCREEN or win.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
			win.mode = Window.MODE_WINDOWED
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		win.size = Vector2i(1600, 900)
		win.position = Vector2i(80, 60)
		for i in range(12):
			await get_tree().process_frame
			if win.size == Vector2i(1600, 900):
				break
			win.size = Vector2i(1600, 900)

	_setup_environment()
	_traffic = TrafficScene.instantiate()
	_traffic.name = "Traffic"
	add_child(_traffic)

	_cam = Camera3D.new()
	_cam.name = "PreviewCam"
	_cam.fov = 55.0
	_cam.near = 0.15
	_cam.far = 30000.0
	add_child(_cam)
	_cam.current = true

	for i in range(6):
		await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		print("[preview] window=", get_window().size, " viewport=", get_viewport().size)

	if _logic_only:
		_run_logic_check()
		get_tree().quit()
		return
	if _do_shots:
		await _run_shots()
	if _bench_seconds > 0.0:
		await _run_bench()
	_write_manifest()
	get_tree().quit()


func _process(dt: float) -> void:
	if _bench_on:
		var now := Time.get_ticks_usec()
		if _last_usec > 0:
			_frame_times.append(float(now - _last_usec) / 1000.0)
		_last_usec = now
		_bench_t += dt


# ------------------------------------------------------------------ environment
func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.012, 0.022, 0.045)
	sky_mat.sky_horizon_color = Color(0.10, 0.075, 0.10)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.008, 0.010, 0.016)
	sky_mat.ground_horizon_color = Color(0.06, 0.05, 0.075)
	sky_mat.sun_angle_max = 20.0
	sky_mat.sun_curve = 0.08
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.55
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.05
	env.glow_enabled = true
	env.glow_intensity = 1.15
	env.glow_bloom = 0.20
	env.glow_hdr_threshold = 0.85
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.fog_enabled = true
	env.fog_light_color = Color(0.055, 0.07, 0.10)
	env.fog_light_energy = 0.65
	env.fog_density = 0.00045
	env.fog_sky_affect = 0.65
	env.ssao_enabled = true
	env.ssao_radius = 2.2
	env.ssao_intensity = 1.4
	env.ssr_enabled = true
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.12
	env.ssr_fade_out = 2.2
	env.ssr_depth_tolerance = 0.35
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.06
	env.adjustment_saturation = 1.05
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-52, 28, 0)
	moon.light_color = Color(0.45, 0.58, 0.85)
	moon.light_energy = 0.50
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 160.0 * U
	add_child(moon)

	# River surface (reflects the convoy and neon).
	var river := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(5200.0, 2600.0) * U
	river.mesh = plane
	river.position = Vector3(0.0, -8.0 * U, 2600.0 * U)
	var water_mat := ShaderMaterial.new()
	water_mat.shader = _water_shader()
	river.material_override = water_mat
	river.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(river)

	# C building + roof (player looks down from z=1988, y=77).
	_box(Vector3(0, 38.5, 1968), Vector3(40, 77, 40), Color(0.08, 0.09, 0.11), 0.9)
	_box(Vector3(0, 77.0, 1968), Vector3(41, 0.8, 41), Color(0.13, 0.14, 0.16), 0.8)
	_box(Vector3(0, 77.6, 1948.2), Vector3(41, 1.2, 0.5), Color(0.10, 0.11, 0.13), 0.75)
	# A/B roofs behind, a few upper-city silhouettes for parallax.
	_box(Vector3(0, 40, 1800), Vector3(60, 80, 60), Color(0.06, 0.07, 0.09), 0.95)
	_box(Vector3(0, 37.5, 1876), Vector3(15, 75, 80), Color(0.07, 0.08, 0.10), 0.95)
	for spec in [
		[-640, 90, 3220, 150, 180, 80],
		[760, 120, 3350, 180, 240, 120],
		[520, 105, 3150, 120, 210, 110],
		[-300, 130, 3560, 140, 260, 120],
		[300, 150, 3800, 200, 300, 140],
		[900, 140, 4050, 260, 280, 180],
		[-1250, 120, 3800, 220, 240, 180],
	]:
		_box(Vector3(spec[0], spec[4] * 0.5, spec[2]), Vector3(spec[3], spec[4], spec[5]),
			Color(0.055, 0.065, 0.085), 0.9)

	var bank := MeshInstance3D.new()
	var bank_mesh := BoxMesh.new()
	bank_mesh.size = Vector3(4000, 18, 26) * U
	bank.mesh = bank_mesh
	bank.position = Vector3(0, 1.0 * U, 2005.0 * U)
	var bank_mat := StandardMaterial3D.new()
	bank_mat.albedo_color = Color(0.07, 0.075, 0.08)
	bank_mat.roughness = 0.9
	bank.material_override = bank_mat
	add_child(bank)

	var key := OmniLight3D.new()
	key.position = Vector3(0, 86.0, 1970.0) * U
	key.light_color = Color(0.55, 0.72, 1.0)
	key.light_energy = 2.2
	key.omni_range = 55.0 * U
	key.shadow_enabled = false
	add_child(key)
	var key2 := OmniLight3D.new()
	key2.position = Vector3(-38.0, 78.0, 1998.0) * U
	key2.light_color = Color(1.0, 0.45, 0.22)
	key2.light_energy = 2.4
	key2.omni_range = 52.0 * U
	add_child(key2)
	var fill := OmniLight3D.new()
	fill.position = Vector3(0.0, 72.0, 2000.0) * U
	fill.light_color = Color(0.62, 0.78, 1.0)
	fill.light_energy = 12.0
	fill.omni_range = 75.0 * U
	add_child(fill)
	var fill2 := OmniLight3D.new()
	fill2.position = Vector3(-45.0, 69.0, 1994.0) * U
	fill2.light_color = Color(1.0, 0.62, 0.36)
	fill2.light_energy = 6.0
	fill2.omni_range = 60.0 * U
	add_child(fill2)


func _box(pos_m: Vector3, size_m: Vector3, color: Color, rough: float) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size_m * U
	mi.mesh = mesh
	mi.position = pos_m * U
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	mat.metallic = 0.15
	mi.material_override = mat
	add_child(mi)


func _water_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
uniform vec4 deep : source_color = vec4(0.010, 0.022, 0.034, 1.0);
uniform vec4 sheen : source_color = vec4(0.06, 0.12, 0.17, 1.0);
varying vec3 world_pos;
float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}
float vnoise(vec2 x) {
	vec2 i = floor(x);
	vec2 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1,0)), f.x),
		mix(hash21(i + vec2(0,1)), hash21(i + vec2(1,1)), f.x), f.y);
}
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	vec2 p = world_pos.xz * 0.015;
	float n = vnoise(p) * 0.6 + vnoise(p * 2.7 + 9.0) * 0.4;
	float m = vnoise(p * 0.31 + 11.0);
	float ripple = sin(world_pos.x * 0.12 + TIME * 0.8) * 0.5 + 0.5;
	ALBEDO = mix(deep.rgb, sheen.rgb, smoothstep(0.35, 0.95, n * 0.7 + ripple * 0.3));
	METALLIC = 0.82;
	ROUGHNESS = 0.10 + 0.10 * m;
	NORMAL = normalize(NORMAL + vec3(n - 0.5, 0.0, vnoise(p * 1.7 + 3.0) - 0.5) * 0.26);
}
"""
	return sh


# ------------------------------------------------------------------ shots
func _run_shots() -> void:
	# --- C roof / boarding pass -------------------------------------------
	_traffic.paused = true
	_traffic.prepare_boarding()
	_traffic.debug_set_convoy_x(0.0)
	_traffic.advance(1.0)
	await _shot("01_c_roof_view", Vector3(0, 82.0, 1988.9), Vector3(0, 63.0, 2008), 62)
	await _shot("01c_c_layers", Vector3(0, 110.0, 1940.0), Vector3(0, 60.0, 2060.0), 78)
	# Worst-case shuttle end: leader x=120, C point x=0 must still be on the
	# last car's deck (car5 slot 120 -> deck x -8..8).
	_traffic.debug_set_convoy_x(120.0)
	_traffic.advance(0.1)
	await _shot("01d_c_edge_end", Vector3(0, 79.5, 1988.8), Vector3(0, 62.0, 2000.0), 60)
	_traffic.debug_set_convoy_x(0.0)
	_traffic.advance(0.1)
	await _shot("01b_river_reflection", Vector3(0, 22.0, 2056), Vector3(0, 58.0, 2002), 62)
	await _shot("02_boarding_truck", Vector3(13, 71.5, 1989), Vector3(0, 66.0, 2001), 48)
	await _shot("03_convoy_decks", Vector3(17, 71.0, 1994), Vector3(0, 64.0, 2004), 60)

	# --- On the deck, looking back down the convoy ------------------------
	var frame: Transform3D = _traffic.get_ride_frame()
	var cam_pos: Vector3 = frame * (Vector3(0.0, 3.4, -12.0) * U)
	var cam_tgt: Vector3 = frame * (Vector3(0.0, 0.0, 48.0) * U)
	await _shot("04_on_deck", cam_pos / U, cam_tgt / U, 62)

	# --- Four vehicle styles in one frame ---------------------------------
	_traffic.spawn_escort_police("sedan")
	_traffic.spawn_escort_police("luxury")
	_traffic.advance(9.0)
	frame = _traffic.get_ride_frame()
	await _shot("04b_vehicle_lineup", frame.origin / U + Vector3(-34, 20, -34),
		frame.origin / U + Vector3(0, 0, 4), 62)

	# --- Upper loop, 60 m above -------------------------------------------
	_traffic.release_boarding()
	_traffic.debug_set_convoy_s(700.0, "loop")
	_traffic.advance(1.0)
	frame = _traffic.get_ride_frame()
	await _shot("05_upper_loop_60m", frame.origin / U + Vector3(0, 62, -85),
		frame.origin / U, 55)
	await _shot("06_upper_loop_wide", Vector3(380, 132, 3700), Vector3(420, 64, 4050), 60)

	# --- Parallel / vertical distant flows --------------------------------
	await _shot("07_parallel_traffic", Vector3(-650, 180, 4000), Vector3(-1000, 105, 4050), 55)
	await _shot("08_vertical_traffic", Vector3(0, 180, 4800), Vector3(0, 150, 4935), 55)

	# --- Target car --------------------------------------------------------
	_traffic.spawn_target_car()
	_traffic.debug_set_convoy_s(600.0, "loop")
	var target = _traffic.get_target_car()
	_traffic.advance(3.0)
	target = _traffic.get_target_car()
	var tpos: Vector3 = target.deck_transform().origin / U
	await _shot("09_target_blue", tpos + Vector3(10, 6, -12), tpos + Vector3(0, 1, 0), 50)
	await _shot("10_target_rear", tpos + Vector3(-10, 6, 22), tpos + Vector3(0, 0, 0), 48)

	# --- Final wave --------------------------------------------------------
	var wave = _traffic.spawn_final_wave_cars()
	_traffic.advance(8.0)
	target = _traffic.get_target_car()
	tpos = target.deck_transform().origin / U
	await _shot("11_final_wave", tpos + Vector3(34, 22, 48), tpos + Vector3(0, 0, 12), 58)
	await _shot("12_final_wave_deck", tpos + Vector3(0, 4.0, 14), tpos + Vector3(0, 1, -8), 64)

	# --- Target high line + ascent ----------------------------------------
	_traffic.begin_target_high_loop()
	_traffic.advance(9.0)
	target = _traffic.get_target_car()
	tpos = target.deck_transform().origin / U
	await _shot("13_high_line", tpos + Vector3(42, 26, -34), tpos + Vector3(0, 0, 0), 55)
	_traffic.begin_target_ascent()
	_traffic.advance(26.0)
	target = _traffic.get_target_car()
	tpos = target.deck_transform().origin / U
	await _shot("14_ascent_clouds", tpos + Vector3(55, -12, -70), tpos + Vector3(0, 8, 20), 55)
	_traffic.advance(30.0)
	print("[preview] ascent progress=", _traffic.get_target_ascent_progress(),
		" arrived=", _traffic.is_target_arrived())

	# --- Static four-type lineup (visual proof of all four vehicle styles) --
	var base := Vector3(-30.0, 70.0, 3580.0)
	var kinds := ["sedan", "luxury", "truck", "police"]
	for i in range(kinds.size()):
		var scene: PackedScene = load(VEHICLE_SCENES[kinds[i]])
		if scene == null:
			continue
		var car = scene.instantiate()
		car.scale = Vector3.ONE * U
		car.position = (base + Vector3(i * 15.0, 0.0, 0.0)) * U
		add_child(car)
	_traffic.paused = true
	await _shot("15_vehicle_types", base + Vector3(22.0, 15.0, 34.0),
		base + Vector3(22.0, 3.0, 0.0), 62)


func _shot(shot_name: String, pos_m: Vector3, target_m: Vector3, fov: float) -> void:
	_traffic.paused = true
	_cam.global_position = pos_m * U
	_cam.look_at(target_m * U, Vector3.UP)
	_cam.fov = fov
	for i in range(3):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if img.get_width() >= 1600 and img.get_height() >= 900 \
			and (img.get_width() != 1600 or img.get_height() != 900):
		var cx := (img.get_width() - 1600) / 2
		var cy := (img.get_height() - 900) / 2
		img = img.get_region(Rect2i(cx, cy, 1600, 900))
	var path := _out.path_join(shot_name + ".png")
	var err := img.save_png(path)
	if err == OK:
		_captured.append({"name": shot_name, "path": path})
		print("[preview] saved ", path, " ", img.get_width(), "x", img.get_height())
	else:
		push_error("[preview] save failed %s err=%d" % [path, err])


# ------------------------------------------------------------------ bench
func _run_bench() -> void:
	if _bench_scaling < 0.999:
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		get_viewport().scaling_3d_scale = _bench_scaling
		print("[preview] bench 3D scaling=%.2f FSR" % _bench_scaling)
	_traffic.paused = false
	_frame_times.clear()
	_last_usec = 0
	_bench_on = true
	_bench_t = 0.0
	var t0 := Time.get_ticks_msec()
	var phase := 0.0
	while _bench_t < _bench_seconds:
		phase += get_process_delta_time()
		var frame: Transform3D = _traffic.get_ride_frame()
		var origin := frame.origin / U
		var fwd := -frame.basis.z
		var right := frame.basis.x
		var pos := origin + right * 95.0 * sin(phase * 0.23) + Vector3(0, 52.0 + 12.0 * sin(phase * 0.41), 0) \
			- fwd * 55.0
		var tgt := origin + fwd * 60.0 + Vector3(0, 0, 0)
		_cam.global_position = pos * U
		_cam.look_at(tgt * U, Vector3.UP)
		await get_tree().process_frame
	_bench_on = false
	var elapsed := float(Time.get_ticks_msec() - t0) / 1000.0
	print("[preview] bench %.2fs frames=%d avg_fps=%.1f" % [
		elapsed, _frame_times.size(), float(_frame_times.size()) / maxf(0.01, elapsed)])
	_traffic.paused = true
	if _bench_scaling < 0.999:
		get_viewport().scaling_3d_scale = 1.0


func _write_manifest() -> void:
	var sorted := _frame_times.duplicate()
	sorted.sort()
	var n := sorted.size()
	var p50: float = sorted[int(n * 0.50)] if n > 0 else 0.0
	var p95: float = sorted[int(n * 0.95)] if n > 0 else 0.0
	var p99: float = sorted[mini(n - 1, int(n * 0.99))] if n > 0 else 0.0
	var draw := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris := int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	var manifest := {
		"captured": _captured,
		"frame_ms": {"p50": p50, "p95": p95, "p99": p99},
		"fps": 1000.0 / maxf(0.001, p50) if p50 > 0.0 else 0.0,
		"draw_calls": draw,
		"primitives": tris,
		"traffic": _traffic.get_perf_stats(),
		"routes": _traffic.get_route_lengths(),
		"cars": _traffic.get_vehicle_count(),
		"ambient": _traffic.get_ambient_count(),
	}
	var f := FileAccess.open(_out.path_join("manifest.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(manifest, "  "))
		f.close()
	print("[preview] manifest ", _out.path_join("manifest.json"), " ", manifest)


# ------------------------------------------------------------------ logic
func _run_logic_check() -> void:
	_traffic.paused = true
	print("[logic] routes=", _traffic.get_route_lengths())
	print("[logic] cars=", _traffic.get_vehicle_count(), " ambient=", _traffic.get_ambient_count())
	print("[logic] convoy=", _traffic.get_convoy().size(), " main=", _traffic.get_main_car().name)
	_traffic.prepare_boarding()
	_traffic.debug_set_convoy_x(0.0)
	_traffic.advance(0.5)
	var plats: Array = _traffic.get_ride_platforms()
	print("[logic] platforms=", plats.size())
	for p in plats:
		print("[logic]   ", p["kind"], " c=", p["c"], " hx=%.2f hz=%.2f h=%.2f" % [p["hx"], p["hz"], p["h"]])
	var fr: Transform3D = _traffic.get_ride_frame()
	print("[logic] ride_frame=", fr)
	print("[logic] delta=", _traffic.get_frame_delta())
	print("[logic] standing car=", _traffic.get_ride_car_for_position(fr.origin))
	for car in _traffic.get_all_cars():
		print("[logic] car ", car.name, " kind=", car.vehicle_kind,
			" half=", car.deck_half, " origin=", car.curr_transform.origin,
			" contains=", car.contains_point(fr.origin, 0.7))
	_traffic.notify_boarding()
	_traffic.advance(2.0)
	fr = _traffic.get_ride_frame()
	print("[logic] after boarding delta=", _traffic.get_frame_delta())
	print("[logic] detected car new frame=", _traffic.get_ride_car_for_position(fr.origin))
	var esc = _traffic.spawn_escort_police("police")
	print("[logic] escort=", esc.name, " platforms=", _traffic.get_ride_platforms().size())
	_traffic.debug_set_convoy_s(600.0, "loop")
	_traffic.advance(2.0)
	print("[logic] in_upper=", _traffic.is_in_upper_city(), " main_z_m=", _traffic.get_main_car_z_m())
	var tgt = _traffic.spawn_target_car()
	print("[logic] target=", tgt.name, " state=", _traffic.get_target_state())
	_traffic.advance(3.0)
	print("[logic] target deck=", tgt.deck_transform())
	var wave = _traffic.spawn_final_wave_cars()
	print("[logic] wave=", wave.size(), " plans=", [wave[0].enemy_plan, wave[1].enemy_plan, wave[2].enemy_plan])
	_traffic.begin_target_high_loop()
	_traffic.advance(4.0)
	print("[logic] high state=", _traffic.get_target_state())
	_traffic.begin_target_ascent()
	_traffic.advance(20.0)
	print("[logic] ascent progress=", _traffic.get_target_ascent_progress(),
		" arrived=", _traffic.is_target_arrived())
	print("[logic] perf=", _traffic.get_perf_stats())
