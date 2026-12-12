extends SceneTree
## Paired runs, same route and upgrade policy. This is a diagnostic, not a player win rate.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var catalog: GameCatalog = load("res://content/game_catalog.tres") as GameCatalog
	for map_id: String in FieldOperation.SITES:
		for seed_value: int in [727, 913, 728, 729]:
			for mode: String in ["classic", "standard"]:
				var model := RunSimulation.new(catalog, catalog.default_save.duplicate(true))
				model.start_run({"mapId": map_id, "seed": seed_value, "contract": mode, "fieldOperation": true, "tutorial": false})
				model.relay.automatic = true
				for step: int in range(7200):
					if model.screen == GameSession.Screen.RELAY:
						var choice: int = (seed_value + model.relay.draft) % model.relay.options.size()
						model.relay.choose(model, model.relay.options[choice])
					if model.screen == GameSession.Screen.UPGRADE:
						model.upgrades.choose(model, model.run.upgradeOptions[0].id)
					if model.screen != GameSession.Screen.RUNNING:
						break
					var angle: float = float(model.run.elapsed) * 0.65
					model.set_input({"moveX": cos(angle), "moveY": sin(angle)})
					model.tick(1.0 / 60)
					model.drain_events()
					if step % 600 == 0:
						await process_frame
				print("TRIAL " + JSON.stringify({"map": map_id, "seed": seed_value, "mode": mode,
					"time": snappedf(model.run.elapsed, 0.01), "kills": model.run.kills, "level": model.run.player.level,
					"chips": model.relay.chips, "releases": model.relay.releases, "pair": model.relay.last_skill,
					"outcome": model.run.result}))
				model.release_entities()
	quit()
