#!/usr/bin/env python3
"""Adds naval supply ships (fleet oilers / replenishment ships) to Data/units.json.

A supply ship ("supply": "naval") refuels and rearms friendly ships next
to it at the start of each turn, like supply trucks do for the army.
Safe to run more than once: it replaces its own entries.
    python3 supply_ships.py
"""
import json, os

PATH = os.path.join(os.path.dirname(__file__), "..", "Data", "units.json")

# name: (nation, year, cost, movement, hp, defense, class text)
SHIPS = {
    "Henry J. Kaiser-class Oiler":         ("USA", 1986, 560, 6, 90, 30, "fleet replenishment oiler"),
    "John Lewis-class Oiler":              ("USA", 2022, 640, 6, 95, 34, "fleet replenishment oiler"),
    "Boris Chilikin-class Oiler":          ("Russia", 1971, 480, 5, 90, 28, "replenishment oiler"),
    "Akademik Pashin-class Tanker":        ("Russia", 2020, 560, 6, 90, 30, "replenishment tanker"),
    "Type 903A Replenishment Ship":        ("China", 2013, 540, 6, 90, 30, "replenishment ship"),
    "Type 901 Fast Combat Support Ship":   ("China", 2017, 680, 7, 100, 36, "fast combat support ship"),
    "Mashu-class Replenishment Ship":      ("Japan", 2004, 600, 6, 95, 32, "replenishment ship"),
    "Tide-class Tanker":                   ("UK", 2017, 600, 6, 90, 30, "fleet tanker"),
    "Jacques Chevallier-class Supply Ship": ("France", 2023, 620, 6, 95, 32, "fleet supply ship"),
    "Berlin-class Replenishment Ship":     ("Germany", 2001, 580, 6, 95, 32, "combat support ship"),
    "Baltyk-class Tanker":                 ("Poland", 1991, 420, 5, 80, 24, "fleet tanker"),
    "Bandar Abbas-class Replenishment Ship": ("Iran", 1974, 460, 5, 85, 26, "replenishment ship"),
    "Coastal Supply Tanker":               ("Ukraine", 1990, 360, 5, 75, 22, "coastal supply tanker"),
    "Fleet Supply Tanker":                 ("North Korea", 1985, 360, 5, 75, 22, "coastal supply tanker"),
    "Logistics Support Vessel":            ("Israel", 2000, 400, 6, 80, 24, "logistics support vessel"),
}


def main():
    data = json.load(open(PATH, encoding="utf-8"))
    units = data["units"]
    for name, (nation, year, cost, move, hp, defense, cls) in SHIPS.items():
        units[name] = {
            "nation": nation, "category": "naval", "icon": "naval", "cost": cost, "target_class": "naval",
            "move_type": "naval", "movement": move, "hp": hp, "defense": defense, "fuel": 99, "ammo": 4,
            "fuel_per_turn": 1, "attack": {"soft": 0, "hard": 0, "air": 14, "naval": 0},
            "min_range": 1, "max_range": 1, "move_and_fire": True, "can_capture": False,
            "class": cls, "naval_class": "supply", "weapon": "Close-in defense guns", "weapons": [],
            "supply": "naval", "vision": 2, "year": year,
        }
    note = "Supply ships come from tools/supply_ships.py ('supply': 'naval' refuels and rearms ships next to it)."
    notes = data.get("_notes", [])
    if note not in notes:
        notes.append(note)
        data["_notes"] = notes
    json.dump(data, open(PATH, "w", encoding="utf-8"), indent=2, ensure_ascii=False)
    print(len(SHIPS), "supply ships written")


if __name__ == "__main__":
    main()
