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
const V = preload("res://Scripts/View3D/vehicle_builder.gd")
const Kit = preload("res://Scripts/View3D/mesh_kit.gd")

# Hex corners (pointy top), matching the 64x64 TileSet, in 3D units.
const CORNERS = [
	Vector2(0, -0.5), Vector2(0.5, -0.25), Vector2(0.5, 0.25),
	Vector2(0, 0.5), Vector2(-0.5, 0.25), Vector2(-0.5, -0.25),
]

# Photo textures for the ground (CC0, Poly Haven, 1k JPG). One set per
# surface type, in the order of the "mat" numbers below. Fetch them with
# tools/get_terrain_textures.bat. If any are missing the drawn ground is
# used instead.
const PHOTO_DIR = "res://Assets/Textures/Terrain/"
const PHOTO_SETS = [
	"aerial_grass_rock",    # 0 grass
	"aerial_beach_01",      # 1 sand
	"aerial_rocks_02",      # 2 rock
	"snow_02",              # 3 snow
	"concrete_floor_02",    # 4 paved
	"aerial_mud_1",         # 5 mud
	"aerial_ground_rock",   # 6 earth / forest floor
	"coast_sand_rocks_02",  # 7 river bed
	"aerial_asphalt_01",    # 8 asphalt
]
# World units covered by one repeat of each texture (a hex is about 1 wide).
const PHOTO_REPEAT = [2.0, 2.5, 1.6, 1.2, 0.8, 2.0, 1.6, 0.9, 1.6]
const PHOTO_ALBEDO_SIZE = 1024
const PHOTO_DETAIL_SIZE = 512   # normal and roughness maps

const WATER_LEVEL = -0.06
const SKIRT_BOTTOM = -0.7

# Ground height, ground color, and what stands on the hex.
# mat: surface type for the terrain shader's detail (see terrain.gdshader):
# 0 grass, 1 sand, 2 rock, 3 snow, 4 paved, 5 mud, 6 earth, 7 river bed, 8 asphalt
const TERRAIN_LOOK = {
	"Plain":      { "h": 0.0,   "color": Color(0.33, 0.40, 0.22), "mat": 0, "bump": 0.014, "bushes": 2 },
	"Road":       { "h": 0.0,   "color": Color(0.35, 0.40, 0.24), "mat": 0, "road": true },
	"Desert":     { "h": 0.0,   "color": Color(0.72, 0.62, 0.44), "mat": 1, "bump": 0.03, "rocks": 1 },
	"Wasteland":  { "h": 0.0,   "color": Color(0.47, 0.40, 0.31), "mat": 6, "bump": 0.02, "rocks": 4 },
	"Snowfield":  { "h": 0.0,   "color": Color(0.86, 0.88, 0.91), "mat": 3, "bump": 0.02 },
	"Wetland":    { "h": -0.02, "color": Color(0.27, 0.33, 0.22), "mat": 5, "bump": 0.006, "reeds": true },
	"Forest":     { "h": 0.0,   "color": Color(0.20, 0.25, 0.14), "mat": 6, "bump": 0.016, "trees": 8 },
	"Grove":      { "h": 0.0,   "color": Color(0.29, 0.36, 0.19), "mat": 0, "bump": 0.014, "trees": 4, "broadleaf": true },
	"SnowyGrove": { "h": 0.0,   "color": Color(0.84, 0.86, 0.89), "mat": 3, "bump": 0.016, "trees": 4, "snow": true },
	"Hill":       { "h": 0.10,  "color": Color(0.38, 0.41, 0.24), "mat": 0, "dome": 0.24, "rocks": 2 },
	"SnowyHill":  { "h": 0.10,  "color": Color(0.84, 0.86, 0.90), "mat": 3, "dome": 0.24, "rocks": 1 },
	"Mountain":   { "h": 0.20,  "color": Color(0.42, 0.39, 0.34), "mat": 2, "peak": 0.55, "rocks": 3 },
	"Peaks":      { "h": 0.25,  "color": Color(0.40, 0.38, 0.36), "mat": 2, "peak": 0.80, "snowcap": true, "rocks": 2 },
	"SnowyPeaks": { "h": 0.25,  "color": Color(0.80, 0.82, 0.86), "mat": 3, "peak": 0.80, "snowcap": true },
	"River":      { "h": -0.16, "color": Color(0.30, 0.29, 0.23), "mat": 7, "water": true },
	"Bridge":     { "h": -0.16, "color": Color(0.30, 0.29, 0.23), "mat": 7, "water": true, "bridge": true },
	"Lake":       { "h": -0.22, "color": Color(0.26, 0.31, 0.26), "mat": 7, "water": true },
	"Shallows":   { "h": -0.18, "color": Color(0.58, 0.54, 0.40), "mat": 1, "water": true },
	"DeepSea":    { "h": -0.45, "color": Color(0.07, 0.11, 0.15), "mat": 7, "water": true },
	"Capital":    { "h": 0.03,  "color": Color(0.46, 0.46, 0.44), "mat": 4, "road": true },
	"City":       { "h": 0.03,  "color": Color(0.45, 0.45, 0.43), "mat": 4, "road": true },
	"Factory":    { "h": 0.03,  "color": Color(0.42, 0.42, 0.40), "mat": 4, "road": true },
	"Airport":    { "h": 0.03,  "color": Color(0.42, 0.43, 0.41), "mat": 4 },
	"Port":       { "h": 0.03,  "color": Color(0.43, 0.43, 0.41), "mat": 4, "road": true },
}

const ROCK_COLOR = Color(0.40, 0.37, 0.33)
const SNOW_COLOR = Color(0.90, 0.92, 0.95)
const HEX_RINGS = 4            # subdivisions of a land hex (sculpted surface)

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
var height_noise := FastNoiseLite.new()
var ridge_noise := FastNoiseLite.new()
var current_mat = 0.0          # surface type written into UV.y
var effects
var island_mode = false        # battle close-up: water only on water hexes, no sea or clouds


func setup(world_map):
	world = world_map
	tilemap = world.tilemap
	used_rect = tilemap.get_used_rect()
	rng.seed = 1234
	height_noise.seed = 1234
	height_noise.frequency = 1.6
	height_noise.fractal_octaves = 3
	ridge_noise.seed = 99
	ridge_noise.frequency = 2.4
	ridge_noise.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	ridge_noise.fractal_octaves = 3

	state_image = Image.create(max(used_rect.size.x, 1), max(used_rect.size.y, 1), false, Image.FORMAT_RGBA8)
	state_image.fill(Color(1, 0, 0, 1))
	state_texture = ImageTexture.create_from_image(state_image)

	terrain_material = ShaderMaterial.new()
	terrain_material.shader = TERRAIN_SHADER
	terrain_material.set_shader_parameter("cell_state", state_texture)
	apply_photo_textures(terrain_material)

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
	build_cell_info()
	build_water()
	build_cursor()
	build_cloud_shadows()
	setup_battle_marks()


# Loads the ground photo textures into texture arrays (one layer per
# surface type) and switches the terrain shader to them. Returns false and
# leaves the drawn ground in place if any texture is missing.
static var _photo_arrays = {}   # built once, shared by the map and the battle close-up

func apply_photo_textures(material: ShaderMaterial) -> bool:
	if not _photo_arrays.is_empty():
		for key in _photo_arrays:
			material.set_shader_parameter(key, _photo_arrays[key])
		material.set_shader_parameter("photo_repeat", PackedFloat32Array(PHOTO_REPEAT))
		material.set_shader_parameter("use_photos", true)
		return true
	var albedo: Array[Image] = []
	var normal: Array[Image] = []
	var rough: Array[Image] = []
	for set_name in PHOTO_SETS:
		var a = load_photo_image(set_name, "diff", PHOTO_ALBEDO_SIZE, Image.FORMAT_RGBA8, false)
		var n = load_photo_image(set_name, "nor_gl", PHOTO_DETAIL_SIZE, Image.FORMAT_RGBA8, true)
		var r = load_photo_image(set_name, "rough", PHOTO_DETAIL_SIZE, Image.FORMAT_L8, false)
		if a == null or n == null or r == null:
			push_warning("Ground texture set '%s' is missing from %s, using the drawn ground. Run tools/get_terrain_textures.bat." % [set_name, PHOTO_DIR])
			material.set_shader_parameter("use_photos", false)
			return false
		albedo.append(a)
		normal.append(n)
		rough.append(r)

	var albedo_array = Texture2DArray.new()
	var normal_array = Texture2DArray.new()
	var rough_array = Texture2DArray.new()
	if albedo_array.create_from_images(albedo) != OK or normal_array.create_from_images(normal) != OK \
			or rough_array.create_from_images(rough) != OK:
		push_warning("Could not build the ground texture arrays, using the drawn ground.")
		material.set_shader_parameter("use_photos", false)
		return false

	material.set_shader_parameter("photo_albedo", albedo_array)
	material.set_shader_parameter("photo_normal", normal_array)
	material.set_shader_parameter("photo_rough", rough_array)
	_photo_arrays = { "photo_albedo": albedo_array, "photo_normal": normal_array, "photo_rough": rough_array }
	material.set_shader_parameter("photo_repeat", PackedFloat32Array(PHOTO_REPEAT))
	material.set_shader_parameter("use_photos", true)
	return true


func load_photo_image(set_name: String, kind: String, size: int, format: Image.Format, is_normal: bool) -> Image:
	var path = PHOTO_DIR + "%s_%s_1k.jpg" % [set_name, kind]
	if not ResourceLoader.exists(path):
		return null
	var texture = load(path) as Texture2D
	if texture == null:
		return null
	var image = texture.get_image()
	if image == null:
		return null
	if image.is_compressed():
		image.decompress()
	if image.has_mipmaps():
		image.clear_mipmaps()
	image.convert(format)
	if image.get_width() != size or image.get_height() != size:
		image.resize(size, size, Image.INTERPOLATE_CUBIC)
	image.generate_mipmaps(is_normal)
	return image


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
	# Daylight: a clear blue sky that also lights the scene, so shadows
	# pick up a cool sky tint and lit faces a warm sun tint.
	var sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.23, 0.40, 0.66)
	sky_material.sky_horizon_color = Color(0.62, 0.70, 0.78)
	sky_material.sky_curve = 0.12
	sky_material.ground_horizon_color = Color(0.48, 0.50, 0.50)
	sky_material.ground_bottom_color = Color(0.18, 0.19, 0.18)
	sky_material.sun_angle_max = 20.0
	var sky = Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.6
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	# Contact shadows under units, trees and in the creases of hills.
	env.ssao_enabled = true
	env.ssao_radius = 0.35
	env.ssao_intensity = 1.6
	env.ssao_power = 1.4
	env.ssao_detail = 0.6
	env.ssil_enabled = true
	env.ssil_radius = 1.0
	env.ssil_intensity = 0.6
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_bloom = 0.02
	env.glow_hdr_threshold = 1.2
	# Light haze toward the horizon for depth.
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.70, 0.80)
	env.fog_sun_scatter = 0.15
	env.fog_density = 0.004
	env.fog_aerial_perspective = 0.25
	env.fog_sky_affect = 0.3
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.95
	env.adjustment_contrast = 1.06

	var world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	weather_env = env

	var sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48, -35, 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_angular_distance = 0.6    # slightly soft shadow edges
	sun.shadow_enabled = true
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 45.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.0
	add_child(sun)
	weather_sun = sun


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
	var broadleaf = []
	var reeds = []
	var rocks = []
	var bushes = []

	for cell in tilemap.get_used_cells():
		var look = look_for(cell)
		var center = cell_center(cell)
		var color = look["color"]
		# A little per-hex variation so the map does not look tiled.
		var tint = rng.randf_range(-0.025, 0.025)
		color = Color(color.r + tint, color.g + tint * 0.9, color.b + tint * 0.6)
		add_hex(st, cell, center, color, look)

		if look.has("trees"):
			for i in look["trees"]:
				var offset = random_point_in_hex(0.38)
				var item = { "pos": surface_point(cell, center, offset), "cell": cell,
					"scale": rng.randf_range(0.7, 1.2), "snow": look.get("snow", false) }
				# Groves are mostly broadleaf, forests mostly conifers.
				if look.get("broadleaf", false) != (rng.randf() < 0.2):
					broadleaf.append(item)
				else:
					trees.append(item)
		if look.get("reeds", false):
			for i in 9:
				var offset = random_point_in_hex(0.4)
				reeds.append({ "pos": surface_point(cell, center, offset), "cell": cell,
					"scale": rng.randf_range(0.5, 0.9), "snow": false })
		for i in int(look.get("rocks", 0)):
			if rng.randf() < 0.75:
				var offset = random_point_in_hex(0.4)
				rocks.append({ "pos": surface_point(cell, center, offset), "cell": cell,
					"scale": rng.randf_range(0.5, 1.4), "snow": look.get("mat", 0) == 3 })
		for i in int(look.get("bushes", 0)):
			if rng.randf() < 0.6 and not world.properties.has(cell):
				var offset = random_point_in_hex(0.42)
				bushes.append({ "pos": surface_point(cell, center, offset), "cell": cell,
					"scale": rng.randf_range(0.6, 1.2), "snow": false })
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
	if not broadleaf.is_empty():
		add_child(make_scatter("Broadleaf", make_broadleaf_mesh(), broadleaf))
	if not reeds.is_empty():
		add_child(make_scatter("Reeds", make_reed_mesh(), reeds))
	if not rocks.is_empty():
		add_child(make_scatter("Rocks", make_rock_mesh(), rocks))
	if not bushes.is_empty():
		add_child(make_scatter("Bushes", make_bush_mesh(), bushes))


# Per-cell ground info for the terrain shader's edge bleed: base colour in
# RGB and surface type + 1 in A (0 for water, which keeps a hard shore).
func build_cell_info():
	var info = Image.create(max(used_rect.size.x, 1), max(used_rect.size.y, 1), false, Image.FORMAT_RGBA8)
	info.fill(Color(0, 0, 0, 0))
	for cell in tilemap.get_used_cells():
		var look = look_for(cell)
		if look.get("water", false):
			continue
		var c: Color = look["color"]
		info.set_pixelv(cell - used_rect.position, Color(c.r, c.g, c.b, (float(look.get("mat", 0)) + 1.0) / 255.0))
	terrain_material.set_shader_parameter("cell_info", ImageTexture.create_from_image(info))
	terrain_material.set_shader_parameter("cell_origin", Vector2(used_rect.position))
	terrain_material.set_shader_parameter("cell_count", Vector2(used_rect.size))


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
		st.set_uv(Vector2(rims[i], current_mat))
		st.set_uv2(uv2)
		st.add_vertex(points[i])


# Hex-shaped distance: 0 at the center, 1 on the rim (pointy-top hex).
static func hex_r(local: Vector2) -> float:
	return max(2.0 * abs(local.x), abs(local.x) + 2.0 * abs(local.y))


# Ground height on a hex at a local offset from its center. The rim always
# sits at the hex's base height, so neighbours of equal height join up.
func surface_height(cell: Vector2i, look: Dictionary, local: Vector2) -> float:
	var base = cell_height.get(cell, 0.0)
	if look.get("water", false) or look.get("road", false) or look.get("mat", 0) == 4:
		return base
	var r = clamp(hex_r(local), 0.0, 1.0)
	var world_p = Vector2(cell_center_flat(cell).x + local.x, cell_center_flat(cell).z + local.y)
	var n = height_noise.get_noise_2dv(world_p)
	if look.has("peak"):
		# Ridged massif with a wandering summit.
		var ridge = ridge_noise.get_noise_2dv(world_p * 1.3) * 0.5 + 0.5
		var shape = pow(1.0 - r, 1.15)
		return base + look["peak"] * shape * (0.62 + 0.55 * ridge) + n * 0.04 * (1.0 - r)
	if look.has("dome"):
		var dome = pow(cos(r * PI / 2.0), 1.4)
		return base + look["dome"] * dome * (0.85 + 0.3 * n) + n * 0.02 * (1.0 - r)
	var falloff = 1.0 - r * r * r
	return base + n * float(look.get("bump", 0.01)) * falloff


func cell_center_flat(cell: Vector2i) -> Vector3:
	return to_3d(tilemap.map_to_local(cell), 0.0)


func surface_point(cell: Vector2i, center: Vector3, offset: Vector2) -> Vector3:
	var look = look_for(cell)
	return Vector3(center.x + offset.x, surface_height(cell, look, offset), center.z + offset.y)


func surface_color(cell: Vector2i, look: Dictionary, local: Vector2, height: float, color: Color) -> Color:
	var world_p = cell_center_flat(cell)
	var n = height_noise.get_noise_2d((world_p.x + local.x) * 2.3 + 40.0, (world_p.z + local.y) * 2.3)
	var c = color * (1.0 + n * 0.10)
	var base = cell_height.get(cell, 0.0)
	if look.has("peak"):
		var t = clamp((height - base) / look["peak"], 0.0, 1.0)
		c = c.lerp(ROCK_COLOR * (0.9 + n * 0.15), clamp(t * 1.4, 0.0, 0.8))
		if look.get("snowcap", false) and t > 0.62 + n * 0.12:
			c = SNOW_COLOR
	elif look.has("dome") and look.get("mat", 0) != 3:
		var t = clamp((height - base) / look["dome"], 0.0, 1.0)
		# Drier, browner grass toward the crest.
		c = c.lerp(Color(0.45, 0.42, 0.28), t * 0.35)
	c.a = 1.0
	return c


func add_hex(st: SurfaceTool, cell: Vector2i, center: Vector3, color: Color, look: Dictionary):
	current_mat = float(look.get("mat", 0))
	var rings = HEX_RINGS
	if look.get("water", false) or look.get("road", false) or look.get("mat", 0) == 4:
		rings = 1
	elif look.has("peak"):
		rings = 6
	var eps = 0.02
	cell_top[cell] = max(cell_height.get(cell, 0.0), 0.0)
	if look.has("peak") or look.has("dome"):
		cell_top[cell] = surface_height(cell, look, Vector2.ZERO) - (0.02 if look.has("peak") else 0.0)

	# Each of the six sectors (center, corner i, corner i+1) is split into a
	# triangular grid; vertex heights come from surface_height().
	for i in 6:
		var a = CORNERS[i]
		var b = CORNERS[(i + 1) % 6]
		var grid = []
		for u in rings + 1:
			var row = []
			for v in u + 1:
				var local = a * (float(u) / rings) + (b - a) * (float(v) / rings)
				var h = surface_height(cell, look, local)
				var p = Vector3(center.x + local.x, h, center.z + local.y)
				# Smooth normal from the height field.
				var hx = surface_height(cell, look, local + Vector2(eps, 0)) - surface_height(cell, look, local - Vector2(eps, 0))
				var hz = surface_height(cell, look, local + Vector2(0, eps)) - surface_height(cell, look, local - Vector2(0, eps))
				var normal = Vector3(-hx / (2.0 * eps), 1.0, -hz / (2.0 * eps)).normalized()
				if rings == 1:
					normal = Vector3.UP
				row.append({ "p": p, "n": normal, "c": surface_color(cell, look, local, h, color), "r": float(u) / rings })
			grid.append(row)
		for u in rings:
			for v in u + 1:
				add_smooth_tri(st, grid[u][v], grid[u + 1][v], grid[u + 1][v + 1], cell)
				if v < u:
					add_smooth_tri(st, grid[u][v], grid[u + 1][v + 1], grid[u][v + 1], cell)

	# Skirt: the side walls down to the base, so height steps look solid.
	var side_color = Color(0.27, 0.23, 0.19) if not look.get("water", false) else Color(0.20, 0.21, 0.19)
	var saved = current_mat
	current_mat = 6.0
	for i in 6:
		var a = center + Vector3(CORNERS[i].x, 0, CORNERS[i].y)
		var b = center + Vector3(CORNERS[(i + 1) % 6].x, 0, CORNERS[(i + 1) % 6].y)
		var a_low = Vector3(a.x, SKIRT_BOTTOM, a.z)
		var b_low = Vector3(b.x, SKIRT_BOTTOM, b.z)
		add_side(st, a, b, b_low, a_low, side_color, cell)
	current_mat = saved


func add_smooth_tri(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary, cell: Vector2i):
	var verts = [a, b, c]
	var face = (c["p"] - a["p"]).cross(b["p"] - a["p"])
	if face.y < 0:
		verts = [a, c, b]
	var uv2 = texel(cell)
	for v in verts:
		st.set_normal(v["n"])
		st.set_color(v["c"])
		st.set_uv(Vector2(v["r"], current_mat))
		st.set_uv2(uv2)
		st.add_vertex(v["p"])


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
		st.set_uv(Vector2(0, current_mat))
		st.set_uv2(uv2)
		st.add_vertex(p)


# Road strips from the hex center toward neighboring road-like hexes.
func add_roads(st: SurfaceTool, cell: Vector2i, center: Vector3):
	var road_color = Color(0.36, 0.35, 0.33)
	current_mat = 8.0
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


func add_bridge(_st: SurfaceTool, cell: Vector2i, center: Vector3):
	var deck_y = 0.04
	var ends = []
	for neighbor in tilemap.get_surrounding_cells(cell):
		if cell_height.has(neighbor) and not look_for(neighbor).get("water", false):
			ends.append(to_3d((tilemap.map_to_local(cell) + tilemap.map_to_local(neighbor)) / 2.0, deck_y))
	if ends.size() < 2:
		ends = [center + Vector3(-0.5, 0, 0), center + Vector3(0.5, 0, 0)]
	var c = Vector3(center.x, deck_y, center.z)
	var a: Vector3 = ends[0]
	var b: Vector3 = ends[1]
	# Prefer the pair of banks most nearly opposite each other.
	var best = 2.0
	for i in ends.size():
		for j in range(i + 1, ends.size()):
			var d = (ends[i] - c).normalized().dot((ends[j] - c).normalized())
			if d < best:
				best = d
				a = ends[i]
				b = ends[j]
	var model = MeshInstance3D.new()
	model.name = "Bridge_%d_%d" % [cell.x, cell.y]
	model.material_override = Kit.vertex_color_material()
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	if best < -0.8:
		# Straight crossing: one steel arch span.
		bridge_span(st, a, b, true)
	else:
		# Bend: two girder spans meeting on a pier in mid-river.
		bridge_span(st, a, c, false)
		bridge_span(st, c, b, false)
	model.mesh = st.commit()
	add_child(model)
	cell_top[cell] = deck_y


# One bridge span from bank `a` to bank `b` (deck top at their height):
# asphalt deck with lane markings and walkways, railings, girders,
# concrete piers down to the river bed, and optionally a pair of steel
# through-arches with hangers.
func bridge_span(st: SurfaceTool, a: Vector3, b: Vector3, arch: bool):
	var flat = Vector3(b.x - a.x, 0, b.z - a.z)
	var length = flat.length()
	var mid = (a + b) / 2.0
	var xf = Transform3D(Basis(Vector3.UP, atan2(-flat.z, flat.x)), Vector3(mid.x, 0, mid.z))
	var deck = a.y
	var asphalt = Color(0.2, 0.2, 0.21)
	var concrete = Color(0.66, 0.64, 0.6)
	var steel = Color(0.32, 0.38, 0.36)
	var paint = Color(0.92, 0.9, 0.82)
	var half_w = 0.075
	# Deck slab, road surface, walkways and markings.
	V.box(st, xf, Vector3(0, deck - 0.02, 0), Vector3(length, 0.03, half_w * 2.0 + 0.03), concrete.darkened(0.1))
	V.box(st, xf, Vector3(0, deck - 0.003, 0), Vector3(length, 0.006, half_w * 2.0 - 0.03), asphalt)
	for side in [-1.0, 1.0]:
		V.box(st, xf, Vector3(0, deck, side * (half_w - 0.005)), Vector3(length, 0.012, 0.022), concrete)
		V.box(st, xf, Vector3(0, deck + 0.0005, side * (half_w - 0.026)), Vector3(length, 0.001, 0.003), paint)
		# Railing: top rail on posts.
		V.box(st, xf, Vector3(0, deck + 0.03, side * (half_w + 0.006)), Vector3(length, 0.004, 0.004), Color(0.75, 0.76, 0.78))
		V.box(st, xf, Vector3(0, deck + 0.017, side * (half_w + 0.006)), Vector3(length, 0.003, 0.003), Color(0.75, 0.76, 0.78))
		var posts = int(length / 0.04)
		for k in posts + 1:
			V.box(st, xf, Vector3(-length / 2.0 + k * length / posts, deck + 0.015, side * (half_w + 0.006)), Vector3(0.004, 0.03, 0.004), Color(0.6, 0.62, 0.64))
		# Girders under the deck.
		V.box(st, xf, Vector3(0, deck - 0.05, side * 0.045), Vector3(length, 0.035, 0.012), steel.darkened(0.2))
		# Street lights.
		for k in 2:
			var x = (-0.25 + k * 0.5) * length
			V.box(st, xf, Vector3(x, deck + 0.04, side * (half_w + 0.012)), Vector3(0.004, 0.08, 0.004), Color(0.3, 0.3, 0.32))
			V.box(st, xf, Vector3(x, deck + 0.08, side * (half_w - 0.002)), Vector3(0.008, 0.004, 0.03), Color(0.95, 0.9, 0.7))
	var dashes = int(length / 0.05)
	for k in dashes:
		V.box(st, xf, Vector3(-length / 2.0 + 0.025 + k * 0.05, deck + 0.0005, 0), Vector3(0.022, 0.001, 0.004), paint)
	# Piers: twin columns with a cap beam, down to the river bed.
	var pier_xs = [0.0] if arch else [-length / 2.0 + 0.02, length / 2.0 - 0.02]
	if arch:
		pier_xs = [-length / 2.0 + 0.03, length / 2.0 - 0.03]
	for x in pier_xs:
		var bottom = -0.2
		var top = deck - 0.065
		for side in [-1.0, 1.0]:
			V.cyl(st, xf, Vector3(x, bottom, side * 0.045), 0.018, top - bottom, concrete, 12, "y")
		V.box(st, xf, Vector3(x, top + 0.008, 0), Vector3(0.04, 0.018, 0.13), concrete.darkened(0.05))
		V.box(st, xf, Vector3(x, bottom + 0.02, 0), Vector3(0.06, 0.04, 0.14), concrete.darkened(0.2))
	if arch:
		# Through-arches over the roadway with vertical hangers.
		var rise = 0.16
		var segments = 14
		for side in [-1.0, 1.0]:
			var z = side * (half_w + 0.002)
			var prev = null
			for k in segments + 1:
				var t = float(k) / segments
				var x = -length / 2.0 * 0.92 + t * length * 0.92
				var y = deck + rise * 4.0 * t * (1.0 - t)
				var p = Vector3(x, y, z)
				if prev != null:
					var seg = p - prev
					var seg_xf = xf * Transform3D(Basis(Vector3.FORWARD, -atan2(seg.y, seg.x)), (p + prev) / 2.0)
					V.box(st, seg_xf, Vector3.ZERO, Vector3(seg.length() + 0.004, 0.014, 0.012), steel)
				if k > 0 and k < segments and k % 2 == 0:
					V.box(st, xf, Vector3(x, (deck + y) / 2.0, z), Vector3(0.003, y - deck, 0.003), steel.lightened(0.1))
				prev = p
		# Wind bracing across the top of the arches.
		for k in [4, 7, 10]:
			var t = float(k) / segments
			var x = -length / 2.0 * 0.92 + t * length * 0.92
			var y = deck + rise * 4.0 * t * (1.0 - t)
			V.box(st, xf, Vector3(x, y, 0), Vector3(0.008, 0.008, half_w * 2.0), steel)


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
		mm.set_instance_custom_data(i, Color(t.x, t.y, 1.0 if item["snow"] else 0.0, 0))
		var v = rng.randf_range(0.82, 1.12)
		var tint = Color(v, v * rng.randf_range(0.96, 1.04), v * rng.randf_range(0.92, 1.0))
		mm.set_instance_color(i, tint)
	var instance = MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = mm
	var material = ShaderMaterial.new()
	material.shader = preload("res://Scripts/View3D/scatter.gdshader")
	material.set_shader_parameter("cell_state", state_texture)
	instance.material_override = material
	return instance


func make_tree_mesh() -> Mesh:
	# Conifer: a tapering trunk and five tiers of jagged, drooping branches,
	# darker and denser low down, lighter new growth toward the top.
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_cone(st, Vector3(0, 0, 0), 0.02, 0.34, Color(0.24, 0.17, 0.11), 7)
	var tiers = 5
	for k in tiers:
		var f = float(k) / (tiers - 1)
		var base = Vector3(0, 0.05 + f * 0.24, 0)
		var radius = lerp(0.14, 0.05, f)
		var height = lerp(0.13, 0.12, f)
		var color = Color(0.08, 0.15, 0.08).lerp(Color(0.15, 0.25, 0.12), f)
		add_branch_tier(st, base, radius, height, color, 9 + (k % 2), k * 13)
	return st.commit()


func make_broadleaf_mesh() -> Mesh:
	# Broadleaf: a forked trunk and an uneven crown of foliage clumps,
	# sunlit on top and shaded underneath.
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_cone(st, Vector3(0, 0, 0), 0.024, 0.22, Color(0.27, 0.20, 0.13), 7)
	add_cone(st, Vector3(0.0, 0.1, 0.0) , 0.012, 0.12, Color(0.27, 0.20, 0.13), 5)
	var lumps = [
		[Vector3(0, 0.20, 0), 0.085], [Vector3(0.06, 0.17, 0.03), 0.065],
		[Vector3(-0.055, 0.175, -0.025), 0.068], [Vector3(0.02, 0.17, -0.06), 0.06],
		[Vector3(-0.03, 0.165, 0.055), 0.058], [Vector3(0.01, 0.26, -0.01), 0.062],
		[Vector3(0.045, 0.235, 0.035), 0.05], [Vector3(-0.045, 0.24, -0.02), 0.05],
	]
	for k in lumps.size():
		var shade = clamp((lumps[k][0].y - 0.16) / 0.1, 0.0, 1.0)
		var color = Color(0.13, 0.21, 0.08).lerp(Color(0.25, 0.33, 0.12), shade)
		add_blob(st, lumps[k][0], lumps[k][1], color, k * 7 + 3)
	return st.commit()


# One tier of conifer branches: a star of drooping branch tips around the
# trunk, with a shaded underside.
static func add_branch_tier(st: SurfaceTool, base: Vector3, radius: float, height: float, color: Color, branches: int, seed: int):
	var tip = base + Vector3(0, height, 0)
	var ring = []
	for i in branches * 2:
		var a = TAU * i / (branches * 2) + seed * 0.37
		var jitter = 0.85 + 0.3 * fposmod(sin(seed * 7.1 + i * 3.7) * 43758.5, 1.0)
		var r = radius * jitter if i % 2 == 0 else radius * 0.55
		var droop = -height * 0.28 if i % 2 == 0 else -height * 0.05
		ring.append(base + Vector3(cos(a) * r, droop, sin(a) * r))
	var core = base + Vector3(0, -height * 0.1, 0)
	for i in ring.size():
		var p0 = ring[i]
		var p1 = ring[(i + 1) % ring.size()]
		# Upper surface.
		for p in [tip, p0, p1]:
			var out = Vector3(p.x - base.x, 0, p.z - base.z)
			var normal = (out.normalized() if out.length() > 0.001 else Vector3.ZERO) + Vector3.UP * 0.8
			st.set_normal(normal.normalized())
			st.set_color(color.lightened(0.15) if p == tip else color)
			st.add_vertex(p)
		# Underside, in shadow.
		for p in [core, p1, p0]:
			st.set_normal(Vector3.DOWN)
			st.set_color(color.darkened(0.45))
			st.add_vertex(p)


func make_rock_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_blob(st, Vector3(0, 0.0, 0), 0.035, Color(0.42, 0.40, 0.37), 3, Vector3(1.3, 0.6, 1.0))
	add_blob(st, Vector3(0.035, 0.0, 0.02), 0.022, Color(0.38, 0.36, 0.33), 11, Vector3(1.1, 0.7, 1.2))
	return st.commit()


func make_bush_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	add_blob(st, Vector3(0, 0.012, 0), 0.03, Color(0.17, 0.23, 0.11), 5, Vector3(1.2, 0.7, 1.0))
	add_blob(st, Vector3(0.03, 0.008, 0.012), 0.022, Color(0.20, 0.26, 0.12), 9, Vector3(1.0, 0.75, 1.1))
	return st.commit()


func make_reed_mesh() -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 5:
		var a = TAU * k / 5.0
		add_cone(st, Vector3(cos(a) * 0.02, 0, sin(a) * 0.02), 0.008, 0.09 + 0.03 * (k % 2), Color(0.40, 0.44, 0.25), 4)
	return st.commit()


# A noisy low-poly sphere (rocks, foliage).
static func add_blob(st: SurfaceTool, center: Vector3, radius: float, color: Color, seed: int, stretch := Vector3.ONE):
	var lat = 5
	var lon = 8
	var pts = []
	for i in lat + 1:
		var row = []
		var theta = PI * i / lat
		for j in lon:
			var phi = TAU * j / lon
			var dir = Vector3(sin(theta) * cos(phi), cos(theta), sin(theta) * sin(phi))
			var wobble = 1.0 + 0.18 * sin(seed * 12.9898 + i * 4.1 + j * 7.3)
			row.append({ "p": center + dir * radius * wobble * stretch, "n": dir })
		pts.append(row)
	for i in lat:
		for j in lon:
			var a = pts[i][j]
			var b = pts[i][(j + 1) % lon]
			var c = pts[i + 1][j]
			var d = pts[i + 1][(j + 1) % lon]
			for tri in [[a, c, b], [b, c, d]]:
				for v in tri:
					st.set_normal(v["n"])
					st.set_color(color.darkened(0.25 * (1.0 - (v["n"].y * 0.5 + 0.5))))
					st.add_vertex(v["p"])


static func add_cone(st: SurfaceTool, base: Vector3, radius: float, height: float, color: Color, sides: int, soft := false):
	var tip = base + Vector3(0, height, 0)
	for i in sides:
		var a0 = TAU * i / sides
		var a1 = TAU * (i + 1) / sides
		var p0 = base + Vector3(cos(a0) * radius, 0, sin(a0) * radius)
		var p1 = base + Vector3(cos(a1) * radius, 0, sin(a1) * radius)
		var normal = (p1 - tip).cross(p0 - tip).normalized()
		for p in [tip, p0, p1]:
			if soft:
				# Rounded normals (outward and up) so foliage shades softly.
				var out = Vector3(p.x - base.x, 0, p.z - base.z)
				if out.length() < 0.001:
					out = Vector3.UP
				st.set_normal((out.normalized() + Vector3.UP * 0.6).normalized())
			else:
				st.set_normal(normal)
			# Darker underneath and inside, lighter at the tips.
			st.set_color(color.darkened(0.3) if p != tip else color.lightened(0.12))
			st.add_vertex(p)


func build_water():
	if island_mode:
		build_island_water()
		return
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


# Water surface on the water hexes alone (battle close-up diorama).
func build_island_water():
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for cell in tilemap.get_used_cells():
		if not look_for(cell).get("water", false):
			continue
		var c = cell_center_flat(cell)
		for i in 6:
			var a = CORNERS[i]
			var b = CORNERS[(i + 1) % 6]
			for p in [Vector3(c.x, WATER_LEVEL, c.z), Vector3(c.x + b.x, WATER_LEVEL, c.z + b.y), Vector3(c.x + a.x, WATER_LEVEL, c.z + a.y)]:
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
	var water = MeshInstance3D.new()
	water.name = "Water"
	water.mesh = st.commit()
	water.material_override = water_material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)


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
	update_weather_fx(delta)
	sync_state()
	sync_cursor()
	sync_units()
	sync_properties()


func sync_state():
	var image = state_image
	if not has_meta("territory_colors") and not world.nations.is_empty():
		set_meta("territory_colors", true)
		var team_colors = PackedVector3Array()
		for i in 8:
			var col = Nations.get_color(world.nations[i]) if i < world.nations.size() else Color.WHITE
			team_colors.append(Vector3(col.r, col.g, col.b))
		terrain_material.set_shader_parameter("territory_colors", team_colors)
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
			# Alpha: territory owner as slot number (255 = nobody).
			var owner = world.territory.get(cell, "")
			var slot = world.nations.find(owner) if owner != "" else -1
			var a = (float(slot) / 255.0) if slot >= 0 and slot < 8 else 1.0
			var c = Color(r, g, b, a)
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
		var blast = [hit_at]
		# Area weapons: every other hit near the target goes off with it,
		# plus a few extra blasts in between to show the spread.
		if world.last_combat.get("attacker") == shooter and int(world.last_combat.get("area", 0)) > 0:
			for p in hit_points:
				if p != target and p.distance_to(target) < 1.6:
					blast.append(p)
			for k in 4:
				var a = k * TAU / 4.0 + 0.4
				blast.append(target + Vector3(cos(a) * 0.45, -0.1, sin(a) * 0.4))
		var on_hit = func():
			for i in blast.size():
				effects.explosion(blast[i], i == 0 or missile)
		if missile:
			effects.missile(from, target, arc, fly_time, on_hit)
		else:
			effects.projectile(from, target, arc, fly_time, on_hit)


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
	if island_mode:
		return
	clouds = Node3D.new()
	clouds.name = "CloudShadows"
	add_child(clouds)
	var size = Vector2(used_rect.size) * Vector2(1.0, 0.75)
	cloud_span = size + Vector2(12, 12)
	var origin = Vector2(used_rect.position) * Vector2(1.0, 0.75)
	var cloud_rng = RandomNumberGenerator.new()
	cloud_rng.seed = 77
	var count = int(clamp(size.x * size.y / 110.0, 2, 7))
	# Dithered half-opacity so cloud shadows dim the ground instead of
	# blacking it out (the shadow blur smooths the dither).
	var material = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	material.albedo_color = Color(1, 1, 1, 0.4)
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


# ------------------------------------------------------------
# Weather: rain, snow, storms and sandstorms. A particle box follows the
# camera; the sun dims and the haze thickens. Storms flash with lightning.
# ------------------------------------------------------------

const WEATHER_LOOK = {
	"clear": { "fog": 0.004, "sun": 1.1, "fog_color": Color(0.62, 0.70, 0.80) },
	"rain": { "fog": 0.014, "sun": 0.72, "fog_color": Color(0.40, 0.44, 0.50) },
	"snow": { "fog": 0.02, "sun": 0.8, "fog_color": Color(0.45, 0.49, 0.55) },
	"storm": { "fog": 0.024, "sun": 0.45, "fog_color": Color(0.22, 0.25, 0.30) },
	"sandstorm": { "fog": 0.035, "sun": 0.7, "fog_color": Color(0.46, 0.36, 0.22) },
}

var weather_env: Environment
var weather_sun: DirectionalLight3D
var weather_fx: CPUParticles3D
var weather_kind = ""
var lightning_timer = 5.0
var lightning_left = 0.0


func set_weather(kind: String):
	if kind == weather_kind:
		return
	weather_kind = kind
	var look = WEATHER_LOOK.get(kind, WEATHER_LOOK["clear"])
	if weather_env:
		weather_env.fog_density = look["fog"]
		weather_env.fog_light_color = look["fog_color"]
	if weather_sun:
		weather_sun.light_energy = look["sun"]
	if weather_fx:
		weather_fx.queue_free()
		weather_fx = null
	if kind in ["rain", "storm", "snow", "sandstorm"]:
		weather_fx = make_precipitation(kind)
		add_child(weather_fx)
		update_weather_fx(0.0)


func make_precipitation(kind: String) -> CPUParticles3D:
	var p = CPUParticles3D.new()
	p.name = "Weather"
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(16, 0.2, 12)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var mesh
	match kind:
		"rain", "storm":
			mesh = QuadMesh.new()
			mesh.size = Vector2(0.012, 0.42)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
			mat.albedo_color = Color(0.7, 0.8, 0.95, 0.35)
			p.amount = 2600 if kind == "storm" else 1500
			p.lifetime = 0.8
			p.direction = Vector3(0.25 if kind == "storm" else 0.08, -1, 0)
			p.spread = 3.0
			p.gravity = Vector3(0, -6, 0)
			p.initial_velocity_min = 11.0
			p.initial_velocity_max = 14.0
		"snow":
			mesh = QuadMesh.new()
			mesh.size = Vector2(0.05, 0.05)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			mat.albedo_color = Color(0.95, 0.97, 1.0, 0.8)
			p.amount = 3000
			p.lifetime = 5.0
			# Spread flakes through the whole air column so they show at once.
			p.emission_box_extents = Vector3(16, 3.0, 12)
			p.direction = Vector3(0.1, -1, 0)
			p.spread = 25.0
			p.gravity = Vector3(0, -0.3, 0)
			p.initial_velocity_min = 1.0
			p.initial_velocity_max = 1.6
		"sandstorm":
			mesh = QuadMesh.new()
			mesh.size = Vector2(0.06, 0.03)
			mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			mat.albedo_color = Color(0.75, 0.6, 0.38, 0.45)
			p.amount = 1800
			p.lifetime = 2.0
			p.emission_box_extents = Vector3(16, 2.5, 12)
			p.direction = Vector3(1, -0.08, 0.2)
			p.spread = 12.0
			p.gravity = Vector3.ZERO
			p.initial_velocity_min = 7.0
			p.initial_velocity_max = 10.0
	mesh.material = mat
	p.mesh = mesh
	p.preprocess = p.lifetime
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func update_weather_fx(delta: float):
	if weather_fx and world.camera and world.camera.get("focus") != null:
		var height = 6.0
		if weather_kind == "sandstorm":
			height = 1.5
		elif weather_kind == "snow":
			height = 3.2
		weather_fx.global_position = to_3d(world.camera.focus, height)
	if weather_kind == "storm" and weather_sun:
		if lightning_left > 0.0:
			lightning_left -= delta
			if lightning_left <= 0.0:
				weather_sun.light_energy = WEATHER_LOOK["storm"]["sun"]
		else:
			lightning_timer -= delta
			if lightning_timer <= 0.0:
				lightning_timer = randf_range(4.0, 10.0)
				lightning_left = randf_range(0.06, 0.14)
				weather_sun.light_energy = 3.2


# ------------------------------------------------------------
# Battle marks: wrecks, craters and smoke left on the map
# ------------------------------------------------------------
# The rules live in WorldMap.battle_marks:
#   { Vector2i cell: { "wrecks": [ { "role", "nation", "unit_name" } ],
#                      "craters": int, "smoke": int (turns left) } }
# and WorldMap emits battle_marks_changed(cell) when an entry changes
# (cell (-9999, -9999) = rebuild everything, e.g. after loading a save).
# This only draws them.

const ALL_MARKS = Vector2i(-9999, -9999)

class WreckRef:
	var unit_name = ""
	var nation = ""

var marks_root: Node3D
var mark_views = {}            # cell -> Node3D
static var _burnt_material: StandardMaterial3D
static var _crater_mesh: Mesh
static var _smoke_mesh: QuadMesh


func setup_battle_marks():
	marks_root = Node3D.new()
	marks_root.name = "BattleMarks"
	add_child(marks_root)
	if world.has_signal("battle_marks_changed"):
		world.battle_marks_changed.connect(_on_battle_marks_changed)
	_on_battle_marks_changed(ALL_MARKS)


func _on_battle_marks_changed(cell: Vector2i):
	var marks = world.get("battle_marks")
	if typeof(marks) != TYPE_DICTIONARY:
		return
	if cell == ALL_MARKS:
		for old in mark_views.values():
			old.queue_free()
		mark_views.clear()
		for c in marks.keys():
			build_marks(c, marks[c])
		return
	if mark_views.has(cell):
		mark_views[cell].queue_free()
		mark_views.erase(cell)
	if marks.has(cell):
		build_marks(cell, marks[cell])


func build_marks(cell: Vector2i, entry: Dictionary):
	if not cell_height.has(cell):
		return
	var view = Node3D.new()
	view.name = "Marks_%d_%d" % [cell.x, cell.y]
	marks_root.add_child(view)
	mark_views[cell] = view
	var mark_rng = RandomNumberGenerator.new()
	mark_rng.seed = hash(cell) + 7
	var center = cell_center(cell)
	var look = look_for(cell)
	var on_water = look.get("water", false) and not look.get("bridge", false)

	# Craters: scorched, rimmed pits scattered across the hex.
	if not on_water:
		for i in min(int(entry.get("craters", 0)), 6):
			var offset = Vector2(mark_rng.randf_range(-0.3, 0.3), mark_rng.randf_range(-0.25, 0.25))
			var crater = MeshInstance3D.new()
			crater.mesh = crater_mesh()
			crater.material_override = Kit.vertex_color_material()
			crater.position = surface_point(cell, center, offset) + Vector3(0, 0.003, 0)
			crater.rotation.y = mark_rng.randf() * TAU
			crater.scale = Vector3.ONE * mark_rng.randf_range(0.7, 1.3)
			crater.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			view.add_child(crater)

	# Wrecks: the unit's own model, burnt out and knocked askew. Ships
	# settle low in the water; aircraft lie broken on the ground.
	var wrecks = entry.get("wrecks", [])
	for i in min(wrecks.size(), 3):
		var w = wrecks[i]
		var ref = WreckRef.new()
		ref.unit_name = str(w.get("unit_name", ""))
		ref.nation = str(w.get("nation", ""))
		var role = str(w.get("role", "armor"))
		var model = UnitModels.make_model(ref, role)
		if model == null:
			continue
		burn(model)
		strip_moving_parts(model)
		var holder = Node3D.new()
		holder.add_child(model)
		var spot = Vector2(mark_rng.randf_range(-0.18, 0.18), mark_rng.randf_range(-0.15, 0.15)) if wrecks.size() > 1 else Vector2.ZERO
		holder.position = surface_point(cell, center, spot)
		holder.rotation = Vector3(mark_rng.randf_range(-0.08, 0.08), mark_rng.randf() * TAU, mark_rng.randf_range(-0.1, 0.1))
		# Smaller and lower than a live unit so the two are never confused.
		holder.scale = Vector3(0.62, 0.5, 0.62)
		if role == "naval":
			holder.position.y = WATER_LEVEL - 0.05
			holder.rotation.z = mark_rng.randf_range(0.15, 0.3)
		elif role in ["fixed_wing", "bomber", "rotary"]:
			holder.rotation.z = mark_rng.randf_range(0.2, 0.45)
			holder.position.y -= 0.02
		view.add_child(holder)

	# Smoke: a slow column from burning wrecks or recent shelling.
	var smoke_turns = int(entry.get("smoke", 0))
	if smoke_turns > 0:
		view.add_child(make_smoke(center + Vector3(0, get_stand_height(cell) - center.y + 0.05, 0), smoke_turns, not wrecks.is_empty()))


static func burnt_material() -> StandardMaterial3D:
	if _burnt_material == null:
		_burnt_material = StandardMaterial3D.new()
		_burnt_material.vertex_color_use_as_albedo = true
		_burnt_material.vertex_color_is_srgb = true
		_burnt_material.albedo_color = Color(0.22, 0.2, 0.18)
		_burnt_material.roughness = 1.0
		_burnt_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _burnt_material


# Every mesh in the wreck gets the charred material (vertex colours keep a
# hint of the old paint).
static func burn(node: Node):
	var stack = [node]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is MeshInstance3D:
			n.material_override = burnt_material()
		for child in n.get_children():
			stack.append(child)


# Turret knocked round, gun drooping, rotors gone.
static func strip_moving_parts(model: Node3D):
	var stack = [model]
	while not stack.is_empty():
		var n = stack.pop_back()
		if n is Node3D:
			match String(n.name):
				"Turret":
					n.rotation.y = randf_range(-1.2, 1.2)
				"Gun":
					n.rotation.x = -0.25
				"Rotor", "TailRotor", "Radar":
					n.visible = false
		for child in n.get_children():
			stack.append(child)


static func crater_mesh() -> Mesh:
	if _crater_mesh != null:
		return _crater_mesh
	# A shallow pit with a raised lip, scorched black in the middle and
	# brown earth on the rim.
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings = [[0.0, 0.002, Color(0.08, 0.07, 0.06)], [0.045, 0.004, Color(0.16, 0.13, 0.1)],
		[0.08, 0.016, Color(0.42, 0.35, 0.26)], [0.11, 0.004, Color(0.46, 0.4, 0.3)]]
	var sides = 14
	for r in rings.size() - 1:
		for i in sides:
			var a0 = TAU * i / sides
			var a1 = TAU * (i + 1) / sides
			var wob0 = 1.0 + 0.15 * sin(a0 * 3.0 + r)
			var wob1 = 1.0 + 0.15 * sin(a1 * 3.0 + r)
			var p = []
			for ring in [r, r + 1]:
				var rad = rings[ring][0]
				p.append([Vector3(cos(a0) * rad * wob0, rings[ring][1], sin(a0) * rad * wob0), rings[ring][2]])
				p.append([Vector3(cos(a1) * rad * wob1, rings[ring][1], sin(a1) * rad * wob1), rings[ring][2]])
			for tri in [[p[0], p[2], p[3]], [p[0], p[3], p[1]]]:
				for v in tri:
					st.set_color(v[1])
					st.add_vertex(v[0])
	st.generate_normals()
	_crater_mesh = st.commit()
	return _crater_mesh


func make_smoke(at: Vector3, turns: int, burning: bool) -> CPUParticles3D:
	var p = CPUParticles3D.new()
	p.name = "Smoke"
	p.position = at
	p.amount = 18 + 6 * min(turns, 3)
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.06
	p.direction = Vector3(0.15, 1, 0)
	p.spread = 12.0
	p.gravity = Vector3(0.03, 0.04, 0.0)
	p.initial_velocity_min = 0.06
	p.initial_velocity_max = 0.12
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.0
	var grow = Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = grow
	var ramp = Gradient.new()
	var core = Color(0.06, 0.055, 0.05, 0.85) if burning else Color(0.3, 0.29, 0.28, 0.6)
	ramp.colors = PackedColorArray([core, Color(0.22, 0.22, 0.22, 0.5), Color(0.45, 0.45, 0.47, 0.0)])
	ramp.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	p.color_ramp = ramp
	if _smoke_mesh == null:
		_smoke_mesh = QuadMesh.new()
		_smoke_mesh.size = Vector2(0.16, 0.16)
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = soft_puff_texture()
		_smoke_mesh.material = m
	p.mesh = _smoke_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


static func soft_puff_texture() -> Texture2D:
	var img = Image.create(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			var d = Vector2(x - 15.5, y - 15.5).length() / 15.5
			var a = clamp(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	return ImageTexture.create_from_image(img)
