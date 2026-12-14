class_name BattleView
extends Control
## HUD and modal pages use native focusable controls over the live world.

const Story = preload("res://scripts/presentation/field_story.gd")

signal action_requested(command: String)

const MARKET_TABS: Array = [
	["stock", "本批到货"], ["arsenal", "持有武器"], ["supplies", "补给与调校"], ["support", "塔台支援"],
]

var model: RunSimulation
var assets: AssetStore
var fonts := UiFonts.new()
var _buttons: Array[Control] = []
var _market_cards: Array[Dictionary] = []
var _market_frame: Dictionary = {}
var _market_readout: String = ""
var _market_pointer := Vector2(-1, -1)
var _market_action: RadioButton
var _tutorial_action: RadioButton
var _swap_action: RadioButton
var _auto_action: RadioButton
var _dash_action: RadioButton
var _interaction: RunSimulation.Interaction = RunSimulation.Interaction.NONE
var _using_gamepad: bool = false
var _navigation_focus_enabled: bool = false
var _last_focused_action: String = ""
var show_build_details: bool = false
var _build_page: int = 0


static func _time(seconds: float) -> String:
	var whole: int = maxi(0, floori(seconds))
	return "%02d:%02d" % [floori(float(whole) / 60), whole % 60]


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(refresh)
	refresh()


func _process(_delta: float) -> void:
	_update_running_controls()
	queue_redraw()


func _update_running_controls() -> void:
	_interaction = model.interaction()
	_market_action.visible = _interaction != RunSimulation.Interaction.NONE
	if is_instance_valid(_swap_action):
		_swap_action.visible = not model.relay.spare.is_empty()
		_auto_action.visible = _swap_action.visible
		_dash_action.visible = _swap_action.visible
	if is_instance_valid(_tutorial_action):
		_tutorial_action.visible = bool(model.run.tutorial.active)
		_tutorial_action.position = _tutorial_rect().position + Vector2(292, 82)


func _update_market_note() -> void:
	var note: String = _market_note()
	if note != _market_readout:
		_market_readout = note
		queue_redraw()


func _input(event: InputEvent) -> void:
	var previous_gamepad: bool = _using_gamepad
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_using_gamepad = false
		_set_navigation_focus(false)
	elif event is InputEventKey:
		_using_gamepad = false
		if event.pressed and event.physical_keycode in [KEY_TAB, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_ENTER, KEY_SPACE]:
			_set_navigation_focus(true)
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.2:
		_using_gamepad = bool(model.save.settings.gamepadEnabled) if model != null else false
		_set_navigation_focus(_using_gamepad)
	if not _market_cards.is_empty() and event is InputEventMouse:
		_market_pointer = get_global_transform_with_canvas().affine_inverse() * event.position
		_update_market_note()
	if previous_gamepad != _using_gamepad:
		queue_redraw()


func refresh() -> void:
	if not is_inside_tree() or model == null or model.run.is_empty():
		set_process(false)
		return
	var running: bool = model.screen == GameSession.Screen.RUNNING
	set_process(running)
	if model.screen != GameSession.Screen.PAUSED:
		show_build_details = false
	var previous: String = _last_focused_action
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is RadioButton:
		previous = focused.action_id
	elif focused is UpgradeCard:
		previous = "upgrade:" + str(focused.option.id)
	for button: Control in _buttons:
		remove_child(button)
		button.queue_free()
	_buttons.clear()
	_market_cards.clear()
	_market_readout = ""
	_market_pointer = Vector2(-1, -1)
	_market_action = null
	_tutorial_action = null
	var dimensions: Vector2 = get_viewport_rect().size
	if dimensions.x <= 0 or dimensions.y <= 0:
		dimensions = Vector2(ProjectSettings.get_setting("display/window/size/viewport_width", 1280),
			ProjectSettings.get_setting("display/window/size/viewport_height", 720))
	var fixed_modal: bool = model.screen in [GameSession.Screen.RESULT_WIN, GameSession.Screen.RESULT_LOSE] or model.screen == GameSession.Screen.PAUSED and not show_build_details
	var factor: float = 1.0 if fixed_modal else clampf(minf(dimensions.x / 1280, dimensions.y / 720), 1, 2)
	scale = Vector2.ONE * factor
	size = dimensions / factor
	fonts.ui_scale = float(model.save.settings.get("uiScale", 1))
	if running:
		_button("pause", "Ⅱ", Rect2(size.x - 48, 17, 32, 32))
		_market_action = _button("fieldOpen", "", Rect2(size.x - 314, size.y - 118, 300, 66))
		_market_action.hit_only = true
		if model.relay.enabled:
			_swap_action = _button("swap", "", Rect2(14, size.y - 118, 210, 74))
			_swap_action.hit_only = true
			_auto_action = _button("relayAuto", "", Rect2(224, size.y - 118, 80, 74))
			_auto_action.hit_only = true
			_dash_action = _button("dash", "", Rect2(312, size.y - 118, 116, 41))
			_dash_action.hit_only = true
		if model.run.tutorial.active:
			_tutorial_action = _button("skipTutorial", "跳过教学", Rect2(_tutorial_rect().position + Vector2(292, 82), Vector2(74, 27)))
		_update_running_controls()
	elif model.screen == GameSession.Screen.RELAY:
		RelayView.controls(self)
	elif model.screen == GameSession.Screen.UPGRADE:
		_build_upgrade()
	elif model.screen == GameSession.Screen.FIELD_SHOP:
		_build_market()
	elif model.screen == GameSession.Screen.PAUSED:
		if show_build_details:
			var rect: Rect2 = WorkshopPage.frame(size)
			var capacity: int = WorkshopPage.page_size(rect)
			var pages: int = maxi(1, ceili(float(model.run.upgrades.size()) / capacity))
			_build_page = clampi(_build_page, 0, pages - 1)
			_button("buildInfo", "返回暂停", Rect2(rect.end.x - 132, rect.end.y - 43, 116, 30))
			if _build_page > 0:
				_button("buildPage:" + str(_build_page - 1), "上一页", Rect2(rect.position.x + 18, rect.end.y - 43, 100, 30))
			if _build_page + 1 < pages:
				_button("buildPage:" + str(_build_page + 1), "下一页", Rect2(rect.position.x + 130, rect.end.y - 43, 100, 30))
		else:
			_build_pause()
	else:
		var data: Dictionary = _result_layout()
		var action_width: float = minf(146 if data.compact else 168 * float(data.visualScale), (float(data.width) - float(data.inset) * 2 - 12) / 2)
		var gap: float = 10 if data.compact else 14 * float(data.visualScale)
		_button("restart", "再来一局", Rect2(size.x / 2 - action_width - gap / 2, data.buttonY, action_width, data.buttonH), true)
		_button("menu", "返回主页", Rect2(size.x / 2 + gap / 2, data.buttonY, action_width, data.buttonH))
	queue_redraw()
	if not running:
		var first: Control = null
		for button: Control in _buttons:
			if button is BaseButton and button.disabled:
				continue
			if first == null:
				first = button
			var command: String = "upgrade:" + str(button.option.id) if button is UpgradeCard else str(button.action_id)
			if command == previous and not previous.is_empty():
				_focus_safe.call_deferred(button)
				return
		if first != null:
			_focus_safe.call_deferred(first)


func _draw() -> void:
	if model == null or model.run.is_empty():
		return
	var pixels: Vector2 = get_viewport_rect().size
	var hud_factor: float = clampf(minf(pixels.x / 1280, pixels.y / 720), 1, 2) / scale.x
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE * hud_factor)
	_draw_hud(size.x / hud_factor)
	draw_set_transform(Vector2.ZERO)
	if model.screen == GameSession.Screen.RUNNING:
		_draw_running_hints()
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.06, 0.045, 0.79))
	match model.screen:
		GameSession.Screen.RELAY:
			RelayView.paint(self)
		GameSession.Screen.UPGRADE:
			var narrow: bool = size.y < 600
			var two_rows: bool = size.x < 780 or size.y < 430
			fonts.text(self, "战地改造", Vector2(size.x / 2, 20 if two_rows else 32 if narrow else 48), 20 if two_rows else 28 if narrow else 36, RadioPaint.PAPER_LIGHT, "center", 900)
			if not two_rows:
				var path: String = BuildPaths.for_weapon(model.run.player.weaponId)
				var subtitle: String = "等级 %d · 选择一张改件" % model.run.player.level
				var accent: Color = RadioPaint.MUTED
				if model.build_paths_enabled and not path.is_empty():
					subtitle += "  /  当前武器：%s %d/2" % [BuildPaths.PATHS[path].label, mini(2, BuildPaths.progress(model.run, path))]
					accent = Color(BuildPaths.PATHS[path].color)
				fonts.text(self, subtitle, Vector2(size.x / 2, 61 if narrow else 83), 12 if narrow else 15, accent, "center", 700)
		GameSession.Screen.FIELD_SHOP:
			_draw_market()
		GameSession.Screen.PAUSED:
			if show_build_details:
				WorkshopPage.paint_run(self, _build_page)
			else:
				_draw_pause()
		_:
			_draw_result()


func _button(command: String, caption: String, rect: Rect2, primary: bool = false) -> RadioButton:
	var button := RadioButton.new()
	button.action_id = command
	button.caption = caption
	button.primary = primary
	button.fonts = fonts
	button.position = rect.position
	button.size = rect.size
	button.caption_size = 14 if rect.size.y <= 34 else 17
	button.action_requested.connect(_emit_action)
	button.focus_entered.connect(_remember_focus.bind(command))
	add_child(button)
	button.remove_from_group("native_menu_actions")
	button.add_to_group("native_battle_actions")
	_buttons.append(button)
	return button


func _emit_action(command: String) -> void:
	if command == "buildInfo":
		show_build_details = not show_build_details
		refresh()
		return
	if command.begins_with("buildPage:"):
		_build_page = maxi(0, int(command.trim_prefix("buildPage:")))
		refresh()
		return
	action_requested.emit(command)


func action_regions() -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	for control: Control in _buttons:
		var command: String = "upgrade:" + str(control.option.id) if control is UpgradeCard else str(control.action_id)
		var bounds: Rect2 = control.get_global_transform() * Rect2(Vector2.ZERO, control.size)
		regions.append({"action": command, "x": bounds.position.x, "y": bounds.position.y,
			"w": bounds.size.x, "h": bounds.size.y})
	return regions


func _focus_safe(control: Control) -> void:
	if is_instance_valid(control) and control.is_inside_tree() and control.is_visible_in_tree() and not (control is BaseButton and control.disabled):
		control.grab_focus()


func _build_upgrade() -> void:
	var options: Array = model.run.upgradeOptions
	var two_rows: bool = size.x < 780 or size.y < 430
	var columns: int = 2 if two_rows else 4
	var rows: int = ceili(float(options.size()) / columns)
	var narrow: bool = size.y < 600
	var top: float = 48 if two_rows else 82 if narrow else 124
	var footer: float = 40 if two_rows else 55 if narrow else 86
	var gap: float = 8 if two_rows else 14
	var total: float = minf(1340, size.x - (20 if two_rows else 44))
	var width: float = (total - gap * (columns - 1)) / columns
	var height: float = minf(180 if two_rows else 478, (size.y - top - footer - gap * (rows - 1) - 18) / maxi(1, rows))
	for index: int in range(options.size()):
		var card := UpgradeCard.new()
		card.option = options[index]
		card.index = index
		card.level = int(model.run.upgrades.get(card.option.id, 0))
		card.fonts = fonts
		card.catalog = model.catalog
		card.two_rows = two_rows
		card.reduced_motion = bool(model.save.settings.get("reducedMotion", false))
		card.navigation_focus_enabled = _navigation_focus_enabled
		var path: String = BuildPaths.for_card(str(card.option.id))
		if model.build_paths_enabled and not path.is_empty():
			card.path_accent = Color(BuildPaths.PATHS[path].color)
			card.path_equipped = path == BuildPaths.for_weapon(model.run.player.weaponId)
		card.position = Vector2((size.x - total) / 2 + index % columns * (width + gap), top + floori(float(index) / columns) * (height + gap))
		card.size = Vector2(width, height)
		card.action_requested.connect(_emit_action)
		card.focus_entered.connect(_remember_focus.bind("upgrade:" + str(card.option.id)))
		add_child(card)
		_buttons.append(card)
	var salvage: int = mini(18, 4 + floori(float(model.run.player.level) / 2) * 2)
	var salvage_height: float = 27 if two_rows else 36
	var salvage_width: float = minf(250, size.x * 0.44)
	_button("upgradeSalvage", "拆解本轮 · +%d 拾荒币" % salvage,
		Rect2(size.x / 2 - salvage_width / 2, size.y - salvage_height - (5 if two_rows else 12), salvage_width, salvage_height))


func _set_navigation_focus(enabled: bool) -> void:
	if _navigation_focus_enabled == enabled:
		return
	_navigation_focus_enabled = enabled
	for button: Control in _buttons:
		if button is UpgradeCard:
			button.navigation_focus_enabled = enabled
			button.wake_animation()


func _remember_focus(command: String) -> void:
	_last_focused_action = command
	if not _market_cards.is_empty():
		_update_market_note.call_deferred()


func _draw_hud(view_width: float) -> void:
	var run: Dictionary = model.run
	var player: Dictionary = run.player
	RadioPaint.surface(self, Rect2(14, 14, 270, 93), false, true, false, Color("211f1a"))
	fonts.text(self, "LV %d" % player.level, Vector2(27, 31), 13, RadioPaint.GOLD, "left", 900)
	var weapon: Dictionary = model.catalog.parameters("weapons", player.weaponId)
	var entry: Dictionary = run.arsenal[player.weaponId]
	var weapon_name: String = str(weapon.name) + (" %d阶" % entry.tier if int(entry.tier) > 1 else "") + (" +%d" % entry.calibration if int(entry.calibration) > 0 else "")
	var mechanic: Dictionary = _mechanic_status(weapon)
	if not mechanic.is_empty():
		weapon_name += " · %s %d%%" % [mechanic.label, roundi(float(mechanic.value) * 100)]
	fonts.fit(self, weapon_name, Vector2(86, 31), 13, 186, RadioPaint.WHITE, "left", 900, 9)
	draw_rect(Rect2(26, 45, 246, 13), Color("312521"))
	draw_rect(Rect2(26, 45, 246 * clampf(float(player.hp) / float(player.maxHp), 0, 1), 13), Color("b65a3e"))
	fonts.text(self, "%d/%d" % [maxi(0, ceili(float(player.hp))), player.maxHp], Vector2(149, 52), 10, RadioPaint.WHITE, "center", 900)
	draw_rect(Rect2(26, 64, 246, 8), Color("24332e"))
	draw_rect(Rect2(26, 64, 246 * clampf(float(player.xp) / float(player.xpNext), 0, 1), 8), Color("91c4aa"))
	var path: String = BuildPaths.for_weapon(player.weaponId)
	var rank: int = BuildPaths.progress(run, path)
	var wave: int = 1 + floori(float(run.elapsed) / WorkshopRules.WAVE_SECONDS)
	if model.build_paths_enabled and not path.is_empty():
		var accent := Color(BuildPaths.PATHS[path].color)
		var track: String = "%s %d/2" % [BuildPaths.PATHS[path].label, mini(2, rank)]
		var segments: int = 2
		var filled: int = mini(2, rank)
		if rank >= 2:
			segments = BuildPaths.cadence(run, player.weaponId)
			filled = int(run.mechanics.weaponShotCounter) % segments
			track = "%s · 充能 %d/%d" % [BuildPaths.PATHS[path].label, filled, segments]
		fonts.fit(self, track, Vector2(26, 86), 12, 173, accent, "left", 900, 10)
		for index: int in range(segments):
			draw_rect(Rect2(202 + 18 * index, 83, 14, 5), accent if index < filled else Color("524a3c"))
	else:
		fonts.fit(self, "地下中继站" if model.station != null else model.catalog.parameters("maps", run.mapId).name, Vector2(26, 86), 10, 246, RadioPaint.MUTED, "left", 800, 9)
	RadioPaint.surface(self, Rect2(view_width / 2 - 86, 12, 172, 58), false, true)
	var timer: String = "∞ " + _time(run.elapsed) if run.endless else "加时 " + _time(run.overtime) if float(run.elapsed) >= float(run.duration) else _time(float(run.duration) - float(run.elapsed))
	if model.station != null:
		timer = "%d / 6" % (model.station.index + 1)
	fonts.text(self, timer, Vector2(view_width / 2, 33), 23, RadioPaint.WHITE, "center", 900)
	var objective: String = "连续生存 · 首领击败 %d" % run.bossesDefeated if run.endless else "前往撤离区" if run.extraction.active else "最终攻势" if run.get("finalWaveAnnounced", false) else str(model.catalog.parameters("modes", run.modeId).objective)
	if model.station != null:
		objective = RunSimulation.Station.NAMES[model.station.index]
		if model.station.index == 2 and model.station.cleared:
			objective = "泵房支线" if model.station.pump != RunSimulation.Station.Pump.UNVISITED else "检修岔口"
	fonts.text(self, objective, Vector2(view_width / 2, 55), 11, RadioPaint.MUTED, "center", 900)
	var wave_notice: Dictionary = run.get("waveNotice", {})
	if (_wave_notice_visible() and int(run.activeBosses) == 0
			and not _combine_signal_notice()):
		var notice: String = "第%d轮完成" % int(wave_notice.completed)
		if not wave_notice.names.is_empty():
			notice += " · 解锁%d项战地改件" % wave_notice.names.size()
		fonts.fit(self, notice, Vector2(view_width / 2, 84), 13, minf(520, view_width * 0.6), RadioPaint.GOLD, "center", 800, 11)
	RadioPaint.surface(self, Rect2(view_width - 184, 14, 170, 73), false, true)
	fonts.text(self, "击败 %d" % run.kills, Vector2(view_width - 170, 31), 13, RadioPaint.WHITE, "left", 900)
	fonts.text(self, "拾荒币 %d" % run.scrap, Vector2(view_width - 170, 52), 12, RadioPaint.GOLD, "left", 900)
	fonts.fit(self, "剩余守卫 %d" % model.enemies.size() if model.station != null else "尸潮 %d  /  威胁 %d" % [wave, run.threatLevel],
		Vector2(view_width - 170, 72), 10, 142, RadioPaint.MUTED, "left", 800, 9)
	for enemy: Dictionary in model.enemies:
		if not enemy.active or not enemy.boss:
			continue
		var width: float = minf(430, view_width * 0.42)
		var definition: Dictionary = model.bosses.definition_for(model, enemy)
		RadioPaint.surface(self, Rect2(view_width / 2 - width / 2, 76, width, 42), false, true, false, Color("211815"))
		var phase_index: int = maxi(0, int(enemy.bossPhase) - 1)
		var phase_label: String = str(definition.phases[mini(phase_index, definition.phases.size() - 1)].label) if not definition.is_empty() else "阶段 %d" % (phase_index + 1)
		fonts.text(self, "%s · %s" % [definition.get("name", enemy.type), phase_label], Vector2(view_width / 2, 89), 12, RadioPaint.PAPER_LIGHT, "center", 900)
		draw_rect(Rect2(view_width / 2 - width / 2 + 12, 100, width - 24, 8), Color("321b18"))
		draw_rect(Rect2(view_width / 2 - width / 2 + 12, 100, (width - 24) * clampf(float(enemy.hp) / float(enemy.maxHp), 0, 1), 8), Color("b65a3e"))
		break


func _route_strip(route: RunSimulation.Station) -> void:
	var base := Vector2(14, 170)
	RadioPaint.surface(self, Rect2(base, Vector2(270, 39)))
	for i: int in range(6):
		var c: Vector2 = base + Vector2(19 + i * 31, 19)
		var done: bool = i < route.index or (route.index == i and route.cleared)
		if i < 5:
			draw_line(c, c + Vector2(31, 0), RadioPaint.COPPER if done else Color("574e3d"), 2)
		draw_circle(c, 11, RadioPaint.PAPER if i == route.index else Color("42533d") if done else Color("171914"))
		fonts.text(self, str(i + 1), c, 11, RadioPaint.INK if i == route.index else RadioPaint.PAPER, "center", 900)
	var note: String = ["泵房支线", "精英战", "藏室已开", "密藏已取"][route.pump]
	if route.index > 2 and route.pump != RunSimulation.Station.Pump.LOOTED:
		note = "主线"
	fonts.fit(self, note, base + Vector2(258, 19), 12, 72, RadioPaint.GOLD, "right", 800)


func _draw_running_hints() -> void:
	var run: Dictionary = model.run
	var settings: Dictionary = model.save.settings
	if model.station != null:
		_route_strip(model.station)
		var order := Rect2(14, 116, 270, 50)
		RadioPaint.surface(self, order, true)
		fonts.fit(self, model.station.goal(), order.get_center(), 16, 245, RadioPaint.INK, "center", 900)
	else:
		_draw_field_operation()
	RelayView.hud(self)
	if settings.showControlHints:
		var hint_width: float = minf(530 if _using_gamepad else 570, size.x - 28)
		RadioPaint.surface(self, Rect2(14, size.y - 35, hint_width, 23))
		var aim: String = "自动锁敌" if settings.autoAim else "RS 瞄准" if _using_gamepad else "鼠标瞄准"
		var fire: String = "自动射击" if settings.autoFire else "RT / RB 射击" if _using_gamepad else "左键 / 空格射击"
		fonts.fit(self, ("手柄  LS 移动" if _using_gamepad else "键鼠  WASD 移动") + "  ·  " + aim + "  ·  " + fire + ("  ·  Menu 暂停" if _using_gamepad else "  ·  Esc 暂停"),
			Vector2(24, size.y - 23), 10, hint_width - 20, RadioPaint.MUTED, "left", 700, 8)
	var primary: Dictionary = {}
	for item: Dictionary in model.interactives:
		if item.active and item.type == "tradePost":
			primary = item
			break
	if not primary.is_empty() or _market_action.visible:
		var interact: bool = _market_action.visible
		RadioPaint.surface(self, Rect2(size.x - 314, size.y - 118, 300, 66), interact, interact,
			interact, RadioPaint.PAPER_LIGHT if interact else Color("282a23ec"))
		var key: String = "A" if _using_gamepad else SettingsPage.key_label(str(model.save.keyBindings.get("interact", "Enter")))
		var label: String = "塔台支援"
		if not primary.is_empty():
			label = "余火交易站 · " + _compass_heading(Vector2(primary.x, primary.y) - Vector2(run.player.x, run.player.y))
		match _interaction:
			RunSimulation.Interaction.DEPLOY:
				label = "确认部署 · Esc/B取消" if run.placement.valid else str(run.placement.reason)
			RunSimulation.Interaction.EXTRACT:
				label = key + " · 请求撤离"
			RunSimulation.Interaction.SALVAGE:
				label = key + " · 选回收箱，放弃支援"
			RunSimulation.Interaction.SUPPORT:
				label = key + " · 选支援箱，放弃回收"
			RunSimulation.Interaction.TRADE:
				label = key + " · 进入交易站"
			RunSimulation.Interaction.RECOVER:
				label = key + " · 回收附近塔台"
		fonts.fit(self, label, Vector2(size.x - 302, size.y - 100), 14, 274, RadioPaint.INK if interact else RadioPaint.WHITE, "left", 900, 11)
		var deploy_key: String = "Y" if _using_gamepad else SettingsPage.key_label(str(model.save.keyBindings.get("deployTurret", "KeyT")))
		var capacity: int = model.catalog.metadata.survival.turret.maxCount
		fonts.text(self, "塔台 %d/%d · 库存 %d · %s 部署" % [run.structures.size(), capacity, run.turretKits, deploy_key], Vector2(size.x - 302, size.y - 75), 12, RadioPaint.INK if interact else RadioPaint.MUTED, "left", 700)
	if run.tutorial.active:
		var steps: Array = model.catalog.metadata.tutorialSteps
		var step: Dictionary = steps[int(run.tutorial.stepIndex)]
		var rect: Rect2 = _tutorial_rect()
		RadioPaint.surface(self, rect, false, true)
		fonts.text(self, "荒原手册  %d/%d" % [int(run.tutorial.stepIndex) + 1, steps.size()], rect.position + Vector2(14, 17), 11, RadioPaint.GOLD, "left", 800)
		fonts.text(self, step.title, rect.position + Vector2(14, 40), 20, RadioPaint.PAPER_LIGHT, "left", 900)
		var detail: String = step.detail
		if step.id == "fire":
			detail = ("射程内自动锁敌" if settings.autoAim else "使用鼠标或右摇杆瞄准") + "；" + ("武器自动射击" if settings.autoFire else "使用射击键开火") + "，完成3次攻击。"
		fonts.fit(self, detail, rect.position + Vector2(14, 66), 11, rect.size.x - 28, RadioPaint.MUTED, "left", 700, 9)
		draw_rect(Rect2(rect.position + Vector2(14, 88), Vector2(rect.size.x - 112, 8)), Color("161512"))
		draw_rect(Rect2(rect.position + Vector2(14, 88), Vector2((rect.size.x - 112) * clampf(float(run.tutorial.progress) / float(step.target), 0, 1), 8)), RadioPaint.GOLD)
		fonts.text(self, ("%.1f / %.1f" if float(step.target) < 3 else "%d / %d") % [minf(float(step.target), float(run.tutorial.progress)), step.target], rect.position + Vector2(14, 105), 9, RadioPaint.MUTED, "left", 700)
	if settings.showFps:
		var top: float = _tutorial_rect().end.y + 6 if run.tutorial.active else 94.0
		var rect := Rect2(size.x - 202, top, 188, 72)
		RadioPaint.surface(self, rect)
		fonts.text(self, "FPS %d" % Engine.get_frames_per_second(), rect.position + Vector2(10, 14), 10, Color("91c4aa"), "left", 700)
		fonts.text(self, "敌人 %d  弹体 %d  拾取 %d" % [model.enemies.size(), model.projectiles.size() + model.enemy_shots.size(), model.pickups.size()], rect.position + Vector2(10, 33), 9, RadioPaint.PAPER, "left", 600)
		fonts.text(self, "输入 " + ("手柄" if _using_gamepad else "键鼠"), rect.position + Vector2(10, 53), 9, RadioPaint.MUTED, "left", 600)


func _draw_field_operation() -> void:
	var operation: FieldOperation = model.field_operation
	if operation.phase == FieldOperation.Phase.DISABLED:
		return
	var elapsed: float = model.run.elapsed
	var accent: Color = RadioPaint.SIGNAL
	var title: String = "战地信标"
	var detail: String = "距上线 %s" % _time(ceilf(FieldOperation.SIGNAL_AT - elapsed))
	var hint: String = ""
	var choice: String = ""
	var show_progress: bool = false
	var offset: Vector2
	if operation.marker_visible():
		var player := Vector2(model.run.player.x, model.run.player.y)
		var waypoint: Vector2 = operation.route_waypoint(model)
		offset = waypoint - player
		title = operation.title
		var where: String = _bearing(offset, operation.contains_player(model)) if waypoint == operation.position else _compass_heading(offset) + "绕行"
		match operation.phase:
			FieldOperation.Phase.CALIBRATING:
				detail = "圈内击杀 +%d 秒 · %.0f%%" % [FieldOperation.CLEAR_BONUS, operation.progress() * 100] if operation.contested else "%s · 校准 %.0f%%" % [where, operation.progress() * 100]
				hint = "守圈 %d 秒 · +%d 币" % [operation.hold_required, operation.reward]
				if not operation.caches.is_empty():
					hint += "及补给二选一"
				show_progress = true
			FieldOperation.Phase.READY:
				accent = RadioPaint.SIGNAL_READY
				detail = operation.receipt if not operation.receipt.is_empty() else "校准完成 · +%d 拾荒币" % operation.reward
				hint = where + (" · %s 后可撤离" % _time(ceilf(FieldOperation.EXTRACTION_AT - elapsed)) if elapsed < FieldOperation.EXTRACTION_AT else " · 可撤离")
				var brief: Dictionary = operation.extraction_brief(model)
				if not brief.is_empty():
					detail = "撤离结算 · 基础 %d 铜币" % brief.copper
					choice = "留下 · 首领已到" if brief.bossActive else "留下 · 首领约 %d 秒后抵达" % brief.bossSeconds
			FieldOperation.Phase.EXTRACTING:
				accent = RadioPaint.SIGNAL_READY
				detail = "区域被占 · 撤离暂停" if operation.contested else "正在撤离 · %.1f 秒" % maxf(0, FieldOperation.EXTRACTION_HOLD - operation.hold)
				hint = "离开范围可取消撤离"
				show_progress = true
	if operation.contested:
		accent = RadioPaint.SIGNAL_CONTESTED
	if _combine_signal_notice():
		var wave: Dictionary = model.run.waveNotice
		choice = "第 %d 轮完成" % wave.completed
		if not wave.names.is_empty():
			choice += " · 新改件 %d 项" % wave.names.size()
	var rect := Rect2(14, 116, 270, (46 if hint.is_empty() else 76) + (18 if not choice.is_empty() else 0))
	RadioPaint.surface(self, rect, false, false, false, Color("1b2720"))
	draw_rect(Rect2(rect.position + Vector2(4, 7), Vector2(2, rect.size.y - 14)), accent)
	var center: Vector2 = rect.position + Vector2(30, 23 if hint.is_empty() else 32)
	if operation.marker_visible():
		_draw_compass(center, offset, accent, operation.contains_player(model))
	else:
		draw_texture_rect(WorldView.SIGNAL_ART, Rect2(center - Vector2(17, 17), Vector2(34, 34)), false)
	fonts.fit_ellipsized(self, title, rect.position + Vector2(55, 14), 14, 203, accent, 900)
	fonts.fit_ellipsized(self, detail, rect.position + Vector2(55, 32 if hint.is_empty() else 35),
		12, 203, RadioPaint.WHITE, 800)
	if not hint.is_empty():
		fonts.fit_ellipsized(self, hint, rect.position + Vector2(55, 55), 11, 203, RadioPaint.MUTED, 700)
	if show_progress:
		draw_rect(Rect2(rect.position + Vector2(13, 66), Vector2(244, 4)), Color("3d463a"))
		draw_rect(Rect2(rect.position + Vector2(13, 66), Vector2(244 * operation.progress(), 4)), accent)
	if not choice.is_empty():
		fonts.fit_ellipsized(self, choice, rect.position + Vector2(55, rect.size.y - 12),
			11, 203, RadioPaint.GOLD, 800)
	if operation.offers_available():
		_draw_supply_routes(operation, rect.position + Vector2(0, rect.size.y + 4))


func _wave_notice_visible() -> bool:
	var wave: Dictionary = model.run.get("waveNotice", {})
	return not wave.is_empty() and float(model.run.elapsed) - float(wave.at) < 3.0


func _combine_signal_notice() -> bool:
	return (_wave_notice_visible() and int(model.run.waveNotice.completed) == 1
		and model.field_operation.marker_visible())


func _bearing(offset: Vector2, inside: bool) -> String:
	if inside:
		return "已到达"
	var nav: FlowNavigation = model.navigations.medium
	return "%s %.1f 格" % [_compass_heading(offset), offset.length() / nav.cell_size]


func _draw_compass(center: Vector2, offset: Vector2, accent: Color, inside: bool) -> void:
	draw_circle(center, 18, Color("111914"))
	draw_arc(center, 17, 0, TAU, 40, Color(accent, 0.55), 1.5)
	for axis: Vector2 in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		draw_line(center + axis * 14, center + axis * 18, accent, 2)
	if inside:
		draw_circle(center, 8, accent, false, 2)
		draw_circle(center, 3, accent)
		return
	var forward: Vector2 = offset.normalized()
	var side: Vector2 = forward.orthogonal()
	draw_colored_polygon(PackedVector2Array([center + forward * 13, center - forward * 9 + side * 8,
		center - forward * 5, center - forward * 9 - side * 8]), accent)


func _draw_supply_routes(operation: FieldOperation, origin: Vector2) -> void:
	var player := Vector2(model.run.player.x, model.run.player.y)
	var expanded: bool = float(model.run.elapsed) - operation.calibrated_at < 8
	for location: Vector2 in operation.caches.values():
		if location.distance_squared_to(player) <= 155 * 155:
			expanded = true
	RadioPaint.surface(self, Rect2(origin, Vector2(270, 114 if expanded else 42)), false, false, false, Color("1b201e"))
	if not expanded:
		var x: float = 7
		for kind: FieldOperation.Cache in operation.caches:
			var point: Vector2 = origin + Vector2(x, 5)
			var offset: Vector2 = operation.caches[kind] - player
			var name_text: String = "回收" if kind == FieldOperation.Cache.SALVAGE else "支援"
			draw_texture_rect(RadioPaint.CACHE_ART[kind], Rect2(point, Vector2(30, 30)), false)
			fonts.fit_ellipsized(self, name_text + " " + _bearing(offset, false), point + Vector2(33, 15),
				11, 97, RadioPaint.CACHE_COLORS[kind], 800)
			x += 131
		return
	var gain: Vector2i = operation.salvage_preview(model)
	fonts.text(self, "补给二选一", origin + Vector2(12, 14), 12, RadioPaint.PAPER_LIGHT, "left", 900)
	fonts.text(self, "靠近确认 · 可跳过", origin + Vector2(257, 14), 11, RadioPaint.MUTED, "right", 700)
	var y: float = 26
	var near: FieldOperation.Cache = operation.nearby_cache(model)
	for kind: FieldOperation.Cache in operation.caches:
		var point: Vector2 = origin + Vector2(7, y)
		var color: Color = RadioPaint.CACHE_COLORS[kind]
		var offset: Vector2 = operation.caches[kind] - player
		draw_rect(Rect2(point, Vector2(256, 39)), Color(color, 0.17 if near == kind else 0.055))
		draw_rect(Rect2(point, Vector2(2, 39)), color)
		draw_texture_rect(RadioPaint.CACHE_ART[kind], Rect2(point + Vector2(6, 1), Vector2(36, 36)), false)
		var salvage: bool = kind == FieldOperation.Cache.SALVAGE
		var title: String = "全域回收" if salvage else "应急支援"
		var effect: String = "全图合计 · +%d 经验 / +%d 币" % [gain.x, gain.y]
		if not salvage:
			var extra: String = "满仓折 %d 币" % FieldOperation.SPARE_SCRAP if model.structures.at_capacity(model) else "塔台套件 +1"
			var heal: int = ceili(operation.support_heal(model))
			effect = "生命 +%d · %s" % [heal, extra] if heal > 0 else "生命已满 · " + extra
		fonts.text(self, title, point + Vector2(46, 11), 12, color, "left", 900)
		fonts.text(self, _bearing(offset, near == kind), point + Vector2(249, 11), 11, color, "right", 800)
		fonts.fit_ellipsized(self, effect, point + Vector2(46, 29), 11, 206, RadioPaint.WHITE, 700)
		y += 43


func _compass_heading(offset: Vector2) -> String:
	var sector: int = posmod(floori(offset.angle() / (PI / 4) + 0.5), 8)
	return ["东", "东南", "南", "西南", "西", "西北", "北", "东北"][sector]


func _tutorial_rect() -> Rect2:
	var boss: bool = false
	for enemy: Dictionary in model.enemies:
		if enemy.active and enemy.boss:
			boss = true
			break
	return Rect2(size.x - minf(380, size.x - 28) - 14, 126 if boss else 96, minf(380, size.x - 28), 116)


func _mechanic_status(weapon: Dictionary) -> Dictionary:
	var state: Dictionary = model.run.mechanics
	match str(weapon.get("mechanicId", "")):
		"heat_ramp":
			return {"label": "热量", "value": float(state.heat) / 10}
		"steady_cycle":
			return {"label": "稳压", "value": float(int(state.weaponShotCounter) % 4) / 4}
		"sixth_chamber":
			return {"label": "膛室", "value": float(int(state.weaponShotCounter) % 6) / 6}
		"arc_overload":
			return {"label": "过载", "value": float(int(state.weaponShotCounter) % 3) / 3}
	if int(state.chargedShots) > 0:
		return {"label": "充能", "value": 1.0}
	return {}


func _market_layout(item_count: int, needs_manual: bool) -> Dictionary:
	var compact: bool = size.x < 1100 or size.y < 630
	var columns: int = 2 if size.x < 780 else 3
	var rows: int = 2 if item_count > columns or needs_manual and item_count == columns else 1
	var maximum_height: float = (516 if compact else 610) if rows == 2 else 390
	var dimensions := Vector2(minf(1140, size.x - 32), minf(maximum_height, size.y - 24))
	var rect := Rect2((size - dimensions) / 2, dimensions)
	var pad: float = 16 if compact else 26
	var gap: float = 10 if compact else 14
	var card_size := Vector2((dimensions.x - pad * 2 - gap * (columns - 1)) / columns,
		(dimensions.y - 120 - 86 - gap * (rows - 1)) / rows)
	return {"rect": rect, "pad": pad, "compact": compact,
		"columns": columns, "gap": gap, "cardSize": card_size}


func _market_card_rect(layout: Dictionary, index: int) -> Rect2:
	var rect: Rect2 = layout.rect
	var dimensions: Vector2 = layout.cardSize
	var columns: int = layout.columns
	var gap: float = layout.gap
	return Rect2(rect.position + Vector2(float(layout.pad) + index % columns * (dimensions.x + gap),
		120 + floori(float(index) / columns) * (dimensions.y + gap)), dimensions)


func _build_market() -> void:
	if not model.run.fieldMarket.get("pendingWeaponChange", {}).is_empty():
		_build_weapon_confirmation()
		return
	var market: Dictionary = model.run.fieldMarket
	var tab: String = str(market.get("tab", "stock"))
	var all: Array = []
	if tab == "stock":
		all = market.get("stock", [])
	elif tab == "arsenal":
		for id: String in model.run.arsenal:
			all.append("weapon:" + id)
	else:
		for id: String in model.catalog.all("fieldGoods"):
			if model.catalog.parameters("fieldGoods", id).get("tab", "supplies") == tab and id not in FieldMarket.ROTATING_GOODS:
				all.append("good:" + id)
	# Keep the counter and footer fixed while offers are purchased or refreshed.
	var layout: Dictionary = _market_layout(6 if tab == "stock" else all.size(), tab == "support")
	_market_frame = layout
	var frame: Rect2 = layout.rect
	var pad: float = layout.pad
	var tab_width: float = (frame.size.x - pad * 2 - 30) / MARKET_TABS.size()
	for index: int in range(MARKET_TABS.size()):
		var item: Array = MARKET_TABS[index]
		_button("fieldTab:" + str(item[0]), item[1],
			Rect2(frame.position + Vector2(pad + index * (tab_width + 10), 74), Vector2(tab_width, 33)), tab == item[0])
	var page_size: int = int(layout.columns) * 2
	var pages: int = maxi(1, ceili(float(all.size()) / page_size))
	var page: int = mini(pages - 1, int(market.get("page", 0)))
	var ids: Array = all.slice(page * page_size, (page + 1) * page_size)
	var card_width: float = layout.cardSize.x
	for index: int in range(ids.size()):
		var offer: String = ids[index]
		var gun: bool = offer.begins_with("weapon:")
		var id: String = offer.get_slice(":", 1)
		var item: Dictionary = model.catalog.parameters("weapons" if gun else "fieldGoods", id)
		var state: Dictionary = model.arsenal.state(model, id) if gun else model.field_market.state(model, id)
		var rect: Rect2 = _market_card_rect(layout, index)
		var point: Vector2 = rect.position
		_market_cards.append({"rect": rect, "item": item, "state": state, "gun": gun})
		var button_width: float = minf(145, (card_width - 28) / 2)
		var by: float = rect.end.y - 40
		if gun:
			if int(state.tier) == 0:
				var label: String = "%d币 · 购入" % state.price if state.status == "available" else "还差%d币" % ceili(float(state.price) - float(model.run.scrap))
				var buy_button: RadioButton = _button("arsenalBuy:" + id, label, Rect2(point.x + card_width - button_width - 10, by, button_width, 30), state.status == "available")
				buy_button.disabled = state.status != "available"
				var credit: int = model.arsenal.recycle_value(model, model.run.player.weaponId)
				if credit > 0:
					var net: int = int(state.price) - credit
					var trade_label: String = "%d币 · 换购" % net if net >= 0 else "换购返 %d币" % -net
					var trade: RadioButton = _button("arsenalTrade:" + id, trade_label, Rect2(point.x + 10, by, button_width, 30))
					trade.disabled = float(model.run.scrap) < net
			else:
				var hold_width: float = (card_width - 36) / 3
				var equipped: RadioButton = _button("arsenalEquip:" + id, "已装备" if state.status == "equipped" else "装备", Rect2(point.x + 10, by, hold_width, 30), state.status == "equipped")
				equipped.disabled = state.status == "equipped"
				var improve: RadioButton = _button("arsenalImprove:" + id, "已达4阶" if int(state.tier) >= 4 else "升阶 %d" % state.upgradePrice, Rect2(point.x + 18 + hold_width, by, hold_width, 30))
				improve.disabled = not state.canUpgrade
				var sale: RadioButton = _button("arsenalSell:" + id, "回收 %d" % model.arsenal.recycle_value(model, id), Rect2(point.x + 26 + hold_width * 2, by, hold_width, 30))
				sale.disabled = model.run.arsenal.size() <= 1
		else:
			var labels: Dictionary = {"fullHealth": "生命已满", "capacity": "已达4座", "capped": "属性已满", "soldOut": "本局已满", "cooldown": "%d秒补货" % ceili(float(state.get("remaining", 0))), "insufficient": "还差%d币" % int(state.get("difference", 0))}
			var buy_good: RadioButton = _button("fieldBuy:" + id, "%d币 · 购买" % state.price if state.affordable else labels.get(state.status, "不可用"), Rect2(point.x + card_width - button_width - 10, by, button_width, 30), state.affordable)
			buy_good.disabled = not state.affordable
	if pages > 1:
		_button("fieldPage:%d" % ((page + 1) % pages), "下一页 %d/%d ›" % [page + 1, pages], Rect2(frame.position.x + pad, frame.end.y - 77, 146, 26))
	if tab == "stock":
		var price: int = model.field_market.refresh_price(model)
		var reroll: RadioButton = _button("fieldRefresh", "刷新 · %d币" % price,
			Rect2(frame.end.x - pad - 350, frame.end.y - 60, 172, 40))
		reroll.disabled = float(model.run.scrap) < price
	_button("fieldClose", "返回战斗", Rect2(frame.end.x - pad - 166, frame.end.y - 60, 166, 40), true)


func _market_note() -> String:
	var owner: Control = get_viewport().gui_get_focus_owner()
	var pointer: Vector2 = _market_pointer
	for card: Dictionary in _market_cards:
		var box: Rect2 = card.rect
		if _navigation_focus_enabled:
			if not owner is RadioButton or not box.has_point(owner.position + owner.size / 2):
				continue
		elif not box.has_point(pointer):
			continue
		var item: Dictionary = card.item
		if card.gun:
			var preview: Dictionary = model.arsenal.relay_preview(model, item.id)
			if not preview.is_empty() and preview.before != preview.after:
				return "%s · 直接装备后：%s" % [item.name, _relay_pair_label(preview.after)]
			return str(item.name) + "   /   " + " · ".join(ItemPresentation.weapon_summary(item))
		return str(item.name) + "   /   " + str(item.detail)
	return ""


func _draw_market() -> void:
	if not model.run.fieldMarket.get("pendingWeaponChange", {}).is_empty():
		_draw_weapon_confirmation()
		return
	var layout: Dictionary = _market_frame
	var frame: Rect2 = layout.rect
	var pad: float = layout.pad
	var compact: bool = layout.compact
	var market: Dictionary = model.run.fieldMarket
	var tab: String = str(market.get("tab", "stock"))
	RadioPaint.surface(self, frame, false, true, false, Color("222a24"))
	draw_rect(Rect2(frame.position + Vector2(pad, 10), Vector2(frame.size.x - pad * 2, 2)), Color("9c7650"))
	RadioPaint.radio_mark(self, frame.position + Vector2(pad, 19), RadioPaint.COPPER, 1.12)
	fonts.text(self, "余火交易站", frame.position + Vector2(pad + 39, 34),
		24 if compact else 29, RadioPaint.PAPER_LIGHT, "left", 900)
	var subtitle: String = {
		"stock": "第 %d 批到货  /  已刷新 %d 次  /  每战斗%d秒进货" % [maxi(1, int(market.get("shipmentWave", 0)) + 1), int(market.get("rerolls", 0)), WorkshopRules.WAVE_SECONDS],
		"arsenal": "升阶提高基础伤害  /  回收按本局投入折算",
		"supplies": "恢复生命、强化属性，或调校当前武器",
		"support": "购买塔台套件，补充部署库存",
	}.get(tab, "")
	if not _market_readout.is_empty():
		subtitle = _market_readout
	fonts.fit(self, subtitle, frame.position + Vector2(pad, 58), 12 if compact else 14,
		frame.size.x - pad * 2 - 200, RadioPaint.MUTED, "left", 700, 10)
	var wallet := Rect2(frame.end.x - pad - 178, frame.position.y + 20, 178, 42)
	RadioPaint.surface(self, wallet, false, false, false, Color("172019"))
	draw_rect(Rect2(wallet.position + Vector2(5, 7), Vector2(2, 28)), RadioPaint.GOLD)
	fonts.text(self, "拾荒币", wallet.position + Vector2(15, 21), 12, RadioPaint.MUTED, "left", 800)
	fonts.fit(self, str(floori(model.run.scrap)), Vector2(wallet.end.x - 12, wallet.position.y + 21),
		22, 104, RadioPaint.GOLD, "right", 900, 14, "mono")
	for card: Dictionary in _market_cards:
		_draw_market_card(card, tab, compact)
	if _market_cards.is_empty():
		fonts.text(self, "本批货物已售完", frame.get_center(), 19, RadioPaint.PAPER, "center", 800)
	if tab == "support" and int(layout.columns) == 3 and _market_cards.size() < 6:
		var manual: Rect2 = _market_card_rect(layout, maxi(2, _market_cards.size()))
		RadioPaint.surface(self, manual, false, false, false, Color("19231e"))
		fonts.text(self, "部署手册", manual.position + Vector2(14, 21), 16 if compact else 20, RadioPaint.PAPER_LIGHT, "left", 900)
		var lines: Array[String] = ["T / Y 开始部署", "空地确认，Esc / B 取消", "靠近后按互动键回收，保留耐久", "工程与维护技能可以强化塔台"]
		for index: int in range(lines.size()):
			fonts.fit(self, lines[index], manual.position + Vector2(14, 49 + index * (17 if compact else 22)),
				11 if compact else 14, manual.size.x - 28, RadioPaint.MUTED, "left", 700, 10)
	var footer_width: float = frame.size.x - pad * 2 - (368 if tab == "stock" else 184)
	var footer := Rect2(frame.position.x + pad, frame.end.y - 45, footer_width, 33)
	draw_line(footer.position, footer.position + Vector2(footer_width, 0), Color("5c5540"))
	fonts.fit_ellipsized(self, str(market.message), footer.position + Vector2(0, 10),
		13, footer_width, RadioPaint.PAPER_LIGHT, 800)
	var hint: String = "计时已暂停 · 换购回收当前武器并结算差价" if tab == "stock" else "计时已暂停 · 消费保留累计拾荒奖励"
	fonts.fit_ellipsized(self, hint, footer.position + Vector2(0, 28), 11, footer_width, RadioPaint.MUTED, 700)


func _draw_market_card(card: Dictionary, tab: String, compact: bool) -> void:
	var rect: Rect2 = card.rect
	var item: Dictionary = card.item
	var state: Dictionary = card.state
	var equipped: bool = state.status == "equipped"
	var path: String = BuildPaths.for_weapon(str(item.id)) if card.gun and model.build_paths_enabled else ""
	var accent: Color = Color("a5c3a5") if not card.gun else RadioPaint.COPPER
	var badge: String = "工程支援" if tab == "support" else "补给与调校"
	var rank: int = 0
	if card.gun:
		badge = "通用武器"
		if not path.is_empty():
			accent = Color(BuildPaths.PATHS[path].color)
			rank = mini(2, BuildPaths.progress(model.run, path))
			badge = "%s %d/2" % [BuildPaths.PATHS[path].label, rank]
	RadioPaint.surface(self, rect, true, true, false, Color("ded0a8") if equipped else Color("cdbb96"))
	var icon_size: float = 54 if compact else 65
	var icon_rect := Rect2(rect.position + Vector2(10, 11), Vector2(icon_size, icon_size + 15))
	RadioPaint.surface(self, icon_rect, false, false, false, Color("242d27"))
	draw_rect(Rect2(icon_rect.position + Vector2(6, 4), Vector2(icon_rect.size.x - 12, 2)), accent)
	var title_x: float = icon_rect.end.x + 10
	var text_width: float = rect.end.x - title_x - 12
	fonts.fit_ellipsized(self, badge, Vector2(title_x, rect.position.y + 18),
		11 if compact else 12, text_width, accent.darkened(0.67), 900)
	fonts.fit_ellipsized(self, str(item.name), Vector2(title_x, rect.position.y + 42),
		18 if compact else 22, text_width, RadioPaint.INK, 900)
	var lines: Array[String] = []
	if card.gun:
		var texture: Texture2D = assets.item_texture("weapon", item.id)
		if texture != null:
			var factor: float = minf((icon_size - 8) / texture.get_width(), (icon_size - 12) / texture.get_height())
			var dimensions: Vector2 = texture.get_size() * factor
			draw_texture_rect(texture, Rect2(icon_rect.get_center() - dimensions / 2, dimensions), false)
		lines.append_array(ItemPresentation.weapon_summary(item))
		if rank >= 2:
			lines.push_front(BuildPaths.attack_details(item, path))
	else:
		var icon_id: String = str(item.id) if tab == "support" else str(item.icon)
		UpgradeGlyph.paint(self, model.catalog, icon_id, icon_rect.get_center(), icon_size - 9)
		lines.assign(str(item.detail).split(" · "))
		if not str(state.preview).is_empty():
			lines.push_front(state.preview)
	for index: int in range(mini(2, lines.size())):
		fonts.fit_ellipsized(self, lines[index], Vector2(title_x, rect.position.y + 63 + index * 16),
			11 if compact else 13, text_width, Color("443826"), 700)
	var separator: float = rect.end.y - 62
	draw_line(Vector2(rect.position.x + 10, separator), Vector2(rect.end.x - 10, separator), Color("9f8c65"))
	if card.gun:
		var note: String = "标价 %d 拾荒币" % state.price
		if int(state.tier) > 0:
			note = "%s · %d阶 · 调校+%d" % ["已装备" if equipped else "备用武器", state.tier, state.calibration]
		if model.relay.enabled and not equipped:
			var pair: String = RelayRules.pair(model.run.player.weaponId, item.id)
			if int(state.tier) > 0:
				note = "%s %d阶 +%d" % ["副武器" if model.relay.spare == item.id else "库存", state.tier, state.calibration]
			else:
				note = "购入接力"
			note += " · " + str(RelayRules.PAIRS[pair][0])
		if not state.switchWarnings.is_empty():
			note += "  /  %d项改件需确认" % state.switchWarnings.size()
		fonts.fit_ellipsized(self, note, Vector2(rect.position.x + 10, rect.end.y - 53), 11 if compact else 12,
			rect.size.x - 20, Color("864126") if not state.switchWarnings.is_empty() else Color("4c4130"), 900)
	else:
		var count: String = "%d/%d 已购买" % [state.count, state.max] if is_finite(float(state.max)) else "可重复购买"
		fonts.fit_ellipsized(self, count, Vector2(rect.position.x + 10, rect.end.y - 53),
			11, rect.size.x - 20, Color("4c4130"), 800)


func _weapon_confirmation_layout() -> Dictionary:
	var pending: Dictionary = model.run.fieldMarket.pendingWeaponChange
	var warnings: Array[Dictionary] = model.arsenal.switch_warnings(model, pending.id)
	var pairing: Dictionary = model.arsenal.relay_preview(model, pending.id, pending.get("sellId", ""))
	var height: float = clampf(270 + warnings.size() * 44, 270, 420)
	var dimensions := Vector2(minf(760, size.x - 40), minf(height, size.y - 40))
	var rect := Rect2((size - dimensions) / 2, dimensions)
	var capacity: int = maxi(1, floori((dimensions.y - (220 if not pairing.is_empty() else 200)) / 44))
	var pages: int = maxi(1, ceili(float(warnings.size()) / capacity))
	var page: int = clampi(int(pending.page), 0, pages - 1)
	return {"rect": rect, "warnings": warnings.slice(page * capacity, (page + 1) * capacity),
		"page": page, "pages": pages, "pending": pending, "pairing": pairing}


func _relay_pair_label(key: String) -> String:
	return "无接力组合" if key.is_empty() else str(RelayRules.PAIRS[key][0])


func _build_weapon_confirmation() -> void:
	var data: Dictionary = _weapon_confirmation_layout()
	var rect: Rect2 = data.rect
	var width: float = minf(250, (rect.size.x - 68) / 2)
	_button("arsenalCancel", "取消 · 保留现有配装", Rect2(rect.position.x + 24, rect.end.y - 62, width, 40), true)
	var current: Dictionary = model.arsenal.state(model, data.pending.id)
	var caption: String = "确认购入 · %d币" % current.price if bool(data.pending.buying) else "确认切换武器"
	if data.pending.has("sellId"):
		var credit: int = model.arsenal.recycle_value(model, data.pending.sellId)
		if data.pending.buying:
			var net: int = int(current.price) - credit
			caption = "确认换购 · 支付%d币" % net if net >= 0 else "确认换购 · 找回%d币" % -net
		else:
			caption = "确认回收 · +%d币" % credit if credit > 0 else "确认回收 · 无折抵"
	_button("arsenalConfirm", caption, Rect2(rect.end.x - 24 - width, rect.end.y - 62, width, 40))
	if int(data.pages) > 1:
		_button("arsenalWarningPage:%d" % posmod(int(data.page) - 1, int(data.pages)), "‹ 上一页",
			Rect2(rect.end.x - 204, rect.position.y + 57, 82, 29))
		_button("arsenalWarningPage:%d" % posmod(int(data.page) + 1, int(data.pages)), "下一页 ›",
			Rect2(rect.end.x - 110, rect.position.y + 57, 82, 29))


func _draw_weapon_confirmation() -> void:
	var data: Dictionary = _weapon_confirmation_layout()
	var rect: Rect2 = data.rect
	RadioPaint.surface(self, rect, false, true, false, Color("272b22"))
	var weapon: Dictionary = model.catalog.parameters("weapons", data.pending.id)
	var title: String = "切换前确认 · " + str(weapon.name)
	if data.pending.has("sellId"):
		var old: Dictionary = model.catalog.parameters("weapons", data.pending.sellId)
		title = "%s → %s" % [old.name, weapon.name] if data.pending.buying else "回收 · " + str(old.name)
	fonts.fit(self, title, rect.position + Vector2(24, 30),
		24, rect.size.x - 48, RadioPaint.PAPER_LIGHT, "left", 900, 16)
	var subhead: String = "以下改件对新武器不完全适用" if not data.warnings.is_empty() else "当前改件可继续使用"
	if data.pending.has("sellId") and data.warnings.is_empty():
		var credit: int = model.arsenal.recycle_value(model, data.pending.sellId)
		subhead = "回收可折抵 %d 拾荒币" % credit if credit > 0 else "本次回收无折抵"
	fonts.fit(self, subhead + (" · %d/%d" % [int(data.page) + 1, data.pages] if int(data.pages) > 1 else ""),
		rect.position + Vector2(24, 73), 14, rect.size.x - (250 if int(data.pages) > 1 else 48), RadioPaint.GOLD, "left", 800, 11)
	for index: int in range(data.warnings.size()):
		var warning: Dictionary = data.warnings[index]
		var point: Vector2 = rect.position + Vector2(24, 108 + index * 44)
		fonts.fit(self, "%s ×%d" % [warning.name, warning.level], point, 15, rect.size.x - 48, RadioPaint.PAPER_LIGHT, "left", 800, 11)
		fonts.fit(self, warning.detail, point + Vector2(0, 20), 12, rect.size.x - 48, RadioPaint.PAPER, "left", 500, 10)
	var reminder: String = "改件保留，装备适用武器即可再次触发对应效果。"
	if data.pending.has("sellId"):
		var sold: Dictionary = model.run.arsenal.get(data.pending.sellId, {})
		reminder = "回收移除武器 %d 阶、调校 +%d · 局内改件保留" % [sold.get("tier", 1), sold.get("calibration", 0)]
	if not data.pairing.is_empty():
		var before: String = _relay_pair_label(data.pairing.before)
		var after: String = _relay_pair_label(data.pairing.after)
		var spare: String = "无副武器" if str(data.pairing.spare).is_empty() else str(model.catalog.parameters("weapons", data.pairing.spare).name)
		var label: String = "%s → %s" % [before, after] if before != after else after
		fonts.fit(self, "接力：%s · 副手：%s" % [label, spare], Vector2(rect.position.x + 24, rect.end.y - 117),
			13, rect.size.x - 48, RadioPaint.GOLD, "left", 800, 10)
	fonts.fit(self, reminder, Vector2(rect.position.x + 24, rect.end.y - 93),
		12, rect.size.x - 48, RadioPaint.MUTED, "left", 600, 10)


func _pause_frame() -> Rect2:
	var dimensions := Vector2(minf(500, size.x - 32), minf(376, size.y - 26))
	return Rect2((size - dimensions) / 2, dimensions)


func _build_pause() -> void:
	var rect: Rect2 = _pause_frame()
	var pad: float = 25
	var width: float = rect.size.x - pad * 2
	var compact: bool = rect.size.y < 355
	var row: float = 37 if compact else 43
	var x: float = rect.position.x + pad
	var y: float = rect.position.y + (78 if compact else 94)
	_button("resume", "继续战斗", Rect2(x, y, width, row + 7), true).camp_symbol = "start"
	_button("pauseSettings", "设置", Rect2(x, y + row + 17, width, row)).camp_symbol = "settings"
	_button("buildInfo", "本局改件与属性", Rect2(x, y + row * 2 + 27, width, row)).camp_symbol = "credits"
	var half: float = (width - 10) / 2
	var lower: float = rect.end.y - row - 50
	_button("restart", "重新开始", Rect2(x, lower, half, row)).camp_symbol = "restart"
	_button("quit", "结算本局", Rect2(x + half + 10, lower, half, row)).camp_symbol = "quit"


func _draw_pause() -> void:
	var rect: Rect2 = _pause_frame()
	var compact: bool = rect.size.y < 355
	var point: Vector2 = rect.position
	RadioPaint.surface(self, rect, false, true, false, Color("202923"))
	draw_line(point + Vector2(25, 12), Vector2(rect.end.x - 25, point.y + 12), Color("977349"))
	RadioPaint.radio_mark(self, point + Vector2(25, 24), RadioPaint.COPPER, 0.85)
	fonts.title(self, "行动暂停", point + Vector2(61, 37 if compact else 44), 28 if compact else 35)
	fonts.text(self, _time(model.run.elapsed), Vector2(rect.end.x - 25, point.y + (39 if compact else 46)),
		21, RadioPaint.PAPER, "right", 900, "mono")
	draw_line(point + Vector2(25, 64 if compact else 76),
		Vector2(rect.end.x - 25, point.y + (64 if compact else 76)), Color("564f3c"))
	if model.field_styles and size.y >= 510:
		var tag := Rect2(rect.position.x, rect.position.y - 56, rect.size.x, 43)
		var current: Array = RunSimulation.Styles.TRAITS[model.run.player.weaponId]
		RadioPaint.surface(self, tag, true)
		fonts.fit(self, "%s  ·  %s" % [current[0], current[1]], tag.get_center(), 15, tag.size.x - 30, RadioPaint.INK, "center", 900)
	if size.y >= 510 and model.field_operation.phase != FieldOperation.Phase.DISABLED:
		var live: bool = model.field_operation.calibrated_at > 0
		var slip := Rect2(rect.position.x, rect.end.y + 12, rect.size.x, 47)
		RadioPaint.surface(self, slip, true, true)
		RadioPaint.paper_clip(self, slip.position + Vector2(11, -4), 23)
		fonts.fit(self, "回音" if live else "遗物", slip.position + Vector2(20, 24), 14, 54, RadioPaint.ORANGE, "left", 900)
		fonts.fit(self, Story.note(model.run.mapId, 2 if live else 1), slip.position + Vector2(78, 24),
			14, slip.size.x - 96, RadioPaint.INK, "left", 700)
	var help: String = "手柄 Menu / B 继续 · A 确认" if _using_gamepad else "P / Esc 继续 · 方向键选择"
	if not model.relay.chips.is_empty():
		help = "芯片   " + RelayView.chip_names(model.relay)
	fonts.fit(self, help,
		Vector2(rect.get_center().x, rect.end.y - 23), 12, rect.size.x - 36,
		RadioPaint.MUTED, "center", 700, 9)


func _result_layout() -> Dictionary:
	var compact: bool = size.y < 600 or size.x < 860
	var visual: float = 1.0 if compact else clampf(size.y / 720, 1, 1.32)
	var width: float = minf(960 * visual, size.x - 34)
	var height: float = minf(600 * visual, size.y - 28)
	var point: Vector2 = (size - Vector2(width, height)) / 2
	var inset: float = 18 if compact else 28 * visual
	var top: float = point.y + (91 if compact else 111 * visual)
	var gap: float = 7 if compact else 12 * visual
	var primary_width: float = (width - inset * 2 - gap * 2) / 3
	var primary_height: float = 70 if compact else 88 * visual
	var body_y: float = top + primary_height + (12 if compact else 18 * visual)
	var button_height: float = 39 if compact else 46 * visual
	var button_y: float = point.y + height - button_height - (13 if compact else 19 * visual)
	var body_height: float = button_y - body_y - (13 if compact else 18 * visual)
	var body_gap: float = 8 if compact else 16 * visual
	var left_width: float = (width - inset * 2 - body_gap) * 0.56
	return {"compact": compact, "visualScale": visual, "width": width, "height": height,
		"point": point, "inset": inset, "top": top, "gap": gap, "primaryW": primary_width,
		"primaryH": primary_height, "bodyY": body_y, "bodyH": body_height, "leftW": left_width,
		"rightX": point.x + inset + left_width + body_gap,
		"rightW": width - inset * 2 - left_width - body_gap,
		"buttonY": button_y, "buttonH": button_height}


func _draw_result() -> void:
	var run: Dictionary = model.run
	var data: Dictionary = _result_layout()
	var compact: bool = data.compact
	var visual: float = data.visualScale
	var point: Vector2 = data.point
	var inset: float = data.inset
	var won: bool = model.screen == GameSession.Screen.RESULT_WIN
	var accent: Color = Color(model.catalog.metadata.palette.cyan if won else model.catalog.metadata.palette.rust)
	RadioPaint.surface(self, Rect2(point, Vector2(data.width, data.height)), false, true, false, Color("232820"))
	RadioPaint.paper_clip(self, point + Vector2(float(data.width) / 2 - 13, 6))
	RadioPaint.radio_mark(self, point + Vector2(inset, 15 if compact else 18 * visual), accent, 0.72 if compact else 0.9 * visual)
	var title: String = "生存记录已归档" if run.result == "retire" else "撤离成功" if won and (run.rule == "extract" or model.field_operation.extracted) else "坚守成功" if won else "尸潮压境" if run.endless else "信号中断"
	if model.station != null:
		title = "中继站已收复" if won else "行动中止" if run.result == "retire" else "中继失守"
	fonts.text(self, title, point + Vector2(inset + (40 if compact else 54 * visual), 35 if compact else 44 * visual),
		27 if compact else 37 * visual, accent, "left", 900, "display")
	fonts.text(self, "SEED %s" % run.seed, point + Vector2(float(data.width) - inset, 31 if compact else 34 * visual),
		9 if compact else 11 * visual, RadioPaint.MUTED, "right", 800, "mono")
	var summary: String = "累计拾荒 %d · 局内消费 %d · 消费不扣结算奖励" % [floori(EconomyRules.earned_scrap(run)), floori(float(run.fieldMarket.spent))]
	if model.field_operation.extracted:
		summary = "%s · 安全撤离 · 累计拾荒 %d" % [model.field_operation.title, floori(EconomyRules.earned_scrap(run))]
	if model.station != null:
		summary = "地下中继站  ·  第 %d / 6 室  ·  %s  ·  接力 %d 次" % [model.station.index + 1,
			RunSimulation.Station.NAMES[model.station.index], model.relay.releases]
	elif model.relay.enabled:
		var extra: String = "已达标" if float(run.elapsed) >= RelayRules.RECORD_AT else "目标 90 秒"
		if model.relay.new_record:
			extra += " · 新纪录"
		summary += "   /   %s · %s · 接力 %d 次" % [RelayRules.CONTRACTS[model.relay.mode][0], extra, model.relay.releases]
	fonts.fit(self, summary, point + Vector2(inset, 70 if compact else 83 * visual), 11 if compact else 14 * visual,
		float(data.width) - inset * 2, RadioPaint.PAPER, "left", 700, 10)
	var primary: Array[Array] = [["存活时间", _time(float(run.elapsed) if run.endless else minf(float(run.elapsed), float(run.duration))), RadioPaint.WHITE],
		["击败感染者", str(int(run.kills)), RadioPaint.WHITE], ["获得铜币", "+%d" % run.payout.copper, Color("dfaa67")]]
	for index: int in range(primary.size()):
		var at: Vector2 = Vector2(point.x + inset + index * (float(data.primaryW) + float(data.gap)), data.top)
		RadioPaint.surface(self, Rect2(at, Vector2(data.primaryW, data.primaryH)), false, false, false, Color("2e2b24"))
		fonts.text(self, primary[index][0], at + Vector2(13, 20 if compact else 24 * visual), 10 if compact else 13 * visual, RadioPaint.MUTED, "left", 800)
		fonts.fit(self, primary[index][1], at + Vector2(13, 49 if compact else 58 * visual), 24 if compact else 31 * visual,
			float(data.primaryW) - 25, primary[index][2], "left", 900, 16, "display")
	draw_rect(Rect2(point.x + inset, data.bodyY, data.leftW, data.bodyH), Color("24231e"))
	draw_rect(Rect2(data.rightX, data.bodyY, data.rightW, data.bodyH), Color("24231e"))
	fonts.text(self, "战况记录", Vector2(point.x + inset + 14, float(data.bodyY) + (19 if compact else 23 * visual)), 13 if compact else 16 * visual, RadioPaint.PAPER, "left", 900)
	var secondary: Array[Array] = [["精英", str(int(run.eliteKills))], ["造成伤害", str(roundi(float(run.damageDealt)))],
		["命中率", "%d%%" % roundi(float(run.accuracy) * 100)], ["最长无伤", _time(run.maxNoHitTime)],
		["武器熟练", "Lv.%d  +%d" % [run.masteryLevel, run.masteryGain]], ["获得金币", "+%d" % run.payout.gold]]
	var row_start: float = float(data.bodyY) + (39 if compact else 49 * visual)
	var row_height: float = (float(data.bodyH) - (46 if compact else 56 * visual)) / secondary.size()
	for index: int in range(secondary.size()):
		var y: float = row_start + index * row_height
		if index > 0:
			draw_rect(Rect2(point.x + inset + 13, y - row_height * 0.48, float(data.leftW) - 27, 1), Color(0.769, 0.698, 0.553, 0.18))
		fonts.text(self, secondary[index][0], Vector2(point.x + inset + 14, y), 10 if compact else 12 * visual, RadioPaint.MUTED, "left", 700)
		fonts.fit(self, secondary[index][1], Vector2(point.x + inset + float(data.leftW) - 15, y), 12 if compact else 15 * visual,
			float(data.leftW) * 0.52, RadioPaint.GOLD if index == 5 else RadioPaint.WHITE, "right", 900, 10)
	if model.relay.enabled:
		var next_y: float = float(data.bodyY) + float(data.bodyH) * 0.45
		var suggestion: String = "医务室 · " + model.station.reward if model.station != null and not model.station.reward.is_empty() else RelayRules.suggestion(model.save)
		if not won and model.relay.releases == 0 and not model.relay.spare.is_empty():
			var pair: Array = RelayRules.PAIRS[model.relay.key(model)]
			suggestion = "下局满能换装 · 用「%s」%s" % [pair[0], RelayRules.PAIR_USE[model.relay.key(model)]]
		fonts.fit_ellipsized(self, suggestion, Vector2(float(data.rightX) + 14, next_y),
			11 if compact else 13 * visual, float(data.rightW) - 28, RelayView.TINT, 800)
	fonts.text(self, "本局新增", Vector2(float(data.rightX) + 14, float(data.bodyY) + (19 if compact else 23 * visual)), 13 if compact else 16 * visual, accent, "left", 900)
	var progression: Array[String] = []
	for stamp: String in model.relay.stamps:
		progression.append("接力收录 · " + str(RelayRules.PAIRS[stamp][0]))
	for reward: Dictionary in run.get("masteryRewards", []):
		progression.append("精通 Lv.%d「%s」" % [reward.level, reward.name])
	for unlock: Dictionary in run.get("unlockRewards", []):
		progression.append("规则「%s」" % unlock.name)
	var reward_y: float = float(data.bodyY) + (43 if compact else 53 * visual)
	if progression.is_empty():
		fonts.fit(self, "本局无新增解锁", Vector2(float(data.rightX) + 14, reward_y), 10 if compact else 13 * visual,
			float(data.rightW) - 28, RadioPaint.MUTED, "left", 700, 9)
	else:
		for index: int in range(mini(3, progression.size())):
			fonts.fit(self, progression[index], Vector2(float(data.rightX) + 14, reward_y + index * (20 if compact else 24 * visual)),
				10 if compact else 13 * visual, float(data.rightW) - 28, RadioPaint.PAPER, "left", 700, 9)
	if not won:
		var advice_y: float = float(data.bodyY) + float(data.bodyH) * 0.56
		fonts.text(self, "复盘建议", Vector2(float(data.rightX) + 14, advice_y), 12 if compact else 15 * visual, RadioPaint.GOLD, "left", 900)
		var advice: Array = run.advice if not run.advice.is_empty() else ["调整站位与装备，再次尝试。"]
		var note_y: float = advice_y + (21 if compact else 27 * visual)
		var characters: int = 20 if compact else 26
		for index: int in range(mini(2, advice.size())):
			var note: String = advice[index]
			while not note.is_empty():
				fonts.fit(self, note.left(characters), Vector2(float(data.rightX) + 14, note_y), 10 if compact else 12 * visual,
					float(data.rightW) - 28, RadioPaint.PAPER, "left", 700, 10)
				note_y += 16 if compact else 19 * visual
				note = note.substr(characters)
			note_y += 4 if compact else 6 * visual
	else:
		if model.field_operation.extracted:
			var operation_y: float = float(data.bodyY) + float(data.bodyH) * 0.56
			fonts.text(self, "信标奖励", Vector2(float(data.rightX) + 14, operation_y),
				12 if compact else 15 * visual, RadioPaint.GOLD, "left", 900)
			var record: String = model.field_operation.receipt
			if record.is_empty():
				record = "已计入本局累计拾荒"
			fonts.fit(self, "+%d 币 · %s" % [model.field_operation.reward, record],
				Vector2(float(data.rightX) + 14, operation_y + (20 if compact else 27 * visual)),
				10 if compact else 13 * visual, float(data.rightW) - 28, RadioPaint.PAPER, "left", 700, 9)
		fonts.fit(self, "行动记录已归档，战利品已入账。", Vector2(float(data.rightX) + 14, float(data.bodyY) + float(data.bodyH) - (22 if compact else 27 * visual)),
			10 if compact else 12 * visual, float(data.rightW) - 28, RadioPaint.MUTED, "left", 700, 9)
