extends SceneTree
## Reproducible route probe. The pilot follows a fixed orbit and never shops. Use --stationary for a control.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var stationary: bool = "--stationary" in OS.get_cmdline_user_args()
	var catalog: GameCatalog = load("res://content/game_catalog.tres") as GameCatalog
	for map_id: String in FieldOperation.SITES:
		for choice: FieldOperation.Cache in [FieldOperation.Cache.SALVAGE, FieldOperation.Cache.SUPPORT]:
			var model := RunSimulation.new(catalog, catalog.default_save.duplicate(true))
			model.start_run({"mapId": map_id, "seed": 727, "tutorial": false, "fieldOperation": true})
			var op: FieldOperation = model.field_operation
			if op.caches.size() != 2:
				push_error("Missing supply routes for " + map_id)
				quit(1)
				return
			var player: Dictionary = model.run.player
			var flow := FlowNavigation.new({"worldSize": model.world_size, "obstacles": model.obstacles}, 64, model.navigation_clearance.medium)
			var goal := Vector2.INF
			var calibrated: float = -1
			var claimed: float = -1
			var contested: float = 0
			for step: int in range(10000):
				if model.screen == GameSession.Screen.UPGRADE:
					if model.run.upgradeOptions.is_empty() or not model.upgrades.choose(model, model.run.upgradeOptions[0].id):
						break
				if model.screen != GameSession.Screen.RUNNING:
					break
				var target: Vector2 = op.caches[choice] if op.offers_available() else op.position
				if goal != target:
					goal = target
					flow.rebuild(goal.x, goal.y)
				if op.offers_available() and calibrated < 0:
					calibrated = model.run.elapsed
				if op.nearby_cache(model) == choice:
					model.interact()
					claimed = model.run.elapsed
					continue
				if op.can_extract(model):
					model.interact()
				var pos := Vector2(player.x, player.y)
				var cell: int = flow.sample_index(pos.x, pos.y)
				var waypoint: Vector2 = goal
				if cell >= 0 and flow.distances[cell] > 0:
					var center := Vector2(cell % flow.columns + 0.5, floori(float(cell) / flow.columns) + 0.5) * flow.cell_size
					waypoint = center + Vector2(flow.direction_x[cell], flow.direction_y[cell]) * flow.cell_size
				var move: Vector2 = pos.direction_to(waypoint) if pos.distance_to(goal) > 6 else Vector2.ZERO
				if not stationary:
					var t: float = model.run.elapsed
					var roaming: bool = t < FieldOperation.SIGNAL_AT or (claimed >= 0 and t < FieldOperation.EXTRACTION_AT - 3)
					if roaming:
						move = Vector2.from_angle(t * 0.65)
					elif goal == op.position and pos.distance_to(goal) < op.radius:
						move = pos.direction_to(goal + Vector2.from_angle(t * 3.5) * (op.radius * 0.7))
				model.set_input({"moveX": move.x, "moveY": move.y})
				model.tick(1.0 / 60)
				model.drain_events()
				if op.contested:
					contested += 1.0 / 60
				if step % 600 == 0:
					await process_frame
			print("ROUTE " + JSON.stringify({"map": map_id, "choice": choice, "calibrated": calibrated,
				"claimed": claimed, "contested": contested, "result": model.run.result, "elapsed": model.run.elapsed,
				"hp": player.hp, "level": player.level, "kills": model.run.kills, "receipt": op.receipt}))
			model.release_entities()
	quit()
