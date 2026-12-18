#!/usr/bin/env python3
"""Adds landing ships (naval transports) to Data/units.json.

A landing ship carries ground units ("transport": slots). Troops and
vehicles board it from the shore next to it while it sits in Shallows
or a Port, and it sets them down on any hex next to it they can enter,
again only from Shallows or a Port. Safe to run more than once: it
replaces its own entries. Run from the tools folder after naval_units.py:
    python3 landing_ships.py
"""
import json, os

PATH = os.path.join(os.path.dirname(__file__), "..", "Data", "units.json")

# name: (nation, year, cost, slots, movement, hp, defense, class text)
SHIPS = {
    "LCU-1700 Landing Craft":        ("USA", 2018, 380, 2, 6, 80, 28, "utility landing craft"),
    "San Antonio-class LPD":         ("USA", 2006, 950, 4, 6, 100, 52, "amphibious transport dock"),
    "Ropucha-class Landing Ship":    ("Russia", 1975, 620, 3, 6, 95, 40, "tank landing ship"),
    "Ivan Gren-class Landing Ship":  ("Russia", 2018, 820, 4, 6, 100, 46, "large landing ship"),
    "Type 072A Landing Ship":        ("China", 2003, 600, 3, 6, 95, 40, "tank landing ship"),
    "Type 071 LPD":                  ("China", 2007, 900, 4, 6, 100, 50, "amphibious transport dock"),
    "Osumi-class Landing Ship":      ("Japan", 1998, 760, 3, 6, 95, 44, "tank landing ship"),
    "Albion-class LPD":              ("UK", 2003, 880, 4, 6, 100, 48, "amphibious transport dock"),
    "Bay-class Landing Ship":        ("UK", 2006, 640, 3, 6, 95, 40, "dock landing ship"),
    "Mistral-class LHD":             ("France", 2006, 900, 4, 6, 100, 48, "amphibious assault ship"),
    "Type 520 Landing Craft":        ("Germany", 1966, 300, 2, 5, 75, 26, "landing craft"),
    "Lublin-class Landing Ship":     ("Poland", 1989, 420, 2, 6, 85, 32, "minelayer-landing ship"),
    "Centaur-LK Assault Boat":       ("Ukraine", 2021, 220, 1, 8, 60, 18, "fast assault boat"),
    "Hengam-class Landing Ship":     ("Iran", 1974, 460, 3, 6, 90, 34, "landing ship"),
    "Hantae-class Landing Ship":     ("North Korea", 1980, 380, 2, 5, 80, 28, "medium landing ship"),
    "Bat Sheva Landing Ship":        ("Israel", 1967, 360, 2, 6, 80, 28, "landing ship"),
}


def main():
    data = json.load(open(PATH, encoding="utf-8"))
    units = data["units"]
    for name, (nation, year, cost, slots, move, hp, defense, cls) in SHIPS.items():
        units[name] = {
            "nation": nation, "category": "naval", "icon": "naval", "cost": cost, "target_class": "naval",
            "move_type": "naval", "movement": move, "hp": hp, "defense": defense, "fuel": 99, "ammo": 6,
            "fuel_per_turn": 1, "attack": {"soft": 14, "hard": 6, "air": 14, "naval": 8},
            "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
            "class": cls, "naval_class": "landing", "weapon": "Deck guns", "weapons": [],
            "transport": slots, "year": year,
        }
    note = "Landing ships come from tools/landing_ships.py (naval transports: board and unload from Shallows or a Port)."
    notes = data.get("_notes", [])
    if note not in notes:
        notes.append(note)
        data["_notes"] = notes
    json.dump(data, open(PATH, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
    print(len(SHIPS), "landing ships written")


if __name__ == "__main__":
    main()
