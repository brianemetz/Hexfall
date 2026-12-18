extends Node2D

# Fog of war. Darkens hexes the viewing nation cannot see and hides
# enemy units standing in them. WorldMap owns one of these and calls
# recompute() whenever units move, appear or die.

const FOG_COLOR = Color(0.02, 0.03, 0.05, 0.55)

# Vision radius by unit "icon" kind (units.json may also set "vision").
const DEFAULT_VISION = {
	"infantry": 2, "ifv": 3, "armor": 2, "artillery": 2,
	"air_defense": 3, "rotary": 3, "fixed_wing": 4, "naval": 4, "bomber": 3,
}
const PROPERTY_VISION = 1

const CORNERS = [
	Vector2(0, -32), Vector2(32, -16), Vector2(32, 16),
	Vector2(0, 32), Vector2(-32, 16), Vector2(-32, -16),
]

var world = null          # the WorldMap
var enabled = false
var viewer = ""           # nation whose view is shown
var visible_cells = {}    # cell -> true, for `viewer`
# Cells revealed by an ambush until the end of the current turn.
var revealed_units = []


func setup(world_map, is_enabled: bool):
	world = world_map
	enabled = is_enabled


static func get_vision(unit) -> int:
	# Aircraft see further the higher they fly (+1 per layer).
	var lift = max(int(unit.altitude) - 1, 0) if unit.get("altitude") != null and unit.category == "air" else 0
	return base_vision(unit) + lift


static func base_vision(unit) -> int:
	if UnitCatalog.has_type(unit.unit_name):
		var data = UnitCatalog.get_data(unit.unit_name)
		var extra = int(data.get("vision_add", 0))
		if data.has("vision"):
			return int(data["vision"]) + extra
		return DEFAULT_VISION.get(data["icon"], 2) + extra
	return 2


# Every cell `nation` can see right now.
func compute_visible(nation) -> Dictionary:
	var cells = {}
	for unit in world.get_units():
		if world.are_allies(unit.nation, nation):
			var radius = get_vision(unit)
			if world.has_method("weather_vision_penalty"):
				radius = max(1, radius - world.weather_vision_penalty(unit))
			add_radius(cells, unit.hex_position, radius)
	for prop in world.properties.values():
		if world.are_allies(prop.nation, nation) and prop.nation != Nations.NEUTRAL:
			add_radius(cells, prop.hex_position, PROPERTY_VISION)
	return cells


func add_radius(cells: Dictionary, center: Vector2i, radius: int):
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius - 1, center.x + radius + 2):
			var cell = Vector2i(x, y)
			if world.hex_distance(center, cell) <= radius:
				cells[cell] = true


func is_visible_to(unit, nation) -> bool:
	if world.are_allies(unit.nation, nation):
		return true
	# Submerged submarines need sonar, fog of war or not.
	if world.is_hidden_sub(unit, nation):
		return false
	if not enabled:
		return true
	if unit in revealed_units:
		return true
	if nation == viewer:
		return visible_cells.has(unit.hex_position)
	return compute_visible(nation).has(unit.hex_position)


func recompute(new_viewer):
	viewer = new_viewer
	if enabled and viewer != "":
		visible_cells = compute_visible(viewer)
	else:
		visible_cells = {}

	for unit in world.get_units():
		unit.visible = viewer == "" or is_visible_to(unit, viewer)
	queue_redraw()


func clear_reveals():
	revealed_units.clear()


func _draw():
	if not enabled or viewer == "":
		return
	for cell in world.tilemap.get_used_cells():
		if not visible_cells.has(cell):
			var center = world.tilemap.map_to_local(cell)
			var points = PackedVector2Array()
			for corner in CORNERS:
				points.append(center + corner)
			draw_colored_polygon(points, FOG_COLOR)
