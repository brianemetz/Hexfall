class_name TerrainDatabase
extends RefCounted

# Single source of truth for terrain data.
# Use it from any script as TerrainDatabase.get_terrain_name(...) etc.
# Movement costs are provisional placeholders, not final balance values.

const IMPASSABLE = 99

# TileSet source ID -> terrain name
const TERRAIN_TYPES = {
	0: "Plain",
	1: "Mountain",
	4: "DeepSea",
	5: "River",
	7: "Road",
	8: "Airport",
	10: "Bridge",
	11: "Capital",
	12: "City",
	14: "Desert",
	15: "Factory",
	16: "Forest",
	18: "Grove",
	20: "Hill",
	21: "Lake",
	23: "Peaks",
	24: "Port",
	27: "Shallows",
	29: "Snowfield",
	30: "SnowyGrove",
	31: "SnowyHill",
	32: "SnowyPeaks",
	33: "Wasteland",
	34: "Wetland",
}

# Movement cost tables, one per move type. A terrain missing from a
# table is impassable for that move type.
#   tracked = tanks, IFVs, SP artillery     wheeled = trucks, light vehicles
#   foot    = infantry                      air = aircraft (everything costs 1)
#   naval   = ships

# Tracked armor (the original table)
const TERRAIN_COSTS = {
	"Plain": 1,
	"Road": 1,
	"City": 1,
	"Capital": 1,
	"Factory": 1,
	"Airport": 1,
	"Port": 1,
	"Bridge": 1,

	"Desert": 2,
	"Wasteland": 2,
	"Forest": 2,
	"Grove": 2,
	"Hill": 2,
	"Snowfield": 2,

	"Wetland": 3,
	"SnowyGrove": 3,

	"Mountain": 4,
	"SnowyHill": 4,

	"Peaks": IMPASSABLE,
	"SnowyPeaks": IMPASSABLE,
	"Shallows": 3,          # wading ashore: slow, but possible

	"Lake": IMPASSABLE,
	"River": IMPASSABLE,
	"DeepSea": IMPASSABLE,
}


const FOOT_COSTS = {
	"Plain": 1, "Road": 1, "City": 1, "Capital": 1, "Factory": 1,
	"Airport": 1, "Port": 1, "Bridge": 1,
	"Desert": 1, "Wasteland": 1, "Forest": 1, "Grove": 1,
	"Hill": 2, "Snowfield": 2, "Wetland": 2, "SnowyGrove": 2,
	"Mountain": 3, "SnowyHill": 3, "River": 3, "Shallows": 2,
	"Peaks": 4,
}

const WHEELED_COSTS = {
	"Plain": 1, "Road": 1, "City": 1, "Capital": 1, "Factory": 1,
	"Airport": 1, "Port": 1, "Bridge": 1,
	"Desert": 2, "Grove": 2,
	"Wasteland": 3, "Forest": 3, "Hill": 3, "Snowfield": 3,
	"SnowyGrove": 4, "Shallows": 4,
}

const NAVAL_COSTS = {
	"DeepSea": 1, "Shallows": 1, "Lake": 1, "Port": 1,
}

const MOVE_COSTS = {
	"tracked": TERRAIN_COSTS,
	"foot": FOOT_COSTS,
	"wheeled": WHEELED_COSTS,
	"naval": NAVAL_COSTS,
}

# Damage reduction (%) for ground units standing on each terrain.
# Aircraft and ships get no terrain defense.
const DEFENSE_BONUS = {
	"Plain": 0, "Road": 0, "Bridge": 0, "Desert": 0, "Snowfield": 0,
	"Wetland": 0, "River": 0, "Wasteland": 5, "Shallows": -10,
	"Grove": 10, "SnowyGrove": 10, "Airport": 15,
	"Forest": 20, "Hill": 20, "SnowyHill": 20, "Port": 20,
	"Factory": 25, "City": 30,
	"Mountain": 35, "Capital": 40, "Peaks": 40, "SnowyPeaks": 40,
}


static func get_terrain_name(source_id: int) -> String:
	return TERRAIN_TYPES.get(source_id, "Unknown")


static func get_move_cost(terrain_name: String, move_type := "tracked") -> int:
	if terrain_name == "Unknown":
		return IMPASSABLE
	if move_type == "air":
		return 1
	return MOVE_COSTS.get(move_type, TERRAIN_COSTS).get(terrain_name, IMPASSABLE)


static func get_defense_bonus(terrain_name: String) -> int:
	return DEFENSE_BONUS.get(terrain_name, 0)
