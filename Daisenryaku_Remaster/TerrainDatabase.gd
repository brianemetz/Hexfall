# TerrainDatabase.gd

var terrain_types = {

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
	34: "Wetland"
}
var terrain_costs = {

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

	"Peaks": 99,
	"SnowyPeaks": 99,
	"Lake": 99,
	"Shallows": 99,
	"River": 99,
	"DeepSea": 99
}
