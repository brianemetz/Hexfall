extends RefCounted

# 3D buildings for properties (Capital, City, Factory, Airport, Port), with a
# flag in the owner's color and a capture countdown.

const Kit = preload("res://Scripts/View3D/mesh_kit.gd")

static var _mesh_cache = {}


static func create_view(prop, board) -> Node3D:
	var view = Node3D.new()
	view.name = "Property_" + str(prop.hex_position)
	var cell = prop.hex_position
	view.position = board.cell_center(cell)
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(cell)

	var buildings = MeshInstance3D.new()
	buildings.name = "Buildings"
	buildings.mesh = build_mesh(prop.property_type, rng)
	buildings.material_override = Kit.vertex_color_material()
	view.add_child(buildings)

	# Flag pole and flag.
	var pole = MeshInstance3D.new()
	var st = Kit.begin()
	var pole_height = 0.62 if prop.property_type == "Capital" else 0.48
	Kit.cylinder(st, Transform3D(), Vector3.ZERO, 0.008, pole_height, Color(0.8, 0.8, 0.82), 6, true)
	pole.mesh = st.commit()
	pole.material_override = Kit.vertex_color_material()
	pole.position = Vector3(-0.3, 0, -0.12)
	view.add_child(pole)

	var flag = MeshInstance3D.new()
	flag.name = "Flag"
	var flag_mesh = QuadMesh.new()
	flag_mesh.size = Vector2(0.24, 0.16) if prop.property_type == "Capital" else Vector2(0.2, 0.133)
	flag.mesh = flag_mesh
	var flag_material = StandardMaterial3D.new()
	flag_material.roughness = 0.9
	flag_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	flag_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	flag.material_override = flag_material
	var flag_pivot = Node3D.new()
	flag_pivot.name = "FlagPivot"
	flag_pivot.position = pole.position + Vector3(0, pole_height - 0.07, 0)
	flag.position = Vector3(flag_mesh.size.x / 2.0, 0, 0)
	flag_pivot.add_child(flag)
	view.add_child(flag_pivot)

	var label = Label3D.new()
	label.name = "Capture"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 40
	label.pixel_size = 0.004
	label.outline_size = 10
	label.position = Vector3(0, 0.75, 0)
	label.visible = false
	view.add_child(label)
	return view


static func update_view(view: Node3D, prop, board):
	var flag = view.get_node("FlagPivot/Flag")
	if view.get_meta("flag_owner", "") != prop.nation:
		view.set_meta("flag_owner", prop.nation)
		flag.material_override.albedo_texture = Nations.get_flag(prop.nation)
	var t = Time.get_ticks_msec() / 1000.0
	view.get_node("FlagPivot").rotation.y = sin(t * 2.2 + view.position.x) * 0.25

	# Under fog of war the buildings are darkened like the ground around them.
	var shade = Color.WHITE if board.is_cell_visible(prop.hex_position) else Color(0.32, 0.32, 0.32)
	view.get_node("Buildings").material_override.albedo_color = shade
	flag.material_override.albedo_color = shade

	var label = view.get_node("Capture")
	if prop.capturing_nation != "" and prop.capture_left > 0 and prop.capture_left < prop.capture_max:
		label.visible = true
		label.text = "CAPTURE " + str(prop.capture_left)
		label.modulate = Nations.get_color(prop.capturing_nation).lightened(0.3)
	else:
		label.visible = false


static func build_mesh(kind: String, rng: RandomNumberGenerator) -> Mesh:
	var st = Kit.begin()
	var I = Transform3D()
	var concrete = Color(0.72, 0.70, 0.65)
	var roof = Color(0.42, 0.30, 0.26)
	var glass = Color(0.30, 0.42, 0.52)
	match kind:
		"City":
			for i in 6:
				var angle = TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
				var r = rng.randf_range(0.14, 0.3)
				var h = rng.randf_range(0.1, 0.32)
				var p = Vector3(cos(angle) * r, h / 2.0, sin(angle) * r)
				var w = rng.randf_range(0.09, 0.14)
				var c = concrete.darkened(rng.randf_range(0.0, 0.25))
				Kit.box(st, I, p, Vector3(w, h, w), c)
				Kit.box(st, I, p + Vector3(0, h / 2.0 + 0.012, 0), Vector3(w * 0.9, 0.024, w * 0.9), roof if i % 2 == 0 else glass.darkened(0.2), 0.3)
		"Capital":
			Kit.box(st, I, Vector3(0, 0.12, 0.02), Vector3(0.36, 0.24, 0.24), concrete.lightened(0.1))
			for x in [-0.13, -0.065, 0.0, 0.065, 0.13]:
				Kit.cylinder(st, I, Vector3(x, 0.0, -0.12), 0.012, 0.22, Color(0.92, 0.9, 0.86), 6, true)
			Kit.box(st, I, Vector3(0, 0.245, -0.11), Vector3(0.36, 0.03, 0.06), concrete.lightened(0.15), 0.1)
			Kit.cylinder(st, I, Vector3(0, 0.24, 0.02), 0.09, 0.08, concrete.lightened(0.15), 12, true)
			Kit.sphere(st, I, Vector3(0, 0.32, 0.02), 0.09, Color(0.55, 0.66, 0.6), 4, 12)
			for side in [-1, 1]:
				Kit.box(st, I, Vector3(0.3 * side, 0.08, 0.15), Vector3(0.12, 0.16, 0.14), concrete.darkened(0.1))
		"Factory":
			Kit.box(st, I, Vector3(0.02, 0.09, 0.05), Vector3(0.42, 0.18, 0.26), Color(0.55, 0.52, 0.48))
			for i in 3:
				Kit.box(st, I, Vector3(-0.13 + i * 0.14, 0.2, 0.05), Vector3(0.12, 0.05, 0.26), Color(0.4, 0.42, 0.45), 0.6)
			Kit.cylinder(st, I, Vector3(0.18, 0.0, -0.15), 0.035, 0.42, Color(0.6, 0.35, 0.28), 8, true, 0.028)
			Kit.cylinder(st, I, Vector3(0.06, 0.0, -0.17), 0.03, 0.34, Color(0.6, 0.35, 0.28), 8, true, 0.024)
		"Airport":
			Kit.box(st, I, Vector3(0.05, 0.005, 0.0), Vector3(0.2, 0.012, 0.9), Color(0.22, 0.22, 0.23))
			for i in 5:
				Kit.box(st, I, Vector3(0.05, 0.012, -0.36 + i * 0.18), Vector3(0.02, 0.004, 0.08), Color(0.95, 0.95, 0.9))
			Kit.box(st, I, Vector3(-0.22, 0.07, 0.15), Vector3(0.18, 0.14, 0.2), Color(0.5, 0.52, 0.5), 0.35)
			Kit.cylinder(st, I, Vector3(-0.2, 0.0, -0.18), 0.03, 0.3, concrete, 8, true)
			Kit.box(st, I, Vector3(-0.2, 0.33, -0.18), Vector3(0.09, 0.06, 0.09), glass, 0.0)
		"Port":
			Kit.box(st, I, Vector3(0.0, 0.03, 0.0), Vector3(0.5, 0.06, 0.16), Color(0.5, 0.48, 0.45))
			Kit.box(st, I, Vector3(-0.15, 0.1, 0.17), Vector3(0.2, 0.16, 0.14), Color(0.6, 0.45, 0.32))
			Kit.box(st, I, Vector3(0.18, 0.2, -0.02), Vector3(0.03, 0.34, 0.03), Color(0.85, 0.65, 0.2))
			Kit.box(st, I, Vector3(0.1, 0.36, -0.02), Vector3(0.22, 0.025, 0.025), Color(0.85, 0.65, 0.2))
			for i in 3:
				Kit.box(st, I, Vector3(-0.2 + i * 0.09, 0.09, -0.02), Vector3(0.07, 0.06, 0.05),
					[Color(0.7, 0.25, 0.2), Color(0.2, 0.4, 0.6), Color(0.3, 0.55, 0.3)][i])
		_:
			Kit.box(st, I, Vector3(0, 0.08, 0), Vector3(0.2, 0.16, 0.2), concrete)
	return st.commit()
