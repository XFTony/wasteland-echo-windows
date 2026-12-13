class_name ItemPresentation
extends RefCounted

const SLOT_LABELS: Dictionary = {"helmet": "头盔", "chest": "身甲", "legs": "腿甲", "boots": "靴子"}
const RARITY_LABELS: Dictionary = {"standard": "标准行装", "advanced": "精制行装", "prototype": "原型行装"}


static func accent(kind: String, item: Dictionary, catalog: GameCatalog) -> Color:
	if item.is_empty():
		return RadioPaint.MUTED
	if kind == "weapon":
		return Color(catalog.metadata.icons.rangeBands.get(item.rangeBand, {}).get("color", "#d2a64f"))
	if kind == "skin":
		return Color(item.get("accent", "#b55238")).lightened(0.43)
	return Color("d7b75b") if item.get("rarity") == "prototype" else Color("8ba4a0") if item.get("rarity") == "advanced" else Color("b8c790")


static func weapon_summary(weapon: Dictionary) -> Array[String]:
	if weapon.has("burnDuration"):
		return ["基础%.0f伤害 / %d锁定范围" % [weapon.damage, weapon.lockRange],
			"灼烧%.1f秒 · 每%.1f秒%.0f伤害" % [weapon.burnDuration, weapon.burnInterval, weapon.burnDamage], "重复命中刷新 · 不无限叠层"]
	if weapon.has("chainJumps"):
		return ["基础%.0f伤害 / %d锁定范围" % [weapon.damage, weapon.lockRange],
			"最多%d次连锁 · 每次保留%d%%" % [weapon.chainJumps, roundi(float(weapon.chainRetention) * 100)], "不重复命中 · 电弧受墙体阻挡"]
	match str(weapon.get("attackType", "projectile")):
		"beam":
			return ["基础%d伤害 / %d射程" % [weapon.damage, weapon.lockRange],
				"贯穿%d目标 · 最多3束" % (int(weapon.pierce) + 1), "遇墙终止 · 无普通弹壳"]
		"explosive":
			return ["基础%d伤害 / %d爆炸半径" % [weapon.damage, weapon.blastRadius], "接触或到时引爆", "边缘衰减 · 掩体挡爆"]
		"disc":
			return ["基础%d伤害 / 弹射%d次" % [weapon.damage, weapon.bounces], "每跳78% · 不重复命中", "实体墙阻挡"]
		"slash":
			return ["基础%d刃伤 / %d近战范围" % [weapon.damage, weapon.reach],
				"%d°%s · %s" % [roundi(rad_to_deg(float(weapon.arc))), "刺击" if weapon.get("attackStyle") == "thrust" else "挥扫",
				"40%伤害剑气" if float(weapon.get("waveDamage", 0.4)) > 0 else "无剑气"],
				"有效挥扫可消弹" if bool(weapon.get("blocksProjectiles", true)) else "不能消除敌弹"]
		"slam":
			return ["基础%d伤害 / %d冲击半径" % [weapon.damage, weapon.blastRadius], "%d落点 · 前摇%s秒" % [weapon.impactOffset, weapon.windup], "击退与短时消弹"]
	return [str(weapon.description)]


static func stats(kind: String, item: Dictionary) -> String:
	if kind == "weapon":
		var rate: float = minf(99, 1.0 / float(item.interval))
		var damage: String = str(roundi(float(item.damage))) if is_equal_approx(float(item.damage), roundf(float(item.damage))) else "%.1f" % float(item.damage)
		if int(item.get("projectileCount", 1)) > 1:
			damage += "×%d" % int(item.projectileCount)
		return "基础伤害 %s  ·  攻速 %s/秒  ·  锁定 %d" % [damage,
			("%.1f" if float(item.interval) < 0.15 else "%.2f") % rate, item.lockRange]
	if kind != "equipment":
		return item.description
	var tokens: Array[String] = []
	var values: Dictionary = item.get("stats", {})
	if float(values.get("hp", 0)) != 0:
		tokens.append("生命 +%d" % roundi(float(values.hp)))
	if float(values.get("armor", 0)) != 0:
		tokens.append("护甲 +%d%%" % roundi(float(values.armor) * 100))
	for pair: Array in [["移动", "speedMultiplier"], ["增伤", "damageMultiplier"],
		["射速", "fireRateMultiplier"], ["拾取", "pickupMultiplier"],
		["铜币", "copperMultiplier"], ["锁定", "lockRangeMultiplier"]]:
		if values.has(pair[1]):
			var delta: int = roundi((float(values[pair[1]]) - 1.0) * 100)
			tokens.append(str(pair[0]) + " " + ("+" if delta >= 0 else "") + str(delta) + "%")
	return "  ·  ".join(tokens) if not tokens.is_empty() else str(item.description)


static func meta(kind: String, item: Dictionary, catalog: GameCatalog) -> String:
	if kind == "weapon":
		var bands: Dictionary = catalog.metadata.icons.rangeBands
		var band: Dictionary = bands.get(item.rangeBand, bands.mid)
		return str(band.label) + " · " + str(catalog.metadata.icons.weaponClasses.get(item.weaponClass, item.weaponClass))
	if kind == "skin":
		return "永久行动服饰"
	return str(SLOT_LABELS[item.slot]) + " · " + str(RARITY_LABELS.get(item.rarity, item.rarity))


## Compare like slots without mutating the current save.
static func wearing(session: GameSession, kind: String, candidate: Dictionary) -> Dictionary:
	if kind == "weapon":
		return session.catalog.parameters("weapons", session.selected("Weapon"))
	if kind == "skin":
		return session.catalog.parameters("skins", session.selected("Skin"))
	var id: Variant = session.save_data.equippedEquipment.get(candidate.slot)
	return session.catalog.parameters("equipment", id) if id is String and not id.is_empty() else {}


static func fitting(session: GameSession, item: Dictionary) -> String:
	var catalog: GameCatalog = session.catalog
	var base: Dictionary = LoadoutRules.base_stats(catalog.parameters("modes", "endless"))
	var hero: Dictionary = catalog.parameters("heroes", session.selected("Hero"))
	var current: Dictionary = LoadoutRules.calculate(base, hero, session.save_data, catalog)
	var trial: Dictionary = {
		"equippedEquipment": session.save_data.equippedEquipment.duplicate(),
		"ownedEquipment": session.save_data.ownedEquipment.duplicate(),
	}
	trial.equippedEquipment[item.slot] = item.id
	if item.id not in trial.ownedEquipment:
		trial.ownedEquipment.append(item.id)
	var fitted: Dictionary = LoadoutRules.calculate(base, hero, trial, catalog)
	var changes: PackedStringArray = []
	for pair: Array in [["maxHp", "生命"], ["armor", "护甲"], ["speed", "移速"],
		["damageMultiplier", "伤害"], ["fireRateMultiplier", "射速"], ["pickupRadius", "拾取"],
		["copperMultiplier", "铜币"], ["lockRangeMultiplier", "锁定"]]:
		var key: String = pair[0]
		var percent: bool = key == "armor" or key.ends_with("Multiplier")
		var unit: float = 100.0 if percent else 1.0
		var change: int = roundi(fitted[key] * unit) - roundi(current[key] * unit)
		if change != 0:
			changes.append("%s%+d%s" % [pair[1], change, "百分点" if percent else ""])
	return "换装后  " + "  ".join(changes) if not changes.is_empty() else "换装后面板数值不变"
