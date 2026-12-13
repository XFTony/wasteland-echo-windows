class_name RadioButton
extends Button
## Shared native mouse, controller and keyboard targets.

signal action_requested(action_id: String)

@export var action_id: String
@export var caption: String
@export var detail: String
@export var primary: bool = false
@export var menu_choice: bool = false
@export var caption_size: float = 17.0
@export var crew: bool = false
var crew_hero: String = ""
var crew_loadout: String = ""
var item_mode: bool = false
var slot_mode: bool = false
var radio_toggle: bool = false
var camp_symbol: String = ""
var hit_only: bool = false
var slot_compact: bool = false
var slot_name: String = ""
var slot_accent: Color = Color("5f5d54")
var item_image: Texture2D
var item_number: int = 0
var equipped: bool = false
var fonts: UiFonts


func _ready() -> void:
	text = ""
	focus_mode = Control.FOCUS_ALL
	if not action_id.is_empty():
		add_to_group("native_menu_actions")
	else:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	pressed.connect(_on_pressed)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)
	if action_id.begins_with("relayChoice:"):
		mouse_entered.connect(_refresh_focus)
		mouse_exited.connect(_refresh_focus)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func _refresh_focus() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is RadioButton:
		focused.queue_redraw()


func _draw() -> void:
	if fonts == null:
		return
	var active: bool = not disabled and (is_hovered() or has_focus())
	if action_id.begins_with("relayChoice:") and has_focus():
		var hovered: Control = get_viewport().gui_get_hovered_control()
		if hovered is RadioButton and hovered != self and hovered.action_id.begins_with("relayChoice:"):
			active = false
	if action_id.begins_with("inspectStock:"):
		_draw_stock(active)
		return
	if not camp_symbol.is_empty():
		_draw_camp_action(active)
		return
	if action_id.begins_with("relayChoice:"):
		_draw_relay_slip(active)
		return
	if hit_only:
		if active and has_focus():
			RadioPaint.focus_ink(self, Rect2(Vector2.ZERO, size), Color("6f492e"))
		return
	if radio_toggle:
		_draw_toggle(active)
		return
	var offset: float = 2 if is_pressed() else -2 if active and menu_choice else -1 if active else 0
	var rect := Rect2(Vector2(0, offset), size)
	var desk: MenuView = get_parent() as MenuView
	if desk != null and desk.motion < 1.0 and item_mode:
		if desk.gesture == "page":
			draw_set_transform(Vector2(0, -9 * pow(1.0 - desk.motion, 2)))
		elif desk.gesture == "stamp" and action_id == desk.gesture_action:
			draw_set_transform(Vector2(0, 3 * sin(desk.motion * PI)))
	var knob: bool = size.x <= 56 and size.y <= 56 and size.x / size.y > 0.65 and size.x / size.y < 1.5
	if item_mode:
		RadioPaint.pocket(self, rect, equipped or active)
	elif knob:
		var radius: float = minf(size.x, size.y) * 0.42
		draw_circle(Vector2(size.x / 2, offset + size.y / 2 + 2), radius, Color("131710"))
		draw_circle(Vector2(size.x / 2, offset + size.y / 2), radius,
			Color("716044") if active else Color("423f30"))
		var center := Vector2(size.x / 2, offset + size.y / 2)
		draw_arc(center, radius, 0, TAU, 32, Color("988362"), 1)
		var angle: float = -PI / 2
		if desk != null and desk.gesture == "dial" and desk.gesture_action == action_id:
			angle += (-1 if caption in ["‹", "−", "-"] else 1) * sin(PI * desk.motion) * 1.6
		draw_line(center + Vector2.from_angle(angle) * (radius - 5),
			center + Vector2.from_angle(angle) * radius, RadioPaint.PAPER_LIGHT, 2)
	else:
		var fill: Color = Color("393a2d") if active or item_mode and equipped else Color("23271f") if menu_choice or slot_mode else Color("2b2b22")
		if primary:
			fill = RadioPaint.PAPER_LIGHT if active else RadioPaint.PAPER
		if disabled:
			fill = Color("3d3d33")
		RadioPaint.surface(self, rect, primary and not disabled, active or menu_choice and not disabled, active, fill)
	var color: Color = Color("c6bba0") if disabled else RadioPaint.INK if primary else RadioPaint.WHITE
	if slot_mode:
		draw_rect(Rect2(4, offset + 4, 3 if slot_compact else 4, size.y - 8), slot_accent)
		fonts.fit(self, caption, Vector2(11, offset + (10 if slot_compact else 14)),
			10 if slot_compact else 12, size.x - 19, slot_accent, "left", 900, 10)
		if item_image != null:
			var maximum: float = minf(size.x * 0.68, minf(size.y * (0.46 if slot_compact else 0.52), 44 if slot_compact else 66))
			var factor: float = minf(maximum * 0.95 / item_image.get_width(), maximum * 0.84 / item_image.get_height())
			var dimensions: Vector2 = item_image.get_size() * factor
			draw_texture_rect(item_image, Rect2(Vector2(size.x / 2 + 2, offset + size.y * 0.52) - dimensions / 2, dimensions), false)
			if size.y >= (42 if slot_compact else 68):
				fonts.fit(self, slot_name, Vector2(size.x / 2, offset + size.y - (9 if slot_compact else 12)),
					10 if slot_compact else 12, size.x - 12, RadioPaint.WHITE, "center", 900, 10)
			if not action_id.is_empty() and size.y >= 58:
				fonts.text(self, "卸", Vector2(size.x - 9, offset + 12), 10, RadioPaint.MUTED, "right", 900, "mono")
		else:
			fonts.text(self, "空", Vector2(size.x / 2, offset + size.y / 2 + 4), 9 if slot_compact else 12, RadioPaint.MUTED, "center", 800)
	elif item_mode:
		var compact: bool = size.x < 140
		if item_number > 0:
			fonts.text(self, "%02d" % item_number, Vector2(9, 12 if compact else 14),
				10 if compact else 11, Color("94886e"), "left", 700, "mono")
		if item_image != null:
			var maximum: float = minf(size.x * 0.72, minf(size.y * 0.56, 46 if compact else 70))
			var scale: float = minf(maximum * 0.95 / item_image.get_width(),
				maximum * 0.84 / item_image.get_height())
			var dimensions: Vector2 = item_image.get_size() * scale
			draw_texture_rect(item_image, Rect2(Vector2(size.x / 2, offset + size.y * 0.44)
				- dimensions / 2, dimensions), false)
		if size.y >= 52:
			fonts.fit(self, caption, Vector2(size.x / 2, offset + size.y - (14 if compact else 16)),
				10 if compact else 12, size.x - 9, RadioPaint.WHITE, "center", 900, 10)
		if equipped:
			fonts.text(self, "已装", Vector2(size.x - 9, 12 if compact else 14),
				10 if compact else 11, RadioPaint.PAPER_LIGHT, "right", 900)
	elif crew:
		var compact: bool = size.y < 70
		var pad: float = 12 if compact else 22
		fonts.text(self, "行装档案", Vector2(pad, 13 if compact else 23),
			10 if compact else 12, RadioPaint.ORANGE, "left", 900)
		fonts.fit(self, crew_hero, Vector2(pad, 31 if compact else 50),
			14 if compact else 21, size.x * 0.48, RadioPaint.WHITE, "left", 900, 11)
		fonts.fit(self, crew_loadout, Vector2(size.x - pad, 19 if compact else 37),
			10 if compact else 13, size.x * 0.48, RadioPaint.PAPER, "right", 800, 10)
		fonts.text(self, "打开行装与背包  ›", Vector2(size.x - pad, size.y - (10 if compact else 22)),
			10 if compact else 13, RadioPaint.GOLD if active else RadioPaint.MUTED, "right", 900)
	elif menu_choice:
		var compact: bool = size.y < 70
		var padding: float = 13 if size.x < 150 else 22
		if primary and size.x > 190:
			RadioPaint.radio_mark(self, Vector2(18, offset + size.y / 2 - 15), Color("745733"), 1.25)
			padding += 41
		fonts.fit(self, caption, Vector2(padding, offset + size.y * 0.37),
			17 if compact else 23, size.x - padding - 18, color, "left", 900, 12)
		fonts.fit(self, detail, Vector2(padding, offset + size.y * 0.72),
			10 if compact else 12, size.x - padding - 18,
			Color("5c4b35") if primary else Color("bdb393"), "left", 600, 10)
	else:
		fonts.fit(self, caption, Vector2(size.x / 2, offset + size.y / 2 + 1), caption_size,
			size.x * 0.82, color, "center", 900)
		if size.x > 140 and size.y >= 40 and not action_id.begins_with("buy:"):
			RadioPaint.radio_mark(self, Vector2(12, offset + size.y / 2 - 9),
				Color("705639") if primary else RadioPaint.GOLD, 0.7)
	if not disabled and has_focus():
		RadioPaint.focus_ink(self, Rect2(Vector2(-3, offset - 3), size + Vector2(6, 7)))


func _draw_relay_slip(active: bool) -> void:
	var strip := Rect2(14, size.y - 57 + (2 if is_pressed() else 0), size.x - 28, 40)
	if active:
		RadioPaint.paper_clip(self, Vector2(28, -3), 31)
		RadioPaint.surface(self, strip, false, not is_pressed(), false, Color("893d27"))
		var center := Vector2(strip.position.x + 22, strip.get_center().y)
		draw_arc(center, 10, -0.4, TAU - 0.7, 24, RadioPaint.PAPER, 1.5)
		draw_polyline(PackedVector2Array([center + Vector2(-5, 0), center + Vector2(-1, 4),
			center + Vector2(9, -7)]), RadioPaint.PAPER_LIGHT, 2)
	else:
		draw_line(strip.position, Vector2(strip.end.x, strip.position.y), RadioPaint.PAPER_EDGE)
	fonts.fit(self, caption, strip.get_center(), 15, strip.size.x - 76,
		RadioPaint.WHITE if active else Color("664b2e"), "center", 900)


func _on_pressed() -> void:
	action_requested.emit(action_id)


func _draw_camp_action(active: bool) -> void:
	var rect := Rect2(Vector2.ZERO, size)
	var plate: Color = Color("ddbd82") if primary else Color("252a22")
	if is_pressed():
		plate = Color("c9a368") if primary else Color("1a2119")
	elif active:
		plate = Color("fae1a7") if primary else Color("393b2e")
	RadioPaint.surface(self, rect, primary, primary, false, plate)
	var ink: Color = Color("392d1d") if primary else RadioPaint.PAPER_LIGHT
	var accent: Color = Color("765333") if primary else RadioPaint.COPPER
	var narrow: bool = size.y < 41
	var icon_x: float = 21 if narrow else 27
	var center := Vector2(icon_x, size.y / 2)
	var icon_rect := Rect2(center - Vector2(13, 13), Vector2(26, 26))
	draw_rect(icon_rect, Color(0, 0, 0, 0.10) if primary else Color("191e18"))
	match camp_symbol:
		"start":
			draw_colored_polygon(PackedVector2Array([center + Vector2(-4, -7),
				center + Vector2(7, 0), center + Vector2(-4, 7)]), accent)
		"shop":
			draw_rect(Rect2(center - Vector2(8, 5), Vector2(16, 11)), accent, false, 2)
			draw_rect(Rect2(center - Vector2(4, 8), Vector2(8, 3)), accent, false, 1)
			draw_line(center + Vector2(-7, 0), center + Vector2(7, 0), accent, 1)
		"settings":
			for index: int in range(3):
				var line: Vector2 = center + Vector2(-8, (index - 1) * 5)
				draw_line(line, line + Vector2(16, 0), accent, 1)
				draw_rect(Rect2(line + Vector2(2 + (index % 2) * 8, -2), Vector2(4, 4)), accent)
		"credits":
			draw_rect(Rect2(center - Vector2(6, 8), Vector2(12, 16)), accent, false, 1)
			for index: int in range(3):
				var line: Vector2 = center + Vector2(-3, -4 + index * 4)
				draw_line(line, line + Vector2(6, 0), accent, 1)
		"restart":
			draw_arc(center, 6, -1.65, 3.64, 16, accent, 1.5)
			draw_polyline(PackedVector2Array([center + Vector2(-8, -4), center + Vector2(-5, -3),
				center + Vector2(-4, -7)]), accent, 1.5)
		"quit":
			draw_polyline(PackedVector2Array([center + Vector2(2, -7), center + Vector2(-6, -7),
				center + Vector2(-6, 7), center + Vector2(2, 7)]), accent, 1.5)
			draw_line(center + Vector2(-2, 0), center + Vector2(7, 0), accent, 1.5)
			draw_polyline(PackedVector2Array([center + Vector2(4, -3), center + Vector2(7, 0),
				center + Vector2(4, 3)]), accent, 1.5)
	var x: float = icon_x + 23
	var two_lines: bool = primary and size.y >= 55
	fonts.fit(self, caption, Vector2(x, size.y * (0.37 if two_lines else 0.5)),
		24 if primary else 15 if narrow else 18, size.x - x - 32, ink, "left", 900, 12)
	if two_lines:
		fonts.fit(self, detail, Vector2(x, size.y * 0.73),
			12, size.x - x - 32, accent, "left", 800, 10)
	var arrow := Vector2(size.x - 23, size.y / 2)
	draw_polyline(PackedVector2Array([arrow + Vector2(-3, -5), arrow + Vector2(2, 0),
		arrow + Vector2(-3, 5)]), accent, 2)
	if has_focus():
		RadioPaint.focus_ink(self, rect.grow(3), RadioPaint.PAPER_LIGHT)


func _draw_toggle(active: bool) -> void:
	var on: bool = caption == "开"
	var center_y: float = size.y / 2
	var track_width: float = minf(47, size.x * 0.48)
	var track: Color = Color("466c58") if on else Color("2b342c")
	draw_rect(Rect2(6, center_y - 7, track_width, 14), track)
	draw_rect(Rect2(6, center_y - 7, track_width, 14), Color("82917b") if active else Color("5d6653"), false, 1)
	var knob_x: float = 6 + track_width - 8 if on else 14
	var radius: float = minf(9, size.y / 2 - 1)
	draw_circle(Vector2(knob_x, center_y), radius, Color("b5d1ad") if on else Color("7b7a65"))
	draw_rect(Rect2(knob_x - 1, center_y - 4, 2, 5), Color("e4e7cd") if on else Color("a9a487"))
	fonts.text(self, caption, Vector2(size.x - 7, center_y), minf(15, size.y * 0.36),
		RadioPaint.PAPER if on else RadioPaint.MUTED, "right", 700)
	if has_focus():
		RadioPaint.focus_ink(self, Rect2(Vector2.ZERO, size))


func _draw_stock(active: bool) -> void:
	var mid: float = size.x / 2
	var compact: bool = size.y < 153
	var tag_h: float = 41 if compact else 53
	var top: float = size.y - tag_h - 5
	var stage := Rect2(4, 2, size.x - 8, maxf(16, top - 3))
	if active or equipped:
		draw_rect(stage, Color("d797401c"))
	if item_image != null:
		var bounds: Rect2 = UpgradeGlyph.fitted_bitmap_rect(item_image, stage)
		var dims: Vector2 = bounds.size.round()
		var at: Vector2 = (stage.get_center() - dims / 2).round()
		var source: Rect2 = UpgradeGlyph.bitmap_ink(item_image)
		draw_texture_rect_region(item_image, Rect2(at + Vector2(2, 4), dims), source, Color(0, 0, 0, 0.58))
		draw_texture_rect_region(item_image, Rect2(at, dims), source)
	var tag := Rect2(6, top, size.x - 12, tag_h)
	RadioPaint.surface(self, tag, true, true, false, RadioPaint.PAPER_LIGHT if active or equipped else Color("c4ad81"))
	fonts.fit(self, caption, Vector2(mid, top + tag_h * 0.30), 14 if compact else 17,
		tag.size.x - 20, RadioPaint.INK, "center", 900)
	fonts.fit(self, detail, Vector2(mid, top + tag_h * 0.71), 12 if compact else 14,
		tag.size.x - 20, Color("743522") if equipped else Color("523b25"), "center", 800)
	if equipped:
		RadioPaint.paper_clip(self, tag.position + Vector2(5, -5), 20)
	if active:
		draw_line(Vector2(13, tag.end.y - 4), Vector2(size.x - 14, tag.end.y - 5), RadioPaint.ORANGE, 3)
