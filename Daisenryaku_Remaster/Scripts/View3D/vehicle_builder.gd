extends RefCounted

# Detailed unit models built in code from a "look" description
# (Data/unit_looks.json, one entry per unit). Every unit gets its own
# shape: hull and turret outlines, road wheels, guns, launchers, rotors,
# wings, ship superstructures, camouflage and markings.
#
# Front of every model is -Z, up is +Y, ground is y = 0, and a typical
# vehicle is about 0.5 long. Moving parts are separate child nodes so
# they can be animated: "Turret" (yaw), "Turret/Gun" (pitch), "Rotor",
# "TailRotor", "Radar", "Wheels".

const LOOKS_PATH = "res://Data/unit_looks.json"

static var _looks = null
static var _mesh_cache = {}      # key -> Mesh

# Current paint job, used by every face while a model is being built.
static var _palette: Array = [Color(0.3, 0.33, 0.22)]
static var _pattern = "plain"
static var _pattern_scale = 9.0
static var _seed = 0.0


# ------------------------------------------------------------
# Palettes
# ------------------------------------------------------------

const PALETTES = {
	"nato":       [Color(0.27, 0.31, 0.19), Color(0.30, 0.24, 0.16), Color(0.11, 0.11, 0.10)],
	"us_tan":     [Color(0.66, 0.58, 0.42), Color(0.60, 0.52, 0.37)],
	"us_green":   [Color(0.29, 0.33, 0.21), Color(0.25, 0.29, 0.18)],
	"ru_green":   [Color(0.27, 0.32, 0.19), Color(0.13, 0.13, 0.11), Color(0.55, 0.50, 0.36)],
	"ru_plain":   [Color(0.28, 0.33, 0.20)],
	"de_flecktarn": [Color(0.24, 0.29, 0.18), Color(0.29, 0.23, 0.16), Color(0.10, 0.10, 0.09)],
	"uk_sand":    [Color(0.71, 0.62, 0.45), Color(0.64, 0.55, 0.39)],
	"uk_green":   [Color(0.25, 0.30, 0.19), Color(0.11, 0.11, 0.10)],
	"cn_digital": [Color(0.32, 0.36, 0.24), Color(0.47, 0.45, 0.33), Color(0.18, 0.21, 0.15)],
	"cn_desert":  [Color(0.62, 0.56, 0.40), Color(0.45, 0.40, 0.28), Color(0.30, 0.33, 0.22)],
	"jp_green":   [Color(0.30, 0.34, 0.22), Color(0.34, 0.27, 0.18)],
	"fr_ce":      [Color(0.29, 0.32, 0.20), Color(0.33, 0.26, 0.17), Color(0.12, 0.12, 0.11)],
	"pl_green":   [Color(0.24, 0.29, 0.18), Color(0.12, 0.12, 0.11), Color(0.36, 0.30, 0.21)],
	"ua_digital": [Color(0.31, 0.35, 0.22), Color(0.20, 0.23, 0.15), Color(0.42, 0.40, 0.29)],
	"il_sinai":   [Color(0.55, 0.54, 0.44), Color(0.51, 0.50, 0.40)],
	"ir_desert":  [Color(0.62, 0.53, 0.37), Color(0.45, 0.36, 0.24), Color(0.68, 0.61, 0.46)],
	"by_green":   [Color(0.30, 0.34, 0.21), Color(0.40, 0.33, 0.22), Color(0.14, 0.14, 0.12)],
	"kp_olive":   [Color(0.31, 0.33, 0.20)],
	# Aircraft
	"air_us":     [Color(0.56, 0.59, 0.62), Color(0.50, 0.53, 0.56)],
	"air_us_dark": [Color(0.36, 0.39, 0.42), Color(0.32, 0.35, 0.38)],
	"air_ru_blue": [Color(0.55, 0.62, 0.70), Color(0.42, 0.50, 0.60), Color(0.70, 0.74, 0.78)],
	"air_ru_grey": [Color(0.58, 0.61, 0.63), Color(0.47, 0.50, 0.53)],
	"air_eu":     [Color(0.55, 0.58, 0.60)],
	"air_cn":     [Color(0.50, 0.54, 0.57), Color(0.44, 0.47, 0.50)],
	"air_stealth": [Color(0.40, 0.42, 0.45), Color(0.36, 0.38, 0.41)],
	"air_desert": [Color(0.66, 0.57, 0.40), Color(0.45, 0.38, 0.26), Color(0.33, 0.34, 0.24)],
	"air_ua":     [Color(0.52, 0.56, 0.60), Color(0.38, 0.42, 0.47), Color(0.66, 0.69, 0.72)],
	"air_green":  [Color(0.30, 0.34, 0.24), Color(0.26, 0.24, 0.18)],
	"heli_green": [Color(0.24, 0.27, 0.19), Color(0.20, 0.22, 0.16)],
	"heli_ru":    [Color(0.30, 0.34, 0.24), Color(0.40, 0.36, 0.25), Color(0.18, 0.19, 0.15)],
	"heli_sand":  [Color(0.60, 0.53, 0.38), Color(0.50, 0.44, 0.31)],
	"heli_grey":  [Color(0.40, 0.43, 0.45), Color(0.35, 0.38, 0.40)],
	"bomber_white": [Color(0.86, 0.87, 0.86), Color(0.80, 0.81, 0.80)],
	# Ships
	"navy_us":    [Color(0.50, 0.53, 0.56)],
	"navy_light": [Color(0.62, 0.65, 0.67)],
	"navy_dark":  [Color(0.40, 0.43, 0.46)],
	"navy_blue":  [Color(0.44, 0.50, 0.56)],
	"sub_black":  [Color(0.13, 0.14, 0.15), Color(0.11, 0.12, 0.13)],
}

const DARK = Color(0.11, 0.11, 0.10)
const STEEL = Color(0.20, 0.20, 0.19)
const RUBBER = Color(0.08, 0.08, 0.08)
const GLASS = Color(0.12, 0.2, 0.26)
const DECK = Color(0.28, 0.29, 0.30)
const WATERLINE = Color(0.35, 0.12, 0.10)


# ------------------------------------------------------------
# Entry points
# ------------------------------------------------------------

static func get_look(unit_name: String) -> Dictionary:
	if _looks == null:
		_looks = {}
		if FileAccess.file_exists(LOOKS_PATH):
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(LOOKS_PATH))
			if parsed is Dictionary:
				_looks = parsed.get("looks", {})
	return _looks.get(unit_name, {})


static func has_look(unit_name: String) -> bool:
	return not get_look(unit_name).is_empty()


# Builds the model for a unit. Returns null when the unit has no look.
static func build(unit_name: String, nation_color: Color) -> Node3D:
	var look = get_look(unit_name)
	if look.is_empty():
		return null
	var root = Node3D.new()
	match look.get("kind", "ground"):
		"ground":
			build_ground(root, unit_name, look, nation_color)
		"inf":
			build_infantry(root, unit_name, look, nation_color)
		"heli":
			build_heli(root, unit_name, look, nation_color)
		"jet":
			build_jet(root, unit_name, look, nation_color)
		"ship":
			build_ship(root, unit_name, look, nation_color)
		"sub":
			build_sub(root, unit_name, look, nation_color)
		"carrier":
			build_carrier(root, unit_name, look, nation_color)
		_:
			build_ground(root, unit_name, look, nation_color)
	# Keep long vehicles and ships inside their hex.
	var max_len = 0.75 if look.get("kind") in ["ship", "sub", "carrier"] else 0.6
	var length = float(look.get("L", 0.5))
	if look.get("kind", "ground") in ["ground", "ship", "sub", "carrier"] and length > max_len:
		root.scale = Vector3.ONE * (max_len / length)
	return root


static var _grime_texture: NoiseTexture2D
static var _rough_texture: NoiseTexture2D


# Painted metal: vertex colour times a faint, world-scale grime pattern
# (triplanar, so it needs no UVs), with matte, slightly uneven roughness.
static func material() -> StandardMaterial3D:
	if _grime_texture == null:
		_grime_texture = make_noise_texture(11, 0.035, Color(0.74, 0.72, 0.68), Color(1.04, 1.03, 1.0))
		_rough_texture = make_noise_texture(23, 0.06, Color(0.62, 0.62, 0.62), Color(0.95, 0.95, 0.95))
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.albedo_texture = _grime_texture
	m.roughness = 1.0
	m.roughness_texture = _rough_texture
	m.metallic = 0.08
	m.metallic_specular = 0.4
	m.uv1_triplanar = true
	m.uv1_world_triplanar = false
	m.uv1_scale = Vector3(9, 9, 9)
	m.uv1_triplanar_sharpness = 2.0
	return m


static func make_noise_texture(seed: int, frequency: float, dark: Color, light: Color) -> NoiseTexture2D:
	var noise = FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = frequency
	noise.fractal_octaves = 4
	var tex = NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.noise = noise
	var ramp = Gradient.new()
	ramp.colors = PackedColorArray([dark, light])
	tex.color_ramp = ramp
	return tex


# Weathering baked into vertex colours: a little less saturation everywhere,
# and dust and mud toward the ground on hulls.
const GROUNDED_PARTS = ["Hull", "Squad"]

static func weather(mesh: ArrayMesh, part_name: String) -> ArrayMesh:
	if mesh.get_surface_count() == 0:
		return mesh
	var arrays = mesh.surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if colors.is_empty():
		return mesh
	var dust = Color(0.36, 0.31, 0.24)
	var grounded = part_name in GROUNDED_PARTS
	for i in colors.size():
		var c = colors[i]
		var lum = c.r * 0.3 + c.g * 0.59 + c.b * 0.11
		c = Color(lum, lum, lum).lerp(c, 0.82)
		c = c.darkened(0.06)
		if grounded:
			var t = clamp(1.0 - verts[i].y / 0.07, 0.0, 1.0)
			c = c.lerp(dust, t * 0.45)
		c.a = colors[i].a
		colors[i] = c
	arrays[Mesh.ARRAY_COLOR] = colors
	var out = ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


# Adds a part (built by `fill`, a Callable taking a SurfaceTool) as a
# MeshInstance3D child. Meshes are cached per unit + part name.
static func add_part(parent: Node3D, key: String, part_name: String, fill: Callable, position := Vector3.ZERO) -> MeshInstance3D:
	var cache_key = key + "|" + part_name
	if not _mesh_cache.has(cache_key):
		var st = SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		fill.call(st)
		_mesh_cache[cache_key] = weather(st.commit(), part_name)
	var mi = MeshInstance3D.new()
	mi.name = part_name
	mi.mesh = _mesh_cache[cache_key]
	mi.material_override = material()
	mi.position = position
	parent.add_child(mi)
	return mi


static func set_paint(look: Dictionary, fallback: String):
	_palette = PALETTES.get(look.get("palette", fallback), PALETTES[fallback])
	_pattern = look.get("pattern", "blotch" if _palette.size() > 1 else "plain")
	_pattern_scale = float(look.get("pattern_scale", 9.0))
	_seed = float(hash(look.get("palette", fallback) + str(look.get("seed", 0))) % 1000) * 0.37


# ------------------------------------------------------------
# Paint: camouflage chosen per face from its position
# ------------------------------------------------------------

static func noise(p: Vector3) -> float:
	var s = _pattern_scale
	var v = sin(p.x * s * 1.7 + _seed) * cos(p.z * s * 1.3 - _seed * 0.7) + sin((p.x + p.z) * s * 0.9 + p.y * s * 2.1 + _seed * 1.3) * 0.6
	return v


static func camo_at(p: Vector3) -> Color:
	if _palette.size() == 1 or _pattern == "plain":
		return _palette[0]
	match _pattern:
		"stripes":
			var v = sin((p.x * 0.6 + p.z) * _pattern_scale * 1.4 + sin(p.y * 20.0 + _seed) * 0.8 + _seed)
			if v > 0.55 and _palette.size() > 2:
				return _palette[2]
			return _palette[1] if v > -0.1 else _palette[0]
		"digital":
			var q = Vector3(floor(p.x * 40.0), floor(p.y * 40.0), floor(p.z * 40.0))
			var v = noise(q / 40.0) + sin(q.x * 12.9898 + q.z * 78.233 + q.y * 37.7) * 0.35
			if v > 0.65 and _palette.size() > 2:
				return _palette[2]
			return _palette[1] if v > 0.0 else _palette[0]
		_:
			var v = noise(p)
			if v > 0.7 and _palette.size() > 2:
				return _palette[2]
			return _palette[1] if v > 0.05 else _palette[0]


# A color: "camo" for the paint scheme, or a fixed Color.
static func pick(color, p: Vector3) -> Color:
	if color is Color:
		return color
	if color is String and color == "camo":
		return camo_at(p)
	if color is String and color == "camo_dark":
		return camo_at(p).darkened(0.2)
	if color is String and color == "camo_light":
		return camo_at(p).lightened(0.08)
	return Color.MAGENTA


# ------------------------------------------------------------
# Geometry helpers (all faces oriented outward automatically)
# ------------------------------------------------------------

static func face(st: SurfaceTool, xf: Transform3D, pts: Array, color, inside: Vector3, shade := 0.0):
	if pts.size() < 3:
		return
	var w = []
	for p in pts:
		w.append(xf * p)
	var center = Vector3.ZERO
	for p in w:
		center += p
	center /= w.size()
	var n = (w[2] - w[0]).cross(w[1] - w[0])
	if n.length() < 1e-9 and w.size() > 3:
		n = (w[3] - w[0]).cross(w[2] - w[0])
	var outward = center - xf * inside
	if n.dot(outward) < 0:
		w.reverse()
		n = -n
	n = n.normalized()
	var light = max(n.y, 0.0) * 0.06
	var dark = max(-n.y, 0.0) * 0.25 + shade
	if color is Color:
		var c = color.lightened(light).darkened(dark)
		for i in range(1, w.size() - 1):
			for p in [w[0], w[i], w[i + 1]]:
				st.set_normal(n)
				st.set_color(c)
				st.add_vertex(p)
		return
	# Painted faces are split into small triangles so the camouflage
	# pattern can follow the shape.
	for i in range(1, w.size() - 1):
		paint_tri(st, w[0], w[i], w[i + 1], n, color, light, dark, 0)


static func paint_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3, color, light: float, dark: float, depth: int):
	var ab = a.distance_to(b)
	var bc = b.distance_to(c)
	var ca = c.distance_to(a)
	var longest = max(ab, max(bc, ca))
	if longest > 0.045 and depth < 6:
		# Split the longest edge.
		if ab >= bc and ab >= ca:
			var m = (a + b) / 2.0
			paint_tri(st, a, m, c, n, color, light, dark, depth + 1)
			paint_tri(st, m, b, c, n, color, light, dark, depth + 1)
		elif bc >= ca:
			var m = (b + c) / 2.0
			paint_tri(st, a, b, m, n, color, light, dark, depth + 1)
			paint_tri(st, a, m, c, n, color, light, dark, depth + 1)
		else:
			var m = (c + a) / 2.0
			paint_tri(st, a, b, m, n, color, light, dark, depth + 1)
			paint_tri(st, m, b, c, n, color, light, dark, depth + 1)
		return
	var col = pick(color, (a + b + c) / 3.0).lightened(light).darkened(dark)
	for p in [a, b, c]:
		st.set_normal(n)
		st.set_color(col)
		st.add_vertex(p)


# Flat double-sided surface (wings, fins, rotor blades are thin solids
# instead, but decals use this).
static func decal(st: SurfaceTool, xf: Transform3D, pts: Array, color: Color, up := Vector3.UP):
	var w = []
	for p in pts:
		w.append(xf * p)
	var n = (w[2] - w[0]).cross(w[1] - w[0])
	var wn = (xf.basis * up).normalized()
	if n.dot(wn) < 0:
		w.reverse()
	for i in range(1, w.size() - 1):
		for p in [w[0], w[i], w[i + 1]]:
			st.set_normal(wn)
			st.set_color(color)
			st.add_vertex(p)


# Convex solid between two rings of points (same count): bottom and top.
static func solid(st: SurfaceTool, xf: Transform3D, bottom: Array, top: Array, color, cap_bottom := true, cap_top := true):
	var inside = Vector3.ZERO
	for p in bottom + top:
		inside += p
	inside /= (bottom.size() + top.size())
	var n = bottom.size()
	for i in n:
		var j = (i + 1) % n
		face(st, xf, [bottom[i], bottom[j], top[j], top[i]], color, inside)
	if cap_bottom:
		face(st, xf, bottom, color, inside)
	if cap_top:
		face(st, xf, top, color, inside)


# Prism from a top-view outline (Vector2 x, z), from y0 up by h. The top
# outline is scaled by top_scale around (0, z_center) and shifted.
static func prism(st: SurfaceTool, xf: Transform3D, outline: Array, y0: float, h: float, color,
		top_scale := 1.0, top_shift := Vector2.ZERO):
	var cz = 0.0
	for p in outline:
		cz += p.y
	cz /= outline.size()
	var bottom = []
	var top = []
	for p in outline:
		bottom.append(Vector3(p.x, y0, p.y))
		top.append(Vector3(p.x * top_scale + top_shift.x, y0 + h, cz + (p.y - cz) * top_scale + top_shift.y))
	solid(st, xf, bottom, top, color)


# Side profile (Vector2 z, y) pushed out to the full width (x from -w/2 to w/2).
static func extrude_x(st: SurfaceTool, xf: Transform3D, profile: Array, width: float, color, top_inset := 0.0):
	var left = []
	var right = []
	var hw = width / 2.0
	var max_y = -INF
	var min_y = INF
	for p in profile:
		max_y = max(max_y, p.y)
		min_y = min(min_y, p.y)
	for p in profile:
		var k = 0.0
		if max_y > min_y:
			k = (p.y - min_y) / (max_y - min_y)
		var inset = top_inset * k
		left.append(Vector3(-hw + inset, p.y, p.x))
		right.append(Vector3(hw - inset, p.y, p.x))
	solid(st, xf, left, right, color)


static func box(st: SurfaceTool, xf: Transform3D, center: Vector3, size: Vector3, color, taper := 0.0):
	var h = size / 2.0
	var outline = [Vector2(-h.x, -h.z), Vector2(h.x, -h.z), Vector2(h.x, h.z), Vector2(-h.x, h.z)]
	var local = xf * Transform3D(Basis(), Vector3(center.x, 0, center.z))
	prism(st, local, outline, center.y - h.y, size.y, color, 1.0 - taper)


# Cylinder along an axis. `axis` is "x", "y" or "z" (z = toward -Z from start).
static func cyl(st: SurfaceTool, xf: Transform3D, start: Vector3, r0: float, length: float, color, sides := 10,
		axis := "z", r1 := -1.0, smooth := true):
	if r1 < 0:
		r1 = r0
	var basis = Basis()
	match axis:
		"x":
			basis = Basis(Vector3.UP, PI / 2.0)       # -z -> -x... we want +x
			basis = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
		"y":
			basis = Basis(Vector3.RIGHT, PI / 2.0)
	var full = xf * Transform3D(basis, start)
	var ring0 = []
	var ring1 = []
	for i in sides:
		var a = TAU * i / sides
		ring0.append(Vector3(cos(a) * r0, sin(a) * r0, 0))
		ring1.append(Vector3(cos(a) * r1, sin(a) * r1, -length))
	var mid = Vector3(0, 0, -length / 2.0)
	for i in sides:
		var j = (i + 1) % sides
		if smooth:
			smooth_quad(st, full, ring0[i], ring0[j], ring1[j], ring1[i],
				Vector3(ring0[i].x, ring0[i].y, 0).normalized(), Vector3(ring0[j].x, ring0[j].y, 0).normalized(), color, mid)
		else:
			face(st, full, [ring0[i], ring0[j], ring1[j], ring1[i]], color, mid)
	face(st, full, ring0, color, mid, 0.05)
	if r1 > 0.0005:
		face(st, full, ring1, color, mid)


static func smooth_quad(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, na: Vector3, nb: Vector3, color, inside: Vector3):
	var wa = xf * a
	var wb = xf * b
	var wc = xf * c
	var wd = xf * d
	var wna = (xf.basis * na).normalized()
	var wnb = (xf.basis * nb).normalized()
	var center = (wa + wb + wc + wd) / 4.0
	var col = pick(color, center)
	var verts = [[wa, wna], [wb, wnb], [wc, wnb], [wd, wna]]
	var n = (wc - wa).cross(wb - wa)
	if n.dot(center - xf * inside) < 0:
		verts.reverse()
	for tri in [[0, 1, 2], [0, 2, 3]]:
		for k in tri:
			st.set_normal(verts[k][1])
			st.set_color(pick(color, verts[k][0]) if not (color is Color) else col)
			st.add_vertex(verts[k][0])


# Smooth body made of elliptical cross-sections along Z.
# sections: [[z, center_y, half_width, half_height], ...] front to back.
# A half size of 0 closes the end to a point.
static func loft(st: SurfaceTool, xf: Transform3D, sections: Array, color, sides := 12, flat_bottom := 0.0):
	var rings = []
	for s in sections:
		var ring = []
		for i in sides:
			var a = TAU * i / sides
			var y = sin(a) * s[3]
			if flat_bottom > 0.0 and y < -s[3] * (1.0 - flat_bottom):
				y = -s[3] * (1.0 - flat_bottom)
			ring.append(Vector3(cos(a) * s[2], s[1] + y, s[0]))
		rings.append(ring)
	for r in range(rings.size() - 1):
		var s0 = sections[r]
		var s1 = sections[r + 1]
		var mid = Vector3(0, (s0[1] + s1[1]) / 2.0, (s0[0] + s1[0]) / 2.0)
		for i in sides:
			var j = (i + 1) % sides
			var ai = TAU * i / sides
			var aj = TAU * j / sides
			var ni = Vector3(cos(ai) / max(s0[2], 0.001), sin(ai) / max(s0[3], 0.001), 0).normalized()
			var nj = Vector3(cos(aj) / max(s0[2], 0.001), sin(aj) / max(s0[3], 0.001), 0).normalized()
			smooth_quad(st, xf, rings[r][i], rings[r][j], rings[r + 1][j], rings[r + 1][i], ni, nj, color, mid)
	# Caps for open ends.
	var first = sections[0]
	if first[2] > 0.0005 and first[3] > 0.0005:
		face(st, xf, rings[0], color, Vector3(0, first[1], first[0] + 0.01))
	var last = sections[sections.size() - 1]
	if last[2] > 0.0005 and last[3] > 0.0005:
		face(st, xf, rings[rings.size() - 1], color, Vector3(0, last[1], last[0] - 0.01))


# Thin surface with thickness, from a top-view outline (wings, fins).
static func plate(st: SurfaceTool, xf: Transform3D, outline: Array, thickness: float, color):
	var bottom = []
	var top = []
	for p in outline:
		bottom.append(Vector3(p.x, -thickness / 2.0, p.y))
		top.append(Vector3(p.x, thickness / 2.0, p.y))
	solid(st, xf, bottom, top, color)


static func sphere(st: SurfaceTool, xf: Transform3D, center: Vector3, radius: Vector3, color, rings := 6, sides := 10):
	for r in rings:
		var v0 = PI * r / rings - PI / 2.0
		var v1 = PI * (r + 1) / rings - PI / 2.0
		for i in sides:
			var a0 = TAU * i / sides
			var a1 = TAU * (i + 1) / sides
			var d00 = Vector3(cos(v0) * cos(a0), sin(v0), cos(v0) * sin(a0))
			var d01 = Vector3(cos(v0) * cos(a1), sin(v0), cos(v0) * sin(a1))
			var d10 = Vector3(cos(v1) * cos(a0), sin(v1), cos(v1) * sin(a0))
			var d11 = Vector3(cos(v1) * cos(a1), sin(v1), cos(v1) * sin(a1))
			var pts = [center + d00 * radius, center + d01 * radius, center + d11 * radius, center + d10 * radius]
			var ns = [d00, d01, d11, d10]
			var wp = []
			var wn = []
			for k in 4:
				wp.append(xf * pts[k])
				wn.append((xf.basis * (ns[k] / radius)).normalized())
			var c = pick(color, (wp[0] + wp[2]) / 2.0)
			var order = [0, 1, 2, 3]
			var n = (wp[2] - wp[0]).cross(wp[1] - wp[0])
			if n.dot(wn[0] + wn[2]) < 0:
				order = [3, 2, 1, 0]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				for k in tri:
					st.set_normal(wn[order[k]])
					st.set_color(c)
					st.add_vertex(wp[order[k]])


static func f(d: Dictionary, key: String, default_value: float) -> float:
	return float(d.get(key, default_value))


static func b(d: Dictionary, key: String, default_value := false) -> bool:
	return bool(d.get(key, default_value))


# ------------------------------------------------------------
# Ground vehicles: tanks, IFVs, APCs, artillery, launchers, trucks
# ------------------------------------------------------------

static func build_ground(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "nato")
	var gear = look.get("gear", "tracks")
	var L = f(look, "L", 0.5)
	var W = f(look, "W", 0.24)
	var H = f(look, "H", 0.09)
	var clear = f(look, "clear", 0.035 if gear == "tracks" else 0.05)
	var hull_top = clear + H

	var I = Transform3D()
	var hull_fill = func(st):
		if gear == "truck":
			build_truck_hull(st, look, L, W, H, clear, nation_color)
		else:
			build_hull(st, look, L, W, H, clear, gear, nation_color)
		if gear == "tracks":
			build_tracks(st, look, L, W, clear)
		else:
			build_wheels(st, look, L, W, clear, gear)
		# Recognition panel in the nation's color.
		if not b(look, "no_panel"):
			var pz = f(look, "panel_z", L * 0.5 - 0.035)
			var py = hull_top + 0.002 if gear != "truck" else f(look, "panel_y", hull_top + 0.002)
			decal(st, I, [Vector3(-0.026, py, pz - 0.018), Vector3(0.026, py, pz - 0.018), Vector3(0.026, py, pz + 0.018), Vector3(-0.026, py, pz + 0.018)], nation_color.darkened(0.15))
	add_part(root, key, "Hull", hull_fill)

	var turret_look = look.get("turret", {})
	if turret_look.is_empty():
		return
	var t_type = turret_look.get("type", "slab")
	var tz = f(turret_look, "z", 0.0)
	var ty = f(turret_look, "y", hull_top)
	var turret = Node3D.new()
	turret.name = "Turret"
	turret.position = Vector3(f(turret_look, "x", 0.0), ty, tz)
	root.add_child(turret)
	var turret_fill = func(st):
		build_turret(st, look, turret_look, t_type, nation_color)
	add_part(turret, key, "TurretBody", turret_fill)

	var gun_look = look.get("gun", {})
	if not gun_look.is_empty():
		var gun = Node3D.new()
		gun.name = "Gun"
		gun.position = Vector3(f(gun_look, "x", 0.0), f(gun_look, "y", f(turret_look, "h", 0.06) * 0.5), f(gun_look, "z", -f(turret_look, "l", 0.2) * 0.45))
		gun.rotation.x = deg_to_rad(f(gun_look, "elev", 0.0))
		turret.add_child(gun)
		var gun_fill = func(st):
			build_gun(st, gun_look)
		add_part(gun, key, "GunBarrel", gun_fill)

	var launcher = look.get("launcher", {})
	if not launcher.is_empty():
		var lnode = Node3D.new()
		lnode.name = "Launcher"
		# Raise the front (-Z) end; lift the pivot so the rear end stays clear of the deck.
		var elev = deg_to_rad(f(launcher, "elev", 30.0))
		var lift = f(launcher, "len", 0.25) * 0.42 * sin(elev)
		lnode.position = Vector3(f(launcher, "x", 0.0), f(launcher, "y", 0.03) + lift, f(launcher, "z", 0.0))
		lnode.rotation.x = elev
		turret.add_child(lnode)
		var launcher_fill = func(st):
			build_launcher(st, launcher)
		add_part(lnode, key, "LauncherBody", launcher_fill)

	var radar = turret_look.get("radar", "")
	if radar != "":
		var rnode = Node3D.new()
		rnode.name = "Radar"
		rnode.position = Vector3(0, f(turret_look, "h", 0.06) + 0.02, f(turret_look, "radar_z", f(turret_look, "l", 0.2) * 0.3))
		turret.add_child(rnode)
		var radar_fill = func(st):
			build_radar(st, radar)
		add_part(rnode, key, "RadarDish", radar_fill)


static func build_hull(st: SurfaceTool, look: Dictionary, L: float, W: float, H: float, clear: float, gear: String, nation_color: Color):
	var I = Transform3D()
	var hl = L / 2.0
	var glacis = f(look, "glacis", 0.3) * L
	var lower = f(look, "lower", 0.45)       # lower front plate height share
	var rear = f(look, "rear", 0.06) * L
	var top = clear + H
	var nose = look.get("nose", "wedge")
	var profile = []
	match nose:
		"boat":   # wheeled APC: V-nose
			profile = [Vector2(-hl, clear + H * 0.55), Vector2(-hl + glacis * 0.25, clear), Vector2(hl - rear, clear),
				Vector2(hl, clear + H * 0.35), Vector2(hl, top), Vector2(-hl + glacis, top)]
		"flat":
			profile = [Vector2(-hl, clear), Vector2(hl, clear), Vector2(hl, top), Vector2(-hl + glacis * 0.3, top), Vector2(-hl, top - H * 0.2)]
		_:
			profile = [Vector2(-hl, clear + H * lower), Vector2(-hl + L * 0.05, clear), Vector2(hl - rear, clear),
				Vector2(hl, clear + H * 0.3), Vector2(hl, top), Vector2(-hl + glacis, top)]
	var body_w = W * (0.64 if gear == "tracks" else 0.86)
	extrude_x(st, I, profile, body_w, "camo", f(look, "hull_inset", 0.01))
	# Sponsons / fenders over the tracks or wheels.
	var fender_w = (W - body_w) / 2.0 + 0.004
	for sx in ([-1.0, 1.0] if gear == "tracks" else []):
		var cx = sx * (body_w / 2.0 + fender_w / 2.0 - 0.004)
		var fz0 = -hl + (glacis * 0.55 if nose != "flat" else 0.02)
		box(st, I, Vector3(cx, top - 0.006, (fz0 + hl) / 2.0), Vector3(fender_w, 0.012, hl - fz0), "camo")
		if gear == "tracks" and b(look, "skirt", true):
			var sk_h = f(look, "skirt_h", 0.045)
			var sk = Vector3(cx + sx * fender_w * 0.42, top - 0.012 - sk_h / 2.0, (fz0 + hl) / 2.0 + 0.005)
			box(st, I, sk, Vector3(0.008, sk_h, hl - fz0 - 0.02), "camo_dark")
			# Skirt panel seams.
			var panels = int(f(look, "skirt_panels", 5))
			for k in range(1, panels):
				var z = fz0 + (hl - fz0) * k / panels
				box(st, I, Vector3(sk.x + sx * 0.0045, sk.y, z), Vector3(0.001, sk_h * 0.9, 0.003), DARK)
	# Engine deck grilles.
	var engine_front = look.get("engine", "rear") == "front"
	var gz = -hl + glacis + 0.03 if engine_front else hl - L * 0.3
	for k in 4:
		box(st, I, Vector3(0, top + 0.0015, gz + k * 0.018), Vector3(body_w * 0.5, 0.003, 0.008), "camo_dark")
	# Headlights and tow hooks.
	for sx in [-1.0, 1.0]:
		box(st, I, Vector3(sx * body_w * 0.38, top - 0.008, -hl + glacis * 0.3), Vector3(0.014, 0.012, 0.012), STEEL)
		box(st, I, Vector3(sx * body_w * 0.3, clear + H * 0.25, hl + 0.004), Vector3(0.012, 0.012, 0.01), STEEL)
	# Driver's hatch.
	var dz = -hl + glacis + 0.02
	if engine_front:
		dz = -hl + glacis + 0.08
	cyl(st, I, Vector3(-body_w * 0.15, top, dz), 0.018, 0.006, "camo_light", 10, "y")
	# Explosive reactive armor bricks on the glacis.
	if b(look, "era"):
		var rows = 2
		for r in rows:
			for c in 6:
				var x = -body_w * 0.4 + c * body_w * 0.8 / 5.0
				var z = -hl + glacis * (0.25 + r * 0.4)
				var y = clear + H * lower + (top - clear - H * lower) * (0.3 + r * 0.4)
				box(st, I, Vector3(x, y + 0.004, z), Vector3(body_w * 0.13, 0.008, glacis * 0.3), "camo_light")
	# Rear stowage / jerrycans.
	if b(look, "stowage", true):
		box(st, I, Vector3(body_w * 0.28, top - H * 0.35, hl + 0.01), Vector3(0.05, H * 0.45, 0.018), "camo_dark")
	# Troop door for APCs / IFVs.
	if b(look, "rear_door"):
		box(st, I, Vector3(0, clear + H * 0.5, hl + 0.002), Vector3(body_w * 0.45, H * 0.7, 0.004), "camo_dark")
	# Slat armor cage.
	if b(look, "slat"):
		for sx in [-1.0, 1.0]:
			for k in 8:
				var z = -hl * 0.4 + k * (hl * 1.3) / 7.0
				box(st, I, Vector3(sx * (W / 2.0 + 0.012), top - 0.025, z), Vector3(0.003, 0.05, 0.003), STEEL)
			box(st, I, Vector3(sx * (W / 2.0 + 0.012), top - 0.002, hl * 0.25), Vector3(0.003, 0.003, hl * 1.3), STEEL)


static func build_tracks(st: SurfaceTool, look: Dictionary, L: float, W: float, clear: float):
	var I = Transform3D()
	var hl = L / 2.0
	var n = int(f(look, "wheels", 6))
	var wr = f(look, "wheel_r", 0.032)
	var tw = W * 0.18          # track width
	var body_w = W * 0.64
	var front_up = f(look, "track_front", 0.05)
	for sx in [-1.0, 1.0]:
		var cx = sx * (body_w / 2.0 + tw / 2.0)
		# Track run as a side profile: low under the wheels, rising to the
		# idler and sprocket.
		var profile = [
			Vector2(-hl + 0.005, clear + front_up * 0.6), Vector2(-hl + 0.04, 0.0), Vector2(hl - 0.04, 0.0),
			Vector2(hl - 0.002, clear + 0.01), Vector2(hl - 0.02, clear + 0.035), Vector2(-hl + 0.03, clear + 0.04)]
		var xf = Transform3D(Basis(), Vector3(cx, 0, 0))
		extrude_x(st, xf, profile, tw, RUBBER)
		# Track grousers (shoes) along the bottom.
		for k in 18:
			var z = -hl + 0.05 + k * (L - 0.1) / 17.0
			box(st, I, Vector3(cx, 0.003, z), Vector3(tw * 1.02, 0.006, 0.006), Color(0.14, 0.14, 0.13))
		# Road wheels on the outside face.
		var x_out = cx + sx * (tw / 2.0 + 0.001)
		for k in n:
			var z = -hl + 0.06 + k * (L - 0.12) / max(n - 1, 1)
			var wheel_xf = Transform3D(Basis(), Vector3(x_out, wr, z))
			cyl(st, wheel_xf, Vector3(0, 0, 0), wr, 0.006 * sx, STEEL, 12, "x")
			cyl(st, wheel_xf, Vector3(0.006 * sx, 0, 0), wr * 0.45, 0.004 * sx, Color(0.3, 0.3, 0.28), 8, "x")
		# Drive sprocket and idler.
		for z in [hl - 0.03, -hl + 0.035]:
			cyl(st, Transform3D(Basis(), Vector3(x_out, clear + 0.012, z)), Vector3.ZERO, wr * 0.8, 0.006 * sx, STEEL, 10, "x")


static func build_wheels(st: SurfaceTool, look: Dictionary, L: float, W: float, clear: float, gear: String):
	var hl = L / 2.0
	var axles = int(f(look, "axles", 4))
	var wr = f(look, "wheel_r", 0.04)
	var front = f(look, "axle_front", -hl + 0.07)
	var back = f(look, "axle_back", hl - 0.07)
	var axle_list = look.get("axle_z", [])
	if axle_list.is_empty():
		for k in axles:
			axle_list.append(front + k * (back - front) / max(axles - 1, 1))
	var body_w = W * (0.86 if gear != "truck" else 0.9)
	for z in axle_list:
		for sx in [-1.0, 1.0]:
			var x = sx * (body_w / 2.0 - wr * 0.35)
			var xf = Transform3D(Basis(), Vector3(x, wr, float(z)))
			cyl(st, xf, Vector3(-0.018 * sx, 0, 0), wr, 0.036 * sx, RUBBER, 14, "x")
			cyl(st, xf, Vector3(0.018 * sx, 0, 0), wr * 0.55, 0.003 * sx, Color(0.3, 0.31, 0.27), 10, "x")
			cyl(st, xf, Vector3(0.021 * sx, 0, 0), wr * 0.2, 0.004 * sx, STEEL, 6, "x")


# Truck: cab up front, chassis rails, and a flat bed or box behind.
static func build_truck_hull(st: SurfaceTool, look: Dictionary, L: float, W: float, H: float, clear: float, nation_color: Color):
	var I = Transform3D()
	var hl = L / 2.0
	var cab_l = f(look, "cab_l", 0.13)
	var cab_h = f(look, "cab_h", 0.1)
	var cab_style = look.get("cab", "cabover")
	var cw = W * 0.9
	# Chassis.
	box(st, I, Vector3(0, clear + 0.012, 0), Vector3(cw * 0.6, 0.024, L * 0.96), DARK)
	# Cab.
	var c0 = -hl
	var c1 = -hl + cab_l
	if cab_style == "bonnet":
		var bonnet = [Vector2(c0, clear), Vector2(c0 + cab_l * 0.45, clear), Vector2(c0 + cab_l * 0.45, clear + cab_h * 0.6),
			Vector2(c0, clear + cab_h * 0.55)]
		extrude_x(st, I, bonnet, cw * 0.85, "camo")
		var cabin = [Vector2(c0 + cab_l * 0.45, clear), Vector2(c1, clear), Vector2(c1, clear + cab_h),
			Vector2(c0 + cab_l * 0.6, clear + cab_h), Vector2(c0 + cab_l * 0.45, clear + cab_h * 0.6)]
		extrude_x(st, I, cabin, cw, "camo", 0.01)
		box(st, I, Vector3(0, clear + cab_h * 0.78, c0 + cab_l * 0.52), Vector3(cw * 0.86, cab_h * 0.3, 0.004), GLASS)
	else:
		var cabin = [Vector2(c0, clear + 0.01), Vector2(c1, clear), Vector2(c1, clear + cab_h), Vector2(c0 + 0.02, clear + cab_h),
			Vector2(c0, clear + cab_h * 0.75)]
		extrude_x(st, I, cabin, cw, "camo", 0.008)
		box(st, I, Vector3(0, clear + cab_h * 0.72, c0 + 0.006), Vector3(cw * 0.86, cab_h * 0.3, 0.004), GLASS)
		for sx in [-1.0, 1.0]:
			box(st, I, Vector3(sx * (cw / 2.0 + 0.002), clear + cab_h * 0.72, c0 + cab_l * 0.4), Vector3(0.003, cab_h * 0.28, cab_l * 0.4), GLASS)
	# Grille and bumper.
	box(st, I, Vector3(0, clear + 0.01, c0 - 0.004), Vector3(cw * 0.9, 0.018, 0.01), DARK)
	# Bed / rear body.
	var bed = look.get("bed", "flat")
	var bed_y = clear + 0.03
	match bed:
		"box":
			box(st, I, Vector3(0, bed_y + H * 0.5, (c1 + hl) / 2.0 + 0.005), Vector3(cw, H, hl - c1 - 0.01), "camo", 0.02)
		"tanker":
			# Fuel tank: a long cylinder with end caps and a walkway.
			var tank_len = hl - c1 - 0.02
			cyl(st, I, Vector3(0, bed_y + cw * 0.3, hl - 0.012), cw * 0.3, tank_len - 0.01, "camo", 14)
			box(st, I, Vector3(0, bed_y + cw * 0.61, (c1 + hl) / 2.0), Vector3(cw * 0.2, 0.004, tank_len * 0.8), STEEL)
			box(st, I, Vector3(0, bed_y + 0.006, (c1 + hl) / 2.0), Vector3(cw, 0.012, tank_len), "camo_dark")
		"cargo":
			# Covered cargo bed (tarp over hoops) with crates at the tail.
			var cargo_len = hl - c1 - 0.02
			box(st, I, Vector3(0, bed_y + 0.008, (c1 + hl) / 2.0), Vector3(cw, 0.016, cargo_len), "camo_dark")
			box(st, I, Vector3(0, bed_y + 0.016 + H * 0.45, (c1 + hl) / 2.0), Vector3(cw * 0.96, H * 0.9, cargo_len * 0.96), "camo_light", 0.03)
		"armored":
			var prof = [Vector2(c1 + 0.005, bed_y), Vector2(hl, bed_y), Vector2(hl, bed_y + H), Vector2(c1 + 0.03, bed_y + H)]
			extrude_x(st, I, prof, cw, "camo", 0.012)
		_:
			box(st, I, Vector3(0, bed_y + 0.008, (c1 + hl) / 2.0 + 0.005), Vector3(cw, 0.016, hl - c1 - 0.01), "camo")
			# Mudguards.
			for sx in [-1.0, 1.0]:
				box(st, I, Vector3(sx * cw * 0.47, bed_y - 0.004, (c1 + hl) / 2.0 + 0.01), Vector3(cw * 0.08, 0.006, hl - c1 - 0.03), "camo_dark")
	# Stabilizer jacks for artillery / launchers.
	if b(look, "jacks"):
		for sx in [-1.0, 1.0]:
			for z in [c1 + 0.02, hl - 0.03]:
				box(st, I, Vector3(sx * cw * 0.55, clear * 0.6, z), Vector3(0.012, clear * 1.2, 0.012), STEEL)


static func build_turret(st: SurfaceTool, look: Dictionary, t: Dictionary, t_type: String, nation_color: Color):
	var I = Transform3D()
	var l = f(t, "l", 0.22)
	var w = f(t, "w", 0.18)
	var h = f(t, "h", 0.065)
	var taper = f(t, "taper", 0.15)
	var hl = l / 2.0
	var hw = w / 2.0
	match t_type:
		"slab", "wedge", "cast", "box", "spg", "spaa", "ifv", "small", "rear":
			var outline = []
			match t_type:
				"wedge":
					var tip = f(t, "nose", 0.32) * l
					outline = [Vector2(0, -hl - tip), Vector2(hw, -hl + tip * 0.2), Vector2(hw, hl), Vector2(-hw, hl), Vector2(-hw, -hl + tip * 0.2)]
				"cast":
					for i in 12:
						var a = TAU * i / 12.0
						var stretch = 1.0 if sin(a) > 0 else 1.15
						outline.append(Vector2(cos(a) * hw, sin(a) * hl * stretch * (1.0 if sin(a) < 0 else 0.85)))
				"rear":
					outline = [Vector2(-hw * 0.5, -hl - l * 0.25), Vector2(hw * 0.5, -hl - l * 0.25), Vector2(hw, -hl + l * 0.15),
						Vector2(hw, hl), Vector2(-hw, hl), Vector2(-hw, -hl + l * 0.15)]
				_:
					var cham = f(t, "chamfer", 0.25)
					outline = [Vector2(-hw * (1.0 - cham), -hl), Vector2(hw * (1.0 - cham), -hl), Vector2(hw, -hl + l * cham * 0.5),
						Vector2(hw, hl), Vector2(-hw, hl), Vector2(-hw, -hl + l * cham * 0.5)]
			var top_scale = 1.0 - taper
			prism(st, I, outline, 0.0, h, "camo", top_scale, Vector2(0, f(t, "top_shift", 0.01)))
			# Turret ring.
			cyl(st, I, Vector3(0, 0, 0), min(hw, hl) * 0.8, 0.008, "camo_dark", 14, "y", -1.0, true)
			# Bustle rack at the back.
			if b(t, "bustle", t_type in ["slab", "wedge", "cast"]):
				box(st, I, Vector3(0, h * 0.5, hl + 0.02), Vector3(w * 0.78, h * 0.34, 0.036), "camo", 0.1)
				for k in 3:
					box(st, I, Vector3(-w * 0.3 + k * w * 0.3, h * 0.6, hl + 0.044), Vector3(0.003, h * 0.5, 0.003), STEEL)
			# Mantlet.
			if t_type in ["slab", "wedge", "cast", "rear", "spg"]:
				var mant_w = f(t, "mantlet_w", 0.06)
				box(st, I, Vector3(f(look.get("gun", {}), "x", 0.0), h * 0.5, -hl - 0.012), Vector3(mant_w, h * 0.6, 0.03), "camo_dark", 0.15)
			# Commander's cupola and sight.
			if b(t, "cupola", t_type != "small"):
				var cx = f(t, "cupola_x", hw * 0.45)
				cyl(st, I, Vector3(cx, h, hl * 0.15), 0.022, 0.016, "camo", 12, "y", 0.02)
				cyl(st, I, Vector3(cx, h + 0.016, hl * 0.15), 0.019, 0.003, "camo_light", 12, "y")
			if b(t, "sight", true):
				box(st, I, Vector3(-hw * 0.45, h + 0.012, -hl * 0.35), Vector3(0.026, 0.024, 0.028), "camo_dark")
				box(st, I, Vector3(-hw * 0.45, h + 0.012, -hl * 0.35 - 0.014), Vector3(0.02, 0.016, 0.002), GLASS)
			# Remote weapon station on the roof.
			if b(t, "rws"):
				var rx = f(t, "rws_x", hw * 0.4)
				box(st, I, Vector3(rx, h + 0.012, 0.0), Vector3(0.03, 0.022, 0.035), STEEL)
				cyl(st, I, Vector3(rx, h + 0.016, -0.016), 0.004, 0.05, DARK, 6)
			# Smoke grenade launchers either side.
			if b(t, "smoke", t_type in ["slab", "wedge", "cast", "rear", "ifv"]):
				for sx in [-1.0, 1.0]:
					for k in 3:
						var sm = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(25)), Vector3(sx * (hw - 0.004), h * 0.65, -hl * 0.2 + k * 0.014))
						cyl(st, sm, Vector3.ZERO, 0.005, 0.016, DARK, 6)
			# ERA on the turret.
			if b(look, "era"):
				for sx in [-1.0, 1.0]:
					for k in 3:
						box(st, I, Vector3(sx * hw * 0.55, h + 0.004, -hl * 0.75 + k * 0.022), Vector3(hw * 0.5, 0.008, 0.018), "camo_light")
			# Side-mounted missile box (TOW, Kornet, ...).
			if b(t, "atgm"):
				var ax = f(t, "atgm_x", -hw - 0.02)
				box(st, I, Vector3(ax, h * 0.75, 0.0), Vector3(0.03, 0.035, 0.08), "camo_dark")
				box(st, I, Vector3(ax, h * 0.75, -0.041), Vector3(0.024, 0.028, 0.002), DARK)
			# Antennas.
			for k in int(f(t, "antennas", 2)):
				var ax2 = hw * (0.7 - k * 1.4)
				cyl(st, I, Vector3(ax2, h, hl * 0.8), 0.0018, 0.12, DARK, 4, "y", 0.001)
		"open":
			# Open gun mount (CAESAR, Giatsint): a cradle and shield.
			box(st, I, Vector3(0, h * 0.4, 0), Vector3(w * 0.5, h * 0.8, l * 0.5), STEEL)
			box(st, I, Vector3(0, h * 0.8, -l * 0.15), Vector3(w * 0.7, h * 0.5, 0.008), "camo")
		"rws":
			box(st, I, Vector3(0, 0.014, 0), Vector3(0.04, 0.028, 0.045), STEEL)
			box(st, I, Vector3(0.02, 0.02, -0.01), Vector3(0.012, 0.014, 0.016), GLASS)
		"pedestal":
			cyl(st, I, Vector3(0, 0, 0), 0.03, f(t, "h", 0.03), "camo_dark", 10, "y")
		"none":
			pass


static func build_gun(st: SurfaceTool, g: Dictionary):
	var I = Transform3D()
	var length = f(g, "len", 0.3)
	var r = f(g, "r", 0.011)
	var twin = f(g, "twin", 0.0)
	var offsets = [0.0] if twin <= 0.0 else [-twin, twin]
	for ox in offsets:
		var xf = Transform3D(Basis(), Vector3(ox, 0, 0))
		# Barrel tapers slightly toward the muzzle.
		cyl(st, xf, Vector3.ZERO, r * 1.25, length * 0.35, "camo_dark", 10, "z", r)
		cyl(st, xf, Vector3(0, 0, -length * 0.35), r, length * 0.65, "camo_dark", 10)
		if b(g, "evac"):
			cyl(st, xf, Vector3(0, 0, -length * 0.5), r * 1.7, length * 0.09, "camo_dark", 10)
		if b(g, "sleeve"):
			for k in 3:
				cyl(st, xf, Vector3(0, 0, -length * (0.2 + k * 0.22)), r * 1.35, 0.006, "camo", 10)
		if b(g, "brake"):
			box(st, xf, Vector3(0, 0, -length - 0.012), Vector3(r * 3.0, r * 1.8, 0.026), STEEL)
		else:
			cyl(st, xf, Vector3(0, 0, -length), r * 1.15, 0.008, STEEL, 10)


static func build_launcher(st: SurfaceTool, ln: Dictionary):
	var I = Transform3D()
	var style = ln.get("style", "box")
	var rows = int(f(ln, "rows", 2))
	var cols = int(f(ln, "cols", 2))
	var tube_r = f(ln, "tube_r", 0.018)
	var length = f(ln, "len", 0.25)
	var spacing = tube_r * 2.2
	var w = cols * spacing + 0.01
	var h = rows * spacing + 0.01
	var pods = int(f(ln, "pods", 1))
	var pod_gap = f(ln, "pod_gap", 0.0)
	for pod in pods:
		var px = 0.0 if pods == 1 else (pod - (pods - 1) / 2.0) * (w + pod_gap)
		match style:
			"tubes":
				# Bundle of open launch tubes (MLRS rockets like Grad, or SAM canisters).
				for rr in rows:
					for cc in cols:
						var x = px - w / 2.0 + 0.005 + spacing * (cc + 0.5)
						var y = -h / 2.0 + 0.005 + spacing * (rr + 0.5)
						cyl(st, I, Vector3(x, y, length / 2.0), tube_r, length, "camo", 8, "z")
						cyl(st, I, Vector3(x, y, -length / 2.0), tube_r * 0.7, 0.002, DARK, 8)
				box(st, I, Vector3(px, -h / 2.0 - 0.006, 0), Vector3(w, 0.01, length * 0.9), STEEL)
			"rails":
				# Missiles on exposed rails (Buk-style).
				for cc in cols:
					var x = px - w / 2.0 + spacing * (cc + 0.5)
					box(st, I, Vector3(x, 0, 0), Vector3(0.008, 0.008, length), STEEL)
					cyl(st, I, Vector3(x, 0.014, length / 2.0), tube_r, length * 0.82, Color(0.82, 0.82, 0.78), 10, "z")
					cyl(st, I, Vector3(x, 0.014, length / 2.0 - length * 0.82), tube_r, length * 0.18, Color(0.82, 0.82, 0.78), 10, "z", 0.0)
					for fin in [-1.0, 1.0]:
						box(st, I, Vector3(x + fin * tube_r * 1.6, 0.014, length * 0.35), Vector3(tube_r * 1.4, 0.003, 0.03), Color(0.75, 0.75, 0.7))
			"pods":
				# Stinger-style pods either side of a small mount.
				for sx in [-1.0, 1.0]:
					var x = px + sx * (w / 2.0 + 0.02)
					box(st, I, Vector3(x, 0, 0), Vector3(w * 0.8, h, length), "camo")
					for rr in rows:
						for cc in cols:
							var tx = x - w * 0.4 + w * 0.8 * (cc + 0.5) / cols
							var ty = -h / 2.0 + h * (rr + 0.5) / rows
							cyl(st, I, Vector3(tx, ty, -length / 2.0 + 0.001), tube_r * 0.7, 0.003, DARK, 8)
				box(st, I, Vector3(px, 0, 0.0), Vector3(0.04, 0.04, 0.05), STEEL)
			_:
				# Closed box launcher with tube ends showing at the front.
				box(st, I, Vector3(px, 0, 0), Vector3(w, h, length), "camo")
				for rr in rows:
					for cc in cols:
						var x = px - w / 2.0 + 0.005 + spacing * (cc + 0.5)
						var y = -h / 2.0 + 0.005 + spacing * (rr + 0.5)
						cyl(st, I, Vector3(x, y, -length / 2.0 + 0.001), tube_r * 0.8, 0.004, DARK, 8)
				# Frame ribs.
				for k in 3:
					box(st, I, Vector3(px, h / 2.0 + 0.002, -length * 0.35 + k * length * 0.35), Vector3(w + 0.004, 0.004, 0.008), "camo_dark")
	# Lifting arm under the launcher.
	if b(ln, "arm", true):
		box(st, I, Vector3(0, -h / 2.0 - 0.02, length * 0.3), Vector3(0.03, 0.04, length * 0.3), STEEL)


static func build_radar(st: SurfaceTool, kind: String):
	var I = Transform3D()
	match kind:
		"dish":
			cyl(st, I, Vector3(0, -0.02, 0), 0.006, 0.03, DARK, 6, "y")
			var dish = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-15)), Vector3(0, 0.03, 0))
			cyl(st, dish, Vector3(0, 0, 0.006), 0.045, 0.014, Color(0.7, 0.72, 0.7), 14, "z", 0.012)
		"panel":
			cyl(st, I, Vector3(0, -0.02, 0), 0.006, 0.03, DARK, 6, "y")
			box(st, I, Vector3(0, 0.035, 0), Vector3(0.1, 0.06, 0.012), "camo")
			box(st, I, Vector3(0, 0.035, -0.007), Vector3(0.09, 0.05, 0.002), Color(0.3, 0.32, 0.3))
		"bar":
			cyl(st, I, Vector3(0, -0.02, 0), 0.006, 0.03, DARK, 6, "y")
			box(st, I, Vector3(0, 0.016, 0), Vector3(0.16, 0.022, 0.016), Color(0.62, 0.64, 0.62))
		_:
			pass


# ------------------------------------------------------------
# Infantry
# ------------------------------------------------------------

static func build_infantry(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "nato")
	var count = int(f(look, "count", 4))
	var head = look.get("headgear", "helmet")
	var launcher = look.get("launcher", "")
	var skin = Color(look.get("skin", "c49a78"))
	var gear_color = Color(look.get("gear_color", "3a3a2c"))
	var slots = [Vector3(-0.1, 0, 0.05), Vector3(0.1, 0, 0.08), Vector3(0.0, 0, -0.1), Vector3(-0.02, 0, 0.17), Vector3(0.16, 0, -0.06)]
	var fill = func(st):
		for i in count:
			var p = slots[i]
			var kneel = i == 1 and b(look, "kneel", true)
			var yaw = (i * 0.37) - 0.3
			var xf = Transform3D(Basis(Vector3.UP, yaw), p)
			build_soldier(st, xf, kneel, head, skin, gear_color, nation_color,
				launcher if i == 0 else ("" if not (i == 2 and look.get("mg", true)) else "mg"))
	add_part(root, key, "Squad", fill)


static func build_soldier(st: SurfaceTool, xf: Transform3D, kneel: bool, head: String, skin: Color, gear: Color, nation_color: Color, weapon: String):
	var hip = 0.075 if not kneel else 0.045
	# Legs.
	for sx in [-1.0, 1.0]:
		if kneel and sx > 0:
			box(st, xf, Vector3(0.016 * sx, 0.012, 0.02), Vector3(0.024, 0.024, 0.06), "camo")
			box(st, xf, Vector3(0.016 * sx, 0.03, -0.012), Vector3(0.024, 0.03, 0.024), "camo")
		else:
			box(st, xf, Vector3(0.016 * sx, hip / 2.0, 0), Vector3(0.024, hip, 0.026), "camo", 0.1)
		box(st, xf, Vector3(0.016 * sx, 0.006, -0.006), Vector3(0.026, 0.012, 0.036), DARK)
	# Torso with plate carrier.
	var torso_y = hip + 0.04
	box(st, xf, Vector3(0, torso_y, 0), Vector3(0.062, 0.08, 0.036), "camo", 0.12)
	box(st, xf, Vector3(0, torso_y + 0.005, -0.004), Vector3(0.066, 0.06, 0.042), gear, 0.1)
	for k in 3:
		box(st, xf, Vector3(-0.02 + k * 0.02, torso_y - 0.012, -0.024), Vector3(0.016, 0.02, 0.01), gear.darkened(0.15))
	# Backpack.
	box(st, xf, Vector3(0, torso_y + 0.005, 0.03), Vector3(0.05, 0.06, 0.03), gear.lightened(0.05), 0.1)
	# Nation patch on the shoulder.
	box(st, xf, Vector3(0.034, torso_y + 0.025, 0), Vector3(0.004, 0.014, 0.014), nation_color)
	# Arms holding the weapon forward.
	for sx in [-1.0, 1.0]:
		var arm = xf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-60)), Vector3(0.036 * sx, torso_y + 0.02, -0.01))
		box(st, arm, Vector3(0, -0.025, 0), Vector3(0.018, 0.05, 0.018), "camo")
	# Head and headgear.
	var head_y = torso_y + 0.062
	sphere(st, xf, Vector3(0, head_y, 0), Vector3(0.018, 0.021, 0.019), skin, 5, 8)
	match head:
		"beret":
			sphere(st, xf, Vector3(0.004, head_y + 0.014, 0.002), Vector3(0.021, 0.009, 0.021), nation_color.darkened(0.3), 3, 8)
		"boonie":
			cyl(st, xf, Vector3(0, head_y + 0.008, 0), 0.032, 0.004, "camo", 12, "y")
			sphere(st, xf, Vector3(0, head_y + 0.012, 0), Vector3(0.02, 0.014, 0.02), "camo", 3, 8)
		"cap":
			sphere(st, xf, Vector3(0, head_y + 0.01, 0), Vector3(0.02, 0.012, 0.02), "camo", 3, 8)
			box(st, xf, Vector3(0, head_y + 0.006, -0.022), Vector3(0.026, 0.003, 0.016), "camo")
		_:
			sphere(st, xf, Vector3(0, head_y + 0.006, 0.001), Vector3(0.024, 0.02, 0.025), "camo_dark", 4, 10)
			box(st, xf, Vector3(0, head_y + 0.024, -0.012), Vector3(0.012, 0.008, 0.008), DARK)
	# Weapon.
	var gun_xf = xf * Transform3D(Basis(), Vector3(0.012, torso_y + 0.012, -0.03))
	match weapon:
		"at":
			# Launcher tube on the shoulder.
			var tube = xf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-4)), Vector3(0.03, head_y - 0.01, 0.06))
			cyl(st, tube, Vector3.ZERO, 0.014, 0.17, Color(0.32, 0.36, 0.26), 10, "z")
			cyl(st, tube, Vector3(0, 0, -0.17), 0.018, 0.03, Color(0.28, 0.31, 0.22), 10, "z")
			box(st, tube, Vector3(-0.018, 0.0, -0.07), Vector3(0.016, 0.02, 0.03), DARK)
		"manpads":
			var tube2 = xf * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(28)), Vector3(0.03, head_y - 0.012, 0.05))
			cyl(st, tube2, Vector3.ZERO, 0.011, 0.16, Color(0.30, 0.33, 0.24), 10, "z")
			box(st, tube2, Vector3(-0.022, 0.0, -0.06), Vector3(0.02, 0.02, 0.012), DARK)
		"mg":
			box(st, gun_xf, Vector3(0, 0, -0.02), Vector3(0.016, 0.022, 0.09), DARK)
			cyl(st, gun_xf, Vector3(0, 0.004, -0.065), 0.004, 0.05, DARK, 6)
			box(st, gun_xf, Vector3(0, -0.016, -0.03), Vector3(0.02, 0.016, 0.02), DARK)
		_:
			box(st, gun_xf, Vector3(0, 0, -0.02), Vector3(0.012, 0.018, 0.08), DARK)
			cyl(st, gun_xf, Vector3(0, 0.003, -0.06), 0.003, 0.035, DARK, 6)
			box(st, gun_xf, Vector3(0, 0.014, -0.02), Vector3(0.008, 0.008, 0.02), DARK)


# ------------------------------------------------------------
# Helicopters
# ------------------------------------------------------------

static func build_heli(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "heli_green")
	var style = look.get("style", "tandem")
	var L = f(look, "L", 0.42)
	var R = f(look, "rotor_r", 0.27)
	var blades = int(f(look, "blades", 4))
	var bw = f(look, "body_w", 0.05)
	var bh = f(look, "body_h", 0.06)
	var hl = L / 2.0
	var fill = func(st):
		var I = Transform3D()
		# Fuselage loft: nose, cockpit, engine bay, tail boom.
		var tail_z = hl + L * 0.42
		var sections = []
		match style:
			"hind":
				sections = [[-hl - 0.02, -0.01, 0.0, 0.0], [-hl, -0.005, bw * 0.55, bh * 0.45], [-hl + 0.06, 0.0, bw * 0.8, bh * 0.65],
					[-hl + 0.14, 0.01, bw, bh * 0.85], [0.06, 0.012, bw * 1.05, bh * 0.9], [hl - 0.02, 0.02, bw * 0.7, bh * 0.6],
					[hl + 0.08, 0.03, bw * 0.25, bh * 0.22], [tail_z, 0.04, bw * 0.14, bh * 0.14]]
			"utility":
				# Transport: blunt nose, wide boxy cabin, slim tail boom.
				sections = [[-hl - 0.012, -0.01, 0.0, 0.0], [-hl, -0.008, bw * 0.7, bh * 0.6], [-hl + 0.05, 0.0, bw * 0.95, bh * 0.9],
					[-hl + 0.1, 0.005, bw, bh], [hl - 0.06, 0.008, bw, bh * 0.95], [hl, 0.02, bw * 0.55, bh * 0.5],
					[hl + 0.08, 0.035, bw * 0.2, bh * 0.2], [tail_z, 0.045, bw * 0.13, bh * 0.13]]
			"chinook":
				# Tandem-rotor heavy lift: long box with a raised rear pylon.
				sections = [[-hl - 0.01, -0.01, 0.0, 0.0], [-hl, -0.006, bw * 0.75, bh * 0.7], [-hl + 0.04, 0.0, bw * 0.95, bh * 0.95],
					[-hl + 0.07, 0.0, bw, bh], [hl - 0.05, 0.0, bw, bh], [hl - 0.01, 0.01, bw * 0.95, bh * 0.9], [hl + 0.005, 0.02, 0.0, 0.0]]
			"light":
				sections = [[-hl - 0.01, -0.005, 0.0, 0.0], [-hl + 0.02, 0.0, bw * 0.8, bh * 0.7], [-hl + 0.1, 0.005, bw, bh],
					[0.0, 0.01, bw * 0.85, bh * 0.8], [hl * 0.5, 0.02, bw * 0.3, bh * 0.3], [tail_z * 0.9, 0.03, bw * 0.12, bh * 0.12]]
			_:
				# Tandem attack helicopter: narrow body, stepped cockpits.
				sections = [[-hl - 0.03, -0.012, 0.0, 0.0], [-hl, -0.01, bw * 0.5, bh * 0.45], [-hl + 0.05, -0.004, bw * 0.75, bh * 0.7],
					[-hl + 0.14, 0.0, bw * 0.85, bh * 0.85], [0.02, 0.005, bw, bh * 0.9], [hl - 0.04, 0.015, bw * 0.75, bh * 0.65],
					[hl + 0.06, 0.025, bw * 0.3, bh * 0.28], [tail_z, 0.035, bw * 0.16, bh * 0.16]]
		loft(st, I, sections, "camo", 14)
		# Canopy.
		if style == "utility" or style == "chinook":
			sphere(st, I, Vector3(0, bh * 0.25, -hl + 0.025), Vector3(bw * 0.8, bh * 0.45, 0.035), GLASS, 4, 10)
			# Cabin windows and the side door.
			for sx in [-1.0, 1.0]:
				var count = 5 if style == "chinook" else 2
				for k in count:
					box(st, I, Vector3(sx * bw * 0.99, bh * 0.3, -hl + 0.12 + k * 0.05), Vector3(0.003, 0.02, 0.022), GLASS)
				box(st, I, Vector3(sx * bw * 0.99, -bh * 0.1, -hl + 0.1), Vector3(0.003, bh * 1.1, 0.05), "camo_dark")
			if style == "chinook":
				# Rear rotor pylon and loading ramp.
				loft(st, I, [[hl - 0.12, bh * 0.9, 0.0, 0.0], [hl - 0.1, bh * 0.95, bw * 0.4, bh * 0.3], [hl - 0.01, bh * 1.4, bw * 0.35, bh * 0.6], [hl + 0.01, bh * 1.4, 0.0, 0.0]], "camo", 10)
				box(st, I, Vector3(0, -bh * 0.5, hl + 0.0), Vector3(bw * 1.6, bh * 0.9, 0.006), "camo_dark")
				for sx in [-1.0, 1.0]:
					loft(st, I, [[-hl * 0.4, -bh * 0.3, 0.0, 0.0], [-hl * 0.35, -bh * 0.3, 0.012, 0.025], [hl * 0.6, -bh * 0.3, 0.012, 0.025], [hl * 0.65, -bh * 0.3, 0.0, 0.0]], "camo", 6)
		elif style == "light":
			sphere(st, I, Vector3(0, 0.02, -hl + 0.06), Vector3(bw * 0.95, bh * 0.75, 0.07), GLASS, 5, 10)
		elif style == "hind":
			sphere(st, I, Vector3(0, 0.0, -hl + 0.02), Vector3(bw * 0.5, bh * 0.45, 0.04), GLASS, 4, 10)
			sphere(st, I, Vector3(0, bh * 0.45, -hl + 0.1), Vector3(bw * 0.55, bh * 0.4, 0.05), GLASS, 4, 10)
			# Troop cabin windows.
			for k in 3:
				box(st, I, Vector3(bw * 1.0, 0.02, -0.02 + k * 0.035), Vector3(0.003, 0.018, 0.022), GLASS)
				box(st, I, Vector3(-bw * 1.0, 0.02, -0.02 + k * 0.035), Vector3(0.003, 0.018, 0.022), GLASS)
		else:
			loft(st, I, [[-hl + 0.0, bh * 0.25, 0.0, 0.0], [-hl + 0.02, bh * 0.35, bw * 0.45, bh * 0.3], [-hl + 0.07, bh * 0.45, bw * 0.55, bh * 0.4],
				[-hl + 0.1, bh * 0.5, bw * 0.5, bh * 0.35], [-hl + 0.13, bh * 0.68, bw * 0.55, bh * 0.42], [-hl + 0.18, bh * 0.65, bw * 0.5, bh * 0.35],
				[-hl + 0.21, bh * 0.5, 0.0, 0.0]], GLASS, 10)
		# Engines on the shoulders and the rotor mast fairing.
		if style != "light" and style != "chinook":
			var mast_fair = [[-0.04, bh * 0.9, 0.0, 0.0], [-0.02, bh * 0.9, bw * 0.45, bh * 0.25], [0.06, bh * 0.92, bw * 0.4, bh * 0.25], [0.1, bh * 0.85, 0.0, 0.0]]
			loft(st, I, mast_fair, "camo", 10)
		cyl(st, I, Vector3(0, bh * 0.9, 0.0), 0.008, 0.06, DARK, 8, "y")
		# Longbow-style radar dome on the mast.
		if b(look, "mast_radar"):
			sphere(st, I, Vector3(0, bh * 0.9 + 0.075, 0.0), Vector3(0.03, 0.014, 0.03), "camo_light", 5, 10)
		# Stub wings with weapons.
		if b(look, "stubs", style == "tandem" or style == "hind" or style == "coax"):
			var span = f(look, "stub_span", 0.12)
			for sx in [-1.0, 1.0]:
				var wing_xf = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(-8 * sx)), Vector3(sx * bw * 0.8, -0.005, 0.0))
				plate(st, wing_xf, [Vector2(0, -0.03), Vector2(sx * span, -0.02), Vector2(sx * span, 0.02), Vector2(0, 0.03)], 0.008, "camo")
				# Rocket pod and missiles.
				var pod_x = sx * (bw * 0.8 + span * 0.55)
				cyl(st, I, Vector3(pod_x, -0.03, 0.04), 0.016, 0.09, DARK, 10)
				cyl(st, I, Vector3(pod_x, -0.03, -0.05), 0.016, 0.01, DARK, 10, "z", 0.012)
				var m_x = sx * (bw * 0.8 + span * 0.95)
				for k in 2:
					cyl(st, I, Vector3(m_x, -0.026 - k * 0.016, 0.03), 0.006, 0.07, Color(0.75, 0.75, 0.7), 8)
					cyl(st, I, Vector3(m_x, -0.026 - k * 0.016, -0.04), 0.006, 0.012, Color(0.75, 0.75, 0.7), 8, "z", 0.0)
		# Nose sensor turret and chin gun.
		if b(look, "nose_sensor", style == "tandem" or style == "hind" or style == "coax"):
			sphere(st, I, Vector3(0, -0.02, -hl - 0.025), Vector3(0.018, 0.018, 0.018), DARK, 5, 10)
			box(st, I, Vector3(0, -0.02, -hl - 0.042), Vector3(0.022, 0.012, 0.003), GLASS)
		cyl(st, I, Vector3(0, -bh * 0.75, -hl + 0.1), 0.012, 0.012, DARK, 8, "y")
		cyl(st, I, Vector3(0, -bh * 0.8, -hl + 0.095), 0.004, 0.06, DARK, 6)
		# Tail: fin, stabilizer, and rotor housing.
		if style == "chinook":
			pass
		else:
			tail_parts(st, look, tail_z)
		# Landing gear.
		if style == "light":
			for sx in [-1.0, 1.0]:
				cyl(st, I, Vector3(sx * bw * 0.9, -bh - 0.025, -hl + 0.05), 0.004, 0.2, DARK, 6)
				for z in [-hl + 0.08, 0.06]:
					cyl(st, I, Vector3(sx * bw * 0.8, -bh * 0.8, z), 0.003, 0.025, DARK, 4, "y")
		else:
			for sx in [-1.0, 1.0]:
				cyl(st, I, Vector3(sx * bw * 0.9, -bh * 0.9, -hl + 0.1), 0.012, 0.006, RUBBER, 10, "x")
				if style == "chinook":
					cyl(st, I, Vector3(sx * bw * 0.9, -bh * 0.9, hl - 0.06), 0.012, 0.006, RUBBER, 10, "x")
			if style != "chinook":
				cyl(st, I, Vector3(0, -bh * 0.4, tail_z - 0.08), 0.008, 0.005, RUBBER, 8, "x")
		# Roundel.
		var roundel_z = hl - 0.06 if style == "chinook" else hl + 0.02
		decal(st, Transform3D(Basis(), Vector3(bw * 0.75 + 0.002 + (bw * 0.24 if style == "chinook" else 0.0), 0.01, roundel_z)),
			circle_points(0.016, 10, "yz"), nation_color, Vector3.RIGHT)
		decal(st, Transform3D(Basis(), Vector3(-bw * 0.75 - 0.002 - (bw * 0.24 if style == "chinook" else 0.0), 0.01, roundel_z)),
			circle_points(0.016, 10, "yz"), nation_color, Vector3.LEFT)
	add_part(root, key, "Airframe", fill)
	finish_heli(root, key, look, style, L, R, blades, bw, bh, hl)


static func tail_parts(st: SurfaceTool, look: Dictionary, tail_z: float):
		var I = Transform3D()
		var fin = Transform3D(Basis(), Vector3(0, 0.04, tail_z - 0.03))
		plate(st, fin * Transform3D(Basis(Vector3.BACK, -PI / 2.0), Vector3.ZERO),
			[Vector2(-0.0, -0.03), Vector2(-0.07, 0.0), Vector2(-0.075, 0.04), Vector2(0.0, 0.035)], 0.008, "camo")
		plate(st, Transform3D(Basis(), Vector3(0, 0.035, tail_z - 0.06)), [Vector2(-0.06, -0.015), Vector2(0.06, -0.015), Vector2(0.06, 0.015), Vector2(-0.06, 0.015)], 0.006, "camo")
		if look.get("tail_rotor", "std") == "fenestron":
			cyl(st, I, Vector3(-0.006, 0.07, tail_z - 0.03), 0.028, -0.012, "camo", 14, "x")


static func finish_heli(root: Node3D, key: String, look: Dictionary, style: String, L: float, R: float, blades: int, bw: float, bh: float, hl: float):
	# Engine pods placed either side (built once, mirrored by position).
	if style != "light" and style != "chinook":
		for sx in [-1.0, 1.0]:
			var pod_fill = func(st):
				loft(st, Transform3D(), [[-0.035, 0.0, 0.0, 0.0], [-0.025, 0.0, bw * 0.34, bh * 0.3], [0.06, 0.0, bw * 0.34, bh * 0.3],
					[0.085, 0.0, bw * 0.22, bh * 0.2], [0.09, 0.0, bw * 0.1, bh * 0.1]], "camo", 10)
			add_part(root, key, "Engine" + ("L" if sx < 0 else "R"), pod_fill, Vector3(sx * bw * 0.85, bh * 0.72, 0.0))

	# Main rotor(s).
	var rotors = 2 if style == "coax" or style == "chinook" else 1
	for k in rotors:
		var rotor_node = Node3D.new()
		rotor_node.name = "Rotor" if k == 0 else "Rotor2"
		rotor_node.position = Vector3(0, bh * 0.9 + 0.06 + k * 0.045, 0.0)
		if style == "chinook":
			rotor_node.position = Vector3(0, bh * (1.0 if k == 0 else 1.45) + 0.03, -hl + 0.04 if k == 0 else hl - 0.04)
		root.add_child(rotor_node)
		var rotor_fill = func(st):
			cyl(st, Transform3D(), Vector3(0, -0.006, 0), 0.016, 0.012, DARK, 10, "y")
			for i in blades:
				var a = TAU * i / blades + (k * PI / blades)
				var xf = Transform3D(Basis(Vector3.UP, a), Vector3.ZERO)
				plate(st, xf, [Vector2(0.01, -0.012), Vector2(R, -0.01), Vector2(R, 0.008), Vector2(0.01, 0.012)], 0.004, Color(0.13, 0.13, 0.13))
		add_part(rotor_node, key, "Blades" + str(k), rotor_fill)

	if look.get("tail_rotor", "std") == "std" and style != "coax" and style != "chinook":
		var tail = Node3D.new()
		tail.name = "TailRotor"
		tail.position = Vector3(0.012, 0.075, hl + L * 0.42 - 0.03)
		root.add_child(tail)
		var tail_fill = func(st):
			for i in 4:
				var a = TAU * i / 4.0
				var xf = Transform3D(Basis(Vector3.RIGHT, a), Vector3.ZERO)
				box(st, xf, Vector3(0, 0.03, 0), Vector3(0.003, 0.06, 0.008), Color(0.13, 0.13, 0.13))
		add_part(tail, key, "TailBlades", tail_fill)


static func circle_points(r: float, n: int, plane := "xz") -> Array:
	var pts = []
	for i in n:
		var a = TAU * i / n
		match plane:
			"yz":
				pts.append(Vector3(0, sin(a) * r, cos(a) * r))
			_:
				pts.append(Vector3(cos(a) * r, 0, sin(a) * r))
	return pts


# ------------------------------------------------------------
# Jets and bombers
# ------------------------------------------------------------

static func build_jet(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "air_us")
	var L = f(look, "L", 0.5)
	var span = f(look, "span", 0.36)
	var wing = look.get("wing", "swept")
	var engines = int(f(look, "engines", 2))
	var tails = int(f(look, "tails", 2))
	var cant = f(look, "cant", 15.0)
	var fw = f(look, "fuse_w", 0.032)
	var fh = f(look, "fuse_h", 0.03)
	var hl = L / 2.0
	var bomber = b(look, "bomber")
	var fill = func(st):
		var I = Transform3D()
		# Fuselage.
		var nose_len = f(look, "nose", 0.12)
		var sections = [[-hl, 0.0, 0.0, 0.0], [-hl + nose_len * 0.35, 0.0, fw * 0.35, fh * 0.35], [-hl + nose_len, 0.004, fw * 0.62, fh * 0.6],
			[-hl + nose_len * 1.6, 0.006, fw * 0.8, fh * 0.8], [-0.02, 0.006, fw, fh], [hl * 0.6, 0.004, fw * (1.15 if engines == 2 else 0.85), fh * 0.85],
			[hl - 0.01, 0.0, fw * (1.1 if engines == 2 else 0.6), fh * 0.6]]
		if b(look, "stealth"):
			# Faceted: fewer sides, flatter.
			loft(st, I, sections, "camo", 6, 0.35)
		else:
			loft(st, I, sections, "camo", 14, 0.15)
		# Canopy.
		var seats = int(f(look, "seats", 1))
		var cz = -hl + nose_len * 1.15
		var clen = 0.05 + 0.03 * (seats - 1)
		if bomber:
			clen = 0.04
		loft(st, I, [[cz - 0.005, fh * 0.55, 0.0, 0.0], [cz + 0.015, fh * 0.7, fw * 0.42, fh * 0.35], [cz + clen * 0.6, fh * 0.82, fw * 0.45, fh * 0.45],
			[cz + clen, fh * 0.7, fw * 0.35, fh * 0.3], [cz + clen + 0.03, fh * 0.55, 0.0, 0.0]], Color(0.25, 0.32, 0.36) if not b(look, "gold_canopy") else Color(0.5, 0.42, 0.22), 10)
		# Intakes.
		match look.get("intake", "side"):
			"chin":
				box(st, I, Vector3(0, -fh * 0.85, -0.02), Vector3(fw * 1.2, fh * 0.6, 0.1), "camo", 0.1)
				box(st, I, Vector3(0, -fh * 0.85, -0.071), Vector3(fw, fh * 0.45, 0.002), DARK)
			"under":
				for sx in ([-1.0, 1.0] if engines == 2 else [0.0]):
					box(st, I, Vector3(sx * fw * 0.6, -fh * 0.8, 0.02), Vector3(fw * 0.9, fh * 0.75, 0.16), "camo", 0.05)
					box(st, I, Vector3(sx * fw * 0.6, -fh * 0.8, -0.061), Vector3(fw * 0.75, fh * 0.6, 0.002), DARK)
			"side":
				for sx in [-1.0, 1.0]:
					box(st, I, Vector3(sx * fw * 0.95, -fh * 0.1, 0.02), Vector3(fw * 0.6, fh * 1.0, 0.14), "camo", 0.15)
					box(st, I, Vector3(sx * fw * 0.95, -fh * 0.1, -0.051), Vector3(fw * 0.5, fh * 0.85, 0.002), DARK)
			"pods":   # A-10: engines on pylons at the rear.
				for sx in [-1.0, 1.0]:
					loft(st, Transform3D(Basis(), Vector3(sx * fw * 1.9, fh * 1.4, 0.0)),
						[[0.05, 0.0, 0.025, 0.025], [0.08, 0.0, 0.028, 0.028], [0.16, 0.0, 0.024, 0.024], [0.18, 0.0, 0.016, 0.016]], "camo", 12)
					box(st, I, Vector3(sx * fw * 1.2, fh * 1.1, 0.12), Vector3(fw * 1.0, 0.01, 0.05), "camo")
			_:
				pass
		# Wings.
		var root_z = f(look, "wing_z", 0.0)
		var chord = f(look, "chord", 0.2)
		var sweep = f(look, "sweep", 0.12)
		var tip_chord = f(look, "tip_chord", 0.05)
		var thick = 0.007 if not bomber else 0.012
		for sx in [-1.0, 1.0]:
			var outline = []
			var hs = span / 2.0
			match wing:
				"delta":
					outline = [Vector2(sx * fw * 0.8, root_z - chord * 0.6), Vector2(sx * hs, root_z + chord * 0.35), Vector2(sx * hs, root_z + chord * 0.45),
						Vector2(sx * fw * 0.8, root_z + chord * 0.45)]
				"straight":
					outline = [Vector2(sx * fw * 0.8, root_z - chord * 0.5), Vector2(sx * hs, root_z - tip_chord * 0.5), Vector2(sx * hs, root_z + tip_chord * 0.5),
						Vector2(sx * fw * 0.8, root_z + chord * 0.5)]
				"trap":
					outline = [Vector2(sx * fw * 0.8, root_z - chord * 0.55), Vector2(sx * hs, root_z + sweep - tip_chord * 0.3), Vector2(sx * hs, root_z + sweep + tip_chord * 0.7),
						Vector2(sx * fw * 0.8, root_z + chord * 0.45)]
				"flying_wing":
					outline = [Vector2(0, -hl), Vector2(sx * hs, root_z + sweep), Vector2(sx * hs * 0.8, root_z + sweep + tip_chord),
						Vector2(sx * hs * 0.45, root_z + sweep * 0.55), Vector2(sx * hs * 0.25, root_z + sweep * 0.8), Vector2(0, hl * 0.6)]
				_:   # swept
					outline = [Vector2(sx * fw * 0.8, root_z - chord * 0.5), Vector2(sx * hs, root_z + sweep), Vector2(sx * hs, root_z + sweep + tip_chord),
						Vector2(sx * fw * 0.8, root_z + chord * 0.5)]
			plate(st, Transform3D(Basis(Vector3.FORWARD, deg_to_rad(f(look, "dihedral", 0.0)) * sx), Vector3(0, f(look, "wing_y", -0.004), 0)), outline, thick, "camo")
			# Leading-edge root extension.
			if b(look, "lerx"):
				plate(st, Transform3D(Basis(), Vector3(0, 0.0, 0)), [Vector2(sx * fw * 0.6, -hl + nose_len * 1.3), Vector2(sx * fw * 1.9, root_z - chord * 0.45),
					Vector2(sx * fw * 0.6, root_z - chord * 0.3)], 0.005, "camo")
			# Canards.
			if b(look, "canards"):
				var cz2 = -hl + nose_len * 1.4
				plate(st, Transform3D(Basis(), Vector3(0, 0.006, 0)), [Vector2(sx * fw * 0.8, cz2 - 0.02), Vector2(sx * (fw + 0.055), cz2 + 0.015),
					Vector2(sx * (fw + 0.055), cz2 + 0.028), Vector2(sx * fw * 0.8, cz2 + 0.02)], 0.005, "camo")
			# Horizontal tail.
			if b(look, "htail", wing != "delta" and wing != "flying_wing"):
				var tz = hl - 0.04
				plate(st, Transform3D(Basis(), Vector3(0, 0.0, 0)), [Vector2(sx * fw * 0.8, tz - 0.04), Vector2(sx * (fw + f(look, "htail_span", 0.07)), tz + 0.015),
					Vector2(sx * (fw + f(look, "htail_span", 0.07)), tz + 0.035), Vector2(sx * fw * 0.8, tz + 0.03)], 0.005, "camo")
			# Underwing stores: missiles and tanks.
			var stores = int(f(look, "stores", 2))
			for k in stores:
				var sx_pos = sx * (fw + (span / 2.0 - fw) * (0.3 + 0.55 * k / max(stores, 1)))
				var sz = root_z + sweep * (0.3 + 0.55 * k / max(stores, 1)) * (1.0 if wing != "delta" else 0.6)
				if bomber:
					continue
				cyl(st, I, Vector3(sx_pos, -0.014, sz + 0.05), 0.0045, 0.085, Color(0.85, 0.85, 0.82), 8)
				cyl(st, I, Vector3(sx_pos, -0.014, sz - 0.035), 0.0045, 0.014, Color(0.85, 0.85, 0.82), 8, "z", 0.0)
				box(st, I, Vector3(sx_pos, -0.008, sz + 0.02), Vector3(0.003, 0.008, 0.04), DARK)
			# Wingtip missiles.
			if b(look, "tip_missiles"):
				cyl(st, I, Vector3(sx * span / 2.0, -0.002, root_z + sweep + 0.05), 0.004, 0.08, Color(0.85, 0.85, 0.82), 8)
		# Vertical tails.
		var vt_h = f(look, "vtail_h", 0.07)
		var tail_positions = [0.0] if tails == 1 else [-fw * 0.75, fw * 0.75]
		for tx in tail_positions:
			var tilt = 0.0 if tails == 1 else deg_to_rad(cant) * sign(tx)
			var xf = Transform3D(Basis(Vector3.FORWARD, -tilt), Vector3(tx, fh * 0.6, hl - 0.07)) * Transform3D(Basis(Vector3.BACK, -PI / 2.0), Vector3.ZERO)
			plate(st, xf, [Vector2(0, -0.06), Vector2(-vt_h, -0.0), Vector2(-vt_h, 0.035), Vector2(0, 0.06)], 0.005, "camo")
		# Engine nozzles.
		var nozzles = [0.0] if engines == 1 else [-fw * 0.5, fw * 0.5]
		if look.get("intake", "side") == "pods":
			nozzles = []
		for nx in nozzles:
			cyl(st, I, Vector3(nx, 0.0, hl + 0.025), fw * (0.42 if engines == 2 else 0.55), 0.035, Color(0.24, 0.23, 0.22), 12, "z", fw * (0.5 if engines == 2 else 0.6))
			cyl(st, I, Vector3(nx, 0.0, hl + 0.026), fw * 0.3, 0.002, Color(0.08, 0.08, 0.08), 10)
		# Bomber engines under the wings.
		var pods = int(f(look, "engine_pods", 0))
		for k in pods:
			var side = -1.0 if k % 2 == 0 else 1.0
			var idx = k / 2
			var px = side * (fw + span * 0.12 + idx * span * 0.1)
			var pz = root_z + sweep * (0.2 + idx * 0.25)
			var twin_pod = b(look, "twin_pods")
			loft(st, Transform3D(Basis(), Vector3(px, -0.022, pz)), [[-0.04, 0.0, 0.0, 0.0], [-0.035, 0.0, 0.013 * (1.6 if twin_pod else 1.0), 0.013],
				[0.04, 0.0, 0.013 * (1.6 if twin_pod else 1.0), 0.013], [0.05, 0.0, 0.008, 0.008]], "camo_dark", 10)
		# Propellers (turboprop bombers).
		if b(look, "props"):
			for k in 4:
				var side = -1.0 if k % 2 == 0 else 1.0
				var idx = k / 2
				var px = side * (fw + span * 0.12 + idx * span * 0.12)
				var pz = root_z + sweep * (0.2 + idx * 0.25)
				loft(st, Transform3D(Basis(), Vector3(px, -0.008, pz)), [[-0.05, 0.0, 0.0, 0.0], [-0.04, 0.0, 0.014, 0.014], [0.05, 0.0, 0.014, 0.014], [0.07, 0.0, 0.0, 0.0]], "camo", 10)
				cyl(st, I, Vector3(px, -0.008, pz - 0.05), 0.045, 0.004, Color(0.2, 0.2, 0.2, 1), 16)
		# Roundels on the wings.
		for sx in [-1.0, 1.0]:
			var rx = sx * span * 0.33
			decal(st, Transform3D(Basis(), Vector3(rx, f(look, "wing_y", -0.004) + thick / 2.0 + 0.0015, root_z + sweep * 0.6)),
				circle_points(0.018 if not bomber else 0.028, 12), nation_color)
			decal(st, Transform3D(Basis(), Vector3(rx, f(look, "wing_y", -0.004) + thick / 2.0 + 0.0018, root_z + sweep * 0.6)),
				circle_points(0.008 if not bomber else 0.012, 10), Color(0.95, 0.95, 0.95))
	add_part(root, key, "Airframe", fill)


# ------------------------------------------------------------
# Ships
# ------------------------------------------------------------

static func build_ship(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "navy_us")
	var L = f(look, "L", 0.62)
	var B = f(look, "beam", 0.11)
	var D = f(look, "freeboard", 0.05)
	var hl = L / 2.0
	var fill = func(st):
		var I = Transform3D()
		# Hull: sections from bow (pointed) to transom.
		var hull_sections = []
		var n = 9
		for i in n:
			var t = float(i) / (n - 1)
			var z = -hl + t * L
			var width = B / 2.0 * (pow(min(t / 0.35, 1.0), 0.6) if t < 0.35 else (1.0 if t < 0.85 else 1.0 - (t - 0.85) * 0.8))
			var sheer = D * (1.0 + max(0.0, 0.35 - t) * 0.9)
			hull_sections.append([z, sheer * 0.5 - 0.012, max(width, 0.001), sheer * 0.5 + 0.012])
		hull_sections[0][2] = 0.0
		loft(st, I, hull_sections, "camo", 12, 0.5)
		# Deck.
		var deck = []
		for i in n:
			var s = hull_sections[i]
			deck.append(Vector2(s[2] * 0.96, s[0]))
		var deck_pts = []
		for p in deck:
			deck_pts.append(Vector3(p.x, 0, p.y))
		for i in range(n - 1, -1, -1):
			deck_pts.append(Vector3(-deck[i].x, 0, deck[i].y))
		var deck_y = D + 0.001
		var top = []
		for i in n:
			var s = hull_sections[i]
			top.append(Vector3(s[2] * 0.96, s[1] + s[3] * 0.98, s[0]))
		for i in range(n - 1, -1, -1):
			var s = hull_sections[i]
			top.append(Vector3(-s[2] * 0.96, s[1] + s[3] * 0.98, s[0]))
		decal(st, I, top, DECK)
		# Waterline stripe.
		loft(st, Transform3D(Basis(), Vector3(0, -0.001, 0)), [[-hl + L * 0.05, 0.0, 0.001, 0.004], [-hl + L * 0.2, 0.0, B * 0.42, 0.004],
			[hl - L * 0.1, 0.0, B * 0.5, 0.004], [hl, 0.0, B * 0.42, 0.004]], WATERLINE, 10)
		# Superstructure blocks: [z, length, width share, height, taper].
		for s in look.get("blocks", [[0.0, 0.2, 0.75, 0.06, 0.12]]):
			var bz = float(s[0]) * L
			var bl = float(s[1]) * L
			var bw2 = float(s[2]) * B
			var bh = float(s[3])
			var bt = float(s[4]) if s.size() > 4 else 0.1
			var y0 = float(s[5]) if s.size() > 5 else D
			box(st, I, Vector3(0, y0 + bh / 2.0, bz), Vector3(bw2, bh, bl), "camo_light", bt)
			# Bridge windows on the front face of the first block.
			box(st, I, Vector3(0, y0 + bh * 0.75, bz - bl / 2.0 * (1.0 - bt) - 0.001), Vector3(bw2 * 0.7 * (1.0 - bt), 0.008, 0.002), GLASS)
		# Masts.
		for m in look.get("masts", [[0.0, 0.16, "lattice"]]):
			var mz = float(m[0]) * L
			var mh = float(m[1])
			var style = str(m[2])
			var base_y = D + f(look, "mast_base", 0.06)
			match style:
				"enclosed":
					box(st, I, Vector3(0, base_y + mh / 2.0, mz), Vector3(0.035, mh, 0.035), "camo_light", 0.4)
					box(st, I, Vector3(0, base_y + mh * 0.6, mz), Vector3(0.045, 0.03, 0.045), Color(0.35, 0.37, 0.38), 0.1)
				"sampson":
					cyl(st, I, Vector3(0, base_y, mz), 0.012, mh, "camo_light", 8, "y", 0.008)
					sphere(st, I, Vector3(0, base_y + mh + 0.015, mz), Vector3(0.024, 0.024, 0.024), Color(0.85, 0.86, 0.85), 6, 12)
				"pyramid":
					box(st, I, Vector3(0, base_y + mh / 2.0, mz), Vector3(0.05, mh, 0.05), "camo_light", 0.7)
				_:
					for sx in [-1.0, 1.0]:
						var leg = Transform3D(Basis(Vector3.FORWARD, deg_to_rad(8) * sx), Vector3(sx * 0.012, base_y, mz))
						cyl(st, leg, Vector3.ZERO, 0.003, mh, DARK, 4, "y")
					for k in 3:
						box(st, I, Vector3(0, base_y + mh * (0.3 + k * 0.25), mz), Vector3(0.028 - k * 0.006, 0.003, 0.003), DARK)
					box(st, I, Vector3(0, base_y + mh * 0.8, mz), Vector3(0.05, 0.004, 0.012), Color(0.3, 0.3, 0.3))
			# Ensign / nation pennant.
			decal(st, I, [Vector3(0, base_y + mh + 0.01, mz), Vector3(0, base_y + mh + 0.01, mz + 0.025), Vector3(0, base_y + mh - 0.004, mz + 0.025),
				Vector3(0, base_y + mh - 0.004, mz)], nation_color, Vector3.RIGHT)
		# Phased-array panels on the superstructure.
		if b(look, "aegis"):
			var az = f(look, "aegis_z", -0.05) * L
			for sx in [-1.0, 1.0]:
				var panel = Transform3D(Basis(Vector3.UP, deg_to_rad(35) * sx), Vector3(sx * B * 0.24, D + 0.06, az))
				box(st, panel, Vector3.ZERO, Vector3(0.004, 0.035, 0.035), Color(0.3, 0.33, 0.35))
		# Funnels.
		for fz in look.get("funnels", [0.12]):
			box(st, I, Vector3(0, D + 0.07, float(fz) * L), Vector3(0.03, 0.05, 0.045), "camo_light", 0.15)
			box(st, I, Vector3(0, D + 0.096, float(fz) * L), Vector3(0.024, 0.004, 0.036), DARK)
		# Main gun forward (and aft if given).
		for gz in look.get("guns", [-0.3]):
			var gpos = Vector3(0, D + 0.002, float(gz) * L)
			var big = f(look, "gun_size", 1.0)
			sphere(st, I, gpos + Vector3(0, 0.008 * big, 0), Vector3(0.026, 0.018, 0.03) * big, "camo_light", 4, 10)
			var dir = -1.0 if float(gz) < 0.1 else 1.0
			var barrel = Transform3D(Basis(Vector3.UP, 0.0 if dir < 0 else PI) * Basis(Vector3.RIGHT, deg_to_rad(8)), gpos + Vector3(0, 0.012 * big, -0.02 * dir * big))
			cyl(st, barrel, Vector3.ZERO, 0.0045 * big, 0.07 * big, DARK, 8)
		# Vertical launch cells.
		for vz in look.get("vls", [-0.18]):
			var vpos = Vector3(0, D + 0.003, float(vz) * L)
			box(st, I, vpos, Vector3(B * 0.5, 0.004, 0.05), Color(0.3, 0.31, 0.32))
			for r in 3:
				for c in 4:
					box(st, I, vpos + Vector3(-B * 0.18 + c * B * 0.12, 0.003, -0.016 + r * 0.016), Vector3(B * 0.09, 0.002, 0.012), Color(0.24, 0.25, 0.26))
		# Angled anti-ship missile canisters.
		for cz2 in look.get("canisters", []):
			for sx in [-1.0, 1.0]:
				var can = Transform3D(Basis(Vector3.UP, deg_to_rad(25) * sx) * Basis(Vector3.RIGHT, deg_to_rad(12)), Vector3(sx * B * 0.18, D + 0.015, float(cz2) * L))
				for k in 2:
					cyl(st, can, Vector3(sx * k * 0.014, 0, 0.03), 0.006, 0.06, Color(0.55, 0.57, 0.57), 8)
		# Close-in weapon systems (white domes).
		for cw in look.get("ciws", []):
			var cpos = Vector3(float(cw[0]) * B, D + float(cw[2]), float(cw[1]) * L)
			cyl(st, I, cpos, 0.01, 0.014, Color(0.85, 0.85, 0.83), 10, "y")
			sphere(st, I, cpos + Vector3(0, 0.022, 0), Vector3(0.011, 0.014, 0.011), Color(0.9, 0.9, 0.88), 4, 10)
			cyl(st, I, cpos + Vector3(0, 0.014, -0.006), 0.003, 0.025, DARK, 6)
		# Helicopter deck at the stern.
		if b(look, "helideck", true):
			var hz = hl - L * 0.1
			decal(st, I, circle_points(0.028, 16).map(func(p): return p + Vector3(0, D + 0.003, hz)), Color(0.85, 0.85, 0.8))
			decal(st, I, circle_points(0.024, 16).map(func(p): return p + Vector3(0, D + 0.0035, hz)), DECK)
		# Hull number.
		for sx in [-1.0, 1.0]:
			box(st, I, Vector3(sx * B * 0.42, D * 0.7, -hl + L * 0.14), Vector3(0.002, 0.016, 0.03), Color(0.92, 0.92, 0.9))
	add_part(root, key, "Ship", fill)
	var radar = look.get("radar", "bar")
	if radar != "":
		var rnode = Node3D.new()
		rnode.name = "Radar"
		var masts = look.get("masts", [[0.0, 0.16, "lattice"]])
		rnode.position = Vector3(0, D + f(look, "mast_base", 0.06) + float(masts[0][1]) * 0.95, float(masts[0][0]) * L)
		root.add_child(rnode)
		var radar_fill = func(st):
			build_radar(st, radar)
		add_part(rnode, key, "RadarDish", radar_fill)


# Submarine: a long round hull riding low, a sail (fin) with planes,
# and a cross of control surfaces and a propulsor at the stern.
static func build_sub(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "sub_black")
	var L = f(look, "L", 0.6)
	var R = f(look, "R", 0.035)
	var hl = L / 2.0
	var fill = func(st):
		var I = Transform3D()
		var sections = []
		var n = 12
		for i in n:
			var t = float(i) / (n - 1)
			var r = R
			if t < 0.12:
				r = R * sqrt(max(t / 0.12, 0.0)) * 0.98 + R * 0.02
			elif t > 0.7:
				r = R * (1.0 - pow((t - 0.7) / 0.3, 1.4) * 0.92)
			sections.append([-hl + t * L, 0.0, max(r, 0.002), max(r, 0.002)])
		loft(st, I, sections, "camo", 14)
		# Flat walking deck on top.
		box(st, I, Vector3(0, R * 0.98, -hl + L * 0.42), Vector3(R * 0.7, 0.003, L * 0.55), "camo_light")
		# Sail.
		var sz = f(look, "sail_z", -0.18) * L
		var sh = f(look, "sail_h", 0.05)
		var sl = f(look, "sail_l", 0.09)
		box(st, I, Vector3(0, R + sh / 2.0, sz), Vector3(R * 0.55, sh, sl), "camo", 0.25)
		box(st, I, Vector3(0, R + sh + 0.002, sz - sl * 0.1), Vector3(R * 0.4, 0.004, sl * 0.6), DARK)
		# Periscopes and masts.
		for k in 2:
			cyl(st, I, Vector3(0, R + sh, sz - sl * 0.15 + k * 0.016), 0.002, 0.02 - k * 0.006, DARK, 6, "y")
		# Sail planes (or bow planes).
		if b(look, "sail_planes", true):
			box(st, I, Vector3(0, R + sh * 0.6, sz - sl * 0.1), Vector3(R * 2.6, 0.003, sl * 0.3), "camo")
		else:
			box(st, I, Vector3(0, R * 0.2, -hl + L * 0.12), Vector3(R * 2.8, 0.003, 0.02), "camo")
		# Stern control surfaces: cross or X.
		var tz = hl - L * 0.08
		var rot = deg_to_rad(45) if b(look, "x_tail") else 0.0
		for k in 4:
			var ang = rot + k * PI / 2.0
			var fin = Transform3D(Basis(Vector3.BACK, ang), Vector3(0, 0, tz))
			box(st, fin, Vector3(0, R * 0.95, 0), Vector3(0.003, R * 1.1, 0.035), "camo", 0.2)
		# Propeller or pump-jet shroud.
		if b(look, "pumpjet"):
			cyl(st, I, Vector3(0, 0, hl + 0.004), R * 0.42, 0.022, "camo", 12, "z", R * 0.5)
		else:
			for k in 7:
				var blade = Transform3D(Basis(Vector3.BACK, TAU * k / 7.0), Vector3(0, 0, hl + 0.006))
				box(st, blade, Vector3(0, R * 0.32, 0), Vector3(0.008, R * 0.55, 0.002), Color(0.45, 0.38, 0.22))
		# Missile hatches on ballistic or cruise missile boats.
		for hz in look.get("hatches", []):
			for k in 2:
				decal(st, I, circle_points(0.007, 8).map(func(p): return p + Vector3((k - 0.5) * 0.018, R * 0.99 + 0.002, float(hz) * L)), Color(0.2, 0.2, 0.2))
		# A small ensign on the sail.
		decal(st, I, [Vector3(R * 0.28 + 0.001, R + sh * 0.8, sz + sl * 0.1), Vector3(R * 0.28 + 0.001, R + sh * 0.8, sz + sl * 0.35),
			Vector3(R * 0.28 + 0.001, R + sh * 0.55, sz + sl * 0.35), Vector3(R * 0.28 + 0.001, R + sh * 0.55, sz + sl * 0.1)], nation_color, Vector3.RIGHT)
	add_part(root, key, "Sub", fill)


# Aircraft carrier: wide flight deck (angled deck or ski-jump), island on
# the starboard side, deck markings and a few aircraft parked on deck.
static func build_carrier(root: Node3D, key: String, look: Dictionary, nation_color: Color):
	set_paint(look, "navy_us")
	var L = f(look, "L", 0.74)
	var B = f(look, "beam", 0.12)
	var D = f(look, "freeboard", 0.06)
	var W = f(look, "deck_w", 0.2)
	var hl = L / 2.0
	var fill = func(st):
		var I = Transform3D()
		# Hull.
		var sections = []
		var n = 9
		for i in n:
			var t = float(i) / (n - 1)
			var width = B / 2.0 * (pow(min(t / 0.3, 1.0), 0.6) if t < 0.3 else 1.0)
			sections.append([-hl + t * L, D * 0.45, max(width, 0.001), D * 0.55 + 0.01])
		sections[0][2] = 0.0
		loft(st, I, sections, "camo", 12, 0.5)
		# Flight deck: an overhanging slab, wider than the hull.
		var deck_y = D + 0.012
		var ang = deg_to_rad(f(look, "angle", 9.0))
		var deck = [Vector3(-W * 0.25, 0, -hl * 0.98), Vector3(W * 0.3, 0, -hl * 0.98), Vector3(W * 0.5, 0, -hl * 0.2),
			Vector3(W * 0.5, 0, hl * 0.95), Vector3(-W * 0.5, 0, hl * 0.95), Vector3(-W * 0.55, 0, hl * 0.1),
			Vector3(-W * 0.6 - sin(ang) * L * 0.2, 0, -hl * 0.25), Vector3(-W * 0.35, 0, -hl * 0.75)]
		prism(st, Transform3D(Basis(), Vector3(0, deck_y - 0.012, 0)), deck.map(func(p): return Vector2(p.x, p.z)), 0.0, 0.012, "camo_light")
		var top = deck.map(func(p): return p + Vector3(0, deck_y + 0.001, 0))
		decal(st, I, top, Color(0.24, 0.25, 0.26))
		# Ski-jump at the bow.
		if b(look, "ski_jump"):
			var ramp = [[-hl * 0.98, 0.0], [-hl * 0.82, 0.0], [-hl * 0.98, 0.028]]
			extrude_x(st, Transform3D(Basis(), Vector3(0, deck_y, 0)), ramp.map(func(q): return Vector2(q[0], q[1])), W * 0.5, Color(0.26, 0.27, 0.28))
		# Angled landing deck line and centre line.
		var a0 = Vector3(-W * 0.05, deck_y + 0.0015, hl * 0.9)
		var a1 = a0 + Vector3(-sin(ang) * L * 0.75, 0, -cos(ang) * L * 0.75)
		for k in [-1.0, 1.0]:
			var off = Vector3(cos(ang), 0, -sin(ang)) * 0.03 * k
			decal(st, I, [a0 + off, a0 + off + Vector3(0.002, 0, 0), a1 + off + Vector3(0.002, 0, 0), a1 + off], Color(0.9, 0.9, 0.85))
		decal(st, I, [Vector3(-0.0015, deck_y + 0.0016, -hl * 0.9), Vector3(0.0015, deck_y + 0.0016, -hl * 0.9),
			Vector3(0.0015, deck_y + 0.0016, hl * 0.2), Vector3(-0.0015, deck_y + 0.0016, hl * 0.2)], Color(0.92, 0.85, 0.3))
		# Hull number painted on the deck.
		box(st, I, Vector3(0, deck_y + 0.001, -hl * 0.55), Vector3(0.03, 0.001, 0.04), Color(0.88, 0.88, 0.85))
		# Island (one or two).
		var islands = look.get("islands", [[0.15, 0.16, 0.08]])
		for isl in islands:
			var iz = float(isl[0]) * L
			var il = float(isl[1]) * L
			var ih = float(isl[2])
			var ix = W * 0.4
			box(st, I, Vector3(ix, deck_y + ih / 2.0, iz), Vector3(0.035, ih, il), "camo_light", 0.08)
			box(st, I, Vector3(ix - 0.018, deck_y + ih * 0.8, iz - il * 0.3), Vector3(0.001, 0.01, il * 0.5), GLASS)
			cyl(st, I, Vector3(ix, deck_y + ih, iz + il * 0.1), 0.004, 0.05, DARK, 6, "y")
			box(st, I, Vector3(ix, deck_y + ih + 0.03, iz + il * 0.1), Vector3(0.03, 0.004, 0.01), Color(0.3, 0.3, 0.3))
			decal(st, I, [Vector3(ix, deck_y + ih + 0.06, iz + il * 0.1), Vector3(ix, deck_y + ih + 0.06, iz + il * 0.1 + 0.025),
				Vector3(ix, deck_y + ih + 0.045, iz + il * 0.1 + 0.025), Vector3(ix, deck_y + ih + 0.045, iz + il * 0.1)], nation_color, Vector3.RIGHT)
		# Parked aircraft: small grey jets or rotors along the deck edge.
		var parked = int(f(look, "parked", 4))
		var heli_deck = b(look, "helo_only")
		for k in parked:
			var pz = hl * 0.2 + k * 0.045
			var px = W * 0.25 if k % 2 == 0 else -W * 0.3
			if pz > hl * 0.9:
				pz = -hl * 0.5 + (k - 3) * 0.05
				px = W * 0.3
			var jet = Transform3D(Basis(Vector3.UP, deg_to_rad(150 if k % 2 == 0 else 210)), Vector3(px, deck_y + 0.004, pz))
			if heli_deck:
				box(st, jet, Vector3.ZERO, Vector3(0.008, 0.007, 0.035), Color(0.4, 0.42, 0.42))
				box(st, jet, Vector3(0, 0.006, 0), Vector3(0.05, 0.001, 0.003), DARK)
			else:
				box(st, jet, Vector3.ZERO, Vector3(0.007, 0.005, 0.04), Color(0.55, 0.57, 0.58), 0.2)
				plate(st, jet * Transform3D(Basis(), Vector3(0, 0.002, 0)), [Vector2(-0.018, 0.008), Vector2(0.018, 0.008), Vector2(0.004, -0.006), Vector2(-0.004, -0.006)], 0.002, Color(0.55, 0.57, 0.58))
				box(st, jet, Vector3(0, 0.008, 0.016), Vector3(0.001, 0.01, 0.01), Color(0.55, 0.57, 0.58))
		# CIWS mounts on sponsons.
		for c in [[W * 0.5, -hl * 0.6], [-W * 0.55, hl * 0.7]]:
			cyl(st, I, Vector3(c[0], deck_y - 0.01, c[1]), 0.009, 0.012, Color(0.85, 0.85, 0.83), 8, "y")
			sphere(st, I, Vector3(c[0], deck_y + 0.008, c[1]), Vector3(0.01, 0.012, 0.01), Color(0.9, 0.9, 0.88), 4, 8)
		# Waterline stripe.
		loft(st, Transform3D(Basis(), Vector3(0, -0.001, 0)), [[-hl + L * 0.05, 0.0, 0.001, 0.004], [-hl + L * 0.2, 0.0, B * 0.42, 0.004],
			[hl - L * 0.05, 0.0, B * 0.5, 0.004], [hl, 0.0, B * 0.48, 0.004]], WATERLINE, 10)
	add_part(root, key, "Carrier", fill)
	var radar = look.get("radar", "bar")
	if radar != "":
		var islands = look.get("islands", [[0.15, 0.16, 0.08]])
		var rnode = Node3D.new()
		rnode.name = "Radar"
		rnode.position = Vector3(W * 0.4, D + 0.012 + float(islands[0][2]) + 0.035, float(islands[0][0]) * L + float(islands[0][1]) * L * 0.1)
		root.add_child(rnode)
		var radar_fill = func(st):
			build_radar(st, radar)
		add_part(rnode, key, "RadarDish", radar_fill)
