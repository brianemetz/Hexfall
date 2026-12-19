extends Node3D

# Battle close-up effects: muzzle flashes, tracers, impacts, fire and smoke.
#
# Everything is built from camera-facing sprites drawn with one small
# shader and a few textures made in code at start-up (no image files).
# Bright parts (flash, fire, tracers) are drawn additively above 1.0 so the
# glow pass blooms them; smoke and dirt are soft alpha sprites.
#
# Sizes are in map units: one hex is about 1 unit across.

const SPRITE_SHADER_CODE = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, BLEND_MODE;

uniform sampler2D tex : source_color, filter_linear_mipmap;
instance uniform vec4 tint = vec4(1.0);
instance uniform float energy = 1.0;
instance uniform float spin = 0.0;
// 0: faces the camera. 1: stretched along the node's -Z axis, turned to the camera.
instance uniform float axial = 0.0;

void vertex() {
	vec2 v = VERTEX.xy;
	float c = cos(spin);
	float s = sin(spin);
	v = vec2(v.x * c - v.y * s, v.x * s + v.y * c);
	vec3 scale = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 world;
	if (axial > 0.5) {
		vec3 along = normalize(-MODEL_MATRIX[2].xyz);
		vec3 to_cam = normalize(CAMERA_POSITION_WORLD - origin);
		vec3 side = normalize(cross(along, to_cam));
		world = origin + along * VERTEX.y * scale.z + side * VERTEX.x * scale.x;
	} else {
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		world = origin + right * v.x * scale.x + up * v.y * scale.y;
	}
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb * energy;
	ALPHA = clamp(t.a * tint.a, 0.0, 1.0);
}
"""

static var _shader_add: Shader
static var _shader_mix: Shader
static var _textures = {}

var _quad: QuadMesh
var _materials = {}
var _lingering = []           # [node, time left, kind, spawn timer]
var shake = 0.0               # camera shake amount, read by the combat scene


func _ready():
	_quad = QuadMesh.new()
	_quad.size = Vector2.ONE
	if _shader_add == null:
		_shader_add = Shader.new()
		_shader_add.code = SPRITE_SHADER_CODE.replace("BLEND_MODE", "blend_add")
		_shader_mix = Shader.new()
		_shader_mix.code = SPRITE_SHADER_CODE.replace("BLEND_MODE", "blend_mix")
	if _textures.is_empty():
		_textures["glow"] = make_glow_texture()
		_textures["star"] = make_star_texture()
		_textures["flame"] = make_flame_texture()
		_textures["smoke"] = make_smoke_texture(11)
		_textures["smoke2"] = make_smoke_texture(29)
		_textures["streak"] = make_streak_texture()
		_textures["scorch"] = make_scorch_texture()


# ------------------------------------------------------------
# Textures (made once)
# ------------------------------------------------------------

static func make_glow_texture() -> Texture2D:
	var size = 64
	var img = Image.create(size, size, true, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var d = Vector2(x + 0.5 - size / 2.0, y + 0.5 - size / 2.0).length() / (size / 2.0)
			var a = clamp(1.0 - d, 0.0, 1.0)
			a = a * a * (0.6 + 0.4 * a)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Hot white core with four to six uneven spikes: the flash of a gun.
static func make_star_texture() -> Texture2D:
	var size = 128
	var img = Image.create(size, size, true, Image.FORMAT_RGBA8)
	var spikes = [0.0, 1.05, 1.9, 3.2, 4.3, 5.15]
	var lengths = [1.0, 0.55, 0.8, 0.95, 0.5, 0.75]
	for y in size:
		for x in size:
			var p = Vector2(x + 0.5 - size / 2.0, y + 0.5 - size / 2.0) / (size / 2.0)
			var d = p.length()
			var ang = atan2(p.y, p.x)
			var spike = 0.0
			for k in spikes.size():
				var da = abs(wrapf(ang - spikes[k], -PI, PI))
				var width = 0.09 * (1.0 - d / lengths[k])
				if width > 0.0:
					spike = max(spike, clamp(1.0 - da / width, 0.0, 1.0) * (1.0 - d / lengths[k]))
			var core = clamp(1.0 - d / 0.38, 0.0, 1.0)
			var a = clamp(core * core * 1.4 + spike * 0.9, 0.0, 1.0)
			var heat = clamp(core * 1.6, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.75 + 0.25 * heat, 0.45 + 0.55 * heat, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# Tongue of flame from the muzzle: wide and white at the bottom (v = 1),
# ragged orange tip at the top.
static func make_flame_texture() -> Texture2D:
	var w = 64
	var h = 128
	var noise = FastNoiseLite.new()
	noise.seed = 5
	noise.frequency = 0.08
	var img = Image.create(w, h, true, Image.FORMAT_RGBA8)
	for y in h:
		var t = 1.0 - float(y) / (h - 1)          # 0 at the muzzle, 1 at the tip
		for x in w:
			var u = abs((x + 0.5) / w * 2.0 - 1.0)
			var width = 0.85 * pow(1.0 - t, 0.7) + 0.05
			var n = noise.get_noise_2d(x * 1.0, y * 0.6) * 0.35
			var a = clamp((width - u) / max(width, 0.01) + n, 0.0, 1.0) * clamp((1.0 - t) * 1.6, 0.0, 1.0)
			var heat = clamp(1.0 - t * 1.7 - u * 0.8, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.55 + 0.45 * heat, 0.18 + 0.8 * heat, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func make_smoke_texture(seed_value: int) -> Texture2D:
	var size = 96
	var noise = FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.05
	noise.fractal_octaves = 4
	var img = Image.create(size, size, true, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p = Vector2(x + 0.5 - size / 2.0, y + 0.5 - size / 2.0) / (size / 2.0)
			var n = noise.get_noise_2d(x, y)
			var d = p.length() + n * 0.35
			var a = clamp(1.0 - d, 0.0, 1.0)
			a = smoothstep(0.0, 0.6, a)
			var shade = 0.75 + 0.25 * clamp(-p.y * 0.6 + n * 0.8 + 0.4, 0.0, 1.0)
			img.set_pixel(x, y, Color(shade, shade, shade, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func make_streak_texture() -> Texture2D:
	var w = 16
	var h = 64
	var img = Image.create(w, h, true, Image.FORMAT_RGBA8)
	for y in h:
		var t = float(y) / (h - 1)                 # 0 at the head (top), 1 at the tail
		for x in w:
			var u = abs((x + 0.5) / w * 2.0 - 1.0)
			var a = clamp(1.0 - u, 0.0, 1.0) * pow(1.0 - t, 1.5)
			var hot = clamp(1.0 - u * 2.0, 0.0, 1.0) * (1.0 - t)
			img.set_pixel(x, y, Color(1.0, 0.8 + 0.2 * hot, 0.45 + 0.55 * hot, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func make_scorch_texture() -> Texture2D:
	var size = 64
	var noise = FastNoiseLite.new()
	noise.seed = 3
	noise.frequency = 0.09
	var img = Image.create(size, size, true, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var p = Vector2(x + 0.5 - size / 2.0, y + 0.5 - size / 2.0) / (size / 2.0)
			var d = p.length() + noise.get_noise_2d(x, y) * 0.3
			var a = clamp(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.06, 0.05, 0.04, smoothstep(0.0, 0.5, a) * 0.85))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------
# Sprites
# ------------------------------------------------------------

func material_for(texture_name: String, additive: bool) -> ShaderMaterial:
	var key = texture_name + ("+" if additive else "")
	if not _materials.has(key):
		var m = ShaderMaterial.new()
		m.shader = _shader_add if additive else _shader_mix
		m.set_shader_parameter("tex", _textures[texture_name])
		m.render_priority = 1 if additive else 0
		_materials[key] = m
	return _materials[key]


func sprite(texture_name: String, pos: Vector3, size: float, color: Color, energy := 1.0, additive := true) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	mi.mesh = _quad
	mi.material_override = material_for(texture_name, additive)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Sprites are drawn in the shader; keep culling from dropping them.
	mi.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	mi.position = pos
	mi.scale = Vector3.ONE * size
	mi.set_instance_shader_parameter("tint", color)
	mi.set_instance_shader_parameter("energy", energy)
	mi.set_instance_shader_parameter("spin", randf() * TAU)
	add_child(mi)
	return mi


# Sprite stretched along `dir` (flames, tracers). `length` along, `width` across.
func streak(texture_name: String, pos: Vector3, dir: Vector3, length: float, width: float, color: Color, energy := 1.0) -> MeshInstance3D:
	var mi = sprite(texture_name, pos, 1.0, color, energy, true)
	mi.set_instance_shader_parameter("axial", 1.0)
	mi.set_instance_shader_parameter("spin", 0.0)
	aim(mi, dir)
	mi.scale = Vector3(width, 1.0, length)
	return mi


static func aim(node: Node3D, dir: Vector3):
	if dir.length() < 0.0001:
		return
	var up = Vector3.UP if abs(dir.normalized().y) < 0.95 else Vector3.RIGHT
	node.basis = Basis.looking_at(dir.normalized(), up)


func fade_out(mi: MeshInstance3D, time: float, grow := 1.0, from_alpha := -1.0):
	var start: Color = mi.get_instance_shader_parameter("tint")
	if from_alpha >= 0.0:
		start.a = from_alpha
	var base_scale = mi.scale
	var tween = create_tween()
	tween.tween_method(func(t):
		if not is_instance_valid(mi):
			return
		var c = start
		c.a = start.a * (1.0 - t)
		mi.set_instance_shader_parameter("tint", c)
		mi.scale = base_scale * lerpf(1.0, grow, t), 0.0, 1.0, time)
	tween.tween_callback(mi.queue_free)


func flash_light(pos: Vector3, energy: float, reach: float, time: float, color := Color(1.0, 0.72, 0.38)):
	var light = OmniLight3D.new()
	light.light_color = color
	light.omni_range = reach
	light.omni_attenuation = 1.4
	light.light_energy = energy
	light.shadow_enabled = false
	light.position = pos
	add_child(light)
	var tween = create_tween()
	tween.tween_property(light, "light_energy", 0.0, time).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_callback(light.queue_free)


# A soft puff that drifts by `drift`, grows and fades.
func puff(pos: Vector3, size: float, color: Color, life: float, drift: Vector3, grow := 2.5, additive := false, energy := 1.0):
	var mi = sprite("smoke" if randf() < 0.5 else "smoke2", pos, size, color, energy, additive)
	var spin_from = randf() * TAU
	var spin_by = randf_range(-0.8, 0.8)
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(mi, "position", pos + drift, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(mi, "scale", Vector3.ONE * size * grow, life).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_method(func(t):
		if not is_instance_valid(mi):
			return
		var c = color
		# Quick fade-in, long fade-out.
		c.a = color.a * clamp(t * 8.0, 0.0, 1.0) * (1.0 - t)
		mi.set_instance_shader_parameter("tint", c)
		mi.set_instance_shader_parameter("spin", spin_from + spin_by * t), 0.0, 1.0, life)
	tween.chain().tween_callback(mi.queue_free)
	return mi


# ------------------------------------------------------------
# Muzzle flashes
# ------------------------------------------------------------

# `size` 1.0 is a tank gun; 0.3 a rifle; 1.6 a howitzer or warship.
func muzzle_flash(pos: Vector3, dir: Vector3, size := 1.0):
	dir = dir.normalized()
	var s = size * 0.16
	var star = sprite("star", pos + dir * s * 0.3, s * 2.6, Color(1.0, 0.86, 0.6), 5.0)
	fade_out(star, 0.1 + 0.04 * size, 1.35)
	var core = sprite("glow", pos, s * 2.2, Color(1.0, 0.88, 0.65), 5.0)
	fade_out(core, 0.13, 0.8)
	# Flame tongue forward, plus side jets from a muzzle brake on big guns.
	var flame = streak("flame", pos, dir, s * 4.0, s * 1.5, Color(1.0, 0.75, 0.45), 3.0)
	fade_out(flame, 0.1 + 0.04 * size, 1.3)
	if size >= 0.8:
		var side = dir.cross(Vector3.UP).normalized()
		for k in [-1.0, 1.0]:
			var jet = streak("flame", pos, (side * k + dir * 0.25).normalized(), s * 1.5, s * 0.8, Color(1.0, 0.7, 0.4), 4.0)
			fade_out(jet, 0.07, 1.2)
	flash_light(pos + dir * s + Vector3(0, 0.05, 0), 1.6 + 2.0 * size, 0.35 + 0.45 * size, 0.12 + 0.06 * size)

	# Blast smoke rolling forward and out, then a lazy grey cloud.
	var puffs = 2 if size < 0.5 else 5
	for i in puffs:
		var spread = Vector3(randf_range(-1, 1), randf_range(-0.2, 0.6), randf_range(-1, 1)) * 0.35
		var drift = (dir * randf_range(0.6, 1.4) + spread) * s * 2.6
		puff(pos + dir * s * 0.4, s * randf_range(0.9, 1.4), Color(0.78, 0.76, 0.72, 0.4), randf_range(1.1, 1.8), drift, 2.4)
	if size >= 0.8:
		# Dust kicked off the ground by the blast.
		var ground = Vector3(pos.x, pos.y - 0.06 * size, pos.z)
		for i in 4:
			var out = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
			puff(ground + out * 0.05, s * 1.2, Color(0.55, 0.48, 0.38, 0.45), 1.4, (out * 0.18 + dir * 0.1 + Vector3(0, 0.03, 0)) * size, 3.2)
	shake = max(shake, 0.004 * size * size)


# Rocket or missile launch: backblast behind, bright motor in front.
func launch_flash(pos: Vector3, dir: Vector3):
	dir = dir.normalized()
	var core = sprite("glow", pos, 0.12, Color(1.0, 0.85, 0.6), 3.5)
	fade_out(core, 0.2, 1.4)
	var back = streak("flame", pos, -dir, 0.32, 0.12, Color(1.0, 0.7, 0.4), 4.0)
	fade_out(back, 0.18, 1.3)
	flash_light(pos, 1.8, 0.6, 0.25)
	for i in 6:
		var drift = (-dir * randf_range(0.15, 0.35) + Vector3(randf_range(-0.12, 0.12), randf_range(0.0, 0.1), randf_range(-0.12, 0.12)))
		puff(pos - dir * 0.05, 0.09, Color(0.85, 0.84, 0.8, 0.6), randf_range(1.5, 2.4), drift, 3.4)


# ------------------------------------------------------------
# Rounds in flight
# ------------------------------------------------------------

# A glowing tracer from `from` to `to`; `arc` lifts it into a curve.
func tracer(from: Vector3, to: Vector3, arc: float, time: float, on_hit: Callable, width := 0.03, color := Color(1.0, 0.78, 0.45)):
	var length = clamp(from.distance_to(to) * 0.18, 0.08, 0.3)
	var bolt = streak("streak", from, to - from, length, width, color, 7.0)
	var glow = sprite("glow", from, width * 2.5, color, 3.0)
	var prev = { "p": from }
	var fly = func(t):
		if not is_instance_valid(bolt):
			return
		var p = from.lerp(to, t)
		p.y += sin(t * PI) * arc
		var dir = p - prev["p"]
		if dir.length() > 0.0005:
			aim(bolt, dir)
			bolt.scale = Vector3(width, 1.0, length)
		prev["p"] = p
		# The streak's head leads; its tail trails behind the round.
		bolt.position = p
		glow.position = p
	var arrive = func():
		if is_instance_valid(bolt):
			bolt.queue_free()
			glow.queue_free()
		if on_hit.is_valid():
			on_hit.call()
	var tween = create_tween()
	tween.tween_method(fly, 0.0, 1.0, time)
	tween.tween_callback(arrive)


# Missile or rocket: bright motor and a thick white trail that hangs.
func missile(from: Vector3, to: Vector3, arc: float, time: float, on_hit: Callable):
	launch_flash(from, to - from)
	var motor = sprite("glow", from, 0.07, Color(1.0, 0.8, 0.55), 7.0)
	var flame = streak("flame", from, from - to, 0.1, 0.045, Color(1.0, 0.72, 0.4), 5.0)
	var state = { "last": 0.0, "prev": from }
	var wobble = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	var fly = func(t):
		if not is_instance_valid(motor):
			return
		var p = from.lerp(to, t)
		p.y += sin(t * PI) * arc
		p += wobble * sin(t * 17.0) * 0.012 * (1.0 - t)
		var dir = p - state["prev"]
		motor.position = p
		flame.position = p
		if dir.length() > 0.0005:
			aim(flame, -dir)
			flame.scale = Vector3(0.045, 1.0, 0.1)
		if t - state["last"] > 0.03:
			state["last"] = t
			puff(p, 0.045, Color(0.9, 0.9, 0.88, 0.6), randf_range(1.6, 2.4), Vector3(0, 0.04, 0) + wobble * 0.02, 3.5)
		state["prev"] = p
	var arrive = func():
		if is_instance_valid(motor):
			motor.queue_free()
			flame.queue_free()
		if on_hit.is_valid():
			on_hit.call()
	var tween = create_tween()
	tween.tween_method(fly, 0.0, 1.0, time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(arrive)


# ------------------------------------------------------------
# Impacts
# ------------------------------------------------------------

# `size` 1.0 is a tank round; 0.3 small arms; 1.8 a heavy shell or bomb.
# `ground` is the colour of the dirt thrown up.
func impact(pos: Vector3, size := 1.0, ground := Color(0.42, 0.36, 0.28), on_water := false):
	var s = size * 0.12
	if size < 0.5:
		# Small arms: sparks and a little dust.
		var spark = sprite("star", pos, s * 1.5, Color(1.0, 0.85, 0.6), 4.0)
		fade_out(spark, 0.06)
		puff(pos, s * 0.9, Color(ground.r, ground.g, ground.b, 0.5), 0.8, Vector3(randf_range(-0.03, 0.03), 0.06, randf_range(-0.03, 0.03)), 2.4)
		return

	# Flash and fireball.
	var star = sprite("star", pos + Vector3(0, s * 0.3, 0), s * 2.6, Color(1.0, 0.85, 0.6), 3.5)
	fade_out(star, 0.09, 1.4)
	flash_light(pos + Vector3(0, s * 3.0, 0), 0.9 + 1.0 * size, 0.45 + 0.4 * size, 0.25 + 0.12 * size)
	for i in 2 + int(size * 1.5):
		var off = Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)) * s * 0.6
		puff(pos + off, s * randf_range(0.8, 1.2), Color(1.0, 0.5, 0.16, 0.9), randf_range(0.3, 0.45), off * 1.2 + Vector3(0, s * 1.0, 0), 1.9, true, 1.8)

	# Dirt or spray thrown up in a fountain.
	var dirt = Color(0.82, 0.88, 0.92, 0.7) if on_water else Color(ground.r, ground.g, ground.b, 0.8)
	for i in 5 + int(size * 3):
		var out = Vector3(randf_range(-0.6, 0.6), 1.0, randf_range(-0.6, 0.6)).normalized()
		var up = out * s * randf_range(2.5, 5.0)
		puff(pos, s * randf_range(0.7, 1.1), dirt, randf_range(0.8, 1.4), up, 2.6)

	# Sparks and clods flying out under gravity.
	for i in 6 + int(size * 6):
		var v = Vector3(randf_range(-1, 1), randf_range(0.6, 1.6), randf_range(-1, 1)) * s * randf_range(5.0, 9.0)
		fly_spark(pos + Vector3(0, s * 0.3, 0), v, randf_range(0.35, 0.7))

	# Smoke that rises and hangs.
	for i in 3 + int(size * 2):
		var drift = Vector3(randf_range(-0.5, 0.5), randf_range(2.0, 3.5), randf_range(-0.5, 0.5)) * s
		puff(pos + Vector3(0, s, 0), s * randf_range(1.2, 1.8), Color(0.2, 0.19, 0.18, 0.7), randf_range(2.0, 3.0), drift, 3.2)

	if not on_water:
		scorch(pos, s * 3.5)
	shake = max(shake, 0.006 * size * size)


func fly_spark(pos: Vector3, velocity: Vector3, life: float):
	var mi = streak("streak", pos, velocity, 0.05, 0.012, Color(1.0, 0.7, 0.35), 6.0)
	var gravity = Vector3(0, -2.2, 0)
	var tween = create_tween()
	tween.tween_method(func(t):
		if not is_instance_valid(mi):
			return
		var time = t * life
		var p = pos + velocity * time + gravity * 0.5 * time * time
		var v = velocity + gravity * time
		mi.position = p
		aim(mi, -v)
		mi.scale = Vector3(0.012, 1.0, 0.05)
		mi.set_instance_shader_parameter("tint", Color(1.0, 0.7, 0.35, 1.0 - t)), 0.0, 1.0, life)
	tween.tween_callback(mi.queue_free)


# A dark burn mark left on the ground (stays until the scene closes).
func scorch(pos: Vector3, size: float):
	var decal = Decal.new()
	decal.texture_albedo = _textures["scorch"]
	decal.size = Vector3(size, 0.3, size)
	decal.position = pos
	decal.rotation.y = randf() * TAU
	decal.cull_mask = 1
	add_child(decal)


# ------------------------------------------------------------
# Burning wreck: flames and a smoke column that keep going.
# ------------------------------------------------------------

func burn(pos: Vector3, size := 1.0, time := 30.0):
	_lingering.append({ "pos": pos, "left": time, "size": size, "timer": 0.0 })
	flash_light(pos + Vector3(0, 0.05, 0), 0.8, 0.35, time, Color(1.0, 0.55, 0.25))


func _process(delta):
	for item in _lingering:
		item["left"] -= delta
		item["timer"] -= delta
		if item["timer"] <= 0.0 and item["left"] > 0.0:
			item["timer"] = 0.07
			var s = item["size"] * 0.05
			var p = item["pos"] + Vector3(randf_range(-1, 1) * s, 0, randf_range(-1, 1) * s)
			puff(p, s * 1.1, Color(1.0, 0.5, 0.18, 0.9), 0.35, Vector3(0, s * 2.5, 0), 1.5, true, 1.6)
			if randf() < 0.6:
				puff(p + Vector3(0, s * 1.5, 0), s * 1.6, Color(0.12, 0.11, 0.1, 0.65), 2.8, Vector3(0.12, 0.55, 0.03) * item["size"], 4.0)
	_lingering = _lingering.filter(func(item): return item["left"] > 0.0)
	shake = max(shake - delta * 0.08, 0.0)
