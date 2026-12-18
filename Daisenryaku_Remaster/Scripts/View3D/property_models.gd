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
	var glass = Color(0.20, 0.27, 0.34)
	var asphalt = Color(0.22, 0.22, 0.23)
	var pavement = Color(0.60, 0.58, 0.55)
	var marking = Color(0.92, 0.90, 0.82)
	match kind:
		"City":
			# Cross streets with sidewalks, lane markings, street lights and
			# traffic, then four blocks: towers, offices, housing and a park.
			street(st, Vector3(0, 0, 0), 0.8, false)
			street(st, Vector3(0, 0, 0), 0.74, true)
			var blocks = ["towers", "offices", "housing", "park"]
			# Shuffle so every city looks different.
			for i in range(blocks.size() - 1, 0, -1):
				var j = rng.randi_range(0, i)
				var tmp = blocks[i]; blocks[i] = blocks[j]; blocks[j] = tmp
			if rng.randf() < 0.5:
				blocks[blocks.find("park")] = ["offices", "towers"][rng.randi() % 2]
			var lots = [Vector2(-0.19, -0.17), Vector2(0.19, -0.17), Vector2(-0.19, 0.17), Vector2(0.19, 0.17)]
			for k in 4:
				city_block(st, Vector3(lots[k].x, 0, lots[k].y), blocks[k], rng)
			for k in rng.randi_range(3, 5):
				var along_x = k % 2 == 0
				var t = rng.randf_range(-0.3, 0.3)
				var lane = 0.016 * (1 if rng.randf() < 0.5 else -1)
				car(st, Vector3(t, 0, lane) if along_x else Vector3(lane, 0, t), 0.0 if along_x else PI / 2.0, rng)
		"Capital":
			# Paved plaza, a domed hall with columns and steps, wings on
			# both sides, a reflecting pool, a monument and formal gardens.
			V.box(st, I, Vector3(0, 0.003, 0), Vector3(0.72, 0.006, 0.6), Color(0.66, 0.64, 0.6))
			V.box(st, I, Vector3(0, 0.0065, -0.24), Vector3(0.7, 0.001, 0.08), asphalt)
			V.box(st, I, Vector3(0, 0.0065, -0.24), Vector3(0.6, 0.0012, 0.004), marking)
			var stone = Color(0.86, 0.84, 0.79)
			V.box(st, I, Vector3(0, 0.03, 0.06), Vector3(0.46, 0.04, 0.3), stone.darkened(0.08))
			V.box(st, I, Vector3(0, 0.14, 0.07), Vector3(0.36, 0.2, 0.22), stone)
			# Window rows on the hall.
			for fl in 2:
				for k in 7:
					V.box(st, I, Vector3(-0.15 + k * 0.05, 0.09 + fl * 0.08, 0.07 - 0.111), Vector3(0.02, 0.04, 0.002), glass)
			# Portico: columns, entablature and pediment.
			for x in [-0.14, -0.084, -0.028, 0.028, 0.084, 0.14]:
				V.cyl(st, I, Vector3(x, 0.05, -0.08), 0.011, 0.17, Color(0.95, 0.94, 0.9), 12, "y")
				V.box(st, I, Vector3(x, 0.054, -0.08), Vector3(0.028, 0.008, 0.028), stone)
			V.box(st, I, Vector3(0, 0.232, -0.085), Vector3(0.34, 0.025, 0.06), stone.lightened(0.05))
			V.prism(st, I, [Vector2(-0.17, -0.115), Vector2(0.17, -0.115), Vector2(0.17, -0.055), Vector2(-0.17, -0.055)], 0.245, 0.055, stone.lightened(0.06), 0.55)
			for k in 4:
				V.box(st, I, Vector3(0, 0.006 + k * 0.011, -0.135 + k * 0.012), Vector3(0.3, 0.011, 0.03), stone.darkened(0.04))
			# Drum, colonnade and dome with lantern.
			V.cyl(st, I, Vector3(0, 0.24, 0.07), 0.1, 0.075, stone, 24, "y")
			for k in 16:
				var a = TAU * k / 16.0
				V.cyl(st, I, Vector3(cos(a) * 0.104, 0.245, 0.07 + sin(a) * 0.104), 0.005, 0.065, Color(0.95, 0.94, 0.9), 6, "y")
			V.cyl(st, I, Vector3(0, 0.31, 0.07), 0.108, 0.01, stone.lightened(0.05), 24, "y")
			V.sphere(st, I, Vector3(0, 0.32, 0.07), Vector3(0.098, 0.095, 0.098), Color(0.42, 0.58, 0.52), 10, 24)
			V.cyl(st, I, Vector3(0, 0.405, 0.07), 0.018, 0.035, stone, 10, "y")
			V.sphere(st, I, Vector3(0, 0.442, 0.07), Vector3(0.018, 0.014, 0.018), Color(0.42, 0.58, 0.52), 4, 10)
			V.cyl(st, I, Vector3(0, 0.45, 0.07), 0.003, 0.035, Color(0.85, 0.75, 0.4), 6, "y")
			# Wings.
			for side in [-1, 1]:
				V.box(st, I, Vector3(0.29 * side, 0.08, 0.1), Vector3(0.13, 0.16, 0.2), stone.darkened(0.04))
				V.box(st, I, Vector3(0.29 * side, 0.165, 0.1), Vector3(0.14, 0.012, 0.21), stone.darkened(0.12))
				for fl in 2:
					for k in 3:
						V.box(st, I, Vector3(0.29 * side - 0.04 + k * 0.04, 0.05 + fl * 0.06, -0.001), Vector3(0.018, 0.03, 0.002), glass)
			# Reflecting pool and monument.
			V.box(st, I, Vector3(0, 0.007, -0.19), Vector3(0.24, 0.003, 0.05), Color(0.62, 0.6, 0.56))
			V.box(st, I, Vector3(0, 0.0085, -0.19), Vector3(0.22, 0.002, 0.04), Color(0.2, 0.32, 0.4))
			V.box(st, I, Vector3(0.3, 0.012, -0.2), Vector3(0.04, 0.012, 0.04), stone.darkened(0.1))
			V.box(st, I, Vector3(0.3, 0.1, -0.2), Vector3(0.018, 0.17, 0.018), stone, 0.35)
			V.prism(st, I, [Vector2(0.291, -0.209), Vector2(0.309, -0.209), Vector2(0.309, -0.191), Vector2(0.291, -0.191)], 0.185, 0.02, stone, 0.0)
			# Gardens: hedges and trees.
			for side in [-1, 1]:
				V.box(st, I, Vector3(0.17 * side, 0.012, -0.19), Vector3(0.08, 0.016, 0.05), Color(0.18, 0.3, 0.14))
				for k in 3:
					tree(st, Vector3(side * (0.2 + k * 0.05), 0, 0.25), rng)
		"Factory":
			# Fenced plant: saw-tooth main hall, office block, warehouse,
			# chimneys, storage tanks with piping, conveyor, trucks and lot.
			V.box(st, I, Vector3(0, 0.003, 0), Vector3(0.7, 0.006, 0.6), Color(0.46, 0.45, 0.43))
			fence(st, 0.33, 0.28)
			var hall = Color(0.6, 0.57, 0.52)
			V.box(st, I, Vector3(-0.04, 0.08, 0.08), Vector3(0.4, 0.16, 0.26), hall)
			for k in 5:
				var z0 = -0.05 + k * 0.052
				V.extrude_x(st, Transform3D(Basis(), Vector3(-0.04, 0, 0)), [Vector2(z0, 0.16), Vector2(z0 + 0.052, 0.16), Vector2(z0 + 0.052, 0.2)], 0.4, Color(0.42, 0.44, 0.47))
				V.box(st, I, Vector3(-0.04, 0.18, z0 + 0.05), Vector3(0.38, 0.032, 0.002), glass)
			# Wall panels and loading docks.
			for k in 8:
				V.box(st, I, Vector3(-0.23 + k * 0.054, 0.08, -0.051), Vector3(0.004, 0.16, 0.003), hall.darkened(0.15))
			for k in 3:
				V.box(st, I, Vector3(-0.18 + k * 0.12, 0.045, -0.052), Vector3(0.07, 0.08, 0.003), Color(0.32, 0.35, 0.37))
				V.box(st, I, Vector3(-0.18 + k * 0.12, 0.012, -0.065), Vector3(0.08, 0.012, 0.025), Color(0.5, 0.5, 0.48))
			# Office block with windows.
			building(st, Vector3(0.23, 0, 0.15), Vector3(0.12, 0.12, 0.12), Color(0.74, 0.72, 0.68), glass, Color(0.4, 0.4, 0.42), false, rng)
			# Chimneys with bands and ladders.
			for c in [[0.24, -0.17, 0.46], [0.16, -0.2, 0.38]]:
				V.cyl(st, I, Vector3(c[0], 0.0, c[1]), 0.034, c[2], Color(0.6, 0.35, 0.27), 14, "y", 0.024)
				for b in 2:
					V.cyl(st, I, Vector3(c[0], c[2] * (0.6 + b * 0.22), c[1]), 0.03 - b * 0.003, 0.02, Color(0.92, 0.9, 0.86), 14, "y")
				V.box(st, I, Vector3(c[0] + 0.03, c[2] / 2.0, c[1]), Vector3(0.004, c[2], 0.012), Color(0.3, 0.3, 0.3))
			# Storage tanks joined by pipes.
			for k in 3:
				var tx = -0.26 + k * 0.085
				V.cyl(st, I, Vector3(tx, 0.0, -0.19), 0.038, 0.11, Color(0.78, 0.78, 0.76), 16, "y")
				V.sphere(st, I, Vector3(tx, 0.11, -0.19), Vector3(0.038, 0.012, 0.038), Color(0.78, 0.78, 0.76), 4, 16)
				V.box(st, I, Vector3(tx, 0.055, -0.19 - 0.039), Vector3(0.003, 0.11, 0.003), Color(0.35, 0.35, 0.35))
			V.cyl(st, I, Vector3(-0.3, 0.06, -0.14), 0.007, 0.22, Color(0.55, 0.5, 0.3), 8, "x")
			V.cyl(st, I, Vector3(-0.3, 0.045, -0.13), 0.005, 0.22, Color(0.45, 0.47, 0.5), 8, "x")
			# Conveyor from the tanks to the hall.
			V.box(st, I, Vector3(-0.27, 0.09, -0.08), Vector3(0.02, 0.006, 0.1), Color(0.3, 0.3, 0.32))
			for k in 3:
				V.box(st, I, Vector3(-0.27, 0.045, -0.12 + k * 0.04), Vector3(0.004, 0.09, 0.004), Color(0.3, 0.3, 0.32))
			# Parking lot with trucks.
			V.box(st, I, Vector3(0.2, 0.0065, -0.02), Vector3(0.18, 0.001, 0.12), asphalt)
			for k in 4:
				V.box(st, I, Vector3(0.13 + k * 0.045, 0.0072, -0.02), Vector3(0.002, 0.0005, 0.1), marking)
			truck(st, Vector3(0.15, 0, -0.02), PI / 2.0, rng)
			truck(st, Vector3(0.24, 0, -0.03), PI / 2.0, rng)
		"Airport":
			# Runway with markings and edge lights, taxiway, apron with a
			# parked airliner, terminal, hangars, control tower and radar.
			V.box(st, I, Vector3(0.1, 0.004, 0.0), Vector3(0.18, 0.008, 0.92), asphalt)
			for i in 7:
				V.box(st, I, Vector3(0.1, 0.0085, -0.36 + i * 0.12), Vector3(0.008, 0.001, 0.06), marking)
			for sx in [-1.0, 1.0]:
				V.box(st, I, Vector3(0.1 + sx * 0.082, 0.0085, 0.0), Vector3(0.004, 0.001, 0.9), marking)
				for i in 10:
					V.box(st, I, Vector3(0.1 + sx * 0.094, 0.01, -0.42 + i * 0.094), Vector3(0.006, 0.006, 0.006), Color(1.0, 0.85, 0.5))
			for end in [-1.0, 1.0]:
				for k in 6:
					V.box(st, I, Vector3(0.05 + k * 0.02, 0.0085, end * 0.41), Vector3(0.01, 0.001, 0.04), marking)
			# Taxiway and apron.
			V.box(st, I, Vector3(-0.02, 0.004, 0.08), Vector3(0.08, 0.008, 0.04), asphalt)
			V.box(st, I, Vector3(-0.17, 0.004, 0.04), Vector3(0.2, 0.008, 0.26), Color(0.4, 0.4, 0.4))
			V.box(st, I, Vector3(-0.02, 0.0085, 0.08), Vector3(0.08, 0.001, 0.003), Color(0.95, 0.8, 0.2))
			airliner(st, Vector3(-0.15, 0.008, 0.06), -PI / 2.0)
			# Terminal with glass front and jet bridge.
			V.box(st, I, Vector3(-0.27, 0.04, 0.05), Vector3(0.07, 0.08, 0.22), Color(0.82, 0.82, 0.8))
			V.box(st, I, Vector3(-0.234, 0.045, 0.05), Vector3(0.002, 0.05, 0.2), glass)
			V.box(st, I, Vector3(-0.27, 0.084, 0.05), Vector3(0.075, 0.008, 0.225), Color(0.55, 0.57, 0.6))
			V.box(st, I, Vector3(-0.21, 0.035, 0.1), Vector3(0.05, 0.014, 0.014), Color(0.7, 0.7, 0.72))
			# Arched hangars.
			for k in 2:
				var arch = []
				for j in 11:
					var a = PI * j / 10.0
					arch.append(Vector2(-cos(a) * 0.065, sin(a) * 0.075))
				V.extrude_x(st, Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(-0.2 + k * 0.15, 0, 0.27)), arch, 0.13, Color(0.55, 0.57, 0.55))
				V.box(st, I, Vector3(-0.2 + k * 0.15, 0.035, 0.205), Vector3(0.1, 0.068, 0.003), Color(0.3, 0.32, 0.33))
			# Control tower.
			V.cyl(st, I, Vector3(-0.24, 0.0, -0.22), 0.026, 0.32, concrete, 14, "y", 0.02)
			V.cyl(st, I, Vector3(-0.24, 0.32, -0.22), 0.048, 0.05, glass, 14, "y", 0.056)
			V.cyl(st, I, Vector3(-0.24, 0.37, -0.22), 0.06, 0.01, concrete, 14, "y")
			V.cyl(st, I, Vector3(-0.24, 0.38, -0.22), 0.003, 0.06, Color(0.2, 0.2, 0.2), 6, "y")
			V.box(st, I, Vector3(-0.24, 0.02, -0.18), Vector3(0.08, 0.04, 0.04), concrete.darkened(0.05))
			# Radar on a lattice mast.
			V.box(st, I, Vector3(-0.12, 0.06, -0.26), Vector3(0.012, 0.12, 0.012), Color(0.5, 0.5, 0.52))
			V.box(st, I, Vector3(-0.12, 0.125, -0.26), Vector3(0.08, 0.02, 0.006), Color(0.85, 0.85, 0.85))
			# Wind sock.
			V.cyl(st, I, Vector3(0.24, 0.0, 0.32), 0.003, 0.08, Color(0.8, 0.8, 0.8), 6, "y")
			V.cyl(st, I, Vector3(0.24, 0.075, 0.32), 0.008, 0.04, Color(0.95, 0.5, 0.1), 8, "x", 0.004)
		"Port":
			# Concrete quay with bollards and fenders, warehouses, two
			# gantry cranes over container stacks, a fuel tank, and a
			# freighter moored alongside.
			V.box(st, I, Vector3(0.0, 0.025, 0.06), Vector3(0.66, 0.05, 0.34), Color(0.55, 0.53, 0.5))
			V.box(st, I, Vector3(0.0, 0.051, -0.105), Vector3(0.66, 0.002, 0.012), Color(0.9, 0.75, 0.2))
			for k in 8:
				V.cyl(st, I, Vector3(-0.28 + k * 0.08, 0.05, -0.1), 0.007, 0.014, Color(0.18, 0.18, 0.18), 8, "y")
				V.box(st, I, Vector3(-0.28 + k * 0.08, 0.03, -0.111), Vector3(0.02, 0.03, 0.006), Color(0.12, 0.12, 0.12))
			# Warehouses.
			for k in 2:
				var wx = -0.22 + k * 0.17
				V.box(st, I, Vector3(wx, 0.1, 0.17), Vector3(0.15, 0.1, 0.1), Color(0.58, 0.45, 0.34).lerp(Color(0.5, 0.52, 0.55), k))
				V.prism(st, I, [Vector2(wx - 0.078, 0.118), Vector2(wx + 0.078, 0.118), Vector2(wx + 0.078, 0.222), Vector2(wx - 0.078, 0.222)], 0.15, 0.03, Color(0.38, 0.4, 0.43), 0.4)
				V.box(st, I, Vector3(wx, 0.08, 0.119), Vector3(0.06, 0.06, 0.003), Color(0.3, 0.32, 0.34))
			# Container stacks.
			var colors = [Color(0.7, 0.25, 0.2), Color(0.2, 0.4, 0.6), Color(0.3, 0.55, 0.3), Color(0.85, 0.6, 0.2), Color(0.55, 0.55, 0.58), Color(0.9, 0.9, 0.88)]
			for row in 2:
				for k in 5:
					var height = rng.randi_range(1, 3)
					for lvl in height:
						var c = colors[rng.randi() % colors.size()]
						V.box(st, I, Vector3(-0.02 + k * 0.062, 0.07 + lvl * 0.03, -0.02 + row * 0.045), Vector3(0.058, 0.028, 0.04), c)
						for rib in 3:
							V.box(st, I, Vector3(-0.04 + k * 0.062 + rib * 0.02, 0.07 + lvl * 0.03, -0.02 + row * 0.045 - 0.0205), Vector3(0.003, 0.026, 0.002), c.darkened(0.2))
			# Two gantry cranes.
			var yellow = Color(0.88, 0.68, 0.18)
			for gx in [-0.2, 0.08]:
				for x in [gx - 0.05, gx + 0.05]:
					for z in [-0.06, 0.07]:
						V.box(st, I, Vector3(x, 0.2, z), Vector3(0.012, 0.3, 0.012), yellow)
				V.box(st, I, Vector3(gx, 0.355, 0.005), Vector3(0.12, 0.016, 0.14), yellow)
				V.box(st, I, Vector3(gx, 0.36, -0.13), Vector3(0.03, 0.016, 0.32), yellow)
				V.box(st, I, Vector3(gx, 0.38, 0.06), Vector3(0.05, 0.03, 0.04), Color(0.85, 0.85, 0.85))
				V.box(st, I, Vector3(gx, 0.28, -0.2), Vector3(0.002, 0.15, 0.002), Color(0.15, 0.15, 0.15))
			# Fuel tank.
			V.cyl(st, I, Vector3(0.27, 0.05, 0.17), 0.045, 0.08, Color(0.85, 0.85, 0.83), 16, "y")
			# Freighter alongside the quay.
			freighter(st, Vector3(0.02, 0.0, -0.2), rng)
		_:
			V.box(st, I, Vector3(0, 0.08, 0), Vector3(0.2, 0.16, 0.2), concrete)
	return st.commit()


# A street through the hex center with sidewalks, curbs and dashed lane
# markings. along_z = false runs it along x.
static func street(st: SurfaceTool, center: Vector3, length: float, along_z: bool):
	var I = Transform3D()
	var xf = Transform3D(Basis(Vector3.UP, PI / 2.0) if along_z else Basis(), center)
	V.box(st, xf, Vector3(0, 0.003, 0), Vector3(length, 0.006, 0.07), Color(0.22, 0.22, 0.23))
	for side in [-1.0, 1.0]:
		V.box(st, xf, Vector3(0, 0.006, side * 0.045), Vector3(length, 0.012, 0.022), Color(0.62, 0.6, 0.57))
		# Street lights.
		for k in 3:
			var x = -length * 0.35 + k * length * 0.35
			V.cyl(st, xf, Vector3(x, 0.012, side * 0.052), 0.002, 0.05, Color(0.3, 0.3, 0.32), 5, "y")
			V.box(st, xf, Vector3(x, 0.062, side * 0.045), Vector3(0.006, 0.004, 0.016), Color(0.95, 0.9, 0.7))
	for k in int(length / 0.05):
		V.box(st, xf, Vector3(-length / 2.0 + 0.025 + k * 0.05, 0.0063, 0), Vector3(0.02, 0.0006, 0.003), Color(0.9, 0.88, 0.8))


# One city block on a 0.26 x 0.22 lot.
static func city_block(st: SurfaceTool, c: Vector3, kind: String, rng: RandomNumberGenerator):
	var I = Transform3D()
	var glass = Color(0.20, 0.27, 0.34)
	var walls = [Color(0.72, 0.70, 0.65), Color(0.78, 0.74, 0.66), Color(0.62, 0.60, 0.58), Color(0.70, 0.62, 0.52), Color(0.55, 0.58, 0.62)]
	V.box(st, I, c + Vector3(0, 0.004, 0), Vector3(0.26, 0.008, 0.22), Color(0.5, 0.49, 0.47))
	match kind:
		"towers":
			tower(st, c + Vector3(-0.05, 0, -0.03), Vector3(0.09, rng.randf_range(0.34, 0.46), 0.09), walls[rng.randi() % walls.size()], rng)
			tower(st, c + Vector3(0.065, 0, 0.04), Vector3(0.08, rng.randf_range(0.24, 0.32), 0.08), walls[rng.randi() % walls.size()], rng)
			building(st, c + Vector3(0.07, 0, -0.06), Vector3(0.07, 0.1, 0.06), walls[rng.randi() % walls.size()], glass, Color(0.4, 0.4, 0.42), false, rng)
		"offices":
			for k in 3:
				var w = rng.randf_range(0.06, 0.08)
				building(st, c + Vector3(-0.08 + k * 0.08, 0, rng.randf_range(-0.04, 0.03)), Vector3(w, rng.randf_range(0.12, 0.24), rng.randf_range(0.1, 0.15)),
					walls[rng.randi() % walls.size()], glass, Color(0.38, 0.38, 0.4), false, rng)
		"housing":
			for row in 2:
				for k in 3:
					var house_wall = [Color(0.86, 0.82, 0.74), Color(0.8, 0.72, 0.6), Color(0.74, 0.76, 0.78)][rng.randi() % 3]
					var house_roof = [Color(0.45, 0.28, 0.22), Color(0.32, 0.3, 0.3), Color(0.5, 0.35, 0.25)][rng.randi() % 3]
					building(st, c + Vector3(-0.08 + k * 0.08, 0, -0.05 + row * 0.1), Vector3(0.055, 0.05, 0.05), house_wall, glass, house_roof, true, rng)
			for k in 2:
				tree(st, c + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.01, 0.01)), rng)
		"park":
			V.box(st, I, c + Vector3(0, 0.009, 0), Vector3(0.24, 0.003, 0.2), Color(0.26, 0.4, 0.18))
			V.box(st, I, c + Vector3(0, 0.0105, 0), Vector3(0.24, 0.001, 0.02), Color(0.66, 0.6, 0.48))
			V.box(st, I, c + Vector3(0, 0.0105, 0), Vector3(0.02, 0.001, 0.2), Color(0.66, 0.6, 0.48))
			V.cyl(st, I, c + Vector3(0, 0.01, 0), 0.025, 0.01, Color(0.7, 0.7, 0.68), 12, "y")
			V.cyl(st, I, c + Vector3(0, 0.012, 0), 0.02, 0.01, Color(0.25, 0.4, 0.5), 12, "y")
			for k in 6:
				tree(st, c + Vector3(rng.randf_range(-0.1, 0.1), 0, rng.randf_range(-0.08, 0.08)), rng)


# A glass and concrete high-rise: window bands every floor, vertical
# mullions, a setback crown and rooftop plant with an antenna.
static func tower(st: SurfaceTool, base: Vector3, size: Vector3, wall: Color, rng: RandomNumberGenerator):
	var I = Transform3D()
	var glass = Color(0.18, 0.26, 0.34).lerp(Color(0.3, 0.38, 0.42), rng.randf())
	var body_h = size.y * 0.85
	V.box(st, I, base + Vector3(0, body_h / 2.0, 0), size * Vector3(1, 0, 1) + Vector3(0, body_h, 0), wall)
	var floors = int(body_h / 0.022)
	for fl in floors:
		var y = base.y + 0.02 + fl * 0.022
		for side in [-1.0, 1.0]:
			V.box(st, I, base + Vector3(0, y, side * (size.z / 2.0 + 0.001)), Vector3(size.x * 0.9, 0.013, 0.002), glass)
			V.box(st, I, base + Vector3(side * (size.x / 2.0 + 0.001), y, 0), Vector3(0.002, 0.013, size.z * 0.9), glass)
	for k in 4:
		var x = -size.x * 0.3 + k * size.x * 0.2
		for side in [-1.0, 1.0]:
			V.box(st, I, base + Vector3(x, body_h / 2.0, side * (size.z / 2.0 + 0.0025)), Vector3(0.003, body_h, 0.002), wall.lightened(0.1))
	# Crown.
	var crown = size * 0.7
	V.box(st, I, base + Vector3(0, body_h + size.y * 0.075, 0), Vector3(crown.x, size.y * 0.15, crown.z), wall.darkened(0.08))
	V.box(st, I, base + Vector3(0, size.y + 0.004, 0), Vector3(crown.x * 1.05, 0.008, crown.z * 1.05), wall.darkened(0.2))
	V.box(st, I, base + Vector3(size.x * 0.15, size.y + 0.018, 0), Vector3(0.025, 0.02, 0.025), Color(0.6, 0.62, 0.62))
	V.cyl(st, I, base + Vector3(-size.x * 0.15, size.y, size.z * 0.1), 0.002, 0.07, Color(0.75, 0.75, 0.78), 5, "y")
	V.box(st, I, base + Vector3(0, 0.015, -size.z / 2.0 - 0.003), Vector3(size.x * 0.5, 0.03, 0.004), glass.darkened(0.3))


static func car(st: SurfaceTool, pos: Vector3, angle: float, rng: RandomNumberGenerator):
	var xf = Transform3D(Basis(Vector3.UP, angle), pos)
	var paint = [Color(0.7, 0.12, 0.1), Color(0.15, 0.25, 0.5), Color(0.85, 0.85, 0.85), Color(0.12, 0.12, 0.13), Color(0.6, 0.6, 0.62), Color(0.85, 0.7, 0.15)][rng.randi() % 6]
	V.box(st, xf, Vector3(0, 0.0105, 0), Vector3(0.03, 0.008, 0.014), paint)
	V.box(st, xf, Vector3(-0.002, 0.0175, 0), Vector3(0.016, 0.006, 0.012), Color(0.15, 0.2, 0.25))


static func truck(st: SurfaceTool, pos: Vector3, angle: float, rng: RandomNumberGenerator):
	var xf = Transform3D(Basis(Vector3.UP, angle), pos)
	var cab = [Color(0.75, 0.2, 0.15), Color(0.2, 0.35, 0.6), Color(0.9, 0.9, 0.9)][rng.randi() % 3]
	V.box(st, xf, Vector3(0.035, 0.016, 0), Vector3(0.022, 0.022, 0.02), cab)
	V.box(st, xf, Vector3(-0.012, 0.02, 0), Vector3(0.07, 0.028, 0.022), Color(0.82, 0.82, 0.8))
	for x in [0.035, -0.03, 0.0]:
		for z in [-0.011, 0.011]:
			V.cyl(st, xf, Vector3(x, 0.006, z - 0.002), 0.006, 0.004, Color(0.1, 0.1, 0.1), 8, "z")


# A small airliner parked on the apron, nose toward -x (before rotation).
static func airliner(st: SurfaceTool, pos: Vector3, angle: float):
	var xf = Transform3D(Basis(Vector3.UP, angle), pos)
	var white = Color(0.9, 0.9, 0.92)
	V.cyl(st, xf, Vector3(0, 0.018, 0.08), 0.011, 0.16, white, 12, "z")
	V.sphere(st, xf, Vector3(0, 0.018, -0.08), Vector3(0.011, 0.011, 0.014), white, 4, 12)
	V.prism(st, xf, [Vector2(-0.085, 0.01), Vector2(0.085, 0.01), Vector2(0.012, -0.025), Vector2(-0.012, -0.025)], 0.014, 0.003, white)
	V.prism(st, xf, [Vector2(-0.03, 0.075), Vector2(0.03, 0.075), Vector2(0.006, 0.06), Vector2(-0.006, 0.06)], 0.02, 0.002, white)
	V.box(st, xf, Vector3(0, 0.035, 0.07), Vector3(0.002, 0.03, 0.02), Color(0.15, 0.3, 0.55), 0.3)
	for side in [-1.0, 1.0]:
		V.cyl(st, xf, Vector3(side * 0.035, 0.01, -0.005), 0.005, 0.018, Color(0.7, 0.7, 0.72), 8, "z")
	V.box(st, xf, Vector3(0, 0.021, -0.02), Vector3(0.0225, 0.003, 0.1), Color(0.15, 0.3, 0.55))


# A coastal freighter: hull, bridge superstructure aft, cargo hatches.
static func freighter(st: SurfaceTool, pos: Vector3, rng: RandomNumberGenerator):
	var xf = Transform3D(Basis(Vector3.UP, PI / 2.0), pos)
	var hull = [Color(0.18, 0.22, 0.3), Color(0.45, 0.12, 0.1), Color(0.2, 0.28, 0.2)][rng.randi() % 3]
	V.prism(st, xf, [Vector2(-0.03, 0.2), Vector2(0.03, 0.2), Vector2(0.03, -0.17), Vector2(0.0, -0.24), Vector2(-0.03, -0.17)], -0.02, 0.05, hull)
	V.prism(st, xf, [Vector2(-0.031, 0.2), Vector2(0.031, 0.2), Vector2(0.031, -0.17), Vector2(0.0, -0.241), Vector2(-0.031, -0.17)], 0.03, 0.004, Color(0.6, 0.6, 0.58))
	V.box(st, xf, Vector3(0, 0.06, 0.16), Vector3(0.05, 0.05, 0.05), Color(0.92, 0.92, 0.9))
	V.box(st, xf, Vector3(0, 0.07, 0.135), Vector3(0.052, 0.01, 0.002), Color(0.15, 0.2, 0.25))
	V.cyl(st, xf, Vector3(0, 0.085, 0.175), 0.008, 0.03, Color(0.3, 0.3, 0.3), 8, "y")
	for k in 3:
		V.box(st, xf, Vector3(0, 0.038, -0.12 + k * 0.08), Vector3(0.045, 0.008, 0.06), hull.lightened(0.2))


# A chain-link fence around the property.
static func fence(st: SurfaceTool, hx: float, hz: float):
	var I = Transform3D()
	var post = Color(0.5, 0.5, 0.52)
	for side in [-1.0, 1.0]:
		V.box(st, I, Vector3(0, 0.02, side * hz), Vector3(hx * 2.0, 0.03, 0.002), Color(0.55, 0.57, 0.58))
		V.box(st, I, Vector3(side * hx, 0.02, 0), Vector3(0.002, 0.03, hz * 2.0), Color(0.55, 0.57, 0.58))
		for k in 7:
			V.box(st, I, Vector3(-hx + k * hx / 3.0, 0.02, side * hz), Vector3(0.004, 0.04, 0.004), post)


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
