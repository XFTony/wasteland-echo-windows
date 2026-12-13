class_name Arsenal
extends RefCounted
## Per-weapon refits remain local to the run while mastery perks follow the active ID.

const RECYCLE_FRACTION: float = 0.35


func add_investment(model: RunSimulation, id: String, price: int) -> void:
	if not model.build_paths_enabled:
		return
	var entry: Dictionary = model.run.arsenal[id]
	entry["investment"] = int(entry.get("investment", 0)) + price


func recycle_value(model: RunSimulation, id: String) -> int:
	var entry: Dictionary = model.run.arsenal.get(id, {})
	return floori(float(entry.get("investment", 0)) * RECYCLE_FRACTION)


func request_offer(model: RunSimulation, id: String, trade_in: bool) -> bool:
	if not accessible(model) or not model.field_market.is_listed(model, "weapon", id):
		return false
	if not trade_in:
		return request_change(model, id, true)
	var current: Dictionary = state(model, id)
	var old: String = model.run.player.weaponId
	var credit: int = recycle_value(model, old)
	if credit <= 0 or current.status not in ["available", "insufficient"]:
		return false
	if float(model.run.scrap) + credit < int(current.price):
		model.run.fieldMarket.message = "折抵后还差 %d 拾荒币" % (int(current.price) - credit - int(model.run.scrap))
		return false
	model.run.fieldMarket["pendingWeaponChange"] = {"id": id, "buying": true, "sellId": old, "page": 0}
	return true


func request_sale(model: RunSimulation, id: String) -> bool:
	if not accessible(model) or not model.run.arsenal.has(id):
		return false
	if model.run.arsenal.size() <= 1:
		model.run.fieldMarket.message = "仅剩一把武器 · 可在到货页折价换购"
		return false
	var fallback: String = model.run.player.weaponId
	if fallback == id:
		for other: String in model.run.arsenal:
			if other != id:
				fallback = other
				break
	model.run.fieldMarket["pendingWeaponChange"] = {"id": fallback, "buying": false, "sellId": id, "page": 0}
	return true


func _recycle(model: RunSimulation, id: String) -> void:
	var credit: int = recycle_value(model, id)
	model.run.arsenal.erase(id)
	model.relay.on_sale(model, id)
	model.run.scrap += credit
	var market: Dictionary = model.run.fieldMarket
	market["recycled"] = int(market.get("recycled", 0)) + credit
	model.push_event("fieldPurchase", {"id": "recycle", "name": "回收武器", "price": -credit})


func state(model: RunSimulation, id: String) -> Dictionary:
	if model.run.is_empty() or model.catalog.find("weapons", id) == null:
		return {"status": "missing"}
	var entry: Dictionary = model.run.arsenal.get(id, {})
	var inflation: float = model.field_market.inflation(model)
	var base: float = float(model.catalog.metadata.survival.gunPrices.get(id, 20))
	var price: int = floori(base * inflation + 0.5)
	var upgrade_price: int = floori(base * (float(entry.tier) + 0.5) * inflation + 0.5) if not entry.is_empty() else 0
	return {"status": ("available" if float(model.run.scrap) >= price else "insufficient")
		if entry.is_empty() else "equipped" if model.run.player.weaponId == id else "owned",
		"price": price, "upgradePrice": upgrade_price, "tier": entry.get("tier", 0),
		"calibration": entry.get("calibration", 0), "canUpgrade": not entry.is_empty()
			and int(entry.tier) < 4 and float(model.run.scrap) >= upgrade_price,
		"switchWarnings": switch_warnings(model, id)}


func switch_warnings(model: RunSimulation, id: String) -> Array[Dictionary]:
	var warnings: Array[Dictionary] = []
	if model.run.is_empty() or id == model.run.player.weaponId:
		return warnings
	var weapon: Dictionary = model.catalog.parameters("weapons", id)
	if weapon.is_empty():
		return warnings
	for upgrade_id: String in model.run.upgrades:
		var detail: String = UpgradeRules.weapon_limitation(upgrade_id, weapon)
		var level: int = int(model.run.upgrades[upgrade_id])
		if detail.is_empty() or level <= 0:
			continue
		warnings.append({"id": upgrade_id, "level": level,
			"name": model.catalog.parameters("upgrades", upgrade_id).get("name", upgrade_id), "detail": detail})
	var old_path: String = BuildPaths.for_weapon(model.run.player.weaponId)
	if model.build_paths_enabled and old_path != BuildPaths.for_weapon(id) and BuildPaths.progress(model.run, old_path) >= 2:
		warnings.append({"id": "buildPath", "level": 1, "name": BuildPaths.PATHS[old_path].label,
			"detail": "这把武器无法触发原流派的强化攻击"})
	return warnings


func relay_preview(model: RunSimulation, target: String, sold: String = "") -> Dictionary:
	if not model.relay.enabled:
		return {}
	var current: String = model.run.player.weaponId
	var spare: String = model.relay.spare
	if current != target and sold != current:
		spare = current
	elif (not sold.is_empty() and current == target and spare == sold
			or current == sold and model.run.arsenal.has(target)):
		spare = model.relay.available_spare(model, target, sold)
	var combo: String = RelayRules.pair(target, spare) if not spare.is_empty() else ""
	return {"before": model.relay.key(model), "after": combo, "spare": spare}


func request_change(model: RunSimulation, id: String, buying: bool) -> bool:
	if not accessible(model):
		return false
	var current: Dictionary = state(model, id)
	if (buying and current.status != "available") or (not buying and current.status not in ["owned", "equipped"]):
		return buy(model, id) if buying else false
	var pairing: Dictionary = relay_preview(model, id)
	if not current.switchWarnings.is_empty() or (not pairing.is_empty() and pairing.before != pairing.after):
		model.run.fieldMarket["pendingWeaponChange"] = {"id": id, "buying": buying, "page": 0}
		return false
	return buy(model, id) if buying else equip(model, id)


func confirm_change(model: RunSimulation) -> bool:
	if not accessible(model):
		return false
	var pending: Dictionary = model.run.fieldMarket.get("pendingWeaponChange", {})
	if pending.is_empty():
		return false
	cancel_change(model)
	var sold: String = str(pending.get("sellId", ""))
	if not sold.is_empty():
		if not model.run.arsenal.has(sold):
			return false
		var credit: int = recycle_value(model, sold)
		var sold_name: String = model.catalog.parameters("weapons", sold).name
		if bool(pending.buying):
			var current: Dictionary = state(model, pending.id)
			if sold != model.run.player.weaponId or not model.field_market.is_listed(model, "weapon", pending.id):
				return false
			if current.status not in ["available", "insufficient"] or float(model.run.scrap) + credit < int(current.price):
				return false
			# Validate both sides first so a failed trade never removes the current weapon.
			_recycle(model, sold)
			_purchase_weapon(model, pending.id, int(current.price))
			model.run.fieldMarket.message = "已回收 %s（%d币），并装备新武器" % [sold_name, credit]
		else:
			if pending.id == sold or not model.run.arsenal.has(pending.id):
				return false
			if sold == model.run.player.weaponId:
				equip(model, pending.id)
			_recycle(model, sold)
			model.run.fieldMarket.message = "已回收 %s · 收入 %d 拾荒币" % [sold_name, credit]
		return true
	if bool(pending.buying) and not model.field_market.is_listed(model, "weapon", pending.id):
		return false
	return buy(model, pending.id) if bool(pending.buying) else equip(model, pending.id)


func cancel_change(model: RunSimulation) -> void:
	if not model.run.is_empty():
		model.run.fieldMarket.erase("pendingWeaponChange")


func apply_mastery(model: RunSimulation, id: String) -> void:
	var previous: Dictionary = model.run.activeMasteryPerks if model.run.activeMasteryPerks is Dictionary else {
		"damageMultiplier": 1.0, "copperMultiplier": 1.0, "scrapMultiplier": 1.0, "criticalChance": 0.0}
	var next: Dictionary = {"damageMultiplier": 1.0, "copperMultiplier": 1.0,
		"scrapMultiplier": 1.0, "criticalChance": 0.0}
	MasteryRules.apply_perks(next, model.save, id, model.catalog)
	for key: String in ["damageMultiplier", "copperMultiplier", "scrapMultiplier"]:
		model.run.player[key] = float(model.run.player[key]) / float(previous[key]) * float(next[key])
	model.run.player.criticalChance = clampf(float(model.run.player.criticalChance)
		- float(previous.criticalChance) + float(next.criticalChance), 0, 0.75)
	model.run.activeMasteryPerks = next


func accessible(model: RunSimulation) -> bool:
	if model.run.is_empty() or model.screen != GameSession.Screen.FIELD_SHOP:
		return false
	var station: Dictionary = model.field_market.nearest(model)
	return not station.is_empty() and station.id == model.run.fieldMarket.stationId


func buy(model: RunSimulation, id: String) -> bool:
	if not accessible(model):
		return false
	var current: Dictionary = state(model, id)
	if current.status != "available":
		model.run.fieldMarket.message = "还差 %d 拾荒币" % (int(current.get("price", 0)) - int(model.run.scrap)) if current.status == "insufficient" else "这件武器已在本局武器库中"
		return false
	_purchase_weapon(model, id, int(current.price))
	return true


func _purchase_weapon(model: RunSimulation, id: String, price: int) -> void:
	model.field_market.pay(model, price)
	model.run.arsenal[id] = {"tier": 1, "calibration": 0}
	add_investment(model, id, price)
	model.field_market.remove_offer(model, "weapon", id)
	equip(model, id)
	var name: String = model.catalog.parameters("weapons", id).name
	model.run.fieldMarket.message = "已购买并装备 %s · 本局保留" % name
	model.push_event("fieldPurchase", {"id": id, "name": name, "price": price})


func equip(model: RunSimulation, id: String) -> bool:
	if not accessible(model) or not model.run.arsenal.has(id) or model.catalog.find("weapons", id) == null:
		return false
	if model.run.player.weaponId == id:
		return true
	activate(model, id)
	model.run.fieldMarket.message = "已装备 %s · 升阶与校准按枪保留" % model.catalog.parameters("weapons", id).name
	return true


func activate(model: RunSimulation, id: String) -> void:
	if model.record_upgrade_choices:
		var old: Dictionary = model.catalog.parameters("weapons", model.run.player.weaponId)
		var next: Dictionary = model.catalog.parameters("weapons", id)
		for upgrade: String in model.run.upgrades:
			if UpgradeRules.weapon_limitation(upgrade, old).is_empty() and not UpgradeRules.weapon_limitation(upgrade, next).is_empty():
				model.tally_upgrade(upgrade, "limitedAfterSwitch")
	model.run.attack = null
	model.relay.on_equip(model, id)
	apply_mastery(model, id)
	model.run.player.weaponId = id
	model.run.player.aimTargetId = null
	model.run.player.weaponCooldown = maxf(float(model.run.player.weaponCooldown), 0.12)
	model.push_event("weaponChanged", {"weaponId": id})


func improve(model: RunSimulation, id: String) -> bool:
	if not accessible(model):
		return false
	var current: Dictionary = state(model, id)
	if current.status == "missing":
		return false
	if not current.canUpgrade:
		model.run.fieldMarket.message = "此武器已达到4阶" if int(current.tier) >= 4 else "升阶还差 %d 拾荒币" % maxi(0, int(current.upgradePrice) - int(model.run.scrap))
		return false
	model.field_market.pay(model, int(current.upgradePrice))
	add_investment(model, id, int(current.upgradePrice))
	model.run.arsenal[id].tier += 1
	model.run.fieldMarket.message = "%s 已升至 %d 阶" % [model.catalog.parameters("weapons", id).name, model.run.arsenal[id].tier]
	model.push_event("fieldPurchase", {"id": id, "name": "武器升阶", "price": current.upgradePrice})
	return true
