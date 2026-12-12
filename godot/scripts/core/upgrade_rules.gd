class_name UpgradeRules
extends RefCounted
## Upgrade arithmetic is independent of card animation and screen state.

const MECHANIC_UPGRADES: Array[String] = [
	"executionCapacitor", "reactivePlating", "salvageOverdrive", "pointBlankRelay",
	"focusProtocol", "cascadeRounds",
]


static func weapon_limitation(id: String, weapon: Dictionary) -> String:
	var kind: String = str(weapon.get("attackType", "projectile"))
	var melee: bool = kind in ["slash", "slam"]
	var wave: bool = kind == "slash" and float(weapon.get("waveDamage", 0.4)) > 0
	match id:
		"projectile":
			return "弹数加成不生效" if melee else ""
		"pierce":
			if wave:
				return "近身挥击不穿透，剑气穿透加成保留"
			return "穿透加成不生效" if kind in ["slash", "slam", "disc", "explosive"] else ""
		"velocity":
			if wave:
				return "弹速不生效，剑气射程加成保留"
			if melee:
				return "弹速与远程射程加成不生效"
			return "弹速不生效，射线范围加成保留" if kind == "beam" else ""
		"caliber":
			return "弹体增大不生效，击退加成保留" if melee else ""
		"meleeReach":
			return "近战范围加成不生效" if not melee else ""
		"blastRadius":
			return "爆炸范围加成不生效" if kind not in ["slam", "explosive"] else ""
		"blastFocus":
			return "爆炸范围不生效，伤害加成保留" if kind not in ["slam", "explosive"] else ""
		"ricochetCoil":
			return "额外弹射不生效" if kind != "disc" else ""
		"chillAmplifier":
			return "减速延长不生效" if float(weapon.get("slowDuration", 0)) <= 0 else ""
		"swarmProtocol":
			return "弹数不生效，攻速与伤害修正保留" if melee else ""
		"penetratorDoctrine":
			if wave:
				return "近身穿透与弹体增益不生效，伤害和剑气穿透保留"
			return "穿透与弹体增益不生效，伤害保留" if melee else "穿透不生效，其他加成保留" if kind in ["disc", "explosive"] else ""
		"pressureBarrel":
			if wave:
				return "散布收束不生效，剑气射程加成保留"
			if melee:
				return "散布收束与远程射程加成不生效"
			return "散布收束不生效，射程加成保留" if kind in ["beam", "disc", "explosive"] else ""
		"arcNetwork":
			if wave:
				return "弹速增益不生效，伤害与剑气穿透保留"
			if melee:
				return "弹速与穿透不生效，伤害加成保留"
			return "弹速不生效，伤害与穿透保留" if kind == "beam" else "穿透不生效，其他加成保留" if kind in ["disc", "explosive"] else ""
		"executionCapacitor":
			return "蓄能增伤保留，额外穿透不生效" if kind in ["slash", "slam", "disc", "explosive"] else ""
	return ""


static func apply(content_id: String, player: Dictionary, run: Dictionary) -> bool:
	if content_id in MECHANIC_UPGRADES:
		var next_level: int = int(run.upgrades.get(content_id, 0)) + 1
		run.mechanicUpgrades[content_id] = maxi(int(run.mechanicUpgrades.get(content_id, 0)), next_level)
		return true
	match content_id:
		"critDamage":
			player.criticalMultiplier += 0.2
		"killMend":
			player["killMend"] = int(player.get("killMend", 0)) + 1
		"meleeTempo":
			player.fireRateMultiplier *= 1.1
			player.damageMultiplier *= 1.08
		"ricochetCoil":
			player["bounceBonus"] = int(player.get("bounceBonus", 0)) + 1
		"chillAmplifier":
			player["chillDurationBonus"] = float(player.get("chillDurationBonus", 0)) + 0.3
		"blastFocus":
			player.damageMultiplier *= 1.12
			player.blastRadiusMultiplier = minf(1.4, float(player.blastRadiusMultiplier) + 0.06)
		"fieldRush":
			player.speed *= 1.06
			player.fireRateMultiplier *= 1.04
		"pressureBarrel":
			player["spreadMultiplier"] = float(player.get("spreadMultiplier", 1)) * 0.88
			player.projectileRangeMultiplier *= 1.08
		"meleeReach":
			player.meleeRangeMultiplier = minf(1.5, float(player.meleeRangeMultiplier) + 0.1)
		"blastRadius":
			player.blastRadiusMultiplier = minf(1.4, float(player.blastRadiusMultiplier) + 0.1)
		"engineering":
			run.engineering += 1
		"turretRepair":
			run.turretRegen += 1
		"endlessPower":
			player.damageMultiplier *= 1.05
		"endlessVitality":
			player.maxHp += 8
			player.hp += 8
		"endlessSupplies":
			run.scrap += 10
		"endlessAid":
			player.hp = minf(float(player.maxHp), float(player.hp) + float(player.maxHp) * 0.15)
			run.scrap += 4
		"damage":
			player.damageMultiplier *= 1.15
		"fireRate":
			player.fireRateMultiplier *= 1.12
		"projectile":
			player.projectileBonus += 1
		"pierce":
			player.pierceBonus += 1
		"velocity":
			player.projectileSpeedMultiplier *= 1.16
			player.projectileRangeMultiplier *= 1.08
		"caliber":
			player.projectileRadiusBonus += 0.6
			player.knockbackMultiplier *= 1.18
		"critical":
			player.criticalChance = maxf(float(player.criticalChance), minf(0.42, float(player.criticalChance) + 0.07))
		"speed":
			player.speed *= 1.08
		"vitality":
			player.maxHp += 15
			player.hp = minf(float(player.maxHp), float(player.hp) + 15.0)
		"magnet":
			player.pickupRadius *= 1.25
		"armor":
			player.armor = maxf(float(player.armor), minf(0.45, float(player.armor) + 0.08))
		"recovery":
			player.regenPerSecond += 0.4
		"scavenger":
			player.scrapChanceBonus = minf(0.4, float(player.scrapChanceBonus) + 0.08)
			player.scrapMultiplier *= 1.2
		"phaseLining":
			player.invulnerabilityDuration += 0.08
		"penetratorDoctrine":
			player.damageMultiplier *= 1.25
			player.pierceBonus += 2
			player.projectileRadiusBonus += 1
		"swarmProtocol":
			player.projectileBonus += 2
			player.fireRateMultiplier *= 1.15
			player.damageMultiplier *= 0.88
		"recoveryField":
			player.pickupRadius *= 1.8
			player.regenPerSecond += 0.8
		"phaseAegis":
			player.armor = minf(0.55, float(player.armor) + 0.1)
			player.invulnerabilityDuration += 0.12
			player.speed *= 1.08
		"kineticLoop":
			player.speed *= 1.16
			player.invulnerabilityDuration += 0.1
			player.criticalChance = minf(0.5, float(player.criticalChance) + 0.05)
		"arcNetwork":
			player.projectileSpeedMultiplier *= 1.2
			player.damageMultiplier *= 1.12
			player.pierceBonus += 1
		_:
			return false
	return true
