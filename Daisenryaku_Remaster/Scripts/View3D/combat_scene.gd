extends CanvasLayer

# Battle close-up: a short cinematic of an exchange of fire, shown in a
# framed panel over the map after each attack. It is played on a diorama of
# the real map around the two units (their hexes and the ring around them),
# with the attacker's formation on the left and the defender's on the
# right. Each formation shows one model per sub-unit still alive, so losses
# are visible as models are knocked out and left burning.
#
# Click, Space or Esc skips it. WorldMap creates one of these and calls
# play(info) with the dictionary from attack_unit(). `finished` is emitted
# when the panel has closed.

signal finished

const UnitModels = preload("res://Scripts/View3D/unit_models.gd")
const BOARD_SCRIPT = preload("res://Scripts/View3D/board_3d.gd")
const FX_SCRIPT = preload("res://Scripts/View3D/combat_fx.gd")
const PropertyModels = preload("res://Scripts/View3D/property_models.gd")

const VIEW_SIZE = Vector2i(880, 340)
const MAX_MODELS = 5
const HEX_REACH = 2.3          # hexes shown around each side, in hex widths
const MODEL_SCALE = 0.62       # unit models relative to their size on the map

var playing = false
var _skip = false

var frame: PanelContainer
var viewport: SubViewport
var stage: Node3D
var effects                    # same as fx (kept for older callers)
var fx
var board
var arena: Node3D              # attacker at -X, defender at +X
var camera: Camera3D
var left_cell = Vector2i.ZERO
var right_cell = Vector2i.ZERO
var half_gap = 0.5
var left_plate: Dictionary
var right_plate: Dictionary
var weapon_label: Label
var damage_label: Label


func _ready():
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	build_frame()
	frame.visible = false


# ------------------------------------------------------------
# Frame and nameplates (2D)
# ------------------------------------------------------------

func build_frame():
	frame = PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UIStyle.box(UIStyle.BG, UIStyle.ACCENT, 2, 4, 6, 6))
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	frame.gui_input.connect(_on_frame_input)
	add_child(frame)

	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	frame.add_child(column)

	# Header strip: "ENGAGEMENT" + the weapon in use.
	var header = HBoxContainer.new()
	column.add_child(header)
	var tag = UIStyle.label("ENGAGEMENT", 13, UIStyle.ACCENT)
	header.add_child(tag)
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	weapon_label = UIStyle.label("", 13, UIStyle.TEXT)
	header.add_child(weapon_label)

	var holder = SubViewportContainer.new()
	holder.custom_minimum_size = Vector2(VIEW_SIZE)
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(holder)

	viewport = SubViewport.new()
	viewport.size = VIEW_SIZE
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	holder.add_child(viewport)

	# Nameplates sit over the 3D view, one per side.
	var overlay = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(overlay)
	left_plate = make_plate(overlay, false)
	right_plate = make_plate(overlay, true)

	damage_label = UIStyle.label("", 30, Color(1, 0.85, 0.4))
	damage_label.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	damage_label.add_theme_constant_override("outline_size", 6)
	damage_label.visible = false
	overlay.add_child(damage_label)


func make_plate(parent: Control, right_side: bool) -> Dictionary:
	var box = PanelContainer.new()
	box.add_theme_stylebox_override("panel", UIStyle.box(Color(0.04, 0.06, 0.08, 0.82), UIStyle.BORDER, 1, 3, 8, 5))
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size = Vector2(230, 0)
	box.position = Vector2(VIEW_SIZE.x - 240 if right_side else 10, 8)
	parent.add_child(box)

	var rows = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	box.add_child(rows)

	var top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	rows.add_child(top)
	var flag = TextureRect.new()
	flag.custom_minimum_size = Vector2(24, 16)
	flag.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flag.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	top.add_child(flag)
	var name_label = UIStyle.label("", 14, UIStyle.TEXT)
	name_label.clip_text = true
	name_label.custom_minimum_size.x = 190
	top.add_child(name_label)

	var bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(214, 10)
	bar.show_percentage = false
	bar.add_theme_stylebox_override("background", UIStyle.box(Color(0.1, 0.1, 0.1), Color(0.3, 0.3, 0.3), 1, 2))
	var fill = UIStyle.box(Color(0.4, 0.85, 0.4), Color(0, 0, 0, 0), 0, 2)
	bar.add_theme_stylebox_override("fill", fill)
	rows.add_child(bar)

	var hp_label = UIStyle.label("", 12, UIStyle.TEXT_DIM)
	rows.add_child(hp_label)
	return { "box": box, "flag": flag, "name": name_label, "bar": bar, "fill": fill, "hp": hp_label }


func set_plate(plate: Dictionary, unit_name: String, nation: String, hp: float, max_hp: int, role_text: String):
	plate["flag"].texture = Nations.get_flag(nation)
	plate["name"].text = unit_name
	plate["bar"].max_value = max_hp
	set_plate_hp(plate, hp, max_hp, role_text)


func set_plate_hp(plate: Dictionary, hp: float, max_hp: int, role_text := ""):
	plate["bar"].value = hp
	var ratio = hp / max(1.0, float(max_hp))
	plate["fill"].bg_color = Color(0.4, 0.85, 0.4) if ratio > 0.5 else (Color(0.95, 0.75, 0.25) if ratio > 0.25 else Color(0.95, 0.35, 0.25))
	var text = "HP " + str(int(round(hp))) + " / " + str(max_hp)
	if role_text != "":
		plate["role_text"] = role_text
	if plate.has("role_text"):
		text += "   " + plate["role_text"]
	plate["hp"].text = text


# ------------------------------------------------------------
# Stage: a diorama of the real map around the fight
# ------------------------------------------------------------
#
# The two hexes in the fight and the hexes around them are copied from the
# map into a small tilemap and built by Board3D itself, so the ground,
# trees, rivers, bridges, towns and battle scars look exactly like the map.
# The view is turned so the attacker is on the left and the defender on the
# right. When the two are not next to each other (artillery, missiles) the
# attacker's surroundings are moved up next to the defender's.

class MiniWorld:
	var tilemap: TileMapLayer
	var properties = {}
	var fog = null
	var names = {}
	var battle_marks = {}
	var camera = null
	func get_terrain_name(cell):
		return names.get(cell, "Plain")


func build_stage(info: Dictionary):
	if stage != null:
		stage.queue_free()
	stage = Node3D.new()
	viewport.add_child(stage)

	var area = gather_area(info)
	var mini = MiniWorld.new()
	mini.tilemap = area["tilemap"]
	mini.names = area["names"]
	mini.battle_marks = area["marks"]
	for cell in area["props"]:
		mini.properties[cell] = true      # keeps bushes off town hexes
	stage.add_child(area["tilemap"])

	board = BOARD_SCRIPT.new()
	board.island_mode = true
	stage.add_child(board)
	board.set_process(false)       # nothing to mirror: the diorama is static
	board.setup(mini)
	if board.cursor != null:
		board.cursor.visible = false

	left_cell = area["left"]
	right_cell = area["right"]
	var a3 = board.cell_center_flat(left_cell)
	var d3 = board.cell_center_flat(right_cell)
	var dir = d3 - a3
	half_gap = dir.length() / 2.0
	dir = dir.normalized()
	arena = Node3D.new()
	arena.name = "Arena"
	arena.position = (a3 + d3) / 2.0
	arena.basis = Basis(Vector3.UP, atan2(-dir.z, dir.x))
	stage.add_child(arena)
	style_environment(info)

	# Towns, factories, ports and airfields on the shown hexes.
	for cell in area["props"]:
		var prop = area["props"][cell]
		var view = PropertyModels.create_view(prop, board)
		board.add_child(view)
		view.position = board.cell_center(cell)
		if cell == left_cell or cell == right_cell:
			# Pulled back and smaller so the units stand in front of it.
			view.scale = Vector3.ONE * 0.72
			view.position += arena.basis * Vector3(0, 0, -0.2)
		PropertyModels.update_view(view, prop, board)

	fx = FX_SCRIPT.new()
	fx.name = "CombatFX"
	arena.add_child(fx)
	effects = fx

	camera = Camera3D.new()
	camera.fov = 34.0
	camera.near = 0.02
	var attributes = CameraAttributesPractical.new()
	attributes.dof_blur_far_enabled = true
	attributes.dof_blur_far_distance = 3.2
	attributes.dof_blur_far_transition = 3.0
	attributes.dof_blur_amount = 0.06
	camera.attributes = attributes
	arena.add_child(camera)
	camera.current = true
	set_cam(Vector3(0, 1.7, 2.9), Vector3(0, 0.05, -0.1))


# Picks the map cells to show. Returns the tilemap, terrain names,
# properties and battle marks keyed by the diorama's own cells, plus the
# attacker's (left) and defender's (right) cells.
func gather_area(info: Dictionary) -> Dictionary:
	var world = get_parent()
	var real_map: TileMapLayer = world.get("tilemap") if world != null else null
	var attacker = info.get("attacker")
	var defender = info.get("defender")
	if real_map == null or not is_instance_valid(attacker) or not is_instance_valid(defender):
		return made_up_area(info)
	var real_a: Vector2i = attacker.hex_position
	var real_d: Vector2i = defender.hex_position

	# Where the attacker stands in the diorama: its own hex when it is next
	# to the defender, otherwise the defender's neighbour facing it.
	var near_a = real_a
	var pos_a = real_map.map_to_local(real_a)
	if not real_map.get_surrounding_cells(real_d).has(real_a):
		var best = INF
		for n in real_map.get_surrounding_cells(real_d):
			var d = real_map.map_to_local(n).distance_to(pos_a)
			if d < best:
				best = d
				near_a = n
	var shift = pos_a - real_map.map_to_local(near_a)
	var pos_near = real_map.map_to_local(near_a)
	var pos_d = real_map.map_to_local(real_d)
	var hex_px = float(real_map.tile_set.tile_size.x)

	var tilemap = TileMapLayer.new()
	tilemap.tile_set = real_map.tile_set
	tilemap.visible = false
	var names = {}
	var props = {}
	var marks = {}
	var real_props = world.get("properties")
	var real_marks = world.get("battle_marks")
	var reach = int(ceil(HEX_REACH)) + 1
	var lo = Vector2i(min(near_a.x, real_d.x) - reach, min(near_a.y, real_d.y) - reach)
	var hi = Vector2i(max(near_a.x, real_d.x) + reach, max(near_a.y, real_d.y) + reach)
	for x in range(lo.x, hi.x + 1):
		for y in range(lo.y, hi.y + 1):
			var cell = Vector2i(x, y)
			var p = real_map.map_to_local(cell)
			var to_d = p.distance_to(pos_d) / hex_px
			var to_a = p.distance_to(pos_near) / hex_px
			if min(to_d, to_a) > HEX_REACH:
				continue
			var real = cell if to_d <= to_a else real_map.local_to_map(p + shift)
			var source = real_map.get_cell_source_id(real)
			if source < 0:
				continue
			tilemap.set_cell(cell, source, real_map.get_cell_atlas_coords(real), real_map.get_cell_alternative_tile(real))
			names[cell] = world.get_terrain_name(real)
			if typeof(real_props) == TYPE_DICTIONARY and real_props.has(real):
				props[cell] = real_props[real]
			if typeof(real_marks) == TYPE_DICTIONARY and real_marks.has(real) and cell != near_a and cell != real_d:
				marks[cell] = real_marks[real]
	return { "tilemap": tilemap, "names": names, "props": props, "marks": marks, "left": near_a, "right": real_d }


# No map to copy (tests, or a unit already gone): the two terrains from the
# combat info, with fields and woods around them.
func made_up_area(info: Dictionary) -> Dictionary:
	var tile_set = TileSet.new()
	tile_set.tile_shape = TileSet.TILE_SHAPE_HEXAGON
	tile_set.tile_layout = TileSet.TILE_LAYOUT_STACKED
	tile_set.tile_offset_axis = TileSet.TILE_OFFSET_AXIS_HORIZONTAL
	tile_set.tile_size = Vector2i(64, 64)
	var source = TileSetAtlasSource.new()
	var image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	source.texture = ImageTexture.create_from_image(image)
	source.texture_region_size = Vector2i(64, 64)
	source.create_tile(Vector2i.ZERO)
	tile_set.add_source(source, 0)
	var tilemap = TileMapLayer.new()
	tilemap.tile_set = tile_set
	tilemap.visible = false
	var left = Vector2i(3, 4)
	var right = Vector2i(4, 4)
	var a_terrain = info.get("attacker_terrain", "Plain")
	var d_terrain = info.get("defender_terrain", "Plain")
	var surroundings = info.get("surroundings", [])
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(a_terrain + d_terrain)
	var names = {}
	var pos_a = tilemap.map_to_local(left)
	var pos_d = tilemap.map_to_local(right)
	for x in 9:
		for y in 9:
			var cell = Vector2i(x, y)
			var p = tilemap.map_to_local(cell)
			var to_a = p.distance_to(pos_a) / 64.0
			var to_d = p.distance_to(pos_d) / 64.0
			if min(to_a, to_d) > HEX_REACH:
				continue
			tilemap.set_cell(cell, 0, Vector2i.ZERO)
			if cell == left:
				names[cell] = a_terrain
			elif cell == right:
				names[cell] = d_terrain
			elif not surroundings.is_empty():
				names[cell] = surroundings[rng.randi() % surroundings.size()]
			else:
				var r = rng.randf()
				names[cell] = "Forest" if r < 0.2 else ("Grove" if r < 0.35 else ("Hill" if r < 0.45 else "Plain"))
	return { "tilemap": tilemap, "names": names, "props": {}, "marks": {}, "left": left, "right": right }


# Stronger glow for flashes and fire; the map's current weather.
func style_environment(info: Dictionary):
	var env: Environment = board.weather_env
	if env != null:
		env.glow_intensity = 0.45
		env.glow_bloom = 0.06
		env.glow_hdr_threshold = 1.0
		env.fog_density = 0.03
		env.fog_aerial_perspective = 0.5
	var weather = str(info.get("weather", ""))
	var world = get_parent()
	if weather == "" and world != null and world.get("board") != null:
		weather = str(world.board.get("weather_kind"))
	if weather != "" and weather != "clear" and weather != "<null>" and board.has_method("set_weather"):
		board.set_weather(weather)
		if env != null:
			env.fog_density = max(env.fog_density * 3.0, 0.03)
		if board.weather_fx != null:
			board.weather_fx.top_level = true
			board.weather_fx.global_position = arena.global_position + Vector3(0, 1.6, 0)


# Ground height under a point given in arena space.
func ground_at(local_point: Vector3) -> float:
	var p = arena.transform * Vector3(local_point.x, 0, local_point.z)
	var cell = board.cell_from_3d(p)
	if not board.cell_height.has(cell):
		return 0.0
	var look = board.look_for(cell)
	if look.get("water", false):
		return 0.0 if look.get("bridge", false) else BOARD_SCRIPT.WATER_LEVEL
	var c = board.cell_center_flat(cell)
	return board.surface_height(cell, look, Vector2(p.x - c.x, p.z - c.z))


# One model per sub-unit still alive (ships: up to MAX_MODELS by HP).
func model_count(hp: int, max_hp: int, subs := 0) -> int:
	if hp <= 0:
		return 0
	var top = subs if subs > 0 else MAX_MODELS
	return clampi(int(ceil(float(hp) / float(max_hp) * top - 0.001)), 1, top)


# Spots inside a hex: x is toward the enemy, y across. All within 0.38 of
# the centre so models stay on their own hex.
func formation_slots(count: int) -> Array:
	var slots = [Vector2(0.15, 0.08), Vector2(-0.03, -0.22), Vector2(-0.05, 0.3), Vector2(-0.24, 0.03), Vector2(0.14, -0.34)]
	var extra = [Vector2(-0.24, 0.3), Vector2(-0.24, -0.27), Vector2(0.24, 0.3), Vector2(0.33, -0.08), Vector2(-0.37, -0.08)]
	for v in extra:
		if slots.size() >= count:
			break
		slots.append(v)
	return slots


# Puts `count` models of a unit on its hex, facing the other side.
func place_formation(unit_name: String, nation: String, role: String, count: int, left_side: bool) -> Array:
	var models = []
	var toward = 1.0 if left_side else -1.0
	var center_x = -half_gap if left_side else half_gap
	var slots = formation_slots(count)
	var air = UnitModels.HOVER.get(role, 0.0)
	var spec = { "unit_name": unit_name, "nation": nation }
	var size = MODEL_SCALE * (1.0 if count <= 5 else 0.82) * (1.15 if role == "infantry" else 1.0)
	if role == "naval":
		size *= 0.8
	for i in count:
		var model = UnitModels.make_model(spec, role)
		var slot = slots[i]
		var holder = Node3D.new()
		var pos = Vector3(center_x + slot.x * toward, 0, slot.y)
		pos.y = ground_at(pos)
		if air > 0:
			# Low enough that the camera keeps air and ground in one shot.
			pos.y += 0.16 + air * 0.2 + 0.02 * i
		holder.position = pos
		holder.set_meta("base_y", pos.y)
		holder.rotation.y = (-PI / 2.0 if left_side else PI / 2.0) + randf_range(-0.12, 0.12)
		model.scale *= size
		holder.add_child(model)
		arena.add_child(holder)
		holder.set_meta("air", air > 0)
		holder.set_meta("size", size)
		models.append(holder)
	clear_scatter_around(models)
	if left_side:
		left_center = formation_center(models)
	else:
		right_center = formation_center(models)
	return models


func formation_center(models: Array) -> Vector3:
	if models.is_empty():
		return Vector3.ZERO
	var c = Vector3.ZERO
	for holder in models:
		c += holder.position
	return c / models.size()


# Hides scatter between the camera spots and the fight, so no shot starts
# inside a tree.
func clear_camera_paths():
	var spots = []
	for shot in [wide_shot(), behind_shot(true), behind_shot(false), target_shot(true), target_shot(false)]:
		for k in 10:
			var p = shot[0].lerp(shot[1], k * 0.1)
			spots.append(arena.transform * Vector3(p.x, 0, p.z))
	for child in board.get_children():
		if not child is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = child.multimesh
		for i in mm.instance_count:
			var xf = mm.get_instance_transform(i)
			for s in spots:
				if Vector2(xf.origin.x - s.x, xf.origin.z - s.z).length() < 0.3:
					mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.0001), xf.origin))
					break


# Hides trees, rocks and bushes that would poke through the models.
func clear_scatter_around(models: Array):
	var spots = []
	for holder in models:
		# Aircraft fly low in the close-up, so clear under them too.
		spots.append(arena.transform * holder.position)
	if spots.is_empty():
		return
	for child in board.get_children():
		if not child is MultiMeshInstance3D:
			continue
		var mm: MultiMesh = child.multimesh
		for i in mm.instance_count:
			var xf = mm.get_instance_transform(i)
			for s in spots:
				if Vector2(xf.origin.x - s.x, xf.origin.z - s.z).length() < 0.18:
					mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * 0.0001), xf.origin))
					break


# The muzzle of a model: the tip of its gun when it has one.
func gun_point(holder: Node3D, left_side: bool) -> Vector3:
	var size = float(holder.get_meta("size", MODEL_SCALE))
	var gun = find_named(holder, "Gun")
	if gun != null:
		var tip = gun_tip(gun)
		if tip != null:
			return arena.to_local(tip)
	return holder.position + Vector3((0.32 if left_side else -0.32) * size, 0.12 * size, 0)


func gun_tip(gun: Node3D):
	var best = null
	for child in gun.get_children():
		if child is MeshInstance3D and child.mesh != null:
			var aabb: AABB = child.mesh.get_aabb()
			# Models point down -Z; the muzzle is the far end.
			var local = child.transform * Vector3(aabb.get_center().x, aabb.get_center().y, aabb.position.z)
			if best == null or local.z < best.z:
				best = local
	return gun.global_transform * best if best != null else null


static func find_named(node: Node, wanted: String) -> Node3D:
	for child in node.get_children():
		if child.name == wanted and child is Node3D:
			return child
		var hit = find_named(child, wanted)
		if hit != null:
			return hit
	return null


func hit_point(holder: Node3D) -> Vector3:
	var size = float(holder.get_meta("size", MODEL_SCALE))
	return holder.position + Vector3(0, 0.07 * size / MODEL_SCALE, 0)


# ------------------------------------------------------------
# Camera
# ------------------------------------------------------------

var cam_pos = Vector3.ZERO
var cam_look = Vector3.ZERO
var cam_tween: Tween


func set_cam(pos: Vector3, look: Vector3):
	if cam_tween != null:
		cam_tween.kill()
	cam_pos = pos
	cam_look = look
	apply_cam()


func move_cam(pos: Vector3, look: Vector3, time: float):
	if cam_tween != null:
		cam_tween.kill()
	var from_pos = cam_pos
	var from_look = cam_look
	cam_tween = create_tween()
	cam_tween.tween_method(func(t):
		cam_pos = from_pos.lerp(pos, t)
		cam_look = from_look.lerp(look, t), 0.0, 1.0, time).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func apply_cam():
	if camera == null or not is_instance_valid(camera):
		return
	var jolt = Vector3.ZERO
	if fx != null and fx.shake > 0.0:
		jolt = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * fx.shake
	camera.position = cam_pos + jolt
	camera.look_at(arena.to_global(cam_look + jolt * 0.5), Vector3.UP)


func _process(_delta):
	if playing:
		apply_cam()
		bob_aircraft()


# Aircraft drift gently up and down while they hover.
func bob_aircraft():
	if arena == null:
		return
	var t = Time.get_ticks_msec() / 1000.0
	var i = 0
	for holder in arena.get_children():
		i += 1
		if holder.has_meta("base_y") and holder.get_meta("air", false) and not holder.has_meta("down"):
			holder.position.y = holder.get_meta("base_y") + sin(t * 1.6 + i * 1.3) * 0.008
			holder.rotation.z = sin(t * 1.1 + i) * 0.04


# Shots, in arena space (attacker at -X, defender at +X, camera on +Z).
# They follow the two formations, so aircraft stay in frame with the
# ground units they fight.
var left_center = Vector3(-0.5, 0, 0)
var right_center = Vector3(0.5, 0, 0)


func wide_shot() -> Array:
	var mid = (left_center + right_center) / 2.0
	var top = max(left_center.y, right_center.y)
	var look = Vector3(mid.x, mid.y * 0.8 + 0.02, -0.05)
	return [Vector3(mid.x, 0.78 + top * 0.6, 1.55 + top * 0.9), look]


func behind_shot(left_side: bool) -> Array:
	var s = -1.0 if left_side else 1.0
	var src = left_center if left_side else right_center
	var dst = right_center if left_side else left_center
	var lift = max(src.y, dst.y)
	var pos = Vector3(src.x + s * 0.55, 0.36 + lift * 0.9, src.z + 0.62 + lift * 0.4)
	var look = src.lerp(dst, 0.62)
	look.y = (src.y + dst.y) * 0.45 + 0.04
	return [pos, look]


func target_shot(left_side_target: bool) -> Array:
	var s = -1.0 if left_side_target else 1.0
	var tc = left_center if left_side_target else right_center
	var other = right_center if left_side_target else left_center
	# When the shooter flies, back off and look a little up so it stays in shot.
	var lift = max(other.y, tc.y)
	var pos = Vector3(tc.x - s * (0.35 + lift * 0.4), 0.36 + tc.y * 0.7 + lift * 0.25, tc.z + 0.95 + lift * 0.6)
	var look = Vector3(tc.x - s * lift * 0.25, tc.y * 0.8 + 0.05 + lift * 0.2, tc.z - 0.02)
	return [pos, look]


# ------------------------------------------------------------
# Playback
# ------------------------------------------------------------

func play(info: Dictionary) -> void:
	playing = true
	_skip = false
	build_stage(info)

	var a_name = info.get("attacker_name", "Attacker")
	var d_name = info.get("defender_name", "Defender")
	var a_role = info.get("attacker_role", "armor")
	var d_role = info.get("defender_role", "armor")
	var a_max = int(info.get("attacker_max_hp", 10))
	var d_max = int(info.get("defender_max_hp", 10))
	var a_before = int(info.get("attacker_hp_before", a_max))
	var d_before = int(info.get("defender_hp_before", d_max))
	var a_after = int(info.get("attacker_hp_after", a_before))
	var d_after = int(info.get("defender_hp_after", d_before))
	var a_subs = int(info.get("attacker_subs", 0))
	var d_subs = int(info.get("defender_subs", 0))

	set_plate(left_plate, a_name, info.get("attacker_nation", ""), a_before, a_max, "ATTACKING")
	set_plate(right_plate, d_name, info.get("defender_nation", ""), d_before, d_max, "DEFENDING")
	weapon_label.text = str(info.get("weapon_name", ""))
	damage_label.visible = false

	var attackers = place_formation(a_name, info.get("attacker_nation", ""), a_role, model_count(a_before, a_max, a_subs), true)
	var defenders = place_formation(d_name, info.get("defender_nation", ""), d_role, model_count(d_before, d_max, d_subs), false)
	clear_camera_paths()

	show_frame()
	var wide = wide_shot()
	move_cam(wide[0], wide[1], 0.9)
	await pause(0.75)

	# Attacker fires: from behind its guns, then onto the target.
	var shot = behind_shot(true)
	move_cam(shot[0], shot[1], 0.45)
	await pause(0.4)
	await volley(attackers, defenders, true, a_role, info.get("weapon_name", ""))
	if int(info.get("area", 0)) > 0:
		await area_blast(defenders, info.get("splash", []).size())
	await count_down(right_plate, d_before, d_after, d_max, int(info.get("damage", 0)), false)
	knock_out(defenders, model_count(d_after, d_max, d_subs))
	await pause(0.3)

	# Counterattack.
	if int(info.get("counter", 0)) > 0 and d_after > 0:
		weapon_label.text = str(info.get("reply_name", "")) + "  (return fire)"
		shot = behind_shot(false)
		move_cam(shot[0], shot[1], 0.5)
		await pause(0.45)
		var alive = defenders.slice(0, model_count(d_after, d_max, d_subs))
		await volley(alive, attackers, false, d_role, info.get("reply_name", ""))
		await count_down(left_plate, a_before, a_after, a_max, int(info.get("counter", 0)), true)
		knock_out(attackers, model_count(a_after, a_max, a_subs))
		await pause(0.3)

	move_cam(wide[0] + Vector3(0, 0.1, 0.25), wide[1], 1.0)
	await pause(1.0)
	await hide_frame()
	playing = false
	finished.emit()


func pause(seconds: float) -> void:
	var left = seconds
	while left > 0.0 and not _skip:
		await get_tree().process_frame
		left -= get_process_delta_time()


# How a weapon looks when fired: kind of round, size of flash and blast,
# rounds per model, arc and time of flight.
static func weapon_style(role: String, weapon_name: String) -> Dictionary:
	var lower = weapon_name.to_lower()
	var has = func(words: Array) -> bool:
		for w in words:
			if lower.contains(w):
				return true
		return false
	if has.call(["torpedo", "depth charge", "asw"]):
		return { "kind": "torpedo", "flash": 0.0, "blast": 1.6, "rounds": 1, "arc": 0.0, "flight": 0.9 }
	if has.call(["bomb", "gbu", "jdam", "kab-", "spice", "load"]):
		return { "kind": "bomb", "flash": 0.0, "blast": 1.8, "rounds": 3, "arc": 0.0, "flight": 0.7 }
	if has.call(["rocket", "pods", "crv7", "mlrs", "grad", "salvo"]) and not has.call(["missile"]):
		return { "kind": "rockets", "flash": 0.6, "blast": 0.9, "rounds": 4, "arc": 0.25 if role in ["artillery"] else 0.06, "flight": 0.5 }
	if BOARD_SCRIPT.is_missile_name(weapon_name) or has.call(["aam", "ssm", "agm", "ballistic", "land attack"]):
		var lob = 0.8 if role in ["artillery", "naval"] and has.call(["ballistic", "cruise", "land attack", "atacms"]) else 0.05
		return { "kind": "missile", "flash": 0.6, "blast": 1.3, "rounds": 1, "arc": lob, "flight": 0.65 }
	if has.call(["rifle", "mg", "machine", "7.62", "5.56", "12.7", "14.5", "hmg", "small arms"]):
		return { "kind": "small", "flash": 0.28, "blast": 0.25, "rounds": 6, "arc": 0.0, "flight": 0.14 }
	if has.call(["autocannon", "aa gun", "chain", "gatling", "vulcan", "cannon", "gmg", "20mm", "23mm", "25mm", "30mm", "35mm", "40mm"]):
		return { "kind": "auto", "flash": 0.5, "blast": 0.55, "rounds": 4, "arc": 0.0, "flight": 0.16 }
	if role == "artillery" or has.call(["howitzer", "mortar", "he", "cluster", "shell"]):
		return { "kind": "shell", "flash": 1.6, "blast": 1.6, "rounds": 1, "arc": 0.9, "flight": 0.85 }
	if has.call(["naval gun", "gun"]) and role == "naval":
		return { "kind": "cannon", "flash": 1.3, "blast": 1.4, "rounds": 2, "arc": 0.08, "flight": 0.3 }
	match role:
		"infantry":
			return { "kind": "small", "flash": 0.28, "blast": 0.25, "rounds": 6, "arc": 0.0, "flight": 0.14 }
		"ifv", "air_defense", "rotary":
			return { "kind": "auto", "flash": 0.5, "blast": 0.55, "rounds": 4, "arc": 0.0, "flight": 0.16 }
		"fixed_wing", "bomber", "naval":
			return { "kind": "missile", "flash": 0.6, "blast": 1.3, "rounds": 1, "arc": 0.05, "flight": 0.6 }
	return { "kind": "cannon", "flash": 1.0, "blast": 1.0, "rounds": 1, "arc": 0.0, "flight": 0.18 }


func volley(shooters: Array, targets: Array, left_side: bool, role: String, weapon_name: String) -> void:
	if shooters.is_empty() or targets.is_empty() or _skip:
		return
	var style = weapon_style(role, weapon_name)
	var kind = style["kind"]
	var to_target = target_shot(not left_side)
	var heard = { "impact": false }       # one impact sound per volley
	for i in shooters.size():
		if _skip:
			return
		var shooter = shooters[i]
		var from = gun_point(shooter, left_side)
		var dir = Vector3(1.0 if left_side else -1.0, 0.0, 0.0)
		if kind == "cannon" or kind == "shell":
			recoil(shooter, left_side, style["flash"])
		if i < 2:
			SoundHook.weapon(self, kind, role)
		for r in style["rounds"]:
			if _skip:
				return
			var target = targets[(i + r) % targets.size()]
			var to = hit_point(target) + Vector3(randf_range(-0.05, 0.05), randf_range(-0.02, 0.04), randf_range(-0.06, 0.06))
			fire_round(kind, style, from, to, dir, target, heard)
			await pause(0.05 if kind in ["small", "auto"] else 0.12)
		# Cut to the target once the first rounds are on their way.
		if i == 0:
			move_cam(to_target[0], to_target[1], 0.35 if style["flight"] < 0.5 else 0.6)
		await pause(0.08)
	await pause(style["flight"] + 0.45)


func fire_round(kind: String, style: Dictionary, from: Vector3, to: Vector3, dir: Vector3, target: Node3D, heard := {}):
	var ground = ground_color_at(to)
	var wet = is_water_at(to)
	var blast = float(style["blast"])
	var hit = func():
		if fx == null:
			return
		fx.impact(to if target.get_meta("air", false) else Vector3(to.x, max(to.y - 0.04, ground_at(to)), to.z), blast, ground, wet)
		if not heard.get("impact", false):
			heard["impact"] = true
			SoundHook.impact(self, blast, wet)
	match kind:
		"small":
			fx.muzzle_flash(from, dir, style["flash"])
			fx.tracer(from, to, 0.0, style["flight"], hit, 0.012)
		"auto":
			fx.muzzle_flash(from, dir, style["flash"])
			fx.tracer(from, to, 0.0, style["flight"], hit, 0.018, Color(1.0, 0.62, 0.32))
		"cannon", "shell":
			var aim = (to - from).normalized()
			if kind == "shell":
				aim = (aim + Vector3(0, 0.8, 0)).normalized()
			fx.muzzle_flash(from, aim, style["flash"])
			fx.tracer(from, to, style["arc"], style["flight"], hit, 0.03)
		"rockets":
			var spread = Vector3(0, randf_range(-0.02, 0.02), randf_range(-0.03, 0.03))
			fx.missile(from + spread, to, style["arc"], style["flight"], hit)
		"missile":
			fx.missile(from, to, style["arc"], style["flight"], hit)
		"bomb":
			fx.tracer(from + Vector3(0, -0.02, 0), to, 0.0, style["flight"], hit, 0.02, Color(0.6, 0.6, 0.55))
		"torpedo":
			var timer = get_tree().create_timer(style["flight"])
			timer.timeout.connect(hit)


func ground_color_at(local_point: Vector3) -> Color:
	var p = arena.transform * local_point
	var look = board.look_for(board.cell_from_3d(p))
	var c: Color = look["color"]
	return Color(c.r * 0.9 + 0.08, c.g * 0.85 + 0.06, c.b * 0.8 + 0.05)


func is_water_at(local_point: Vector3) -> bool:
	var look = board.look_for(board.cell_from_3d(arena.transform * local_point))
	return look.get("water", false) and not look.get("bridge", false)


# Area weapons: the salvo saturates the whole hex, not just the vehicles,
# so a carpet of blasts walks across the defender's side.
func area_blast(targets: Array, caught: int) -> void:
	if targets.is_empty() or _skip:
		return
	var center = Vector3.ZERO
	for t in targets:
		center += t.position
	center /= targets.size()
	weapon_label.text += "  -  AREA STRIKE" + ("  (+" + str(caught) + " nearby hit)" if caught > 0 else "")
	var wide = wide_shot()
	move_cam(wide[0] * 1.1, wide[1], 0.4)
	for k in 12:
		if _skip:
			return
		var p = center + Vector3(randf_range(-0.6, 0.6), 0, randf_range(-0.45, 0.45))
		p.y = ground_at(p)
		fx.impact(p, 1.4 if k % 3 == 0 else 0.9, ground_color_at(p), is_water_at(p))
		await pause(0.07)
	await pause(0.3)


func recoil(holder: Node3D, left_side: bool, size := 1.0):
	var model = holder.get_child(0) if holder.get_child_count() > 0 else holder
	var start = model.position
	# Holder faces the enemy, so "back" is +Z in its own space.
	var back = start + Vector3(0, 0, 0.05 * clamp(size, 0.5, 1.6))
	var tween = create_tween()
	tween.tween_property(model, "position", back, 0.04)
	tween.tween_property(model, "position", start, 0.35).set_trans(Tween.TRANS_SINE)
	var gun = find_named(holder, "Gun")
	if gun != null:
		var g0 = gun.position
		var gt = create_tween()
		gt.tween_property(gun, "position", g0 + Vector3(0, 0, 0.06), 0.03)
		gt.tween_property(gun, "position", g0, 0.3)


func count_down(plate: Dictionary, from_hp: int, to_hp: int, max_hp: int, damage: int, left_side: bool) -> void:
	damage_label.text = "-" + str(damage)
	damage_label.visible = true
	damage_label.modulate.a = 1.0
	var x = 150.0 if left_side else VIEW_SIZE.x - 230.0
	damage_label.position = Vector2(x, VIEW_SIZE.y * 0.5)
	var tween = create_tween()
	tween.tween_property(damage_label, "position:y", VIEW_SIZE.y * 0.32, 0.7).set_ease(Tween.EASE_OUT)
	var steps = 18
	for i in steps + 1:
		if _skip:
			break
		set_plate_hp(plate, lerpf(from_hp, to_hp, float(i) / steps), max_hp)
		await pause(0.025)
	set_plate_hp(plate, to_hp, max_hp)
	var fade = create_tween()
	fade.tween_interval(0.35)
	fade.tween_property(damage_label, "modulate:a", 0.0, 0.3)


func knock_out(models: Array, survivors: int):
	if survivors < models.size():
		SoundHook.explosion(self)
	for i in range(survivors, models.size()):
		var holder = models[i]
		if not is_instance_valid(holder) or holder.has_meta("down"):
			continue
		holder.set_meta("down", true)
		var air = holder.get_meta("air", false)
		fx.impact(holder.position + Vector3(0, 0.03, 0), 1.5, ground_color_at(holder.position), is_water_at(holder.position))
		var ground_y = ground_at(holder.position)
		var tween = create_tween()
		tween.tween_property(holder, "rotation:z", randf_range(-0.35, 0.35), 0.3)
		tween.parallel().tween_property(holder, "position:y", (ground_y - 0.01) if air else holder.position.y - 0.01, 0.6 if air else 0.3)
		darken(holder)
		var turret = find_named(holder, "Turret")
		if turret != null:
			var tt = create_tween()
			tt.tween_property(turret, "rotation:y", turret.rotation.y + randf_range(-0.9, 0.9), 0.4)
		fx.burn(Vector3(holder.position.x, ground_y + 0.02, holder.position.z), 1.0)


func darken(node: Node):
	for child in node.get_children():
		if child is GeometryInstance3D and not child is Light3D:
			child.transparency = 0.0
			var m = StandardMaterial3D.new()
			m.albedo_color = Color(0.09, 0.08, 0.07)
			m.roughness = 1.0
			child.material_override = m
		darken(child)


func show_frame():
	var screen = get_viewport().get_visible_rect().size
	frame.visible = true
	frame.reset_size()
	var size = frame.get_combined_minimum_size()
	var target_y = screen.y - size.y - 120.0
	frame.position = Vector2((screen.x - size.x) / 2.0, screen.y + 10.0)
	frame.modulate.a = 0.0
	var tween = create_tween()
	tween.tween_property(frame, "position:y", target_y, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.parallel().tween_property(frame, "modulate:a", 1.0, 0.18)


func hide_frame() -> void:
	var tween = create_tween()
	tween.tween_property(frame, "modulate:a", 0.0, 0.18)
	await tween.finished
	frame.visible = false
	if stage != null:
		stage.queue_free()
		stage = null
		board = null
		arena = null
		camera = null
		fx = null
		effects = null


func skip():
	if playing:
		_skip = true


func _on_frame_input(event):
	if event is InputEventMouseButton and event.pressed:
		skip()
		get_viewport().set_input_as_handled()


func _unhandled_input(event):
	if not playing:
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_SPACE, KEY_ESCAPE, KEY_ENTER]:
		skip()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		skip()
		get_viewport().set_input_as_handled()


# Looks up the world's sound player (if any) for gunfire.
class SoundHook:
	static func weapon(node: Node, kind: String, role: String):
		var world = node.get_parent()
		if world == null:
			return
		if world.has_method("play_weapon"):
			world.play_weapon(kind, role)
		elif world.has_method("play_fire_role"):
			world.play_fire_role(role)

	static func impact(node: Node, blast: float, wet: bool):
		var world = node.get_parent()
		if world != null and world.has_method("play_impact"):
			world.play_impact(blast, wet)

	static func explosion(node: Node):
		var world = node.get_parent()
		if world != null and world.get("sound") != null and world.sound.has_method("play"):
			world.sound.play("explosion")
