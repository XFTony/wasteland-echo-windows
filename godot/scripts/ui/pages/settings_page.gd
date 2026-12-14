class_name SettingsPage
extends RefCounted
## Menu and pause use the same native controls and persistent settings.

const TABS: Array[Array] = [
	["general", "音频与画面"], ["assists", "战斗与手柄"], ["controls", "按键绑定"],
]
const OPTIONS: Dictionary = {
	"music": ["背景音乐", "range"], "sfx": ["游戏音效", "range"],
	"uiScale": ["界面缩放", "range"], "showFps": ["性能信息", "switch"],
	"screenShake": ["屏幕抖动", "cycle"], "flashes": ["闪光强度", "cycle"],
	"introAnimation": ["启动动画", "switch"], "replayStartup": ["启动画面", "replay"],
	"reducedMotion": ["减少动态", "switch"], "obliqueView": ["斜俯视镜头", "switch"],
	"autoAim": ["自动瞄准", "switch"], "autoFire": ["自动开火", "switch"],
	"showControlHints": ["控制提示", "switch"], "gamepadEnabled": ["手柄输入", "switch"],
	"gamepadVibration": ["手柄震动", "switch"], "gamepadDeadzone": ["摇杆死区", "cycle"],
	"moveUp": ["向上移动", "key"], "moveDown": ["向下移动", "key"],
	"moveLeft": ["向左移动", "key"], "moveRight": ["向右移动", "key"],
	"fire": ["射击", "key"], "pause": ["暂停", "key"], "fullscreen": ["全屏", "key"],
	"restart": ["重新开始", "key"], "quit": ["退出本局", "key"],
	"interact": ["交易／交互", "key"], "deployTurret": ["部署塔台", "key"],
	"upgrade1": ["升级选项 1", "key"], "upgrade2": ["升级选项 2", "key"],
	"upgrade3": ["升级选项 3", "key"], "upgrade4": ["升级选项 4", "key"],
}
const COLUMNS: Array = [
	[
		[["音频", ["music", "sfx"]], ["显示", ["uiScale", "showFps", "obliqueView"]]],
		[["战斗动效", ["screenShake", "flashes"]], ["启动", ["introAnimation", "replayStartup"]]],
	],
	[
		[["战斗辅助", ["autoAim", "autoFire", "showControlHints", "reducedMotion"]]],
		[["手柄", ["gamepadEnabled", "gamepadVibration", "gamepadDeadzone"]]],
	],
	[
		[["移动与射击", ["moveUp", "moveDown", "moveLeft", "moveRight", "fire"]]],
		[["战场操作", ["pause", "fullscreen", "interact", "deployTurret", "restart", "quit"]]],
		[["升级选项", ["upgrade1", "upgrade2", "upgrade3", "upgrade4"]]],
	],
]


static func build(view: MenuView) -> void:
	var data: Dictionary = _layout(view)
	view.page_data = data
	var frame: Rect2 = data.frame
	var pad: float = data.pad
	var compact: bool = data.compact
	var tab_top: float = float(data.top) - 51
	var tab_w: float = minf(167, (frame.size.x - pad * 2 - 16) / TABS.size())
	for index: int in range(TABS.size()):
		var tab: Array = TABS[index]
		view.add_action_button("settingsSection:" + str(tab[0]), tab[1],
			Rect2(frame.position + Vector2(pad + index * (tab_w + 8), tab_top), Vector2(tab_w, 34)),
			index == view.session.settings_section)
	for group: Dictionary in data.groups:
		for row: Dictionary in group.rows:
			_build_row(view, row.id, row.rect, compact)
	var y: float = frame.end.y - pad - 36
	if view.session.settings_section != 1:
		var controls: bool = view.session.settings_section == 2
		view.add_action_button("resetBindings" if controls else "fullscreen", "恢复默认" if controls else "切换全屏",
			Rect2(frame.end.x - pad - 277, y, 130, 36))
	var button: RadioButton = view.add_action_button("back",
		"返回暂停菜单" if view.session.screen == GameSession.Screen.PAUSED else "返回营地",
		Rect2(frame.end.x - pad - 136, y, 136, 36), true)
	button.caption_size = 14


static func paint(view: MenuView) -> void:
	var data: Dictionary = view.page_data
	if not data.has("groups"):
		return
	var frame: Rect2 = data.frame
	var pad: float = data.pad
	var compact: bool = data.compact
	var in_run: bool = view.session.screen == GameSession.Screen.PAUSED
	RadioPaint.surface(view, frame, false, true, false, Color("202923"))
	draw_divider(view, frame.position + Vector2(pad, 11), frame.size.x - pad * 2, Color("977349"))
	RadioPaint.radio_mark(view, frame.position + Vector2(pad, 25 if compact else 30), RadioPaint.COPPER, 0.82)
	view.fonts.title(view, "设置", frame.position + Vector2(pad + 34, 36 if compact else 44), 30 if compact else 36)
	if in_run:
		view.fonts.text(view, "战斗已暂停", Vector2(frame.end.x - pad, frame.position.y + (38 if compact else 46)),
			12, RadioPaint.GOLD, "right", 800)
	elif view.session.settings_section == 1:
		var connected: bool = not Input.get_connected_joypads().is_empty()
		view.fonts.text(view, "手柄已连接" if connected else "未检测到手柄",
			Vector2(frame.end.x - pad, frame.position.y + (38 if compact else 46)), 12,
			Color("9bc7b0") if connected else RadioPaint.MUTED, "right", 800)
	for group: Dictionary in data.groups:
		var bounds: Rect2 = group.rect
		RadioPaint.surface(view, bounds, false, false, false, Color("18211b"))
		view.draw_rect(Rect2(bounds.position + Vector2(10, 9), Vector2(3, 17)), RadioPaint.COPPER)
		view.fonts.text(view, group.title, bounds.position + Vector2(21, 17),
			13 if compact else 15, RadioPaint.PAPER_LIGHT, "left", 900)
		for row: Dictionary in group.rows:
			_paint_row(view, row.id, row.rect, compact)
	var footer_y: float = frame.end.y - pad - 45
	draw_divider(view, Vector2(frame.position.x + pad, footer_y), frame.size.x - pad * 2, Color("564f3c"))
	var message: String = view.session.message
	if message.is_empty():
		if view.session.settings_section == 2:
			message = "选择一项后按下新键。冲突按键会交换，Esc 可取消。"
		elif view.session.settings_section == 1 and in_run:
			message = "手柄已连接" if not Input.get_connected_joypads().is_empty() else "未检测到手柄"
		else:
			message = "设置自动保存" if not in_run else "改动即时生效"
	var reserved: float = 154 if view.session.settings_section == 1 else 297
	view.fonts.fit_ellipsized(view, message, Vector2(frame.position.x + pad, footer_y + 27),
		12 if compact else 13, frame.size.x - pad * 2 - reserved, RadioPaint.MUTED, 700)


static func key_label(code: String) -> String:
	if code.begins_with("Unbound"):
		return "未绑定"
	if code == "Space":
		return "空格"
	if code == "Escape":
		return "Esc"
	if code.begins_with("Key"):
		return code.trim_prefix("Key")
	if code.begins_with("Digit"):
		return code.trim_prefix("Digit")
	return code


static func _layout(view: MenuView) -> Dictionary:
	var compact: bool = view.size.y < 620 or view.size.x < 980
	var short: bool = view.size.y < 480
	var limit: float = [552.0, 447.0, 550.0][view.session.settings_section]
	var available_h: float = view.size.y - (16 if short else 32 if compact else 64)
	var dimensions := Vector2(minf(1096, view.size.x - (34 if compact else 88)),
		minf(limit, available_h))
	var frame := Rect2(Vector2((view.size.x - dimensions.x) / 2,
		(view.size.y - minf(552, available_h)) / 2), dimensions)
	var pad: float = 17 if compact else 26
	var gap: float = 12 if compact else 18
	var columns: Array = COLUMNS[view.session.settings_section]
	var column_w: float = (dimensions.x - pad * 2 - gap * (columns.size() - 1)) / columns.size()
	var top: float = 104 if short else 119 if compact else 137
	var content_h: float = dimensions.y - top - pad - 56
	var header_h: float = 25 if short else 31
	var group_gap: float = 6 if short else 12
	var bounds: Array[Dictionary] = []
	var row_h: float = 54
	for groups: Array in columns:
		var row_count: int = 0
		for group: Array in groups:
			row_count += group[1].size()
		row_h = minf(row_h, (content_h - groups.size() * (header_h + 6) - (groups.size() - 1) * group_gap) / row_count)
	for column: int in range(columns.size()):
		var groups: Array = columns[column]
		var point: Vector2 = frame.position + Vector2(pad + column * (column_w + gap), top)
		for group: Array in groups:
			var keys: Array = group[1]
			var rect := Rect2(point, Vector2(column_w, header_h + keys.size() * row_h + 6))
			var rows: Array[Dictionary] = []
			for index: int in range(keys.size()):
				rows.append({"id": keys[index], "rect": Rect2(point + Vector2(8, header_h + index * row_h),
					Vector2(column_w - 16, row_h))})
			bounds.append({"title": group[0], "rect": rect, "rows": rows})
			point.y = rect.end.y + group_gap
	return {"frame": frame, "pad": pad, "compact": compact, "groups": bounds, "top": top}


static func _build_row(view: MenuView, key: String, rect: Rect2, compact: bool) -> void:
	var kind: String = OPTIONS[key][1]
	var height: float = minf(35 if compact else 38, rect.size.y - 4)
	var y: float = rect.get_center().y - height / 2
	var right: float = rect.end.x - 5
	if kind == "range":
		var small: float = 34 if compact else 38
		var value_w: float = 67 if compact else 76
		var x: float = right - small * 2 - value_w - 8
		view.add_action_button("adjust:" + key + ":-1", "−", Rect2(x, y, small, height))
		if key in ["music", "sfx"]:
			var mute: RadioButton = view.add_action_button("toggle:" + key + "Muted", _value(view, key),
				Rect2(right - small - value_w - 4, y, value_w, height))
			mute.tooltip_text = "点击静音或恢复声音"
		view.add_action_button("adjust:" + key + ":1", "+", Rect2(right - small, y, small, height))
		return
	var width: float = 76 if compact else 103
	if kind == "key":
		var editing: bool = view.session.pending_binding == key
		var caption: String = "请按键" if editing else key_label(view.session.save_data.keyBindings[key])
		view.add_action_button("bind:" + key, caption, Rect2(right - width, y, width, height), editing)
		return
	var button: RadioButton = view.add_action_button("replayStartup" if kind == "replay" else "toggle:" + key,
		_value(view, key), Rect2(right - width, y, width, height))
	button.radio_toggle = kind == "switch"
	if kind == "cycle":
		button.caption += "  ›"
	button.disabled = kind == "replay" and view.session.screen == GameSession.Screen.PAUSED
	if button.disabled:
		button.caption = "营地可用"


static func _paint_row(view: MenuView, key: String, rect: Rect2, compact: bool) -> void:
	var spec: Array = OPTIONS[key]
	var kind: String = spec[1]
	var point := Vector2(rect.position.x + 8, rect.get_center().y)
	draw_divider(view, rect.position + Vector2(0, 1), rect.size.x, Color("3b4436"))
	var width: float = rect.size.x - (170 if kind == "range" else 111)
	var font_size: int = 13 if compact else 15
	view.fonts.fit_ellipsized(view, spec[0], point, font_size, width, RadioPaint.PAPER, 800)
	if kind != "range":
		return
	var field_width: float = 67 if compact else 76
	var small: float = 34 if compact else 38
	var height: float = minf(35 if compact else 38, rect.size.y - 4)
	var right: float = rect.end.x - 5
	var cell := Rect2(right - small - field_width - 4, point.y - height / 2, field_width, height)
	if key == "uiScale":
		RadioPaint.surface(view, cell, false, false, false, Color("222920"))
		view.fonts.text(view, _value(view, key), cell.get_center(), 13, RadioPaint.PAPER, "center", 800)
	var raw: float = float(view.session.save_data.settings[key])
	var level: float = (raw - 0.8) / 0.4 if key == "uiScale" else raw
	if view.session.save_data.settings.get(key + "Muted", false):
		level = 0
	var meter_end: float = cell.position.x - small - 15
	var meter_w: float = minf(110, meter_end - point.x - (90 if compact else 110))
	if meter_w >= 24:
		var meter_x: float = meter_end - meter_w
		view.draw_rect(Rect2(meter_x, point.y - 2, meter_w, 4), Color("3d4336"))
		view.draw_rect(Rect2(meter_x, point.y - 2, meter_w * clampf(level, 0, 1), 4), RadioPaint.COPPER)


static func draw_divider(view: CanvasItem, point: Vector2, width: float, color: Color) -> void:
	view.draw_line(point, point + Vector2(width, 0), color)


static func _value(view: MenuView, key: String) -> String:
	var settings: Dictionary = view.session.save_data.settings
	if key == "replayStartup":
		return "重播"
	var value: Variant = settings.get(key, key == "obliqueView")
	if key in ["music", "sfx", "uiScale"]:
		return "静音" if bool(settings.get(key + "Muted", false)) else "%d%%" % roundi(float(value) * 100)
	if key == "gamepadDeadzone":
		return "低" if float(value) < 0.15 else "标准" if float(value) < 0.23 else "高"
	if value is bool:
		return "开" if value else "关"
	return {"off": "关", "low": "低", "high": "高"}.get(value, str(value))
