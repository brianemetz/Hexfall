"""Cost tuning from the balance probe (run last in the tools pipeline).

The probe (tests: balance_probe.gd) puts every land and air combat unit
against every other one using the game's own damage, hit chance and
counter-fire rules. For each unit it measures the value it destroys per
attack and how many enemy attacks it survives, then compares cost
efficiency with units of the same role and main target (for example
attack helicopters, or fighters). Units far from their group's median
(below 0.7x or above 1.4x) had their cost nudged by the square root of
the gap, capped at -15% / +20%, so no unit changes much in one pass.

Run order: naval_units.py, variants.py, unit_years.py, looks.py,
then this file.  python balance.py
"""
import json
import os

PATH = os.path.join(os.path.dirname(__file__), "..", "Data", "units.json")

COSTS = {
    "38th Air Assault Brigade": 180,
    "A-10 Thunderbolt II": 860,
    "AH-1J Cobra": 550,
    "AH-1Z Viper": 650,
    "BRDM-2": 130,
    "Bell 206 Saifan": 330,
    "British Infantry Section": 140,
    "Buk-MB3K": 470,
    "David's Sling": 650,
    "F-15C Eagle": 760,
    "F-15E Strike Eagle": 840,
    "F-15EX Eagle II": 1130,
    "F-16 Block 70 Viper": 1620,
    "F-16 Fighting Falcon": 1080,
    "F-16AM": 840,
    "F-16I Sufa": 1130,
    "F-4E Phantom II": 800,
    "HQ-9": 520,
    "Harrier GR9": 770,
    "Herz-9 SHORAD": 280,
    "IRIS-T SLM": 530,
    "J-11B": 860,
    "J-15 Flying Shark": 860,
    "J-16": 860,
    "Jackal": 140,
    "KPA MD 500": 270,
    "Ka-226 Recon": 320,
    "Kowsar": 810,
    "M1992 SPAAG": 250,
    "MIM-104 Patriot": 550,
    "Mi-24D Hind": 530,
    "Mirage 2000D": 940,
    "Mirage F1": 750,
    "S-300PMU2": 520,
    "S-300PS": 490,
    "S-400 Triumf": 580,
    "SAMP/T Mamba": 540,
    "Sea Harrier FA2": 700,
    "Sky Sabre": 580,
    "Su-24M Fencer": 730,
    "Su-34 Fullback": 920,
    "Super Etendard": 600,
    "T-80": 560,
    "T-80BV": 620,
    "T-80BVM": 780,
    "Tornado GR4": 1000,
    "Tornado IDS": 1010,
    "Type 03 Chu-SAM": 530,
    "Type 16 MCV": 390,
    "Wisla Patriot": 520,
    "Z-11WB": 310,
    "ZBD-04A": 340,
    "ZBL-08": 220,
}


def main():
    with open(PATH, encoding="utf-8") as f:
        data = json.load(f)
    changed = 0
    for name, cost in COSTS.items():
        unit = data["units"].get(name)
        if unit and unit["cost"] != cost:
            unit["cost"] = cost
            changed += 1
    note = "Costs of " + str(len(COSTS)) + " units are tuned by tools/balance.py (balance probe, Dec 2026)."
    if note not in data["_notes"]:
        data["_notes"].append(note)
    with open(PATH, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    print("tuned", changed, "unit costs")


if __name__ == "__main__":
    main()
