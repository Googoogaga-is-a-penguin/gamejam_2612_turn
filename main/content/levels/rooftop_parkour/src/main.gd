extends "res://src/main.gd"
## 楼顶跑酷：进关默认第一人称（与其它第一人称关卡一致）。
##
## 装配流程（玩家、HUD、参数、相机）全部来自 room_shared 的 main.gd；
## 关卡坐标、流程、模块加载在 level/rooftop_level.gd。
## 这里只保证进关就是第一人称，并打印一次关卡信息便于 capture/日志定位。

const U := 1.0 / 0.547


func _ready() -> void:
	super()
	P.set_value("cam.mode", "first")
	cam.set_first_person(true)
	if cam.camera != null:
		cam.camera.far = 20000.0
		cam.camera.near = 0.2
	print("[rooftop] main ready spawn=%s" % str(level.arena.get("player_spawn", Transform3D.IDENTITY).origin / U))
