extends Node3D

# Short-lived combat effects: muzzle flash, shell, impact and explosions.
# Board3D owns one of these. Everything is made of simple glowing meshes
# and tweens, no textures needed.

var _fire_material: StandardMaterial3D
var _smoke_material: StandardMaterial3D
var _tracer_material: StandardMaterial3D
var _trail_material: StandardMaterial3D


func _ready():
	_fire_material = StandardMaterial3D.new()
	_fire_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_fire_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_fire_material.albedo_color = Color(1.0, 0.62, 0.2, 1.0)
	_fire_material.emission_enabled = true
	_fire_material.emission = Color(1.0, 0.5, 0.1)
	_fire_material.emission_energy_multiplier = 3.0

	_smoke_material = StandardMaterial3D.new()
	_smoke_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_smoke_material.albedo_color = Color(0.18, 0.17, 0.16, 0.8)
	_smoke_material.roughness = 1.0

	_trail_material = StandardMaterial3D.new()
	_trail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_material.albedo_color = Color(0.86, 0.86, 0.84, 0.55)
	_trail_material.roughness = 1.0

	_tracer_material = StandardMaterial3D.new()
	_tracer_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_material.albedo_color = Color(1.0, 0.9, 0.5)
	_tracer_material.emission_enabled = true
	_tracer_material.emission = Color(1.0, 0.8, 0.4)
	_tracer_material.emission_energy_multiplier = 4.0


func sphere(radius: float, material: Material) -> MeshInstance3D:
	var mesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 6
	var mi = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material.duplicate()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func flash_light(pos: Vector3, energy: float, time: float):
	var light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.7, 0.35)
	light.omni_range = 2.2
	light.light_energy = energy
	light.position = pos
	add_child(light)
	var tween = create_tween()
	tween.tween_property(light, "light_energy", 0.0, time)
	tween.tween_callback(light.queue_free)


func muzzle_flash(pos: Vector3):
	var flash = sphere(0.05, _fire_material)
	flash.position = pos
	add_child(flash)
	var tween = create_tween()
	tween.tween_property(flash, "scale", Vector3.ONE * 2.2, 0.08)
	tween.parallel().tween_property(flash.material_override, "albedo_color:a", 0.0, 0.12)
	tween.tween_callback(flash.queue_free)
	flash_light(pos, 2.0, 0.15)


# A shell or missile flying from `from` to `to`. `arc` lifts it into a
# ballistic curve (artillery). Calls `on_hit` on arrival.
func projectile(from: Vector3, to: Vector3, arc: float, time: float, on_hit: Callable):
	muzzle_flash(from)
	var shell = sphere(0.025, _tracer_material)
	shell.position = from
	add_child(shell)
	var fly = func(t):
		var p = from.lerp(to, t)
		p.y += sin(t * PI) * arc
		shell.position = p
	var arrive = func():
		shell.queue_free()
		on_hit.call()
	var tween = create_tween()
	tween.tween_method(fly, 0.0, 1.0, time)
	tween.tween_callback(arrive)


# A missile: bright motor, white smoke trail, slight wobble.
func missile(from: Vector3, to: Vector3, arc: float, time: float, on_hit: Callable):
	flash_light(from, 1.5, 0.2)
	var body = sphere(0.02, _fire_material)
	body.position = from
	add_child(body)
	var state = { "last_puff": 0.0 }
	var fly = func(t):
		var p = from.lerp(to, t)
		p.y += sin(t * PI) * arc
		p += Vector3(sin(t * 23.0), cos(t * 19.0), 0) * 0.008 * (1.0 - t)
		body.position = p
		if t - state["last_puff"] > 0.04:
			state["last_puff"] = t
			trail_puff(p)
	var arrive = func():
		body.queue_free()
		on_hit.call()
	var tween = create_tween()
	tween.tween_method(fly, 0.0, 1.0, time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(arrive)


func trail_puff(pos: Vector3):
	var puff = sphere(0.018, _trail_material)
	puff.position = pos
	add_child(puff)
	var tween = create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * 2.6, 0.9).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(puff, "position:y", pos.y + 0.06, 0.9)
	tween.parallel().tween_property(puff.material_override, "albedo_color:a", 0.0, 0.9)
	tween.tween_callback(puff.queue_free)


# Dust kicked up by a moving ground vehicle.
func dust(pos: Vector3, color := Color(0.55, 0.48, 0.36, 0.5)):
	var m = _trail_material.duplicate()
	m.albedo_color = color
	var puff = sphere(0.03, m)
	puff.position = pos + Vector3(randf_range(-0.05, 0.05), 0.02, randf_range(-0.05, 0.05))
	add_child(puff)
	var tween = create_tween()
	tween.tween_property(puff, "scale", Vector3.ONE * randf_range(2.5, 3.5), 1.1).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(puff, "position:y", puff.position.y + 0.08, 1.1)
	tween.parallel().tween_property(puff.material_override, "albedo_color:a", 0.0, 1.1)
	tween.tween_callback(puff.queue_free)


func chimney_smoke(pos: Vector3):
	var m = _trail_material.duplicate()
	m.albedo_color = Color(0.5, 0.5, 0.5, 0.45)
	var puff = sphere(0.025, m)
	puff.position = pos
	add_child(puff)
	var drift = Vector3(randf_range(0.15, 0.3), randf_range(0.35, 0.5), randf_range(-0.05, 0.1))
	var tween = create_tween()
	tween.tween_property(puff, "position", pos + drift, 3.0)
	tween.parallel().tween_property(puff, "scale", Vector3.ONE * 4.0, 3.0)
	tween.parallel().tween_property(puff.material_override, "albedo_color:a", 0.0, 3.0)
	tween.tween_callback(puff.queue_free)


func explosion(pos: Vector3, big := false):
	var size = 0.32 if big else 0.16
	var fire = sphere(size * 0.4, _fire_material)
	fire.position = pos + Vector3(0, 0.08, 0)
	add_child(fire)
	var tween = create_tween()
	tween.tween_property(fire, "scale", Vector3.ONE * 2.5, 0.25).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(fire.material_override, "albedo_color:a", 0.0, 0.35)
	tween.tween_callback(fire.queue_free)
	flash_light(pos + Vector3(0, 0.3, 0), 4.0 if big else 2.0, 0.4)

	var puffs = 6 if big else 3
	for i in puffs:
		var smoke = sphere(size * 0.35, _smoke_material)
		var offset = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)) * size * 0.5
		smoke.position = pos + offset + Vector3(0, 0.1, 0)
		add_child(smoke)
		var st = create_tween()
		var rise = randf_range(0.4, 0.8) * (1.6 if big else 1.0)
		st.tween_property(smoke, "position", smoke.position + Vector3(offset.x, rise, offset.z), 1.6).set_ease(Tween.EASE_OUT)
		st.parallel().tween_property(smoke, "scale", Vector3.ONE * randf_range(2.0, 3.2), 1.6)
		st.parallel().tween_property(smoke.material_override, "albedo_color:a", 0.0, 1.6)
		st.tween_callback(smoke.queue_free)

	if big:
		for i in 6:
			var debris = MeshInstance3D.new()
			var box = BoxMesh.new()
			box.size = Vector3.ONE * randf_range(0.03, 0.06)
			debris.mesh = box
			var m = StandardMaterial3D.new()
			m.albedo_color = Color(0.15, 0.14, 0.12)
			debris.material_override = m
			debris.position = pos + Vector3(0, 0.1, 0)
			add_child(debris)
			var dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized() * randf_range(0.3, 0.6)
			var start = debris.position
			var tumble = func(t):
				debris.position = start + dir * t + Vector3(0, sin(t * PI) * 0.45 - t * 0.1, 0)
				debris.rotation = Vector3(t * 9.0, t * 7.0, 0)
			var dt = create_tween()
			dt.tween_method(tumble, 0.0, 1.0, 0.7)
			dt.tween_callback(debris.queue_free)
