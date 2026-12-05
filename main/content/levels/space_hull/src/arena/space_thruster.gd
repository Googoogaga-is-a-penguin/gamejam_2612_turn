extends Node3D
## 外挂式太空推进器组件：挂载于敌人机身（Arc Sentinel 两侧 / Wheel Sentry 轮子两侧 / 刀客背部大一号）。
## 支持根据世界空间加速度方向做双自由度（无 roll）矢量喷口旋转，并驱动写实柔和的橙红色尾焰。

const PLUME_SHADER := preload("res://space_hull/gfx/thruster_plume.gdshader")

var nozzles: Array[Node3D] = []
var flames: Array[MeshInstance3D] = []
var core_flames: Array[MeshInstance3D] = []
var _unit_scale := 1.0
var _t := 0.0
var _smooth_dir := Vector3.BACK
var _smooth_thrust := 0.55
var _jet_voice := 0            # 尾焰循环声部（音量随 _smooth_thrust）


static func attach_to(host: Node3D, mount_points: Array, unit_scale := 1.0) -> Node3D:
	var pack := preload("res://space_hull/src/arena/space_thruster.gd").new()
	pack.name = "SpaceThrusterPack"
	pack.set_meta(&"vision_ignore", true)
	host.add_child(pack)
	pack._build(mount_points, unit_scale)
	return pack


func _build(mount_points: Array, unit_scale: float) -> void:
	_unit_scale = unit_scale

	var dark_metal := StandardMaterial3D.new()
	dark_metal.albedo_color = Color(0.15, 0.17, 0.21)
	dark_metal.metallic = 0.86
	dark_metal.roughness = 0.34

	var gunmetal := StandardMaterial3D.new()
	gunmetal.albedo_color = Color(0.28, 0.31, 0.36)
	gunmetal.metallic = 0.90
	gunmetal.roughness = 0.26

	var nozzle_mat := StandardMaterial3D.new()
	nozzle_mat.albedo_color = Color(0.11, 0.11, 0.13)
	nozzle_mat.metallic = 0.92
	nozzle_mat.roughness = 0.30
	nozzle_mat.emission_enabled = true
	nozzle_mat.emission = Color(1.0, 0.34, 0.06)
	nozzle_mat.emission_energy_multiplier = 0.9

	var outer_flame_mat := ShaderMaterial.new()
	outer_flame_mat.shader = PLUME_SHADER
	outer_flame_mat.set_shader_parameter("core_color", Vector3(1.0, 0.72, 0.22))
	outer_flame_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.26, 0.03))
	outer_flame_mat.set_shader_parameter("intensity", 3.4)

	var inner_flame_mat := ShaderMaterial.new()
	inner_flame_mat.shader = PLUME_SHADER
	inner_flame_mat.set_shader_parameter("core_color", Vector3(1.0, 0.96, 0.72))
	inner_flame_mat.set_shader_parameter("outer_color", Vector3(1.0, 0.56, 0.12))
	inner_flame_mat.set_shader_parameter("intensity", 4.6)

	for pt: Vector3 in mount_points:
		var pod := Node3D.new()
		pod.position = pt
		add_child(pod)

		# 固定连接臂（将推进器挂舱牢牢接入机身）
		if absf(pt.x) > 0.15:
			var strut := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(absf(pt.x) * 0.65, 0.16 * unit_scale, 0.22 * unit_scale)
			strut.mesh = sm
			strut.position = Vector3(-signf(pt.x) * absf(pt.x) * 0.32, 0.0, 0.0)
			strut.material_override = gunmetal
			pod.add_child(strut)

		# 推进器主装甲挂舱与双燃料罐
		var housing := MeshInstance3D.new()
		var hbox := BoxMesh.new()
		hbox.size = Vector3(0.38, 0.48, 0.64) * unit_scale
		housing.mesh = hbox
		housing.material_override = dark_metal
		pod.add_child(housing)

		var tank := MeshInstance3D.new()
		var tcyl := CylinderMesh.new()
		tcyl.top_radius = 0.15 * unit_scale
		tcyl.bottom_radius = 0.17 * unit_scale
		tcyl.height = 0.70 * unit_scale
		tcyl.radial_segments = 12
		tank.mesh = tcyl
		tank.rotation.x = PI * 0.5
		tank.position = Vector3(0.0, 0.15 * unit_scale, -0.02 * unit_scale)
		tank.material_override = gunmetal
		pod.add_child(tank)

		# 双自由度旋转万向节节点（+Z 为喷口朝向，无 roll）
		var gimbal := Node3D.new()
		gimbal.position = Vector3(0.0, -0.04 * unit_scale, 0.24 * unit_scale)
		pod.add_child(gimbal)
		nozzles.append(gimbal)

		# 钟形矢量喷口
		var bell := MeshInstance3D.new()
		var bcyl := CylinderMesh.new()
		bcyl.top_radius = 0.11 * unit_scale
		bcyl.bottom_radius = 0.22 * unit_scale
		bcyl.height = 0.36 * unit_scale
		bcyl.radial_segments = 14
		bell.mesh = bcyl
		bell.rotation.x = -PI * 0.5
		bell.position = Vector3(0.0, 0.0, 0.18 * unit_scale)
		bell.material_override = nozzle_mat
		gimbal.add_child(bell)

		# 柔和橙红色外焰锥（CylinderMesh 顶部在 +Y，旋转 +PI/2 后尖端朝 +Z）
		var outer := MeshInstance3D.new()
		var ocone := CylinderMesh.new()
		ocone.top_radius = 0.01 * unit_scale
		ocone.bottom_radius = 0.23 * unit_scale
		ocone.height = 1.85 * unit_scale
		ocone.radial_segments = 14
		outer.mesh = ocone
		outer.rotation.x = PI * 0.5
		outer.position = Vector3(0.0, 0.0, (0.34 + 0.925) * unit_scale)
		outer.material_override = outer_flame_mat
		outer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gimbal.add_child(outer)
		flames.append(outer)

		# 炽热白橙内焰锥
		var inner := MeshInstance3D.new()
		var icone := CylinderMesh.new()
		icone.top_radius = 0.005 * unit_scale
		icone.bottom_radius = 0.12 * unit_scale
		icone.height = 1.05 * unit_scale
		icone.radial_segments = 12
		inner.mesh = icone
		inner.rotation.x = PI * 0.5
		inner.position = Vector3(0.0, 0.0, (0.34 + 0.525) * unit_scale)
		inner.material_override = inner_flame_mat
		inner.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gimbal.add_child(inner)
		core_flames.append(inner)


## 根据世界空间加速度方向更新所有喷口的双自由度旋转（无 roll）与尾焰伸缩
func update_thrust(accel_world: Vector3, dt: float) -> void:
	_t += dt
	var mag := accel_world.length()
	var target_thrust := clampf(0.45 + mag * 0.045, 0.45, 1.85)
	_smooth_thrust = lerpf(_smooth_thrust, target_thrust, 1.0 - exp(-12.0 * dt))

	var exhaust_world := -accel_world.normalized() if mag > 0.15 else Vector3.BACK
	_smooth_dir = _smooth_dir.lerp(exhaust_world, 1.0 - exp(-10.0 * dt)).normalized()
	if _smooth_dir.length_squared() < 0.001:
		_smooth_dir = Vector3.BACK

	var flicker := 0.92 + 0.14 * sin(_t * 43.0) + 0.06 * cos(_t * 71.0)
	# 尾焰循环音随推力平滑变化（距离衰减/听阈剔除由混音总线统一处理）
	var thrust_amt := clampf((_smooth_thrust - 0.45) / 1.40, 0.0, 1.0)
	if _jet_voice == 0 or not Snd.is_playing(_jet_voice):
		_jet_voice = Snd.loop_on("thruster_jet", self, {"gain": 0.0, "prio": 1})
	Snd.set_gain(_jet_voice, thrust_amt * 0.95)
	Snd.set_rate(_jet_voice, 0.88 + 0.24 * thrust_amt)
	for i in nozzles.size():
		var gimbal := nozzles[i]
		var parent_basis := (gimbal.get_parent() as Node3D).global_transform.basis.orthonormalized()
		var local_exhaust := (parent_basis.inverse() * _smooth_dir).normalized()
		# 2-DOF (yaw + pitch, zero roll) aligning +Z to local_exhaust
		var yaw := atan2(local_exhaust.x, local_exhaust.z)
		var horiz := sqrt(local_exhaust.x * local_exhaust.x + local_exhaust.z * local_exhaust.z)
		var pitch := -atan2(local_exhaust.y, maxf(horiz, 0.0001))
		gimbal.rotation = Vector3(pitch, yaw, 0.0)

		var fl := flames[i]
		var s := _smooth_thrust * flicker
		fl.scale = Vector3(0.90 + 0.14 * s, s, 0.90 + 0.14 * s)
		fl.position.z = (0.34 + 0.925 * s) * _unit_scale

		var cf := core_flames[i]
		cf.scale = Vector3(0.88 + 0.12 * s, s * 0.92, 0.88 + 0.12 * s)
		cf.position.z = (0.34 + 0.525 * s * 0.92) * _unit_scale
