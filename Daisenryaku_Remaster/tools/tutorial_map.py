"""Writes Data/scenarios/tutorial.json: the small training map used by
the Tutorial button on the main menu. The lessons themselves are the
"tutorial" steps below; Scripts/Game/tutorial.gd walks through them.

Run from the tools folder:  python tutorial_map.py
"""
import json
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "Data", "scenarios", "tutorial.json")

# One character per hex (see ScenarioLoader.CHAR_TO_TERRAIN); odd rows
# are shifted half a hex to the right.
MAP = [
    "ffff.....hhh..ffff",
    "fK.A......hh...fff",
    "..F..........f....",
    ".........C...ff...",
    "..C============K..",
    "........f....hh...",
    "......ff.......F..",
    ".......f.........f",
    ".....f..........A.",
    "ff..fff.........ff",
]

PROPERTIES = [
    {"cell": [1, 1], "slot": 0},     # capital
    {"cell": [3, 1], "slot": 0},     # airport
    {"cell": [2, 2], "slot": 0},     # factory
    {"cell": [2, 4], "slot": 0},     # city
    {"cell": [15, 4], "slot": 1},    # enemy capital
    {"cell": [15, 6], "slot": 1},    # enemy factory
    {"cell": [16, 8], "slot": 1},    # enemy airport
]

UNITS = [
    {"role": "armor", "unit": "M1A2 Abrams", "cell": [5, 3], "slot": 0},
    {"role": "infantry", "unit": "US Army Rifle Squad", "cell": [6, 4], "slot": 0},
    {"role": "rotary", "unit": "AH-64 Apache", "cell": [3, 1], "slot": 0, "altitude": 0},
    {"role": "ifv", "unit": "M977 HEMTT", "cell": [4, 2], "slot": 0},
    {"role": "ifv", "unit": "BRDM-2", "cell": [9, 4], "slot": 1},
    {"role": "infantry", "unit": "Motor Rifle Squad", "cell": [14, 5], "slot": 1},
]

# Each step: title, text, and the goal that finishes it:
#   next     the player presses Next
#   select   select one of your units
#   move     move a unit
#   attack   make an attack
#   dig_in   dig a unit in
#   capture  start capturing a property
#   takeoff  get an aircraft into the air
#   end_turn end the turn
#   build    build a unit at a factory or airport
STEPS = [
    ("Welcome, Commander", "This short exercise teaches the basics. Scroll the map with WASD or by dragging with the middle mouse button, and zoom with the wheel. Press Next when you are ready.", "next"),
    ("Select a unit", "Click your M1A2 Abrams tank. The card on the right shows its strength: HP, sub-units (UNITS 8/8), fuel, ammo and rank. A ring of commands opens around it.", "select"),
    ("Sub-units", "A tank company has 8 tanks, infantry have 10 squads, aircraft 6. Each sub-unit still alive fires one shot in combat, so a battered unit hits back with fewer shots. Repairs bring them back.", "next"),
    ("Move", "Choose MOVE, then click a highlighted hex. Roads are fastest; forests, hills and rivers cost more. Most units have 2 action points (AP): moving uses one.", "move"),
    ("Attack", "The enemy BRDM-2 scout is to the east. Move next to it if needed, choose ATTACK and click it. The menu shows the shots and the hit chance. Range, cover, high ground and weather change the odds. Ammo left for each weapon shows under the ring.", "attack"),
    ("Dig in", "Select a unit with an action point left and choose DIG IN. Dug-in units are harder to hit until they move again. Forests, hills and cities give cover too.", "dig_in"),
    ("Capture", "Infantry take cities, factories, airports and capitals. Move your rifle squad onto the neutral city in the middle of the map and choose CAPTURE. It takes a few turns of standing there.", "capture"),
    ("Take off", "Select the AH-64 Apache on your airport and choose TAKE OFF. Aircraft fly at different altitudes: low over the battlefield is where helicopters fight, higher is safer from guns but not from missiles. They burn fuel every turn and must land to refuel.", "takeoff"),
    ("End the turn", "Press END TURN (or Enter). The enemy moves, then a new turn starts and you get income from every city you own.", "end_turn"),
    ("Supply is automatic", "At the start of every turn, units on your own bases or inside your territory are repaired, refueled and rearmed, and supply trucks such as your HEMTT top up every unit next to them. Keep your forces in reach of supply.", "next"),
    ("Build", "Click your factory (or airport) with no unit on it to open the build menu, then buy a unit. Better units cost more; the era filter in Skirmish limits units to a period.", "build"),
    ("Win the battle", "In other battles the weather changes from turn to turn and affects movement, vision and accuracy. Units earn ranks by fighting. Capture the enemy capital in the east or destroy their forces to win. Good luck, Commander.", "next"),
]


def main():
    data = {
        "name": "Training Ground",
        "description": "Learn to move, fight, capture, fly and build.",
        "campaign_only": True,
        "tutorial_only": True,
        "starting_funds": 1500,
        "climate": "temperate",
        "weather": "clear",
        "map": MAP,
        "slots": [
            {"default_nation": "USA", "default_controller": "human", "team": 0},
            {"default_nation": "Russia", "default_controller": "ai", "team": 1, "funds": 200},
        ],
        "properties": PROPERTIES,
        "units": UNITS,
        "unit_cap": 20,
        "objective": "Follow the lessons, then capture the enemy capital.",
        "tutorial": [{"title": t, "text": x, "goal": g} for t, x, g in STEPS],
    }
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    print("wrote", OUT, len(STEPS), "steps")


if __name__ == "__main__":
    main()
