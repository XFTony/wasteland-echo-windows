extends SceneTree

var _game: Node
var _model: RunSimulation
var _catalog: GameCatalog
var _world: WorldView
var _failures: Array[String] = []
var _checks: int = 0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	var scene: PackedScene = load("res://scenes/game_root.tscn")
	_game = scene.instantiate()
	root.add_child(_game)
	_game.set_physics_process(false)
	_game.set("_qa_capture", true)
	_catalog = _game.get("catalog")
	await process_frame
	await _test_attacks()
	_test_energy_chain()
	await _test_market()
	await _test_render_invalidation()
	_test_lethal_shot()
	var audio: NativeAudio = _game.get("audio")
	audio.shutdown()
	_game.queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("GODOT_BUILDS_MARKET " + JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)


func _start(id: String) -> void:
	_game.call("_start_run", {"seed": 88, "tutorial": false, "weaponId": id})
	_model = _game.get("simulation")
	_world = _game.get("world")
	_model.spawner_enabled = false
	_model.release_entities()


func _test_attacks() -> void:
	var grouped: int = 0
	for id: String in _catalog.all("weapons"):
		grouped += int(not BuildPaths.for_weapon(id).is_empty())
	_check(grouped == 20, "every weapon indicates its supported path")
	for sample: Array in [["scrap_pistol", "pierce", "caliber"], ["prism_laser", "salvageOverdrive", "cascadeRounds"],
		["shock_hammer", "meleeReach", "reactivePlating"]]:
		_start(sample[0])
		var path: String = BuildPaths.for_weapon(sample[0])
		var options: Array[Dictionary] = _model.upgrades.create_options(_model)
		_check(options.size() == 4 and options[0].buildPath == path, sample[0] + " opens with an eligible matching card")
		_take(sample[1])
		_check(_model.upgrades.create_options(_model)[0].buildPath == path, sample[0] + " offers compatible follow-up")
		_model.run.mechanics.weaponShotCounter = 3
		_model.fire_weapon(1, 0)
		_check(not _events_have(_model.drain_events(), "buildStrike"), "one distinct card cannot charge " + path)
		_model.run.attack = null
		_model.release_entities()
		_take(sample[2])
		_model.run.mechanics.weaponShotCounter = 2
		_model.fire_weapon(1, 0)
		_check(not _events_have(_model.drain_events(), "buildStrike"), "third attack at +0 does not charge " + path)
		var base: float = _attack_measure(path)
		_model.run.attack = null
		_model.release_entities()
		_model.fire_weapon(1, 0)
		if path == "melee":
			_model.run.elapsed += float(_model.run.attack.windup) + 0.02
			_model.weapons.update(_model)
		var events: Array[Dictionary] = _model.drain_events()
		_check(_events_have(events, "buildStrike"), "fourth matching attack charges " + path)
		_check(_attack_measure(path) > base, "charged attack strengthens real combat geometry " + path)
		_world.consume(events)
		_world.synchronize()
		await _capture("attack-" + path)
		_model.run.attack = null
		_model.release_entities()
		_model.run.arsenal[sample[0]].calibration = 2
		_model.run.mechanics.weaponShotCounter = 2
		_model.fire_weapon(1, 0)
		if path == "melee":
			_model.run.elapsed += float(_model.run.attack.windup) + 0.02
			_model.weapons.update(_model)
		_check(_events_have(_model.drain_events(), "buildStrike"), "calibration +2 charges the third attack")


func _test_energy_chain() -> void:
	_start("arc_repeater")
	_take("salvageOverdrive")
	_take("cascadeRounds")
	_model.run.mechanics.weaponShotCounter = 3
	_model.fire_weapon(1, 0)
	var projectile: Dictionary = _model.projectiles.back()
	var enemies: Array[Dictionary] = []
	for index: int in range(4):
		enemies.append(_model.spawn_enemy("drifter", 1300 + index * 32, 1420))
		enemies.back().hp = 1000.0
	_model.damage_enemy(enemies[0], projectile.damage, projectile)
	var jumps: int = 0
	for event: Dictionary in _model.drain_events():
		jumps += int(event.type == "weaponArc")
	_check(jumps == 3 and enemies[3].hp < 1000, "charged arc propagates to a third real target")


func _attack_measure(path: String) -> float:
	match path:
		"pierce":
			return float(_model.projectiles.back().pierce)
		"energy":
			var index: int = posmod(int(_model.run.nextAttackEffect) - 1, _model.run.attackEffects.size())
			return float(_model.run.attackEffects[index].width)
	return float(_model.run.attack.radius)


func _take(id: String) -> void:
	_model.run.upgradeOptions = [_catalog.parameters("upgrades", id)]
	_model.set_screen(GameSession.Screen.UPGRADE)
	_check(_model.upgrades.choose(_model, id), "select " + id)


func _test_market() -> void:
	_start("scrap_pistol")
	_take("pierce")
	_take("caliber")
	_model.run.scrap = 350
	for station: Dictionary in _model.interactives:
		if station.type == "tradePost":
			_model.run.player.x = station.x
			_model.run.player.y = float(station.y) + 20
			break
	_world.synchronize()
	_game.call("_handle_action", "fieldOpen")
	var market: Dictionary = _model.run.fieldMarket
	var initial: Array = market.stock.duplicate()
	_check(initial.size() == 6 and BuildPaths.for_weapon(str(initial[0]).trim_prefix("weapon:")) == "pierce", "first shipment includes a matching option and two stat offers")
	_check(BuildPaths.for_weapon(str(initial[1]).trim_prefix("weapon:")) != "pierce", "first shipment offers a different path")
	_game.call("_handle_action", "fieldClose")
	_game.call("_handle_action", "fieldOpen")
	_check(initial == market.stock, "reopening cannot roll fresh stock")
	var seed_before: int = _model.random.state
	var price: int = _model.field_market.refresh_price(_model)
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720)]:
		root.size = dimensions
		await process_frame
		await _capture("stock-%dx%d" % [dimensions.x, dimensions.y])
		var counter: BattleView = _game.get("battle")
		var first: Dictionary = counter._market_cards[0]
		var motion := InputEventMouseMotion.new()
		motion.position = counter.get_global_transform() * first.rect.get_center()
		root.push_input(motion, true)
		await process_frame
		await process_frame
		_check(counter._market_readout.contains(first.item.name), "hover gives offer details")
		await _capture("readout-%d" % dimensions.y)
	await _click("fieldRefresh")
	_check(market.stock != initial and float(_model.run.scrap) == 350 - price, "real refresh button charges and replaces stock")
	_check(_model.field_market.refresh_price(_model) > price and seed_before == _model.random.state, "refresh price rises and combat RNG stays independent")
	var refreshed: Array = market.stock.duplicate()
	_model.run.scrap = 0
	_check(not _model.field_market.refresh_stock(_model) and refreshed == market.stock, "failed refresh preserves available goods")
	await process_frame
	var focused: Control = root.gui_get_focus_owner()
	_check(focused is RadioButton and not focused.disabled, "market restores focus to an enabled control")
	_model.run.scrap = 350 - price
	_game.call("_handle_action", "arsenalBuy:scrap_pistol")
	_check(float(_model.run.scrap) == 350 - price, "unlisted weapon cannot be purchased")
	var good: String = str(market.stock.back()).trim_prefix("good:")
	var item: Dictionary = _catalog.parameters("fieldGoods", good)
	var metric: String = {"speed": "speed", "armor": "armor", "magnet": "pickupRadius"}[item.effect]
	var stat: float = _model.run.player[metric]
	_game.call("_handle_action", "fieldBuy:" + good)
	_check(float(_model.run.player[metric]) > stat and not _model.field_market.is_listed(_model, "good", good), "stat purchase applies and consumes its offer")
	_game.call("_handle_action", "fieldTab:supplies")
	await _capture("supplies")
	_game.call("_handle_action", "fieldBuy:weaponCalibration")
	_game.call("_handle_action", "fieldBuy:weaponCalibration")
	_check(BuildPaths.cadence(_model.run, "scrap_pistol") == 3, "cash upgrades the attack at the station")
	_game.call("_handle_action", "fieldTab:stock")
	var next: String = str(market.stock[1]).trim_prefix("weapon:")
	var credit: int = _model.arsenal.recycle_value(_model, "scrap_pistol")
	var net: int = int(_model.arsenal.state(_model, next).price) - credit
	var balance: float = _model.run.scrap
	_check(not _model.arsenal.request_sale(_model, "scrap_pistol"), "last gun cannot be sold without buying a replacement")
	await _click("arsenalTrade:" + next)
	_check(_model.run.player.weaponId == "scrap_pistol" and float(_model.run.scrap) == balance, "quote changes nothing until confirmation")
	await _capture("trade-quote")
	await _click("arsenalCancel")
	_check(_model.run.arsenal.has("scrap_pistol") and float(_model.run.scrap) == balance, "trade cancellation is lossless")
	await _click("arsenalTrade:" + next)
	await _click("arsenalConfirm")
	_check(_model.run.player.weaponId == next and not _model.run.arsenal.has("scrap_pistol"), "trade replaces the last weapon in a single action")
	_check(float(_model.run.scrap) == balance - net and EconomyRules.earned_scrap(_model.run) == 350, "trade applies exact net cost without affecting lifetime earnings")
	_check(BuildPaths.progress(_model.run, "pierce") == 2, "selling the gun preserves the player's cards")
	var another: String = str(market.stock.front()).trim_prefix("weapon:")
	_game.call("_handle_action", "arsenalBuy:" + another)
	if not market.get("pendingWeaponChange", {}).is_empty():
		_game.call("_handle_action", "arsenalConfirm")
	_game.call("_handle_action", "arsenalImprove:" + another)
	_game.call("_handle_action", "fieldTab:arsenal")
	await _capture("owned-weapons")
	await _click("arsenalSell:" + another)
	await _click("arsenalConfirm")
	_check(not _model.run.arsenal.has(another) and _model.run.player.weaponId == next and EconomyRules.earned_scrap(_model.run) == 350, "sell equipped gun switches to backup without double-counting the refund")
	_game.call("_handle_action", "fieldClose")
	_game.call("_handle_action", "fieldOpen")
	_game.call("_handle_action", "fieldTab:support")
	await _capture("tower-support")
	_game.call("_handle_action", "fieldClose")
	_model.run.elapsed = 46.0
	_game.call("_handle_action", "fieldOpen")
	_check(int(market.shipmentWave) == 1 and int(market.rerolls) == 0, "the next 45 seconds of combat trigger a new shipment")


func _test_render_invalidation() -> void:
	_start("scrap_pistol")
	_take("pierce")
	_take("caliber")
	_world.synchronize()
	await _capture("combat-hud")
	_game.call("_handle_action", "pause")
	_game.set("_qa_capture", false)
	_game.call("_physics_process", 1.0 / 60)
	var frame: int = _world._frame
	for _index: int in range(5):
		_game.call("_physics_process", 1.0 / 60)
	var battle: BattleView = _game.get("battle")
	_check(not battle.is_processing() and _world._frame == frame, "paused HUD and unchanged world stop updating")
	root.size = Vector2i(1470, 630)
	await process_frame
	if _world.viewport_changed():
		_game.call("_physics_process", 1.0 / 60)
		_check(_world._frame == frame + 1 and _world.battle_screen.position.x > 0, "paused resize updates the camera and letterbox once")
		_game.call("_physics_process", 1.0 / 60)
		_check(_world._frame == frame + 1, "unchanged resized world stays idle")
	_game.call("_handle_action", "resume")
	frame = _world._frame
	_game.call("_physics_process", 1.0 / 60)
	_check(battle.is_processing() and _world._frame == frame + 1, "resuming updates world and HUD")
	_game.set("_qa_capture", true)
	root.size = Vector2i(960, 540)
	_model.run.player.xp = _model.run.player.xpNext
	_model.check_level_up()
	await create_timer(0.62).timeout
	_world.synchronize()
	_check(not battle.is_processing() and not battle._buttons[0].is_processing(), "settled upgrade cards stop animating")
	await _capture("upgrade-960x540")
	root.size = Vector2i(1280, 720)
	await create_timer(0.62).timeout
	_world.synchronize()
	await _capture("upgrade-1280x720")


func _test_lethal_shot() -> void:
	_start("scrap_pistol")
	var player: Dictionary = _model.run.player
	_model.run.scrap = 0
	player.hp = 1
	var pickup: Dictionary = _model.spawn_pickup("scrap", player.x, player.y, 20)
	_model.combat.spawn_enemy_shot(_model, {"type": "spitter", "role": "ranged",
		"x": player.x, "y": player.y, "damage": 100}, 0, 0, 40, 100, 1)
	_model.tick(1.0 / 60)
	_check(_model.screen == GameSession.Screen.RESULT_LOSE and _model.run.scrap == 0 and pickup.active,
		"lethal enemy shots stop pickups before run state can diverge from settlement")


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


func _capture(name: String) -> void:
	if "--qa-builds-visual" not in OS.get_cmdline_user_args():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var dir: String = ProjectSettings.globalize_path("res://../output/builds-market/screenshots")
	if "--qa-ui-performance" in OS.get_cmdline_user_args():
		dir = ProjectSettings.globalize_path("res://../output/ui-performance/screenshots")
	DirAccess.make_dir_recursive_absolute(dir)
	_check(root.get_texture().get_image().save_png(dir.path_join(name + ".png")) == OK, "capture " + name)


func _events_have(events: Array[Dictionary], event_type: String) -> bool:
	for event: Dictionary in events:
		if event.type == event_type:
			return true
	return false


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
