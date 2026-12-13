extends RefCounted

const Route = preload("res://scripts/core/station_route.gd")
const ART: MapArtProfile = preload("res://content/map_art/echo_district_art.tres")
const TINT := ["e0a354", "96aa86", "76d2bb", "ecd5a0", "d97452", "edac55"]


static func paint(canvas: CanvasItem, model: RunSimulation, area: Rect2, fonts: UiFonts) -> void:
	var route: Route = model.station
	for i: int in range(6):
		var r: Rect2 = Route.room(i)
		if not area.intersects(r):
			continue
		var ink := Color(TINT[i])
		canvas.draw_rect(r, Color(ink, 0.075))
		# Worn workshop stencils and paired service pipes along the walls.
		for edge: int in [-1, 1]:
			var x: float = r.get_center().x + edge * 387
			for half: int in [-1, 1]:
				var a := Vector2(x, r.get_center().y + 110 * half)
				var b := a + Vector2(0, 137 * half)
				canvas.draw_line(a + Vector2(4, 3), b + Vector2(4, 3), Color("19151299"), 13)
				canvas.draw_line(a, b, Color("382a1e"), 12)
				canvas.draw_line(a, b, Color("795238"), 8)
				canvas.draw_line(a - Vector2(2, 0), b - Vector2(2, 0), Color("be9268"), 2)
				for k: int in range(4):
					canvas.draw_rect(Rect2(a + Vector2(-8, half * k * 44), Vector2(16, 6)), Color("44372c"))
				var stain := Rect2(a + Vector2(-70 - edge * 42, -46), Vector2(142, 90))
				canvas.draw_texture_rect_region(ART.ground_decals, stain, ART.ground_regions.oil, Color("ccb79988"))
		if i == 1:
			for n: int in [-1, 1]:
				for k: int in range(4):
					canvas.draw_texture_rect_region(ART.ground_decals, Rect2(r.position + Vector2(26 + k * 198, 282 + n * 95),
						Vector2(214, 36)), ART.ground_regions.rail, Color("b99c7799"))
		if i == 3:
			for n: int in [-1, 1]:
				var c := r.get_center() + Vector2(n * 290, 0)
				for span: Vector2 in [Vector2(64, 18), Vector2(18, 64)]:
					canvas.draw_rect(Rect2(c - span / 2, span), Color("f5debe88"))
		canvas.draw_rect(r.grow(-17), Color("211b17aa"), false, 5)
		canvas.draw_rect(r.grow(-24), Color(ink, 0.45), false, 2)
		for side: int in [-1, 1]:
			var y: float = r.get_center().y + 260 * side
			for j: int in range(8):
				var lamp := Vector2(r.position.x + 85 + j * 98, y)
				canvas.draw_rect(Rect2(lamp - Vector2(16, 5), Vector2(32, 10)), Color("231c17"))
				canvas.draw_rect(Rect2(lamp - Vector2(12, 2), Vector2(24, 4)), ink)
				canvas.draw_circle(lamp, 29, Color(ink, 0.08))
		var plaque := Rect2(r.get_center() - Vector2(116, 236), Vector2(232, 42))
		RadioPaint.surface(canvas, plaque, false, true)
		fonts.text(canvas, "%02d    %s" % [i+1, Route.NAMES[i]], plaque.get_center(), 19, ink, "center", 900)
		for j: int in range(3):
			canvas.draw_arc(r.get_center(), 101 + 5 * j, 0, TAU, 48, Color("30262066"), 2)
		if i == 2:
			canvas.draw_circle(r.get_center(), 86, Color(ink, 0.17))
			canvas.draw_arc(r.get_center(), 86, -PI/2, -PI/2 + TAU * (route.progress / 4 if i == route.index else 1.0), 64, ink, 6)
		if i == 3 and route.reward.is_empty():
			for side: int in [-1, 1]:
				var at := r.get_center() + Vector2(side * 130, 0)
				canvas.draw_circle(at, 54, Color("201e19dc"))
				canvas.draw_arc(at, 54, 0, TAU, 44, RadioPaint.SIGNAL_READY if side < 0 else RadioPaint.SIGNAL, 4)
				fonts.text(canvas, "急救 +45" if side < 0 else "增伤 22%", at, 16, RadioPaint.WHITE, "center", 900)
	if route.vents_active():
		var danger: Rect2 = route.hot_strip()
		var phase: float = (route.vent_time - 2.4) / 1.2
		canvas.draw_rect(danger, Color(0.94, 0.25, 0.09, 0.12 + phase * 0.34))
		canvas.draw_rect(danger, Color("ed9a62"), false, 2)
		var horizontal: bool = danger.size.x > danger.size.y
		for n: int in range(1, 15):
			var axis := Vector2.RIGHT if horizontal else Vector2.DOWN
			var step: Vector2 = axis * maxf(danger.size.x, danger.size.y) / 15
			var a: Vector2 = danger.position + step * n + Vector2(8, 8)
			canvas.draw_line(a, a + Vector2(43, 43), Color("ffcf88ac"), 3)
	for item: Dictionary in model.obstacles:
		var rect := Rect2(item.x, item.y, item.w, item.h)
		if not area.intersects(rect):
			continue
		if item.kind == "wall":
			canvas.draw_rect(rect, Color("171612"))
			canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, minf(9, rect.size.y))), Color("372e24"))
			canvas.draw_rect(Rect2(rect.position.x, rect.end.y - 9, rect.size.x, 9), Color("44382b"))
			for row: int in range(maxi(0, floori((area.position.y - rect.position.y)/32)), ceili(minf(rect.size.y, area.end.y - rect.position.y)/32)):
				var y: float = rect.position.y + row * 32
				canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), Color("24211c"), 2)
		elif item.kind == "column":
			canvas.draw_rect(Rect2(rect.position + Vector2(6, 10), rect.size), Color("170e0c80"))
			var part: String = "crate" if rect.get_center().y < 1800 else "generator" if rect.get_center().x < 1150 else "barricade"
			canvas.draw_texture_rect_region(ART.prop_texture, rect.grow(6), ART.prop_regions[part])
		elif item.kind == "gate":
			canvas.draw_rect(rect, Color("30231b"))
			for n: int in range(9):
				var stripe := Rect2(3, 3+n*20, 22, 10) if rect.size.x < 40 else Rect2(3+n*20, 3, 10, 22)
				canvas.draw_rect(Rect2(rect.position + stripe.position, stripe.size), Color("b86b38"))
	for i: int in range(5):
		var h: Rect2 = Route.hall(i)
		if not area.grow(120).intersects(h):
			continue
		var dir: Vector2 = Route.direction(i)
		var side: Vector2 = dir.orthogonal()
		for n: int in [-1, 1]:
			canvas.draw_line(h.get_center() + side * n * 81 - dir * 136, h.get_center() + side * n * 81 + dir * 136, Color("9d7656"), 6)
		if route.index == i and route.cleared:
			for j: int in range(6):
				var at := h.get_center() + dir * (j * 64 - 255)
				canvas.draw_polyline(PackedVector2Array([at - dir * 16 - side * 19, at, at - dir * 16 + side * 19]), Color("ffcf74"), 6)
