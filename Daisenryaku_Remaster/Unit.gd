extends Node2D

# One unit on the map. Its stats come from Data/units.json (via
# UnitCatalog) using unit_name as the type, so a unit placed in the
# editor only needs unit_name and nation set.

@onready var sprite = $Sprite2D

@export var unit_name = "M1A2 Abrams"
@export var nation = "USA"

# These are filled in from Data/units.json when the game starts.
@export var movement = 6
@export var hp = 100
@export var attack = 90           # best attack value, for display
@export var defense = 85
@export var attack_range = 1      # same as max_range, for display
@export var can_capture = true

var max_hp = 100
var category = "ground"           # ground / air / naval (where it is built)
var target_class = "hard"         # soft / hard / air / naval (how it is hit)
var move_type = "tracked"         # which terrain cost table it uses
var attack_vs = {}                # damage vs each target class
var min_range = 1
var max_range = 1
var move_and_fire = true
var fuel = 99
var max_fuel = 99
var fuel_per_turn = 0
var ammo = 9
var max_ammo = 9

var selected = false
var hex_position = Vector2i.ZERO
var reachable_cells = {}
var has_moved = false
var has_attacked = false
var attacked_this_turn = false   # true only if the unit actually fought

var _catalog_applied = false


func _ready():
	if not _catalog_applied and UnitCatalog.has_type(unit_name):
		apply_catalog(unit_name)
	print(unit_name + " ready (nation: " + nation + ")")


# Copy stats from Data/units.json for this unit type.
func apply_catalog(type_name: String):
	var data = UnitCatalog.get_data(type_name)
	unit_name = type_name
	nation = data["nation"]
	category = data["category"]
	target_class = data["target_class"]
	move_type = data["move_type"]
	movement = int(data["movement"])
	max_hp = int(data["hp"])
	hp = max_hp
	defense = int(data["defense"])
	max_fuel = int(data["fuel"])
	fuel = max_fuel
	fuel_per_turn = int(data["fuel_per_turn"])
	max_ammo = int(data["ammo"])
	ammo = max_ammo
	min_range = int(data["min_range"])
	max_range = int(data["max_range"])
	attack_range = max_range
	move_and_fire = data["move_and_fire"]
	can_capture = data["can_capture"]

	attack_vs = {}
	attack = 0
	for target in data["attack"].keys():
		attack_vs[target] = int(data["attack"][target])
		attack = max(attack, attack_vs[target])

	$Sprite2D.texture = load(UnitCatalog.get_texture_path(type_name))
	_catalog_applied = true
	queue_redraw()


func get_attack_vs(target_class_name: String) -> int:
	return attack_vs.get(target_class_name, 0)


func toggle_selection():
	selected = !selected

	if selected:
		sprite.scale = Vector2(1.2, 1.2)
		print(unit_name + " selected")
	else:
		sprite.scale = Vector2(1.0, 1.0)
		print(unit_name + " deselected")


func deselect():
	selected = false
	sprite.scale = Vector2(1.0, 1.0)
	sprite.modulate = Color.WHITE
	refresh_look()


# Tint this unit to show it can be attacked by the selected unit.
func show_as_target(is_target: bool):
	if is_target:
		sprite.modulate = Color(1.0, 0.45, 0.45)
	else:
		refresh_look()


# Units that have finished their turn are drawn darker.
func refresh_look():
	sprite.modulate = Color(0.55, 0.55, 0.55) if is_done() else Color.WHITE
	queue_redraw()


func move_to(world_pos):
	position = world_pos
	print(unit_name + " moved")


# Place the unit exactly on the center of a hex cell.
func set_hex(cell, tilemap):
	hex_position = cell
	position = tilemap.map_to_local(cell)
	print(unit_name + " now at hex " + str(hex_position))


func take_damage(amount: int):
	hp = max(hp - amount, 0)
	queue_redraw()


# True when the unit has nothing left to do this turn.
func is_done():
	return has_moved and has_attacked


func finish_turn():
	has_moved = true
	has_attacked = true
	refresh_look()


func reset_turn():
	has_moved = false
	has_attacked = false
	attacked_this_turn = false
	refresh_look()


# Small HP bar under damaged units.
func _draw():
	if hp >= max_hp or hp <= 0:
		return
	var ratio = float(hp) / float(max_hp)
	var color = Color(0.35, 0.85, 0.35) if ratio > 0.5 else (Color(0.95, 0.75, 0.2) if ratio > 0.25 else Color(0.9, 0.25, 0.2))
	var bar = Rect2(-14, 20, 28, 4)
	draw_rect(bar.grow(1), Color.BLACK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), color)
