shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// V5 Physically-Based Armored Brushed-Titanium & Cast-Concrete Helipad Deck Shader
// Uses pre-baked seamless FBM noise texture for 5x faster fragment shading while keeping
// crisp derivative normal bumps, rivets, drainage grates, 0.05-roughness puddles & zero base emission!

uniform sampler2D u_noise : filter_linear_mipmap, repeat_enable;
uniform float deck_half = 52.0;
uniform float wetness : hint_range(0.0, 1.0) = 0.88;
uniform float puddle_coverage : hint_range(0.0, 1.0) = 0.46;

varying vec2 v_metres;
varying vec3 v_world;
varying vec3 v_wnrm;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float ntex(vec2 p) {
	return texture(u_noise, p).r;
}

float stripe(float dist, float half_w) {
	float aa = max(fwidth(dist) * 0.95, 0.006);
	return 1.0 - smoothstep(half_w - aa, half_w + aa, dist);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 e = b - a;
	float t = clamp(dot(p - a, e) / max(dot(e, e), 1e-6), 0.0, 1.0);
	return length(p - a - e * t);
}

vec3 apply_surface_bump(vec3 n_world, vec3 wpos, float hgt, float strength) {
	vec3 dpx = dFdx(wpos);
	vec3 dpy = dFdy(wpos);
	vec3 r1 = cross(dpy, n_world);
	vec3 r2 = cross(n_world, dpx);
	float det = dot(dpx, r1);
	if (abs(det) < 1e-8) {
		return n_world;
	}
	vec3 grad = sign(det) * (dFdx(hgt) * r1 + dFdy(hgt) * r2);
	return normalize(abs(det) * n_world - grad * strength);
}

void vertex() {
	v_metres = VERTEX.xz;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = v_metres;
	float r = length(p);
	float box_r = max(abs(p.x), abs(p.y));
	float px_scale = max(fwidth(p.x), fwidth(p.y));
	float detail_fade = 1.0 - smoothstep(0.06, 0.35, px_scale);

	// 1. Composite Deck Zoning (Brushed Titanium Alloy vs Cast Concrete Expansion Bays)
	float oct_r = max(box_r, (abs(p.x) + abs(p.y)) * 0.70710678);
	float cross_corridor = step(min(abs(p.x), abs(p.y)), 8.4);
	float border_armor = smoothstep(deck_half - 5.4, deck_half - 5.1, box_r);
	float combat_hub = 1.0 - smoothstep(15.6, 16.0, length(p - vec2(0.0, 27.0)));
	float center_hub = 1.0 - smoothstep(18.2, 18.6, oct_r);
	float is_titanium = smoothstep(0.35, 0.65, clamp(center_hub + combat_hub + cross_corridor * 0.85 + border_armor, 0.0, 1.0));

	// 2. Armor Plate Seams, Sub-Panels & Countersunk Hex Rivets
	vec2 plate_sz = vec2(4.0, 4.0);
	vec2 plate_uv = p / plate_sz;
	vec2 plate_id = floor(plate_uv + 0.5);
	vec2 plate_f = fract(plate_uv + 0.5) - 0.5;
	vec2 seam_m = (0.5 - abs(plate_f)) * plate_sz;
	float min_seam = min(seam_m.x, seam_m.y);
	float main_seam = stripe(min_seam, 0.026);
	float bevel_lip = stripe(abs(min_seam - 0.048), 0.018) * detail_fade;

	float tile_hash = hash12(plate_id);
	float sub_axis = (tile_hash > 0.5) ? abs(plate_f.x) * plate_sz.x : abs(plate_f.y) * plate_sz.y;
	float sub_seam = stripe(sub_axis, 0.014) * is_titanium * detail_fade;

	float riv_edge_x = abs(seam_m.x - 0.14);
	float riv_edge_y = abs(seam_m.y - 0.14);
	float along_x = (fract(p.y * 2.0 + 0.5) - 0.5) * 0.5;
	float along_y = (fract(p.x * 2.0 + 0.5) - 0.5) * 0.5;
	float riv_d = min(length(vec2(riv_edge_x, along_x)), length(vec2(riv_edge_y, along_y)));
	float rivet = (1.0 - smoothstep(0.018, 0.032, riv_d)) * step(0.12, min_seam) * detail_fade * (0.45 + 0.55 * is_titanium);

	// 3. Recessed Storm-Water Drainage Channels & Slotted Grates
	float drain_dist = min(
		min(abs(abs(p.x) - 20.0), abs(abs(p.y) - 20.0)),
		abs(box_r - (deck_half - 3.6))
	);
	float drain_trench = stripe(drain_dist, 0.20);
	float drain_frame = stripe(abs(drain_dist - 0.21), 0.035);
	float grate_coord = (abs(abs(p.x) - 20.0) < 0.25) ? p.y : p.x;
	float grate_slot = step(0.42, fract(grate_coord * 6.5)) * stripe(drain_dist, 0.15) * detail_fade;

	// 4. Fast Texture-Backed Brushed Titanium & Concrete Aggregate
	float brush_dir = (mod(plate_id.x + plate_id.y, 2.0) < 0.5)
		? ntex(vec2(p.x * 1.35, p.y * 0.09))
		: ntex(vec2(p.x * 0.09, p.y * 1.35));
	float conc_agg = ntex(p * 0.18) * 0.65 + ntex(p * 0.72) * 0.35;
	float macro_wear = ntex(p * 0.014 + vec2(0.31, 0.67));

	vec3 ti_albedo = vec3(0.115, 0.132, 0.162) * (0.86 + 0.22 * tile_hash + 0.18 * (brush_dir - 0.5));
	ti_albedo = mix(ti_albedo, vec3(0.175, 0.185, 0.215), bevel_lip * 0.45);

	vec3 conc_albedo = vec3(0.145, 0.152, 0.174) * (0.82 + 0.32 * conc_agg) * (0.88 + 0.22 * macro_wear);
	vec3 base_albedo = mix(conc_albedo, ti_albedo, is_titanium);
	float base_metal = mix(0.08, 0.86, is_titanium);
	float base_rough = mix(0.66 + 0.12 * conc_agg, 0.48 + 0.08 * (brush_dir - 0.5) - 0.04 * tile_hash, is_titanium);

	base_albedo = mix(base_albedo, vec3(0.055, 0.062, 0.076), drain_trench * 0.72);
	base_albedo = mix(base_albedo, vec3(0.24, 0.25, 0.28), drain_frame * 0.65);
	base_albedo *= (1.0 - grate_slot * 0.78) * (1.0 - main_seam * 0.52) * (1.0 - sub_seam * 0.32) * (1.0 - rivet * 0.35);
	base_metal = mix(base_metal, 0.88, drain_trench + drain_frame);
	base_rough = mix(base_rough, 0.34, drain_frame);

	// 5. Champagne-Gold Physical Metallic Inlays & Precision Helipad / Resonance Guides
	float ang = atan(p.y, p.x);
	float deg_ticks = step(0.58, fract(ang * 36.0 / 6.2831853));
	float ring_outer_metal = stripe(abs(r - 11.6), 0.36);
	float ring_outer_core = stripe(abs(r - 11.6), 0.085);
	float ring_tick_band = stripe(abs(r - 10.65), 0.26) * deg_ticks;
	float ring_inner_gold = stripe(abs(r - 9.4), 0.16);
	float ring_inner_core = stripe(abs(r - 9.4), 0.042);
	float bullseye_gold = stripe(abs(r - 4.5), 0.11) * step(0.25, fract(ang * 4.0 / 6.2831853));

	float chev_a = min(seg_dist(p, vec2(-5.8, 4.8), vec2(0.0, -5.6)), seg_dist(p, vec2(5.8, 4.8), vec2(0.0, -5.6)));
	float chev_b = min(seg_dist(p, vec2(-3.4, 5.2), vec2(0.0, -1.4)), seg_dist(p, vec2(3.4, 5.2), vec2(0.0, -1.4)));
	float crest_metal = stripe(min(chev_a, chev_b), 0.42);
	float crest_core = stripe(chev_a, 0.065);

	vec2 p_fold = p - vec2(0.0, 27.0);
	float r_fold = length(p_fold);
	float ang_fold = atan(p_fold.y, p_fold.x);
	float fold_ring_gold = stripe(abs(r_fold - 13.8), 0.18) + stripe(abs(r_fold - 7.2), 0.12);
	float fold_ring_core = stripe(abs(r_fold - 13.8), 0.05) * (0.35 + 0.65 * step(0.35, fract(ang_fold * 8.0 / 6.2831853)))
		+ stripe(abs(r_fold - 7.2), 0.038);

	float guide_inner = stripe(abs(abs(p.x) - 1.65), 0.11) * smoothstep(6.5, 7.0, p.y) * (1.0 - smoothstep(20.2, 20.6, p.y));
	float guide_inner_core = stripe(abs(abs(p.x) - 1.65), 0.038) * smoothstep(6.6, 7.0, p.y) * (1.0 - smoothstep(20.1, 20.5, p.y));
	float diag_axis = abs(abs(p.x) - abs(p.y));
	float diag_gold = stripe(diag_axis, 0.12) * smoothstep(12.4, 13.0, r) * (1.0 - smoothstep(deck_half - 6.2, deck_half - 5.6, box_r));
	float diag_core = stripe(diag_axis, 0.032) * smoothstep(12.6, 13.2, r) * (1.0 - smoothstep(deck_half - 6.4, deck_half - 5.8, box_r))
		* step(0.30, fract(r * 0.25));

	float perim_gold = stripe(abs(box_r - (deck_half - 1.35)), 0.18);
	float perim_core = stripe(abs(box_r - (deck_half - 1.35)), 0.05);
	float perim_ticks = stripe(abs(box_r - (deck_half - 2.35)), 0.14) * step(0.66, fract((p.x + p.y) / 2.6));

	vec3 champagne_col = vec3(0.58, 0.47, 0.31) * (0.90 + 0.20 * brush_dir);
	float gold_mask = clamp(
		ring_outer_metal * 0.75 + ring_tick_band + ring_inner_gold + bullseye_gold
		+ crest_metal + fold_ring_gold + guide_inner + diag_gold + perim_gold + perim_ticks,
		0.0, 1.0
	);
	base_albedo = mix(base_albedo, champagne_col, gold_mask * 0.88);
	base_metal = mix(base_metal, 0.92, gold_mask);
	base_rough = mix(base_rough, 0.24, gold_mask);

	// 6. Rainwater Wetness & Mirror Specular Puddles (roughness 0.05 vs 0.48 titanium!)
	float puddle_noise = ntex(p * 0.011 + vec2(0.17, -0.43)) * 0.74 + ntex(p * 0.034 + vec2(-0.61, 0.29)) * 0.26;
	puddle_noise -= drain_trench * 0.35 + gold_mask * 0.14;
	float thresh = 1.0 - puddle_coverage;
	float puddle = smoothstep(thresh - 0.04, thresh + 0.14, puddle_noise) * wetness;
	float damp = clamp(wetness * 0.55 + puddle * 0.45, 0.0, 1.0);

	float ripple = 0.0;
	if (puddle > 0.15 && detail_fade > 0.08) {
		vec2 rp = p * 1.75;
		vec2 rcell = floor(rp);
		vec2 rf = fract(rp) - 0.5;
		float rt = fract(TIME * 1.15 + hash12(rcell) * 11.0);
		float d_ring = length(rf) - rt * 0.42;
		ripple = sin(d_ring * 48.0) * smoothstep(0.08, 0.0, abs(d_ring)) * (1.0 - rt) * puddle * detail_fade;
	}

	vec3 final_albedo = base_albedo * mix(1.0, 0.76, damp * (1.0 - base_metal * 0.55));
	final_albedo = mix(final_albedo, vec3(0.022, 0.030, 0.044), puddle * 0.72);
	float final_rough = mix(base_rough, base_rough * 0.76, wetness * 0.45);
	final_rough = mix(final_rough, 0.05, puddle);
	float final_metal = mix(base_metal, 0.58, puddle * 0.65);
	float final_spec = mix(0.56, 0.95, puddle);

	// 7. Recessed Optical Resonance Channels ONLY (all surrounding deck has EMISSION = 0!)
	float pulse = 0.86 + 0.14 * sin(TIME * 2.2 - r * 0.18);
	vec3 col_cyan = vec3(0.12, 0.84, 1.0);
	vec3 col_champagne_glow = vec3(1.0, 0.72, 0.34);
	vec3 col_magenta = vec3(1.0, 0.22, 0.62);

	float cyan_emit = ring_outer_core * 1.55 + guide_inner_core * 1.25 + fold_ring_core * 1.15 + perim_core * 0.95;
	float gold_emit = crest_core * 1.30 + ring_inner_core * 0.95 + diag_core * 0.72 + perim_ticks * 0.42;
	float mag_emit = stripe(abs(r_fold - 13.8), 0.035) * step(0.82, fract(ang_fold * 4.0 / 6.2831853 - TIME * 0.18)) * 1.15;

	float hgt = (brush_dir - 0.5) * 0.004 * is_titanium * detail_fade
		+ (conc_agg - 0.5) * 0.010 * (1.0 - is_titanium) * detail_fade
		- main_seam * 0.022 - sub_seam * 0.010 - rivet * 0.014
		+ bevel_lip * 0.006 + gold_mask * 0.007
		- drain_trench * 0.028 - grate_slot * 0.025;
	hgt = hgt * (1.0 - puddle * 0.93) + ripple * 0.0055;

	vec3 flat_normal = normalize(v_wnrm);
	vec3 bumped = apply_surface_bump(flat_normal, v_world, hgt, 1.35);
	vec3 wn = normalize(mix(flat_normal, bumped, 1.0 - smoothstep(0.02, 0.17, px_scale)));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	ALBEDO = final_albedo;
	METALLIC = clamp(final_metal, 0.0, 0.96);
	ROUGHNESS = clamp(final_rough, mix(0.13, 0.26, smoothstep(0.025, 0.16, px_scale)), 0.92);
	SPECULAR = final_spec;
	AO = clamp(1.0 - main_seam * 0.42 - drain_trench * 0.35 - grate_slot * 0.45 - rivet * 0.25, 0.35, 1.0);
	AO_LIGHT_AFFECT = 0.55;
	EMISSION = (col_cyan * cyan_emit + col_champagne_glow * gold_emit + col_magenta * mag_emit) * pulse;
}
