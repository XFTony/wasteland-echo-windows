extends RefCounted
## Ground-level evidence only. No pickups, collision bodies or save flags.

const TALES: Dictionary = {
	"echo_district": ["失物 01 · 广场电台有卷没播完的寻人带。", "磁带背面写着「阿禾，听见就敲三下」。", "广播断了两秒。远处的水管响了三下。"],
	"freight_nexus": ["失物 02 · 末班车开走了，站台还压着两张票。", "两张票都没打孔。背面画着一条检修道。", "调度台传回报平安的口信。两人都走了检修道。"],
	"red_basin": ["失物 03 · 观测员把最后一壶水留在了风标下。", "壶盖下压着半张纸「留给下一个人」。", "观测台收到新留言「水喝了，壶里补了半壶」。"],
}
const INK := Color("251916")
const RUST := Color("9b4327")
const BRASS := Color("cb9051")
const PAPER := Color("d6be88")
const OLIVE := Color("747146")


static func note(id: String, stage: int) -> String:
	return TALES[id][stage] if TALES.has(id) else ""


static func location(id: String, origin: Vector2) -> Vector2:
	return origin + {"echo_district": Vector2(-158, -82), "freight_nexus": Vector2(148, 111),
		"red_basin": Vector2(-165, 92)}.get(id, Vector2.ZERO)


static func paint(c: CanvasItem, id: String, at: Vector2, live: bool, time: float) -> void:
	if not TALES.has(id):
		return
	c.draw_set_transform(at.round(), 0, Vector2(2, 2))
	c.draw_rect(Rect2(-21, -6, 43, 16), Color("190f0b55"))
	c.draw_rect(Rect2(-17, -8, 34, 20), Color("1c160d44"))
	match id:
		"echo_district":
			c.draw_polyline(PackedVector2Array([Vector2(-28, -7), Vector2(-24, 0), Vector2(-26, 7),
				Vector2(-19, 10), Vector2(-12, 5)]), INK, 1.4)
			c.draw_rect(Rect2(-16, -10, 26, 20), INK)
			c.draw_rect(Rect2(-15, -9, 24, 16), Color("71472e"))
			c.draw_rect(Rect2(-14, -8, 22, 3), BRASS)
			c.draw_rect(Rect2(-12, -4, 18, 10), INK)
			for i: int in range(5):
				c.draw_rect(Rect2(-13 + i * 3, -7, 2, 1), INK)
			for x: int in [-15, 7]:
				c.draw_rect(Rect2(x, -4, 1, 9), BRASS)
				c.draw_rect(Rect2(x, 6, 2, 1), PAPER)
			for x: int in [-8, 2]:
				c.draw_circle(Vector2(x, 1), 4, PAPER)
				c.draw_circle(Vector2(x, 1), 2, INK)
				c.draw_rect(Rect2(Vector2(x, 1) + Vector2.from_angle(time * 3 if live else 0).round() * 2, Vector2.ONE), RUST)
			c.draw_rect(Rect2(4, -7, 3, 1), Color("a7f994") if live else RUST)
			for i: int in range(2):
				c.draw_rect(Rect2(12 + i * 3, -6 + i * 8, 10, 7), INK)
				c.draw_rect(Rect2(13 + i * 3, -5 + i * 8, 8, 3), PAPER)
		"freight_nexus":
			c.draw_rect(Rect2(-21, -6, 30, 16), INK)
			c.draw_rect(Rect2(-20, -5, 28, 13), Color("744328"))
			c.draw_rect(Rect2(-12, -10, 12, 4), INK, false, 2)
			c.draw_rect(Rect2(-11, -10, 10, 1), BRASS)
			c.draw_rect(Rect2(-20, -5, 28, 2), Color("ac7043"))
			c.draw_rect(Rect2(-20, 1, 28, 1), INK)
			c.draw_rect(Rect2(-20, 6, 28, 2), Color("532d1e"))
			for x: int in [-20, 5]:
				for y: int in [-5, 6]:
					c.draw_rect(Rect2(x, y, 3, 2), BRASS)
					c.draw_rect(Rect2(x + 1, y, 1, 1), INK)
			for x: int in [-16, 2]:
				c.draw_rect(Rect2(x, -5, 3, 13), Color("432719"))
				c.draw_rect(Rect2(x, 0, 3, 3), BRASS)
			for i: int in range(2):
				var a := Vector2(9 + 4 * i, -10 + 10 * i)
				c.draw_rect(Rect2(a, Vector2(14, 8)), INK)
				c.draw_rect(Rect2(a + Vector2.ONE, Vector2(12, 6)), PAPER)
				c.draw_rect(Rect2(a + Vector2(2, 2), Vector2(7, 1)), RUST)
				c.draw_rect(Rect2(a + Vector2(10, 1), Vector2(1, 6)), Color("94784a"))
				for j: int in range(4):
					c.draw_rect(Rect2(a + Vector2(2 + j * 2, 4), Vector2(1, 2)), Color("795637"))
			c.draw_rect(Rect2(-8, -2, 6, 3), Color("b0d294") if live else BRASS)
		"red_basin":
			c.draw_rect(Rect2(-19, -15, 2, 25), INK)
			var lift: int = roundi(sin(time * 4.0) * 2)
			for i: int in range(6):
				c.draw_rect(Rect2(-17 + i * 3, -14 + roundi(i * lift / 5.0), 3, 6 - floori(i / 2.0)), RUST if i % 2 == 0 else PAPER)
			c.draw_rect(Rect2(-8, 5, 24, 4), Color("533523"))
			c.draw_rect(Rect2(-5, -6, 14, 16), INK)
			c.draw_rect(Rect2(-4, -5, 12, 13), OLIVE)
			c.draw_rect(Rect2(-3, -4, 2, 10), Color("a39a67"))
			c.draw_rect(Rect2(6, -4, 2, 12), Color("4e492b"))
			c.draw_rect(Rect2(-4, 6, 12, 2), Color("433724"))
			c.draw_rect(Rect2(-1, -9, 6, 4), BRASS)
			c.draw_rect(Rect2(0, -9, 3, 1), PAPER)
			for i: int in range(7):
				c.draw_rect(Rect2(-13 + 4 * i, 9 + i % 2, 3, 1), Color("c28046"))
			c.draw_rect(Rect2(0, -5, 3, 13), Color("473326"))
			c.draw_rect(Rect2(11, -2, 9, 7), PAPER)
			c.draw_rect(Rect2(12, 0, 5, 1), RUST)
			if live:
				c.draw_rect(Rect2(4, 2, 3, 5), Color("88b2b1"))
	c.draw_set_transform(Vector2.ZERO)
