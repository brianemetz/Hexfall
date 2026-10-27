extends Node2D

@export var q:int = 0
@export var r:int = 0

var selected = false

func _draw():
	var color = Color.GREEN

	if selected:
		color = Color.YELLOW

	draw_polygon(
		[
			Vector2(0,-32),
			Vector2(28,-16),
			Vector2(28,16),
			Vector2(0,32),
			Vector2(-28,16),
			Vector2(-28,-16)
		],
		[color]
	)
