extends SceneTree
## Deterministic rules, shop transitions, archive serialization and live controls.

const QaStorage = preload("res://scripts/tools/qa_storage.gd")

var _checks: int = 0
var _failures: Array[String] = []
var _catalog: GameCatalog
var _game: Node


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_catalog = load("res://content/game_catalog.tres") as GameCatalog
	_test_pairs()
	_test_drafts()
	_test_chips()
	_test_market()
	_test_records()
	_test_dash()
	_test_evolution()
	_test_evolution_branches()
	_test_queue_cancel()
	_test_specialties()
	_test_upgrade_review()
	await _test_view()
	print("GODOT_RELAY " + JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _model(mode: String = "standard", id: String = "scrap_pistol") -> RunSimulation:
	var model := RunSimulation.new(_catalog, _catalog.default_save.duplicate(true))
	model.start_run({"contract": mode, "weaponId": id, "seed": 728, "tutorial": false})
	model.release_entities()
	model.spawner_enabled = false
	model.save.settings.autoFire = false
	return model


func _give(model: RunSimulation, id: String) -> void:
	model.run.arsenal[id] = {"tier": 1, "calibration": 0}
	model.relay.spare = id
	model.relay.charge = 100


func _test_pairs() -> void:
	var pairs: Dictionary = {}
	for a: String in _catalog.all("weapons"):
		for b: String in _catalog.all("weapons"):
			if a == b:
				continue
			var key: String = RelayRules.pair(a, b)
			_check(RelayRules.PAIRS.has(key) and key == RelayRules.pair(b, a), a + "/" + b)
			if not pairs.has(key):
				pairs[key] = [a, b]
	_check(pairs.size() == 6, "all pair types are reachable")
	for key: String in pairs:
		var model: RunSimulation = _model("standard", pairs[key][0])
		var player: Dictionary = model.run.player
		_give(model, pairs[key][1])
		player.hp = 40
		var enemy: Dictionary = model.spawn_enemy("brute", float(player.x) + 60, player.y)
		enemy.hp = 2000
		model.combat.spawn_enemy_shot(model, {"type": "spitter", "role": "ranged",
			"x": float(player.x) + 90, "y": player.y, "damage": 100}, 0, 0, 40, 100, 1)
		model.run.mechanics.weaponShotCounter = 5
		model.run.mechanics.chargedShots = 2
		model.run.attack = {"type": "slash"}
		model.relay.request_swap(model)
		_check(model.relay.queued and player.weaponId == pairs[key][0], "wait for previous action " + key)
		model.run.attack = null
		model.relay.tick(model, 0.05)
		_check(player.weaponId == pairs[key][1] and model.relay.spare == pairs[key][0]
			and model.relay.releases == 1 and model.relay.charge == 0 and enemy.hp < 2000, "charged swap " + key)
		_check(model.run.mechanics.weaponShotCounter == 0 and model.run.mechanics.chargedShots == 2,
			"weapon and global procs are isolated")
		var first: float = enemy.hp
		model.run.elapsed += 2
		model.relay.tick(model, 2)
		if key in ["pp", "ee"]:
			_check(enemy.hp < first, "scheduled impacts " + key)
		if key == "mp":
			_check(not model.enemy_shots[0].active, "counter cleared nearby shot")
		if key == "em":
			_check(player.hp == 42 and enemy.chillFactor < 0.5, "frost drain")
		if key == "mm":
			model.combat.damage_player(model, 20, 0, 0, {})
			_check(model.relay.guards == 0 and player.hp == 40, "guard blocks once")
		model.relay.request_swap(model)
		_check(model.run.mechanics.weaponShotCounter == 5 and model.relay.releases == 1, "ordinary switch retains cycle")
		model.release_entities()


func _test_drafts() -> void:
	var classic: RunSimulation = _model("classic")
	classic.run.elapsed = 100
	classic.tick(0.05)
	_check(classic.screen == GameSession.Screen.RUNNING and not classic.relay.enabled, "classic run is uninterrupted")
	var model: RunSimulation = _model()
	var rng: int = model.random.state
	var relay: WeaponRelay = model.relay
	model.run.elapsed = 7.99
	model.tick(0.02)
	_check(model.screen == GameSession.Screen.RELAY and relay.options.size() == 3, "timed weapon draft")
	var old_time: float = model.run.elapsed
	model.tick(0.05)
	_check(model.run.elapsed == old_time and not relay.choose(model, "unknown"), "draft freezes and rejects invalid picks")
	var first: Array[String] = relay.options.duplicate()
	relay.reroll(model)
	_check(relay.rerolls == 0 and model.random.state == rng, "reroll uses an independent stream")
	for id: String in relay.options:
		_check(id not in first and id != model.run.player.weaponId, "fresh offer " + id)
	var selected: String = relay.options[0]
	_check(relay.choose(model, selected) and not relay.choose(model, selected)
		and model.arsenal.recycle_value(model, selected) == 0, "loan once with no resale credit")
	for at: float in [22.0, 46.0, 82.0]:
		model.run.elapsed = at
		relay.check_draft(model)
		_check(model.screen == GameSession.Screen.RELAY and relay.options.size() == 3, "chip draft")
		for id: String in relay.options:
			_check(id not in relay.chips, "no duplicate chips")
		relay.choose(model, relay.options[0])
	_check(relay.chips.size() == 3 and is_inf(relay.next_time()), "build is complete")
	var rush: RunSimulation = _model("rush")
	var faster: Dictionary = rush.spawn_enemy("drifter", 1400, 1400)
	var base: Dictionary = _model().spawn_enemy("drifter", 1400, 1400)
	_check(is_equal_approx(faster.speed, float(base.speed) * 1.18), "rush speed")
	rush.relay.draft = 1
	_check(rush.relay.next_time() == 15, "rush chip schedule")
	var blood: RunSimulation = _model("blood")
	_check(blood.run.player.maxHp == roundf(float(classic.run.player.maxHp) * 0.65), "blood maximum")
	blood.run.player.hp = 25
	blood.run.kills = 5
	blood.relay.on_kill(blood, {}, "turret")
	_check(blood.run.player.hp == 28, "blood healing")


func _test_chips() -> void:
	for id: String in RelayRules.CHIPS:
		var model: RunSimulation = _model()
		_give(model, "prism_laser")
		var relay: WeaponRelay = model.relay
		var player: Dictionary = model.run.player
		var enemy: Dictionary = model.spawn_enemy("brute", float(player.x) + 75, player.y)
		enemy.hp = 2000
		var maximum: float = player.maxHp
		relay.draft = 1
		relay.options.append(id)
		model.set_screen(GameSession.Screen.RELAY)
		_check(relay.choose(model, id) and relay.chips.has(id), "install " + id)
		model.spawn_pickup("scrap", float(player.x) + 180, player.y, 4)
		model.spawn_pickup("scrap", float(player.x) + 480, player.y, 5)
		relay.request_swap(model)
		var hp: float = enemy.hp
		match id:
			"guard":
				_check(relay.guards == 1, "shield")
			"static", "echo":
				model.run.elapsed = 2
				relay.tick(model, 2)
				_check(enemy.hp < hp, "extra effect " + id)
			"glass":
				_check(player.maxHp == roundf(maximum * 0.8) and player.hp <= player.maxHp, "glass cost")
			"haste", "lock":
				_check(is_equal_approx(relay.interval_factor(), 0.7 if id == "haste" else 1.15), "interval " + id)
			"scavenge":
				_check(model.run.scrap == 4 and model.pickups.size() == 1, "limited collection radius")
			"sprint":
				model.set_input({"moveX": 1.0})
				relay.tick(model, 1)
				_check(relay.charge == 14, "move to charge")
			"repair":
				player.hp = 20
				relay.on_kill(model, enemy, "player")
				_check(player.hp == 22, "repair window")
			"cool":
				relay.on_hit(model, enemy)
				_check(enemy.chillUntil > 0, "slow")
			"reserve":
				_check(relay.charge == 25, "battery")
			"blast":
				relay.on_kill(model, enemy, "player")
				_check(enemy.hp < hp, "burst")
		model.release_entities()


func _test_market() -> void:
	var model: RunSimulation = _model()
	var relay: WeaponRelay = model.relay
	_give(model, "rust_revolver")
	for station: Dictionary in model.interactives:
		if station.type == "tradePost":
			model.run.player.x = station.x
			model.run.player.y = float(station.y) + 20
			break
	_check(model.field_market.open(model), "open market")
	model.run.scrap = 500
	var id: String = str(model.run.fieldMarket.stock.front()).trim_prefix("weapon:")
	var preview: Dictionary = model.arsenal.relay_preview(model, id)
	_check(model.arsenal.buy(model, id) and relay.spare == "scrap_pistol", "purchase changes pairing")
	_check(preview.after == relay.key(model) and preview.spare == relay.spare, "purchase pairs with the last active weapon")
	preview = model.arsenal.relay_preview(model, id, relay.spare)
	_check(model.arsenal.request_sale(model, relay.spare) and model.arsenal.confirm_change(model)
		and relay.spare == "rust_revolver", "sale finds a valid backup")
	_check(preview.after == relay.key(model) and preview.spare == relay.spare, "spare sale preview matches actual pairing")
	preview = model.arsenal.relay_preview(model, "rust_revolver", id)
	_check(model.arsenal.request_sale(model, id) and model.arsenal.confirm_change(model)
		and relay.spare.is_empty() and model.run.player.weaponId == "rust_revolver", "no ghost after final sale")
	_check(preview.after == relay.key(model) and preview.spare == relay.spare, "final spare is removed in the preview")
	model.release_entities()


func _test_records() -> void:
	var model: RunSimulation = _model()
	_give(model, "prism_laser")
	for i: int in range(3):
		model.relay.charge = 100
		model.relay.request_swap(model)
		model.run.elapsed += 1
		model.relay.tick(model, 1)
	model.run.elapsed = 92
	model.finish_run("lose")
	model.finish_run("lose")
	var storage := QaStorage.new()
	var store := SaveStore.new(_catalog, storage)
	store.data = model.save
	_check(store.persist(), "save archive")
	var restored: Dictionary = SaveStore.new(_catalog, storage).load_save()
	_check(RelayRules.stamps(restored).size() == 1 and RelayRules.rerolls(restored) == 2
		and RelayRules.record(restored, model.run.mapId, "standard") == 92, "stamps and map record survive reload")
	_check(RelayRules.rerolls({"relayStamps": ["pp", "pp", "unknown", 4]}) == 2, "untrusted stamps normalized")
	_check(RelayRules.rerolls({"relayStamps": RelayRules.PAIRS.keys()}) == 4, "all stamps")
	_check("交叉火网" in RelayRules.suggestion({}) and "交叉火网" not in RelayRules.suggestion({"relayStamps": ["pp"]}),
		"next-run hint respects discovered pairs")
	_check(RelayRules.swap_key({"moveLeft": "KeyV"}) != "KeyV", "avoid custom binding collisions")
	model.release_entities()


func _test_dash() -> void:
	var model: RunSimulation = _model()
	_give(model, "echo_blade")
	var relay: WeaponRelay = model.relay
	var player: Dictionary = model.run.player
	var x: float = player.x
	var hp: float = player.hp
	model.obstacles.clear()
	model.obstacles.append({"x": x + 62, "y": float(player.y) - 40, "w": 2, "h": 80})
	model.rebuild_obstacle_grid()
	model.set_input({"moveX": 1.0})
	model.toggle_pause()
	_check(not relay.dash(model), "paused dash rejected")
	model.toggle_pause()
	_check(relay.dash(model) and not relay.dash(model) and relay.charge == 70, "single charge deduction")
	model.toggle_pause()
	model.tick(0.05)
	_check(player.x == x and relay.charge == 70, "dash pauses")
	model.toggle_pause()
	for step: int in range(4):
		model.tick(0.05)
		model.combat.damage_player(model, 20, 0, 0, {})
	_check(player.x > x and player.x <= x + 62 - float(player.radius) + 0.001, "dash cannot cross a thin wall")
	_check(player.hp == hp and not relay.dash(model), "dash protects during movement and respects cooldown")
	model.tick(0.05)
	model.combat.damage_player(model, 20, 0, 0, {})
	_check(player.hp < hp, "normal damage resumes")
	model.run.elapsed = 3
	relay.charge = 29
	_check(not relay.dash(model) and relay.charge == 29, "insufficient energy")
	model.release_entities()


func _test_evolution() -> void:
	for key: String in RelayRules.PAIRS:
		var model: RunSimulation = _model()
		var player: Dictionary = model.run.player
		player.hp = 10
		model.obstacles.clear()
		model.rebuild_obstacle_grid()
		for i: int in range(8):
			var enemy: Dictionary = model.spawn_enemy("brute", float(player.x) + 50 + i * 14, player.y)
			enemy.hp = 2000
		model.combat.spawn_enemy_shot(model, {"type": "spitter", "role": "ranged",
			"x": float(player.x) + 90, "y": player.y, "damage": 100}, 0, 0, 40, 100, 1)
		model.relay.counts[key] = 6
		model.relay.effects.trigger(model, key, false)
		model.run.elapsed = 3
		model.relay.effects.tick(model)
		match key:
			"pp":
				_check(model.enemies[5].hp < 2000 and model.enemies[6].hp == 2000, "evolved six targets")
			"ee":
				_check(model.enemies[0].hp < 1900, "six pulses")
			"mp":
				_check(model.relay.guards == 1, "converted projectile into guard")
			"mm", "ep":
				_check(model.enemies[0].get("chillUntil", 0) > 0, "evolved slow " + key)
			"em":
				_check(player.hp == 26, "evolved drain")
		model.release_entities()


func _test_evolution_branches() -> void:
	for key: String in RelayRules.EVOLUTION_BRANCHES:
		var unmodified: Dictionary = _cast_evolved(key, false)
		var specialist: Dictionary = _cast_evolved(key, true)
		match key:
			"ep":
				_check(specialist.firstHp < unmodified.firstHp and specialist.nearHits == 3
					and unmodified.nearHits == 7 and specialist.chill == 0, "focused chain trades crowd coverage for priority damage")
			"mp":
				_check(not specialist.projectile and unmodified.projectile and specialist.guards == 0
					and specialist.firstHp > unmodified.firstHp, "wide reversal spends damage and guard for reach")
			"em":
				_check(specialist.farHp < unmodified.farHp and specialist.hp == 18
					and unmodified.hp == 26 and specialist.chill > unmodified.chill, "wide cold trades recovery for area control")


func _cast_evolved(key: String, specialized: bool) -> Dictionary:
	var model: RunSimulation = _model()
	var player: Dictionary = model.run.player
	player.hp = 10
	model.obstacles.clear()
	model.rebuild_obstacle_grid()
	for index: int in range(8):
		var enemy: Dictionary = model.spawn_enemy("brute", float(player.x) + 30 + index * 19, player.y)
		enemy.hp = 2000
	var far_enemy: Dictionary = model.spawn_enemy("brute", float(player.x) + 250, player.y)
	far_enemy.hp = 2000
	model.combat.spawn_enemy_shot(model, {"type": "spitter", "role": "ranged",
		"x": float(player.x) + 255, "y": player.y, "damage": 100}, 0, 0, 40, 100, 1)
	model.relay.counts[key] = RelayRules.EVOLVE_AT
	if specialized:
		model.relay.chips.append(RelayRules.EVOLUTION_BRANCHES[key].chip)
	model.relay.effects.trigger(model, key, false)
	var hits: int = 0
	for near: Dictionary in model.enemies:
		hits += int(near.hp < 2000 and near.id != far_enemy.id)
	var result: Dictionary = {"firstHp": model.enemies[0].hp, "farHp": far_enemy.hp,
		"nearHits": hits, "projectile": model.enemy_shots[0].active, "hp": player.hp,
		"chill": model.enemies[0].get("chillUntil", 0), "guards": model.relay.guards}
	model.release_entities()
	return result


func _test_queue_cancel() -> void:
	var model: RunSimulation = _model()
	_give(model, "prism_laser")
	var relay: WeaponRelay = model.relay
	var player: Dictionary = model.run.player
	model.spawn_enemy("brute", float(player.x) + 60, player.y)
	model.run.attack = {"type": "slash"}
	relay.toggle_automatic(model)
	relay.tick(model, 0.05)
	_check(relay.queued, "assisted swap waits for the current action")
	relay.request_swap(model)
	model.run.attack = null
	relay.tick(model, 0.05)
	_check(not relay.queued and relay.releases == 0 and relay.charge == 100
		and relay.queue_status(model.run.elapsed) == "已取消换装", "cancel keeps charge and suppresses immediate auto requeue")
	relay.request_swap(model)
	_check(relay.releases == 1 and relay.charge == 0, "manual confirmation works after cancellation")
	model.release_entities()


func _test_specialties() -> void:
	for id: String in MasteryRules.SPECIALTIES:
		var model: RunSimulation = _model("classic", id)
		var save: Dictionary = model.save
		_check(not MasteryRules.specialty_active(save, id), "new archive has no specialty " + id)
		save.weaponMastery[id] = {"level": 6, "experience": 750, "kills": 100, "runs": 4}
		for reward: Dictionary in MasteryRules.rewards_for_weapon(_catalog, id):
			if int(reward.level) <= 6:
				save.claimedMasteryRewards.append(id + ":" + str(reward.id))
		var before: int = save.currencies.copper
		var rewards: Array = MasteryRules.reconcile(save, _catalog)
		_check(rewards.is_empty() and save.currencies.copper == before and MasteryRules.specialty_active(save, id),
			"old supply entitlement enables the specialty without repaying copper " + id)
		var normalized: Dictionary = SaveCodec.normalize(save, _catalog.default_save, _catalog.metadata.survival.legacyMaps)
		_check(MasteryRules.specialty_active(normalized, id), "new entitlement survives save normalization " + id)
		model.obstacles.clear()
		model.rebuild_obstacle_grid()
		var player: Dictionary = model.run.player
		match id:
			"ratchet_crossbow":
				model.run.mechanics.weaponShotCounter = 2
				model.fire_weapon(1, 0)
				var regular: int = model.projectiles.back().pierce
				model.fire_weapon(1, 0)
				_check(int(model.projectiles.back().pierce) == regular + 2, "fourth bolt pierces two extra enemies")
			"frost_projector":
				model.run.elapsed = 1
				var target: Dictionary = model.spawn_enemy("brute", float(player.x) + 65, player.y)
				var near: Dictionary = model.spawn_enemy("brute", float(player.x) + 125, player.y)
				var source: Dictionary = {"weaponId": id, "owner": "player", "vx": 1, "vy": 0}
				model.damage_enemy(target, 1, source)
				_check(not near.has("chillUntil"), "first cold hit has no splash")
				model.damage_enemy(target, 1, source)
				_check(float(near.get("chillUntil", 0)) > 1, "repeat cold hit chills a nearby target")
			"rust_cleaver":
				model.fire_weapon(1, 0)
				var normal: float = model.run.attack.windup
				model.run.elapsed = normal + float(model.run.attack.activeTime) * 0.83
				model.combat.spawn_enemy_shot(model, {"type": "spitter", "role": "ranged",
					"x": float(player.x) + 100, "y": float(player.y) - 12, "damage": 100}, -1, 0, 500, 10, 1)
				model.combat.update_projectiles(model, 0.05)
				_check(bool(model.run.get("cleaverCounterReady", false)), "an actual projectile parry primes the cleaver")
				model.run.attack = null
				model.fire_weapon(1, 0)
				_check(is_equal_approx(float(model.run.attack.windup), normal - 0.08)
					and not model.run.has("cleaverCounterReady"), "the next attack consumes the faster windup")
		model.release_entities()


func _test_upgrade_review() -> void:
	var model: RunSimulation = _model()
	model.record_upgrade_choices = true
	model.run.player.xp = model.run.player.xpNext
	model.check_level_up()
	var first: String = model.run.upgradeOptions[0].id
	_check(model.upgrade_review[first].offered == 1, "draft logs an actual offer")
	_check(model.upgrades.salvage(model) and model.upgrade_review[first].salvaged == 1, "salvage logs every skipped offer")
	model.run.upgrades["pierce"] = 1
	_give(model, "rust_cleaver")
	model.arsenal.activate(model, "rust_cleaver")
	_check(model.upgrade_review.pierce.limitedAfterSwitch == 1, "reported switch really limits a held upgrade")
	model.release_entities()


func _test_view() -> void:
	root.size = Vector2i(1280, 720)
	var scene: PackedScene = load("res://scenes/game_root.tscn") as PackedScene
	_game = scene.instantiate()
	root.add_child(_game)
	_game.set_physics_process(false)
	await process_frame
	var session: GameSession = _game.get("session")
	session.save_data.tutorialSkipped = true
	session.action("start")
	var art: AssetStore = _game.get("assets")
	for id: String in session.catalog.all("weapons"):
		var image: Texture2D = art.item_texture("weapon", id)
		_check(image != null and image.get_width() >= 80, "display illustration " + id)
		if id in session.catalog.metadata.illustrated.weapons:
			_check(image != art.weapon_texture(id), "independent hand art " + id)
	await _capture("deployment")
	if "--qa-relay-visual" in OS.get_cmdline_user_args():
		for page: String in ["shop", "credits", "inventory", "workshop", "start"]:
			session.action(page)
			await _capture("desk-" + page)
		for i: int in range(3):
			session.action("mapNext")
			await _capture("desk-" + session.selected("Map"))
	session.action("relayArchive")
	await _capture("archive")
	session.action("back")
	_check(session.page == GameSession.Page.DEPLOYMENT, "archive returns to deployment")
	root.size = Vector2i(960, 540)
	session.action("relayArchive")
	await _capture("archive-540")
	if "--qa-relay-visual" in OS.get_cmdline_user_args():
		var original: Variant = session.save_data.get("relayStamps")
		session.save_data.relayStamps = ["pp", "ep", "mm"]
		session.changed.emit()
		await _capture("archive-stamps")
		if original == null:
			session.save_data.erase("relayStamps")
		else:
			session.save_data.relayStamps = original
	session.action("back")
	root.size = Vector2i(1280, 720)
	_game.call("_start_run", {"seed": 728, "tutorial": false})
	var model: RunSimulation = _game.get("simulation")
	var battle: BattleView = _game.get("battle")
	var world: WorldView = _game.get("world")
	model.run.elapsed = 8
	model.relay.check_draft(model)
	world.synchronize()
	await _capture("draft-720")
	root.size = Vector2i(960, 540)
	await _capture("draft-540")
	model.save.settings.uiScale = 1.2
	battle.refresh()
	await _capture("large-text-540")
	for i: int in range(3):
		var target: Rect2 = RelayView.card(battle.size, i)
		var matched: bool = false
		for node: Control in battle._buttons:
			if node is RadioButton and node.action_id == "relayChoice:" + model.relay.options[i]:
				matched = Rect2(node.position, node.size).is_equal_approx(target)
		_check(matched, "whole relay card selectable %d" % i)
	model.save.settings.uiScale = 1.0
	battle.refresh()
	await _click("relayRoll")
	_check(model.relay.rerolls == 0, "HUD reroll")
	await _click("relayChoice:" + model.relay.options[1])
	_check(model.screen == GameSession.Screen.RUNNING and not model.relay.spare.is_empty(), "click to choose")
	world.synchronize()
	await _capture("ready-540")
	var previous: String = model.run.player.weaponId
	var key := InputEventKey.new()
	key.physical_keycode = KEY_V
	key.pressed = true
	root.push_input(key, true)
	key.pressed = false
	root.push_input(key, true)
	await process_frame
	_check(model.run.player.weaponId != previous and model.relay.releases == 1, "keyboard charged relay")
	for i: int in range(3):
		model.run.elapsed = model.relay.next_time()
		model.relay.check_draft(model)
		if i == 0:
			await _capture("chip-540")
			if "--qa-relay-visual" in OS.get_cmdline_user_args():
				var options: Array[String] = model.relay.options.duplicate()
				model.relay.options.assign(["lock", "sprint", "guard"])
				battle.refresh()
				await _capture("branch-chip-540")
				model.relay.options = options
				battle.refresh()
		await _click("relayChoice:" + model.relay.options[0])
	await _click("relayAuto")
	_check(model.relay.automatic, "enable assisted switching")
	root.size = Vector2i(1280, 720)
	var player: Dictionary = model.run.player
	for i: int in range(10):
		var p: Vector2 = Vector2(player.x, player.y) + Vector2.from_angle(TAU * i / 10.0) * (135 + i * 9)
		model.spawn_enemy("brute", p.x, p.y)
	model.rebuild_enemy_grid()
	model.field_operation.update(model, 0.01)
	world.synchronize()
	model.relay.charge = 100
	model.relay.tick(model, 1)
	_check(model.relay.releases == 2, "auto swap sees live targets")
	world.consume(model.drain_events())
	world.synchronize()
	await _capture("combat-720")
	model.relay.charge = 65
	model.set_input({"moveX": 1})
	await _click("dash")
	_check(model.relay.charge == 35, "click dash")
	world.synchronize()
	await _capture("dash-720")
	if "--qa-relay-visual" in OS.get_cmdline_user_args():
		root.size = Vector2i(960, 540)
		for station: Dictionary in model.interactives:
			if station.type == "tradePost":
				player.x = station.x
				player.y = float(station.y) + 20
				break
		_check(model.field_market.open(model) and model.arsenal.request_sale(model, model.relay.spare), "preview a live sale receipt")
		battle.refresh()
		world.synchronize()
		await _capture("relay-receipt-540")
		await _click("arsenalCancel")
		_check(model.run.arsenal.has(model.relay.spare), "cancel keeps the spare weapon")
		model.field_market.close(model)
		root.size = Vector2i(1280, 720)
	model.finish_run("lose")
	await _capture("result-720")
	root.size = Vector2i(960, 540)
	await _capture("result-540")
	_check(battle.model.run.result == "lose", "settlement")
	if "--qa-relay-visual" in OS.get_cmdline_user_args():
		root.size = Vector2i(1280, 720)
		for site: String in FieldOperation.SITES:
			session.save_data.selectedMap = site
			_game.call("_start_run", {"seed": 728, "tutorial": false, "mapId": site})
			await _capture("terrain-" + site)
			var run_view: WorldView = _game.get("world")
			var sim: RunSimulation = _game.get("simulation")
			sim.run.player.heroId = {"echo_district": "ranger", "freight_nexus": "mechanic", "red_basin": "bulwark"}[site]
			for i: int in range(19):
				sim.run.elapsed += 0.033
				sim.run.player.x += 6
				run_view.synchronize()
			await _capture("stride-" + site)
			sim.toggle_pause()
			await _capture("memo-" + site)
			sim.field_operation.calibrated_at = 0.4
			_game.get("battle").queue_redraw()
			run_view.synchronize()
			await _capture("reply-" + site)
	var audio: NativeAudio = _game.get("audio")
	audio.shutdown()
	_game.queue_free()
	await process_frame
	await create_timer(0.22).timeout


func _click(command: String) -> void:
	await process_frame
	var battle: BattleView = _game.get("battle")
	for node: Control in battle._buttons:
		if not node is RadioButton or node.action_id != command or node.disabled:
			continue
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.position = node.get_global_rect().get_center()
			event.global_position = event.position
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = pressed
			root.push_input(event, true)
		await process_frame
		return
	_check(false, "enabled button missing: " + command)


func _capture(label: String) -> void:
	await process_frame
	await process_frame
	if "--qa-relay-visual" not in OS.get_cmdline_user_args():
		return
	await RenderingServer.frame_post_draw
	var folder: String = ProjectSettings.globalize_path("res://../output/weapon-relay/screenshots")
	DirAccess.make_dir_recursive_absolute(folder)
	_check(root.get_texture().get_image().save_png(folder.path_join(label + ".png")) == OK, "save " + label)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
