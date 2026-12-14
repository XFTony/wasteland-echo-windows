extends SceneTree

var failures: Array[String] = []
var checks: int = 0
var visual: bool = false


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures.append(description)


func snap(label: String) -> void:
	if not visual:
		return
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../output/oblique/screens/")
	DirAccess.make_dir_recursive_absolute(path)
	root.get_texture().get_image().save_png(path + label + ".png")


func _run() -> void:
	visual = "--station-visual" in OS.get_cmdline_user_args()
	root.size = Vector2i(1280,720)
	var game: Node = load("res://scenes/game_root.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	await process_frame
	var session: GameSession = game.get("session")
	var movie: bool = "--route-movie" in OS.get_cmdline_user_args()
	if movie:
		game.set_process(true)
		visual = false
	if not movie:
		test_arsenal(session)
		await test_valves(game, session)
		await test_districts(game, session)
	session.action("start")
	await snap("open")
	session.action("switchMode")
	await snap("brief")
	if visual:
		root.size = Vector2i(960, 540)
		await snap("brief-small")
		root.size = Vector2i(1280, 720)
	if movie:
		for frame: int in range(45):
			await process_frame
	for seed_value: int in [728, 729]:
		if movie and seed_value == 729:
			break
		game.call("_start_run", {"seed": seed_value})
		var model: RunSimulation = game.get("simulation")
		var world: WorldView = game.get("world")
		var route := model.station
		check(route != null and model.run.mapId == "underground", "mode")
		check(is_equal_approx(world.floor_y, CombatViewRules.STATION_Y), "station projection")
		for n: int in range(8):
			var vector := Vector2.from_angle(n * TAU / 8) * 216
			var point: Vector2 = route.center(0) + vector
			check(world.screen_to_world(world.to_global(point)).distance_to(point) < 0.01, "station aim round trip")
			var stick := world.unproject_stick(vector.normalized())
			check((stick * Vector2(1,world.floor_y)).normalized().dot(vector.normalized()) > 0.9999, "stick projection")
		model.relay.automatic = true
		var player: Dictionary = model.run.player
		var captured: Dictionary = {}
		for tick: int in range(10000):
			if model.screen == GameSession.Screen.RELAY:
				model.relay.choose(model, model.relay.options[0])
			if model.screen == GameSession.Screen.UPGRADE:
				model.upgrades.choose(model, model.run.upgradeOptions[0].id)
			if model.screen != GameSession.Screen.RUNNING:
				break
			var at := Vector2(player.x, player.y)
			var dest: Vector2 = route.center(route.index)
			if route.cleared:
				var v: Vector2 = route.direction(route.index)
				var error: float = (dest - at).dot(v.orthogonal())
				dest += v * (1080 if absf(error) < 6 else (at - dest).dot(v))
			elif route.index == 3:
				dest.x += -130 if seed_value == 728 else 130
			elif route.index != 2 and at.distance_to(dest) < 155:
				dest += Vector2.from_angle(model.run.elapsed * 1.7) * 102
			if route.index == 2 and route.cleared and seed_value == 728:
				if route.pump == route.Pump.UNVISITED:
					dest = route.JUNCTION if at.y < 1755 else route.PUMP.get_center()
				elif route.pump == route.Pump.SEALED:
					dest = route.PUMP.get_center() + Vector2.from_angle(model.run.elapsed * 2.3) * 72
				elif route.pump == route.Pump.OPEN:
					dest = Vector2(at.x, 1760) if absf(at.y - 1760) > 4 else route.CACHE.get_center()
				elif at.x < 2908:
					dest = route.JUNCTION
			var move := at.direction_to(dest)
			model.set_input({"moveX": move.x, "moveY": move.y})
			model.tick(1.0/30)
			var events: Array[Dictionary] = model.drain_events()
			if movie:
				world.consume(events)
				world.synchronize()
				game.get("audio").consume(events)
				await process_frame
				if model.screen in [GameSession.Screen.RELAY, GameSession.Screen.UPGRADE]:
					for frame: int in range(16):
						await process_frame
			if visual:
				world.consume(events)
				world.synchronize()
				if route.index == 2 and route.cleared and seed_value == 728:
					if at.distance_to(route.JUNCTION) < 35 and not captured.has("fork"):
						captured["fork"] = true
						await snap("fork")
					if route.pump == route.Pump.SEALED and at.x < 2180 and not captured.has("elite"):
						captured["elite"] = true
						await snap("elite")
					if route.pump == route.Pump.OPEN and at.x < 1630 and not captured.has("cache"):
						captured["cache"] = true
						await snap("cache")
				var key := str(route.index) + ("-clear" if route.cleared else "-fight")
				if route.strike_left > 0 and not captured.has("overload"):
					captured["overload"] = true
					await snap("overload")
				if route.vents_active() and not captured.has("vent") and seed_value == 728:
					captured["vent"] = true
					await snap("vent")
				if route.cleared and route.index == 0 and at.x > 1100 and not captured.has("passage") and seed_value == 728:
					captured["passage"] = true
					await snap("passage")
				if not captured.has(key) and seed_value == 728:
					captured[key] = true
					await snap(key)
			if tick % 300 == 0:
				await process_frame
		print("route ", seed_value, " ", route.index, " ", model.run.result, " ", player.hp, " ", player.x, " ", player.y, " ", model.enemies.size(), " ", model.run.elapsed)
		check(route.pump == (route.Pump.LOOTED if seed_value == 728 else route.Pump.UNVISITED), "optional pump path")
		check(model.relay.draft == 4, "one secondary and three chips")
		check(model.field_operation.phase == FieldOperation.Phase.DISABLED, "no outdoor objective")
		check(model.run.result == "win", "complete route " + str(seed_value))
		check(route.reward == ("急救 +45" if seed_value == 728 else "增伤 22%"), "choice")
		check(not session.save_data.survivalRecords.has("underground"), "record isolation")
		await snap("result")
		if movie:
			for frame: int in range(45):
				await process_frame
	session.action("switchMode")
	game.call("_start_run", {"seed": 728})
	check(game.get("simulation").station == null, "return to open map")
	game.get("audio").shutdown()
	game.queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("GODOT_STATION " + JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func test_arsenal(session: GameSession) -> void:
	for id: String in session.catalog.all("weapons"):
		var sim := RunSimulation.new(session.catalog, session.catalog.default_save.duplicate(true))
		sim.start_run({"station": true, "weaponId": id, "contract": "standard", "seed": 55})
		var p: Dictionary = sim.run.player
		var target: Dictionary = sim.enemies[0]
		target.x = p.x + 85
		target.y = p.y
		p.aimTargetId = target.id
		p.noHitTime = 6
		sim.set_input({"moveX": 1.0})
		sim.run.mechanics.weaponShotCounter = int(RunSimulation.Styles.TRAITS[id][3]) - 1
		sim.fire_weapon(1, 0)
		var events: Array[Dictionary] = sim.drain_events()
		check(events.any(func(event: Dictionary) -> bool: return event.type == "signature" and event.id == id), "special " + id)
		if id == "shock_hammer":
			sim.release_entities()
			sim.station.index = 5
			p.x = sim.station.center(5).x
			p.y = sim.station.center(5).y
			var giant: Dictionary = sim.spawn_enemy("iron_colossus",p.x+215,p.y)
			giant.hp = giant.maxHp * 0.4
			sim.station.tick(sim, 0.03)
			check(sim.station.strike_left > 0, "overload locks a ground target")
			sim.station.close_valve(sim, "测试")
			check(sim.station.strike_left == 0 and sim.station.vent_lock > 0, "valve cancels overload")
		if id == "saw_disc":
			check(sim.projectiles[0].bounces >= 4, "disc bounce")
		if id == "slag_launcher":
			check(sim.projectiles[0].blastRadius > 90, "blast area")
		check(sim.obstacles.has(sim.station.door), "gate initially closed")
		if id == "scrap_pistol":
			var station := sim.station
			station.index = 1
			station.vent_time = 3.55
			var hp: float = p.hp
			p.x = station.valve().x
			p.y = station.valve().y
			station.tick(sim, 0.05)
			check(station.vent_lock > 4 and station.vent_time == 0 and p.hp == hp, "valve interrupts pressure")
			station.index = 0
			p.x = station.center(0).x
			p.y = station.center(0).y
			var start: Vector2 = sim.station.center(0)
			for i: int in range(100):
				sim._move_player(p, 6, 0)
			check(p.x < start.x + RunSimulation.Station.HALF.x, "gate physically blocks player")
			sim.run.elapsed = 310
			sim.relay.check_draft(sim)
			check(sim.screen == GameSession.Screen.RUNNING, "waiting cannot grant room rewards")
			sim.finish_run("retire")
			check(sim.save.bestTime == 0 and not sim.save.has("stationWins"), "retirement cannot farm survival time or wins")
		sim.release_entities()


func test_districts(game: Node, session: GameSession) -> void:
	for id: String in RunSimulation.Styles.DISTRICTS:
		session.save_data.selectedMap = id
		game.call("_start_run", {"seed": 728, "tutorial": false})
		var sim: RunSimulation = game.get("simulation")
		var world: WorldView = game.get("world")
		var enemy: Dictionary = sim.enemies[0]
		enemy.x = sim.run.player.x + 200
		enemy.y = sim.run.player.y
		sim.run.elapsed = 13
		sim.district.update(sim)
		var count: int = sim.district.paths.size()
		check(count > 0 and sim.enemy_shots.is_empty(), "warning " + id)
		world.synchronize()
		await snap(id)
		sim.run.elapsed += 1.01
		sim.district.update(sim)
		check(sim.enemy_shots.size() == count, "telegraph count " + id)
		sim.run.elapsed += 9
		sim.district.update(sim)
		sim.enemy_pool.release(enemy)
		sim.district.update(sim)
		check(sim.district.paths.is_empty(), "defeat cancels warning " + id)
	game.call("_return_to_menu")
	session.save_data.selectedMap = "echo_district"
	await process_frame


func test_valves(game: Node, session: GameSession) -> void:
	session.station = true
	for id: String in ["frost_projector","prism_laser","shock_hammer","slag_launcher"]:
		game.call("_start_run", {"seed": 728, "weaponId": id})
		var sim: RunSimulation = game.get("simulation")
		var world: WorldView = game.get("world")
		var p: Dictionary = sim.run.player
		sim.release_entities()
		sim.station.index = 1
		var v := sim.station.valve()
		p.x = v.x + 86
		p.y = v.y
		sim.station.enter(sim)
		sim.station.vent_time = 2.41
		sim.release_entities()
		sim.rebuild_enemy_grid()
		sim.run.elapsed = 5
		p.lastAimX = -1.0
		p.lastAimY = 0.0
		p.compactFacing = -1.0
		sim.fire_weapon(-1,0)
		for frame: int in range(22):
			sim.run.elapsed += 0.025
			sim.weapons.update(sim,0.025)
			sim.combat.update_projectiles(sim,0.025)
			world.consume(sim.drain_events())
			world.synchronize()
			if visual and frame == (10 if id == "shock_hammer" else 5 if id == "slag_launcher" else 1):
				await snap("fx-" + id)
		if id == "slag_launcher":
			check(sim.run.explosions == 1, "one explosion on valve contact")
		check(sim.station.vent_lock > 0, "remote valve " + id)
		var block: Rect2 = sim.station.blocks[0]
		p.x = block.get_center().x
		p.y = block.position.y - 14
		world.synchronize()
		check(world._pillars[0].modulate.a < 0.5, "occlusion " + id)
		if id == "shock_hammer":
			await snap("occlusion")
	session.station = false
	game.call("_return_to_menu")
	await process_frame
