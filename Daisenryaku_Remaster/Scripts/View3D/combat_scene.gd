extends CanvasLayer

# Battle close-up: a short side-on view of an exchange of fire, shown in a
# framed panel over the map after each attack. The attacker's formation is
# on the left, the defender's on the right. Each formation shows one model
# per 2 HP (up to 5), so losses are visible as models are knocked out.
#
# Click, Space or Esc skips it. WorldMap creates one of these and calls
# play(info) with the dictionary from attack_unit(). `finished` is emitted
# when the panel has closed.

signal finished

const UnitModels = preload("res://Scripts/View3D/unit_models.gd")
const EFFECTS_SCRIPT = preload("res://Scripts/View3D/effects_3d.gd")
const BOARD_SCRIPT = preload("res://Scripts/View3D/board_3d.gd")

const VIEW_SIZE = Vector2i(760, 300)
const MAX_MODELS = 5

var playing = false
var _skip = false

var frame: PanelContainer
var viewport: SubViewport
var stage: Node3D
var effects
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
# Stage (3D diorama)
# ------------------------------------------------------------

func build_stage(info: Dictionary):
	if stage != null:
		stage.queue_free()
	stage = Node3D.new()
	viewport.add_child(stage)

	var env = Environment.new()
	var sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.30, 0.44, 0.64)
	sky_material.sky_horizon_color = Color(0.72, 0.74, 0.76)
	sky_material.ground_horizon_color = Color(0.45, 0.46, 0.46)
	var sky = Sky.new()
	sky.sky_material = sky_material
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.70, 0.74)
	env.fog_density = 0.02
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.1
	var world_env = WorldEnvironment.new()
	world_env.environment = env
	stage.add_child(world_env)

	var sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, -30, 0)
	sun.light_energy = 1.15
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 20.0
	stage.add_child(sun)

	# Ground: the attacker's terrain on the left, the defender's on the right.
	stage.add_child(make_ground(info.get("attacker_terrain", "Plain"), -6.0, 0.0))
	stage.add_child(make_ground(info.get("defender_terrain", "Plain"), 0.0, 6.0))

	effects = EFFECTS_SCRIPT.new()
	stage.add_child(effects)

	var camera = Camera3D.new()
	camera.fov = 38.0
	camera.position = Vector3(0, 1.55, 4.6)
	stage.add_child(camera)
	camera.look_at(Vector3(0, 0.3, -0.1))
	camera.current = true


func make_ground(terrain: String, x_from: float, x_to: float) -> Node3D:
	var look = BOARD_SCRIPT.TERRAIN_LOOK.get(terrain, BOARD_SCRIPT.TERRAIN_LOOK["Plain"])
	var color: Color = look["color"]
	if look.get("water", false) and not look.get("bridge", false):
		color = Color(0.12, 0.24, 0.34)
	var ground = MeshInstance3D.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(x_to - x_from + 30.0, 40.0)
	plane.subdivide_width = 12
	plane.subdivide_depth = 12
	ground.mesh = plane
	ground.position = Vector3((x_from + x_to) / 2.0 + (-15.0 if x_from < 0 else 15.0), 0 if x_from < 0 else 0.002, -14.0)
	var m = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.25 if look.get("water", false) else 0.95
	if look.get("water", false):
		m.metallic = 0.2
	ground.material_override = m

	# A few low rocks or trees for depth, by terrain type.
	var rng = RandomNumberGenerator.new()
	rng.seed = hash(terrain) + int(x_from)
	var dressing = Node3D.new()
	ground.add_child(dressing)
	var count = 0
	if terrain in ["Forest", "Jungle", "Woods"]:
		count = 14
	elif terrain in ["Mountain", "Peaks", "Hills", "Rough", "Wasteland"]:
		count = 8
	elif not look.get("water", false):
		count = 4
	for i in count:
		var piece = MeshInstance3D.new()
		var tree = terrain in ["Forest", "Jungle", "Woods"] or (count == 4 and i % 2 == 0)
		if tree:
			var cone = CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = rng.randf_range(0.12, 0.2)
			cone.height = rng.randf_range(0.4, 0.7)
			cone.radial_segments = 7
			piece.mesh = cone
			piece.position.y = cone.height / 2.0
		else:
			var rock = SphereMesh.new()
			rock.radius = rng.randf_range(0.1, 0.25)
			rock.height = rock.radius * 1.2
			rock.radial_segments = 6
			rock.rings = 3
			piece.mesh = rock
		var pm = StandardMaterial3D.new()
		pm.albedo_color = Color(0.16, 0.3, 0.14) if tree else color.darkened(0.25)
		pm.roughness = 1.0
		piece.material_override = pm
		var x = rng.randf_range(x_from + 0.3, x_to - 0.3) - ground.position.x
		piece.position += Vector3(x, 0, rng.randf_range(-3.8, -1.6) + 14.0)
		dressing.add_child(piece)
	return ground


# One model per sub-unit still alive (ships: up to MAX_MODELS by HP).
func model_count(hp: int, max_hp: int, subs := 0) -> int:
	if hp <= 0:
		return 0
	var top = subs if subs > 0 else MAX_MODELS
	return clampi(int(ceil(float(hp) / float(max_hp) * top - 0.001)), 1, top)


# Formation spots: the classic five, then further ranks behind them.
func formation_slots(count: int) -> Array:
	var slots = [Vector2(1.0, 0.35), Vector2(1.75, -0.45), Vector2(1.7, 0.95), Vector2(2.5, 0.25), Vector2(2.55, -1.0)]
	var extra = [Vector2(3.3, 0.9), Vector2(3.35, -0.35), Vector2(1.05, -1.25), Vector2(4.1, 0.25), Vector2(2.45, 1.6)]
	for v in extra:
		if slots.size() >= count:
			break
		slots.append(v)
	return slots


# Spreads `count` models of a unit over its half of the stage.
func place_formation(unit_name: String, nation: String, role: String, count: int, left_side: bool) -> Array:
	var models = []
	var sign = -1.0 if left_side else 1.0
	var slots = formation_slots(count)
	var air = UnitModels.HOVER.get(role, 0.0)
	var spec = { "unit_name": unit_name, "nation": nation }
	for i in count:
		var model = UnitModels.make_model(spec, role)
		var slot = slots[i]
		var holder = Node3D.new()
		holder.position = Vector3(slot.x * sign, (0.5 + air * 0.35 + 0.07 * i) if air > 0 else 0.0, slot.y)
		# Models face -Z; turn them to face the other side.
		holder.rotation.y = -PI / 2.0 if left_side else PI / 2.0
		model.scale *= (1.8 if role != "infantry" else 1.7) * (1.0 if count <= 5 else 0.85)
		holder.add_child(model)
		stage.add_child(holder)
		models.append(holder)
	return models


func gun_point(holder: Node3D, left_side: bool) -> Vector3:
	return holder.position + Vector3(0.45 if left_side else -0.45, 0.25, 0)


func hit_point(holder: Node3D) -> Vector3:
	return holder.position + Vector3(0, 0.2, 0)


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

	show_frame()
	await pause(0.45)

	# Attacker fires.
	await volley(attackers, defenders, true, a_role, info.get("weapon_name", ""))
	if int(info.get("area", 0)) > 0:
		await area_blast(defenders, info.get("splash", []).size())
	await count_down(right_plate, d_before, d_after, d_max, int(info.get("damage", 0)), false)
	knock_out(defenders, model_count(d_after, d_max, d_subs))

	# Counterattack.
	if int(info.get("counter", 0)) > 0 and d_after > 0:
		await pause(0.35)
		weapon_label.text = str(info.get("reply_name", "")) + "  (return fire)"
		var alive = defenders.slice(0, model_count(d_after, d_max, d_subs))
		await volley(alive, attackers, false, d_role, info.get("reply_name", ""))
		await count_down(left_plate, a_before, a_after, a_max, int(info.get("counter", 0)), true)
		knock_out(attackers, model_count(a_after, a_max, a_subs))

	await pause(0.8)
	await hide_frame()
	playing = false
	finished.emit()


func pause(seconds: float) -> void:
	var left = seconds
	while left > 0.0 and not _skip:
		await get_tree().process_frame
		left -= get_process_delta_time()


func volley(shooters: Array, targets: Array, left_side: bool, role: String, weapon_name: String) -> void:
	if shooters.is_empty() or targets.is_empty() or _skip:
		return
	var lower = weapon_name.to_lower()
	var missile = BOARD_SCRIPT.is_missile_name(weapon_name)
	var arc = 1.4 if role in ["artillery"] else (0.5 if role in ["mlrs"] or lower.contains("rocket") else (0.15 if missile else 0.0))
	var flight = 0.7 if arc > 1.0 else (0.45 if missile else 0.22)
	for i in shooters.size():
		if _skip:
			return
		var shooter = shooters[i]
		var target = targets[i % targets.size()]
		var from = gun_point(shooter, left_side)
		var to = hit_point(target) + Vector3(randf_range(-0.1, 0.1), randf_range(-0.05, 0.1), randf_range(-0.15, 0.15))
		recoil(shooter, left_side)
		var boom = func(): effects.explosion(to, missile)
		if missile:
			effects.missile(from, to, arc, flight, boom)
		else:
			effects.projectile(from, to, arc, flight, boom)
		if i < 2:
			SoundHook.fire(self, role)
		await pause(0.12)
	await pause(flight + 0.1)


# Area weapons: the salvo saturates the whole target area, not just the
# vehicles, so a carpet of blasts walks across the defender's side.
func area_blast(targets: Array, caught: int) -> void:
	if targets.is_empty() or _skip:
		return
	var center = Vector3.ZERO
	for t in targets:
		center += t.position
	center /= targets.size()
	weapon_label.text += "  -  AREA STRIKE" + ("  (+" + str(caught) + " nearby hit)" if caught > 0 else "")
	for k in 10:
		if _skip:
			return
		var p = center + Vector3(randf_range(-0.9, 0.9), 0.05, randf_range(-0.7, 0.7))
		effects.explosion(p, k % 3 == 0)
		await pause(0.07)
	await pause(0.25)


func recoil(holder: Node3D, left_side: bool):
	var start = holder.position
	var back = start + Vector3(-0.06 if left_side else 0.06, 0, 0)
	var tween = create_tween()
	tween.tween_property(holder, "position", back, 0.05)
	tween.tween_property(holder, "position", start, 0.25)


func count_down(plate: Dictionary, from_hp: int, to_hp: int, max_hp: int, damage: int, left_side: bool) -> void:
	damage_label.text = "-" + str(damage)
	damage_label.visible = true
	damage_label.modulate.a = 1.0
	var x = 150.0 if left_side else VIEW_SIZE.x - 230.0
	damage_label.position = Vector2(x, 150)
	var tween = create_tween()
	tween.tween_property(damage_label, "position:y", 95.0, 0.7).set_ease(Tween.EASE_OUT)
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
	for i in range(survivors, models.size()):
		var holder = models[i]
		if not is_instance_valid(holder) or holder.has_meta("down"):
			continue
		holder.set_meta("down", true)
		effects.explosion(holder.position + Vector3(0, 0.1, 0), true)
		var tween = create_tween()
		tween.tween_property(holder, "rotation:z", randf_range(-0.5, 0.5), 0.3)
		tween.parallel().tween_property(holder, "position:y", holder.position.y - (0.6 if holder.position.y > 0.3 else 0.04), 0.5)
		tween.parallel().tween_property(holder, "scale", Vector3.ONE * 0.85, 0.3)
		darken(holder)


func darken(node: Node):
	for child in node.get_children():
		if child is GeometryInstance3D:
			child.transparency = 0.0
			var m = StandardMaterial3D.new()
			m.albedo_color = Color(0.08, 0.07, 0.06)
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
	static func fire(node: Node, role: String):
		var world = node.get_parent()
		if world != null and world.has_method("play_fire_role"):
			world.play_fire_role(role)
