extends Node2D

@onready var tilemap = $TileMapLayer

func _input(event):

	if event is InputEventMouseButton:

		if event.button_index == MOUSE_BUTTON_LEFT:

			if event.pressed:

				var cell = tilemap.local_to_map(
					tilemap.get_local_mouse_position()
				)

				print("Clicked: ", cell)
