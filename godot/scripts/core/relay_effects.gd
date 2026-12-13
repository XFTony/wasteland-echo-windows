class_name RelayEffects
extends RefCounted
## Secondary damage uses a separate owner so a burst cannot trigger another burst.

var _pending: Array[Dictionary] = []


func tick(model: RunSimulation) -> void:
	var elapsed: float = model.run.elapsed
	for i: int in range(_pending.size() - 1, -1, -1):
		if float(_pending[i].at) <= elapsed:
			var task: Dictionary = _pending.pop_at(i)
			_cast(model, task.key, task.power, task.repeat, task.evolved, task.specialized)


func trigger(model: RunSimulation, key: String, echo: bool) -> void:
	var power: float = float(model.run.player.damageMultiplier) * (1.0 + 0.055 * float(model.run.player.level))
	var evolved: bool = int(model.relay.counts.get(key, 0)) >= RelayRules.EVOLVE_AT
	var specialized: bool = evolved and not RelayRules.evolution_label(key, model.relay.chips).is_empty()
	_cast(model, key, power, false, evolved, specialized)
	if echo:
		_queue(model, key, power * 0.5, 0.8, false, evolved, specialized)


func burst(model: RunSimulation, center: Vector2, stationary: bool) -> void:
	var damage: float = (18 if stationary else 13) * float(model.run.player.damageMultiplier)
	_ring(model, center, 145 if stationary else 92, damage, "82e0fa" if stationary else "ffc377", 0.9 if stationary else 0.0)


func _queue(model: RunSimulation, key: String, power: float, delay: float,
		repeated: bool, evolved: bool, specialized: bool) -> void:
	_pending.append({"key": key, "power": power, "at": float(model.run.elapsed) + delay,
		"repeat": repeated, "evolved": evolved, "specialized": specialized})


func _cast(model: RunSimulation, key: String, power: float, repeated: bool,
		evolved: bool, specialized: bool) -> void:
	var player: Dictionary = model.run.player
	var origin := Vector2(player.x, player.y)
	var color: String = RelayRules.PAIRS[key][4]
	match key:
		"pp", "ep":
			_arc(model, origin, key == "ep", power, color, evolved, specialized)
			if key == "pp" and not repeated:
				_queue(model, key, power, 0.22, true, evolved, false)
		"ee":
			_ring(model, origin, 195, 17 * power, color)
			if not repeated:
				for i: int in range(1, 6 if evolved else 4):
					_queue(model, key, power, i * 0.42, true, evolved, false)
		"mm":
			model.relay.add_guard()
			_ring(model, origin, 240 if evolved else 184, 52 * power, color, 1.2 if evolved else 0.0, 195)
		"mp":
			var cleared: int = 0
			var radius: float = 300.0 if specialized else 240.0
			for shot: Dictionary in model.enemy_shots:
				if shot.active and origin.distance_squared_to(Vector2(shot.x, shot.y)) <= radius * radius:
					model.projectile_pool.release(shot)
					cleared += 1
			if evolved and not specialized and cleared > 0:
				model.relay.add_guard()
			var strength: float = 0.7 if specialized else 1.0
			_ring(model, origin, radius, (34 + 8 * mini(cleared, 8)) * power * strength, color, 0, 145)
		"em":
			var hits: int = _ring(model, origin, 260 if specialized else 205, 28 * power,
				color, 4.0 if specialized else 2.7)
			var heal_targets: int = 4 if specialized else 8 if evolved else 5
			player.hp = minf(player.maxHp, float(player.hp) + mini(hits, heal_targets) * 2)


func _arc(model: RunSimulation, origin: Vector2, chain: bool, power: float,
		color: String, evolved: bool, specialized: bool) -> void:
	var seen: Dictionary = {}
	var point: Vector2 = origin
	var limit: int = (3 if specialized else 7) if chain else (6 if evolved else 4)
	for i: int in range(limit):
		var target: Dictionary = {}
		var best: float = 210 * 210 if chain and i > 0 else 490 * 490
		for enemy: Dictionary in model.enemies:
			if not enemy.active or seen.has(enemy.id):
				continue
			var distance: float = GeometryRules.distance_squared(point.x, point.y, enemy.x, enemy.y)
			if distance < best and model.has_line_of_sight(point.x, point.y, enemy.x, enemy.y):
				target = enemy
				best = distance
		if target.is_empty():
			break
		seen[target.id] = true
		var end := Vector2(target.x, target.y)
		model.push_event("weaponArc", {"fromX": point.x, "fromY": point.y, "x": end.x, "y": end.y, "color": color})
		if chain and evolved and not specialized:
			apply_chill(model, target, 1.6, 0.55)
		_hit(model, target, end - point, (46 if chain else 31) * power, 28)
		if specialized and i == 0 and target.active:
			model.push_event("weaponArc", {"fromX": end.x, "fromY": end.y, "x": point.x, "y": point.y, "color": color})
			_hit(model, target, end - point, 38 * power, 0)
		if chain:
			point = end


func _ring(model: RunSimulation, origin: Vector2, radius: float, damage: float, color: String,
		chill: float = 0, push: float = 22) -> int:
	model.push_event("relayPulse", {"x": origin.x, "y": origin.y, "radius": radius, "color": color})
	var hits: int = 0
	for enemy: Dictionary in model.enemies:
		if not enemy.active:
			continue
		var offset := Vector2(enemy.x, enemy.y) - origin
		if offset.length_squared() > radius * radius or not model.has_line_of_sight(origin.x, origin.y, enemy.x, enemy.y):
			continue
		if chill > 0:
			apply_chill(model, enemy, chill, 0.35)
		_hit(model, enemy, offset, damage, push)
		hits += 1
	return hits


func apply_chill(model: RunSimulation, enemy: Dictionary, seconds: float, factor: float) -> void:
	var boss: bool = enemy.boss
	var now: float = model.run.elapsed
	var until: float = float(enemy.get("chillUntil", 0))
	var slow: float = maxf(0.9, factor) if boss else factor
	enemy["chillUntil"] = maxf(until, now + seconds * (0.5 if boss else 1))
	enemy["chillFactor"] = minf(float(enemy.get("chillFactor", 1)), slow) if until > now else slow


func _hit(model: RunSimulation, enemy: Dictionary, offset: Vector2, damage: float, push: float) -> void:
	model.damage_enemy(enemy, damage, {"owner": "relay", "critical": false, "knockback": push,
		"vx": offset.x, "vy": offset.y})
