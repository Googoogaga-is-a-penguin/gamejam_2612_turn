extends RefCounted
## billboard_library.gd — public entry point for the upper-city builder.
##
## Usage (from `src/city/upper/`):
##
##   const Billboards = preload("res://rooftop_parkour/src/billboards/billboard_library.gd")
##
##   func setup(ctx: Dictionary) -> void:
##       Billboards.setup_atlas()          # optional: start generating posters early
##
##   func _spawn() -> void:
##       var t := Transform3D(Basis(Vector3.UP, yaw), mount_world_position)
##       Billboards.spawn_on_facade(self, t, Vector2(64, 32), 1234)
##
## `transform` is the centre of the screen in WORLD coordinates; the screen
## faces the transform's +Z axis (i.e. basis.z is the outward normal) and the
## steel back structure extends along -Z into the facade.
##
## `size` is in METRES (width, height) — 30x15 up to 80x40 for the giant ones,
## smaller values are supported for street-level signs.

const Atlas = preload("res://rooftop_parkour/src/billboards/poster_atlas.gd")
const BILLBOARD_SCENE = preload("res://rooftop_parkour/src/billboards/billboard.tscn")

const MIN_SIZE := Vector2(6.0, 3.0)
const MAX_SIZE := Vector2(240.0, 110.0)


## Start generating the shared poster atlas (idempotent, one-time).
static func setup_atlas() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		Atlas.ensure(tree)


## Awaitable variant for loading screens / previews.
static func wait_atlas() -> Texture2D:
	return await Atlas.wait_atlas()


static func atlas_texture() -> Texture2D:
	return Atlas.get_atlas_texture()


static func poster_count() -> int:
	return Atlas.poster_count()


## Deterministic poster pick so the same seed always yields the same advert.
## 0/1/10 are the WANTED notices; everything else is a commercial / civic ad.
## Keep the streets mostly commercial so the wanted sheet stays special.
const AD_POSTERS := [2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15]

static func poster_for(seed_value: int) -> int:
	if posmod(seed_value, 5) == 0:
		return posmod(seed_value * 7 + seed_value / 16, Atlas.poster_count())
	return AD_POSTERS[posmod(seed_value * 3 + seed_value / 16, AD_POSTERS.size())]


## Spawn one billboard.
##   opts (all optional):
##     poster_index : int      force a specific poster (default derived from seed)
##     brightness   : float    emission multiplier (default 3.2)
##     flicker      : float    0..1 broken-tube amount (default 0.35)
##     emit_light   : bool     add the coloured spill light (default true)
##     supports     : bool     build the steel truss (default true)
##     detail       : int      0 = far LOD, 1 = full truss/catwalk/cables
##     mount_depth  : float    metres the arms reach into the facade
static func spawn_on_facade(parent: Node3D, xform: Transform3D, size: Vector2,
		seed_value: int, opts: Dictionary = {}) -> Node3D:
	if parent == null or not is_instance_valid(parent):
		push_error("billboard_library: spawn_on_facade needs a valid parent")
		return null
	var board: Node3D = BILLBOARD_SCENE.instantiate()
	board.name = "Billboard_%d" % seed_value
	board.set("size_m", Vector2(
		clampf(size.x, MIN_SIZE.x, MAX_SIZE.x),
		clampf(size.y, MIN_SIZE.y, MAX_SIZE.y)))
	board.set("seed_value", seed_value)
	board.set("poster_index", int(opts.get("poster_index", poster_for(seed_value))))
	board.set("brightness", float(opts.get("brightness", 3.2)))
	board.set("flicker", float(opts.get("flicker", 0.35)))
	board.set("emit_light", bool(opts.get("emit_light", true)))
	board.set("supports", bool(opts.get("supports", true)))
	board.set("detail", int(opts.get("detail", 1)))
	board.set("mount_depth", float(opts.get("mount_depth", 3.6)))
	board.set("double_sided", bool(opts.get("double_sided", false)))
	parent.add_child(board)
	board.global_transform = xform
	return board


## Convenience for facades described by a wall anchor + yaw.
## `anchor` is the world position of the screen centre, `yaw` rotates around Y
## (0 = facing +Z).
static func spawn_facing(parent: Node3D, anchor: Vector3, yaw: float, size: Vector2,
		seed_value: int, opts: Dictionary = {}) -> Node3D:
	var basis := Basis(Vector3.UP, yaw)
	var xform := Transform3D(basis, anchor)
	return spawn_on_facade(parent, xform, size, seed_value, opts)


## Compute deterministic 3D world-metre AABB for a facade-mounted billboard.
static func compute_aabb_m(pos_m: Vector3, yaw: float, size_m: Vector2,
		mount_depth := 3.6, pad_m := 0.8) -> AABB:
	var w := clampf(size_m.x, MIN_SIZE.x, MAX_SIZE.x)
	var h := clampf(size_m.y, MIN_SIZE.y, MAX_SIZE.y)
	var d := clampf(minf(w, h) * 0.055, 0.7, 2.4)
	var total_depth := d + 1.15 + maxf(mount_depth, 0.0)
	var basis := Basis(Vector3.UP, yaw)
	var right := basis.x
	var fwd := basis.z
	var center := pos_m - fwd * (total_depth * 0.5 - 0.15)
	var hx := absf(right.x) * (w * 0.5 + pad_m) + absf(fwd.x) * (total_depth * 0.5 + pad_m)
	var hz := absf(right.z) * (w * 0.5 + pad_m) + absf(fwd.z) * (total_depth * 0.5 + pad_m)
	var hy := h * 0.5 + pad_m
	return AABB(center - Vector3(hx, hy, hz), Vector3(hx * 2.0, hy * 2.0, hz * 2.0))


## Spawn a whole cluster (the upper-city builder can feed a list of placements).
## placements: [{ "position": Vector3, "yaw": float, "size": Vector2, "seed": int,
##                "poster_index": int?, "brightness": float?, ... }]
static func spawn_cluster(parent: Node3D, placements: Array) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var placed_aabbs: Array[AABB] = []
	for item in placements:
		if not (item is Dictionary):
			continue
		var opts := (item as Dictionary).duplicate()
		var pos: Vector3 = opts.get("position", Vector3.ZERO)
		var yaw: float = opts.get("yaw", 0.0)
		var size: Vector2 = opts.get("size", Vector2(48.0, 24.0))
		var sd: int = opts.get("seed", out.size())
		var mount_d := float(opts.get("mount_depth", 3.6))
		var cand_aabb := compute_aabb_m(pos, yaw, size, mount_d, 0.8)
		var overlaps := false
		for prev_aabb in placed_aabbs:
			if cand_aabb.intersects(prev_aabb):
				overlaps = true
				break
		if overlaps:
			continue
		placed_aabbs.append(cand_aabb)
		opts.erase("position")
		opts.erase("yaw")
		opts.erase("size")
		opts.erase("seed")
		var node := spawn_facing(parent, pos, yaw, size, sd, opts)
		if node != null:
			out.append(node)
	return out
