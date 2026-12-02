extends RefCounted

const LEVELS := [
	["货舱 02", "适应义体，击倒巡检哨兵，沿指引撤离。", "cargo", "", [], "cargo_hold_02"],
	["坠击中庭", "从高台跳下，落地前按左键发动范围坠击。", "galleria", "", [], "galleria"],
	["回廊实验舱", "进入回廊实验舱，调查中央收容的能量体。", "panopticon", "", [], "panopticon", "room_shared"],
	["黑市", "从地下货场取回能量剑，清场后沿装卸坡道撤离。", "warehouse", "", [], "warehouse", "room_shared"],
	["城市街道", "从下城区的装卸坡道上街，沿高架向数据中心推进。", "city_street", "", [], "city_street", "room_shared"],
	["楼顶", "从消防楼梯登顶，在设备屋面迎战人形刀客。", "roof_entry", "", [], "roof_entry", "room_shared"],
	["楼顶跑酷", "在雨夜楼顶与悬浮车流间跳跃穿行，击破警车防线，乘目标蓝灯警车穿云登顶。", "rooftop_parkour", "", [], "rooftop_parkour", "room_shared", "rooftop_parkour"],
	["天线广场", "从中心塔落客台进入数据中心天线广场。", "shadow_chamber", "", ["--earth-antenna"], "antenna_plaza", "shadow_chamber"],
	["霓虹窄巷", "移开视线，从侧面攻击。", "act", "", ["--act-level=1"], "neon_alley"],
	["雨夜广场", "小激光可弹反。看到长束预警后横移。", "act", "", ["--act-level=2"], "rain_plaza"],
	["灯墙之厅", "持续注视 Nova-04 会加快虚化充能。", "shadow_chamber", "", [], "shadow_chamber"],
	["霓虹街区", "沿街边小巷绕到掩体后方，肃清街区。", "city", "", [], "neon_district"],
	["病房 · 夜班", "穿过病床区、中央隔墙和镜面走廊。", "ward", "", [], "night_ward", "room_shared"],
	["坠击中庭 · 高低差", "下层有一名刀客。可在右侧楼梯利用高低差交战。", "galleria", "", ["--galleria-height-test"], "galleria_height_test"],
	["自由号 · 外壳", "零重力外层空间：Z/X 滚转，WASD+Shift 推进，空格向上推进。摧毁桁架能量枢纽关闭防空激光，飞往船尾船坞。", "space_hull", "", [], "space_hull", "room_shared"],
	["三号船坞", "一阶段格挡触手后反击斩断；二阶段移开视线，直视核心 1 秒触发致死激光，斩中红眼击败 Leviathan 并摧毁逃生飞行器。", "hangar", "", [], "hangar", "room_shared"],
]

static func level_count() -> int:
	return LEVELS.size()


static func get_entry(index: int) -> Array:
	return LEVELS[index]


static func level_id(index: int) -> String:
	return LEVELS[index][5]


static func index_for_id(id: String) -> int:
	for index in level_count():
		if level_id(index) == id:
			return index
	return -1


static func services_for(index: int) -> String:
	var entry := get_entry(index)
	return String(entry[6] if entry.size() > 6 else entry[2])


static func play_hint(index: int) -> String:
	return LEVELS[index][1]


static func preview_id(index: int) -> String:
	var entry := get_entry(index)
	return String(entry[7]) if entry.size() > 7 else level_id(index)
