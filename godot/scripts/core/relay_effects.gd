class_name RelayEffects
extends RefCounted
## Secondary damage uses a separate owner so a burst cannot trigger another burst.

var _pending: Array[Dictionary] = []


func tick(model: RunSimulation) -> void:
	var elapsed: float = model.run.elapsed
	for i: int in range(_pending.size() - 1, -1, -1):
		if float(_pending[i].at) <= elapsed:
			var task: Dictionary = _pending.pop_at(i)
			_cast(model, task.key, task.power, task.repeat)


func trigger(model: RunSimulation, key: String, echo: bool) -> void:
	var power: float = float(model.run.player.damageMultiplier) * (1.0 + 0.055 * float(model.run.player.level))
	_cast(model, key, power, false)
	if echo:
		_queue(model, key, power * 0.5, 0.8, false)


func burst(model: RunSimulation, center: Vector2, stationary: bool) -> void:
	var damage: float = (18 if stationary else 13) * float(model.run.player.damageMultiplier)
	_ring(model, center, 145 if stationary else 92, damage, "82e0fa" if stationary else "ffc377", 0.9 if stationary else 0.0)


func _queue(model: RunSimulation, key: String, power: float, delay: float, repeated: bool) -> void:
	_pending.append({"key": key, "power": power, "at": float(model.run.elapsed) + delay, "repeat": repeated})


func _cast(model: RunSimulation, key: String, power: float, repeated: bool) -> void:
	var player: Dictionary = model.run.player
	var origin := Vector2(player.x, player.y)
	var color: String = RelayRules.PAIRS[key][4]
	var evolved: bool = int(model.relay.counts.get(key, 0)) >= RelayRules.EVOLVE_AT
	match key:
		"pp", "ep":
			_arc(model, origin, key == "ep", power, color, evolved)
			if key == "pp" and not repeated:
				_queue(model, key, power, 0.22, true)
		"ee":
			_ring(model, origin, 195, 17 * power, color)
			if not repeated:
				for i: int in range(1, 6 if evolved else 4):
					_queue(model, key, power, i * 0.42, true)
		"mm":
			model.relay.add_guard()
			_ring(model, origin, 240 if evolved else 184, 52 * power, color, 1.2 if evolved else 0.0, 195)
		"mp":
			var cleared: int = 0
			for shot: Dictionary in model.enemy_shots:
				if shot.active and origin.distance_squared_to(Vector2(shot.x, shot.y)) <= 240 * 240:
					model.projectile_pool.release(shot)
					cleared += 1
			if evolved and cleared > 0:
				model.relay.add_guard()
			_ring(model, origin, 240, (34 + 8 * mini(cleared, 8)) * power, color, 0, 145)
		"em":
			var hits: int = _ring(model, origin, 205, 28 * power, color, 2.7)
			player.hp = minf(player.maxHp, float(player.hp) + mini(hits, 8 if evolved else 5) * 2)


func _arc(model: RunSimulation, origin: Vector2, chain: bool, power: float, color: String, evolved: bool) -> void:
	var seen: Dictionary = {}
	var point: Vector2 = origin
	for i: int in range(7 if chain else 6 if evolved else 4):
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
		if chain and evolved:
			apply_chill(model, target, 1.6, 0.55)
		_hit(model, target, end - point, (46 if chain else 31) * power, 28)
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
