extends RefCounted

# Small helpers for building low-poly models in code (vertex colored).
# All shapes take a Transform3D so parts can be moved and rotated.


static func begin() -> SurfaceTool:
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st


static func tri(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, color: Color):
	var pa = xf * a
	var pb = xf * b
	var pc = xf * c
	var normal = (pc - pa).cross(pb - pa).normalized()
	for p in [pa, pb, pc]:
		st.set_normal(normal)
		st.set_color(color)
		st.add_vertex(p)


static func quad(st: SurfaceTool, xf: Transform3D, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color):
	tri(st, xf, a, b, c, color)
	tri(st, xf, a, c, d, color)


# Box centered at `center` (in xf space). `taper` shrinks the top face
# (0 = straight sides) for sloped armor and roofs.
static func box(st: SurfaceTool, xf: Transform3D, center: Vector3, size: Vector3, color: Color, taper := 0.0, top_shift := 0.0):
	var h = size / 2.0
	var tx = h.x * (1.0 - taper)
	var tz = h.z * (1.0 - taper)
	var s = top_shift
	var b0 = center + Vector3(-h.x, -h.y, -h.z)
	var b1 = center + Vector3(h.x, -h.y, -h.z)
	var b2 = center + Vector3(h.x, -h.y, h.z)
	var b3 = center + Vector3(-h.x, -h.y, h.z)
	var t0 = center + Vector3(-tx, h.y, -tz + s)
	var t1 = center + Vector3(tx, h.y, -tz + s)
	var t2 = center + Vector3(tx, h.y, tz + s)
	var t3 = center + Vector3(-tx, h.y, tz + s)
	var top = color.lightened(0.08)
	var side = color
	var dark = color.darkened(0.15)
	quad(st, xf, t0, t1, t2, t3, top)          # top
	quad(st, xf, b3, b2, b1, b0, dark)         # bottom
	quad(st, xf, b0, b1, t1, t0, side)         # front (-z)
	quad(st, xf, b2, b3, t3, t2, side)         # back (+z)
	quad(st, xf, b1, b2, t2, t1, dark)         # right
	quad(st, xf, b3, b0, t0, t3, dark)         # left


# Cylinder along local -z from `start` (length `length`), or along +y when
# `upright` is true.
static func cylinder(st: SurfaceTool, xf: Transform3D, start: Vector3, radius: float, length: float, color: Color,
		sides := 8, upright := false, end_radius := -1.0):
	if end_radius < 0:
		end_radius = radius
	var axis_xf = Transform3D(Basis(), start)
	if upright:
		axis_xf = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), start)
	var full = xf * axis_xf
	for i in sides:
		var a0 = TAU * i / sides
		var a1 = TAU * (i + 1) / sides
		var p0 = Vector3(cos(a0) * radius, sin(a0) * radius, 0)
		var p1 = Vector3(cos(a1) * radius, sin(a1) * radius, 0)
		var q0 = Vector3(cos(a0) * end_radius, sin(a0) * end_radius, -length)
		var q1 = Vector3(cos(a1) * end_radius, sin(a1) * end_radius, -length)
		quad(st, full, p0, p1, q1, q0, color)
		tri(st, full, Vector3.ZERO, p1, p0, color.darkened(0.1))
		if end_radius > 0.0001:
			tri(st, full, Vector3(0, 0, -length), q0, q1, color.lightened(0.05))


static func sphere(st: SurfaceTool, xf: Transform3D, center: Vector3, radius: float, color: Color, rings := 4, sides := 8):
	for r in rings:
		var v0 = PI * r / rings - PI / 2.0
		var v1 = PI * (r + 1) / rings - PI / 2.0
		for i in sides:
			var a0 = TAU * i / sides
			var a1 = TAU * (i + 1) / sides
			var p00 = center + Vector3(cos(v0) * cos(a0), sin(v0), cos(v0) * sin(a0)) * radius
			var p01 = center + Vector3(cos(v0) * cos(a1), sin(v0), cos(v0) * sin(a1)) * radius
			var p10 = center + Vector3(cos(v1) * cos(a0), sin(v1), cos(v1) * sin(a0)) * radius
			var p11 = center + Vector3(cos(v1) * cos(a1), sin(v1), cos(v1) * sin(a1)) * radius
			quad(st, xf, p00, p01, p11, p10, color)


# Flat ring on the ground (team marker under units).
static func ring(st: SurfaceTool, radius: float, width: float, color: Color, sides := 24):
	var xf = Transform3D()
	for i in sides:
		var a0 = TAU * i / sides
		var a1 = TAU * (i + 1) / sides
		var o0 = Vector3(cos(a0), 0, sin(a0)) * radius
		var o1 = Vector3(cos(a1), 0, sin(a1)) * radius
		var i0 = Vector3(cos(a0), 0, sin(a0)) * (radius - width)
		var i1 = Vector3(cos(a1), 0, sin(a1)) * (radius - width)
		quad(st, xf, i0, o0, o1, i1, color)


static func vertex_color_material() -> StandardMaterial3D:
	var m = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.75
	m.metallic = 0.15
	return m
