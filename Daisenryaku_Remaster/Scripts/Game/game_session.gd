class_name GameSession
extends RefCounted

# Settings chosen in the main menu, kept while switching scenes.
# If world_map.tscn is run directly (F6), these defaults are used.

static var scenario_id = "sandbox"

# One entry per player slot in the scenario: { "nation": String, "controller": "human" or "ai" }
static var players = [
	{ "nation": "USA", "controller": "human" },
	{ "nation": "Russia", "controller": "human" },
]

static var fog_of_war = false

# Draw the battlefield in 3D (false = the original flat 2D map).
static var view_3d = true

# Show the battle close-up after each attack (3D view only).
static var battle_scenes = true

# Path of a save file to load when the map starts ("" = new game).
static var load_path = ""

# Campaign: index of the chapter being played (-1 = not a campaign game),
# and "win" / "loss" when a mission ends, for the debriefing.
static var campaign_chapter = -1
static var campaign_result = ""

# Map editor: the scenario being test-played, so leaving the game returns
# to the editor with it open ("" = not from the editor).
static var editor_scenario = ""

# Skirmish era filter: only units in service by this year (0 = any era).
static var era_year = 0

# Weather on (rain, snow and storms change from turn to turn).
static var weather = true


static func reset_defaults():
	scenario_id = "sandbox"
	players = [
		{ "nation": "USA", "controller": "human" },
		{ "nation": "Russia", "controller": "human" },
	]
	fog_of_war = false
	load_path = ""
	campaign_chapter = -1
	campaign_result = ""
	editor_scenario = ""
	era_year = 0
	weather = true
