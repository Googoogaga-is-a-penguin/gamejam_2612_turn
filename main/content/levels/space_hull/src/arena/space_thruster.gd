extends Node3D
## 外挂式太空推进器组件：挂载于敌人机身（Arc Sentinel 两侧 / Wheel Sentry 轮子两侧 / 刀客背部大一号）。
## 支持根据世界空间加速度方向做双自由度（无 roll）矢量喷口旋转，并驱动明亮的橙红色尾焰。

var nozzles: Array[Node3D] = []
var flames: Array[MeshInstance3D] = []
var core_flames: Array[MeshInstance3D] = []
var _t := 0.0
var _smooth_dir := Vector3.BACK
var _smooth_thrust := 0.35


static func attach_to(host: Node3D, mount_points: Array, unit_scale := 1.0) -> Node3D:
	var pack := preload("res://space_hull/src/arena/space_thruster.gd").new()
	pack.name = "SpaceThrusterPack"
	host.add_child(pack)
	pack._build(mount_points, unit_scale)
	return pack


func _build(mount_points: Array, unit_scale: float) -> void:
	var dark_metal := StandardMaterial3D.new()
	dark_metal.albedo_color = Color(0.14, 0.16, 0.19)
	dark_metal.metallic = 0.85
	dark_metal.roughness = 0.36

	var gunmetal := StandardMaterial3D.new()
	gunmetal.albedo_color = Color(0.24, 0.27, 0.31)
	gunmetal.metallic = 0.90
	gunmetal.roughness = 0.28

	var nozzle_mat := StandardMaterial3D.new()
	nozzle_mat.albedo_color = Color(0.10, 0.10, 0.12)
	nozzle_mat.metallic = 0.92
	nozzle_mat.roughness = 0.32
	nozzle_mat.emission_enabled = true
	nozzle_mat.emission = Color(1.0, 0.32, 0.06)
	nozzle_mat.emission_energy_multiplier = 0.85

	var outer_flame_mat := StandardMaterial3D.new()
	outer_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outer_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	outer_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	outer_flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	outer_flame_mat.albedo_color = Color(1.0, 0.34, 0.05, 0.82)
	outer_flame_mat.emission_enabled = true
	outer_flame_mat.emission = Color(1.0, 0.36, 0.06)
	outer_flame_mat.emission_energy_multiplier = 4.6

	var inner_flame_mat := StandardMaterial3D.new()
	inner_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	inner_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	inner_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	inner_flame_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	inner_flame_mat.albedo_color = Color(1.0, 0.82, 0.38, 0.94)
	inner_flame_mat.emission_enabled = true
	inner_flame_mat.emission = Color(1.0, 0.76, 0.28)
	inner_flame_mat.emission_energy_multiplier = 6.2

	for pt: Vector3 in mount_points:
		var pod := Node3D.new()
		pod.position = pt
		add_child(pod)

		# 固定支架与燃料罐外壳
		var housing := MeshInstance3D.new()
		var hbox := BoxMesh.new()
		hbox.size = Vector3(0.42, 0.56, 0.68) * unit_scale
		housing.mesh = hbox
		housing.material_override = dark_metal
		pod.add_child(housing)

		var tank := MeshInstance3D.new()
		var tcyl := CylinderMesh.new()
		tcyl.top_radius = 0.16 * unit_scale
		tcyl.bottom_radius = 0.18 * unit_scale
		tcyl.height = 0.72 * unit_scale
		tcyl.radial_segments = 12
		tank.mesh = tcyl
		tank.rotation.x = PI * 0.5
		tank.position = Vector3(0.0, 0.16 * unit_scale, 0.0)
		tank.material_override = gunmetal
		pod.add_child(tank)

		# 双自由度旋转万向节节点（+Z 为喷口朝向，无 roll）
		var gimbal := Node3D.new()
		gimbal.position = Vector3(0.0, -0.04 * unit_scale, 0.22 * unit_scale)
		pod.add_child(gimbal)
		nozzles.append(gimbal)

		# 钟形矢量喷口
		var bell := MeshInstance3D.new()
		var bcyl := CylinderMesh.new()
		bcyl.top_radius = 0.11 * unit_scale
		bcyl.bottom_radius = 0.22 * unit_scale
		bcyl.height = 0.38 * unit_scale
		bcyl.radial_segments = 14
		bell.mesh = bcyl
		bell.rotation.x = -PI * 0.5
		bell.position = Vector3(0.0, 0.0, 0.19 * unit_scale)
		bell.material_override = nozzle_mat
		gimbal.add_child(bell)

		# 橙红色外焰锥
		var outer := MeshInstance3D.new()
		var ocone := CylinderMesh.new()
		ocone.top_radius = 0.01 * unit_scale
		ocone.bottom_radius = 0.20 * unit_scale
		ocone.height = 1.65 * unit_scale
		ocone.radial_segments = 12
		outer.mesh = ocone
		outer.rotation.x = PI * 0.5
		outer.position = Vector3(0.0, 0.0, 0.34 * unit_scale)
		outer.material_override = outer_flame_mat
		gimbal.add_child(outer)
		flames.append(outer)

		# 炽热白橙内焰锥
		var inner := MeshInstance3D.new()
		var icone := CylinderMesh.new()
		icone.top_radius = 0.005 * unit_scale
		icone.bottom_radius = 0.11 * unit_scale
		icone.height = 0.92 * unit_scale
		icone.radial_segments = 10
		inner.mesh = icone
		inner.rotation.x = PI * 0.5
		inner.position = Vector3(0.0, 0.0, 0.34 * unit_scale)
		inner.material_override = inner_flame_mat
		gimbal.add_child(inner)
		core_flames.append(inner)


## 根据世界空间加速度方向更新所有喷口的双自由度旋转（无 roll）与尾焰伸缩
func update_thrust(accel_world: Vector3, dt: float) -> void:
	_t += dt
	var mag := accel_world.length()
	var target_thrust := clampf(0.28 + mag * 0.045, 0.28, 1.85)
	_smooth_thrust = lerpf(_smooth_thrust, target_thrust, 1.0 - exp(-12.0 * dt))

	var exhaust_world := -accel_world.normalized() if mag > 0.15 else Vector3.BACK
	_smooth_dir = _smooth_dir.lerp(exhaust_world, 1.0 - exp(-10.0 * dt)).normalized()
	if _smooth_dir.length_squared() < 0.001:
		_smooth_dir = Vector3.BACK

	var flicker := 0.90 + 0.16 * sin(_t * 43.0) + 0.08 * cos(_t * 71.0)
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
		fl.scale = Vector3(0.88 + 0.18 * s, s, 0.88 + 0.18 * s)
		fl.position.z = 0.34 + 0.82 * s * 0.5

		var cf := core_flames[i]
		cf.scale = Vector3(0.85 + 0.15 * s, s * 0.92, 0.85 + 0.15 * s)
		cf.position.z = 0.34 + 0.46 * s * 0.5
