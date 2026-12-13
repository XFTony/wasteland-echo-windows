class_name WeaponRelay
extends RefCounted
## A pair can be rebuilt mid-run. Only the active weapon owns the current attack.

const DASH_COST: float = 30.0
const DASH_DURATION: float = 0.2
const DASH_COOLDOWN: float = 1.8
const DASH_SPEED: float = 610.0
const TIMINGS: Array[float] = [8.0, 22.0, 46.0, 82.0]
const RUSH_TIMINGS: Array[float] = [8.0, 15.0, 32.0, 58.0]

var mode: String = "classic"
var enabled: bool = false
var spare: String = ""
var charge: float = 0
var automatic: bool = false
var queued: bool = false
var guards: int = 0
var releases: int = 0
var rerolls: int = 0
var draft: int = 0
var options: Array[String] = []
var chips: Array[String] = []
var stamps: Array[String] = []
var counts: Dictionary = {}
var new_record: bool = false
var dash_until: float = -1
var dash_ready: float = -1
var dash_direction := Vector2.ZERO
var last_skill: String = ""
var effects := RelayEffects.new()
var _random: RandomStream
var _cooldown: float = 0
var _hit_cooldown: float = 0
var _burst_cooldown: float = 0
var _still: float = 0
var _window: float = 0
var _mechanics: Dictionary = {}
var _last_swap: float = -10
var _issued_at: float = INF
var _shown_full_hint: bool = false
var _full_hint_until: float = 0.0
var _auto_queue: bool = false
var _hold_automatic: bool = false
var _cancel_hint_until: float = 0.0


func configure(model: RunSimulation, contract: String) -> void:
	mode = contract if model.run.endless and contract in RelayRules.MODES else "classic"
	enabled = mode != "classic"
	if not enabled:
		return
	_random = RandomStream.new(int(model.run.seed) ^ 0x4AC09D)
	rerolls = RelayRules.rerolls(model.save)
	if mode == "blood":
		var player: Dictionary = model.run.player
		player.maxHp = maxf(1, roundf(float(player.maxHp) * 0.65))
		player.hp = player.maxHp


func key(model: RunSimulation) -> String:
	return RelayRules.pair(model.run.player.weaponId, spare) if not spare.is_empty() else ""


func next_time() -> float:
	if draft >= TIMINGS.size():
		return INF
	return RUSH_TIMINGS[draft] if mode == "rush" else TIMINGS[draft]


func tick(model: RunSimulation, delta: float) -> void:
	if not enabled:
		return
	_cooldown = maxf(0, _cooldown - delta)
	_hit_cooldown = maxf(0, _hit_cooldown - delta)
	_burst_cooldown = maxf(0, _burst_cooldown - delta)
	_window = maxf(0, _window - delta)
	var run: Dictionary = model.run
	var player: Dictionary = run.player
	var moving: bool = Vector2(run.input.moveX, run.input.moveY).length_squared() > 0.04
	if not spare.is_empty():
		charge = minf(100, charge + delta * (14 if moving and "sprint" in chips else 7))
		if not _shown_full_hint and float(run.elapsed) >= _issued_at + 3 and charge >= 100:
			_shown_full_hint = true
			_full_hint_until = float(run.elapsed) + 4
		if charge < 100:
			_hold_automatic = false
		if automatic and not _hold_automatic and charge >= 100 and not queued and run.placement == null:
			_auto_queue = not model.nearest_enemy(player.x, player.y, 245).is_empty()
			queued = _auto_queue
		if queued and run.attack == null and _cooldown <= 0 and run.placement == null:
			_swap(model)
	effects.tick(model)
	if "static" in chips:
		_still = 0 if moving else _still + delta
		if _still >= 1.5:
			_still = 0
			effects.burst(model, Vector2(player.x, player.y), true)


func check_draft(model: RunSimulation) -> void:
	if not enabled or not model.can_show_draft():
		return
	if model.station != null:
		var awards: Array[int] = [0, 1, 2, 4]
		if draft >= awards.size() or model.station.index < awards[draft]:
			return
		if model.station.index == awards[draft] and not model.station.cleared:
			return
	elif float(model.run.elapsed) < next_time():
		return
	if model.run.placement != null:
		return
	options = _draw(model, [])
	if options.is_empty():
		draft += 1
		return
	model.set_screen(GameSession.Screen.RELAY)
	model.push_event("relayDraft")


func _draw(model: RunSimulation, previous: Array[String]) -> Array[String]:
	var choices: Array[String] = []
	if draft == 0:
		for path: String in BuildPaths.PATHS:
			var pool: Array[String] = []
			for id: String in BuildPaths.PATHS[path].weapons:
				if id not in model.run.arsenal and id not in previous and model.catalog.find("weapons", id) != null:
					pool.append(id)
			if not pool.is_empty():
				choices.append(pool[_random.range_int(0, pool.size() - 1)])
	else:
		var pool: Array[String] = []
		for id: String in RelayRules.CHIPS:
			if id not in chips and id not in previous:
				pool.append(id)
		while choices.size() < 3 and not pool.is_empty():
			choices.append(pool.pop_at(_random.range_int(0, pool.size() - 1)))
	return choices


func reroll(model: RunSimulation) -> void:
	if model.screen != GameSession.Screen.RELAY or rerolls <= 0:
		return
	var replacement: Array[String] = _draw(model, options)
	if replacement.size() < options.size():
		return
	rerolls -= 1
	options = replacement


func choose(model: RunSimulation, id: String) -> bool:
	if model.screen != GameSession.Screen.RELAY or id not in options:
		return false
	var player: Dictionary = model.run.player
	if draft == 0:
		if model.run.arsenal.has(id):
			return false
		model.run.arsenal[id] = {"tier": 1, "calibration": 0, "investment": 0}
		model.field_market.remove_offer(model, "weapon", id)
		spare = id
		charge = 100
		if is_inf(_issued_at):
			_issued_at = model.run.elapsed
	else:
		chips.append(id)
		match id:
			"glass":
				player.maxHp = maxf(1, roundf(float(player.maxHp) * 0.8))
				player.hp = clampf(float(player.hp) * 0.8, 1, player.maxHp)
				player.damageMultiplier *= 1.35
			"reserve":
				charge = 100
	draft += 1
	options.clear()
	model.push_event("relayChosen", {"id": id})
	model.set_screen(GameSession.Screen.RUNNING)
	return true


func energy_hint(elapsed: float) -> String:
	if elapsed < _issued_at + 3 and is_finite(_issued_at):
		return "dash"
	return "full" if elapsed < _full_hint_until else ""


func queue_status(elapsed: float) -> String:
	if queued:
		return "等待收招"
	if elapsed < _cancel_hint_until:
		return "已取消换装"
	if automatic and _hold_automatic:
		return "本次手动触发"
	return ""


func toggle_automatic(model: RunSimulation) -> void:
	automatic = not automatic
	_hold_automatic = false
	if not automatic and _auto_queue:
		_cancel_swap(float(model.run.elapsed))


func dash(model: RunSimulation) -> bool:
	if model.screen != GameSession.Screen.RUNNING or spare.is_empty() or model.run.placement != null:
		return false
	var run: Dictionary = model.run
	if charge < DASH_COST or float(run.elapsed) < dash_ready:
		return false
	var direction := Vector2(run.input.moveX, run.input.moveY)
	if direction.length_squared() < 0.04:
		direction = Vector2(run.player.lastAimX, run.player.lastAimY)
	dash_direction = direction.normalized() if not direction.is_zero_approx() else Vector2.RIGHT
	dash_until = float(run.elapsed) + DASH_DURATION
	dash_ready = float(run.elapsed) + DASH_COOLDOWN
	if queued:
		_cancel_swap(float(run.elapsed))
	charge -= DASH_COST
	model.push_event("relayDash")
	return true


func request_swap(model: RunSimulation) -> void:
	if model.screen != GameSession.Screen.RUNNING or spare.is_empty() or model.run.placement != null:
		return
	if queued:
		_cancel_swap(float(model.run.elapsed))
		_hold_automatic = true
		return
	if _cooldown > 0.25:
		return
	queued = true
	_cancel_hint_until = 0
	if model.run.attack == null and _cooldown <= 0:
		_swap(model)


func _cancel_swap(elapsed: float) -> void:
	queued = false
	_auto_queue = false
	_cancel_hint_until = elapsed + 1.6


func _swap(model: RunSimulation) -> void:
	queued = false
	_auto_queue = false
	_hold_automatic = false
	if not model.run.arsenal.has(spare):
		spare = ""
		return
	var combo: String = key(model)
	model.arsenal.activate(model, spare)
	_cooldown = 0.85
	if charge < 100:
		return
	_last_swap = model.run.elapsed
	charge = 25 if "reserve" in chips else 0
	_window = 3
	releases += 1
	last_skill = combo
	counts[combo] = int(counts.get(combo, 0)) + 1
	if int(counts[combo]) == RelayRules.EVOLVE_AT:
		model.push_event("relayEvolved", {"combo": combo, "variant": RelayRules.evolution_label(combo, chips)})
	if int(counts[combo]) == RelayRules.STAMP_AT and combo not in RelayRules.stamps(model.save):
		stamps.append(combo)
	if "guard" in chips:
		add_guard()
	effects.trigger(model, combo, "echo" in chips)
	model.push_event("relaySkill", {"combo": combo})
	if "scavenge" in chips:
		model.combat.recall_loot(model, 300)
		model.check_level_up()


func just_released(model: RunSimulation) -> bool:
	return _window > 0 and float(model.run.elapsed) - _last_swap < 1.4 and last_skill == key(model)


func on_equip(model: RunSimulation, id: String) -> void:
	var run: Dictionary = model.run
	var old: String = run.player.weaponId
	if not enabled:
		run.mechanics = MechanicSystem.create_state()
		return
	# Keep global perk cooldowns. Shot counters, heat and last shot belong to the weapon.
	if run.arsenal.has(old):
		_mechanics[old] = {"shots": run.mechanics.weaponShotCounter, "heat": run.mechanics.heat,
			"last": run.mechanics.lastShotAt, "stored": run.elapsed}
		spare = old
	elif spare == id:
		spare = ""
	var data: Dictionary = _mechanics.get(id, {})
	run.mechanics.weaponShotCounter = int(data.get("shots", 0))
	run.mechanics.lastShotAt = float(data.get("last", -999))
	run.mechanics.heat = maxf(0, float(data.get("heat", 0)) - (float(run.elapsed) - float(data.get("stored", run.elapsed))) * 3.5)
	queued = false
	_auto_queue = false
	_hold_automatic = false
	_cancel_hint_until = 0
	if not spare.is_empty() and is_inf(_issued_at):
		_issued_at = run.elapsed


func on_sale(model: RunSimulation, id: String) -> void:
	_mechanics.erase(id)
	if spare == id:
		queued = false
		_auto_queue = false
		_hold_automatic = false
		spare = available_spare(model, model.run.player.weaponId, id)


func available_spare(model: RunSimulation, active: String, excluded: String) -> String:
	for other: String in model.run.arsenal:
		if other != active and other != excluded:
			return other
	return ""


func add_guard() -> void:
	guards = mini(2, guards + 1)


func interval_factor() -> float:
	return (1.15 if "lock" in chips else 1.0) * (0.7 if _window > 0 and "haste" in chips else 1.0)


func on_hit(model: RunSimulation, enemy: Dictionary) -> void:
	if not enabled:
		return
	if "cool" in chips:
		effects.apply_chill(model, enemy, 0.8, 0.68)
	if _hit_cooldown <= 0 and not spare.is_empty():
		_hit_cooldown = 0.22
		charge = minf(100, charge + (9 if "lock" in chips else 3))


func on_kill(model: RunSimulation, enemy: Dictionary, owner: String) -> void:
	if not enabled:
		return
	var player: Dictionary = model.run.player
	if mode == "blood" and int(model.run.kills) % 5 == 0:
		player.hp = minf(player.maxHp, float(player.hp) + 3)
	if _window > 0 and "repair" in chips:
		player.hp = minf(player.maxHp, float(player.hp) + 2)
	if owner in ["player", "melee"]:
		charge = minf(100, charge + 2)
		if "blast" in chips and _burst_cooldown <= 0:
			_burst_cooldown = 0.45
			effects.burst(model, Vector2(enemy.x, enemy.y), false)


func settle(model: RunSimulation) -> void:
	if not enabled:
		return
	var save: Dictionary = model.save
	var collected: Array[String] = RelayRules.stamps(save)
	collected.append_array(stamps)
	save["relayStamps"] = collected
	if model.station != null:
		return
	var map_id: String = model.run.mapId
	var seconds: int = floori(float(model.run.elapsed))
	new_record = seconds > RelayRules.record(save, map_id, mode)
	if new_record:
		if not save.get("relayRecords") is Dictionary:
			save["relayRecords"] = {}
		save.relayRecords[map_id + "/" + mode] = seconds
