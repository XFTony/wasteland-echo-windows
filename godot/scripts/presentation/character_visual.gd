class_name CharacterVisual
extends Node2D
## Body, gun, hands and cuffs retain independent source textures and draw order.

const ILLUSTRATED_WIDTHS: Dictionary = {"scrap_pistol": 39, "swarm_smg": 49,
	"breaker_shotgun": 56, "needle_rifle": 61, "rust_revolver": 40,
	"ember_carbine": 55, "coil_cannon": 64}

@export var hero_id: String = "ranger"
@export var skin_id: String = "wanderer"
@export var weapon_id: String = "scrap_pistol"
@export var pixel_scale: float = 1.5
@export var aim_angle: float = 0.0
var phase: float = 0.0
var walking: bool = false
var recoil: float = 0.0
var visual_angle: float = 0.0
var facing: float = 1.0
var depth_back: bool = false
var combat_view: bool = false
var _catalog: GameCatalog
var _assets: AssetStore
var _sample_position: Vector2
var _sample_elapsed: float = -1.0
var _illustrated_bob: float = 0.0
var _recoil_offset: float = 0.0
var _attack_extension: float = 0.0
var floor_y: float = 1.0
var reduced_motion: bool = false
var stride_weight: float = 0.0
var landed: bool = false
var travel := Vector2.ZERO
var _breath: float = 0.0


func configure(catalog: GameCatalog, assets: AssetStore) -> void:
	_catalog = catalog
	_assets = assets
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func update_aim(angle: float) -> void:
	aim_angle = angle
	if cos(angle) > 0.15:
		facing = 1.0
	elif cos(angle) < -0.15:
		facing = -1.0
	if sin(angle) < -0.18:
		depth_back = true
	elif sin(angle) > 0.18:
		depth_back = false
	queue_redraw()


func muzzle() -> Vector2:
	var pose: Dictionary = _pose()
	return to_global(Vector2(pose.muzzle))


func weapon_texture(id: String) -> Texture2D:
	return _assets.weapon_texture(id)


func sample(player: Dictionary, elapsed: float, feedback: Dictionary, attack: Variant,
		_input_state: Dictionary = {}) -> void:
	hero_id = player.heroId
	skin_id = player.skinId
	weapon_id = player.weaponId
	var point := Vector2(float(player.x), float(player.y))
	landed = false
	if elapsed > _sample_elapsed and _sample_elapsed >= 0:
		var dt: float = elapsed - _sample_elapsed
		var movement: Vector2 = point - _sample_position
		var distance: float = movement.length()
		walking = distance > 0.001 and distance < 48.0 and dt < 0.3
		stride_weight = move_toward(stride_weight, 1.0 if walking else 0.0, dt * 9.0)
		if walking:
			travel = movement.normalized()
			var next: float = phase + distance / float(_catalog.metadata.actorMetadata.HERO.stride)
			landed = floori(next * 2) != floori(phase * 2)
			phase = fmod(next, 1.0)
	elif elapsed < _sample_elapsed:
		phase = 0
		stride_weight = 0
		walking = false
	_breath = 0.0 if reduced_motion else sin(elapsed * 2.7) * (1.0 - stride_weight)
	_sample_position = point
	_sample_elapsed = elapsed
	facing = float(player.get("compactFacing", facing))
	depth_back = player.get("compactDepth", "back" if depth_back else "front") == "back"
	update_aim(atan2(float(player.lastAimY), float(player.lastAimX)))
	var response: Dictionary = WeaponFeedback.sample(_catalog, feedback, elapsed, weapon_id, facing, aim_angle)
	_recoil_offset = response.offset
	_illustrated_bob = 0.0 if reduced_motion else _breath * 0.7 - absf(sin(phase * TAU)) * stride_weight * 1.7
	var denominator: float = maxf(0.01, float(_catalog.metadata.poses[weapon_id].hold.recoil) * pixel_scale)
	recoil = float(response.offset) / denominator
	visual_angle = WeaponActions.attack_motion(attack, elapsed) if attack is Dictionary and attack.weaponId == weapon_id else float(response.angle)
	_attack_extension = WeaponActions.attack_extension(attack, elapsed) if attack is Dictionary and attack.weaponId == weapon_id else 0.0
	queue_redraw()


func _draw() -> void:
	if _catalog == null or _assets == null:
		return
	# Ground contact follows the feet, independent of aim and upper-body recoil.
	if combat_view:
		draw_set_transform(Vector2(3, 0), 0, Vector2(1.0, 0.35))
		draw_circle(Vector2.ZERO, 22, Color("23170f42"))
		draw_circle(Vector2(-3, 0), 14, Color("180e0a69"))
		draw_set_transform_matrix(Transform2D.IDENTITY)
	if hero_id != "ranger" or skin_id != "wanderer":
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		_draw_illustrated()
		return
	var body_spec: Dictionary = _catalog.metadata.actorMetadata.HERO
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var body_texture: Texture2D = _assets.texture(body_spec.assetId)
	var frame: int = int(body_spec.body.walkFrames[floori(fmod(phase, 1.0) * 8)]) if walking else 0
	if combat_view:
		_draw_scarf()
	if depth_back:
		_draw_held()
	_draw_body(body_texture, frame, int(body_spec.body.height))
	if not depth_back:
		_draw_held()
		_draw_body(body_texture, frame, int(body_spec.body.headOcclusionRows))
	draw_set_transform(Vector2.ZERO)


func _draw_scarf() -> void:
	var root := Vector2(-10 * facing, -21 / floor_y) * pixel_scale
	var wind: float = 0.0 if reduced_motion else stride_weight
	var tail := Vector2(-facing, 0.6).lerp(-travel, wind * 0.54)
	var last: Vector2 = root
	for i: int in range(1, 8):
		var lag: float = sin(phase * TAU - i * 0.64) * wind + _breath * 0.16
		var tip := (root + Vector2(tail.x * i * 2.5, tail.y * i * 2 + lag * i * 0.55 + i * i * 0.14) * pixel_scale).round()
		var thick: float = (5.0 - i * 0.42) * pixel_scale
		draw_line(last, tip, Color("451e13"), thick + 2)
		draw_line(last, tip, Color("b4431c") if i < 6 else Color("823118"), thick)
		draw_line(last - Vector2(0, 1), tip - Vector2(0, 1), Color("e38138"), 1)
		last = tip


func _pose() -> Dictionary:
	var pose: Dictionary = CompactPose.sample(_catalog.metadata.poses[weapon_id].hold, aim_angle,
		pixel_scale, facing, recoil, visual_angle)
	var extension: Vector2 = Vector2(cos(aim_angle), sin(aim_angle)) * _attack_extension
	pose.anchor += extension
	pose.muzzle += extension
	return pose


func _draw_body(texture: Texture2D, frame: int, rows: int) -> void:
	if texture == null:
		return
	var rise: float = _breath * 0.022 if combat_view else 0.0
	draw_set_transform(Vector2.ZERO, 0, Vector2(pixel_scale * facing, pixel_scale * (1.0 + rise) / floor_y))
	draw_texture_rect_region(texture, Rect2(-32, -56, 64, rows), Rect2(frame * 64, 0, 64, rows))


func _draw_held() -> void:
	var pose: Dictionary = _pose()
	var definition: Dictionary = _catalog.metadata.poses[weapon_id].definition
	var layout: Dictionary = _catalog.metadata.poses[weapon_id].layout
	var pivot := Vector2(float(definition.visual.pivot[0]), float(definition.visual.pivot[1]))
	draw_set_transform(pose.anchor, float(pose.angle), Vector2(pixel_scale, pixel_scale * facing))
	for part: Dictionary in layout.layers:
		if part.depth == "back":
			_draw_part(part, pivot)
	var texture: Texture2D = weapon_texture(weapon_id)
	var logical_size := Vector2(float(definition.visual.width), float(definition.visual.height))
	draw_texture_rect(texture, Rect2(-pivot, logical_size), false)
	for part: Dictionary in layout.layers:
		if part.depth == "front":
			_draw_part(part, pivot)


func _draw_part(part: Dictionary, pivot: Vector2) -> void:
	var id: String = _catalog.metadata.actorMetadata.PART_ASSETS[part.asset]
	var texture: Texture2D = _assets.texture(id)
	var source := Rect2(float(part.rect[0]), float(part.rect[1]),
		float(part.rect[2]), float(part.rect[3]))
	draw_texture_rect_region(texture, Rect2(Vector2(float(part.x), float(part.y)) - pivot,
		source.size), source)


func _draw_illustrated() -> void:
	var id: String = _catalog.metadata.illustrated.heroes.get(hero_id, {}).get(skin_id, "")
	var texture: Texture2D = _assets.texture(id)
	if texture == null:
		return
	var height: float = 76 / floor_y if combat_view else 54 * pixel_scale
	var width: float = height * floor_y * texture.get_width() / float(texture.get_height())
	var bob: float = _illustrated_bob if combat_view else 0.0
	draw_set_transform(Vector2.ZERO, 0, Vector2(-1 if combat_view and cos(aim_angle) < -0.2 else 1, 1))
	var bounds := Rect2(-width / 2, -height * 0.86 + bob, width, height)
	if combat_view and stride_weight > 0.0 and not reduced_motion:
		_draw_stride(texture, bounds)
	else:
		draw_texture_rect(texture, bounds, false)
	draw_set_transform(Vector2.ZERO)
	if not combat_view:
		return
	var aim := Vector2(cos(aim_angle), sin(aim_angle))
	var side: float = 16 if hero_id == "bulwark" else 11 if hero_id == "mechanic" else 0
	var anchor := Vector2(-side if aim.x < 0 else side, -30 if hero_id == "ranger" else -23)
	anchor += Vector2(0, bob) - aim * _recoil_offset
	draw_set_transform(anchor, aim_angle + visual_angle, Vector2(1, -1 if aim.x < 0 else 1))
	var weapon_art: String = _catalog.metadata.illustrated.weapons.get(weapon_id, "")
	var gun: Texture2D = _assets.texture(weapon_art) if not weapon_art.is_empty() else _assets.weapon_texture(weapon_id)
	if gun != null:
		var gun_width: float = float(ILLUSTRATED_WIDTHS.get(weapon_id, float(_catalog.metadata.poses[weapon_id].definition.visual.width) * 1.5))
		var gun_height: float = gun_width * gun.get_height() / float(gun.get_width())
		var grip: float = 0.29 if weapon_id in ["scrap_pistol", "rust_revolver"] else 0.39
		draw_texture_rect(gun, Rect2(-gun_width * grip, -gun_height * 0.43, gun_width, gun_height), false)
	draw_set_transform(Vector2.ZERO)


## A continuous skinned strip per leg, anchored to the pelvis. Separate knee
## and boot offsets keep the coat attached while the free foot clears ground.
func _draw_stride(texture: Texture2D, bounds: Rect2) -> void:
	var hip: float = 0.58
	draw_texture_rect_region(texture, Rect2(bounds.position, bounds.size * Vector2(1, hip)),
		Rect2(Vector2.ZERO, texture.get_size() * Vector2(1, hip)))
	var mirror: float = -1.0 if cos(aim_angle) < -0.2 else 1.0
	for side: int in range(2):
		var cycle: float = phase * TAU + side * PI
		var lift: float = maxf(0.0, sin(cycle)) * stride_weight
		var reach: float = -cos(cycle) * stride_weight
		var hip_x: float = 0.5 if side == 1 else 0.0
		var layers: Array[Vector2] = [Vector2.ZERO,
			Vector2(2.0 * reach * travel.x * mirror, -lift * 1.6),
			Vector2(5.0 * reach * travel.x * mirror, 3.0 * reach * travel.y - 4.0 * lift - _illustrated_bob)]
		for joint: int in range(2):
			var y0: float = hip + joint * 0.21
			var uv := PackedVector2Array([Vector2(hip_x, y0), Vector2(hip_x + 0.5, y0),
				Vector2(hip_x + 0.5, y0 + 0.21), Vector2(hip_x, y0 + 0.21)])
			var points := PackedVector2Array()
			for i: int in range(4):
				points.append(bounds.position + uv[i] * bounds.size + layers[joint + (1 if i >= 2 else 0)])
			draw_polygon(points, PackedColorArray([Color.WHITE]), uv, texture)
