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
	_test_pool()
	_test_mastery()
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
	model.run.elapsed = FieldOperation.EXTRACTION_AT
	_advance(model, 0.5)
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
	_advance(model, FieldOperation.EXTRACTION_HOLD + 0.05)
	_check(model.screen == GameSession.Screen.RESULT_WIN and operation.extracted and int(model.save.wins) == 1
		and model.save.runHistory.size() == 1 and int(model.run.payout.gold) == 0,
		map_id + " extraction records one victory using endless settlement")
	model.finish_run("win")
	_check(model.save.runHistory.size() == 1, map_id + " settlement is idempotent")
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


func _test_visual() -> void:
	root.size = Vector2i(1280, 720)
	var scene: PackedScene = load("res://scenes/game_root.tscn") as PackedScene
	var game: Node = scene.instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	game.call("_start_run", {"seed": 148, "tutorial": false})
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
	var action: RadioButton = battle._market_action
	_check(action.visible, "the live HUD offers the extraction hit target")
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = action.get_global_rect().get_center()
		event.global_position = event.position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame
	_check(operation.phase == FieldOperation.Phase.EXTRACTING, "the native HUD invokes extraction")
	_advance(model, FieldOperation.EXTRACTION_HOLD + 0.1)
	await _capture("signal-settlement-540")
	var audio: NativeAudio = game.get("audio")
	audio.shutdown()
	game.queue_free()
	await process_frame
	await create_timer(0.22).timeout


func _place_player(model: RunSimulation, at: Vector2) -> void:
	model.run.player.x = at.x
	model.run.player.y = at.y


func _advance(model: RunSimulation, seconds: float) -> void:
	for index: int in range(ceili(seconds / 0.05)):
		model.tick(0.05)


func _capture(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var directory: String = ProjectSettings.globalize_path("res://../output/field-operations/screenshots")
	DirAccess.make_dir_recursive_absolute(directory)
	_check(root.get_texture().get_image().save_png(directory.path_join(name + ".png")) == OK, "saved " + name)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
