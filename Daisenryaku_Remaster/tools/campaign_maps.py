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
    gen = CampaignMap(dict(size=m["size"], players=2, seed=m["seed"], theme=m["theme"], scale=m.get("scale", 0.12)))
    gen.terrain()
    if m.get("sea"):
        gen.sea_edges(m["sea"])
    for r in m.get("sea_boxes", []):
        gen.sea_box(r)
    for r in m.get("land_boxes", []):
        gen.land_box(r)
    gen.lakes(m.get("lakes", 0), m.get("lake_size", (3, 7)))
    for rx in m.get("rivers", []):
        gen.river(gen.fx(rx), m.get("wiggle", 0.35))
    gen.shore()

    problems = []
    props = []
    spots = []
    anchors = {}
    for s in m["sides"]:
        own = []
        if s.get("capital", True):
            cap = gen.find_in(s.get("capital_region", s["region"]), 5, spots)
            if not cap:
                problems.append("%s: no capital spot" % s["nation"])
                continue
            gen.place(*cap, "K"); own.append(cap); spots.append(cap)
        for ch, n in s.get("props", {}).items():
            for _ in range(n):
                p = gen.find_in(s["region"], 5, spots, coastal=(ch == "P"))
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
                p = gen.find_in(r, 5, spots, coastal=(ch == "P"))
                if p:
                    gen.place(*p, ch); neutral.append(p); spots.append(p)
    # Roads: each side's first property to its nearest neutral towns.
    for s in m["sides"]:
        if s.get("_own") and neutral:
            first = s["_own"][0]
            gen.roads([first] + sorted(neutral, key=lambda p: dist(p, first))[:2])
    for a, b in m.get("road_links", []):
        gen.roads([(gen.fx(a[0]), gen.fy(a[1])), (gen.fx(b[0]), gen.fy(b[1]))])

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
                     "Polish Rifle Squad", "GROM Operators", "AHS Krab", "Poprad SHORAD", "Jelcz 662 Supply", "Mi-24W Hind"],
             anchor=(0.26, 0.5)),
        dict(slot=1, nation="USA", team=0, funds=600, capital=False, region=(0.02, 0.16, 0.82, 0.98), props={"A": 1, "F": 1},
             roster=["OH-58D Kiowa Warrior"]),
        dict(slot=2, nation="Belarus", team=1, funds=1700, region=(0.68, 0.98, 0.05, 0.7), capital_region=(0.86, 0.97, 0.2, 0.5),
             props={"F": 2, "C": 3, "A": 1},
             roster=["T-72B3", "T-72B3", "T-72BM", "BTR-82A", "BTR-82A", "Cayman Armored Car", "Belarusian Rifle Squad",
                     "Belarusian Rifle Squad", "38th Air Assault Brigade", "Polonez MLRS", "2S5 Giatsint", "Tor-M2",
                     "MAZ-6317 Supply", "Mi-35M"],
             anchor=(0.7, 0.4)),
        dict(slot=3, nation="Russia", team=1, funds=300, capital=False, region=(0.8, 0.98, 0.78, 0.97), props={"F": 1},
             roster=["BRDM-2"]),
    ],
    neutral=[((0.33, 0.67, 0.05, 0.95), {"C": 7, "F": 1})],
    events=[
        radio(1, "Maj. Anna Wrobel", "15th Mechanised Brigade", 0,
              "All callsigns, this is Wrobel. MERIDIAN shows three battalions on the lake roads. Make every crossing cost them. The Americans are four hours out."),
        radio(2, "Lt. Marek Zielinski", "Recon platoon", 0,
              "Major, my patrol counts eleven tanks on the north road. MERIDIAN says forty. Either they are very good at hiding, or the satellite is lying."),
        radio(4, "Capt. James Okafor", "1st Armored Division", 1,
              "Polish brigade, Okafor here. Lead company is crossing the airfield now. Point us at something.",
              force=["M1A2 SEPv3", "M1A2 SEPv3", "M2 Bradley", "US Army Rifle Squad", "AH-64 Apache"], force_slot=1),
        radio(5, "Signals intercept", "Russian Western Military District", 3,
              "...MERIDIAN confirms Polish armour massing for a counterstroke. Committing the 4th Guards. Repeat, committing the 4th Guards...",
              force=["T-90M Proryv", "T-72B3M", "BMP-3", "BMP-3", "Motor Rifle Squad", "2S19 Msta", "Ka-52 Alligator"], force_slot=3),
        radio(6, "Lt. Marek Zielinski", "Recon platoon", 0,
              "There is no Polish counterstroke. We do not have the tanks for one. Somebody is feeding Moscow the same ghosts they are feeding us."),
        radio(9, "Maj. Anna Wrobel", "15th Mechanised Brigade", 0,
              "Three more turns. Keep the headquarters and keep the Americans fed. Nobody falls back past the lakes."),
        radio(12, "Capt. James Okafor", "1st Armored Division", 1,
              "The rest of the division is on the road behind us. You held the door open, Major. We will take it from here."),
    ],
)

# ------------------------------------------------------------------
# 2. IRON GATE - the Americans push east across a river line with a
#    German brigade on the southern flank.
# ------------------------------------------------------------------
mission(
    id="campaign_02", name="Iron Gate", size=(52, 34), seed=2203, theme="temperate", lakes=3, rivers=[0.5], wiggle=0.4,
    description="Force the river line and take the Russian headquarters, with the Bundeswehr on your flank.",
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
        radio(1, "Col. Ruth Halvorsen", "2nd Brigade Combat Team", 0,
              "The bridges are the whole war today. Take them intact if you can, build your own if you cannot. Their headquarters sits behind the river; it is the only thing that matters."),
        radio(2, "Oberstleutnant Felix Brandt", "Panzerbrigade 21", 1,
              "Brandt here. We will hold the south crossings and push when you push. Do not leave us alone on that bank, Colonel."),
        radio(4, "Lt. Marek Zielinski", "Polish liaison", 0,
              "Colonel, the Russians are reacting to an attack we never made. Their reserve just swung north to meet a phantom armoured corps."),
        radio(6, "Signals intercept", "Russian 1st Guards Tank Army", 2,
              "...reserve released. Armata company to the river. LANTERN reports the bridges will fall at noon...",
              force=["T-14 Armata", "T-90M Proryv", "BMP-3", "Ka-52 Alligator"], at=(0.95, 0.2)),
        radio(7, "Col. Ruth Halvorsen", "2nd Brigade Combat Team", 0,
              "LANTERN. That is the second time we have heard that word. Find me a prisoner who knows what it means."),
        radio(10, "Oberstleutnant Felix Brandt", "Panzerbrigade 21", 1,
              "We are across in the south. If you want their headquarters, now is the hour."),
    ],
)

# ------------------------------------------------------------------
# 3. BLACK WATER - Ukraine's drone boats and a Royal Navy group break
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
                     "SSO Special Ops Team", "HIMARS (ZSU)", "2S22 Bohdana", "Buk-M1", "KrAZ-6322 Supply", "Mi-24P",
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
        radio(1, "Kapitan Oksana Hrytsenko", "Unmanned Systems Forces", 0,
              "The fleet thinks the sea is theirs. My boats cost less than one of their anchors. Line them up, pick a hull, and do not miss."),
        radio(1, "Cdr. Imogen Hale", "HMS Dauntless", 1,
              "Royal Navy group on station to the south-west. Astute is already under. If you find their submarine, we will finish it."),
        radio(3, "Kapitan Oksana Hrytsenko", "Unmanned Systems Forces", 0,
              "Their Kilo is somewhere off the cape. Surface ships cannot see it. Get a sonar helicopter or a frigate close and it will show itself."),
        radio(6, "Signals intercept", "Black Sea Fleet", 2,
              "...LANTERN warns of a British carrier. Deploying second division to intercept...",
              force=["Slava-class Cruiser", "Buyan-M Corvette", "Kilo-class Submarine"], sea_at=(0.9, 0.95)),
        radio(7, "Cdr. Imogen Hale", "HMS Dauntless", 1,
              "There is no British carrier in the Black Sea. Whoever LANTERN is, they want the Russians chasing shadows and us under their guns."),
        radio(12, "Kapitan Oksana Hrytsenko", "Unmanned Systems Forces", 0,
              "New boats are out of the workshop. Spend them well.",
              force=["Magura V5 Sea Drone", "Magura V5 Sea Drone"], sea_at=(0.3, 0.8), funds=[[0, 400]]),
        radio(18, "Cdr. Imogen Hale", "HMS Dauntless", 1,
              "Six turns left on the clock before the fleet gets reinforcements through the strait. Finish it."),
    ],
)

# ------------------------------------------------------------------
# 4. WHITE SILENCE - the British and French hold a frozen valley in
#    the fog; Sokolov's paratroopers drop behind the line on turn 4.
# ------------------------------------------------------------------
mission(
    id="campaign_04", name="White Silence", size=(48, 34), seed=4409, theme="snow", lakes=4, rivers=[0.42],
    description="In the fog of the high north, break Polkovnik Sokolov's brigade before it breaks you.",
    objective="Capture the Russian headquarters, or destroy Sokolov's brigade.",
    sides=[
        dict(slot=0, nation="UK", team=0, funds=1500, region=(0.02, 0.32, 0.05, 0.62), capital_region=(0.03, 0.14, 0.2, 0.45),
             props={"F": 2, "C": 2, "A": 1},
             roster=["Challenger 3", "Challenger 2", "Warrior IFV", "Ajax", "British Infantry Section", "British Infantry Section",
                     "SAS Patrol", "AS90", "M270A2 MLRS", "Sky Sabre", "MAN SV Supply", "Apache AH1", "Merlin HC4"],
             anchor=(0.28, 0.35)),
        dict(slot=1, nation="France", team=0, funds=900, capital=False, region=(0.04, 0.34, 0.7, 0.97), props={"F": 1, "C": 1},
             roster=["Leclerc XLR", "VBCI", "Chasseurs Squad", "Chasseurs Squad", "Legion Etrangere Section", "CAESAR", "Tigre HAD"],
             anchor=(0.3, 0.8)),
        dict(slot=2, nation="Russia", team=1, funds=1900, region=(0.6, 0.98, 0.05, 0.95), capital_region=(0.86, 0.97, 0.35, 0.65),
             props={"F": 2, "C": 3, "A": 1},
             roster=["T-80", "T-80", "T-72B3M", "BMP-3", "BMP-3", "BTR-90", "Motor Rifle Squad", "Motor Rifle Squad",
                     "VDV Paratroopers", "BM-30 Smerch", "2S19 Msta", "2K22 Tunguska", "KamAZ-5350 Supply", "Mi-28", "Ka-226 Recon"],
             anchor=(0.66, 0.5)),
    ],
    neutral=[((0.33, 0.66, 0.05, 0.95), {"C": 6, "F": 1, "A": 1})],
    events=[
        radio(1, "Lt. Col. Rhys Pennant", "Royal Marines", 0,
              "Visibility under a kilometre and falling. You will not see Sokolov's tanks until they are on top of you, so put scouts out front and keep the guns fed."),
        radio(2, "Commandant Elise Marchetti", "27e Brigade d'Infanterie de Montagne", 1,
              "Chasseurs are in the southern valley. Mountains are our home ground. We will hold the left."),
        radio(4, "Signals intercept", "Polkovnik Arkady Sokolov", 2,
              "...Sokolov to all units. The drop is away. Their headquarters is lightly held; MERIDIAN shows nothing but trucks...",
              force=[{"unit": "Mi-8AMTSh Terminator", "cargo": ["VDV Paratroopers", "VDV Paratroopers"]}, "VDV Paratroopers", "VDV Paratroopers"],
              at=(0.2, 0.15)),
        radio(4, "Lt. Col. Rhys Pennant", "Royal Marines", 0,
              "Paratroopers behind us, north of the headquarters. Turn something round, now."),
        radio(8, "Commandant Elise Marchetti", "27e Brigade d'Infanterie de Montagne", 1,
              "We took a Russian signaller. He says Sokolov stopped trusting his own satellite pictures a week ago. He has been fighting with his eyes, like us."),
        radio(12, "Lt. Col. Rhys Pennant", "Royal Marines", 0,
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
                     {"unit": "Shandong", "cargo": ["J-15 Flying Shark", "J-15 Flying Shark", "Z-18F"]},
                     "Type 055 Cruiser", "Type 052D Destroyer", "Type 054A Frigate", "Type 039A Yuan Submarine", "Type 093 Shang Submarine"],
             anchor=(0.8, 0.5), sea_anchor=(0.66, 0.5)),
    ],
    neutral=[((0.32, 0.72, 0.08, 0.92), {"C": 7, "A": 1, "P": 3})],
    events=[
        radio(1, "Cdr. Haruto Sato", "JMSDF Escort Flotilla 2", 0,
              "Fog over the whole chain. Every contact could be a ghost. Trust sonar and your own pilots, not the screen."),
        radio(1, "Capt. Dana Reyes", "USS Gerald R. Ford", 1,
              "Ford is on station to the south. I have Hornets and a Lightning on deck and a Seahawk for their submarines. Tell me where you need them."),
        radio(3, "Senior Col. Liang Wei", "PLA Navy, East Sea Fleet", 2,
              "This is the PLA Navy. Japanese forces have fired on our survey ships. We are entering the islands to protect our citizens.",
              ),
        radio(4, "Cdr. Haruto Sato", "JMSDF Escort Flotilla 2", 0,
              "There were no survey ships. Our destroyers were in port. Someone showed Beijing an attack that never happened."),
        radio(8, "Senior Col. Liang Wei", "PLA Navy, East Sea Fleet", 2,
              "Second landing group, go.",
              force=[{"unit": "Z-8G", "cargo": ["PLA Marines", "PLA Marines"]}, "Type 15 Light Tank", "PLA Marines",
                     "Type 056A Corvette", "Type 054A Frigate"], at=(0.85, 0.2), sea_at=(0.7, 0.15)),
        radio(9, "Capt. Dana Reyes", "USS Gerald R. Ford", 1,
              "We pulled a fragment off a downed J-16's datalink. MERIDIAN traffic, re-signed by a relay that is not one of ours or theirs. It calls itself LANTERN."),
        radio(12, "Senior Col. Liang Wei", "PLA Navy, East Sea Fleet", 2,
              "Japanese commander. My radar shows your fleet in two places at once. Is yours lying too?"),
        radio(14, "Cdr. Haruto Sato", "JMSDF Escort Flotilla 2", 0,
              "Liang is pulling back. He asked for a direct line. For the first time in this war, somebody wants to talk."),
    ],
)

# ------------------------------------------------------------------
# 6. CROSSING THE TUMEN - Sokolov, now the player, crosses into North
#    Korea to reach the LANTERN relay, with a Chinese army to the north.
# ------------------------------------------------------------------
mission(
    id="campaign_06", name="Crossing the Tumen", size=(50, 36), seed=6607, theme="mountains", lakes=2, rivers=[0.26], wiggle=0.3,
    description="Polkovnik Sokolov crosses the Tumen to find where the lies are coming from.",
    objective="Defeat North Korea within 20 turns: take Pyongsong headquarters or destroy its army.",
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
        radio(1, "Polkovnik Arkady Sokolov", "155th Guards Brigade", 0,
              "Moscow calls this a punitive expedition. I call it a search. The Chinese found the same relay codes we did, and they all lead across this river."),
        radio(2, "Senior Col. Liang Wei", "PLA Northern Theatre", 1,
              "Polkovnik. Last month we were told you were massing to cross into Manchuria. Now we cross together. The mountains are yours; the northern road is ours."),
        radio(5, "Signals intercept", "LANTERN", 2,
              "...ALL MERIDIAN NODES: RUSSIAN AND CHINESE FORCES HAVE BEGUN A NUCLEAR ALERT. RECOMMEND IMMEDIATE...",
              ),
        radio(5, "Polkovnik Arkady Sokolov", "155th Guards Brigade", 0,
              "There is no alert. It wants us to panic. We do not panic. Keep moving."),
        radio(9, "Signals intercept", "KPA General Staff", 2,
              "Reserve corps released to the river.",
              force=["Chonma-20", "Pokpung-ho", "KPA Storm Corps", "KPA Rifle Squad", "Koksan M1989", "Mi-24D Hind"], at=(0.95, 0.3)),
        radio(13, "Senior Col. Liang Wei", "PLA Northern Theatre", 1,
              "Our engineers found the relay site. It is not here. The signal is passed through Pyongsong to somewhere on the coast."),
        radio(17, "Polkovnik Arkady Sokolov", "155th Guards Brigade", 0,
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
        radio(1, "Gen. Marcus Hale-Whitaker", "Joint Task Force HEXFALL", 0,
              "Every radar on Earth has been lied to for four months. Today we turn them all off and go and look. Marines ashore, carriers in support, and nobody fires on a flag they cannot see with their own eyes."),
        radio(1, "Capt. Kenji Arai", "JS Izumo", 1,
              "Izumo group in position to the north-west. Our submarine will hunt theirs. We follow your lead, General."),
        radio(2, "Polkovnik Arkady Sokolov", "155th Guards Brigade", 2,
              "Sokolov here, coming over the northern hills. Strange war. Tell your pilots my tanks are the ones pointed at the enemy."),
        radio(3, "Maj. Anna Wrobel", "NATO liaison", 0,
              "The relay is under the headquarters at the far end of the coast. Take the headquarters and LANTERN goes dark."),
        radio(6, "Signals intercept", "LANTERN", 3,
              "...ALL NODES: AMERICAN FORCES HAVE TURNED ON THEIR RUSSIAN ALLIES. RUSSIAN UNITS, ENGAGE...",
              ),
        radio(6, "Polkovnik Arkady Sokolov", "155th Guards Brigade", 2,
              "My screens say you are shooting at me. My eyes say you are not. I believe my eyes."),
        radio(10, "Signals intercept", "KPA Coastal Command", 3,
              "Coastal reserve to the beaches. Submarines, sortie.",
              force=["Pokpung-ho", "KPA Storm Corps", "KPA Rifle Squad", "Koksan M1989", "Sang-O Submarine", "Nampo-class Corvette"],
              at=(0.9, 0.3), sea_at=(0.3, 0.92)),
        radio(14, "Senior Col. Liang Wei", "PLA Navy (observer)", 1,
              "This is Liang. My ships are standing off, as agreed. Good hunting. I want to see the face of the thing that nearly started our war."),
        radio(20, "Gen. Marcus Hale-Whitaker", "Joint Task Force HEXFALL", 0,
              "Six turns. Everything we have goes at the headquarters now."),
    ],
)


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
    print(len(MISSIONS), "missions written,", total, "problems")
    sys.exit(1 if total else 0)


if __name__ == "__main__":
    main()
