extends "res://src/main.gd"
## 三号船坞：默认第一视角。
##
## 共用房间关卡的装配流程（玩家、HUD、参数面板都来自 room_shared），
## 仅在未播放开场过场 CG 时立即切第一人称；CG 结束由 hangar_level.gd 与主循环同步切回第一人称。


func _ready() -> void:
	start_in_first_person = true
	super()
	P.set_value("cam.mode", "first")
	var cg = level.get("_cg") if level != null else null
	if cg == null or not bool(cg.running):
		cam.set_first_person(true)
