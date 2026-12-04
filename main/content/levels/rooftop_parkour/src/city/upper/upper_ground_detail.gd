extends RefCounted
## V5 "Twin-Star Bay Sapphire Skyport" Upper-City Ground, Street Grid, Podium Forecourts & Civic Plazas.
##
## Turns every 250m x 250m upper-city chunk (z >= 2950m) from a bare flat slab into a complete
## cyberpunk urban ground plane aligned with Lots.plan_chunk's exact 3x3 block grid:
##   - 20m Arterial Boulevards (10m half-width on chunk borders) with maglev/planted median islands,
##     dashed lane dividers, twin-arm champagne-titanium street lamps, glass transit shelters & holo totems;
##   - Two X & two Z 9m Internal Cross Streets with raised chamfered granite sidewalks (y = 0.22m),
##     curb storm-drain grates, stop bars, luminescent cyber crosswalks & illuminated corner bollards;
##   - 2-Tier Stepped Champagne-Stone Podium Forecourts with drop-off carpets, recessed uplight strips
##     and corner bioluminescent tree planters around every building lot;
##   - Four Themed Civic Plazas (A: Mirror-Pool & Kinetic Twin-Ring, B: Bioluminescent Skyport Eco-Garden,
##     C: Grand Subterranean Atrium Skylight Court, D: Mobility & Drone Dock Plaza) filling corridor
##     clearances with rich architectural life;
##   - Lightweight aerial/far LOD (detail == 0, <= 420 tris, < 0.3 ms) preserving the 9-block grid,
##     glowing intersection crosswalks and plaza water/skylight signatures from y = 120..660m.
##
## All geometry batches into at most 6 Geo material buckets (ground_wet, concrete, metal, roof,
## facade_glass, neon) -> 1 ArrayMesh part per bucket -> 0 extra draw calls after chunk merge.

const Geo = preload("res://rooftop_parkour/src/city/city_geo.gd")

const CHUNK := 250.0
const INNER_MARGIN := 10.0
const STREET_W := 9.0
const CELL := (CHUNK - INNER_MARGIN * 2.0 - STREET_W * 2.0) / 3.0 # 70.666667 m
const SX0 := INNER_MARGIN + CELL + STREET_W * 0.5                 # 85.166667 m
const SX1 := INNER_MARGIN + CELL * 2.0 + STREET_W * 1.5           # 164.833333 m

const SIDEWALK_H := 0.22
const OUT_APRON := 1.30  # Arterial sidewalk expansion -> 8.70m half-road (17.4m 4-lane boulevard)
const IN_APRON := 0.80   # Internal street sidewalk expansion -> 7.40m 2-lane cross street

const TOWER_CENTER := Vector2(0.0, 5450.0)
const TOWER_AVOID_R := 115.0
const TOWER_BOX_HALF := 123.0

const MAT_ORDER := ["ground_wet", "concrete", "metal", "roof", "facade_glass", "neon"]

# Physical PBR albedo tints (unlit surfaces have EMISSION = 0 in city_surface.gdshader!)
const C_SIDEWALK := Color(0.32, 0.36, 0.45)
const C_SIDEWALK_ALT := Color(0.36, 0.40, 0.49)
const C_CURB := Color(0.48, 0.51, 0.58)
const C_PLINTH_LO := Color(0.46, 0.48, 0.54)
const C_PLINTH_HI := Color(0.58, 0.58, 0.62)
const C_PLAZA_DECK := Color(0.38, 0.42, 0.52)
const C_POOL_RIM := Color(0.52, 0.55, 0.63)
const C_POOL_WATER := Color(0.12, 0.26, 0.54)
const C_LANE_WHITE := Color(0.90, 0.92, 0.95)
const C_LANE_GOLD := Color(0.92, 0.84, 0.66)

const C_TITANIUM := Color(0.84, 0.80, 0.73)
const C_DARK_METAL := Color(0.32, 0.36, 0.44)
const C_GRATE := Color(0.24, 0.27, 0.33)
const C_PAD_SLATE := Color(0.22, 0.26, 0.34)
const C_SOIL := Color(0.10, 0.42, 0.34)
const C_FOLIAGE_JADE := Color(0.15, 0.56, 0.48)
const C_FOLIAGE_CYAN := Color(0.18, 0.50, 0.66)
const C_SAPPHIRE_GLASS := Color(0.58, 0.82, 1.00)

# Active emissive neon colors (used ONLY on "neon" material geometry)
const N_CYAN := Color(0.14, 0.88, 1.00)
const N_GOLD := Color(1.00, 0.76, 0.34)
const N_MAGENTA := Color(1.00, 0.24, 0.66)
const N_TEAL := Color(0.12, 0.96, 0.78)

# Precomputed normal & zero-allocation scratch buffers for sub-millisecond Geo emission
static var _B5_AA_NORMS: PackedVector3Array
static var _Q_UP_NORMS: PackedVector3Array
static var _SV4: PackedVector3Array
static var _SUV4: PackedVector2Array
static var _SC4: PackedColorArray
static var _SI6: PackedInt32Array
static var _SV20: PackedVector3Array
static var _SN20: PackedVector3Array
static var _SUV20: PackedVector2Array
static var _SC20: PackedColorArray
static var _SI30: PackedInt32Array
static var _SV24: PackedVector3Array
static var _SN24: PackedVector3Array
static var _SUV24: PackedVector2Array
static var _SC24: PackedColorArray
static var _SI36: PackedInt32Array
static var _tables_ready := false
static var _grid_cache_near := {} # parity (0/1) -> Dictionary of Geo templates
static var _grid_cache_far: Dictionary = {}
static var _warm_done: bool = _warm_up()


static func _warm_up() -> bool:
	_ensure_tables()
	_clone_cached_far_grid()
	_clone_cached_near_grid(0)
	_clone_cached_near_grid(1)
	return true


static func _ensure_tables() -> void:
	if _tables_ready:
		return
	_tables_ready = true
	_Q_UP_NORMS = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	_B5_AA_NORMS = PackedVector3Array([
		Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP,
		Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT,
		Vector3.LEFT, Vector3.LEFT, Vector3.LEFT, Vector3.LEFT,
		Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK,
		Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD, Vector3.FORWARD,
	])
	_SV4.resize(4); _SUV4.resize(4); _SC4.resize(4); _SI6.resize(6)
	_SV20.resize(20); _SN20.resize(20); _SUV20.resize(20); _SC20.resize(20); _SI30.resize(30)
	_SV24.resize(24); _SN24.resize(24); _SUV24.resize(24); _SC24.resize(24); _SI36.resize(36)


static func add_upper_ground(parts: Array, plan: Dictionary, detail: int, lots: Array, _focus_m := Vector3.INF) -> void:
	var rect: Rect2 = plan.get("rect", Rect2())
	if rect.size.x <= 0.0 or rect.position.y < 2950.0:
		return
	_ensure_tables()

	var x0 := rect.position.x
	var z0 := rect.position.y
	var origin_v := Vector3(x0, 0.0, z0)
	var seed_i := int(plan.get("seed", 1))
	var plazas: Array = plan.get("plazas", [])
	var special := _is_special_chunk(rect)

	var geos: Dictionary
	if detail <= 0:
		if not special:
			geos = _clone_cached_far_grid()
		else:
			geos = _empty_geos()
			_build_far_street_grid(geos, rect, true)
		_build_far_plazas(geos, rect, seed_i, lots, plazas)
	else:
		var parity := seed_i & 1
		if not special:
			geos = _clone_cached_near_grid(parity)
		else:
			geos = _empty_geos()
			_build_near_street_grid(geos, rect, parity, true)
		_build_podium_forecourts(geos, rect, lots)
		_build_thematic_plazas(geos, rect, seed_i, lots, plazas)

	var xf := Transform3D(Basis.IDENTITY, origin_v)
	var chunk_seed01 := float(seed_i & 0xffff) / 65535.0
	for k in MAT_ORDER:
		var g: Geo = geos[k]
		if not g.is_empty():
			parts.append({
				"mesh": g.build(),
				"xf": xf,
				"mat": k,
				"_seed": chunk_seed01,
			})


static func _empty_geos() -> Dictionary:
	return {
		"ground_wet": Geo.new(),
		"concrete": Geo.new(),
		"metal": Geo.new(),
		"roof": Geo.new(),
		"facade_glass": Geo.new(),
		"neon": Geo.new(),
	}


static func _clone_geos(src: Dictionary) -> Dictionary:
	var out := {}
	for k in MAT_ORDER:
		var sg: Geo = src[k]
		var dg := Geo.new()
		if not sg.is_empty():
			dg.verts = sg.verts.duplicate()
			dg.norms = sg.norms.duplicate()
			dg.uvs = sg.uvs.duplicate()
			dg.cols = sg.cols.duplicate()
			dg.idx = sg.idx.duplicate()
		out[k] = dg
	return out


static func _clone_cached_far_grid() -> Dictionary:
	if _grid_cache_far.is_empty():
		var tpl := _empty_geos()
		_build_far_street_grid(tpl, Rect2(0.0, 3500.0, CHUNK, CHUNK), false)
		_grid_cache_far = tpl
	return _clone_geos(_grid_cache_far)


static func _clone_cached_near_grid(parity: int) -> Dictionary:
	if not _grid_cache_near.has(parity):
		var tpl := _empty_geos()
		_build_near_street_grid(tpl, Rect2(0.0, 3500.0, CHUNK, CHUNK), parity, false)
		_grid_cache_near[parity] = tpl
	return _clone_geos(_grid_cache_near[parity])


# ==============================================================================
# Exclusion & Elevation Helpers
# ==============================================================================

static func _is_special_chunk(rect: Rect2) -> bool:
	var x0 := rect.position.x
	var z0 := rect.position.y
	var x1 := x0 + CHUNK
	var z1 := z0 + CHUNK
	# Waterfront Bund malls & elevated promenade strip (z < 3145, |x| < 825)
	if z0 < 3150.0 and x1 > -825.0 and x0 < 825.0:
		return true
	# Central Megatower base chunks around (0, 5450)
	if x1 > -135.0 and x0 < 135.0 and z1 > 5315.0 and z0 < 5585.0:
		return true
	return false


static func _excluded(wx: float, wz: float, pad := 0.0) -> bool:
	if Vector2(wx, wz).distance_to(TOWER_CENTER) < TOWER_AVOID_R + pad:
		return true
	if absf(wx) < TOWER_BOX_HALF + pad and absf(wz - TOWER_CENTER.y) < TOWER_BOX_HALF + pad:
		return true
	if wz > 2996.0 - pad and wz < 3052.5 + pad and absf(wx) < 820.0 + pad:
		return true
	return false


static func _rect_excluded(r: Rect2) -> bool:
	var c := r.get_center()
	if _excluded(c.x, c.y, 1.5):
		return true
	var x0 := r.position.x + 2.0
	var x1 := r.position.x + r.size.x - 2.0
	var z0 := r.position.y + 2.0
	var z1 := r.position.y + r.size.y - 2.0
	return _excluded(x0, z0) or _excluded(x1, z0) or _excluded(x0, z1) or _excluded(x1, z1)


static func _base_y(wx: float, wz: float) -> float:
	if wz >= 3052.0 and wz < 3141.0 and absf(wx) < 820.0:
		return 0.50
	return 0.0


static func _hash_i(a: int, b: int) -> int:
	var h := (a * 374761393 + b * 668265263 + 0x27d4eb2f) & 0x7fffffff
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff
	return h ^ (h >> 16)


static func _total_tris(geos: Dictionary) -> int:
	var t := 0
	for k in MAT_ORDER:
		t += (geos[k] as Geo).tri_count()
	return t


static func _block_local_rect(bx: int, bz: int) -> Rect2:
	var bx0 := INNER_MARGIN + float(bx) * (CELL + STREET_W)
	var bz0 := INNER_MARGIN + float(bz) * (CELL + STREET_W)
	var ex0 := OUT_APRON if bx == 0 else IN_APRON
	var ex1 := OUT_APRON if bx == 2 else IN_APRON
	var ez0 := OUT_APRON if bz == 0 else IN_APRON
	var ez1 := OUT_APRON if bz == 2 else IN_APRON
	return Rect2(bx0 - ex0, bz0 - ez0, CELL + ex0 + ex1, CELL + ez0 + ez1)


# ==============================================================================
# High-Speed Geo Primitives (Chunk-Local Position lx, lz in [0..250])
# ==============================================================================

static func _q_up(g: Geo, lx: float, lz: float, sx: float, sz: float, y: float, col: Color, uv_off := Vector2.ZERO) -> void:
	var hx := sx * 0.5
	var hz := sz * 0.5
	var x0 := lx - hx
	var x1 := lx + hx
	var z0 := lz - hz
	var z1 := lz + hz
	var b0 := g.verts.size()
	_SV4[0] = Vector3(x0, y, z0); _SV4[1] = Vector3(x0, y, z1); _SV4[2] = Vector3(x1, y, z1); _SV4[3] = Vector3(x1, y, z0)
	_SUV4[0] = Vector2(x0 + uv_off.x, z0 + uv_off.y); _SUV4[1] = Vector2(x0 + uv_off.x, z1 + uv_off.y)
	_SUV4[2] = Vector2(x1 + uv_off.x, z1 + uv_off.y); _SUV4[3] = Vector2(x1 + uv_off.x, z0 + uv_off.y)
	_SC4.fill(col)
	_SI6[0] = b0; _SI6[1] = b0 + 2; _SI6[2] = b0 + 1; _SI6[3] = b0; _SI6[4] = b0 + 3; _SI6[5] = b0 + 2
	g.verts.append_array(_SV4)
	g.norms.append_array(_Q_UP_NORMS)
	g.uvs.append_array(_SUV4)
	g.cols.append_array(_SC4)
	g.idx.append_array(_SI6)


static func _q_up_yaw(g: Geo, lx: float, lz: float, sx: float, sz: float, y: float, yaw: float, col: Color) -> void:
	var hx := sx * 0.5
	var hz := sz * 0.5
	var cs := cos(yaw)
	var sn := sin(yaw)
	var rx := Vector2(cs, -sn) * hx
	var fz := Vector2(sn, cs) * hz
	var p0 := Vector2(lx, lz) - rx - fz
	var p1 := Vector2(lx, lz) - rx + fz
	var p2 := Vector2(lx, lz) + rx + fz
	var p3 := Vector2(lx, lz) + rx - fz
	var b0 := g.verts.size()
	_SV4[0] = Vector3(p0.x, y, p0.y); _SV4[1] = Vector3(p1.x, y, p1.y); _SV4[2] = Vector3(p2.x, y, p2.y); _SV4[3] = Vector3(p3.x, y, p3.y)
	_SUV4[0] = p0; _SUV4[1] = p1; _SUV4[2] = p2; _SUV4[3] = p3
	_SC4.fill(col)
	_SI6[0] = b0; _SI6[1] = b0 + 2; _SI6[2] = b0 + 1; _SI6[3] = b0; _SI6[4] = b0 + 3; _SI6[5] = b0 + 2
	g.verts.append_array(_SV4)
	g.norms.append_array(_Q_UP_NORMS)
	g.uvs.append_array(_SUV4)
	g.cols.append_array(_SC4)
	g.idx.append_array(_SI6)


static func _box5_y(g: Geo, lx: float, lz: float, sx: float, sz: float, y0: float, y1: float, col: Color, yaw := 0.0) -> void:
	var hy := y1 - y0
	if hy <= 0.001:
		_q_up_yaw(g, lx, lz, sx, sz, y1, yaw, col)
		return
	var hx := sx * 0.5
	var hz := sz * 0.5
	var b0 := g.verts.size()
	_SC20.fill(col)
	var o0 := b0; var o1 := b0 + 4; var o2 := b0 + 8; var o3 := b0 + 12; var o4 := b0 + 16
	_SI30[0]=o0; _SI30[1]=o0+2; _SI30[2]=o0+1; _SI30[3]=o0; _SI30[4]=o0+3; _SI30[5]=o0+2
	_SI30[6]=o1; _SI30[7]=o1+2; _SI30[8]=o1+1; _SI30[9]=o1; _SI30[10]=o1+3; _SI30[11]=o1+2
	_SI30[12]=o2; _SI30[13]=o2+2; _SI30[14]=o2+1; _SI30[15]=o2; _SI30[16]=o2+3; _SI30[17]=o2+2
	_SI30[18]=o3; _SI30[19]=o3+2; _SI30[20]=o3+1; _SI30[21]=o3; _SI30[22]=o3+3; _SI30[23]=o3+2
	_SI30[24]=o4; _SI30[25]=o4+2; _SI30[26]=o4+1; _SI30[27]=o4; _SI30[28]=o4+3; _SI30[29]=o4+2

	if absf(yaw) < 0.0001:
		var x0 := lx - hx; var x1 := lx + hx; var z0 := lz - hz; var z1 := lz + hz
		var p0 := Vector3(x0, y0, z0); var p1 := Vector3(x1, y0, z0); var p2 := Vector3(x1, y1, z0); var p3 := Vector3(x0, y1, z0)
		var p4 := Vector3(x0, y0, z1); var p5 := Vector3(x1, y0, z1); var p6 := Vector3(x1, y1, z1); var p7 := Vector3(x0, y1, z1)
		_SV20[0]=p3; _SV20[1]=p7; _SV20[2]=p6; _SV20[3]=p2
		_SV20[4]=p1; _SV20[5]=p2; _SV20[6]=p6; _SV20[7]=p5
		_SV20[8]=p0; _SV20[9]=p4; _SV20[10]=p7; _SV20[11]=p3
		_SV20[12]=p4; _SV20[13]=p5; _SV20[14]=p6; _SV20[15]=p7
		_SV20[16]=p0; _SV20[17]=p3; _SV20[18]=p2; _SV20[19]=p1
		_SUV20[0]=Vector2(x0,z0); _SUV20[1]=Vector2(x0,z1); _SUV20[2]=Vector2(x1,z1); _SUV20[3]=Vector2(x1,z0)
		_SUV20[4]=Vector2(z0,y0); _SUV20[5]=Vector2(z0,y1); _SUV20[6]=Vector2(z1,y1); _SUV20[7]=Vector2(z1,y0)
		_SUV20[8]=Vector2(z0,y0); _SUV20[9]=Vector2(z1,y0); _SUV20[10]=Vector2(z1,y1); _SUV20[11]=Vector2(z0,y1)
		_SUV20[12]=Vector2(x0,y0); _SUV20[13]=Vector2(x1,y0); _SUV20[14]=Vector2(x1,y1); _SUV20[15]=Vector2(x0,y1)
		_SUV20[16]=Vector2(x0,y0); _SUV20[17]=Vector2(x0,y1); _SUV20[18]=Vector2(x1,y1); _SUV20[19]=Vector2(x1,y0)
		g.verts.append_array(_SV20)
		g.norms.append_array(_B5_AA_NORMS)
		g.uvs.append_array(_SUV20)
	else:
		var cs := cos(yaw); var sn := sin(yaw)
		var rx_x := cs * hx; var rx_z := -sn * hx
		var fz_x := sn * hz; var fz_z := cs * hz
		var c0x := lx - rx_x - fz_x; var c0z := lz - rx_z - fz_z
		var c1x := lx + rx_x - fz_x; var c1z := lz + rx_z - fz_z
		var c4x := lx - rx_x + fz_x; var c4z := lz - rx_z + fz_z
		var c5x := lx + rx_x + fz_x; var c5z := lz + rx_z + fz_z
		var q0 := Vector3(c0x, y0, c0z); var q1 := Vector3(c1x, y0, c1z)
		var q2 := Vector3(c1x, y1, c1z); var q3 := Vector3(c0x, y1, c0z)
		var q4 := Vector3(c4x, y0, c4z); var q5 := Vector3(c5x, y0, c5z)
		var q6 := Vector3(c5x, y1, c5z); var q7 := Vector3(c4x, y1, c4z)
		var nr := Vector3(cs, 0.0, -sn); var nl := Vector3(-cs, 0.0, sn)
		var nb := Vector3(sn, 0.0, cs); var nf := Vector3(-sn, 0.0, -cs)
		_SV20[0]=q3; _SV20[1]=q7; _SV20[2]=q6; _SV20[3]=q2
		_SV20[4]=q1; _SV20[5]=q2; _SV20[6]=q6; _SV20[7]=q5
		_SV20[8]=q0; _SV20[9]=q4; _SV20[10]=q7; _SV20[11]=q3
		_SV20[12]=q4; _SV20[13]=q5; _SV20[14]=q6; _SV20[15]=q7
		_SV20[16]=q0; _SV20[17]=q3; _SV20[18]=q2; _SV20[19]=q1
		_SN20[0]=Vector3.UP; _SN20[1]=Vector3.UP; _SN20[2]=Vector3.UP; _SN20[3]=Vector3.UP
		_SN20[4]=nr; _SN20[5]=nr; _SN20[6]=nr; _SN20[7]=nr
		_SN20[8]=nl; _SN20[9]=nl; _SN20[10]=nl; _SN20[11]=nl
		_SN20[12]=nb; _SN20[13]=nb; _SN20[14]=nb; _SN20[15]=nb
		_SN20[16]=nf; _SN20[17]=nf; _SN20[18]=nf; _SN20[19]=nf
		_SUV20[0]=Vector2(0,0); _SUV20[1]=Vector2(0,sz); _SUV20[2]=Vector2(sx,sz); _SUV20[3]=Vector2(sx,0)
		_SUV20[4]=Vector2(0,0); _SUV20[5]=Vector2(0,hy); _SUV20[6]=Vector2(sz,hy); _SUV20[7]=Vector2(sz,0)
		_SUV20[8]=Vector2(0,0); _SUV20[9]=Vector2(sz,0); _SUV20[10]=Vector2(sz,hy); _SUV20[11]=Vector2(0,hy)
		_SUV20[12]=Vector2(0,0); _SUV20[13]=Vector2(sx,0); _SUV20[14]=Vector2(sx,hy); _SUV20[15]=Vector2(0,hy)
		_SUV20[16]=Vector2(0,0); _SUV20[17]=Vector2(0,hy); _SUV20[18]=Vector2(sx,hy); _SUV20[19]=Vector2(sx,0)
		g.verts.append_array(_SV20)
		g.norms.append_array(_SN20)
		g.uvs.append_array(_SUV20)
	g.cols.append_array(_SC20)
	g.idx.append_array(_SI30)


static func _box_basis(g: Geo, size: Vector3, pos: Vector3, b: Basis, col: Color) -> void:
	var h := size * 0.5
	var p0 := pos + b * Vector3(-h.x, -h.y, -h.z); var p1 := pos + b * Vector3(h.x, -h.y, -h.z)
	var p2 := pos + b * Vector3(h.x, h.y, -h.z); var p3 := pos + b * Vector3(-h.x, h.y, -h.z)
	var p4 := pos + b * Vector3(-h.x, -h.y, h.z); var p5 := pos + b * Vector3(h.x, -h.y, h.z)
	var p6 := pos + b * Vector3(h.x, h.y, h.z); var p7 := pos + b * Vector3(-h.x, h.y, h.z)
	var b0 := g.verts.size()
	var nr := b * Vector3.RIGHT; var nl := b * Vector3.LEFT
	var nu := b * Vector3.UP; var nd := b * Vector3.DOWN
	var nb := b * Vector3.BACK; var nf := b * Vector3.FORWARD
	_SV24[0]=p1; _SV24[1]=p2; _SV24[2]=p6; _SV24[3]=p5
	_SV24[4]=p0; _SV24[5]=p4; _SV24[6]=p7; _SV24[7]=p3
	_SV24[8]=p3; _SV24[9]=p7; _SV24[10]=p6; _SV24[11]=p2
	_SV24[12]=p0; _SV24[13]=p1; _SV24[14]=p5; _SV24[15]=p4
	_SV24[16]=p4; _SV24[17]=p5; _SV24[18]=p6; _SV24[19]=p7
	_SV24[20]=p0; _SV24[21]=p3; _SV24[22]=p2; _SV24[23]=p1
	_SN24[0]=nr; _SN24[1]=nr; _SN24[2]=nr; _SN24[3]=nr
	_SN24[4]=nl; _SN24[5]=nl; _SN24[6]=nl; _SN24[7]=nl
	_SN24[8]=nu; _SN24[9]=nu; _SN24[10]=nu; _SN24[11]=nu
	_SN24[12]=nd; _SN24[13]=nd; _SN24[14]=nd; _SN24[15]=nd
	_SN24[16]=nb; _SN24[17]=nb; _SN24[18]=nb; _SN24[19]=nb
	_SN24[20]=nf; _SN24[21]=nf; _SN24[22]=nf; _SN24[23]=nf
	_SUV24[0]=Vector2(0,0); _SUV24[1]=Vector2(0,size.y); _SUV24[2]=Vector2(size.z,size.y); _SUV24[3]=Vector2(size.z,0)
	_SUV24[4]=Vector2(0,0); _SUV24[5]=Vector2(size.z,0); _SUV24[6]=Vector2(size.z,size.y); _SUV24[7]=Vector2(0,size.y)
	_SUV24[8]=Vector2(0,0); _SUV24[9]=Vector2(0,size.z); _SUV24[10]=Vector2(size.x,size.z); _SUV24[11]=Vector2(size.x,0)
	_SUV24[12]=Vector2(0,0); _SUV24[13]=Vector2(size.x,0); _SUV24[14]=Vector2(size.x,size.z); _SUV24[15]=Vector2(0,size.z)
	_SUV24[16]=Vector2(0,0); _SUV24[17]=Vector2(size.x,0); _SUV24[18]=Vector2(size.x,size.y); _SUV24[19]=Vector2(0,size.y)
	_SUV24[20]=Vector2(0,0); _SUV24[21]=Vector2(0,size.y); _SUV24[22]=Vector2(size.x,size.y); _SUV24[23]=Vector2(size.x,0)
	_SC24.fill(col)
	var o0 := b0; var o1 := b0 + 4; var o2 := b0 + 8; var o3 := b0 + 12; var o4 := b0 + 16; var o5 := b0 + 20
	_SI36[0]=o0; _SI36[1]=o0+2; _SI36[2]=o0+1; _SI36[3]=o0; _SI36[4]=o0+3; _SI36[5]=o0+2
	_SI36[6]=o1; _SI36[7]=o1+2; _SI36[8]=o1+1; _SI36[9]=o1; _SI36[10]=o1+3; _SI36[11]=o1+2
	_SI36[12]=o2; _SI36[13]=o2+2; _SI36[14]=o2+1; _SI36[15]=o2; _SI36[16]=o2+3; _SI36[17]=o2+2
	_SI36[18]=o3; _SI36[19]=o3+2; _SI36[20]=o3+1; _SI36[21]=o3; _SI36[22]=o3+3; _SI36[23]=o3+2
	_SI36[24]=o4; _SI36[25]=o4+2; _SI36[26]=o4+1; _SI36[27]=o4; _SI36[28]=o4+3; _SI36[29]=o4+2
	_SI36[30]=o5; _SI36[31]=o5+2; _SI36[32]=o5+1; _SI36[33]=o5; _SI36[34]=o5+3; _SI36[35]=o5+2
	g.verts.append_array(_SV24)
	g.norms.append_array(_SN24)
	g.uvs.append_array(_SUV24)
	g.cols.append_array(_SC24)
	g.idx.append_array(_SI36)


static func _rect_ring_up(g: Geo, lx: float, lz: float, sx: float, sz: float, thick: float, y: float, col: Color) -> void:
	var hx := sx * 0.5
	var hz := sz * 0.5
	var ht := thick * 0.5
	_q_up(g, lx, lz - hz + ht, sx, thick, y, col)
	_q_up(g, lx, lz + hz - ht, sx, thick, y, col)
	var inner_z := maxf(sz - thick * 2.0, 0.1)
	_q_up(g, lx - hx + ht, lz, thick, inner_z, y, col)
	_q_up(g, lx + hx - ht, lz, thick, inner_z, y, col)


# ==============================================================================
# detail == 0 : High-Altitude / Far Macro Ground (<= 420 tris, < 0.3 ms)
# ==============================================================================

static func _build_far_street_grid(geos: Dictionary, rect: Rect2, check_excl: bool) -> void:
	var con: Geo = geos["concrete"]
	var neon: Geo = geos["neon"]
	var x0 := rect.position.x
	var z0 := rect.position.y

	for bz in 3:
		for bx in 3:
			var bl := _block_local_rect(bx, bz)
			var wrect := Rect2(bl.position.x + x0, bl.position.y + z0, bl.size.x, bl.size.y)
			if check_excl and _rect_excluded(wrect):
				continue
			var lc := bl.get_center()
			var by := _base_y(lc.x + x0, lc.y + z0) if check_excl else 0.0
			var col := C_SIDEWALK if ((bx + bz) & 1) == 0 else C_SIDEWALK_ALT
			_box5_y(con, lc.x, lc.y, bl.size.x, bl.size.y, 0.0, by + 0.24, col)

	var s_offs := [SX0, SX1]
	for xi in 2:
		for zi in 2:
			var lx: float = s_offs[xi]
			var lz: float = s_offs[zi]
			if check_excl and _excluded(lx + x0, lz + z0, 4.0):
				continue
			var iy := (_base_y(lx + x0, lz + z0) if check_excl else 0.0) + 0.05
			var nc := N_CYAN if ((xi + zi) & 1) == 0 else N_GOLD
			var ns := N_GOLD if nc == N_CYAN else N_CYAN
			_q_up(neon, lx, lz - 5.2, 5.8, 0.95, iy, nc)
			_q_up(neon, lx, lz + 5.2, 5.8, 0.95, iy, nc)
			_q_up(neon, lx - 5.2, lz, 0.95, 5.8, iy, ns)
			_q_up(neon, lx + 5.2, lz, 0.95, 5.8, iy, ns)

	for bi in 3:
		var sm := INNER_MARGIN + (float(bi) + 0.5) * CELL + float(bi) * STREET_W
		if not (check_excl and _excluded(x0 + sm, z0 + 2.0, 2.0)):
			_q_up(neon, sm, 0.55, 16.0, 0.48, (_base_y(x0 + sm, z0 + 2.0) if check_excl else 0.0) + 0.06, N_GOLD if bi == 1 else N_CYAN)
		if not (check_excl and _excluded(x0 + sm, z0 + CHUNK - 2.0, 2.0)):
			_q_up(neon, sm, CHUNK - 0.55, 16.0, 0.48, (_base_y(x0 + sm, z0 + CHUNK - 2.0) if check_excl else 0.0) + 0.06, N_CYAN if bi == 1 else N_GOLD)
		if not (check_excl and _excluded(x0 + 2.0, z0 + sm, 2.0)):
			_q_up(neon, 0.55, sm, 0.48, 16.0, (_base_y(x0 + 2.0, z0 + sm) if check_excl else 0.0) + 0.06, N_GOLD if bi == 1 else N_CYAN)
		if not (check_excl and _excluded(x0 + CHUNK - 2.0, z0 + sm, 2.0)):
			_q_up(neon, CHUNK - 0.55, sm, 0.48, 16.0, (_base_y(x0 + CHUNK - 2.0, z0 + sm) if check_excl else 0.0) + 0.06, N_CYAN if bi == 1 else N_GOLD)

	for i in 2:
		var so: float = s_offs[i]
		if not (check_excl and _excluded(x0 + so, z0 + 4.5, 3.0)):
			_q_up(neon, so, 7.2, 5.8, 1.0, (_base_y(x0 + so, z0 + 4.5) if check_excl else 0.0) + 0.06, N_CYAN)
		if not (check_excl and _excluded(x0 + so, z0 + CHUNK - 4.5, 3.0)):
			_q_up(neon, so, CHUNK - 7.2, 5.8, 1.0, (_base_y(x0 + so, z0 + CHUNK - 4.5) if check_excl else 0.0) + 0.06, N_GOLD)
		if not (check_excl and _excluded(x0 + 4.5, z0 + so, 3.0)):
			_q_up(neon, 7.2, so, 1.0, 5.8, (_base_y(x0 + 4.5, z0 + so) if check_excl else 0.0) + 0.06, N_GOLD)
		if not (check_excl and _excluded(x0 + CHUNK - 4.5, z0 + so, 3.0)):
			_q_up(neon, CHUNK - 7.2, so, 1.0, 5.8, (_base_y(x0 + CHUNK - 4.5, z0 + so) if check_excl else 0.0) + 0.06, N_CYAN)


static func _build_far_plazas(geos: Dictionary, rect: Rect2, seed_i: int, lots: Array, plazas: Array) -> void:
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var gw: Geo = geos["ground_wet"]
	var neon: Geo = geos["neon"]
	var x0 := rect.position.x
	var z0 := rect.position.y
	var uv_world := Vector2(x0, z0)

	var block_has_lot := [false, false, false, false, false, false, false, false, false]
	for lot in lots:
		var wc_l: Vector3 = lot["center"]
		var bxi := clampi(int(floor((wc_l.x - x0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bzi := clampi(int(floor((wc_l.z - z0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		block_has_lot[bzi * 3 + bxi] = true
	var per_block := [[], [], [], [], [], [], [], [], []]
	for p in plazas:
		var pr0: Rect2 = p
		if pr0.size.x < 12.0 or pr0.size.y < 12.0 or _rect_excluded(pr0):
			continue
		var pc0 := pr0.get_center()
		var bxi := clampi(int(floor((pc0.x - x0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bzi := clampi(int(floor((pc0.y - z0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		(per_block[bzi * 3 + bxi] as Array).append(pr0)
	var merged_plazas: Array[Rect2] = []
	for bi in 9:
		var arr: Array = per_block[bi]
		if arr.is_empty():
			continue
		if not block_has_lot[bi] and arr.size() >= 2:
			var mr: Rect2 = arr[0]
			for k in range(1, arr.size()):
				mr = mr.merge(arr[k])
			if not _rect_excluded(mr):
				merged_plazas.append(mr)
		else:
			for r_sub in arr:
				merged_plazas.append(r_sub)

	var tri_cap := 404
	for pi in merged_plazas.size():
		if _total_tris(geos) > tri_cap - 14:
			break
		var pr: Rect2 = merged_plazas[pi]
		if pr.size.x < 14.0 or pr.size.y < 14.0:
			continue
		var wc := pr.get_center()
		var lx := wc.x - x0
		var lz := wc.y - z0
		var py := _base_y(wc.x, wc.y) + 0.28
		var ph := _hash_i(seed_i + pi * 97, int(wc.x * 3.0) ^ int(wc.y * 5.0))
		var kind := posmod(ph, 4)
		var sx := pr.size.x * 0.68
		var sz := pr.size.y * 0.68
		if kind == 0:
			_q_up(gw, lx, lz, sx, sz, py, C_POOL_WATER, uv_world)
			_rect_ring_up(neon, lx, lz, sx, sz, 0.85, py + 0.03, N_CYAN)
			_q_up_yaw(met, lx, lz, minf(sx, sz) * 0.26, minf(sx, sz) * 0.26, py + 0.12, PI * 0.25, C_TITANIUM)
			_q_up(neon, lx, lz, minf(sx, sz) * 0.14, minf(sx, sz) * 0.14, py + 0.16, N_GOLD)
		elif kind == 1:
			_q_up(roof, lx - sx * 0.22, lz, sx * 0.42, sz * 0.76, py + 0.06, C_FOLIAGE_JADE)
			_q_up(roof, lx + sx * 0.22, lz, sx * 0.42, sz * 0.76, py + 0.06, C_FOLIAGE_CYAN)
			_rect_ring_up(neon, lx, lz, sx * 0.88, sz * 0.84, 0.75, py + 0.08, N_TEAL)
		elif kind == 2:
			_q_up(roof, lx, lz, sx * 0.92, sz * 0.92, py, C_PAD_SLATE)
			_rect_ring_up(neon, lx, lz, sx * 0.90, sz * 0.90, 0.85, py + 0.05, N_CYAN)
			_q_up(neon, lx, lz, sx * 0.84, 0.95, py + 0.07, N_MAGENTA)
			_q_up(neon, lx, lz, 0.95, sz * 0.84, py + 0.07, N_GOLD)
		else:
			var d := minf(sx, sz) * 0.84
			_q_up(roof, lx, lz, d, d, py, C_PAD_SLATE)
			_rect_ring_up(neon, lx, lz, d, d, 0.85, py + 0.05, N_GOLD)
			_q_up_yaw(neon, lx, lz, d * 0.42, d * 0.42, py + 0.07, PI * 0.25, N_CYAN)


# ==============================================================================
# detail >= 1 : Street Grid (Sidewalks, Markings, Crosswalks & Street Furniture)
# ==============================================================================

static func _build_near_street_grid(geos: Dictionary, rect: Rect2, parity: int, check_excl: bool) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var glass: Geo = geos["facade_glass"]
	var neon: Geo = geos["neon"]

	var x0 := rect.position.x
	var z0 := rect.position.y
	var s_offs := [SX0, SX1]

	# 1A. 9 Raised Chamfered Granite/Titanium Sidewalk Blocks (y = 0.22m)
	for bz in 3:
		for bx in 3:
			var bl := _block_local_rect(bx, bz)
			var wrect := Rect2(bl.position.x + x0, bl.position.y + z0, bl.size.x, bl.size.y)
			if check_excl and _rect_excluded(wrect):
				continue
			var lc := bl.get_center()
			var by := _base_y(lc.x + x0, lc.y + z0) if check_excl else 0.0
			_box5_y(met, lc.x, lc.y, bl.size.x + 0.34, bl.size.y + 0.34, 0.0, by + 0.13, C_CURB)
			var scol := C_SIDEWALK if ((bx + bz + parity) & 1) == 0 else C_SIDEWALK_ALT
			_box5_y(con, lc.x, lc.y, bl.size.x, bl.size.y, 0.0, by + SIDEWALK_H, scol)

			var hx := bl.size.x * 0.5 - 1.15
			var hz := bl.size.y * 0.5 - 1.15
			var cy_top := by + SIDEWALK_H + 0.012
			for sx_s in [-1.0, 1.0]:
				for sz_s in [-1.0, 1.0]:
					var kx := lc.x + float(sx_s) * hx
					var kz := lc.y + float(sz_s) * hz
					_q_up(met, kx, kz, 1.85, 1.85, cy_top, C_TITANIUM)
					var c_led := N_CYAN if ((bx + bz) & 1) == 0 else N_GOLD
					_q_up(neon, kx + float(sx_s) * 0.78, kz + float(sz_s) * 0.78, 0.38, 0.38, cy_top + 0.006, c_led)

	# 1B. Arterial Boulevard Medians, Lane Dashes & Roadside Storm Grates
	for bi in 3:
		var seg_start := INNER_MARGIN + float(bi) * (CELL + STREET_W)
		var seg_mid := seg_start + CELL * 0.5
		var med_len := CELL - 12.0

		for side in 2:
			var ez := 0.44 if side == 0 else (CHUNK - 0.44)
			var lane_z := 4.55 if side == 0 else (CHUNK - 4.55)
			var grate_z := 8.15 if side == 0 else (CHUNK - 8.15)
			if not (check_excl and _excluded(x0 + seg_mid, z0 + ez, 4.0)):
				var ry := _base_y(x0 + seg_mid, z0 + ez) if check_excl else 0.0
				_box5_y(con, seg_mid, ez, med_len, 0.64, 0.0, ry + 0.17, C_CURB)
				_q_up(roof, seg_mid, ez, med_len - 1.6, 0.38, ry + 0.18, C_FOLIAGE_JADE if ((bi + side) & 1) == 0 else C_PAD_SLATE)
				_q_up(neon, seg_mid, ez, med_len - 3.0, 0.13, ry + 0.19, N_CYAN if ((bi + parity) & 1) == 0 else N_GOLD)
				for di in 4:
					_q_up(con, seg_start + 9.5 + float(di) * 16.8, lane_z, 6.2, 0.22, ry + 0.018, C_LANE_WHITE)
				_q_up(met, seg_mid - 18.0, grate_z, 2.2, 0.62, ry + 0.016, C_GRATE)
				_q_up(met, seg_mid + 18.0, grate_z, 2.2, 0.62, ry + 0.016, C_GRATE)

		for side in 2:
			var ex := 0.44 if side == 0 else (CHUNK - 0.44)
			var lane_x := 4.55 if side == 0 else (CHUNK - 4.55)
			var grate_x := 8.15 if side == 0 else (CHUNK - 8.15)
			if not (check_excl and _excluded(x0 + ex, z0 + seg_mid, 4.0)):
				var ry := _base_y(x0 + ex, z0 + seg_mid) if check_excl else 0.0
				_box5_y(con, ex, seg_mid, 0.64, med_len, 0.0, ry + 0.17, C_CURB)
				_q_up(roof, ex, seg_mid, 0.38, med_len - 1.6, ry + 0.18, C_FOLIAGE_CYAN if ((bi + side) & 1) == 0 else C_PAD_SLATE)
				_q_up(neon, ex, seg_mid, 0.13, med_len - 3.0, ry + 0.19, N_GOLD if ((bi + parity) & 1) == 0 else N_CYAN)
				for di in 4:
					_q_up(con, lane_x, seg_start + 9.5 + float(di) * 16.8, 0.22, 6.2, ry + 0.018, C_LANE_WHITE)
				_q_up(met, grate_x, seg_mid - 18.0, 0.62, 2.2, ry + 0.016, C_GRATE)
				_q_up(met, grate_x, seg_mid + 18.0, 0.62, 2.2, ry + 0.016, C_GRATE)

	# Internal Cross Streets Centerline Dashes & Storm Grates
	for bi in 3:
		var seg_start := INNER_MARGIN + float(bi) * (CELL + STREET_W)
		var seg_mid := seg_start + CELL * 0.5
		for so in s_offs:
			var sx_f: float = so
			if not (check_excl and _excluded(x0 + sx_f, z0 + seg_mid, 4.0)):
				var ry := _base_y(x0 + sx_f, z0 + seg_mid) if check_excl else 0.0
				for di in 4:
					_q_up(con, sx_f, seg_start + 10.5 + float(di) * 16.2, 0.20, 5.2, ry + 0.018, C_LANE_GOLD)
				_q_up(met, sx_f - 3.25, seg_mid - 14.0, 0.54, 1.9, ry + 0.016, C_GRATE)
				_q_up(met, sx_f + 3.25, seg_mid + 14.0, 0.54, 1.9, ry + 0.016, C_GRATE)
			if not (check_excl and _excluded(x0 + seg_mid, z0 + sx_f, 4.0)):
				var ry2 := _base_y(x0 + seg_mid, z0 + sx_f) if check_excl else 0.0
				for di in 4:
					_q_up(con, seg_start + 10.5 + float(di) * 16.2, sx_f, 5.2, 0.20, ry2 + 0.018, C_LANE_GOLD)
				_q_up(met, seg_mid - 14.0, sx_f - 3.25, 1.9, 0.54, ry2 + 0.016, C_GRATE)
				_q_up(met, seg_mid + 14.0, sx_f + 3.25, 1.9, 0.54, ry2 + 0.016, C_GRATE)

	# 4 Internal 4-Way Intersections: Stop Lines, Cyber Crosswalks, Lamps & Bollards
	for xi in 2:
		for zi in 2:
			var ix: float = s_offs[xi]
			var iz: float = s_offs[zi]
			if check_excl and _excluded(x0 + ix, z0 + iz, 5.0):
				continue
			var ry := _base_y(x0 + ix, z0 + iz) if check_excl else 0.0
			var n_pri := N_CYAN if ((xi + zi) & 1) == 0 else N_GOLD
			var n_sec := N_GOLD if n_pri == N_CYAN else N_CYAN
			_q_up_yaw(met, ix, iz, 2.2, 2.2, ry + 0.018, PI * 0.25, C_DARK_METAL)
			_q_up_yaw(neon, ix, iz, 0.72, 0.72, ry + 0.024, PI * 0.25, n_pri)
			_add_crosswalk(con, neon, ix, iz - 5.4, true, 6.8, ry, n_pri, -1.0)
			_add_crosswalk(con, neon, ix, iz + 5.4, true, 6.8, ry, n_pri, 1.0)
			_add_crosswalk(con, neon, ix - 5.4, iz, false, 6.8, ry, n_sec, -1.0)
			_add_crosswalk(con, neon, ix + 5.4, iz, false, 6.8, ry, n_sec, 1.0)

			# Diagonal pair of cantilevered intersection lamps + 4 corner crash bollards
			_add_street_lamp(con, met, neon, ix - 4.35, iz - 4.35, PI * 0.25, 6.8, false, n_pri, ry + SIDEWALK_H)
			_add_street_lamp(con, met, neon, ix + 4.35, iz + 4.35, -PI * 0.75, 6.8, false, n_sec, ry + SIDEWALK_H)
			for sx_s in [-1.0, 1.0]:
				for sz_s in [-1.0, 1.0]:
					_add_bollard(met, neon, ix + float(sx_s) * 4.75, iz + float(sz_s) * 4.05, ry + SIDEWALK_H, n_pri)
					_add_bollard(met, neon, ix + float(sx_s) * 4.05, iz + float(sz_s) * 4.75, ry + SIDEWALK_H, n_sec)

	# 8 Arterial Mouth Crosswalks + Half-Boulevard Crosswalks
	for xi in 2:
		var ix: float = s_offs[xi]
		if not (check_excl and _excluded(x0 + ix, z0 + 6.0, 4.0)):
			var ry0 := _base_y(x0 + ix, z0 + 6.0) if check_excl else 0.0
			_add_crosswalk(con, neon, ix, 9.4, true, 6.8, ry0, N_CYAN, 1.0)
			_add_arterial_half_crosswalk(con, neon, ix - 6.6, 4.5, false, ry0, N_GOLD)
		if not (check_excl and _excluded(x0 + ix, z0 + CHUNK - 6.0, 4.0)):
			var ry1 := _base_y(x0 + ix, z0 + CHUNK - 6.0) if check_excl else 0.0
			_add_crosswalk(con, neon, ix, CHUNK - 9.4, true, 6.8, ry1, N_GOLD, -1.0)
			_add_arterial_half_crosswalk(con, neon, ix + 6.6, CHUNK - 4.5, false, ry1, N_CYAN)
	for zi in 2:
		var iz: float = s_offs[zi]
		if not (check_excl and _excluded(x0 + 6.0, z0 + iz, 4.0)):
			var rx0 := _base_y(x0 + 6.0, z0 + iz) if check_excl else 0.0
			_add_crosswalk(con, neon, 9.4, iz, false, 6.8, rx0, N_GOLD, 1.0)
			_add_arterial_half_crosswalk(con, neon, 4.5, iz + 6.6, true, rx0, N_CYAN)
		if not (check_excl and _excluded(x0 + CHUNK - 6.0, z0 + iz, 4.0)):
			var rx1 := _base_y(x0 + CHUNK - 6.0, z0 + iz) if check_excl else 0.0
			_add_crosswalk(con, neon, CHUNK - 9.4, iz, false, 6.8, rx1, N_CYAN, -1.0)
			_add_arterial_half_crosswalk(con, neon, CHUNK - 4.5, iz - 6.6, true, rx1, N_GOLD)

	# 1C. Arterial Twin-Arm Street Lamps (8 boulevard lamps), 2 Glass Transit Shelters & 4 Holo Totems
	for bi in [0, 2]:
		var sm := INNER_MARGIN + (float(bi) + 0.5) * CELL + float(bi) * STREET_W
		var lcol := N_CYAN if ((bi + parity) & 1) == 0 else N_GOLD
		var lsec := N_GOLD if lcol == N_CYAN else N_CYAN
		if not (check_excl and _excluded(x0 + sm, z0 + 9.15, 3.0)):
			_add_street_lamp(con, met, neon, sm, 9.15, 0.0, 8.2, true, lcol, (_base_y(x0 + sm, z0 + 9.15) if check_excl else 0.0) + SIDEWALK_H)
		if not (check_excl and _excluded(x0 + sm, z0 + CHUNK - 9.15, 3.0)):
			_add_street_lamp(con, met, neon, sm, CHUNK - 9.15, PI, 8.2, true, lsec, (_base_y(x0 + sm, z0 + CHUNK - 9.15) if check_excl else 0.0) + SIDEWALK_H)
		if not (check_excl and _excluded(x0 + 9.15, z0 + sm, 3.0)):
			_add_street_lamp(con, met, neon, 9.15, sm, -PI * 0.5, 8.2, true, lcol, (_base_y(x0 + 9.15, z0 + sm) if check_excl else 0.0) + SIDEWALK_H)
		if not (check_excl and _excluded(x0 + CHUNK - 9.15, z0 + sm, 3.0)):
			_add_street_lamp(con, met, neon, CHUNK - 9.15, sm, PI * 0.5, 8.2, true, lsec, (_base_y(x0 + CHUNK - 9.15, z0 + sm) if check_excl else 0.0) + SIDEWALK_H)

	var mid_seg := INNER_MARGIN + 1.5 * CELL + STREET_W
	if parity == 0:
		if not (check_excl and _excluded(x0 + mid_seg, z0 + 10.3, 6.0)):
			_add_transit_shelter(con, met, glass, neon, mid_seg, 10.3, 0.0, N_CYAN, (_base_y(x0 + mid_seg, z0 + 10.3) if check_excl else 0.0) + SIDEWALK_H)
		if not (check_excl and _excluded(x0 + mid_seg, z0 + CHUNK - 10.3, 6.0)):
			_add_transit_shelter(con, met, glass, neon, mid_seg, CHUNK - 10.3, PI, N_GOLD, (_base_y(x0 + mid_seg, z0 + CHUNK - 10.3) if check_excl else 0.0) + SIDEWALK_H)
	else:
		if not (check_excl and _excluded(x0 + 10.3, z0 + mid_seg, 6.0)):
			_add_transit_shelter(con, met, glass, neon, 10.3, mid_seg, -PI * 0.5, N_GOLD, (_base_y(x0 + 10.3, z0 + mid_seg) if check_excl else 0.0) + SIDEWALK_H)
		if not (check_excl and _excluded(x0 + CHUNK - 10.3, z0 + mid_seg, 6.0)):
			_add_transit_shelter(con, met, glass, neon, CHUNK - 10.3, mid_seg, PI * 0.5, N_CYAN, (_base_y(x0 + CHUNK - 10.3, z0 + mid_seg) if check_excl else 0.0) + SIDEWALK_H)

	if not (check_excl and _excluded(x0 + s_offs[0] - 4.8, z0 + 10.2, 3.0)):
		_add_holo_totem(met, glass, neon, s_offs[0] - 4.8, 10.2, 0.0, N_CYAN, N_MAGENTA, (_base_y(x0 + s_offs[0] - 4.8, z0 + 10.2) if check_excl else 0.0) + SIDEWALK_H)
	if not (check_excl and _excluded(x0 + s_offs[1] + 4.8, z0 + CHUNK - 10.2, 3.0)):
		_add_holo_totem(met, glass, neon, s_offs[1] + 4.8, CHUNK - 10.2, PI, N_GOLD, N_CYAN, (_base_y(x0 + s_offs[1] + 4.8, z0 + CHUNK - 10.2) if check_excl else 0.0) + SIDEWALK_H)
	if not (check_excl and _excluded(x0 + 10.2, z0 + s_offs[1] + 4.8, 3.0)):
		_add_holo_totem(met, glass, neon, 10.2, s_offs[1] + 4.8, PI * 0.5, N_TEAL, N_GOLD, (_base_y(x0 + 10.2, z0 + s_offs[1] + 4.8) if check_excl else 0.0) + SIDEWALK_H)
	if not (check_excl and _excluded(x0 + CHUNK - 10.2, z0 + s_offs[0] - 4.8, 3.0)):
		_add_holo_totem(met, glass, neon, CHUNK - 10.2, s_offs[0] - 4.8, -PI * 0.5, N_MAGENTA, N_CYAN, (_base_y(x0 + CHUNK - 10.2, z0 + s_offs[0] - 4.8) if check_excl else 0.0) + SIDEWALK_H)


static func _add_crosswalk(con: Geo, neon: Geo, lx: float, lz: float, span_x: bool, width: float, ry: float, ncol: Color, stop_dir: float) -> void:
	var y_m := ry + 0.020
	var y_n := ry + 0.024
	if span_x:
		_q_up(con, lx, lz + stop_dir * 1.95, width * 0.92, 0.36, y_m, C_LANE_WHITE)
		_q_up(neon, lx, lz - stop_dir * 1.45, width * 0.94, 0.14, y_n, ncol)
		for i in 5:
			var ox := (float(i) - 2.0) * (width / 5.2)
			if (i & 1) == 1:
				_q_up(neon, lx + ox, lz, 0.52, 2.35, y_n, ncol)
			else:
				_q_up(con, lx + ox, lz, 0.64, 2.40, y_m, C_LANE_WHITE)
	else:
		_q_up(con, lx + stop_dir * 1.95, lz, 0.36, width * 0.92, y_m, C_LANE_WHITE)
		_q_up(neon, lx - stop_dir * 1.45, lz, 0.14, width * 0.94, y_n, ncol)
		for i in 5:
			var oz := (float(i) - 2.0) * (width / 5.2)
			if (i & 1) == 1:
				_q_up(neon, lx, lz + oz, 2.35, 0.52, y_n, ncol)
			else:
				_q_up(con, lx, lz + oz, 2.40, 0.64, y_m, C_LANE_WHITE)


static func _add_arterial_half_crosswalk(con: Geo, neon: Geo, lx: float, lz: float, span_x: bool, ry: float, ncol: Color) -> void:
	var y_m := ry + 0.020
	var y_n := ry + 0.024
	for i in 4:
		var off := (float(i) - 1.5) * 1.75
		if span_x:
			if i == 1 or i == 2:
				_q_up(neon, lx + off, lz, 0.54, 2.8, y_n, ncol)
			else:
				_q_up(con, lx + off, lz, 0.68, 2.8, y_m, C_LANE_WHITE)
		else:
			if i == 1 or i == 2:
				_q_up(neon, lx, lz + off, 2.8, 0.54, y_n, ncol)
			else:
				_q_up(con, lx, lz + off, 2.8, 0.68, y_m, C_LANE_WHITE)


static func _add_street_lamp(con: Geo, met: Geo, neon: Geo, lx: float, lz: float, yaw: float, h: float, twin_arm: bool, ncol: Color, y0: float) -> void:
	_box5_y(con, lx, lz, 0.58, 0.58, y0 - 0.04, y0 + 0.55, C_CURB, yaw)
	_box5_y(met, lx, lz, 0.22, 0.22, y0 + 0.55, y0 + h, C_TITANIUM, yaw)
	var b := Basis(Vector3.UP, yaw)
	var fwd := b * Vector3(0.0, 0.0, -1.0)
	var arm1 := Vector3(lx, 0.0, lz) + fwd * 1.45
	_box5_y(met, arm1.x, arm1.z, 0.18, 3.0, y0 + h - 0.22, y0 + h, C_TITANIUM, yaw)
	var head1 := Vector3(lx, y0 + h - 0.28, lz) + fwd * 2.45
	_box_basis(neon, Vector3(0.42, 0.14, 1.35), head1, b, ncol)
	if twin_arm:
		var arm2 := Vector3(lx, 0.0, lz) - fwd * 0.85
		_box5_y(met, arm2.x, arm2.z, 0.15, 1.75, y0 + h - 1.44, y0 + h - 1.26, C_TITANIUM, yaw)
		var head2 := Vector3(lx, y0 + h - 1.50, lz) - fwd * 1.42
		_box_basis(neon, Vector3(0.32, 0.11, 0.85), head2, b, N_GOLD if ncol == N_CYAN else N_CYAN)


static func _add_bollard(met: Geo, neon: Geo, lx: float, lz: float, y0: float, ncol: Color) -> void:
	_box5_y(met, lx, lz, 0.24, 0.24, y0, y0 + 0.86, C_DARK_METAL)
	_q_up(neon, lx, lz, 0.25, 0.25, y0 + 0.875, ncol)


static func _add_transit_shelter(con: Geo, met: Geo, glass: Geo, neon: Geo, lx: float, lz: float, yaw: float, ncol: Color, y0: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box5_y(con, lx, lz, 8.8, 2.6, y0 - 0.02, y0 + 0.14, C_PLINTH_HI, yaw)
	var edge_p := Vector3(lx, 0.0, lz) + b * Vector3(0.0, 0.0, -1.18)
	_q_up_yaw(neon, edge_p.x, edge_p.z, 8.4, 0.16, y0 + 0.155, yaw, ncol)
	for sx_s in [-1.0, 1.0]:
		var px := Vector3(lx, 0.0, lz) + b * Vector3(float(sx_s) * 3.4, 0.0, 0.88)
		_box5_y(met, px.x, px.z, 0.28, 0.34, y0 + 0.14, y0 + 3.45, C_TITANIUM, yaw)
	var back_p := Vector3(lx, y0 + 1.75, lz) + b * Vector3(0.0, 0.0, 0.88)
	_box_basis(glass, Vector3(7.2, 2.6, 0.14), back_p, b, C_SAPPHIRE_GLASS)
	var roof_p := Vector3(lx, y0 + 3.48, lz) + b * Vector3(0.0, 0.0, -0.05)
	_box_basis(glass, Vector3(8.6, 0.16, 2.55), roof_p, b, C_SAPPHIRE_GLASS)
	_box5_y(met, roof_p.x, roof_p.z, 8.8, 2.70, y0 + 3.44, y0 + 3.60, C_TITANIUM, yaw)
	var led_p := Vector3(lx, y0 + 3.38, lz) + b * Vector3(0.0, 0.0, -1.10)
	_box_basis(neon, Vector3(8.2, 0.10, 0.18), led_p, b, ncol)
	var bench_p := Vector3(lx, 0.0, lz) + b * Vector3(0.0, 0.0, 0.38)
	_box5_y(met, bench_p.x, bench_p.z, 4.8, 0.56, y0 + 0.14, y0 + 0.62, C_TITANIUM, yaw)


static func _add_holo_totem(met: Geo, glass: Geo, neon: Geo, lx: float, lz: float, yaw: float, c1: Color, c2: Color, y0: float) -> void:
	var b := Basis(Vector3.UP, yaw)
	_box5_y(met, lx, lz, 0.86, 0.38, y0, y0 + 1.05, C_DARK_METAL, yaw)
	_box_basis(glass, Vector3(0.76, 2.35, 0.12), Vector3(lx, y0 + 2.22, lz), b, C_SAPPHIRE_GLASS)
	_box_basis(neon, Vector3(0.82, 0.12, 0.16), Vector3(lx, y0 + 3.44, lz), b, c1)
	_box_basis(neon, Vector3(0.64, 0.10, 0.16), Vector3(lx, y0 + 2.45, lz), b, c2)


# ==============================================================================
# 2. Building Podium Forecourts (2-Tier Stepped Plinths, Drop-Off Bays & Planters)
# ==============================================================================

static func _build_podium_forecourts(geos: Dictionary, rect: Rect2, lots: Array) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var neon: Geo = geos["neon"]

	var x0 := rect.position.x
	var z0 := rect.position.y

	for lot in lots:
		if _total_tris(geos) > 4950:
			break
		var wc: Vector3 = lot["center"]
		if _excluded(wc.x, wc.z, 2.0):
			continue
		var lx := wc.x - x0
		var lz := wc.z - z0
		var fp: Vector2 = lot["footprint"]
		var lseed := int(lot.get("seed", 1))
		var by := _base_y(wc.x, wc.z) + SIDEWALK_H

		var bx := clampi(int(floor((lx - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bz := clampi(int(floor((lz - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bw := _block_local_rect(bx, bz).grow(-0.35)

		var w1 := minf(fp.x + 3.8, bw.size.x)
		var d1 := minf(fp.y + 3.8, bw.size.y)
		var cx1 := clampf(lx, bw.position.x + w1 * 0.5, bw.position.x + bw.size.x - w1 * 0.5)
		var cz1 := clampf(lz, bw.position.y + d1 * 0.5, bw.position.y + bw.size.y - d1 * 0.5)
		_box5_y(con, cx1, cz1, w1, d1, by - 0.02, by + 0.18, C_PLINTH_LO)

		var w2 := minf(fp.x + 1.9, w1 - 0.7)
		var d2 := minf(fp.y + 1.9, d1 - 0.7)
		_box5_y(con, cx1, cz1, w2, d2, by + 0.18, by + 0.34, C_PLINTH_HI)

		var d_south := absf((lz - fp.y * 0.5) - bw.position.y)
		var d_north := absf((bw.position.y + bw.size.y) - (lz + fp.y * 0.5))
		var d_west := absf((lx - fp.x * 0.5) - bw.position.x)
		var d_east := absf((bw.position.x + bw.size.x) - (lx + fp.x * 0.5))
		var min_d := minf(minf(d_south, d_north), minf(d_west, d_east))

		var ucol := N_GOLD if (lseed & 1) == 0 else N_CYAN
		var has_planters := minf(fp.x, fp.y) >= 24.0 and _total_tris(geos) < 4100

		if min_d == d_south or min_d == d_north:
			var sgn := -1.0 if min_d == d_south else 1.0
			var edge_z := cz1 + sgn * (d1 * 0.5)
			var wall_z := lz + sgn * (fp.y * 0.5 + 0.32)
			var bay_w := clampf(fp.x * 0.46, 5.5, 16.0)
			_q_up(met, lx, edge_z - sgn * 0.95, bay_w, 1.85, by + 0.352, C_DARK_METAL)
			_q_up(met, lx, edge_z - sgn * 0.15, bay_w + 0.8, 0.28, by + 0.192, C_TITANIUM)
			_q_up(neon, lx, wall_z, fp.x * 0.78, 0.22, by + 0.356, ucol)
			_q_up(neon, lx, cz1 - sgn * (d2 * 0.5 - 0.25), fp.x * 0.62, 0.16, by + 0.354, N_CYAN if ucol == N_GOLD else N_GOLD)
			if has_planters:
				for sx_p in [-1.0, 1.0]:
					_add_corner_planter(con, roof, neon, cx1 + float(sx_p) * (w1 * 0.5 - 1.45), edge_z - sgn * 1.35, by + 0.18, lseed + int(sx_p))
		else:
			var sgn := -1.0 if min_d == d_west else 1.0
			var edge_x := cx1 + sgn * (w1 * 0.5)
			var wall_x := lx + sgn * (fp.x * 0.5 + 0.32)
			var bay_d := clampf(fp.y * 0.46, 5.5, 16.0)
			_q_up(met, edge_x - sgn * 0.95, lz, 1.85, bay_d, by + 0.352, C_DARK_METAL)
			_q_up(met, edge_x - sgn * 0.15, lz, 0.28, bay_d + 0.8, by + 0.192, C_TITANIUM)
			_q_up(neon, wall_x, lz, 0.22, fp.y * 0.78, by + 0.356, ucol)
			_q_up(neon, cx1 - sgn * (w2 * 0.5 - 0.25), lz, 0.16, fp.y * 0.62, by + 0.354, N_CYAN if ucol == N_GOLD else N_GOLD)
			if has_planters:
				for sz_p in [-1.0, 1.0]:
					_add_corner_planter(con, roof, neon, edge_x - sgn * 1.35, cz1 + float(sz_p) * (d1 * 0.5 - 1.45), by + 0.18, lseed + int(sz_p))


static func _add_corner_planter(con: Geo, roof: Geo, neon: Geo, lx: float, lz: float, y0: float, hseed: int) -> void:
	_box5_y(con, lx, lz, 2.35, 2.35, y0, y0 + 0.46, C_PLINTH_HI)
	_box5_y(roof, lx, lz, 1.78, 1.78, y0 + 0.46, y0 + 1.55, C_FOLIAGE_JADE if (hseed & 1) == 0 else C_FOLIAGE_CYAN, PI * 0.25)
	_q_up(neon, lx, lz, 1.95, 0.16, y0 + 0.475, N_TEAL)


# ==============================================================================
# 3. Four Signature Upper-City Civic Plazas (Filling Corridor & Civic Parcels)
# ==============================================================================

static func _build_thematic_plazas(geos: Dictionary, rect: Rect2, seed_i: int, lots: Array, plazas: Array) -> void:
	var x0 := rect.position.x
	var z0 := rect.position.y
	var uv_world := Vector2(x0, z0)

	# Identify which of the 3x3 blocks contain at least one building lot
	var block_has_lot := [false, false, false, false, false, false, false, false, false]
	for lot in lots:
		var wc_l: Vector3 = lot["center"]
		var bxi := clampi(int(floor((wc_l.x - x0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bzi := clampi(int(floor((wc_l.z - z0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		block_has_lot[bzi * 3 + bxi] = true

	# Coalesce sub-parcels on corridor-cleared (lot-free) blocks into monumental unified civic plazas!
	var per_block := [[], [], [], [], [], [], [], [], []]
	for p in plazas:
		var pr: Rect2 = p
		if pr.size.x < 9.0 or pr.size.y < 9.0 or _rect_excluded(pr):
			continue
		var pc_w := pr.get_center()
		var bxi := clampi(int(floor((pc_w.x - x0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		var bzi := clampi(int(floor((pc_w.y - z0 - INNER_MARGIN) / (CELL + STREET_W))), 0, 2)
		(per_block[bzi * 3 + bxi] as Array).append(pr)

	var valid: Array[Rect2] = []
	for bi in 9:
		var arr: Array = per_block[bi]
		if arr.is_empty():
			continue
		if not block_has_lot[bi] and arr.size() >= 2:
			var merged_r: Rect2 = arr[0]
			for k in range(1, arr.size()):
				merged_r = merged_r.merge(arr[k])
			if not _rect_excluded(merged_r):
				valid.append(merged_r)
			else:
				for r_sub in arr:
					valid.append(r_sub)
		else:
			for r_sub in arr:
				valid.append(r_sub)
	if valid.is_empty():
		return

	valid.sort_custom(func(a: Rect2, b: Rect2) -> bool: return (a.size.x * a.size.y) > (b.size.x * b.size.y))

	var hard_cap := 5020
	var n_plazas := valid.size()
	for pi in n_plazas:
		var cur_tris := _total_tris(geos)
		var rem := hard_cap - cur_tris
		if rem < 44:
			break
		var wpr: Rect2 = valid[pi]
		var lpr := Rect2(wpr.position.x - x0, wpr.position.y - z0, wpr.size.x, wpr.size.y)
		var min_dim := minf(lpr.size.x, lpr.size.y)
		var rem_count := maxi(1, n_plazas - pi)
		var share := rem / rem_count
		var rich := share >= 215 and min_dim >= 22.0

		var wc := wpr.get_center()
		var by := _base_y(wc.x, wc.y) + SIDEWALK_H
		if rem < 270:
			if rem >= 80:
				_plaza_pocket(geos, lpr, by, seed_i + pi * 37)
			continue
		if min_dim < 12.5:
			_plaza_pocket(geos, lpr, by, seed_i + pi * 37)
			continue

		var ph := _hash_i(seed_i + pi * 131, int(wc.x * 7.0) ^ int(wc.y * 11.0))
		var theme := posmod(ph + pi, 4)
		if theme == 0:
			_plaza_mirror_pool(geos, lpr, by, ph, rich, uv_world)
		elif theme == 1:
			_plaza_biolum_garden(geos, lpr, by, ph, rich)
		elif theme == 2:
			_plaza_atrium_skylight(geos, lpr, by, ph, rich)
		else:
			_plaza_drone_dock(geos, lpr, by, ph, rich)


static func _plaza_pocket(geos: Dictionary, lpr: Rect2, by: float, h: int) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var neon: Geo = geos["neon"]
	var lc := lpr.get_center()
	var w := lpr.size.x
	var d := lpr.size.y
	_box5_y(con, lc.x, lc.y, w * 0.88, d * 0.88, by - 0.02, by + 0.14, C_PLAZA_DECK)
	_box5_y(con, lc.x, lc.y, w * 0.52, d * 0.52, by + 0.14, by + 0.54, C_PLINTH_HI)
	_q_up(con, lc.x, lc.y, w * 0.44, d * 0.44, by + 0.555, C_SOIL)
	_add_biolum_tree(met, roof, neon, lc.x, lc.y, by + 0.54, minf(w, d) * 0.34, 3.4, (h & 1) == 0)


# --- Theme A: Sunken Mirror-Pool & Kinetic Twin-Star Ring Plaza ---
static func _plaza_mirror_pool(geos: Dictionary, lpr: Rect2, by: float, h: int, rich: bool, uv_world: Vector2) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var gw: Geo = geos["ground_wet"]
	var neon: Geo = geos["neon"]

	var lc := lpr.get_center()
	var w := lpr.size.x
	var d := lpr.size.y
	var pw := w * 0.68
	var pd := d * 0.68
	var rim_w := (w - pw) * 0.5
	var rim_d := (d - pd) * 0.5
	var deck_y := by + 0.20

	_box5_y(con, lc.x, lpr.position.y + rim_d * 0.5, w, rim_d, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lc.x, lpr.position.y + d - rim_d * 0.5, w, rim_d, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lpr.position.x + rim_w * 0.5, lc.y, rim_w, pd, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lpr.position.x + w - rim_w * 0.5, lc.y, rim_w, pd, by - 0.02, deck_y, C_PLAZA_DECK)

	var water_y := by + 0.045
	_q_up(gw, lc.x, lc.y, pw + 0.2, pd + 0.2, water_y, C_POOL_WATER, uv_world)
	_rect_ring_up(neon, lc.x, lc.y, pw - 0.8, pd - 0.8, 0.52, water_y + 0.015, N_CYAN)
	_rect_ring_up(neon, lc.x, lc.y, pw * 0.56, pd * 0.56, 0.38, water_y + 0.018, N_GOLD)

	var min_p := minf(pw, pd)
	var ped_w := clampf(min_p * 0.20, 2.4, 5.2)
	_box5_y(con, lc.x, lc.y, ped_w * 1.35, ped_w * 1.35, water_y, deck_y + 0.35, C_POOL_RIM, PI * 0.25)
	_box5_y(met, lc.x, lc.y, ped_w * 0.68, ped_w * 0.68, deck_y + 0.35, deck_y + 1.55, C_TITANIUM)

	var r_rad := clampf(min_p * 0.28, 3.2, 7.2)
	var sc_center := Vector3(lc.x, deck_y + 1.55 + r_rad * 0.92, lc.y)
	var segs := 6 if rich else 4
	var b_ring1 := Basis.from_euler(Vector3(0.58, float(h & 7) * 0.4, 0.36))
	var b_ring2 := Basis.from_euler(Vector3(-0.52, float(h & 7) * 0.4 + 1.15, -0.44))
	_add_3d_ring(met, sc_center, r_rad, segs, 0.34, b_ring1, C_TITANIUM)
	_add_3d_ring(met, sc_center, r_rad * 0.84, segs, 0.30, b_ring2, C_TITANIUM)
	_add_3d_ring(neon, sc_center, r_rad * 0.76, 4, 0.13, b_ring1, N_GOLD if (h & 1) == 0 else N_CYAN)
	_box_basis(neon, Vector3(r_rad * 0.36, r_rad * 0.36, r_rad * 0.36), sc_center,
		Basis.from_euler(Vector3(0.78, 0.62, 0.45)), N_CYAN if (h & 1) == 0 else N_MAGENTA)

	if rich:
		var blen := clampf(pw * 0.34, 3.2, 6.8)
		for sgn in [-1.0, 1.0]:
			var bz_p := lc.y + float(sgn) * (pd * 0.5 + rim_d * 0.45)
			_box5_y(con, lc.x - pw * 0.24, bz_p, blen, 0.72, deck_y, deck_y + 0.48, C_PLINTH_HI)
			_q_up(neon, lc.x - pw * 0.24, bz_p, blen * 0.92, 0.86, deck_y + 0.015, N_GOLD)
			_box5_y(con, lc.x + pw * 0.24, bz_p, blen, 0.72, deck_y, deck_y + 0.48, C_PLINTH_HI)
			_q_up(neon, lc.x + pw * 0.24, bz_p, blen * 0.92, 0.86, deck_y + 0.015, N_GOLD)


static func _add_3d_ring(g: Geo, center: Vector3, radius: float, segs: int, thick: float, basis: Basis, col: Color) -> void:
	var step := TAU / float(segs)
	var chord := 2.0 * radius * sin(PI / float(segs)) + thick * 0.45
	for i in segs:
		var ang := (float(i) + 0.5) * step
		var local_p := Vector3(cos(ang) * radius, sin(ang) * radius, 0.0)
		var local_b := Basis(Vector3.BACK, ang + PI * 0.5)
		_box_basis(g, Vector3(chord, thick, thick), center + basis * local_p, basis * local_b, col)


# --- Theme B: Bioluminescent Skyport Eco-Garden ---
static func _plaza_biolum_garden(geos: Dictionary, lpr: Rect2, by: float, h: int, rich: bool) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var neon: Geo = geos["neon"]

	var lc := lpr.get_center()
	var w := lpr.size.x
	var d := lpr.size.y
	var deck_y := by + 0.14
	_box5_y(con, lc.x, lc.y, w, d, by - 0.02, deck_y, C_PLAZA_DECK)

	var path_w := clampf(minf(w, d) * 0.22, 3.6, 7.2)
	var qw := (w - path_w - 2.4) * 0.5
	var qd := (d - path_w - 2.4) * 0.5
	if qw > 2.6 and qd > 2.6:
		for sx_s in [-1.0, 1.0]:
			for sz_s in [-1.0, 1.0]:
				var qx := lc.x + float(sx_s) * (path_w * 0.5 + qw * 0.5)
				var qz := lc.y + float(sz_s) * (path_w * 0.5 + qd * 0.5)
				_box5_y(con, qx, qz, qw, qd, deck_y, deck_y + 0.52, C_PLINTH_HI)
				_q_up(con, qx, qz, qw - 0.7, qd - 0.7, deck_y + 0.535, C_SOIL)
				_q_up(neon, qx - float(sx_s) * (qw * 0.5 + 0.08), qz, 0.18, qd * 0.86, deck_y + 0.02, N_TEAL)

				var is_jade := ((int(sx_s + sz_s * 2.0) + h) & 1) == 0
				_add_biolum_tree(met, roof, neon, qx, qz, deck_y + 0.52,
					clampf(minf(qw, qd) * 0.54, 3.0, 8.8), 4.8 + float((h + int(sx_s * 3.0)) & 3) * 0.75, is_jade)
				if rich and maxf(qw, qd) > 16.0:
					var ox := (qw * 0.26) if qw >= qd else 0.0
					var oz := (qd * 0.26) if qd > qw else 0.0
					_add_biolum_tree(met, roof, neon, qx + float(sx_s) * ox, qz + float(sz_s) * oz,
						deck_y + 0.52, clampf(minf(qw, qd) * 0.38, 2.4, 5.8), 3.8, not is_jade)

	var span_along_x := w >= d
	var p_count := 3 if rich else 2
	for pi in p_count:
		var t := (float(pi) + 0.5) / float(p_count) - 0.5
		if span_along_x:
			var gx := lc.x + t * (w * 0.64)
			_box5_y(met, gx, lc.y - path_w * 0.44, 0.28, 0.28, deck_y, deck_y + 3.4, C_TITANIUM)
			_box5_y(met, gx, lc.y + path_w * 0.44, 0.28, 0.28, deck_y, deck_y + 3.4, C_TITANIUM)
			_box5_y(met, gx, lc.y, 0.38, path_w + 0.8, deck_y + 3.4, deck_y + 3.64, C_TITANIUM)
			_q_up(neon, gx, lc.y, 0.20, path_w * 0.88, deck_y + 3.66, N_TEAL if (pi & 1) == 0 else N_GOLD)
		else:
			var gz := lc.y + t * (d * 0.64)
			_box5_y(met, lc.x - path_w * 0.44, gz, 0.28, 0.28, deck_y, deck_y + 3.4, C_TITANIUM)
			_box5_y(met, lc.x + path_w * 0.44, gz, 0.28, 0.28, deck_y, deck_y + 3.4, C_TITANIUM)
			_box5_y(met, lc.x, gz, path_w + 0.8, 0.38, deck_y + 3.4, deck_y + 3.64, C_TITANIUM)
			_q_up(neon, lc.x, gz, path_w * 0.88, 0.20, deck_y + 3.66, N_TEAL if (pi & 1) == 0 else N_GOLD)

	for sgn in [-1.0, 1.0]:
		if span_along_x:
			var bz_b := lc.y + float(sgn) * (path_w * 0.34)
			_box5_y(con, lc.x, bz_b, minf(w * 0.24, 5.4), 0.65, deck_y, deck_y + 0.46, C_PLINTH_LO)
			_q_up(neon, lc.x, bz_b, minf(w * 0.24, 5.4) * 0.92, 0.80, deck_y + 0.018, N_GOLD)
		else:
			var bx_b := lc.x + float(sgn) * (path_w * 0.34)
			_box5_y(con, bx_b, lc.y, 0.65, minf(d * 0.24, 5.4), deck_y, deck_y + 0.46, C_PLINTH_LO)
			_q_up(neon, bx_b, lc.y, 0.80, minf(d * 0.24, 5.4) * 0.92, deck_y + 0.018, N_GOLD)


static func _add_biolum_tree(met: Geo, roof: Geo, neon: Geo, lx: float, lz: float, y0: float, crown_w: float, h: float, jade: bool) -> void:
	_box5_y(met, lx, lz, 0.34, 0.34, y0, y0 + h * 0.62, C_DARK_METAL)
	var ccol := C_FOLIAGE_JADE if jade else C_FOLIAGE_CYAN
	var ncol := N_TEAL if jade else N_CYAN
	_box5_y(roof, lx, lz, crown_w, crown_w, y0 + h * 0.56, y0 + h * 0.86, ccol, 0.0)
	_box5_y(roof, lx, lz, crown_w * 0.78, crown_w * 0.78, y0 + h * 0.76, y0 + h, ccol, PI * 0.25)
	_box_basis(neon, Vector3(crown_w * 0.56, 0.16, crown_w * 0.56), Vector3(lx, y0 + h * 0.54, lz), Basis(Vector3.UP, PI * 0.25), ncol)


# --- Theme C: Grand Subterranean Atrium Skylight Court ---
static func _plaza_atrium_skylight(geos: Dictionary, lpr: Rect2, by: float, h: int, rich: bool) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var glass: Geo = geos["facade_glass"]
	var neon: Geo = geos["neon"]

	var lc := lpr.get_center()
	var w := lpr.size.x
	var d := lpr.size.y
	var aw := w * 0.64
	var ad := d * 0.64
	var rim_w := (w - aw) * 0.5
	var rim_d := (d - ad) * 0.5
	var deck_y := by + 0.22

	_box5_y(con, lc.x, lpr.position.y + rim_d * 0.5, w, rim_d, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lc.x, lpr.position.y + d - rim_d * 0.5, w, rim_d, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lpr.position.x + rim_w * 0.5, lc.y, rim_w, ad, by - 0.02, deck_y, C_PLAZA_DECK)
	_box5_y(con, lpr.position.x + w - rim_w * 0.5, lc.y, rim_w, ad, by - 0.02, deck_y, C_PLAZA_DECK)

	var well_y := by + 0.03
	_q_up(roof, lc.x, lc.y, aw + 0.2, ad + 0.2, well_y, C_PAD_SLATE)
	for i in 3:
		var f := (float(i) - 1.0) * 0.30
		var nc := N_CYAN if i != 1 else N_MAGENTA
		_q_up(neon, lc.x, lc.y + ad * f, aw * 0.92, 0.58, well_y + 0.025, nc)
		_q_up(neon, lc.x + aw * f, lc.y, 0.52, ad * 0.92, well_y + 0.030, N_GOLD if i == 1 else N_CYAN)

	var sky_y := deck_y + 0.32
	_box5_y(glass, lc.x, lc.y, aw - 0.4, ad - 0.4, sky_y - 0.14, sky_y + 0.14, C_SAPPHIRE_GLASS)
	_rect_ring_up(neon, lc.x, lc.y, aw + 0.35, ad + 0.35, 0.24, deck_y + 0.02, N_CYAN if (h & 1) == 0 else N_MAGENTA)

	var ribs := 3 if rich else 2
	for ri in ribs:
		var rf := (float(ri) + 1.0) / float(ribs + 1) - 0.5
		_box5_y(met, lc.x + aw * rf, lc.y, 0.38, ad + 0.4, deck_y, sky_y + 0.24, C_TITANIUM)
		_box5_y(met, lc.x, lc.y + ad * rf, aw + 0.4, 0.38, deck_y, sky_y + 0.24, C_TITANIUM)
	_box5_y(met, lc.x, lc.y - ad * 0.5, aw + 0.6, 0.44, deck_y, sky_y + 0.22, C_TITANIUM)
	_box5_y(met, lc.x, lc.y + ad * 0.5, aw + 0.6, 0.44, deck_y, sky_y + 0.22, C_TITANIUM)

	if rich:
		for sx_s in [-1.0, 1.0]:
			var col_x := lc.x + float(sx_s) * (aw * 0.5 + rim_w * 0.52)
			for ci in 2:
				var col_z := lc.y + (float(ci) - 0.5) * (ad * 0.56)
				_box5_y(met, col_x, col_z, 0.56, 0.56, deck_y, deck_y + 4.2, C_TITANIUM)
				_box_basis(neon, Vector3(0.16, 3.6, 0.62), Vector3(col_x, deck_y + 2.1, col_z), Basis.IDENTITY, N_CYAN if ci == 0 else N_GOLD)
			_box5_y(met, col_x, lc.y, 0.72, ad * 0.88, deck_y + 4.2, deck_y + 4.62, C_TITANIUM)


# --- Theme D: Mobility & Drone Dock Plaza ---
static func _plaza_drone_dock(geos: Dictionary, lpr: Rect2, by: float, h: int, rich: bool) -> void:
	var con: Geo = geos["concrete"]
	var met: Geo = geos["metal"]
	var roof: Geo = geos["roof"]
	var glass: Geo = geos["facade_glass"]
	var neon: Geo = geos["neon"]

	var lc := lpr.get_center()
	var w := lpr.size.x
	var d := lpr.size.y
	var deck_y := by + 0.16
	_box5_y(con, lc.x, lc.y, w, d, by - 0.02, deck_y, C_PLAZA_DECK)

	var along_z := d >= w
	var pad_span := clampf(minf(w, d) * 0.62, 9.0, 28.0)
	var pad_c := Vector2(lc.x, lc.y + (d * 0.10 if along_z else 0.0))
	if not along_z:
		pad_c.x = lc.x + w * 0.10

	_q_up(roof, pad_c.x, pad_c.y, pad_span, pad_span, deck_y + 0.015, C_PAD_SLATE)
	var r_out := pad_span * 0.44
	var r_in := pad_span * 0.25
	_add_flat_polygon_ring(neon, pad_c.x, pad_c.y, r_out, 8, 0.52, deck_y + 0.028, N_CYAN)
	_add_flat_polygon_ring(neon, pad_c.x, pad_c.y, r_in, 6, 0.38, deck_y + 0.030, N_GOLD)

	var hw := r_in * 0.46
	_q_up(con, pad_c.x - hw * 0.55, pad_c.y, 0.38, hw * 1.35, deck_y + 0.032, C_LANE_WHITE)
	_q_up(con, pad_c.x + hw * 0.55, pad_c.y, 0.38, hw * 1.35, deck_y + 0.032, C_LANE_WHITE)
	_q_up(con, pad_c.x, pad_c.y, hw * 1.15, 0.38, deck_y + 0.032, C_LANE_WHITE)
	_q_up_yaw(neon, pad_c.x, pad_c.y, 0.85, 0.85, deck_y + 0.038, PI * 0.25, N_TEAL)

	for sx_s in [-1.0, 1.0]:
		for sz_s in [-1.0, 1.0]:
			var bx_p := pad_c.x + float(sx_s) * (pad_span * 0.48)
			var bz_p := pad_c.y + float(sz_s) * (pad_span * 0.48)
			_box5_y(met, bx_p, bz_p, 0.62, 0.62, deck_y, deck_y + 0.72, C_DARK_METAL)
			_q_up(neon, bx_p, bz_p, 0.44, 0.44, deck_y + 0.735, N_GOLD if ((int(sx_s + sz_s) + h) & 1) == 0 else N_CYAN)

	var term_yaw := 0.0 if along_z else -PI * 0.5
	var b_term := Basis(Vector3.UP, term_yaw)
	var term_c := Vector3(lc.x, 0.0, lpr.position.y + d * 0.16) if along_z else Vector3(lpr.position.x + w * 0.16, 0.0, lc.y)
	var term_w := clampf((w if along_z else d) * 0.58, 7.5, 20.0)

	_box5_y(con, term_c.x, term_c.z, term_w if along_z else 3.8, 3.8 if along_z else term_w, deck_y, deck_y + 0.28, C_PLINTH_HI)
	for sx_s in [-1.0, 1.0]:
		var mast_p := term_c + b_term * Vector3(float(sx_s) * (term_w * 0.36), 0.0, -1.1)
		_box5_y(met, mast_p.x, mast_p.z, 0.52, 0.68, deck_y + 0.28, deck_y + 4.45, C_TITANIUM, term_yaw)
	var can_p := Vector3(term_c.x, deck_y + 4.55, term_c.z) + b_term * Vector3(0.0, 0.0, 0.55)
	_box_basis(glass, Vector3(term_w, 0.22, 4.6), can_p, b_term, C_SAPPHIRE_GLASS)
	_box5_y(met, can_p.x, can_p.z, term_w + 0.4, 4.8, deck_y + 4.48, deck_y + 4.72, C_TITANIUM, term_yaw)
	var can_led := can_p + b_term * Vector3(0.0, -0.14, 2.22)
	_box_basis(neon, Vector3(term_w * 0.94, 0.14, 0.22), can_led, b_term, N_CYAN)

	for gi in 4:
		var gp := term_c + b_term * Vector3(0.0, 0.0, 2.8 + float(gi) * 1.45)
		_q_up_yaw(neon, gp.x, gp.z, 2.4 - float(gi) * 0.28, 0.22, deck_y + 0.028, term_yaw, N_CYAN if (gi & 1) == 0 else N_GOLD)

	if rich:
		for sx_s in [-1.0, 1.0]:
			var hp := term_c + b_term * Vector3(float(sx_s) * (term_w * 0.5 + 1.35), 0.0, 0.4)
			_add_holo_totem(met, glass, neon, hp.x, hp.z, term_yaw, N_GOLD, N_CYAN, deck_y)


static func _add_flat_polygon_ring(g: Geo, lx: float, lz: float, radius: float, sides: int, thick: float, y: float, col: Color) -> void:
	var step := TAU / float(sides)
	var chord := 2.0 * radius * sin(PI / float(sides)) + thick * 0.35
	for i in sides:
		var ang := (float(i) + 0.5) * step
		var px := lx + cos(ang) * radius
		var pz := lz + sin(ang) * radius
		_q_up_yaw(g, px, pz, thick, chord, y, -ang, col)
