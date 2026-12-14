class_name MenuView
extends Control
## Layout arithmetic follows the reference pages; interaction uses native Controls.

const Story = preload("res://scripts/presentation/field_story.gd")

const CREW_TACTICS: Dictionary = {
	"ranger": "巡线 · 拉开敌群，用远距锁定清出前路",
	"mechanic": "拾荒 · 沿补给搜集，回站调校或布置塔台",
	"bulwark": "守圈 · 贴圈边迎击，利用护甲争取退路",
}

var session: GameSession
var assets: AssetStore
var fonts: UiFonts
var page_data: Dictionary = {}
var _buttons: Array[RadioButton] = []
var _portrait: CharacterVisual
var _gradient: GradientTexture2D
var _refresh_queued: bool = false
var motion: float = 1.0
var gesture: String = ""
var gesture_action: String = ""
var _motion_tween: Tween


func feedback(command: String, kind: String) -> void:
	if _motion_tween != null:
		_motion_tween.kill()
	gesture = kind
	gesture_action = command
	_set_motion(1.0)
	if bool(session.save_data.settings.get("reducedMotion", false)) or kind == "click" or not visible:
		return
	_set_motion(0.0)
	_motion_tween = create_tween()
	_motion_tween.tween_method(_set_motion, 0.0, 1.0, 0.24 if kind == "page" else 0.17)


func _set_motion(progress: float) -> void:
	motion = progress
	queue_redraw()
	for button: RadioButton in _buttons:
		if button.action_id == gesture_action or gesture == "page" or gesture == "stamp":
			button.queue_redraw()


func setup(game_session: GameSession, asset_store: AssetStore) -> void:
	session = game_session
	assets = asset_store
	fonts = UiFonts.new()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	session.changed.connect(_request_refresh)
	resized.connect(_request_refresh)
	get_viewport().size_changed.connect(_resize_viewport)
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0, 0.28, 0.5, 0.73, 1])
	gradient.colors = PackedColorArray([
		Color(0.052, 0.059, 0.051, 0.80), Color(0.052, 0.059, 0.051, 0.70),
		Color(0.061, 0.063, 0.049, 0.20), Color(0.052, 0.059, 0.051, 0.0),
		Color(0.052, 0.059, 0.051, 0.0),
	])
	_gradient = GradientTexture2D.new()
	_gradient.gradient = gradient
	_gradient.width = 512
	_gradient.height = 1
	_gradient.fill_from = Vector2.ZERO
	_gradient.fill_to = Vector2.RIGHT
	_resize_viewport()
	_refresh()


func _resize_viewport() -> void:
	var pixels: Vector2 = get_viewport_rect().size
	var factor: float = clampf(minf(pixels.x / 1280, pixels.y / 720), 1.0, 2.0)
	scale = Vector2.ONE * factor
	size = pixels / factor


func _draw() -> void:
	if session == null:
		return
	if session.page == GameSession.Page.SETTINGS and session.screen == GameSession.Screen.PAUSED:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.06, 0.045, 0.79))
		_draw_settings()
		return
	var id: String = "menu.radio.camp.v1" if session.page == GameSession.Page.MAIN else "menu.radio.desk.v1"
	var backdrop: Texture2D = assets.texture(id)
	if backdrop != null:
		var factor: float = maxf(size.x / backdrop.get_width(), size.y / backdrop.get_height())
		var dimensions: Vector2 = backdrop.get_size() * factor
		draw_texture_rect(backdrop, Rect2((size - dimensions) / 2, dimensions), false)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.039, 0.055, 0.039, 0.04)
		if session.page == GameSession.Page.MAIN else Color(0.055, 0.067, 0.047, 0.24))
	match session.page:
		GameSession.Page.MAIN:
			_draw_main()
		GameSession.Page.DEPLOYMENT:
			_draw_deployment()
		GameSession.Page.SHOP:
			_draw_shop()
		GameSession.Page.INVENTORY:
			_draw_inventory()
		GameSession.Page.SETTINGS:
			_draw_settings()
		GameSession.Page.CREDITS:
			_draw_credits()
		GameSession.Page.WORKSHOP:
			WorkshopPage.paint(self)
		GameSession.Page.RELAY_ARCHIVE:
			RelayView.archive(self)


func _request_refresh() -> void:
	if not _refresh_queued:
		_refresh_queued = true
		_refresh.call_deferred()


func _refresh() -> void:
	_refresh_queued = false
	if session == null or not is_inside_tree():
		return
	var previous_focus: String = ""
	var owner: Control = get_viewport().gui_get_focus_owner()
	if owner is RadioButton:
		previous_focus = owner.action_id
	for button: RadioButton in _buttons:
		remove_child(button)
		button.queue_free()
	_buttons.clear()
	if is_instance_valid(_portrait):
		_portrait.queue_free()
		_portrait = null
	fonts.ui_scale = float(session.save_data.settings.uiScale)
	match session.page:
		GameSession.Page.MAIN:
			_build_main()
		GameSession.Page.DEPLOYMENT:
			_build_deployment()
		GameSession.Page.SHOP:
			_build_shop()
		GameSession.Page.INVENTORY:
			_build_inventory()
		GameSession.Page.SETTINGS:
			_build_settings()
		GameSession.Page.CREDITS:
			CreditsPage.build(self)
		GameSession.Page.WORKSHOP:
			WorkshopPage.build(self)
		GameSession.Page.RELAY_ARCHIVE:
			add_action_button("back", "返回部署", Rect2(size.x - 192, 31, 152, 38))
	if session.page == GameSession.Page.SHOP and not page_data.chosen.is_empty():
		if previous_focus.get_slice(":", 0) in ["buy", "equip", "selectWeapon", "selectSkin", "shopPage"]:
			previous_focus = "inspectStock:" + str(page_data.chosen.id)
	for button: RadioButton in _buttons:
		if visible and not button.disabled and not previous_focus.is_empty() and button.action_id == previous_focus:
			button.grab_focus()
	queue_redraw()


func action_regions() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for button: RadioButton in _buttons:
		if not button.action_id.is_empty():
			var rect: Rect2 = button.get_global_rect()
			result.append({"action": button.action_id, "x": rect.position.x,
				"y": rect.position.y, "w": rect.size.x, "h": rect.size.y})
	return result


func add_action_button(
		action: String, caption: String, rect: Rect2, primary: bool = false,
		choice: bool = false, detail: String = ""
) -> RadioButton:
	var button := RadioButton.new()
	button.action_id = action
	button.caption = caption
	button.detail = detail
	button.primary = primary
	button.menu_choice = choice
	button.fonts = fonts
	button.caption_size = clampf(rect.size.y * 0.34, 13, 20)
	button.position = rect.position
	button.size = rect.size
	button.action_requested.connect(session.action)
	add_child(button)
	_buttons.append(button)
	return button


func draw_item_icon(kind: String, id: String, center: Vector2, icon_size: float) -> void:
	var texture: Texture2D = assets.item_texture(kind, id)
	if texture == null:
		return
	var factor: float = minf(icon_size * (0.95 if kind == "weapon" else 0.88) / texture.get_width(),
		icon_size * (0.72 if kind == "weapon" else 0.84) / texture.get_height())
	var dimensions: Vector2 = texture.get_size() * factor
	draw_texture_rect(texture, Rect2(center - dimensions / 2, dimensions), false)


func add_portrait(rect: Rect2, in_bag: bool = false) -> void:
	_portrait = CharacterVisual.new()
	_portrait.hero_id = session.selected("Hero")
	_portrait.skin_id = session.selected("Skin")
	_portrait.weapon_id = session.selected("Weapon")
	_portrait.position = rect.position + Vector2(rect.size.x * (0.38 if in_bag else 0.43), rect.size.y * 0.87)
	_portrait.pixel_scale = maxf(1, floorf(minf(rect.size.x / (69 if in_bag else 55), rect.size.y / 50)))
	_portrait.configure(session.catalog, assets)
	_portrait.update_aim(-0.16)
	add_child(_portrait)


func _main_metrics() -> Dictionary:
	var compact: bool = size.y < 600 or size.x < 980
	var tiny: bool = size.x < 720 or size.y < 420
	var margin: float = clampf(size.x * 0.054, 20, 104)
	var rail: float = minf(434, size.x * (0.48 if tiny else 0.40))
	var header: float = floorf(size.y * (0.18 if tiny else 0.208))
	return {"compact": compact, "tiny": tiny, "margin": margin, "rail": rail,
		"titleY": header, "titleSize": minf(82 if not compact else 65, rail * 0.19),
		"buttonY": header + (59 if tiny else 108 if compact else 134),
		"primaryH": 43 if tiny else 61 if compact else 74, "rowH": 31 if tiny else 45 if compact else 54,
		"gap": 7 if tiny else 9 if compact else 12}


func _build_main() -> void:
	var metrics: Dictionary = _main_metrics()
	if not metrics.tiny:
		add_portrait(Rect2(size.x * 0.603, size.y * 0.345, size.x * 0.19, size.y * 0.48))
	var start: RadioButton = add_action_button("start", "开始游戏",
		Rect2(metrics.margin, metrics.buttonY, metrics.rail, metrics.primaryH), true, false, "选择装备与战区")
	start.camp_symbol = "start"
	var choices: Array[Array] = [
		["shop", "拾荒者商栈"], ["settings", "设置"], ["credits", "行动档案"],
	]
	var row_top: float = float(metrics.buttonY) + float(metrics.primaryH) + float(metrics.gap)
	for index: int in range(choices.size()):
		var choice: Array = choices[index]
		var button: RadioButton = add_action_button(choice[0], choice[1], Rect2(metrics.margin,
			row_top + index * (float(metrics.rowH) + float(metrics.gap)), metrics.rail, metrics.rowH))
		button.camp_symbol = choice[0]


func _draw_main() -> void:
	var metrics: Dictionary = _main_metrics()
	var margin: float = float(metrics.margin)
	var title_y: float = float(metrics.titleY)
	var title_size: float = float(metrics.titleSize)
	draw_texture_rect(_gradient, Rect2(Vector2.ZERO, size), false)
	var mark_y: float = title_y - (32 if metrics.tiny else 66 if metrics.compact else 81)
	var mark_scale: float = 0.63 if metrics.tiny else 0.84
	RadioPaint.radio_mark(self, Vector2(margin + 2, mark_y), RadioPaint.COPPER, mark_scale)
	draw_line(Vector2(margin + 34, mark_y + 10),
		Vector2(margin + float(metrics.rail), mark_y + 10), Color("625440"))
	var title: String = "荒原回响"
	var title_font: Font = fonts.font_for("brand", 900)
	var title_width: float = title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT,
		-1, roundi(title_size * fonts.ui_scale)).x
	title_size *= minf(1, float(metrics.rail) / maxf(1, title_width))
	fonts.text(self, title, Vector2(margin + 3, title_y + 4), title_size, Color("141712"), "left", 900, "brand")
	fonts.text(self, title, Vector2(margin, title_y), title_size, Color("f3e0b3"), "left", 900, "brand")
	fonts.tracked(self, "WASTELAND ECHO", Vector2(margin + 4, title_y + title_size * 0.76),
		9 if metrics.tiny else 12, 1.3 if metrics.tiny else 3.4)
	var footer_y: float = size.y - (17 if metrics.tiny else 35)
	if not metrics.tiny:
		draw_line(Vector2(margin, footer_y - 19), Vector2(margin + float(metrics.rail), footer_y - 19), Color("625440"))
	fonts.text(self, "铜币 %d   /   金币 %d" % [session.save_data.currencies.copper,
		session.save_data.currencies.gold], Vector2(margin + 2, footer_y), 11 if metrics.tiny else 13,
		RadioPaint.PAPER, "left", 700)
	var hint: String = "方向键选择 · Enter 确认 · F 全屏"
	if session.save_data.settings.gamepadEnabled and not Input.get_connected_joypads().is_empty():
		hint = "方向键选择 · A 确认"
	var hint_width: float = minf(290, size.x * 0.4)
	var hint_rect := Rect2(size.x - margin - hint_width, footer_y - 14, hint_width, 28)
	draw_rect(hint_rect, Color(0.055, 0.064, 0.050, 0.79))
	fonts.fit(self, hint, hint_rect.get_center(), 11 if metrics.tiny else 13,
		hint_rect.size.x - 14, RadioPaint.PAPER, "center", 700, 10)


func _deployment_metrics() -> Dictionary:
	var compact: bool = size.y < 620 or size.x < 1000
	var margin := Vector2(8, 7) if compact else Vector2(maxf(28, size.x * 0.035), maxf(22, size.y * 0.03))
	var header: float = 38 if compact else 78
	var gap: float = 8 if compact else maxf(18, size.x * 0.016)
	var body_y: float = margin.y + header + (4 if compact else 12)
	var body_height: float = size.y - body_y - margin.y
	var left_width: float = (size.x - margin.x * 2) * (0.38 if compact else 0.36)
	var right_x: float = margin.x + left_width + gap
	return {"compact": compact, "margin": margin, "header": header,
		"left": Rect2(margin.x, body_y, left_width, body_height),
		"right": Rect2(right_x, body_y, size.x - margin.x - right_x, body_height)}


func _build_deployment() -> void:
	var layout: Dictionary = _deployment_metrics()
	var compact: bool = layout.compact
	var margin: Vector2 = layout.margin
	add_action_button("back", "返回营地", Rect2(size.x - margin.x - (94 if compact else 142),
		margin.y + (3 if compact else 9), 94 if compact else 142, 31 if compact else 48))
	add_action_button("switchMode", "切换到无限模式" if session.station else "切换到关卡模式",
		Rect2(size.x - margin.x - (427 if compact else 570), margin.y + (3 if compact else 9),
			150 if compact else 200, 31 if compact else 48), true)
	add_action_button("relayArchive", "接力图鉴  %d / 6" % RelayRules.stamps(session.save_data).size(),
		Rect2(size.x - margin.x - (267 if compact else 356), margin.y + (3 if compact else 9),
			160 if compact else 198, 31 if compact else 48))
	var left: Rect2 = layout.left
	var caption: float = 52 if compact else 98
	var portrait_y: float = left.position.y + (30 if compact else 48)
	add_portrait(Rect2(left.position.x + 12, portrait_y, left.size.x - 24,
		maxf(52, left.size.y - caption - (37 if compact else 65))))
	var crew: RadioButton = add_action_button("inventory", "行装档案",
		Rect2(left.position.x, left.end.y - caption, left.size.x, caption))
	crew.crew = true
	crew.crew_hero = session.catalog.parameters("heroes", session.selected("Hero")).name
	crew.crew_loadout = session.catalog.parameters("weapons", session.selected("Weapon")).name
	crew.crew_loadout += " · " + str(session.catalog.parameters("skins", session.selected("Skin")).name)
	var right: Rect2 = layout.right
	var content_height: float = minf(right.size.y, right.size.y if compact else 720)
	var content_y: float = right.position.y + maxf(0, (right.size.y - content_height) * 0.46)
	var gap: float = 3 if compact else 10
	var selector_area: float = content_height - (34 if compact else 76) - (42 if compact else 68)
	selector_area -= (14 if compact else 25) + gap * 5
	var selector_height: float = selector_area * 0.44
	var arrow: float = maxf(27 if compact else 38, minf(34 if compact else 48, selector_height * 0.34))
	var arrow_y: float = content_y + (selector_height - arrow) / 2 + (3 if compact else 7)
	var pad: float = 12 if compact else 22
	if session.station:
		add_action_button("deploy", "进入关卡 · 地下中继站", Rect2(right.position.x,
			right.end.y - (45 if compact else 68), right.size.x, 45 if compact else 68), true)
		return
	var previous: RadioButton = add_action_button("mapPrev", "‹", Rect2(right.position.x + pad, arrow_y, arrow, arrow))
	var next: RadioButton = add_action_button("mapNext", "›", Rect2(right.end.x - pad - arrow, arrow_y, arrow, arrow))
	previous.caption_size = maxf(18, arrow * 0.62)
	next.caption_size = previous.caption_size
	var contract_y: float = content_y + selector_height + gap
	add_action_button("contract", "切换委托  ›", Rect2(right.end.x - 160, contract_y, 138, 34))
	var readout_y: float = content_y + selector_area + gap * 3
	add_action_button("deploy", "进入无限模式", Rect2(right.position.x,
		readout_y + (34 if compact else 76) + gap, right.size.x, 42 if compact else 68), true)


func _draw_deployment() -> void:
	var layout: Dictionary = _deployment_metrics()
	var compact: bool = layout.compact
	var margin: Vector2 = layout.margin
	draw_rect(Rect2(margin, Vector2(minf(275 if compact else 520, size.x * 0.48), layout.header)),
		Color(0.055, 0.051, 0.039, 0.9))
	fonts.title(self, "作战部署", margin + Vector2(14 if compact else 24,
		float(layout.header) * 0.42), 25 if compact else 43)
	fonts.fit(self, "关卡模式 · 地下中继站" if session.station else Story.note(session.selected("Map"), 0), margin + Vector2(15 if compact else 26,
		float(layout.header) * 0.8), 10 if compact else 12, 247 if compact else 460, RadioPaint.PAPER, "left", 600)
	var left: Rect2 = layout.left
	var right: Rect2 = layout.right
	draw_rect(left, Color(0.106, 0.114, 0.086, 0.88))
	draw_rect(right, Color(0.106, 0.114, 0.086, 0.92))
	fonts.text(self, "出征行装", left.position + Vector2(18, 12 if compact else 20),
		12 if compact else 16, RadioPaint.PAPER, "left", 800)
	var content_height: float = minf(right.size.y, right.size.y if compact else 720)
	var y: float = right.position.y + maxf(0, (right.size.y - content_height) * 0.46)
	var gap: float = 3 if compact else 10
	var selector_area: float = content_height - (34 if compact else 76) - (42 if compact else 68)
	selector_area -= (14 if compact else 25) + gap * 5
	var selector_height: float = selector_area * 0.44
	if session.station:
		_station_brief(right, compact)
		return
	var map: Dictionary = session.catalog.parameters("maps", session.selected("Map"))
	var photo := Rect2(right.position.x + 8, y + 6, right.size.x - 16, selector_height - 12)
	RadioPaint.surface(self, photo.grow(4), true)
	RadioPaint.horizon(self, photo, session.selected("Map"))
	RadioPaint.paper_clip(self, Vector2(photo.end.x - 53, photo.position.y - 4))
	fonts.text(self, "无限模式", Vector2(right.position.x + (12 if compact else 22),
		y + (13 if compact else 22)), 11 if compact else 13, RadioPaint.WHITE, "left", 900)
	fonts.fit(self, map.name, Vector2(right.get_center().x, y + selector_height * (0.48 if compact else 0.46)),
		19 if compact else 28, right.size.x - 160, RadioPaint.WHITE, "center", 900, 12)
	fonts.fit(self, RunSimulation.Styles.DISTRICTS[session.selected("Map")], Vector2(right.get_center().x, y + selector_height * 0.75),
		10 if compact else 13, right.size.x - 145, RadioPaint.PAPER, "center", 700, 10)
	var detail_y: float = y + selector_height + gap
	var text_x: float = right.position.x + (18 if compact else 30)
	var contract: Array = RelayRules.CONTRACTS[session.contract]
	fonts.title(self, contract[0], Vector2(text_x, detail_y + 18), 19 if compact else 27)
	var lines: Array[String] = [contract[1], CREW_TACTICS[session.selected("Hero")],
		"%d 秒后守信标 · 领币并解锁二选一补给" % FieldOperation.SIGNAL_AT,
		"%d:%02d 后可回信标撤离，也可继续战斗" % [floori(FieldOperation.EXTRACTION_AT / 60), int(FieldOperation.EXTRACTION_AT) % 60]]
	for index: int in range(lines.size()):
		fonts.fit(self, lines[index], Vector2(text_x, detail_y + (46 if compact else 60)
			+ index * (20 if compact else 28)), 12 if compact else 16, right.size.x - 45,
			RadioPaint.PAPER, "left", 700, 10)
	var readout_y: float = y + selector_area + gap * 3
	draw_rect(Rect2(right.position.x, readout_y, right.size.x, 34 if compact else 76),
		Color(0.063, 0.059, 0.047, 0.92))
	var record: int = RelayRules.record(session.save_data, session.selected("Map"), session.contract)
	var threat: int = roundi(float(map.threat) * 100)
	var best: int = floori(float(session.save_data.bestTime))
	var rule: Dictionary = session.catalog.parameters("unlockRules", "hero_bulwark")
	var threshold: int = int(rule.conditions[0].gte)
	var locked: bool = "bulwark" not in session.save_data.unlockedHeroes
	var values: Array[String] = ["%d 秒" % (best if session.contract == "classic" else record),
		"高压 %d%%" % threat if threat >= 130 else "%d%%" % threat,
		"%d/%d 秒" % [mini(best, threshold), threshold] if locked else "已归队"]
	for index: int in range(3):
		var x: float = right.position.x + index * right.size.x / 3 + (9 if compact else 15)
		fonts.text(self, ["个人最佳" if session.contract == "classic" else "本图最佳", "威胁", "铁卫归队"][index], Vector2(x, readout_y + (11 if compact else 24)),
			10 if compact else 12, RadioPaint.MUTED, "left", 900)
		fonts.text(self, values[index], Vector2(x, readout_y + (24 if compact else 52)),
			13 if compact else 18, RadioPaint.PAPER, "left", 900)


func _station_brief(rect: Rect2, small: bool) -> void:
	var sheet := Rect2(rect.position + Vector2(12, 12), rect.size - Vector2(24, 76 if small else 105))
	RadioPaint.surface(self, sheet, true, true)
	RadioPaint.paper_clip(self, sheet.position + Vector2(30, -3), 35)
	var p := sheet.position + Vector2(22, 0)
	fonts.text(self, "地下中继站", p + Vector2(0, 36), 24 if small else 32, RadioPaint.INK, "left", 900)
	fonts.text(self, "通关 %d 次" % int(session.save_data.get("stationWins", 0)),
		Vector2(sheet.end.x - 24, p.y + 36), 14, RadioPaint.ORANGE, "right", 900)
	var last := Vector2.ZERO
	for i: int in range(6):
		var cell: Vector2 = RunSimulation.Station.ROUTE[i]
		var at := sheet.position + Vector2(sheet.size.x * (0.18 + cell.x * 0.32), sheet.size.y * (0.29 + cell.y * 0.24))
		if i > 0:
			var span: Vector2 = last.direction_to(at) * Vector2(67, 25)
			draw_dashed_line(last + span, at - span, Color("785337"), 4, 7)
		last = at
		var tile := Rect2(at - Vector2(66, 24), Vector2(132, 48))
		RadioPaint.surface(self, tile, false, true, false, Color("853e26") if i == 5 else Color("37392a"))
		fonts.fit(self, "%02d  %s" % [i + 1, RunSimulation.Station.NAMES[i]], at, 15, 120, RadioPaint.WHITE, "center", 900)
	var fork := sheet.position + Vector2(sheet.size.x * 0.82, sheet.size.y * 0.41)
	var branch := Vector2(sheet.get_center().x, fork.y)
	draw_dashed_line(fork, branch, RadioPaint.ORANGE, 2, 5)
	draw_rect(Rect2(branch - Vector2(64, 13), Vector2(128, 26)), Color("8b442b"))
	fonts.fit(self, "精英泵房 · 密藏", branch, 13, 119, RadioPaint.PAPER_LIGHT, "center", 900)
	for i: int in range(3):
		var line: String = ["踩黄铜阀停汽 5 秒，避开橙色泄压带。", "供电 4 秒后，下行去医务室，左转挑战精英泵房。", "泵房密藏加生命和护盾 · 总控室巨像残血过载"][i]
		fonts.fit(self, line, p + Vector2(0, sheet.size.y * (0.71 + i * 0.095)), 14 if small else 17,
			sheet.size.x - 46, RadioPaint.INK, "left", 700)


func _build_shop() -> void:
	ShopPage.build(self)


func _draw_shop() -> void:
	ShopPage.paint(self)


func _build_inventory() -> void:
	InventoryPage.build(self)


func _draw_inventory() -> void:
	InventoryPage.paint(self)


func _build_settings() -> void:
	SettingsPage.build(self)


func _draw_settings() -> void:
	SettingsPage.paint(self)


func _draw_credits() -> void:
	CreditsPage.paint(self)
