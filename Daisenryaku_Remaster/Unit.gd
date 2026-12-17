extends Node2D

@onready var sprite = $Sprite2D

@export var unit_name = "M1A2 Abrams"
@export var movement = 6
@export var hp = 100
@export var attack = 90
@export var defense = 85
@export var attack_range = 1
@export var nation = "USA"

var selected = false
var hex_position = Vector2i.ZERO
var reachable_cells = {}
var has_moved = false
var has_attacked = false


func _ready():
	print(unit_name + " ready (nation: " + nation + ")")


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


# Tint this unit to show it can be attacked by the selected unit.
func show_as_target(is_target: bool):
	sprite.modulate = Color(1.0, 0.45, 0.45) if is_target else Color.WHITE


func move_to(world_pos):
	position = world_pos
	print(unit_name + " moved")


# Place the unit exactly on the center of a hex cell.
func set_hex(cell, tilemap):
	hex_position = cell
	position = tilemap.map_to_local(cell)
	print(unit_name + " now at hex " + str(hex_position))


# True when the unit has nothing left to do this turn.
func is_done():
	return has_moved and has_attacked


func finish_turn():
	has_moved = true
	has_attacked = true


func reset_turn():
	has_moved = false
	has_attacked = false
