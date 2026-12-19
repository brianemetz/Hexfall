# Higher-detail aircraft for the Blender build: jets, bombers, tankers and
# helicopter rotors. Same look parameters as vehicle_builder.gd (see
# Data/unit_looks.json), so every aircraft keeps its type and proportions,
# but the shapes are proper airframes instead of plates and tubes:
#
#   - fuselage built from rounded-square cross-sections (smooth nose,
#     cockpit hump, intake cheeks, tapering tail);
#   - wings, tails and canards with a real airfoil section and wingtips;
#   - intakes with dark mouths, engine nozzles with afterburner rings;
#   - missiles and bombs with fins, on pylons; drop tanks;
#   - thin, tapered rotor blades for helicopters.
#
# Game axes: -Z is the nose, +Y up, +X right. One map hex is about 1 unit.
import math
from gdrt import *

_ns = None

NOZZLE = Color(0.22, 0.21, 0.2)
BURNER = Color(0.06, 0.06, 0.06)
WHITE_STORE = Color(0.82, 0.82, 0.79)
OLIVE_STORE = Color(0.34, 0.35, 0.28)
BLADE = Color(0.16, 0.16, 0.16)
CANOPY = Color(0.15, 0.23, 0.3)
CANOPY_GOLD = Color(0.42, 0.34, 0.16)


def g(name):
    return _ns[name]


# ------------------------------------------------------------
# Shapes
# ------------------------------------------------------------

def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def profile_at(keys, t):
    # keys: list of (t, values...) sorted by t; smooth interpolation.
    if t <= keys[0][0]:
        return keys[0][1:]
    for i in range(len(keys) - 1):
        a, b = keys[i], keys[i + 1]
        if t <= b[0]:
            k = smooth((t - a[0]) / max(b[0] - a[0], 1e-6))
            return tuple(a[j] + (b[j] - a[j]) * k for j in range(1, len(a)))
    return keys[-1][1:]


def se_ring(z, yc, w, h, n=24, p=2.4, xc=0.0, bottom=1.0):
    # Rounded square (superellipse) cross-section; p=2 is an ellipse, higher
    # is boxier, lower than 2 is diamond-like. `bottom` squashes the lower half.
    pts = []
    e = 2.0 / p
    for i in range(n):
        a = TAU * i / n
        c, s = math.cos(a), math.sin(a)
        x = math.copysign(abs(c) ** e, c) * w
        y = math.copysign(abs(s) ** e, s) * h
        if y < 0:
            y *= bottom
        pts.append(Vector3(xc + x, yc + y, z))
    return pts


def body(st, keys, z0, z1, stations, mat, n=24, xc=0.0, caps=(True, True)):
    # keys: (t, w, h, yc, p, bottom) along t in 0..1 from z0 to z1.
    rings = []
    for k in range(stations + 1):
        t = k / stations
        # More stations near the ends, where the shape changes fastest.
        t = 0.5 - 0.5 * math.cos(t * PI)
        w, h, yc, p, bottom = profile_at(keys, t)
        z = z0 + (z1 - z0) * t
        if w < 1e-5 or h < 1e-5:
            rings.append([Vector3(xc, yc, z)] * n)
        else:
            rings.append(se_ring(z, yc, w, h, n, p, xc, bottom))
    return tube(st, rings, mat, caps)


def airfoil(c, tr, n=9):
    # Upper and lower surface points (u along chord 0..1, thickness) for a
    # NACA 00xx-like section, denser at the leading edge.
    pts = []
    for i in range(n + 1):
        u = (1 - math.cos(i / n * PI)) / 2.0
        t = 5 * tr * (0.2969 * math.sqrt(u) - 0.126 * u - 0.3516 * u * u + 0.2843 * u ** 3 - 0.1036 * u ** 4)
        pts.append((u, t))
    upper = pts
    lower = [(u, -t) for (u, t) in reversed(pts[1:-1])]
    return upper + lower


def surface(st, root_le, tip_le, root_c, tip_c, thick_dir, tr, mat, stations=2, tip_round=True):
    # A lifting surface: chord along +Z from the leading edge, thickness along
    # `thick_dir`. Root and tip are capped; the tip gets a small rounded cap.
    sec = airfoil(1.0, tr)
    rings = []
    for k in range(stations + 1):
        s = k / stations
        le = root_le + (tip_le - root_le) * s
        c = root_c + (tip_c - root_c) * s
        ring = []
        for (u, t) in sec:
            ring.append(le + Vector3(0, 0, c * u) + thick_dir * (t * max(c, 0.004)))
        rings.append(ring)
    p = tube(st, rings, mat, (True, True))
    if max(root_c, tip_c) < 0.03:
        p["nobevel"] = True
    return p


def rot_z(v, ang):
    c, s = math.cos(ang), math.sin(ang)
    return Vector3(v.x * c - v.y * s, v.x * s + v.y * c, v.z)


# ------------------------------------------------------------
# Stores
# ------------------------------------------------------------

def missile(st, pos, length, r, color=WHITE_STORE, fins=True):
    # Nose at -Z.
    I = Transform3D()
    nose = length * 0.16
    rings = []
    n = 12
    for (z, rr) in [(0.0, 0.0), (nose * 0.35, r * 0.55), (nose * 0.7, r * 0.88), (nose, r), (length, r), (length + 0.001, r * 0.7)]:
        ring = []
        for i in range(n):
            a = TAU * i / n
            ring.append(pos + Vector3(math.cos(a) * rr, math.sin(a) * rr, z - length / 2.0))
        rings.append(ring)
    p = tube(st, rings, color)
    p["nobevel"] = True
    if fins:
        for k in range(4):
            a = PI / 4 + k * PI / 2
            d = Vector3(math.cos(a), math.sin(a), 0)
            t = Vector3(-math.sin(a), math.cos(a), 0)
            for (z0, span, ch) in [(length * 0.82, r * 2.2, length * 0.16), (length * 0.3, r * 1.2, length * 0.1)]:
                le = pos + Vector3(0, 0, z0 - length / 2.0) + d * r * 0.9
                q = surface(st, le, le + d * span + Vector3(0, 0, ch * 0.4), ch, ch * 0.45, t, 0.08, color, 1)
                q["nobevel"] = True


def bomb(st, pos, length, r, color=OLIVE_STORE):
    keys = [(0.0, 0.0, 0.0, 0.0, 2.0, 1.0), (0.12, r * 0.75, r * 0.75, 0.0, 2.0, 1.0), (0.3, r, r, 0.0, 2.0, 1.0),
            (0.75, r * 0.9, r * 0.9, 0.0, 2.0, 1.0), (1.0, r * 0.45, r * 0.45, 0.0, 2.0, 1.0)]
    rings = []
    n = 12
    for k in range(9):
        t = k / 8
        w, h, yc, p_, b_ = profile_at(keys, t)
        rings.append([Vector3(pos.x, pos.y, pos.z - length / 2 + length * t) + v for v in
                      ([Vector3()] * n if w < 1e-5 else [Vector3(math.cos(TAU * i / n) * w, math.sin(TAU * i / n) * h, 0) for i in range(n)])])
    p = tube(st, rings, color)
    p["nobevel"] = True
    for k in range(4):
        a = PI / 4 + k * PI / 2
        d = Vector3(math.cos(a), math.sin(a), 0)
        t = Vector3(-math.sin(a), math.cos(a), 0)
        le = pos + Vector3(0, 0, length * 0.32) + d * r * 0.4
        q = surface(st, le, le + d * r * 1.3 + Vector3(0, 0, length * 0.05), length * 0.18, length * 0.12, t, 0.06, color, 1)
        q["nobevel"] = True


def drop_tank(st, pos, length, r):
    keys = [(0.0, 0.0, 0.0, 0.0, 2.0, 1.0), (0.2, r * 0.85, r * 0.85, 0.0, 2.0, 1.0), (0.4, r, r, 0.0, 2.0, 1.0),
            (0.8, r * 0.85, r * 0.85, 0.0, 2.0, 1.0), (1.0, 0.0, 0.0, 0.0, 2.0, 1.0)]
    p = body(st, keys, pos.z - length / 2, pos.z + length / 2, 10, "camo_light", 14, pos.x)
    # body() centres on y=yc; move it to the pod's height
    for i, v in enumerate(p["v"]):
        p["v"][i] = Vector3(v.x, v.y + pos.y, v.z)
    p["nobevel"] = True


def pylon(st, top, bottom_y, length):
    h = top.y - bottom_y
    g("box")(st, Transform3D(), Vector3(top.x, bottom_y + h / 2, top.z), Vector3(0.003, h, length), "camo")


# ------------------------------------------------------------
# Jets, bombers and transports
# ------------------------------------------------------------

def wing_planform(wing, hs, fw, root_z, chord, sweep, tip_chord):
    # (root LE z, root chord, tip LE z, tip chord, root x) like the game's outlines.
    rx = fw * 0.75
    if wing == "delta":
        return (root_z - chord * 0.6, chord * 1.05, root_z + chord * 0.33, chord * 0.12, rx)
    if wing == "straight":
        return (root_z - chord * 0.5, chord, root_z - tip_chord * 0.5, tip_chord, rx)
    if wing == "trap":
        return (root_z - chord * 0.55, chord, root_z + sweep - tip_chord * 0.3, tip_chord, rx)
    return (root_z - chord * 0.5, chord, root_z + sweep, tip_chord, rx)


def build_jet(root, key, look, nation_color):
    g("set_paint")(look, "air_us")
    f, b = g("f"), g("b")
    L = f(look, "L", 0.5)
    span = f(look, "span", 0.36)
    wing = look.get("wing", "swept")
    engines = int(f(look, "engines", 2))
    tails = int(f(look, "tails", 2))
    cant = f(look, "cant", 15.0)
    fw = f(look, "fuse_w", 0.032)
    fh = f(look, "fuse_h", 0.03)
    hl = L / 2.0
    bomber = b(look, "bomber")
    stealth = b(look, "stealth")
    props = b(look, "props")
    intake = look.get("intake", "side")
    nose_len = f(look, "nose", 0.12)
    high_wing = props or any(s in key for s in ["Il-78", "YY-20", "A400M", "KC-130", "B-52"])
    airliner = any(s in key for s in ["KC-46", "Voyager", "A330", "707"])

    def fill(st):
        I = Transform3D()
        tn = min(nose_len / L, 0.32)
        twin = engines >= 2
        p_box = 1.6 if stealth else (2.3 if not bomber else 2.05)
        tail_w = (1.05 if twin else 0.55) if engines > 0 else 0.25
        tail_h = 0.7 if engines > 0 else 0.3
        cheek = 1.0
        if intake == "side":
            cheek = 1.3
        elif intake == "under":
            cheek = 1.15
        canopy_t = tn * 1.05
        # (t, w, h, yc, p, bottom) in units of fw/fh.
        keys = [
            (0.0, 0.0, 0.0, -0.15, 2.0, 1.0),
            (tn * 0.12, 0.2, 0.2, -0.12, 2.0, 1.0),
            (tn * 0.45, 0.48, 0.46, -0.07, 2.0, 1.0),
            (tn, 0.72, 0.72, 0.0, 2.1, 1.0),
            (tn + 0.1, 0.86, 0.86, 0.04, p_box, 0.95),
            (0.42, cheek, 0.95, 0.03, p_box, 0.9),
            (0.62, cheek * 0.98, 0.92, 0.02, p_box, 0.9),
            (0.86, (cheek + tail_w) / 2, 0.82, 0.01, p_box, 0.95),
            (1.0, tail_w, tail_h, 0.0, 2.2, 1.0),
        ]
        if bomber:
            keys = [
                (0.0, 0.0, 0.0, -0.1, 2.0, 1.0),
                (0.03, 0.4, 0.4, -0.08, 2.0, 1.0),
                (0.09, 0.82, 0.85, -0.02, 2.0, 1.0),
                (0.18, 1.0, 1.0, 0.0, 2.05, 1.0),
                (0.75, 1.0, 1.0, 0.0, 2.05, 1.0),
                (0.93, 0.5, 0.62, 0.15, 2.0, 1.0),
                (1.0, 0.12, 0.25, 0.3, 2.0, 1.0),
            ]
        scaled = [(t, w * fw, h * fh, yc * fh, p, bt) for (t, w, h, yc, p, bt) in keys]
        fus = body(st, scaled, -hl, hl, 20, "camo", 10 if stealth else 24)
        if stealth:
            fus["flat"] = True

        # Canopy: a glass bubble along the top of the forward fuselage.
        seats = int(f(look, "seats", 1))
        glass = CANOPY_GOLD if b(look, "gold_canopy") or stealth else CANOPY
        if bomber:
            cz = -hl + L * 0.07
            ckeys = [(0.0, 0.0, 0.0, 0.0, 2.0, 1.0), (0.3, fw * 0.6, fh * 0.28, 0.0, 2.6, 1.0), (0.75, fw * 0.62, fh * 0.26, 0.0, 2.6, 1.0),
                     (1.0, 0.0, 0.0, 0.0, 2.0, 1.0)]
            q = body(st, [(t, w, h, yc + fh * 0.62, p, bt) for (t, w, h, yc, p, bt) in ckeys], cz, cz + L * 0.06, 6, glass, 16)
        else:
            clen = (0.075 + 0.035 * (seats - 1)) * (L / 0.5) ** 0.5
            cz = -hl + L * canopy_t - clen * 0.15
            top = fh * 0.78
            ckeys = [(0.0, 0.0, 0.0, top - fh * 0.12, 2.0, 1.0), (0.2, fw * 0.34, fh * 0.26, top - fh * 0.04, 2.0, 1.0),
                     (0.55, fw * 0.4, fh * 0.36, top, 2.0, 1.0), (0.85, fw * 0.36, fh * 0.28, top - fh * 0.03, 2.0, 1.0),
                     (1.0, fw * 0.2, fh * 0.1, top - fh * 0.08, 2.0, 1.0)]
            body(st, ckeys, cz, cz + clen, 10, glass, 20)
            # Canopy frame bow and a dorsal spine behind it.
            spine = [(0.0, fw * 0.3, fh * 0.12, top - fh * 0.02, 2.0, 1.0), (0.4, fw * 0.32, fh * 0.16, top - fh * 0.05, 2.0, 1.0),
                     (1.0, fw * 0.1, fh * 0.02, top - fh * 0.22, 2.0, 1.0)]
            body(st, spine, cz + clen * 0.92, cz + clen + L * 0.32, 8, "camo", 16)
            # Pitot probe on the nose.
            if not stealth:
                g("cyl")(st, I, Vector3(0, -fh * 0.15, -hl + 0.002), 0.0012, 0.022, DARKC, 6)

        # Intakes.
        if intake == "side":
            iz = -hl + L * (tn + 0.08)
            for sx in [-1.0, 1.0]:
                xc = sx * fw * 0.95
                ik = [(0.0, fw * 0.32, fh * 0.45, -fh * 0.05, 3.0, 1.0), (0.6, fw * 0.3, fh * 0.42, -fh * 0.05, 3.0, 1.0),
                      (1.0, fw * 0.05, fh * 0.2, -fh * 0.05, 3.0, 1.0)]
                body(st, ik, iz, iz + L * 0.25, 6, "camo", 16, xc)
                mouth = se_ring(iz - 0.0005, -fh * 0.05, fw * 0.26, fh * 0.37, 16, 3.0, xc)
                face(st, I, mouth, BURNER, Vector3(xc, -fh * 0.05, iz + 0.01))
        elif intake == "chin":
            iz = -hl + L * (tn + 0.12)
            ik = [(0.0, fw * 0.62, fh * 0.34, -fh * 0.78, 2.6, 1.0), (0.5, fw * 0.62, fh * 0.32, -fh * 0.76, 2.6, 1.0),
                  (1.0, fw * 0.25, fh * 0.12, -fh * 0.6, 2.6, 1.0)]
            body(st, ik, iz, iz + L * 0.32, 6, "camo", 16)
            face(st, I, se_ring(iz - 0.0005, -fh * 0.78, fw * 0.52, fh * 0.26, 16, 2.6), BURNER, Vector3(0, -fh * 0.78, iz + 0.01))
            # Splitter plate.
            g("box")(st, I, Vector3(0, -fh * 0.4, iz + 0.012), Vector3(fw * 1.0, 0.0015, 0.03), "camo")
        elif intake == "under":
            iz = -hl + L * 0.36
            for sx in ([-1.0, 1.0] if twin else [0.0]):
                xc = sx * fw * 0.55
                ik = [(0.0, fw * 0.38, fh * 0.42, -fh * 0.72, 3.2, 1.0), (0.7, fw * 0.4, fh * 0.42, -fh * 0.7, 3.2, 1.0),
                      (1.0, fw * 0.3, fh * 0.2, -fh * 0.5, 3.0, 1.0)]
                body(st, ik, iz, iz + L * 0.34, 6, "camo", 16, xc)
                face(st, I, se_ring(iz - 0.0005, -fh * 0.72, fw * 0.32, fh * 0.34, 16, 3.2, xc), BURNER, Vector3(xc, -fh * 0.72, iz + 0.01))
        elif intake == "pods":
            for sx in [-1.0, 1.0]:
                xc = sx * fw * 1.9
                pz = hl * 0.25
                nk = [(0.0, 0.022, 0.022, 0.0, 2.0, 1.0), (0.12, 0.027, 0.027, 0.0, 2.0, 1.0), (0.75, 0.025, 0.025, 0.0, 2.0, 1.0),
                      (1.0, 0.016, 0.016, 0.0, 2.0, 1.0)]
                p = body(st, [(t, w, h, yc + fh * 1.45, pp, bt) for (t, w, h, yc, pp, bt) in nk], pz, pz + 0.14 * L / 0.52, 8, "camo", 20, xc)
                face(st, I, se_ring(pz - 0.0005, fh * 1.45, 0.019, 0.019, 16, 2.0, xc), BURNER, Vector3(xc, fh * 1.45, pz + 0.01))
                face(st, I, se_ring(pz + 0.14 * L / 0.52 + 0.0005, fh * 1.45, 0.012, 0.012, 16, 2.0, xc), BURNER, Vector3(xc, fh * 1.45, pz))
                g("box")(st, I, Vector3(sx * fw * 1.25, fh * 1.05, pz + 0.06), Vector3(fw * 0.9, 0.004, 0.05), "camo")

        # Wings.
        root_z = f(look, "wing_z", 0.0)
        chord = f(look, "chord", 0.2)
        sweep = f(look, "sweep", 0.12)
        tip_chord = f(look, "tip_chord", 0.05)
        wy = f(look, "wing_y", -0.004) if not bomber else fh * 0.45
        if high_wing:
            wy = fh * 0.8
        elif airliner:
            wy = -fh * 0.45
        hs = span / 2.0
        rle, rc, tle, tc, rx = wing_planform(wing, hs, fw, root_z, chord, sweep, tip_chord)
        tr = 0.06 if not bomber else 0.11
        dihedral = math.radians(f(look, "dihedral", 4.0 if airliner else 0.0))
        for sx in [-1.0, 1.0]:
            a = Vector3(sx * rx, wy, rle)
            tip = Vector3(sx * hs, wy + (hs - rx) * math.sin(dihedral), tle)
            surface(st, a, tip, rc, tc, Vector3.UP, tr, "camo", 3)
            # Leading-edge root extension blended into the fuselage.
            if b(look, "lerx"):
                lz = -hl + L * (tn + 0.08)
                lerx_root = Vector3(sx * fw * 0.6, wy + 0.001, lz)
                lerx_tip = Vector3(sx * (rx + fw * 0.5), wy, rle + rc * 0.08)
                surface(st, lerx_root, lerx_tip, rle - lz + rc * 0.25, rc * 0.25, Vector3.UP, 0.035, "camo", 1)
            # Canards.
            if b(look, "canards"):
                cz2 = -hl + L * (tn + 0.1)
                surface(st, Vector3(sx * fw * 0.7, fh * 0.15, cz2), Vector3(sx * (fw + 0.055 * L / 0.5), fh * 0.2, cz2 + 0.03), 0.045, 0.016,
                        Vector3.UP, 0.05, "camo", 1)
            # Horizontal tail.
            if b(look, "htail", wing != "delta"):
                hspan = f(look, "htail_span", 0.07) * (1.6 if bomber else 1.0) * max(L / 0.5, 0.8)
                tz = hl - L * (0.12 if not bomber else 0.1)
                hy = 0.0 if not bomber else fh * 0.35
                surface(st, Vector3(sx * fw * 0.5, hy, tz), Vector3(sx * (fw * 0.5 + hspan), hy, tz + L * 0.07), L * 0.13, L * 0.05,
                        Vector3.UP, 0.05, "camo", 1)
            # Underwing stores on pylons.
            stores = int(f(look, "stores", 2))
            if not bomber:
                for k in range(stores):
                    s = 0.28 + 0.55 * k / max(stores, 1)
                    px = sx * (rx + (hs - rx) * s)
                    le_z = rle + (tle - rle) * s
                    ch = rc + (tc - rc) * s
                    pz = le_z + ch * 0.45
                    under = wy - 0.004
                    if k == 0 and stores >= 3:
                        drop_tank(st, Vector3(px, under - 0.02, pz), 0.11 * L / 0.5, 0.011)
                        pylon(st, Vector3(px, under, pz), under - 0.012, ch * 0.35)
                    elif "stealth" in look and stealth:
                        continue
                    elif k % 2 == 1 and f(look, "stores", 2) >= 4:
                        bomb(st, Vector3(px, under - 0.016, pz), 0.07 * L / 0.5, 0.008)
                        pylon(st, Vector3(px, under, pz), under - 0.009, ch * 0.3)
                    else:
                        missile(st, Vector3(px, under - 0.013, pz), 0.085 * L / 0.5, 0.0042)
                        pylon(st, Vector3(px, under, pz), under - 0.008, ch * 0.35)
            # Wingtip missiles on rails.
            if b(look, "tip_missiles"):
                missile(st, Vector3(sx * (hs + 0.004), wy, tle + tc * 0.5), 0.08 * L / 0.5, 0.0038)

        # Vertical tails.
        vt_h = f(look, "vtail_h", 0.07) * max(L / 0.5, 0.85)
        tail_positions = [0.0] if tails == 1 else [-fw * 0.62, fw * 0.62]
        vz = hl - L * (0.24 if not bomber else 0.17)
        vc = L * (0.2 if not bomber else 0.16)
        for tx in tail_positions:
            tilt = 0.0 if tails == 1 else math.radians(cant) * sign(tx)
            up = Vector3(math.sin(tilt), math.cos(tilt), 0)
            side = Vector3(math.cos(tilt), -math.sin(tilt), 0)
            base = Vector3(tx, fh * 0.55, vz)
            top = base + up * vt_h + Vector3(0, 0, vc * (0.75 if not bomber else 0.55))
            surface(st, base, top, vc, vc * 0.38, side, 0.05, "camo", 2)
            # Tail flash in the nation's colour.
            mid = base + up * vt_h * 0.62 + Vector3(0, 0, vc * 0.75)
            for sgn in [-1.0, 1.0]:
                n = side * sgn
                pts = [mid + up * 0.008 + Vector3(0, 0, -0.012), mid + up * 0.008 + Vector3(0, 0, 0.014),
                       mid - up * 0.008 + Vector3(0, 0, 0.012), mid - up * 0.008 + Vector3(0, 0, -0.014)]
                pts = [q + n * (vc * 0.018 + 0.0008) for q in pts]
                decal(st, I, pts, nation_color, n)

        # Engine nozzles with afterburner rings.
        if engines > 0 and intake != "pods":
            nozzles = [0.0] if engines == 1 else [-fw * 0.5, fw * 0.5]
            nr = fw * (0.48 if engines == 2 else 0.55)
            for nx in nozzles:
                rings = []
                for (dz, rr) in [(-0.004, nr), (0.012, nr * 1.02), (0.03, nr * 0.86)]:
                    rings.append(se_ring(hl + dz, 0.0, rr, rr, 20, 2.0, nx))
                p = tube(st, rings, NOZZLE, (False, False))
                p["nobevel"] = True
                face(st, I, se_ring(hl + 0.024, 0.0, nr * 0.78, nr * 0.78, 16, 2.0, nx), BURNER, Vector3(nx, 0, hl))
        # Bomber and transport engines under the wings, on pylons.
        pods = int(f(look, "engine_pods", 0))
        twin_pod = b(look, "twin_pods")
        pylons = pods // 2 if twin_pod else pods
        per_side = max(pylons // 2, 1)
        for k in range(pylons):
            side = -1.0 if k % 2 == 0 else 1.0
            idx = k // 2
            s = 0.24 + 0.55 * idx / max(per_side - 1, 1) if per_side > 1 else 0.38
            px = side * (rx + (hs - rx) * s)
            le_z = rle + (tle - rle) * s
            pr = 0.014 * (L / 0.6) ** 0.5
            py = wy - pr * 1.6
            plen = 0.1 * (L / 0.6)
            pz = le_z - plen * 0.3
            xs = [px - pr * 0.95, px + pr * 0.95] if twin_pod else [px]
            for x in xs:
                nk = [(0.0, pr * 0.95, pr * 0.95, 0.0, 2.0, 1.0), (0.1, pr, pr, 0.0, 2.0, 1.0), (0.8, pr * 0.92, pr * 0.92, 0.0, 2.0, 1.0),
                      (1.0, pr * 0.55, pr * 0.55, 0.0, 2.0, 1.0)]
                body(st, [(t, w, h, yc + py, pp, bt) for (t, w, h, yc, pp, bt) in nk], pz, pz + plen, 8, "camo_dark", 20, x)
                face(st, I, se_ring(pz - 0.0005, py, pr * 0.8, pr * 0.8, 16, 2.0, x), BURNER, Vector3(x, py, pz + 0.01))
                if props:
                    # Four-blade propeller in front of the nacelle.
                    hub = Vector3(x, py, pz - 0.008)
                    g("cyl")(st, I, hub + Vector3(0, 0, 0.004), pr * 0.45, 0.012, DARKC, 12, "z", 0.0)
                    for bidx in range(4):
                        ang = TAU * bidx / 4 + 0.4
                        d = Vector3(math.cos(ang), math.sin(ang), 0)
                        t = Vector3(-math.sin(ang), math.cos(ang), 0)
                        q = surface(st, hub + d * pr * 0.3 + Vector3(0, 0, -0.008), hub + d * pr * 3.2 + Vector3(0, 0, -0.006), 0.01, 0.006,
                                    t, 0.1, BLADE, 1)
                        q["nobevel"] = True
            pylon(st, Vector3(px, wy, le_z + plen * 0.4), py + pr * 0.7, plen * 0.6)

        # Roundels on the wings and fuselage.
        for sx in [-1.0, 1.0]:
            s = 0.62
            rxp = sx * (rx + (hs - rx) * s)
            le_z = rle + (tle - rle) * s
            ch = rc + (tc - rc) * s
            ry = wy + (abs(rxp) - rx) * math.sin(dihedral) + ch * tr * 0.55 + 0.0012
            size = min(ch * 0.32, 0.03 if bomber else 0.018)
            decal(st, Transform3D(Basis(), Vector3(rxp, ry, le_z + ch * 0.4)), g("circle_points")(size, 16), nation_color)
            decal(st, Transform3D(Basis(), Vector3(rxp, ry + 0.0004, le_z + ch * 0.4)), g("circle_points")(size * 0.42, 12), Color(0.95, 0.95, 0.95))
    g("add_part")(root, key, "Airframe", fill)


DARKC = Color(0.11, 0.11, 0.10)


# ------------------------------------------------------------
# Helicopter rotors: thin, tapered blades
# ------------------------------------------------------------

def rotor_blades(st, R, blades, phase=0.0):
    # Hub with blade grips.
    g("cyl")(st, Transform3D(), Vector3(0, -0.004, 0), 0.012, 0.01, DARKC, 12, "y")
    g("cyl")(st, Transform3D(), Vector3(0, 0.006, 0), 0.006, 0.01, DARKC, 10, "y", 0.004)
    for i in range(blades):
        a = TAU * i / blades + phase
        d = Vector3(math.cos(a), 0, -math.sin(a))     # along the blade
        c = Vector3(math.sin(a), 0, math.cos(a))      # chord direction
        chord = max(0.012, R * 0.06)
        root = d * 0.014 + Vector3(0, 0.001, 0)
        tip = d * R + Vector3(0, -0.004, 0)
        # surface() runs the chord along +Z; build the blade in its own frame.
        sec = airfoil(1.0, 0.1, 6)
        rings = []
        for (s, cc) in [(0.0, chord * 0.8), (0.12, chord), (0.92, chord), (1.0, chord * 0.65)]:
            p0 = root + (tip - root) * s - c * cc * 0.3
            ring = [p0 + c * (cc * u) + Vector3(0, t * cc, 0) for (u, t) in sec]
            rings.append(ring)
        p = tube(st, rings, BLADE, (True, True))
        p["nobevel"] = True
        # Painted tip.
        pt = root + (tip - root) * 0.94
        decal(st, Transform3D(), [pt - c * chord * 0.3 + Vector3(0, chord * 0.06, 0), pt + c * chord * 0.7 + Vector3(0, chord * 0.06, 0),
                                   pt + d * R * 0.05 + c * chord * 0.7 + Vector3(0, chord * 0.05, 0), pt + d * R * 0.05 - c * chord * 0.3 + Vector3(0, chord * 0.05, 0)],
              Color(0.85, 0.75, 0.2))


def tail_blades(st):
    for i in range(4):
        a = TAU * i / 4.0
        d = Vector3(0, math.cos(a), math.sin(a))
        c = Vector3(0, -math.sin(a), math.cos(a))
        sec = airfoil(1.0, 0.12, 5)
        rings = []
        for (s, cc) in [(0.0, 0.009), (1.0, 0.007)]:
            p0 = d * (0.004 + 0.056 * s) - c * cc * 0.3
            rings.append([p0 + c * (cc * u) + Vector3(t * cc, 0, 0) for (u, t) in sec])
        p = tube(st, rings, BLADE, (True, True))
        p["nobevel"] = True
    g("cyl")(st, Transform3D(), Vector3(-0.002, 0, 0), 0.006, 0.006, DARKC, 10, "x")


def finish_heli(root, key, look, style, L, R, blades, bw, bh, hl):
    Node3D_ = g("Node3D")
    if style != "light" and style != "chinook":
        for sx in [-1.0, 1.0]:
            def pod_fill(st):
                keys = [(0.0, bw * 0.2, bh * 0.18, 0.0, 2.0, 1.0), (0.12, bw * 0.34, bh * 0.3, 0.0, 2.2, 1.0), (0.75, bw * 0.34, bh * 0.3, 0.0, 2.2, 1.0),
                        (1.0, bw * 0.18, bh * 0.16, 0.0, 2.0, 1.0)]
                body(st, keys, -0.035, 0.09, 8, "camo", 20)
                face(st, Transform3D(), se_ring(-0.0355, 0.0, bw * 0.15, bh * 0.13, 16, 2.0), BURNER, Vector3(0, 0, 0))
                face(st, Transform3D(), se_ring(0.0905, 0.0, bw * 0.14, bh * 0.12, 16, 2.0), BURNER, Vector3(0, 0, 0.05))
            g("add_part")(root, key, "Engine" + ("L" if sx < 0 else "R"), pod_fill, Vector3(sx * bw * 0.85, bh * 0.72, 0.0))
    rotors = 2 if style == "coax" or style == "chinook" else 1
    for k in range(rotors):
        rotor_node = Node3D_.new()
        rotor_node.name = "Rotor" if k == 0 else "Rotor2"
        rotor_node.position = Vector3(0, bh * 0.9 + 0.06 + k * 0.045, 0.0)
        if style == "chinook":
            rotor_node.position = Vector3(0, bh * (1.0 if k == 0 else 1.45) + 0.03, -hl + 0.04 if k == 0 else hl - 0.04)
        root.add_child(rotor_node)
        def rotor_fill(st, k=k):
            rotor_blades(st, R, blades, k * PI / blades)
        g("add_part")(rotor_node, key, "Blades" + str(k), rotor_fill)
    if look.get("tail_rotor", "std") == "std" and style != "coax" and style != "chinook":
        tail = Node3D_.new()
        tail.name = "TailRotor"
        tail.position = Vector3(0.012, 0.075, hl + L * 0.42 - 0.03)
        root.add_child(tail)
        g("add_part")(tail, key, "TailBlades", tail_blades)


def install(ns):
    global _ns
    _ns = ns
    ns["build_jet"] = build_jet
    ns["finish_heli"] = finish_heli
