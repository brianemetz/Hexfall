#!/usr/bin/env python3
"""Generates the large skirmish maps into Data/scenarios/<id>.json.

Each map is grown from seeded noise (height, moisture), then shaped by a
theme: rivers, lakes, coastlines, mountain chains, snow, desert. The left
half is generated and mirrored to the right (and top/bottom for four
players) so every side starts with the same ground. Cities, factories,
airports and ports are placed per side, roads join them, and a set of
neutral cities fills the middle. Run from the tools folder:
    python3 skirmish_maps.py
"""
import json, math, os, random
from collections import deque

OUT = os.path.join(os.path.dirname(__file__), "..", "Data", "scenarios")
WATER = set("~sLr")
NO_GROUND = set("~sL^S")
PROPS = set("CKFAP")
FOOT_BLOCK = set("~L")          # river/shallows are crossable on foot here


# ------------------------------------------------------------------
# Noise
# ------------------------------------------------------------------

class Noise:
    def __init__(self, seed):
        r = random.Random(seed)
        self.g = {}
        self.r = r

    def lattice(self, x, y):
        k = (x, y)
        if k not in self.g:
            self.g[k] = self.r.random()
        return self.g[k]

    def value(self, x, y):
        x0, y0 = math.floor(x), math.floor(y)
        fx, fy = x - x0, y - y0
        fx = fx * fx * (3 - 2 * fx)
        fy = fy * fy * (3 - 2 * fy)
        a = self.lattice(x0, y0); b = self.lattice(x0 + 1, y0)
        c = self.lattice(x0, y0 + 1); d = self.lattice(x0 + 1, y0 + 1)
        return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

    def fbm(self, x, y, octaves=4):
        v, amp, f, total = 0.0, 0.5, 1.0, 0.0
        for _ in range(octaves):
            v += self.value(x * f, y * f) * amp
            total += amp
            amp *= 0.5
            f *= 2.0
        return v / total


# ------------------------------------------------------------------
# Hex helpers (odd-r offset, same as the game)
# ------------------------------------------------------------------

def to_cube(x, y):
    q = x - (y - (y & 1)) // 2
    return q, y, -q - y


def dist(a, b):
    ax, ay, az = to_cube(*a)
    bx, by, bz = to_cube(*b)
    return (abs(ax - bx) + abs(ay - by) + abs(az - bz)) // 2


def neighbors(x, y):
    if y & 1:
        d = [(1, 0), (-1, 0), (0, -1), (1, -1), (0, 1), (1, 1)]
    else:
        d = [(1, 0), (-1, 0), (-1, -1), (0, -1), (-1, 1), (0, 1)]
    return [(x + dx, y + dy) for dx, dy in d]


# ------------------------------------------------------------------
# Map building
# ------------------------------------------------------------------

THEMES = {
    # land: list of (height threshold, char) from low to high,
    # wet/dry variants chosen by moisture.
    "temperate": dict(sea=0.0, mountain=0.74, peak=0.84, hill=0.62, forest=0.58, grove=0.5, wet=0.78, desert=-1, snow=-1),
    "desert":    dict(sea=0.0, mountain=0.72, peak=0.83, hill=0.6, forest=0.92, grove=0.82, wet=2.0, desert=0.0, snow=-1),
    "snow":      dict(sea=0.0, mountain=0.7, peak=0.8, hill=0.6, forest=0.6, grove=0.52, wet=2.0, desert=-1, snow=0.0),
    "islands":   dict(sea=0.5, mountain=0.82, peak=0.9, hill=0.7, forest=0.58, grove=0.5, wet=0.85, desert=-1, snow=-1),
    "mountains": dict(sea=0.0, mountain=0.6, peak=0.72, hill=0.48, forest=0.55, grove=0.48, wet=0.85, desert=-1, snow=0.78),
    "mixed":     dict(sea=0.0, mountain=0.74, peak=0.84, hill=0.62, forest=0.58, grove=0.5, wet=0.8, desert=-1, snow=-1),
}


class MapGen:
    def __init__(self, spec):
        self.s = spec
        self.W, self.H = spec["size"]
        self.players = spec["players"]
        self.rng = random.Random(spec["seed"])
        self.hn = Noise(spec["seed"])
        self.mn = Noise(spec["seed"] + 101)
        self.grid = [["." for _ in range(self.W)] for _ in range(self.H)]

    # Half (or quarter) that is generated; the rest is mirrored.
    def gen_w(self):
        return (self.W + 1) // 2

    def gen_h(self):
        return (self.H + 1) // 2 if self.players == 4 else self.H

    def mirror(self, x, y):
        out = [(x, y), (self.W - 1 - x, y)]
        if self.players == 4:
            out += [(x, self.H - 1 - y), (self.W - 1 - x, self.H - 1 - y)]
        return out

    def set(self, x, y, ch):
        for mx, my in self.mirror(x, y):
            if 0 <= mx < self.W and 0 <= my < self.H:
                self.grid[my][mx] = ch

    def get(self, x, y):
        return self.grid[y][x]

    def inside(self, x, y):
        return 0 <= x < self.W and 0 <= y < self.H

    def terrain(self):
        t = THEMES[self.s["theme"]]
        sc = self.s.get("scale", 0.12)
        for y in range(self.gen_h()):
            for x in range(self.gen_w()):
                h = self.hn.fbm(x * sc, y * sc)
                m = self.mn.fbm(x * sc * 1.3 + 50, y * sc * 1.3)
                # Islands: sea where the noise is low, more sea toward the middle.
                if self.s["theme"] == "islands":
                    cx = abs(x - self.W / 2) / (self.W / 2)
                    h = h * 0.8 + 0.2 * (1 - cx) * 0 + (0.18 if cx > 0.55 else 0.0)
                    if h < t["sea"] - 0.06:
                        self.set(x, y, "~"); continue
                    if h < t["sea"]:
                        self.set(x, y, "s"); continue
                # Mountain theme: a ridge band across the middle columns.
                if self.s["theme"] == "mountains":
                    band = math.exp(-((x - self.W * 0.3) / (self.W * 0.09)) ** 2)
                    h = h * 0.75 + band * 0.35
                ch = "."
                if h > t["peak"]:
                    ch = "S" if t["snow"] >= 0 else "^"
                elif h > t["mountain"]:
                    ch = "M" if not (t["snow"] >= 0 and h > t["snow"]) else "S"
                elif h > t["hill"]:
                    ch = "H" if self.s["theme"] == "snow" else "h"
                elif m > t["wet"]:
                    ch = "W"
                elif m > t["forest"]:
                    ch = "G" if self.s["theme"] == "snow" else "f"
                elif m > t["grove"]:
                    ch = "G" if self.s["theme"] == "snow" else "g"
                else:
                    if self.s["theme"] == "desert":
                        ch = "d" if m < 0.42 else ("w" if m < 0.5 else ".")
                    elif self.s["theme"] == "snow":
                        ch = "*" if m < 0.47 else "."
                    else:
                        ch = "w" if m < 0.3 else "."
                self.set(x, y, ch)

    def lakes(self, n, size=(3, 7)):
        for _ in range(n):
            x = self.rng.randrange(3, self.gen_w() - 3)
            y = self.rng.randrange(3, self.gen_h() - 3)
            cells = [(x, y)]
            target = self.rng.randint(*size)
            while len(cells) < target:
                cx, cy = self.rng.choice(cells)
                nx, ny = self.rng.choice(neighbors(cx, cy))
                if 1 <= nx < self.gen_w() - 1 and 1 <= ny < self.gen_h() - 1 and (nx, ny) not in cells:
                    cells.append((nx, ny))
            for cx, cy in cells:
                self.set(cx, cy, "L")
            for cx, cy in cells:
                for nx, ny in neighbors(cx, cy):
                    if self.inside(nx, ny) and nx < self.gen_w() and self.get(nx, ny) in ".gfw*":
                        if self.rng.random() < 0.35:
                            self.set(nx, ny, "W" if self.s["theme"] != "snow" else "*")

    # A river winding down the map in the generated half.
    def river(self, x0, wiggle=0.35):
        x = x0
        for y in range(self.gen_h()):
            if self.get(x, y) not in "^SL~":
                self.set(x, y, "r")
            if self.rng.random() < wiggle:
                x = max(2, min(self.gen_w() - 2, x + self.rng.choice([-1, 1])))
                if self.get(x, y) not in "^SL~":
                    self.set(x, y, "r")

    def coast(self, depth):
        # Sea along the top and bottom edges (or the left edge for 2p).
        for y in range(self.gen_h()):
            for x in range(self.gen_w()):
                edge = min(y, self.H - 1 - y)
                wob = self.hn.fbm(x * 0.25 + 9, 3.3) * 3
                if edge + wob < depth:
                    self.set(x, y, "~")
                elif edge + wob < depth + 1.2:
                    self.set(x, y, "s")

    def place(self, x, y, ch):
        self.set(x, y, ch)
        for nx, ny in neighbors(x, y):
            if self.inside(nx, ny) and self.get(nx, ny) in "^SMW":
                self.set(nx, ny, ".")

    def near_water(self, x, y):
        return any(self.inside(nx, ny) and self.get(nx, ny) in "~s" for nx, ny in neighbors(x, y))

    def find_spot(self, region, want, avoid, coastal=False, tries=400):
        x0, x1, y0, y1 = region
        best = None
        for _ in range(tries):
            x = self.rng.randrange(max(1, x0), min(self.gen_w() - 1, x1))
            y = self.rng.randrange(max(1, y0), min(self.gen_h() - 1, y1))
            ch = self.get(x, y)
            if ch in NO_GROUND or ch in PROPS or ch in "rB":
                continue
            if any(dist((x, y), a) < want for a in avoid):
                continue
            if coastal and not self.near_water(x, y):
                continue
            return (x, y)
        return best

    def roads(self, points):
        # Cheapest paths between successive points, then bridges on rivers.
        cost = {".": 1, "=": 0.5, "w": 1.5, "d": 1.5, "*": 1.5, "g": 2, "G": 2, "f": 3, "h": 3, "H": 3,
                "W": 4, "M": 6, "r": 5, "B": 0.5, "C": 0.5, "K": 0.5, "F": 0.5, "A": 0.5, "P": 0.5}
        for a, b in zip(points, points[1:]):
            prev = {a: None}
            best = {a: 0}
            frontier = [(0, a)]
            import heapq
            while frontier:
                c, cur = heapq.heappop(frontier)
                if cur == b:
                    break
                if c > best[cur]:
                    continue
                for n in neighbors(*cur):
                    if not self.inside(*n) or n[0] >= self.gen_w():
                        continue
                    step = cost.get(self.get(*n))
                    if step is None:
                        continue
                    nc = c + step
                    if n not in best or nc < best[n]:
                        best[n] = nc
                        prev[n] = cur
                        heapq.heappush(frontier, (nc, n))
            if b not in prev:
                continue
            cur = b
            while cur is not None:
                ch = self.get(*cur)
                if ch == "r":
                    self.set(*cur, "B")
                elif ch not in PROPS and ch != "B":
                    self.set(*cur, "=")
                cur = prev[cur]

    def build(self):
        s = self.s
        self.terrain()
        if s.get("coast"):
            self.coast(s["coast"])
        self.lakes(s.get("lakes", 2))
        for rx in s.get("rivers", []):
            self.river(int(self.W * rx))

        gw, gh = self.gen_w(), self.gen_h()
        own = []         # (x, y, char) for slot 0 in the generated part
        # Capital and core production deep in our half.
        cap = self.find_spot((2, max(4, gw // 5), gh // 3, gh - gh // 3 if self.players == 2 else gh - 2), 0, [])
        if self.players == 4:
            cap = self.find_spot((2, max(4, gw // 4), 2, gh // 2), 0, [])
        self.place(*cap, "K"); own.append(cap)
        spots = [cap]
        for ch, n in [("F", 2), ("C", 3), ("A", 1)]:
            for _ in range(n):
                p = self.find_spot((1, gw // 2, 1, gh - 1), 4, spots)
                if p:
                    self.place(*p, ch); own.append(p); spots.append(p)
        if s.get("ports", True):
            p = self.find_spot((1, gw - 3, 1, gh - 1), 4, spots, coastal=True)
            if p:
                self.place(*p, "P"); own.append(p); spots.append(p)
        # Neutral ground in the middle (and near the mirror line).
        neutral = []
        for ch, n in [("C", s.get("neutral_cities", 6)), ("F", 1), ("A", 1 if s.get("neutral_airport", True) else 0)]:
            for _ in range(n):
                p = self.find_spot((gw // 2 - 2, gw - 1, 1, gh - 1), 4, spots)
                if p:
                    self.place(*p, ch); neutral.append(p); spots.append(p)
        if s.get("ports", True):
            p = self.find_spot((gw // 3, gw - 2, 1, gh - 1), 4, spots, coastal=True)
            if p:
                self.place(*p, "P"); neutral.append(p); spots.append(p)
        # Roads: capital -> each own property, then a trunk toward the middle.
        order = sorted(spots, key=lambda p: (p[0], p[1]))
        self.roads(sorted(own, key=lambda p: dist(p, cap)))
        self.roads([cap] + sorted(neutral, key=lambda p: dist(p, cap))[:3])
        self.roads([(gw - 1, gh // 2 if self.players == 2 else gh - 1), sorted(neutral, key=lambda p: -p[0])[0] if neutral else cap])
        self.own = own
        self.cap = cap

    def rows(self):
        return ["".join(r) for r in self.grid]


def slot_of(gen, x, y):
    # Which player's corner a mirrored copy of (x, y) belongs to.
    right = x >= gen.W / 2
    if gen.players == 2:
        return 1 if right else 0
    bottom = y >= gen.H / 2
    return (1 if right else 0) + (2 if bottom else 0)


def validate(gen, units, props):
    problems = []
    rows = gen.rows()
    caps = [(x, y) for y, r in enumerate(rows) for x, ch in enumerate(r) if ch == "K"]
    if len(caps) != gen.players:
        problems.append("capitals: %d" % len(caps))
    # Every capital reachable on foot from every other.
    start = caps[0] if caps else None
    if start:
        seen = {start}
        q = deque([start])
        while q:
            c = q.popleft()
            for n in neighbors(*c):
                if gen.inside(*n) and n not in seen and rows[n[1]][n[0]] not in FOOT_BLOCK and rows[n[1]][n[0]] not in "^S":
                    seen.add(n); q.append(n)
        for c in caps:
            if c not in seen:
                problems.append("capital %s not reachable by land" % (c,))
    taken = set()
    for u in units:
        x, y = u["cell"]
        ch = rows[y][x]
        if (x, y) in taken:
            problems.append("two units at %s" % ((x, y),))
        taken.add((x, y))
        if u["role"] == "naval" and ch not in "~sP":
            problems.append("ship on land %s" % ((x, y),))
        if u["role"] not in ("naval", "rotary", "fixed_wing", "bomber") and ch in NO_GROUND:
            problems.append("ground unit in %s at %s" % (ch, (x, y)))
    return problems


ROSTER = ["infantry", "infantry", "infantry", "armor", "armor", "ifv", "ifv", "artillery", "air_defense", "rotary"]


def place_units(gen, roster):
    rows = gen.rows()
    units = []
    taken = set()
    for y, r in enumerate(rows):
        for x, ch in enumerate(r):
            if ch == "K":
                slot = slot_of(gen, x, y)
                # Spiral outward from the capital.
                ring = [(x, y)]
                seen = {(x, y)}
                q = deque([(x, y)])
                while q and len(ring) < 60:
                    c = q.popleft()
                    for n in neighbors(*c):
                        if gen.inside(*n) and n not in seen:
                            seen.add(n); q.append(n); ring.append(n)
                k = 0
                for role in roster:
                    while k < len(ring):
                        cx, cy = ring[k]; k += 1
                        ch2 = rows[cy][cx]
                        if (cx, cy) in taken or ch2 in PROPS or ch2 in NO_GROUND or ch2 in "rB":
                            continue
                        units.append({"role": role, "cell": [cx, cy], "slot": slot})
                        taken.add((cx, cy))
                        break
    return units


def owned_props(gen):
    props = []
    rows = gen.rows()
    own_cells = set()
    for x, y in gen.own:
        own_cells.update(gen.mirror(x, y))
    for (x, y) in sorted(own_cells):
        if gen.inside(x, y) and rows[y][x] in PROPS:
            props.append({"cell": [x, y], "slot": slot_of(gen, x, y)})
    return props


MAPS = [
    dict(id="continental_front", name="Continental Front", size=(48, 34), players=2, seed=11, theme="temperate",
         rivers=[0.34], lakes=3, neutral_cities=7, coast=0, ports=False,
         description="A wide temperate front: forests, rolling hills, a winding river and its bridges. Room for armies to manoeuvre.",
         slots=[("USA", "human"), ("Russia", "ai")], funds=2000),
    dict(id="dune_sea", name="Dune Sea", size=(48, 32), players=2, seed=23, theme="desert", rivers=[], lakes=2,
         neutral_cities=6, coast=0, ports=False,
         description="Open desert and broken wasteland between rocky ridges. Oases are the only cover; fuel matters.",
         slots=[("Israel", "human"), ("Iran", "ai")], funds=2000),
    dict(id="frozen_frontier", name="Frozen Frontier", size=(46, 34), players=2, seed=37, theme="snow", rivers=[0.3], lakes=3,
         neutral_cities=6, coast=0, ports=False,
         description="Snowfields, frozen lakes and snowy pine forest under the peaks. Slow going for everyone.",
         slots=[("UK", "human"), ("Russia", "ai")], funds=2000),
    dict(id="archipelago", name="Archipelago", size=(50, 36), players=2, seed=53, theme="islands", rivers=[], lakes=0,
         neutral_cities=7, coast=0, ports=True, scale=0.14,
         description="A chain of islands across open sea. Ports, ships and aircraft decide who holds the middle.",
         slots=[("Japan", "human"), ("China", "ai")], funds=2200),
    dict(id="mountain_pass", name="Mountain Pass", size=(44, 34), players=2, seed=71, theme="mountains", rivers=[0.22], lakes=2,
         neutral_cities=6, coast=0, ports=False,
         description="A high range splits the map; only a few passes get armour through. Helicopters and artillery shine.",
         slots=[("Germany", "human"), ("Belarus", "ai")], funds=2000),
    dict(id="grand_theater", name="Grand Theater", size=(60, 44), players=4, seed=89, theme="mixed", rivers=[0.3], lakes=3,
         neutral_cities=6, coast=3, ports=True,
         description="Four nations, four corners, coasts top and bottom, a river line and a crowded centre. The big one.",
         slots=[("USA", "human"), ("Russia", "ai"), ("China", "ai"), ("France", "ai")], funds=2200),
]


def main():
    total_problems = 0
    for spec in MAPS:
        gen = MapGen(spec)
        gen.build()
        units = place_units(gen, ROSTER)
        # Every side gets one ship if it has a port.
        rows = gen.rows()
        for p in [(x, y) for y, r in enumerate(rows) for x, ch in enumerate(r) if ch == "P"]:
            pass
        props = owned_props(gen)
        problems = validate(gen, units, props)
        total_problems += len(problems)
        counts = {}
        for r in rows:
            for ch in r:
                counts[ch] = counts.get(ch, 0) + 1
        print(spec["id"], spec["size"], "props", sum(counts.get(c, 0) for c in PROPS), "owned", len(props),
              "units", len(units), "terrain kinds", len(counts), problems)
        data = {
            "name": spec["name"],
            "description": spec["description"],
            "starting_funds": spec["funds"],
            "map": rows,
            "slots": [{"default_nation": n, "default_controller": c} for n, c in spec["slots"]],
            "properties": props,
            "units": units,
        }
        with open(os.path.join(OUT, spec["id"] + ".json"), "w") as f:
            json.dump(data, f, indent=1)
    print("problems:", total_problems)


if __name__ == "__main__":
    main()
