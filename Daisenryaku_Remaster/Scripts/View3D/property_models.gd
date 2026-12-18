extends RefCounted

# 3D buildings for properties (Capital, City, Factory, Airport, Port), with a
# flag in the owner's color and a capture countdown.

const Kit = preload("res://Scripts/View3D/mesh_kit.gd")
const V = preload("res://Scripts/View3D/vehicle_builder.gd")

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

	# Factory chimneys smoke (owned factories only).
	if prop.property_type == "Factory" and prop.nation != Nations.NEUTRAL and board.effects != null and board.is_cell_visible(prop.hex_position):
		var now = Time.get_ticks_msec()
		if now - int(view.get_meta("smoke_at", 0)) > 450:
			view.set_meta("smoke_at", now)
			board.effects.chimney_smoke(view.position + Vector3(0.2, 0.46, -0.17))

	var label = view.get_node("Capture")
	if prop.capturing_nation != "" and prop.capture_left > 0 and prop.capture_left < prop.capture_max:
		label.visible = true
		label.text = "CAPTURE " + str(prop.capture_left)
		label.modulate = Nations.get_color(prop.capturing_nation).lightened(0.3)
	else:
		label.visible = false


static func build_mesh(kind: String, rng: RandomNumberGenerator) -> Mesh:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var I = Transform3D()
	var concrete = Color(0.72, 0.70, 0.65)
	var roof = Color(0.42, 0.30, 0.26)
	var glass = Color(0.22, 0.30, 0.38)
	var asphalt = Color(0.25, 0.25, 0.26)
	match kind:
		"City":
			# Streets crossing the block, then buildings in the four corners.
			V.box(st, I, Vector3(0, 0.002, 0), Vector3(0.62, 0.004, 0.06), asphalt)
			V.box(st, I, Vector3(0, 0.002, 0), Vector3(0.06, 0.004, 0.62), asphalt)
			var lots = [Vector2(-0.17, -0.17), Vector2(0.17, -0.17), Vector2(-0.17, 0.17), Vector2(0.17, 0.17)]
			for lot in lots:
				var tall = rng.randf() < 0.45
				var w = rng.randf_range(0.1, 0.17)
				var d = rng.randf_range(0.1, 0.17)
				var h = rng.randf_range(0.22, 0.42) if tall else rng.randf_range(0.08, 0.16)
				var c = [concrete, Color(0.78, 0.74, 0.66), Color(0.62, 0.6, 0.58), Color(0.7, 0.62, 0.52)][rng.randi() % 4]
				building(st, Vector3(lot.x, 0, lot.y), Vector3(w, h, d), c, glass, roof if not tall else c.darkened(0.2), not tall, rng)
				# A smaller house beside it.
				if rng.randf() < 0.7:
					var off = Vector3(sign(lot.x) * 0.08, 0, -sign(lot.y) * 0.05)
					building(st, Vector3(lot.x, 0, lot.y) + off * 0.0 + Vector3(sign(lot.x) * 0.0, 0, 0) + Vector3(-sign(lot.x) * 0.06, 0, sign(lot.y) * 0.08),
						Vector3(0.07, 0.07, 0.06), Color(0.82, 0.78, 0.7), glass, roof, true, rng)
			# Street trees.
			for k in 4:
				var tp = Vector3(rng.randf_range(-0.28, 0.28), 0, [-0.05, 0.05][k % 2])
				tree(st, tp if k < 2 else Vector3(tp.z, 0, tp.x), rng)
		"Capital":
			V.box(st, I, Vector3(0, 0.003, 0), Vector3(0.66, 0.006, 0.56), Color(0.62, 0.6, 0.56))
			# Main hall with columns, steps and a dome.
			V.box(st, I, Vector3(0, 0.12, 0.04), Vector3(0.38, 0.24, 0.24), concrete.lightened(0.12))
			for k in 6:
				V.box(st, I, Vector3(-0.15 + k * 0.06, 0.15, 0.04 - 0.121), Vector3(0.03, 0.05, 0.002), glass)
			for x in [-0.14, -0.084, -0.028, 0.028, 0.084, 0.14]:
				V.cyl(st, I, Vector3(x, 0.02, -0.12), 0.012, 0.2, Color(0.93, 0.91, 0.87), 10, "y")
			V.box(st, I, Vector3(0, 0.235, -0.11), Vector3(0.38, 0.03, 0.07), concrete.lightened(0.15))
			V.prism(st, I, [Vector2(-0.19, -0.145), Vector2(0.19, -0.145), Vector2(0.19, -0.075), Vector2(-0.19, -0.075)], 0.25, 0.05, concrete.lightened(0.18), 0.6)
			for k in 3:
				V.box(st, I, Vector3(0, 0.007 * (k + 1), -0.15 - k * 0.018), Vector3(0.3, 0.014, 0.02), concrete.lightened(0.05))
			V.cyl(st, I, Vector3(0, 0.24, 0.04), 0.095, 0.07, concrete.lightened(0.15), 20, "y")
			for k in 12:
				var a = TAU * k / 12.0
				V.cyl(st, I, Vector3(cos(a) * 0.098, 0.245, 0.04 + sin(a) * 0.098), 0.006, 0.06, Color(0.93, 0.91, 0.87), 6, "y")
			V.sphere(st, I, Vector3(0, 0.31, 0.04), Vector3(0.095, 0.09, 0.095), Color(0.48, 0.62, 0.55), 8, 20)
			V.cyl(st, I, Vector3(0, 0.39, 0.04), 0.006, 0.05, Color(0.85, 0.75, 0.4), 6, "y")
			for side in [-1, 1]:
				building(st, Vector3(0.27 * side, 0, 0.12), Vector3(0.12, 0.15, 0.16), concrete.darkened(0.05), glass, concrete.darkened(0.15), false, rng)
			# Gardens.
			for k in 4:
				tree(st, Vector3(-0.27 + k * 0.18, 0, -0.22), rng)
		"Factory":
			V.box(st, I, Vector3(0, 0.003, 0), Vector3(0.62, 0.006, 0.54), Color(0.45, 0.44, 0.42))
			var hall = Color(0.6, 0.57, 0.52)
			V.box(st, I, Vector3(-0.02, 0.08, 0.06), Vector3(0.42, 0.16, 0.28), hall)
			# Saw-tooth roof with skylights.
			for k in 5:
				var z0 = -0.08 + k * 0.056
				V.extrude_x(st, Transform3D(Basis(), Vector3(-0.02, 0, 0)), [Vector2(z0, 0.16), Vector2(z0 + 0.056, 0.16), Vector2(z0 + 0.056, 0.2)], 0.42, Color(0.42, 0.44, 0.47))
				V.box(st, I, Vector3(-0.02, 0.18, z0 + 0.054), Vector3(0.4, 0.034, 0.002), glass)
			# Loading doors.
			for k in 3:
				V.box(st, I, Vector3(-0.17 + k * 0.13, 0.05, -0.081), Vector3(0.08, 0.09, 0.003), Color(0.35, 0.37, 0.38))
			# Chimneys with red bands, tanks and a crane rail.
			for c in [[0.2, -0.17, 0.44], [0.12, -0.2, 0.36]]:
				V.cyl(st, I, Vector3(c[0], 0.0, c[1]), 0.032, c[2], Color(0.62, 0.36, 0.28), 12, "y", 0.024)
				V.cyl(st, I, Vector3(c[0], c[2] * 0.82, c[1]), 0.03, 0.03, Color(0.9, 0.88, 0.85), 12, "y")
			for k in 2:
				V.cyl(st, I, Vector3(-0.22 + k * 0.1, 0.0, -0.18), 0.04, 0.1, Color(0.75, 0.75, 0.73), 14, "y")
				V.sphere(st, I, Vector3(-0.22 + k * 0.1, 0.1, -0.18), Vector3(0.04, 0.015, 0.04), Color(0.75, 0.75, 0.73), 4, 14)
		"Airport":
			V.box(st, I, Vector3(0.06, 0.004, 0.0), Vector3(0.2, 0.008, 0.9), asphalt)
			for i in 6:
				V.box(st, I, Vector3(0.06, 0.009, -0.38 + i * 0.15), Vector3(0.014, 0.002, 0.07), Color(0.95, 0.95, 0.9))
			for sx in [-1.0, 1.0]:
				V.box(st, I, Vector3(0.06 + sx * 0.092, 0.009, 0.0), Vector3(0.006, 0.002, 0.88), Color(0.95, 0.95, 0.9))
			V.box(st, I, Vector3(-0.1, 0.004, 0.1), Vector3(0.14, 0.008, 0.05), asphalt)
			# Arched hangar.
			var arch = []
			for k in 9:
				var a = PI * k / 8.0
				arch.append(Vector2(0.15 + cos(a) * -0.08 - 0.08, sin(a) * 0.1))
			V.extrude_x(st, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-0.22, 0, 0.13)), arch.map(func(p): return Vector2(p.x - 0.07, p.y)), 0.22, Color(0.56, 0.58, 0.55))
			V.box(st, I, Vector3(-0.22, 0.04, 0.019), Vector3(0.13, 0.08, 0.004), Color(0.3, 0.32, 0.33))
			# Control tower.
			V.cyl(st, I, Vector3(-0.22, 0.0, -0.2), 0.03, 0.3, concrete, 12, "y", 0.024)
			V.cyl(st, I, Vector3(-0.22, 0.3, -0.2), 0.05, 0.045, glass, 12, "y", 0.055)
			V.cyl(st, I, Vector3(-0.22, 0.345, -0.2), 0.058, 0.01, concrete, 12, "y")
			V.cyl(st, I, Vector3(-0.22, 0.355, -0.2), 0.004, 0.05, Color(0.2, 0.2, 0.2), 6, "y")
			# Wind sock.
			V.cyl(st, I, Vector3(0.24, 0.0, 0.3), 0.003, 0.08, Color(0.8, 0.8, 0.8), 6, "y")
			V.cyl(st, I, Vector3(0.24, 0.075, 0.3), 0.008, 0.04, Color(0.95, 0.5, 0.1), 8, "x", 0.004)
		"Port":
			V.box(st, I, Vector3(0.0, 0.03, 0.0), Vector3(0.56, 0.06, 0.2), Color(0.52, 0.5, 0.47))
			for k in 6:
				V.cyl(st, I, Vector3(-0.25 + k * 0.1, 0.06, -0.1), 0.008, 0.012, Color(0.2, 0.2, 0.2), 8, "y")
			V.box(st, I, Vector3(-0.16, 0.12, 0.2), Vector3(0.22, 0.14, 0.14), Color(0.6, 0.45, 0.32))
			V.prism(st, I, [Vector2(-0.27, 0.13), Vector2(-0.05, 0.13), Vector2(-0.05, 0.27), Vector2(-0.27, 0.27)], 0.19, 0.04, Color(0.4, 0.42, 0.45), 0.5)
			# Gantry crane.
			var yellow = Color(0.88, 0.68, 0.18)
			for x in [0.12, 0.24]:
				for z in [-0.06, 0.06]:
					V.box(st, I, Vector3(x, 0.2, z), Vector3(0.012, 0.28, 0.012), yellow)
			V.box(st, I, Vector3(0.18, 0.34, 0.0), Vector3(0.16, 0.02, 0.14), yellow)
			V.box(st, I, Vector3(0.18, 0.35, -0.12), Vector3(0.03, 0.02, 0.3), yellow)
			# Stacked containers.
			var colors = [Color(0.7, 0.25, 0.2), Color(0.2, 0.4, 0.6), Color(0.3, 0.55, 0.3), Color(0.85, 0.6, 0.2), Color(0.55, 0.55, 0.58)]
			for k in 6:
				var stack = k / 3
				V.box(st, I, Vector3(-0.22 + (k % 3) * 0.075, 0.08 + stack * 0.042, -0.03 + stack * 0.0), Vector3(0.07, 0.04, 0.05), colors[(k * 3 + stack) % colors.size()])
		_:
			V.box(st, I, Vector3(0, 0.08, 0), Vector3(0.2, 0.16, 0.2), concrete)
	return st.commit()


# A building with rows of windows, a roof (pitched or flat with AC units)
# and a door.
static func building(st: SurfaceTool, base: Vector3, size: Vector3, wall: Color, glass: Color, roof: Color, pitched: bool, rng: RandomNumberGenerator):
	var I = Transform3D()
	V.box(st, I, base + Vector3(0, size.y / 2.0, 0), size, wall)
	var floors = max(1, int(size.y / 0.05))
	for fl in floors:
		var y = base.y + 0.03 + fl * (size.y - 0.03) / floors
		for side in [-1.0, 1.0]:
			V.box(st, I, base + Vector3(0, y, side * (size.z / 2.0 + 0.001)), Vector3(size.x * 0.8, 0.018, 0.002), glass)
			V.box(st, I, base + Vector3(side * (size.x / 2.0 + 0.001), y, 0), Vector3(0.002, 0.018, size.z * 0.8), glass)
	if pitched:
		V.extrude_x(st, Transform3D(Basis(), base + Vector3(0, size.y, 0)),
			[Vector2(-size.z / 2.0 - 0.008, 0), Vector2(size.z / 2.0 + 0.008, 0), Vector2(0, min(size.x, size.z) * 0.4)], size.x + 0.012, roof)
	else:
		V.box(st, I, base + Vector3(0, size.y + 0.006, 0), Vector3(size.x * 1.02, 0.012, size.z * 1.02), roof)
		for k in rng.randi_range(1, 3):
			V.box(st, I, base + Vector3(rng.randf_range(-0.3, 0.3) * size.x, size.y + 0.022, rng.randf_range(-0.3, 0.3) * size.z), Vector3(0.025, 0.02, 0.02), Color(0.6, 0.62, 0.62))
	V.box(st, I, base + Vector3(0, 0.02, -size.z / 2.0 - 0.002), Vector3(0.022, 0.04, 0.003), Color(0.25, 0.2, 0.16))


static func tree(st: SurfaceTool, base: Vector3, rng: RandomNumberGenerator):
	var I = Transform3D()
	V.cyl(st, I, base, 0.006, 0.04, Color(0.35, 0.25, 0.16), 6, "y")
	V.sphere(st, I, base + Vector3(0, 0.06, 0), Vector3(0.03, 0.035, 0.03) * rng.randf_range(0.8, 1.2), Color(0.25, 0.42, 0.2).darkened(rng.randf_range(0.0, 0.2)), 4, 8)
