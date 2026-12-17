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

# Terrain name -> movement cost for tracked armor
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
	"Lake": IMPASSABLE,
	"Shallows": IMPASSABLE,
	"River": IMPASSABLE,
	"DeepSea": IMPASSABLE,
}


static func get_terrain_name(source_id: int) -> String:
	return TERRAIN_TYPES.get(source_id, "Unknown")


static func get_move_cost(terrain_name: String) -> int:
	return TERRAIN_COSTS.get(terrain_name, IMPASSABLE)
