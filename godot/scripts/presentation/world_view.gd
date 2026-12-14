class_name WorldView
extends Node2D
## The scene owns presentation; all hit tests remain in the fixed-step simulation.

const StationPaint = preload("res://scripts/presentation/station_paint.gd")
const Story = preload("res://scripts/presentation/field_story.gd")

signal footfall(surface: String)

var _prints: Array[Dictionary] = []
var _last_print: float = -INF

const DrawLayer = preload("res://scripts/presentation/world_draw_layer.gd")
const SIGNAL_ART: Texture2D = preload("res://assets/world/props/field-signal.png")

var map_scene: MapScene
var camera_position: Vector2 = Vector2.ZERO
var zoom: float = 1.0
var floor_y: float = 1.0
var elevation: float = 0.0
var visible_world: Rect2
var battle_screen: Rect2
var _model: RunSimulation
var _assets: AssetStore
var _player: CharacterVisual
var _enemy_states: Dictionary = {}
var _last_shot: Dictionary = {}
var _effects: Array[Dictionary] = []
var _shells: Array[Dictionary] = []
var _pending_shells: Array[Dictionary] = []
var _ground_layer: Node2D
var _foreground_layer: Node2D
var _canvas: CanvasItem
var _camera_kick: float = 0.0
var _recoil_aim: Vector2 = Vector2.RIGHT
var _frame: int = 0
var _fonts := UiFonts.new()
var _previous_elapsed: float = 0.0
var _viewport_size: Vector2 = Vector2.ZERO
var _letterbox: Node2D
var _depth_root: Node2D
var _signal_sprite: Sprite2D
var _cache_sprites: Dictionary[FieldOperation.Cache, Sprite2D] = {}
var _pillars: Array[Node2D] = []
var _prop_visuals: Array[MapPropVisual] = []
var _occlusion_enemies: Array[Dictionary] = []
var _enemy_visuals: Dictionary = {}
var _enemy_visual_pool: Array[DepthActor] = []
var _structure_visuals: Dictionary = {}
var _interactive_visuals: Dictionary = {}
var _using_gamepad: bool = false
var impacts := CombatImpacts.new()


func _field_sprite(label: String, art: Texture2D) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = label
	sprite.texture = art
	sprite.offset = Vector2(0, -art.get_height() / 2.0)
	sprite.scale = Vector2.ONE * 2
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.hide()
	_depth_root.add_child(sprite)
	return sprite


func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouseMotion or event is InputEventMouseButton:
		_using_gamepad = false
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.2:
		_using_gamepad = bool(_model.save.settings.gamepadEnabled) if _model != null else false


func configure(model: RunSimulation, assets: AssetStore, scene: MapScene) -> void:
	_model = model
	_assets = assets
	impacts.configure(model)
	map_scene = scene
	map_scene.z_index = -20
	add_child(map_scene)
	var obstacle_layer: Node2D = map_scene.get_node_or_null("Obstacles") as Node2D
	if obstacle_layer != null:
		obstacle_layer.z_index = 10
	_depth_root = Node2D.new()
	_depth_root.name = "DepthSortedActorsAndProps"
	_depth_root.y_sort_enabled = true
	add_child(_depth_root)
	_signal_sprite = _field_sprite("FieldSignal", SIGNAL_ART)
	for kind: FieldOperation.Cache in RadioPaint.CACHE_ART:
		_cache_sprites[kind] = _field_sprite("Supply%d" % kind, RadioPaint.CACHE_ART[kind])
	if map_scene.art_profile != null and obstacle_layer != null:
		for child: Node in obstacle_layer.get_children():
			if child is MapObstacle:
				var prop := MapPropVisual.new()
				prop.name = "Depth" + str(child.name)
				_depth_root.add_child(prop)
				prop.configure(child, map_scene.art_profile)
				_prop_visuals.append(prop)
				child.visible = false
	_ground_layer = DrawLayer.new()
	_ground_layer.name = "GroundEffects"
	_ground_layer.z_index = -15
	_ground_layer.paint = _draw_ground
	add_child(_ground_layer)
	_player = CharacterVisual.new()
	_player.name = "PlayerVisual"
	_player.combat_view = true
	if map_scene.art_profile != null:
		_player.modulate = Color.WHITE.lerp(map_scene.art_profile.prop_tint, 0.65)
	_player.z_index = 0
	_depth_root.add_child(_player)
	_player.configure(model.catalog, assets)
	_foreground_layer = DrawLayer.new()
	_foreground_layer.name = "ForegroundEffects"
	_foreground_layer.z_index = 20
	_foreground_layer.paint = _draw_foreground
	add_child(_foreground_layer)
	var border_canvas := CanvasLayer.new()
	border_canvas.name = "BattlefieldBorders"
	border_canvas.layer = 1
	add_child(border_canvas)
	_letterbox = DrawLayer.new()
	_letterbox.paint = _draw_borders
	border_canvas.add_child(_letterbox)


func screen_to_world(point: Vector2) -> Vector2:
	var within: Vector2 = point.clamp(battle_screen.position, battle_screen.end)
	return (within - battle_screen.position) / Vector2(zoom, zoom * floor_y) + camera_position


func unproject_stick(stick: Vector2) -> Vector2:
	return Vector2(stick.x, stick.y / floor_y).normalized() * stick.length()


func consume(events: Array[Dictionary]) -> void:
	impacts.consume(events, _enemy_states)
	for event: Dictionary in events:
		if event.type == "signature" and _effects.size() < 128:
			var spec: Array = RunSimulation.Styles.TRAITS[event.id]
			_effects.append({"x": event.x, "y": event.y, "angle": event.angle, "color": spec[2],
				"tip": event.tip, "motif": spec[4], "beat": spec[3], "age": 0.0, "duration": 0.19})
		elif event.type == "shot":
			var weapon: Dictionary = _model.catalog.parameters("weapons", event.weaponId)
			if weapon.get("attackType") in ["slash", "slam"]:
				continue
			_last_shot = event.duplicate()
			var profile: Dictionary = _model.catalog.metadata.weaponFeedback[event.weaponId]
			if str(profile.shell) != "none":
				var delay: float = minf(float(profile.ejectDelay), float(event.interval) * 0.5)
				if delay > 0:
					if _pending_shells.size() >= 16:
						_pending_shells.pop_front()
					_pending_shells.append({"weaponId": event.weaponId, "due": float(event.elapsed) + delay})
				else:
					_spawn_shell(event, profile)
			_camera_kick = minf(2, _camera_kick + float(profile.camera))
			_recoil_aim = Vector2(event.aimX, event.aimY)
		elif event.type in ["worldHit", "bulletDeflect", "weaponImpact"]:
			if _effects.size() < 128:
				var impact_color: String = "#dfc68d" if event.type == "worldHit" else "#a6d0ad"
				if event.get("weaponId") != null:
					impact_color = str(_model.catalog.metadata.weaponFeedback.get(event.weaponId, {}).get("impact", impact_color))
				_effects.append({"x": event.x, "y": event.y, "age": 0.0,
					"duration": 0.43 if event.get("kind") in ["explosion", "slam"] else 0.18,
					"impact": event.get("kind", ""), "color": impact_color})
			if event.type == "weaponImpact" and event.get("kind") == "slam":
				_camera_kick = minf(2, _camera_kick + 0.75)
		elif event.type == "relayPulse" and _effects.size() < 128:
			_effects.append({"x": event.x, "y": event.y, "age": 0.0, "duration": 0.34,
				"pulse": event.radius, "color": event.color})
		elif event.type == "weaponArc" and _effects.size() < 128:
			_effects.append({"x": event.x, "y": event.y, "from": Vector2(event.fromX, event.fromY),
				"age": 0.0, "duration": 0.13, "color": event.get("color", "#9bd8e0")})
		elif event.type == "buildStrike" and _effects.size() < 128:
			_effects.append({"x": event.x, "y": event.y, "path": event.path, "angle": event.angle,
				"reach": event.reach, "radial": event.get("radial", false), "age": 0.0, "duration": 0.24, "color": event.color})


func viewport_changed() -> bool:
	return get_viewport_rect().size != _viewport_size


func synchronize() -> void:
	if _model == null or _model.run.is_empty():
		return
	var run: Dictionary = _model.run
	impacts.advance(float(run.elapsed))
	var player: Dictionary = run.player
	var viewport: Vector2 = get_viewport_rect().size
	if viewport != _viewport_size:
		_viewport_size = viewport
		_letterbox.queue_redraw()
	if viewport.x <= 0 or viewport.y <= 0:
		viewport = Vector2(1280, 720)
	battle_screen = CombatViewRules.screen_rect(viewport)
	zoom = battle_screen.size.x / CombatViewRules.WIDTH
	floor_y = CombatViewRules.floor_scale(_model)
	elevation = sqrt(maxf(0, 1.0 - floor_y * floor_y)) / floor_y
	var dimensions := Vector2(CombatViewRules.WIDTH, CombatViewRules.HEIGHT / floor_y)
	var shake: Vector2 = Vector2.ZERO
	var shake_setting: String = str(_model.save.settings.screenShake)
	if float(player.invulnerable) > 0 and shake_setting != "off":
		var strength: float = 5 if shake_setting == "high" else 2.5
		shake = Vector2(sin(_frame * 2.1), cos(_frame * 1.7)) * strength
	var recoil_scale: float = 0 if shake_setting == "off" else 1 if shake_setting == "high" else 0.58
	var camera_offset: Vector2 = _recoil_aim * _camera_kick * recoil_scale - shake
	camera_position = Vector2(clampf(float(player.x) - dimensions.x / 2 + camera_offset.x, 0, maxf(0, _model.world_size - dimensions.x)),
		clampf(float(player.y) - dimensions.y / 2 + camera_offset.y, 0, maxf(0, _model.world_size - dimensions.y)))
	scale = Vector2(zoom, zoom * floor_y)
	position = battle_screen.position - camera_position * scale
	_player.floor_y = floor_y
	_signal_sprite.scale.y = 2.0 / floor_y
	visible_world = Rect2(camera_position, dimensions)
	map_scene.update_view(visible_world, _frame)
	_player.position = (Vector2(float(player.x), float(player.y)) - camera_position).round() + camera_position
	_player.reduced_motion = bool(_model.save.settings.get("reducedMotion", false))
	_player.sample(player, run.elapsed, _last_shot, run.attack, run.input)
	_track_feet(float(run.elapsed))
	_player.modulate.a = 0.48 if float(player.invulnerable) > 0 and int(float(run.elapsed) * 20) % 2 == 0 and _model.save.settings.flashes != "off" else 1.0
	var delta: float = maxf(0, float(run.elapsed) - _previous_elapsed)
	_previous_elapsed = run.elapsed
	for index: int in range(_effects.size() - 1, -1, -1):
		_effects[index].age += delta
		if float(_effects[index].age) >= float(_effects[index].duration):
			_effects.remove_at(index)
	_update_shells(delta)
	_camera_kick *= exp(-20 * delta)
	if _camera_kick < 0.03:
		_camera_kick = 0
	var active_ids: Dictionary = {}
	_occlusion_enemies.clear()
	for enemy: Dictionary in _model.enemies:
		active_ids[enemy.id] = true
		_sample_enemy(enemy, run.elapsed)
		if enemy.active and GeometryRules.distance_squared(player.x, player.y, enemy.x, enemy.y) <= 380 * 380:
			_occlusion_enemies.append(enemy)
	for id: Variant in _enemy_states.keys():
		if not active_ids.has(id):
			_enemy_states.erase(id)
	_sync_depth_visuals(active_ids)
	if _model.station != null:
		_sync_pillars(player)
	var operation: FieldOperation = _model.field_operation
	_signal_sprite.visible = operation.marker_visible() and _visible(operation.position.x, operation.position.y, 120)
	_signal_sprite.position = operation.position
	for kind: FieldOperation.Cache in _cache_sprites:
		var sprite: Sprite2D = _cache_sprites[kind]
		sprite.visible = operation.offers_available()
		if sprite.visible:
			sprite.position = operation.caches[kind]
		sprite.scale.y = 2.0 / floor_y
	for prop: MapPropVisual in _prop_visuals:
		prop.project(floor_y)
		prop.update_occlusion(player, _occlusion_enemies, visible_world)
	_frame += 1
	_ground_layer.queue_redraw()
	_foreground_layer.queue_redraw()
	queue_redraw()


func _draw_borders(canvas: CanvasItem) -> void:
	var viewport: Vector2 = get_viewport_rect().size
	var extent: Vector2 = battle_screen.position
	var color := Color("10140f")
	if extent.x > 0:
		canvas.draw_rect(Rect2(0, 0, extent.x, viewport.y), color)
		canvas.draw_rect(Rect2(battle_screen.end.x, 0, extent.x, viewport.y), color)
	if extent.y > 0:
		canvas.draw_rect(Rect2(0, 0, viewport.x, extent.y), color)
		canvas.draw_rect(Rect2(0, battle_screen.end.y, viewport.x, extent.y), color)


func _draw() -> void:
	if _model == null or _model.run.is_empty():
		return
	_canvas = self
	for pickup: Dictionary in _model.pickups:
		if not pickup.active or not _visible(pickup.x, pickup.y):
			continue
		_draw_pickup(pickup)
	for projectile: Dictionary in _model.projectiles:
		_draw_projectile(projectile)
	_draw_structures()
	var player: Dictionary = _model.run.player
	if float(_model.run.elapsed) <= _model.relay.dash_until:
		var center := Vector2(player.x, player.y)
		var heading: Vector2 = _model.relay.dash_direction
		for i: int in range(-2, 3):
			var head: Vector2 = center - heading * 8 + heading.orthogonal() * (i * 6)
			draw_line(head, head - heading * (65 - absi(i) * 15), Color("a0ecd6", 0.7 - absf(i) * 0.16), 3)
		draw_arc(center, 24, heading.angle() - 1.4, heading.angle() + 1.4, 20, Color("baf5d7"), 3)
	_canvas.draw_set_transform(Vector2(player.x, float(player.y) + 1), 0, Vector2(1, 0.36))
	_canvas.draw_circle(Vector2.ZERO, 15, Color(0.04, 0.05, 0.055, 0.38))
	_canvas.draw_set_transform(Vector2.ZERO)
	_canvas.draw_arc(Vector2(player.x, player.y), float(player.radius) + 3, 0, TAU, 40, Color(0.573, 0.827, 0.761, 0.8), 1.5)


func _draw_pickup(pickup: Dictionary) -> void:
	var point := Vector2(pickup.x, pickup.y)
	var ink := Color("20221c")
	match pickup.type:
		"medkit":
			draw_rect(Rect2(point - Vector2(10, 8), Vector2(20, 17)), ink)
			draw_rect(Rect2(point - Vector2(8, 6), Vector2(16, 13)), Color("b85539"))
			draw_rect(Rect2(point - Vector2(8, 6), Vector2(16, 2)), Color("e9995e"))
			draw_rect(Rect2(point - Vector2(2, 5), Vector2(4, 11)), RadioPaint.WHITE)
			draw_rect(Rect2(point - Vector2(6, 2), Vector2(12, 4)), RadioPaint.WHITE)
		"scrap":
			draw_circle(point, 8, ink)
			draw_circle(point, 6, Color("c99242"))
			draw_rect(Rect2(point - Vector2(3, 5), Vector2(6, 2)), Color("ffe4a1"))
			draw_rect(Rect2(point - Vector2(1, 2), Vector2(2, 5)), Color("765328"))
		"xp":
			var radius: float = 9 if float(pickup.value) >= 10 else 7
			draw_circle(point, radius + 1, ink)
			draw_colored_polygon(PackedVector2Array([point - Vector2.UP * radius, point + Vector2.RIGHT * (radius - 2),
				point + Vector2.UP * radius, point - Vector2.RIGHT * (radius - 2)]), Color("7dc6ab"))
			draw_rect(Rect2(point - Vector2(2, 4), Vector2(3, 4)), Color("e2ffe3"))


func _draw_ground(canvas: CanvasItem) -> void:
	if _model == null or _model.run.is_empty():
		return
	_canvas = canvas
	for prop: MapPropVisual in _prop_visuals:
		if map_scene.has_painted_ground():
			break
		if visible_world.grow(80).intersects(prop.base_rect):
			var base: Rect2 = prop.base_rect
			var band: float = minf(20, base.size.y * 0.25)
			_canvas.draw_colored_polygon(PackedVector2Array([
				Vector2(base.position.x + 2, base.end.y - band), Vector2(base.end.x, base.end.y - band),
				Vector2(base.end.x + 10, base.end.y + 7), Vector2(base.position.x + 10, base.end.y + 7)]), Color(0.06, 0.065, 0.045, 0.24))
	var origin := Vector2.ONE * (_model.world_size / 2)
	var at: Vector2 = Story.location(_model.run.mapId, origin)
	if _model.station != null:
		StationPaint.paint(canvas, _model, visible_world, _fonts)
	elif visible_world.grow(65).has_point(at):
		Story.paint(canvas, _model.run.mapId, at, _model.field_operation.calibrated_at > 0,
			0.0 if _player.reduced_motion else float(_model.run.elapsed))
	if elevation > 0:
		for shot: Dictionary in _model.projectiles:
			if not shot.active or not _visible(shot.x, shot.y):
				continue
			var point := Vector2(shot.x, shot.y + elevation * 18)
			var back := -Vector2(shot.vx, shot.vy).normalized()
			canvas.draw_line(point, point + back * 14, Color("160e0a85"), 5)
			if shot.weaponId in ["frost_projector", "ember_sprayer"]:
				var cold: bool = shot.weaponId == "frost_projector"
				var fog := Color("acd7d9") if cold else Color("efa35b")
				for i: int in range(4):
					var p := point + back * i * 6
					canvas.draw_circle(p, 7+i*2, Color(fog, 0.17 - i * 0.035))
					canvas.draw_line(p, p - Vector2(0,(6+i*4)*elevation), Color(fog,0.48), 2)
	_draw_traces(canvas)
	_draw_interactives()
	_draw_field_signal(canvas)
	_draw_supply_zones(canvas)
	impacts.paint_corpses(_canvas, visible_world)
	_draw_attack_effects(false)


func surface_at(point: Vector2) -> String:
	var layout: Dictionary = map_scene.definition.layout
	for track: Dictionary in layout.tracks:
		if Rect2(track.x, track.y, track.w, track.h).has_point(point):
			return "rail"
	for road: Dictionary in layout.roads:
		if Rect2(road.x, road.y, road.w, road.h).has_point(point):
			return "stone"
	for zone: Dictionary in layout.zones:
		if zone.surface in ["concrete", "pavement"] and Rect2(zone.x, zone.y, zone.w, zone.h).has_point(point):
			return "stone"
	return "sand" if _model.run.mapId == "red_basin" else "stone"


func _track_feet(now: float) -> void:
	while not _prints.is_empty() and now - float(_prints[0].at) > 1.1:
		_prints.pop_front()
	if not _player.landed or now < _model.relay.dash_until or now - _last_print < 0.115:
		return
	_last_print = now
	var at: Vector2 = _player.position + _player.travel.orthogonal() * (7 if _player.phase < 0.5 else -7)
	var surface: String = surface_at(at)
	footfall.emit(surface)
	if not _player.reduced_motion:
		_prints.append({"position": at, "at": now, "surface": surface, "angle": _player.travel.angle()})


func _draw_traces(canvas: CanvasItem) -> void:
	for mark: Dictionary in _prints:
		var age: float = float(_model.run.elapsed) - float(mark.at)
		var alpha: float = clampf(1.0 - age / 1.1, 0, 1)
		canvas.draw_set_transform(mark.position, mark.angle)
		var ink := Color("241813", alpha * (0.52 if mark.surface == "sand" else 0.26))
		canvas.draw_rect(Rect2(-6, -3, 4, 6), ink)
		canvas.draw_rect(Rect2(0, -3, 7, 6), ink)
		if age < 0.25 and mark.surface != "stone":
			for i: int in range(4):
				var p := Vector2(-age * (35 + i * 24), (i - 1.5) * (4 + age * 22))
				canvas.draw_rect(Rect2(p, Vector2(3, 2)), Color("dcb483", (0.25 - age) * 1.9))
	canvas.draw_set_transform(Vector2.ZERO)


func _draw_supply_zones(canvas: CanvasItem) -> void:
	var operation: FieldOperation = _model.field_operation
	if not operation.offers_available():
		return
	var radius: float = FieldOperation.CACHE_RADIUS
	for kind: FieldOperation.Cache in operation.caches:
		var point: Vector2 = operation.caches[kind]
		if not _visible(point.x, point.y, 110):
			continue
		var color: Color = RadioPaint.CACHE_COLORS[kind]
		var near: bool = operation.nearby_cache(_model) == kind
		canvas.draw_circle(point, radius, Color(color, 0.18 if near else 0.08))
		canvas.draw_arc(point, radius, 0, TAU, 64, Color("22231e"), 4)
		for segment: int in range(8):
			var angle: float = segment * TAU / 8
			canvas.draw_arc(point, radius, angle, angle + (TAU / 8 if near else 0.58), 10, color, 3 if near else 2)
		canvas.draw_set_transform(point, 0, Vector2(1, 0.28))
		canvas.draw_circle(Vector2.ZERO, 40, Color(0.05, 0.06, 0.05, 0.72))
		canvas.draw_set_transform(Vector2.ZERO)
		var label: String = "全域回收" if kind == FieldOperation.Cache.SALVAGE else "应急支援"
		var caption: Vector2 = point - Vector2(0, 90)
		canvas.draw_rect(Rect2(caption - Vector2(46, 12), Vector2(92, 24)), Color("20251f"))
		_fonts.text(canvas, label, caption, 15, color, "center", 900)


func _draw_field_signal(canvas: CanvasItem) -> void:
	var operation: FieldOperation = _model.field_operation
	if not operation.marker_visible() or not _visible(operation.position.x, operation.position.y, operation.radius + 50):
		return
	var color: Color = RadioPaint.SIGNAL
	if operation.contested:
		color = RadioPaint.SIGNAL_CONTESTED
	elif operation.phase in [FieldOperation.Phase.READY, FieldOperation.Phase.EXTRACTING]:
		color = RadioPaint.SIGNAL_READY
	var point: Vector2 = operation.position
	canvas.draw_circle(point, operation.radius, Color(color, 0.10))
	canvas.draw_arc(point, operation.radius, 0, TAU, 64, Color(color, 0.51), 2)
	for index: int in range(4):
		var angle: float = index * PI / 2
		canvas.draw_arc(point, operation.radius + 5, angle - 0.15, angle + 0.15, 8, color, 3)
	var progress: float = operation.progress()
	if progress > 0:
		canvas.draw_arc(point, operation.radius - 5, -PI / 2, -PI / 2 + TAU * progress, 64, color, 3)
	canvas.draw_set_transform(point, 0, Vector2(1, 0.35))
	canvas.draw_circle(Vector2(3, 1), 27, Color(0.05, 0.07, 0.06, 0.75))
	canvas.draw_set_transform(Vector2.ZERO)


func _draw_foreground(canvas: CanvasItem) -> void:
	if _model == null or _model.run.is_empty():
		return
	_canvas = canvas
	for shell: Dictionary in _shells:
		var alpha: float = clampf(float(shell.life) / float(shell.maxLife) * 1.4, 0, 1)
		_canvas.draw_set_transform(Vector2(shell.x, float(shell.y) - float(shell.z)), shell.angle)
		_canvas.draw_rect(Rect2(-float(shell.length) / 2 - 1, -float(shell.width) / 2 - 1,
			float(shell.length) + 2, float(shell.width) + 2), Color(0.11, 0.12, 0.1, alpha))
		_canvas.draw_rect(Rect2(-float(shell.length) / 2, -float(shell.width) / 2, shell.length, shell.width),
			Color(Color(shell.color), alpha))
		_canvas.draw_rect(Rect2(-float(shell.length) / 2, -float(shell.width) / 2,
			minf(2, float(shell.length) * 0.3), shell.width), Color(Color("dbc086"), alpha))
		_canvas.draw_set_transform(Vector2.ZERO)
	for fx: Dictionary in _effects:
		var alpha: float = 1 - float(fx.age) / float(fx.duration)
		var point := Vector2(fx.x, fx.y)
		var color := Color(Color(fx.color), alpha)
		if fx.get("impact") in ["explosion", "slam"]:
			_impact_depth(canvas, point, fx.impact == "slam", 1.0 - alpha)
		elif fx.has("motif"):
			_signature(canvas, point, fx, color, 1.0 - alpha)
		elif fx.has("pulse"):
			var radius: float = maxf(2, float(fx.pulse) * (1.0 - alpha * alpha))
			canvas.draw_arc(point, radius, 0, TAU, 56, Color(color, alpha * 0.78), 3)
			for i: int in range(8):
				var angle: float = TAU * i / 8
				canvas.draw_arc(point, radius * 0.86, angle, angle + 0.46, 7, Color(color, alpha * 0.65), 2)
		elif fx.has("path"):
			_draw_build_strike(canvas, point, fx, color, 1 - alpha)
		elif fx.has("from"):
			var origin: Vector2 = fx.from
			var side := Vector2(-(point - origin).normalized().y, (point - origin).normalized().x)
			var path := PackedVector2Array([origin, origin.lerp(point, 0.3) + side * 5,
				origin.lerp(point, 0.62) - side * 4, point])
			_canvas.draw_polyline(path, Color(Color("325966"), alpha), 5)
			_canvas.draw_polyline(path, color, 2)
		else:
			for index: int in range(4):
				var direction := Vector2.from_angle(index * PI / 2 + 0.4)
				var middle: Vector2 = point + direction * (3 + float(fx.age) * 35)
				_canvas.draw_line(middle, middle + direction * 3, color, 2)
	_draw_flash()
	impacts.paint_bursts(_canvas, visible_world)
	_draw_attack_effects(true)
	for projectile: Dictionary in _model.enemy_shots:
		_draw_projectile(projectile)
	_draw_interaction_labels()
	var assault := _model.district
	if assault.source_id >= 0:
		var warning := Color(assault.tint)
		var time_left: float = clampf(assault.due - float(_model.run.elapsed), 0, 1)
		canvas.draw_arc(assault.origin, 19 + 18 * time_left, 0, TAU, 32, warning, 3)
		for ray: Vector4 in assault.paths:
			var start := assault.origin + Vector2(ray.x, ray.y)
			var line := Vector2(ray.z, ray.w) * 510
			var fraction: float = minf(1, GeometryRules.first_obstacle_time(_model.obstacles, start.x, start.y, line.x, line.y, 4))
			if fraction > 0:
				canvas.draw_dashed_line(start, start + line * fraction, Color(warning, 0.84), 2, 9)


func _impact_depth(c: CanvasItem, center: Vector2, heavy: bool, progress: float) -> void:
	var t: float = clampf(progress, 0, 1)
	var falloff: float = 1.0 - t
	var low: bool = _model.save.settings.get("reducedMotion", false)
	var height: float = elevation * (0.18 if low else 1.0)
	if not heavy:
		for k: int in range(4):
			var puff := center + Vector2((k-1.5) * 9, -height * (22 + k * 14) * t)
			c.draw_circle(puff, 11 + t * 19, Color(0.25,0.20,0.16,0.32 * falloff))
	for i: int in range(9):
		var ray: Vector2 = Vector2.from_angle(i * TAU / 9 + 0.24)
		var ground := center + ray * (16 + (i % 3 + 1) * 12) * t
		var tip := ground - Vector2(0, height * (39 + i % 4 * 17) * 4 * t * falloff)
		c.draw_circle(ground, 3, Color(0.09,0.06,0.04,falloff * 0.6))
		c.draw_line(tip - ray * 5, tip, Color(Color("bc9d73") if heavy else Color("ffb353"), falloff), 4 if heavy else 2)


func _signature(canvas: CanvasItem, point: Vector2, fx: Dictionary, color: Color, t: float) -> void:
	var dir := Vector2.from_angle(fx.angle)
	var side := dir.orthogonal()
	var reach: float = 42 + t * 47 + float(fx.beat) * 2
	if _player.reduced_motion:
		reach = 47
	var start: Vector2 = fx.tip
	match str(fx.motif):
		"ring":
			canvas.draw_arc(start, reach * 0.48, 0, TAU, 28, color, 3)
			canvas.draw_arc(start, reach * 0.34, fx.angle - 1, fx.angle + 1, 16, color, 2)
		"sweep":
			for i: int in range(2):
				canvas.draw_arc(point, reach - 8 * i, fx.angle - 1.15, fx.angle + 1.15, 26, color, 3-i)
		"star":
			for i: int in range(6):
				var arm := dir.rotated(i * PI / 3)
				canvas.draw_line(start + arm * 9, start + arm * reach * 0.46, color, 2)
		"arc":
			canvas.draw_polyline(PackedVector2Array([start, start + dir * 22 + side * 11,
				start + dir * 27 - side * 10, start + dir * reach]), color, 3)
		"fan":
			for i: int in range(-2, 3):
				var spoke := dir.rotated(i * 0.23)
				canvas.draw_line(start + spoke * 10, start + spoke * reach * 0.67, color, 2)
		"line", "streak":
			for i: int in range(-1, 2):
				var offset := start + side * i * 6
				canvas.draw_line(offset, offset + dir * (reach - 22 * abs(i)), color, 3 if i == 0 else 1)


func _draw_build_strike(canvas: CanvasItem, point: Vector2, fx: Dictionary, color: Color, progress: float) -> void:
	if not _visible(point.x, point.y, 160):
		return
	var angle: float = fx.angle
	var forward := Vector2.from_angle(angle)
	var tangent := Vector2(-forward.y, forward.x)
	match str(fx.path):
		"pierce":
			for index: int in range(3):
				var origin: Vector2 = point + tangent * (index - 1) * 6 + forward * progress * 38
				canvas.draw_line(origin, origin + forward * (56 - progress * 25), color, 3 if index == 1 else 1)
		"energy":
			for side: float in [-1.0, 1.0]:
				var trail := PackedVector2Array([point, point + forward * 19 + tangent * side * 9,
					point + forward * 38 + tangent * side * (4 + progress * 9), point + forward * (58 + progress * 32)])
				canvas.draw_polyline(trail, Color(color, color.a * 0.35), 6)
				canvas.draw_polyline(trail, color, 2)
		"melee":
			var radius: float = float(fx.reach) * lerpf(0.36, 0.93, progress)
			var wing: float = PI if fx.radial else 0.46
			canvas.draw_arc(point, radius, angle - wing, angle + wing, 24, color, 3)
			canvas.draw_arc(point, radius * 0.82, angle - wing * 0.85, angle + wing * 0.85,
				20, Color(color, color.a * 0.65), 2)
			for index: int in range(5):
				var direction := Vector2.from_angle(angle + lerpf(-wing, wing, (index + 0.5) / 5))
				canvas.draw_line(point + direction * radius, point + direction * (radius + 8), color, 2)


func _visible(x: float, y: float, padding: float = 40) -> bool:
	return visible_world.grow(padding).has_point(Vector2(x, y))


func _sample_enemy(enemy: Dictionary, elapsed: float) -> void:
	var specs: Dictionary = _model.catalog.metadata.actorMetadata.ENEMY_SPRITES
	if not specs.has(enemy.type):
		return
	var config: Dictionary = specs[enemy.type]
	var state: Dictionary = _enemy_states.get(enemy.id, {})
	if state.is_empty():
		state = {"phase": 0.0, "facing": 1.0, "elapsed": elapsed,
			"x": enemy.x, "y": enemy.y, "walking": false}
	elif elapsed > float(state.elapsed):
		var distance: float = sqrt(GeometryRules.distance_squared(enemy.x, enemy.y, state.x, state.y))
		state.walking = distance > 0.001
		if state.walking:
			state.phase = fmod(float(state.phase) + distance / float(config.stride), 1)
	state.x = enemy.x
	state.y = enemy.y
	state.elapsed = elapsed
	if cos(float(enemy.heading)) > 0.12:
		state.facing = 1.0
	elif cos(float(enemy.heading)) < -0.12:
		state.facing = -1.0
	state.frame = config.walkFrames[floori(float(state.phase) * config.walkFrames.size()) % config.walkFrames.size()] if state.walking else config.idleFrame
	state.enemyType = str(enemy.type)
	_enemy_states[enemy.id] = state


func _draw_enemy(enemy: Dictionary, local: bool = false) -> void:
	var specs: Dictionary = _model.catalog.metadata.actorMetadata.ENEMY_SPRITES
	if not specs.has(enemy.type):
		return
	var config: Dictionary = specs[enemy.type]
	var state: Dictionary = _enemy_states[enemy.id]
	var point: Vector2 = Vector2.ZERO if local else (Vector2(enemy.x, enemy.y) - camera_position).round() + camera_position
	_canvas.draw_set_transform(point + Vector2(0, 1), 0, Vector2(1, 0.36))
	_canvas.draw_circle(Vector2.ZERO, float(enemy.radius) + (5 if enemy.boss else 2), Color(0.04, 0.05, 0.055, 0.38))
	var reaction: Dictionary = impacts.reaction_pose(int(enemy.id))
	_canvas.draw_set_transform(point + Vector2(reaction.offset), reaction.rotation,
		Vector2(float(config.pixelScale) * float(state.facing), float(config.pixelScale) / floor_y) * Vector2(reaction.scale))
	var texture: Texture2D = _assets.texture(config.assetId)
	var chilled: bool = float(enemy.get("chillUntil", 0)) > float(_model.run.elapsed)
	var burning: bool = float(enemy.get("burnUntil", 0)) > float(_model.run.elapsed)
	if texture != null:
		_canvas.draw_texture_rect_region(texture, Rect2(-float(config.root[0]), -float(config.root[1]), config.canvas, config.canvas),
			Rect2(int(state.frame) * int(config.canvas), 0, config.canvas, config.canvas),
			Color((0.66 if chilled else 1.12 if burning else 1.0) * float(reaction.brightness),
				(0.86 if chilled else 0.85 if burning else 1.0) * float(reaction.brightness),
				(0.73 if burning else 1.0) * float(reaction.brightness), 1.0))
	_canvas.draw_set_transform(Vector2.ZERO)


func _draw_projectile(projectile: Dictionary) -> void:
	if not projectile.active or not _visible(projectile.x, projectile.y):
		return
	var point := Vector2(projectile.x, projectile.y)
	if projectile.owner == "enemy":
		_canvas.draw_circle(point, float(projectile.radius) + 2, Color("361e19"))
		_canvas.draw_circle(point, float(projectile.radius), Color(projectile.color))
		_canvas.draw_rect(Rect2(point - Vector2.ONE, Vector2(2, 2)), Color("ffe6ad"))
		return
	var profile: Dictionary = _model.catalog.metadata.weaponFeedback.get(projectile.weaponId,
		_model.catalog.metadata.weaponFeedback.scrap_pistol)
	_canvas.draw_set_transform(point, atan2(float(projectile.vy), float(projectile.vx)))
	var width: float = float(profile.width) + (1 if projectile.critical or projectile.empowered else 0)
	if bool(projectile.get("buildTrail", false)):
		var trail := Color(projectile.color)
		_canvas.draw_line(Vector2(-31, 0), Vector2(10, 0), Color(trail, 0.3), 6)
		_canvas.draw_line(Vector2(-27, 0), Vector2(8, 0), trail, 2)
	match str(projectile.attackKind):
		"disc":
			_canvas.draw_set_transform(point, float(projectile.ttl) * 30)
			var teeth := PackedVector2Array()
			for index: int in range(24):
				teeth.append(Vector2.from_angle(index * TAU / 24) * (10 if index % 2 == 0 else 7))
			_canvas.draw_colored_polygon(teeth, Color("bcc1ac"))
			_canvas.draw_circle(Vector2.ZERO, 5, Color("354033"))
			_canvas.draw_circle(Vector2.ZERO, 2, Color("b28e52"))
		"explosive":
			_canvas.draw_rect(Rect2(-9, -5, 17, 10), Color("1e2821"))
			_canvas.draw_rect(Rect2(-7, -3, 12, 6), Color("8d9b68"))
			_canvas.draw_rect(Rect2(4, -3, 3, 6), Color("dec088"))
			_canvas.draw_rect(Rect2(-14, -2, 6, 4), Color("bb8052"))
		"swordWave":
			_canvas.draw_arc(Vector2(-7, 0), 15, -0.8, 0.8, 18, Color("293c30"), 5)
			_canvas.draw_arc(Vector2(-7, 0), 15, -0.8, 0.8, 18, Color(profile.color), 3)
			_canvas.draw_arc(Vector2(-7, 0), 15, -0.8, 0.8, 18, Color(profile.core), 1)
		_:
			if profile.family == "flame":
				var flicker: float = sin(float(projectile.ttl) * 80 + float(projectile.id))
				_paint_polygon(PackedVector2Array([Vector2(10, 0), Vector2(2, -5), Vector2(-10, -3 + flicker), Vector2(-17, 0), Vector2(-8, 5), Vector2(1, 4)]), Color("be5c2d"))
				_paint_polygon(PackedVector2Array([Vector2(7, 0), Vector2(-1, -3), Vector2(-10, 0), Vector2(-1, 3)]), Color("f2b660"))
				_canvas.draw_rect(Rect2(-1, -1, 5, 2), Color("ffdf9c"))
			elif profile.family == "arc":
				_canvas.draw_polyline(PackedVector2Array([Vector2(-18, 1), Vector2(-8, -2), Vector2(-4, 2), Vector2(8, 0)]), Color("3b7180"), 5)
				_canvas.draw_polyline(PackedVector2Array([Vector2(-18, 1), Vector2(-8, -2), Vector2(-4, 2), Vector2(8, 0)]), Color("b2edf0"), 2)
			elif profile.family == "crossbow":
				_canvas.draw_rect(Rect2(-13, -1, 21, 2), Color("8f815f"))
				_paint_polygon(PackedVector2Array([Vector2(12, 0), Vector2(4, -3), Vector2(4, 3)]), Color("dedbc3"))
				_canvas.draw_line(Vector2(-13, -3), Vector2(-9, 0), Color("b79b64"), 2)
			elif profile.family == "cryo":
				_paint_polygon(PackedVector2Array([Vector2(8, 0), Vector2(-1, -4), Vector2(-7, 0), Vector2(-1, 4)]), Color("6c9eac"))
				_canvas.draw_line(Vector2(-5, 0), Vector2(5, 0), Color("daf0e8"), 2)
			elif profile.family == "pellet":
				_canvas.draw_rect(Rect2(-3, -3, 6, 6), Color("1d251d"))
				_canvas.draw_rect(Rect2(-2, -2, 4, 4), Color(profile.color))
				_canvas.draw_rect(Rect2(0, -1, 2, 2), Color(profile.core))
			elif profile.family == "coil":
				_canvas.draw_rect(Rect2(-float(profile.trail), -width / 2, profile.trail, width), Color(Color(profile.color), 0.25))
				_canvas.draw_rect(Rect2(-8, -width / 2 - 1, 15, width + 2), Color("254149"))
				_paint_polygon(PackedVector2Array([Vector2(8, 0), Vector2(2, -width / 2),
					Vector2(-8, -width / 2), Vector2(-10, 0), Vector2(-8, width / 2), Vector2(2, width / 2)]), Color(profile.color))
				_canvas.draw_rect(Rect2(-5, -1, 10, 2), Color(profile.core))
				_canvas.draw_rect(Rect2(-16, -5, 4, 1), Color(profile.color))
				_canvas.draw_rect(Rect2(-21, 4, 4, 1), Color(profile.color))
			else:
				_canvas.draw_rect(Rect2(-float(profile.trail), -maxf(1, width / 2 - 1), profile.trail, maxf(1, width - 1)), Color(Color(profile.color), 0.5 if profile.family == "needle" else 0.32))
				_canvas.draw_rect(Rect2(-5, -width / 2 - 1, 11, width + 2), Color("1d251d"))
				_canvas.draw_rect(Rect2(-4, -width / 2, 9, width), Color(profile.color))
				_canvas.draw_rect(Rect2(1, -maxf(1, width / 2 - 1), 9 if profile.family == "needle" else 4, maxf(1, width - 1)), Color(profile.core))
	_canvas.draw_set_transform(Vector2.ZERO)


func _draw_interactives() -> void:
	for item: Dictionary in _model.interactives:
		if not _visible(item.x, item.y, float(item.radius) + 20):
			continue
		var point := Vector2(item.x, item.y)
		match str(item.type):
			"tradePost":
				if not item.active:
					continue
				var nearby: bool = _model.field_market.nearest(_model).get("id") == item.id
				_canvas.draw_rect(Rect2(point + Vector2(-91, -36), Vector2(182, 90)), Color(0.65, 0.58, 0.35, 0.075))
				_canvas.draw_line(point + Vector2(-91, 54), point + Vector2(91, 54), Color(0.76, 0.65, 0.35, 0.48), 2)
				_canvas.draw_circle(point, float(item.radius), Color(0.72, 0.57, 0.29, 0.11 if nearby else 0.035))
				for index: int in range(32):
					var angle: float = float(index) / 32 * TAU
					var marker: Vector2 = point + Vector2(cos(angle), sin(angle)) * float(item.radius)
					if is_inf(GeometryRules.first_obstacle_time(_model.obstacles, point.x, point.y, marker.x - point.x, marker.y - point.y)):
						_canvas.draw_rect(Rect2(marker - Vector2(2, 1), Vector2(4, 2)), Color(0.83, 0.69, 0.38, 0.85 if nearby else 0.4))
				_canvas.draw_rect(Rect2(point - Vector2(10, 6), Vector2(20, 12)), Color("6d5b3d"))
				_canvas.draw_rect(Rect2(point - Vector2(6, 3), Vector2(12, 6)), Color("d9bd75"))
			"electricField":
				var pulse: float = 0.28 + sin(float(item.get("pulse", 0)) * TAU) * 0.08
				_canvas.draw_circle(point, item.radius, Color(Color("55a79e"), pulse))
				_canvas.draw_arc(point, float(item.radius) * 0.72, 0, TAU, 64, Color(Color("8fd1c6"), 0.75), 2)
			"explosiveBarrel":
				if map_scene.art_profile != null and item.active:
					_canvas.draw_circle(point, float(item.get("solidRadius", 12)) + 3, Color(0.60, 0.24, 0.14, 0.28))
					if GeometryRules.distance_squared(_model.run.player.x, _model.run.player.y, item.x, item.y) < 200 * 200:
						_canvas.draw_arc(point, float(item.get("effectRadius", 120)), 0, TAU, 64, Color(0.72, 0.31, 0.19, 0.2), 1)
					continue
				_canvas.draw_rect(Rect2(point - Vector2(10, 14), Vector2(20, 28)), Color("8f3f2d") if item.active else Color("302d27"))
				var stripe: Color = Color("d8a245") if item.active else Color("554d40")
				_canvas.draw_rect(Rect2(point + Vector2(-10, -8), Vector2(20, 3)), stripe)
				_canvas.draw_rect(Rect2(point + Vector2(-10, 7), Vector2(20, 3)), stripe)
				if item.active:
					_canvas.draw_rect(Rect2(point + Vector2(-2, -4), Vector2(4, 8)), Color("ead9ad"))
			"supplyCache":
				if not item.active:
					continue
				if map_scene.art_profile != null:
					_canvas.draw_circle(point, float(item.get("solidRadius", 16)) + 2, Color(0.7, 0.68, 0.40, 0.16))
					continue
				_canvas.draw_rect(Rect2(point - Vector2(18, 12), Vector2(36, 24)), Color("403d31"))
				_canvas.draw_rect(Rect2(point - Vector2(18, 12), Vector2(36, 24)), Color("c8a55c"), false, 2)
				_canvas.draw_rect(Rect2(point - Vector2(3, 8), Vector2(6, 16)), Color("bd5b43"))
				_canvas.draw_rect(Rect2(point - Vector2(8, 3), Vector2(16, 6)), Color("bd5b43"))
	var extraction: Dictionary = _model.run.extraction
	if extraction.active:
		_canvas.draw_arc(Vector2(extraction.x, extraction.y), float(extraction.radius), 0, TAU, 64, Color("84cfc3"), 3)


func _draw_attack_effects(over: bool) -> void:
	for fx: Dictionary in _model.run.attackEffects:
		if not fx.active:
			continue
		var alpha: float = clampf(float(fx.life) / float(fx.maxLife), 0, 1)
		if fx.kind == "beam" and not over and elevation > 0:
			var start := Vector2(fx.x, fx.y + 19 * elevation)
			var stop := Vector2(fx.endX, fx.endY + 19 * elevation)
			_canvas.draw_line(start, stop, Color(Color(fx.color), alpha * 0.26), float(fx.width) + 8)
			_canvas.draw_circle(stop, 11, Color(Color(fx.color), alpha * 0.22))
		elif fx.kind == "beam" and over:
			var from := Vector2(fx.x, fx.y)
			var to := Vector2(fx.endX, fx.endY)
			var glow: float = 0.06 if _model.save.settings.flashes == "off" else 0.28
			_canvas.draw_line(from, to, Color(Color(fx.color), alpha * glow), float(fx.width) + 5)
			_canvas.draw_line(from, to, Color(Color(fx.color), alpha), fx.width)
			_canvas.draw_line(from, to, Color(Color("e6ffe0"), alpha), 1.5)
			_canvas.draw_rect(Rect2(to - Vector2(2, 2), Vector2(4, 4)), Color("c1e8be"))
		elif fx.kind == "explosion" and not over:
			var center := Vector2(fx.x, fx.y)
			var radius: float = float(fx.radius) * (0.3 + (1 - alpha) * 0.7)
			_draw_ring(center, radius, Color(Color(fx.color), alpha * 0.8), 3)
			if _model.save.settings.flashes != "off":
				_paint_polygon(_radial_path(center, radius), Color(0.945, 0.808, 0.545, alpha * 0.12))
			for index: int in range(8):
				var point: Vector2 = _visible_point(center, index * PI / 4, radius)
				_canvas.draw_rect(Rect2(point - Vector2(2, 2), Vector2(4, 3)), Color(Color("bda16e"), alpha))
	if over:
		return
	var attack: Variant = _model.run.attack
	if not attack is Dictionary:
		return
	var age: float = float(_model.run.elapsed) - float(attack.started)
	var progress: float = WeaponActions.attack_progress(attack, _model.run.elapsed)
	var active: bool = age >= float(attack.windup) and age <= float(attack.windup) + float(attack.activeTime)
	if attack.type == "slash" and active and attack.get("weapon", {}).get("attackStyle") == "thrust":
		var center := Vector2(_model.run.player.x, float(_model.run.player.y) - 12)
		var tip: Vector2 = _visible_point(center, attack.angle, float(attack.range) * minf(1, progress * 2))
		_canvas.draw_line(center, tip, Color(0.73, 0.78, 0.66, 0.6), 2)
		_canvas.draw_circle(tip, 2, Color("e1dec0"))
	elif attack.type == "slash" and active:
		var center := Vector2(_model.run.player.x, float(_model.run.player.y) - 12)
		var start: float = float(attack.angle) - float(attack.arc) / 2 * float(attack.sweepSign)
		var end: float = start + float(attack.arc) * progress * float(attack.sweepSign)
		var path: PackedVector2Array = _slash_path(center, attack.range, start, end)
		var fill: PackedVector2Array = PackedVector2Array([center])
		fill.append_array(path)
		_paint_polygon(fill, Color(0.639, 0.804, 0.69, 0.2))
		if path.size() > 1:
			_canvas.draw_polyline(path, Color(0.718, 0.894, 0.773, 0.9), 3)
			if elevation > 0:
				var raised := PackedVector2Array()
				for i: int in range(path.size()):
					var part: float = float(i) / maxi(1, path.size()-1)
					raised.append(path[i] - Vector2(0, elevation * (8 + 21 * sin(part * PI))))
				_canvas.draw_polyline(raised, Color("def8cfb0"), 2)
		var leading: PackedVector2Array = _slash_path(center, float(attack.range) - 4,
			end - 0.15 * float(attack.sweepSign), end)
		_canvas.draw_polyline(leading, Color("edffdc"), 1)
	elif attack.type == "slam":
		var player: Dictionary = _model.run.player
		var center := Vector2(float(player.x), float(player.y))
		if attack.get("impacted", false):
			center = Vector2(attack.x, attack.y)
		else:
			var time: float = GeometryRules.first_obstacle_time(_model.obstacles, player.x,
				player.y, float(attack.aimX) * float(attack.offset), float(attack.aimY) * float(attack.offset))
			var reach: float = maxf(0, float(attack.offset) * time - 4) if is_finite(time) else float(attack.offset)
			center += Vector2(attack.aimX, attack.aimY) * reach
		if age < float(attack.windup):
			_draw_ring(center, attack.radius, Color(0.698, 0.616, 0.427, 0.35), 1)
		else:
			var life: float = 1 - clampf((age - float(attack.windup)) / (0.32 + float(attack.activeTime)), 0, 1)
			var radius: float = float(attack.radius) * progress
			_draw_ring(center, radius, Color(Color("d7c28e"), life), 3)
			_draw_ring(center, maxf(1, radius - 8), Color(Color("a58f63"), life * 0.6), 2)
			for index: int in range(7):
				var angle: float = index * TAU / 7 + 0.2
				var middle: Vector2 = _visible_point(center, angle, radius * 0.48)
				var tip: Vector2 = _visible_point(center, angle + 0.14, radius * 0.8)
				_canvas.draw_polyline(PackedVector2Array([center, middle, tip]), Color(Color("64523b"), life), 2)


func _visible_point(center: Vector2, angle: float, radius: float) -> Vector2:
	var delta := Vector2(cos(angle), sin(angle)) * radius
	var time: float = minf(1, GeometryRules.first_obstacle_time(_model.obstacles,
		center.x, center.y, delta.x, delta.y))
	return center + delta * time


func _radial_path(center: Vector2, radius: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for index: int in range(33):
		result.append(_visible_point(center, index * PI / 16, maxf(1, radius)))
	return result


func _slash_path(center: Vector2, radius: float, start: float, end: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	var steps: int = maxi(1, ceili(absf(end - start) * 12))
	for index: int in range(steps + 1):
		result.append(_visible_point(center, lerpf(start, end, float(index) / steps), radius))
	return result


func _draw_ring(center: Vector2, radius: float, color: Color, width: float) -> void:
	_canvas.draw_polyline(_radial_path(center, radius), color, width)


func _paint_polygon(points: PackedVector2Array, color: Color) -> void:
	# Clipping at a wall can collapse neighbouring vertices or the entire sweep.
	var polygon := PackedVector2Array()
	for point: Vector2 in points:
		if polygon.is_empty() or polygon[polygon.size() - 1].distance_squared_to(point) > 1e-8:
			polygon.append(point)
	if polygon.size() > 1 and polygon[0].distance_squared_to(polygon[polygon.size() - 1]) < 1e-8:
		polygon.resize(polygon.size() - 1)
	if polygon.size() < 3:
		return
	if Geometry2D.triangulate_polygon(polygon).is_empty():
		return
	_canvas.draw_colored_polygon(polygon, color)


func _draw_structures() -> void:
	if _model.run.placement != null:
		var placement: Dictionary = _model.run.placement
		_canvas.draw_arc(Vector2(placement.x, placement.y), 30, 0, TAU, 32,
			Color("ccb573") if placement.valid else Color("d57955"), 3)
		var p: Dictionary = _model.run.player
		_canvas.draw_line(Vector2(p.x, p.y), Vector2(placement.x, placement.y), Color(0.8, 0.7, 0.4, 0.45), 1)
		var rectangle := Rect2(float(placement.x) - 13, float(placement.y) - 13, 26, 26)
		_canvas.draw_rect(rectangle, Color("ccb573") if placement.valid else Color("d57955"), false, 2)
		var confirm_key: String = "A/Y" if _using_gamepad else SettingsPage.key_label(str(_model.save.keyBindings.deployTurret)) + "/" + SettingsPage.key_label(str(_model.save.keyBindings.interact))
		_fonts.text(_canvas, confirm_key + " 确认 · 通路将复核" if placement.valid else str(placement.reason),
			Vector2(placement.x, float(placement.y) + 45), 11, Color("e1c68a") if placement.valid else Color("e39d79"), "center", 700)


func _draw_flash() -> void:
	if _last_shot.is_empty() or _model.save.settings.flashes == "off":
		return
	var age: float = float(_model.run.elapsed) - float(_last_shot.elapsed)
	var profile: Dictionary = _model.catalog.metadata.weaponFeedback[_last_shot.weaponId]
	var weapon: Dictionary = _model.catalog.parameters("weapons", _last_shot.weaponId)
	var maximum: float = minf(float(weapon.muzzleFlashLife), 0.095 if weapon.id == "coil_cannon" else 0.065)
	if age < 0 or age >= maximum or profile.flash == "none":
		return
	var alpha: float = 1 - age / maximum
	var point := Vector2(float(_last_shot.x) + float(_last_shot.aimX) * float(weapon.muzzleLength),
		float(_last_shot.y) + float(_last_shot.aimY) * float(weapon.muzzleLength))
	var angle: float = atan2(float(_last_shot.aimY), float(_last_shot.aimX))
	if _model.run.player.weaponId == weapon.id and WeaponRules.uses_compact(_model.run.player, _model.catalog):
		point = to_local(_player.muzzle())
		angle = _player.aim_angle + _player.visual_angle
	elif _last_shot.get("muzzleX") != null and _last_shot.get("muzzleY") != null:
		point = Vector2(_last_shot.muzzleX, _last_shot.muzzleY)
	_canvas.draw_set_transform(point, angle)
	var length: float = minf(float(weapon.muzzleFlashLength), 8 if profile.flash == "short" else 17 if profile.flash == "coil" else 22)
	var color := Color(Color(profile.color), alpha)
	var core := Color(Color(profile.core), alpha)
	if profile.flash == "flame":
		_paint_polygon(PackedVector2Array([Vector2.ZERO, Vector2(6, -3), Vector2(18, -2), Vector2(23, 0), Vector2(14, 4), Vector2(5, 2)]), Color(Color("e58a42"), alpha))
		_canvas.draw_line(Vector2.ZERO, Vector2(11, 0), core, 3)
	elif profile.flash == "arc":
		_canvas.draw_polyline(PackedVector2Array([Vector2(1, -4), Vector2(8, -1), Vector2(4, 2), Vector2(12, 4)]), color, 2)
	elif profile.flash == "mist":
		for index: int in range(3):
			_canvas.draw_arc(Vector2(index * 4, (index % 2 - 0.5) * 3), 3 + (1 - alpha) * 4,
				-1.1, 1.1, 10, Color(Color("bdd9d5"), alpha * 0.45), 1)
	elif profile.flash == "coil":
		_canvas.draw_arc(Vector2(3, 0), 4 + (1 - alpha) * 4, -0.8, 0.8, 20, color, 2)
		_canvas.draw_rect(Rect2(0, -2, length, 4), color)
		_canvas.draw_rect(Rect2(0, -1, length * 0.7, 2), core)
	elif profile.flash in ["wide", "heavy"]:
		_paint_polygon(PackedVector2Array([Vector2(-1, 0), Vector2(length * 0.8, -6 * alpha),
			Vector2(length * 0.58, -1), Vector2(length, 0), Vector2(length * 0.58, 2),
			Vector2(length * 0.8, 6 * alpha)]), color)
		_canvas.draw_rect(Rect2(-1, -2, length * 0.5, 4), core)
	else:
		var half: float = 2.5 if profile.flash == "needle" else 3 if profile.flash == "short" else 4
		_paint_polygon(PackedVector2Array([Vector2(-1, 0), Vector2(3, -half),
			Vector2(length * 0.45, -half * 0.5), Vector2(length, -1),
			Vector2(length * 0.65, 1), Vector2(length * 0.4, half), Vector2(1, half * 0.55)]), color)
		_paint_polygon(PackedVector2Array([Vector2(0, -1.5), Vector2(length * 0.65, 0), Vector2(2, 2)]), core)
	_canvas.draw_set_transform(Vector2.ZERO)


func _spawn_shell(shot: Dictionary, profile: Dictionary) -> void:
	if _shells.size() >= 64:
		_shells.pop_front()
	var casing: Dictionary = _model.catalog.metadata.casings[profile.shell]
	var weapon: Dictionary = _model.catalog.parameters("weapons", shot.weaponId)
	var x: float = float(shot.gripX) if shot.get("gripX") != null else float(shot.x)
	var y: float = float(shot.gripY) if shot.get("gripY") != null else float(shot.y)
	var aim := Vector2(shot.aimX, shot.aimY)
	var side := Vector2(-aim.y, aim.x)
	var seed: int = MapScene.render_hash(_frame + floori(x * 7 + 0.5), floori(y * 11 + 0.5))
	var speed: float = float(casing.speed) + seed % 19
	var backwards: float = 14 + ((seed >> 7) % 18)
	var lifetime: float = maxf(0.9, float(weapon.get("shellLife", 0.9)))
	_shells.append({"x": x + aim.x * 8 + side.x * 5,
		"y": y + aim.y * 8 + side.y * 5 + 28, "z": 28.0, "vz": casing.lift,
		"vx": side.x * speed - aim.x * backwards, "vy": side.y * speed - aim.y * backwards - 22,
		"angle": float(seed % 628) / 100, "spin": float(casing.spin) + ((seed >> 13) % 5),
		"bounce": casing.bounce, "bounced": false, "life": lifetime, "maxLife": lifetime,
		"length": casing.length, "width": casing.width, "color": casing.color})


func _update_shells(delta: float) -> void:
	if _model.screen != GameSession.Screen.RUNNING:
		return
	var player: Dictionary = _model.run.player
	for index: int in range(_pending_shells.size() - 1, -1, -1):
		var queued: Dictionary = _pending_shells[index]
		if float(_model.run.elapsed) < float(queued.due):
			continue
		if player.weaponId == queued.weaponId:
			var pose: Dictionary = WeaponRules.compact_shot_pose(player, player.lastAimX, player.lastAimY, _model.catalog)
			_spawn_shell({"weaponId": player.weaponId, "x": player.x, "y": player.y,
				"gripX": pose.get("anchorX"), "gripY": pose.get("anchorY"),
				"aimX": player.lastAimX, "aimY": player.lastAimY}, _model.catalog.metadata.weaponFeedback[player.weaponId])
		_pending_shells.remove_at(index)
	for index: int in range(_shells.size() - 1, -1, -1):
		var shell: Dictionary = _shells[index]
		shell.life -= delta
		if float(shell.life) <= 0:
			_shells.remove_at(index)
			continue
		shell.x += float(shell.vx) * delta
		shell.y += float(shell.vy) * delta
		var landed: bool = float(shell.z) == 0 and float(shell.vz) == 0
		shell.vx *= maxf(0, 1 - delta * (9 if landed else 1.8))
		shell.vy *= maxf(0, 1 - delta * (9 if landed else 1.8))
		if not landed:
			shell.z += float(shell.vz) * delta - 250 * delta * delta
			shell.vz -= 500 * delta
			if float(shell.z) <= 0:
				shell.z = 0.0
				if not shell.bounced and absf(float(shell.vz)) > 15:
					shell.vz = -float(shell.vz) * float(shell.bounce)
					shell.bounced = true
					shell.spin *= 0.5
				else:
					shell.vz = 0.0
					shell.spin = 0.0
		shell.angle += float(shell.spin) * delta


func _sync_pillars(player: Dictionary) -> void:
	var blocks: Array[Rect2] = _model.station.blocks
	while _pillars.size() < blocks.size():
		var r: Rect2 = blocks[_pillars.size()]
		var pillar := DrawLayer.new()
		pillar.position = Vector2(r.get_center().x, r.end.y)
		pillar.paint = _paint_pillar.bind(r)
		pillar.material = StationPaint.ART.prop_material
		_depth_root.add_child(pillar)
		_pillars.append(pillar)
	for i: int in range(blocks.size()):
		var r := blocks[i]
		var pillar := _pillars[i]
		pillar.visible = visible_world.grow(100).intersects(r)
		if not pillar.visible:
			continue
		if pillar.get_meta("height", -1.0) != elevation:
			pillar.set_meta("height", elevation)
			pillar.queue_redraw()
		var edge := Rect2(r.position - Vector2(18, 62*elevation), Vector2(r.size.x+36, 62*elevation+5))
		var covered: bool = edge.has_point(Vector2(player.x, player.y))
		for enemy: Dictionary in _occlusion_enemies:
			if edge.has_point(Vector2(enemy.x, enemy.y)):
				covered = true
				break
		pillar.modulate.a = 0.34 if covered else 1.0


func _paint_pillar(canvas: CanvasItem, rect: Rect2) -> void:
	var part: String = "crate" if rect.get_center().y < 1800 else "generator" if rect.get_center().x < 1150 else "barricade"
	var size := rect.size + Vector2(10, 8 + elevation * 55)
	canvas.draw_texture_rect_region(StationPaint.ART.prop_texture, Rect2(Vector2(-size.x/2, 3-size.y),size),
		StationPaint.ART.prop_regions[part])


func _sync_depth_visuals(active_ids: Dictionary) -> void:
	if map_scene.art_profile != null:
		for item: Dictionary in _model.interactives:
			if item.type not in ["explosiveBarrel", "supplyCache"]:
				continue
			var visual: DepthActor = _interactive_visuals.get(item.id) as DepthActor
			if visual == null:
				visual = DepthActor.new()
				visual.paint = _paint_depth_interactive
				visual.material = map_scene.art_profile.prop_material
				_depth_root.add_child(visual)
				_interactive_visuals[item.id] = visual
			visual.subject = item
			visual.scale.y = 1.0 / floor_y
			visual.position = Vector2(item.x, float(item.y) + float(item.get("solidRadius", 12)))
			visual.visible = bool(item.active) and _visible(item.x, item.y, 60)
			visual.queue_redraw()
	for id: Variant in _enemy_visuals.keys():
		if not active_ids.has(id):
			var old: DepthActor = _enemy_visuals[id]
			old.visible = false
			old.subject = {}
			_enemy_visual_pool.append(old)
			_enemy_visuals.erase(id)
	for enemy: Dictionary in _model.enemies:
		if not enemy.active:
			continue
		var actor: DepthActor = _enemy_visuals.get(enemy.id) as DepthActor
		if actor == null:
			actor = _enemy_visual_pool.pop_back() if not _enemy_visual_pool.is_empty() else DepthActor.new()
			if not actor.is_inside_tree():
				actor.paint = _paint_depth_enemy
				_depth_root.add_child(actor)
			_enemy_visuals[enemy.id] = actor
			actor.revision = -1
		actor.subject = enemy
		actor.position = (Vector2(enemy.x, enemy.y) - camera_position).round() + camera_position
		actor.visible = _visible(enemy.x, enemy.y, 120)
		var state: Dictionary = _enemy_states[enemy.id]
		var revision: int = int(state.frame) + (256 if float(state.facing) < 0 else 0) + (512 if float(enemy.hitFlash) > 0 else 0) + (1024 if float(enemy.get("chillUntil", 0)) > float(_model.run.elapsed) else 0)
		revision += 2048 if float(enemy.get("burnUntil", 0)) > float(_model.run.elapsed) else 0
		revision += 4096 if impacts.reactions.has(enemy.id) else 0
		if actor.revision != revision or actor.get_meta("plane", 0.0) != floor_y or impacts.reactions.has(enemy.id):
			actor.set_meta("plane", floor_y)
			actor.revision = revision
			actor.queue_redraw()
	var towers: Dictionary = {}
	for tower: Dictionary in _model.run.structures:
		towers[tower.id] = true
		var actor: DepthActor = _structure_visuals.get(tower.id) as DepthActor
		if actor == null:
			actor = DepthActor.new()
			actor.paint = _paint_depth_structure
			_depth_root.add_child(actor)
			_structure_visuals[tower.id] = actor
		actor.subject = tower
		actor.position = Vector2(tower.x, tower.y)
		actor.scale.y = 1.0 / floor_y
		actor.queue_redraw()
	for id: Variant in _structure_visuals.keys():
		if not towers.has(id):
			_structure_visuals[id].queue_free()
			_structure_visuals.erase(id)


func _paint_depth_enemy(canvas: CanvasItem, enemy: Dictionary) -> void:
	_canvas = canvas
	_draw_enemy(enemy, true)


func _paint_depth_interactive(canvas: CanvasItem, item: Dictionary) -> void:
	var style: MapArtProfile = map_scene.art_profile
	var size: Vector2 = Vector2(28, 42) if item.type == "explosiveBarrel" else Vector2(44, 32)
	canvas.draw_texture_rect_region(style.prop_texture, Rect2(Vector2(-size.x / 2, -size.y), size), style.prop_regions[item.type])


func _paint_depth_structure(canvas: CanvasItem, tower: Dictionary) -> void:
	RadioPaint.surface(canvas, Rect2(-19, -8, 38, 20), false, true)
	canvas.draw_set_transform(Vector2(0, -20), tower.angle)
	canvas.draw_rect(Rect2(-13, -7, 34, 14), Color("5b6651"))
	canvas.draw_rect(Rect2(15, -3, 24, 6), Color("c5b78d"))
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_rect(Rect2(-18, 15, 36, 4), Color("292a21"))
	canvas.draw_rect(Rect2(-18, 15, 36 * clampf(float(tower.hp) / float(tower.maxHp), 0, 1), 4), Color("9eb67e"))


func _draw_interaction_labels() -> void:
	var player: Dictionary = _model.run.player
	for item: Dictionary in _model.interactives:
		if not item.active or GeometryRules.distance_squared(
				player.x, player.y, item.x, item.y) > 200 * 200:
			continue
		if item.type == "tradePost":
			var near: bool = _model.field_market.nearest(_model).get("id") == item.id
			var key: String = "A" if _using_gamepad else SettingsPage.key_label(str(_model.save.keyBindings.interact))
			var caption: String = key + " · 进入交易站" if near else "靠近柜台 · 购买与改装"
			_canvas.draw_rect(Rect2(float(item.x) - 91, float(item.y) + 17, 182, 23), Color(0.12, 0.14, 0.10, 0.88))
			_fonts.fit(_canvas, caption, Vector2(item.x, float(item.y) + 29), 12, 174,
				Color("f0d295") if near else Color("c6bc95"), "center", 800, 10)
			continue
		var label: String = "靠近拾取补给" if item.type == "supplyCache" else "爆桶 · 可射击引爆" if item.type == "explosiveBarrel" else "电磁区 · 减速感染者"
		var width: float = label.length() * 9 + 14
		var y: float = float(item.y) - (float(item.radius) + 22 if item.type == "electricField" else 48)
		_canvas.draw_rect(Rect2(float(item.x) - width / 2, y, width, 20), Color(0.122, 0.122, 0.094, 0.88))
		_fonts.text(_canvas, label, Vector2(item.x, y + 10), 10,
			Color("e3b47e") if item.type == "explosiveBarrel" else Color("e1d5ad"), "center", 700)
