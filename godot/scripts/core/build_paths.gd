class_name BuildPaths
extends RefCounted
## Builds follow the player. Their charged attack follows the matching weapon.

const PATHS: Dictionary = {
	"pierce": {"label": "穿甲火力", "color": "#ffc680",
		"cards": ["pierce", "velocity", "caliber", "penetratorDoctrine"],
		"weapons": ["scrap_pistol", "rust_revolver", "ember_carbine", "ratchet_crossbow",
			"needle_rifle", "coil_cannon", "swarm_smg", "breaker_shotgun"],
		"effect": "增伤12% · 多穿透1个目标"},
	"energy": {"label": "能量超频", "color": "#9ae9fa",
		"cards": ["salvageOverdrive", "cascadeRounds", "focusProtocol", "chillAmplifier", "blastFocus", "ricochetCoil"],
		"weapons": ["prism_laser", "arc_repeater", "frost_projector", "ember_sprayer", "saw_disc", "slag_launcher"],
		"effect": "增伤18% · 强化武器原有效果"},
	"melee": {"label": "近战破阵", "color": "#f3a3c0",
		"cards": ["meleeReach", "meleeTempo", "pointBlankRelay", "reactivePlating"],
		"weapons": ["shock_hammer", "echo_blade", "rust_cleaver", "breach_spear", "scrap_knuckles", "reaper_scythe"],
		"effect": "增伤15% · 范围+15% · 击退+25%"},
}


static func for_card(id: String) -> String:
	for path: String in PATHS:
		if id in PATHS[path].cards:
			return path
	return ""


static func for_weapon(id: String) -> String:
	for path: String in PATHS:
		if id in PATHS[path].weapons:
			return path
	return ""


static func progress(run: Dictionary, path: String) -> int:
	var count: int = 0
	for id: String in PATHS.get(path, {}).get("cards", []):
		if int(run.upgrades.get(id, 0)) > 0:
			count += 1
	return count


static func cadence(run: Dictionary, weapon_id: String) -> int:
	return 3 if int(run.arsenal.get(weapon_id, {}).get("calibration", 0)) >= 2 else 4


static func attack_details(weapon: Dictionary, path: String) -> String:
	if path != "energy":
		return str(PATHS[path].effect)
	if int(weapon.get("chainJumps", 0)) > 0:
		return "增伤18% · 电链多跳1次"
	if weapon.has("slowDuration"):
		return "增伤18% · 减速多0.4秒"
	if weapon.has("burnDuration"):
		return "增伤18% · 燃烧多0.4秒"
	match str(weapon.get("attackType", "")):
		"disc":
			return "增伤18% · 多弹射1次"
		"explosive":
			return "增伤18% · 爆炸范围+15%"
	return "增伤18% · 扩宽射线"


static func charge(model: RunSimulation, weapon: Dictionary, shot: Dictionary) -> String:
	if not model.build_paths_enabled:
		return ""
	var path: String = for_weapon(weapon.id)
	if path.is_empty() or progress(model.run, path) < 2:
		return ""
	if int(model.run.mechanics.weaponShotCounter) % cadence(model.run, weapon.id) != 0:
		return ""
	match path:
		"pierce":
			shot.damageMultiplier *= 1.12
			shot.pierceBonus += 1
		"energy":
			shot.damageMultiplier *= 1.18
			shot.radiusBonus += 2.4
		"melee":
			shot.damageMultiplier *= 1.15
			shot.knockbackMultiplier *= 1.25
	return path
