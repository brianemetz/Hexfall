extends RefCounted

# 3D models for units, built in code from simple shapes, one per role
# (infantry, ifv, armor, artillery, air_defense, rotary, fixed_wing, naval)
# and tinted per nation.
#
# To use a real model instead, add "model": "res://path/to/model.glb" to the
# unit in Data/units.json. It should face -Z, sit on y = 0 and be about
# 0.5 units long.

const Kit = preload("res://Scripts/View3D/mesh_kit.gd")
const Vehicles = preload("res://Scripts/View3D/vehicle_builder.gd")
const HP_SHADER = preload("res://Scripts/View3D/hp_bar.gdshader")

const OLIVE = Color(0.33, 0.36, 0.24)
const AIR_GREY = Color(0.50, 0.54, 0.58)
const NAVY_GREY = Color(0.56, 0.59, 0.62)
const DARK = Color(0.13, 0.13, 0.12)

const HOVER = { "rotary": 0.42, "fixed_wing": 0.62, "bomber": 0.75 }

static var _mesh_cache = {}


# ------------------------------------------------------------
# View lifecycle (called by Board3D)
# ------------------------------------------------------------

static func create_view(unit) -> Node3D:
	var view = Node3D.new()
	view.name = "Unit_" + str(unit.get_instance_id())
	var role = UnitCatalog.get_role(unit.unit_name)
	if role == "":
		role = "armor"
	view.set_meta("role", role)

	var model_holder = Node3D.new()
	model_holder.name = "Model"
	view.add_child(model_holder)

	var model = make_model(unit, role)
	model.name = "Body"
	model.scale *= 1.35
	model_holder.add_child(model)

	if GameSettings.team_colors:
		apply_team_tint(view, model, Nations.get_color(unit.nation), Color.WHITE)

	var team = MeshInstance3D.new()
	team.name = "Team"
	var st = Kit.begin()
	Kit.ring(st, 0.4, 0.05, Color.WHITE)
	team.mesh = st.commit()
	var team_material = StandardMaterial3D.new()
	team_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	team_material.albedo_color = Nations.get_color(unit.nation)
	team.material_override = team_material
	team.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(team)

	var hp = MeshInstance3D.new()
	hp.name = "HP"
	var quad = QuadMesh.new()
	quad.size = Vector2(0.42, 0.06)
	hp.mesh = quad
	var hp_material = ShaderMaterial.new()
	hp_material.shader = HP_SHADER
	hp_material.render_priority = 3
	hp.material_override = hp_material
	hp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.add_child(hp)

	# Aircraft: a faint line down to the ground ring, so you can tell which
	# hex they are over.
	if HOVER.has(role):
		var stem = MeshInstance3D.new()
		stem.name = "Stem"
		var stem_mesh = CylinderMesh.new()
		stem_mesh.top_radius = 0.006
		stem_mesh.bottom_radius = 0.006
		stem_mesh.height = HOVER[role]
		stem_mesh.radial_segments = 4
		stem.mesh = stem_mesh
		var stem_material = StandardMaterial3D.new()
		stem_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		stem_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		stem_material.albedo_color = Color(1, 1, 1, 0.35)
		stem.material_override = stem_material
		stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stem.position.y = HOVER[role] / 2.0
		view.add_child(stem)

	# Rotor blur discs and ship wakes.
	if role == "rotary":
		for rotor_name in ["Rotor", "Rotor2"]:
			var rotor_node = model.get_node_or_null(rotor_name)
			if rotor_node:
				rotor_node.add_child(make_rotor_disc(0.27))
	if role == "naval":
		var wake = make_wake()
		wake.name = "Wake"
		model_holder.add_child(wake)

	var sandbags = make_sandbags()
	sandbags.name = "DugIn"
	view.add_child(sandbags)

	view.set_meta("last_hp", unit.hp)
	var shots = unit.ammo
	for x in unit.extra_ammo:
		shots += int(x)
	view.set_meta("last_ammo", shots)
	view.set_meta("last_pos", unit.position)
	view.set_meta("facing", 0.0)
	view.set_meta("initialized", false)
	return view


static func update_view(view: Node3D, unit, board):
	var role = view.get_meta("role")
	var target_ground = board.get_stand_height(board.tilemap.local_to_map(unit.position))
	var pos = board.to_3d(unit.position, 0.0)

	if not view.get_meta("initialized"):
		view.position = Vector3(pos.x, target_ground, pos.z)
		view.set_meta("facing", float(unit.get_meta("facing")) if unit.has_meta("facing") else initial_facing(unit, board))
		view.set_meta("facing_serial", int(unit.get_meta("facing_serial", 0)))
		view.set_meta("initialized", true)
	else:
		view.position.x = pos.x
		view.position.z = pos.z
		view.position.y = lerp(view.position.y, target_ground, 0.25)

	# Face the direction of travel.
	var last = view.get_meta("last_pos")
	var moved = unit.position - last
	if moved.length() > 0.3 and not HOVER.has(role) and role != "naval" and view.visible and board.effects != null:
		var now = Time.get_ticks_msec()
		if now - int(view.get_meta("dust_at", 0)) > 70:
			view.set_meta("dust_at", now)
			var back = Vector3(moved.x, 0, moved.y).normalized() * -0.2
			board.effects.dust(view.position + back, Color(0.55, 0.49, 0.38, 0.45) if role != "infantry" else Color(0.55, 0.49, 0.38, 0.2))
	if moved.length() > 0.5:
		view.set_meta("facing", atan2(-moved.x, -moved.y))
	elif unit.has_meta("facing") and int(unit.get_meta("facing_serial", 0)) != int(view.get_meta("facing_serial", 0)):
		# A facing order (FACE command, or the end of a move).
		view.set_meta("facing", float(unit.get_meta("facing")))
		view.set_meta("facing_serial", int(unit.get_meta("facing_serial", 0)))
	view.set_meta("last_pos", unit.position)

	var model_holder = view.get_node("Model")
	var facing = view.get_meta("facing")
	model_holder.rotation.y = lerp_angle(model_holder.rotation.y, facing, 0.25)

	var hover = HOVER.get(role, 0.0)
	# Flight layer: each step up lifts the aircraft higher above the map.
	if hover > 0.0 and unit.get("altitude") != null:
		# Layers: 0 landed (or skimming the surface), 1 low, 2 medium, 3 high.
		var target = hover + 0.22 * (int(unit.altitude) - (1 if role == "rotary" else 2))
		if int(unit.altitude) == 0:
			target = 0.14 if unit.over_water else 0.045
		hover = lerpf(float(view.get_meta("hover", target)), target, 0.08)
		view.set_meta("hover", hover)
		var stem = view.get_node_or_null("Stem")
		if stem:
			stem.scale.y = hover / HOVER[role]
			stem.position.y = hover / 2.0
	var t = Time.get_ticks_msec() / 1000.0
	if hover > 0.0:
		var bob = 0.0 if unit.is_landed() else sin(t * 2.0 + view.position.x) * 0.04
		model_holder.position.y = hover + bob
		var rotor = model_holder.get_node_or_null("Body/Rotor")
		if rotor:
			rotor.rotation.y += 0.6
		var rotor2 = model_holder.get_node_or_null("Body/Rotor2")
		if rotor2:
			rotor2.rotation.y -= 0.6
		var tail_rotor = model_holder.get_node_or_null("Body/TailRotor")
		if tail_rotor:
			tail_rotor.rotation.x += 0.9
	elif role == "naval":
		model_holder.rotation.z = sin(t * 1.3 + view.position.x) * 0.03
		# Submerged submarines sink until only the top of the sail shows.
		var depth = -0.055 if (unit.get("submerged") and unit.submerged) else 0.0
		var sink = lerpf(float(view.get_meta("sink", depth)), depth, 0.06)
		view.set_meta("sink", sink)
		model_holder.position.y = sin(t * 1.7 + view.position.z) * 0.012 + sink
		var wake = model_holder.get_node_or_null("Wake")
		if wake:
			var speed = clamp(moved.length() / 3.0, 0.0, 1.0)
			wake.set_meta("strength", lerp(float(wake.get_meta("strength", 0.3)), 0.3 + speed * 0.7, 0.1))
			wake.material_override.set_shader_parameter("strength", wake.get_meta("strength"))
			wake.material_override.set_shader_parameter("time", t)
	var radar = model_holder.get_node_or_null("Body/Radar")
	if radar == null:
		radar = model_holder.get_node_or_null("Body/Turret/Radar")
	if radar:
		radar.rotation.y += 0.05
	aim_turret(view, model_holder)

	view.visible = unit.visible

	# Done for the turn: darker. Selected: ring pulses.
	var body = model_holder.get_node("Body")
	var done = unit.is_done() if unit.has_method("is_done") else false
	var shade = Color(0.5, 0.5, 0.5) if done else Color.WHITE
	if view.get_meta("shade", Color.WHITE) != shade:
		view.set_meta("shade", shade)
		for material in body_materials(view, body):
			material.albedo_color = material.get_meta("base_albedo", Color.WHITE) * shade
		if GameSettings.team_colors:
			apply_team_tint(view, body, Nations.get_color(unit.nation), shade)

	var team = view.get_node("Team")
	var pulse = 1.0
	if unit.selected:
		pulse = 1.0 + 0.12 * sin(t * 6.0)
		team.material_override.albedo_color = Nations.get_color(unit.nation).lightened(0.35)
	else:
		team.material_override.albedo_color = Nations.get_color(unit.nation).darkened(0.2 if done else 0.0)
	team.scale = Vector3(pulse, 1, pulse)
	team.position.y = 0.015

	var hp = view.get_node("HP")
	var ratio = clamp(float(unit.hp) / float(max(unit.max_hp, 1)), 0.0, 1.0)
	hp.visible = ratio < 1.0
	hp.position.y = hover + 0.5
	hp.material_override.set_shader_parameter("ratio", ratio)
	var bar_color = Color(0.35, 0.85, 0.35) if ratio > 0.5 else (Color(0.95, 0.75, 0.2) if ratio > 0.25 else Color(0.9, 0.25, 0.2))
	hp.material_override.set_shader_parameter("fill_color", bar_color)

	view.get_node("DugIn").visible = unit.fortified


# Team colors: the vehicle's paint is blended toward its side's color so
# friend and foe read at a glance (camouflage still shows through a bit).
# Uses the material's detail layer, so it costs nothing extra to draw.
const TEAM_TINT = 0.32   # team colour over the camouflage (0 = none, 1 = solid)
static var _tint_textures = {}

static func tint_texture(color: Color) -> Texture2D:
	var key = color.to_html()
	if not _tint_textures.has(key):
		var image = Image.create(4, 4, false, Image.FORMAT_RGBA8)
		image.fill(color)
		_tint_textures[key] = ImageTexture.create_from_image(image)
	return _tint_textures[key]


static func apply_team_tint(view: Node3D, body: Node, nation_color: Color, shade: Color):
	var paint = nation_color.lerp(Color(0.5, 0.5, 0.5), 0.15)
	paint = Color(paint.r * shade.r, paint.g * shade.g, paint.b * shade.b, TEAM_TINT)
	var texture = tint_texture(paint)
	for material in body_materials(view, body):
		material.detail_enabled = true
		material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		material.detail_albedo = texture


# All StandardMaterial3D overrides in the model (cached), for dimming
# units that have finished their turn.
static func body_materials(view: Node3D, body: Node) -> Array:
	if view.has_meta("materials"):
		return view.get_meta("materials")
	var list = []
	var stack = [body]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is MeshInstance3D and node.material_override is StandardMaterial3D and node.name != "Blur":
			list.append(node.material_override)
		elif node is MeshInstance3D and node.mesh != null and node.name != "Blur":
			for i in node.get_surface_override_material_count():
				var surface = node.get_surface_override_material(i)
				if surface is StandardMaterial3D:
					list.append(surface)
		for child in node.get_children():
			stack.append(child)
	view.set_meta("materials", list)
	return list


# Turn the turret toward the last target (set by Board3D when the unit
# fires), then slowly back to the front.
static func aim_turret(view: Node3D, model_holder: Node3D):
	var turret = model_holder.get_node_or_null("Body/Turret")
	if turret == null:
		return
	var want = 0.0
	if view.has_meta("aim_until") and Time.get_ticks_msec() < int(view.get_meta("aim_until")):
		var target: Vector3 = view.get_meta("aim_at")
		var local = target - view.global_position
		var world_angle = atan2(-local.x, -local.z)
		want = wrapf(world_angle - model_holder.rotation.y, -PI, PI)
	turret.rotation.y = lerp_angle(turret.rotation.y, want, 0.12)


static func initial_facing(unit, board) -> float:
	# Face toward the middle of the map.
	var center = Vector2(board.used_rect.get_center()) * Vector2(64, 48)
	var dir = center - unit.position
	if dir.length() < 1.0:
		return 0.0
	# Snap to 60 degree steps so starting armies look orderly.
	var angle = atan2(-dir.x, -dir.y)
	return round(angle / (PI / 3.0)) * (PI / 3.0)


# Wait for the incoming shell, then blow up.
static func destroy_view(view: Node3D, board):
	var pos = view.global_position + Vector3(0, view.get_node("Model").position.y, 0)
	var blow_up = func():
		board.effects.explosion(pos, true)
		view.queue_free()
	board.get_tree().create_timer(0.45).timeout.connect(blow_up)


# ------------------------------------------------------------
# Models
# ------------------------------------------------------------

static func make_model(unit, role: String) -> Node3D:
	var imported = load_imported_model(unit.unit_name, unit.nation, role)
	if imported != null:
		return imported

	# Detailed per-unit model (Data/unit_looks.json).
	var detailed = Vehicles.build(unit.unit_name, Nations.get_color(unit.nation))
	if detailed != null:
		return detailed

	var key = role + "|" + unit.nation
	var root = Node3D.new()
	var nation_color = Nations.get_color(unit.nation)

	var body = MeshInstance3D.new()
	body.name = "Hull"
	if not _mesh_cache.has(key):
		_mesh_cache[key] = build_role_mesh(role, nation_color)
	body.mesh = _mesh_cache[key]
	body.material_override = Kit.vertex_color_material()
	root.add_child(body)

	# Moving parts.
	if role == "rotary":
		var rotor = MeshInstance3D.new()
		rotor.name = "Rotor"
		var st = Kit.begin()
		Kit.box(st, Transform3D(), Vector3(0, 0, 0), Vector3(0.52, 0.008, 0.03), DARK)
		Kit.box(st, Transform3D(), Vector3(0, 0, 0), Vector3(0.03, 0.008, 0.52), DARK)
		rotor.mesh = st.commit()
		rotor.material_override = Kit.vertex_color_material()
		rotor.position = Vector3(0, 0.12, 0.0)
		root.add_child(rotor)
	if role == "air_defense":
		var radar = MeshInstance3D.new()
		radar.name = "Radar"
		var st = Kit.begin()
		Kit.box(st, Transform3D(), Vector3(0, 0.05, 0), Vector3(0.16, 0.08, 0.015), DARK.lightened(0.2))
		Kit.cylinder(st, Transform3D(), Vector3(0, 0, 0), 0.01, 0.05, DARK, 6, true)
		radar.mesh = st.commit()
		radar.material_override = Kit.vertex_color_material()
		radar.position = Vector3(0, 0.25, 0.1)
		root.add_child(radar)
	return root


# Real 3D models dropped into res://Assets/Models are used in this order:
#   1. the unit's "model" path in Data/units.json
#   2. Assets/Models/<unit name>.glb   (e.g. "M1A2 SEPv3 Abrams.glb")
#   3. Assets/Models/Units/<unit name>.glb  (the Blender-built set, made by
#      tools/unit_models/build_unit_models.py; used as they are, not resized)
#   4. Assets/Models/<role>_<nation icon suffix>.glb  (e.g. "armor_germany.glb")
#   5. Assets/Models/<role>.glb        (e.g. "armor.glb", used by every nation)
# .gltf and .fbx files work too. Each model is scaled to fit a hex and
# turned to face the same way as the built-in ones.
static func model_candidates(unit_name: String, nation: String, role: String) -> Array:
	var paths = []
	var data = UnitCatalog.get_data(unit_name) if UnitCatalog.has_type(unit_name) else {}
	if data.has("model"):
		paths.append(str(data["model"]))
	var suffix = Nations.get_icon_suffix(nation) if Nations.has(nation) else ""
	var stems = [unit_name.replace("/", "-").replace(":", "")]
	if suffix != "":
		stems.append(role + "_" + suffix)
	stems.append(role)
	for stem in stems:
		for ext in [".glb", ".gltf", ".fbx"]:
			paths.append("res://Assets/Models/" + stem + ext)
		if stem == stems[0]:
			paths.append(GENERATED_DIR + stem + ".glb")
	return paths


static func load_imported_model(unit_name: String, nation: String, role: String) -> Node3D:
	for path in model_candidates(unit_name, nation, role):
		if not ResourceLoader.exists(path):
			continue
		var scene = load(path)
		if scene is PackedScene:
			if path.begins_with(GENERATED_DIR):
				return prepare_generated(scene.instantiate())
			var fitted = fit_model(scene.instantiate(), role, path)
			var data = UnitCatalog.get_data(unit_name) if UnitCatalog.has_type(unit_name) else {}
			fitted.rotation.y += deg_to_rad(float(data.get("model_turn", 0.0)))
			return fitted
	return null


const GENERATED_DIR = "res://Assets/Models/Units/"


# Blender-built models are already the right size and way round, with the
# same part names as the code models (Hull, Turret, Turret/Gun, Rotor, ...).
# Each unit gets its own copy of the materials so it can be dimmed and
# tinted on its own.
static func prepare_generated(model: Node3D) -> Node3D:
	var stack = [model]
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is MeshInstance3D and node.mesh != null:
			for i in node.mesh.get_surface_count():
				var source = node.mesh.surface_get_material(i)
				if source is StandardMaterial3D:
					var copy = source.duplicate()
					copy.set_meta("base_albedo", source.albedo_color)
					node.set_surface_override_material(i, copy)
		for child in node.get_children():
			stack.append(child)
	return model


# Scales a downloaded model to the size of the built-in ones and puts it on
# the ground. Models usually face +Z or -Z; set "model_turn": 180 in
# units.json (degrees) if one comes out backwards.
static func fit_model(model: Node3D, role: String, path: String) -> Node3D:
	var holder = Node3D.new()
	holder.name = "Imported"
	holder.add_child(model)
	var box = mesh_bounds(model, Transform3D())
	if box.size == Vector3.ZERO:
		return holder
	var target = { "infantry": 0.3, "rotary": 0.55, "fixed_wing": 0.6, "bomber": 0.7, "naval": 0.75 }.get(role, 0.52)
	var longest = max(box.size.x, box.size.z)
	var k = target / max(longest, 0.0001)
	model.scale *= k
	var center = box.get_center() * k
	model.position = Vector3(-center.x, -box.position.y * k, -center.z)
	# Long side along X: turn it so the length runs along Z.
	if box.size.x > box.size.z * 1.2:
		holder.rotation.y = PI / 2.0
	holder.set_meta("source", path)
	return holder


static func mesh_bounds(node: Node, xform: Transform3D) -> AABB:
	var result = AABB()
	var first = true
	var stack = [[node, xform]]
	while not stack.is_empty():
		var item = stack.pop_back()
		var n = item[0]
		var t = item[1]
		if n is Node3D:
			t = t * n.transform
		if n is MeshInstance3D and n.mesh != null:
			var box = t * n.mesh.get_aabb()
			result = box if first else result.merge(box)
			first = false
		for child in n.get_children():
			stack.append([child, t])
	return result


static func camo(base: Color, nation_color: Color, amount := 0.28) -> Color:
	return base.lerp(nation_color, amount)


static func build_role_mesh(role: String, nation_color: Color) -> Mesh:
	var st = Kit.begin()
	var I = Transform3D()
	var tracks = DARK
	match role:
		"armor":
			var hull = camo(OLIVE, nation_color)
			Kit.box(st, I, Vector3(-0.145, 0.05, 0), Vector3(0.075, 0.09, 0.52), tracks)
			Kit.box(st, I, Vector3(0.145, 0.05, 0), Vector3(0.075, 0.09, 0.52), tracks)
			Kit.box(st, I, Vector3(0, 0.085, 0.01), Vector3(0.24, 0.08, 0.5), hull, 0.08, 0.02)
			Kit.box(st, I, Vector3(0, 0.155, 0.04), Vector3(0.19, 0.07, 0.22), hull.lightened(0.04), 0.18)
			Kit.box(st, I, Vector3(0, 0.196, 0.06), Vector3(0.1, 0.012, 0.08), nation_color)
			Kit.cylinder(st, I, Vector3(0, 0.16, -0.07), 0.016, 0.3, hull.darkened(0.2))
			Kit.cylinder(st, I, Vector3(0, 0.16, -0.33), 0.024, 0.04, hull.darkened(0.3))
		"ifv":
			var hull = camo(OLIVE, nation_color)
			Kit.box(st, I, Vector3(-0.135, 0.05, 0), Vector3(0.07, 0.09, 0.48), tracks)
			Kit.box(st, I, Vector3(0.135, 0.05, 0), Vector3(0.07, 0.09, 0.48), tracks)
			Kit.box(st, I, Vector3(0, 0.105, 0.0), Vector3(0.22, 0.13, 0.46), hull, 0.06, 0.03)
			Kit.box(st, I, Vector3(0, 0.2, -0.02), Vector3(0.11, 0.06, 0.12), hull.lightened(0.05), 0.2)
			Kit.box(st, I, Vector3(0, 0.172, 0.14), Vector3(0.12, 0.01, 0.1), nation_color)
			Kit.cylinder(st, I, Vector3(0, 0.205, -0.07), 0.01, 0.17, hull.darkened(0.25))
		"artillery":
			var hull = camo(OLIVE, nation_color)
			Kit.box(st, I, Vector3(-0.14, 0.05, 0), Vector3(0.07, 0.09, 0.5), tracks)
			Kit.box(st, I, Vector3(0.14, 0.05, 0), Vector3(0.07, 0.09, 0.5), tracks)
			Kit.box(st, I, Vector3(0, 0.09, 0), Vector3(0.23, 0.09, 0.5), hull, 0.05)
			Kit.box(st, I, Vector3(0, 0.18, 0.08), Vector3(0.21, 0.1, 0.26), hull.lightened(0.04), 0.1)
			Kit.box(st, I, Vector3(0, 0.232, 0.12), Vector3(0.1, 0.01, 0.1), nation_color)
			var gun = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(18)), Vector3(0, 0.19, -0.04))
			Kit.cylinder(st, gun, Vector3.ZERO, 0.02, 0.42, hull.darkened(0.25))
		"air_defense":
			var hull = camo(OLIVE, nation_color)
			Kit.box(st, I, Vector3(-0.135, 0.05, 0), Vector3(0.07, 0.09, 0.46), tracks)
			Kit.box(st, I, Vector3(0.135, 0.05, 0), Vector3(0.07, 0.09, 0.46), tracks)
			Kit.box(st, I, Vector3(0, 0.09, 0), Vector3(0.22, 0.09, 0.46), hull, 0.05)
			Kit.box(st, I, Vector3(0, 0.17, 0.02), Vector3(0.2, 0.08, 0.2), hull.lightened(0.05), 0.15)
			Kit.box(st, I, Vector3(0, 0.212, 0.03), Vector3(0.08, 0.01, 0.08), nation_color)
			for side in [-0.07, 0.07]:
				var gun = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(35)), Vector3(side, 0.18, -0.05))
				Kit.cylinder(st, gun, Vector3.ZERO, 0.011, 0.22, hull.darkened(0.3))
		"infantry":
			var cloth = camo(Color(0.36, 0.38, 0.27), nation_color, 0.22)
			var skin = Color(0.78, 0.62, 0.48)
			for p in [Vector3(-0.11, 0, 0.06), Vector3(0.11, 0, 0.08), Vector3(0, 0, -0.09)]:
				Kit.box(st, I, p + Vector3(-0.022, 0.045, 0), Vector3(0.03, 0.09, 0.035), cloth.darkened(0.25))
				Kit.box(st, I, p + Vector3(0.022, 0.045, 0), Vector3(0.03, 0.09, 0.035), cloth.darkened(0.25))
				Kit.box(st, I, p + Vector3(0, 0.125, 0), Vector3(0.08, 0.08, 0.05), cloth, 0.1)
				Kit.box(st, I, p + Vector3(0, 0.125, 0.035), Vector3(0.06, 0.06, 0.025), nation_color.darkened(0.2))
				Kit.sphere(st, I, p + Vector3(0, 0.188, 0), 0.026, skin, 3, 6)
				Kit.sphere(st, I, p + Vector3(0, 0.198, 0), 0.03, cloth.darkened(0.1), 2, 6)
				Kit.box(st, I, p + Vector3(0.04, 0.12, -0.04), Vector3(0.012, 0.012, 0.13), DARK)
		"rotary":
			var skin = camo(AIR_GREY.darkened(0.25), nation_color, 0.2)
			Kit.cylinder(st, I, Vector3(0, 0, 0.1), 0.06, 0.24, skin, 8, false, 0.045)
			Kit.sphere(st, I, Vector3(0, 0, -0.14), 0.05, Color(0.2, 0.28, 0.33), 3, 8)
			Kit.cylinder(st, I, Vector3(0, 0.01, 0.34), 0.018, 0.25, skin.darkened(0.1), 6, false, 0.03)
			Kit.box(st, I, Vector3(0, 0.05, 0.33), Vector3(0.012, 0.08, 0.05), skin)
			Kit.box(st, I, Vector3(0, -0.01, 0.0), Vector3(0.24, 0.015, 0.06), skin.darkened(0.15))
			Kit.box(st, I, Vector3(0, 0.07, 0.02), Vector3(0.05, 0.03, 0.1), nation_color)
			Kit.cylinder(st, I, Vector3(0, 0.06, 0.02), 0.01, 0.06, DARK, 6, true)
		"fixed_wing":
			var skin = camo(AIR_GREY, nation_color, 0.18)
			Kit.cylinder(st, I, Vector3(0, 0, 0.26), 0.04, 0.42, skin, 8, false, 0.035)
			Kit.cylinder(st, I, Vector3(0, 0, -0.16), 0.035, 0.12, skin.darkened(0.1), 8, false, 0.0)
			Kit.box(st, I, Vector3(0, 0.03, -0.09), Vector3(0.04, 0.03, 0.08), Color(0.2, 0.3, 0.38), 0.3)
			# Delta wings (flat triangles, both sides).
			for sx in [-1.0, 1.0]:
				var a = Vector3(0.03 * sx, 0, -0.04)
				var b = Vector3(0.27 * sx, 0, 0.2)
				var c = Vector3(0.03 * sx, 0, 0.22)
				# Both windings, so the wing shows from above and below.
				Kit.tri(st, I, a, b, c, skin.darkened(0.05))
				Kit.tri(st, I, a, c, b, skin.darkened(0.05))
				Kit.box(st, I, Vector3(0.05 * sx, 0.07, 0.22), Vector3(0.01, 0.1, 0.07), skin, 0.3)
			Kit.box(st, I, Vector3(0, 0.005, 0.1), Vector3(0.06, 0.01, 0.06), nation_color)
		"bomber":
			var skin = camo(AIR_GREY.darkened(0.2), nation_color, 0.15)
			Kit.cylinder(st, I, Vector3(0, 0, 0.32), 0.05, 0.56, skin, 8, false, 0.045)
			Kit.cylinder(st, I, Vector3(0, 0, -0.24), 0.045, 0.12, skin.darkened(0.1), 8, false, 0.0)
			Kit.box(st, I, Vector3(0, 0.035, -0.17), Vector3(0.05, 0.03, 0.07), Color(0.2, 0.3, 0.38), 0.3)
			# Long swept wings, both windings so they show from above and below.
			for sx in [-1.0, 1.0]:
				var a = Vector3(0.04 * sx, 0, -0.06)
				var b = Vector3(0.42 * sx, 0, 0.16)
				var c = Vector3(0.40 * sx, 0, 0.22)
				var d = Vector3(0.04 * sx, 0, 0.12)
				Kit.tri(st, I, a, b, c, skin.darkened(0.05))
				Kit.tri(st, I, a, c, b, skin.darkened(0.05))
				Kit.tri(st, I, a, c, d, skin.darkened(0.05))
				Kit.tri(st, I, a, d, c, skin.darkened(0.05))
				Kit.cylinder(st, I, Vector3(0.2 * sx, -0.03, 0.12), 0.018, 0.1, DARK, 6)
			Kit.box(st, I, Vector3(0, 0.08, 0.29), Vector3(0.012, 0.13, 0.08), skin, 0.3)
			Kit.box(st, I, Vector3(0, 0.01, 0.3), Vector3(0.2, 0.01, 0.05), skin)
			Kit.box(st, I, Vector3(0, 0.051, 0.05), Vector3(0.05, 0.005, 0.1), nation_color)
		"naval":
			var hull_color = camo(NAVY_GREY, nation_color, 0.15)
			var hull = Transform3D()
			Kit.box(st, hull, Vector3(0, 0.04, 0.06), Vector3(0.17, 0.08, 0.5), hull_color, 0.0)
			# Pointed bow.
			var l = Vector3(-0.085, 0.0, -0.19)
			var r = Vector3(0.085, 0.0, -0.19)
			var lt = Vector3(-0.085, 0.08, -0.19)
			var rt = Vector3(0.085, 0.08, -0.19)
			var tip = Vector3(0, 0.08, -0.38)
			var tip_low = Vector3(0, 0.0, -0.33)
			Kit.tri(st, I, lt, rt, tip, hull_color.lightened(0.08))
			Kit.quad(st, I, r, rt, tip, tip_low, hull_color.darkened(0.1))
			Kit.quad(st, I, l, tip_low, tip, lt, hull_color.darkened(0.1))
			Kit.box(st, I, Vector3(0, 0.12, 0.08), Vector3(0.11, 0.08, 0.18), hull_color.lightened(0.1), 0.1)
			Kit.box(st, I, Vector3(0, 0.18, 0.06), Vector3(0.07, 0.05, 0.08), hull_color.lightened(0.15), 0.15)
			Kit.cylinder(st, I, Vector3(0, 0.2, 0.06), 0.008, 0.14, DARK, 6, true)
			Kit.box(st, I, Vector3(0, 0.1, -0.14), Vector3(0.06, 0.04, 0.06), hull_color, 0.2)
			Kit.cylinder(st, I, Vector3(0, 0.105, -0.17), 0.008, 0.1, DARK)
			Kit.box(st, I, Vector3(0, 0.33, 0.06), Vector3(0.002, 0.04, 0.06), nation_color)
			Kit.box(st, I, Vector3(0, 0.081, 0.24), Vector3(0.1, 0.002, 0.08), nation_color)
		_:
			Kit.box(st, I, Vector3(0, 0.08, 0), Vector3(0.3, 0.16, 0.4), camo(OLIVE, nation_color))
	return st.commit()


static func make_rotor_disc(radius: float) -> MeshInstance3D:
	var disc = MeshInstance3D.new()
	disc.name = "Blur"
	var mesh = CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 0.002
	mesh.radial_segments = 32
	mesh.rings = 1
	disc.mesh = mesh
	var m = StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.1, 0.1, 0.1, 0.18)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	disc.material_override = m
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return disc


const WAKE_SHADER = """
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never;
uniform float strength = 0.4;
uniform float time = 0.0;
void fragment() {
	// UV.y: 0 at the stern, 1 far behind. UV.x across.
	float along = UV.y;
	float across = abs(UV.x - 0.5) * 2.0;
	float spread = 0.25 + along * 0.75;
	float edge = smoothstep(spread, spread - 0.25, across) * smoothstep(spread - 0.6, spread - 0.25, across);
	float center = smoothstep(0.35, 0.0, across) * (1.0 - along);
	float ripple = 0.6 + 0.4 * sin(along * 40.0 - time * 6.0 + across * 8.0);
	float a = (edge * 0.8 + center * 0.6) * (1.0 - along) * ripple * strength;
	ALBEDO = vec3(0.95, 0.97, 1.0);
	ALPHA = clamp(a, 0.0, 0.85);
}
"""
static var _wake_shader: Shader


static func make_wake() -> MeshInstance3D:
	if _wake_shader == null:
		_wake_shader = Shader.new()
		_wake_shader.code = WAKE_SHADER
	var wake = MeshInstance3D.new()
	var quad = PlaneMesh.new()
	quad.size = Vector2(0.4, 0.7)
	wake.mesh = quad
	wake.position = Vector3(0, 0.01, 0.55)
	var m = ShaderMaterial.new()
	m.shader = _wake_shader
	wake.material_override = m
	wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return wake


static func make_sandbags() -> MeshInstance3D:
	var st = Kit.begin()
	var bag = Color(0.62, 0.55, 0.38)
	for i in 12:
		var angle = TAU * i / 12.0
		var xf = Transform3D(Basis(Vector3.UP, -angle), Vector3(cos(angle), 0, sin(angle)) * 0.34)
		Kit.box(st, xf, Vector3(0, 0.03, 0), Vector3(0.04, 0.05, 0.16), bag.darkened(0.05 * (i % 2)), 0.25)
	var mesh_instance = MeshInstance3D.new()
	mesh_instance.mesh = st.commit()
	mesh_instance.material_override = Kit.vertex_color_material()
	return mesh_instance
