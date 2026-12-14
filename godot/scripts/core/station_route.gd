extends RefCounted
## Geometry, actors and navigation share a single set of room bounds.
const SIZE := 3584
const ORIGIN := Vector2(672, 1300)
const CELL := Vector2(1120, 920)
const HALF := Vector2(428, 300)
const ROUTE := [Vector2(0,0), Vector2(1,0), Vector2(2,0), Vector2(2,1), Vector2(1,1), Vector2(0,1)]
const NAMES := ["失压前厅", "货运井", "备用电源", "值班医务室", "隔离仓", "总控室"]
const WAVES := [
	["drifter", "drifter", "crawler", "drifter", "drifter"],
	["runner", "drifter", "spitter", "runner", "crawler", "spitter"],
	["drifter", "drifter", "brute", "runner", "drifter"],
	[],
	["screecher", "brute", "spitter", "runner", "runner", "crawler", "drifter"],
	["iron_colossus", "drifter", "spitter", "drifter"],
]
var index: int = 0
var cleared: bool = false
var progress: float = 0.0
var reward: String = ""
var door: Dictionary = {}
var blocks: Array[Rect2] = []
var variant: int = 0
var vent_time: float = 0
var vent_side: int = 1
const PUMP := Rect2(1770, 1634, 660, 252)
const BRANCH := Rect2(2430, 1690, 392, 140)
const CACHE := Rect2(1360, 1656, 284, 208)
const SERVICE := Rect2(1644, 1708, 126, 104)
const JUNCTION := Vector2(2912, 1760)
enum Pump { UNVISITED, SEALED, OPEN, LOOTED }
var pump: Pump = Pump.UNVISITED
var hatch: Dictionary
var return_gate: Dictionary
var vent_lock: float = 0.0
var valve_armed: bool = true
var valve_reason: String = ""
var vent_burst: float = 0.0
var last_strip: Rect2
var overload: bool = false
var strike := Vector2.ZERO
var strike_left: float = 0
var strike_delay: float = 0
const STRIKE_RADIUS := 74.0
const WARN_TIME := 1.45
var layout_roll: int = 0


func valve() -> Vector2:
	return center(index) + Vector2(-256 if index != 4 else 248, 64 if variant == 0 else -64)


func close_valve(model: RunSimulation, reason: String) -> void:
	valve_reason = reason
	vent_lock = 5.0
	strike_left = 0
	strike_delay = 1.8
	vent_time = 0
	model.push_event("fieldSignalReady", {"reward": 0})


func interrupt(model: RunSimulation, origin: Vector2, radius: float, reason: String) -> void:
	if not vents_active() or valve().distance_to(origin) > radius + 35:
		return
	if model.has_line_of_sight(origin.x, origin.y, valve().x, valve().y):
		close_valve(model, reason)


func _side_room(model: RunSimulation, pos: Vector2) -> void:
	if pump == Pump.UNVISITED and PUMP.grow(-32).has_point(pos):
		pump = Pump.SEALED
		return_gate = wall(Rect2(2430, 1690, 22, 140), "gate")
		model.obstacles.append(return_gate)
		model.rebuild_obstacle_grid()
		model.setup_navigation()
		var elite: Dictionary = model.spawn_enemy("warden", 1860, 1760)
		elite.hp *= 1.25
		elite.maxHp = elite.hp
		for i: int in [-1, 1]:
			model.spawn_enemy("runner" if variant == 0 else "crawler", 2050, 1760 + i * 82)
		model.rebuild_enemy_grid()
	elif pump == Pump.SEALED and model.enemies.is_empty():
		pump = Pump.OPEN
		model.obstacles.erase(return_gate)
		model.obstacles.erase(hatch)
		model.rebuild_obstacle_grid()
		model.setup_navigation()
		model.combat.recall_loot(model, 5000)
		model.push_event("fieldSignalReady", {"reward": 0})
	elif pump == Pump.OPEN and pos.distance_to(CACHE.get_center()) <= 56:
		pump = Pump.LOOTED
		model.relay.add_guard()
		model.relay.add_guard()
		model.run.player.maxHp += 15
		model.run.player.hp = minf(model.run.player.maxHp, model.run.player.hp + 15)
		model.push_event("fieldPurchase", {"id": "reserve", "name": "泵房密藏", "price": 0})


func hot_strip() -> Rect2:
	var pos := center(index)
	if index == 4:
		return Rect2(pos.x - 428, pos.y + vent_side * 82 - 32, 856, 64)
	return Rect2(pos.x + vent_side * 86 - 32, pos.y - 300, 64, 600)


func vents_active() -> bool:
	return not cleared and index in [1, 4, 5] and vent_lock <= 0 and vent_time >= 2.4


static func center(i: int) -> Vector2:
	return ORIGIN + CELL * ROUTE[i]


static func room(i: int) -> Rect2:
	return Rect2(center(i) - HALF, HALF * 2)


static func direction(i: int) -> Vector2:
	return (center(i + 1) - center(i)).normalized()


static func hall(i: int) -> Rect2:
	var half_size := Vector2(132, 90) if i != 2 else Vector2(90, 160)
	return Rect2((center(i) + center(i + 1)) / 2 - half_size, half_size * 2)


static func wall(r: Rect2, kind: String = "wall") -> Dictionary:
	return {"x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y, "kind": kind, "blocksAim": true}


func geometry(seed_value: int) -> Dictionary:
	var walls: Array[Dictionary] = []
	var zones: Array[Dictionary] = []
	var roads: Array[Dictionary] = []
	var floor_space: Array[Rect2] = []
	var xs: Array[float] = [0.0, float(SIZE)]
	var ys: Array[float] = [0.0, float(SIZE)]
	variant = posmod(seed_value, 2)
	layout_roll = posmod(floori(seed_value / 2.0), 3)
	for extra: Rect2 in [PUMP, BRANCH, CACHE, SERVICE]:
		floor_space.append(extra)
		if extra == PUMP or extra == CACHE:
			var tile: Dictionary = wall(extra)
			tile.merge({"label": "", "surface": "ballast"})
			zones.append(tile)
		else:
			roads.append(wall(extra))
	for i: int in range(6):
		floor_space.append(room(i))
		var zone: Dictionary = wall(room(i))
		zone.merge({"surface": "concrete", "label": ""})
		zones.append(zone)
		if i < 5:
			floor_space.append(hall(i))
			roads.append(wall(hall(i)))
		if i in [1, 4, 5]:
			for sign_value: int in [-1, 1]:
				var pos := center(i) + Vector2(sign_value * 145, sign_value * (146 if variant == 0 else -146))
				var pattern: int = (i + layout_roll) % 3
				var half_block := Vector2(52, 35)
				if pattern == 1:
					pos = center(i) + Vector2(188 * sign_value, 114 * sign_value * (1 if variant else -1))
					half_block = Vector2(32, 60)
				elif pattern == 2:
					pos = center(i) + Vector2(96 * sign_value, 165 * sign_value)
					half_block = Vector2(68, 30)
				blocks.append(Rect2(pos - half_block, half_block * 2))
	for rect: Rect2 in floor_space:
		for x: float in [rect.position.x, rect.end.x]:
			if not xs.has(x):
				xs.append(x)
		for y: float in [rect.position.y, rect.end.y]:
			if not ys.has(y):
				ys.append(y)
	xs.sort()
	ys.sort()
	for y: int in range(ys.size() - 1):
		var start: int = -1
		for x: int in range(xs.size()):
			var solid: bool = x < xs.size() - 1
			for rect: Rect2 in floor_space:
				if rect.has_point(Vector2(xs[x], ys[y])):
					solid = false
					break
			if solid and start == -1:
				start = x
			if not solid and start >= 0:
				walls.append(wall(Rect2(xs[start], ys[y], xs[x] - xs[start], ys[y+1] - ys[y])))
				start = -1
	for block: Rect2 in blocks:
		walls.append(wall(block, "column"))
	return {"theme": {}, "id": "underground", "obstacles": walls, "interactives": [], "roads": roads,
		"tracks": [], "scenery": [], "zones": zones, "blocksProjectiles": true}


func _gate(model: RunSimulation, i: int, entrance: bool) -> Dictionary:
	var v := direction(i)
	var size := Vector2(28, 180) if v.x != 0 else Vector2(180, 28)
	var pos := center(i + 1) - v * (HALF + Vector2.ONE * 14) if entrance else center(i) + v * (HALF + Vector2.ONE * 14)
	var gate := wall(Rect2(pos - size / 2, size), "gate")
	model.obstacles.append(gate)
	return gate


func enter(model: RunSimulation) -> void:
	cleared = false
	vent_time = 0
	vent_lock = 0
	vent_burst = 0
	valve_armed = true
	if index == 0:
		hatch = wall(Rect2(1746, 1708, 24, 104), "gate")
		model.obstacles.append(hatch)
	progress = 0
	if index > 0:
		_gate(model, index - 1, true)
	if index < 5:
		door = _gate(model, index, false)
	model.rebuild_obstacle_grid()
	model.setup_navigation()
	var player := Vector2(model.run.player.x, model.run.player.y)
	var positions: Array[Vector2] = []
	for n: int in range(12):
		var pos := center(index) + Vector2.from_angle(TAU * n / 12) * Vector2(315, 217)
		if pos.distance_to(player) > 185:
			positions.append(pos)
	var wave: Array = WAVES[index]
	for n: int in range(wave.size()):
		var at: Vector2 = positions[(floori(n * positions.size() / float(wave.size())) + variant) % positions.size()]
		var enemy: Dictionary = model.spawn_enemy(wave[n], at.x, at.y)
		if enemy.boss:
			model.push_event("boss", model.bosses.spawn_event(model, enemy))
	model.rebuild_enemy_grid()


func tick(model: RunSimulation, delta: float) -> void:
	var player: Dictionary = model.run.player
	var pos := Vector2(player.x, player.y)
	vent_burst = maxf(0, vent_burst - delta)
	if cleared:
		if index == 2:
			_side_room(model, pos)
		if room(index + 1).grow(-36).has_point(pos):
			index += 1
			enter(model)
		return
	if index == 5:
		overload = false
		for enemy: Dictionary in model.enemies:
			if enemy.active and enemy.boss and float(enemy.hp) < float(enemy.maxHp) * 0.55:
				overload = true
		if not overload:
			strike_left = 0
	if index in [1, 4, 5]:
		var dist: float = pos.distance_to(valve())
		if dist > 58:
			valve_armed = true
		if valve_armed and dist < 42 and vent_lock <= 0:
			valve_armed = false
			close_valve(model, "手动关阀")
		vent_lock = maxf(0, vent_lock - delta)
		if vent_lock > 0:
			vent_time = 0
		else:
			vent_time += delta * (1.35 if overload and vent_time < 2.4 else 1.0)
	if overload and vent_lock <= 0:
		strike_delay = maxf(0, strike_delay - delta)
		if strike_left > 0:
			strike_left = maxf(0, strike_left - delta)
			if strike_left == 0:
				strike_delay = 3.8
				model.push_event("weaponImpact", {"kind": "slam", "x": strike.x, "y": strike.y, "radius": STRIKE_RADIUS})
				if pos.distance_to(strike) <= STRIKE_RADIUS:
					model.combat.damage_player(model, 14, strike.x, strike.y, {"sourceType": "巨像过载"})
					if model.screen != GameSession.Screen.RUNNING:
						return
		elif strike_delay == 0 and not vents_active():
			strike = pos
			strike_left = WARN_TIME
	if vent_time >= 3.6:
		vent_burst = 0.45
		last_strip = hot_strip()
		if vents_active() and hot_strip().has_point(pos):
			var origin := hot_strip().get_center()
			model.combat.damage_player(model, 9, origin.x, origin.y, {"sourceType": "蒸汽泄压"})
			if model.screen != GameSession.Screen.RUNNING:
				return
		vent_time = 0
		vent_side *= -1
	if index == 3:
		var offset := pos - center(index)
		if offset.distance_to(Vector2(-130, 0)) < 54:
			player.hp = minf(player.maxHp, player.hp + 45)
			reward = "急救 +45"
		elif offset.distance_to(Vector2(130, 0)) < 54:
			player.damageMultiplier *= 1.22
			reward = "增伤 22%"
		else:
			return
	elif index == 2:
		if pos.distance_to(center(index)) <= 86:
			progress = minf(4.0, progress + delta)
		if progress < 4:
			return
	if not model.enemies.is_empty():
		return
	if index == 5:
		model.finish_run("win")
		return
	cleared = true
	model.obstacles.erase(door)
	model.rebuild_obstacle_grid()
	model.setup_navigation()
	model.combat.recall_loot(model, 5000)
	model.push_event("fieldSignalReady", {"reward": 0})


func goal() -> String:
	if cleared:
		if index == 2:
			match pump:
				Pump.SEALED: return "精英泵房 · 清除守卫"
				Pump.OPEN: return "左侧密藏 · 右侧原路返回"
				Pump.LOOTED: return "已取密藏 · 向右返回岔口"
			return "向下医务室 · 左岔路精英泵房"
		return ["向右穿过闸门", "向右穿过闸门", "向下穿过闸门", "向左穿过闸门", "向左穿过闸门"][index]
	if index == 2 and progress < 4:
		return "站入供电圈 %.1f / 4 秒" % progress
	if index == 3:
		return "走入一个补给圈"
	if strike_left > 0:
		return "过载落击 · 离开红圈 %.1f 秒" % strike_left
	if vents_active():
		return "避开泄压带  %.1f 秒" % (3.6 - vent_time)
	if vent_lock > 0:
		return "%s · 停汽 %.1f 秒" % [valve_reason, vent_lock]
	if overload:
		return "巨像过载 · 踩阀抑制泄压"
	return "击败首领与守卫" if index == 5 else "清除守卫"
