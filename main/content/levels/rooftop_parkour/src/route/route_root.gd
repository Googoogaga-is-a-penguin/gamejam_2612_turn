extends Node3D
## 主路线模块根。几何由 route_builder.gd 在 arena 构建阶段生成并挂到
## 关卡根节点；本模块只保存 ctx、提供查询接口与阶段钩子，避免重复生成几何。
## 若关卡脚本没有加载到 route_root.tscn，route_builder 仍然是唯一起作用的
## 主路线实现（level-core 会在 arena 构建前注入 build() 结果）。

var ctx: Dictionary = {}
var arena: Dictionary = {}
var _phase := "roof_a"


func setup(c: Dictionary) -> void:
	ctx = c
	arena = c.get("arena", {})
	_phase = String(c.get("phase", "roof_a"))


func get_arena() -> Dictionary:
	return arena


func get_spawn_hints() -> Dictionary:
	return arena.get("spawn_hints", {})


func get_checkpoints() -> Dictionary:
	return arena.get("checkpoints", {})


func current_phase() -> String:
	return _phase


func on_phase(phase: String) -> void:
	_phase = phase


func on_checkpoint(_phase_name: String) -> void:
	pass
