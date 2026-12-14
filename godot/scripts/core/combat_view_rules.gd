class_name CombatViewRules
extends RefCounted
## The spawn perimeter and rendered battlefield share one logical view at every window size.

const WIDTH: float = 1280.0
const HEIGHT: float = 720.0
const SIZE: Vector2 = Vector2(WIDTH, HEIGHT)


# Ground Y projects toward the camera. A vertical sprite stays upright.
const STATION_Y: float = 0.8191520443 # sin(55 degrees)
const FIELD_Y: float = 0.9063077870 # sin(65 degrees)


static func floor_scale(model: RunSimulation) -> float:
	if not model.field_styles or not model.save.settings.get("obliqueView", true):
		return 1.0
	return STATION_Y if model.station != null else FIELD_Y


static func screen_rect(viewport: Vector2) -> Rect2:
	var factor: float = minf(viewport.x / WIDTH, viewport.y / HEIGHT)
	var dimensions: Vector2 = SIZE * maxf(0.001, factor)
	return Rect2((viewport - dimensions) / 2, dimensions)
