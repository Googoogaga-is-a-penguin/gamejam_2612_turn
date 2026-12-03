extends SceneTree

func _init() -> void:
	var N := 200000
	var p := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var c := PackedColorArray()
	var idx := PackedInt32Array()
	var v := Vector3(1.2, 3.4, 5.6)
	var vn := Vector3(0, 1, 0)
	var vu := Vector2(1.2, 3.4)
	var col := Color(0.5, 0.5, 0.5)
	var t0 := Time.get_ticks_usec()
	for i in N:
		p.append(v); n.append(vn); uv.append(vu); c.append(col); idx.append(i)
	var dt := Time.get_ticks_usec() - t0
	print("5 appends x ", N, " = ", dt, " us -> ", float(dt) / N, " us/group")
	quit()
