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
	print(unit_name)
	print(unit_name + " ready")
	print("nation: " + nation)

func toggle_selection():

	selected = !selected

	if selected:

		sprite.scale = Vector2(1.2, 1.2)

		print(unit_name + " selected")

	else:

		sprite.scale = Vector2(1.0, 1.0)

		print(unit_name + " deselected")

func move_to(world_pos):

	position = world_pos

	print(unit_name + " moved")

func set_hex(cell, tilemap):

	hex_position = cell

	position = tilemap.map_to_local(cell)

	print(unit_name + " now at hex " + str(hex_position))

func _process(_delta):

	if Input.is_action_just_pressed("ui_accept"):

		print(hex_position)

func deselect():

	selected = false

	sprite.scale = Vector2(1.0, 1.0)

	sprite.modulate = Color.WHITE
func finish_turn():

	has_moved = true
	has_attacked = true
