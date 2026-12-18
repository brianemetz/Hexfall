extends Node3D

# 3D view of the battlefield.
#
# The game rules still run on the 2D hex grid (TileMapLayer, Unit and
# Property nodes). This node only draws them in 3D: it builds terrain from
# the tilemap once, then every frame mirrors units, properties, the hex
# cursor, move highlights and fog of war. That keeps every rule, the AI and
# save games exactly as they were.
#
# 2D pixel position (x, y) maps to 3D (x / 64, height, y / 64), so one hex
# is about one unit wide.

const PX = 1.0 / 64.0
const TERRAIN_SHADER = preload("res://Scripts/View3D/terrain.gdshader")
const WATER_SHADER = preload("res://Scripts/View3D/water.gdshader")
const UnitModels = preload("res://Scripts/View3D/unit_models.gd")
const PropertyModels = preload("res://Scripts/View3D/property_models.gd")
const EFFECTS_SCRIPT = preload("res://Scripts/View3D/effects_3d.gd")

# Hex corners (pointy top), matching the 64x64 TileSet, in 3D units.
const CORNERS = [
	Vector2(0, -0.5), Vector2(0.5, -0.25), Vector2(0.5, 0.25),
	Vector2(0, 0.5), Vector2(-0.5, 0.25), Vector2(-0.5, -0.25),
]

const WATER_LEVEL = -0.06
const SKIRT_BOTTOM = -0.7

# Ground height, ground color, and what stands on the hex.
const TERRAIN_LOOK = {
	"Plain":      { "h": 0.0,   "color": Color(0.38, 0.56, 0.26) },
	"Road":       { "h": 0.0,   "color": Color(0.40, 0.55, 0.28), "road": true },
	"Desert":     { "h": 0.0,   "color": Color(0.84, 0.73, 0.48) },
	"Wasteland":  { "h": 0.0,   "color": Color(0.55, 0.47, 0.36) },
	"Snowfield":  { "h": 0.0,   "color": Color(0.90, 0.92, 0.95) },
	"Wetland":    { "h": -0.02, "color": Color(0.30, 0.43, 0.30), "reeds": true },
	"Forest":     { "h": 0.0,   "color": Color(0.24, 0.38, 0.18), "trees": 6 },
	"Grove":      { "h": 0.0,   "color": Color(0.33, 0.50, 0.23), "trees": 3 },
	"SnowyGrove": { "h": 0.0,   "color": Color(0.88, 0.90, 0.93), "trees": 3, "snow": true },
	"Hill":       { "h": 0.10,  "color": Color(0.46, 0.52, 0.28), "dome": 0.22 },
	"SnowyHill":  { "h": 0.10,  "color": Color(0.86, 0.88, 0.92), "dome": 0.22 },
	"Mountain":   { "h": 0.20,  "color": Color(0.47, 0.42, 0.35), "peak": 0.55 },
	"Peaks":      { "h": 0.25,  "color": Color(0.44, 0.41, 0.38), "peak": 0.75, "snowcap": true },
	"SnowyPeaks": { "h": 0.25,  "color": Color(0.82, 0.84, 0.88), "peak": 0.75, "snowcap": true },
	"River":      { "h": -0.16, "color": Color(0.36, 0.34, 0.26), "water": true },
	"Bridge":     { "h": -0.16, "color": Color(0.36, 0.34, 0.26), "water": true, "bridge": true },
	"Lake":       { "h": -0.22, "color": Color(0.30, 0.40, 0.32), "water": true },
	"Shallows":   { "h": -0.18, "color": Color(0.70, 0.66, 0.46), "water": true },
	"DeepSea":    { "h": -0.45, "color": Color(0.08, 0.15, 0.24), "water": true },
	"Capital":    { "h": 0.03,  "color": Color(0.52, 0.52, 0.50), "road": true },
	"City":       { "h": 0.03,  "color": Color(0.50, 0.50, 0.48), "road": true },
	"Factory":    { "h": 0.03,  "color": Color(0.46, 0.46, 0.44), "road": true },
	"Airport":    { "h": 0.03,  "color": Color(0.46, 0.48, 0.46) },
	"Port":       { "h": 0.03,  "color": Color(0.48, 0.48, 0.46), "road": true },
}

var world                      # the WorldMap node
var tilemap: TileMapLayer
var used_rect: Rect2i
var cell_height = {}           # cell -> ground height (top of the hex)
var cell_top = {}              # cell -> highest point (for markers)

var state_image: Image
var state_texture: ImageTexture
var state_dirty = true
var terrain_material: ShaderMaterial
var water_material: ShaderMaterial

var cursor: MeshInstance3D
var unit_views = {}            # Unit node -> view (Node3D)
var property_views = {}        # Property node -> view (Node3D)
var rng = RandomNumberGenerator.new()
var effects


func setup(world_map):
	world = world_map
	tilemap = world.tilemap
	used_rect = tilemap.get_used_rect()
	rng.seed = 1234

	state_image = Image.create(max(used_rect.size.x, 1), max(used_rect.size.y, 1), false, Image.FORMAT_RGBA8)
	state_image.fill(Color(1, 0, 0, 1))
	state_texture = ImageTexture.create_from_image(state_image)

	terrain_material = ShaderMaterial.new()
	terrain_material.shader = TERRAIN_SHADER
	terrain_material.set_shader_parameter("cell_state", state_texture)

	water_material = ShaderMaterial.new()
	water_material.shader = WATER_SHADER
	water_material.set_shader_parameter("cell_state", state_texture)
	water_material.set_shader_parameter("cell_origin", Vector2(used_rect.position))
	water_material.set_shader_parameter("cell_count", Vector2(used_rect.size))

	effects = EFFECTS_SCRIPT.new()
	effects.name = "Effects"
	add_child(effects)

	create_environment()
	build_terrain()
	build_water()
	build_cursor()
	build_cloud_shadows()


# ------------------------------------------------------------
# Coordinates
# ------------------------------------------------------------

func to_3d(pos_2d: Vector2, height := 0.0) -> Vector3:
	return Vector3(pos_2d.x * PX, height, pos_2d.y * PX)


func cell_center(cell: Vector2i) -> Vector3:
	return to_3d(tilemap.map_to_local(cell), cell_height.get(cell, 0.0))


func get_height_at_2d(pos_2d: Vector2) -> float:
	return cell_height.get(tilemap.local_to_map(pos_2d), 0.0)


# Where a ground unit stands on this hex (top of hills and peaks, water
# surface for sea hexes).
func get_stand_height(cell) -> float:
	if not cell_height.has(cell):
		return 0.0
	if look_for(cell).get("water", false) and not look_for(cell).get("bridge", false):
		return WATER_LEVEL
	return cell_top.get(cell, 0.0)


func is_cell_visible(cell) -> bool:
	var fog = world.fog
	if fog == null or not fog.enabled or fog.viewer == "":
		return true
	return fog.visible_cells.has(cell)


func cell_from_3d(point: Vector3) -> Vector2i:
	return tilemap.local_to_map(Vector2(point.x, point.z) / PX)


func texel(cell: Vector2i) -> Vector2:
	return Vector2(cell - used_rect.position) + Vector2(0.5, 0.5)


# ------------------------------------------------------------
# Lighting and sky
# ------------------------------------------------------------

func create_environment():
	var env = Environment.new()
	var sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.32, 0.47, 0.68)
	sky_material.sky_horizon_color = Color(0.70, 0.74, 0.78)
	sky_material.ground_horizon_color = Color(0.42, 0.46, 0.50)
	sky_material.ground_bottom_color = Color(0.12, 0.16, 0.2)
	var sky = Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 0.6
	env.ssao_intensity = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.68, 0.75)
	env.fog_density = 0.0015
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.05

	var world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-52, -35, 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 45.0
	sun.shadow_blur = 1.5
	add_child(sun)


# ------------------------------------------------------------
# Terrain
# ------------------------------------------------------------

func look_for(cell: Vector2i) -> Dictionary:
	var name = world.get_terrain_name(cell)
	return TERRAIN_LOOK.get(name, TERRAIN_LOOK["Plain"])


func build_terrain():
	for cell in tilemap.get_used_cells():
		cell_height[cell] = look_for(cell)["h"]
		cell_top[cell] = max(cell_height[cell], 0.0)

	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trees = []
	var reeds = []

	for cell in tilemap.get_used_cells():
		var look = look_for(cell)
		var center = cell_center(cell)
		var color = look["color"]
		# A little per-hex variation so the map does not look tiled.
		var tint = rng.randf_range(-0.035, 0.035)
		color = Color(color.r + tint, color.g + tint, color.b + tint * 0.5)
		add_hex(st, cell, center, color, look)

		if look.has("trees"):
			for i in look["trees"]:
				var offset = random_point_in_hex(0.36)
				trees.append({ "pos": center + Vector3(offset.x, 0, offset.y), "cell": cell,
					"scale": rng.randf_range(0.75, 1.15), "snow": look.get("snow", false) })
		if look.get("reeds", false):
			for i in 7:
				var offset = random_point_in_hex(0.38)
				reeds.append({ "pos": center + Vector3(offset.x, 0, offset.y), "cell": cell,
					"scale": rng.randf_range(0.5, 0.9), "snow": false })
		if look.get("road", false):
			add_roads(st, cell, center)
		if look.get("bridge", false):
			add_bridge(st, cell, center)

	var mesh_instance = MeshInstance3D.new()
	mesh_instance.name = "Terrain"
	mesh_instance.mesh = st.commit()
	mesh_instance.material_override = terrain_material
	add_child(mesh_instance)

	if not trees.is_empty():
		add_child(make_scatter("Trees", make_tree_mesh(), trees))
	if not reeds.is_empty():
		add_child(make_scatter("Reeds", make_reed_mesh(), reeds))


func random_point_in_hex(radius: float) -> Vector2:
	var angle = rng.randf() * TAU
	var r = sqrt(rng.randf()) * radius
	return Vector2(cos(angle) * r, sin(angle) * r * 0.9)


func add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, ca: Color, cb: Color, cc: Color,
		rims: Vector3, cell: Vector2i):
	# Godot treats clockwise triangles as front faces; make sure every
	# top-surface triangle faces up.
	var normal = (c - a).cross(b - a).normalized()
	var points = [a, b, c]
	var colors = [ca, cb, cc]
	if normal.y < 0:
		normal = -normal
		points = [a, c, b]
		colors = [ca, cc, cb]
		rims = Vector3(rims.x, rims.z, rims.y)
	var uv2 = texel(cell)
	for i in 3:
		st.set_normal(normal)
		st.set_color(colors[i])
		st.set_uv(Vector2(rims[i], 0))
		st.set_uv2(uv2)
		st.add_vertex(points[i])


func add_hex(st: SurfaceTool, cell: Vector2i, center: Vector3, color: Color, look: Dictionary):
	var rim_points = []
	for corner in CORNERS:
		rim_points.append(center + Vector3(corner.x, 0, corner.y))

	var top = center
	var top_color = color
	if look.has("peak"):
		top = center + Vector3(rng.randf_range(-0.06, 0.06), look["peak"], rng.randf_range(-0.06, 0.06))
		top_color = Color(0.95, 0.96, 0.98) if look.get("snowcap", false) else color.darkened(0.1)
		cell_top[cell] = top.y
	elif look.has("dome"):
		top = center + Vector3(0, look["dome"], 0)
		top_color = color.lightened(0.06)
		cell_top[cell] = center.y + look["dome"] * 0.8

	for i in 6:
		var a = rim_points[i]
		var b = rim_points[(i + 1) % 6]
		if look.has("peak") or look.has("dome"):
			# Split each face in two so peaks get a ridge, not a plain cone.
			var mid = (a + b) / 2.0 + Vector3(0, (top.y - center.y) * 0.18, 0)
			var mid_color = color.lerp(top_color, 0.25)
			add_tri(st, top, a, mid, top_color, color, mid_color, Vector3(0.0, 1.0, 0.85), cell)
			add_tri(st, top, mid, b, top_color, mid_color, color, Vector3(0.0, 0.85, 1.0), cell)
		else:
			add_tri(st, center, a, b, color, color, color, Vector3(0.0, 1.0, 1.0), cell)

	# Skirt: the side walls down to the base, so height steps look solid.
	var side_color = Color(0.30, 0.25, 0.20) if not look.get("water", false) else Color(0.22, 0.24, 0.22)
	for i in 6:
		var a = rim_points[i]
		var b = rim_points[(i + 1) % 6]
		var a_low = Vector3(a.x, SKIRT_BOTTOM, a.z)
		var b_low = Vector3(b.x, SKIRT_BOTTOM, b.z)
		add_side(st, a, b, b_low, a_low, side_color, cell)


# Wall quad a-b (top edge) to c-d (bottom edge), facing away from `inside`.
func add_side(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, cell: Vector2i, inside = null):
	var normal = (c - a).cross(b - a).normalized()
	var order = [a, b, c, a, c, d]
	if inside == null:
		inside = cell_center(cell)
	var outward = (a + b) / 2.0 - inside
	outward.y = 0
	if normal.dot(outward) < 0:
		normal = -normal
		order = [a, c, b, a, d, c]
	var uv2 = texel(cell)
	for p in order:
		st.set_normal(normal)
		st.set_color(color)
		st.set_uv(Vector2(0, 0))
		st.set_uv2(uv2)
		st.add_vertex(p)


# Road strips from the hex center toward neighboring road-like hexes.
func add_roads(st: SurfaceTool, cell: Vector2i, center: Vector3):
	var road_color = Color(0.24, 0.23, 0.22)
	var linked = 0
	for neighbor in tilemap.get_surrounding_cells(cell):
		if not cell_height.has(neighbor):
			continue
		var look = look_for(neighbor)
		if not (look.get("road", false) or look.get("bridge", false)):
			continue
		var target = to_3d((tilemap.map_to_local(cell) + tilemap.map_to_local(neighbor)) / 2.0, center.y)
		add_strip(st, center, target, 0.11, road_color, cell)
		linked += 1
	if linked == 0 and look_for(cell).has("road") and world.get_terrain_name(cell) == "Road":
		add_strip(st, center - Vector3(0.3, 0, 0), center + Vector3(0.3, 0, 0), 0.11, road_color, cell)


func add_strip(st: SurfaceTool, from: Vector3, to: Vector3, width: float, color: Color, cell: Vector2i):
	var dir = (to - from)
	dir.y = 0
	if dir.length() < 0.001:
		return
	var side = Vector3(-dir.z, 0, dir.x).normalized() * width / 2.0
	var lift = Vector3(0, 0.008, 0)
	var ext = dir.normalized() * width / 2.0
	var a = from - ext - side + lift
	var b = from - ext + side + lift
	var c = to + side + lift
	var d = to - side + lift
	add_tri(st, a, c, b, color, color, color, Vector3(0.3, 0.3, 0.3), cell)
	add_tri(st, a, d, c, color, color, color, Vector3(0.3, 0.3, 0.3), cell)


func add_bridge(st: SurfaceTool, cell: Vector2i, center: Vector3):
	var deck_y = 0.04
	var ends = []
	for neighbor in tilemap.get_surrounding_cells(cell):
		if cell_height.has(neighbor) and not look_for(neighbor).get("water", false):
			ends.append(to_3d((tilemap.map_to_local(cell) + tilemap.map_to_local(neighbor)) / 2.0, deck_y))
	if ends.size() < 2:
		ends = [center + Vector3(-0.5, 0, 0), center + Vector3(0.5, 0, 0)]
	var c = Vector3(center.x, deck_y, center.z)
	for end in ends.slice(0, 2):
		add_box_strip(st, c, end, 0.2, 0.05, Color(0.45, 0.36, 0.26), cell)
	cell_top[cell] = deck_y


# A strip with thickness (bridge deck).
func add_box_strip(st: SurfaceTool, from: Vector3, to: Vector3, width: float, thick: float, color: Color, cell: Vector2i):
	add_strip(st, from, to, width, color, cell)
	var dir = (to - from)
	dir.y = 0
	var side = Vector3(-dir.z, 0, dir.x).normalized() * width / 2.0
	var down = Vector3(0, -thick, 0)
	var dark = color.darkened(0.3)
	var mid = (from + to) / 2.0
	add_side(st, from + side, to + side, to + side + down, from + side + down, dark, cell, mid)
	add_side(st, to - side, from - side, from - side + down, to - side + down, dark, cell, mid)


func make_scatter(node_name: String, mesh: Mesh, items: Array) -> MultiMeshInstance3D:
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		var item = items[i]
		var basis = Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * item["scale"])
		mm.set_instance_transform(i, Transform3D(basis, item["pos"]))
		var t = texel(item["cell"])
		mm.set_instance_custom_data(i, Color(t.x, t.y, 0, 0))
		mm.set_instance_color(i, Color(0.95, 0.96, 1.0) if item["snow"] else Color(1, 1, 1))
	var instance = MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = mm
	var material = ShaderMaterial.new()
	material.shader = preload("res://Scripts/View3D/scatter.gdshader")
	material.set_shader_parameter("cell_state", state_texture)
	instance.material_override = material
	return instance


func make_tree_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_cone(st, Vector3(0, 0, 0), 0.035, 0.14, Color(0.33, 0.22, 0.13), 6)
	add_cone(st, Vector3(0, 0.08, 0), 0.15, 0.30, Color(0.17, 0.33, 0.15), 8)
	add_cone(st, Vector3(0, 0.2, 0), 0.11, 0.24, Color(0.20, 0.38, 0.17), 8)
	return st.commit()


func make_reed_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_cone(st, Vector3(0, 0, 0), 0.04, 0.12, Color(0.42, 0.5, 0.26), 5)
	return st.commit()


static func add_cone(st: SurfaceTool, base: Vector3, radius: float, height: float, color: Color, sides: int):
	var tip = base + Vector3(0, height, 0)
	for i in sides:
		var a0 = TAU * i / sides
		var a1 = TAU * (i + 1) / sides
		var p0 = base + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 = base + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var normal = (p1 - tip).cross(p0 - tip).normalized()
		for p in [tip, p0, p1]:
			st.set_normal(normal)
			st.set_color(color if p != tip else color.lightened(0.15))
			st.add_vertex(p)


func build_water():
	var plane = PlaneMesh.new()
	var map_size = Vector2(used_rect.size) * Vector2(1.0, 0.75)
	plane.size = map_size + Vector2(80, 80)
	plane.subdivide_width = 0
	plane.subdivide_depth = 0
	var water = MeshInstance3D.new()
	water.name = "Water"
	water.mesh = plane
	water.material_override = water_material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var top_left = to_3d(tilemap.map_to_local(used_rect.position))
	water.position = Vector3(top_left.x + map_size.x / 2.0, WATER_LEVEL, top_left.z + map_size.y / 2.0)
	add_child(water)

	# Sea floor far below, so the edge of the world is not empty.
	var floor_mesh = PlaneMesh.new()
	floor_mesh.size = plane.size
	var sea_floor = MeshInstance3D.new()
	sea_floor.mesh = floor_mesh
	var floor_material = StandardMaterial3D.new()
	floor_material.albedo_color = Color(0.05, 0.1, 0.16)
	sea_floor.material_override = floor_material
	sea_floor.position = water.position + Vector3(0, SKIRT_BOTTOM - WATER_LEVEL, 0)
	add_child(sea_floor)


# ------------------------------------------------------------
# Cursor
# ------------------------------------------------------------

func build_cursor():
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a = CORNERS[i]
		var b = CORNERS[(i + 1) % 6]
		var a_in = a * 0.86
		var b_in = b * 0.86
		for p in [a, b, b_in, a, b_in, a_in]:
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p.x, 0, p.y))
	cursor = MeshInstance3D.new()
	cursor.name = "Cursor"
	cursor.mesh = st.commit()
	var material = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.82, 0.3)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.no_depth_test = true
	material.render_priority = 2
	cursor.material_override = material
	cursor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cursor.visible = false
	add_child(cursor)


# ------------------------------------------------------------
# Every frame: mirror the 2D game state
# ------------------------------------------------------------

func _process(delta):
	if world == null:
		return
	drift_clouds(delta)
	sync_state()
	sync_cursor()
	sync_units()
	sync_properties()


func sync_state():
	var image = state_image
	var fog = world.fog
	var fog_on = fog != null and fog.enabled and fog.viewer != ""
	var targets = {}
	for unit in world.get_units():
		if unit.targeted and unit.visible:
			targets[unit.hex_position] = true
	var highlighted = {}
	for cell in world.highlights.get_used_cells():
		highlighted[cell] = true

	var changed = false
	for x in used_rect.size.x:
		for y in used_rect.size.y:
			var cell = used_rect.position + Vector2i(x, y)
			var r = 1.0 if (not fog_on or fog.visible_cells.has(cell)) else 0.0
			var g = 1.0 if highlighted.has(cell) else 0.0
			var b = 1.0 if targets.has(cell) else 0.0
			var c = Color(r, g, b, 1)
			if image.get_pixel(x, y) != c:
				image.set_pixel(x, y, c)
				changed = true
	if changed:
		state_texture.update(image)


func sync_cursor():
	var c2d = world.hex_cursor
	cursor.visible = c2d.visible and world.hovered_cell != null
	if cursor.visible:
		var cell = world.hovered_cell
		cursor.position = cell_center(cell) + Vector3(0, max(cell_height.get(cell, 0.0), WATER_LEVEL) - cell_height.get(cell, 0.0) + 0.02, 0)


func sync_units():
	detect_combat()
	var alive = {}
	for unit in world.get_units():
		alive[unit] = true
		var view = unit_views.get(unit)
		if view == null:
			view = UnitModels.create_view(unit)
			add_child(view)
			unit_views[unit] = view
		UnitModels.update_view(view, unit, self)
	for unit in unit_views.keys():
		if not alive.has(unit):
			var view = unit_views[unit]
			unit_views.erase(unit)
			UnitModels.destroy_view(view, self)


# Combat happens instantly in the rules. Here we notice it (ammo spent, HP
# lost) and play it out: the shooter turns, fires, the shell flies, the
# target is hit. Destroyed units explode when their view is removed.
func detect_combat():
	var shooters = []
	var hit_points = []
	for unit in unit_views.keys():
		var view = unit_views[unit]
		if not is_instance_valid(unit) or not unit.is_in_group("units"):
			hit_points.append(view.global_position + Vector3(0, 0.15 + view.get_node("Model").position.y, 0))
			continue
		var shots = shots_left(unit)
		if shots < view.get_meta("last_ammo"):
			shooters.append(unit)
		if unit.hp < view.get_meta("last_hp"):
			hit_points.append(view.global_position + Vector3(0, 0.15 + view.get_node("Model").position.y, 0))
		view.set_meta("last_ammo", shots)
		view.set_meta("last_hp", unit.hp)

	for shooter in shooters:
		var view = unit_views[shooter]
		var from = view.global_position + Vector3(0, 0.2 + view.get_node("Model").position.y, 0)
		var target = null
		var best = INF
		for p in hit_points:
			var d = p.distance_to(from)
			if d > 0.3 and d < best:
				best = d
				target = p
		if target == null:
			effects.muzzle_flash(from)
			continue
		var dir = target - from
		# Units with a turret swing it toward the target; others turn.
		if view.get_node_or_null("Model/Body/Turret") != null:
			view.set_meta("aim_at", target)
			view.set_meta("aim_until", Time.get_ticks_msec() + 2500)
		else:
			view.set_meta("facing", atan2(-dir.x, -dir.z))
		var role = view.get_meta("role")
		var weapon_name = ""
		if world.last_combat.get("attacker") == shooter:
			weapon_name = str(world.last_combat.get("weapon_name", ""))
		elif world.last_combat.get("defender") == shooter:
			weapon_name = str(world.last_combat.get("reply_name", ""))
		var missile = is_missile_name(weapon_name)
		var arc = 0.0
		if role == "artillery" or (shooter.min_range > 1):
			arc = 0.6 + best * 0.15
		elif missile:
			arc = 0.08 + best * 0.03
		var fly_time = 0.18 + best * 0.06 + arc * 0.4 + (0.25 if missile else 0.0)
		var hit_at = target
		if missile:
			effects.missile(from, target, arc, fly_time, func(): effects.explosion(hit_at, true))
		else:
			effects.projectile(from, target, arc, fly_time, func(): effects.explosion(hit_at))


static func shots_left(unit) -> int:
	var total = unit.ammo
	for x in unit.extra_ammo:
		total += int(x)
	return total


static func is_missile_name(weapon_name: String) -> bool:
	var lower = weapon_name.to_lower()
	for word in ["missile", "sam", "atgm", "rocket", "javelin", "hellfire", "spike", "kornet", "stinger", "igla", "aam",
			"amraam", "sidewinder", "maverick", "harpoon", "tomahawk", "launcher", "r-7", "kh-", "ataka", "vikhr", "brimstone",
			"meteor", "mica", "pl-", "manpads", "anti-ship", "cruise", "rpg", "tow", "torpedo"]:
		if lower.contains(word):
			return true
	return false


# ------------------------------------------------------------
# Cloud shadows: invisible clouds that only cast shadows, drifting
# slowly across the map.
# ------------------------------------------------------------

var clouds: Node3D
var cloud_span = Vector2.ZERO


func build_cloud_shadows():
	clouds = Node3D.new()
	clouds.name = "CloudShadows"
	add_child(clouds)
	var size = Vector2(used_rect.size) * Vector2(1.0, 0.75)
	cloud_span = size + Vector2(12, 12)
	var origin = Vector2(used_rect.position) * Vector2(1.0, 0.75)
	var cloud_rng = RandomNumberGenerator.new()
	cloud_rng.seed = 77
	var count = int(clamp(size.x * size.y / 110.0, 2, 7))
	var material = StandardMaterial3D.new()
	for i in count:
		var cloud = Node3D.new()
		cloud.position = Vector3(origin.x - 6 + cloud_rng.randf() * cloud_span.x, 6.0 + cloud_rng.randf() * 1.5, origin.y - 6 + cloud_rng.randf() * cloud_span.y)
		for k in cloud_rng.randi_range(3, 5):
			var puff = MeshInstance3D.new()
			var sphere_mesh = SphereMesh.new()
			var r = cloud_rng.randf_range(0.45, 0.95)
			sphere_mesh.radius = r
			sphere_mesh.height = r * 0.9
			sphere_mesh.radial_segments = 10
			sphere_mesh.rings = 5
			puff.mesh = sphere_mesh
			puff.material_override = material
			puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			puff.position = Vector3(cloud_rng.randf_range(-1.1, 1.1), cloud_rng.randf_range(-0.2, 0.2), cloud_rng.randf_range(-0.6, 0.6))
			cloud.add_child(puff)
		clouds.add_child(cloud)


func drift_clouds(delta: float):
	if clouds == null:
		return
	var min_x = float(used_rect.position.x) - 6.0
	for cloud in clouds.get_children():
		cloud.position.x += delta * 0.25
		cloud.position.z += delta * 0.06
		if cloud.position.x > min_x + cloud_span.x:
			cloud.position.x -= cloud_span.x
		if cloud.position.z > float(used_rect.position.y) * 0.75 - 6.0 + cloud_span.y:
			cloud.position.z -= cloud_span.y


# Point above a unit's model (for the command menu).
func unit_anchor(unit) -> Vector3:
	var view = unit_views.get(unit)
	if view == null:
		return to_3d(unit.position, get_stand_height(unit.hex_position))
	return view.global_position + Vector3(0, view.get_node("Model").position.y + 0.15, 0)


func sync_properties():
	for prop in world.properties.values():
		var view = property_views.get(prop)
		if view == null:
			view = PropertyModels.create_view(prop, self)
			add_child(view)
			property_views[prop] = view
		PropertyModels.update_view(view, prop, self)
