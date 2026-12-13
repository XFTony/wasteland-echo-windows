extends SceneTree

var _checks: int = 0
var _failures: Array[String] = []
var _catalog: GameCatalog


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	_catalog = load("res://content/game_catalog.tres") as GameCatalog
	for map_id: String in FieldOperation.SITES:
		_test_contract(map_id)
		_test_supplies(map_id)
	_test_pool()
	_test_drops()
	_test_navigation()
	_test_mastery()
	_test_draft_cadence()
	if "--qa-operation-visual" in OS.get_cmdline_user_args():
		await _test_visual()
	print("GODOT_FIELD_OPERATION " + JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _new_model(map_id: String) -> RunSimulation:
	var model := RunSimulation.new(_catalog, _catalog.default_save.duplicate(true))
	model.start_run({"mapId": map_id, "tutorial": false, "seed": 148, "fieldOperation": true})
	model.release_entities()
	model.spawner_enabled = false
	model.save.settings.autoFire = false
	return model


func _test_contract(map_id: String) -> void:
	var model: RunSimulation = _new_model(map_id)
	var operation: FieldOperation = model.field_operation
	var player: Dictionary = model.run.player
	var navigation: FlowNavigation = model.navigations.medium
	_check(operation.phase == FieldOperation.Phase.WAITING
		and navigation.distances[navigation.world_index(operation.position.x, operation.position.y)] >= 4,
		map_id + " has a reachable beacon away from spawn")
	_place_player(model, operation.position)
	model.run.elapsed = FieldOperation.SIGNAL_AT - 0.1
	model.tick(0.05)
	_check(operation.phase == FieldOperation.Phase.WAITING, map_id + " opens only at the scheduled time")
	model.run.elapsed = FieldOperation.SIGNAL_AT
	var hostile: Dictionary = model.spawn_enemy("drifter", operation.position.x + 45, operation.position.y)
	hostile.speed = 0
	model.tick(0.05)
	_check(operation.contested and operation.hold == 0, map_id + " living enemy contests the circle")
	model.combat.kill_enemy(model, hostile, {"owner": "environment"})
	_check(operation.hold == FieldOperation.CLEAR_BONUS, map_id + " eliminating an intruder advances calibration")
	model.release_entities()
	_advance(model, 1.0)
	var held: float = operation.hold
	_place_player(model, operation.position + Vector2(operation.radius + 12, 0))
	operation.update(model, 0.5)
	_check(not operation.contested and operation.hold < held, map_id + " leaving causes progress to decay")
	_place_player(model, operation.position)
	var cash: float = model.run.scrap
	_advance(model, operation.hold_required + 0.2)
	_check(operation.phase == FieldOperation.Phase.READY and float(model.run.scrap) == cash + operation.reward,
		map_id + " awards the calibrated signal once")
	_check(not operation.begin_extraction(model), map_id + " cannot extract early")
	_check(operation.extraction_brief(model).is_empty(), map_id + " hides the exit estimate before opening")
	model.run.elapsed = FieldOperation.EXTRACTION_AT
	_advance(model, 0.5)
	var estimate: Dictionary = operation.extraction_brief(model)
	_check(int(estimate.copper) > 0 and int(estimate.bossSeconds) == 30 and not estimate.bossActive,
		map_id + " previews the real time until the upcoming boss")
	_check(float(model.run.scrap) == cash + operation.reward and model.run.result == null,
		map_id + " can continue endless without replaying the reward")
	model.interact()
	var time: float = model.run.elapsed
	model.toggle_pause()
	model.tick(0.05)
	_check(operation.phase == FieldOperation.Phase.EXTRACTING and operation.hold == 0
		and float(model.run.elapsed) == time, map_id + " pause freezes extraction")
	model.toggle_pause()
	_place_player(model, operation.position + Vector2(operation.radius + 12, 0))
	operation.update(model, 0.05)
	_check(operation.phase == FieldOperation.Phase.READY and operation.hold == 0, map_id + " leaving cancels extraction")
	_place_player(model, operation.position)
	model.interact()
	hostile = model.spawn_enemy("drifter", operation.position.x + 45, operation.position.y)
	hostile.speed = 0
	model.tick(0.05)
	_check(operation.contested and operation.hold == 0, map_id + " extraction remains blocked")
	model.combat.kill_enemy(model, hostile, {"owner": "environment"})
	_check(operation.hold == 0, map_id + " no kill shortcut during extraction")
	model.release_entities()
	_advance(model, FieldOperation.EXTRACTION_HOLD + 0.05)
	_check(model.screen == GameSession.Screen.RESULT_WIN and operation.extracted and int(model.save.wins) == 1
		and model.save.runHistory.size() == 1 and int(model.run.payout.gold) == 0,
		map_id + " extraction records one victory using endless settlement")
	_check(int(estimate.copper) + 2 == int(model.run.payout.copper),
		map_id + " settlement adds copper for the one enemy defeated after the estimate")
	model.finish_run("win")
	_check(model.save.runHistory.size() == 1, map_id + " settlement is idempotent")
	model.release_entities()


func _test_supplies(map_id: String) -> void:
	var model: RunSimulation = _new_model(map_id)
	var op: FieldOperation = model.field_operation
	var nav: FlowNavigation = model.navigations.medium
	_check(op.caches.size() == 2, map_id + " has both routes")
	if op.caches.size() != 2:
		return
	var salvage: Vector2 = op.caches[FieldOperation.Cache.SALVAGE]
	var support: Vector2 = op.caches[FieldOperation.Cache.SUPPORT]
	for point: Vector2 in [salvage, support]:
		_check(nav.distances[nav.world_index(point.x, point.y)] >= 4 and op.blocks_placement(point)
			and point.distance_to(op.position) >= 300, map_id + " reachable and protected route")
	_check(salvage.distance_to(support) >= 400, map_id + " distinct detours")
	_place_player(model, salvage)
	model.interact()
	_check(op.claimed == FieldOperation.Cache.NONE, map_id + " cannot collect before calibration")
	_place_player(model, op.position)
	model.run.elapsed = FieldOperation.SIGNAL_AT
	op.update(model, op.hold_required)
	var balance: float = model.run.scrap
	model.spawn_pickup("xp", support.x, support.y, 40)
	model.spawn_pickup("scrap", support.x, support.y, 7)
	var kit: Dictionary = model.spawn_pickup("medkit", support.x, support.y, 15)
	_check(op.salvage_preview(model) == Vector2i(48, 7), map_id + " exact preview excludes medicine")
	_place_player(model, salvage)
	_check(model.interaction() == RunSimulation.Interaction.SALVAGE and op.offers_available(), map_id + " explicit choice only")
	model.toggle_pause()
	model.interact()
	_check(op.offers_available(), map_id + " pause cannot claim")
	model.toggle_pause()
	model.interact()
	_check(op.claimed == FieldOperation.Cache.SALVAGE and model.run.scrap == balance + 7
		and model.pickups.size() == 1 and kit.active and model.screen == GameSession.Screen.UPGRADE,
		map_id + " recovery pays, enters upgrade, and preserves medicine")
	while model.screen == GameSession.Screen.UPGRADE and not model.run.upgradeOptions.is_empty():
		if not model.upgrades.salvage(model):
			break
		model.tick(0.05)
	_place_player(model, support)
	model.interact()
	_check(model.run.turretKits == 0 and not op.offers_available(), map_id + " second route locks")
	for full: bool in [false, true]:
		model.start_run({"mapId": map_id, "tutorial": false, "seed": 148, "fieldOperation": true})
		_check(op.claimed == FieldOperation.Cache.NONE and op.receipt.is_empty(), map_id + " no claim persists")
		_place_player(model, op.position)
		model.run.elapsed = FieldOperation.SIGNAL_AT
		op.update(model, op.hold_required)
		if full:
			for index: int in range(int(model.catalog.metadata.survival.turret.maxCount)):
				model.structures.grant_kit(model)
		_place_player(model, support)
		var player: Dictionary = model.run.player
		player.hp = float(player.maxHp) * 0.5
		balance = model.run.scrap
		model.interact()
		model.interact()
		_check(op.claimed == FieldOperation.Cache.SUPPORT and is_equal_approx(player.hp, float(player.maxHp) * 0.75)
			and model.run.turretKitHealth.size() == int(model.run.turretKits), map_id + " healing and kit inventory")
		_check(model.structures.owned_count(model) == (int(model.catalog.metadata.survival.turret.maxCount) if full else 1)
			and model.run.scrap == balance + (FieldOperation.SPARE_SCRAP if full else 0), map_id + " capped kit conversion")
		_place_player(model, op.position)
		model.run.elapsed = FieldOperation.EXTRACTION_AT
		model.interact()
		_check(op.phase == FieldOperation.Phase.EXTRACTING, map_id + " extraction remains optional")
	model.release_entities()


func _test_pool() -> void:
	var model: RunSimulation = _new_model("echo_district")
	var first: Dictionary = model.spawn_enemy("drifter", 1500, 1500)
	var old_id: int = first.id
	model.enemy_pool.release(first)
	var second: Dictionary = model.spawn_enemy("runner", 1500, 1500)
	_check(not is_same(first, second) and not first.active and first.id == old_id,
		"a replacement spawned during the same simulation step does not reactivate the old slot")
	model.compact_entities()
	_check(model.enemies.size() == 1 and is_same(model.enemies[0], second), "only the live replacement remains after compaction")
	var third: Dictionary = model.spawn_enemy("drifter", 1500, 1500)
	_check(is_same(first, third) and int(third.id) > int(second.id), "the old storage is reusable after compaction")
	model.release_entities()


func _test_drops() -> void:
	var model: RunSimulation = _new_model("echo_district")
	var player: Dictionary = model.run.player
	var limit: int = model.limits.pickups
	for index: int in range(limit):
		model.spawn_pickup("xp", float(player.x) + index, player.y, 1)
	var kit: Dictionary = model.spawn_pickup("medkit", player.x, player.y, 22)
	var coin: Dictionary = model.spawn_pickup("scrap", player.x, player.y, 2)
	model.spawn_pickup("scrap", float(player.x) + 600, player.y, 3)
	var total: float = 0
	for pickup: Dictionary in model.pickups:
		if pickup.type == "xp":
			total += pickup.value
	_check(total == limit and model.pickups.size() == limit and not kit.is_empty(),
		"new types at full capacity preserve XP without exceeding the cap")
	_check(not coin.is_empty() and coin.value == 5 and coin.x == player.x,
		"an incoming distant drop cannot pull a nearby coin away")
	model.release_entities()
	player.pickupRadius = 440
	kit = model.spawn_pickup("medkit", player.x, player.y, 22)
	coin = model.spawn_pickup("scrap", float(player.x) + 40, player.y, 5)
	model.combat.update_pickups(model, 0.05)
	_check(kit.active and not coin.active and model.run.scrap == 5, "maximum magnet cannot overshoot or waste healing")
	player.hp -= 10
	model.spawn_pickup("xp", player.x, player.y, float(player.xpNext) + 26 + 34 + 1)
	model.combat.update_pickups(model, 0.05)
	_check(not kit.active and player.hp == player.maxHp and model.screen == GameSession.Screen.UPGRADE,
		"damage makes the saved medkit usable")
	model.upgrades.choose(model, model.run.upgradeOptions[0].id)
	model.tick(0.05)
	_check(model.screen == GameSession.Screen.UPGRADE and player.level == 3, "a stacked XP drop chains into the next draft")
	model.upgrades.salvage(model)
	model.tick(0.05)
	_check(model.screen == GameSession.Screen.UPGRADE and player.level == 4, "salvaging also continues pending levels")
	model.upgrades.salvage(model)
	_check(model.screen == GameSession.Screen.RUNNING and player.xp == 1, "only the remainder carries over")
	model.release_entities()


func _test_navigation() -> void:
	var model: RunSimulation = _new_model("echo_district")
	var goal: Vector2 = model.field_operation.position
	_place_player(model, goal)
	for step: int in range(3):
		var before: int = 0
		for flow: FlowNavigation in model.navigations.values():
			before += flow.rebuild_count
		model.update_navigation(0.4 if step == 0 else 0.016)
		var after: int = 0
		for flow: FlowNavigation in model.navigations.values():
			after += flow.rebuild_count
		_check(after - before == 1, "one moving flow per tick %d" % step)
	for flow: FlowNavigation in model.navigations.values():
		_check(flow.target_index == flow.nearest_walkable(goal.x, goal.y), "all flows converge")
	model.release_entities()


func _test_mastery() -> void:
	var model: RunSimulation = _new_model("echo_district")
	model.run.weaponStats = {
		"scrap_pistol": {"shots": 2, "kills": 1, "damage": 300},
		"rust_revolver": {"shots": 3, "kills": 2, "damage": 500},
	}
	model.finish_run("win")
	_check(int(model.run.masteryGain) == 26 and int(model.save.weaponMastery.scrap_pistol.experience) == 2
		and int(model.save.weaponMastery.rust_revolver.experience) == 24,
		"two weapons earn their own contribution and only the main contributor earns the run bonus")
	model.release_entities()


func _test_draft_cadence() -> void:
	var model: RunSimulation = _new_model("red_basin")
	model.relay.configure(model, "standard")
	model.relay.draft = 2
	model.run.elapsed = 45.7
	model.run.player.xp = model.run.player.xpNext
	model.tick(0.01)
	_check(model.screen == GameSession.Screen.UPGRADE, "earned XP presents its choice")
	model.upgrades.choose(model, model.run.upgradeOptions[0].id)
	_advance(model, 2.95)
	_check(model.screen == GameSession.Screen.RUNNING and model.field_operation.marker_visible(),
		"the first round gives the player time to see the beacon after closing a draft")
	_advance(model, 0.1)
	_check(model.screen == GameSession.Screen.RELAY and model.relay.draft == 2,
		"the due chip is presented after three active seconds")
	var id: String = model.relay.options[0]
	model.relay.choose(model, id)
	_check(id in model.relay.chips and model.relay.draft == 3, "spacing preserves the chip once")
	model.field_operation.phase = FieldOperation.Phase.READY
	model.relay.draft = WeaponRelay.TIMINGS.size()
	model.run.elapsed = FieldOperation.EXTRACTION_AT
	_place_player(model, model.field_operation.position)
	model.interact()
	model.run.player.xp = model.run.player.xpNext
	model.check_level_up()
	_check(model.screen == GameSession.Screen.RUNNING, "XP never pauses an active extraction hold")
	_place_player(model, model.field_operation.position + Vector2(model.field_operation.radius + 32, 0))
	_advance(model, 0.2)
	_check(model.screen == GameSession.Screen.UPGRADE, "canceling extraction presents the banked XP")
	model.release_entities()


func _test_visual() -> void:
	root.size = Vector2i(1280, 720)
	var scene: PackedScene = load("res://scenes/game_root.tscn") as PackedScene
	var game: Node = scene.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	game.call("_start_run", {"seed": 148, "tutorial": false, "contract": "classic"})
	var model: RunSimulation = game.get("simulation")
	var world: WorldView = game.get("world")
	var operation: FieldOperation = model.field_operation
	model.spawner_enabled = false
	model.release_entities()
	model.run.elapsed = FieldOperation.SIGNAL_AT
	_place_player(model, operation.position + Vector2(36, 43))
	_advance(model, 3)
	world.synchronize()
	_check(world._signal_sprite.visible and world._signal_sprite.texture != null, "the live scene displays the custom sprite")
	await _capture("signal-calibration-720")
	_advance(model, float(operation.hold_required))
	root.size = Vector2i(960, 540)
	model.run.elapsed = FieldOperation.EXTRACTION_AT
	await process_frame
	var battle: BattleView = game.get("battle")
	battle._process(0)
	world.synchronize()
	await _capture("signal-ready-540")
	_place_player(model, operation.caches[FieldOperation.Cache.SUPPORT] + Vector2(42, 16))
	model.run.player.hp = 64
	var supply: Vector2 = operation.caches[FieldOperation.Cache.SUPPORT]
	model.spawn_pickup("scrap", supply.x + 100, supply.y + 88, 6)
	model.spawn_pickup("medkit", supply.x - 96, supply.y + 32, 22)
	model.spawn_pickup("xp", supply.x + 124, supply.y + 60, 1)
	world.synchronize()
	await _capture("signal-support-540")
	_check(battle._interaction == RunSimulation.Interaction.SUPPORT, "support matches its hit target")
	model.save.settings.showFps = true
	model.run.tutorial.active = true
	battle.refresh()
	await _capture("signal-debug-540")
	model.run.tutorial.active = false
	model.save.settings.showFps = false
	battle.refresh()
	root.size = Vector2i(1280, 720)
	await process_frame
	_place_player(model, operation.caches[FieldOperation.Cache.SALVAGE] + Vector2(48, 12))
	world.synchronize()
	await _capture("signal-salvage-720")
	await _click(battle._market_action)
	_check(operation.claimed == FieldOperation.Cache.SALVAGE, "one click actually claims salvage")
	_place_player(model, operation.position + Vector2(36, 43))
	root.size = Vector2i(960, 540)
	await process_frame
	world.synchronize()
	await _capture("signal-claimed-540")
	_check(battle._market_action.visible, "the live HUD offers the extraction hit target")
	await _click(battle._market_action)
	_check(operation.phase == FieldOperation.Phase.EXTRACTING, "the native HUD invokes extraction")
	_advance(model, FieldOperation.EXTRACTION_HOLD + 0.1)
	await _capture("signal-settlement-540")
	var audio: NativeAudio = game.get("audio")
	audio.shutdown()
	game.queue_free()
	await process_frame
	await create_timer(0.22).timeout


func _click(action: RadioButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = action.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _place_player(model: RunSimulation, at: Vector2) -> void:
	model.run.player.x = at.x
	model.run.player.y = at.y


func _advance(model: RunSimulation, seconds: float) -> void:
	for index: int in range(ceili(seconds / 0.05)):
		model.tick(0.05)


func _capture(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var directory: String = ProjectSettings.globalize_path("res://../output/echo-audit/screenshots")
	DirAccess.make_dir_recursive_absolute(directory)
	_check(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "saved " + name)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
