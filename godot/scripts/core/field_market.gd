class_name FieldMarket
extends RefCounted
## Combat time, not UI time, controls replenishment and inflation.

const STOCK_WEAPONS: int = 4
const STOCK_GOODS: int = 2
const ROTATING_GOODS: Array[String] = ["runnerStrap", "ballisticLining", "salvageMagnet"]


func refresh_price(model: RunSimulation) -> int:
	var market: Dictionary = model.run.fieldMarket
	var price: float = 4 + int(market.get("shipmentWave", 0)) + int(market.get("rerolls", 0)) * 3
	return roundi(price * inflation(model))


func inflation(model: RunSimulation) -> float:
	return float(SurvivalRules.pressure(model.run.elapsed).price) if model.run.endless else 1.0


func pay(model: RunSimulation, amount: int) -> void:
	model.run.scrap -= amount
	model.run.fieldMarket.spent += amount


func refresh_stock(model: RunSimulation) -> bool:
	if not model.arsenal.accessible(model):
		return false
	var market: Dictionary = model.run.fieldMarket
	var price: int = refresh_price(model)
	if float(model.run.scrap) < price:
		market.message = "还差 %d 拾荒币才能刷新" % (price - int(model.run.scrap))
		return false
	var previous: Array = market.stock.duplicate()
	market.rerolls += 1
	_roll_stock(model, previous)
	var same: bool = market.stock.size() == previous.size()
	for offer: String in market.stock:
		same = same and offer in previous
	if same:
		market.stock = previous
		market.rerolls -= 1
		market.message = "暂时没有新的货物"
		return false
	pay(model, price)
	market.page = 0
	market.message = "已刷新到货 · 消耗 %d 拾荒币" % price
	model.push_event("fieldPurchase", {"id": "refreshStock", "name": "刷新到货", "price": price})
	return true


func is_listed(model: RunSimulation, category: String, id: String) -> bool:
	return ("%s:%s" % [category, id]) in model.run.fieldMarket.get("stock", [])


func remove_offer(model: RunSimulation, category: String, id: String) -> void:
	model.run.fieldMarket.get("stock", []).erase("%s:%s" % [category, id])


func buy_offer(model: RunSimulation, id: String) -> bool:
	if not is_listed(model, "good", id):
		return false
	if not bool(purchase(model, id).ok):
		return false
	remove_offer(model, "good", id)
	return true


func _roll_stock(model: RunSimulation, previous: Array) -> void:
	var market: Dictionary = model.run.fieldMarket
	var seed_value: int = int(model.run.seed) ^ str(market.stationId).hash() ^ (int(market.shipmentWave) * 131071 + int(market.rerolls))
	var random := RandomStream.new(seed_value)
	var weapons: Array[String] = []
	var goods: Array[String] = []
	for id: String in model.catalog.all("weapons"):
		if not model.run.arsenal.has(id):
			weapons.append("weapon:" + id)
	for id: String in ROTATING_GOODS:
		if state(model, id).status not in ["soldOut", "capped"]:
			goods.append("good:" + id)
	var stock: Array[String] = []
	var preferred: String = BuildPaths.for_weapon(model.run.player.weaponId)
	for path: String in BuildPaths.PATHS:
		if BuildPaths.progress(model.run, path) > BuildPaths.progress(model.run, preferred):
			preferred = path
	var matching: Array[String] = []
	for offer: String in weapons:
		if BuildPaths.for_weapon(offer.trim_prefix("weapon:")) == preferred:
			matching.append(offer)
	if not matching.is_empty():
		var selected: String = _draw_offer(matching, previous, random)
		stock.append(selected)
		weapons.erase(selected)
	# Preserve a concrete first option for changing builds whenever other styles exist.
	var alternatives: Array[String] = []
	for offer: String in weapons:
		if BuildPaths.for_weapon(offer.trim_prefix("weapon:")) != preferred:
			alternatives.append(offer)
	if not alternatives.is_empty():
		var selected: String = _draw_offer(alternatives, previous, random)
		stock.append(selected)
		weapons.erase(selected)
	while stock.size() < STOCK_WEAPONS and not weapons.is_empty():
		var selected: String = _draw_offer(weapons, previous, random)
		stock.append(selected)
		weapons.erase(selected)
	for index: int in range(mini(STOCK_GOODS, goods.size())):
		var selected: String = _draw_offer(goods, previous, random)
		stock.append(selected)
		goods.erase(selected)
	market["stock"] = stock


func _draw_offer(pool: Array[String], previous: Array, random: RandomStream) -> String:
	var unseen: Array[String] = []
	for offer: String in pool:
		if offer not in previous:
			unseen.append(offer)
	var candidates: Array[String] = unseen if not unseen.is_empty() else pool
	return candidates[random.range_int(0, candidates.size() - 1)]


func nearest(model: RunSimulation) -> Dictionary:
	if model.run.is_empty():
		return {}
	var player: Dictionary = model.run.player
	var result: Dictionary = {}
	var best: float = INF
	for item: Dictionary in model.interactives:
		if not item.active or item.type != "tradePost":
			continue
		var squared: float = GeometryRules.distance_squared(player.x, player.y, item.x, item.y)
		if squared > pow(float(item.radius), 2) or squared >= best:
			continue
		if is_inf(GeometryRules.first_obstacle_time(model.obstacles, player.x, player.y,
			float(item.x) - float(player.x), float(item.y) - float(player.y))):
			result = item
			best = squared
	return result


func open(model: RunSimulation) -> bool:
	var station: Dictionary = nearest(model)
	if model.screen != GameSession.Screen.RUNNING or station.is_empty():
		return false
	model.run.fieldMarket.stationId = station.id
	var market: Dictionary = model.run.fieldMarket
	var wave: int = floori(float(model.run.elapsed) / WorkshopRules.WAVE_SECONDS)
	if model.build_paths_enabled and int(market.get("shipmentWave", -1)) != wave:
		var previous: Array = market.get("stock", [])
		market["shipmentWave"] = wave
		market["rerolls"] = 0
		market["tab"] = "stock"
		market["page"] = 0
		_roll_stock(model, previous)
	model.arsenal.cancel_change(model)
	model.structures.cancel(model)
	model.run.attack = null
	model.run.fieldMarket.message = "改件仅本局生效 · 交易期间战斗与计时暂停"
	model.set_screen(GameSession.Screen.FIELD_SHOP)
	model.push_event("fieldMarketOpen", {"stationId": station.id})
	return true


func close(model: RunSimulation) -> bool:
	if model.screen != GameSession.Screen.FIELD_SHOP:
		return false
	model.arsenal.cancel_change(model)
	model.run.fieldMarket.stationId = null
	model.set_screen(GameSession.Screen.RUNNING)
	model.push_event("resume")
	return true


func state(model: RunSimulation, id: String) -> Dictionary:
	var item: Dictionary = model.catalog.parameters("fieldGoods", id)
	if model.run.is_empty() or item.is_empty():
		return {"status": "missing", "affordable": false}
	var run: Dictionary = model.run
	var entry: Dictionary = run.arsenal[run.player.weaponId]
	var count: int = int(entry.calibration) if item.effect == "weapon" else int(run.fieldMarket.purchases.get(id, 0))
	var maximum: float = float(item.get("cap", INF if bool(item.get("repeat", false)) else item.prices.size()))
	var base: float = float(item.prices[mini(count, item.prices.size() - 1)])
	var price: int = floori(base * (1 + maxi(0, count - item.prices.size() + 1) * 0.22) * inflation(model) + 0.5)
	var remaining: float = maxf(0, float(run.fieldMarket.lastPurchased.get(id, -INF))
		+ float(item.get("cooldown", 0)) - float(run.elapsed))
	var balance: int = maxi(0, floori(float(run.scrap)))
	var status: String = "available"
	if count >= maximum:
		status = "soldOut"
	elif item.effect == "turret" and model.structures.owned_count(model) >= int(model.catalog.metadata.survival.turret.maxCount):
		status = "capacity"
	elif remaining > 0.001:
		status = "cooldown"
	elif item.effect == "heal" and float(run.player.hp) >= float(run.player.maxHp):
		status = "fullHealth"
	elif item.effect == "armor" and float(run.player.armor) >= 0.55:
		status = "capped"
	elif item.effect == "speed" and float(run.player.speed) >= 360 or item.effect == "magnet" and float(run.player.pickupRadius) >= 440:
		status = "capped"
	elif balance < price:
		status = "insufficient"
	return {"status": status, "count": count, "price": price, "balance": balance,
		"max": maximum, "remaining": remaining, "affordable": status == "available",
		"difference": maxi(0, price - balance), "preview": _preview(model, item.effect)}


func _preview(model: RunSimulation, effect: String) -> String:
	var player: Dictionary = model.run.player
	match effect:
		"speed":
			return "移速 %.0f → %.0f" % [player.speed, minf(360, float(player.speed) * 1.06)]
		"armor":
			return "减伤 %.0f%% → %.0f%%" % [float(player.armor) * 100, minf(55, float(player.armor) * 100 + 4)]
		"magnet":
			return "拾取范围 %.0f → %.0f" % [player.pickupRadius, minf(440, float(player.pickupRadius) * 1.15)]
		"weapon":
			var rank: int = int(model.run.arsenal[player.weaponId].calibration)
			return "当前武器调校 +%d → +%d" % [rank, mini(8, rank + 1)]
	return ""


func purchase(model: RunSimulation, id: String) -> Dictionary:
	var station: Dictionary = nearest(model)
	if model.screen != GameSession.Screen.FIELD_SHOP or station.is_empty() or station.id != model.run.fieldMarket.stationId:
		return {"ok": false, "status": "closed"}
	var item: Dictionary = model.catalog.parameters("fieldGoods", id)
	var current: Dictionary = state(model, id)
	if item.is_empty() or current.status != "available":
		model.run.fieldMarket.message = {"soldOut": "该改件已达到本局上限",
			"fullHealth": "生命已满，无需购买急救包", "capped": "属性已达到上限",
			"capacity": "场上与库存合计最多4座塔台", "cooldown": "还需战斗 %d 秒补货" % ceili(float(current.get("remaining", 0))),
			"insufficient": "还差 %d 拾荒币" % int(current.get("difference", 0))}.get(current.status, "货品不可用")
		current["ok"] = false
		return current
	var player: Dictionary = model.run.player
	match str(item.effect):
		"weapon":
			model.run.arsenal[player.weaponId].calibration += 1
			model.arsenal.add_investment(model, player.weaponId, int(current.price))
		"heal":
			player.hp = minf(float(player.maxHp), float(player.hp) + float(player.maxHp) * 0.3)
		"speed":
			player.speed *= 1.06
		"armor":
			player.armor = minf(0.55, float(player.armor) + 0.04)
		"magnet":
			player.pickupRadius *= 1.15
		"turret":
			model.run.turretKits += 1
			model.run.turretKitHealth.append(1.0)
		"engineering":
			model.run.engineering += 1
		_:
			return {"ok": false, "status": "missingEffect"}
	pay(model, int(current.price))
	model.run.fieldMarket.purchases[id] = int(current.count) + 1
	model.run.fieldMarket.lastPurchased[id] = model.run.elapsed
	SurvivalRules.clamp_stats(player)
	model.run.fieldMarket.message = "已装配 %s · 本局生效" % item.name
	model.push_event("fieldPurchase", {"id": id, "name": item.name, "price": current.price,
		"icon": item.icon})
	return {"ok": true, "status": "purchased", "balance": model.run.scrap, "price": current.price}
