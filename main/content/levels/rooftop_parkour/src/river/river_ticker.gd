extends Node
## Drives river animation/reflection from the scene-tree root.
##
## Why: the capture harness freezes the level scene (PROCESS_MODE_DISABLED) and
## then moves its own camera. Boat motion and the planar-reflection camera must
## keep following that camera, otherwise every still shows a stale reflection
## captured at the spawn point. A ticker parented to the root is immune to the
## level freeze (same trick the HUD/capture driver use).

var target: Node
var _ticks := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_ticks += 1
	if _ticks <= 2:
		print("[river-ticker] tick %d target=%s" % [_ticks, str(is_instance_valid(target))])
	if is_instance_valid(target):
		target.call("tick", delta)
	else:
		queue_free()
