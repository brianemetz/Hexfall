# Builds a Blender model (.glb) for every unit look in Data/unit_looks.json
# and saves them in Assets/Models/Units, where the game picks them up.
#
#   pip install bpy          (Blender as a Python module; needs Python 3.13)
#   python tools/unit_models/build_unit_models.py            (all units)
#   python tools/unit_models/build_unit_models.py "T-90M"    (just one)
#
# Shapes come from the game's own vehicle_builder.gd (translated to Python by
# gd2py.py), so every unit keeps its look. Blender adds what the code models
# can't: welded, bevelled edges with proper smoothing, finer curves,
# painted camouflage textures with grime, and physically based materials
# (metal, rubber, glass, paint).
#
# Axes: the game's -Z (front) is Blender +Y; the exporter turns it back.
import bpy, bmesh, json, math, os, sys, time, zlib
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gdrt
import gd2py
import details

game = os.path.normpath(os.path.join(HERE, "..", ".."))
out_dir = os.path.join(game, "Assets", "Models", "Units")
only = sys.argv[1:]

looks = json.load(open(os.path.join(game, "Data/unit_looks.json")))["looks"]
units = json.load(open(os.path.join(game, "Data/units.json")))["units"]
nations = json.load(open(os.path.join(game, "Data/nations.json")))["nations"]

ns = {}
exec("from gdrt import *", ns)
# The game's own model builder, translated from GDScript.
exec(gd2py.translate(open(os.path.join(game, "Scripts", "View3D", "vehicle_builder.gd")).read()), ns)
gdrt.install(ns, looks)
details.install(ns)
import aircraft
aircraft.install(ns)

# Godot (x, y, z) -> Blender (x, -z, y)
C = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
C4 = C.to_4x4()

TEX = 512          # camouflage texture size
TILE = 1.0         # game units covered by one texture tile
BEVEL = 0.0011     # edge bevel width in game units
SHARP = math.radians(32)


# ------------------------------------------------------------
# Camouflage texture (tileable), with grime and weathering
# ------------------------------------------------------------

def periodic_noise(rng, n, kmax, power=1.2):
    u = np.arange(n) / n
    U, V = np.meshgrid(u, u, indexing="xy")
    out = np.zeros((n, n), np.float32)
    for kx in range(-kmax, kmax + 1):
        for ky in range(0, kmax + 1):
            if kx == 0 and ky == 0:
                continue
            k = math.hypot(kx, ky)
            if k > kmax:
                continue
            amp = 1.0 / (k ** power)
            ph = rng.uniform(0, math.tau)
            out += (amp * np.cos(math.tau * (kx * U + ky * V) + ph)).astype(np.float32)
    out -= out.mean()
    out /= (np.abs(out).max() + 1e-6)
    return out


def camo_image(paint):
    pal = paint["palette"]
    seed = (zlib.crc32(paint["name"].encode()) % 1000) * 7 + paint["seed"]
    rng = np.random.default_rng(abs(seed))
    cols = np.array([[c.r, c.g, c.b] for c in pal], np.float32)
    pattern = paint["pattern"]
    n = TEX
    scale = paint["scale"]
    # Blob frequency in waves per tile, matched to the code models.
    kb = max(3, int(round(scale * 1.7 * TILE / math.tau * 2.4)))
    idx = np.zeros((n, n), np.int32)
    if len(pal) > 1 and pattern != "plain":
        if pattern == "stripes":
            u = np.arange(n) / n
            U, V = np.meshgrid(u, u, indexing="xy")
            warp = periodic_noise(rng, n, 4) * 1.6
            a = max(1, kb // 2)
            v = np.sin(math.tau * (a * U + kb * V) + warp)
            idx = np.where(v > -0.1, 1, 0)
            if len(pal) > 2:
                idx = np.where(v > 0.55, 2, idx)
        elif pattern == "digital":
            cells = int(40 * TILE)
            v = periodic_noise(rng, cells, max(2, kb // 2 + 2), 1.0)
            v = v + rng.uniform(-0.35, 0.35, v.shape).astype(np.float32)
            small = np.where(v > 0.0, 1, 0)
            if len(pal) > 2:
                small = np.where(v > 0.55, 2, small)
            rep = n // cells + 1
            idx = np.kron(small, np.ones((rep, rep), np.int32))[:n, :n]
        else:
            v = periodic_noise(rng, n, kb + 2, 1.3)
            # Crisp but slightly ragged edges.
            v = v + periodic_noise(rng, n, 24, 0.8) * 0.12
            idx = np.where(v > 0.05, 1, 0)
            if len(pal) > 2:
                idx = np.where(v > 0.58, 2, idx)
    img = cols[np.clip(idx, 0, len(pal) - 1)]
    # Weathering: less saturation, mottled grime and fine grain.
    lum = img @ np.array([0.3, 0.59, 0.11], np.float32)
    img = lum[..., None] + (img - lum[..., None]) * 0.85
    grime = periodic_noise(rng, n, 10, 1.0)
    streak = periodic_noise(rng, n, 30, 0.7)
    img *= (0.93 + 0.1 * grime + 0.04 * streak)[..., None]
    img *= (1.0 + rng.normal(0, 0.018, (n, n)).astype(np.float32))[..., None]
    return np.clip(img, 0, 1)


def detail_normal_image():
    # Tileable plate detail: panel seams, rivet lines and faint casting
    # texture, as a tangent-space normal map.
    n = TEX
    rng = np.random.default_rng(7)
    h = periodic_noise(rng, n, 40, 0.9) * 0.25
    u = np.arange(n)
    U, V = np.meshgrid(u, u, indexing="xy")
    # Panel seams on an irregular grid.
    for pos in (0, 171, 307, 430):
        h -= 1.2 * np.exp(-((U - pos) % n) ** 2 / 3.0)
    for pos in (0, 96, 250, 389):
        h -= 1.2 * np.exp(-((V - pos) % n) ** 2 / 3.0)
    # Rivets along some seams.
    for pos in (171, 389):
        for k in range(0, n, 16):
            d2 = ((U - pos - 6) % n) ** 2 + ((V - k) % n) ** 2
            h += 1.0 * np.exp(-d2 / 4.0)
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nz = np.ones_like(h)
    nx, ny = -dx * 0.9, -dy * 0.9
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    rgb = np.stack([nx / l, ny / l, nz / l], -1) * 0.5 + 0.5
    return rgb.astype(np.float32)


_detail = None


def make_image(name, rgb, non_color=False):
    n = rgb.shape[0]
    im = bpy.data.images.new(name, n, n, alpha=False)
    # sRGB values; Blender stores image pixels as given for byte images.
    rgba = np.ones((n, n, 4), np.float32)
    rgba[..., :3] = rgb
    if non_color:
        im.colorspace_settings.name = "Non-Color"
    im.pixels.foreach_set(rgba.ravel())
    im.pack()
    return im


# ------------------------------------------------------------
# Materials
# ------------------------------------------------------------

def principled(name):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.use_backface_culling = True
    return m, m.node_tree.nodes["Principled BSDF"], m.node_tree


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


class Mats:
    def __init__(self, paint):
        self.paint = paint
        self.cache = {}
        self.image = None

    def get(self, key):
        k = key if isinstance(key, str) else key.key()
        if k in self.cache:
            return self.cache[k]
        if isinstance(key, str):
            m = self.paint_material(key)
        else:
            m = self.plain_material(key)
        self.cache[k] = m
        return m

    def paint_material(self, kind):
        if self.image is None:
            self.image = make_image("Camo", camo_image(self.paint))
        m, bsdf, tree = principled("Paint" + {"camo": "", "camo_dark": "Dark", "camo_light": "Light"}.get(kind, ""))
        tex = tree.nodes.new("ShaderNodeTexImage")
        tex.image = self.image
        # Multipliers are linear (glTF), so 0.5 here is about 0.74 on screen.
        factor = {"camo": 0.86, "camo_dark": 0.5, "camo_light": 1.0}.get(kind, 0.86)
        if factor < 0.999:
            mix = tree.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            tree.links.new(tex.outputs["Color"], mix.inputs[6])
            mix.inputs[7].default_value = (factor, factor, factor, 1)
            tree.links.new(mix.outputs[2], bsdf.inputs["Base Color"])
        else:
            tree.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.72
        bsdf.inputs["Metallic"].default_value = 0.0
        global _detail
        if _detail is None:
            _detail = detail_normal_image()
        detail_img = bpy.data.images.get("Detail") or make_image("Detail", _detail, True)
        ntex = tree.nodes.new("ShaderNodeTexImage")
        ntex.image = detail_img
        nmap = tree.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = 0.8
        tree.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        tree.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
        return m

    def plain_material(self, c):
        r, g, b = c.r, c.g, c.b
        lum = 0.3 * r + 0.59 * g + 0.11 * b
        sat = max(r, g, b) - min(r, g, b)
        rough, metal = 0.6, 0.0
        if b > r + 0.08 and lum < 0.3:          # glass and canopies
            rough, metal = 0.06, 0.0
        elif lum < 0.09:                          # rubber, tyres, gaps
            rough, metal = 0.92, 0.0
        elif sat < 0.04 and lum < 0.32:           # steel, gun metal
            rough, metal = 0.42, 0.75
        elif lum > 0.7:                           # missiles, white paint
            rough, metal = 0.45, 0.0
        m, bsdf, tree = principled("C_" + c.key())
        bsdf.inputs["Base Color"].default_value = (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), 1)
        bsdf.inputs["Roughness"].default_value = rough
        bsdf.inputs["Metallic"].default_value = metal
        return m


# ------------------------------------------------------------
# Scene building
# ------------------------------------------------------------

def bake_scale(node, s):
    node.position = node.position * s
    if node.pieces:
        for p in node.pieces:
            p["v"] = [q * s for q in p["v"]]
    for c in node.children:
        bake_scale(c, s)


def local_matrix(node):
    b = gdrt.Basis.from_euler_yxz(node.rotation)
    m = Matrix([[b.m[i][j] for j in range(3)] for i in range(3)])
    rot = C @ m @ C.transposed()
    t = C @ Vector(node.position.tup())
    return Matrix.Translation(t) @ rot.to_4x4()


def build_mesh(name, pieces, mats, world):
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    bw = bm.edges.layers.float.new("bevel_weight_edge")
    mat_index = {}
    materials = []
    for p in pieces:
        key = p["mat"]
        k = key if isinstance(key, str) else key.key()
        if k not in mat_index:
            mat_index[k] = len(materials)
            materials.append(mats.get(key))
        verts = [bm.verts.new(C @ Vector(q.tup())) for q in p["v"]]
        if not verts:
            continue
        lo = [min(v.co[i] for v in verts) for i in range(3)]
        hi = [max(v.co[i] for v in verts) for i in range(3)]
        ext = sorted(hi[i] - lo[i] for i in range(3))
        big = ext[2] > 0.045 and ext[1] > 0.008 and not p.get("nobevel")
        for f in p["f"]:
            try:
                face = bm.faces.new([verts[i] for i in f])
            except ValueError:
                continue
            face.material_index = mat_index[k]
            face.smooth = not p.get("flat", False)
            if big:
                face.tag = True
    bm.normal_update()
    # Box-projected UVs in model space, so camouflage runs on across parts.
    for face in bm.faces:
        n = face.normal
        ax = max(range(3), key=lambda i: abs(n[i]))
        for loop in face.loops:
            w = world @ loop.vert.co
            if ax == 0:
                u, v = w.y, w.z
            elif ax == 1:
                u, v = w.x, w.z
            else:
                u, v = w.x, w.y
            loop[uv].uv = (u / TILE, v / TILE)
    # Sharp edges where faces meet at a hard angle; smooth elsewhere.
    for e in bm.edges:
        if len(e.link_faces) == 2:
            a, b = e.link_faces
            if a.normal.angle(b.normal, 0.0) > SHARP or not (a.smooth and b.smooth):
                e.smooth = False
                # Only bigger pieces get rounded edges; tiny bolts and
                # track shoes would just gain triangles.
                if a.tag and b.tag and a.normal.angle(b.normal, 0.0) > SHARP:
                    e[bw] = 1.0
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in materials:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    bev = ob.modifiers.new("Bevel", "BEVEL")
    bev.width = BEVEL
    bev.segments = 2
    bev.limit_method = "WEIGHT"
    bev.harden_normals = True
    bev.use_clamp_overlap = True
    return ob


def make_objects(node, parent, parent_world, mats):
    local = local_matrix(node)
    world = parent_world @ local
    if node.pieces is not None:
        ob = build_mesh(node.name, node.pieces, mats, world)
    else:
        ob = bpy.data.objects.new(node.name, None)
        bpy.context.collection.objects.link(ob)
    ob.parent = parent
    ob.matrix_parent_inverse = Matrix.Identity(4)
    ob.matrix_basis = local
    for c in node.children:
        make_objects(c, ob, world, mats)


def clear_scene():
    for coll in (bpy.data.objects, bpy.data.meshes, bpy.data.materials, bpy.data.images):
        for item in list(coll):
            coll.remove(item)


def nation_color(unit_name):
    nation = units.get(unit_name, {}).get("nation", "")
    if nation in nations:
        return gdrt.Color(nations[nation]["color"])
    return gdrt.Color(0.75, 0.75, 0.75)


def file_stem(unit_name):
    return unit_name.replace("/", "-").replace(":", "")


def build_unit(unit_name, path):
    clear_scene()
    root = ns["build"](unit_name, nation_color(unit_name))
    if root is None:
        return False
    s = root.scale.x
    bake_scale(root, s)
    mats = Mats(dict(gdrt.PAINT))
    for c in root.children:
        make_objects(c, None, Matrix.Identity(4), mats)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
        export_image_format="JPEG", export_jpeg_quality=88, export_cameras=False, export_lights=False,
        export_animations=False, export_extras=False, export_vertex_color="NONE")
    return True


if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(out_dir, exist_ok=True)
    names = only if only else list(looks.keys())
    t0 = time.time()
    done = 0
    for i, name in enumerate(names):
        path = os.path.join(out_dir, file_stem(name) + ".glb")
        try:
            if build_unit(name, path):
                done += 1
        except Exception as e:
            import traceback
            print("FAILED", name)
            traceback.print_exc()
        if i % 20 == 0:
            print("%d/%d  %.0fs" % (i + 1, len(names), time.time() - t0), flush=True)
    print("built", done, "of", len(names), "in %.0fs" % (time.time() - t0))
