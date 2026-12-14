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
		if i == 5 and route.overload:
			ink = Color("ff643f")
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
	_shell(canvas, model, area, fonts)
	if route.strike_left > 0:
		var radius: float = Route.STRIKE_RADIUS
		var remaining: float = route.strike_left / Route.WARN_TIME
		canvas.draw_circle(route.strike, radius, Color("c92f244d"))
		canvas.draw_arc(route.strike,radius,0,TAU,48,Color("ff6743"),5)
		canvas.draw_arc(route.strike,radius*remaining,0,TAU,48,Color("fff0bd"),3)
		for n: int in range(4):
			var normal := Vector2.from_angle(n * PI / 2)
			canvas.draw_line(route.strike+normal*58,route.strike+normal*81,Color("fee5ad"),4)
	for i: int in range(5):
		var h: Rect2 = Route.hall(i)
		if not area.grow(120).intersects(h):
			continue
		var dir: Vector2 = Route.direction(i)
		var side: Vector2 = dir.orthogonal()
		for n: int in [-1, 1]:
			canvas.draw_line(h.get_center() + side * n * 81 - dir * 136, h.get_center() + side * n * 81 + dir * 136, Color("9d7656"), 6)
		if route.index == i and route.cleared and route.pump != Route.Pump.SEALED:
			for j: int in range(6):
				var at := h.get_center() + dir * (j * 64 - 255)
				canvas.draw_polyline(PackedVector2Array([at - dir * 16 - side * 19, at, at - dir * 16 + side * 19]), Color("ffcf74"), 6)


static func _shell(c: CanvasItem, model: RunSimulation, area: Rect2, fonts: UiFonts) -> void:
	var route: Route = model.station
	var sy: float = CombatViewRules.floor_scale(model)
	var lift: float = sqrt(1.0 - sy * sy) / sy
	var view: Rect2 = area.grow(130)
	for item: Dictionary in model.obstacles:
		if item.kind != "wall":
			continue
		var wall := Rect2(item.x, item.y, item.w, item.h)
		if view.intersects(wall):
			_shaft(c, wall.intersection(view), area, lift)
	for i: int in range(6):
		var r: Rect2 = Route.room(i)
		if not view.intersects(r):
			continue
		if i == 3:
			_facade(c, r.position, 338, lift, 96)
			_facade(c, r.position + Vector2(518, 0), 338, lift, 96)
		else:
			_facade(c, r.position, r.size.x, lift, 96 if i < 3 else 38)
		for side: int in [-1, 1]:
			var x: float = r.get_center().x + 428 * side
			for half: int in [-1, 1]:
				var origin := Vector2(x + minf(side * 19, 0), r.get_center().y + (92 if half > 0 else -300))
				c.draw_rect(Rect2(origin, Vector2(19,208)), Color("36281f"))
				for k: int in range(4):
					c.draw_rect(Rect2(origin + Vector2(2,k*52), Vector2(15,50)), Color("73553c"))
					c.draw_rect(Rect2(origin + Vector2(4,k*52), Vector2(3,49)), Color("af895c"))
		# Low lip on the camera-facing edge, broken at the south exit.
		var span: float = 338 if i == 2 else r.size.x
		_lip(c, Vector2(r.position.x, r.end.y), span, 15)
		if i == 2:
			_lip(c, r.end - Vector2(338,0), 338, 15)
	for i: int in range(5):
		var h: Rect2 = Route.hall(i)
		if view.intersects(h):
			_bridge(c, h, i == 2, lift, model)
	if view.intersects(Route.BRANCH):
		_bridge(c, Route.BRANCH, false, lift, model)
		if route.index == 2 and route.cleared:
			_sign(c, fonts, Route.JUNCTION + Vector2(-176,-39), "‹ 精英泵房", Color("ffc078"))
			_sign(c, fonts, Route.JUNCTION + Vector2(0,115), "医务室 ↓", Color("bce1ac"))
	if view.intersects(Route.PUMP):
		_facade(c, Route.PUMP.position, Route.PUMP.size.x, lift, 32)
		_lip(c, Vector2(Route.PUMP.position.x,Route.PUMP.end.y),Route.PUMP.size.x,24)
		_sign(c, fonts, Route.PUMP.get_center() - Vector2(0,86), "高压泵房", Color("ffbc73"))
		for n: int in range(3):
			c.draw_arc(Route.PUMP.get_center(), 60+n*8, 0, TAU, 32, Color("3928159a"), 4)
	if view.intersects(Route.CACHE):
		if route.pump < Route.Pump.OPEN:
			c.draw_rect(Route.CACHE, Color("151713"))
			c.draw_rect(Route.SERVICE, Color("151713"))
		else:
			_facade(c, Route.CACHE.position, Route.CACHE.size.x, lift, 48)
			var at: Vector2 = Route.CACHE.get_center()
			if route.pump == Route.Pump.OPEN:
				c.draw_circle(at, 56, Color("e6bc5c54"))
				c.draw_texture_rect_region(ART.prop_texture, Rect2(at - Vector2(46,52),Vector2(92,81)),ART.prop_regions.supplyCache)
			_sign(c, fonts, at + Vector2(0,63), "生命 +15 · 双盾" if route.pump == Route.Pump.OPEN else "密藏已回收", RadioPaint.GOLD)
	for item: Dictionary in model.obstacles:
		if item.kind == "wall":
			continue
		var r := Rect2(item.x, item.y, item.w, item.h)
		if not view.intersects(r):
			continue
		if item.kind == "column":
			var shade := Vector2(19, 32) * lift
			c.draw_colored_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),r.end + shade,Vector2(r.position.x,r.end.y)+shade]),Color("110b0877"))
			c.draw_rect(r, Color("201914"))
		else:
			var gate := r.expand(r.position - Vector2(0, lift * 46))
			c.draw_rect(gate,Color("241b14"))
			c.draw_rect(gate.grow(-3),Color("62402c"))
			var vert: bool = r.size.x < r.size.y
			for n: int in range(9):
				var step := gate.size / 9.0
				var stripe := Rect2(3, n*step.y, gate.size.x-6, step.y*0.52) if vert else Rect2(n*step.x, 3, step.x*0.52,gate.size.y-6)
				c.draw_rect(Rect2(gate.position + stripe.position,stripe.size), Color("c78a46"))
			c.draw_rect(Rect2(gate.get_center()-Vector2(9,6),Vector2(18,12)),Color("32190f"))
			c.draw_rect(Rect2(gate.get_center()-Vector2(6,3),Vector2(12,6)),Color("ff7641"))
	if route.index in [1,4,5] and not route.cleared:
		var at: Vector2 = route.valve()
		var ink := Color("95e3bd") if route.vent_lock > 0 else Color("f9c464")
		c.draw_circle(at,42,Color("251e15be"))
		for n: int in range(6):
			c.draw_line(at,at + Vector2.from_angle(TAU*n/6+route.vent_lock)*25,ink,4)
		c.draw_arc(at,26,0,TAU,32,ink,5)
		c.draw_circle(at,8,Color("784523"))
		var hint: String = "踩阀停汽"
		if route.vent_lock > 0:
			hint = "阀门已关"
		elif route.vents_active() and model.run.player.weaponId in ["shock_hammer", "slag_launcher", "prism_laser", "frost_projector"]:
			hint = "可攻击关阀"
		_sign(c, fonts, at + Vector2(0,59), hint, ink)
	if route.vent_burst > 0 and not model.save.settings.get("reducedMotion", false):
		var mist: Rect2 = route.last_strip
		var t: float = 1.0 - route.vent_burst / 0.45
		for n: int in range(15):
			var pos := mist.position + mist.size * (Vector2(0.5,(n+0.5)/15) if mist.size.y > mist.size.x else Vector2((n+0.5)/15,0.5))
			c.draw_circle(pos - Vector2(sin(n*31.0)*14,t*lift*104),10+18*t,Color(0.94,0.83,0.70,(1-t)*0.55))


static func _sign(c: CanvasItem, fonts: UiFonts, at: Vector2, title: String, ink: Color) -> void:
	c.draw_rect(Rect2(at - Vector2(69,16), Vector2(138,32)),Color("231f18ef"))
	fonts.fit(c, title, at, 16, 128, ink, "center", 900)


static func _lip(c: CanvasItem, at: Vector2, width: float, depth: float) -> void:
	c.draw_rect(Rect2(at,Vector2(width,depth)),Color("493322"))
	c.draw_rect(Rect2(at,Vector2(width,3)),Color("c29663"))
	for k: int in range(7,int(width)-3,28):
		c.draw_rect(Rect2(at + Vector2(k,4),Vector2(4,depth-4)),Color("241b16"))


static func _facade(c: CanvasItem, base: Vector2, width: float, lift: float, height: float) -> void:
	var h: float = height * lift
	if h < 1:
		return
	var roof := base - Vector2(0,h)
	c.draw_rect(Rect2(roof, Vector2(width,h)), Color("332820"))
	var panels: int = maxi(1, roundi(width / 106))
	var w: float = width / panels
	for n: int in range(panels):
		var a := roof + Vector2(n*w,0)
		c.draw_rect(Rect2(a + Vector2(5,3),Vector2(w-9,h-5)),Color("5b4533") if n%2 else Color("4e3c2d"))
		for k: int in range(3):
			c.draw_rect(Rect2(a + Vector2(12,h*(0.35+0.16*k)),Vector2(w-22,3)),Color("291f19"))
		c.draw_rect(Rect2(a,Vector2(5,h)),Color("96734d"))
		for j: int in range(2):
			var pin := a + Vector2(w-8, 6+j*(h-11))
			c.draw_circle(pin, 3,Color("211811"))
			c.draw_circle(pin-Vector2.ONE, 1.5,Color("c29e66"))
		if n%2 == 0:
			for j: int in range(1,6):
				c.draw_circle(a + Vector2(w/2,10),j*10,Color("f4b2440f"))
			c.draw_rect(Rect2(a + Vector2(w/2-14,6),Vector2(28,6)),Color("ffcf70"))
	_lip(c,roof - Vector2(0,9),width,10)
	c.draw_rect(Rect2(base,Vector2(width,14)),Color("140f094e"))


static func _bridge(c: CanvasItem, rect: Rect2, vertical: bool, lift: float, model: RunSimulation) -> void:
	var w: float = rect.size.y if vertical else rect.size.x
	var h: float = rect.size.x if vertical else rect.size.y
	c.draw_set_transform(rect.get_center(), PI/2 if vertical else 0)
	if not vertical:
		var center := Vector2(0, h/2+57)
		if rect == Route.BRANCH:
			center = Vector2(0,-h/2-57)
		c.draw_circle(center, 56,Color("171411"))
		c.draw_arc(center,54,0,TAU,32,Color("675037"),4)
		c.draw_circle(center, 48,Color("242622"))
		var time: float = 0 if model.save.settings.get("reducedMotion", false) else float(model.run.elapsed)
		for i: int in range(8):
			var ray := Vector2.from_angle(i*PI/4 + time*0.47)
			c.draw_line(center+ray*13,center+ray*48,Color("454138"),12)
		c.draw_circle(center, 13,Color("775339"))
		c.draw_arc(center, 39, 0, TAU, 32, Color("171817af"), 3)
		for n: int in range(-3,4):
			var offset := Vector2(0,n*13)
			var delta := Vector2(sqrt(2400.0-offset.y*offset.y),0)
			c.draw_line(center-delta+offset, center+delta+offset, Color("14110ed0"), 3)
		_lip(c, Vector2(-w/2,h/2),w,10+lift*42)
	c.draw_rect(Rect2(-w/2,-h/2,w,h),Color("312b21"))
	for n: int in range(0,int(w),22):
		var x: float = -w/2+n
		c.draw_rect(Rect2(x,-h/2+4,minf(20,w-n),h-8),Color("71543a") if n%3 else Color("62452e"))
		c.draw_line(Vector2(x,-h/2+5),Vector2(x,h/2-5),Color("ad8153"),2)
		for j: int in range(5):
			var scratch := Vector2(x+3+(j*7+n)%14,-h/2+14+(n*7+j*17)%int(h-46))
			c.draw_line(scratch,scratch+Vector2(0,9+j*2),Color("301f1459"),2)
		for sign_value: int in [-1,1]:
			c.draw_circle(Vector2(x+8,sign_value*(h/2-17)),2,Color("241c13"))
	for side: int in [-1,1]:
		var rail_y: float = side * (h/2-5)
		if vertical and side == 1:
			continue
		var rise: float = 0.0 if vertical else 29*lift
		for n: int in range(4,int(w),38):
			c.draw_line(Vector2(n-w/2,rail_y),Vector2(n-w/2,rail_y-rise),Color("b58d55"),5)
		c.draw_line(Vector2(-w/2,rail_y-rise),Vector2(w/2,rail_y-rise),Color("c68f51"),4)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)


static func _shaft(c: CanvasItem, r: Rect2, area: Rect2, lift: float) -> void:
	c.draw_rect(r, Color("121515"))
	if lift < 0.01:
		return
	var shift: Vector2 = (area.position * 0.065).floor()
	var y: float = floorf((r.position.y-shift.y)/142)*142 + shift.y
	while y < r.end.y:
		for j: int in range(3):
			var strip := Rect2(r.position.x,y+j*6,r.size.x,6).intersection(r)
			if strip.has_area():
				c.draw_rect(strip,[Color("202322"),Color("30302a"),Color("201c19")][j])
		var x: float = floorf((r.position.x-shift.x)/164)*164 + shift.x
		while x < r.end.x:
			var pier := Rect2(x,y,16,142).intersection(r)
			if pier.has_area():
				c.draw_rect(pier,Color("252522"))
			x += 164
		y += 142
