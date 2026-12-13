class_name FieldOperation
extends RefCounted
## A map objective and an optional exit for the native endless run.

enum Phase { DISABLED, WAITING, CALIBRATING, READY, EXTRACTING }
enum Cache { NONE, SALVAGE, SUPPORT }

const CACHE_RADIUS: float = 58.0
const BONUS_XP: int = 8
const SPARE_SCRAP: int = 8
const HEAL_RATIO: float = 0.25
const CLEAR_BONUS: float = 1.0
const SIGNAL_AT: float = 42.0
const EXTRACTION_AT: float = 150.0
const EXTRACTION_HOLD: float = 3.0
const SITES: Dictionary = {
	"echo_district": {"name": "旧城转发器", "offset": Vector2(-455, 270), "radius": 86.0, "hold": 9.0, "reward": 12},
	"freight_nexus": {"name": "轨道调度信标", "offset": Vector2(435, -180), "radius": 78.0, "hold": 10.0, "reward": 15},
	"red_basin": {"name": "风暴观测塔", "offset": Vector2(340, 450), "radius": 96.0, "hold": 12.0, "reward": 18},
}

var phase: Phase = Phase.DISABLED
var position: Vector2 = Vector2.ZERO
var title: String = ""
var radius: float = 0.0
var hold_required: float = 0.0
var reward: int = 0
var hold: float = 0.0
var contested: bool = false
var extracted: bool = false
var caches: Dictionary[Cache, Vector2] = {}
var calibrated_at: float = 0
var claimed: Cache = Cache.NONE
var receipt: String = ""
var _nearby: Array = []
var _route: FlowNavigation


func configure(model: RunSimulation, enabled: bool) -> void:
	phase = Phase.DISABLED
	hold = 0
	contested = false
	extracted = false
	calibrated_at = 0
	caches.clear()
	claimed = Cache.NONE
	receipt = ""
	_route = null
	if not enabled or not model.run.endless or not SITES.has(model.run.mapId):
		return
	var site: Dictionary = SITES[model.run.mapId]
	radius = float(site.radius)
	var origin := Vector2(model.run.player.x, model.run.player.y)
	var anchor: Vector2 = _find_site(model, origin, site.offset, radius)
	if anchor == Vector2.INF:
		return
	position = anchor
	_route = FlowNavigation.new({"worldSize": model.world_size, "obstacles": model.obstacles},
		64, float(model.run.player.radius) + 3)
	_route.rebuild(anchor.x, anchor.y)
	title = str(site.name)
	hold_required = float(site.hold)
	reward = int(site.reward)
	# Both routes share the beacon's reachable component without advancing combat RNG.
	var side: Vector2 = Vector2(site.offset).normalized().orthogonal() * 410
	var salvage: Vector2 = _find_site(model, anchor, side, CACHE_RADIUS)
	var support: Vector2 = _find_site(model, anchor, -side, CACHE_RADIUS, salvage)
	if salvage != Vector2.INF and support != Vector2.INF:
		caches[Cache.SALVAGE] = salvage
		caches[Cache.SUPPORT] = support
	phase = Phase.WAITING


func on_enemy_defeated(model: RunSimulation, enemy: Dictionary) -> void:
	if phase != Phase.CALIBRATING or not contains_player(model):
		return
	if position.distance_squared_to(Vector2(enemy.x, enemy.y)) <= radius * radius:
		hold = minf(hold_required, hold + CLEAR_BONUS)


func update(model: RunSimulation, delta: float) -> void:
	if phase in [Phase.DISABLED, Phase.READY] or extracted:
		return
	if phase == Phase.WAITING:
		if float(model.run.elapsed) < SIGNAL_AT:
			return
		phase = Phase.CALIBRATING
		model.push_event("fieldSignal", {"name": title})
	if not contains_player(model):
		contested = false
		if phase == Phase.EXTRACTING:
			phase = Phase.READY
			hold = 0
		else:
			hold = maxf(0, hold - delta * 0.65)
		return
	contested = _has_enemy(model)
	if not contested:
		hold += delta
	if phase == Phase.CALIBRATING and hold >= hold_required - 0.0001:
		phase = Phase.READY
		contested = false
		hold = 0
		calibrated_at = model.run.elapsed
		model.run.scrap += reward
		model.push_event("fieldSignalReady", {"reward": reward})
	elif phase == Phase.EXTRACTING and not contested and hold >= EXTRACTION_HOLD - 0.0001:
		extracted = true
		model.finish_run("win")


func offers_available() -> bool:
	return phase == Phase.READY and claimed == Cache.NONE and not caches.is_empty()


func nearby_cache(model: RunSimulation) -> Cache:
	if offers_available():
		var player: Dictionary = model.run.player
		for kind: Cache in caches:
			if caches[kind].distance_squared_to(Vector2(player.x, player.y)) <= CACHE_RADIUS * CACHE_RADIUS:
				return kind
	return Cache.NONE


func salvage_preview(model: RunSimulation) -> Vector2i:
	var xp: float = BONUS_XP
	var scrap: float = 0
	for item: Dictionary in model.pickups:
		if item.active and item.type == "xp":
			xp += float(item.value)
		elif item.active and item.type == "scrap":
			scrap += float(item.value)
	return Vector2i(floori(xp), floori(scrap))


func support_heal(model: RunSimulation) -> float:
	var player: Dictionary = model.run.player
	return clampf(float(player.maxHp) - float(player.hp), 0, float(player.maxHp) * HEAL_RATIO)


func claim(model: RunSimulation) -> void:
	var kind: Cache = nearby_cache(model)
	if model.screen != GameSession.Screen.RUNNING or kind == Cache.NONE:
		return
	claimed = kind
	var player: Dictionary = model.run.player
	if kind == Cache.SALVAGE:
		var gain: Vector2i = salvage_preview(model)
		player.xp += BONUS_XP
		model.combat.recall_loot(model)
		receipt = "回收 · +%d 经验 / +%d 币" % [gain.x, gain.y]
		model.check_level_up()
	else:
		var healing: float = support_heal(model)
		player.hp += healing
		var kit: bool = model.structures.grant_kit(model)
		if not kit:
			model.run.scrap += SPARE_SCRAP
		receipt = "支援 · +%d 生命 / %s" % [ceili(healing), "塔台 +1" if kit else "+%d 币" % SPARE_SCRAP]
	model.push_event("fieldSupply", {"choice": kind, "receipt": receipt})


func blocks_placement(point: Vector2) -> bool:
	if phase == Phase.DISABLED:
		return false
	if point.distance_squared_to(position) < 54 * 54:
		return true
	if claimed == Cache.NONE:
		for location: Vector2 in caches.values():
			if location.distance_squared_to(point) < 54 * 54:
				return true
	return false


func can_extract(model: RunSimulation) -> bool:
	return phase == Phase.READY and float(model.run.elapsed) >= EXTRACTION_AT and contains_player(model)


func extraction_brief(model: RunSimulation) -> Dictionary:
	if phase != Phase.READY or float(model.run.elapsed) < EXTRACTION_AT:
		return {}
	var run: Dictionary = model.run
	var mode: Dictionary = model.catalog.parameters("modes", run.modeId)
	var payout: Dictionary = EconomyRules.payout(run, {}, mode, "win")
	return {"copper": payout.copper, "bossActive": int(run.activeBosses) > 0,
		"bossSeconds": maxi(0, ceili(float(run.nextEndlessBossAt) - float(run.elapsed)))}


func begin_extraction(model: RunSimulation) -> bool:
	if not can_extract(model):
		return false
	phase = Phase.EXTRACTING
	hold = 0
	return true


func contains_player(model: RunSimulation) -> bool:
	var player: Dictionary = model.run.player
	return position.distance_squared_to(Vector2(player.x, player.y)) <= radius * radius


func route_waypoint(model: RunSimulation) -> Vector2:
	var player: Dictionary = model.run.player
	var from := Vector2(player.x, player.y)
	var offset: Vector2 = position - from
	if (_route == null or contains_player(model) or is_inf(GeometryRules.first_obstacle_time(
			model.obstacles, from.x, from.y, offset.x, offset.y, player.radius, GeometryRules.InteractiveMode.ALL))):
		return position
	var index: int = _route.sample_index(from.x, from.y)
	if index < 0 or _route.distances[index] <= 0:
		return position
	index += _route.direction_x[index] + _route.direction_y[index] * _route.columns
	return Vector2(index % _route.columns + 0.5, floori(float(index) / _route.columns) + 0.5) * _route.cell_size


func progress() -> float:
	if phase == Phase.READY:
		return 1.0
	if phase == Phase.EXTRACTING:
		return clampf(hold / EXTRACTION_HOLD, 0, 1)
	return clampf(hold / maxf(1, hold_required), 0, 1)


func marker_visible() -> bool:
	return phase in [Phase.CALIBRATING, Phase.READY, Phase.EXTRACTING]


func _has_enemy(model: RunSimulation) -> bool:
	model.enemy_grid.query_circle(position.x, position.y, radius, _nearby)
	for enemy: Dictionary in _nearby:
		if enemy.active and float(enemy.hp) > 0 and position.distance_squared_to(Vector2(enemy.x, enemy.y)) <= radius * radius:
			_nearby.clear()
			return true
	_nearby.clear()
	return false


func _find_site(model: RunSimulation, origin: Vector2, offset: Vector2, clearance: float,
		other: Vector2 = Vector2.INF) -> Vector2:
	var nav: FlowNavigation = model.navigations.medium
	var desired: Vector2 = origin + offset
	var best: Vector2 = Vector2.INF
	var best_distance: float = INF
	for index: int in range(nav.distances.size()):
		if nav.distances[index] < 4:
			continue
		var point := Vector2(index % nav.columns + 0.5, floori(float(index) / nav.columns) + 0.5) * nav.cell_size
		var distance: float = point.distance_squared_to(desired)
		if distance >= best_distance or point.distance_squared_to(origin) < 300 * 300:
			continue
		if other != Vector2.INF and point.distance_squared_to(other) < 400 * 400:
			continue
		if not Rect2(Vector2.ONE * clearance, Vector2.ONE * (model.world_size - clearance * 2)).has_point(point):
			continue
		var occupied: bool = false
		for item: Dictionary in model.interactives:
			if point.distance_squared_to(Vector2(item.x, item.y)) < pow(clearance + float(item.radius) + 24, 2):
				occupied = true
				break
		if not occupied:
			best = point
			best_distance = distance
	return best
