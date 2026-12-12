class_name CombatViewRules
extends RefCounted
## The spawn perimeter and rendered battlefield share one logical view at every window size.

const WIDTH: float = 1280.0
const HEIGHT: float = 720.0
const SIZE: Vector2 = Vector2(WIDTH, HEIGHT)


static func screen_rect(viewport: Vector2) -> Rect2:
	var factor: float = minf(viewport.x / WIDTH, viewport.y / HEIGHT)
	var dimensions: Vector2 = SIZE * maxf(0.001, factor)
	return Rect2((viewport - dimensions) / 2, dimensions)
