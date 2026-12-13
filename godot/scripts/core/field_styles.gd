extends RefCounted
## One announced special at a time. The same directions drive warning and collision.
const DISTRICTS := {
	"echo_district": "回声齐射 · 从三道警戒线之间穿过",
	"freight_nexus": "轨道封锁 · 横移避开并行冲击",
	"red_basin": "沙暴脉冲 · 从环形缺口撤出",
}
const TRAITS := {
	"scrap_pistol": ["回收拍", "第4击接力能量 +6", "ffce7f", 4, "ring"],
	"rust_revolver": ["钟摆", "第6击额外穿透 2", "ffaa73", 6, "star"],
	"breaker_shotgun": ["破阵", "近身第2击击退翻倍", "f18b54", 2, "fan"],
	"swarm_smg": ["蜂群", "每第8击弹速 +45% 并穿透", "ebc85b", 8, "streak"],
	"needle_rifle": ["屏息", "4秒未受伤时第2击伤害 +30%", "e0f5cc", 2, "line"],
	"ember_carbine": ["踏火", "移动第3击穿透 +1", "ff884c", 3, "fan"],
	"coil_cannon": ["磁轨", "第3击击退 +70%，增宽弹道", "7cdadb", 3, "arc"],
	"ratchet_crossbow": ["绞盘", "第4击加速并重推", "d5bb7d", 4, "line"],
	"arc_repeater": ["余电", "第5击接力能量 +9", "83e6ff", 5, "arc"],
	"frost_projector": ["冰棱", "第3击扩大接触范围并击退", "a8eaff", 3, "star"],
	"ember_sprayer": ["焚风", "第6击近身伤害 +45%", "ff7543", 6, "fan"],
	"prism_laser": ["折光", "第3束穿透 +2，光束增宽", "c6acff", 3, "line"],
	"saw_disc": ["飞轮", "第3轮额外弹射 2 次", "ffcc88", 3, "ring"],
	"slag_launcher": ["炉心", "第3次爆炸半径 +25%", "ee774b", 3, "star"],
	"echo_blade": ["回锋", "第3斩扩大扇面", "96e3cd", 3, "sweep"],
	"rust_cleaver": ["重劈", "第2斩击退 +80%", "f58969", 2, "sweep"],
	"breach_spear": ["突进", "第3刺延伸 24%", "fce997", 3, "line"],
	"scrap_knuckles": ["连拳", "第4击必定暴击", "f39b9b", 4, "star"],
	"shock_hammer": ["余震", "第2击冲击半径 +22%", "f4b5ff", 2, "ring"],
	"reaper_scythe": ["收割", "第3斩延伸并回能 5", "c0df91", 3, "sweep"],
}
var due: float = 13.0
var source_id: int = -1
var origin := Vector2.ZERO
var paths: Array[Vector4] = []
var speed: float
var life: float
var tint: String


func update(model: RunSimulation) -> void:
	var now: float = model.run.elapsed
	if source_id >= 0:
		var present: bool = false
		for enemy: Dictionary in model.enemies:
			if enemy.active and enemy.id == source_id:
				present = true
				break
		if not present:
			paths.clear()
			source_id = -1
			due = now + 8.0
	if now < due:
		return
	var p := Vector2(model.run.player.x, model.run.player.y)
	if source_id >= 0:
		for enemy: Dictionary in model.enemies:
			if enemy.active and int(enemy.id) == source_id:
				for ray: Vector4 in paths:
					var source := {"type": enemy.type, "role": enemy.role, "damage": enemy.damage,
						"x": origin.x + ray.x, "y": origin.y + ray.y}
					model.combat.spawn_enemy_shot(model, source, ray.z, ray.w, speed, 6, life, tint)
				break
		source_id = -1
		paths.clear()
		due = now + 8.0
		return
	due = now + 0.5
	for enemy: Dictionary in model.enemies:
		var pos := Vector2(enemy.x, enemy.y)
		if not enemy.active or enemy.boss or pos.distance_to(p) < 165 or pos.distance_to(p) > 455:
			continue
		if not model.has_line_of_sight(pos.x, pos.y, p.x, p.y):
			continue
		source_id = enemy.id
		origin = pos
		due = now + 1.0
		var aim := origin.direction_to(p)
		match str(model.run.mapId):
			"echo_district":
				speed = 245
				tint = "#ffc25e"
				for i: int in range(-1, 2):
					_ray(Vector2.ZERO, aim.rotated(i * 0.28))
			"freight_nexus":
				speed = 310
				tint = "#8ed9df"
				for i: int in range(-1, 2):
					var offset := aim.orthogonal() * i * 52
					if i == 0 or model.has_line_of_sight(pos.x, pos.y, pos.x + offset.x, pos.y + offset.y):
						_ray(offset, aim)
			"red_basin":
				speed = 175
				tint = "#ff885a"
				for i: int in range(9):
					_ray(Vector2.ZERO, aim.rotated(TAU * i / 10))
		life = 510.0 / speed
		break


func _ray(offset: Vector2, dir: Vector2) -> void:
	paths.append(Vector4(offset.x, offset.y, dir.x, dir.y))


static func tune(model: RunSimulation, id: String, mods: Dictionary, distance: float) -> void:
	mods["signature"] = false
	if not model.field_styles or not TRAITS.has(id):
		return
	var trait_data: Array = TRAITS[id]
	if int(model.run.mechanics.weaponShotCounter) % int(trait_data[3]) != 0:
		return
	var player: Dictionary = model.run.player
	match id:
		"scrap_pistol", "arc_repeater", "reaper_scythe":
			if model.relay.enabled and not model.relay.spare.is_empty():
				model.relay.charge = minf(100, model.relay.charge + float({"scrap_pistol": 6, "arc_repeater": 9, "reaper_scythe": 5}[id]))
			else:
				mods.damageMultiplier *= 1.18
		"rust_revolver":
			mods.pierceBonus += 2
		"breaker_shotgun", "ember_sprayer":
			if distance > 155:
				return
			if id == "breaker_shotgun":
				mods.knockbackMultiplier *= 2
			else:
				mods.damageMultiplier *= 1.45
		"swarm_smg":
			mods.projectileSpeedMultiplier *= 1.45
			mods.pierceBonus += 1
		"needle_rifle":
			if player.noHitTime < 4:
				return
			mods.damageMultiplier *= 1.3
		"ember_carbine":
			if Vector2(model.run.input.moveX, model.run.input.moveY).length() < 0.4:
				return
			mods.pierceBonus += 1
		"coil_cannon", "frost_projector":
			mods.knockbackMultiplier *= 1.7 if id == "coil_cannon" else 2.1
			mods.radiusBonus += 3
		"ratchet_crossbow":
			mods.projectileSpeedMultiplier *= 1.3
			mods.knockbackMultiplier *= 2.2
		"prism_laser":
			mods.pierceBonus += 2
			mods.radiusBonus += 4
		"rust_cleaver":
			mods.knockbackMultiplier *= 1.8
		"scrap_knuckles":
			mods.forceCritical = true
	mods.signature = true
