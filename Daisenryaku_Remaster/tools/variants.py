#!/usr/bin/env python3
"""Older and newer variants of existing units, for the era filter
(F-15C -> F-15E -> F-15EX, M1 -> M1A1 -> M1A2 and so on).

Each variant copies its base unit, gets its own in-service year and has
its attack, defense and cost scaled by how many years separate it from the
base: older variants are weaker and cheaper, newer ones stronger and dearer.
`drop` removes the last extra weapons (systems the older variant lacked).
`look` holds tweaks to the base unit's 3D look, applied by looks.py.
Safe to run again. Run from the tools folder, then run looks.py.
"""
import copy, json, os

PATH = os.path.join(os.path.dirname(__file__), "..", "Data", "units.json")

# name, base unit, year, extra fields
VARIANTS = [
    # ---- USA ----
    ("F-15C Eagle", "F-15E Strike Eagle", 1979, dict(cls="air superiority fighter", drop=2, look=dict(seats=1, stores=2, palette="air_us"))),
    ("F-15EX Eagle II", "F-15E Strike Eagle", 2024, dict(look=dict(stores=5, L=0.62))),
    ("F-16 Block 70 Viper", "F-16 Fighting Falcon", 2023, dict(look=dict(stores=3, L=0.47))),
    ("F/A-18C Hornet", "F/A-18E Super Hornet", 1987, dict(drop=1, look=dict(L=0.52, span=0.37, stores=3))),
    ("M1 Abrams", "M1A2 Abrams", 1980, dict(drop=1, look=dict(gun=dict(len=0.27, r=0.010), turret=dict(rws=False)))),
    ("M1A1 Abrams", "M1A2 Abrams", 1985, dict(drop=1, look=dict(turret=dict(rws=False)))),
    ("M60A1 Patton", "M60A3 Patton", 1962, dict(drop=1, look=dict(H=0.105, turret=dict(h=0.08)))),
    ("M2A4 Bradley", "M2 Bradley", 2022, dict(look=dict(turret=dict(antennas=3), skirt=True))),
    ("M109A2 Howitzer", "M109 Paladin", 1979, dict(look=dict(gun=dict(len=0.3)))),
    ("AH-64E Apache Guardian", "AH-64 Apache", 2012, dict(look=dict(mast_radar=True))),
    ("AH-1W SuperCobra", "AH-1Z Viper", 1986, dict(drop=1, look=dict(blades=2))),
    ("UH-1H Iroquois", "UH-60M Black Hawk", 1967, dict(cls="utility helicopter", look=dict(blades=2, L=0.4))),
    # ---- Russia ----
    ("T-72B", "T-72B3M", 1985, dict(drop=1, look=dict(skirt=False))),
    ("T-90A", "T-90M Proryv", 2004, dict(look=dict(slat=False))),
    ("T-80BV", "T-80", 1985, dict(look=dict(skirt=False))),
    ("T-80BVM", "T-80", 2018, dict(look=dict(slat=True, turret=dict(rws=True)))),
    ("2S3 Akatsiya", "2S19 Msta", 1971, dict(look=dict(gun=dict(len=0.3)))),
    ("S-300PMU2", "S-400 Triumf", 2001, dict(look=dict(launcher=dict(elev=30)))),
    ("Su-27SM3", "Su-27", 2011, dict(look=dict(stores=4))),
    ("Su-24M Fencer", "Su-34 Fullback", 1983, dict(cls="strike aircraft", drop=1, look=dict(L=0.56, span=0.42))),
    ("Su-57M", "Su-57 Felon", 2027, dict(look=dict(cant=28))),
    # ---- Germany ----
    ("Leopard 2A4", "Leopard 2A7", 1985, dict(drop=1, look=dict(turret=dict(type="slab", rws=False)))),
    ("Leopard 2A6", "Leopard 2A7", 2001, dict(look=dict(turret=dict(rws=False)))),
    ("Marder 1A3", "Puma IFV", 1988, dict(drop=1, look=dict(H=0.12))),
    # ---- UK ----
    ("Challenger 1", "Challenger 2", 1983, dict(drop=1, look=dict(skirt=False))),
    ("Chieftain Mk10", "Challenger 2", 1966, dict(drop=1, cls="main battle tank", look=dict(skirt=False, H=0.09))),
    ("Harrier GR9", "Sea Harrier FA2", 2006, dict(cls="STOVL attack jet", look=dict(stores=4, palette="air_us"))),
    # ---- France ----
    ("Leclerc", "Leclerc XLR", 1992, dict(drop=1, look=dict(turret=dict(rws=False)))),
    ("Rafale B", "Rafale F4", 2006, dict(drop=1, look=dict(stores=2))),
    ("Mirage F1", "Mirage 2000D", 1973, dict(cls="multirole fighter", drop=1, look=dict(L=0.44, span=0.28))),
    # ---- China ----
    ("ZTZ-99", "ZTZ-99A", 2001, dict(drop=1, look=dict(era=False))),
    ("ZTZ-96A", "Type 96B", 2006, dict(look=dict(skirt=False))),
    ("J-10A", "J-10C", 2005, dict(drop=1, look=dict(stores=2))),
    ("J-11B", "J-16", 2007, dict(cls="air superiority fighter", drop=1, look=dict(seats=1, stores=2))),
    # ---- Japan ----
    ("Type 90", "Type 10", 1990, dict(drop=1, look=dict(L=0.56, turret=dict(type="slab")))),
    ("F-15J Kai", "F-15J Eagle", 2027, dict(look=dict(stores=5))),
    # ---- Israel ----
    ("Merkava Mk3", "Merkava Mk4", 1990, dict(drop=1, look=dict(turret=dict(rws=False), H=0.09))),
    ("F-15A Baz", "F-15I Ra'am", 1977, dict(cls="air superiority fighter", drop=2, look=dict(seats=1, stores=2))),
    # ---- Poland / Ukraine / North Korea ----
    ("T-72M1", "PT-91 Twardy", 1982, dict(drop=1, look=dict(era=False))),
    ("T-64BM Bulat", "T-64BV", 2005, dict(look=dict(skirt=True, H=0.078))),
    ("Chonma-216", "Chonma-ho", 2010, dict(look=dict(era=True))),
]


def era_k(year):
    if year < 1970: return 0.72, -10, 0.66
    if year < 1980: return 0.78, -8, 0.72
    if year < 1990: return 0.84, -6, 0.8
    if year < 2005: return 0.92, -3, 0.9
    if year < 2020: return 1.0, 0, 1.0
    return 1.06, 2, 1.08


def scale_attack(att, k):
    return {t: int(round(v * k)) for t, v in att.items()}


def deep_merge(base, tweak):
    out = copy.deepcopy(base)
    for k, v in tweak.items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = deep_merge(out[k], v)
        else:
            out[k] = copy.deepcopy(v)
    return out


def main():
    with open(PATH, encoding="utf-8") as f:
        data = json.load(f)
    U = data["units"]
    made = 0
    for name, base_name, year, extra in VARIANTS:
        base = U[base_name]
        b = era_k(int(base.get("year", 2010)))
        n = era_k(year)
        k = n[0] / b[0]
        u = copy.deepcopy(base)
        u.pop("variant_of", None)
        u["attack"] = scale_attack(base["attack"], k)
        u["defense"] = max(10, int(base["defense"]) + n[1] - b[1])
        u["cost"] = max(50, int(round(int(base["cost"]) * n[2] / b[2] / 10.0)) * 10)
        weapons = [copy.deepcopy(w) for w in base.get("weapons", [])]
        drop = extra.get("drop", 0)
        if drop and year < int(base.get("year", 2010)):
            weapons = weapons[:max(0, len(weapons) - drop)]
        for w in weapons:
            w["attack"] = scale_attack(w["attack"], k)
        u["weapons"] = weapons
        u["year"] = year
        u["variant_of"] = base_name
        if "cls" in extra:
            u["class"] = extra["cls"]
        U[name] = u
        made += 1
    note = "variant_of: the unit this one is an older or newer version of (tools/variants.py)."
    if note not in data["_notes"]:
        data["_notes"].append(note)
    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    print("variants", made, "units", len(U))


if __name__ == "__main__":
    main()
