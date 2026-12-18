# Small GDScript runtime so the translated vehicle_builder runs in Python.
# Geometry calls collect welded "pieces" (vertices + polygons + material key)
# instead of triangles, so Blender can bevel and smooth them properly.
import math, json

TAU = math.tau
PI = math.pi
INF = float("inf")
sin, cos, floor, sqrt = math.sin, math.cos, math.floor, math.sqrt


def it(x):
    if isinstance(x, (int, float)):
        return range(int(x))
    return x


def deg_to_rad(d):
    return d * PI / 180.0


def sign(x):
    return (x > 0) - (x < 0)


def clamp(x, a, b):
    return max(a, min(b, x))


def lerp(a, b, t):
    return a + (b - a) * t


class Vector2:
    __slots__ = ("x", "y")

    def __init__(self, x=0.0, y=0.0):
        self.x, self.y = float(x), float(y)

    def __add__(s, o): return Vector2(s.x + o.x, s.y + o.y)
    def __sub__(s, o): return Vector2(s.x - o.x, s.y - o.y)
    def __neg__(s): return Vector2(-s.x, -s.y)

    def __mul__(s, o):
        if isinstance(o, Vector2):
            return Vector2(s.x * o.x, s.y * o.y)
        return Vector2(s.x * o, s.y * o)
    __rmul__ = __mul__

    def __truediv__(s, o): return Vector2(s.x / o, s.y / o)
    def __getitem__(s, i): return (s.x, s.y)[i]
    def length(s): return math.hypot(s.x, s.y)


Vector2.ZERO = Vector2()


class Vector3:
    __slots__ = ("x", "y", "z")

    def __init__(self, x=0.0, y=0.0, z=0.0):
        self.x, self.y, self.z = float(x), float(y), float(z)

    def __add__(s, o): return Vector3(s.x + o.x, s.y + o.y, s.z + o.z)
    def __sub__(s, o): return Vector3(s.x - o.x, s.y - o.y, s.z - o.z)
    def __neg__(s): return Vector3(-s.x, -s.y, -s.z)

    def __mul__(s, o):
        if isinstance(o, Vector3):
            return Vector3(s.x * o.x, s.y * o.y, s.z * o.z)
        return Vector3(s.x * o, s.y * o, s.z * o)
    __rmul__ = __mul__

    def __truediv__(s, o):
        if isinstance(o, Vector3):
            return Vector3(s.x / o.x, s.y / o.y, s.z / o.z)
        return Vector3(s.x / o, s.y / o, s.z / o)

    def __getitem__(s, i): return (s.x, s.y, s.z)[i]
    def dot(s, o): return s.x * o.x + s.y * o.y + s.z * o.z
    def cross(s, o): return Vector3(s.y * o.z - s.z * o.y, s.z * o.x - s.x * o.z, s.x * o.y - s.y * o.x)
    def length(s): return math.sqrt(s.dot(s))

    def normalized(s):
        l = s.length()
        return s / l if l > 1e-12 else Vector3()

    def distance_to(s, o): return (s - o).length()
    def tup(s): return (s.x, s.y, s.z)


Vector3.ZERO = Vector3()
Vector3.ONE = Vector3(1, 1, 1)
Vector3.UP = Vector3(0, 1, 0)
Vector3.DOWN = Vector3(0, -1, 0)
Vector3.RIGHT = Vector3(1, 0, 0)
Vector3.LEFT = Vector3(-1, 0, 0)
Vector3.FORWARD = Vector3(0, 0, -1)
Vector3.BACK = Vector3(0, 0, 1)


class Basis:
    # Stored as rows of a 3x3 matrix (m[r][c]); columns are the axes.
    def __init__(self, a=None, b=None, c=None):
        if a is None:
            self.m = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        elif c is not None:
            self.m = [[a.x, b.x, c.x], [a.y, b.y, c.y], [a.z, b.z, c.z]]
        else:
            ax = a.normalized(); t = float(b)
            x, y, z = ax.x, ax.y, ax.z
            co, si = math.cos(t), math.sin(t); C = 1 - co
            self.m = [[co + x * x * C, x * y * C - z * si, x * z * C + y * si],
                      [y * x * C + z * si, co + y * y * C, y * z * C - x * si],
                      [z * x * C - y * si, z * y * C + x * si, co + z * z * C]]

    def __mul__(s, o):
        if isinstance(o, Vector3):
            m = s.m
            return Vector3(m[0][0] * o.x + m[0][1] * o.y + m[0][2] * o.z,
                           m[1][0] * o.x + m[1][1] * o.y + m[1][2] * o.z,
                           m[2][0] * o.x + m[2][1] * o.y + m[2][2] * o.z)
        r = Basis()
        r.m = [[sum(s.m[i][k] * o.m[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
        return r

    @staticmethod
    def from_euler_yxz(e):
        # Godot's default Euler order: Y, then X, then Z (R = Ry * Rx * Rz).
        return Basis(Vector3.UP, e.y) * Basis(Vector3.RIGHT, e.x) * Basis(Vector3.BACK, e.z)


class Transform3D:
    def __init__(self, basis=None, origin=None):
        self.basis = basis if basis is not None else Basis()
        self.origin = origin if origin is not None else Vector3()

    def __mul__(s, o):
        if isinstance(o, Vector3):
            return s.basis * o + s.origin
        return Transform3D(s.basis * o.basis, s.basis * o.origin + s.origin)


class Color:
    def __init__(self, r=0.0, g=0.0, b=0.0, a=1.0):
        if isinstance(r, str):
            h = r.lstrip("#")
            r, g, b = (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
            a = 1.0
        self.r, self.g, self.b, self.a = float(r), float(g), float(b), float(a)

    @staticmethod
    def html(h): return Color(h)
    def darkened(s, k): return Color(s.r * (1 - k), s.g * (1 - k), s.b * (1 - k), s.a)
    def lightened(s, k): return Color(s.r + (1 - s.r) * k, s.g + (1 - s.g) * k, s.b + (1 - s.b) * k, s.a)
    def key(s): return "%.3f,%.3f,%.3f" % (s.r, s.g, s.b)


Color.WHITE = Color(1, 1, 1)
Color.BLACK = Color(0, 0, 0)
Color.MAGENTA = Color(1, 0, 1)


class Rot:
    def __init__(self): self.x = self.y = self.z = 0.0


class Node3D:
    def __init__(self):
        self.name = "Node"
        self.position = Vector3()
        self.rotation = Vector3()
        self.scale = Vector3.ONE
        self.children = []
        self.pieces = None   # list of pieces when this is a mesh part

    @staticmethod
    def new(): return Node3D()
    def add_child(s, c): s.children.append(c)


# ------------------------------------------------------------
# Piece collection
# ------------------------------------------------------------

class St:
    def __init__(self):
        self.pieces = []

    def piece(self, mat):
        p = {"v": [], "f": [], "mat": mat}
        self.pieces.append(p)
        return p


def mat_key(color):
    if isinstance(color, Color):
        return color
    return str(color)   # "camo", "camo_dark", "camo_light"


def add_poly(p, idx, inside):
    # Orient the polygon so its normal points away from `inside`.
    v = p["v"]
    pts = [v[i] for i in idx]
    c = Vector3()
    for q in pts:
        c = c + q
    c = c / len(pts)
    n = Vector3()
    for i in range(len(pts)):
        a, b = pts[i], pts[(i + 1) % len(pts)]
        n = n + Vector3((a.y - b.y) * (a.z + b.z), (a.z - b.z) * (a.x + b.x), (a.x - b.x) * (a.y + b.y))
    if n.length() < 1e-14:
        return
    if n.dot(c - inside) < 0:
        idx = list(reversed(idx))
    p["f"].append(list(idx))


def dedupe_ring(ring):
    # Collapse a ring whose points all coincide (closed loft end / cone tip).
    c = Vector3()
    for q in ring:
        c = c + q
    c = c / len(ring)
    if max((q - c).length() for q in ring) < 1e-5:
        return [c]
    return ring


def tube(st, rings, mat, caps=(True, True), inside=None):
    # Joins rings of equal length into one welded surface. A ring of one point
    # becomes a pointed end.
    p = st.piece(mat)
    rings = [dedupe_ring(r) for r in rings]
    if inside is None:
        inside = Vector3()
        n = 0
        for r in rings:
            for q in r:
                inside = inside + q; n += 1
        inside = inside / n
    starts = []
    for r in rings:
        starts.append(len(p["v"]))
        p["v"].extend(r)
    for k in range(len(rings) - 1):
        a, b = rings[k], rings[k + 1]
        sa, sb = starts[k], starts[k + 1]
        # local inside point between the two rings, for orientation
        mid = Vector3()
        for q in a + b:
            mid = mid + q
        mid = mid / (len(a) + len(b))
        n = max(len(a), len(b))
        for i in range(n):
            j = (i + 1) % n
            if len(a) == 1:
                add_poly(p, [sa, sb + i, sb + j], mid)
            elif len(b) == 1:
                add_poly(p, [sa + i, sa + j, sb], mid)
            else:
                add_poly(p, [sa + i, sa + j, sb + j, sb + i], mid)
    if caps[0] and len(rings[0]) > 2:
        add_poly(p, list(range(starts[0], starts[0] + len(rings[0]))), inside)
    if caps[1] and len(rings[-1]) > 2:
        add_poly(p, list(range(starts[-1], starts[-1] + len(rings[-1]))), inside)
    return p


# ------------------------------------------------------------
# Primitives (same signatures as vehicle_builder.gd)
# ------------------------------------------------------------

def face(st, xf, pts, color, inside, shade=0.0):
    if len(pts) < 3:
        return
    p = st.piece(mat_key(color))
    p["v"] = [xf * q for q in pts]
    add_poly(p, list(range(len(pts))), xf * inside)
    p["flat"] = True


def decal(st, xf, pts, color, up=Vector3.UP):
    if len(pts) < 3:
        return
    p = st.piece(mat_key(color))
    p["v"] = [xf * q for q in pts]
    wn = (xf.basis * up).normalized()
    c = Vector3()
    for q in p["v"]:
        c = c + q
    c = c / len(p["v"])
    add_poly(p, list(range(len(pts))), c - wn)
    p["decal"] = True


def solid(st, xf, bottom, top, color, cap_bottom=True, cap_top=True):
    tube(st, [[xf * q for q in bottom], [xf * q for q in top]], mat_key(color), (cap_bottom, cap_top))


def detail_sides(sides):
    sides = int(sides)
    if sides >= 8:
        return sides * 2
    return max(sides, 6) if sides > 4 else sides


def cyl(st, xf, start, r0, length, color, sides=10, axis="z", r1=-1.0, smooth=True):
    if r1 < 0:
        r1 = r0
    basis = Basis()
    if axis == "x":
        basis = Basis(Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0))
    elif axis == "y":
        basis = Basis(Vector3.RIGHT, PI / 2.0)
    full = xf * Transform3D(basis, start)
    n = detail_sides(sides)
    r = max(abs(r0), abs(r1))
    if r < 0.004:
        n = min(n, 6)
    elif r < 0.012:
        n = min(n, 12)
    ring0, ring1 = [], []
    for i in range(n):
        a = TAU * i / n
        ring0.append(full * Vector3(cos(a) * r0, sin(a) * r0, 0))
        ring1.append(full * Vector3(cos(a) * r1, sin(a) * r1, -length))
    p = tube(st, [ring0, ring1], mat_key(color), inside=full * Vector3(0, 0, -length / 2.0))
    if r < 0.04:
        p["nobevel"] = True


def loft(st, xf, sections, color, sides=12, flat_bottom=0.0):
    n = detail_sides(sides) if sides > 6 else sides
    rings = []
    for s in sections:
        ring = []
        for i in range(n):
            a = TAU * i / n
            y = sin(a) * s[3]
            if flat_bottom > 0.0 and y < -s[3] * (1.0 - flat_bottom):
                y = -s[3] * (1.0 - flat_bottom)
            ring.append(xf * Vector3(cos(a) * s[2], s[1] + y, s[0]))
        rings.append(ring)
    p = tube(st, rings, mat_key(color))
    if sides <= 6:
        p["flat"] = True


def sphere(st, xf, center, radius, color, rings=6, sides=10):
    rings = int(rings) * 2
    n = detail_sides(sides)
    rr = []
    for r in range(rings + 1):
        v = PI * r / rings - PI / 2.0
        ring = []
        for i in range(n):
            a = TAU * i / n
            d = Vector3(cos(v) * cos(a), sin(v), cos(v) * sin(a))
            ring.append(xf * (center + d * radius))
        rr.append(ring)
    tube(st, rr, mat_key(color), caps=(False, False), inside=xf * center)


def smooth_quad(st, xf, a, b, c, d, na, nb, color, inside):
    face(st, xf, [a, b, c, d], color, inside)


# ------------------------------------------------------------
# Parts and paint
# ------------------------------------------------------------

PAINT = {"palette": None, "pattern": "plain", "scale": 9.0, "seed": 0}


def make_set_paint(palettes):
    def set_paint(look, fallback):
        name = look.get("palette", fallback)
        if name not in palettes:
            name = fallback
        pal = palettes[name]
        PAINT["palette"] = pal
        PAINT["name"] = name
        PAINT["pattern"] = look.get("pattern", "blotch" if len(pal) > 1 else "plain")
        PAINT["scale"] = float(look.get("pattern_scale", 9.0))
        PAINT["seed"] = int(look.get("seed", 0))
    return set_paint


def add_part(parent, key, part_name, fill, position=Vector3.ZERO):
    st = St()
    fill(st)
    mi = Node3D()
    mi.name = part_name
    mi.position = position
    mi.pieces = st.pieces
    parent.add_child(mi)
    return mi


def weather(mesh, part_name):
    return mesh


def material():
    return None


def install(ns, looks):
    """Replace the translated helpers with the native ones above."""
    for name in ["face", "decal", "solid", "cyl", "loft", "sphere", "smooth_quad", "add_part", "weather", "material"]:
        ns[name] = globals()[name]
    ns["set_paint"] = make_set_paint(ns["PALETTES"])
    ns["get_look"] = lambda unit_name: looks.get(unit_name, {})
