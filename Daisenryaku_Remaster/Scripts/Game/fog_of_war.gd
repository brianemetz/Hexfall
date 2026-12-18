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
			if unit.is_airborne():
				add_radius(cells, unit.hex_position, radius)
			else:
				add_sight(cells, unit.hex_position, radius)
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


# ------------------------------------------------------------
# LINE OF SIGHT
# ------------------------------------------------------------
# Units on the ground cannot see through forests, hills, mountains or
# towns. A hex hides what is behind it, not itself: a unit standing in
# a forest is seen, a unit two hexes beyond it is not. Units on a hill
# or mountain look over forests, towns and other hills; only mountains
# and peaks still block them. Aircraft in the air and the hexes right
# next to a unit are always seen.
const BLOCKS_LOW = ["Forest", "Hill", "SnowyHill", "Mountain", "Peaks", "SnowyPeaks", "City", "Capital", "Factory"]
const BLOCKS_HIGH = ["Mountain", "Peaks", "SnowyPeaks"]
const HIGH_GROUND = ["Hill", "SnowyHill", "Mountain", "Peaks", "SnowyPeaks"]

var sight_cache = {}      # Vector4i(from, to, with the high flag in w) -> bool


func add_sight(cells: Dictionary, center: Vector2i, radius: int):
	var high = world.get_terrain_name(center) in HIGH_GROUND
	for y in range(center.y - radius, center.y + radius + 1):
		for x in range(center.x - radius - 1, center.x + radius + 2):
			var cell = Vector2i(x, y)
			if cells.has(cell):
				continue
			var d = world.hex_distance(center, cell)
			if d <= radius and (d <= 1 or has_line_of_sight(center, cell, high)):
				cells[cell] = true


func has_line_of_sight(from: Vector2i, to: Vector2i, high := false) -> bool:
	var key = Vector4i(from.x, from.y, to.x, to.y * 2 + (1 if high else 0))
	var hit = sight_cache.get(key)
	if hit != null:
		return hit
	var blockers = BLOCKS_HIGH if high else BLOCKS_LOW
	var clear = true
	for cell in hex_line(from, to):
		if cell == from or cell == to:
			continue
		if world.get_terrain_name(cell) in blockers:
			clear = false
			break
	sight_cache[key] = clear
	return clear


# Hexes on the straight line between two cells (both ends included).
# The line is nudged a little so it never runs exactly along an edge.
func hex_line(from: Vector2i, to: Vector2i) -> Array:
	var a = world.offset_to_cube(from)
	var b = world.offset_to_cube(to)
	var n = world.hex_distance(from, to)
	var result = []
	var ax = a.x + 1e-6
	var ay = a.y + 2e-6
	var az = a.z - 3e-6
	for i in n + 1:
		var t = float(i) / float(max(n, 1))
		var x = lerpf(ax, b.x + 1e-6, t)
		var y = lerpf(ay, b.y + 2e-6, t)
		var z = lerpf(az, b.z - 3e-6, t)
		var rx = roundi(x)
		var ry = roundi(y)
		var rz = roundi(z)
		var dx = absf(rx - x)
		var dy = absf(ry - y)
		var dz = absf(rz - z)
		if dx > dy and dx > dz:
			rx = -ry - rz
		elif dy > dz:
			ry = -rx - rz
		# Back to odd-r offset: row = r (y), column = q + (r - (r & 1)) / 2.
		result.append(Vector2i(rx + (ry - (ry & 1)) / 2, ry))
	return result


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
