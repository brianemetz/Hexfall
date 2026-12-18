#!/usr/bin/env python3
"""Builds the campaign mission maps into Data/scenarios/campaign_NN.json.

The maps are grown with the same noise generator as the skirmish maps
(skirmish_maps.MapGen) but without mirroring: each mission is drawn for
its story, with seas, lakes and rivers where the briefing says they are.

Every mission has several slots. Slot 0 is the player; the others are
computer players on team 0 (allies) or team 1 (enemies). Each side gets
its own region of the map, properties inside it and a starting force.
"events" fire at the start of a turn and bring radio messages and
reinforcements. Run from the tools folder:
    python3 campaign_maps.py
"""
import json, os, sys
from collections import deque

from skirmish_maps import MapGen, neighbors, dist, NO_GROUND, PROPS

HERE = os.path.dirname(__file__)
OUT = os.path.join(HERE, "..", "Data", "scenarios")
UNITS = json.load(open(os.path.join(HERE, "..", "Data", "units.json")))["units"]
AIR = {"rotary", "fixed_wing", "bomber"}
FOOT_BLOCK = set("~sL^S")


class CampaignMap(MapGen):
    """A MapGen that draws the whole map (no mirrored halves)."""

    def gen_w(self):
        return self.W

    def gen_h(self):
        return self.H

    def mirror(self, x, y):
        return [(x, y)]

    def fx(self, f):
        return max(0, min(self.W - 1, int(round(f * (self.W - 1)))))

    def fy(self, f):
        return max(0, min(self.H - 1, int(round(f * (self.H - 1)))))

    def box(self, r):
        return (self.fx(r[0]), self.fx(r[1]), self.fy(r[2]), self.fy(r[3]))

    # Sea along one or more map edges, with a ragged coastline.
    def sea_edges(self, edges):
        for side, depth in edges:
            for y in range(self.H):
                for x in range(self.W):
                    d = {"west": x, "east": self.W - 1 - x, "north": y, "south": self.H - 1 - y}[side]
                    along = y if side in ("west", "east") else x
                    wob = self.hn.fbm(along * 0.22 + 17, 4.1 + len(side)) * 4 - 2
                    if d + wob < depth:
                        self.set(x, y, "~")

    def sea_box(self, r):
        x0, x1, y0, y1 = self.box(r)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                edge = min(x - x0, x1 - x, y - y0, y1 - y)
                if edge > 0 or self.rng.random() < 0.55:
                    self.set(x, y, "~")

    def land_box(self, r, ch="."):
        x0, x1, y0, y1 = self.box(r)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                if self.get(x, y) in "~sL":
                    edge = min(x - x0, x1 - x, y - y0, y1 - y)
                    if edge > 0 or self.rng.random() < 0.6:
                        self.set(x, y, ch)

    def shore(self):
        land = lambda c: c not in "~sL"
        for y in range(self.H):
            for x in range(self.W):
                if self.get(x, y) == "~" and any(self.inside(*n) and land(self.get(*n)) for n in neighbors(x, y)):
                    self.set(x, y, "s")

    def find_in(self, r, want, avoid, coastal=False, tries=900):
        x0, x1, y0, y1 = self.box(r)
        for w in (want, want - 1, want - 2, 2, 1):
            for _ in range(tries):
                x = self.rng.randint(max(1, x0), max(1, min(self.W - 2, x1)))
                y = self.rng.randint(max(1, y0), max(1, min(self.H - 2, y1)))
                ch = self.get(x, y)
                if ch in NO_GROUND or ch in PROPS or ch in "rB":
                    continue
                if any(dist((x, y), a) < w for a in avoid):
                    continue
                if coastal and not self.near_water(x, y):
                    continue
                return (x, y)
        return None

    def nearest_water(self, cell):
        seen = {cell}
        q = deque([cell])
        while q:
            c = q.popleft()
            if self.get(*c) in "~s":
                return c
            for n in neighbors(*c):
                if self.inside(*n) and n not in seen:
                    seen.add(n); q.append(n)
        return None


class RealMap(CampaignMap):
    """A campaign map drawn from real geography (see real_geo.py).
    The noise from MapGen only adds forest, groves and wetland."""

    def real_terrain(self, geo):
        import real_geo
        proj = real_geo.Projection(geo["lon"], geo["lat"], geo["km"], (self.W, self.H))
        self.proj = proj
        snow = self.s["theme"] == "snow"
        hill_m, mtn_m, peak_m = geo.get("hill", 280), geo.get("mountain", 750), geo.get("peak", 1700)
        relief_h, relief_m = geo.get("hill_relief", 160), geo.get("mountain_relief", 450)
        cells = real_geo.sample(proj)
        for (x, y), c in cells.items():
            if c["land"] < 0.43:
                self.grid[y][x] = "s" if c["mean"] > -25 else "~"
                continue
            if c["lake"] >= 0.5:
                self.grid[y][x] = "L"
                continue
            relief = c["high"] - c["low"]
            ch = self.grid[y][x]
            if ch in "~sLrB":
                ch = "."
            if c["high"] > peak_m:
                ch = "S" if snow else "^"
            elif c["mean"] > mtn_m or relief > relief_m:
                ch = "S" if snow and c["mean"] > mtn_m * 1.3 else "M"
            elif c["mean"] > hill_m or relief > relief_h:
                ch = "H" if snow else "h"
            elif ch in "MS^hH":
                ch = "G" if snow else "g"
            self.grid[y][x] = ch
        for path in real_geo.river_cells(proj, geo.get("river_rank", 7), geo.get("rivers")):
            for (x, y) in path:
                if self.grid[y][x] not in "~sL^S":
                    self.grid[y][x] = "r"
        self.real_places = [p for p in real_geo.places(proj, geo.get("min_pop", 0), 60)]
        # Extra towns named in the mission (Natural Earth only lists the
        # bigger ones): (name, lon, lat), in order of importance.
        for i, (name, lon, lat) in enumerate(geo.get("towns", [])):
            c = proj.cell(lon, lat)
            if 1 <= c[0] < self.W - 1 and 1 <= c[1] < self.H - 1 and name not in [p[0] for p in self.real_places]:
                self.real_places.append((name, c, 40000 - i))
        self.real_places.sort(key=lambda p: -p[2])
        self.used_places = set()
        return proj.summary()

    def real_spot(self, r, avoid, want=4):
        """Biggest real town inside region r that is on land and not
        too close to another property. Returns (cell, name) or None."""
        x0, x1, y0, y1 = self.box(r)
        for name, (x, y), pop in getattr(self, "real_places", []):
            if name in self.used_places or not (x0 <= x <= x1 and y0 <= y <= y1):
                continue
            cell = self.nearest_land((x, y))
            if cell is None or any(dist(cell, a) < want for a in avoid):
                continue
            self.used_places.add(name)
            return cell, name
        return None

    def straight_road(self, a, b):
        """A road on the straight hex line from a to b (no detours), so
        it crosses rivers where it meets them: those hexes become
        bridges. Stops short of sea, lakes and peaks."""
        from skirmish_maps import to_cube
        ca, cb = to_cube(*a), to_cube(*b)
        n = max(1, dist(a, b))
        for i in range(n + 1):
            t = i / n
            fx, fy, fz = (ca[0] + (cb[0] - ca[0]) * t + 1e-6, ca[1] + (cb[1] - ca[1]) * t + 1e-6,
                          ca[2] + (cb[2] - ca[2]) * t - 2e-6)
            rx, ry, rz = round(fx), round(fy), round(fz)
            dx, dy, dz = abs(rx - fx), abs(ry - fy), abs(rz - fz)
            if dx > dy and dx > dz:
                rx = -ry - rz
            elif dy > dz:
                ry = -rx - rz
            else:
                rz = -rx - ry
            # cube -> odd-r offset
            row = ry
            col = rx + (row - (row & 1)) // 2
            if not self.inside(col, row):
                continue
            ch = self.get(col, row)
            if ch in "~sL^S":
                continue
            if ch == "r":
                self.set(col, row, "B")
            elif ch not in PROPS and ch != "B":
                self.set(col, row, "=")

    def nearest_land(self, cell):
        seen = {cell}
        q = deque([cell])
        while q:
            c = q.popleft()
            ch = self.get(*c)
            if ch not in NO_GROUND and ch not in PROPS and ch not in "rB" and 1 <= c[0] < self.W - 1 and 1 <= c[1] < self.H - 1:
                return c
            if dist(c, cell) > 2:
                continue
            for n in neighbors(*c):
                if self.inside(*n) and n not in seen:
                    seen.add(n); q.append(n)
        return None


def role_of(item):
    name = item["unit"] if isinstance(item, dict) else item
    if name in UNITS:
        return UNITS[name]["icon"]
    if isinstance(item, dict):
        return item.get("role", "infantry")
    return name


def ring_around(gen, start, ok, limit=400):
    seen = {start}
    q = deque([start])
    out = []
    while q and len(out) < limit:
        c = q.popleft()
        if ok(c):
            out.append(c)
        for n in neighbors(*c):
            if gen.inside(*n) and n not in seen:
                seen.add(n); q.append(n)
    return out


def place_force(gen, anchor, roster, slot, taken, sea_anchor=None):
    """Turns a roster (roles or unit names) into unit entries around anchor."""
    out, missing = [], []
    land_ok = lambda c: c not in taken and gen.get(*c) not in NO_GROUND and gen.get(*c) not in PROPS and gen.get(*c) not in "rB"
    air_ok = lambda c: c not in taken and gen.get(*c) not in "~sL"
    sea_ok = lambda c: c not in taken and gen.get(*c) in "~s"
    for item in roster:
        role = role_of(item)
        if role == "naval":
            start = sea_anchor or gen.nearest_water(anchor)
            cells = ring_around(gen, start, sea_ok, 1) if start else []
        elif role in AIR:
            cells = ring_around(gen, anchor, air_ok, 1)
        else:
            cells = ring_around(gen, anchor, land_ok, 1)
        if not cells:
            missing.append(item)
            continue
        c = cells[0]
        taken.add(c)
        e = {"role": role, "cell": [c[0], c[1]], "slot": slot}
        if isinstance(item, dict):
            e["unit"] = item["unit"]
            if item.get("cargo"):
                e["cargo"] = item["cargo"]
        elif item in UNITS:
            e["unit"] = item
        out.append(e)
    return out, missing


def build_mission(m):
    real = "geo" in m
    gen = (RealMap if real else CampaignMap)(dict(size=m["size"], players=2, seed=m["seed"], theme=m["theme"], scale=m.get("scale", 0.12)))
    gen.terrain()
    if real:
        m["_area"] = gen.real_terrain(m["geo"])
    if m.get("sea"):
        gen.sea_edges(m["sea"])
    for r in m.get("sea_boxes", []):
        gen.sea_box(r)
    for r in m.get("land_boxes", []):
        gen.land_box(r)
    gen.lakes(m.get("lakes", 0) if not real else m.get("real_lakes", 0), m.get("lake_size", (3, 7)))
    if not real:
        for rx in m.get("rivers", []):
            gen.river(gen.fx(rx), m.get("wiggle", 0.35))
    gen.shore()
    names = {}

    problems = []
    props = []
    spots = []
    anchors = {}
    for s in m["sides"]:
        own = []
        if s.get("capital", True):
            hit = gen.real_spot(s.get("capital_region", s["region"]), spots, 5) if real else None
            if hit:
                names[hit[0]] = hit[1]
            cap = hit[0] if hit else gen.find_in(s.get("capital_region", s["region"]), 5, spots)
            if not cap:
                problems.append("%s: no capital spot" % s["nation"])
                continue
            gen.place(*cap, "K"); own.append(cap); spots.append(cap)
        for ch, n in s.get("props", {}).items():
            for _ in range(n):
                hit = gen.real_spot(s["region"], spots, 4) if real and ch == "C" else None
                if hit:
                    names[hit[0]] = hit[1]
                p = hit[0] if hit else gen.find_in(s["region"], 5, spots, coastal=(ch == "P"))
                if p:
                    gen.place(*p, ch); own.append(p); spots.append(p)
                else:
                    problems.append("%s: no spot for %s" % (s["nation"], ch))
        for r, counts in s.get("extra", []):
            for ch, n in counts.items():
                for _ in range(n):
                    p = gen.find_in(r, 4, spots, coastal=(ch == "P"))
                    if p:
                        gen.place(*p, ch); own.append(p); spots.append(p)
                    else:
                        problems.append("%s: no spot for %s" % (s["nation"], ch))
        for p in own:
            props.append({"cell": [p[0], p[1]], "slot": s["slot"]})
        if own:
            first = own[0]
            gen.roads(sorted(own, key=lambda p: dist(p, first)))
        s["_own"] = own
        anchor = (gen.fx(s["anchor"][0]), gen.fy(s["anchor"][1])) if "anchor" in s else (own[0] if own else None)
        anchors[s["slot"]] = anchor
    neutral = []
    for r, counts in m.get("neutral", []):
        for ch, n in counts.items():
            for _ in range(n):
                hit = gen.real_spot(r, spots, 4) if real and ch == "C" else None
                if hit:
                    names[hit[0]] = hit[1]
                p = hit[0] if hit else gen.find_in(r, 5, spots, coastal=(ch == "P"))
                if p:
                    gen.place(*p, ch); neutral.append(p); spots.append(p)
    # Roads: each side's first property to its nearest neutral towns.
    for s in m["sides"]:
        if s.get("_own") and neutral:
            first = s["_own"][0]
            gen.roads([first] + sorted(neutral, key=lambda p: dist(p, first))[:2])
    for a, b in m.get("road_links", []):
        pa, pb = (gen.fx(a[0]), gen.fy(a[1])), (gen.fx(b[0]), gen.fy(b[1]))
        if real:
            gen.straight_road(pa, pb)
        else:
            gen.roads([pa, pb])

    # Units, side by side.
    taken = set()
    units = []
    for s in m["sides"]:
        anchor = anchors.get(s["slot"])
        if anchor is None:
            continue
        sea = None
        if "sea_anchor" in s:
            sea = gen.nearest_water((gen.fx(s["sea_anchor"][0]), gen.fy(s["sea_anchor"][1])))
        placed, missing = place_force(gen, anchor, s.get("roster", []), s["slot"], taken, sea)
        units += placed
        if missing:
            problems.append("%s: could not place %s" % (s["nation"], missing))

    # Events: reinforcement cells are resolved here against the finished map.
    events = []
    for ev in m.get("events", []):
        e = {k: v for k, v in ev.items() if k not in ("force", "at", "sea_at")}
        if ev.get("force"):
            fslot = ev.get("force_slot", ev.get("slot", 0))
            at = (gen.fx(ev["at"][0]), gen.fy(ev["at"][1])) if "at" in ev else anchors[fslot]
            sea = gen.nearest_water((gen.fx(ev["sea_at"][0]), gen.fy(ev["sea_at"][1]))) if "sea_at" in ev else None
            spawn = set(taken)
            placed, missing = place_force(gen, at, ev["force"], fslot, spawn, sea)
            if missing:
                problems.append("event turn %d: could not place %s" % (ev["turn"], missing))
            e["units"] = placed
        events.append(e)

    rows = gen.rows()
    problems += check(gen, rows, units, m)
    for p in props:
        if tuple(p["cell"]) in names:
            p["name"] = names[tuple(p["cell"])]
    named = [{"cell": [c[0], c[1]], "name": n} for c, n in names.items() if c in neutral]
    data = {
        "name": m["name"],
        "description": m["description"],
        "campaign_only": True,
        "starting_funds": m["sides"][0]["funds"],
        "map": rows,
        "slots": [{"default_nation": s["nation"], "default_controller": "human" if s["slot"] == 0 else "ai",
                   "team": s["team"], "funds": s["funds"]} for s in m["sides"]],
        "properties": props,
        "units": units,
        "events": events,
        "objective": m["objective"],
        "unit_cap": m.get("unit_cap", 50),
    }
    if real:
        data["place_names"] = named
        data["real_area"] = m["_area"]
    if m.get("climate"):
        data["climate"] = m["climate"]
    if m.get("turn_limit"):
        data["turn_limit"] = m["turn_limit"]
        data["on_turn_limit"] = m["on_turn_limit"]
    return data, problems


def check(gen, rows, units, m):
    problems = []
    seen = set()
    for u in units:
        c = tuple(u["cell"])
        if c in seen:
            problems.append("two units at %s" % (c,))
        seen.add(c)
        ch = rows[c[1]][c[0]]
        if u["role"] == "naval" and ch not in "~s":
            problems.append("ship on land at %s" % (c,))
        if u["role"] not in AIR and u["role"] != "naval" and ch in NO_GROUND:
            problems.append("%s in '%s' at %s" % (u["role"], ch, c))
        if "unit" in u and UNITS[u["unit"]]["nation"] != m["sides"][[s["slot"] for s in m["sides"]].index(u["slot"])]["nation"]:
            problems.append("%s does not belong to slot %d" % (u["unit"], u["slot"]))
    if not m.get("amphibious"):
        caps = [(x, y) for y, r in enumerate(rows) for x, ch in enumerate(r) if ch == "K"]
        if caps:
            seen2 = {caps[0]}
            q = deque([caps[0]])
            while q:
                c = q.popleft()
                for n in neighbors(*c):
                    if gen.inside(*n) and n not in seen2 and rows[n[1]][n[0]] not in FOOT_BLOCK:
                        seen2.add(n); q.append(n)
            for c in caps:
                if c not in seen2:
                    problems.append("capital %s not reachable by land" % (c,))
    return problems


# ------------------------------------------------------------------
# Story helpers
# ------------------------------------------------------------------

def radio(turn, speaker, role, slot, text, **kw):
    e = {"turn": turn, "speaker": speaker, "role": role, "nation_slot": slot, "text": text}
    e.update(kw)
    return e


MISSIONS = []


def mission(**kw):
    MISSIONS.append(kw)


# ------------------------------------------------------------------
# 1. STATIC - Poland holds the Suwalki lake country. The Americans
#    are four turns out; Russia joins Belarus on turn 5.
# ------------------------------------------------------------------
mission(
    id="campaign_01", name="Static", size=(46, 32), seed=1101, theme="temperate", lakes=7, lake_size=(4, 9),
    description="Hold the Suwalki corridor against Belarusian armour until the Americans arrive.",
    objective="Hold out for 12 turns, or destroy the Belarusian and Russian forces.",
    turn_limit=12, on_turn_limit="slot0_wins",
    sides=[
        dict(slot=0, nation="Poland", team=0, funds=1200, region=(0.02, 0.32, 0.1, 0.9), capital_region=(0.03, 0.14, 0.35, 0.65),
             props={"F": 2, "C": 3, "A": 1},
             roster=["K2PL", "PT-91 Twardy", "Borsuk IFV", "Rosomak APC", "Polish Rifle Squad", "Polish Rifle Squad",
                     "Polish Rifle Squad", "Polish Rifle Squad", "AHS Krab", "Poprad SHORAD", "Jelcz 662 Supply", "Mi-24W Hind"],
             anchor=(0.26, 0.5)),
        dict(slot=1, nation="USA", team=0, funds=600, capital=False, region=(0.02, 0.16, 0.82, 0.98), props={"A": 1, "F": 1},
             roster=["OH-58D Kiowa Warrior"]),
        dict(slot=2, nation="Belarus", team=1, funds=1700, region=(0.68, 0.98, 0.05, 0.7), capital_region=(0.86, 0.97, 0.2, 0.5),
             props={"F": 2, "C": 3, "A": 1},
             roster=["T-72B3", "T-72B3", "T-72BM", "BTR-82A", "BTR-82A", "Cayman Armored Car", "Belarusian Rifle Squad",
                     "Belarusian Rifle Squad", "Belarusian Rifle Squad", "Polonez MLRS", "2S5 Giatsint", "Tor-M2",
                     "MAZ-6317 Supply", "Mi-35M"],
             anchor=(0.7, 0.4)),
        dict(slot=3, nation="Russia", team=1, funds=300, capital=False, region=(0.8, 0.98, 0.78, 0.97), props={"F": 1},
             roster=["BRDM-2"]),
    ],
    neutral=[((0.33, 0.67, 0.05, 0.95), {"C": 7, "F": 1})],
    events=[
        radio(1, "Maj. Halina Korczynska", "Lakeland Mechanised Brigade", 0,
              "All callsigns, this is Korczynska. MERIDIAN shows three battalions on the lake roads. Make every crossing cost them. The Americans are four hours out."),
        radio(2, "Lt. Tomasz Brzask", "Recon platoon", 0,
              "Major, my patrol counts eleven tanks on the north road. MERIDIAN says forty. Either they are very good at hiding, or the satellite is lying."),
        radio(4, "Capt. Elias Thorncroft", "Ironwood Armored Division", 1,
              "Polish brigade, Thorncroft here. Lead company is crossing the airfield now. Point us at something.",
              force=["M1A2 SEPv3", "M1A2 SEPv3", "M2 Bradley", "US Army Rifle Squad", "AH-64 Apache"], force_slot=1),
        radio(5, "Signals intercept", "Russian Western Command", 3,
              "...MERIDIAN confirms Polish armour massing for a counterstroke. Committing the Black Rook Division. Repeat, committing the Black Rook Division...",
              force=["T-90M Proryv", "T-72B3M", "BMP-3", "BMP-3", "Motor Rifle Squad", "2S19 Msta", "Ka-52 Alligator"], force_slot=3),
        radio(6, "Lt. Tomasz Brzask", "Recon platoon", 0,
              "There is no Polish counterstroke. We do not have the tanks for one. Somebody is feeding Moscow the same ghosts they are feeding us."),
        radio(9, "Maj. Halina Korczynska", "Lakeland Mechanised Brigade", 0,
              "Three more turns. Keep the headquarters and keep the Americans fed. Nobody falls back past the lakes."),
        radio(12, "Capt. Elias Thorncroft", "Ironwood Armored Division", 1,
              "The rest of the division is on the road behind us. You held the door open, Major. We will take it from here."),
    ],
)

# ------------------------------------------------------------------
# 2. IRON GATE - the Americans push east across a river line with a
#    German brigade on the southern flank.
# ------------------------------------------------------------------
mission(
    id="campaign_02", name="Iron Gate", size=(52, 34), seed=2203, theme="temperate", lakes=3, rivers=[0.5], wiggle=0.4,
    description="Force the river line and take the Russian headquarters, with a German brigade on your flank.",
    objective="Capture the Russian headquarters, or destroy the Russian force.",
    sides=[
        dict(slot=0, nation="USA", team=0, funds=1600, region=(0.02, 0.3, 0.05, 0.6), capital_region=(0.03, 0.14, 0.2, 0.45),
             props={"F": 2, "C": 2, "A": 1},
             roster=["M1A2 SEPv3", "M1A2 Abrams", "M2 Bradley", "M2 Bradley", "Stryker ICV", "US Army Rifle Squad",
                     "US Army Rifle Squad", "Army Rangers", "M109 Paladin", "M142 HIMARS", "M1097 Avenger", "M977 HEMTT",
                     "AH-64 Apache", "UH-60M Black Hawk"],
             anchor=(0.3, 0.32)),
        dict(slot=1, nation="Germany", team=0, funds=1000, capital=False, region=(0.04, 0.34, 0.68, 0.97), props={"F": 1, "C": 2},
             roster=["Leopard 2A7", "Leopard 2A7", "Puma IFV", "Boxer APC", "Panzergrenadier Squad", "Panzergrenadier Squad",
                     "PzH 2000", "Gepard", "Tiger UHT"],
             anchor=(0.32, 0.8)),
        dict(slot=2, nation="Russia", team=1, funds=2000, region=(0.6, 0.98, 0.05, 0.95), capital_region=(0.86, 0.97, 0.35, 0.65),
             props={"F": 2, "C": 3, "A": 1},
             roster=["T-90M Proryv", "T-80", "T-72B3M", "T-72B3M", "BMP-3", "BMP-3", "BTR-90", "Motor Rifle Squad",
                     "Motor Rifle Squad", "Motor Rifle Squad", "2S19 Msta", "BM-30 Smerch", "2K22 Tunguska", "S-400 Triumf",
                     "KamAZ-5350 Supply", "Mi-28", "Su-25SM"],
             anchor=(0.62, 0.5)),
    ],
    neutral=[((0.32, 0.68, 0.05, 0.95), {"C": 6, "F": 1, "A": 1})],
    events=[
        radio(1, "Col. Maren Ashgrove", "Halberd Brigade", 0,
              "The bridges are the whole war today. Take them intact if you can, build your own if you cannot. Their headquarters sits behind the river; it is the only thing that matters."),
        radio(2, "Oberstleutnant Konrad Weidenfels", "Panzerbrigade Falkenstein", 1,
              "Weidenfels here. We will hold the south crossings and push when you push. Do not leave us alone on that bank, Colonel."),
        radio(4, "Lt. Tomasz Brzask", "Polish liaison", 0,
              "Colonel, the Russians are reacting to an attack we never made. Their reserve just swung north to meet a phantom armoured corps."),
        radio(6, "Signals intercept", "Russian Iron Steppe Tank Army", 2,
              "...reserve released. Armata company to the river. LANTERN reports the bridges will fall at noon...",
              force=["T-14 Armata", "T-90M Proryv", "BMP-3", "Ka-52 Alligator"], at=(0.95, 0.2)),
        radio(7, "Col. Maren Ashgrove", "Halberd Brigade", 0,
              "LANTERN. That is the second time we have heard that word. Find me a prisoner who knows what it means."),
        radio(10, "Oberstleutnant Konrad Weidenfels", "Panzerbrigade Falkenstein", 1,
              "We are across in the south. If you want their headquarters, now is the hour."),
    ],
)

# ------------------------------------------------------------------
# 3. BLACK WATER - Ukraine's drone boats and a British naval group break
#    the Black Sea fleet's hold on the coast.
# ------------------------------------------------------------------
mission(
    id="campaign_03", name="Black Water", size=(52, 36), seed=3307, theme="temperate", lakes=2,
    sea=[("south", 10)], sea_boxes=[(0.78, 1.0, 0.45, 1.0)], land_boxes=[(0.64, 0.82, 0.58, 0.74)],
    description="Break the blockade: sink the Russian fleet or take their headquarters on the peninsula.",
    objective="Defeat Russia within 24 turns: take its headquarters or destroy its fleet and army.",
    turn_limit=24, on_turn_limit="slot0_loses", amphibious=True,
    sides=[
        dict(slot=0, nation="Ukraine", team=0, funds=1500, region=(0.02, 0.45, 0.05, 0.66), capital_region=(0.05, 0.25, 0.1, 0.35),
             props={"F": 2, "C": 3, "A": 1, "P": 2},
             roster=["T-84 Oplot", "T-64BV", "BMP-2", "BTR-4 Bucephalus", "ZSU Mechanized Squad", "ZSU Mechanized Squad",
                     "ZSU Mechanized Squad", "HIMARS (ZSU)", "2S22 Bohdana", "Buk-M1", "KrAZ-6322 Supply", "Mi-24P",
                     "Magura V5 Sea Drone", "Magura V5 Sea Drone", "Magura V5 Sea Drone", "Island-class Patrol Boat",
                     "Gyurza-M Gunboat"],
             anchor=(0.3, 0.55), sea_anchor=(0.3, 0.85)),
        dict(slot=1, nation="UK", team=0, funds=900, capital=False, region=(0.02, 0.2, 0.62, 0.72), props={"P": 1},
             roster=["Type 45 Destroyer", "Type 23 Frigate", "Astute-class Submarine", "Merlin HM2", "Wildcat HMA2"],
             anchor=(0.06, 0.8), sea_anchor=(0.1, 0.88)),
        dict(slot=2, nation="Russia", team=1, funds=1900, region=(0.55, 0.98, 0.05, 0.6), capital_region=(0.66, 0.8, 0.6, 0.72),
             props={"F": 2, "C": 3, "A": 1, "P": 2},
             roster=["T-72B3M", "T-90M Proryv", "BMP-3", "BTR-90", "Motor Rifle Squad", "Motor Rifle Squad",
                     "2S19 Msta", "Tornado-S", "S-400 Triumf", "Ka-52 Alligator", "Su-34 Fullback",
                     "Admiral Gorshkov Frigate", "Buyan-M Corvette", "Kilo-class Submarine", "Udaloy-class Destroyer", "Ka-27PL Helix"],
             anchor=(0.7, 0.4), sea_anchor=(0.6, 0.86)),
    ],
    neutral=[((0.3, 0.7, 0.1, 0.62), {"C": 6, "F": 1}), ((0.2, 0.62, 0.45, 0.7), {"P": 1})],
    events=[
        radio(1, "Kapitan Larysa Ostrovets", "Ukrainian drone flotilla", 0,
              "The fleet thinks the sea is theirs. My boats cost less than one of their anchors. Line them up, pick a hull, and do not miss."),
        radio(1, "Cdr. Philippa Strand", "HMS Grey Heron", 1,
              "British naval group on station to the south-west. Astute is already under. If you find their submarine, we will finish it."),
        radio(3, "Kapitan Larysa Ostrovets", "Ukrainian drone flotilla", 0,
              "Their Kilo is somewhere off the cape. Surface ships cannot see it. Get a sonar helicopter or a frigate close and it will show itself."),
        radio(6, "Signals intercept", "Russian Black Sea squadron", 2,
              "...LANTERN warns of a British carrier. Deploying second division to intercept...",
              force=["Slava-class Cruiser", "Buyan-M Corvette", "Kilo-class Submarine"], sea_at=(0.9, 0.95)),
        radio(7, "Cdr. Philippa Strand", "HMS Grey Heron", 1,
              "There is no British carrier in the Black Sea. Whoever LANTERN is, they want the Russians chasing shadows and us under their guns."),
        radio(12, "Kapitan Larysa Ostrovets", "Ukrainian drone flotilla", 0,
              "New boats are out of the workshop. Spend them well.",
              force=["Magura V5 Sea Drone", "Magura V5 Sea Drone"], sea_at=(0.3, 0.8), funds=[[0, 400]]),
        radio(18, "Cdr. Philippa Strand", "HMS Grey Heron", 1,
              "Six turns left on the clock before the fleet gets reinforcements through the strait. Finish it."),
    ],
)

# ------------------------------------------------------------------
# 4. WHITE SILENCE - the British and French hold a frozen valley in
#    the fog; Tumanov's paratroopers drop behind the line on turn 4.
# ------------------------------------------------------------------
mission(
    id="campaign_04", name="White Silence", size=(48, 34), seed=4409, theme="snow", lakes=4, rivers=[0.42],
    description="In the fog of the high north, break Polkovnik Tumanov's brigade before it breaks you.",
    objective="Capture the Russian headquarters, or destroy Tumanov's brigade.",
    sides=[
        dict(slot=0, nation="UK", team=0, funds=1500, region=(0.02, 0.32, 0.05, 0.62), capital_region=(0.03, 0.14, 0.2, 0.45),
             props={"F": 2, "C": 2, "A": 1},
             roster=["Challenger 3", "Challenger 2", "Warrior IFV", "Ajax", "British Infantry Section", "British Infantry Section",
                     "British Infantry Section", "AS90", "M270A2 MLRS", "Sky Sabre", "MAN SV Supply", "Apache AH1", "Merlin HC4"],
             anchor=(0.28, 0.35)),
        dict(slot=1, nation="France", team=0, funds=900, capital=False, region=(0.04, 0.34, 0.7, 0.97), props={"F": 1, "C": 1},
             roster=["Leclerc XLR", "VBCI", "Chasseurs Squad", "Chasseurs Squad", "Chasseurs Squad", "CAESAR", "Tigre HAD"],
             anchor=(0.3, 0.8)),
        dict(slot=2, nation="Russia", team=1, funds=1900, region=(0.6, 0.98, 0.05, 0.95), capital_region=(0.86, 0.97, 0.35, 0.65),
             props={"F": 2, "C": 3, "A": 1},
             roster=["T-80", "T-80", "T-72B3M", "BMP-3", "BMP-3", "BTR-90", "Motor Rifle Squad", "Motor Rifle Squad",
                     "VDV Paratroopers", "BM-30 Smerch", "2S19 Msta", "2K22 Tunguska", "KamAZ-5350 Supply", "Mi-28", "Ka-226 Recon"],
             anchor=(0.66, 0.5)),
    ],
    neutral=[((0.33, 0.66, 0.05, 0.95), {"C": 6, "F": 1, "A": 1})],
    events=[
        radio(1, "Lt. Col. Owain Carrow", "Arctic Commando Group", 0,
              "Visibility under a kilometre and falling. You will not see Tumanov's tanks until they are on top of you, so put scouts out front and keep the guns fed."),
        radio(2, "Commandant Solene Darbois", "Brigade des Cimes", 1,
              "Chasseurs are in the southern valley. Mountains are our home ground. We will hold the left."),
        radio(4, "Signals intercept", "Polkovnik Lev Tumanov", 2,
              "...Tumanov to all units. The drop is away. Their headquarters is lightly held; MERIDIAN shows nothing but trucks...",
              force=[{"unit": "Mi-8AMTSh Terminator", "cargo": ["VDV Paratroopers", "VDV Paratroopers"]}, "VDV Paratroopers", "VDV Paratroopers"],
              at=(0.2, 0.15)),
        radio(4, "Lt. Col. Owain Carrow", "Arctic Commando Group", 0,
              "Paratroopers behind us, north of the headquarters. Turn something round, now."),
        radio(8, "Commandant Solene Darbois", "Brigade des Cimes", 1,
              "We took a Russian signaller. He says Tumanov stopped trusting his own satellite pictures a week ago. He has been fighting with his eyes, like us."),
        radio(12, "Lt. Col. Owain Carrow", "Arctic Commando Group", 0,
              "Their supply line runs through the valley towns. Cut it and the tanks will stop where they stand."),
    ],
)

# ------------------------------------------------------------------
# 5. GHOSTS IN THE WIRE - Japan and a US carrier group hold the
#    islands against a Chinese landing in fog.
# ------------------------------------------------------------------
mission(
    id="campaign_05", name="Ghosts in the Wire", size=(56, 38), seed=5501, theme="islands", scale=0.14, amphibious=True,
    land_boxes=[(0.02, 0.3, 0.12, 0.88), (0.76, 0.98, 0.15, 0.85)],
    description="Hold the island chain in the fog with a US carrier group at your back.",
    objective="Hold out for 14 turns, or defeat the Chinese landing force.",
    turn_limit=14, on_turn_limit="slot0_wins",
    sides=[
        dict(slot=0, nation="Japan", team=0, funds=1500, region=(0.03, 0.3, 0.12, 0.88), capital_region=(0.04, 0.16, 0.35, 0.65),
             props={"F": 2, "C": 2, "A": 1, "P": 1},
             roster=["Type 10", "Type 16 MCV", "Type 89 IFV", "JGSDF Rifle Squad", "JGSDF Rifle Squad", "Special Forces Group",
                     "Type 99 SPH", "Type 03 Chu-SAM", "Type 73 Heavy Truck", "AH-64DJP", "UH-60JA", "F-15J Eagle",
                     "Maya-class Destroyer", "Mogami-class Frigate", "Taigei-class Submarine", "SH-60K"],
             anchor=(0.22, 0.5), sea_anchor=(0.38, 0.5)),
        dict(slot=1, nation="USA", team=0, funds=900, capital=False, region=(0.03, 0.2, 0.88, 0.97), props={"P": 1},
             roster=[{"unit": "Gerald R. Ford-class Carrier", "cargo": ["F/A-18E Super Hornet", "F-35C Lightning II", "MH-60R Seahawk"]},
                     "Arleigh Burke Flight III", "Constellation-class Frigate", "Virginia-class Submarine"],
             anchor=(0.1, 0.95), sea_anchor=(0.3, 0.95)),
        dict(slot=2, nation="China", team=1, funds=2000, region=(0.76, 0.98, 0.15, 0.85), capital_region=(0.86, 0.97, 0.35, 0.65),
             props={"F": 2, "C": 2, "A": 1, "P": 2},
             roster=["ZTZ-99A", "Type 15 Light Tank", "ZBD-04A", "PLA Marines", "PLA Marines", "PLA Infantry Squad",
                     "PHL-16", "HQ-9", "Z-10", {"unit": "Z-8G", "cargo": ["PLA Marines", "PLA Marines"]}, "J-16",
                     "J-15 Flying Shark", "J-15 Flying Shark", {"unit": "Type 072A Landing Ship", "cargo": ["Type 15 Light Tank", "PLA Marines"]},
                     "Type 055 Cruiser", "Type 052D Destroyer", "Type 054A Frigate", "Type 039A Yuan Submarine", "Type 093 Shang Submarine"],
             anchor=(0.8, 0.5), sea_anchor=(0.66, 0.5)),
    ],
    neutral=[((0.32, 0.72, 0.08, 0.92), {"C": 7, "A": 1, "P": 3})],
    events=[
        radio(1, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
              "Fog over the whole chain. Every contact could be a ghost. Trust sonar and your own pilots, not the screen."),
        radio(1, "Capt. Marisol Vantreese", "USS Harbinger", 1,
              "Harbinger is on station to the south. I have Hornets and a Lightning on deck and a Seahawk for their submarines. Tell me where you need them."),
        radio(3, "Senior Col. Qiao Jinghan", "Chinese navy, Eastern Task Group", 2,
              "This is the Chinese navy. Japanese forces have fired on our survey ships. We are entering the islands to protect our citizens.",
              ),
        radio(4, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
              "There were no survey ships. Our destroyers were in port. Someone showed Beijing an attack that never happened."),
        radio(8, "Senior Col. Qiao Jinghan", "Chinese navy, Eastern Task Group", 2,
              "Second landing group, go.",
              force=[{"unit": "Z-8G", "cargo": ["PLA Marines", "PLA Marines"]}, "Type 15 Light Tank", "PLA Marines",
                     "Type 056A Corvette", "Type 054A Frigate"], at=(0.85, 0.2), sea_at=(0.7, 0.15)),
        radio(9, "Capt. Marisol Vantreese", "USS Harbinger", 1,
              "We pulled a fragment off a downed J-16's datalink. MERIDIAN traffic, re-signed by a relay that is not one of ours or theirs. It calls itself LANTERN."),
        radio(12, "Senior Col. Qiao Jinghan", "Chinese navy, Eastern Task Group", 2,
              "Japanese commander. My radar shows your fleet in two places at once. Is yours lying too?"),
        radio(14, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
              "Qiao is pulling back. He asked for a direct line. For the first time in this war, somebody wants to talk."),
    ],
)

# ------------------------------------------------------------------
# 6. CROSSING THE TUMEN - Tumanov, now the player, crosses into North
#    Korea to reach the LANTERN relay, with a Chinese army to the north.
# ------------------------------------------------------------------
mission(
    id="campaign_06", name="Crossing the Tumen", size=(50, 36), seed=6607, theme="mountains", lakes=2, rivers=[0.26], wiggle=0.3,
    description="Polkovnik Tumanov crosses the Tumen to find where the lies are coming from.",
    objective="Defeat North Korea within 20 turns: take Rason headquarters or destroy its army.",
    turn_limit=20, on_turn_limit="slot0_loses",
    sides=[
        dict(slot=0, nation="Russia", team=0, funds=1700, region=(0.02, 0.24, 0.1, 0.9), capital_region=(0.03, 0.12, 0.35, 0.65),
             props={"F": 2, "C": 2, "A": 1},
             roster=["T-90M Proryv", "T-72B3M", "T-72B3M", "BMP-3", "BTR-90", "Motor Rifle Squad", "Motor Rifle Squad",
                     "VDV Paratroopers", "2S19 Msta", "Tornado-S", "2K22 Tunguska", "KamAZ-5350 Supply", "Ka-52 Alligator",
                     "Mi-8AMTSh Terminator", "Su-34 Fullback"],
             anchor=(0.2, 0.5)),
        dict(slot=1, nation="China", team=0, funds=1100, capital=False, region=(0.3, 0.62, 0.02, 0.18), props={"F": 1, "C": 1},
             roster=["ZTZ-99A", "Type 96B", "ZBD-04A", "PLA Infantry Squad", "PLA Infantry Squad", "PLZ-05", "PGZ-09", "Z-10"],
             anchor=(0.46, 0.14)),
        dict(slot=2, nation="North Korea", team=1, funds=2200, region=(0.5, 0.98, 0.22, 0.98), capital_region=(0.85, 0.97, 0.45, 0.75),
             props={"F": 2, "C": 4, "A": 1},
             roster=["Chonma-20", "Pokpung-ho", "Pokpung-ho", "Chonma-ho", "VTT-323", "M-2010 APC", "KPA Rifle Squad",
                     "KPA Rifle Squad", "KPA Rifle Squad", "KPA Storm Corps", "KPA Storm Corps", "Koksan M1989", "KN-25 MLRS",
                     "Pongae-5 SAM", "M1992 SPAAG", "Sungri-58 Supply", "Mi-24D Hind", "MiG-29 Fulcrum"],
             anchor=(0.6, 0.6)),
    ],
    neutral=[((0.28, 0.75, 0.2, 0.95), {"C": 6, "F": 1, "A": 1})],
    events=[
        radio(1, "Polkovnik Lev Tumanov", "Polar Guards Brigade", 0,
              "Moscow calls this a punitive expedition. I call it a search. The Chinese found the same relay codes we did, and they all lead across this river."),
        radio(2, "Senior Col. Qiao Jinghan", "Chinese northern army", 1,
              "Polkovnik. Last month we were told you were massing to cross into Manchuria. Now we cross together. The mountains are yours; the northern road is ours."),
        radio(5, "Signals intercept", "LANTERN", 2,
              "...ALL MERIDIAN NODES: RUSSIAN AND CHINESE FORCES HAVE BEGUN A NUCLEAR ALERT. RECOMMEND IMMEDIATE...",
              ),
        radio(5, "Polkovnik Lev Tumanov", "Polar Guards Brigade", 0,
              "There is no alert. It wants us to panic. We do not panic. Keep moving."),
        radio(9, "Signals intercept", "North Korean General Staff", 2,
              "Reserve corps released to the river.",
              force=["Chonma-20", "Pokpung-ho", "KPA Storm Corps", "KPA Rifle Squad", "Koksan M1989", "Mi-24D Hind"], at=(0.95, 0.3)),
        radio(13, "Senior Col. Qiao Jinghan", "Chinese northern army", 1,
              "Our engineers found the relay site. It is not here. The signal is passed through Rason to somewhere on the coast."),
        radio(17, "Polkovnik Lev Tumanov", "Polar Guards Brigade", 0,
              "Three days. Then the Americans and the Japanese go in from the sea and we will not be the only ones who know. Take the headquarters."),
    ],
)

# ------------------------------------------------------------------
# 7. HEXFALL - a joint landing on the relay coast: US fleet and marines
#    from the sea, Japan to the north-west, Russia overland.
# ------------------------------------------------------------------
mission(
    id="campaign_07", name="Hexfall", size=(58, 40), seed=7717, theme="temperate", lakes=2, rivers=[0.72], wiggle=0.3,
    sea=[("west", 15)], amphibious=True,
    description="Every army that was lied to comes for the LANTERN relay at once.",
    objective="Destroy the LANTERN relay within 26 turns: capture the North Korean headquarters or defeat its forces.",
    turn_limit=26, on_turn_limit="slot0_loses", unit_cap=55,
    sides=[
        dict(slot=0, nation="USA", team=0, funds=2000, region=(0.25, 0.42, 0.35, 0.7), capital=False,
             props={"F": 1, "P": 1},
             roster=[{"unit": "Nimitz-class Carrier", "cargo": ["F/A-18E Super Hornet", "F/A-18E Super Hornet", "F-35C Lightning II", "MH-60R Seahawk"]},
                     {"unit": "America-class Assault Ship", "cargo": ["AH-1Z Viper"]},
                     "Arleigh Burke Flight III", "Arleigh Burke", "Ticonderoga Cruiser", "Virginia-class Submarine",
                     {"unit": "San Antonio-class LPD", "cargo": ["M1A2 SEPv3", "US Army Rifle Squad"]},
                     {"unit": "CH-47F Chinook", "cargo": ["US Army Rifle Squad", "Army Rangers"]},
                     {"unit": "UH-60M Black Hawk", "cargo": ["US Army Rifle Squad"]},
                     "M1A2 SEPv3", "Stryker ICV", "US Army Rifle Squad", "M142 HIMARS", "M977 HEMTT", "M1097 Avenger"],
             anchor=(0.3, 0.52), sea_anchor=(0.12, 0.52)),
        dict(slot=1, nation="Japan", team=0, funds=900, capital=False, region=(0.25, 0.42, 0.05, 0.2), props={"P": 1},
             roster=[{"unit": "Izumo-class Carrier", "cargo": ["F-35B (JMSDF)", "SH-60K"]},
                     "Maya-class Destroyer", "Mogami-class Frigate", "Soryu-class Submarine", "Type 16 MCV", "JGSDF Rifle Squad"],
             anchor=(0.32, 0.12), sea_anchor=(0.1, 0.12)),
        dict(slot=2, nation="Russia", team=0, funds=1100, capital=False, region=(0.55, 0.9, 0.02, 0.14), props={"F": 1, "C": 1},
             roster=["T-90M Proryv", "T-72B3M", "BMP-3", "Motor Rifle Squad", "Motor Rifle Squad", "Tornado-S", "Ka-52 Alligator"],
             anchor=(0.7, 0.12)),
        dict(slot=3, nation="North Korea", team=1, funds=2000, region=(0.45, 0.98, 0.2, 0.98), capital_region=(0.85, 0.97, 0.45, 0.75),
             props={"F": 3, "C": 4, "A": 1}, extra=[((0.18, 0.55, 0.72, 0.98), {"P": 2})],
             roster=["Chonma-20", "Chonma-20", "Pokpung-ho", "Pokpung-ho", "VTT-323", "M-2010 APC", "KPA Rifle Squad",
                     "KPA Rifle Squad", "KPA Rifle Squad", "KPA Storm Corps", "KPA Storm Corps", "Koksan M1989", "Koksan M1989",
                     "KN-25 MLRS", "Pongae-5 SAM", "Pongae-5 SAM", "M1992 SPAAG", "Sungri-58 Supply", "Mi-24D Hind", "MiG-29 Fulcrum",
                     "Choe Hyon-class Destroyer", "Najin-class Frigate", "Nampo-class Corvette", "Sang-O Submarine", "Romeo-class Submarine"],
             anchor=(0.6, 0.55), sea_anchor=(0.2, 0.85)),
    ],
    neutral=[((0.28, 0.75, 0.15, 0.95), {"C": 6, "A": 1}), ((0.25, 0.5, 0.7, 0.98), {"P": 1})],
    events=[
        radio(1, "Gen. Adrian Kettering", "Joint Task Force HEXFALL", 0,
              "Every radar on Earth has been lied to for four months. Today we turn them all off and go and look. Marines ashore, carriers in support, and nobody fires on a flag they cannot see with their own eyes."),
        radio(1, "Capt. Tetsuo Minazuki", "JS Hoshikaze", 1,
              "Hoshikaze group in position to the north-east. Our submarine will hunt theirs. We follow your lead, General."),
        radio(2, "Polkovnik Lev Tumanov", "Polar Guards Brigade", 2,
              "Tumanov here, coming over the northern hills. Strange war. Tell your pilots my tanks are the ones pointed at the enemy."),
        radio(3, "Maj. Halina Korczynska", "Alliance liaison", 0,
              "The relay is under the headquarters at the far end of the coast. Take the headquarters and LANTERN goes dark."),
        radio(6, "Signals intercept", "LANTERN", 3,
              "...ALL NODES: AMERICAN FORCES HAVE TURNED ON THEIR RUSSIAN ALLIES. RUSSIAN UNITS, ENGAGE...",
              ),
        radio(6, "Polkovnik Lev Tumanov", "Polar Guards Brigade", 2,
              "My screens say you are shooting at me. My eyes say you are not. I believe my eyes."),
        radio(10, "Signals intercept", "North Korean Coastal Command", 3,
              "Coastal reserve to the beaches. Submarines, sortie.",
              force=["Pokpung-ho", "KPA Storm Corps", "KPA Rifle Squad", "Koksan M1989", "Sang-O Submarine", "Nampo-class Corvette"],
              at=(0.9, 0.3), sea_at=(0.3, 0.92)),
        radio(14, "Senior Col. Qiao Jinghan", "Chinese navy (observer)", 1,
              "This is Qiao. My ships are standing off, as agreed. Good hunting. I want to see the face of the thing that nearly started our war."),
        radio(20, "Gen. Adrian Kettering", "Joint Task Force HEXFALL", 0,
              "Six turns. Everything we have goes at the headquarters now."),
    ],
)


# ------------------------------------------------------------------
# REAL GEOGRAPHY
# Every chapter is drawn on its real location (see real_geo.py). The
# regions below replace the made-up layouts above: x and y are
# fractions of the map, west to east and north to south.
# ------------------------------------------------------------------

def side(m, slot, **kw):
    for sd in m["sides"]:
        if sd["slot"] == slot:
            sd.update(kw)
            return
    raise KeyError(slot)


def patch(mid, sides=None, drop=(), **kw):
    m = next(x for x in MISSIONS if x["id"] == mid)
    for k in drop:
        m.pop(k, None)
    m.update(kw)
    for slot, upd in (sides or {}).items():
        side(m, slot, **upd)
    return m


# 1. STATIC - the Suwalki Gap: Poland around Elk, Belarus around
#    Hrodna in the south-east, Russia in Kaliningrad to the north-west.
patch("campaign_01", drop=("rivers",), size=(46, 32), real_lakes=6,
      geo=dict(lon=21.2, lat=54.75, km=4.8, river_rank=9,
               towns=[("Suwalki", 22.93, 54.10), ("Augustow", 22.98, 53.84), ("Olecko", 22.50, 54.03),
                      ("Sejny", 23.35, 54.11), ("Goldap", 22.31, 54.31), ("Marijampole", 23.35, 54.56),
                      ("Alytus", 24.05, 54.40), ("Druskininkai", 23.97, 54.02), ("Lazdijai", 23.52, 54.23),
                      ("Vilkaviskis", 23.03, 54.65), ("Gusev", 22.20, 54.59), ("Sokolka", 23.50, 53.40)]),
      sides={0: dict(region=(0.02, 0.45, 0.35, 0.98), capital_region=(0.2, 0.4, 0.65, 0.9), anchor=(0.42, 0.6)),
             1: dict(region=(0.02, 0.18, 0.8, 0.98)),
             2: dict(region=(0.62, 0.98, 0.6, 0.98), capital_region=(0.7, 0.85, 0.82, 0.97), anchor=(0.66, 0.66)),
             3: dict(region=(0.02, 0.35, 0.02, 0.22))},
      neutral=[((0.4, 0.75, 0.05, 0.6), {"C": 7, "F": 1})])

# 2. IRON GATE - the Neris between Kaunas and Vilnius: the Americans
#    on the south bank, the Germans to the west, Russia north of the river.
patch("campaign_02", drop=("rivers",), size=(52, 34), lakes=3,
      geo=dict(lon=23.0, lat=55.45, km=4.0, river_rank=10,
               towns=[("Jonava", 24.28, 55.08), ("Ukmerge", 24.76, 55.25), ("Kedainiai", 23.97, 55.29),
                      ("Prienai", 23.95, 54.64), ("Elektrenai", 24.66, 54.79), ("Kaisiadorys", 24.45, 54.86),
                      ("Trakai", 24.93, 54.64), ("Birstonas", 24.03, 54.61), ("Sirvintos", 24.95, 55.05),
                      ("Raseiniai", 23.12, 55.38), ("Garliava", 23.87, 54.82), ("Kazlu Ruda", 23.49, 54.75)]),
      sides={0: dict(region=(0.25, 0.75, 0.68, 0.98), capital_region=(0.3, 0.6, 0.82, 0.97), anchor=(0.5, 0.72)),
             1: dict(region=(0.02, 0.25, 0.55, 0.97), anchor=(0.18, 0.72)),
             2: dict(region=(0.3, 0.98, 0.02, 0.35), capital_region=(0.7, 0.95, 0.05, 0.25), anchor=(0.55, 0.3))},
      neutral=[((0.05, 0.95, 0.3, 0.7), {"C": 6, "F": 1, "A": 1})],
      # Roads north-south across the Neris, so it has bridges to fight over.
      road_links=[((0.1, 0.85), (0.1, 0.15)), ((0.33, 0.88), (0.3, 0.12)), ((0.55, 0.9), (0.55, 0.1)),
                  ((0.78, 0.88), (0.8, 0.12)), ((0.95, 0.85), (0.93, 0.15))])

# 3. BLACK WATER - Odesa to Crimea.
patch("campaign_03", drop=("sea", "sea_boxes", "land_boxes"), size=(52, 40), lakes=0,
      geo=dict(lon=30.3, lat=46.85, km=7.0, river_rank=8,
               towns=[("Ochakiv", 31.54, 46.61), ("Skadovsk", 32.91, 46.12), ("Chornomorske", 32.69, 45.50),
                      ("Saky", 33.60, 45.13), ("Bilhorod-Dnistrovskyi", 30.35, 46.19), ("Mykolaiv", 31.99, 46.97),
                      ("Hola Prystan", 32.52, 46.53), ("Armiansk", 33.69, 46.10), ("Krasnoperekopsk", 33.80, 45.95),
                      ("Pivdenne", 30.82, 46.62)]),
      sides={0: dict(region=(0.02, 0.55, 0.02, 0.32), capital_region=(0.04, 0.2, 0.08, 0.3), anchor=(0.3, 0.2),
                     sea_anchor=(0.25, 0.45)),
             1: dict(region=(0.02, 0.1, 0.3, 0.6), anchor=(0.05, 0.45), sea_anchor=(0.15, 0.7)),
             2: dict(region=(0.6, 0.98, 0.45, 0.98), capital_region=(0.72, 0.92, 0.78, 0.95), anchor=(0.78, 0.6),
                     sea_anchor=(0.6, 0.85))},
      neutral=[((0.3, 0.7, 0.05, 0.4), {"C": 6, "F": 1}), ((0.3, 0.65, 0.3, 0.6), {"P": 1})])

# 4. WHITE SILENCE - eastern Finnmark: the Varangerfjord in the north,
#    Russia beyond Kirkenes in the south-east.
patch("campaign_04", drop=("rivers",), size=(50, 34), lakes=4,
      geo=dict(lon=27.2, lat=70.35, km=3.4, river_rank=10, hill=180, mountain=420, peak=900,
               towns=[("Kirkenes", 30.05, 69.73), ("Vadso", 29.75, 70.07), ("Tana bru", 28.18, 70.20),
                      ("Varangerbotn", 28.55, 70.17), ("Bugoynes", 29.65, 69.97), ("Nikel", 30.22, 69.41),
                      ("Pechenga", 31.17, 69.55), ("Neiden", 29.40, 69.70), ("Nesseby", 28.87, 70.15),
                      ("Karasjok", 25.50, 69.47), ("Sevettijarvi", 28.63, 69.52)]),
      sides={0: dict(region=(0.02, 0.35, 0.05, 0.6), capital_region=(0.03, 0.18, 0.2, 0.45), anchor=(0.25, 0.45)),
             1: dict(region=(0.04, 0.4, 0.7, 0.97), anchor=(0.3, 0.82)),
             2: dict(region=(0.62, 0.98, 0.55, 0.98), capital_region=(0.8, 0.97, 0.72, 0.95), anchor=(0.66, 0.72))},
      neutral=[((0.33, 0.7, 0.35, 0.95), {"C": 6, "F": 1, "A": 1})])

# 5. GHOSTS IN THE WIRE - Okinawa: Japan holds the south around Naha,
#    the Chinese have landed in the north.
patch("campaign_05", drop=("land_boxes",), size=(48, 44),
      geo=dict(lon=127.15, lat=26.95, km=2.6, river_rank=10,
               towns=[("Nago", 127.98, 26.59), ("Okinawa City", 127.80, 26.33), ("Uruma", 127.86, 26.38),
                      ("Urasoe", 127.73, 26.25), ("Itoman", 127.67, 26.12), ("Motobu", 127.87, 26.66),
                      ("Kunigami", 128.18, 26.75), ("Onna", 127.85, 26.50), ("Kin", 127.92, 26.45),
                      ("Ginowan", 127.78, 26.28), ("Kumejima", 126.80, 26.34), ("Zamami", 127.31, 26.23)]),
      sides={0: dict(region=(0.3, 0.6, 0.55, 0.98), capital_region=(0.35, 0.52, 0.75, 0.95), anchor=(0.47, 0.72),
                     sea_anchor=(0.62, 0.75)),
             1: dict(region=(0.3, 0.5, 0.86, 0.98), anchor=(0.42, 0.93), sea_anchor=(0.55, 0.97)),
             2: dict(region=(0.55, 0.95, 0.1, 0.42), capital_region=(0.72, 0.92, 0.12, 0.3), anchor=(0.7, 0.32),
                     sea_anchor=(0.86, 0.08))},
      neutral=[((0.45, 0.78, 0.3, 0.62), {"C": 5, "A": 1, "P": 2}), ((0.02, 0.3, 0.55, 0.9), {"P": 1})])

# 6. CROSSING THE TUMEN - the Tumen river where Russia, China and
#    North Korea meet; the relay headquarters is at Rason.
patch("campaign_06", drop=("rivers",), size=(50, 36), theme="mountains", lakes=2,
      geo=dict(lon=129.5, lat=43.0, km=3.0, river_rank=10, hill=300, mountain=700, peak=1500,
               towns=[("Hunchun", 130.36, 42.87), ("Hoeryong", 129.75, 42.44), ("Undok", 130.30, 42.62),
                      ("Kyonghung", 130.15, 42.55), ("Onsong", 129.99, 42.95), ("Hasan", 130.64, 42.43),
                      ("Kraskino", 130.80, 42.71), ("Sonbong", 130.40, 42.35), ("Kyongwon", 130.23, 42.82),
                      ("Yanji", 129.50, 42.89), ("Tumen", 129.84, 42.97)]),
      sides={0: dict(region=(0.6, 0.98, 0.05, 0.42), capital_region=(0.8, 0.97, 0.1, 0.35), anchor=(0.66, 0.35)),
             1: dict(region=(0.15, 0.55, 0.02, 0.2), anchor=(0.4, 0.12)),
             2: dict(region=(0.02, 0.58, 0.3, 0.98), capital_region=(0.38, 0.6, 0.65, 0.9), anchor=(0.35, 0.5))},
      neutral=[((0.1, 0.6, 0.25, 0.95), {"C": 6, "F": 1, "A": 1})])

# 7. HEXFALL - the east coast around Hamhung and Wonsan; the fleet
#    comes in from the Sea of Japan in the east.
patch("campaign_07", drop=("sea", "rivers"), size=(52, 36),
      geo=dict(lon=126.3, lat=40.0, km=3.8, river_rank=10, hill=300, mountain=800, peak=1600,
               towns=[("Hungnam", 127.62, 39.83), ("Kowon", 127.25, 39.43), ("Yonghung", 127.25, 39.55),
                      ("Chongpyong", 127.45, 39.75), ("Tongchon", 127.98, 38.95), ("Kosan", 127.43, 38.98),
                      ("Hoeyang", 127.62, 38.70), ("Yangdok", 126.83, 39.22), ("Sinhung", 127.53, 40.18),
                      ("Hamju", 127.42, 39.90)]),
      sides={0: dict(region=(0.4, 0.52, 0.35, 0.62), anchor=(0.45, 0.48), sea_anchor=(0.7, 0.5)),
             1: dict(region=(0.42, 0.6, 0.04, 0.25), anchor=(0.48, 0.15), sea_anchor=(0.75, 0.12)),
             2: dict(region=(0.05, 0.4, 0.02, 0.14), anchor=(0.25, 0.08)),
             3: dict(region=(0.02, 0.45, 0.2, 0.98), capital_region=(0.03, 0.2, 0.45, 0.75),
                     extra=[((0.3, 0.58, 0.68, 0.98), {"P": 2})], anchor=(0.3, 0.55), sea_anchor=(0.62, 0.85))},
      neutral=[((0.15, 0.45, 0.15, 0.95), {"C": 6, "A": 1}), ((0.35, 0.6, 0.62, 0.98), {"P": 1})])
for ev in next(x for x in MISSIONS if x["id"] == "campaign_07")["events"]:
    if ev.get("force") and "at" in ev:
        ev["at"], ev["sea_at"] = (0.1, 0.3), (0.65, 0.92)
for ev in next(x for x in MISSIONS if x["id"] == "campaign_06")["events"]:
    if ev.get("force") and "at" in ev:
        ev["at"] = (0.1, 0.85)


# ------------------------------------------------------------------
# 8. AMBER COAST (new, between Iron Gate and Black Water) - a naval
#    battle in the Gulf of Gdansk: the Polish flotilla and a German
#    group against the Russian Baltic squadron out of Baltiysk.
# ------------------------------------------------------------------
mission(
    id="campaign_08", name="Amber Coast", size=(54, 36), seed=8803, theme="temperate", amphibious=True,
    geo=dict(lon=17.6, lat=55.3, km=3.9, river_rank=9,
             towns=[("Baltiysk", 19.91, 54.65), ("Hel", 18.80, 54.61), ("Wladyslawowo", 18.40, 54.79),
                    ("Puck", 18.41, 54.72), ("Leba", 17.56, 54.76), ("Elblag", 19.40, 54.16),
                    ("Zelenogradsk", 20.48, 54.96), ("Svetlogorsk", 20.15, 54.94), ("Krynica Morska", 19.45, 54.38),
                    ("Lebork", 17.75, 54.54), ("Wejherowo", 18.24, 54.61), ("Yantarny", 19.94, 54.87)]),
    description="Sink the Russian Baltic squadron before it shells the Polish ports, or take Kaliningrad.",
    objective="Defeat Russia within 20 turns: sink its squadron and army, or capture Kaliningrad. A German naval group fights beside you.",
    turn_limit=20, on_turn_limit="slot0_loses",
    sides=[
        dict(slot=0, nation="Poland", team=0, funds=1400, region=(0.08, 0.5, 0.5, 0.98), capital_region=(0.22, 0.4, 0.75, 0.95),
             props={"F": 1, "C": 3, "A": 1, "P": 2},
             roster=["Miecznik Frigate", "Miecznik Frigate", "Mi-14PL Haze (Poland)", "AW101 Merlin (Poland)", "F-16C Jastrzab",
                     "Homar-A", "K2PL", "Rosomak APC", "Polish Rifle Squad", "Polish Rifle Squad", "Poprad SHORAD", "Jelcz 662 Supply"],
             anchor=(0.3, 0.72), sea_anchor=(0.35, 0.5)),
        dict(slot=1, nation="Germany", team=0, funds=800, capital=False, region=(0.02, 0.16, 0.5, 0.8), props={"P": 1},
             roster=["F125 Frigate", "Sachsen-class Frigate", "K130 Braunschweig", "Type 212A Submarine", "NH90 Sea Lion"],
             anchor=(0.06, 0.62), sea_anchor=(0.12, 0.35)),
        dict(slot=2, nation="Russia", team=1, funds=1800, region=(0.66, 0.98, 0.32, 0.98), capital_region=(0.82, 0.97, 0.45, 0.7),
             props={"F": 1, "C": 2, "A": 1, "P": 2},
             roster=["Sovremenny", "Udaloy-class Destroyer", "Buyan-M Corvette", "Buyan-M Corvette", "Kilo-class Submarine",
                     "Kilo-class Submarine", "Ka-27PL Helix", "Su-24M Fencer", "S-400 Triumf", "Tornado-S",
                     "T-72B3M", "BMP-3", "Motor Rifle Squad", "Motor Rifle Squad"],
             anchor=(0.8, 0.62), sea_anchor=(0.62, 0.3)),
    ],
    neutral=[((0.35, 0.75, 0.6, 0.98), {"C": 3, "P": 1})],
    events=[
        radio(1, "Komandor Wiktor Sadowiec", "Polish Baltic flotilla", 0,
              "MERIDIAN says our landing ships are halfway to Kaliningrad. We do not have landing ships. The Russians believe it, and their squadron is coming for Gdynia. Meet it at sea."),
        radio(2, "Fregattenkapitan Annika Lohrmann", "German Baltic group", 1,
              "Lohrmann here, coming in from the west with a frigate group and a submarine. Keep their ships busy and my boat will find them."),
        radio(3, "Kapitan Gleb Orlovsky", "Russian Baltic squadron", 2,
              "All ships: the Polish landing force is in the gulf. Engage everything that moves."),
        radio(5, "Lt. Tomasz Brzask", "Polish liaison", 0,
              "Komandor, I have their picture and ours side by side. Both show fleets that are not there. Whoever paints these screens wants us to sink each other."),
        radio(6, "Signals intercept", "Russian Baltic squadron", 2,
              "...second division sortie from Baltiysk. Cruiser and submarine, best speed...",
              force=["Slava-class Cruiser", "Kilo-class Submarine"], sea_at=(0.75, 0.15)),
        radio(10, "Fregattenkapitan Annika Lohrmann", "German Baltic group", 1,
              "Torpedo away. That is one less hull in the gulf. Keep pushing, Komandor."),
        radio(15, "Komandor Wiktor Sadowiec", "Polish Baltic flotilla", 0,
              "Five turns left before they bring the bombers up. Finish it."),
    ],
)

# ------------------------------------------------------------------
# 9. COLD WATER (new, between Crossing the Tumen and Hexfall) - clear
#    the North Korean submarines and fast boats out of the approaches
#    to the relay coast before the landing.
# ------------------------------------------------------------------
mission(
    id="campaign_09", name="Cold Water", size=(54, 38), seed=9907, theme="temperate", amphibious=True,
    geo=dict(lon=127.5, lat=40.35, km=4.2, river_rank=10, hill=300, mountain=800, peak=1600,
             towns=[("Sinpo", 128.18, 40.03), ("Pukchong", 128.33, 40.20), ("Riwon", 128.65, 40.33),
                    ("Hongwon", 127.95, 40.03), ("Toejo", 127.70, 39.92), ("Hungnam", 127.62, 39.83)]),
    description="Sweep the North Korean navy from the relay coast so the landing fleet can get through.",
    objective="Defeat North Korea within 18 turns: sink its fleet and coastal forces, or capture the naval base at Sinpo. A US carrier group fights beside you.",
    turn_limit=18, on_turn_limit="slot0_loses",
    sides=[
        dict(slot=0, nation="Japan", team=0, funds=600, capital=False, region=(0.9, 0.98, 0.9, 0.98),
             roster=[{"unit": "Izumo-class Carrier", "cargo": ["F-35B (JMSDF)", "SH-60K"]},
                     "Maya-class Destroyer", "Kongo-class Destroyer", "Akizuki-class Destroyer", "Mogami-class Frigate",
                     "Mogami-class Frigate", "Taigei-class Submarine"],
             anchor=(0.7, 0.4), sea_anchor=(0.75, 0.45)),
        dict(slot=1, nation="USA", team=0, funds=400, capital=False, region=(0.9, 0.98, 0.9, 0.98),
             roster=[{"unit": "Nimitz-class Carrier", "cargo": ["F/A-18E Super Hornet", "F/A-18E Super Hornet", "MH-60R Seahawk"]},
                     "Ticonderoga Cruiser", "Arleigh Burke Flight III", "Virginia-class Submarine"],
             anchor=(0.8, 0.8), sea_anchor=(0.82, 0.82)),
        dict(slot=2, nation="North Korea", team=1, funds=1600, region=(0.02, 0.42, 0.02, 0.34), capital_region=(0.15, 0.35, 0.15, 0.32),
             props={"C": 2, "A": 1, "P": 2},
             roster=["Najin-class Frigate", "Najin-class Frigate", "Choe Hyon-class Destroyer", "Nampo-class Corvette",
                     "Nampo-class Corvette", "Nampo-class Corvette", "Sang-O Submarine", "Sang-O Submarine", "Sang-O Submarine",
                     "Romeo-class Submarine", "Romeo-class Submarine", "MiG-29 Fulcrum", "Su-25K", "KN-25 MLRS", "Pongae-5 SAM",
                     "KPA Rifle Squad", "KPA Rifle Squad"],
             anchor=(0.2, 0.18), sea_anchor=(0.3, 0.35)),
    ],
    neutral=[((0.02, 0.45, 0.02, 0.4), {"C": 2, "P": 1})],
    events=[
        radio(1, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
              "The landing fleet sails in a week. Until then this sea belongs to their submarines. We are going to change that. Helicopters up, sonar on, and nobody trusts a contact until it has been seen twice."),
        radio(1, "Capt. Marisol Vantreese", "USS Harbinger", 1,
              "Harbinger on station to the south-east with Hornets on deck. Point them at the coast batteries and we will keep the sky clear."),
        radio(3, "Signals intercept", "North Korean Coastal Command", 2,
              "All boats, sortie. The enemy fleet is landing at Hamhung. Repeat, the enemy is landing now."),
        radio(4, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
              "Nobody is landing anywhere. LANTERN is showing them our landing a week early, so they come out to fight. Good. Let them come."),
        radio(7, "Signals intercept", "North Korean Coastal Command", 2,
              "Reserve submarines, out of the pens. Fast boats to the north.",
              force=["Sang-O Submarine", "Romeo-class Submarine", "Nampo-class Corvette"], sea_at=(0.35, 0.3)),
        radio(12, "Capt. Marisol Vantreese", "USS Harbinger", 1,
              "Their pens at Sinpo are nearly empty. Six more turns and the approaches are ours."),
    ],
)


# ------------------------------------------------------------------
# CAMPAIGN TUNING (v0.6)
# ------------------------------------------------------------------
# Scale grows through the campaign: early missions are smaller and
# shorter, the finale is the biggest. Shrinking a real-geography map
# raises km per hex so the same ground stays in view. Every mission
# that asks the player to attack has a clock, and unit caps keep the
# computer from piling up an endless army.
#   id            size      unit cap  turns
#   01 Static     40 x 28   30        12 (hold)
#   02 Iron Gate  44 x 30   36        24
#   08 Amber      48 x 32   36        22
#   03 Black W.   48 x 36   40        24
#   04 White S.   42 x 30   36        22
#   05 Ghosts     44 x 40   40        14 (hold)
#   06 Tumen      46 x 32   40        22
#   09 Cold Water 48 x 34   30        18  (no production: reinforcements)
#   07 Hexfall    52 x 36   45        28

def rescale(mid, w, h):
    m = next(x for x in MISSIONS if x["id"] == mid)
    old_w = m["size"][0]
    m["size"] = (w, h)
    m["geo"]["km"] = round(m["geo"]["km"] * old_w / w, 2)


def funds(mid, slot, amount):
    patch(mid, sides={slot: dict(funds=amount)})


rescale("campaign_01", 40, 28)
patch("campaign_01", unit_cap=30)
funds("campaign_01", 2, 1500)

rescale("campaign_02", 44, 30)
patch("campaign_02", unit_cap=36, turn_limit=24, on_turn_limit="slot0_loses",
      objective="Capture the Russian headquarters within 24 turns, or destroy the Russian force.")
funds("campaign_02", 2, 1700)

rescale("campaign_08", 48, 32)
patch("campaign_08", unit_cap=36, turn_limit=22,
      objective="Defeat Russia within 22 turns: sink its squadron and army, or capture Kaliningrad. A German naval group fights beside you.")

rescale("campaign_03", 48, 36)
patch("campaign_03", unit_cap=40)
funds("campaign_03", 2, 1700)

rescale("campaign_04", 42, 30)
patch("campaign_04", unit_cap=36, turn_limit=22, on_turn_limit="slot0_loses",
      objective="Within 22 turns, capture the Russian headquarters or destroy Tumanov's brigade.")
funds("campaign_04", 2, 1500)

rescale("campaign_05", 44, 40)
patch("campaign_05", unit_cap=40)

rescale("campaign_06", 46, 32)
patch("campaign_06", unit_cap=40, turn_limit=22,
      objective="Defeat North Korea within 22 turns: take Rason headquarters or destroy its army.")
funds("campaign_06", 2, 1900)

rescale("campaign_09", 48, 34)
patch("campaign_09", unit_cap=30)
funds("campaign_09", 2, 900)
_cw = next(x for x in MISSIONS if x["id"] == "campaign_09")
_cw["events"] += [
    radio(5, "Cdr. Isamu Kurogane", "Escort Group Kestrel", 0,
          "Second escort division has caught up with us. Two more hulls on the line.",
          force=["Hatsuyuki-class Destroyer", "Mogami-class Frigate"], sea_at=(0.9, 0.5)),
    radio(9, "Capt. Marisol Vantreese", "USS Harbinger", 1,
          "A destroyer and a boat from the Seventh Fleet are joining. Use them.",
          force=["Arleigh Burke", "Virginia-class Submarine"], force_slot=1, sea_at=(0.9, 0.85)),
]
_cw["events"].sort(key=lambda e: e["turn"])

patch("campaign_07", unit_cap=50, turn_limit=28,
      objective="Destroy the LANTERN relay within 28 turns: capture the North Korean headquarters or defeat its forces.")
funds("campaign_07", 3, 1800)


# Clock reminders for the new and longer limits.
for _ev in next(x for x in MISSIONS if x["id"] == "campaign_08")["events"]:
    if _ev["turn"] == 15:
        _ev["turn"] = 17
next(x for x in MISSIONS if x["id"] == "campaign_02")["events"].append(
    radio(18, "Col. Maren Ashgrove", "Halberd Brigade", 0,
          "Corps says six more turns, then they pull us back to the start line. Get me that headquarters."))
next(x for x in MISSIONS if x["id"] == "campaign_04")["events"].append(
    radio(16, "Lt. Col. Owain Carrow", "Arctic Commando Group", 0,
          "The weather window closes in six turns. After that nothing flies and nothing moves. End it before then."))


# Cold Water: North Korea's base can only be taken from the sea, so the
# escort group brings a landing ship with a small landing party, and
# the coast has one port to build from instead of three yards.
_cw["sides"][0]["roster"].append({"unit": "Osumi-class Landing Ship",
                                  "cargo": ["JGSDF Rifle Squad", "JGSDF Rifle Squad", "Special Forces Group"]})
patch("campaign_09", sides={2: dict(props={"C": 2, "P": 1})}, neutral=[((0.02, 0.45, 0.02, 0.4), {"C": 1})],
      objective="Defeat North Korea within 18 turns: sink its fleet and coastal forces, or land your troops and capture the naval base at Sinpo. A US carrier group fights beside you.")

# Hexfall: a slightly smaller North Korean war chest.
patch("campaign_07", unit_cap=45)
funds("campaign_07", 3, 1700)
for _ev in next(x for x in MISSIONS if x["id"] == "campaign_07")["events"]:
    if _ev["turn"] == 20 and _ev["speaker"].startswith("Gen."):
        _ev["turn"] = 22

# White Silence: Tumanov starts leaner and has no airfield; the
# Alliance side brings more money.
funds("campaign_04", 2, 1300)
funds("campaign_04", 0, 1800)
funds("campaign_04", 1, 1200)
patch("campaign_04", sides={2: dict(props={"F": 2, "C": 3})})
_ws = next(x for x in MISSIONS if x["id"] == "campaign_04")["sides"][2]["roster"]
_ws.remove("T-80")
_ws.remove("BM-30 Smerch")

# ------------------------------------------------------------------
# REAL-PLACE SKIRMISH MAPS (not part of the campaign)
# ------------------------------------------------------------------
SKIRMISH = []
_ROSTER = ["infantry", "infantry", "armor", "ifv", "artillery", "air_defense", "rotary", "naval", "naval", "naval"]

SKIRMISH.append(dict(
    id="strait_of_hormuz", name="Strait of Hormuz", size=(54, 40), seed=1201, theme="desert", amphibious=True,
    geo=dict(lon=54.8, lat=27.35, km=4.5, river_rank=10, hill=250, mountain=700, peak=1600,
             towns=[("Qeshm", 56.27, 26.95), ("Khasab", 56.25, 26.18), ("Bandar Lengeh", 54.88, 26.56),
                    ("Minab", 57.08, 27.15), ("Bukha", 56.15, 26.14), ("Hormuz", 56.46, 27.06), ("Kish", 53.98, 26.53),
                    ("Dibba", 56.27, 25.62), ("Kumzar", 56.35, 26.33), ("Larak", 56.36, 26.86)]),
    description="Real geography, about 4 km a hex: Iran's coast and islands face the Musandam peninsula across the busiest strait on Earth. A war of ships, missiles and aircraft.",
    objective="Capture the enemy capital or destroy all enemy units.",
    sides=[
        dict(slot=0, nation="USA", team=0, funds=2200, region=(0.5, 0.7, 0.68, 0.98), capital_region=(0.54, 0.66, 0.82, 0.97),
             props={"F": 1, "A": 1, "P": 2}, roster=_ROSTER, anchor=(0.58, 0.8), sea_anchor=(0.45, 0.75)),
        dict(slot=1, nation="Iran", team=1, funds=2200, region=(0.02, 0.98, 0.02, 0.3), capital_region=(0.55, 0.72, 0.02, 0.15),
             props={"F": 2, "A": 1, "P": 2}, roster=_ROSTER, anchor=(0.62, 0.15), sea_anchor=(0.62, 0.3)),
    ],
    neutral=[((0.15, 0.6, 0.2, 0.5), {"C": 3, "P": 1}), ((0.8, 0.98, 0.2, 0.95), {"C": 3, "P": 1}), ((0.0, 0.5, 0.0, 0.3), {"C": 2})],
    events=[],
))

SKIRMISH.append(dict(
    id="english_channel", name="English Channel", size=(54, 38), seed=1303, theme="temperate", amphibious=True,
    geo=dict(lon=0.0, lat=51.5, km=4.2, river_rank=9,
             towns=[("Folkestone", 1.18, 51.08), ("Canterbury", 1.08, 51.28), ("Ashford", 0.87, 51.15),
                    ("Hastings", 0.57, 50.86), ("Boulogne", 1.61, 50.73), ("Dunkirk", 2.38, 51.03),
                    ("Saint-Omer", 2.25, 50.75), ("Montreuil", 1.76, 50.46), ("Ramsgate", 1.42, 51.33),
                    ("Maidstone", 0.52, 51.27), ("Eastbourne", 0.28, 50.77), ("Abbeville", 1.83, 50.11)]),
    description="Real geography, about 4 km a hex: Kent and the Pas-de-Calais, thirty kilometres of water apart. Ports, ships and aircraft decide who crosses.",
    objective="Capture the enemy capital or destroy all enemy units.",
    sides=[
        dict(slot=0, nation="UK", team=0, funds=2200, region=(0.02, 0.5, 0.02, 0.45), capital_region=(0.1, 0.4, 0.05, 0.3),
             props={"F": 2, "A": 1, "P": 2}, roster=_ROSTER, anchor=(0.3, 0.25), sea_anchor=(0.45, 0.35)),
        dict(slot=1, nation="France", team=1, funds=2200, region=(0.5, 0.98, 0.45, 0.98), capital_region=(0.65, 0.95, 0.6, 0.95),
             props={"F": 2, "A": 1, "P": 2}, roster=_ROSTER, anchor=(0.7, 0.65), sea_anchor=(0.5, 0.6)),
    ],
    neutral=[((0.02, 0.6, 0.02, 0.5), {"C": 3}), ((0.5, 0.98, 0.4, 0.98), {"C": 3})],
    events=[],
))


def main():
    total = 0
    for m in MISSIONS:
        data, problems = build_mission(m)
        total += len(problems)
        counts = {}
        for s in data["slots"]:
            counts[s["default_nation"]] = 0
        for u in data["units"]:
            counts[data["slots"][u["slot"]]["default_nation"]] += 1
        print(m["id"], m["size"], "props", len(data["properties"]), "units", counts,
              "events", len(data["events"]), problems)
        with open(os.path.join(OUT, m["id"] + ".json"), "w") as f:
            json.dump(data, f, indent=1)
    for m in SKIRMISH:
        data, problems = build_mission(m)
        total += len(problems)
        data.pop("campaign_only", None)
        data.pop("events", None)
        print(m["id"], m["size"], "props", len(data["properties"]), "units", len(data["units"]), problems)
        with open(os.path.join(OUT, m["id"] + ".json"), "w") as f:
            json.dump(data, f, indent=1)
    print(len(MISSIONS), "missions and", len(SKIRMISH), "real-place skirmish maps written,", total, "problems")
    sys.exit(1 if total else 0)


if __name__ == "__main__":
    main()
