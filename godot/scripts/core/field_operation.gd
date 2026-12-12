class_name FieldOperation
extends RefCounted
## A map objective and an optional exit for the native endless run.

enum Phase { DISABLED, WAITING, CALIBRATING, READY, EXTRACTING }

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
var _nearby: Array = []


func configure(model: RunSimulation, enabled: bool) -> void:
	phase = Phase.DISABLED
	hold = 0
	contested = false
	extracted = false
	if not enabled or not model.run.endless or not SITES.has(model.run.mapId):
		return
	var site: Dictionary = SITES[model.run.mapId]
	radius = float(site.radius)
	var anchor: Vector2 = _find_site(model, site.offset)
	if anchor == Vector2.INF:
		return
	position = anchor
	title = str(site.name)
	hold_required = float(site.hold)
	reward = int(site.reward)
	phase = Phase.WAITING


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
	if contested:
		return
	hold += delta
	if phase == Phase.CALIBRATING and hold >= hold_required - 0.0001:
		phase = Phase.READY
		hold = 0
		model.run.scrap += reward
		model.push_event("fieldSignalReady", {"reward": reward})
	elif phase == Phase.EXTRACTING and hold >= EXTRACTION_HOLD - 0.0001:
		extracted = true
		model.finish_run("win")


func can_extract(model: RunSimulation) -> bool:
	return phase == Phase.READY and float(model.run.elapsed) >= EXTRACTION_AT and contains_player(model)


func begin_extraction(model: RunSimulation) -> bool:
	if not can_extract(model):
		return false
	phase = Phase.EXTRACTING
	hold = 0
	return true


func contains_player(model: RunSimulation) -> bool:
	var player: Dictionary = model.run.player
	return position.distance_squared_to(Vector2(player.x, player.y)) <= radius * radius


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


func _find_site(model: RunSimulation, offset: Vector2) -> Vector2:
	var nav: FlowNavigation = model.navigations.medium
	var origin := Vector2(model.run.player.x, model.run.player.y)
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
		if not Rect2(Vector2.ONE * radius, Vector2.ONE * (model.world_size - radius * 2)).has_point(point):
			continue
		var occupied: bool = false
		for item: Dictionary in model.interactives:
			if point.distance_squared_to(Vector2(item.x, item.y)) < pow(radius + float(item.radius) + 24, 2):
				occupied = true
				break
		if not occupied:
			best = point
			best_distance = distance
	return best
