# Higher-detail replacements for parts of vehicle_builder.gd, used only by
# the Blender build. Same parameters as the originals.
import math
from gdrt import *

RUBBER = Color(0.07, 0.07, 0.07)
TRACK = Color(0.17, 0.16, 0.15)
STEEL = Color(0.2, 0.2, 0.19)
HUB = Color(0.3, 0.3, 0.28)


def convex_hull(points):
    pts = sorted(set(points))
    if len(pts) < 3:
        return pts
    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def resample_loop(loop, step):
    segs = []
    total = 0.0
    for i in range(len(loop)):
        a, b = loop[i], loop[(i + 1) % len(loop)]
        d = math.hypot(b[0] - a[0], b[1] - a[1])
        segs.append((a, b, d))
        total += d
    n = max(12, int(total / step))
    out = []
    for k in range(n):
        t = total * k / n
        for a, b, d in segs:
            if t <= d or (a, b, d) == segs[-1]:
                f = 0.0 if d == 0 else min(t / d, 1.0)
                out.append((a[0] + (b[0] - a[0]) * f, a[1] + (b[1] - a[1]) * f))
                break
            t -= d
    return out


def band(st, path, x, width, thick, color):
    # Closed band around a side-profile path (z, y), centred at x.
    cz = sum(p[0] for p in path) / len(path)
    cy = sum(p[1] for p in path) / len(path)
    p = st.piece(color)
    p["nobevel"] = True
    n = len(path)
    for (z, y) in path:
        dz, dy = z - cz, y - cy
        l = math.hypot(dz, dy) or 1.0
        nz, ny = dz / l, dy / l
        for (ox, off) in ((-width / 2, 0.0), (width / 2, 0.0), (width / 2, -thick), (-width / 2, -thick)):
            p["v"].append(Vector3(x + ox, y + ny * off, z + nz * off))
    for i in range(n):
        j = (i + 1) % n
        z, y = path[i]
        center = Vector3(x, y, z)
        for k in range(4):
            k2 = (k + 1) % 4
            idx = [i * 4 + k, i * 4 + k2, j * 4 + k2, j * 4 + k]
            # inside = middle of this cross-section
            c = Vector3()
            for q in (p["v"][i * 4 + m] for m in range(4)):
                c = c + q
            c = c / 4.0
            add_poly(p, idx, c)


def build_tracks(st, look, L, W, clear):
    ns = _ns
    hl = L / 2.0
    n = int(ns["f"](look, "wheels", 6))
    wr = ns["f"](look, "wheel_r", 0.032)
    tw = W * 0.18
    body_w = W * 0.64
    I = Transform3D()
    zs = [-hl + 0.06 + k * (L - 0.12) / max(n - 1, 1) for k in range(n)]
    circles = [(z, wr, wr) for z in zs]
    sprocket = (hl - 0.03, clear + 0.012 + wr * 0.35, wr * 0.8)
    idler = (-hl + 0.035, clear + 0.01 + wr * 0.35, wr * 0.75)
    circles += [sprocket, idler]
    pts = []
    for (z, y, r) in circles:
        for i in range(24):
            a = math.tau * i / 24
            pts.append((round(z + math.cos(a) * (r + 0.001), 5), round(y + math.sin(a) * (r + 0.001), 5)))
    # Top run sags onto return rollers rather than following the hull.
    hull = convex_hull(pts)
    path = resample_loop(hull, 0.01)
    links = resample_loop(hull, 0.0105)
    cz = sum(p[0] for p in path) / len(path)
    cy = sum(p[1] for p in path) / len(path)
    for sx in (-1.0, 1.0):
        cx = sx * (body_w / 2.0 + tw / 2.0)
        band(st, path, cx, tw, 0.005, TRACK)
        # Track shoes with a raised grouser on each.
        for (z, y) in links:
            dz, dy = z - cz, y - cy
            l = math.hypot(dz, dy) or 1.0
            ang = math.atan2(dz / l, dy / l)
            xf = Transform3D(Basis(Vector3.RIGHT, ang), Vector3(cx, y, z))
            ns["box"](st, xf, Vector3(0, 0.0018, 0), Vector3(tw * 1.04, 0.0036, 0.0075), TRACK)
            st.pieces[-1]["nobevel"] = True
        x_out = cx + sx * (tw / 2.0 - 0.001)
        for z in zs:
            # Paired road wheel: rubber tyre, dished steel disc, hub and bolts.
            for half in (-1.0, 1.0):
                xo = cx + half * tw * 0.24
                c = Transform3D(Basis(), Vector3(xo - 0.0045, wr, z))
                ns["cyl"](st, c, Vector3.ZERO, wr - 0.001, 0.009, RUBBER, 9, "x")
                ns["cyl"](st, Transform3D(Basis(), Vector3(xo - 0.0047, wr, z)), Vector3.ZERO, wr * 0.82, 0.0094, STEEL, 9, "x")
            ns["cyl"](st, Transform3D(Basis(), Vector3(x_out, wr, z)), Vector3.ZERO, wr * 0.32, 0.004 * sx, HUB, 10, "x")
            for b in range(6):
                a = math.tau * b / 6
                ns["cyl"](st, Transform3D(Basis(), Vector3(x_out + 0.004 * sx, wr + math.sin(a) * wr * 0.22, z + math.cos(a) * wr * 0.22)),
                    Vector3.ZERO, 0.0015, 0.002 * sx, STEEL, 6, "x")
        # Drive sprocket with teeth, and the idler.
        sz, sy, sr = sprocket
        ns["cyl"](st, Transform3D(Basis(), Vector3(cx - tw * 0.35, sy, sz)), Vector3.ZERO, sr * 0.92, tw * 0.7, STEEL, 16, "x")
        for t in range(12):
            a = math.tau * t / 12
            xf = Transform3D(Basis(Vector3.RIGHT, a), Vector3(cx, sy, sz))
            ns["box"](st, xf, Vector3(0, sr, 0), Vector3(tw * 0.62, 0.006, 0.006), STEEL)
            st.pieces[-1]["nobevel"] = True
        ns["cyl"](st, Transform3D(Basis(), Vector3(x_out, sy, sz)), Vector3.ZERO, sr * 0.4, 0.004 * sx, HUB, 10, "x")
        iz, iy, ir = idler
        ns["cyl"](st, Transform3D(Basis(), Vector3(cx - tw * 0.4, iy, iz)), Vector3.ZERO, ir, tw * 0.8, STEEL, 16, "x")
        ns["cyl"](st, Transform3D(Basis(), Vector3(x_out, iy, iz)), Vector3.ZERO, ir * 0.4, 0.004 * sx, HUB, 10, "x")
        # Return rollers under the top run.
        top_y = max(y for (_, y) in path) - 0.008
        if n >= 5:
            for k in range(3):
                z = -hl * 0.55 + k * hl * 0.55
                ns["cyl"](st, Transform3D(Basis(), Vector3(cx - tw * 0.3, top_y - 0.004, z)), Vector3.ZERO, 0.007, tw * 0.6, STEEL, 10, "x")


def build_wheels(st, look, L, W, clear, gear):
    ns = _ns
    hl = L / 2.0
    axles = int(ns["f"](look, "axles", 4))
    wr = ns["f"](look, "wheel_r", 0.04)
    front = ns["f"](look, "axle_front", -hl + 0.07)
    back = ns["f"](look, "axle_back", hl - 0.07)
    axle_list = list(look.get("axle_z", []))
    if not axle_list:
        for k in range(axles):
            axle_list.append(front + k * (back - front) / max(axles - 1, 1))
    body_w = W * (0.86 if gear != "truck" else 0.9)
    tyre_w = 0.034
    for z in axle_list:
        z = float(z)
        for sx in (-1.0, 1.0):
            x = sx * (body_w / 2.0 - wr * 0.35)
            x0 = x - sx * tyre_w / 2.0
            ns["cyl"](st, Transform3D(Basis(), Vector3(x0, wr, z)), Vector3.ZERO, wr, tyre_w * sx, RUBBER, 11, "x")
            # Chunky off-road tread blocks.
            for t in range(18):
                a = math.tau * (t + 0.5 * (t % 2)) / 18
                xf = Transform3D(Basis(Vector3.RIGHT, a), Vector3(x, wr, z))
                off = (t % 2 - 0.5) * tyre_w * 0.3
                ns["box"](st, xf, Vector3(off, wr + 0.0012, 0), Vector3(tyre_w * 0.42, 0.003, wr * 0.22), RUBBER)
                st.pieces[-1]["nobevel"] = True
            # Rim, hub and wheel nuts on the outer face.
            xr = x + sx * tyre_w / 2.0
            ns["cyl"](st, Transform3D(Basis(), Vector3(xr - sx * 0.002, wr, z)), Vector3.ZERO, wr * 0.6, 0.0035 * sx, HUB, 10, "x")
            ns["cyl"](st, Transform3D(Basis(), Vector3(xr + sx * 0.0015, wr, z)), Vector3.ZERO, wr * 0.24, 0.004 * sx, STEEL, 10, "x")
            for b in range(8):
                a = math.tau * b / 8
                ns["cyl"](st, Transform3D(Basis(), Vector3(xr + sx * 0.0015, wr + math.sin(a) * wr * 0.38, z + math.cos(a) * wr * 0.38)),
                    Vector3.ZERO, 0.0018, 0.0025 * sx, STEEL, 6, "x")


_ns = None


def install(ns):
    global _ns
    _ns = ns
    ns["build_tracks"] = build_tracks
    ns["build_wheels"] = build_wheels
