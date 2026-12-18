extends SubViewportContainer

# A slow cinematic 3D shot used behind menus and campaign briefings:
# two lines of vehicles facing each other on open ground, with a sky
# preset (dawn, day, dusk, night, snow) and a camera that drifts along them.
#
#   var shot = Backdrop3D.new()
#   add_child(shot)
#   shot.show_scene("dawn", ["K2PL", "T-72BM"], ["Poland"], ["Belarus"])

const UnitModels = preload("res://Scripts/View3D/unit_models.gd")

const GROUND_SHADER_CODE = """
shader_type spatial;
uniform vec3 base_a = vec3(0.105, 0.125, 0.065);
uniform vec3 base_b = vec3(0.16, 0.135, 0.10);
uniform float snow = 0.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	vec2 p = wp.xz;
	float n = noise(p * 1.5) * 0.45 + noise(p * 6.0) * 0.3 + noise(p * 27.0) * 0.25;
	float patch = smoothstep(0.40, 0.65, noise(p * 0.7 + 3.0));
	vec3 c = mix(base_a, base_b, patch);
	c *= 0.72 + 0.56 * n;
	// Tyre tracks running along the column.
	float track = smoothstep(0.05, 0.0, abs(abs(wp.z - 0.0) - 0.09)) * 0.35;
	c *= 1.0 - track * (1.0 - snow * 0.5);
	ALBEDO = c;
	ROUGHNESS = mix(0.97, 0.6, snow);
	NORMAL_MAP = normalize(vec3(noise(p * 35.0) - 0.5, noise(p * 35.0 + 9.0) - 0.5, 2.5)) * 0.5 + 0.5;
}
"""

const PRESETS = {
	"dawn": {
		"top": Color(0.20, 0.27, 0.40), "horizon": Color(0.86, 0.62, 0.42), "sun": Color(1.0, 0.72, 0.48),
		"sun_energy": 1.3, "sun_angle": Vector3(-12, -70, 0), "ambient": 0.55, "fog": Color(0.62, 0.52, 0.46),
		"ground_a": Color(0.11, 0.12, 0.07), "ground_b": Color(0.17, 0.14, 0.10), "snow": 0.0,
	},
	"day": {
		"top": Color(0.28, 0.42, 0.62), "horizon": Color(0.70, 0.74, 0.76), "sun": Color(1.0, 0.96, 0.88),
		"sun_energy": 1.5, "sun_angle": Vector3(-45, -40, 0), "ambient": 0.8, "fog": Color(0.62, 0.67, 0.72),
		"ground_a": Color(0.12, 0.14, 0.075), "ground_b": Color(0.18, 0.155, 0.11), "snow": 0.0,
	},
	"dusk": {
		"top": Color(0.12, 0.13, 0.24), "horizon": Color(0.80, 0.40, 0.25), "sun": Color(1.0, 0.55, 0.30),
		"sun_energy": 1.1, "sun_angle": Vector3(-8, 110, 0), "ambient": 0.45, "fog": Color(0.45, 0.32, 0.30),
		"ground_a": Color(0.12, 0.11, 0.08), "ground_b": Color(0.18, 0.15, 0.11), "snow": 0.0,
	},
	"night": {
		"top": Color(0.02, 0.03, 0.06), "horizon": Color(0.10, 0.13, 0.20), "sun": Color(0.60, 0.70, 1.0),
		"sun_energy": 0.7, "sun_angle": Vector3(-30, 40, 0), "ambient": 0.4, "fog": Color(0.07, 0.09, 0.13),
		"ground_a": Color(0.10, 0.11, 0.08), "ground_b": Color(0.12, 0.12, 0.11), "snow": 0.0,
	},
	"snow": {
		"top": Color(0.30, 0.36, 0.46), "horizon": Color(0.70, 0.74, 0.80), "sun": Color(0.85, 0.90, 1.0),
		"sun_energy": 0.9, "sun_angle": Vector3(-14, -60, 0), "ambient": 0.75, "fog": Color(0.72, 0.76, 0.82),
		"ground_a": Color(0.78, 0.80, 0.84), "ground_b": Color(0.66, 0.69, 0.74), "snow": 1.0,
	},
}

var viewport: SubViewport
var world: Node3D
var env: Environment
var sky_material: ProceduralSkyMaterial
var sun: DirectionalLight3D
var ground_material: ShaderMaterial
var tree_material: StandardMaterial3D
var cast_holder: Node3D
var camera: Camera3D
var time = 0.0
var drift = 1.0             # camera speed multiplier


func _ready():
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.own_world_3d = true
	add_child(viewport)
	build_world()


func build_world():
	world = Node3D.new()
	viewport.add_child(world)

	env = Environment.new()
	sky_material = ProceduralSkyMaterial.new()
	var sky = Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_radius = 0.35
	env.ssao_intensity = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.fog_enabled = true
	env.fog_density = 0.045
	env.fog_sky_affect = 0.35
	var world_env = WorldEnvironment.new()
	world_env.environment = env
	world.add_child(world_env)

	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 10.0
	world.add_child(sun)

	var ground = MeshInstance3D.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(60, 60)
	ground.mesh = plane
	ground_material = ShaderMaterial.new()
	var shader = Shader.new()
	shader.code = GROUND_SHADER_CODE
	ground_material.shader = shader
	ground.material_override = ground_material
	world.add_child(ground)

	# Tree lines in the distance.
	tree_material = StandardMaterial3D.new()
	tree_material.albedo_color = Color(0.07, 0.10, 0.06)
	tree_material.roughness = 1.0
	var rng = RandomNumberGenerator.new()
	rng.seed = 7
	# Two-tier conifers: a darker lower cone and a narrower top.
	var tree_mesh = ArrayMesh.new()
	for tier in [[0.20, 0.55, 0.30], [0.14, 0.45, 0.58]]:
		var cone = CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = tier[0]
		cone.height = tier[1]
		cone.radial_segments = 12
		cone.rings = 1
		var arrays = cone.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for v in verts.size():
			verts[v].y += tier[2]
		arrays[Mesh.ARRAY_VERTEX] = verts
		tree_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = tree_mesh
	multimesh.instance_count = 320
	for i in multimesh.instance_count:
		var x = rng.randf_range(-16, 16)
		var z = -rng.randf_range(3.2, 14.0)
		var s = rng.randf_range(0.6, 1.25) * (1.0 + (-z - 3.0) * 0.06)
		var xf = Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.9, 1.5), s)), Vector3(x, 0.0, z))
		multimesh.set_instance_transform(i, xf)
	var trees = MultiMeshInstance3D.new()
	trees.multimesh = multimesh
	trees.material_override = tree_material
	world.add_child(trees)

	cast_holder = Node3D.new()
	world.add_child(cast_holder)

	camera = Camera3D.new()
	camera.fov = 34
	world.add_child(camera)
	apply_preset("day")


func apply_preset(name: String):
	var p = PRESETS.get(name, PRESETS["day"])
	sky_material.sky_top_color = p["top"]
	sky_material.sky_horizon_color = p["horizon"]
	sky_material.ground_horizon_color = p["horizon"].darkened(0.3)
	sky_material.ground_bottom_color = p["top"].darkened(0.6)
	sky_material.sun_angle_max = 20.0
	env.ambient_light_energy = p["ambient"]
	env.fog_light_color = p["fog"]
	sun.light_color = p["sun"]
	sun.light_energy = p["sun_energy"]
	sun.rotation_degrees = p["sun_angle"]
	ground_material.set_shader_parameter("base_a", p["ground_a"])
	ground_material.set_shader_parameter("base_b", p["ground_b"])
	ground_material.set_shader_parameter("snow", p["snow"])
	tree_material.albedo_color = Color(0.07, 0.10, 0.06).lerp(Color(0.55, 0.58, 0.6), p["snow"] * 0.6)


# Two columns: friendly vehicles on the left heading right, enemies on the
# right heading left. Aircraft fly above their side.
func show_scene(preset: String, cast: Array, friendly_nations: Array, enemy_nations: Array):
	apply_preset(preset)
	for child in cast_holder.get_children():
		cast_holder.remove_child(child)
		child.queue_free()
	var friendly = []
	var enemy = []
	for type_name in cast:
		var nation = UnitCatalog.get_data(type_name).get("nation", "")
		if nation in enemy_nations:
			enemy.append(type_name)
		else:
			friendly.append(type_name)
	place_column(friendly, -1.0)
	place_column(enemy, 1.0)
	time = 0.0


func place_column(names: Array, side: float):
	for i in names.size():
		var type_name = names[i]
		var role = UnitCatalog.get_role(type_name)
		var model = make_model(type_name, role)
		if model == null:
			continue
		var x = side * (0.9 + i * 1.05)
		var z = (0.25 if i % 2 == 0 else -0.25)
		var y = 0.0
		if role == "rotary":
			y = 0.55
		elif role == "fixed_wing":
			y = 1.1
		elif role == "naval":
			z += side * 0.0
		model.position = Vector3(x, y, z)
		# Models face -Z; turn them to face the other column.
		model.rotation.y = PI / 2.0 * side
		model.scale *= 1.4
		cast_holder.add_child(model)


class Key:
	var unit_name = ""
	var nation = ""


func make_model(type_name: String, role: String) -> Node3D:
	var key = Key.new()
	key.unit_name = type_name
	key.nation = UnitCatalog.get_data(type_name).get("nation", "")
	return UnitModels.make_model(key, role)


func _process(delta):
	time += delta * drift
	# Slow dolly along the column, low and close, like a news camera.
	var x = sin(time * 0.05) * 3.2
	camera.position = Vector3(x, 0.42 + sin(time * 0.11) * 0.06, 2.3)
	camera.look_at(Vector3(x * 0.6, 0.22, 0.0), Vector3.UP)
	for model in cast_holder.get_children():
		for rotor_name in ["Rotor", "Rotor2"]:
			var rotor = model.get_node_or_null(rotor_name)
			if rotor != null:
				rotor.rotation.y += delta * 16.0
		for radar_path in ["Radar", "Turret/Radar"]:
			var radar = model.get_node_or_null(radar_path)
			if radar != null:
				radar.rotation.y += delta * 1.2
