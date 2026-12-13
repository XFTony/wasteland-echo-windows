class_name RelayRules
extends RefCounted
## The archive only stores stable discoveries and records. All equipment is local to a run.

const MODES: Array[String] = ["standard", "rush", "blood", "classic"]
const CONTRACTS: Dictionary = {
	"standard": ["自由巡线", "8 秒配副武器 · 22 / 46 / 82 秒选芯片"],
	"rush": ["急行委托", "敌人移速 +18% · 芯片提前至 15 / 32 / 58 秒"],
	"blood": ["余烬委托", "最大生命 −35% · 每击败 5 名敌人回复 3 生命"],
	"classic": ["经典生存", "保留信标和交易站 · 关闭接力、芯片和委托记录"],
}
const PAIRS: Dictionary = {
	"pp": ["交叉火网", "双穿甲", "锁定最近的 4 名敌人", "分别打击两次", "ffc377"],
	"ee": ["脉冲风暴", "双能量", "以自身为中心连续放电 4 次", "边移动边清理周围敌人", "82e0fa"],
	"mm": ["铁壁震荡", "双近战", "震退身边敌人", "抵挡下一次伤害", "f39bb2"],
	"ep": ["跳跃电弧", "穿甲 × 能量", "在最多 7 个目标间传导", "电弧逐跳寻找附近目标", "99dfba"],
	"mp": ["逆流反击", "穿甲 × 近战", "清除近处敌弹并震退敌人", "每消除一枚提高冲击伤害", "ffa184"],
	"em": ["极寒汲取", "能量 × 近战", "短暂冰缓周围敌人", "命中每个目标回 2 生命，最多 10", "b9b1ff"],
}
const CHIPS: Dictionary = {
	"echo": ["回声线圈", "连锁", "满能招式在 0.8 秒后再来一次", "追加招式伤害减半", "cascadeRounds"],
	"guard": ["应急护盾", "防守", "满能换武器获得一层护盾", "最多两层，每层抵消一次受击", "reactivePlating"],
	"sprint": ["动能飞轮", "机动", "持续移动能加快充能", "移动时每秒额外充能 7%", "speed"],
	"scavenge": ["磁力回收", "拾荒", "满能换武器吸收附近经验和币", "半径 300，保留急救包", "magnet"],
	"haste": ["极速接管", "爆发", "满能换武器后 3 秒内", "攻击间隔缩短 30%", "fireRate"],
	"static": ["驻足电场", "阵地", "静止时每 1.5 秒放出近身电场", "命中附带减速", "arcNetwork"],
	"glass": ["脆晶核心", "风险", "当前生命和上限均降低 20%", "武器与接力伤害提高 35%", "critical"],
	"repair": ["战地缝合", "续航", "满能换武器后 3 秒内", "每击败一名敌人回复 2 生命", "recovery"],
	"blast": ["余波传递", "连锁", "普通攻击击败敌人触发小爆发", "每 0.45 秒最多触发一次", "blastRadius"],
	"lock": ["聚焦增幅", "风险", "攻击间隔延长 15%", "直接命中多充 6% · 间隔 0.22 秒", "focusProtocol"],
	"cool": ["冷凝触点", "控制", "武器直接命中造成短暂减速", "持续 0.8 秒，对首领减弱", "chillAmplifier"],
	"reserve": ["后备电池", "续航", "每次满能换武器后保留 25% 能量", "选取时立即充满一次", "executionCapacitor"],
}
const EVOLVE_AT: int = 6
const PAIR_USE: Dictionary = {
	"pp": "远距清群", "ee": "持续清场", "mm": "近身解围",
	"ep": "连锁清群", "mp": "弹幕反击", "em": "控场回血",
}
const EVOLUTIONS: Dictionary = {
	"pp": "每轮可锁定 6 名敌人",
	"ee": "放电增至 6 次",
	"mm": "震荡范围扩大并减速",
	"ep": "电弧沿途附加减速",
	"mp": "消除敌弹后获得护盾",
	"em": "汲取上限提高到 16 生命",
}
const EVOLUTION_BRANCHES: Dictionary = {
	"ep": {"chip": "lock", "name": "聚焦回跳", "detail": "至多传导 3 个目标，首目标额外受击，不再减速"},
	"mp": {"chip": "static", "name": "扩域反冲", "detail": "消弹与震退范围 300，冲击伤害降低，不再赠盾"},
	"em": {"chip": "repair", "name": "广域封冻", "detail": "冰缓范围 260，持续 4 秒，汲取上限 8 生命"},
}
const STAMP_AT: int = 3
const RECORD_AT: float = 90.0


static func pair(a: String, b: String) -> String:
	var left: String = BuildPaths.for_weapon(a).left(1)
	var right: String = BuildPaths.for_weapon(b).left(1)
	var key: String = left + right
	return key if PAIRS.has(key) else right + left


static func evolution_label(key: String, chips: Array[String]) -> String:
	var branch: Dictionary = EVOLUTION_BRANCHES.get(key, {})
	if not branch.is_empty() and branch.chip in chips:
		return branch.name
	return ""


static func stamps(save: Dictionary) -> Array[String]:
	var result: Array[String] = []
	var source: Variant = save.get("relayStamps", [])
	if source is Array:
		for id: String in PAIRS:
			if id in source:
				result.append(id)
	return result


static func rerolls(save: Dictionary) -> int:
	var count: int = stamps(save).size()
	return 1 + int(count >= 1) + int(count >= 3) + int(count >= 6)


static func record(save: Dictionary, map_id: String, mode: String) -> int:
	var records: Variant = save.get("relayRecords", {})
	if not records is Dictionary:
		return 0
	var best: Variant = records.get(map_id + "/" + mode, 0)
	return SaveCodec.non_negative(best) if best is int or best is float else 0


static func suggestion(save: Dictionary) -> String:
	var owned: Array[String] = stamps(save)
	var starter: String = str(save.get("selectedWeapon", "scrap_pistol"))
	for path: String in BuildPaths.PATHS:
		var key: String = pair(starter, BuildPaths.PATHS[path].weapons[0])
		if key not in owned and PAIRS.has(key):
			return "下局试试%s副武器 · 收录「%s」" % [BuildPaths.PATHS[path].label, PAIRS[key][0]]
	if owned.size() < PAIRS.size():
		return "换个起始流派 · 还有 %d 招未收录" % (PAIRS.size() - owned.size())
	return "组合技已集齐 · 试试其他战区的 90 秒挑战"


static func dash_key(bindings: Dictionary) -> String:
	for key: String in ["ShiftLeft", "ShiftRight", "KeyJ", "KeyK", "KeyL"]:
		if key not in bindings.values():
			return key
	return ""


static func swap_key(bindings: Dictionary) -> String:
	for key: String in ["KeyV", "KeyC", "KeyZ", "KeyG", "KeyX", "KeyB"]:
		if not bindings.values().has(key):
			return key
	return ""
