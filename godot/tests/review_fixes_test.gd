extends SceneTree
## Reproduce spending, reward migration, confirmed weapon switching and real viewport transforms.

var _checks: int = 0
var _failures: Array[String] = []
var _catalog: GameCatalog
var _game: Node
var _directory: String


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_catalog = load("res://content/game_catalog.tres") as GameCatalog
	_directory = ProjectSettings.globalize_path("res://../output/review-fixes-2026-11-15")
	DirAccess.make_dir_recursive_absolute(_directory)
	_test_economy()
	_test_mastery()
	var packed: PackedScene = load("res://scenes/game_root.tscn") as PackedScene
	_game = packed.instantiate()
	root.add_child(_game)
	_game.set_physics_process(false)
	_game.set("_qa_capture", true)
	await process_frame
	await _test_weapon_changes()
	await _test_viewports()
	var model: RunSimulation = _game.get("simulation")
	model.run.elapsed = 120
	_game.call("_handle_action", "retire")
	await _snapshot("settlement")
	var audio: NativeAudio = _game.get("audio")
	audio.shutdown()
	_game.queue_free()
	await process_frame
	await create_timer(0.2).timeout
	var report: Dictionary = {"checks": _checks, "failures": _failures,
		"scope": "Real purchases, idempotent old-save compensation, native confirmation controls, six viewports and offscreen spawns"}
	var file: FileAccess = FileAccess.open(_directory.path_join("checks.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  ") + "\n")
	file.close()
	print("GODOT_REVIEW_FIXES " + JSON.stringify(report))
	quit(0 if _failures.is_empty() else 1)


func _fresh() -> RunSimulation:
	var model := RunSimulation.new(_catalog, _catalog.default_save.duplicate(true))
	model.start_run({"seed": 88, "mapId": "echo_district", "tutorial": false})
	model.spawner_enabled = false
	model.release_entities()
	return model


func _open_market(model: RunSimulation) -> void:
	for item: Dictionary in model.interactives:
		if item.type == "tradePost":
			model.run.player.x = item.x
			model.run.player.y = float(item.y) + 20
			break
	_check(model.field_market.open(model), "trade station is accessible")


func _test_economy() -> void:
	var model: RunSimulation = _fresh()
	model.run.scrap = 1000
	model.run.kills = 100
	model.run.player.hp = 50
	_open_market(model)
	var mode: Dictionary = _catalog.parameters("modes", "endless")
	var before: Dictionary = EconomyRules.payout(model.run, {}, mode, "retire")
	for id: String in ["fieldMedkit", "weaponCalibration", "turretKit"]:
		_check(bool(model.field_market.purchase(model, id).ok), "real purchase " + id)
		_check(EconomyRules.payout(model.run, {}, mode, "retire") == before, id + " preserves permanent payout")
	_check(model.arsenal.buy(model, "shock_hammer"), "arsenal purchase")
	_check(model.arsenal.improve(model, "shock_hammer"), "arsenal tier purchase")
	_check(EconomyRules.payout(model.run, {}, mode, "retire") == before, "weapon and tier spending preserve payout")
	_check(float(model.run.scrap) < 1000 and EconomyRules.earned_scrap(model.run) == 1000, "spending debits field balance only")
	model.spawn_pickup("scrap", model.run.player.x, model.run.player.y, 1.25)
	model.combat.update_pickups(model, 0)
	_check(is_equal_approx(EconomyRules.earned_scrap(model.run), 1001.25), "fractional collected money survives spending")
	var expected: Dictionary = EconomyRules.payout(model.run, {}, mode, "retire")
	var save_scrap: float = float(model.save.scrap)
	model.finish_run("retire")
	_check(model.run.payout == expected, "actual settlement uses cumulative income")
	_check(is_equal_approx(float(model.save.scrap) - save_scrap, 1011.25), "legacy lifetime scrap also includes spending")
	var funds: float = float(model.save.currencies.copper)
	model.finish_run("retire")
	_check(float(model.save.currencies.copper) == funds, "settlement cannot be claimed twice")
	var legacy: Dictionary = {"scrap": 50, "kills": 100, "eliteKills": 0, "player": {"copperMultiplier": 1}}
	_check(int(EconomyRules.payout(legacy, {}, mode, "retire").copper) == 800, "old fixtures without spending retain payout")
	model.release_entities()


func _test_mastery() -> void:
	var compensated: int = 0
	for id: String in _catalog.all("weapons"):
		var save: Dictionary = _catalog.default_save.duplicate(true)
		var before: int = int(save.currencies.copper)
		var rewards: Array = MasteryRules.grant_rewards(save, id, 5, 6, _catalog)
		_check(rewards.size() == 1, id + " has one real level-six reward")
		if _catalog.metadata.masteryEvolutionRewards.get(id, []).is_empty():
			compensated += 1
			var name: String = MasteryRules.SPECIALTIES.get(id, {}).get("name", "精通补给")
			_check(rewards[0].name == name and int(rewards[0].copper) == 200, id + " shows the current level-six reward")
			_check(int(save.currencies.copper) == before + 200, id + " credits fallback currency")
			save = _catalog.default_save.duplicate(true)
			save.weaponMastery[id] = {"kills": 0, "runs": 1, "experience": 750, "level": 6}
			for claim: String in ["field_dividend", "calibrated_frame", "evolution_clearance"]:
				save.claimedMasteryRewards.append(id + ":" + claim)
			MasteryRules.reconcile(save, _catalog)
			_check(int(save.currencies.copper) == before + 200, id + " old empty claim is compensated")
			var normalized: Dictionary = SaveCodec.normalize(JSON.parse_string(JSON.stringify(save)), _catalog.default_save, _catalog.metadata.survival.legacyMaps)
			MasteryRules.reconcile(normalized, _catalog)
			_check(int(normalized.currencies.copper) == before + 200, id + " reloading does not duplicate compensation")
		else:
			_check(not rewards[0].evolutions.is_empty() and int(save.currencies.copper) == before, id + " retains its original evolution")
			for evolution: String in rewards[0].evolutions:
				_check(evolution in save.unlockedEvolutions, id + " actually unlocks " + evolution)
	_check(compensated == 8, "exactly eight weapons receive fallback rewards")


func _pick(model: RunSimulation, id: String) -> void:
	model.run.upgradeOptions = [_catalog.parameters("upgrades", id).duplicate(true)]
	model.set_screen(GameSession.Screen.UPGRADE)
	_check(model.upgrades.choose(model, id), "choose " + id)


func _button(battle: BattleView, id: String) -> RadioButton:
	for control: Control in battle._buttons:
		if control is RadioButton and control.action_id == id:
			return control as RadioButton
	return null


func _click(button: RadioButton) -> void:
	_check(button != null, "requested native button exists")
	if button == null:
		return
	var point: Vector2 = button.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)


func _test_weapon_changes() -> void:
	_game.call("_start_run", {"seed": 88, "tutorial": false})
	var model: RunSimulation = _game.get("simulation")
	model.spawner_enabled = false
	model.release_entities()
	for id: String in ["projectile", "projectile", "pierce", "caliber"]:
		_pick(model, id)
	model.run.scrap = 1000
	_open_market(model)
	var battle: BattleView = _game.get("battle")
	if not model.field_market.is_listed(model, "weapon", "shock_hammer"):
		model.run.fieldMarket.stock.append("weapon:shock_hammer")
	_game.call("_handle_action", "fieldTab:stock")
	var original: Dictionary = model.run.player.duplicate(true)
	var warnings: Array[Dictionary] = model.arsenal.switch_warnings(model, "shock_hammer")
	_check(warnings.size() == 4 and warnings[0].id == "projectile" and int(warnings[0].level) == 2 and warnings.back().id == "buildPath", "warning names and levels match actual build")
	_check(warnings[2].detail.contains("击退加成保留"), "partial effect is not described as completely lost")
	_check(UpgradeRules.weapon_limitation("pierce", _catalog.parameters("weapons", "echo_blade")).contains("剑气穿透加成保留"), "blade wave retains its actual piercing benefit")
	_check(UpgradeRules.weapon_limitation("velocity", _catalog.parameters("weapons", "shock_hammer")).contains("射程加成不生效"), "pure melee does not promise ranged benefits")
	_game.call("_handle_action", "arsenalBuy:shock_hammer")
	_check(model.run.player == original and float(model.run.scrap) == 1000 and not model.run.arsenal.has("shock_hammer"), "opening confirmation never buys or mutates the build")
	await process_frame
	_check(_button(battle, "arsenalCancel").has_focus(), "confirmation defaults to cancel")
	await _snapshot("weapon-warning-720")
	_click(_button(battle, "arsenalCancel"))
	await process_frame
	_check(model.run.fieldMarket.get("pendingWeaponChange", {}).is_empty() and model.screen == GameSession.Screen.FIELD_SHOP, "cancel returns to the paused shop")
	_check(model.run.player.weaponId == "scrap_pistol" and float(model.run.scrap) == 1000, "cancel never buys the weapon")
	_game.call("_handle_action", "arsenalBuy:shock_hammer")
	await process_frame
	_click(_button(battle, "arsenalConfirm"))
	await process_frame
	_check(model.run.player.weaponId == "shock_hammer" and model.run.arsenal.has("shock_hammer"), "native confirm button buys and equips")
	_check(float(model.run.scrap) < 1000 and EconomyRules.earned_scrap(model.run) == 1000, "confirmed change records exactly one purchase")
	_check(int(model.run.upgrades.projectile) == 2 and int(model.run.upgrades.pierce) == 1, "switching keeps earned upgrades")
	_game.call("_handle_action", "arsenalEquip:scrap_pistol")
	_check(model.run.player.weaponId == "scrap_pistol" and WeaponRules.projectile_count(_catalog.parameters("weapons", "scrap_pistol"), model.run.player) == 3, "switching back restores three bullets without buying again")
	_game.call("_handle_action", "arsenalEquip:shock_hammer")
	_game.call("_handle_action", "fieldClose")
	_check(model.screen == GameSession.Screen.FIELD_SHOP and model.run.player.weaponId == "scrap_pistol", "back cancels owned-weapon confirmation without leaving shop")
	for id: String in ["velocity", "blastRadius", "ricochetCoil", "chillAmplifier", "pressureBarrel"]:
		_pick(model, id)
	model.set_screen(GameSession.Screen.FIELD_SHOP)
	_game.call("_handle_action", "arsenalEquip:shock_hammer")
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(2560, 1080)]:
		root.size = dimensions
		await process_frame
		battle.refresh()
		await process_frame
		var data: Dictionary = battle._weapon_confirmation_layout()
		_check(int(data.pages) >= 2, str(dimensions) + " warnings paginate instead of clipping")
		var seen: Dictionary = {}
		for page: int in range(int(data.pages)):
			_game.call("_handle_action", "arsenalWarningPage:" + str(page))
			data = battle._weapon_confirmation_layout()
			for warning: Dictionary in data.warnings:
				seen[warning.id] = true
		_check(seen.size() == model.arsenal.switch_warnings(model, "shock_hammer").size(), "every warning can be read at " + str(dimensions))
		_game.call("_handle_action", "arsenalWarningPage:0")
		for control: Control in battle._buttons:
			_check(root.get_visible_rect().encloses(control.get_global_rect()), "confirmation button stays inside " + str(dimensions))
		await _snapshot("weapon-warning-%dx%d" % [dimensions.x, dimensions.y])
	_game.call("_handle_action", "arsenalCancel")
	_game.call("_handle_action", "fieldClose")


func _test_viewports() -> void:
	var model: RunSimulation = _game.get("simulation")
	var world: WorldView = _game.get("world")
	model.save.settings.screenShake = "off"
	model.release_entities()
	var rejected: Dictionary = model.spawner._spawn_outside_view(model, "warden", 1536, 1536, Rect2(896, 1176, 1280, 720))
	_check(rejected.is_empty() and model.enemies.is_empty() and int(model.run.activeBosses) == 0, "rejected on-screen boss releases its entity and boss count")
	var positions: Array[Vector2] = [Vector2(1536, 1536), Vector2(64, 64), Vector2(3008, 64), Vector2(64, 3008), Vector2(3008, 3008)]
	for dimensions: Vector2i in [Vector2i(960, 540), Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(1280, 1024), Vector2i(3840, 2160)]:
		root.size = dimensions
		await process_frame
		for point: Vector2 in positions:
			model.run.player.x = point.x
			model.run.player.y = point.y
			world.synchronize()
			_check(world.visible_world.size.is_equal_approx(Vector2(1280, 720 / CombatViewRules.FIELD_Y)), "same battlefield at " + str(dimensions))
			var screen_point: Vector2 = world.to_global(point)
			_check(world.screen_to_world(screen_point).is_equal_approx(point), "pointer roundtrip at " + str(dimensions))
			for index: int in range(16):
				var enemy: Dictionary = model.spawner.spawn_at_edge(model, "drifter")
				_check(not enemy.is_empty() and not world.visible_world.grow(float(enemy.radius)).has_point(Vector2(enemy.x, enemy.y)), "spawn remains outside visible combat area at " + str(dimensions))
			model.release_entities()
		model.run.player.x = 1536
		model.run.player.y = 1536
		world.synchronize()
		_check(world.screen_to_world(Vector2.ZERO).is_equal_approx(world.camera_position), "border pointer clamps to battlefield at " + str(dimensions))
		model.save.settings.obliqueView = false
		world.synchronize()
		_check(world.visible_world.size.is_equal_approx(Vector2(1280,720)), "flat view fallback")
		model.save.settings.obliqueView = true
		world.synchronize()
		await _snapshot("battlefield-%dx%d" % [dimensions.x, dimensions.y])
	root.size = Vector2i(1280, 720)
	await process_frame
	world.synchronize()


func _snapshot(name: String) -> void:
	if "--qa-fixes-visual" not in OS.get_cmdline_user_args():
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var image: Image = root.get_texture().get_image()
	_check(image.save_png(_directory.path_join(name + ".png")) == OK, "save visual evidence " + name)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
