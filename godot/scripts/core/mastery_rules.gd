class_name MasteryRules
extends RefCounted
## Claimed reward IDs make save reconciliation and repeated settlement idempotent.

const THRESHOLDS: Array[int] = [0, 50, 140, 280, 480, 750, 1100, 1550, 2100, 2800]
const EVOLUTION_SUPPLY_COPPER: int = 200
const SUPPLY_ID: String = "evolution_supply"
const SPECIALTIES: Dictionary = {
	"ratchet_crossbow": {"name": "重齿连发", "description": "四拍稳压的弩矢多穿透 2 个目标"},
	"frost_projector": {"name": "冷凝外溢", "description": "再次命中冰缓目标时，使附近至多 2 个敌人短暂冰缓"},
	"rust_cleaver": {"name": "反手劈", "description": "挡弹后下一斧的起手最多缩短 0.08 秒"},
}


static func rewards_for_weapon(catalog: GameCatalog, id: String) -> Array[Dictionary]:
	var rewards: Array[Dictionary] = []
	for definition: Dictionary in catalog.metadata.masteryRewards:
		var reward: Dictionary = definition
		if bool(definition.get("evolutionAccess", false)) and catalog.metadata.masteryEvolutionRewards.get(id, []).is_empty():
			reward = definition.duplicate(true)
			# A separate claim also compensates saves that already claimed the former empty reward.
			reward.id = SUPPLY_ID
			reward.name = "精通补给"
			reward.description = "获得 %d 铜币" % EVOLUTION_SUPPLY_COPPER
			reward.evolutionAccess = false
			reward["copper"] = EVOLUTION_SUPPLY_COPPER
			if SPECIALTIES.has(id):
				var specialty: Dictionary = SPECIALTIES[id]
				reward.name = specialty.name
				reward.description = "%s · 补给 %d 铜币" % [specialty.description, EVOLUTION_SUPPLY_COPPER]
		rewards.append(reward)
	return rewards


static func specialty_active(save: Dictionary, id: String) -> bool:
	return SPECIALTIES.has(id) and id + ":" + SUPPLY_ID in save.claimedMasteryRewards


static func level_for_experience(experience: float) -> int:
	var level: int = 1
	for index: int in range(1, THRESHOLDS.size()):
		if experience < THRESHOLDS[index]:
			break
		level = index + 1
	return level


static func apply_perks(player: Dictionary, save: Dictionary, id: String, catalog: GameCatalog) -> void:
	for reward: Dictionary in rewards_for_weapon(catalog, id):
		if id + ":" + str(reward.id) not in save.claimedMasteryRewards:
			continue
		for key: String in ["copperMultiplier", "damageMultiplier", "scrapMultiplier"]:
			if float(reward.get(key, 0)) != 0:
				player[key] *= 1 + float(reward[key])
		player.criticalChance += float(reward.get("criticalChance", 0))
	player.criticalChance = clampf(float(player.criticalChance), 0, 0.75)


static func grant_rewards(
		save: Dictionary, id: String, previous: int, current: int, catalog: GameCatalog
) -> Array:
	var granted: Array = []
	var money: Dictionary = EconomyRules.wallet(save)
	for reward: Dictionary in rewards_for_weapon(catalog, id):
		if int(reward.level) <= previous or int(reward.level) > mini(10, current):
			continue
		var claim: String = id + ":" + str(reward.id)
		var evolutions: Array = catalog.metadata.masteryEvolutionRewards.get(id, []) if bool(reward.get("evolutionAccess", false)) else []
		if claim in save.claimedMasteryRewards:
			# Restore entitlement if an evolution is added after an earlier empty claim.
			for evolution: String in evolutions:
				if evolution not in save.unlockedEvolutions:
					save.unlockedEvolutions.append(evolution)
			continue
		save.claimedMasteryRewards.append(claim)
		var copper: int = maxi(0, int(reward.get("copper", 0)))
		var gold: int = maxi(0, int(reward.get("gold", 0)))
		money.copper += copper
		money.gold += gold
		save.totalCopper += copper
		save.totalGold += gold
		for evolution: String in evolutions:
			if evolution not in save.unlockedEvolutions:
				save.unlockedEvolutions.append(evolution)
		if bool(reward.get("badge", false)) and id not in save.masteryBadges:
			save.masteryBadges.append(id)
		granted.append({"weaponId": id, "claimId": claim, "level": reward.level,
			"id": reward.id, "name": reward.name, "description": reward.description,
			"copper": copper, "gold": gold, "evolutions": evolutions.duplicate(),
			"badge": bool(reward.get("badge", false))})
	return granted


static func reconcile(save: Dictionary, catalog: GameCatalog) -> Array:
	var granted: Array = []
	for id: String in save.weaponMastery:
		var record: Dictionary = save.weaponMastery[id]
		var level: int = clampi(maxi(int(record.level), level_for_experience(float(record.experience))), 1, 10)
		record.level = level
		granted.append_array(grant_rewards(save, id, 1, level, catalog))
	return granted
