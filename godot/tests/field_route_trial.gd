extends SceneTree
## Fixed seeds and normal health. Compare routes or one threat variable at a time.

const SEEDS: Array[int] = [727, 913, 728, 729]
const STARTERS: Array[String] = ["scrap_pistol", "arc_repeater", "rust_cleaver"]
const STEP: float = 1.0 / 60.0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var catalog: GameCatalog = load("res://content/game_catalog.tres") as GameCatalog
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for map_id: String in FieldOperation.SITES:
		if "--red-compare" in args and map_id != "red_basin":
			continue
		if "--map=%s" % map_id not in args and "--all" not in args and "--red-compare" not in args:
			continue
		for seed_value: int in SEEDS:
			if "--red-compare" in args:
				for profile: String in ["circle", "threat-only", "route-only"]:
					var row: Dictionary = await _trial(catalog, map_id, seed_value, STARTERS[0], profile, 120)
					print("FIELD_ROUTE " + JSON.stringify(row))
			else:
				for weapon: String in STARTERS:
					if "--representative" in args and weapon != STARTERS[0]:
						continue
					assert(catalog.find("weapons", weapon) != null, weapon)
					for profile: String in ["extract", "boss"]:
						var row: Dictionary = await _trial(catalog, map_id, seed_value, weapon, profile, 360)
						print("FIELD_ROUTE " + JSON.stringify(row))
	quit()


func _trial(catalog: GameCatalog, map_id: String, seed_value: int, weapon: String,
		profile: String, duration: int) -> Dictionary:
	var model: RunSimulation
	if "--baseline-cadence" in OS.get_cmdline_user_args():
		model = BaselineCadence.new(catalog, catalog.default_save.duplicate(true))
	else:
		model = RunSimulation.new(catalog, catalog.default_save.duplicate(true))
	var review_upgrades: bool = "--review-upgrades" in OS.get_cmdline_user_args()
	model.start_run({"mapId": map_id, "seed": seed_value, "weaponId": weapon,
		"contract": "standard", "fieldOperation": true, "tutorial": false, "reviewUpgrades": review_upgrades})
	var circular: bool = profile in ["circle", "threat-only"]
	if profile == "threat-only":
		model.release_entities()
		model.run.difficulty = 1.0
		model.random = RandomStream.new(seed_value)
		model.spawn_enemy("drifter", float(model.run.player.x) + 220, model.run.player.y)
		model.rebuild_enemy_grid()
	model.relay.automatic = "--manual" not in OS.get_cmdline_user_args()
	var op: FieldOperation = model.field_operation
	var navigation := FlowNavigation.new({"worldSize": model.world_size, "obstacles": model.obstacles}, 48, 18)
	var player: Dictionary = model.run.player
	var spawn := Vector2(player.x, player.y)
	var direction := Vector2.ZERO
	navigation.rebuild(op.position.x, op.position.y)
	var beacon_path: int = navigation.distances[navigation.world_index(spawn.x, spawn.y)] * navigation.cell_size
	var last_pick: float = -INF
	var last_shop: float = -INF
	var previous := spawn
	var first_in: float = -1
	var first_hit: Dictionary = {}
	var choices: Array[float] = []
	var nearby_seconds: float = 0
	var stopped_after_pick: float = 0
	var hurt_after_pick: int = 0
	var quick_choices: int = 0
	var dashes: int = 0
	var dash_attempts: int = 0
	var full_idle: float = 0.0
	var shops: int = 0
	var boss_at: float = -1
	var offered_exit: bool = false
	var exit_attempts: int = 0
	for step: int in range(duration * 60):
		var now: float = model.run.elapsed
		if model.screen in [GameSession.Screen.RELAY, GameSession.Screen.UPGRADE]:
			quick_choices += int(now - last_pick < 3.0 - 0.0001)
			last_pick = now
			choices.append(snappedf(now, 0.01))
			if model.screen == GameSession.Screen.RELAY:
				var choice: int = (seed_value + model.relay.draft) % model.relay.options.size()
				model.relay.choose(model, model.relay.options[choice])
			else:
				model.upgrades.choose(model, model.run.upgradeOptions[0].id)
		if model.screen != GameSession.Screen.RUNNING:
			break
		var position := Vector2(player.x, player.y)
		var near: Dictionary = model.nearest_enemy(position.x, position.y, 44)
		nearby_seconds += STEP if not near.is_empty() else 0.0
		if now - last_pick <= 3 and previous.distance_squared_to(position) < 0.2:
			stopped_after_pick += STEP
		previous = position
		if op.phase == FieldOperation.Phase.CALIBRATING and first_in < 0 and op.contains_player(model):
			first_in = now
		offered_exit = offered_exit or (op.phase == FieldOperation.Phase.READY and now >= FieldOperation.EXTRACTION_AT)
		if circular:
			direction = Vector2.from_angle(now * 0.65)
		else:
			if step % 8 == 0:
				var goal: Vector2 = _goal(model, spawn, profile)
				direction = _steer(model, navigation, position, goal, direction)
			model.set_input({"moveX": direction.x, "moveY": direction.y})
			if profile == "extract" and op.can_extract(model):
				model.interact()
				exit_attempts += 1
			if duration > 120 and not near.is_empty() and not op.contains_player(model):
				dash_attempts += 1
				dashes += int(model.relay.dash(model))
			if duration > 120 and now - last_shop >= 20 and float(model.run.scrap) >= 16:
				var stock: Dictionary = model.arsenal.state(model, player.weaponId)
				if stock.canUpgrade and model.field_market.open(model):
					if model.arsenal.improve(model, player.weaponId):
						shops += 1
					model.field_market.close(model)
					last_shop = now
		if model.relay.charge >= 100:
			full_idle += STEP
			if (not model.relay.automatic and not model.relay.queued and step % 8 == 0
					and not model.nearest_enemy(position.x, position.y, 245).is_empty()):
				model.relay.request_swap(model)
		model.set_input({"moveX": direction.x, "moveY": direction.y})
		model.tick(STEP)
		for event: Dictionary in model.drain_events():
			if event.type == "playerHit":
				hurt_after_pick += int(now - last_pick <= 3)
				if first_hit.is_empty():
					first_hit = {"time": snappedf(now, 0.01), "x": roundi(position.x), "y": roundi(position.y),
						"source": event.sourceType, "nearby": _count_near(model, position)}
			elif event.type == "boss" and boss_at < 0:
				boss_at = now
		if step % 600 == 0:
			await process_frame
	var result: Dictionary = {"map": map_id, "seed": seed_value, "weapon": weapon, "profile": profile,
		"time": snappedf(model.run.elapsed, 0.01), "firstHit": first_hit, "damage": model.run.damageTakenBySource,
		"nearbySeconds": snappedf(nearby_seconds, 0.01), "pathUnits": beacon_path,
		"choices": choices, "quickChoices": quick_choices, "hitsAfterChoice": hurt_after_pick,
		"stoppedAfterChoice": snappedf(stopped_after_pick, 0.01), "beaconEntered": snappedf(first_in, 0.01),
		"beaconCalibrated": snappedf(op.calibrated_at, 0.01), "exitAvailable": offered_exit,
		"exitAttempts": exit_attempts, "extracted": op.extracted, "bossAt": snappedf(boss_at, 0.01),
		"bossesDefeated": model.run.bossesDefeated, "chips": model.relay.chips, "releases": model.relay.releases,
		"kills": model.run.kills, "dashes": dashes, "dashAttempts": dash_attempts, "shops": shops,
		"fullEnergySeconds": snappedf(full_idle, 0.01), "outcome": model.run.result}
	if review_upgrades:
		result["upgradeChoices"] = model.upgrade_review
	model.release_entities()
	return result


func _goal(model: RunSimulation, spawn: Vector2, profile: String) -> Vector2:
	var time: float = model.run.elapsed
	var op: FieldOperation = model.field_operation
	if (profile == "extract" and time >= FieldOperation.EXTRACTION_AT - 8.0
			or op.phase == FieldOperation.Phase.CALIBRATING
			or (op.phase == FieldOperation.Phase.WAITING and time >= FieldOperation.SIGNAL_AT - 5.0)):
		return op.position
	if model.run.player.hp < float(model.run.player.maxHp) * 0.65:
		for pickup: Dictionary in model.pickups:
			if pickup.active and pickup.type == "medkit":
				return Vector2(pickup.x, pickup.y)
	var corner: int = floori(time / 5.0) % 4
	return spawn + Vector2.from_angle(PI / 4.0 + corner * PI / 2.0) * 345.0


func _steer(model: RunSimulation, nav: FlowNavigation, position: Vector2, target: Vector2, old: Vector2) -> Vector2:
	if nav.target_index != nav.nearest_walkable(target.x, target.y):
		nav.rebuild(target.x, target.y)
	var cell: int = nav.sample_index(position.x, position.y)
	if cell >= 0 and nav.distances[cell] > 0 and not model.has_line_of_sight(position.x, position.y, target.x, target.y):
		var neighbor: int = cell + nav.direction_x[cell] + nav.direction_y[cell] * nav.columns
		target = Vector2((neighbor % nav.columns + 0.5) * nav.cell_size,
			(floori(float(neighbor) / nav.columns) + 0.5) * nav.cell_size)
	var threats: Array[Vector2] = []
	for enemy: Dictionary in model.enemies:
		var at := Vector2(enemy.x, enemy.y)
		if enemy.active and position.distance_squared_to(at) < 160.0 * 160.0:
			threats.append(at)
	for shot: Dictionary in model.enemy_shots:
		var at := Vector2(shot.x, shot.y)
		if shot.active and position.distance_squared_to(at) < 130.0 * 130.0:
			threats.append(at + Vector2(shot.vx, shot.vy) * 0.25)
	var best: float = -INF
	var result := Vector2.ZERO
	for index: int in range(13):
		var candidate: Vector2 = Vector2.from_angle(index * TAU / 12.0) if index < 12 else Vector2.ZERO
		var future: Vector2 = position + candidate * 52.0
		var score: float = -future.distance_to(target) + 5.0 * candidate.dot(old)
		if not model.has_line_of_sight(position.x, position.y, future.x, future.y):
			score -= 110
		for at: Vector2 in threats:
			score -= maxf(0, 80.0 - future.distance_to(at)) * 2.2
		if score > best:
			best = score
			result = candidate
	return result


func _count_near(model: RunSimulation, point: Vector2) -> int:
	var count: int = 0
	for enemy: Dictionary in model.enemies:
		if enemy.active and Vector2(enemy.x, enemy.y).distance_squared_to(point) <= 100.0 * 100.0:
			count += 1
	return count


class BaselineCadence extends RunSimulation:
	func can_show_draft() -> bool:
		return screen == GameSession.Screen.RUNNING
