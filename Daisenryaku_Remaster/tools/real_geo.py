#!/usr/bin/env python3
"""Real-world terrain for hex maps.

Turns a box of longitude/latitude into a hex grid of terrain letters
(the same letters as the scenario files), using:
  * Natural Earth 1:10m land, lakes, rivers and populated places
    (public domain, naturalearthdata.com, read from the
    nvkelso/natural-earth-vector repository on GitHub), and
  * AWS Terrain Tiles (open elevation data, "terrarium" PNG tiles on
    s3.amazonaws.com) for hills, mountains and sea depth.
Forest, groves and wetland are not in those sources; they are grown
with the same noise as the made-up maps so the land is not bare.

Downloads are cached in ~/.cache/hexfall_geo, so the first run needs the
internet and later runs do not. Needs: pip install shapely pillow

Scale: `km` is the width of one hex. Rows are 0.866 hexes apart
(pointy-top hexes, odd rows shifted right, like the game).
"""
import io, json, math, os, urllib.request

CACHE = os.path.expanduser("~/.cache/hexfall_geo")
NE = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/%s.geojson"
TILES = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/%d/%d/%d.png"

_layers = {}


def fetch(url, name):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        with urllib.request.urlopen(url, timeout=120) as r:
            data = r.read()
        with open(path, "wb") as f:
            f.write(data)
    return path


def layer(name):
    if name not in _layers:
        from shapely.geometry import shape
        path = fetch(NE % name, name + ".geojson")
        feats = json.load(open(path, encoding="utf-8"))["features"]
        _layers[name] = [(f["properties"], shape(f["geometry"])) for f in feats if f.get("geometry")]
    return _layers[name]


# ------------------------------------------------------------------
# Elevation (metres, negative = sea depth)
# ------------------------------------------------------------------

class Elevation:
    def __init__(self, zoom=8):
        self.z = zoom
        self.tiles = {}

    def tile(self, tx, ty):
        key = (tx, ty)
        if key not in self.tiles:
            from PIL import Image
            path = fetch(TILES % (self.z, tx, ty), "t%d_%d_%d.png" % (self.z, tx, ty))
            self.tiles[key] = Image.open(path).convert("RGB").load()
        return self.tiles[key]

    def at(self, lon, lat):
        n = 2 ** self.z
        x = (lon + 180.0) / 360.0 * n
        lat_r = math.radians(max(-85.0, min(85.0, lat)))
        y = (1.0 - math.asinh(math.tan(lat_r)) / math.pi) / 2.0 * n
        tx, ty = int(x), int(y)
        px = min(255, int((x - tx) * 256))
        py = min(255, int((y - ty) * 256))
        r, g, b = self.tile(tx % n, ty)[px, py]
        return r * 256 + g + b / 256.0 - 32768


# ------------------------------------------------------------------
# Projection: hex cell <-> lon/lat
# ------------------------------------------------------------------

class Projection:
    """West edge lon0, north edge lat0, `km` per hex."""

    def __init__(self, lon0, lat0, km, size):
        self.lon0, self.lat0, self.km = lon0, lat0, km
        self.W, self.H = size
        self.k_lat = 111.2
        mid_lat = lat0 - (self.H * 0.866 * km / 2) / self.k_lat
        self.k_lon = 111.2 * math.cos(math.radians(mid_lat))

    def lonlat(self, x, y):
        """Centre of a cell (fractions allowed)."""
        px = (x + (0.5 if int(round(y)) % 2 else 0.0)) * self.km
        py = y * 0.866 * self.km
        return self.lon0 + px / self.k_lon, self.lat0 - py / self.k_lat

    def cell(self, lon, lat):
        y = round((self.lat0 - lat) * self.k_lat / (0.866 * self.km))
        x = round((lon - self.lon0) * self.k_lon / self.km - (0.5 if y % 2 else 0.0))
        return int(x), int(y)

    def bounds(self):
        lon1, lat1 = self.lonlat(self.W + 1, self.H + 1)
        return (self.lon0 - 0.1, lat1 - 0.1, lon1 + 0.1, self.lat0 + 0.1)

    def summary(self):
        lon1, lat1 = self.lonlat(self.W - 1, self.H - 1)
        return "%.2fE..%.2fE, %.2fN..%.2fN, %d x %d km" % (
            self.lon0, lon1, lat1, self.lat0, self.W * self.km, self.H * 0.866 * self.km)


# ------------------------------------------------------------------
# Sampling
# ------------------------------------------------------------------

OFFSETS = [(0, 0), (-0.3, 0), (0.3, 0), (-0.15, -0.3), (0.15, -0.3), (-0.15, 0.3), (0.15, 0.3)]


def sample(proj, elev=None):
    """Per cell: land share, lake share, mean and max height, list of
    heights. Returns a dict keyed by (x, y)."""
    from shapely.geometry import box, Point
    from shapely.prepared import prep
    from shapely.ops import unary_union
    b = box(*proj.bounds())
    land = [g.intersection(b) for _, g in layer("ne_10m_land") + layer("ne_10m_minor_islands") if g.intersects(b)]
    land = prep(unary_union(land)) if land else None
    lakes = [g.intersection(b) for _, g in layer("ne_10m_lakes") if g.intersects(b)]
    lakes = prep(unary_union(lakes)) if lakes else None
    elev = elev or Elevation()
    out = {}
    for y in range(proj.H):
        for x in range(proj.W):
            ls, lk, hs = 0, 0, []
            for dx, dy in OFFSETS:
                lon, lat = proj.lonlat(x + dx, y + dy)
                p = Point(lon, lat)
                on_land = land is not None and land.contains(p)
                if on_land:
                    ls += 1
                    if lakes is not None and lakes.contains(p):
                        lk += 1
                hs.append(elev.at(lon, lat))
            n = float(len(OFFSETS))
            out[(x, y)] = dict(land=ls / n, lake=lk / n, mean=sum(hs) / n, high=max(hs), low=min(hs))
    return out


def river_cells(proj, max_rank=8, names=None):
    """Cells crossed by Natural Earth river centre lines (bigger rivers
    have a lower scalerank). `names` limits it to the named rivers."""
    from shapely.geometry import box
    b = box(*proj.bounds())
    cells = []
    for props, g in layer("ne_10m_rivers_lake_centerlines"):
        if props.get("featurecla", "").startswith("Lake"):
            continue
        if int(props.get("scalerank", 99)) > max_rank:
            continue
        if names and props.get("name") not in names:
            continue
        if not g.intersects(b):
            continue
        g = g.intersection(b)
        lines = list(g.geoms) if hasattr(g, "geoms") else [g]
        for line in lines:
            if line.is_empty or not hasattr(line, "coords"):
                continue
            pts = list(line.coords)
            path = []
            for (a, c), (d, e) in zip(pts, pts[1:]):
                steps = max(1, int(abs(d - a) * proj.k_lon / proj.km * 4 + abs(e - c) * proj.k_lat / proj.km * 4))
                for i in range(steps + 1):
                    t = i / steps
                    cell = proj.cell(a + (d - a) * t, c + (e - c) * t)
                    if 0 <= cell[0] < proj.W and 0 <= cell[1] < proj.H and (not path or path[-1] != cell):
                        path.append(cell)
            cells.append(path)
    return cells


def places(proj, min_pop=0, limit=40):
    """Towns and cities inside the map, biggest first: (name, cell, pop)."""
    out = []
    lon_a, lat_a, lon_b, lat_b = proj.bounds()
    for props, g in layer("ne_10m_populated_places_simple"):
        lon, lat = g.x, g.y
        if not (lon_a < lon < lon_b and lat_a < lat < lat_b):
            continue
        c = proj.cell(lon, lat)
        if not (1 <= c[0] < proj.W - 1 and 1 <= c[1] < proj.H - 1):
            continue
        pop = int(props.get("pop_max") or 0)
        if pop < min_pop:
            continue
        out.append((props.get("name"), c, pop))
    out.sort(key=lambda p: -p[2])
    return out[:limit]
