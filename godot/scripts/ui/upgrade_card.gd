class_name UpgradeCard
extends Button
## Native controls preserve card focus while reveal and hover use visual transforms.

signal action_requested(command: String)

var option: Dictionary
var index: int = 0
var level: int = 0
var fonts: UiFonts
var catalog: GameCatalog
var path_accent: Color = Color.TRANSPARENT
var path_equipped: bool = false
var reduced_motion: bool = false
var two_rows: bool = false
var navigation_focus_enabled: bool = false
var visual_transform: Transform2D = Transform2D.IDENTITY
var _age: float = 0.0
var _hover: float = 0.0
var _base_rotation: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	for state: String in ["normal", "hover", "pressed", "focus", "disabled", "hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	focus_mode = Control.FOCUS_ALL
	pivot_offset = size / 2
	_base_rotation = 0.0 if two_rows or reduced_motion else (index - 1.5) * 0.022
	pressed.connect(func() -> void: action_requested.emit("upgrade:" + str(option.id)))
	mouse_entered.connect(wake_animation)
	mouse_exited.connect(wake_animation)
	focus_entered.connect(wake_animation)
	focus_exited.connect(wake_animation)
	_process(0)


func _process(delta: float) -> void:
	_age += delta
	var active: bool = interaction_active()
	var target: float = 1.0 if active else 0.0
	_hover += (target - _hover) * (1.0 if reduced_motion else 1 - exp(-minf(delta, 0.1) * 19))
	if absf(target - _hover) < 0.002:
		_hover = target
	var progress: float = 1.0 if reduced_motion else clampf((_age - index * 0.045) / 0.27, 0, 1)
	var ease: float = 1 - pow(1 - progress, 3)
	var lift: float = 0.0 if reduced_motion else (1 - ease) * 16 - _hover * (3 if two_rows else 12)
	var zoom: float = 1.0 if reduced_motion else 0.94 + ease * 0.06 + _hover * 0.012
	var tilt: float = 0.0 if reduced_motion else _base_rotation * (1 - _hover * 0.85)
	visual_transform = Transform2D(tilt, Vector2.ONE * zoom, 0, size / 2 + Vector2(0, lift)).translated_local(-size / 2)
	modulate.a = 0.2 + progress * 0.8
	z_index = 1 if active else 0
	queue_redraw()
	if progress >= 1.0 and _hover == target:
		set_process(false)


static func illustration_area(dimensions: Vector2) -> Rect2:
	return Rect2(12, 36, dimensions.x - 24, dimensions.y * 0.44 - 36)


func _draw() -> void:
	if option.is_empty() or fonts == null:
		return
	draw_set_transform_matrix(visual_transform)
	var active: bool = interaction_active()
	var tiny: bool = size.y < 170
	var family: String = str(option.get("family", "utility"))
	var styles: Dictionary = catalog.metadata.upgradeStyles
	var family_style: Dictionary = styles.families.get(family, styles.families.utility)
	var rarity: Dictionary = styles.rarities.get(option.get("rarity", "standard"), styles.rarities.standard)
	var accent: Color = path_accent if path_accent.a > 0 else RadioPaint.AMBER
	RadioPaint.surface(self, Rect2(Vector2.ZERO, size), false, true, active, RadioPaint.WELL)
	draw_rect(Rect2(0, 0, size.x, 4), accent)
	var content_x: float = 41 if tiny else size.x / 2
	var content_width: float = size.x - 88 if tiny else size.x - 28
	var header_rect := Rect2(8, 8, size.x - 16, 22)
	var header_y: float = header_rect.get_center().y
	var number_point := Vector2(header_rect.position.x + 10, header_y)
	if active:
		draw_circle(number_point, 10 if not tiny else 8, RadioPaint.AMBER)
		draw_circle(number_point, 7 if not tiny else 6, RadioPaint.WELL)
	fonts.text(self, str(index + 1), number_point,
		11 if tiny else 14, RadioPaint.WHITE, "center", 900, "mono")
	var build_label: String = str(option.get("buildLabel", ""))
	var header: String = str(family_style.label) + " / " + str(rarity.label) if build_label.is_empty() else build_label
	var header_color: Color = RadioPaint.WHITE
	if path_accent.a > 0:
		header_color = accent
		draw_rect(Rect2(header_rect.end.x - 39, header_y + 9, 36, 2), path_accent.darkened(0.32))
		if path_equipped:
			header += " · 当前武器"
	fonts.fit(self, header,
		Vector2(header_rect.end.x - 3, header_y), 10 if tiny else 12, header_rect.size.x - 30,
		header_color, "right", 800, 9)
	if tiny:
		UpgradeGlyph.paint(self, catalog, option.id, Vector2(41, size.y * 0.6), minf(50, size.y * 0.55))
	else:
		var art: Rect2 = illustration_area(size)
		draw_rect(art, RadioPaint.PANEL.lerp(accent, 0.09))
		UpgradeGlyph.paint_in_region(self, catalog, option.id, art.grow(-6))
	var text_x: float = 77 if tiny else content_x
	var alignment: String = "left" if tiny else "center"
	var available: float = content_width
	fonts.fit(self, option.name, Vector2(text_x, size.y * (0.49 if tiny else 0.525)),
		13 if tiny else minf(23, size.x * 0.086), available, RadioPaint.WHITE, alignment, 900, 10 if tiny else 15)
	var detail_size: int = 10 if tiny else 14 if size.x < 260 else 16
	var lines: Array[String] = _wrap_text(str(option.detail), available, detail_size, 800)
	while not tiny and lines.size() > 3 and detail_size > 12:
		detail_size -= 1
		lines = _wrap_text(str(option.detail), available, detail_size, 800)
	for row: int in range(mini(3, lines.size())):
		fonts.text(self, lines[row], Vector2(text_x, size.y * (0.71 if tiny else 0.64) + row * (13 if tiny else ceili(detail_size * fonts.ui_scale) + 4)),
			detail_size, RadioPaint.PAPER_LIGHT, alignment, 800)
	if not tiny:
		var note: String = str(option.get("preview", option.get("flavor", "")))
		if not note.is_empty() and lines.size() < 3 and size.y >= 300:
			var notes: Array[String] = _wrap_text(note, content_width, 12, 700)
			for row: int in range(mini(1 if size.y < 380 else 2, notes.size())):
				fonts.text(self, notes[row], Vector2(content_x, size.y * (0.79) + row * 14), 12, RadioPaint.MUTED, "center", 700)
		var footer: float = size.y - 24
		draw_rect(Rect2(10, footer - 14, size.x - 20, 28), RadioPaint.AMBER if active else RadioPaint.TILE)
		var footer_label: String = "可重复 · 第%d次" % (level + 1) if option.get("repeatable", false) else "装配 %d/%d" % [mini(level + 1, int(option.max)), option.max]
		fonts.fit(self, footer_label, Vector2(18, footer), 11, size.x * 0.52,
			RadioPaint.INK if active else RadioPaint.WHITE, "left", 900, 10)
		var count: int = 0 if option.get("repeatable", false) else mini(8, int(option.max))
		var pip: float = minf(8, (size.x * 0.43 - count * 3) / maxi(1, count))
		for item: int in range(count):
			draw_rect(Rect2(size.x * 0.88 - (count - item) * (pip + 3), footer - 3, pip, 6), (RadioPaint.INK if active else accent) if item <= level else Color("796d53"))
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _wrap_text(value: String, width: float, font_size: int, weight: int) -> Array[String]:
	var result: Array[String] = []
	var font: Font = fonts.font_for("ui", weight)
	var pixels: int = roundi(maxf(11, font_size * fonts.ui_scale))
	for part: String in value.split(" · "):
		var line: String = ""
		for character: String in part:
			if not line.is_empty() and font.get_string_size(line + character, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x > width:
				result.append(line)
				line = ""
			line += character
		if not line.is_empty():
			result.append(line)
	for row: int in range(1, result.size()):
		if result[row].left(1) in [")", "）", "，", "。", "；", "、", ":", "：", "%"] and result[row - 1].length() > 1:
			var carried: String = result[row - 1].right(1)
			result[row - 1] = result[row - 1].left(result[row - 1].length() - 1)
			result[row] = carried + result[row]
	return result


func interaction_active() -> bool:
	return has_focus() if navigation_focus_enabled else is_hovered()


func wake_animation() -> void:
	set_process(true)
