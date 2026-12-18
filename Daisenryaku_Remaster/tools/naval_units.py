# Adds the navy expansion to Data/units.json: naval classes with years in
# service (older and newer variants), submarines, aircraft carriers,
# naval helicopters and carrier jets. Safe to run again: it rewrites the
# same entries. Run from the tools folder, then run looks.py.
import json, copy

PATH = '../Data/units.json'
data = json.load(open(PATH))
U = data['units']


def era(year):
    """Attack / defense / cost scaling by year in service."""
    if year < 1980: return 0.78, -8, 0.72
    if year < 1990: return 0.84, -6, 0.8
    if year < 2005: return 0.92, -3, 0.9
    if year < 2020: return 1.0, 0, 1.0
    return 1.06, 2, 1.08


def scale(att, k):
    return {t: int(round(v * k)) for t, v in att.items()}


def w(name, attack, ammo, rmin=1, rmax=1, **kw):
    d = {"name": name, "attack": attack, "ammo": ammo, "min_range": rmin, "max_range": rmax}
    d.update(kw)
    return d


# ---------------- surface ships ----------------
# Each class: base cost, defense, movement, main gun attack, ammo, sonar,
# which extra weapons it carries.
CLASSES = {
    "patrol":    dict(cost=480, defense=38, move=9, gun={"soft": 30, "hard": 24, "air": 14, "naval": 34}, sonar=0, sam=0.55, ssm=0.7, lam=0, asw=0),
    "corvette":  dict(cost=640, defense=48, move=8, gun={"soft": 36, "hard": 32, "air": 29, "naval": 41}, sonar=2, sam=0.65, ssm=0.8, lam=0, asw=0.8),
    "frigate":   dict(cost=920, defense=58, move=7, gun={"soft": 44, "hard": 40, "air": 36, "naval": 52}, sonar=3, sam=0.85, ssm=0.92, lam=0.8, asw=1.15),
    "destroyer": dict(cost=1220, defense=68, move=7, gun={"soft": 55, "hard": 50, "air": 44, "naval": 64}, sonar=2, sam=1.0, ssm=1.0, lam=1.0, asw=1.0),
    "cruiser":   dict(cost=1750, defense=76, move=6, gun={"soft": 62, "hard": 56, "air": 50, "naval": 70}, sonar=2, sam=1.1, ssm=1.15, lam=1.1, asw=0.9),
}


def surface(name, nation, cls, year, sam, ssm, lam=None, asw="ASW torpedoes", cost=None, cls_text=None, **extra):
    c = CLASSES[cls]
    k, dd, ck = era(year)
    weapons = []
    if sam and c["sam"]:
        weapons.append(w(sam, scale({"air": 90}, c["sam"] * k), 3, 1, 3 if cls != "patrol" else 2))
    if ssm and c["ssm"]:
        weapons.append(w(ssm, scale({"naval": 110}, c["ssm"] * k), 2, 2, 5))
    if lam and c["lam"]:
        weapons.append(w(lam, scale({"soft": 66, "hard": 57}, c["lam"] * k), 1, 2, 6))
    if asw and c["asw"]:
        weapons.append(w(asw, scale({"naval": 50, "sub": 85}, c["asw"] * k), 2, 1, 1))
    d = {
        "nation": nation, "category": "naval", "icon": "naval",
        "cost": int(round((cost or c["cost"] * ck) / 10.0)) * 10,
        "target_class": "naval", "move_type": "naval", "movement": c["move"],
        "hp": 100, "defense": c["defense"] + dd, "fuel": 99, "ammo": 8, "fuel_per_turn": 1,
        "attack": scale(c["gun"], k), "min_range": 1, "max_range": 3 if cls != "patrol" else 2,
        "move_and_fire": True, "can_capture": False,
        "class": cls_text or cls, "naval_class": cls, "year": year,
        "weapon": "Naval gun", "weapons": weapons,
    }
    if c["sonar"] and asw:
        d["sonar"] = c["sonar"]
    d.update(extra)
    return d


def submarine(name, nation, year, nuclear, torpedo, missile=None, lam=None, cost=None, cls_text=None, **extra):
    k, dd, ck = era(year)
    base = 1400 if nuclear else 860
    weapons = []
    if missile:
        weapons.append(w(missile, scale({"naval": 100}, k), 2, 2, 4))
    if lam:
        weapons.append(w(lam, scale({"soft": 60, "hard": 52}, k), 1, 2, 6))
    d = {
        "nation": nation, "category": "naval", "icon": "naval",
        "cost": int(round((cost or base * ck) / 10.0)) * 10,
        "target_class": "naval", "move_type": "naval", "movement": 7 if nuclear else 5,
        "hp": 100, "defense": (52 if nuclear else 46) + dd, "fuel": 99 if nuclear else 70, "ammo": 6,
        "fuel_per_turn": 1 if nuclear else 2,
        "attack": scale({"naval": 112 if nuclear else 104, "sub": 92 if nuclear else 86}, k),
        "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
        "class": cls_text or ("nuclear attack submarine" if nuclear else "diesel-electric submarine"),
        "naval_class": "submarine", "submarine": True, "sonar": 3, "year": year,
        "weapon": torpedo, "weapons": weapons,
    }
    d.update(extra)
    return d


def carrier(name, nation, year, capacity, cost, sam="Point-defence SAM", heavy=None, helo_only=False, cls_text=None, **extra):
    k, dd, ck = era(year)
    weapons = [w(sam, scale({"air": 70}, k), 3, 1, 2)]
    if heavy:
        weapons.append(w(heavy, scale({"naval": 125}, k), 2, 2, 6))
    d = {
        "nation": nation, "category": "naval", "icon": "naval", "cost": cost,
        "target_class": "naval", "move_type": "naval", "movement": 6,
        "hp": 100, "defense": 74 + dd, "fuel": 99, "ammo": 8, "fuel_per_turn": 1,
        "attack": scale({"soft": 12, "hard": 8, "air": 48, "naval": 18}, k),
        "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
        "class": cls_text or ("helicopter carrier" if helo_only else "aircraft carrier"),
        "naval_class": "carrier", "carrier": capacity, "sonar": 1, "year": year,
        "weapon": "CIWS", "weapons": weapons,
    }
    d.update(extra)
    return d


def naval_heli(name, nation, year, torpedo, missile, cost=760, transport=0, cls_text="naval helicopter", gun="Door gun"):
    k, dd, ck = era(year)
    weapons = [w(torpedo, scale({"sub": 96, "naval": 45}, k), 2, 1, 1)]
    if missile:
        weapons.append(w(missile, scale({"naval": 88, "hard": 30}, k), 2, 1, 3))
    d = {
        "nation": nation, "category": "air", "icon": "rotary", "cost": int(round(cost * ck / 10.0)) * 10,
        "target_class": "air", "move_type": "air", "movement": 8, "hp": 100, "defense": 36 + dd,
        "fuel": 60, "ammo": 6, "fuel_per_turn": 4,
        "attack": scale({"soft": 40, "hard": 14, "air": 6, "naval": 22}, k),
        "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
        "class": cls_text, "sonar": 3, "year": year, "naval_air": True,
        "weapon": gun, "weapons": weapons,
    }
    if transport:
        d["transport"] = transport
    return d


def carrier_jet(name, base, nation, year, cost=None, cls_text=None, rename=None):
    d = copy.deepcopy(U[base])
    k0, _, _ = era(U[base].get("year", 2010))
    k, dd, ck = era(year)
    r = k / k0
    d["nation"] = nation
    d["attack"] = scale(d["attack"], r)
    for x in d.get("weapons", []):
        x["attack"] = scale(x["attack"], r)
        if rename and x["name"] in rename:
            x["name"] = rename[x["name"]]
    d["defense"] = d["defense"] + dd
    d["cost"] = cost or int(round(d["cost"] * ck / 10.0)) * 10
    d["class"] = cls_text or "carrier fighter"
    d["carrier_ops"] = True
    d["year"] = year
    d.pop("texture", None)
    return d


NEW = {}

# ---------------- USA ----------------
NEW["Spruance-class Destroyer"] = surface("", "USA", "destroyer", 1975, "Sea Sparrow SAM", "Harpoon anti-ship", "Tomahawk land attack")
NEW["Oliver Hazard Perry Frigate"] = surface("", "USA", "frigate", 1977, "SM-1 Standard SAM", "Harpoon anti-ship", None)
NEW["Arleigh Burke Flight III"] = surface("", "USA", "destroyer", 2023, "SM-6 Standard SAM", "Maritime Strike Tomahawk", "Tomahawk land attack", cost=1450)
NEW["Constellation-class Frigate"] = surface("", "USA", "frigate", 2029, "ESSM Block 2 SAM", "NSM anti-ship", "NSM land attack")
NEW["Los Angeles-class Submarine"] = submarine("", "USA", 1976, True, "Mk 48 torpedoes", "Harpoon (sub-launched)", "Tomahawk land attack")
NEW["Virginia-class Submarine"] = submarine("", "USA", 2004, True, "Mk 48 ADCAP torpedoes", "Maritime Strike Tomahawk", "Tomahawk land attack", cost=1650)
NEW["Nimitz-class Carrier"] = carrier("", "USA", 1975, 4, 3400, "Sea Sparrow SAM")
NEW["Gerald R. Ford-class Carrier"] = carrier("", "USA", 2017, 4, 3900, "ESSM SAM")
NEW["America-class Assault Ship"] = carrier("", "USA", 2014, 2, 2300, "RAM SAM", cls_text="amphibious assault ship")
NEW["F/A-18E Super Hornet"] = carrier_jet("", "F-16 Fighting Falcon", "USA", 2001, cost=1100, cls_text="carrier multirole fighter",
                                          rename={"AGM-65 Maverick": "AGM-84 Harpoon (air)"})
NEW["F-35C Lightning II"] = carrier_jet("", "F-35A Lightning II", "USA", 2019, cost=1500, cls_text="stealth carrier fighter")
NEW["F-14B Tomcat"] = carrier_jet("", "F-16 Fighting Falcon", "USA", 1988, cost=900, cls_text="carrier interceptor",
                                  rename={"AIM-120 AMRAAM": "AIM-54 Phoenix", "AIM-9X Sidewinder": "AIM-9M Sidewinder", "GBU-31 JDAM": "Mk 83 bombs"})
NEW["MH-60R Seahawk"] = naval_heli("", "USA", 2006, "Mk 54 torpedoes", "AGM-114 Hellfire (naval)")
NEW["SH-60B Seahawk"] = naval_heli("", "USA", 1984, "Mk 46 torpedoes", "AGM-119 Penguin")

# ---------------- Russia ----------------
NEW["Udaloy-class Destroyer"] = surface("", "Russia", "destroyer", 1980, "Kinzhal SAM", None, None, asw="Rastrub-B ASW missiles")
NEW["Slava-class Cruiser"] = surface("", "Russia", "cruiser", 1983, "S-300F Fort SAM", "P-1000 Vulkan anti-ship", None)
NEW["Admiral Gorshkov Frigate"] = surface("", "Russia", "frigate", 2018, "Poliment-Redut SAM", "Zircon hypersonic", "Kalibr land attack")
NEW["Kilo-class Submarine"] = submarine("", "Russia", 1982, False, "53-65 torpedoes")
NEW["Akula-class Submarine"] = submarine("", "Russia", 1986, True, "65-76 torpedoes", "Granat cruise missile", None)
NEW["Yasen-M Submarine"] = submarine("", "Russia", 2021, True, "UGST torpedoes", "Oniks anti-ship", "Kalibr land attack", cost=1700)
NEW["Admiral Kuznetsov"] = carrier("", "Russia", 1990, 3, 3000, "Kinzhal SAM", heavy="P-700 Granit anti-ship", cls_text="heavy aircraft cruiser")
NEW["Ka-27PL Helix"] = naval_heli("", "Russia", 1982, "APR-2 torpedoes", None)
NEW["Ka-29 Helix-B"] = naval_heli("", "Russia", 1985, "Depth charges", "Kh-25 (naval)", transport=1, cls_text="naval assault helicopter", gun="9A622 gun pod")
NEW["Su-33 Flanker-D"] = carrier_jet("", "Su-27", "Russia", 1998)
NEW["MiG-29K"] = carrier_jet("", "MiG-29 Fulcrum", "Russia", 2010, cost=930)

# ---------------- UK ----------------
NEW["Type 42 Destroyer"] = surface("", "UK", "destroyer", 1975, "Sea Dart SAM", None, None)
NEW["Trafalgar-class Submarine"] = submarine("", "UK", 1983, True, "Spearfish torpedoes", "Sub-Harpoon", "Tomahawk land attack")
NEW["Astute-class Submarine"] = submarine("", "UK", 2010, True, "Spearfish torpedoes", None, "Tomahawk land attack", cost=1600)
NEW["Invincible-class Carrier"] = carrier("", "UK", 1980, 2, 2100, "Sea Dart SAM")
NEW["Queen Elizabeth-class Carrier"] = carrier("", "UK", 2017, 3, 3500, "Phalanx CIWS")
NEW["Merlin HM2"] = naval_heli("", "UK", 2014, "Sting Ray torpedoes", None, cost=820)
NEW["Wildcat HMA2"] = naval_heli("", "UK", 2015, "Sting Ray torpedoes", "Sea Venom anti-ship", cls_text="naval attack helicopter")
NEW["Sea Harrier FA2"] = carrier_jet("", "Yak-130", "UK", 1993, cost=820, cls_text="STOVL carrier fighter",
                                     rename={"Rocket pods": "CRV7 rockets", "Kh-29": "Sea Eagle anti-ship", "FAB-500": "1000 lb bombs", "R-73 (self-defense)": "AIM-120 AMRAAM"})

# ---------------- China ----------------
NEW["Type 051 Luda Destroyer"] = surface("", "China", "destroyer", 1971, None, "HY-2 anti-ship", None, asw="Depth charges")
NEW["Type 054A Frigate"] = surface("", "China", "frigate", 2008, "HHQ-16 SAM", "YJ-83 anti-ship", None)
NEW["Type 035 Ming Submarine"] = submarine("", "China", 1974, False, "Yu-4 torpedoes")
NEW["Type 039A Yuan Submarine"] = submarine("", "China", 2006, False, "Yu-6 torpedoes", "YJ-18 (sub-launched)")
NEW["Type 093 Shang Submarine"] = submarine("", "China", 2006, True, "Yu-6 torpedoes", "YJ-18 (sub-launched)", "CJ-10 land attack")
NEW["Liaoning"] = carrier("", "China", 2012, 3, 2900, "HHQ-10 SAM")
NEW["Shandong"] = carrier("", "China", 2019, 3, 3100, "HHQ-10 SAM")
NEW["Fujian"] = carrier("", "China", 2024, 4, 3700, "HHQ-10 SAM")
NEW["Z-9C"] = naval_heli("", "China", 2000, "Yu-7 torpedoes", "TL-10 anti-ship", cost=640, cls_text="naval attack helicopter")
NEW["Z-18F"] = naval_heli("", "China", 2018, "Yu-11 torpedoes", None, cost=880)
NEW["J-15 Flying Shark"] = carrier_jet("", "J-16", "China", 2013)
NEW["J-35"] = carrier_jet("", "J-20 Mighty Dragon", "China", 2026, cls_text="stealth carrier fighter")

# ---------------- Japan ----------------
NEW["Hatsuyuki-class Destroyer"] = surface("", "Japan", "destroyer", 1982, "Sea Sparrow SAM", "Harpoon anti-ship", None)
NEW["Akizuki-class Destroyer"] = surface("", "Japan", "destroyer", 2012, "ESSM SAM", "Type 90 SSM anti-ship", None)
NEW["Oyashio-class Submarine"] = submarine("", "Japan", 1998, False, "Type 89 torpedoes", "Sub-Harpoon")
NEW["Soryu-class Submarine"] = submarine("", "Japan", 2009, False, "Type 89 torpedoes", "Sub-Harpoon")
NEW["Taigei-class Submarine"] = submarine("", "Japan", 2022, False, "Type 18 torpedoes", "Sub-Harpoon", cost=1050)
NEW["Izumo-class Carrier"] = carrier("", "Japan", 2015, 2, 2400, "SeaRAM", cls_text="helicopter destroyer (F-35B capable)")
NEW["SH-60K"] = naval_heli("", "Japan", 2005, "Type 97 torpedoes", "AGM-114 Hellfire (naval)", cls_text="naval attack helicopter")
NEW["F-35B (JMSDF)"] = carrier_jet("", "F-35B Lightning II", "Japan", 2026, cls_text="STOVL stealth fighter",
                                   rename={"Meteor": "AIM-120 AMRAAM", "ASRAAM": "AIM-9X Sidewinder", "Brimstone": "JSM anti-ship", "Paveway IV": "GBU-12 Paveway II"})

# ---------------- France ----------------
NEW["Georges Leygues Frigate"] = surface("", "France", "frigate", 1979, "Crotale SAM", "Exocet anti-ship", None)
NEW["FDI Amiral Ronarc'h"] = surface("", "France", "frigate", 2025, "Aster 30 SAM", "Exocet MM40 B3C", None)
NEW["Rubis-class Submarine"] = submarine("", "France", 1983, True, "F17 torpedoes", "SM39 Exocet")
NEW["Suffren-class Submarine"] = submarine("", "France", 2020, True, "F21 torpedoes", "SM39 Exocet", "MdCN land attack", cost=1650)
NEW["Clemenceau-class Carrier"] = carrier("", "France", 1961, 3, 2200, "Crotale SAM")
NEW["Charles de Gaulle"] = carrier("", "France", 2001, 3, 3300, "Aster 15 SAM")
NEW["NH90 Caiman Marine"] = naval_heli("", "France", 2011, "MU90 torpedoes", "Exocet AM39", cost=840, cls_text="naval attack helicopter")
NEW["AS565 Panther"] = naval_heli("", "France", 1996, "MU90 torpedoes", "AS15TT anti-ship", cost=620)
NEW["Rafale M"] = carrier_jet("", "Rafale F4", "France", 2001)
NEW["Super Etendard"] = carrier_jet("", "Mirage 2000D", "France", 1978, cost=700, cls_text="carrier strike fighter",
                                    rename={"MICA": "Magic 2", "MICA IR": "Magic 1", "AASM Hammer": "AM39 Exocet", "AASM": "Bombs"})

# ---------------- Germany ----------------
NEW["Lutjens-class Destroyer"] = surface("", "Germany", "destroyer", 1969, "SM-1 Standard SAM", "Harpoon anti-ship", None)
NEW["Bremen-class Frigate"] = surface("", "Germany", "frigate", 1982, "Sea Sparrow SAM", "Harpoon anti-ship", None)
NEW["Sachsen-class Frigate"] = surface("", "Germany", "frigate", 2004, "SM-2 Standard SAM", "Harpoon anti-ship", None)
NEW["Type 206 Submarine"] = submarine("", "Germany", 1973, False, "Seal torpedoes")
NEW["Type 212A Submarine"] = submarine("", "Germany", 2005, False, "DM2A4 torpedoes", None)
NEW["Sea Lynx Mk88A"] = naval_heli("", "Germany", 1981, "Mk 46 torpedoes", "Sea Skua anti-ship", cost=600, cls_text="naval attack helicopter")
NEW["NH90 Sea Lion"] = naval_heli("", "Germany", 2020, "MU90 torpedoes", None, cost=850)

# ---------------- Poland ----------------
NEW["ORP Pulaski (Perry)"] = surface("", "Poland", "frigate", 1980, "SM-1 Standard SAM", "Harpoon anti-ship", None)
NEW["ORP Orzel (Kilo)"] = submarine("", "Poland", 1986, False, "53-65 torpedoes")
NEW["Mi-14PL Haze (Poland)"] = naval_heli("", "Poland", 1981, "AT-1 torpedoes", None, cost=560)
NEW["AW101 Merlin (Poland)"] = naval_heli("", "Poland", 2023, "MU90 torpedoes", "Marte ER anti-ship", cost=900, cls_text="naval attack helicopter")

# ---------------- Ukraine ----------------
NEW["Island-class Patrol Boat"] = surface("", "Ukraine", "patrol", 1990, None, None, None, asw=None, gun_only=True)
NEW["Magura V5 Sea Drone"] = {
    "nation": "Ukraine", "category": "naval", "icon": "naval", "cost": 260, "target_class": "naval", "move_type": "naval",
    "movement": 10, "hp": 100, "defense": 18, "fuel": 60, "ammo": 1, "fuel_per_turn": 1,
    "attack": {"naval": 135, "hard": 40, "soft": 30}, "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
    "class": "explosive sea drone", "naval_class": "drone boat", "year": 2023, "weapon": "Explosive charge", "weapons": [],
    "expendable": True,
}
NEW["Mi-14PL Haze"] = naval_heli("", "Ukraine", 1979, "AT-1 torpedoes", None, cost=540)

# ---------------- Israel ----------------
NEW["Sa'ar 5 Corvette"] = surface("", "Israel", "corvette", 1994, "Barak-1 SAM", "Harpoon anti-ship", None)
NEW["Dolphin-class Submarine"] = submarine("", "Israel", 1999, False, "DM2A4 torpedoes", "Sub-Harpoon", "Popeye Turbo land attack")
NEW["Dolphin II Submarine"] = submarine("", "Israel", 2014, False, "DM2A4 torpedoes", "Sub-Harpoon", "Popeye Turbo land attack", cost=1050)
NEW["AS565 Atalef"] = naval_heli("", "Israel", 1996, "Mk 46 torpedoes", "Spike NLOS (naval)", cost=640, cls_text="naval attack helicopter")

# ---------------- Iran ----------------
NEW["Alvand-class Frigate"] = surface("", "Iran", "frigate", 1971, "Sea Cat SAM", "Noor anti-ship", None)
NEW["Shahid Soleimani Corvette"] = surface("", "Iran", "corvette", 2022, "Sayyad SAM", "Qader anti-ship", None)
NEW["Ghadir Midget Submarine"] = submarine("", "Iran", 2007, False, "Valfajr torpedoes", None, cost=520, cls_text="midget submarine", movement=4, defense=36)
NEW["Kilo-class Tareq"] = submarine("", "Iran", 1992, False, "53-65 torpedoes")
NEW["Fateh-class Submarine"] = submarine("", "Iran", 2019, False, "Valfajr torpedoes", "Jask-2 anti-ship")
NEW["Makran Forward Base Ship"] = carrier("", "Iran", 2021, 2, 1700, "Kowsar SAM", cls_text="forward base ship", helo_only=True)
NEW["SH-3D Sea King (IRIN)"] = naval_heli("", "Iran", 1977, "Mk 46 torpedoes", "Nasr-1 anti-ship", cost=600)

# ---------------- North Korea ----------------
NEW["Romeo-class Submarine"] = submarine("", "North Korea", 1973, False, "53-56 torpedoes")
NEW["Sang-O Submarine"] = submarine("", "North Korea", 1991, False, "53-65 torpedoes", None, cost=600, cls_text="coastal submarine", movement=4)
NEW["Hero Kim Kun Ok"] = submarine("", "North Korea", 2023, False, "53-65 torpedoes", "Hwasal-1 (sub-launched)", "Pukguksong land attack",
                                    cls_text="missile submarine")
NEW["Choe Hyon-class Destroyer"] = surface("", "North Korea", "destroyer", 2025, "Pyoljji SAM", "Kumsong-3 anti-ship", "Hwasal-2 land attack")

# Patrol boat without missiles: only a gun.
NEW["Island-class Patrol Boat"].pop("gun_only", None)

for n, d in NEW.items():
    U[n] = d

# ---------------- existing ships: class, year, sonar, ASW vs subs ----------------
OLD = {
    "Arleigh Burke": ("destroyer", 1991), "Sovremenny": ("destroyer", 1980), "F125 Frigate": ("frigate", 2019),
    "Type 45 Destroyer": ("destroyer", 2009), "Type 052D Destroyer": ("destroyer", 2014), "Kongo-class Destroyer": ("destroyer", 1993),
    "FREMM Aquitaine": ("frigate", 2012), "Miecznik Frigate": ("frigate", 2029), "Hetman Sahaidachny": ("frigate", 1993),
    "Sa'ar 6 Corvette": ("corvette", 2020), "Jamaran Frigate": ("frigate", 2010), "Project 1204 River Gunboat": ("patrol", 1967),
    "Najin-class Frigate": ("frigate", 1973), "LCS Freedom": ("corvette", 2008), "Ticonderoga Cruiser": ("cruiser", 1983),
    "Buyan-M Corvette": ("corvette", 2014), "Kirov-class Cruiser": ("cruiser", 1980), "K130 Braunschweig": ("corvette", 2008),
    "Type 23 Frigate": ("frigate", 1990), "Type 26 Frigate": ("frigate", 2028), "Type 056A Corvette": ("corvette", 2013),
    "Type 055 Cruiser": ("cruiser", 2020), "Mogami-class Frigate": ("frigate", 2022), "Maya-class Destroyer": ("destroyer", 2020),
    "Gowind Corvette": ("corvette", 2012), "Horizon-class Destroyer": ("destroyer", 2008), "ORP Kaszub": ("corvette", 1987),
    "Gyurza-M Gunboat": ("patrol", 2016), "Sa'ar 4.5 Missile Boat": ("patrol", 1994), "Seraj Fast Attack Craft": ("patrol", 2013),
    "Nampo-class Corvette": ("patrol", 1975),
}
for n, (cls, year) in OLD.items():
    d = U[n]
    d["naval_class"] = cls
    d["year"] = year
    has_asw = False
    for x in d.get("weapons", []):
        if "ASW" in x["name"] or "torpedo" in x["name"].lower():
            x["attack"]["sub"] = int(round(x["attack"].get("naval", 60) * 1.15))
            has_asw = True
    if has_asw:
        d["sonar"] = 3 if cls == "frigate" else 2
    elif cls == "corvette":
        # Light ASW: a pair of lightweight torpedo tubes.
        d.setdefault("weapons", []).append(w("Lightweight torpedoes", {"naval": 40, "sub": 70}, 2, 1, 1))
        d["sonar"] = 2

# Carrier-capable jets already in the game.
U["F-35B Lightning II"]["carrier_ops"] = True
U["F-35B Lightning II"]["class"] = "STOVL stealth fighter"

data["_notes"] = [x for x in data["_notes"] if not x.startswith("'naval_class'") and not x.startswith("'expendable'")]
data["_notes"].append("'expendable': true = the unit is destroyed when it attacks (explosive drones).")
data["_notes"].append("'naval_class': patrol / corvette / frigate / destroyer / cruiser / submarine / carrier / drone boat. 'year': year it entered service. "
                      "'submarine': true dives (hit as 'sub', hidden unless enemy 'sonar' is within that many hexes, or a unit is adjacent). "
                      "'carrier': aircraft it can hold; 'carrier_ops': true lets a jet land on one (helicopters always can). "
                      "Attack key 'sub' = damage against submerged submarines.")
json.dump(data, open(PATH, 'w'), indent=2, ensure_ascii=False)
print("units", len(U), "new", len(NEW))
