class_name RadioPaint
extends RefCounted
## Twilight enamel, amber controls and field notes.
const PANEL: Color = Color("19202c")
const WELL: Color = Color("101520")
const TILE: Color = Color("252f40")
const EDGE: Color = Color("465266")
const AMBER: Color = Color("ffb151")
const HOVER: Color = Color("ffda87")
const MINT: Color = Color("88dfc7")
const ALERT: Color = Color("ff8164")

const PAPER: Color = Color("efdbb7")
const PAPER_LIGHT: Color = Color("fff0d0")
const PAPER_EDGE: Color = Color("aa8d68")
const INK: Color = Color("241d21")
const COPPER: Color = Color("f2ac60")
const WHITE: Color = Color("fff2dc")
const GOLD: Color = Color("ffc06a")
const MUTED: Color = Color("b6c4d4")
const ORANGE: Color = Color("f48856")
const SIGNAL: Color = Color("e0b571")
const SIGNAL_READY: Color = Color("9cccb3")
const SIGNAL_CONTESTED: Color = Color("e99575")
const CACHE_ART: Dictionary = {
	FieldOperation.Cache.SALVAGE: preload("res://assets/world/props/field-salvage.svg"),
	FieldOperation.Cache.SUPPORT: preload("res://assets/world/props/field-support.svg"),
}
const CACHE_COLORS: Dictionary = {
	FieldOperation.Cache.SALVAGE: Color("96e4ce"),
	FieldOperation.Cache.SUPPORT: Color("ffad78"),
}


static func surface(
		canvas: CanvasItem, rect: Rect2, paper: bool = false,
		raised: bool = false, active: bool = false, fill: Color = Color.TRANSPARENT
) -> void:
	if not rect.has_area():
		return
	var box: Rect2 = Rect2(rect.position.round(), rect.size.round())
	var base: Color = fill if fill.a > 0 else PAPER if paper else PANEL
	var edge: Color = AMBER if active else PAPER_EDGE if paper else EDGE
	if raised:
		canvas.draw_rect(Rect2(box.position + Vector2(0, 4), box.size), Color("090d16bc"))
	canvas.draw_rect(box, base)
	canvas.draw_rect(box, edge, false, 2 if active else 1)
	if raised:
		canvas.draw_rect(Rect2(box.position + Vector2.ONE, Vector2(box.size.x - 2, 2)), Color("ffffff16"))
		canvas.draw_rect(Rect2(box.position.x, box.end.y - 3, box.size.x, 3), Color("080c1844"))


static func dial(canvas: CanvasItem, point: Vector2, width: float, fraction: float) -> void:
	var n: int = maxi(2, floori(width / 6))
	for i: int in range(n + 1):
		var h: int = 9 if i % 5 == 0 else 4
		canvas.draw_rect(Rect2(point.x + roundf(i * width / n), point.y - h, 2, h), Color("afa593"))
	canvas.draw_rect(Rect2(point.x + roundf(width * fraction) - 1, point.y - 13, 4, 17), AMBER)


static func radio_mark(canvas: CanvasItem, position: Vector2, color: Color, scale: float) -> void:
	var center: Vector2 = position + Vector2(12, 12) * scale
	canvas.draw_arc(center, 11 * scale, -PI * 0.78, PI * 0.78, 32, color, 1.8 * scale)
	canvas.draw_arc(center, 7 * scale, -PI * 0.78, PI * 0.78, 24, color, 1.8 * scale)
	for pair: Array in [
		[Vector2(8, 21), Vector2(12, 7)], [Vector2(12, 7), Vector2(16, 21)],
		[Vector2(10, 16), Vector2(14, 16)],
	]:
		canvas.draw_line(position + pair[0] * scale, position + pair[1] * scale,
			color, 1.8 * scale)
	canvas.draw_circle(position + Vector2(12, 7) * scale, 2 * scale, color)


static func focus_ink(canvas: CanvasItem, rect: Rect2, color: Color = PAPER_LIGHT, width: float = 2.0) -> void:
	canvas.draw_line(rect.position + Vector2(5, rect.size.y - 2),
		rect.end - Vector2(5, 2), color, width)
	canvas.draw_colored_polygon(PackedVector2Array([
		rect.position + Vector2(2, rect.size.y / 2),
		rect.position + Vector2(8, rect.size.y / 2 - 4),
		rect.position + Vector2(8, rect.size.y / 2 + 4),
	]), color)


## Pixel skyline for each station. Only redrawn when deployment changes.
static func horizon(canvas: CanvasItem, rect: Rect2, station: String) -> void:
	var basin: bool = station == "red_basin"
	var freight: bool = station == "freight_nexus"
	var sky: Color = Color("ad5035") if basin else Color("357077") if freight else Color("55517b")
	var unit: Vector2 = rect.size / Vector2(240, 56)
	canvas.draw_set_transform(rect.position, 0, unit)
	for i: int in range(14):
		canvas.draw_rect(Rect2(0, i * 4, 240, 4.1), sky.lerp(Color("ed9762"), i / 16.0))
	var sun_x: int = 42 if basin else 198
	for y: int in range(-10, 11):
		var dx: int = roundi(sqrt(110 - y * y))
		canvas.draw_rect(Rect2(sun_x - dx, 20 + y, dx * 2, 1.1), HOVER)
	for layer: int in range(2):
		var shade: Color = sky.darkened(0.42) if layer == 0 else WELL
		for x: int in range(0, 240, 4):
			var h: int = 17 - layer * 7 + roundi(5 * sin(x * 0.12 + 2 * layer))
			if basin:
				h += 11 if (x + layer * 19) % 72 < 24 else 0
			elif freight:
				h = 9 + 6 * ((floori(x / 16.0) * 7 + layer) % 3) - layer * 6
			else:
				h += (x * 7 + layer * 5) % 11
			canvas.draw_rect(Rect2(x, 56 - h, 4.1, h), shade)
			if not basin and x % 12 == 0:
				canvas.draw_rect(Rect2(x + 1, 58 - h, 1, 1), AMBER)
	var mast: int = 182 if basin else 37
	canvas.draw_rect(Rect2(mast, 9, 1, 38), WELL)
	canvas.draw_rect(Rect2(mast - 1, 7, 3, 2), ALERT)
	if freight:
		canvas.draw_rect(Rect2(mast - 5, 12, 33, 2), WELL)
		canvas.draw_rect(Rect2(mast + 24, 13, 1, 12), WELL)
	else:
		for i: int in range(6):
			canvas.draw_rect(Rect2(mast - i, 13 + i * 4, i * 2 + 1, 2), WELL)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
	for i: int in range(48):
		var w: float = rect.size.x / 48.0
		var shade: float = smoothstep(0.08, 0.32, minf(i, 47 - i) / 48.0)
		canvas.draw_rect(Rect2(rect.position.x + i * w, rect.position.y, w + 0.1, rect.size.y),
			Color(WELL, shade * 0.71))
