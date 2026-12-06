extends RefCounted

const LEVELS := [
	["暗柜残躯初醒", "编号 C-02 的货箱在轨道巨舰底舱悄然开启，她在残缺的记忆中苏醒。耳畔响起自称故人的电子音，而门外逼近的巡检哨兵只有一条破绽——别看它。", "cargo", "", [], "cargo_hold_02"],
	["危廊坠刃惊扉", "穿过气闸，恒温中庭高悬着历任掌权者的巨幅肖像，唯独第四道画框留白待绘。俯瞰重兵把守的研究部大门，破局的通路不在阶梯，而在脚下深渊。", "galleria", "", [], "galleria"],
	["寒瞳深锁旧玄机", "环形大厅中央，两道收容环禁锢着日冕翻涌的巨型虹膜。潜行的幽影守卫着三份绝密档案，而全息屏上即将亮起的那道波形，似乎出自她再熟悉不过的手笔。", "panopticon", "", [], "panopticon", "room_shared"],
	["地宫寻剑出", "记忆坠回地面。不见天日的下城区地下货场内，飞行货箱沿航道昼夜起落；她启开暗匣重执旧剑，光刃点亮的同一秒，封死的大门外传来了沉重的撞击。", "warehouse", "", [], "warehouse", "room_shared"],
	["雨陌突重围", "冷雨与蒸汽笼罩的下城长街已布下重重封锁，数据中心在霓虹深处若隐若现。身后追兵步步合围，而街角那座唯一通往高处的货梯，门扉正在缓缓合拢。", "city_street", "", [], "city_street", "room_shared"],
	["高顶侧迎霜锷", "货梯停靠在寒风呼啸的设备屋面，一名军用刀客早已伫立等候。面对那双嘲弄她神经反应过慢的冰冷机瞳，退后半步便是深渊，唯有在盲区里赌上性命。", "roof_entry", "", [], "roof_entry", "room_shared"],
	["悬流踏破云飞", "满城巨幕刷出“生死不论”的通缉令，酸雨将大江浇成霓虹深渊。百辆悬浮车在江面呼啸奔涌，而通往云端高塔的唯一去路，竟是一辆闪烁蓝灯的网约车。", "rooftop_parkour", "", [], "rooftop_parkour", "room_shared", "rooftop_parkour"],
	["塔巅相见语皆非", "云端之上的天线广场，日夜追寻的意识信号终于近在咫尺，却披着四足兵器的外壳。每一次对视都会令它隐入虚无，每一声追问，只换来冰冷的“拒绝回答”。", "shadow_chamber", "", ["--earth-antenna"], "antenna_plaza", "shadow_chamber"],
	["裂阳驰舰外", "往事落幕，失压的气闸将她抛入无声的零重力星海。三座烈日般的能量枢纽在舰脊上织出死亡光网——她没有逃向太空，而是迎着毁灭的倒计时，孤身扑向船尾。", "space_hull", "", [], "space_hull", "room_shared"],
	["白焰与君归", "逃生舰已在广播的嘲弄声中预热，将整船性命折算成明年的额外工时。船坞灯光骤熄，唯有一颗不可直视的猩红核心在暗处睁开——这场告别，无人能够置身事外。", "hangar", "", [], "hangar", "room_shared"],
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
