extends Node2D

const HEX_SCENE = preload("res://hex_tile.tscn")

var width = 20
var height = 20

func _ready():

	for q in width:

		for r in height:

			var hex = HEX_SCENE.instantiate()

			hex.q = q
			hex.r = r

			var x = q * 48

			var y = r * 56

			if q % 2:
				y += 28

			hex.position = Vector2(x,y)

			add_child(hex)
