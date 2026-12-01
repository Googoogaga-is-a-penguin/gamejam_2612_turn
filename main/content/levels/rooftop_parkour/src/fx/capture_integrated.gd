extends Node
## Dev-only bootstrap: spawn a driver that survives the level scene switch,
## then drop current_scene so TurnSession does not free it on the switch.
## Run: DISPLAY=:10 godot --path main res://runtime/vfx/rooftop_parkour/capture_integrated.tscn

const Driver = preload("res://rooftop_parkour/src/fx/capture_driver.gd")


func _ready() -> void:
	var d = Driver.new()
	d.name = "FxCaptureDriver"
	get_tree().root.add_child.call_deferred(d)
	get_tree().current_scene = null
