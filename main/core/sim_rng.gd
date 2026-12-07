extends RefCounted
class_name SimRng
## Deterministic 64-bit integer PRNG (SplitMix64) for combat simulation & prediction.
## Safe across main thread and worker threads (pure static functions, zero Godot RNG state).

const _DEFAULT_SEED: int = 0x517CC1B727220A95
const _GAMMA: int = -7046029254386353131      # 0x9E3779B97F4A7C15
const _MUL1: int = -4658895280553007687       # 0xBF58476D1CE4E5B9
const _MUL2: int = -7723592293110705685       # 0x94D049BB133111EB


static func _ushr(x: int, k: int) -> int:
	if k <= 0:
		return x
	if k >= 64:
		return 0
	return ((x >> 1) & 0x7FFFFFFFFFFFFFFF) >> (k - 1)


static func step_state(state: int) -> int:
	var z: int = state + _GAMMA
	z = (z ^ _ushr(z, 30)) * _MUL1
	z = (z ^ _ushr(z, 27)) * _MUL2
	z = z ^ _ushr(z, 31)
	if z == 0:
		return _DEFAULT_SEED
	return z


static func randf_from_state(state: int) -> float:
	# Use bits [0..23] after mixing so output is strictly in [0.0, 1.0).
	var bits: int = _ushr(state, 8) & 0xFFFFFF
	return float(bits) / 16777216.0


static func _step_box(state_box) -> float:
	var next_s: int = _DEFAULT_SEED
	if state_box is Array:
		var cur_s: int = int(state_box[0]) if not state_box.is_empty() else _DEFAULT_SEED
		next_s = step_state(cur_s)
		if state_box.is_empty():
			state_box.append(next_s)
		else:
			state_box[0] = next_s
	elif state_box is Dictionary:
		var key := "rng_state" if state_box.has("rng_state") else "state"
		var cur_s2: int = int(state_box.get(key, _DEFAULT_SEED))
		next_s = step_state(cur_s2)
		state_box[key] = next_s
	return randf_from_state(next_s)


static func randf(state_box) -> float:
	return _step_box(state_box)


static func randf_range_step(state_box, lo: float, hi: float) -> float:
	return lerpf(lo, hi, _step_box(state_box))


static func seed_for(base: int, salt: int) -> int:
	var s: int = base ^ ((salt + 1) * _GAMMA)
	s = step_state(s)
	return step_state(s)
