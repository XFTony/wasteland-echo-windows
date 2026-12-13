class_name RelayView
extends RefCounted
## Shared layout for painted panels and native focus targets.

const EMBLEMS: Dictionary = {
	"pp": "pierce", "ee": "executionCapacitor", "mm": "armor",
	"ep": "arcNetwork", "mp": "reactivePlating", "em": "chillAmplifier",
}
const TINT := Color("98d8bd")


static func panel(size: Vector2) -> Rect2:
	var dimensions := Vector2(minf(1090, size.x - 48), minf(512, size.y - 44))
	return Rect2(((size - dimensions) / 2).round(), dimensions)


static func card(size: Vector2, index: int) -> Rect2:
	var frame: Rect2 = panel(size)
	var width: float = floorf((frame.size.x - 72) / 3)
	return Rect2(frame.position + Vector2(22 + index * (width + 14), 94), Vector2(width, frame.size.y - 168))


static func controls(view: BattleView) -> void:
	var relay: WeaponRelay = view.model.relay
	var frame: Rect2 = panel(view.size)
	for index: int in range(relay.options.size()):
		var rect: Rect2 = card(view.size, index)
		var button: RadioButton = view._button("relayChoice:" + relay.options[index],
			"%d   ·   %s" % [index + 1, "配为副武器" if relay.draft == 0 else "装入芯片"],
			rect, true)
		button.caption_size = 15
	var auto_text: String = "自动接力 · 已开" if relay.automatic else "自动接力 · 已关"
	view._button("relayAuto", auto_text, Rect2(frame.position.x + 22, frame.end.y - 55, 166, 36))
	var roll: RadioButton = view._button("relayRoll", "重抽 · 余 %d 次" % relay.rerolls,
		Rect2(frame.end.x - 188, frame.end.y - 55, 166, 36))
	roll.disabled = relay.rerolls <= 0


static func shortcut(view: BattleView) -> String:
	if view._using_gamepad:
		return "LB"
	var code: String = RelayRules.swap_key(view.model.save.keyBindings)
	return SettingsPage.key_label(code) if not code.is_empty() else "点击"


static func dash_shortcut(view: BattleView) -> String:
	if view._using_gamepad:
		return "B"
	var code: String = RelayRules.dash_key(view.model.save.keyBindings)
	if code.begins_with("Shift"):
		return "左Shift" if code == "ShiftLeft" else "右Shift"
	return SettingsPage.key_label(code) if not code.is_empty() else "点击"


static func paint(view: BattleView) -> void:
	var frame: Rect2 = panel(view.size)
	var relay: WeaponRelay = view.model.relay
	var fonts: UiFonts = view.fonts
	var gun: bool = relay.draft == 0
	RadioPaint.surface(view, frame, false, true, false, Color("202823"))
	var corner: Vector2 = frame.position + Vector2(24, 32)
	RadioPaint.radio_mark(view, corner - Vector2(0, 14), TINT, 1.1)
	fonts.title(view, "选择副武器" if gun else "选择接力芯片", corner + Vector2(46, 0), 28)
	var caption: String = "当前  /  " + str(view.model.catalog.parameters("weapons", view.model.run.player.weaponId).name)
	if not gun:
		caption = "芯片槽   %d / 3" % relay.draft
	fonts.text(view, caption, Vector2(frame.end.x - 24, corner.y), 15, TINT, "right", 900)
	var note: String = "本局借用。满能换武器触发接力技，发动 3 次收录，6 次进化。"
	if not gun:
		note = "已装入  /  " + chip_names(relay) if not relay.chips.is_empty() else "只对本局生效 · 换武器时保留 · 注意风险芯片的代价"
	fonts.fit_ellipsized(view, note, corner + Vector2(0, 35), 14, frame.size.x - 50, RadioPaint.PAPER, 700)
	for index: int in range(relay.options.size()):
		_paint_card(view, index, relay.options[index], gun)
	var hint: String = "满能靠敌自动切换" if relay.automatic else "%s 换武器" % shortcut(view)
	hint += "   /   %s 闪避 · 消耗 %d 能量" % [dash_shortcut(view), WeaponRelay.DASH_COST]
	fonts.fit(view, hint, Vector2(frame.get_center().x, frame.end.y - 37), 14, frame.size.x - 410, RadioPaint.PAPER, "center", 800)


static func chip_names(relay: WeaponRelay) -> String:
	var names: PackedStringArray = []
	for id: String in relay.chips:
		names.append(RelayRules.CHIPS[id][0])
	return "  /  ".join(names)


static func _paint_card(view: BattleView, index: int, id: String, gun: bool) -> void:
	var rect: Rect2 = card(view.size, index)
	var fonts: UiFonts = view.fonts
	var data: Array
	var label: String
	var tag: String
	var tint: Color
	var subtitle: String
	var style: String = ""
	var branch: Dictionary = {}
	var p: Vector2 = rect.position + Vector2(16, 0)
	var width: float = rect.size.x - 32
	if gun:
		var weapon: Dictionary = view.model.catalog.parameters("weapons", id)
		var combo: String = RelayRules.pair(view.model.run.player.weaponId, id)
		data = RelayRules.PAIRS[combo]
		tag = data[1]
		if combo in RelayRules.stamps(view.model.save):
			tag += "  /  已收录"
		label = weapon.name
		tint = Color(data[4])
		subtitle = "%s · %s" % [RelayRules.PAIR_USE[combo], data[0]]
		style = str(RunSimulation.Styles.TRAITS[id][1]) if view.model.field_styles else str(weapon.description).split("；")[0]
	else:
		data = RelayRules.CHIPS[id]
		label = data[0]
		tag = data[1]
		tint = Color("ff9b79") if tag == "风险" else TINT
		subtitle = "战地芯片  /  " + tag
		var current: Dictionary = RelayRules.EVOLUTION_BRANCHES.get(view.model.relay.key(view.model), {})
		if rect.size.y >= 300 and current.get("chip", "") == id:
			branch = current
	RadioPaint.surface(view, rect, true, true, false, Color("d9c8a2"))
	var image_area := Rect2(p.x - 4, p.y + 12, width + 8, 111)
	RadioPaint.surface(view, image_area, false, false, false, Color("222820"))
	for line: int in range(1, 6):
		var start: Vector2 = image_area.position + Vector2(5, 16 * line)
		view.draw_line(start, start + Vector2(image_area.size.x - 10, 0), Color(tint, 0.07))
	if gun:
		fonts.fit_ellipsized(view, style, p + Vector2(0, 163), 12, width, Color("514633"), 700)
		var art: Texture2D = view.assets.item_texture("weapon", id)
		if art != null:
			var scale_factor: float = minf((width - 16) / art.get_width(), 67.0 / art.get_height())
			var dims: Vector2 = art.get_size() * scale_factor
			view.draw_texture_rect(art, Rect2(image_area.get_center() - dims / 2 + Vector2(0, 12), dims), false)
	else:
		UpgradeGlyph.paint_in_region(view, view.model.catalog, data[4],
			Rect2(image_area.get_center() - Vector2(43, 34), Vector2(86, 86)))
	fonts.text(view, tag, p + Vector2(8, 29), 12, tint, "left", 900)
	fonts.text(view, "0%d" % (index + 1), Vector2(rect.end.x - 23, p.y + 29), 13, tint, "right", 900, "mono")
	fonts.fit_ellipsized(view, label, p + Vector2(0, 142), 20, width, RadioPaint.INK, 900)
	fonts.fit_ellipsized(view, subtitle, p + Vector2(0, 187 if gun else 175), 14, width, Color("744325"), 900)
	view.draw_line(p + Vector2(0, 201), p + Vector2(width, 201), Color("a98e63"))
	for line: int in range(2):
		var y: float = 221 + line * 22 if branch.is_empty() else 216 + line * 17
		fonts.fit_ellipsized(view, data[line + 2], p + Vector2(0, y), 13, width, RadioPaint.INK, 800)
	if not branch.is_empty():
		fonts.fit_ellipsized(view, "6 次接力 · " + str(branch.name), p + Vector2(0, 250),
			12, width, Color("744325"), 900)
		fonts.fit_ellipsized(view, branch.detail, p + Vector2(0, 265), 11, width, RadioPaint.INK, 700)


static func hud(view: BattleView) -> void:
	var relay: WeaponRelay = view.model.relay
	if not relay.enabled:
		return
	var fonts: UiFonts = view.fonts
	var corner := Vector2(14, view.size.y - 118)
	if relay.spare.is_empty():
		if relay.draft == 0:
			RadioPaint.surface(view, Rect2(corner + Vector2(0, 41), Vector2(235, 32)))
			fonts.text(view, "清空首室后配发副武器" if view.model.station != null else "副武器送达  /  %d 秒" % maxi(0, ceili(relay.next_time() - view.model.run.elapsed)),
				corner + Vector2(12, 57), 13, TINT, "left", 900)
		return
	var key: String = relay.key(view.model)
	var pair: Array = RelayRules.PAIRS[key]
	var tint := Color(pair[4])
	var ready: bool = relay.charge >= 100
	var rect := Rect2(corner, Vector2(290, 74))
	RadioPaint.surface(view, rect, false, true, false, Color("182622"))
	var text: String = str(view.model.catalog.parameters("weapons", relay.spare).name)
	fonts.fit_ellipsized(view, "%s  换入  %s" % [shortcut(view), text], corner + Vector2(12, 17), 14, 194, RadioPaint.WHITE, 900)
	var mode_label: String = "自动" if relay.automatic else "手动"
	RadioPaint.surface(view, Rect2(corner + Vector2(214, 7), Vector2(68, 24)), false, false, false, Color("3c4b40"))
	fonts.text(view, mode_label + " ⇄", corner + Vector2(248, 19), 12, tint, "center", 800)
	var status: String = "已就绪" if ready else "%d%%" % floori(relay.charge)
	var queued_status: String = relay.queue_status(view.model.run.elapsed)
	if not queued_status.is_empty():
		status = queued_status
	elif relay.just_released(view.model):
		status = "已发动"
	var count: int = int(relay.counts.get(key, 0))
	var badge: String = "已进化" if count >= RelayRules.EVOLVE_AT else "进化 %d/%d" % [count, RelayRules.EVOLVE_AT]
	var branch_label: String = RelayRules.evolution_label(key, relay.chips)
	if count >= RelayRules.EVOLVE_AT and not branch_label.is_empty():
		badge = branch_label
	if relay.guards > 0:
		badge = "盾%d · " % relay.guards + badge
	if queued_status.is_empty() and count == RelayRules.EVOLVE_AT and relay.just_released(view.model):
		status = "进化"
	fonts.fit_ellipsized(view, "%s · %s" % [pair[0], status], corner + Vector2(12, 43), 13, 180, tint, 900)
	fonts.text(view, badge, corner + Vector2(277, 43), 11, RadioPaint.MUTED, "right", 800)
	view.draw_rect(Rect2(corner + Vector2(12, 59), Vector2(265, 5)), Color("455146"))
	view.draw_rect(Rect2(corner + Vector2(12, 59), Vector2(2.65 * relay.charge, 5)), tint)
	var threshold: float = 12 + WeaponRelay.DASH_COST * 2.65
	view.draw_rect(Rect2(corner + Vector2(threshold, 57), Vector2(2, 9)), RadioPaint.WHITE)
	fonts.text(view, "30", corner + Vector2(threshold, 70), 9, RadioPaint.PAPER, "center", 800)
	fonts.text(view, "100", corner + Vector2(278, 70), 9, tint, "right", 800)
	var wait: float = relay.dash_ready - float(view.model.run.elapsed)
	var can_dash: bool = wait <= 0 and relay.charge >= WeaponRelay.DASH_COST
	var dash_rect := Rect2(corner + Vector2(298, 0), Vector2(116, 41))
	RadioPaint.surface(view, dash_rect, false, true, false, Color("214038") if can_dash else Color("292921"))
	fonts.text(view, dash_shortcut(view) + " · 闪避", dash_rect.get_center() - Vector2(0, 8), 12,
		TINT if can_dash else RadioPaint.MUTED, "center", 900)
	var cost: String = "冷却 %.1f 秒" % wait if wait > 0 else "消耗 %d 能量" % WeaponRelay.DASH_COST
	fonts.text(view, cost, dash_rect.get_center() + Vector2(0, 10), 11, RadioPaint.PAPER, "center", 700)
	for i: int in range(relay.chips.size()):
		UpgradeGlyph.paint_in_region(view, view.model.catalog, RelayRules.CHIPS[relay.chips[i]][4],
			Rect2(corner + Vector2(300 + i * 38, 44), Vector2(33, 33)))
	var hint: String = relay.energy_hint(view.model.run.elapsed)
	if relay.queued or not hint.is_empty():
		var words: String = "%s 闪避耗 30 · 与接力共用能量" % dash_shortcut(view)
		if hint == "full":
			words = "满 100 靠近敌人自动接力" if relay.automatic else "满 100 按 %s 换装触发接力" % shortcut(view)
		if relay.queued:
			words = "收招后换装 · 再按 %s 可取消" % shortcut(view)
		RadioPaint.surface(view, Rect2(corner + Vector2(0, -28), Vector2(290, 24)), false, false, false, Color("182622"))
		fonts.fit_ellipsized(view, words, corner + Vector2(10, -16), 11, 270, RadioPaint.PAPER, 800)


static func archive(view: MenuView) -> void:
	var frame := Rect2(Vector2(18, 16), view.size - Vector2(36, 32))
	var fonts: UiFonts = view.fonts
	var save: Dictionary = view.session.save_data
	var stamps: Array[String] = RelayRules.stamps(save)
	RadioPaint.surface(view, frame, false, true, false, Color("342921"))
	fonts.title(view, "接力图鉴   %d / 6" % stamps.size(), frame.position + Vector2(25, 35), 26)
	fonts.fit_ellipsized(view, "同一招本局发动 %d 次收录，6 次进化。集齐 1 / 3 / 6 种各多一次重抽。" % RelayRules.STAMP_AT,
		frame.position + Vector2(25, 70), 14, frame.size.x - 48, RadioPaint.PAPER, 700)
	var width: float = (frame.size.x - 66) / 3
	var height: float = minf(210, (frame.size.y - 216) / 2)
	var i: int = 0
	for key: String in RelayRules.PAIRS:
		var data: Array = RelayRules.PAIRS[key]
		var found: bool = key in stamps
		var ink := Color("873b29") if found else Color("594935")
		var rect := Rect2(frame.position + Vector2(22 + (i % 3) * (width + 11), 95 + floori(i / 3.0) * (height + 9)), Vector2(width, height))
		RadioPaint.surface(view, rect, true, true, false, RadioPaint.PAPER_LIGHT if found else Color("cab898"))
		var p: Vector2 = rect.position + Vector2(16, 0)
		var seal := Rect2(rect.end.x - 81, p.y + 14, 66, 24)
		if found:
			view.draw_rect(seal, ink, false, 2)
			view.draw_rect(seal.grow(-3), ink, false, 1)
		else:
			view.draw_dashed_line(seal.position + Vector2(3, 24), seal.end, ink, 1, 4)
		fonts.fit(view, "已收录" if found else "待收录", seal.get_center(), 12, 54, ink, "center", 900)
		UpgradeGlyph.paint_in_region(view, view.session.catalog, EMBLEMS[key], Rect2(p + Vector2(-4, 7), Vector2(48, 49)))
		fonts.fit(view, data[0], p + Vector2(52, 23), 18, width - 156, RadioPaint.INK, "left", 900)
		fonts.fit(view, data[1], p + Vector2(52, 47), 13, width - 156, ink, "left", 800)
		for line: int in range(2):
			fonts.fit(view, data[line + 2], p + Vector2(0, height * (0.49 + line * 0.15)), 13, width - 30, RadioPaint.INK, "left", 700)
		view.draw_line(Vector2(p.x, rect.end.y - 37), rect.end - Vector2(15, 37), RadioPaint.PAPER_EDGE)
		var branch: Dictionary = RelayRules.EVOLUTION_BRANCHES.get(key, {})
		fonts.fit(view, "进化 · " + str(RelayRules.EVOLUTIONS[key]), p + Vector2(0, height - (21 if branch.is_empty() else 25)),
			12, width - 30, ink, "left", 900)
		if not branch.is_empty():
			var chip: Array = RelayRules.CHIPS[branch.chip]
			fonts.fit_ellipsized(view, "%s → %s" % [chip[0], branch.name], p + Vector2(0, height - 10), 10, width - 30, ink, 800)
		if view.gesture == "page" and view.motion < 1:
			RadioPaint.fold(view, rect, 1.0 - view.motion)
		i += 1
	var y: float = frame.end.y - 83
	fonts.text(view, "各区最佳秒数  /  90 秒达标", Vector2(frame.position.x + 24, y), 14, RadioPaint.PAPER_LIGHT, "left", 900)
	fonts.text(view, "每局可重抽 %d 次" % RelayRules.rerolls(save), Vector2(frame.end.x - 24, y), 14, TINT, "right", 900)
	i = 0
	for id: String in FieldOperation.SITES:
		var x: float = frame.position.x + 24 + i * (width + 11)
		var values: PackedStringArray = []
		for mode: String in ["standard", "rush", "blood"]:
			var best: int = RelayRules.record(save, id, mode)
			values.append("%s %d%s" % [str(RelayRules.CONTRACTS[mode][0]).left(2), best, "★" if best >= RelayRules.RECORD_AT else ""])
		fonts.text(view, view.session.catalog.parameters("maps", id).name, Vector2(x, y + 26), 14, RadioPaint.GOLD, "left", 800)
		fonts.fit_ellipsized(view, "   ".join(values), Vector2(x, y + 52), 12, width - 6, RadioPaint.WHITE, 700)
		i += 1
