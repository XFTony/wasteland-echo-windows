class_name RadioPaint
extends RefCounted
## Recreates the existing paper, cloth and radio marks with native CanvasItem drawing.

const PAPER: Color = Color("dbc69b")
const PAPER_LIGHT: Color = Color("eeddbb")
const PAPER_EDGE: Color = Color("a28a60")
const INK: Color = Color("29241e")
const COPPER: Color = Color("c29a62")
const WHITE: Color = Color("f6e9c7")
const GOLD: Color = Color("d7b75b")
const MUTED: Color = Color("c1b28d")
const ORANGE: Color = Color("b55238")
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


static func tag(rect: Rect2, torn: bool = false) -> PackedVector2Array:
	var x: float = rect.position.x
	var y: float = rect.position.y
	var w: float = rect.size.x
	var h: float = rect.size.y
	var notch: float = minf(7, minf(h * 0.14, w * 0.06))
	return PackedVector2Array([
		Vector2(x + notch, y), Vector2(x + w - notch * 2, y + (1 if torn else 0)),
		Vector2(x + w, y + notch), Vector2(x + w - 1, y + h - notch),
		Vector2(x + w - notch, y + h), Vector2(x + notch, y + h - (1 if torn else 0)),
		Vector2(x, y + h - notch), Vector2(x, y + notch),
	])


static func surface(
		canvas: CanvasItem, rect: Rect2, paper: bool = false,
		raised: bool = false, active: bool = false, fill: Color = Color.TRANSPARENT
) -> void:
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	if raised:
		canvas.draw_colored_polygon(tag(Rect2(rect.position + Vector2(2, 4), rect.size), paper),
			Color("111610"))
	var polygon: PackedVector2Array = tag(rect, paper)
	var color: Color = fill
	if color.a == 0:
		color = PAPER if paper else Color("34362b") if active else Color("272921")
	canvas.draw_colored_polygon(polygon, color)
	var outline: PackedVector2Array = polygon.duplicate()
	outline.append(polygon[0])
	canvas.draw_polyline(outline, PAPER_EDGE if paper else Color("504f40"), 1)
	var x: float = rect.position.x
	var y: float = rect.position.y
	var w: float = rect.size.x
	var h: float = rect.size.y
	if w > 90 and h > 30:
		var count: int = mini(48, floori((w - 26) / 15))
		for i: int in range(count):
			canvas.draw_rect(Rect2(x + 13 + i * (w - 26) / maxf(1, count), y + h - 7, 3, 1),
				Color("b9a77f") if paper else Color("605f4b"))
		canvas.draw_rect(Rect2(x + 8, y + 3, maxf(0, w - 18), 2),
			Color(1, 0.957, 0.827, 0.18) if paper else Color(0.87, 0.824, 0.67, 0.035))
	if paper and w > 100:
		for i: int in range(14):
			canvas.draw_rect(Rect2(x + 12 + fmod(i * 37, maxf(1, w - 26)),
				y + 6 + fmod(i * 13, maxf(1, h - 15)), 2 + i % 3, 1), Color(0.357, 0.275, 0.161, 0.07))
		canvas.draw_colored_polygon(PackedVector2Array([
			Vector2(x + w - 14, y + 1), Vector2(x + w - 2, y + 11), Vector2(x + w - 15, y + 11),
		]), Color("af986d"))
	if active and not paper and w > 72:
		canvas.draw_rect(Rect2(x + 12, y + h - 4, minf(48, w * 0.24), 2), COPPER)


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


static func paper_clip(canvas: CanvasItem, point: Vector2, width: float = 26.0) -> void:
	var path: PackedVector2Array = [point + Vector2(7, 10), point + Vector2(width - 6, 10)]
	for index: int in range(17):
		var angle: float = lerpf(PI / 2, -PI / 2, float(index) / 16)
		path.append(point + Vector2(width - 6, 4) + Vector2(cos(angle), sin(angle)) * 6)
	path.append(point + Vector2(6, -2))
	for index: int in range(17):
		var angle: float = lerpf(-PI / 2, -PI * 1.5, float(index) / 16)
		path.append(point + Vector2(6, 3) + Vector2(cos(angle), sin(angle)) * 5)
	path.append(point + Vector2(width - 9, 8))
	canvas.draw_polyline(path, Color("968e71"), 2)


## Pixel skyline for each station. Only redrawn when deployment changes.
static func horizon(canvas: CanvasItem, rect: Rect2, station: String) -> void:
	var basin: bool = station == "red_basin"
	var freight: bool = station == "freight_nexus"
	var sky: Color = Color("a64f32") if basin else Color("586352") if freight else Color("675747")
	var unit: Vector2 = rect.size / Vector2(240, 56)
	canvas.draw_set_transform(rect.position, 0, unit)
	for i: int in range(14):
		canvas.draw_rect(Rect2(0, i * 4, 240, 4.1), sky.lerp(Color("dda76a"), i / 16.0))
	var sun_x: int = 42 if basin else 198
	for y: int in range(-10, 11):
		var dx: int = roundi(sqrt(110 - y * y))
		canvas.draw_rect(Rect2(sun_x - dx, 20 + y, dx * 2, 1.1), PAPER_LIGHT)
	for layer: int in range(2):
		var shade: Color = sky.darkened(0.42) if layer == 0 else INK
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
				canvas.draw_rect(Rect2(x + 1, 58 - h, 1, 1), GOLD)
	var mast: int = 182 if basin else 37
	canvas.draw_rect(Rect2(mast, 9, 1, 38), INK)
	canvas.draw_rect(Rect2(mast - 1, 7, 3, 2), ORANGE)
	if freight:
		canvas.draw_rect(Rect2(mast - 5, 12, 33, 2), INK)
		canvas.draw_rect(Rect2(mast + 24, 13, 1, 12), INK)
	else:
		for i: int in range(6):
			canvas.draw_rect(Rect2(mast - i, 13 + i * 4, i * 2 + 1, 2), INK)
	canvas.draw_set_transform_matrix(Transform2D.IDENTITY)
	for i: int in range(48):
		var w: float = rect.size.x / 48.0
		var shade: float = smoothstep(0.08, 0.32, minf(i, 47 - i) / 48.0)
		canvas.draw_rect(Rect2(rect.position.x + i * w, rect.position.y, w + 0.1, rect.size.y),
			Color(INK, shade * 0.78))


static func fold(canvas: CanvasItem, rect: Rect2, remaining: float) -> void:
	var length: float = minf(115, rect.size.x * 0.27) * remaining
	if length < 2:
		return
	var corner: Vector2 = rect.position + Vector2(rect.size.x, 0)
	var a := corner - Vector2(length, 0)
	var b := corner + Vector2(0, length * 0.75)
	var c := Vector2(a.x, b.y)
	canvas.draw_colored_polygon(PackedVector2Array([a, b, c + Vector2(-4, 6)]), Color("49321a55"))
	canvas.draw_colored_polygon(PackedVector2Array([a, b, c]), PAPER_LIGHT)
	canvas.draw_line(a, b, PAPER_EDGE, 1)


static func timber(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, Color("351f14"))
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, rect.size.y - 3)), Color("724126"))
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 2)), Color("b77842"))
	for i: int in range(1, floori(rect.size.x / 12)):
		var point: Vector2 = rect.position + Vector2(i * 12, 3 + i * 7 % 5)
		canvas.draw_rect(Rect2(point, Vector2(4 + i % 7, 1)), Color("4f2b1b"))
	for x: float in [rect.position.x + 7, rect.end.x - 7]:
		var pin := Vector2(x, rect.position.y + 5)
		canvas.draw_circle(pin, 3, Color("311e15"))
		canvas.draw_circle(pin - Vector2.ONE, 2, COPPER)


static func pocket(canvas: CanvasItem, rect: Rect2, worn: bool) -> void:
	var thread := Color("a58b5d") if worn else Color("75694e")
	canvas.draw_rect(rect, Color("191812"))
	var face: Rect2 = rect.grow(-3)
	canvas.draw_rect(face, Color("474832") if worn else Color("333626"))
	canvas.draw_rect(Rect2(face.position, Vector2(face.size.x, 4)), Color("201f17"))
	for x: float in [face.position.x + 3, face.end.x - 4]:
		canvas.draw_dashed_line(Vector2(x, face.position.y + 4), Vector2(x, face.end.y - 3), thread, 1, 3)
	canvas.draw_dashed_line(Vector2(face.position.x + 3, face.end.y - 3), face.end - Vector2(4, 3), thread, 1, 3)
