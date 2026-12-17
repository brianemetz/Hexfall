extends Node2D

# Outline drawn around the hex under the mouse.

@export var color = Color(1.0, 0.82, 0.3)
@export var width = 2.5

# Corners of a pointy-top 64x64 hex, matching the TileSet.
const CORNERS = [
	Vector2(0, -32), Vector2(32, -16), Vector2(32, 16),
	Vector2(0, 32), Vector2(-32, 16), Vector2(-32, -16), Vector2(0, -32),
]


func _draw():
	draw_polyline(PackedVector2Array(CORNERS), color, width, true)
