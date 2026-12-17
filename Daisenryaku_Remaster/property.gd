extends Node2D

# A capturable property (City, Capital, Factory, Airport, Port).
# WorldMap creates one of these on every property hex when the game starts.
# Income and capture values are provisional placeholders.

const NEUTRAL = "Neutral"

# What each property type does.
#   income:     funds paid to the owner at the start of their turn
#   capture:    turns a unit must hold the hex to take it
#   produces:   which kind of unit it can build ("" = none)
const PROPERTY_STATS = {
	"Capital": { "income": 300, "capture": 4, "produces": "" },
	"City":    { "income": 100, "capture": 2, "produces": "" },
	"Factory": { "income": 50,  "capture": 3, "produces": "ground" },
	"Airport": { "income": 50,  "capture": 3, "produces": "air" },
	"Port":    { "income": 50,  "capture": 3, "produces": "naval" },
}

const NATION_COLORS = {
	"USA": Color(0.2, 0.45, 1.0),
	"Russia": Color(0.9, 0.2, 0.2),
	NEUTRAL: Color(0.75, 0.75, 0.75),
}

@export var property_name = "City"
@export var property_type = "City"
@export var nation = NEUTRAL
@export var income = 100
@export var capture_max = 2
@export var produces = ""

var hex_position = Vector2i.ZERO

# Capture in progress: who is capturing and how many turns are left.
var capturing_nation = ""
var capture_left = 0


func setup(type_name: String, cell: Vector2i, tilemap, owner_nation: String):
	var stats = PROPERTY_STATS[type_name]

	property_type = type_name
	property_name = type_name + " " + str(cell)
	income = stats["income"]
	capture_max = stats["capture"]
	produces = stats["produces"]
	nation = owner_nation
	hex_position = cell
	position = tilemap.map_to_local(cell)
	reset_capture()


static func is_property_type(type_name: String) -> bool:
	return PROPERTY_STATS.has(type_name)


func reset_capture():
	capturing_nation = ""
	capture_left = capture_max
	queue_redraw()


# Called once at the end of the capturing side's turn while its unit
# holds this hex. Returns true when the property changes hands.
func advance_capture(by_nation: String) -> bool:
	if by_nation == nation:
		return false

	if capturing_nation != by_nation:
		capturing_nation = by_nation
		capture_left = capture_max

	capture_left -= 1

	if capture_left <= 0:
		print(property_name, " captured by ", by_nation, " (was ", nation, ")")
		nation = by_nation
		reset_capture()
		return true

	print(property_name, ": ", by_nation, " capturing, ", capture_left, " turn(s) left")
	queue_redraw()
	return false


func get_info_text() -> String:
	var text = (
		property_type
		+ "\nOwner: " + nation
		+ "\nIncome: " + str(income)
	)
	if produces != "":
		text += "\nBuilds: " + produces + " units"
	if capturing_nation != "":
		text += "\nBeing captured by " + capturing_nation + " (" + str(capture_left) + " left)"
	return text


# Owner flag in the corner of the hex, plus capture countdown if any.
func _draw():
	var flag_pos = Vector2(-18, -18)
	draw_circle(flag_pos, 7, NATION_COLORS.get(nation, Color.WHITE))
	draw_arc(flag_pos, 7, 0, TAU, 16, Color.BLACK, 1.5)

	if capturing_nation != "":
		var font = ThemeDB.fallback_font
		draw_circle(Vector2(18, -18), 8, NATION_COLORS.get(capturing_nation, Color.WHITE))
		draw_string(font, Vector2(14, -13), str(capture_left), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color.WHITE)
