extends Node2D

@export var unit_name = "M1A2 Abrams"
@export var movement = 6

@onready var sprite = $Sprite2D

var selected = false

var hex_position = Vector2i.ZERO

func _ready():
	print(unit_name + " ready")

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
